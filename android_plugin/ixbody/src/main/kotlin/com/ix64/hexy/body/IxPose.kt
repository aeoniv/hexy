package com.ix64.hexy.body

import android.content.Context
import android.util.Log
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.components.containers.Landmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.holisticlandmarker.HolisticLandmarker
import com.google.mediapipe.tasks.vision.holisticlandmarker.HolisticLandmarkerResult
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
 * loads 22 MB of model, and until GDScript calls it every method here is a
 * return. That is the honest shape for something this expensive — the Holistic
 * graph is a body, a face mesh and both hands on every frame, and nothing in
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

		/** Bundled in the AAR's assets by the `fetchModel` Gradle task. */
		const val HOLISTIC_MODEL = "holistic_landmarker.task"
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
	@Volatile private var holistic: HolisticLandmarker? = null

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
		Log.i(TAG, "pose lane on — holistic")
		return true
	}

	/** Frames a pose was found in, hands emitted, hands missed, frames dropped. */
	fun stats(): String = "$poseFrames/$handFrames/$handMisses/$dropped"

	private fun build(): Boolean {
		return try {
			holistic = HolisticLandmarker.createFromOptions(ctx,
				HolisticLandmarker.HolisticLandmarkerOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						// (gd6, build 754) from the APK itself, never the purgeable asset cache
						.setModelAssetBuffer(ModelAsset.buffer(ctx, HOLISTIC_MODEL)).build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					// BLENDSHAPES ARE OFF, AND THIS IS THE WHOLE CAMERA FIX.
					//
					// Every OPTIONAL Holistic output is read out of its packet
					// UNGUARDED, while the landmark streams have been guarded
					// upstream since Jan 2024. Asking for blendshapes puts one
					// `PacketGetter.getProto` on the frame's critical path that
					// throws the moment no FACE was found — inside MediaPipe's own
					// converter, before any result listener — so the ENTIRE frame
					// dies with it: pose, hands and all.
					//
					// ixmirror's device trace (2026-08-11, SM-F936B):
					//   MediaPipeException: internal: Packet is empty.
					//     PacketGetter.getProto(PacketGetter.java:133)
					//     HolisticLandmarker$1.convertToTaskResult(...:204)
					// At full-body framing a head is a few dozen pixels, so the
					// face is missing on most frames, so MOST FRAMES DIED —
					// 12900 dropped against 0 poses written while the camera sat
					// healthy at 29 fps. No version bump fixes it: v1.0.0 still
					// reads it unguarded and this module pins 0.10.14.
					//
					// It costs nothing here, and that is not luck: hexy's
					// expression lane is FaceLandmarker (see IxBody), whose
					// blendshapes are its PRIMARY output and whose faceless frame
					// is an empty Optional rather than an empty packet read as a
					// full one. The expression is bought from the model built to
					// produce it, and Holistic is asked for landmarks only.
					.setOutputFaceBlendshapes(false)
					// THE PERSON MASK IS OFF, and it was not a choice either.
					//
					// The other unguarded optional output, and worse than the
					// first: an empty blendshape packet threw a Java exception an
					// error listener could count, while this one goes through
					// `PacketGetter.nativeGetImageWidth`, which is a native CHECK.
					// A native CHECK does not throw. It aborts.
					//
					//   F libc: Fatal signal 6 (SIGABRT) in tid 13814
					//   Abort message: 'packet.h:761] Packet::Get() failed:
					//   Expected a Packet of type: mediapipe::ImageFrame, but
					//   received an empty Packet.'
					//     PacketGetter.nativeGetImageWidth
					//     HolisticLandmarker.getSegmentationMask
					// The PROCESS died, one empty room after the camera opened —
					// and it had been one empty room away for as long as the mask
					// was requested; the blendshape throw sat earlier in the same
					// method and kept reaching it.
					//
					// So the rule is flat and has no exceptions: ASK HOLISTIC FOR
					// LANDMARKS AND NOTHING ELSE. With both optional outputs
					// declined there is no unguarded read left on the frame's path
					// at all — a missing face costs the face, a missing hand costs
					// the hand, and a missing person costs a frame that had nobody
					// in it.
					.setOutputPoseSegmentationMasks(false)
					.setResultListener { r, _ -> onResult(r) }
					.setErrorListener(::onGraphError)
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
			holistic?.detectAsync(image, ts)
		} catch (t: Throwable) {
			// A send into a task somebody closed underneath us is not worth a
			// sentence; the null-then-close-on-this-thread order already said so.
			Log.w(TAG, "send", t)
		}
	}

	/** Closes both graphs. Safe from any thread; see [analysisExecutor]. */
	fun shutdown() {
		val h = holistic; holistic = null
		// A lane that stopped has no frames in flight to stamp. Anything left
		// here belongs to a graph nobody is going to hear from again.
		stamps.clear()
		if (h == null) return
		analysisExecutor.execute {
			try { h?.close() } catch (t: Throwable) { Log.w(TAG, "holistic close", t) }
		}
	}

	// ----------------------------------------------------------------- Results

	private fun onResult(result: HolisticLandmarkerResult) {
		if (!enabled) return
		emitPose(result)
		emitHand("left", result.leftHandWorldLandmarks())
		emitHand("right", result.rightHandWorldLandmarks())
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
	private fun stampOf(result: HolisticLandmarkerResult): Long {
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
	private fun emitPose(result: HolisticLandmarkerResult) {
		// TAKEN BEFORE THE EARLY RETURN, so an empty room's frame takes its own
		// entry out of [stamps] with it rather than leaving one behind for the
		// prune to sweep. A room with nobody in it is most of them.
		val atNs = stampOf(result)
		val world = result.poseWorldLandmarks()
		if (world.isEmpty()) return
		val image = result.poseLandmarks()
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
		if (lms.isEmpty()) { handMisses++; return }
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

	private fun onGraphError(e: RuntimeException) {
		val n = ++dropped
		// COUNTED AND SAID, not merely logged. A graph faulting on every frame
		// and an empty room produce the same silence on the other side of this
		// boundary, and silence is only allowed to mean one thing — the rule
		// IxBody's face lane already learned the same way.
		if (n == 1L || n % DROP_LOG_EVERY == 0L) {
			Log.w(TAG, "holistic: $n frames dropped — this should be 0", e)
			onFault("pose graph: ${e.message ?: e.javaClass.simpleName}")
		}
	}
}
