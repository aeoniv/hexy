package com.ix64.hexy.body

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.SystemClock
import android.util.Log
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.objectdetector.ObjectDetector
import com.google.mediapipe.tasks.vision.objectdetector.ObjectDetectorResult
import org.godotengine.godot.Godot
import java.io.File
import java.io.FileInputStream
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.math.max

/**
 * THE FINDER — the back camera, run continuously, reported as a label and four
 * floats. Phase 11. Host for the find half of `scripts/brain/world_sense.gd`.
 *
 * WHAT THIS REPLACED, and why the replacement is a different KIND of thing. The
 * old find asked Qwen2-VL, a two-billion-parameter vision-language model, to
 * "locate the bottle" — one frame every four seconds, seconds of latency per
 * frame, a bounding box the model was as willing to invent as to observe, and a
 * 1.7 GB weights pack that ruled out every phone with less than eight gigabytes
 * of RAM. EfficientDet-Lite0 is FOUR MEGABYTES, ships inside this AAR, runs at
 * twenty-odd frames a second on a Galaxy A22, and cannot hallucinate a bottle
 * because it has no language in it at all. It also knows exactly eighty things,
 * which is a limit the seam above states out loud rather than papering over.
 *
 * WHY IT IS IN IXBODY AND NOT IXMNN, which owns the other back lens. Because
 * everything hard about it already exists here: the MediaPipe Tasks Vision
 * dependency, the Gradle task that puts a model in this AAR's assets, and the
 * law about what may leave a class that holds a camera frame. IxMnn's lens is a
 * ONE-SHOT with a warm-up, a JPEG in the cache and a give-up deadline, built
 * around a model that takes seconds per frame; a continuous analyzer is not that
 * class with a flag flipped.
 *
 * WHAT CROSSES THIS BOUNDARY, EXHAUSTIVELY: `found_box(label, score, x, y, w,
 * h)`, `found_none()`, `find_lens(open)`, `find_fault(why)`, and — only while
 * Godot has asked for it with `frame_tap(everyMs > 0)` — `frame_rgb(bytes, w,
 * h)`: packed RGB8, long side 640, handed straight to ixmnn's `find_frame` for
 * the wide (D-FINE/O365) finder and dropped. One string and four fractions of
 * the frame otherwise. No bitmap, no path, no handle; the tap is the ONE buffer
 * and it is off by default. The frame is
 * built, inferred on and closed inside [analyze]; nothing that outlives it is
 * image-shaped. Nothing here writes a file — unlike the look lane, which has to
 * hand MNN a path — so there is no frame on this disk to leak or forget to
 * delete. That is [IxBody]'s law, unchanged, applied to the lens pointed at the
 * room rather than at the face.
 *
 * DUTY CYCLE: none, and that is deliberate and stated. This runs CONTINUOUSLY
 * from [start] to [stop], because a person walking around a room looking for
 * their bottle needs the reticle to be right when they turn, not two seconds
 * ago. The seam above owns every reason it stops — the visible chip, the consent
 * switch, a fault, and the battery guard — exactly as BodySense owns the face
 * window's cadence, and for the same reason: a duty cycle only the native side
 * knows about is the one this project has already got wrong once.
 */
