package com.ix64.hexy.cap

import android.Manifest
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.media.MediaMetadataRetriever
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import androidx.camera.camera2.interop.Camera2CameraControl
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.CaptureRequestOptions
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.io.File
import java.io.FileOutputStream
import android.graphics.Bitmap
import java.util.concurrent.ConcurrentHashMap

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
 * `./gradlew exportAllAars` copies this string into addons/ixcap/bin/VERSION,
 * which IS tracked — so what was staged is readable in a diff.
 */
const val PLUGIN_VERSION = "ixcap/7"

/**
 * HEXCAM'S EYE — the back camera, writing one MP4 at a contract the whole rig
 * shares. Also imports a chosen music document into private songs/ storage.
 * IxCap already owns media files and paths; this adds no camera or mic use.
 *
 * ITS OWN AAR RATHER THAN A SIXTH LANE IN IxBody, and the reason is not
 * tidiness. `ixbody` owns an ImageAnalysis pipeline whose whole design is that
 * FRAMES NEVER LEAVE IT — it hands GDScript four floats and closes the buffer,
 * and that property is what makes "the mesh carries events, never video" true
 * structurally rather than by discipline. This plugin's entire job is to write
 * a file, which is the opposite property, and putting the two use cases behind
 * one class would mean one `stop()` that could mean either. They also cannot
 * both hold the camera: CameraX binds a use-case group per lifecycle, and a
 * VideoCapture recording at 1080p30 beside a MediaPipe analyzer is a thermal
 * budget neither target phone has. Separate AARs make that mutual exclusion
 * visible in the build file instead of surprising somebody at a shoot.
 *
 * WHAT CROSSES THIS BOUNDARY, EXHAUSTIVELY: `cap_ready()`, `cap_started(path, t_first_ns)`,
 * `cap_done(path, bytes, duration_ms, t_first_ns)`,
 * `cap_exported(name, where)`, `cap_frame_exported(sid, path, presentation_ms, ok)`,
 * `cap_fault(why)`,
 * `audio_picked(path, name, size_bytes)`, `audio_pick_failed(reason)`. Paths, integers and
 * strings — plus, on request, two JSON documents of camera METADATA:
 * `cap_intrinsics()` and `cap_lock_state()`. NO FRAME, no buffer, no thumbnail,
 * no surface handle. A `CaptureResult` carries numbers about an image and never
 * the image, which is why [captureCallback] can exist without breaking this. The mesh law holds here for the same structural reason it holds in
 * ixbody: there is no method on this class that could return one.
 *
 * ── THE FIRST FRAME'S TIMESTAMP, WHICH IS THE WHOLE POINT ────────────────────
 *
 * A 4D reconstruction does not care when `startRecording` was called. It cares
 * when the first frame's photons landed. CameraX reports recording progress in
 * `recordedDurationNanos`, which is a DURATION and belongs to no clock at all —
 * so the instant it is subtracted from decides which clock the answer is on.
 *
 * ── THE FIELD FAULT, AND IT IS PHASE 18f AGAIN IN A THIRD CLOCK ──────────────
 *
 * This class used to subtract it from `SystemClock.elapsedRealtimeNanos`, and
 * the header used to claim in this very paragraph that that was "the base
 * `chirp_sense.gd` stamps chirp arrivals in". IT IS NOT, and the sentence was
 * the bug. `chirp_sense.now_nanos` is pinned to `IxVoice.chirp_now_nanos` =
 * [System.nanoTime] = CLOCK_MONOTONIC, which STOPS while the phone is in deep
 * sleep. `elapsedRealtimeNanos` KEEPS COUNTING through it. Both count "since
 * boot", which is exactly why the claim reads as true — and they differ by
 * however long that handset has slept since it was last rebooted.
 *
 * A rig measured it: the arming phone's sidecar landed 4.31 HOURS past the arm
 * instant and the remote phone's 3.98 DAYS past it, and those two numbers are
 * precisely each handset's accumulated deep sleep. Every other number in the
 * take was right. `IxVoice` learned this in Phase 18f and says so at
 * `chirp_now_nanos`; this class had to learn it separately.
 *
 * SO THE STAMP IS `System.nanoTime()` — the one clock every synchronised thing
 * in this app is on. It is not a conversion and it is not a correction: it is
 * refusing to introduce a second clock in the first place. [cap_now_nanos] exists
 * so `cam_deck.gd` can PIN that agreement rather than trust this comment, which
 * is what the last one earned.
 *
 * So [tFirstNs] is captured at the FIRST `VideoRecordEvent.Status` — the first
 * moment CameraX admits to having encoded anything — minus the duration it says
 * it has recorded. That is as close to the first frame as this API allows, and
 * the residual is bounded by one status callback (~100 ms of encoder, minus the
 * duration it reports, so the error is the sub-frame skew inside one status
 * period rather than the period itself). It is NOT converted to the shared
 * clock here: the offset lives in GDScript, where the chirp put it, and doing
 * the arithmetic in two languages would be two places for the sign to be wrong.
 *
 * ── EVERYTHING LOCKED, ON PURPOSE ────────────────────────────────────────────
 *
 * Auto-exposure, auto-focus and auto-white-balance are three cameras pretending
 * to be one. If phone A's ISP decides the room got darker halfway through the
 * take and phone B's does not, the two clips disagree about the colour and the
 * brightness of the same surface, and a splat solver fits that disagreement as
 * geometry. So the moment the recording starts, all three are locked to
 * whatever they had converged on during the two-second arm lead, and the zoom
 * is pinned to 1.0 on the main lens — an ultrawide has a different intrinsic
 * matrix and a zoom that moved mid-take is a camera that moved.
 *
 * NO CONSENT STATE OF ITS OWN. It records when told and stops when told, and
 * the only caller that tells it is gated on an FSM gated on a thumb.
 */
class IxCap(godot: Godot) : GodotPlugin(godot) {
	private val failedSignals = ConcurrentHashMap.newKeySet<String>()

	/** Camera and audio picker completions may arrive after plugin teardown. */
	private fun safeEmit(name: String, vararg args: Any) {
		try {
			emitSignal(name, *args)
		} catch (e: IllegalArgumentException) {
			if (failedSignals.add(name)) Log.w(TAG, "signal $name is not registered", e)
		}
	}

