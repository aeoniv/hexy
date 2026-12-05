package com.ix64.hexy.body

import android.Manifest
import android.content.pm.PackageManager
import android.os.SystemClock
import android.util.Log
import android.util.Size
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarker
import com.google.mediapipe.tasks.vision.facelandmarker.FaceLandmarkerResult
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap
import kotlin.math.max

/**
 * THE VERSION THIS AAR ANSWERS TO. Bump the number with ANY change to the seam
 * this plugin presents to GDScript — a new @UsedByGodot method, a changed
 * signature, a new or renamed signal — and bump the matching `NEEDS` in every
 * GDScript seam that binds it (`scripts/seam.gd` lists them).
 *
 * WHY IT EXISTS. The AARs are gitignored build output staged by
 * `./gradlew exportAllAars`. A forgotten stage ships an OLD plugin under a NEW
 * script, and the failure is silent: the call lands on a method that is not
 * there, or worse, on one that still is and means something else. The handshake
 * turns that into one loud line at attach and a degrade to the mock.
 *
 * `./gradlew exportAllAars` copies this string into addons/ixbody/bin/VERSION,
 * which IS tracked — so what was staged is readable in a diff.
 */
const val PLUGIN_VERSION = "ixbody/9"

/**
 * BODY SENSE, first slice — the front camera, seen as four words and four
 * numbers. Host for `scripts/body/body_sense.gd`, which is the only caller.
 *
 * ENGINE: MediaPipe Tasks Vision, not MNN, and that is a decision the ROADMAP
 * asked for by name ("CameraX + MediaPipe pose/face/hands OR pose model on MNN
 * — decide by a bench spike"). The spike is short: MediaPipe's FaceLandmarker
 * ships as a Maven artifact with its own delegate, its own tokenised graph and
 * a blendshape head already trained and calibrated; MNN ships neither a face
 * graph nor the blendshape head, so the MNN road is a port of a graph before it
 * is a feature. "One inference runtime" is a law about the LANGUAGE model lane
 * (ix64-avatar's dual-registry crash was two runtimes fighting over the same
 * native registry); this is a second, disjoint graph in its own process space
 * with no MNN symbols anywhere near it. If a later phase wants pose on MNN, the
 * seam above this file does not change: it takes words, not tensors.
 *
 * WHAT CROSSES THIS BOUNDARY, EXHAUSTIVELY: `face_seen(conf, smile, surprise,
 * blink)`, `face_gone()`, `body_fault(why)`. Four floats, no floats array, no
 * bitmap, no buffer, no landmark list, no handle that could later be resolved
 * into one. The frame is built, inferred on and closed inside [analyze]; the
 * only thing that outlives it is a handful of scalars. That is not a policy
 * this file follows, it is the entire public surface it has — which is what
 * makes README's "events, never frames" true structurally rather than by
 * discipline. Nothing here writes a file, and nothing here has a network
 * permission to leak one with.
 *
 * DUTY CYCLE: this plugin does not own one. [start] binds the camera and [stop]
 * unbinds it, and the seam above calls them on a 1.5 s in 30 s cadence
 * (BodySense.WINDOW_MS / PERIOD_MS). The camera is genuinely UNBOUND between
 * windows — the landmarker is closed too — so the sensor and its ISP are off
 * rather than idling. Putting the cadence in GDScript is deliberate: it is a
 * product decision about battery, it needs to be testable headless, and the one
 * place in this repo a duty cycle has ever gone wrong was when only the native
 * side knew what it was (geo.gd's `set_mode`).
 *
 * CONSENT: this plugin has no consent state of its own, on purpose. It starts
 * when told and stops when told, and the only caller that tells it is gated on
 * a toggle a person pressed. A second opinion about consent living down here
 * would be a second place it could be wrong.
 */
class IxBody(godot: Godot) : GodotPlugin(godot) {
	private val failedSignals = ConcurrentHashMap.newKeySet<String>()

	/** Camera and inference callbacks can finish after Godot removes the plugin. */
	private fun safeEmit(name: String, vararg args: Any) {
		try {
			emitSignal(name, *args)
		} catch (e: IllegalArgumentException) {
			if (failedSignals.add(name)) Log.w(TAG, "signal $name is not registered", e)
		}
	}

	private companion object {
		const val TAG = "IxBody"
		/** Bundled in the AAR's assets by the `fetchModel` Gradle task. */
		const val MODEL = "face_landmarker.task"

		/**
		 * The floor MediaPipe must clear before it calls something a face.
		 * The default (0.5) at arm's length in a dim room finds faces in
		 * curtains; 0.6 is the value ixmirror settled on for the same camera.
		 */
		const val MIN_DETECT = 0.6f

		/**
		 * One inference per this many milliseconds, at most.
		 *
		 * A 1.5 s window at the camera's own 30 fps would be ~45 inferences to
		 * answer a yes/no question. At 150 ms it is ~10 — still several
		 * independent looks, so a single blurred frame cannot decide the
		 * window, at a fraction of the thermal cost. The frames in between are
		 * closed unread.
		 */
		const val ANALYZE_EVERY_MS = 150L

		/**
		 * (b206, pose rate) THE FRAME SIZE ASKED OF THE CAMERA: 640 x 480, the size the body
		 * (256 px input), palm (192 px) and hand (224 px crop) models are fed from. Bigger
		 * costs YUV->RGBA, rotation and the copy into each graph for no landmark gained;
		 * smaller leaves a hand at arm's length too few pixels for its crop.
		 */
		val ANALYSIS_SIZE = Size(640, 480)

		/**
		 * A reading is sent at most this often, AND at least this often while
		 * the window is open.
		 *
		 * The second half is the rule ixloc's heading had to learn: a throttle
		 * must never be the only gate, or silence becomes ambiguous between
		 * "unchanged" and "the stream died". Inside a window this is a
		 * keepalive; the window itself is short enough that the seam does not
		 * need a watchdog on top.
		 */
		const val EMIT_EVERY_MS = 200L

		/**
		 * HOW LONG A CLOSE MAY WAIT FOR A SEND ALREADY IN THE GRAPH.
		 *
		 * The same number, for the same reason, as [IxFinder.CLOSE_WAIT_MS] — see
		 * the note on [landmarker] for the crash and the freeze that between them
		 * decided this shape. 250 ms is longer than any single `detectAsync` has
		 * taken on either target phone and short enough that a person could not
		 * name it if it happened at the end of every window.
		 */
		const val CLOSE_WAIT_MS = 250L

		// Blendshape category names, MediaPipe's own. Two of each paired shape
		// because a face is rarely symmetric and the stronger side is the one
		// that means something.
		val SMILE = arrayOf("mouthSmileLeft", "mouthSmileRight")
		val SURPRISE = arrayOf("browInnerUp", "jawOpen")
		val BLINK = arrayOf("eyeBlinkLeft", "eyeBlinkRight")
	}

