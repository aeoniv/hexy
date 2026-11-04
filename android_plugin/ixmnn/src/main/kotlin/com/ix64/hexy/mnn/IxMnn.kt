package com.ix64.hexy.mnn

import android.app.ActivityManager
import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.os.SystemClock
import android.os.Bundle
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

// (gd4) ixmnn/11: the barometer (get_pressure_sample) and the proximity
// sensor's own range in its sample (max_range: a binary sensor reads near below it).
// (gd6, build 759) ixmnn/12: the wake-up proximity sensor when the phone has one,
// registered again on every resume, and its name, wake flag and event count in the
// sample (the A22's stk33562 delivered no event at all to anyone for two days).
const val PLUGIN_VERSION = "ixmnn/12"

/**
 * MNN runtime host for MnnRuntime (scripts/brain/mnn_runtime.gd).
 * Provides JNI bindings for on-device Qwen LLM inference and GTE embeddings.
 */
class IxMnn(godot: Godot) : GodotPlugin(godot), SensorEventListener {

	private companion object {
		const val TAG = "IxMnn"
		const val MAX_NEW_TOKENS = 192
		const val MIC_NO_ENGINE = -1
		const val MIC_NO_PERMISSION = -2
		const val MIC_FAILED = -3
		// A listener asked for outside the session a sound skill or a shared act
		// opened (D34), or that session refused: said aloud, never quietly.
		const val MIC_NO_SESSION = -4
		// (st2) A read on the chat worker (embed, tokenize, get_perf, ...) waits at
		// most this long; past it the caller gets the empty answer, never a frame
		// held behind a load or a stream.
		const val READ_WAIT_MS = 200L
		const val FIND_ENGINE = "dfine-s/o365"
		const val FIND_NOT_STARTED = "{\"ok\":false,\"reason\":\"not_started\"}"
		const val FIND_INFER_FAILED = "{\"ok\":false,\"reason\":\"infer_failed\"}"
	}