	private companion object {
		const val TAG = "IxCap"

		/** The rig's contract, mirrored from `CamSession.DEF_*`. */
		const val WIDTH = 1920
		const val HEIGHT = 1080
		const val FPS = 30

		/** Where takes are written. App-private storage; no media-store entry. */
		const val DIR = "hexcam"

		/**
		 * WHICH WAY THE LENS LOOKS, in the words `CamSession.DEF_LENS` already
		 * uses — the sidecar's `lens` field carries whichever of these bound,
		 * so a clip says which camera it came out of rather than being assumed.
		 * ANYTHING ELSE IS THE MAIN LENS: an unknown word is a caller asking
		 * for something this build does not have, and binding the back camera
		 * is what every take before this one did.
		 */
		const val LENS_MAIN = "main"
		const val LENS_FRONT = "front"
	}

	override fun getPluginName() = "IxCap"

	/**
	 * THE HANDSHAKE. Asked once by the GDScript seam at attach, compared with
	 * its own `NEEDS`, and a mismatch degrades that seam to its mock rather
	 * than letting a stale AAR answer new questions. See [PLUGIN_VERSION].
	 */
	@UsedByGodot
	fun plugin_version(): String = PLUGIN_VERSION

	override fun getPluginSignals(): Set<SignalInfo> = setOf(
		SignalInfo("cap_ready"),
		// The encoder admitted to a first frame. `t_first_ns` is on
		// `System.nanoTime` — the chirp's own base, and see the class
		// header for the field take that proved it was not always. The
		// Long is boxed because SignalInfo cannot take a primitive.
		SignalInfo("cap_started", String::class.java, Long::class.javaObjectType),
		SignalInfo("cap_done", String::class.java, Long::class.javaObjectType,
			Long::class.javaObjectType, Long::class.javaObjectType),
		// (gd6) export_take copies a file into the gallery (MediaStore) and says where.
		SignalInfo("cap_exported", String::class.java, String::class.java),
		SignalInfo("cap_frame_exported", String::class.java, String::class.java,
			Long::class.javaObjectType, Boolean::class.javaObjectType),
		// (gd6) trim_take: the cut copy, its first and last kept sample (ms into the source).
		SignalInfo("cap_trimmed", String::class.java, String::class.java,
			Long::class.javaObjectType, Long::class.javaObjectType, Boolean::class.javaObjectType),
		SignalInfo("cap_fault", String::class.java),
		SignalInfo("audio_picked", String::class.java, String::class.java, Long::class.javaObjectType),
		SignalInfo("audio_pick_failed", String::class.java))

	private val audioPicker = AudioPicker({ activity }) { name, args -> safeEmit(name, *args) }

	/** Only an explicit request opens the system document picker. */
	@UsedByGodot
	fun pick_audio() = audioPicker.pick()

