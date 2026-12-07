package com.ix64.hexy.body

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.components.containers.Landmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarker
import com.google.mediapipe.tasks.vision.handlandmarker.HandLandmarkerResult
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executor

/**
 * THE POSE LANE — a body and two hands, as numbers.
 *
 * The second slice harvested out of ix64-avatar's `ixmirror`, and it is a
 * harvest rather than a rewrite: every constant, every option and every one of
 * the four ways this pipeline has taken a phone down is carried over verbatim
 * from `IxMirrorCapture.kt`, with the comments that record what each of them
 * cost. Nothing below was rediscovered here.
 *
 * WHAT CROSSES THIS BOUNDARY: `pose_seen(at_ns, FloatArray world, FloatArray
 * norm)` and `hand_seen(side, FloatArray)`.
 * Landmarks only; the frozen gesture recogniser and the recorded-take
 * PoseLandmarker were dropped on 2026-09-23 (a frozen verdict is never a
 * vote — the fly decides). No
 * bitmap, no buffer, no handle: the frames are built, inferred on and closed
 * by [IxBody.analyze], and the only
 * thing that outlives one is a flat array of coordinates.
 *
 * IT DOES NOT OWN A CAMERA, and that is the load-bearing arrangement rather
 * than a tidiness. [IxBody] binds the front lens under the face window's 5%
 * duty cycle and hands this class the MPImage it already built; there is no
 * second CameraX consumer, no second lifecycle, and no way for a pose to be
 * sampled during a second the face window is not already open. A lane that
 * could open its own camera would be a second place the consent switch has to
 * be right.
 *
 * OFF BY DEFAULT, and off means the graphs were never built: [enable] is what
 * loads 17 MB of model, and until GDScript calls it every method here is a
 * return. That is the honest shape for something this expensive — the pose and
 * hand graphs run on every frame, and nothing in
 * this build reads a landmark yet.
 *
 * NO MEANING IS MADE HERE. Every "what does this pose mean" question is a
 * decision for the seam above and it has deliberately not been answered here.
 */
