package com.ix64.hexy.body

import android.content.Context
import android.util.Log
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.components.containers.Landmark
import com.google.mediapipe.tasks.core.BaseOptions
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
		const val HAND_MODEL = "hand_landmarker.task"
		/** Pose landmark indices of the two wrists, the anchors a hand is sided by. */
		const val L_WRIST = 15
		const val R_WRIST = 16
		/** Sampling rate for the dropped-frame warning. */
		const val DROP_LOG_EVERY = 300L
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

	private var poseFrames = 0L
	private var handFrames = 0L
	private var handMisses = 0L
	private var dropped = 0L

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
			shutdown()
			enabled = false
			Log.i(TAG, "pose lane off")
			return false
		}
		if (!build()) return false
		enabled = true
		Log.i(TAG, "pose lane on — pose + hands")
		return true
	}

	/** Frames a pose was found in, hands emitted, hands missed, frames dropped. */
	fun stats(): String = "$poseFrames/$handFrames/$handMisses/$dropped"

	private fun build(): Boolean {
		return try {
			pose = PoseLandmarker.createFromOptions(ctx,
				PoseLandmarker.PoseLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						// (gd6, build 754) from the APK itself, never the purgeable asset cache
						.setModelAssetBuffer(ModelAsset.buffer(ctx, POSE_MODEL)).build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					.setNumPoses(1)
					// THE PERSON MASK IS OFF. Under Holistic an empty mask packet
					// was a native CHECK (SIGABRT in nativeGetImageWidth, ixmirror
					// 2026-08-11); landmarks and nothing else stays the rule.
					.setOutputSegmentationMasks(false)
					.setResultListener { r, _ -> onPoseResult(r) }
					.setErrorListener { e -> onGraphError("pose", e) }
					.build())
			hands = HandLandmarker.createFromOptions(ctx,
				HandLandmarker.HandLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						.setModelAssetBuffer(ModelAsset.buffer(ctx, HAND_MODEL)).build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					.setNumHands(2)
					.setResultListener { r, _ -> onHandResult(r) }
					.setErrorListener { e -> onGraphError("hand", e) }
					.build())
			true
		} catch (t: Throwable) {
			Log.e(TAG, "pose graphs failed to build", t)
			shutdown()
			onFault("pose model missing or unloadable: ${ModelAsset.why(t)}")
			false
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
		try {
			stamps[ts] = atNs
			pose?.detectAsync(image, ts)
			hands?.detectAsync(image, ts)
		} catch (t: Throwable) {
			// A send into a task somebody closed underneath us is not worth a
			// sentence; the null-then-close-on-this-thread order already said so.
			Log.w(TAG, "send", t)
		}
	}

	/** Closes both graphs. Safe from any thread; see [analysisExecutor]. */
	fun shutdown() {
		val p = pose; pose = null
		val h = hands; hands = null
		wrists = null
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
		if (!enabled) return
		emitPose(result)
	}

	/**
	 * Each found hand takes a side: the pose wrist it is nearer to (two hands
	 * take the pairing with the smaller total distance); with no pose yet, the
	 * model's own handedness label. A side with no hand is a miss.
	 */
	private fun onHandResult(result: HandLandmarkerResult) {
		if (!enabled) return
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
	private fun emitPose(result: PoseLandmarkerResult) {
		// TAKEN BEFORE THE EARLY RETURN, so an empty room's frame takes its own
		// entry out of [stamps] with it rather than leaving one behind for the
		// prune to sweep. A room with nobody in it is most of them.
		val atNs = stampOf(result)
		val world = result.worldLandmarks().firstOrNull() ?: emptyList()
		if (world.isEmpty()) return
		val image: List<NormalizedLandmark> = result.landmarks().firstOrNull() ?: emptyList()
		wrists = if (image.size > R_WRIST) floatArrayOf(
			image[L_WRIST].x(), image[L_WRIST].y(), image[R_WRIST].x(), image[R_WRIST].y()) else null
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
		val n = ++dropped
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