	override fun getPluginName() = "IxBody"

	/**
	 * THE HANDSHAKE. Asked once by the GDScript seam at attach, compared with
	 * its own `NEEDS`, and a mismatch degrades that seam to its mock rather
	 * than letting a stale AAR answer new questions. See [PLUGIN_VERSION].
	 */
	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	/**
	 * (ixbody/8) A SECRET KEPT IN THE ANDROID KEYSTORE: an AES-256-GCM key generated inside
	 * AndroidKeyStore (never exported) seals the value; the sealed bytes (IV + ciphertext,
	 * base64) sit in this app's private SharedPreferences. Values are never logged.
	 */
	private val secretPrefs by lazy {
		activity!!.getSharedPreferences("ix_secrets", android.content.Context.MODE_PRIVATE)
	}

	private fun secretKey(alias: String): javax.crypto.SecretKey {
		val ks = java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
		(ks.getKey(alias, null) as? javax.crypto.SecretKey)?.let { return it }
		val gen = javax.crypto.KeyGenerator.getInstance(android.security.keystore.KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
		gen.init(android.security.keystore.KeyGenParameterSpec.Builder(alias,
			android.security.keystore.KeyProperties.PURPOSE_ENCRYPT or android.security.keystore.KeyProperties.PURPOSE_DECRYPT)
			.setBlockModes(android.security.keystore.KeyProperties.BLOCK_MODE_GCM)
			.setEncryptionPaddings(android.security.keystore.KeyProperties.ENCRYPTION_PADDING_NONE)
			.setKeySize(256).build())
		return gen.generateKey()
	}

	@UsedByGodot
	fun secret_put(alias: String, value: String): Boolean = try {
		val c = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
		c.init(javax.crypto.Cipher.ENCRYPT_MODE, secretKey("ix_" + alias))
		val sealed = c.iv + c.doFinal(value.toByteArray(Charsets.UTF_8))
		secretPrefs.edit().putString(alias, android.util.Base64.encodeToString(sealed, android.util.Base64.NO_WRAP)).commit()
	} catch (e: Exception) {
		Log.w("IxBody", "secret_put failed: " + e.javaClass.simpleName)
		false
	}

	@UsedByGodot
	fun secret_get(alias: String): String = try {
		val b64 = secretPrefs.getString(alias, null)
		if (b64 == null) "" else {
			val sealed = android.util.Base64.decode(b64, android.util.Base64.NO_WRAP)
			val c = javax.crypto.Cipher.getInstance("AES/GCM/NoPadding")
			c.init(javax.crypto.Cipher.DECRYPT_MODE, secretKey("ix_" + alias), javax.crypto.spec.GCMParameterSpec(128, sealed, 0, 12))
			String(c.doFinal(sealed, 12, sealed.size - 12), Charsets.UTF_8)
		}
	} catch (e: Exception) {
		Log.w("IxBody", "secret_get failed: " + e.javaClass.simpleName)
		""
	}

	@UsedByGodot
	fun secret_clear(alias: String): Boolean = secretPrefs.edit().remove(alias).commit()

	/**
	 * `Double::class.javaObjectType`, NOT `Double::class.java`.
	 *
	 * The latter is the PRIMITIVE `double.class`, and `emitSignal`'s vararg
	 * boxes every argument, so the declared type never matches the delivered
	 * one and the signal is dropped in silence. ixmesh's `probe_done` and
	 * ixloc's whole compass both paid for this.
	 */
	override fun getPluginSignals(): Set<SignalInfo> = setOf(
		// confidence, smile, surprise, blink — all in [0, 1].
		SignalInfo("face_seen",
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType),
		SignalInfo("face_gone"),
		/**
		 * PHASE 19 — THE FRONT CAMERA, ON THE GLASS. Bytes, width, height: one
		 * downscaled JPEG of the frame the face graph is already looking at,
		 * plus the two ints a letterbox needs.
		 *
		 * IT DID NOT EXIST BEFORE, and its absence was the whole reason the
		 * body screen was a skeleton on a black rectangle. `preview_frame`
		 * belongs to [IxFinder] and the BACK camera; there was no path at all
		 * from the front lens to a pixel on the screen.
		 *
		 * IT IS GATED TWICE AND THE SECOND GATE IS THE PRIVACY ONE. Frames are
		 * sent only while [facePreview] is on AND [faceHeld] says a screen is
		 * holding the window open by name. The ordinary AMBIENT duty cycle —
		 * 1.5 s of camera in every 30 — produces NO pictures: a window opened
		 * to notice somebody walked in is not a window anybody asked to watch,
		 * and a person who never opened the body screen must never have their
		 * face compressed into a buffer.
		 *
		 * These bytes are the same bargain [Preview] states: decoded into a
		 * texture and dropped, never stored, never named, never sent.
		 */
		SignalInfo("face_frame", ByteArray::class.java,
			Integer::class.java, Integer::class.java),
		SignalInfo("body_fault", String::class.java),
		// PHASE 11 — THE FINDER. label, score, x, y, w, h: the class name and
		// the box as FRACTIONS OF THE FRAME, which is the only geometry that
		// crosses. Six arguments and not one of them is image-shaped.
		SignalInfo("found_box",
			String::class.java,
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType,
			Double::class.javaObjectType),
		// The frame ended, whatever it contained. Emitted for EVERY frame the
		// detector looked at including the empty ones — see IxFinder.onResult.
		SignalInfo("found_frame"),
		SignalInfo("find_lens", Boolean::class.javaObjectType),
		// PHASE 12 M2 — THE PREVIEW. One JPEG of the frame the detector is
		// already looking at, as bytes, ten times a second while the screen
		// asks for it. Godot decodes it into a texture and drops it; there is
		// no path, no file and no handle on either side of this signal.
		SignalInfo("preview_frame", ByteArray::class.java),
		SignalInfo("find_fault", String::class.java),
		// N11 STEP 2b — THE FRAME TAP. Packed RGB8, long side 640, only while
		// `frame_tap(everyMs > 0)`. Godot hands it to ixmnn `find_frame` and drops it.
		SignalInfo("frame_rgb", ByteArray::class.java,
			Integer::class.java, Integer::class.java),
		// PHASE 13 — THE POSE LANE, harvested from ixmirror. See [IxPose].
		//
		// WHEN THE FRAME WAS, on System.nanoTime — the base chirp_sense.now_nanos
		// reads and the one clock every synchronised thing in this app is on.
		// NOT elapsedRealtimeNanos; see IxPose.stampOf for the two field faults
		// that sentence has already cost. 0 means the lane never stamped that
		// frame, which is not a time.
		//
		// Then 33 body landmarks, flat (x, y, z, visibility), TWICE: in WORLD
		// space — metres from the hip midpoint, the frame in which a body has a
		// shape rather than a place on a screen — and in NORMALIZED IMAGE space,
		// [0, 1] fractions of the frame, for a consumer that wants COCO-shaped
		// coords. Honest empty (a zero-length FloatArray)
		// when the frame carried no image-space list. The Long is boxed because
		// SignalInfo cannot take a primitive.
		SignalInfo("pose_seen", Long::class.javaObjectType,
			FloatArray::class.java, FloatArray::class.java),
		// A hand: the side ("left"/"right") and 21 landmarks, flat (x, y, z),
		// relative to the wrist.
		SignalInfo("hand_seen", String::class.java, FloatArray::class.java),
		// THE RECORDED LANE was dropped on 2026-09-23 with its PoseLandmarker.
		// `video_error` stays so a legacy [process_video] call hears "removed"
		// instead of waiting forever for a `video_done` that is never coming.
		SignalInfo("video_error", String::class.java))

	private val analysisExecutor = Executors.newSingleThreadExecutor { r ->
		Thread(r, "ixbody").apply { isDaemon = true }
	}

	private var provider: ProcessCameraProvider? = null
	/**
	 * THE MEDIAPIPE TASK, AND THE LOCK THE FIND LANE ALREADY PAID FOR.
	 *
	 * This field had exactly the shape that killed a Fold in Phase 12 M2b: a bare
	 * reference, closed and nulled from the UI thread by [stop] and by the
	 * late-provider path in [bind], while the "ixbody" analysis thread sat one
	 * instruction past `landmarker?.` on its way into `detectAsync`. A null-check
	 * is not a lock and `@Volatile` would not have been one either — it makes the
	 * READ current, which is a different promise from the object still being
	 * alive on the next line. The face window only ever hid the race behind its
	 * duty cycle: a stop lands mid-window every time BodySense closes one, and
	 * fifty times an hour is not "rare", it is "not reproduced yet".
	 *
	 * SO THE SHAPE IS [IxFinder]'s, faithfully, including the half that is about
	 * the OTHER failure: the task and the generation are SNAPSHOT under [lock],
	 * [inFlight] is raised under it, and `detectAsync` is called with the lock
	 * RELEASED — because that send is asynchronous but not non-blocking, and
	 * holding a lock across it that the UI thread also waits on froze a whole
	 * phone once (field fault 5). [closeLandmarker] moves the generation so a
	 * late frame drops itself, waits a BOUNDED [CLOSE_WAIT_MS], and closes either
	 * way. A leaked task is a bad day; a frozen phone is a dead app.
	 */
	private val lock = Any()
	private var landmarker: FaceLandmarker? = null
	/**
	 * TEARDOWNS SO FAR. A frame picked up before a window closed can tell that it
	 * belongs to a look nobody is taking any more, and drop itself in silence.
	 */
	@Volatile private var generation = 0
	/**
	 * HOW MANY SENDS ARE IN THE GRAPH RIGHT NOW. Raised under [lock] before the
	 * send, dropped in a `finally` after it, so a close can WAIT for the frame
	 * instead of racing it — and can give up waiting, which is the half that
	 * matters.
	 */
	private var inFlight = 0
	/** The face window's own use case, so [stop] can unbind ONLY it. */
	private var faceAnalysis: ImageAnalysis? = null

	/**
	 * THE TWO GATES ON `face_frame`, and they are AND-ed on purpose.
	 *
	 * [facePreview] is the screen saying "I am drawing this". [faceHeld] is
	 * `BodySense.hold_open()` saying "a screen has this window open by name" —
	 * the same hold that suspends the duty cycle. Both must be true.
	 *
	 * WHY NOT ONE FLAG. A preview flag left on by a screen that closed badly
	 * would quietly turn every ambient 1.5 s window into a stream of pictures
	 * of somebody's face, taken by a camera they opened to be NOTICED by rather
	 * than WATCHED by. The hold is the thing that cannot be left on by accident:
	 * it dies with consent, it dies with the mode, and it has a name printed
	 * beside it. So the ambient duty cycle stays exactly as private as it was.
	 */
	@Volatile private var facePreview = false
	@Volatile private var faceHeld = false
	/** Own clock, so the picture rate never rides the inference rate. */
	private var lastFaceFrameMs = 0L

	/**
	 * PHASE 11 — THE SECOND LANE OF THIS PLUGIN. The back camera, an object
	 * detector, and no duty cycle; see [IxFinder]. It is built lazily because
	 * most sessions never press FIND, and a MediaPipe graph nobody asked for is
	 * a few megabytes of native heap held for nothing.
	 *
	 * TWO CAMERAS, ONE PLUGIN, AND THE RULE THAT KEEPS THEM APART: neither lane
	 * ever calls `unbindAll`. Each unbinds the use case it bound. The lanes are
	 * also held apart one level up — `BodySense.hold()` closes the face window
	 * for the length of a find — because most phones will not bind front and
	 * back at once, and the rule below is what makes that a POLICY decision in
	 * GDScript rather than a race in Kotlin.
	 */
	private var finder: IxFinder? = null

	/**
	 * PHASE 13 — THE THIRD LANE, and the one that owns no camera.
	 *
	 * [IxPose] rides the frames the FACE window is already producing: same lens,
	 * same 5% duty cycle, same [analysisExecutor], one MPImage handed on inside
	 * [analyze]. That is the whole reason it was built inside this plugin rather
	 * than beside it — a second CameraX consumer would be a second place the
	 * consent switch has to be right, and the two lanes this plugin already has
	 * only stay apart because neither of them calls `unbindAll`.
	 *
	 * Lazy, like [finder], and for a bigger reason: turning the lane on loads
	 * 22 MB of model. Until GDScript calls [pose_set] it is null and every frame
	 * passes it untouched.
	 */
	private var pose: IxPose? = null
	@Volatile private var running = false
	/** A start() that is waiting on the permission dialog. */
	@Volatile private var pendingStart = false

	/**
	 * IS A WINDOW SUPPOSED TO BE OPEN RIGHT NOW. Not the same as [running], and
	 * the gap between them was a real bug on a real phone.
	 *
	 * `ProcessCameraProvider.getInstance` is a future. On a cold first bind —
	 * which is also the bind that follows the permission dialog — it took the
	 * Fold 4 nearly three seconds to resolve, by which time the 1.5 s window
	 * had already closed and `stop()` had run. `stop()` unbound a provider that
	 * did not exist yet; the listener then fired and bound the camera anyway,
	 * with nothing left to close it. Device log, first build:
	 * `window 1 -> away` at 09:04:59, `window open — front camera bound` at
	 * 09:05:00, and the next window reported **170 frames** instead of ten —
	 * the camera had been streaming for the whole thirty seconds between them.
	 *
	 * A 5% duty cycle that silently becomes 100% is not a battery bug, it is
	 * the privacy promise failing quietly, which is the worst way for it to
	 * fail. So the callback asks whether anybody still wants a camera before it
	 * hands one over, and unbinds on the spot if not.
	 */
	@Volatile private var wanted = false

	/** LIVE_STREAM demands strictly increasing timestamps. */
	private var ts = 0L
	private var lastAnalyzeMs = 0L
	private var lastEmitMs = 0L

	/**
	 * Frames looked at, and frames a face was found in, THIS WINDOW.
	 *
	 * Their ratio is what goes out as `conf`, and it is the only honest
	 * confidence this task can produce: FaceLandmarker returns landmarks or
	 * nothing, with no score attached to the face itself. So the number sent is
	 * a measurement we actually made — how consistently a face was there across
	 * several independent looks — rather than the detection threshold dressed
	 * up as a result. A face seen in 9 of 10 frames is a person sitting there;
	 * one seen in 2 of 10 is a reflection, a passer-by, or a lens flare, and
	 * the two must not report the same number.
	 */
	private var seen = 0
	private var hits = 0

	/** Last reading, for the re-announce in [start]. */
	private var lastSeen: FloatArray? = null

	// ------------------------------------------------------------- Godot API

	@UsedByGodot
	fun available(): Boolean = activity != null

	// (ixbody/7) THE TORCH, see [IxTorch]: "" when set, else the reason.
	private var torch: IxTorch? = null

	@UsedByGodot
	fun torch_set(on: Boolean): String {
		val act = activity ?: return "no activity"
		val t = torch ?: IxTorch(act.applicationContext).also { torch = it }
		return t.set(on)
	}

	@UsedByGodot
	fun torch_on(): Boolean = torch?.isOn() ?: false

	@UsedByGodot
	fun has_camera_permission(): Boolean {
		val act = activity ?: return false
		return ContextCompat.checkSelfPermission(act, Manifest.permission.CAMERA) ==
			PackageManager.PERMISSION_GRANTED
	}

	/**
	 * Opens a sampling window: binds the front camera and builds the graph.
	 *
	 * Also a handshake, like ixloc's — it re-announces the last reading, since
	 * an emit that happened before GDScript connected was destroyed rather than
	 * delayed. Cheap here (one signal) and it costs nothing to keep the rule
	 * uniform across all three plugins.
	 *
	 * The permission is requested here rather than at load: asking for a camera
	 * before the person has asked for one is exactly the behaviour the consent
	 * toggle exists to prevent. Godot's own helper routes the answer back to
	 * [onMainRequestPermissionsResult], so granting the dialog opens the window
	 * without a second press. (port pv1: NEVER ASKED HERE; the grant is only
	 * checked. The one requester is the shell's Allow all; its answer still
	 * arrives at [onMainRequestPermissionsResult] and opens a waiting window.)
	 */
	@UsedByGodot
	fun start() {
		lastSeen?.let {
			safeEmit("face_seen", it[0].toDouble(), it[1].toDouble(),
				it[2].toDouble(), it[3].toDouble())
		}
		if (running) return
		val act = activity ?: return
		wanted = true
		if (!has_camera_permission()) {
			// (port pv1) No request here: the shell's Allow all is the one
			// requester (scripts/integration/actions.gd). The window waits:
			// a grant answered to that request reaches
			// [onMainRequestPermissionsResult], which opens it, as before.
			Log.i(TAG, "CAMERA not granted; the window waits for a grant")
			pendingStart = true
			return
		}
		act.runOnUiThread { bind() }
	}

	/** Closes the window: unbinds the camera and closes the graph. */
	@UsedByGodot
	fun stop() {
		// `wanted` is cleared FIRST and unconditionally, before the early
		// return: a stop that arrives while the provider future is still in
		// flight has nothing to unbind yet, and the only thing it can do that
		// matters is withdraw the request.
		wanted = false
		val built = synchronized(lock) { landmarker != null }
		if (!running && provider == null && !built) return
		running = false
		val use = faceAnalysis
		faceAnalysis = null
		activity?.runOnUiThread {
			// UNBIND ONLY THE FACE WINDOW'S OWN USE CASE. `unbindAll` here would
			// take down an armed find's back camera as well, which is a bug that
			// can only appear when both lanes are working — the worst kind.
			try {
				// AND NOTHING AT ALL WHEN WE BOUND NOTHING. The `else`
				// branch here used to be `unbindAll()`, which meant the one
				// case where this lane owned no use case was the one case it
				// freed EVERYBODY'S — the exact overreach the comment above
				// forbids, hiding in the fallback.
				if (use != null) provider?.unbind(use)
			} catch (t: Throwable) {
				Log.w(TAG, "unbind", t)
			}
			provider = null
		}
		closeLandmarker()
		if (seen > 0) {
			Log.i(TAG, "window: $hits/$seen frames with a face")
		}
		seen = 0
		hits = 0
	}

	/** True while the camera is bound. The workshop prints it. */
	@UsedByGodot
	fun is_running(): Boolean = running

	// ------------------------------------------------------- Phase 11: finding

	/**
	 * START FINDING one COCO class, continuously, on the back camera.
	 *
	 * Returns whether anything was set in motion. `false` means the seam above
	 * must disarm: a find that LOOKS armed over a camera that never bound is
	 * exactly the theatre this lane was rewritten to stop.
	 */
	/**
	 * PHASE 11b — LOOK. One detector pass over one fresh frame, then the camera
	 * shuts itself; the answer arrives as the same `found_box` signals and the
	 * same `found_frame` a find's frames do, because it is the same graph on the
	 * same camera and the seam above knows which of the two it asked for.
	 *
	 * It is the SAME [IxFinder] rather than a second class, and that is the whole
	 * reason ixmnn's `IxLens` could be deleted: a one-shot is a stream that stops
	 * itself after one useful frame, and the warm-up both of them need is one
	 * piece of knowledge that ought to live in one place.
	 */
	@UsedByGodot
	fun look_start(): Boolean = ensureFinder().start("", true)

	@UsedByGodot
	fun find_start(label: String): Boolean = ensureFinder().start(label, false)

	private fun ensureFinder(): IxFinder {
		return finder ?: IxFinder(godot,
			onBox = { name, score, x, y, w, h ->
				safeEmit("found_box", name, score.toDouble(), x.toDouble(),
					y.toDouble(), w.toDouble(), h.toDouble())
			},
			onFrameEnd = { safeEmit("found_frame") },
			onPreview = { bytes -> safeEmit("preview_frame", bytes) },
			onOpen = { open -> safeEmit("find_lens", open) },
			onFault = { why -> safeEmit("find_fault", why) },
			onFrameRgb = { bytes, w, h -> safeEmit("frame_rgb", bytes, w, h) }).also { finder = it }
	}

	/** Emit `frame_rgb` every `everyMs` while the finder runs; 0 = off. */
	@UsedByGodot
	fun frame_tap(everyMs: Int) {
		ensureFinder().setFrameTap(everyMs)
	}

	/** Stop finding. Idempotent, and the only door out on this side. */
	@UsedByGodot
	fun find_stop() {
		finder?.stop()
	}

	@UsedByGodot
	fun find_running(): Boolean = finder?.isRunning() ?: false

	/**
	 * SHOW THE ROOM, or stop showing it. This forwards pixels that already
	 * exist; it can never open a camera, because frames only happen while a
	 * lane holds one through the broker.
	 */
	@UsedByGodot
	fun preview_set(on: Boolean) {
		ensureFinder().setPreview(on)
	}

	@UsedByGodot
	fun preview_on(): Boolean = finder?.previewing() ?: false

	/** (teach pipes) detection rate: 0 = every frame, > 0 = one per ms, < 0 = preview only. */
	@UsedByGodot
	fun detect_every(ms: Int) {
		ensureFinder().setDetectEvery(ms)
	}

	/**
	 * SHOW THE PERSON, or stop showing them — the FRONT lens, and the second
	 * half of `face_frame`'s gate. Forwards pixels that already exist; it can
	 * never open a camera, because there are no frames at all outside a window
	 * `BodySense` opened under consent.
	 */
	@UsedByGodot
	fun face_preview_set(on: Boolean) {
		facePreview = on
		if (!on) lastFaceFrameMs = 0L
	}

	@UsedByGodot
	fun face_preview_on(): Boolean = facePreview

	/**
	 * A SCREEN IS HOLDING THE WINDOW OPEN, BY NAME. Set from
	 * `BodySense.hold_open` / `release_open`, which is the only thing that knows
	 * the difference between a window somebody is watching and the ambient one
	 * that exists to notice a person walking in. See [faceHeld].
	 */
	@UsedByGodot
	fun face_hold(on: Boolean) {
		faceHeld = on
		if (!on) lastFaceFrameMs = 0L
	}

	@UsedByGodot
	fun face_held(): Boolean = faceHeld

	// ---------------------------------------------------- Phase 13: the body

	/**
	 * TURN THE POSE LANE ON OR OFF. Returns whether it is running afterwards,
	 * so a `false` from a call that asked for `true` reaches the seam above as
	 * an answer rather than as landmarks that never arrive.
	 *
	 * It does NOT open a camera and cannot: the lane reads frames the face
	 * window already produces, so switching it on between windows sets a flag
	 * and loads two graphs, and nothing is seen until the next window opens
	 * under consent. That ordering is the point — there is still exactly one
	 * thing in this plugin that binds the front lens.
	 */
	@UsedByGodot
	fun pose_set(on: Boolean): Boolean {
		if (!on) {
			pose?.enable(false)
			return false
		}
		return ensurePose()?.enable(true) ?: false
	}

	@UsedByGodot
	fun pose_on(): Boolean = pose?.isEnabled() ?: false

	/**
	 * (ixbody/9, b206) THE POSE RATE over the last whole second:
	 * `in=<frames> out=<bodies> ms_infer=<ms> delegate=<gpu|cpu|-> model=<full|lite|-> res=<w>x<h>`.
	 * pose_sense.gd prints it once a second as `hexy proof: pose_rate ...`.
	 */
	@UsedByGodot
	fun pose_rate(): String = pose?.rateLine()
		?: "in=0 out=0 ms_infer=0 delegate=- model=- res=0x0"

	/**
	 * NO-OP since 2026-09-23: the gesture recogniser is gone (a frozen verdict
	 * is never a vote). Kept so old GDScript callers do not fail the call.
	 */
	@UsedByGodot
	fun gesture_every(n: Int) {
		logRemovedOnce("gesture_every")
	}

	/** poses / hands / hand misses / dropped frames. The workshop prints it. */
	@UsedByGodot
	fun pose_stats(): String = pose?.stats() ?: "0/0/0/0"

	/**
	 * NO-OP since 2026-09-23: the recorded-take PoseLandmarker is gone. Answers
	 * `video_error("removed")` so a caller waiting on the bake is released.
	 */
	@UsedByGodot
	fun process_video(path: String) {
		logRemovedOnce("process_video")
		safeEmit("video_error", "removed")
	}

	/** NO-OP since 2026-09-23; nothing is ever baking. */
	@UsedByGodot
	fun video_running(): Boolean = false

	private val removedLogged = HashSet<String>()

	private fun logRemovedOnce(what: String) {
		if (removedLogged.add(what)) Log.i(TAG, "$what: removed 2026-09-23, no-op")
	}

	private fun ensurePose(): IxPose? {
		val act = activity ?: return null
		return pose ?: IxPose(act, analysisExecutor,
			onPose = { atNs, world, norm ->
				safeEmit("pose_seen", atNs, world, norm)
			},
			onHand = { side, lms -> safeEmit("hand_seen", side, lms) },
			onFault = { why -> safeEmit("body_fault", why) }).also { pose = it }
	}

	override fun onMainRequestPermissionsResult(
		requestCode: Int, permissions: Array<out String>?, grantResults: IntArray?
	) {
		if (permissions == null || grantResults == null) return
		for (i in permissions.indices) {
			if (permissions[i] != Manifest.permission.CAMERA) continue
			if (grantResults.getOrNull(i) == PackageManager.PERMISSION_GRANTED) {
				// bind() re-checks `wanted`, so a dialog answered after the
				// window it belonged to has closed simply does nothing and the
				// next window — thirty seconds later — is the first one that
				// actually sees anything. Better a lost window than a camera
				// opened outside one.
				if (pendingStart) {
					pendingStart = false
					activity?.runOnUiThread { bind() }
				}
				// The find lane may have been the one that asked. Both are told;
				// each checks whether it was waiting.
				finder?.onPermissionGranted()
			} else {
				pendingStart = false
				finder?.onPermissionDenied()
				// A denial is a state, not a crash — and it is a state the
				// person chose, so it is reported once and never retried.
				safeEmit("body_fault", "camera permission denied")
			}
		}
	}

	/**
	 * A trip to the home screen ends the window.
	 *
	 * CameraX would release the camera at pause anyway (the binding follows the
	 * Activity lifecycle), but doing it explicitly means `running` and the
	 * workshop's BODY line agree with the hardware instead of claiming a window
	 * that is no longer being sampled.
	 */
	override fun onMainPause() {
		if (running) {
			Log.i(TAG, "pause — closing the window")
			stop()
		}
		pauseFinder()
	}

	/**
	 * A TRIP TO THE HOME SCREEN ENDS A FIND TOO, and this matters more here than
	 * for the face window: a find has no budget and no cadence, so a back camera
	 * left running behind a home press would run until the app died. The seam
	 * above is told through `find_lens(false)`.
	 */
	private fun pauseFinder() {
		if (finder?.isRunning() == true) {
			Log.i(TAG, "pause — stopping the find")
			finder?.stop()
		}
	}

	override fun onMainDestroy() {
		stop()
		finder?.shutdown()
		finder = null
		// The pose graphs close on the analysis executor, so they are queued
		// BEFORE it is shut down — a shutdown() lets queued work finish, and
		// closing a live graph from this thread is the crash the executor exists
		// to prevent.
		pose?.shutdown()
		pose = null
		analysisExecutor.shutdown()
	}

	// ---------------------------------------------------------------- Camera

	private fun bind() {
		val act = activity ?: return
		if (running) return
		// The window may already have closed while we were being scheduled onto
		// the UI thread.
		if (!wanted) return
		if (!buildLandmarker()) return
		val future = ProcessCameraProvider.getInstance(act)
		future.addListener({
			try {
				val p = future.get()
				// THE CHECK THAT COST A DEVICE SESSION. See [wanted]: this
				// callback can be minutes late, and binding a camera nobody is
				// waiting for any more is how a 5% duty cycle becomes 100%.
				if (!wanted) {
					// NOTHING TO UNBIND, AND THEREFORE NOTHING UNBOUND. This
					// was `p.unbindAll()`, which on a late callback tore down
					// whatever the OTHER lane had bound in the meantime — and a
					// late callback is precisely when the other lane has had
					// time to bind something. This branch has not bound its own
					// analyzer yet, so letting go is simply not taking it.
					Log.i(TAG, "camera ready after the window closed — dropping it")
					closeLandmarker()
					return@addListener
				}
				provider = p
				val analysis = ImageAnalysis.Builder()
					// Latest frame only. The graph is the bottleneck and a
					// queued frame is a stale answer to "is somebody there".
					.setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
					// (b206) 640 x 480 asked for by name, never a sensor-sized frame; see ANALYSIS_SIZE
					.setResolutionSelector(ResolutionSelector.Builder()
						.setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY)
						.setResolutionStrategy(ResolutionStrategy(ANALYSIS_SIZE,
							ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER))
						.build())
					.setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
					// CameraX rotates in its own JNI helper; doing it here
					// allocated and threw away a full-frame bitmap per frame
					// (ixmirror measured 430 MB of native heap that way).
					.setOutputImageRotationEnabled(true)
					.build()
				analysis.setAnalyzer(analysisExecutor, ::analyze)
				faceAnalysis = analysis
				// NO `unbindAll` (Phase 11). It used to stand here, and with a
				// second lane in this plugin it would tear down an armed find's
				// back camera every time the face window opened.
				// NO PREVIEW USE CASE, deliberately. Nothing draws the camera,
				// so there is no surface a frame could be captured off and no
				// screenshot of this app can ever contain one.
				//
				// Godot's host activity is a FragmentActivity and therefore a
				// LifecycleOwner; the property is typed as a bare Activity, so
				// without the cast resolution falls through to an internal
				// overload.
				p.bindToLifecycle(act as LifecycleOwner,
					CameraSelector.DEFAULT_FRONT_CAMERA, analysis)
				running = true
				Log.i(TAG, "window open — front camera bound")
			} catch (t: Throwable) {
				Log.e(TAG, "camera bind failed", t)
				// STOP FIRST, THEN SAY SO — the order IxFinder already uses. A bind
				// that threw may still have left a use case attached and has
				// certainly left a landmarker open, and a window that reports a
				// fault while `running` and the graph stay behind is a window
				// nothing will ever close: the seam above hears a fault, gives up
				// on this window, and never calls the stop that would have tidied
				// it. So the lane is torn down before the sentence is emitted.
				stop()
				safeEmit("body_fault", "camera unavailable: ${t.javaClass.simpleName}")
			}
		}, ContextCompat.getMainExecutor(act))
	}