	override fun onMainActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
		audioPicker.result(requestCode, resultCode, data)
	}

	private var provider: ProcessCameraProvider? = null
	private var videoCapture: VideoCapture<Recorder>? = null
	private var recording: Recording? = null
	private var camera: Camera? = null

	/** [System.nanoTime] of the first encoded frame, 0 until one exists. */
	private var tFirstNs = 0L
	private var lastDurationMs = 0L
	private var outFile: File? = null
	private var pendingSid: String? = null
	private val preparation = java.util.concurrent.atomic.AtomicInteger(0)

	/**
	 * WHAT THE LENS IS, as JSON, or `{}` — filled at the bind by
	 * [readIntrinsics] and read back by [cap_intrinsics]. A String rather than a
	 * Dictionary across the JNI because every other thing that crosses this
	 * boundary is a String or an integer (see the class header's exhaustive
	 * list), and a JSON document is a shape GDScript already knows how to refuse.
	 */
	private var intrinsicsJson = "{}"

	/**
	 * WHAT THE ISP ACTUALLY DID, sampled from the capture results while the take
	 * rolls. `-1` is "the pipeline never said", which is a different thing from
	 * any value it could have said.
	 */
	private var lockRequested = false
	private var aeState = -1
	private var awbState = -1
	private var afState = -1
	private var exposureNs = -1L
	private var iso = -1
	private var frameNs = -1L

	// ------------------------------------------------------------- Godot API

	@UsedByGodot
	fun available(): Boolean = activity != null

	@UsedByGodot
	fun has_permission(): Boolean {
		val act = activity ?: return false
		val cam = ContextCompat.checkSelfPermission(act, Manifest.permission.CAMERA) ==
			PackageManager.PERMISSION_GRANTED
		return cam
	}

	/**
	 * BIND THE CAMERA WITHOUT RECORDING — called at the ARM, two seconds before
	 * the shutter, and that lead is exactly what this method is for. Binding,
	 * spinning the encoder up and letting the ISP converge takes most of a
	 * second on the slower target phone; doing it at the instant itself would
	 * put a visible exposure ramp in the first half second of every clip in the
	 * rig and would make the instant itself late by however long the bind took.
	 */
	@UsedByGodot
	fun prepare() = prepare_lens(LENS_MAIN)

	/**
	 * THE SAME BIND, ON A NAMED LENS. [prepare] is this with [LENS_MAIN], and
	 * that is the whole of the difference: a rig that says nothing records the
	 * back camera exactly as every take before this one did.
	 *
	 * TWO METHODS RATHER THAN A DEFAULT ARGUMENT because the seam above may be
	 * talking to an AAR built before this one existed, and a JNISingleton
	 * answers `has_method` false for every method it owns — so a caller cannot
	 * ask whether this is here. `cam_deck.gd` calls `prepare` for the default
	 * lens and only reaches for this name when a take actually wants the other
	 * one, which keeps the ordinary path on the method that has always existed.
	 *
	 * THE FRONT CAMERA IS A DIFFERENT CAMERA, not a flag on this one: its own
	 * intrinsics, its own field of view, and a mirror-image view of the room. It
	 * is read out at the bind by [readIntrinsics] like any other, so a clip
	 * recorded on it carries its own numbers and not the back lens's.
	 */
	@UsedByGodot
	fun prepare_lens(lens: String) {
		val act = activity ?: run { fault("camera activity unavailable"); return }
		if (!has_permission()) {
			fault("camera permission denied")
			return
		}
		val request = preparation.incrementAndGet()
		act.runOnUiThread {
			if (request != preparation.get()) return@runOnUiThread
			if (videoCapture != null) {
				safeEmit("cap_ready")
				return@runOnUiThread
			}
			try {
				val future = ProcessCameraProvider.getInstance(act)
				future.addListener({
					if (request != preparation.get()) return@addListener
					try {
						val p = future.get()
						provider = p
						val recorder = Recorder.Builder()
							// FHD and nothing else. `fromOrderedList` with a
							// fallback would silently hand back 720p on a phone
							// that cannot do 1080p30, and a rig whose clips are
							// different sizes is a rig the trim tool cannot use.
							// Better a loud fault than a quiet downgrade.
							.setQualitySelector(QualitySelector.from(Quality.FHD))
							.build()
						// THE BUILDER RATHER THAN `withOutput`, for one reason:
						// it is the only handle Camera2Interop will extend, and
						// the extension is how this class learns what the ISP
						// actually did rather than what it was asked to do. See
						// [captureCallback].
						val builder = VideoCapture.Builder(recorder)
						Camera2Interop.Extender(builder)
							.setSessionCaptureCallback(captureCallback)
						val vc = builder.build()
						// ONLY OUR OWN, NEVER unbindAll. This module had two
						// `unbindAll()` calls and both of them broke the law
						// its two sibling camera lanes live by: IxBody and
						// IxFinder each unbind the use case they bound,
						// precisely so that neither can take the other's
						// camera out from under it. `unbindAll` here reached
						// across the whole process and unbound the face
						// window's analyzer — a rig arming would silently kill
						// the pose lane, and nothing in GDScript would know.
						// Contention is a POLICY decision in the broker; it is
						// not a thing a plugin does behind everyone's back.
						//
						// The guard above (`if (videoCapture != null) return`)
						// means there is normally nothing of ours bound here at
						// all; this unbinds the stale one if there is.
						videoCapture?.let { p.unbind(it) }
						// AN UNKNOWN WORD BINDS THE BACK CAMERA. There is no
						// fault here and deliberately so: a lens name this
						// build does not know is the caller asking for a
						// camera, and the answer every take before this one
						// gave is the honest default to give it.
						val selector = if (lens == LENS_FRONT)
							CameraSelector.DEFAULT_FRONT_CAMERA
							else CameraSelector.DEFAULT_BACK_CAMERA
						camera = p.bindToLifecycle(act as LifecycleOwner,
							selector, vc)
						videoCapture = vc
						// WHAT LENS THIS IS, asked once at the bind — the
						// characteristics do not change while it is bound, and
						// the arm's two-second lead is the right place to spend
						// a Camera2 query rather than the shutter instant.
						readIntrinsics()
						// 1x MAIN LENS. A phone with a logical multi-camera
						// would otherwise be free to swap to the ultrawide,
						// which has a different intrinsic matrix.
						camera?.cameraControl?.setZoomRatio(1.0f)
						Log.i(TAG, "camera bound, $lens, 1080p$FPS," +
							" waiting for the instant")
						if (request == preparation.get()) safeEmit("cap_ready")
					} catch (e: Exception) {
						fault("could not open the camera: ${e.message}")
					}
				}, ContextCompat.getMainExecutor(act))
			} catch (e: Exception) {
				fault("could not reach the camera: ${e.message}")
			}
		}
	}

	/**
	 * OPEN THE SHUTTER. Called at the shared instant, on every phone at once.
	 *
	 * `sid` names the take and becomes the filename stem, so a phone's storage
	 * says which rig a clip belongs to without a lookup and two takes in one
	 * session cannot overwrite each other.
	 */
	@UsedByGodot
	fun record(sid: String) {
		if (!Regex("[A-Za-z0-9_-]+\\z").matches(sid)) {
			fault("invalid take name")
			return
		}
		val act = activity ?: return
		if (recording != null) {
			fault("already recording")
			return
		}
		val vc = videoCapture
		if (vc == null) {
			fault("the camera was not prepared")
			return
		}
		pendingSid = sid
		tFirstNs = 0L
		lastDurationMs = 0L
		val dir = File(act.filesDir, DIR).apply { mkdirs() }
		val file = File(dir, "$sid.mp4")
		outFile = file
		act.runOnUiThread {
			try {
				val opts = FileOutputOptions.Builder(file).build()
				// No `withAudioEnabled()`. The rig's clock comes from the chirp
				// and the reconstruction is geometric; an audio track would be
				// megabytes per clip that nothing downstream reads, and it is
				// the one thing on this camera that would need the microphone
				// while the chirp may still want it.
				recording = vc.output.prepareRecording(act, opts)
					.start(ContextCompat.getMainExecutor(act)) { event ->
						onRecordEvent(event)
					}
				lockEverything()
			} catch (e: SecurityException) {
				fault("no permission to record")
			} catch (e: Exception) {
				fault("could not start recording: ${e.message}")
			}
		}
	}

	/** CLOSE IT. Called at the shared stop instant. */
	@UsedByGodot
	fun stop_record() {
		val r = recording ?: return
		try {
			r.stop()
		} catch (e: Exception) {
			fault("could not stop cleanly: ${e.message}")
		}
		recording = null
	}

	/**
	 * Release the camera entirely — after the take, or on a trip home.
	 *
	 * Safe to call at any time and any number of times: the rig's own
	 * `Finalize` already releases the lens, and a seam that asks again while
	 * nothing is bound must not fault at a person.
	 */
	@UsedByGodot
	fun release() {
		preparation.incrementAndGet()
		stop_record()
		releaseCamera()
	}

	/**
	 * UNBIND, AND MEAN IT. The one place the camera is given back.
	 *
	 * UNBINDING THE USE CASE is what actually frees the device — nulling the
	 * local references alone would leave CameraX holding the binding and the
	 * next `bindToLifecycle` from ANOTHER use case (ixbody's analyzer) failing
	 * with `IllegalArgumentException` forever, which is exactly the chirp21
	 * fault. It was `unbindAll()` until Phase 19, which fixed chirp21 by
	 * breaking the law the two sibling lanes keep: each unbinds what it bound
	 * and nothing else. `unbind(videoCapture)` frees the lens just as completely
	 * and cannot take somebody else's camera with it.
	 *
	 * Idempotent by construction: unbinding nothing is not an error, and the
	 * fields are cleared whether or not the provider had anything to give
	 * back, so a second call cannot leave a half-released camera behind.
	 */
	private fun releaseCamera() {
		val act = activity ?: return
		act.runOnUiThread {
			try {
				// OURS AND ONLY OURS — see the note at the bind. This used
				// to be `unbindAll()`, which freed the device by freeing
				// everybody's, including the face window's analyzer in the
				// sibling plugin. Unbinding the one use case this module bound
				// releases the camera just as completely when nothing else
				// holds it, and does not reach into a lane this module has no
				// business knowing about when something does.
				videoCapture?.let { vc -> provider?.unbind(vc) }
				Log.i(TAG, "camera unbound, the lens is free")
			} catch (e: Exception) {
				// NOT A FAULT AT A PERSON. Failing to give back a camera
				// nobody is holding is not news, and a sentence here would
				// fire on every clean take.
				Log.w(TAG, "nothing to unbind: ${e.message}")
			}
			videoCapture = null
			camera = null
		}
	}

	@UsedByGodot
	fun recording(): Boolean = recording != null

	/** Where takes live, so the seam can write sidecars beside them. */
	@UsedByGodot
	fun take_dir(): String = activity?.let { File(it.filesDir, DIR).absolutePath } ?: ""

	/**
	 * THE CLOCK THIS CLASS STAMPS ON, READ DIRECTLY — the same method, for the
	 * same reason, that `IxVoice.chirp_now_nanos` is.
	 *
	 * `cam_deck.gd` pins the difference between this and the engine's own ticks
	 * ONCE and checks it is nothing. It should be nothing: both this and
	 * `chirp_now_nanos` are [System.nanoTime]. The point is that the seam now
	 * MEASURES that rather than believing a comment — the last comment claiming
	 * these two clocks agreed cost a field take, and the take before that one
	 * was lost to the same claim in the audio lane.
	 *
	 * A number, monotonic, from boot. Nothing about the camera crosses here.
	 */
	@UsedByGodot
	fun cap_now_nanos(): Long = System.nanoTime()

	/**
	 * ── THE LENS, AS A RECONSTRUCTION WOULD ASK ABOUT IT ────────────────────
	 *
	 * A JSON object of whatever Camera2 published about this camera, in the
	 * SENSOR's own units — millimetres and active-array pixels. It is not
	 * converted here: turning these into fx/fy/cx/cy for a 1920x1080 clip needs
	 * the crop arithmetic, and that lives in `CamHaul.intrinsics_of` where it is
	 * pure and can be tested against numbers no phone in this room has.
	 *
	 * EMPTY IS AN ANSWER AND IS THE COMMON ONE. Half of these characteristics
	 * are optional in the Camera2 spec, `LENS_INTRINSIC_CALIBRATION` in
	 * particular is published only by devices claiming the higher hardware
	 * levels, and a phone that does not publish it must produce a sidecar with
	 * no intrinsics rather than a sidecar with invented ones. See the ruling in
	 * `CamHaul.intrinsics_of`: a fabricated focal length is worse than a missing
	 * one, because a solver given nothing does what it does today and a solver
	 * given a plausible wrong number converges confidently on the wrong geometry.
	 */
	@UsedByGodot
	fun cap_intrinsics(): String = intrinsicsJson

	/**
	 * WHETHER THE LOCK ACTUALLY TOOK, and what it took AT.
	 *
	 * [lockEverything] REQUESTS an AE and AWB lock and AF off, and deliberately
	 * keeps rolling when a handset's Camera2 layer declines — a clip with a
	 * drifting white balance is worse than a locked one and better than no clip.
	 * That trade is only defensible if the clip SAYS which it got, so this
	 * reports the states the capture pipeline itself put in its results, beside
	 * the exposure time and sensitivity they settled at.
	 *
	 * The numbers are Camera2's own `CONTROL_AE_STATE`, `CONTROL_AWB_STATE` and
	 * `CONTROL_AF_STATE` constants; they are named rather than numbered on the
	 * GDScript side, because a sidecar full of bare integers is a sidecar that
	 * needs the Android docs open beside it.
	 */
	@UsedByGodot
	fun cap_lock_state(): String =
		"{\"requested\":$lockRequested,\"ae\":$aeState,\"awb\":$awbState," +
			"\"af\":$afState,\"exposure_ns\":$exposureNs,\"iso\":$iso," +
			"\"frame_ns\":$frameNs}"

	/**
	 * (gd6) COPY ONE FINISHED FILE INTO THE GALLERY through MediaStore (API 29+,
	 * no storage permission for media this app writes itself): mp4 -> Movies/Hexy,
	 * jpg -> Pictures/Hexy, anything else (the json sidecar) -> Download/Hexy.
	 * IS_PENDING hides the row until every byte is there. Emits
	 * cap_exported(name, "<relative path>/<name>") or cap_fault(why).
	 */
	@UsedByGodot
	fun export_take(takeId: String, path: String) {
		val act = activity ?: return
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
			fault("this phone's Android is too old to save into the gallery without a storage permission")
			return
		}
		val src = File(path)
		if (!src.isFile || src.length() == 0L) {
			Log.i(TAG, "nothing at ${src.name} to save - not this phone's file")
			return
		}
		Thread({
			try {
				val ext = src.extension.lowercase()
				val (collection, where, mime) = when (ext) {
					"mp4" -> Triple(MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
						"${Environment.DIRECTORY_MOVIES}/Hexy", "video/mp4")
					"jpg", "jpeg" -> Triple(MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
						"${Environment.DIRECTORY_PICTURES}/Hexy", "image/jpeg")
					else -> Triple(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
						"${Environment.DIRECTORY_DOWNLOADS}/Hexy", "application/json")
				}
				val name = "${takeId}_${src.name}"
				val values = ContentValues().apply {
					put(MediaStore.MediaColumns.DISPLAY_NAME, name)
					put(MediaStore.MediaColumns.MIME_TYPE, mime)
					put(MediaStore.MediaColumns.RELATIVE_PATH, where)
					put(MediaStore.MediaColumns.IS_PENDING, 1)
				}
				val resolver = act.contentResolver
				val uri = resolver.insert(collection, values) ?: throw java.io.IOException("MediaStore would not take it")
				try {
					resolver.openOutputStream(uri).use { out ->
						if (out == null) throw java.io.IOException("no way to write it")
						src.inputStream().use { it.copyTo(out) }
					}
					values.clear()
					values.put(MediaStore.MediaColumns.IS_PENDING, 0)
					resolver.update(uri, values, null, null)
				} catch (e: Exception) {
					resolver.delete(uri, null, null)
					throw e
				}
				Log.i(TAG, "exported $name to $where")
				act.runOnUiThread { safeEmit("cap_exported", name, "$where/$name") }
			} catch (e: Exception) {
				act.runOnUiThread { fault("could not save ${src.name} to the gallery: " + (e.message ?: e.javaClass.simpleName)) }
			}
		}, "ixcap-export").start()
	}

	/** Write one scaled JPEG from the recorded frame nearest the requested time. */
	@UsedByGodot
	fun export_frame(takeId: String, atMs: Long, path: String): Boolean {
		if (!takeId.matches(Regex("take_[0-9]+")) || atMs < 0L || path.isBlank()) {
			safeEmit("cap_frame_exported", takeId, path, 0L, false)
			return false
		}
		Thread({
			val act = activity
			val source = if (act == null) null else File(File(act.filesDir, DIR), "$takeId.mp4")
			var presentationMs = -1L
			var original: Bitmap? = null
			var small: Bitmap? = null
			var temp: File? = null
			var ok = false
			try {
				if (source == null || !source.isFile || source.length() <= 0L) return@Thread
				val extractor = MediaExtractor()
				try {
					extractor.setDataSource(source.absolutePath)
					var video = -1
					for (index in 0 until extractor.trackCount) {
						val format = extractor.getTrackFormat(index)
						if (format.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true) {
							video = index
							break
						}
					}
					if (video >= 0) {
						extractor.selectTrack(video)
						val wantedUs = atMs * 1000L
						extractor.seekTo(wantedUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
						var bestUs = extractor.sampleTime
						var bestDelta = if (bestUs >= 0L) kotlin.math.abs(bestUs - wantedUs) else Long.MAX_VALUE
						while (extractor.sampleTime >= 0L && extractor.sampleTime <= wantedUs + 100_000L) {
							val sampleUs = extractor.sampleTime
							val delta = kotlin.math.abs(sampleUs - wantedUs)
							if (delta < bestDelta) { bestUs = sampleUs; bestDelta = delta }
							if (!extractor.advance()) break
						}
						if (bestUs >= 0L) presentationMs = bestUs / 1000L
					}
				} finally {
					extractor.release()
				}
				val retriever = MediaMetadataRetriever()
				try {
					retriever.setDataSource(source.absolutePath)
					val targetMs = if (presentationMs >= 0L) presentationMs else atMs
					original = retriever.getFrameAtTime(targetMs * 1000L, MediaMetadataRetriever.OPTION_CLOSEST)
				} finally { retriever.release() }
				val frame = original ?: return@Thread
				val scale = minOf(1.0, 320.0 / maxOf(frame.width, frame.height))
				small = if (scale < 1.0) Bitmap.createScaledBitmap(frame,
					(frame.width * scale).toInt().coerceAtLeast(1),
					(frame.height * scale).toInt().coerceAtLeast(1), true) else frame
				val target = File(path)
				target.parentFile?.mkdirs()
				temp = File(target.parentFile, target.name + ".tmp")
				for (quality in intArrayOf(80, 70, 60, 50, 40, 30, 20)) {
					FileOutputStream(temp).use { out ->
						if (!small!!.compress(Bitmap.CompressFormat.JPEG, quality, out)) throw IllegalStateException("JPEG compression failed")
					}
					if (temp.length() <= 48L * 1024L) break
				}
				if (temp.length() <= 48L * 1024L && temp.renameTo(target)) ok = true
			} catch (e: Exception) {
				Log.w(TAG, "could not make shot thumbnail: ${e.message}")
			} finally {
				small?.let { if (it !== original && !it.isRecycled) it.recycle() }
				original?.let { if (!it.isRecycled) it.recycle() }
				temp?.let { if (it.exists()) it.delete() }
				runOnGodot { safeEmit("cap_frame_exported", takeId, path, presentationMs, ok) }
			}
		}, "IxCap-frame-export").start()
		return true
	}

	/**
	 * (gd6, shot sync) CUT A TAKE to [startMs, stopMs] (ms into the source), FRAME-ACCURATE.
	 *
	 * Why a re-encode and not a short GOP: CameraX's Recorder exposes no I-frame interval
	 * (QualitySelector only), and splicing a re-encoded head GOP onto remuxed source
	 * samples needs the new encoder's SPS/PPS to equal the camera encoder's, which no
	 * device promises (MediaMuxer takes one csd per track). So the video of the cut window
	 * is decoded from the keyframe before startMs straight onto the encoder's input Surface
	 * (no YUV copies, no colour-format guessing) and every frame before startMs is dropped
	 * undrawn: the cut begins on the first frame at or after startMs, within one frame
	 * period (33 ms at 30 fps). Shot clips are seconds long, so the hardware codec does it
	 * in about real time. Audio is remuxed (every AAC frame is a sync sample) from the same
	 * instant. If the codec path fails the old keyframe remux runs instead, and the caller
	 * still sees the true kept first sample, so its error log stays honest.
	 * Written to `<out>.tmp` then renamed. Emits cap_trimmed(takeId, out, cutStartMs,
	 * cutStopMs, ok); cutStartMs is the kept first frame's time in the source.
	 */
	@UsedByGodot
	fun trim_take(takeId: String, src: String, startMs: Long, stopMs: Long, out: String): Boolean {
		val source = File(src)
		if (!source.isFile || source.length() <= 0L || out.isBlank() || stopMs <= startMs) {
			safeEmit("cap_trimmed", takeId, out, -1L, -1L, false)
			return false
		}
		Thread({
			val target = File(out)
			val temp = File(target.parentFile, target.name + ".tmp")
			var cut = longArrayOf(-1L, -1L)
			var ok = false
			try {
				target.parentFile?.mkdirs()
				cut = try {
					transcodeCut(source, temp, startMs * 1000L, stopMs * 1000L)
				} catch (e: Exception) {
					Log.w(TAG, "frame cut of $takeId failed (${e.message}); keyframe cut instead")
					if (temp.exists()) temp.delete()
					remuxCut(source, temp, startMs * 1000L, stopMs * 1000L)
				}
				if (cut[0] >= 0L && temp.length() > 0L) {
					if (target.exists()) target.delete()
					ok = temp.renameTo(target)
				}
			} catch (e: Exception) {
				Log.w(TAG, "could not trim $takeId: ${e.message}")
			} finally {
				if (temp.exists()) temp.delete()
				val a = if (ok) cut[0] / 1000L else -1L
				val b = if (ok) cut[1] / 1000L else -1L
				runOnGodot { safeEmit("cap_trimmed", takeId, out, a, b, ok) }
			}
		}, "IxCap-trim").start()
		return true
	}

	private fun findTrack(ex: MediaExtractor, prefix: String): Int {
		for (i in 0 until ex.trackCount) {
			if (ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME)?.startsWith(prefix) == true) return i
		}
		return -1
	}

	/** Audio of [fromUs, stopUs) remuxed into `track`, stamped against `zeroUs`. */
	private fun copyAudio(src: File, muxer: android.media.MediaMuxer, track: Int, fromUs: Long, stopUs: Long, zeroUs: Long) {
		val ex = MediaExtractor()
		try {
			ex.setDataSource(src.absolutePath)
			val a = findTrack(ex, "audio/")
			if (a < 0) return
			ex.selectTrack(a)
			ex.seekTo(fromUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
			val buf = java.nio.ByteBuffer.allocate(256 * 1024)
			val info = android.media.MediaCodec.BufferInfo()
			while (true) {
				val t = ex.sampleTime
				if (t < 0L || t >= stopUs) break
				val n = ex.readSampleData(buf, 0)
				if (n < 0) break
				if (t >= fromUs) {
					info.set(0, n, t - zeroUs, android.media.MediaCodec.BUFFER_FLAG_KEY_FRAME)
					muxer.writeSampleData(track, buf, info)
				}
				if (!ex.advance()) break
			}
		} finally {
			ex.release()
		}
	}

	/**
	 * The frame-accurate cut: decode from the sync sample at/before fromUs onto the
	 * encoder's Surface, render only frames in [fromUs, stopUs). -> [firstUs, lastUs] of
	 * the kept frames in the source's time.
	 */
	private fun transcodeCut(src: File, dst: File, fromUs: Long, stopUs: Long): LongArray {
		val ex = MediaExtractor()
		var decoder: android.media.MediaCodec? = null
		var encoder: android.media.MediaCodec? = null
		var surface: android.view.Surface? = null
		var muxer: android.media.MediaMuxer? = null
		var firstUs = -1L
		var lastUs = -1L
		try {
			ex.setDataSource(src.absolutePath)
			val v = findTrack(ex, "video/")
			if (v < 0) throw IllegalStateException("no video track")
			val inFmt = ex.getTrackFormat(v)
			val mime = inFmt.getString(MediaFormat.KEY_MIME)!!
			val w = inFmt.getInteger(MediaFormat.KEY_WIDTH)
			val h = inFmt.getInteger(MediaFormat.KEY_HEIGHT)
			val fps = if (inFmt.containsKey(MediaFormat.KEY_FRAME_RATE)) inFmt.getInteger(MediaFormat.KEY_FRAME_RATE) else 30
			val bitrate = if (inFmt.containsKey(MediaFormat.KEY_BIT_RATE)) inFmt.getInteger(MediaFormat.KEY_BIT_RATE) else 16_000_000
			val outFmt = MediaFormat.createVideoFormat(mime, w, h)
			outFmt.setInteger(MediaFormat.KEY_COLOR_FORMAT, android.media.MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
			outFmt.setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
			outFmt.setInteger(MediaFormat.KEY_FRAME_RATE, fps)
			outFmt.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
			encoder = android.media.MediaCodec.createEncoderByType(mime)
			encoder.configure(outFmt, null, null, android.media.MediaCodec.CONFIGURE_FLAG_ENCODE)
			surface = encoder.createInputSurface()
			encoder.start()
			decoder = android.media.MediaCodec.createDecoderByType(mime)
			decoder.configure(inFmt, surface, null, 0)
			decoder.start()
			ex.selectTrack(v)
			ex.seekTo(fromUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)

			muxer = android.media.MediaMuxer(dst.absolutePath, android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
			if (inFmt.containsKey(MediaFormat.KEY_ROTATION)) muxer.setOrientationHint(inFmt.getInteger(MediaFormat.KEY_ROTATION))
			// the audio track is added before start; the video's once the encoder says its format
			var audioFmt: MediaFormat? = null
			val audioEx = MediaExtractor()
			try {
				audioEx.setDataSource(src.absolutePath)
				val a = findTrack(audioEx, "audio/")
				if (a >= 0) audioFmt = audioEx.getTrackFormat(a)
			} finally {
				audioEx.release()
			}
			var audioTrack = -1
			var videoTrack = -1
			val info = android.media.MediaCodec.BufferInfo()
			var inDone = false
			var decDone = false
			var encDone = false
			val deadline = System.nanoTime() + 120_000_000_000L
			while (!encDone) {
				if (System.nanoTime() > deadline) throw IllegalStateException("cut took too long")
				if (!inDone) {
					val i = decoder.dequeueInputBuffer(10_000L)
					if (i >= 0) {
						val t = ex.sampleTime
						if (t < 0L || t >= stopUs) {
							decoder.queueInputBuffer(i, 0, 0, 0L, android.media.MediaCodec.BUFFER_FLAG_END_OF_STREAM)
							inDone = true
						} else {
							val n = ex.readSampleData(decoder.getInputBuffer(i)!!, 0)
							decoder.queueInputBuffer(i, 0, maxOf(0, n), t, 0)
							ex.advance()
						}
					}
				}
				if (!decDone) {
					val o = decoder.dequeueOutputBuffer(info, 10_000L)
					if (o >= 0) {
						val t = info.presentationTimeUs
						val keep = info.size > 0 && t >= fromUs && t < stopUs
						if (keep) {
							if (firstUs < 0L) firstUs = t
							lastUs = maxOf(lastUs, t)
							// the frame's time travels through the Surface to the encoder
							decoder.releaseOutputBuffer(o, (t - firstUs) * 1000L)
						} else {
							decoder.releaseOutputBuffer(o, false)
						}
						if ((info.flags and android.media.MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) {
							decDone = true
							encoder.signalEndOfInputStream()
						}
					}
				}
				val e = encoder.dequeueOutputBuffer(info, 10_000L)
				if (e == android.media.MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
					videoTrack = muxer.addTrack(encoder.outputFormat)
					audioFmt?.let { audioTrack = muxer.addTrack(it) }
					muxer.start()
				} else if (e >= 0) {
					val data = encoder.getOutputBuffer(e)!!
					val cfg = (info.flags and android.media.MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0
					if (!cfg && info.size > 0 && videoTrack >= 0) {
						muxer.writeSampleData(videoTrack, data, info)
					}
					if ((info.flags and android.media.MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) encDone = true
					encoder.releaseOutputBuffer(e, false)
				}
			}
			if (videoTrack < 0 || firstUs < 0L) throw IllegalStateException("no frame in the cut")
			if (audioTrack >= 0) copyAudio(src, muxer, audioTrack, firstUs, lastUs + 1L, firstUs)
			muxer.stop()
			return longArrayOf(firstUs, lastUs)
		} finally {
			try { decoder?.stop() } catch (_: Exception) {}
			try { decoder?.release() } catch (_: Exception) {}
			try { encoder?.stop() } catch (_: Exception) {}
			try { encoder?.release() } catch (_: Exception) {}
			try { surface?.release() } catch (_: Exception) {}
			try { muxer?.release() } catch (_: Exception) {}
			ex.release()
		}
	}

	/** The fallback: keyframe-only remux from the sync sample nearest wantUs. */
	private fun remuxCut(src: File, dst: File, wantUs: Long, stopUs: Long): LongArray {
		var muxer: android.media.MediaMuxer? = null
		val extractor = MediaExtractor()
		try {
			extractor.setDataSource(src.absolutePath)
			val video = findTrack(extractor, "video/")
			if (video < 0) throw IllegalStateException("no video track")
			val format = extractor.getTrackFormat(video)
			extractor.selectTrack(video)
			val syncs = ArrayList<Long>()
			while (extractor.sampleTime >= 0L) {
				if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) syncs.add(extractor.sampleTime)
				if (!extractor.advance()) break
			}
			if (syncs.isEmpty()) throw IllegalStateException("no keyframe")
			val fromUs = syncs.minByOrNull { kotlin.math.abs(it - wantUs) }!!
			extractor.seekTo(fromUs, MediaExtractor.SEEK_TO_CLOSEST_SYNC)
			muxer = android.media.MediaMuxer(dst.absolutePath, android.media.MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
			if (format.containsKey(MediaFormat.KEY_ROTATION)) muxer.setOrientationHint(format.getInteger(MediaFormat.KEY_ROTATION))
			val track = muxer.addTrack(format)
			muxer.start()
			val cap = if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) else 4 * 1024 * 1024
			val buf = java.nio.ByteBuffer.allocate(maxOf(cap, 1024 * 1024))
			val info = android.media.MediaCodec.BufferInfo()
			var firstUs = -1L
			var lastUs = -1L
			while (true) {
				val t = extractor.sampleTime
				if (t < 0L || (t >= stopUs && firstUs >= 0L)) break
				val n = extractor.readSampleData(buf, 0)
				if (n < 0) break
				if (firstUs < 0L) firstUs = t
				info.set(0, n, t - firstUs,
					if ((extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) android.media.MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
				muxer.writeSampleData(track, buf, info)
				lastUs = t
				if (!extractor.advance()) break
			}
			muxer.stop()
			return longArrayOf(firstUs, lastUs)
		} finally {
			try { muxer?.release() } catch (_: Exception) {}
			extractor.release()
		}
	}

	/** Back to the thread Godot's signals must be emitted on. */
	private fun runOnGodot(block: () -> Unit) {
		val act = activity
		if (act == null) block() else act.runOnUiThread(block)
	}

	// ------------------------------------------------------------- internals

	/**
	 * EXPOSURE, FOCUS AND WHITE BALANCE, FROZEN. See the class header: three
	 * ISPs making independent decisions about one room is a reconstruction with
	 * three different opinions about the colour of a wall.
	 *
	 * Camera2 interop rather than CameraX's own API because CameraX has no
	 * white-balance lock at all — `enableTorch` and `startFocusAndMetering` are
	 * the whole surface, and neither freezes AWB. A phone whose Camera2 layer
	 * refuses the request keeps rolling with auto on and says so once: a clip
	 * with a drifting white balance is worse than a locked one and better than
	 * no clip, which is the opposite of the clock gate's trade and deliberately
	 * so — a clock error is invisible until the solver runs, and this one is
	 * visible in the footage.
	 */
	/**
	 * READ THE LENS OUT OF CAMERA2, ONCE, AT THE BIND.
	 *
	 * Every field is optional and every one is omitted rather than defaulted
	 * when the device does not publish it — the JSON this builds has only the
	 * keys that were genuinely answered, so the pure side downstream can tell
	 * "this phone did not say" from "this phone said zero".
	 *
	 * A FAILURE HERE IS NOT A FAULT AT A PERSON. Intrinsics make a downstream
	 * reconstruction better; their absence makes it exactly as good as every
	 * take this app has recorded so far. Nothing about the shoot changes, so
	 * this goes to the log and the sidecar simply says nothing.
	 */
	private fun readIntrinsics() {
		intrinsicsJson = "{}"
		val cam = camera ?: return
		try {
			val info = Camera2CameraInfo.from(cam.cameraInfo)
			val parts = mutableListOf<String>()
			info.getCameraCharacteristic(
				android.hardware.camera2.CameraCharacteristics
					.LENS_INFO_AVAILABLE_FOCAL_LENGTHS
			)?.firstOrNull()?.let {
				// THE FIRST ONE, AND THE ZOOM IS PINNED AT 1.0 SO IT IS THE
				// RIGHT ONE. A logical multi-camera publishes several focal
				// lengths; `prepare` fixes the zoom ratio at 1x on the main
				// lens precisely so that the lens this array's first entry
				// describes is the lens that recorded the clip.
				parts.add("\"focal_mm\":$it")
			}
			info.getCameraCharacteristic(
				android.hardware.camera2.CameraCharacteristics.SENSOR_INFO_PHYSICAL_SIZE
			)?.let {
				parts.add("\"sensor_mm_w\":${it.width}")
				parts.add("\"sensor_mm_h\":${it.height}")
			}
			info.getCameraCharacteristic(
				android.hardware.camera2.CameraCharacteristics
					.SENSOR_INFO_ACTIVE_ARRAY_SIZE
			)?.let {
				parts.add("\"active_px_w\":${it.width()}")
				parts.add("\"active_px_h\":${it.height()}")
			}
			// THE MEASURED ONE, WHEN THERE IS ONE. Five floats: fx, fy, cx, cy
			// and a skew this code ignores, because a phone sensor's skew is
			// zero and a non-zero one would be a measurement of the calibration
			// rig rather than of the camera.
			info.getCameraCharacteristic(
				android.hardware.camera2.CameraCharacteristics.LENS_INTRINSIC_CALIBRATION
			)?.let {
				if (it.size >= 4) {
					parts.add("\"cal_fx\":${it[0]}")
					parts.add("\"cal_fy\":${it[1]}")
					parts.add("\"cal_cx\":${it[2]}")
					parts.add("\"cal_cy\":${it[3]}")
				}
			}
			info.getCameraCharacteristic(
				android.hardware.camera2.CameraCharacteristics.LENS_DISTORTION
			)?.let {
				if (it.isNotEmpty()) {
					parts.add("\"distortion\":[" + it.joinToString(",") + "]")
				}
			}
			intrinsicsJson = "{" + parts.joinToString(",") + "}"
			Log.i(TAG, "lens: $intrinsicsJson")
		} catch (e: Exception) {
			Log.w(TAG, "this camera does not publish its intrinsics: ${e.message}")
			intrinsicsJson = "{}"
		}
	}

	/**
	 * THE CAPTURE PIPELINE'S OWN ACCOUNT OF ITSELF, sampled as it rolls.
	 *
	 * A `CaptureRequestOptions` call is a REQUEST. This is the only road to the
	 * OUTCOME: the results the camera device actually produced, carrying the
	 * AE/AWB/AF states and the exposure and sensitivity the lock settled on.
	 * The last one seen wins, which is what the sidecar wants — the take's
	 * state, not the first frame's, and by the end of a take the ISP has long
	 * since either locked or refused to.
	 *
	 * IT DOES NOTHING BUT COPY SIX NUMBERS. No frame, no buffer and no image
	 * reaches this callback — a `CaptureResult` carries metadata only — so the
	 * class header's exhaustive list of what crosses this boundary is still
	 * exhaustive.
	 */
	private val captureCallback =
		object : android.hardware.camera2.CameraCaptureSession.CaptureCallback() {
			override fun onCaptureCompleted(
				session: android.hardware.camera2.CameraCaptureSession,
				request: android.hardware.camera2.CaptureRequest,
				result: android.hardware.camera2.TotalCaptureResult
			) {
				val r = result
				r.get(android.hardware.camera2.CaptureResult.CONTROL_AE_STATE)
					?.let { aeState = it }
				r.get(android.hardware.camera2.CaptureResult.CONTROL_AWB_STATE)
					?.let { awbState = it }
				r.get(android.hardware.camera2.CaptureResult.CONTROL_AF_STATE)
					?.let { afState = it }
				r.get(android.hardware.camera2.CaptureResult.SENSOR_EXPOSURE_TIME)
					?.let { exposureNs = it }
				r.get(android.hardware.camera2.CaptureResult.SENSOR_SENSITIVITY)
					?.let { iso = it }
				r.get(android.hardware.camera2.CaptureResult.SENSOR_FRAME_DURATION)
					?.let { frameNs = it }
			}
		}

	private fun lockEverything() {
		val cam = camera ?: return
		try {
			val opts = CaptureRequestOptions.Builder()
				.setCaptureRequestOption(
					android.hardware.camera2.CaptureRequest.CONTROL_AE_LOCK, true)
				.setCaptureRequestOption(
					android.hardware.camera2.CaptureRequest.CONTROL_AWB_LOCK, true)
				.setCaptureRequestOption(
					android.hardware.camera2.CaptureRequest.CONTROL_AF_MODE,
					android.hardware.camera2.CameraMetadata.CONTROL_AF_MODE_OFF)
				.build()
			Camera2CameraControl.from(cam.cameraControl).setCaptureRequestOptions(opts)
			// ASKED, WHICH IS NOT THE SAME AS GOT. [captureCallback] records
			// what the device actually reported, and the sidecar carries both
			// so that "we never asked" and "we asked and it declined" are two
			// readable states rather than one silence. See [cap_lock_state].
			lockRequested = true
			Log.i(TAG, "exposure, focus and white balance locked")
		} catch (e: Exception) {
			lockRequested = false
			fault("could not lock the lens: ${e.message}")
		}
	}

	private fun onRecordEvent(event: VideoRecordEvent) {
		when (event) {
			is VideoRecordEvent.Status -> {
				if (tFirstNs == 0L) {
					// THE FIRST FRAME, as close as CameraX admits to it. See
					// the class header: `now` minus what the encoder says it
					// has already written is the instant it started writing.
					val recorded = event.recordingStats.recordedDurationNanos
					// `System.nanoTime`, NOT `elapsedRealtimeNanos`. See the
					// class header: they differ by this handset's total deep
					// sleep, and the chirp is on this one.
					tFirstNs = System.nanoTime() - recorded
					safeEmit("cap_started", outFile?.absolutePath ?: "", tFirstNs)
				}
				lastDurationMs = event.recordingStats.recordedDurationNanos / 1_000_000L
			}
			is VideoRecordEvent.Finalize -> {
				val file = outFile
				if (event.hasError() && event.error != VideoRecordEvent.Finalize.ERROR_NONE) {
					fault("the take ended badly: ${event.cause?.message ?: event.error}")
				}
				val bytes = file?.length() ?: 0L
				recording = null
				pendingSid = null
				// THE LENS GOES BACK. A finalized take is the end of this
				// class's business with the camera, and holding the binding
				// past it is what made `body:` fault every thirty seconds
				// forever on both handsets in chirp21: CameraX allows ONE
				// bound lifecycle per camera, so a VideoCapture nobody
				// unbound meant ixbody's analyzer could never open the lens
				// again for the rest of the process.
				//
				// It goes here, at Finalize, rather than in `stop_record`:
				// stop() only ASKS, the encoder is still flushing, and
				// unbinding a recording that has not finished writing is how
				// a take loses its last second. Finalize is the callback that
				// says the file is closed.
				safeEmit("cap_done", file?.absolutePath ?: "", bytes,
					lastDurationMs, tFirstNs)
			}
			else -> {}
		}
	}


	// (pv3) A grant never opens the camera; only an explicit prepare does.

	/**
	 * A TRIP TO THE HOME SCREEN ENDS THE TAKE, and unlike ixbody's window this
	 * one has to be finalised rather than merely unbound: an MP4 whose moov
	 * atom was never written is not a short clip, it is not a clip.
	 */
	override fun onMainPause() {
		if (recording != null) {
			Log.i(TAG, "pause — finalising the take")
			stop_record()
		}
	}

	override fun onMainDestroy() {
		release()
	}

	private fun fault(why: String) {
		Log.w(TAG, why)
		safeEmit("cap_fault", why)
	}
}