	private val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "ixmnn").apply { isDaemon = true } }
	// ffbrain gets its own thread: a streaming chat holds `worker` for seconds,
	// and a per-frame ffbrain_step must not queue behind it. gFF() is a separate
	// pure-C++ lease with no MNN state, so the two never share native memory.
	private val ffWorker = Executors.newSingleThreadExecutor { r -> Thread(r, "ixmnn-ffbrain").apply { isDaemon = true } }
	private val learningNativeApi = object : LearningNativeApi {
		override fun createJob(
			trainValues: FloatArray, trainLabels: IntArray,
			validationValues: FloatArray, validationLabels: IntArray,
			classCount: Int, artifactPath: String, configJson: String,
		): Long = IxMnnNative.nativeLearningCreateJob(
			trainValues, trainLabels, validationValues, validationLabels,
			classCount, artifactPath, configJson,
		)
		override fun runJob(handle: Long): String = IxMnnNative.nativeLearningRunJob(handle)
		override fun cancelJob(handle: Long): Boolean = IxMnnNative.nativeLearningCancelJob(handle)
		override fun releaseJob(handle: Long) = IxMnnNative.nativeLearningReleaseJob(handle)
		override fun predict(artifactPath: String, values: FloatArray): String =
			IxMnnNative.nativeLearningPredict(artifactPath, values)
	}
	private val learningServiceDelegate = lazy {
		LearningTrainingService(
			filesDirProvider = { activity?.filesDir },
			nativeApi = learningNativeApi,
			onProgress = { json -> emitSignal("learning_training_progress", json) },
			onCompleted = { json -> emitSignal("learning_training_result", json) },
		)
	}
	private val learningService: LearningTrainingService by learningServiceDelegate
	private val motionTrainingCaptureDelegate = lazy {
		MotionTrainingCapture(
			contextProvider = { activity },
			onState = { json -> emitSignal("motion_training_state", json) },
			onReady = { json -> emitSignal("motion_training_ready", json) },
			onError = { json -> emitSignal("motion_training_error", json) },
		)
	}
	private val motionTrainingCapture: MotionTrainingCapture by motionTrainingCaptureDelegate
	// Every listener (AudioCapture, SpeechRecognizer) opens through this gate,
	// only for the session a sound skill or a shared act opened, and closes
	// when that session ends or Hexy leaves the screen (D34). See MicGate.
	private val micGate = MicGate(
		stopCapture = { if (audioCaptureDelegate.isInitialized()) audioCapture.stop() },
		cancelRecognizer = { micCancelNow() },
	)
	private val sensorCapturePlatformDelegate = lazy { AndroidSensorCapturePlatform { activity } }
	private val sensorCaptureServiceDelegate = lazy {
		SensorCaptureService(
			platform = sensorCapturePlatformDelegate.value,
			isForeground = { micGate.onScreen },
			onState = { json -> emitSignal("sensor_capture_state", json) },
			onSample = { json -> emitSignal("sensor_capture_sample", json) },
			onReady = { json -> emitSignal("sensor_capture_ready", json) },
			onError = { json -> emitSignal("sensor_capture_error", json) },
		)
	}
	private val sensorCaptureService: SensorCaptureService by sensorCaptureServiceDelegate

	private var loaded: Boolean? = null
	@Volatile private var embedHandle = 0L
	@Volatile private var embedDim = 0
	@Volatile private var chatHandle = 0L
	private val streaming = AtomicBoolean(false)
	// (st2) ffbrain_load_async: "idle" | "loading" | "loaded" | "failed".
	private val ffLoadState = AtomicReference("idle")
	// The absolute dir of the network loaded now; null when none.
	@Volatile private var ffLoadedDir: String? = null
	// (st2) chat_start runs nativeLlmCreate on the worker and returns at once;
	// true from the accepted start until the worker finished it (chat_loaded).
	private val chatLoading = AtomicBoolean(false)
	// The microphone opens while Hexy is on screen, during a sound skill or a
	// shared act (D34), so capture starts here directly. The original routed it
	// through a microphone foreground service with a notification; that
	// service was removed in the port. B13's connected-device service measures
	// the off-screen lifetime; it does not open the microphone.
	private val audioCaptureDelegate = lazy {
		AudioCapture(
			activityProvider = { activity },
			onObservation = { obsJson -> emitSignal("audio_observation", obsJson) },
			onState = { state -> emitSignal("audio_state", state) },
			onError = { code, msg -> emitSignal("audio_error", code, msg) }
		)
	}
	private val audioCapture: AudioCapture by audioCaptureDelegate

	override fun getPluginName() = "IxMnn"

	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	override fun getPluginSignals(): Set<SignalInfo> = setOf(
		SignalInfo("keep_beat", Integer::class.java, Integer::class.java),
		SignalInfo("chat_token", String::class.java),
		SignalInfo("chat_done", String::class.java),
		// The reasoning half of a streamed turn, said once when the turn ends.
		// `chat_done` still carries the speech alone, exactly as it always did.
		SignalInfo("chat_thought", String::class.java),
		SignalInfo("chat_fault", String::class.java),
		// (st2) chat_start's load finished on the worker: true, the chat is ready.
		SignalInfo("chat_loaded", java.lang.Boolean::class.java),
		// (st2) ffbrain_load_async finished on the ffbrain thread.
		SignalInfo("ffbrain_loaded", java.lang.Boolean::class.java),
		SignalInfo("mic_partial", String::class.java),
		SignalInfo("mic_result", String::class.java),
		SignalInfo("mic_permission_result", java.lang.Boolean::class.java),
		SignalInfo("mic_error", Integer::class.java, String::class.java),
		SignalInfo("mic_level", java.lang.Float::class.java),
		SignalInfo("mic_state", String::class.java),
		SignalInfo("audio_observation", String::class.java),
		SignalInfo("audio_state", String::class.java),
		SignalInfo("audio_error", Integer::class.java, String::class.java),
		SignalInfo("learning_training_progress", String::class.java),
		SignalInfo("learning_training_result", String::class.java),
		SignalInfo("motion_training_state", String::class.java),
		SignalInfo("motion_training_ready", String::class.java),
		SignalInfo("motion_training_error", String::class.java),
		SignalInfo("sensor_capture_state", String::class.java),
		SignalInfo("sensor_capture_sample", String::class.java),
		SignalInfo("sensor_capture_ready", String::class.java),
		SignalInfo("sensor_capture_error", String::class.java)
	)

	private fun <T> onWorker(default: T, body: () -> T): T = try {
		worker.submit(Callable { body() }).get()
	} catch (t: Throwable) {
		Log.e(TAG, "native call failed", t)
		default
	}

	/** (st2) A READ on the chat worker from the engine's thread: while a load or
	 *  a stream holds the worker it answers [default] at once; otherwise it
	 *  waits at most READ_WAIT_MS. Nothing in a frame blocks behind Qwen. */
	private fun <T> onWorkerRead(default: T, body: () -> T): T {
		if (streaming.get() || chatLoading.get()) return default
		return try {
			worker.submit(Callable { body() }).get(READ_WAIT_MS, TimeUnit.MILLISECONDS)
		} catch (t: java.util.concurrent.TimeoutException) {
			default
		} catch (t: Throwable) {
			Log.e(TAG, "native read failed", t)
			default
		}
	}

	private fun <T> onFfWorker(default: T, body: () -> T): T = try {
		ffWorker.submit(Callable { body() }).get()
	} catch (t: Throwable) {
		Log.e(TAG, "ffbrain native call failed", t)
		default
	}

	/** Same two roots GDScript's ModelStore accepts: external files dir first,
	 *  then the private `user://models` (filesDir/models) fallback. */
	private fun configPath(dir: String): String? {
		val roots = listOfNotNull(
			activity?.getExternalFilesDir(null),
			activity?.filesDir?.let { File(it, "models") })
		for (base in roots) {
			val config = File(File(base, dir), "config.json")
			if (config.isFile) return config.absolutePath
		}
		Log.w(TAG, "no model $dir under ${roots.joinToString { it.absolutePath }}")
		return null
	}

	@UsedByGodot
	fun total_ram(): Long {
		val act = activity ?: return -1L
		return try {
			val am = act.getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager
				?: return -1L
			val info = ActivityManager.MemoryInfo()
			am.getMemoryInfo(info)
			if (info.totalMem > 0L) info.totalMem else -1L
		} catch (t: Throwable) {
			Log.w(TAG, "total_ram", t)
			-1L
		}
	}

	@UsedByGodot
	fun runtime_ready(): Boolean {
		loaded?.let { return it }
		loaded = try {
			System.loadLibrary("ixmnnjni")
			true
		} catch (t: Throwable) {
			Log.e(TAG, "MNN native load failed", t)
			false
		}
		return loaded == true
	}

	/**
	 * Versioned, fail-closed learning surface.  The current packaged MNN 3.6.1
	 * binaries are inference-only, so this reports the exact native build fact
	 * and never advertises a trainer merely because MNN Express is present.
	 */
	@UsedByGodot
	fun learning_capabilities(): String {
		if (!runtime_ready()) return LearningContract.capabilities(nativeRuntimeLoaded = false)
		return try {
			IxMnnNative.nativeLearningCapabilities()
		} catch (t: Throwable) {
			Log.e(TAG, "learning capability handshake failed", t)
			LearningContract.capabilities(
				nativeRuntimeLoaded = true,
				reasonCode = "native_capability_symbol_missing"
			)
		}
	}

	@UsedByGodot
	fun learning_train(requestJson: String): String {
		if (!learningAvailable()) return LearningContract.unavailable("learning_train", requestJson.isNotBlank())
		IxMnnNative.learningProgressSink = { handle, json -> learningService.nativeProgress(handle, json) }
		return learningService.train(requestJson)
	}

	@UsedByGodot
	fun learning_cancel(jobId: String): String {
		if (!learningAvailable()) return LearningContract.unavailable("learning_cancel", jobId.isNotBlank())
		return learningService.cancel(jobId)
	}

	@UsedByGodot
	fun learning_predict(requestJson: String): String {
		if (!learningAvailable()) return LearningContract.unavailable("learning_predict", requestJson.isNotBlank())
		return learningService.predict(requestJson)
	}

	private fun learningAvailable(): Boolean = try {
		JSONObject(learning_capabilities()).optBoolean("available", false)
	} catch (_: Throwable) {
		false
	}

	@UsedByGodot
	fun motion_training_capabilities(): String = motionTrainingCapture.capabilities()

	@UsedByGodot
	fun motion_training_start(requestJson: String): String = motionTrainingCapture.start(requestJson)

	@UsedByGodot
	fun motion_training_stop(sessionId: String, reason: String): String =
		motionTrainingCapture.stop(sessionId, reason)

	@UsedByGodot
	fun sensor_capture_capabilities(): String = sensorCaptureService.capabilities()

	@UsedByGodot
	fun sensor_capture_start(requestJson: String): String = sensorCaptureService.start(requestJson)

	@UsedByGodot
	fun sensor_capture_stop(sessionId: String, reason: String): String =
		sensorCaptureService.stop(sessionId, reason)

	/** A grant check, never a request: the one requester is the shell's Allow all (B3). */
	@UsedByGodot
	fun sensor_capture_request_permission(sensorId: String): String =
		sensorCaptureService.checkPermission(sensorId)

	// --- FIND: THE WIDE FINDER (N11 step 2b) ---------------------------------
	//
	// WHAT CROSSES THIS BOUNDARY, EXHAUSTIVELY: `find_start(modelPath,
	// labelsPath)`, `find_ready()`, `find_frame(rgb, width, height)`,
	// `find_stop()`, `find_engine()`. In: two paths and packed RGB8 bytes that
	// ixbody's `frame_rgb` tap produced. Out: a bool, and one JSON string of at
	// most 20 boxes as fractions of the frame `{"ok":true,"ms":..,"boxes":[{label,
	// id,score,x,y,w,h}]}` or `{"ok":false,"reason":"not_started|bad_frame|
	// infer_failed"}`. The frame is letterboxed, inferred on and dropped inside
	// find.cpp; nothing image-shaped is kept or written. One lock: the native
	// mutex around the single interpreter. find_frame is synchronous; the
	// caller throttles.

	@Volatile private var findOn = false

	@UsedByGodot
	fun find_start(modelPath: String, labelsPath: String): Boolean {
		if (!runtime_ready()) return false
		if (!File(modelPath).isFile) { Log.w(TAG, "find_start: model missing $modelPath"); return false }
		if (!File(labelsPath).isFile) { Log.w(TAG, "find_start: labels missing $labelsPath"); return false }
		findOn = try {
			IxMnnNative.nativeFindStart(modelPath, labelsPath)
		} catch (t: Throwable) {
			Log.e(TAG, "find_start failed", t)
			false
		}
		if (findOn) Log.i(TAG, "find ready: $modelPath")
		return findOn
	}

	@UsedByGodot
	fun find_ready(): Boolean = findOn

	@UsedByGodot
	fun find_frame(rgb: ByteArray, width: Int, height: Int): String {
		if (!findOn) return FIND_NOT_STARTED
		return try {
			IxMnnNative.nativeFindFrame(rgb, width, height)
		} catch (t: Throwable) {
			Log.e(TAG, "find_frame failed", t)
			FIND_INFER_FAILED
		}
	}

	@UsedByGodot
	fun find_stop() {
		if (!findOn) return
		findOn = false
		try { IxMnnNative.nativeFindStop() } catch (t: Throwable) { Log.e(TAG, "find_stop failed", t) }
	}

	@UsedByGodot
	fun find_engine(): String = if (findOn) FIND_ENGINE else ""

	@UsedByGodot
	fun embed_start(dir: String): Int {
		if (!runtime_ready()) return 0
		if (embedHandle != 0L) return embedDim
		val config = configPath(dir) ?: return 0
		// (st2) never queued behind a chat load or stream: asked again later.
		if (streaming.get() || chatLoading.get()) return embedDim
		return onWorker(0) {
			// Re-check on the single worker thread: two callers can both pass the
			// fast-path check above; only the first may create a native session.
			if (embedHandle != 0L) return@onWorker embedDim
			val h = IxMnnNative.nativeEmbeddingCreate(config)
			if (h == 0L) {
				0
			} else if (embedHandle != 0L) {
				IxMnnNative.nativeEmbeddingRelease(h)
				embedDim
			} else {
				embedHandle = h
				embedDim = IxMnnNative.nativeEmbeddingDim(h)
				Log.i(TAG, "embedding ready: $dir, dim=$embedDim")
				embedDim
			}
		}
	}

	@UsedByGodot
	fun embed_dim(): Int = embedDim

	@UsedByGodot
	fun embed(text: String): FloatArray {
		if (embedHandle == 0L) return FloatArray(0)
		return onWorkerRead(FloatArray(0)) { IxMnnNative.nativeEmbed(embedHandle, text) }
	}

	/**
	 * (st2) ASYNC. Starts the chat load on the worker and returns at once: true
	 * when the load is under way (or the chat is already up), false when it
	 * cannot start (no runtime, no config). [chat_ready] turns true when it is
	 * up; `chat_loaded(ok)` says when the worker finished, either way.
	 */
	@UsedByGodot
	fun chat_start(dir: String): Boolean {
		if (!runtime_ready()) return false
		if (chatHandle != 0L) return true
		val config = configPath(dir) ?: return false
		if (!chatLoading.compareAndSet(false, true)) return true
		try {
			worker.submit {
				var ok = false
				try {
					// Re-check on the single worker thread (see embed_start).
					if (chatHandle != 0L) {
						ok = true
					} else {
						val h = IxMnnNative.nativeLlmCreate(config)
						if (h != 0L) {
							chatHandle = h
							ok = true
							Log.i(TAG, "chat ready: $dir")
						}
					}
				} catch (t: Throwable) {
					Log.e(TAG, "chat load failed", t)
				} finally {
					chatLoading.set(false)
					emitSignal("chat_loaded", ok)
				}
			}
		} catch (t: Throwable) {
			Log.e(TAG, "chat load not started", t)
			chatLoading.set(false)
			return false
		}
		return true
	}

	@UsedByGodot
	fun chat_ready(): Boolean = chatHandle != 0L

	/** (st2) True while an accepted [chat_start] is loading on the worker. */
	@UsedByGodot
	fun chat_loading(): Boolean = chatLoading.get()

	@UsedByGodot
	fun chat(prompt: String): String = chat_at(prompt, -1)

	/**
	 * CHAT AGAINST A DECLARED CAST. `castVersion` is the version the caller
	 * believes the cube carries -- the one stamped by [q6_set_figure_words].
	 * -1 means "don't care" and is exactly what [chat] passes. A mismatch is
	 * counted in [q6_prior_mismatches] and logged natively; the answer still
	 * comes back. A cube that cannot lean must never cost the user an answer.
	 */
	@UsedByGodot
	fun chat_at(prompt: String, castVersion: Int): String {
		if (chatHandle == 0L) return ""
		return onWorker("") {
			IxMnnNative.nativeChat(chatHandle, prompt, MAX_NEW_TOKENS, castVersion)
		}
	}

	@UsedByGodot
	fun chat_stream(prompt: String): Boolean = chat_stream_at(prompt, -1)

	/** [chat_stream] against a declared cast version; see [chat_at]. */
	@UsedByGodot
	fun chat_stream_at(prompt: String, castVersion: Int): Boolean {
		if (chatHandle == 0L) return false
		if (!streaming.compareAndSet(false, true)) return false
		worker.submit {
			var reply = ""
			var fault: String? = null
			try {
				IxMnnNative.tokenSink = { t -> emitSignal("chat_token", t) }
				reply = String(
					IxMnnNative.nativeChatStream(chatHandle, prompt, MAX_NEW_TOKENS, castVersion),
					Charsets.UTF_8
				)
			} catch (t: Throwable) {
				Log.e(TAG, "chat stream failed", t)
			fault = t.message ?: t.javaClass.simpleName
			} finally {
				IxMnnNative.tokenSink = null
				streaming.set(false)
				fault?.let { emitSignal("chat_fault", it) }
				val thought = thinkPart(reply)
				if (thought.isNotEmpty()) emitSignal("chat_thought", thought)
				emitSignal("chat_done", reply)
			}
		}
		return true
	}

	@UsedByGodot
	fun chat_streaming(): Boolean = streaming.get()

	/** The `<think>...</think>` block of a reply, or "" when it has none. */
	private fun thinkPart(reply: String): String {
		val b = reply.indexOf("<think>")
		if (b < 0) return ""
		val e = reply.indexOf("</think>", b)
		val inner = if (e < 0) reply.substring(b + 7) else reply.substring(b + 7, e)
		return inner.trim()
	}

	// --- THE ENGINE SURFACE: TOKENIZER, SAMPLING, PERF & CONTEXT -------------
	//
	// Everything here is MNN's own `llm.hpp` handed through: the tokenizer, the
	// chat template, the sampling config, the per-turn counters and the kv-cache
	// window. None of it loads anything; all of it needs a loaded chat session,
	// and every one answers a safe empty when there is none.

	/** Encodes a prompt into model token ids. Empty when no chat is loaded. */
	@UsedByGodot
	fun tokenize(text: String): IntArray {
		if (chatHandle == 0L) return IntArray(0)
		return onWorkerRead(IntArray(0)) { IxMnnNative.nativeTokenize(chatHandle, text) }
	}

	/** Decodes one token id back to its piece of text. */
	@UsedByGodot
	fun detokenize(tokenId: Int): String {
		if (chatHandle == 0L) return ""
		return onWorkerRead("") { IxMnnNative.nativeDetokenize(chatHandle, tokenId) }
	}

	/**
	 * Last turn's telemetry as a JSON object -- `prompt_len`, `gen_seq_len`,
	 * `all_seq_len`, `prefill_us`, `decode_us`, `status`. JSON rather than a
	 * Dictionary because a JNISingleton's marshalling has no map of mixed types
	 * and a seven-call surface for seven numbers would be worse.
	 */
	@UsedByGodot
	fun get_perf(): String {
		if (chatHandle == 0L) return "{}"
		return onWorkerRead("{}") { IxMnnNative.nativeGetPerf(chatHandle) }
	}

	/** Temperature / top-p / repetition penalty, pushed into MNN's own config. */
	@UsedByGodot
	fun set_sampling(temperature: Float, topP: Float, repetitionPenalty: Float): Boolean {
		if (chatHandle == 0L) return false
		return onWorker(false) {
			IxMnnNative.nativeSetSampling(chatHandle, temperature, topP, repetitionPenalty)
		}
	}

	/** Tokens of kv-cache history the session is currently carrying. */
	@UsedByGodot
	fun get_history_count(): Int {
		if (chatHandle == 0L) return 0
		return onWorkerRead(0) { IxMnnNative.nativeHistoryCount(chatHandle) }
	}

	/** Drops the window [begin, end) out of the kv-cache. */
	@UsedByGodot
	fun trim_history(begin: Int, end: Int): Boolean {
		if (chatHandle == 0L) return false
		return onWorker(false) { IxMnnNative.nativeEraseHistory(chatHandle, begin, end) }
	}

	/** Wraps a prompt in the model's own chat template. */
	@UsedByGodot
	fun apply_template(prompt: String): String {
		if (chatHandle == 0L) return ""
		return onWorkerRead("") { IxMnnNative.nativeApplyTemplate(chatHandle, prompt) }
	}

	// --- Q6: the six-bit cube -------------------------------------------------
	//
	// ONE state p[64] over the 64 hexagrams, native, in q6/q6.cpp, sitting beside
	// the Qwen decode loop and the MNN runtime. Godot moves it (Pacing, every
	// tick), the decode loop reads it as a prior (every token), and embed() turns
	// it into a point in R^32 for the room and the mesh. Three readers, one state.
	//
	// These are plain arithmetic over 64 doubles -- microseconds, no model, no
	// file -- so unlike chat and embed they run on the CALLING thread rather than
	// being posted to the worker. The native side takes a mutex, because the
	// decode loop is reading the same cube on the worker while Godot writes it.
	//
	// Every one of them is a no-op returning a safe default when the native
	// library did not load, so the GDScript client never has to branch.

	@UsedByGodot
	fun q6_reset(bits: Int) {
		if (runtime_ready()) IxMnnNative.nativeQ6Reset(bits)
	}

	@UsedByGodot
	fun q6_inject(bits: Int) {
		if (runtime_ready()) IxMnnNative.nativeQ6Inject(bits)
	}

	@UsedByGodot
	fun q6_uniform() {
		if (runtime_ready()) IxMnnNative.nativeQ6Uniform()
	}

	@UsedByGodot
	fun q6_anchor(bits: Int, amount: Float) {
		if (runtime_ready()) IxMnnNative.nativeQ6Anchor(bits, amount)
	}

	@UsedByGodot
	fun q6_step(bias: FloatArray, t: Float, beta: Float) {
		if (runtime_ready()) IxMnnNative.nativeQ6Step(bias, t, beta)
	}

	@UsedByGodot
	fun q6_state(): FloatArray =
		if (runtime_ready()) IxMnnNative.nativeQ6State() else FloatArray(64)

	@UsedByGodot
	fun q6_set_state(state: FloatArray) {
		if (runtime_ready()) IxMnnNative.nativeQ6SetState(state)
	}

	@UsedByGodot
	fun q6_argmax(): Int = if (runtime_ready()) IxMnnNative.nativeQ6Argmax() else 0

	@UsedByGodot
	fun q6_tension(): Float = if (runtime_ready()) IxMnnNative.nativeQ6Tension() else 0f

	@UsedByGodot
	fun q6_best_neighbour(bits: Int): Int =
		if (runtime_ready()) IxMnnNative.nativeQ6BestNeighbour(bits) else 0

	@UsedByGodot
	fun q6_embed(): FloatArray =
		if (runtime_ready()) IxMnnNative.nativeQ6Embed() else FloatArray(32)

	/**
	 * How hard the decode loop hears the cube. 0 -- the default -- is the old
	 * behaviour exactly: MNN's own Llm::response() runs and no logit is touched.
	 * Above 0 the native side runs its own decode loop and adds w * p[h] * 64 to
	 * the logit of each of the 64 figure words set by [q6_set_figure_words].
	 */
	@UsedByGodot
	fun q6_set_prior_weight(w: Float) {
		if (runtime_ready()) IxMnnNative.nativeQ6SetPriorWeight(w)
	}

	@UsedByGodot
	fun q6_prior_weight(): Float =
		if (runtime_ready()) IxMnnNative.nativeQ6PriorWeight() else 0f

	/**
	 * The 64 figure words the prior leans on, indexed by hexagram BITS, handed
	 * down from scripts/core/iching/king_wen.gd so no second copy of that table
	 * lives here to drift. Anything shorter than 64 is padded with empty strings,
	 * and an empty word is simply never biased.
	 */
	@UsedByGodot
	fun q6_set_figure_words(words: Array<String>, version: Int) {
		if (!runtime_ready()) return
		val full = Array(64) { i -> if (i < words.size) words[i] else "" }
		IxMnnNative.nativeQ6SetFigureWords(full, version)
	}

	/**
	 * The cast version stamped on the cube's current figure-word push, or -1
	 * when nothing has stamped it. Mass moves -- inject, step, anchor, a state
	 * restore -- never change it.
	 */
	@UsedByGodot
	fun q6_figure_version(): Int =
		if (runtime_ready()) IxMnnNative.nativeQ6FigureVersion() else -1

	/**
	 * How many decodes have run with a chat asking for one version and the cube
	 * carrying another. Reported, never enforced.
	 */
	@UsedByGodot
	fun q6_prior_mismatches(): Int =
		if (runtime_ready()) IxMnnNative.nativeQ6PriorMismatches() else 0


	// --- FFBRAIN: the N7 sparse rate network ---------------------------------
	//
	// A connectome pushed onto the device as `weights.csr` + `config.json` and
	// stepped once a frame. Unlike the Q6 cube -- 64 doubles, microseconds --
	// a step walks every edge of the network, so all four of these go to a
	// DEDICATED single ffbrain thread (not the chat/embed worker, which a stream
	// holds for seconds). The native side takes no lock; that serialisation is
	// the whole guarantee.

	/**
	 * Loads <externalFilesDir>/<dir>/{weights.csr, config.json}. False when the
	 * pair is not there or does not agree with itself -- the native log carries
	 * the `ffbrain: ...` line that says which.
	 */
	@UsedByGodot
	fun ffbrain_load(dir: String): Boolean {
		if (!runtime_ready()) {
			Log.w(TAG, "IxMnn: ffbrain_load skipped, runtime not ready")
			return false
		}
		val base = activity?.getExternalFilesDir(null)
		if (base == null) {
			Log.w(TAG, "IxMnn: ffbrain_load skipped, no activity/externalFilesDir")
			return false
		}
		val brainDir = if (File(dir).isAbsolute) File(dir) else File(base, dir)
		val weights = File(brainDir, "weights.csr")
		val config = File(brainDir, "config.json")
		Log.i(TAG, "IxMnn: ffbrain_load ${brainDir.absolutePath} weights=${weights.isFile} config=${config.isFile}")
		if (!weights.isFile || !config.isFile) {
			Log.w(TAG, "IxMnn: no ffbrain at ${brainDir.absolutePath} — push one with tools/push_ffbrain.ps1")
			return false
		}
		// (st2) the same network already loaded (ffbrain_load_async before):
		// nothing is read again.
		if (ffLoadedDir == brainDir.absolutePath) return true
		val result = onFfWorker(false) { IxMnnNative.nativeFfbrainLoad(brainDir.absolutePath) }
		ffLoadedDir = if (result) brainDir.absolutePath else null
		ffLoadState.set(if (result) "loaded" else "failed")
		Log.i(TAG, "IxMnn: ffbrain_load result=$result")
		return result
	}

	/**
	 * (st2) ASYNC [ffbrain_load]: the load runs on the ffbrain thread and this
	 * returns at once, true when it started (or that dir is loaded already).
	 * [ffbrain_load_state] says where it is; `ffbrain_loaded(ok)` when it ends.
	 * A later ffbrain_load of the same dir answers true without reading again,
	 * so the GDScript brain built after it costs nothing on the main thread.
	 */
	@UsedByGodot
	fun ffbrain_load_async(dir: String): Boolean {
		if (!runtime_ready()) return false
		val base = activity?.getExternalFilesDir(null) ?: return false
		val brainDir = if (File(dir).isAbsolute) File(dir) else File(base, dir)
		if (!File(brainDir, "weights.csr").isFile || !File(brainDir, "config.json").isFile) return false
		val path = brainDir.absolutePath
		if (ffLoadedDir == path) return true
		if (ffLoadState.getAndSet("loading") == "loading") return true
		try {
			ffWorker.submit {
				var ok = false
				try {
					ok = IxMnnNative.nativeFfbrainLoad(path)
				} catch (t: Throwable) {
					Log.e(TAG, "ffbrain async load failed", t)
				} finally {
					ffLoadedDir = if (ok) path else null
					ffLoadState.set(if (ok) "loaded" else "failed")
					Log.i(TAG, "IxMnn: ffbrain_load_async result=$ok")
					emitSignal("ffbrain_loaded", ok)
				}
			}
		} catch (t: Throwable) {
			ffLoadState.set("failed")
			return false
		}
		return true
	}

	/** (st2) "idle" | "loading" | "loaded" | "failed". */
	@UsedByGodot
	fun ffbrain_load_state(): String = ffLoadState.get()

	/** One frame. The rates of every neuron, or EMPTY when nothing is loaded. */
	@UsedByGodot
	fun ffbrain_step(input: FloatArray, dtMs: Float): FloatArray {
		if (!runtime_ready()) return FloatArray(0)
		return onFfWorker(FloatArray(0)) { IxMnnNative.nativeFfbrainStep(input, dtMs) }
	}

	/**
	 * N10 step 4 -- ENCODE. `frames` steps of the SAME input from a reset
	 * potential, answering the rates after the last of them, or EMPTY when
	 * nothing is loaded or `frames` is not positive. One post to the ffbrain
	 * thread instead of `frames` of them, which is the whole reason it exists:
	 * a skill window is 32 frames, and 32 round trips per window is 32 chances
	 * to queue behind the creature's own step.
	 *
	 * The network's own `v` is saved and restored across the call natively, so
	 * the one lease stays the creature's between frames.
	 */
	@UsedByGodot
	fun ffbrain_encode(input: FloatArray, frames: Int, dtMs: Float): FloatArray {
		if (!runtime_ready()) return FloatArray(0)
		return onFfWorker(FloatArray(0)) { IxMnnNative.nativeFfbrainEncode(input, frames, dtMs) }
	}

	/** Neurons in the loaded network, 0 when there is none. */
	@UsedByGodot
	fun ffbrain_count(): Int {
		if (!runtime_ready()) return 0
		return onFfWorker(0) { IxMnnNative.nativeFfbrainCount() }
	}

	@UsedByGodot
	fun ffbrain_release() {
		if (!runtime_ready()) return
		onFfWorker(Unit) { IxMnnNative.nativeFfbrainRelease() }
		ffLoadedDir = null
		ffLoadState.set("idle")
	}


	private var sensorManager: SensorManager? = null
	private var lightSensor: Sensor? = null
	private var proximitySensor: Sensor? = null
	private var pressureSensor: Sensor? = null
	@Volatile private var ambientLux: Float = -1f
	@Volatile private var proximityDistance: Float = -1f
	// Sample-getter state (live-learning-contracts.md v3 S1.6/S1.4): each
	// value is paired with the SensorEvent.timestamp (elapsed_realtime clock
	// domain, ns) that produced it, and a `received` flag that is false until
	// the first real callback -- that is the "startup_default:true" case, not
	// value-equality with any cached default.
	@Volatile private var ambientLuxTimestampNs: Long = -1L
	@Volatile private var ambientLuxAccuracy: Int = -1
	@Volatile private var ambientLuxReceived: Boolean = false
	@Volatile private var proximityTimestampNs: Long = -1L
	@Volatile private var proximityAccuracy: Int = -1
	@Volatile private var proximityReceived: Boolean = false
	@Volatile private var proximityEvents: Long = 0L
	// (gd4) the barometer, hPa, the same sample shape as light and proximity.
	@Volatile private var pressureHpa: Float = -1f
	@Volatile private var pressureTimestampNs: Long = -1L
	@Volatile private var pressureAccuracy: Int = -1
	@Volatile private var pressureReceived: Boolean = false

	private fun ensureSensors() {
		if (sensorManager != null) return
		val act = activity ?: return
		val sm = act.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
		sensorManager = sm
		lightSensor = sm.getDefaultSensor(Sensor.TYPE_LIGHT)?.also {
			sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
		}
		// (gd6, build 759) the wake-up variant first: on Samsung the non-wake-up
		// proximity is shared with PocketProximityManager, which registers and
		// drops it every few hours; the wake-up one is delivered on its own.
		proximitySensor = (sm.getDefaultSensor(Sensor.TYPE_PROXIMITY, true)
			?: sm.getDefaultSensor(Sensor.TYPE_PROXIMITY))?.also {
			sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
			Log.i(TAG, "near_sensor name=${it.name} wake=${it.isWakeUpSensor} max=${it.maximumRange}")
		}
		// (gd4) a phone without a barometer has no default pressure sensor: none registered.
		pressureSensor = sm.getDefaultSensor(Sensor.TYPE_PRESSURE)?.also {
			sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
		}
		Log.i(TAG, "Hardware sensors registered: light=" + (lightSensor != null) + ", prox=" + (proximitySensor != null) + ", pressure=" + (pressureSensor != null))
	}

	override fun onSensorChanged(event: SensorEvent) {
		when (event.sensor.type) {
			Sensor.TYPE_STEP_DETECTOR -> stepStream.add(event.timestamp)
			Sensor.TYPE_LIGHT -> synchronized(this) {
				ambientLux = event.values[0]
				ambientLuxTimestampNs = event.timestamp
				ambientLuxReceived = true
			}
			Sensor.TYPE_PROXIMITY -> synchronized(this) {
				proximityDistance = event.values[0]
				proximityTimestampNs = event.timestamp
				proximityReceived = true
				proximityEvents++
			}
			Sensor.TYPE_PRESSURE -> synchronized(this) {
				pressureHpa = event.values[0]
				pressureTimestampNs = event.timestamp
				pressureReceived = true
			}
		}
	}

	override fun onAccuracyChanged(sensor: Sensor, accuracy: Int) {
		when (sensor.type) {
			Sensor.TYPE_LIGHT -> ambientLuxAccuracy = accuracy
			Sensor.TYPE_PROXIMITY -> proximityAccuracy = accuracy
			Sensor.TYPE_PRESSURE -> pressureAccuracy = accuracy
		}
	}

	// (sf5) THE PHONE'S OWN STEPS: Android's step detector, on screen only (it is
	// unregistered with the rest in onMainPause and registered again on resume).
	private val stepStream = StepStream()
	@Volatile private var stepSensor: Sensor? = null
	@Volatile private var stepRegistered = false
	@Volatile private var stepLooked = false

	/** "granted" | "denied" | "not_needed" (below Android 10 the step sensors
	 * need no runtime permission). Never asks: Allow all is the one requester. */
	private fun stepPermission(): String {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return "not_needed"
		val act = activity ?: return "denied"
		return if (act.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
			PackageManager.PERMISSION_GRANTED) "granted" else "denied"
	}

	/** Registers the step detector when it exists, the grant is held and Hexy is
	 * on screen; true while it is registered. */
	private fun ensureStepSensor(): Boolean {
		if (stepRegistered) return true
		ensureSensors()
		val sm = sensorManager ?: return false
		if (!stepLooked) {
			stepLooked = true
			stepSensor = sm.getDefaultSensor(Sensor.TYPE_STEP_DETECTOR)
			Log.i(TAG, "step detector present=" + (stepSensor != null))
		}
		val s = stepSensor ?: return false
		if (stepPermission() == "denied" || !micGate.onScreen) return false
		// No batching: each step as soon as the sensor has it.
		stepRegistered = sm.registerListener(this, s, SensorManager.SENSOR_DELAY_FASTEST, 0)
		Log.i(TAG, "step detector registered=" + stepRegistered)
		return stepRegistered
	}

	/** (sf5) The steps since the last call, each as its age now (ms), with whether
	 * the sensor exists, the grant, and whether it is registered (StepStream). */
	@UsedByGodot
	fun step_events(): String {
		val registered = ensureStepSensor()
		return stepStream.drain(SystemClock.elapsedRealtimeNanos(), stepSensor != null, stepPermission(), registered)
	}

	@UsedByGodot
	fun get_ambient_lux(): Float {
		ensureSensors()
		return ambientLux
	}

	@UsedByGodot
	fun get_proximity(): Float {
		ensureSensors()
		return proximityDistance
	}

	/** Read-only hardware inventory. This does not register any listeners. */
	@UsedByGodot
	fun get_sensor_inventory_json(): String {
		val act = activity ?: return "[]"
		val sm = act.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return "[]"
		val sensors = sm.getSensorList(Sensor.TYPE_ALL).sortedWith(
			compareBy<Sensor> { it.type }.thenBy { it.name }
		)
		return JSONArray().apply {
			for (sensor in sensors) {
				put(JSONObject().apply {
					put("type", sensor.type)
					put("string_type", sensor.stringType)
					put("name", sensor.name)
					put("vendor", sensor.vendor)
					put("reporting_mode", sensor.reportingMode)
					put("min_delay_us", sensor.minDelay)
					put("max_range", sensor.maximumRange.toDouble())
					put("resolution", sensor.resolution.toDouble())
					// Android's public Sensor API does not expose a required
					// permission field. Keep the schema explicit rather than
					// inferring vendor-private access rules from sensor names.
					put("permission", JSONObject.NULL)
				})
			}
		}.toString()
	}

	@UsedByGodot
	fun get_battery_level(): Float {
		val act = activity ?: return -1f
		return try {
			val ifilter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
			val batteryStatus = act.registerReceiver(null, ifilter) ?: return -1f
			val level = batteryStatus.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
			val scale = batteryStatus.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
			if (level >= 0 && scale > 0) (level.toFloat() / scale.toFloat()) * 100f else -1f
		} catch (e: Exception) {
			-1f
		}
	}

	// --- Timestamped sample getters (live-learning-contracts.md v3 S1.6/S1.4) --
	//
	// Kept alongside the plain getters above for compatibility: nothing that
	// already calls get_ambient_lux/get_proximity/get_battery_level needs to
	// change. These return a JSON string {value, source_elapsed_ns, accuracy,
	// android_sensor_type, startup_default} so the GDScript engine-read
	// adapters (scripts/core/watcher/sources/*_source.gd) can tell a real
	// callback from the pre-first-event sentinel without guessing from the
	// value alone.

	@UsedByGodot
	fun get_ambient_lux_sample(): String {
		ensureSensors()
		val (value, tsNs, accuracy, received) = synchronized(this) {
			Quad(ambientLux, ambientLuxTimestampNs, ambientLuxAccuracy, ambientLuxReceived)
		}
		val json = JSONObject()
		json.put("value", value.toDouble())
		json.put("source_elapsed_ns", if (received) tsNs else JSONObject.NULL)
		json.put("accuracy", if (received) accuracy else JSONObject.NULL)
		json.put("android_sensor_type", Sensor.TYPE_LIGHT)
		json.put("startup_default", !received)
		return json.toString()
	}

	@UsedByGodot
	fun get_proximity_sample(): String {
		ensureSensors()
		val (value, tsNs, accuracy, received) = synchronized(this) {
			Quad(proximityDistance, proximityTimestampNs, proximityAccuracy, proximityReceived)
		}
		val json = JSONObject()
		json.put("value", value.toDouble())
		json.put("source_elapsed_ns", if (received) tsNs else JSONObject.NULL)
		json.put("accuracy", if (received) accuracy else JSONObject.NULL)
		json.put("android_sensor_type", Sensor.TYPE_PROXIMITY)
		json.put("startup_default", !received)
		// (gd4) the sensor's own range: most proximity sensors are binary and read
		// max_range for far, less for near; -1 with no proximity sensor.
		json.put("max_range", (proximitySensor?.maximumRange ?: -1f).toDouble())
		// (gd6, build 759) which sensor, and how many events it has delivered since start
		json.put("sensor_name", proximitySensor?.name ?: "")
		json.put("wake", proximitySensor?.isWakeUpSensor ?: false)
		json.put("events", proximityEvents)
		return json.toString()
	}

	/** (gd4) The barometer: {value hPa, source_elapsed_ns, accuracy,
	 * android_sensor_type, startup_default, present}; present false (and
	 * startup_default true) on a phone with no pressure sensor. */
	@UsedByGodot
	fun get_pressure_sample(): String {
		ensureSensors()
		val (value, tsNs, accuracy, received) = synchronized(this) {
			Quad(pressureHpa, pressureTimestampNs, pressureAccuracy, pressureReceived)
		}
		val json = JSONObject()
		json.put("value", value.toDouble())
		json.put("source_elapsed_ns", if (received) tsNs else JSONObject.NULL)
		json.put("accuracy", if (received) accuracy else JSONObject.NULL)
		json.put("android_sensor_type", Sensor.TYPE_PRESSURE)
		json.put("startup_default", !received)
		json.put("present", pressureSensor != null)
		return json.toString()
	}

	@UsedByGodot
	fun get_battery_level_sample(): String {
		// No SensorEvent backs battery: it is a poll of the sticky
		// ACTION_BATTERY_CHANGED intent, so the timestamp is "now", read off
		// the same elapsed-realtime clock the sensor timestamps use.
		var level = -1f
		var plugged = false
		val act = activity
		if (act != null) {
			try {
				val ifilter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
				val batteryStatus = act.registerReceiver(null, ifilter)
				if (batteryStatus != null) {
					val lvl = batteryStatus.getIntExtra(BatteryManager.EXTRA_LEVEL, -1)
					val scale = batteryStatus.getIntExtra(BatteryManager.EXTRA_SCALE, -1)
					if (lvl >= 0 && scale > 0) level = (lvl.toFloat() / scale.toFloat()) * 100f
					val plugStatus = batteryStatus.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0)
					plugged = plugStatus != 0
				}
			} catch (e: Exception) {
				level = -1f
			}
		}
		val json = JSONObject()
		json.put("value", level.toDouble())
		json.put("plugged", plugged)
		json.put("source_elapsed_ns", SystemClock.elapsedRealtimeNanos())
		json.put("accuracy", JSONObject.NULL)
		json.put("android_sensor_type", JSONObject.NULL)
		json.put("startup_default", level < 0f)
		return json.toString()
	}

	private data class Quad(val value: Float, val tsNs: Long, val accuracy: Int, val received: Boolean)

	// --- THE MIC: Android's own recogniser, on the device, on the main thread --
	//
	// No network service and no second model. SpeechRecognizer is asked to
	// prefer offline, and on API 31+ we ask for the strictly on-device engine
	// first and fall back to the ordinary one when the phone has none. The
	// recogniser is a main-thread object: every touch of it is posted to the UI
	// thread, and every answer leaves as a Godot signal.

	@Volatile private var recognizer: SpeechRecognizer? = null
	@Volatile private var listening = false
	private var micLang: String = "en-US"

	private fun ui(body: () -> Unit) {
		val act = activity ?: return
		act.runOnUiThread {
			try {
				body()
			} catch (t: Throwable) {
				Log.e(TAG, "mic main-thread call failed", t)
				emitSignal("mic_error", MIC_FAILED, t.message ?: t.javaClass.simpleName)
			}
		}
	}

	@UsedByGodot
	fun mic_available(): Boolean {
		val act = activity ?: return false
		return try {
			SpeechRecognizer.isRecognitionAvailable(act)
		} catch (t: Throwable) {
			Log.w(TAG, "mic_available", t)
			false
		}
	}

	/**
	 * "granted", "denied" or "unknown": the microphone's grant, read and never
	 * asked for (B3). The one requester is the shell's Allow all; this door
	 * raises no dialog.
	 */
	@UsedByGodot
	fun mic_permission(): String {
		val act = activity ?: return "unknown"
		return try {
			val have = act.checkSelfPermission(Manifest.permission.RECORD_AUDIO) ==
				PackageManager.PERMISSION_GRANTED
			emitSignal("mic_permission_result", have)
			if (have) "granted" else "denied"
		} catch (t: Throwable) {
			Log.w(TAG, "mic_permission", t)
			"unknown"
		}
	}

	/** Allow all's one request answered (any request code): the microphone's grant, said once. */
	override fun onMainRequestPermissionsResult(
		requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?
	) {
		if (permissions?.contains(Manifest.permission.RECORD_AUDIO) != true) return
		emitSignal("mic_permission_result", has_mic_permission())
	}

	// --- THE SESSION (D34) -----------------------------------------------------
	//
	// The microphone listens only for a session a sound skill or a shared act
	// opened: mic_session_open(id, "sound_skill" | "shared_act"). The capture
	// and the recogniser start only on that session's id; any other id, or no
	// session, is refused aloud (a log line and an audio_error / mic_error
	// signal), never quietly. mic_session_close ends it and closes whatever
	// listened on it.

	@UsedByGodot
	fun mic_session_open(sessionId: String, holder: String): Boolean {
		val why = micGate.open(sessionId, holder)
		if (why.isEmpty()) return true
		refuseAloud("audio_error", "mic_session_open", sessionId, "$why (holder '$holder')")
		return false
	}

	@UsedByGodot
	fun mic_session_close(sessionId: String): Boolean = micGate.close(sessionId)

	/** The open session's id, "" when none. */
	@UsedByGodot
	fun mic_session(): String = micGate.session ?: ""

	private fun refuseAloud(signal: String, door: String, sessionId: String, why: String) {
		val text = "$door refused session '$sessionId': $why"
		Log.w(TAG, text)
		emitSignal(signal, MIC_NO_SESSION, text)
	}

	@UsedByGodot
	fun mic_listening(): Boolean = listening

	/** Recognition, for the open session only (D34): with none it is refused aloud. */
	@UsedByGodot
	fun mic_start(lang: String) {
		if (listening) return
		// Off screen nothing starts listening (D34).
		if (!micGate.onScreen) return
		val session = micGate.session
		if (session == null) {
			refuseAloud("mic_error", "mic_start", "", "no_session: no sound skill or shared act opened one")
			return
		}
		val act = activity ?: return
		if (!mic_available()) {
			emitSignal("mic_error", MIC_NO_ENGINE, "no recognition engine on this device")
			return
		}
		if (!has_mic_permission()) {
			emitSignal("mic_error", MIC_NO_PERMISSION, "RECORD_AUDIO not granted")
			return
		}
		micLang = if (lang.isBlank()) "en-US" else lang
		ui {
			// Posted to the UI thread: a pause or the session's end can land
			// between the call and this body, so the gate is asked here, on the
			// thread that pauses, for the session this call was made in.
			micGate.whileAuthorized(session, Unit) { micStartNow(act) }
		}
	}

	/** UI thread, inside the gate: Hexy is on screen. */
	private fun micStartNow(act: android.app.Activity) {
		val rec = recognizer ?: newRecognizer(act) ?: return
		val intent = android.content.Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
			putExtra(
				RecognizerIntent.EXTRA_LANGUAGE_MODEL,
				RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
			putExtra(RecognizerIntent.EXTRA_LANGUAGE, micLang)
			putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
			putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
			putExtra(RecognizerIntent.EXTRA_CALLING_PACKAGE, act.packageName)
		}
		listening = true
		rec.startListening(intent)
		emitSignal("mic_state", "listening")
	}

	@UsedByGodot
	fun mic_stop() {
		if (!listening) return
		ui { recognizer?.stopListening() }
	}

	@UsedByGodot
	fun mic_cancel() {
		ui { micCancelNow() }
	}

	/** UI thread: cancel an active recognition (mic_cancel and the pause). */
	private fun micCancelNow() {
		recognizer?.cancel()
		if (listening) {
			listening = false
			emitSignal("mic_state", "stopped")
		}
	}

	/** Main thread only. On-device first on API 31+, ordinary engine after. */
	private fun newRecognizer(act: android.app.Activity): SpeechRecognizer? {
		var rec: SpeechRecognizer? = null
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
			rec = try {
				if (SpeechRecognizer.isOnDeviceRecognitionAvailable(act))
					SpeechRecognizer.createOnDeviceSpeechRecognizer(act) else null
			} catch (t: Throwable) {
				Log.w(TAG, "on-device recogniser unavailable", t)
				null
			}
		}
		if (rec == null) {
			rec = try {
				SpeechRecognizer.createSpeechRecognizer(act)
			} catch (t: Throwable) {
				Log.e(TAG, "no recogniser", t)
				emitSignal("mic_error", MIC_NO_ENGINE, t.message ?: "no recogniser")
				null
			}
		}
		rec?.setRecognitionListener(micListener)
		recognizer = rec
		return rec
	}

	private fun firstOf(results: Bundle?): String {
		val list = results?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
		return if (list.isNullOrEmpty()) "" else list[0]
	}

	private val micListener = object : RecognitionListener {
		override fun onReadyForSpeech(params: Bundle?) {}
		override fun onBeginningOfSpeech() {}

		override fun onRmsChanged(rmsdB: Float) {
			emitSignal("mic_level", rmsdB)
		}

		override fun onBufferReceived(buffer: ByteArray?) {}

		override fun onEndOfSpeech() {}

		override fun onError(error: Int) {
			listening = false
			emitSignal("mic_error", error, micErrorText(error))
			emitSignal("mic_state", "stopped")
		}

		override fun onResults(results: Bundle?) {
			listening = false
			emitSignal("mic_result", firstOf(results))
			emitSignal("mic_state", "stopped")
		}

		override fun onPartialResults(partialResults: Bundle?) {
			val text = firstOf(partialResults)
			if (text.isNotEmpty()) emitSignal("mic_partial", text)
		}

		override fun onEvent(eventType: Int, params: Bundle?) {}
	}

	private fun micErrorText(code: Int): String = when (code) {
		SpeechRecognizer.ERROR_AUDIO -> "audio recording error"
		SpeechRecognizer.ERROR_CLIENT -> "client side error"
		SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> "no microphone permission"
		SpeechRecognizer.ERROR_NETWORK -> "network error"
		SpeechRecognizer.ERROR_NETWORK_TIMEOUT -> "network timeout"
		SpeechRecognizer.ERROR_NO_MATCH -> "heard nothing it knows"
		SpeechRecognizer.ERROR_RECOGNIZER_BUSY -> "recogniser busy"
		SpeechRecognizer.ERROR_SERVER -> "server error"
		SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> "no speech"
		else -> "speech error " + code
	}

	private fun micRelease() {
		val rec = recognizer ?: return
		recognizer = null
		listening = false
		try {
			rec.destroy()
		} catch (t: Throwable) {
			Log.w(TAG, "mic release", t)
		}
	}

	@UsedByGodot
	fun release(): Unit = onWorker(Unit) {
		if (embedHandle != 0L) IxMnnNative.nativeEmbeddingRelease(embedHandle)
		if (chatHandle != 0L) IxMnnNative.nativeLlmRelease(chatHandle)
		embedHandle = 0L
		chatHandle = 0L
		embedDim = 0
	}.also {
		// The brain goes with them: one release, everything the plugin holds --
		// on its own thread, the only one that touches gFF().
		if (loaded == true) onFfWorker(Unit) { IxMnnNative.nativeFfbrainRelease() }
	}

	@UsedByGodot
	fun has_mic_permission(): Boolean {
		val act = activity ?: return false
		return act.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
	}

	@UsedByGodot
	fun get_system_anchor_json(): String {
		val elapsedNs = SystemClock.elapsedRealtimeNanos()
		return """{"elapsed_ns":$elapsedNs}"""
	}

	@UsedByGodot
	fun audio_capture_start(sessionId: String, anchorMono: Double, anchorElapsedNs: Long): Boolean {
		val act = activity ?: return false
		if (act.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
			Log.w(TAG, "audio_capture_start: RECORD_AUDIO not granted")
			return false
		}
		// Started directly, only for the session a sound skill or a shared act
		// opened, and only while the activity is on screen (D34): any other id
		// is refused aloud, and a call that arrives after the pause or the
		// session's end is refused, so a late start cannot reopen the
		// microphone. True means capture is starting; audio_state("running")
		// is the authoritative startup result.
		return micGate.whileAuthorized(sessionId, false) {
			if (audioCapture.isRunning()) true
			else audioCapture.start(sessionId, anchorMono, anchorElapsedNs)
		}.also {
			val why = if (it) "" else micGate.refusal(sessionId)
			if (why.isNotEmpty()) refuseAloud("audio_error", "audio_capture_start", sessionId, why)
		}
	}

	@UsedByGodot
	fun audio_capture_stop(): Boolean = audioCapture.stop()

	@UsedByGodot
	fun audio_capture_set_preempted(preempted: Boolean) {
		audioCapture.setPreempted(preempted)
	}

	@UsedByGodot
	fun audio_capture_running(): Boolean = audioCapture.isRunning()

	@UsedByGodot
	fun audio_capture_anchor_mono(): Double = audioCapture.getClockAnchorMono()

	@UsedByGodot
	fun audio_capture_anchor_elapsed_ns(): Long = audioCapture.getClockAnchorElapsedNs()

	override fun onMainDestroy() {
		keep_stop()
		try {
			micGate.pause()
		} catch (t: Throwable) {
			Log.e(TAG, "closing the microphone on destroy failed", t)
		}
		if (sensorCaptureServiceDelegate.isInitialized()) sensorCaptureService.shutdown("plugin_destroyed")
		if (learningServiceDelegate.isInitialized()) learningService.close()
		IxMnnNative.learningProgressSink = null
		if (motionTrainingCaptureDelegate.isInitialized()) motionTrainingCapture.shutdown("plugin_destroyed")
		audioCapture.stop()
		micRelease()
		sensorManager?.unregisterListener(this)
		release()
		worker.shutdown()
		ffWorker.shutdown()
		find_stop()
	}

	override fun onMainPause() {
		keep_start()
		// Off screen nothing listens (D34): the gate marks Hexy off screen, stops
		// the capture and cancels an active recogniser (onMainPause runs on the
		// UI thread, the recogniser's thread). With no foreground service
		// Android would hand a background recorder silence anyway.
		try {
			micGate.pause()
		} catch (t: Throwable) {
			Log.e(TAG, "closing the microphone on pause failed", t)
		}
		if (sensorCaptureServiceDelegate.isInitialized()) sensorCaptureService.shutdown("lifecycle_pause")
		sensorManager?.unregisterListener(this)
		stepRegistered = false  // (sf5) the next step_events on screen registers it again
	}

	override fun onMainResume() {
		keep_stop()
		micGate.resume()
		val sm = sensorManager ?: return
		lightSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
		// (gd6, build 759) dropped and taken again: a registration the pocket
		// manager reset is fresh after every resume.
		proximitySensor?.let {
			sm.unregisterListener(this, it)
			sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI)
			Log.i(TAG, "near_sensor name=${it.name} wake=${it.isWakeUpSensor} max=${it.maximumRange} resume")
		}
		pressureSensor?.let { sm.registerListener(this, it, SensorManager.SENSOR_DELAY_UI) }
	}

	private val keepRun = java.util.concurrent.atomic.AtomicInteger(0)
	private var keepContext: Context? = null

	@UsedByGodot
	fun keep_start(): Int {
		val act = activity ?: return 0
		keepContext = act.applicationContext
		val missing = HexyKeepService.missingGrants(act)
		if (missing.isNotEmpty()) {
			Log.w("HexyKeep", "service not started; missing grants: ${missing.joinToString()}")
			// The probe's own line shape (kind count wall_ms detail), so the report reads the refusal.
			Log.i("HexyKeep", "refusal count=0 wall_ms=${System.currentTimeMillis()} missing_grants=${missing.joinToString()}")
			return 0
		}
		val present = keepRun.get()
		if (present != 0 && HexyKeepService.currentRun() == present) return present
		HexyKeepService.onBeat = { run, count ->
			if (keepRun.get() == run) emitSignal("keep_beat", run, count)
		}
		return try {
			HexyKeepService.start(act).also { keepRun.set(it) }
		} catch (e: Exception) {
			Log.e("HexyKeep", "service start request failed", e)
			// API 34+: a connectedDevice start without its prerequisite throws SecurityException here.
			Log.i("HexyKeep", "refusal count=0 wall_ms=${System.currentTimeMillis()} start_failed=${e.javaClass.simpleName}")
			0
		}
	}

	@UsedByGodot
	fun keep_stop() {
		val run = keepRun.getAndSet(0)
		val context = activity?.applicationContext ?: keepContext
		if (context != null) HexyKeepService.stop(context, run)
	}

	@UsedByGodot
	fun keep_running(): Boolean = HexyKeepService.running()

	@UsedByGodot
	fun keep_count(): Int = HexyKeepService.count()

	/**
	 * (B13 slice 2) The keep service's latest motion and compass samples, in the
	 * engine's units, axes and signs, each with its age: a JSON object
	 * {"accelerometer"|"gyroscope"|"magnetometer"|"gravity": {x, y, z, age_ms}};
	 * a sensor not read now is left out ("{}" while the service is stopped).
	 */
	@UsedByGodot
	fun keep_sensors(): String = HexyKeepService.sensorsJson()

	/**
	 * (cu1) THE CATCH-UP DOOR: the beat rows the service kept while the engine's
	 * loop was stopped, oldest first, at most 3 600 per call (call again until []), as a JSON array
	 * [{run, count, mono_ms, age_ms, sensors}], cleared on read. `keep_beat`
	 * stays for a screen that is on while the activity is paused.
	 */
	@UsedByGodot
	fun keep_drain(): String = HexyKeepService.drainRows()

	/**
	 * (cu1) The boot clock now (SystemClock.elapsedRealtime, ms): read by the
	 * shell with the engine's clock at the same moment, the pair that places
	 * each row's mono_ms on the engine's clock.
	 */
	@UsedByGodot
	fun keep_anchor(): Long = android.os.SystemClock.elapsedRealtime()

	/** (cu1) How many beat rows are held now (bounded by ROWS_CAP). */
	@UsedByGodot
	fun keep_rows(): Int = HexyKeepService.rowCount()

	@UsedByGodot
	fun keep_probe_log(kind: String, count: Int, wallMs: Long, detail: String) {
		Log.i("HexyKeep", "$kind count=$count wall_ms=$wallMs $detail")
	}
}