	/**
	 * CLOSE THE TASK, AND SAY SO TO EVERY FRAME ALREADY IN FLIGHT.
	 *
	 * The generation moves FIRST, inside the lock: a frame waiting on this very
	 * lock wakes, sees a number it does not recognise, and drops itself rather
	 * than reach for the object this function is about to free. Then it waits for
	 * the send already in the graph — for at most [CLOSE_WAIT_MS], and it closes
	 * whether or not the wait was rewarded, because this runs on the UI thread
	 * and a blocked UI thread takes every watchdog in the app down with it.
	 */
	private fun closeLandmarker() {
		val doomed: FaceLandmarker?
		synchronized(lock) {
			generation += 1
			doomed = landmarker
			landmarker = null
			val until = SystemClock.uptimeMillis() + CLOSE_WAIT_MS
			while (inFlight > 0) {
				val left = until - SystemClock.uptimeMillis()
				if (left <= 0L) {
					Log.w(TAG, "close: $inFlight send(s) still in flight after " +
						"${CLOSE_WAIT_MS}ms - closing anyway")
					break
				}
				try {
					(lock as Object).wait(left)
				} catch (_: InterruptedException) {
					Thread.currentThread().interrupt()
					break
				}
			}
		}
		try {
			doomed?.close()
		} catch (t: Throwable) {
			Log.w(TAG, "close", t)
		}
	}