internal class IxFinder(
	private val godot: Godot,
	private val onBox: (String, Float, Float, Float, Float, Float) -> Unit,
	private val onFrameEnd: () -> Unit,
	private val onPreview: (ByteArray) -> Unit,
	private val onOpen: (Boolean) -> Unit,
	private val onFault: (String) -> Unit,
	private val onFrameRgb: (ByteArray, Int, Int) -> Unit = { _, _, _ -> },
) {

	private companion object {
		const val TAG = "IxFinder"

		/**
		 * NOT an asset since 2026-09-23. Read from
		 * `getExternalFilesDir(null)/models/`; GDScript (`model_fetch.gd`)
		 * downloads it on first launch. Preference order: first existing file
		 * wins. None present = `find_fault("model_missing")`.
		 */
		val MODELS = listOf("efficientdet_lite2.tflite", "efficientdet_lite0.tflite")

		/**
		 * (port batch 4) The original's road (ix64-hexy IxFinder.kt): "Bundled
		 * in the AAR's assets by the `fetchModel` Gradle task." Used when no
		 * file of [MODELS] was downloaded, so a find works offline from the
		 * first launch.
		 */
		const val MODEL = "efficientdet_lite0.tflite"

		/**
		 * The score floor the GRAPH is given. Deliberately lower than the seam's
		 * own [MIN_SCORE equivalent] in `finder.gd`: this one only decides what
		 * is worth sending across the boundary at all, and the tracker above
		 * wants a little more than it will use so that a partly-occluded bottle
		 * flickering around the threshold still produces a continuous track.
		 */
		const val MIN_SCORE = 0.3f

		/**
		 * How many candidates one frame may report. The seam tracks ONE thing,
		 * but it needs more than one box of the class to choose between (that is
		 * the whole of IoU matching), and five is more than any real room offers
		 * of one class in one frame.
		 */
		const val MAX_RESULTS = 5

		/**
		 * ONE INFERENCE PER THIS MANY MILLISECONDS, AT MOST — the thermal
		 * governor, and the only number in this file a phone can feel.
		 *
		 * 40 ms is twenty-five frames a second, which is above the camera's own
		 * thirty only in theory: on the A22 the graph takes 45-60 ms and this
		 * throttle never binds, so that phone runs at whatever it can manage
		 * (the "10-30 fps as thermals allow" of the ruling, achieved by NOT
		 * queueing rather than by measuring temperature). On the Fold, where the
		 * graph is faster than the sensor, it caps the work at the rate the
		 * guidance can actually use. Frames in between are closed unread, which
		 * is what STRATEGY_KEEP_ONLY_LATEST is for.
		 */
		const val ANALYZE_EVERY_MS = 40L

		/**
		 * PHASE 11b — THE ONE-SHOT'S THREE NUMBERS. LOOK is the same graph on the
		 * same camera, run until it has ONE answer and then shut.
		 *
		 * THE FIRST FRAME OFF A COLD CAMERA IS NOT A PICTURE. Phase 9.8b paid for
		 * that lesson on the Fold: `lens open` at .358, frame at .879, and the
		 * JPEG was 1640 bytes at 336x448 — a flat grey rectangle, the sensor
		 * before auto-exposure and auto-white-balance converge. A detector handed
		 * that frame reports nothing, and "i don't see anything i know" about a
		 * room full of furniture is the most confidently wrong thing this app
		 * could say. So a shot DROPS frames until the camera has settled
		 * ([SHOT_MIN_FRAMES] and [SHOT_MIN_MS]) and then takes the first frame
		 * that actually contains something.
		 *
		 * [SHOT_GIVE_UP_MS] is what makes an empty room answerable: after it, the
		 * next frame is taken WHATEVER it holds, and an empty one is a true
		 * answer rather than a wait. 1.2 s from the first delivered frame, which
		 * with a warm camera puts the whole shot comfortably under the second the
		 * ruling asked for and bounds the cold case honestly.
		 */
		/**
		 * PHASE 12 M2 — THE PREVIEW, AND THE THREE NUMBERS THAT BOUND IT.
		 *
		 * The screen shows the room while the camera is held, with the reticle
		 * drawn on it. That means camera pixels reaching Godot's renderer, which
		 * no frame in this app has ever done — see the ROADMAP's Phase 12 M2
		 * section for the law it amends and the law it does not. The short of
		 * it: the frame still never becomes an EVENT, is still never written to
		 * disk, and still never crosses the mesh. It goes to the glass the
		 * person is holding, while the camera dot they can see is lit.
		 *
		 * IT IS THE SAME FRAME THE DETECTOR IS ALREADY LOOKING AT. No second
		 * camera, no second bitmap off the sensor, and no CameraX Preview use
		 * case — which would have been a second binding to arbitrate and a
		 * second surface a screenshot could catch.
		 *
		 * 360 px on the long edge at quality 55 is about 12-18 KB a frame: a
		 * room, recognisably, on a phone screen, at a JNI cost that disappears
		 * next to the detector's own. Ten a second is smooth enough to aim with
		 * and a third of what the analyzer runs at, so the preview can never be
		 * the thing that slows the finding down.
		 *
		 * THE DOWNSCALE AND THE COMPRESSION THEMSELVES MOVED. They live in
		 * [Preview] now, because the FACE lane grew a preview of its own and
		 * two copies of this would be two places for the privacy promise to
		 * drift apart. These three names stay as this lane's own dial.
		 */
		const val PREVIEW_EVERY_MS = Preview.EVERY_MS
		/** (build 150) the picture alone: one frame per ~33 ms, the camera's own rate. */
		const val PICTURE_ONLY_EVERY_MS = 33L
		const val TAP_LONG_SIDE = 640
		const val PREVIEW_EDGE = Preview.EDGE
		const val PREVIEW_QUALITY = Preview.QUALITY

		const val SHOT_MIN_FRAMES = 3
		const val SHOT_MIN_MS = 220L
		const val SHOT_GIVE_UP_MS = 1200L

		/**
		 * HOW LONG A CLOSE MAY WAIT FOR A SEND ALREADY IN THE GRAPH. Bounded on
		 * purpose — see [closeDetector]. 250 ms is longer than any single
		 * `sendLiveStreamData` has ever taken on either target phone and short
		 * enough that a person could not name it if it happened on every look.
		 */
		const val CLOSE_WAIT_MS = 250L

		/**
		 * THE DEADLINE THAT DOES NOT NEED A FRAME — field fault 5's other half.
		 *
		 * [SHOT_GIVE_UP_MS] is measured from the shot's FIRST DELIVERED FRAME, so
		 * a shot that never gets a frame — a camera another lane is still letting
		 * go of, a bind that resolves into nothing — never reaches it and the
		 * road is simply silent. **A one-shot may never be silent.** This clock
		 * starts at [start] and it is the outer bound on the whole shot: when it
		 * fires, the shot ends with its honest empty answer and the camera is
		 * given back, whatever the lanes are doing.
		 *
		 * 2.5 s, which sits inside the seam's own 3 s watchdog in
		 * `world_sense.gd` — the native side should always be the one that
		 * answers, and GDScript's clock is the backstop for a plugin that is not
		 * there at all.
		 */
		const val SHOT_DEADLINE_MS = 2500L
	}

	private val executor = Executors.newSingleThreadExecutor { r ->
		Thread(r, "ixfinder").apply { isDaemon = true }
	}

	/**
	 * THE CLOCK THAT MAKES A SHOT ANSWERABLE WITH NO FRAMES AT ALL. Its own
	 * thread, so it cannot be starved by the analyzer or blocked by the graph —
	 * a watchdog that shares a lane with the thing it watches is not one. See
	 * [SHOT_DEADLINE_MS].
	 */
	private val clock = Executors.newSingleThreadScheduledExecutor { r ->
		Thread(r, "ixfinder-clock").apply { isDaemon = true }
	}
	private var deadline: ScheduledFuture<*>? = null

	private var provider: ProcessCameraProvider? = null
	private var analysis: ImageAnalysis? = null
	/**
	 * THE MEDIAPIPE TASK, AND THE LOCK THAT KILLED A PHONE.
	 *
	 * PHASE 12 M2b — THE CRASH. From the Fold, 16:53:25.79:
	 *
	 *   Fatal signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x198
	 *   thread: "ixfinder"
	 *   androidx.camera ImageAnalysis -> IxFinder.analyze
	 *     -> ObjectDetector.detectAsync -> BaseVisionTaskApi.sendLiveStreamData
	 *
	 * A person tapped the `mouse` chip a second time, ten seconds after the
	 * first. That produced `find disarmed - rearmed` and `find armed - mouse`
	 * inside the same second — and the rearm CLOSED this detector and built a
	 * new one while the CameraX analyzer thread was mid-frame. `detector?.
	 * detectAsync(...)` null-checks and then calls, and between those two
	 * instructions another thread closed the object the call was about to use.
	 * A null-check is not a lock, and a `@Volatile` reference is not one either:
	 * it makes the READ current, which is a different promise from making the
	 * object still alive when you get to the next line.
	 *
	 * SO EVERY TOUCH OF THIS FIELD IS UNDER [lock]. **But the SEND is not**, and
	 * that is field fault 5, which the first version of this guard caused.
	 *
	 * PHASE 12 M2d — THE FREEZE. From the Fold, 17:43:37: `[ look ]` pressed,
	 * `body: held — another lane has the camera`, `body: released`, and then
	 * NOTHING — no answer, no give-up sentence, no crash, no ANR record, until
	 * the owner removed the task two minutes later. `detectAsync` is documented
	 * as asynchronous but it is NOT non-blocking: `sendLiveStreamData` pushes
	 * into a graph whose queue can be full and whose callbacks can re-enter this
	 * class. Holding [lock] across it means the analyzer thread can hold the
	 * lock for an unbounded time — and `closeDetector`, which runs on the UI
	 * thread when a look ends, waits on that same lock. **The main thread
	 * blocked, so every watchdog in the app above stopped ticking too**, which
	 * is why a road with a 1.2 s deadline on it was silent for two minutes.
	 *
	 * THE SHAPE NOW: the detector and the generation are SNAPSHOT under the
	 * lock, [inFlight] is raised under it, and `detectAsync` is called with the
	 * lock RELEASED. [closeDetector] moves the generation (so a late frame drops
	 * itself), waits a BOUNDED [CLOSE_WAIT_MS] for the in-flight send to land,
	 * and closes. A close that times out closes anyway: a leaked task is a bad
	 * day, a frozen phone is a dead app.
	 *
	 * [generation] is the second half. It counts teardowns, so a frame that was
	 * picked up before a rearm can tell that it belongs to a search nobody is
	 * running any more, and be dropped in silence — a picture of a room somebody
	 * has already stopped looking at.
	 */
	private val lock = Any()
	private var detector: ObjectDetector? = null
	@Volatile private var generation = 0
	/**
	 * HOW MANY SENDS ARE IN THE GRAPH RIGHT NOW. Raised under [lock] before the
	 * send and dropped in a `finally` after it, so a close can WAIT for the
	 * frame instead of racing it — and can give up waiting, which is the half
	 * that matters. See the note on [detector].
	 */
	private var inFlight = 0

	/**
	 * IS A FIND STILL WANTED. The same flag, for the same reason, as
	 * [IxBody.wanted]: `ProcessCameraProvider.getInstance` is a future that can
	 * resolve after the search that asked for it has been stopped, and a back
	 * camera bound with nothing left to unbind it is a camera streaming the room
	 * for the rest of the session.
	 */
	@Volatile private var wanted = false
	@Volatile private var running = false
	@Volatile private var pendingStart = false

	/** The COCO class this find is looking for. Set by [start]. "" for a shot. */
	@Volatile private var want = ""

	/**
	 * IS THIS A SHOT RATHER THAN A STREAM. A shot reports one frame and stops
	 * itself; a stream runs until somebody stops it. It is the same camera, the
	 * same graph and the same signals — the seam above knows which it asked for,
	 * and one camera means the two can never be outstanding at once.
	 */
	@Volatile private var oneShot = false
	/** When the shot's first frame was delivered, so the warm-up is measured
	 * from the camera's first light rather than from the bind. */
	@Volatile private var shotFirstMs = 0L
	@Volatile private var shotFrames = 0

	/** Is anybody looking at the preview. Off until the screen asks. */
	@Volatile private var preview = false
	@Volatile private var tapEveryMs = 0
	/** (teach pipes) 0 = every analysed frame, > 0 = at most one detection per that many ms,
	 *  < 0 = no detection at all (the camera only feeds the preview). */
	@Volatile private var detectEveryMs = 0L
	private var lastDetectMs = 0L
	/** (build 150) the preview's own clock: the camera's rate (~30 fps) when only the picture
	 *  runs, the old 10 fps beside a detector. */
	@Volatile private var previewEveryMs = PREVIEW_EVERY_MS
	private var lastTapMs = 0L
	private var lastPreviewMs = 0L

	/**
	 * THE SIZE OF THE FRAME THE GRAPH WAS LAST HANDED, in pixels.
	 *
	 * MediaPipe reports boxes in pixels of the image it was given, and
	 * `ObjectDetectorResult` (0.10.14) does not carry that image's dimensions
	 * back — so they are remembered on the way IN, on the analysis thread, one
	 * frame before the result arrives on the listener thread. Two ints, and they
	 * exist only to be divided BY: see [onResult]. This is the last
	 * image-shaped fact in this class and it never leaves it.
	 */
	@Volatile private var frameW = 0
	@Volatile private var frameH = 0

	/** LIVE_STREAM demands strictly increasing timestamps. */
	private var ts = 0L
	private var lastAnalyzeMs = 0L

	fun isRunning(): Boolean = running

	/**
	 * TURN THE PREVIEW ON OR OFF. It is a tap on the screen's own switch, and it
	 * cannot open a camera: frames only exist while a lane is already holding
	 * one through the broker, so this decides whether the pixels are FORWARDED,
	 * never whether they are taken.
	 */
	fun setPreview(on: Boolean) {
		preview = on
		lastPreviewMs = 0L
	}

	fun previewing(): Boolean = preview

	/** (teach pipes) see [detectEveryMs]. */
	fun setDetectEvery(ms: Int) {
		detectEveryMs = ms.toLong()
		lastDetectMs = 0L
		previewEveryMs = if (ms < 0) PICTURE_ONLY_EVERY_MS else PREVIEW_EVERY_MS
	}

	/** N11 step 2b move 4: hand RGB8 frames to the ixmnn wide finder. 0 = off. */
	fun setFrameTap(everyMs: Int) {
		tapEveryMs = max(0, everyMs)
		lastTapMs = 0L
	}

	fun target(): String = want

	private fun hasPermission(): Boolean {
		val act = godot.getActivity() ?: return false
		return ContextCompat.checkSelfPermission(act, Manifest.permission.CAMERA) ==
			PackageManager.PERMISSION_GRANTED
	}

	/**
	 * Start finding [label]. Returns whether anything was actually set in
	 * motion; `false` means the seam above should disarm, because a find that
	 * looks armed over a camera that never bound is the theatre this whole lane
	 * is written against.
	 *
	 * The permission is requested here rather than at load, exactly as [IxBody]
	 * does it. A dialog answered later starts the find without a second press.
	 */
	fun start(label: String, shot: Boolean = false): Boolean {
		val act = godot.getActivity() ?: return false
		if (label.isBlank() && !shot) return false
		if (modelFile(act)?.isFile != true && !bundled(act)) {
			Log.w(TAG, "model missing: ${modelFile(act)}")
			onFault("model_missing")
			return false
		}
		want = label
		oneShot = shot
		shotFirstMs = 0L
		shotFrames = 0
		wanted = true
		// THE SHOT'S OUTER CLOCK STARTS HERE, before the permission, before the
		// bind, before any frame — because every one of those is a place a look
		// has gone silent from. See [SHOT_DEADLINE_MS].
		if (shot) armDeadline()
		if (!hasPermission()) {
			// (port pv1) No request here: the shell's Allow all is the one
			// requester. The find stays armed and waits for a grant, which
			// IxBody hands on through [onPermissionGranted].
			Log.i(TAG, "CAMERA not granted; the find waits for a grant")
			pendingStart = true
			// TRUE, AND THE FIND STAYS ARMED. The person pressed a button and
			// answered a dialog; making them press it again would be the app
			// forgetting what they just asked for.
			return true
		}
		act.runOnUiThread { bind() }
		return true
	}

	/** The permission dialog came back. Only ever called by [IxBody]. */
	fun onPermissionGranted() {
		if (!pendingStart) return
		pendingStart = false
		if (!wanted) return
		godot.getActivity()?.runOnUiThread { bind() }
	}

	fun onPermissionDenied() {
		pendingStart = false
		if (!wanted) return
		stop()
		onFault("camera permission denied")
	}

	/** Stop finding, whatever state this is in. Idempotent. */
	fun stop() {
		// `wanted` is cleared FIRST and unconditionally, before any early
		// return: a stop that arrives while the provider future is still in
		// flight has nothing to unbind yet, and withdrawing the request is the
		// only thing it can do that matters.
		val was = running
		cancelDeadline()
		wanted = false
		pendingStart = false
		running = false
		want = ""
		oneShot = false
		val use = analysis
		analysis = null
		godot.getActivity()?.runOnUiThread {
			// UNBIND ONLY OUR OWN USE CASE, never `unbindAll`. The face window
			// may be bound to the front camera at the same moment, and the two
			// lanes of this plugin taking each other's cameras down would be a
			// bug that only ever appears when both are working.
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
		closeDetector()
		if (was) onOpen(false)
	}

	fun shutdown() {
		stop()
		executor.shutdown()
		clock.shutdownNow()
	}

	/**
	 * ARM THE SHOT'S OUTER DEADLINE. One pending task at a time; a rearm
	 * replaces it rather than stacking a second alarm on the same shot.
	 */
	private fun armDeadline() {
		cancelDeadline()
		deadline = clock.schedule({ giveUp() }, SHOT_DEADLINE_MS,
			TimeUnit.MILLISECONDS)
	}

	private fun cancelDeadline() {
		deadline?.cancel(false)
		deadline = null
	}

	/**
	 * THE SHOT RAN OUT OF TIME WITHOUT A SINGLE ANSWER — no frame, or frames
	 * that never cleared the warm-up. **It answers anyway.** `onFrameEnd` with
	 * no boxes before it is the honest empty answer the seam already knows how
	 * to say, and the camera goes back on the next line. A LOOK may end badly;
	 * it may never end in silence.
	 */
	private fun giveUp() {
		if (!oneShot) return
		Log.w(TAG, "shot: no answer in ${SHOT_DEADLINE_MS}ms after $shotFrames " +
			"frame(s) - answering empty and shutting the camera")
		try {
			onFrameEnd()
		} catch (t: Throwable) {
			Log.w(TAG, "give up", t)
		}
		stop()
	}

	/** Teardowns so far. The panel prints it; a rearm that crashed used to be
	 * invisible until the process died. */
	fun generations(): Int = generation

	private fun bind() {
		val act = godot.getActivity() ?: return
		if (running) return
		if (!wanted) return
		if (!buildDetector()) return
		val future = ProcessCameraProvider.getInstance(act)
		future.addListener({
			try {
				val p = future.get()
				// THE CHECK THAT COST IXBODY A DEVICE SESSION. This callback can
				// be seconds late on a cold bind, and by then the person may
				// have pressed [ stop find ].
				if (!wanted) {
					Log.i(TAG, "camera ready after the find stopped — dropping it")
					closeDetector()
					return@addListener
				}
				provider = p
				val a = ImageAnalysis.Builder()
					// Latest frame only. The graph is the bottleneck and a
					// queued frame is a box drawn where the bottle WAS.
					.setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
					.setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
					.setOutputImageRotationEnabled(true)
					.build()
				a.setAnalyzer(executor, ::analyze)
				analysis = a
				// NO PREVIEW USE CASE, and no `unbindAll` either. Nothing draws
				// this camera, so no screenshot of this app can contain a frame
				// of somebody's room; and only this lane's use case is ever
				// bound or unbound by this lane.
				p.bindToLifecycle(act as LifecycleOwner,
					CameraSelector.DEFAULT_BACK_CAMERA, a)
				running = true
				onOpen(true)
				Log.i(TAG, if (oneShot) "shot — back camera bound"
					else "finding \"$want\" — back camera bound")
			} catch (t: Throwable) {
				Log.e(TAG, "camera bind failed", t)
				stop()
				onFault("camera unavailable: ${t.javaClass.simpleName}")
			}
		}, ContextCompat.getMainExecutor(act))
	}

	/**
	 * CLOSE THE TASK, AND SAY SO TO EVERY FRAME ALREADY IN FLIGHT.
	 *
	 * The generation moves FIRST, inside the lock: a frame that is waiting on
	 * this very lock will wake up, see a number it does not recognise, and drop
	 * itself rather than reach for the object this function is about to free.
	 *
	 * THEN IT WAITS FOR THE FRAME THAT IS ALREADY IN THE GRAPH — for at most
	 * [CLOSE_WAIT_MS], and it closes whether or not the wait was rewarded. That
	 * bound is the whole lesson of field fault 5: an unbounded wait on this path
	 * is a wait on the UI thread, and a blocked UI thread takes every watchdog
	 * in the app down with it. A task closed under a straggling send is a logged
	 * warning; a frozen phone is a dead app.
	 */
	private fun closeDetector() {
		val doomed: ObjectDetector?
		synchronized(lock) {
			generation += 1
			doomed = detector
			detector = null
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

	/** First of [MODELS] present under `<external files>/models/`, or null. */
	private fun modelFile(ctx: Context): File? {
		val dir = ctx.getExternalFilesDir(null)?.let { File(it, "models") } ?: return null
		return MODELS.map { File(dir, it) }.firstOrNull { it.isFile }
	}

	/** (port batch 4) Whether the original's bundled [MODEL] is in the APK's assets. */
	private fun bundled(ctx: Context): Boolean =
		try { ctx.assets.open(MODEL).use { true } } catch (_: java.io.IOException) { false }

	/** A downloaded file of [MODELS] first; else the original's bundled [MODEL]. */
	private fun modelBuffer(ctx: Context): java.nio.ByteBuffer =
		if (modelFile(ctx) != null) mapModel(ctx) else ModelAsset.buffer(ctx, MODEL)

	/** Direct, memory-mapped buffer of [modelFile]; throws if absent. */
	private fun mapModel(ctx: Context): MappedByteBuffer {
		val f = modelFile(ctx) ?: throw java.io.FileNotFoundException(MODELS.joinToString())
		return FileInputStream(f).use { s ->
			s.channel.map(FileChannel.MapMode.READ_ONLY, 0, s.channel.size())
		}
	}

	private fun buildDetector(): Boolean {
		val ctx = godot.getActivity() ?: return false
		synchronized(lock) {
			if (detector != null) return true
		}
		return try {
			val built = ObjectDetector.createFromOptions(ctx,
				ObjectDetector.ObjectDetectorOptions.builder()
					.setBaseOptions(BaseOptions.builder()
						.setModelAssetBuffer(modelBuffer(ctx))
						.build())
					.setRunningMode(RunningMode.LIVE_STREAM)
					.setScoreThreshold(MIN_SCORE)
					.setMaxResults(MAX_RESULTS)
					// THE CLASS FILTER IS NOT SET HERE, deliberately. Asking the
					// graph for one category would be marginally cheaper and
					// would cost the panel the one number that says whether the
					// detector is working at all — a find that reports 400
					// frames and 0 hits is a graph running and not seeing, and a
					// filtered graph cannot tell that from a dead one. The seam
					// picks its class out of the results; see `Finder.track`.
					.setResultListener { r, _ -> onResult(r) }
					// A GRAPH THAT FAULTS MID-STREAM IS NOT AN EMPTY ROOM. This was
					// a Log.w and nothing else, and the whole point of `found_frame`
					// on empty frames is that silence may never be ambiguous — a
					// detector that has stopped working produces exactly the same
					// nothing as a detector that is working and sees no bottle. So
					// the fault gets said in the sentence the seam already knows.
					.setErrorListener { e ->
						Log.w(TAG, "detector error", e)
						onFault("detector: ${e.message ?: e.javaClass.simpleName}")
					}
					.build())
			// PUBLISHED UNDER THE LOCK, and only after it is fully built. A
			// half-constructed task visible to the analyzer thread would be the
			// same crash with a different stack.
			synchronized(lock) {
				detector = built
			}
			true
		} catch (t: Throwable) {
			Log.e(TAG, "detector build failed", t)
			onFault("the finder model is missing or unloadable")
			false
		}
	}

	/**
	 * One camera frame. Some of them are closed unread — see ANALYZE_EVERY_MS.
	 *
	 * The bitmap is built, handed to the graph (which copies the pixels into its
	 * own native ImageFrame) and closed on the same line it was made. It is never
	 * stored, never queued, never returned, and never named by anything that
	 * leaves this class.
	 */
	private fun analyze(proxy: ImageProxy) {
		try {
			if (!running) return
			val now = SystemClock.uptimeMillis()
			// (teach pipes) with detection throttled or off, a frame is only taken as often as
			// the preview needs one (<= 10 fps)
			val step = if (detectEveryMs < 0L) PICTURE_ONLY_EVERY_MS else if (detectEveryMs > 0L) max(ANALYZE_EVERY_MS, previewEveryMs) else ANALYZE_EVERY_MS
			if (now - lastAnalyzeMs < step) return
			lastAnalyzeMs = now
			val bitmap = proxy.toBitmap()
			// THE PREVIEW RIDES THE FRAME THE DETECTOR IS ALREADY HOLDING, and
			// it is taken BEFORE the graph is asked so that a slow inference
			// cannot make the picture lag the room. It is throttled on its own
			// clock, so the two rates are independent.
			if (preview && now - lastPreviewMs >= previewEveryMs) {
				lastPreviewMs = now
				sendPreview(bitmap)
			}
			// THE FRAME TAP — independent of the Lite2 path below, on its own clock.
			val tap = tapEveryMs
			if (tap > 0 && now - lastTapMs >= tap) {
				lastTapMs = now
				sendRgb(bitmap)
			}
			val de = detectEveryMs
			if (de < 0L || (de > 0L && now - lastDetectMs < de)) return
			lastDetectMs = now
			val image = BitmapImageBuilder(bitmap).build()
			frameW = image.width
			frameH = image.height
			ts = max(ts + 1, now)
			try {
				// THE GUARDED SNAPSHOT — and NOT a guarded send. The lock covers
				// "which detector, which generation, and mark me in flight",
				// which is a handful of instructions that cannot block. The send
				// itself happens with the lock RELEASED, because `detectAsync`
				// can block on a full graph queue and can re-enter this class
				// through its listener; holding the lock across it froze the
				// whole phone once (field fault 5) by blocking the UI thread
				// inside `closeDetector`.
				var det: ObjectDetector? = null
				var gen = 0
				synchronized(lock) {
					det = detector
					gen = generation
					if (det != null) inFlight += 1
				}
				val d = det ?: return
				try {
					// A frame whose generation has moved on is dropped without a
					// word: it is a picture of a search nobody is running.
					if (gen == generation) d.detectAsync(image, ts)
				} catch (t: Throwable) {
					// A send into a task somebody closed underneath us is not a
					// fault worth a sentence — the generation already said so.
					Log.w(TAG, "send", t)
				} finally {
					synchronized(lock) {
						inFlight -= 1
						(lock as Object).notifyAll()
					}
				}
			} finally {
				image.close()
			}
		} catch (t: Throwable) {
			Log.e(TAG, "analyze", t)
		} finally {
			proxy.close()
		}
	}

	/**
	 * ONE PREVIEW FRAME: downscaled, JPEG'd, and handed over as BYTES.
	 *
	 * Bytes rather than a bitmap or a handle, and the difference is the whole
	 * privacy argument: what crosses is an opaque blob that Godot decodes
	 * straight into a texture and drops. Nothing on the other side can hold it,
	 * name it, or put it anywhere — there is no path, no file and no id, exactly
	 * as there has never been for a detection.
	 *
	 * A failure here is SILENT. The preview is a convenience on top of a working
	 * detector; a fault sentence about a compression that did not work would be
	 * the app complaining to a person about something they cannot act on, while
	 * the finding it is drawn over goes on working perfectly.
	 */
	private fun sendRgb(src: Bitmap) {
		try {
			val long = max(src.width, src.height)
			val scale = if (long > TAP_LONG_SIDE) TAP_LONG_SIDE.toFloat() / long else 1f
			val w = max(1, Math.round(src.width * scale))
			val h = max(1, Math.round(src.height * scale))
			val scaled = if (w == src.width && h == src.height) src
				else Bitmap.createScaledBitmap(src, w, h, true)
			val px = IntArray(w * h)
			scaled.getPixels(px, 0, w, 0, 0, w, h)
			if (scaled !== src) scaled.recycle()
			val out = ByteArray(w * h * 3)
			var o = 0
			for (c in px) {
				out[o] = (c shr 16).toByte()
				out[o + 1] = (c shr 8).toByte()
				out[o + 2] = c.toByte()
				o += 3
			}
			onFrameRgb(out, w, h)
		} catch (t: Throwable) {
			Log.w(TAG, "frame tap", t)
		}
	}

	private fun sendPreview(src: Bitmap) {
		val bytes = Preview.jpeg(src) ?: return
		onPreview(bytes)
	}

	/**
	 * ONE RESULT, AS FRACTIONS OF THE FRAME.
	 *
	 * MediaPipe reports boxes in PIXELS of the image it was handed, and the seam
	 * above works in 0..1 of the frame because a screen is not a sensor. The
	 * division happens here, at the boundary, so that the only numbers that ever
	 * cross are ones a reticle can be drawn from directly — and so that the
	 * frame's own dimensions, which are the last image-shaped fact in this
	 * class, do not have to cross with them.
	 *
	 * A frame with nothing in it reports [onFrameEnd] with no boxes before it,
	 * rather than nothing at all.
	 * Silence must never be ambiguous between "the detector saw an empty room"
	 * and "the stream died" — ixloc's heading had to learn that once and the
	 * panel's frame counter is where it shows.
	 */
	private fun onResult(result: ObjectDetectorResult) {
		if (!running) return
		val w = frameW.toFloat()
		val h = frameH.toFloat()
		if (w <= 0f || h <= 0f) {
			if (!oneShot) onFrameEnd()
			return
		}
		// THE SHOT'S WARM-UP AND ITS DEADLINE. See SHOT_MIN_FRAMES: a frame the
		// auto-exposure has not finished with is a picture of nothing, and
		// reporting nothing about it would be this app's most confident lie.
		if (oneShot && !shotReady(result.detections().isEmpty())) return
		for (d in result.detections()) {
			val cat = d.categories().maxByOrNull { it.score() } ?: continue
			val b = d.boundingBox()
			onBox(cat.categoryName(), cat.score(),
				(b.left / w).coerceIn(0f, 1f), (b.top / h).coerceIn(0f, 1f),
				(b.width() / w).coerceIn(0f, 1f), (b.height() / h).coerceIn(0f, 1f))
		}
		// EVERY FRAME ENDS WITH THIS, empty or not, and it is what makes the
		// per-box signals into FRAMES on the other side. The seam collects boxes
		// as they arrive and matches its track against the whole set at once —
		// which is the difference between "the bottle I was already watching"
		// and "whichever bottle was reported last". For a SHOT it is the whole
		// answer, and the camera is shut on the next line.
		onFrameEnd()
		if (oneShot) {
			Log.i(TAG, "shot: answered on frame $shotFrames")
			stop()
		}
	}

	/**
	 * IS THIS THE FRAME THE SHOT ANSWERS WITH. Called once per delivered result
	 * while [oneShot] is set, and it is the whole of the one-shot's policy:
	 *
	 *   * below the warm-up (frames or milliseconds) -> never, whatever it holds;
	 *   * with something in it                       -> yes;
	 *   * empty, before the deadline                 -> not yet, look again;
	 *   * empty, after the deadline                  -> yes, and an empty room is
	 *     a true answer.
	 */
	private fun shotReady(empty: Boolean): Boolean {
		val now = SystemClock.uptimeMillis()
		if (shotFrames == 0) shotFirstMs = now
		shotFrames += 1
		val warm = shotFrames >= SHOT_MIN_FRAMES && now - shotFirstMs >= SHOT_MIN_MS
		if (!warm) return false
		if (!empty) return true
		return now - shotFirstMs >= SHOT_GIVE_UP_MS
	}
}