internal class IxPose(
	private val ctx: Context,
	/**
	 * THE ONE THREAD, AND THE CRASH IT ANSWERS. Shared with [IxBody]'s analysis:
	 * a LIVE_STREAM task will not take frames from a thread other than the one
	 * driving it (ixmirror got SIGSEGV at 0x18 inside `recognizeAsync`, twice,
	 * identically, the first time a gesture frame was dispatched elsewhere), and
	 * a close QUEUED on the same single thread runs strictly after any frame
	 * already in flight and strictly before any frame after it — which is how
	 * the OTHER crash (SIGSEGV at 0x28 in `nativeCreateRgbaImage`, closed from
	 * Godot's thread mid-detect) stopped happening.
	 */
	private val analysisExecutor: Executor,
	private val onPose: (Long, FloatArray, FloatArray) -> Unit,
	private val onHand: (String, FloatArray) -> Unit,
	private val onFault: (String) -> Unit) {

	companion object {
		const val TAG = "IxPose"

		/**
		 * Bundled in the AAR's assets by the `fetchModel` Gradle task.
		 *
		 * (gd6, build 756) TWO GRAPHS, NOT HOLISTIC. tasks-vision 0.10.26's
		 * `HolisticLandmarkerOptions.convertToAnyProto` calls
		 * `Any$Builder.build()Lcom/google/protobuf/Any;`, a full-protobuf
		 * signature, while the artifact ships against protobuf-javalite 4.26.1,
		 * whose `Any$Builder` has only the erased
		 * `build()Lcom/google/protobuf/GeneratedMessageLite;`. So Holistic died
		 * with NoSuchMethodError at create() on every phone. 0.10.14 compiled it
		 * right, but its native library is 4 KB aligned and Play needs 16 KB.
		 * The Pose and Hand landmarkers of 0.10.26 carry no such call
		 * (tools/android/check_protobuf.py scans the APK for it).
		 */
		const val POSE_MODEL = "pose_landmarker_full.task"
		/**
		 * (b206, pose rate) THE CPU FALLBACK'S BODY MODEL. The full model is kept where the GPU
		 * runs it; on the CPU the lite one (same 33 landmarks, same API, about a third of the
		 * multiply-adds) keeps a mid-range phone near 12 poses a second. Absent from a build,
		 * the full one stands in.
		 */
		const val POSE_MODEL_LITE = "pose_landmarker_lite.task"
		const val HAND_MODEL = "hand_landmarker.task"
		/** Pose landmark indices of the two wrists, the anchors a hand is sided by. */
		const val L_WRIST = 15
		const val R_WRIST = 16
		/** Sampling rate for the dropped-frame warning. */
		const val DROP_LOG_EVERY = 300L

		/**
		 * (b206, pose rate) ONE FRAME IN EACH GRAPH AT A TIME. A frame is sent to a graph only
		 * when its last one has come back, so the graph always works on the LATEST camera frame
		 * instead of a queue of stale ones. A result that never comes (a dropped packet) frees
		 * the graph after this long.
		 */
		const val BUSY_STALE_MS = 400L
		/** GPU faults with no result yet before the lane rebuilds itself on the CPU. */
		const val GPU_FAULTS_TO_FALLBACK = 3L
		/** The window the `pose_rate` reading counts over. */
		const val RATE_WINDOW_MS = 1000L
		/**
		 * The crash guard: set before a GPU build, cleared by its first result or a clean
		 * shutdown. Found still set at the next build = the GPU build took the process down
		 * (a native fault no catch sees), and the lane stays on the CPU on this phone.
		 */
		const val PREFS = "ixbody_pose"
		const val KEY_GPU_PENDING = "gpu_pending"
		const val KEY_GPU_BAD = "gpu_bad"
		const val DELEGATE_GPU = "gpu"
		const val DELEGATE_CPU = "cpu"
		/**
		 * (b208) THE THREE WAYS THE TWO GRAPHS ARE PLACED, as "<body>+<hands>": never both on the
		 * GPU (the A22 with both there: body 145 ms, hands 210-290 ms, against 55 ms for the
		 * body alone). The body on the CPU is always the lite model.
		 */
		const val COMBO_BODY_GPU = "gpu+cpu"
		const val COMBO_HANDS_GPU = "cpu+gpu"
		const val COMBO_CPU = "cpu+cpu"
		/**
		 * (b210) THE LITE BODY ON THE GPU, never tried before: the A22's GPU body (full model)
		 * took 100-120 ms with a person in view; the lite model is about a third of its work.
		 * The id names the model; the proof line's delegate= says the devices only (model= says
		 * which body), so the line stays inside 120 characters.
		 */
		const val COMBO_BODY_GPU_LITE = "gpu-lite+cpu"
		val COMBOS = arrayOf(COMBO_BODY_GPU_LITE, COMBO_BODY_GPU, COMBO_HANDS_GPU, COMBO_CPU)
		/**
		 * (b210) A trial stage that has not seen [TRIAL_FRAMES] BODIES (frames a person was
		 * found in) within this long gives up: nothing is stored, the lane runs on the first
		 * placement, and the trial is tried again [TRIAL_RETRY_MS] later or at the next open.
		 * (71f9eda timed an empty room: no body, no landmark stage, numbers that meant nothing.)
		 */
		const val TRIAL_STAGE_MAX_MS = 20_000L
		const val TRIAL_RETRY_MS = 60_000L
		/**
		 * (b210) THE HANDS RUN ONLY WHILE THE ARMS MOVE: an elbow or a wrist moved this far (a
		 * fraction of the frame, above a still body's jitter) within [MOVED_HOLD_MS].
		 */
		const val MOVE_MIN = 0.008f
		const val MOVED_HOLD_MS = 500L
		/** (b210) how long a switched-off lane keeps its graphs for a quick return (a face change). */
		const val PARK_MS = 15_000L
		/**
		 * (b207/b208) the placement timed once on this phone. "_v2": b207's choice was timed
		 * with the hands idle and both graphs on one GPU, so it is not read again.
		 */
		const val KEY_CHOICE = "choice_v4"
		/** Bodies timed for each placement, after the first few (a GPU's warm-up is not its rate). */
		const val TRIAL_FRAMES = 30
		const val TRIAL_WARMUP = 5
		/**
		 * (b209) THE BODY RATE WINS. A placement is judged by its body alone; its hands only
		 * have to answer within this (one look a second still holds a thumbs-up or a fist).
		 * The b208 rule (hands within 250 ms) threw out the A22's gpu+cpu, the one placement
		 * whose body reaches 10-13 a second, for hands at 660 ms.
		 */
		const val TRIAL_HAND_MAX_MS = 1000.0
		/** (b208) the hands at most every this many ms: 4 looks a second hold a shape. */
		const val HAND_EVERY_MS = 250L
		/**
		 * (b209) HANDS ON THE CPU REST AS LONG AS THEY WORKED: after a hand result the next hand
		 * frame waits at least the time the last one took, so the hand graph holds the CPU at
		 * most half the time and the camera, Godot and the GPU body's driver keep the rest
		 * (the A22: CPU hands at 660 ms back to back starved everything else).
		 */
		const val HAND_REST_SHARE = 1.0
		/** A wrist seen this recently (or no body this long) lets the hands run. */
		const val WRIST_HOLD_MS = 1000L
		/** A wrist's image visibility from this up counts as seen. */
		const val WRIST_SEEN = 0.5f
		/** Pose landmark indices of the hips: a wrist above them is in the body's upper half. */
		const val L_ELBOW = 13
		const val R_ELBOW = 14
		const val L_HIP = 23
		const val R_HIP = 24
		/** How far below the hips' line (in frame fractions) a wrist still counts as up. */
		const val WRIST_BELOW_HIPS = 0.05f
	}

	// ------------------------------------------------------------- Live lane

	/**
	 * The graphs, and the discipline the field crash left behind: nulled from
	 * whichever thread stops the lane so a later frame skips them, CLOSED on
	 * [analysisExecutor] so a frame already in flight finishes against an open
	 * task. See the note on that parameter for both stacks.
	 */
	@Volatile private var pose: PoseLandmarker? = null
	@Volatile private var hands: HandLandmarker? = null

	/**
	 * The last pose's two wrists in image space (lx, ly, rx, ry), or null. A
	 * hand from the hand graph takes the side of the nearer wrist: the body
	 * says which hand is which, so the mirror question never arises.
	 */
	@Volatile private var wrists: FloatArray? = null

	/** ON only once GDScript asks. See the class note: off means never built. */
	@Volatile private var enabled = false

	/**
	 * THE FRAME'S OWN INSTANT, HELD UNTIL ITS RESULT COMES BACK — keyed by the
	 * graph timestamp [offer] was handed, which is what the result carries home
	 * in `timestampMs()`.
	 *
	 * A map rather than a field because Holistic is LIVE_STREAM: the result for
	 * a frame arrives on MediaPipe's own thread, some frames later, and a single
	 * `lastStamp` would hand every pose the instant of whichever frame the
	 * ANALYSER had reached — a stamp off by however deep the graph's queue was.
	 * The whole point of this number is that it is not that.
	 *
	 * It stays small on its own: [onResult] takes its entry out and drops every
	 * older one with it, so the only entries that ever sit here are the frames
	 * still in the graph, plus the ones the graph dropped, which the next
	 * result's prune removes.
	 */
	private val stamps = ConcurrentHashMap<Long, Long>()
	/** (b206) uptimeMillis each body frame went into the graph, by graph timestamp: ms_infer. */
	private val sentAt = ConcurrentHashMap<Long, Long>()
	/** (b207) the same for the hand graph: ms_hand. */
	private val handSentAt = ConcurrentHashMap<Long, Long>()

	private var poseFrames = 0L
	private var handFrames = 0L
	private var handMisses = 0L
	private var dropped = 0L

	// ------------------------------------------------- (b206) rate and delegate

	/** Which delegate and which body model the graphs were built with ("" before a build). */
	@Volatile private var delegate = ""
	@Volatile private var model = ""
	/** uptimeMillis a frame went into each graph, 0 = the graph is free. */
	@Volatile private var poseBusySince = 0L
	@Volatile private var handBusySince = 0L
	/** Results so far on this build, and GPU faults before the first one. */
	@Volatile private var results = 0L
	@Volatile private var gpuFaults = 0L
	@Volatile private var lastWhy = ""
	/**
	 * (b207) THE BUILD'S OWN NUMBER. Every listener carries the number of the build that made
	 * it, so a result from a graph that a trial or a fallback has just replaced is dropped
	 * instead of being counted against the new one.
	 */
	@Volatile private var buildGen = 0
	private val prefs by lazy { ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE) }
	private val rate = Rate()

	/**
	 * (b207/b208) THE PER-PHONE PLACEMENT, TIMED UNDER REAL LOAD. With no choice stored, the
	 * lane runs [TRIAL_FRAMES] bodies on each placement in [COMBOS] with the hands running at
	 * their real cadence the whole time (the b207 trial timed the body with the hands idle,
	 * and its 55 ms became 145 ms in use), and keeps the placement with the fastest body whose
	 * hands still answer in [TRIAL_HAND_MAX_MS]. trialStage = 1 + the index in [COMBOS]
	 * being timed, 0 = no trial.
	 */
	@Volatile private var trialStage = 0
	/**
	 * (b209) THE TRIAL'S OWN NUMBER, moved by every start and every stop: a stage's verdict
	 * queued just before the lane went off (a swipe off Live) carries the old number and is
	 * dropped, so a cut-short stage never records a partial result. A trial cut short starts
	 * over from the first placement the next time the lane opens (no choice is stored yet).
	 */
	@Volatile private var trialEpoch = 0
	/** (b209) uptimeMillis before which the CPU hands rest; see HAND_REST_SHARE. */
	@Volatile private var handRestUntil = 0L
	private val trialCost = DoubleArray(COMBOS.size) { Double.MAX_VALUE }
	/** (b210) uptimeMillis the stage being timed began, and when an abandoned trial may rerun. */
	@Volatile private var trialStageStartMs = 0L
	@Volatile private var trialRetryAtMs = 0L
	/** (b210) the arms' last points (elbows, wrists: x, y) and when they last moved. */
	@Volatile private var lastArms: FloatArray? = null
	@Volatile private var movedMs = 0L
	private val trial = Trial()

	private class Trial {
		private var poseMs = 0L
		private var poseN = 0
		private var handMs = 0L
		private var handN = 0
		private var skipped = 0
		@Synchronized fun reset() { poseMs = 0L; poseN = 0; handMs = 0L; handN = 0; skipped = 0 }
		/** A body's time; true once [TRIAL_FRAMES] have been counted (after [TRIAL_WARMUP]). */
		@Synchronized fun pose(ms: Long): Boolean {
			if (skipped < TRIAL_WARMUP) { skipped++; return false }
			poseMs += ms; poseN++
			return poseN >= TRIAL_FRAMES
		}
		@Synchronized fun hand(ms: Long) { if (skipped >= TRIAL_WARMUP) { handMs += ms; handN++ } }
		@Synchronized fun bodyMs(): Double = if (poseN > 0) poseMs.toDouble() / poseN else Double.MAX_VALUE
		@Synchronized fun handMs(): Double = if (handN > 0) handMs.toDouble() / handN else 0.0
	}

	/**
	 * THE ONE-SECOND COUNT behind `hexy proof: pose_rate`, enough to tell the limits apart:
	 * camera frames that reached the analyser while the lane was on (in: the camera's own
	 * rate), bodies that came out (out), the mean time a body frame spent in its graph
	 * (ms_infer) and a hand frame in its graph (ms_hand), hand results (hands), and the mean
	 * time the analysis thread spent handing one frame to the graphs (ms_send: graphs that
	 * block the sender run in series). Written from the analysis thread and MediaPipe's
	 * result threads, read from Godot's: every touch is synchronised.
	 */
	private class Rate {
		private var start = 0L
		private var inN = 0
		private var outN = 0
		private var msSum = 0L
		private var msN = 0
		private var handSum = 0L
		private var handN = 0
		private var sendSum = 0L
		private var sendN = 0
		private var w = 0
		private var h = 0
		private var last = IntArray(LAST_N)

		@Synchronized fun frame(now: Long, fw: Int, fh: Int) { roll(now); inN++; w = fw; h = fh }
		@Synchronized fun out(now: Long) { roll(now); outN++ }
		@Synchronized fun infer(now: Long, ms: Long) { roll(now); msSum += ms; msN++ }
		@Synchronized fun hand(now: Long, ms: Long) { roll(now); handSum += ms; handN++ }
		@Synchronized fun send(now: Long, ms: Long) { roll(now); sendSum += ms; sendN++ }
		@Synchronized fun snapshot(now: Long): IntArray { roll(now); return last.copyOf() }
		@Synchronized fun reset() {
			start = 0L; zero(); last = IntArray(LAST_N); last[3] = w; last[4] = h
		}

		private fun zero() {
			inN = 0; outN = 0; msSum = 0L; msN = 0; handSum = 0L; handN = 0; sendSum = 0L; sendN = 0
		}

		private fun roll(now: Long) {
			if (start == 0L) { start = now; return }
			val span = now - start
			if (span < RATE_WINDOW_MS) return
			// per second over the window that closed; a gap longer than two windows reads as zero
			val f = if (span > 2 * RATE_WINDOW_MS) 0.0 else 1000.0 / span.toDouble()
			fun mean(sum: Long, n: Int): Int = if (n > 0 && f > 0.0) (sum / n).toInt() else 0
			last = intArrayOf((inN * f).toInt(), (outN * f).toInt(), mean(msSum, msN), w, h,
				mean(handSum, handN), (handN * f).toInt(), mean(sendSum, sendN))
			start = now
			zero()
		}

		companion object { const val LAST_N = 8 }
	}

	/**
	 * `in=<n> out=<n> ms_infer=<n> delegate=<gpu|cpu|-> model=<full|lite|-> res=<w>x<h>
	 * ms_hand=<n> hands=<n>` over the last whole second; the delegate is the placement
	 * "<body>+<hands>" and carries `~` while the per-phone timing runs. (b208) ms_send (2-4 ms
	 * on the A22: the handoff is not the limit) is still counted but no longer said, so the
	 * whole line fits the proof line's 120 characters. GDScript (pose_sense.gd) prints it as the
	 * proof line, with its own `got=` beside it.
	 */
	fun rateLine(): String {
		val r = rate.snapshot(SystemClock.uptimeMillis())
		val d = delegate.replace("-lite", "").ifEmpty { "-" } + if (trialStage != 0) "~" else ""
		return "in=${r[0]} out=${r[1]} ms_infer=${r[2]} delegate=$d " +
			"model=${model.ifEmpty { "-" }} res=${r[3]}x${r[4]} ms_hand=${r[5]} hands=${r[6]}"
	}

	/** A camera frame reached the analyser while the lane is on (counted whether or not it is sent). */
	fun noteFrame(w: Int, h: Int) {
		if (enabled) rate.frame(SystemClock.uptimeMillis(), w, h)
	}

	/** Whether either graph would take a frame now: free, or its last frame is lost. */
	fun wantsFrame(now: Long): Boolean =
		enabled && (free(poseBusySince, now) || (handsWanted(now) && free(handBusySince, now)))

	private fun free(since: Long, now: Long): Boolean = since == 0L || now - since >= BUSY_STALE_MS

	/** uptimeMillis the hand graph was last sent a frame, and of the last body with a wrist seen. */
	@Volatile private var handSentMs = 0L
	@Volatile private var wristSeenMs = 0L
	@Volatile private var poseSeenMs = 0L

	/**
	 * (b207/b208) THE HANDS RUN ONLY WHEN A HAND SHAPE IS POSSIBLE, at most every
	 * [HAND_EVERY_MS] (4 looks a second hold a thumbs-up or a fist): a wrist seen in the
	 * body's upper half within [WRIST_HOLD_MS], or no body at all lately (a hand held close to
	 * the lens fills the frame without one). While a placement is timed they run at that
	 * cadence whatever the wrists do, so the trial pays what use will pay.
	 */
	private fun handsWanted(now: Long): Boolean {
		if (now - handSentMs < HAND_EVERY_MS) return false
		if (now < handRestUntil) return false
		if (trialStage != 0) return true
		// (b210) a wrist above the hips AND the arms moving in the last half second; else no
		// hand inference at all (no more "no body lately": an empty room ran the hands)
		return now - wristSeenMs < WRIST_HOLD_MS && now - movedMs < MOVED_HOLD_MS
	}

	private fun usesGpu(combo: String): Boolean = combo.contains(DELEGATE_GPU)

	fun isEnabled(): Boolean = enabled

	/**
	 * Turns the lane on, building the two graphs, or off, closing them.
	 *
	 * Returns whether the lane is running afterwards. `false` from a call that
	 * asked for `true` means the models would not load, and the seam above must
	 * hear that rather than sit waiting for landmarks that are never coming —
	 * the rule IxFinder's armed/not-armed answer already lives by.
	 */
	fun enable(on: Boolean): Boolean {
		if (on == enabled) return enabled
		if (!on) {
			enabled = false
			park()
			Log.i(TAG, "pose lane off (graphs kept ${PARK_MS / 1000}s)")
			return false
		}
		// (b210) BACK WITHIN [PARK_MS] ON A STORED PLACEMENT: the parked graphs go straight
		// back to work. Live -> Teach used to close and rebuild them (a GPU graph's first frames
		// are its slowest), which is why Teach's match opened at 2.6-3.9 fps and rose later.
		if (parked && pose != null && hands != null && storedChoice() in COMBOS) {
			parked = false
			parkGen++
			rate.reset()
			enabled = true
			Log.i(TAG, "pose lane on — parked graphs reused, delegate=$delegate model=$model")
			return true
		}
		if (parked) {
			parked = false
			parkGen++
			shutdown()
		}
		if (!build()) return false
		enabled = true
		Log.i(TAG, "pose lane on — pose + hands, delegate=$delegate model=$model trial=$trialStage")
		return true
	}

	/** (b210) the graphs are built but the lane is off; they close [PARK_MS] after unless reused. */
	@Volatile private var parked = false
	@Volatile private var parkGen = 0
	private val mainHandler by lazy { Handler(Looper.getMainLooper()) }

	private fun storedChoice(): String = try { prefs.getString(KEY_CHOICE, "") ?: "" } catch (_: Throwable) { "" }

	/**
	 * (b210) THE LANE IS OFF, THE GRAPHS STAY WARM A MOMENT. Every reading a stopped lane held
	 * is forgotten and a trial in progress is dropped (as [shutdown] does), but the two graphs
	 * live on for [PARK_MS], so a face change (Live -> Teach) reuses them instead of paying a
	 * rebuild and a GPU warm-up. No frame reaches them: [offer] returns while the lane is off.
	 */
	private fun park() {
		parked = true
		val g = ++parkGen
		wrists = null
		poseBusySince = 0L
		handBusySince = 0L
		sentAt.clear()
		handSentAt.clear()
		stamps.clear()
		trialStage = 0
		trialEpoch++
		trialRetryAtMs = 0L
		handRestUntil = 0L
		lastArms = null
		movedMs = 0L
		try {
			mainHandler.postDelayed({
				if (parkGen == g && parked && !enabled) {
					parked = false
					shutdown()
					Log.i(TAG, "pose graphs closed after ${PARK_MS / 1000}s parked")
				}
			}, PARK_MS)
		} catch (t: Throwable) {
			parked = false
			shutdown()
		}
	}

	/** Frames a pose was found in, hands emitted, hands missed, frames dropped. */
	fun stats(): String = "$poseFrames/$handFrames/$handMisses/$dropped"

	/**
	 * (b206/b207/b208) THE GRAPHS, PLACED THE WAY THAT IS FASTEST ON THIS PHONE.
	 *
	 * The stored placement when there is one. With none, each placement in [COMBOS] is timed
	 * in turn (see [trialStage]). A placement with a GPU graph that will not build falls
	 * through to the next on the spot; one that took the process down last time (the crash
	 * guard, [KEY_GPU_PENDING]) means no GPU again on this phone.
	 */
	private fun build(): Boolean {
		val gpuOk = try {
			if (prefs.getBoolean(KEY_GPU_PENDING, false)) {
				Log.w(TAG, "the last GPU build never answered — this phone stays on the CPU")
				prefs.edit().putBoolean(KEY_GPU_BAD, true).putBoolean(KEY_GPU_PENDING, false).commit()
			}
			!prefs.getBoolean(KEY_GPU_BAD, false)
		} catch (t: Throwable) { false }
		val choice = try { prefs.getString(KEY_CHOICE, "") ?: "" } catch (_: Throwable) { "" }
		trialStage = 0
		if (!gpuOk) {
			if (buildOn(COMBO_CPU)) return true
		} else if (choice in COMBOS) {
			if (buildGuarded(choice)) return true
			if (choice != COMBO_CPU && buildOn(COMBO_CPU)) return true
		} else {
			for (i in trialCost.indices) trialCost[i] = Double.MAX_VALUE
			for (i in COMBOS.indices) {
				if (buildGuarded(COMBOS[i])) {
					startTrial(i + 1)
					return true
				}
			}
		}
		onFault("pose model missing or unloadable: $lastWhy")
		return false
	}

	/** [buildOn] behind the crash guard when the placement has a GPU graph. */
	private fun buildGuarded(combo: String): Boolean {
		if (!usesGpu(combo)) return buildOn(combo)
		try { prefs.edit().putBoolean(KEY_GPU_PENDING, true).commit() } catch (_: Throwable) {}
		if (buildOn(combo)) return true
		try { prefs.edit().putBoolean(KEY_GPU_PENDING, false).commit() } catch (_: Throwable) {}
		return false
	}

	private fun startTrial(stage: Int) {
		trialEpoch++
		trialStageStartMs = SystemClock.uptimeMillis()
		trial.reset()
		trialStage = stage
		Log.i(TAG, "pose trial: timing ${COMBOS[stage - 1]} (body+hands) over $TRIAL_FRAMES bodies, hands every ${HAND_EVERY_MS}ms")
	}

	/**
	 * (b208) A placement has its [TRIAL_FRAMES] bodies: note its cost, move to the next one,
	 * and after the last keep the fastest, store it for this phone and rebuild on it. On the
	 * analysis thread, the one that sends frames.
	 */
	private fun trialStep(stage: Int) {
		val epoch = trialEpoch
		val body = trial.bodyMs()
		val hand = trial.handMs()
		analysisExecutor.execute {
			if (!enabled || trialStage != stage || trialEpoch != epoch) return@execute
			val i = stage - 1
			// the body rate wins; hands slower than one look a second lose the placement
			trialCost[i] = if (hand > TRIAL_HAND_MAX_MS) Double.MAX_VALUE / 2 else body
			Log.i(TAG, "pose trial: ${COMBOS[i]} body ${"%.1f".format(body)} ms, hands ${"%.1f".format(hand)} ms")
			// no stage while the graphs change: a stale count must not end the next stage
			trialStage = 0
			var next = i + 1
			while (next < COMBOS.size) {
				if (rebuild(COMBOS[next], false)) {
					startTrial(next + 1)
					return@execute
				}
				next++
			}
			trialStage = 0
			var best = COMBOS.size - 1
			for (k in trialCost.indices) if (trialCost[k] < trialCost[best]) best = k
			val pick = COMBOS[best]
			Log.i(TAG, "pose trial: keeping $pick (${trialCost.joinToString { "%.1f".format(it) }})")
			try { prefs.edit().putString(KEY_CHOICE, pick).commit() } catch (_: Throwable) {}
			if (pick != delegate || pose == null) rebuild(pick, true)
		}
	}

	/**
	 * (b210) NOT ENOUGH BODIES IN [TRIAL_STAGE_MAX_MS]: no verdict, nothing stored. The lane
	 * runs on the first placement and the trial is tried again [TRIAL_RETRY_MS] later (see
	 * [maybeRetryTrial]) or at the next open.
	 */
	private fun abandonTrial(stage: Int) {
		val epoch = trialEpoch
		analysisExecutor.execute {
			if (!enabled || trialStage != stage || trialEpoch != epoch) return@execute
			trialStage = 0
			trialEpoch++
			trialRetryAtMs = SystemClock.uptimeMillis() + TRIAL_RETRY_MS
			Log.i(TAG, "pose trial: too few bodies in ${TRIAL_STAGE_MAX_MS / 1000}s on ${COMBOS[stage - 1]} — no choice stored, retry in ${TRIAL_RETRY_MS / 1000}s")
			if (delegate != COMBOS[0] || pose == null) rebuild(COMBOS[0], true)
		}
	}

	/** (b210) On the analysis thread, per frame: an abandoned trial reruns when its wait is up. */
	private fun maybeRetryTrial(now: Long) {
		if (trialStage != 0 || trialRetryAtMs == 0L || now < trialRetryAtMs) return
		trialRetryAtMs = 0L
		val choice = try { prefs.getString(KEY_CHOICE, "") ?: "" } catch (_: Throwable) { "" }
		if (choice in COMBOS) return
		for (i in trialCost.indices) trialCost[i] = Double.MAX_VALUE
		for (i in COMBOS.indices) {
			if (rebuild(COMBOS[i], false)) {
				startTrial(i + 1)
				return
			}
		}
		rebuild(COMBO_CPU, true)
	}

	/**
	 * Closes the graphs and builds them as `combo`, on the analysis thread. `orCpu`: when it
	 * will not build, fall back to [COMBO_CPU]; the lane is off only when nothing builds.
	 */
	private fun rebuild(combo: String, orCpu: Boolean): Boolean {
		closeNow()
		stamps.clear()
		sentAt.clear()
		handSentAt.clear()
		if (buildGuarded(combo)) return true
		if (orCpu) {
			if (combo != COMBO_CPU && buildOn(COMBO_CPU)) return true
			enabled = false
			onFault("pose model missing or unloadable: $lastWhy")
		}
		return false
	}

	private fun hasAsset(name: String): Boolean = try {
		ctx.assets.open(name).use { true }
	} catch (_: Throwable) { false }

	/**
	 * Builds the two graphs as `combo` ("<body>+<hands>", see [COMBOS]); false (and both
	 * closed) when either will not build. The body on the CPU is the lite model.
	 */
	private fun buildOn(combo: String): Boolean {
		val bodyGpu = combo.startsWith(DELEGATE_GPU)
		val handGpu = combo.endsWith(DELEGATE_GPU)
		// the body is full only as plain "gpu"; "gpu-lite" and "cpu" run the lite model
		val wantLite = combo.substringBefore("+") != DELEGATE_GPU
		val bodyModel = if (wantLite && hasAsset(POSE_MODEL_LITE)) POSE_MODEL_LITE else POSE_MODEL
		val gen = ++buildGen
		return try {
			results = 0L
			gpuFaults = 0L
			poseBusySince = 0L
			handBusySince = 0L
			handRestUntil = 0L
			pose = PoseLandmarker.createFromOptions(ctx,
				PoseLandmarker.PoseLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						// (gd6, build 754) from the APK itself, never the purgeable asset cache
						.setModelAssetBuffer(ModelAsset.buffer(ctx, bodyModel))
						.setDelegate(if (bodyGpu) Delegate.GPU else Delegate.CPU).build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					.setNumPoses(1)
					// THE PERSON MASK IS OFF. Under Holistic an empty mask packet
					// was a native CHECK (SIGABRT in nativeGetImageWidth, ixmirror
					// 2026-08-11); landmarks and nothing else stays the rule.
					.setOutputSegmentationMasks(false)
					.setResultListener { r, _ -> if (gen == buildGen) onPoseResult(r) }
					.setErrorListener { e -> if (gen == buildGen) onGraphError("pose", e) }
					.build())
			hands = HandLandmarker.createFromOptions(ctx,
				HandLandmarker.HandLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						.setModelAssetBuffer(ModelAsset.buffer(ctx, HAND_MODEL))
						.setDelegate(if (handGpu) Delegate.GPU else Delegate.CPU).build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					.setNumHands(2)
					.setResultListener { r, _ -> if (gen == buildGen) onHandResult(r) }
					.setErrorListener { e -> if (gen == buildGen) onGraphError("hand", e) }
					.build())
			delegate = combo
			model = if (bodyModel == POSE_MODEL_LITE) "lite" else "full"
			rate.reset()
			true
		} catch (t: Throwable) {
			Log.e(TAG, "pose graphs failed to build as $combo", t)
			lastWhy = ModelAsset.why(t)
			closeNow()
			false
		}
	}

	/** Closes the graphs, on this thread (the analysis thread, or a build that never sent). */
	private fun closeNow() {
		val p = pose; pose = null
		val h = hands; hands = null
		try { p?.close() } catch (_: Throwable) {}
		try { h?.close() } catch (_: Throwable) {}
	}

	/**
	 * (b206) A GPU GRAPH FAULTED BEFORE IT EVER ANSWERED: rebuild all on the CPU, on the
	 * analysis thread (the one that sends frames, so no frame is in a graph being closed), and
	 * remember it on this phone.
	 */
	private fun fallBackToCpu() {
		analysisExecutor.execute {
			if (!enabled || !usesGpu(delegate)) return@execute
			Log.w(TAG, "GPU graph faults with no result — rebuilding on the CPU")
			try {
				prefs.edit().putBoolean(KEY_GPU_BAD, true).putBoolean(KEY_GPU_PENDING, false).commit()
			} catch (_: Throwable) {}
			trialStage = 0
			rebuild(COMBO_CPU, true)
		}
	}

	/**
	 * One frame, already built and owned by the caller.
	 *
	 * Called from [IxBody.analyze] on the analysis thread and nowhere else — see
	 * [analysisExecutor] for why that is not a preference. The image is NOT
	 * closed here: each task copies the pixels into its own native ImageFrame
	 * inside `detectAsync`, and the wrapper belongs to the frame that made it.
	 *
	 * `atNs` is WHEN THIS FRAME WAS, on [System.nanoTime] — the one clock every
	 * synchronised thing in this app is on. It is carried alongside `ts` rather
	 * than derived from it because `ts` is a GRAPH timestamp: monotonic, in
	 * milliseconds, forced strictly increasing for LIVE_STREAM's sake, and on
	 * `uptimeMillis`, which is a fourth base that stops in deep sleep. See the
	 * note on [stamps] for why it cannot simply be read again at the result.
	 */
	fun offer(image: MPImage, ts: Long, atNs: Long) {
		if (!enabled) return
		maybeRetryTrial(SystemClock.uptimeMillis())
		try {
			// (b206) each graph takes the frame only when its last one is back; see BUSY_STALE_MS
			val now = SystemClock.uptimeMillis()
			val t0 = SystemClock.elapsedRealtimeNanos()
			val p = pose
			if (p != null && free(poseBusySince, now)) {
				stamps[ts] = atNs
				sentAt[ts] = now
				poseBusySince = now
				p.detectAsync(image, ts)
			}
			// (b208) the hands never take a frame the body is waiting for: the body is sent first,
			// and the hands only at their own cadence (see handsWanted)
			val h = hands
			if (h != null && free(handBusySince, now) && handsWanted(now)) {
				handBusySince = now
				handSentMs = now
				handSentAt[ts] = now
				h.detectAsync(image, ts)
			}
			rate.send(now, (SystemClock.elapsedRealtimeNanos() - t0) / 1_000_000L)
		} catch (t: Throwable) {
			// A send into a task somebody closed underneath us is not worth a
			// sentence; the null-then-close-on-this-thread order already said so.
			Log.w(TAG, "send", t)
		}
	}

	/** Closes both graphs. Safe from any thread; see [analysisExecutor]. */
	fun shutdown() {
		parked = false
		parkGen++
		val p = pose; pose = null
		val h = hands; hands = null
		wrists = null
		poseBusySince = 0L
		handBusySince = 0L
		sentAt.clear()
		handSentAt.clear()
		// A trial cut short is no verdict: the next time the lane opens it starts again, and a
		// verdict already queued is dropped (see trialEpoch).
		trialStage = 0
		trialEpoch++
		trialRetryAtMs = 0L
		handRestUntil = 0L
		lastArms = null
		movedMs = 0L
		// A clean stop is not a GPU crash: the guard is cleared here as well as by a result.
		if (usesGpu(delegate) && results == 0L) {
			try { prefs.edit().putBoolean(KEY_GPU_PENDING, false).apply() } catch (_: Throwable) {}
		}
		// A lane that stopped has no frames in flight to stamp. Anything left
		// here belongs to a graph nobody is going to hear from again.
		stamps.clear()
		if (p == null && h == null) return
		analysisExecutor.execute {
			try { p?.close() } catch (t: Throwable) { Log.w(TAG, "pose close", t) }
			try { h?.close() } catch (t: Throwable) { Log.w(TAG, "hand close", t) }
		}
	}

	// ----------------------------------------------------------------- Results

	private fun onPoseResult(result: PoseLandmarkerResult) {
		poseBusySince = 0L
		if (!enabled) return
		val now = SystemClock.uptimeMillis()
		val ms = result.timestampMs()
		val sent = sentAt.remove(ms)
		sentAt.keys.removeAll { it < ms }
		if (sent != null) rate.infer(now, now - sent)
		if (results++ == 0L && usesGpu(delegate)) {
			// the GPU answered: the crash guard comes down on this phone
			try { prefs.edit().putBoolean(KEY_GPU_PENDING, false).apply() } catch (_: Throwable) {}
		}
		val found = emitPose(result)
		if (found) {
			poseSeenMs = now
			rate.out(now)
		}
		// (b210) THE TRIAL COUNTS ONLY FRAMES A BODY WAS FOUND IN: an empty room skips the
		// landmark stage and times nothing a person will cost
		val stage = trialStage
		if (stage != 0) {
			if (found && sent != null && trial.pose(now - sent)) trialStep(stage)
			else if (now - trialStageStartMs > TRIAL_STAGE_MAX_MS) abandonTrial(stage)
		}
	}

	/**
	 * Each found hand takes a side: the pose wrist it is nearer to (two hands
	 * take the pairing with the smaller total distance); with no pose yet, the
	 * model's own handedness label. A side with no hand is a miss.
	 */
	private fun onHandResult(result: HandLandmarkerResult) {
		handBusySince = 0L
		if (!enabled) return
		val now = SystemClock.uptimeMillis()
		val hts = result.timestampMs()
		val sent = handSentAt.remove(hts)
		handSentAt.keys.removeAll { it < hts }
		if (sent != null) {
			rate.hand(now, now - sent)
			if (delegate.endsWith(DELEGATE_CPU)) handRestUntil = now + ((now - sent) * HAND_REST_SHARE).toLong()
			if (trialStage != 0) trial.hand(now - sent)
		}
		val img = result.landmarks()
		val world = result.worldLandmarks()
		val n = minOf(img.size, world.size, 2)
		val sides = arrayOfNulls<String>(n)
		val w = wrists
		if (w != null && n > 0) {
			fun d(h: Int, side: Int): Float {
				val p = img[h].firstOrNull() ?: return Float.MAX_VALUE
				val dx = p.x() - w[side * 2]
				val dy = p.y() - w[side * 2 + 1]
				return dx * dx + dy * dy
			}
			if (n == 1) sides[0] = if (d(0, 0) <= d(0, 1)) "left" else "right"
			else if (d(0, 0) + d(1, 1) <= d(0, 1) + d(1, 0)) { sides[0] = "left"; sides[1] = "right" }
			else { sides[0] = "right"; sides[1] = "left" }
		} else {
			val hd = result.handedness()
			for (i in 0 until n) sides[i] = hd.getOrNull(i)?.firstOrNull()?.categoryName()?.lowercase()
		}
		var sawL = false
		var sawR = false
		for (i in 0 until n) {
			when (sides[i]) {
				"left" -> { if (sawL) continue; sawL = true }
				"right" -> { if (sawR) continue; sawR = true }
				else -> continue
			}
			emitHand(sides[i]!!, world[i])
		}
		if (!sawL) handMisses++
		if (!sawR) handMisses++
	}

	/**
	 * WHEN THE FRAME THIS RESULT CAME OUT OF WAS, on [System.nanoTime].
	 *
	 * ── WHICH CLOCK, AND WHY IT IS NOT THE OBVIOUS ONE ──────────────────────
	 *
	 * `System.nanoTime` = CLOCK_MONOTONIC, the base `IxVoice.chirp_now_nanos`
	 * and `IxCap.cap_now_nanos` are pinned to and therefore the base
	 * `chirp_sense.now_nanos` reads. NOT `SystemClock.elapsedRealtimeNanos`.
	 * The two are both "nanoseconds since boot" and differ by exactly how long
	 * that handset has slept since it was last rebooted, which is why the wrong
	 * one reads as the right one in every comment that ever claimed it — and
	 * this app has now paid for that reading twice, in Phase 18f and again in
	 * field round 5, the second time by 3.98 days. [IxCap]'s class header
	 * carries the measurement. A pose stamp that could not be subtracted from a
	 * chirp arrival would be a number with no use, so it is minted on the one
	 * clock the rig already agrees on.
	 *
	 * `0` is "this lane never stamped that frame" and is not a time: the graph
	 * handed back a result for an input [offer] has no record of. Never a
	 * `nanoTime()` read here instead, which would be the instant the GRAPH
	 * finished wearing the name of the instant the SHUTTER opened.
	 */
	private fun stampOf(result: PoseLandmarkerResult): Long {
		val ms = result.timestampMs()
		val at = stamps.remove(ms) ?: 0L
		// Everything older belonged to a frame the graph dropped; results come
		// back in the order they went in, so nothing behind this one is coming.
		stamps.keys.removeAll { it < ms }
		return at
	}

	/**
	 * 33 body landmarks, flat, as (x, y, z, visibility), TWICE, and the instant
	 * of the frame they were read off.
	 *
	 * WORLD landmarks for the geometry — metres from the hip midpoint, which is
	 * the only frame in which a body has a shape rather than a position on a
	 * screen — and the IMAGE landmark's visibility, because the world stream
	 * does not carry one.
	 *
	 * AND THE SAME BODY A SECOND TIME in NORMALIZED IMAGE space — [0, 1]
	 * fractions of the frame, `poseLandmarks()` rather than
	 * `poseWorldLandmarks()` — for a consumer that speaks COCO-shaped
	 * coords and not metres from a hip. The recorded
	 * lane learned to say both in the commit before this one; this is the live
	 * lane learning the same word. Honest empty when the frame carried no
	 * image-space list at all, never a world landmark wearing a [0, 1] costume.
	 *
	 * NO GATING, and that is a deliberate difference from ixmirror, which zeroes
	 * the visibility of landmarks that fall outside the frame and locks the legs
	 * when the hips ride the bottom edge. Every one of those rules is a JUDGEMENT
	 * about what a cropped body means, made for a mirror that had to drive an
	 * avatar; this seam has no such duty yet and would be inventing one. The
	 * numbers cross exactly as the model reported them, and whatever decides what
	 * a low visibility is worth will decide it where it can be read.
	 */
	private fun emitPose(result: PoseLandmarkerResult): Boolean {
		// TAKEN BEFORE THE EARLY RETURN, so an empty room's frame takes its own
		// entry out of [stamps] with it rather than leaving one behind for the
		// prune to sweep. A room with nobody in it is most of them.
		val atNs = stampOf(result)
		val world = result.worldLandmarks().firstOrNull() ?: emptyList()
		if (world.isEmpty()) return false
		val image: List<NormalizedLandmark> = result.landmarks().firstOrNull() ?: emptyList()
		wrists = if (image.size > R_WRIST) floatArrayOf(
			image[L_WRIST].x(), image[L_WRIST].y(), image[R_WRIST].x(), image[R_WRIST].y()) else null
		// (b207) a wrist in view is what lets the hand graph run (see handsWanted)
		// (b208) and only a wrist in the body's upper half: above the hips' line (image y grows down)
		if (image.size > R_HIP) {
			val hipY = (image[L_HIP].y() + image[R_HIP].y()) / 2f + WRIST_BELOW_HIPS
			fun up(i: Int): Boolean = image[i].visibility().orElse(0f) >= WRIST_SEEN && image[i].y() <= hipY
			if (up(L_WRIST) || up(R_WRIST)) wristSeenMs = SystemClock.uptimeMillis()
			// (b210) did an arm move? elbows and wrists, the largest step since the last body
			val arms = floatArrayOf(image[L_ELBOW].x(), image[L_ELBOW].y(), image[R_ELBOW].x(), image[R_ELBOW].y(),
				image[L_WRIST].x(), image[L_WRIST].y(), image[R_WRIST].x(), image[R_WRIST].y())
			val prev = lastArms
			if (prev != null) {
				var step = 0f
				for (k in 0 until 4) {
					val dx = arms[k * 2] - prev[k * 2]
					val dy = arms[k * 2 + 1] - prev[k * 2 + 1]
					step = maxOf(step, kotlin.math.sqrt(dx * dx + dy * dy))
				}
				if (step >= MOVE_MIN) movedMs = SystemClock.uptimeMillis()
			}
			lastArms = arms
		}
		poseFrames++
		val out = FloatArray(world.size * 4)
		for (i in world.indices) {
			val lm = world[i]
			out[i * 4] = lm.x()
			out[i * 4 + 1] = lm.y()
			out[i * 4 + 2] = lm.z()
			out[i * 4 + 3] = image.getOrNull(i)?.visibility()?.orElse(1.0f) ?: 1.0f
		}
		val norm = if (image.isNotEmpty()) {
			FloatArray(image.size * 4).also { n ->
				for (i in image.indices) {
					val lm = image[i]
					n[i * 4] = lm.x()
					n[i * 4 + 1] = lm.y()
					n[i * 4 + 2] = lm.z()
					n[i * 4 + 3] = lm.visibility().orElse(1.0f)
				}
			}
		} else FloatArray(0)
		onPose(atNs, out, norm)
		return true
	}

	/**
	 * 21 hand landmarks, flat, as (x, y, z) RELATIVE TO THE WRIST.
	 *
	 * Wrist-relative because a hand's shape is what a hand means and its position
	 * is the pose's business — the same split ixmirror makes, and it keeps the
	 * two signals from disagreeing about where an arm is.
	 *
	 * A hand the graph did not find costs the hand and nothing else: the landmark
	 * streams are guarded upstream, so an empty list here is a hand behind a back
	 * rather than a broken frame. The miss is counted (see [stats]) because
	 * `0/n` over a session is a framing problem worth being able to name.
	 */
	private fun emitHand(side: String, lms: List<Landmark>) {
		if (lms.isEmpty()) return
		val wrist = lms.firstOrNull() ?: return
		handFrames++
		val out = FloatArray(lms.size * 3)
		for (j in lms.indices) {
			out[j * 3] = lms[j].x() - wrist.x()
			out[j * 3 + 1] = lms[j].y() - wrist.y()
			out[j * 3 + 2] = lms[j].z() - wrist.z()
		}
		onHand(side, out)
	}

	private fun onGraphError(lane: String, e: RuntimeException) {
		if (lane == "pose") poseBusySince = 0L else handBusySince = 0L
		val n = ++dropped
		if (usesGpu(delegate) && results == 0L && ++gpuFaults == GPU_FAULTS_TO_FALLBACK) {
			fallBackToCpu()
		}
		// COUNTED AND SAID, not merely logged. A graph faulting on every frame
		// and an empty room produce the same silence on the other side of this
		// boundary, and silence is only allowed to mean one thing — the rule
		// IxBody's face lane already learned the same way.
		if (n == 1L || n % DROP_LOG_EVERY == 0L) {
			Log.w(TAG, "$lane: $n frames dropped — this should be 0", e)
			onFault("$lane graph: ${e.message ?: e.javaClass.simpleName}")
		}
	}
}