	private fun buildLandmarker(): Boolean {
		val ctx = activity ?: return false
		synchronized(lock) {
			if (landmarker != null) return true
		}
		return try {
			val made = FaceLandmarker.createFromOptions(ctx,
				FaceLandmarker.FaceLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						// (gd6, build 754) from the APK itself, never the purgeable asset cache
						.setModelAssetBuffer(ModelAsset.buffer(ctx, MODEL))
						.build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					// One face. This sense answers "is my person here", not
					// "who else is in the room" — and a second face in the
					// frame is somebody who never consented to anything.
					.setNumFaces(1)
					.setMinFaceDetectionConfidence(MIN_DETECT)
					.setMinFacePresenceConfidence(MIN_DETECT)
					.setMinTrackingConfidence(MIN_DETECT)
					// The expression half of the whole feature. Safe to ask
					// FaceLandmarker for, unlike Holistic's optional outputs:
					// this task returns an Optional that is simply empty on a
					// frame with no face, rather than throwing out of the
					// packet reader and taking the frame with it.
					.setOutputFaceBlendshapes(true)
					// NOT asked for: the facial transformation matrix. Nothing
					// here uses head pose, and an output nobody reads is cost
					// paid out of the battery this whole design is protecting.
					.setOutputFacialTransformationMatrixes(false)
					.setResultListener { r, _ -> onResult(r) }
					// A GRAPH THAT FAULTS MID-STREAM MUST NOT LOOK LIKE AN EMPTY
					// ROOM. This used to be a Log.w and nothing else, which meant a
					// broken graph and a person who genuinely walked away produced
					// the same thing on the other side of this boundary: no
					// `face_seen`, ever. Silence is only allowed to mean one thing,
					// so the fault is said out loud in the sentence the seam above
					// already knows how to hear.
					.setErrorListener { e ->
						Log.w(TAG, "landmarker error", e)
						safeEmit("body_fault",
							"face graph: ${e.message ?: e.javaClass.simpleName}")
					}
					.build())
			// PUBLISHED UNDER THE LOCK, and only once it is fully built: a
			// half-constructed task visible to the analysis thread is the same
			// crash with a different stack.
			synchronized(lock) {
				landmarker = made
			}
			true
		} catch (t: Throwable) {
			Log.e(TAG, "landmarker build failed", t)
			safeEmit("body_fault", "model missing or unloadable: ${ModelAsset.why(t)}")
			false
		}
	}

	/**
	 * One camera frame. Most of them are closed unread — see ANALYZE_EVERY_MS.
	 *
	 * The bitmap is built, handed to the graph (which copies the pixels into
	 * its own native ImageFrame) and closed on the same line it was made. It is
	 * never stored, never queued, never returned, and never named by anything
	 * that leaves this class.
	 */
	private fun analyze(proxy: ImageProxy) {
		try {
			if (!running) return
			val now = SystemClock.uptimeMillis()
			// (b206, pose rate) THE FACE KEEPS ITS 150 MS; THE BODY DOES NOT WAIT FOR IT. With the
			// pose lane on, every camera frame is looked at and handed to whichever pose graph is
			// free (IxPose.wantsFrame), so the body rate is the graphs' own, not 1000/150 = 6.7.
			// A frame neither the face nor a free graph wants is closed unread, before any copy.
			val p = pose
			val poseOn = p != null && p.isEnabled()
			if (poseOn) p!!.noteFrame(proxy.width, proxy.height)
			val faceDue = now - lastAnalyzeMs >= ANALYZE_EVERY_MS
			val poseDue = poseOn && p!!.wantsFrame(now)
			if (!faceDue && !poseDue) return
			if (faceDue) lastAnalyzeMs = now
			val bitmap = proxy.toBitmap()
			// THE PICTURE RIDES THE FRAME THE GRAPH IS ALREADY HOLDING, and it
			// is taken BEFORE the graph is asked so a slow inference cannot
			// make the room lag the person in it. Its own clock, so the two
			// rates stay independent. Both gates, every frame — see
			// [facePreview] and [faceHeld]: the ambient duty cycle sends
			// nothing, ever.
			if (faceDue && facePreview && faceHeld && now - lastFaceFrameMs >= Preview.EVERY_MS) {
				lastFaceFrameMs = now
				val jpeg = Preview.jpeg(bitmap)
				if (jpeg != null) {
					// THE SOURCE FRAME'S SHAPE, not the JPEG's. [Preview.jpeg]
					// preserves the aspect exactly, and the aspect is the only
					// thing the two ints are for — the surface on the other
					// side letterboxes with them and reads the pixel count off
					// the decoded image. Sending the scaled numbers would say
					// something true and useless.
					safeEmit("face_frame", jpeg, bitmap.width, bitmap.height)
				}
			}
			val image: MPImage = BitmapImageBuilder(bitmap).build()
			ts = max(ts + 1, now)
			// WHEN THIS FRAME IS, on System.nanoTime — the rig's clock, read
			// here because this is the last place the frame and the present
			// tense are the same thing: the pose lane's result comes back
			// several frames later, on MediaPipe's own thread. `ts` above
			// cannot serve, being uptimeMillis forced strictly increasing for
			// LIVE_STREAM's sake, which makes it a graph ordinal and not an
			// instant. See IxPose.stampOf for why the clock is this one.
			val atNs = System.nanoTime()
			try {
				// THE GUARDED SNAPSHOT — and NOT a guarded send. The lock covers
				// "which landmarker, which generation, and mark me in flight",
				// which is a handful of instructions that cannot block. The send
				// itself happens with the lock RELEASED, because `detectAsync` can
				// block on a full graph queue and can re-enter this class through
				// its listener, and the UI thread waits on this same lock inside
				// [closeLandmarker]. See the note on [landmarker].
				var mark: FaceLandmarker? = null
				var gen = 0
				synchronized(lock) {
					mark = landmarker
					gen = generation
					if (mark != null) inFlight += 1
				}
				val lm = mark ?: return
				try {
					// A frame whose generation has moved on is dropped without a
					// word: it is a picture of a window nobody has open.
					if (faceDue && gen == generation) lm.detectAsync(image, ts)
				} catch (t: Throwable) {
					// A send into a task somebody closed underneath us is not worth
					// a sentence — the generation already said so.
					Log.w(TAG, "send", t)
				} finally {
					synchronized(lock) {
						inFlight -= 1
						(lock as Object).notifyAll()
					}
				}
				// PHASE 13 — THE SAME FRAME, HANDED ON. On THIS thread, which is
				// not a preference: a LIVE_STREAM task will not take frames from a
				// thread other than the one driving it, and ixmirror proved that
				// twice with the same SIGSEGV. It is not closed there — each graph
				// copies the pixels into its own native ImageFrame inside
				// detectAsync — so the frame that made it still closes it, below.
				//
				// A pose lane that is off is a lane that was never built, so on
				// every build nobody has asked for a body this is a null check and
				// nothing else.
				if (poseDue) p?.offer(image, ts, atNs)
			} finally {
				image.close()
			}
		} catch (t: Throwable) {
			Log.e(TAG, "analyze", t)
		} finally {
			proxy.close()
		}
	}

	private fun onResult(result: FaceLandmarkerResult) {
		if (!running) return
		seen++
		val shapes = result.faceBlendshapes()
		val face = if (shapes.isPresent) shapes.get().firstOrNull() else null
		if (result.faceLandmarks().isEmpty()) {
			maybeEmitGone()
			return
		}
		hits++
		var smile = 0f
		var surprise = 0f
		var blink = 0f
		face?.forEach { c ->
			val name = c.categoryName()
			val score = c.score()
			if (SMILE.contains(name)) smile = max(smile, score)
			if (SURPRISE.contains(name)) surprise = max(surprise, score)
			if (BLINK.contains(name)) blink = max(blink, score)
		}
		// Confidence is the window's hit rate so far, not a per-frame score —
		// see [seen]/[hits]. It rises through a window as evidence accumulates,
		// which is exactly what it claims to mean.
		val conf = hits.toFloat() / max(1, seen).toFloat()
		val reading = floatArrayOf(conf, smile, surprise, blink)
		lastSeen = reading
		val now = SystemClock.uptimeMillis()
		if (now - lastEmitMs < EMIT_EVERY_MS) return
		lastEmitMs = now
		safeEmit("face_seen", conf.toDouble(), smile.toDouble(),
			surprise.toDouble(), blink.toDouble())
	}

	/**
	 * "Nobody there" is a reading, and it is sent on the same keepalive the
	 * positive one is. A window that reported nothing at all would be
	 * indistinguishable from a window whose camera never bound, and this build
	 * expects "no face" to be the common, correct answer.
	 */
	private fun maybeEmitGone() {
		val now = SystemClock.uptimeMillis()
		if (now - lastEmitMs < EMIT_EVERY_MS) return
		lastEmitMs = now
		lastSeen = null
		safeEmit("face_gone")
	}
}
