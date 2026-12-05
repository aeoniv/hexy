class_name IxBodyAdapter
extends PluginAdapter

## N10 STEP 3 — THE ONE DOOR TO `IxBody`, THE CAMERA THE FLY LOOKS THROUGH.
##
## THE DEFECT THIS CLOSES, AND THE SECOND ONE IT CLOSED AFTER THAT.
##
##   1. `docs/BASE_V1.md` declares `ixbody/2`, `scripts/core/senses.gd` names
##      `compound_eye` as the camera's organ and `scripts/brain/fly_optic_lobe.gd`
##      carries a whole lamina -> medulla -> lobula chain — and nothing between
##      them ever opened a lens.
##   2. THE FIRST VERSION OF THIS FILE INVENTED THE PLUGIN IT CALLED. It asked
##      `IxBody` for `face_on()`, `last_posture()`, `last_landmarks()`,
##      `last_thumbnail()` and `camera_start()`. The real aar
##      (`android_plugin/ixbody/.../IxBody.kt`, `ixbody/2`) has NONE of them, so
##      every poll of `senses.poll_ixbody` flooded logcat with SCRIPT ERROR on a
##      Fold. A JNISingleton answers `has_method` FALSE for every method it owns,
##      so the `_can_call` fence that was supposed to stop this could not: it was
##      a fence that opens on exactly the device it exists for.
##
## SO THIS FILE IS A SIGNAL SINK, NOT A POLLING CLIENT. `ixbody/2` does not push
## readings on request; it PUSHES them, as signals, and the only questions it
## answers synchronously are about its own state. The cache below is the shape
## the rest of the app already reads, filled from those signals.
##
## THE REAL SURFACE, EXHAUSTIVELY (see [METHODS] and [SIGNALS] — those two
## dictionaries are the contract, and nothing outside them is ever spoken):
##
##   methods  plugin_version, available, has_camera_permission, start, stop,
##            is_running, look_start, find_start, find_stop, find_running,
##            preview_set, preview_on, face_preview_set, face_preview_on,
##            face_hold, face_held, pose_set, pose_on, gesture_every,
##            pose_stats, pose_rate, process_video, video_running, frame_tap, torch_set, torch_on
##   signals  face_seen(conf, smile, surprise, blink), face_gone,
##            face_frame(jpeg, w, h), preview_frame(jpeg),
##            pose_seen(at_ns, world, norm), hand_seen(side, lms),
##            gesture_seen(side, label), found_box, found_frame, body_fault(why)
##
## THE SIGNAL -> CACHE MAPPING, WHICH IS THE WHOLE FILE:
##
##   face_seen     -> `_face = true`        (and the four blendshape scalars are
##                                           read but not published; this seam
##                                           publishes presence, not expression)
##   face_gone     -> `_face = false`
##   pose_seen     -> `_upright`, from the NORMALIZED-IMAGE array's torso: the
##                    shoulder midpoint (11, 12) over the hip midpoint (23, 24),
##                    1.0 straight up and 0.0 flat. See [_upright_from_pose].
##   hand_seen     -> `_marks`, the FIRST EIGHT of MediaPipe's 21 hand landmarks
##                    (see [LANDMARK_NAMES]), x and y only, mapped from the
##                    plugin's WRIST-RELATIVE deltas into 0..1 by `0.5 + d`.
##   face_frame    -> `_thumb`, a 16x16 luminance frame off the FRONT lens.
##   preview_frame -> `_thumb` as well, for a session where the BACK lens is the
##                    one a lane opened. Both carry a JPEG; see [_thumb_from_jpeg].
##   body_fault    -> remembered in [last_fault], published to nobody.
##
## STALENESS IS THE GAP RULE, NOT A GUESS. Every cached value carries the
## millisecond it arrived, and a value older than [STALE_S] (1.5 s — the same
## number `vision_source.gd` voids a window over) reads as its EMPTY value, not
## as a stale one. A cache with no clock on it is a camera that keeps reporting
## a face after the person left.
##
## POSE ABSENT IS A FLAG, NOT A ZERO. `read()` carries `pose_absent`, because
## `upright == 0.0` means both "lying flat" and "no pose graph ever spoke", and
## a chip that could not tell them apart would refuse a perfectly good
## face-only window over a body that was never in frame.
##
## AND EVERY SIGNAL KIND ANNOUNCES ITSELF ONCE. See [LOG_KEY]: a Fold run that
## produced `no_sample_yet` on every window had NOTHING in logcat saying whether
## a single signal had crossed the boundary, so silence was indistinguishable
## from a dead lane.
##
## NO IMAGE EVER REACHES THE REST OF GDSCRIPT. The JPEG is decoded, downsampled
## to 256 luminance floats and dropped inside [_thumb_from_jpeg]. Nothing here
## holds a buffer, writes a file or puts a pixel on a signal.
##
## THE GATE ORDER IS THE MIC'S, EXACTLY (N9, `mic_band_feed.why_unavailable`):
##
##   plugin_unavailable -> consent_missing -> permission_denied -> plugin_busy
##
## and it is an ORDER, not a set: the first shut gate is the one named.
##
## (port pv1) RECONCILED WITH THE PLUGIN THE PORT NOW BUILDS
## (android_plugin/ixbody, `ixbody/4`):
##   - THE POINTER IS HANDED IN. The shell runs the version handshake and sets
##     [native] (scripts/integration/hand_ins.gd, `IxBodyAdapter.native`), as
##     it hands IxVoiceAdapter and MeshPeer theirs; this file never asks the
##     engine for the singleton. A stand-in passed to `new()` still wins.
##   - [METHODS] is the Kotlin's whole @UsedByGodot surface, `frame_tap`
##     included (tests/senses/test_ixbody_adapter_absent.gd reads the Kotlin).
##   - THE BACK LENS HAS DOORS HERE. The original's doors sheet called
##     look_start / find_start / find_stop / preview_set on the singleton
##     itself; in the port the adapter is the only door, so [look], [find],
##     [find_stop] and [preview] call them through [_call], behind the same
##     first three gates, and `found_box` / `find_fault` come back as [found]
##     and [find_fault]. None of them is called by anything in this build.
##   - NOTHING OPENS A CAMERA BY ITSELF: [arm] and the back doors run only
##     when a caller calls them (a later wiring slice names who).
##
## WITH NO PLUGIN NOTHING CHANGES. `availability()` answers
## `plugin_unavailable`, every reading answers its empty value, and every caller
## above falls back to what it did before this file existed. That is what
## `tests/test_ixbody_adapter_absent.gd` pins.

## THE BROKER'S NAMES FOR THE FRONT LENS AND ITS FACE HOLDER (port s3
## senses). The frozen file preloaded scripts/core/broker.gd (mesh) only to
## read these two strings; the broker itself is handed in by [method bind_deps]
## and reached duck-typed, so the names are spelled here, equal to
## Broker.FRONT_LENS and Broker.HOLDER_FACE.
const FRONT_LENS := "front_lens"
const HOLDER_FACE := "face"

const SINGLETON := "IxBody"
## The version string `scripts/core/senses.gd` was written against. Same
## constant, one source: a seam that disagreed with the organ would be two
## contracts for one aar.
const REQUIRES := "ixbody/9"
const TAG := "hexy_senses.body"
const REAL := "mediapipe"
const MOCK := "none"

const CONSENT_VISION := "vision"
const PERMISSION := "CAMERA"

## THE RATE THE PLAN FIXES: landmarks at 2/s. `senses.gd` polls its aar doors
## on the same half-second, so the two clocks agree by construction.
const RATE_HZ := 2.0
## How many camera frames a second the face window actually analyses
## (`IxBody.ANALYZE_EVERY_MS` is 150 ms). A requested rate is turned into
## `gesture_every(n)` against this, because `n` is FRAMES per inference and the
## plugin has no notion of hertz.
const ANALYZED_FPS := 1000.0 / 150.0

## 16 x 16 luminance, the optic lobe's frame.
const THUMB_W := 16
const THUMB_N := THUMB_W * THUMB_W
## Up to EIGHT (x, y) pairs.
const LANDMARK_PAIRS := 8
const LANDMARK_N := LANDMARK_PAIRS * 2

## WHICH EIGHT. MediaPipe's hand landmark order, first eight of twenty-one —
## the wrist, the whole thumb, and the index finger down to its distal joint.
## They are the eight a pinch, a point and an open palm differ in, and taking a
## PREFIX rather than a hand-picked subset means the order can never drift from
## the graph's.
const LANDMARK_NAMES := ["wrist", "thumb_cmc", "thumb_mcp", "thumb_ip",
	"thumb_tip", "index_mcp", "index_pip", "index_dip"]
## How many floats a whole hand is: 21 landmarks of (x, y, z).
const HAND_FLOATS := 63
## How many floats a whole body is: 33 landmarks of (x, y, z, visibility).
const POSE_FLOATS := 132

## Pose landmark indices, MediaPipe's own numbering.
const LM_SHOULDER_L := 11
const LM_SHOULDER_R := 12
const LM_HIP_L := 23
const LM_HIP_R := 24
## The wrists. A wave is an ARM motion before it is a hand shape, and the
## pose graph sees an arm in framings where Holistic never crops a hand (the
## hand ROI is derived from the pose wrist, so a desk-and-face framing yields
## a pose but no hand). Fold 2026-09-22: one hand_seen in a whole session.
const LM_WRIST_L := 15
const LM_WRIST_R := 16
const CALL_POSE_STATS := "pose_stats"
## Below this the graph is guessing where a joint is, and a guessed hip makes a
## posture out of nothing.
const MIN_VISIBILITY := 0.5

## A reading older than this is not a reading. Same number as
## `VisionSource.DEFAULT_MAX_GAP_S`, and for the same reason.
const STALE_S := 1.5

## The four reasons, in the vocabulary the N9 chips already speak.
const REASON_OK := "ok"
const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"
const REASON_BUSY := "plugin_busy"

## ── THE ONLY METHODS THAT EXIST ──────────────────────────────────────────────
##
## Every native call in this file goes through [_call], and [_call] refuses any
## name that is not a key here. This is not defence in depth on top of the
## version handshake — it is the thing that makes a typo a REFUSAL at the seam
## instead of a SCRIPT ERROR twice a second in logcat, which is exactly what the
## invented `last_posture()` did. The values are the arity the Kotlin declares.
const METHODS := {
	"plugin_version": 0,
	# (ixbody/8) the Android Keystore vault (online_llm.gd: the user's own Gemini key)
	"secret_put": 2,
	"secret_get": 1,
	"secret_clear": 1,
	"available": 0,
	"has_camera_permission": 0,
	"start": 0,
	"stop": 0,
	"is_running": 0,
	"look_start": 0,
	"find_start": 1,
	"find_stop": 0,
	"find_running": 0,
	"preview_set": 1,
	"preview_on": 0,
	"face_preview_set": 1,
	"face_preview_on": 0,
	"face_hold": 1,
	"face_held": 0,
	"pose_set": 1,
	"pose_on": 0,
	"gesture_every": 1,
	"pose_stats": 0,
	# (ixbody/9, b206) the pose rate over the last second (pose_sense.gd prints it as a proof line)
	"pose_rate": 0,
	"process_video": 1,
	"video_running": 0,
	# (pv1) the finder's frame feed, in ixbody/4's Kotlin and missing here.
	"frame_tap": 1,
	# (ixbody/7) the back flash as a lamp (IxTorch.kt): "" set, else the reason.
	"torch_set": 1,
	"torch_on": 0,
	# (teach pipes) detection rate: 0 every frame, > 0 one per ms, < 0 preview only.
	"detect_every": 1,
}

## The named calls this seam actually makes. Kept as consts because the plan
## and this file must never drift apart — but now they name REAL methods.
const CALL_START := "start"
const CALL_STOP := "stop"
const CALL_PERMISSION := "has_camera_permission"
const CALL_RUNNING := "is_running"
const CALL_FACE_PREVIEW := "face_preview_set"
const CALL_FACE_HOLD := "face_hold"
const CALL_POSE := "pose_set"
const CALL_GESTURE_EVERY := "gesture_every"

## ── THE SIGNALS THIS SEAM LISTENS TO ─────────────────────────────────────────
## name -> handler suffix. Connected once on [arm], dropped on [disarm].
## `has_signal` IS honest on a JNISingleton (unlike `has_method`), so an aar
## missing one of these is a partial reading and one printed line, never an
## error — the same rule `body_sense.gd` and `pose_sense.gd` already keep.
const SIGNALS := ["face_seen", "face_gone", "face_frame", "preview_frame",
	"pose_seen", "hand_seen", "body_fault"]
## (pv1) The back lens's two answers, connected while a look or a find runs.
const BACK_SIGNALS := ["found_box", "find_fault"]

## (pv1) What the back lens found: the class name and the box as fractions of
## the frame (IxBody `found_box`), and why a look or a find failed.
signal found(label: String, score: float, x: float, y: float, w: float, h: float)
signal find_fault(why: String)

## THE HAND-IN: the IxBody singleton the shell handshook (HandIns.ixbody()),
## or null (desktop, headless, a phone without the plugin or with a stale one).
static var native: Object = null

## A stand-in singleton, for a headless test and for nothing else. When it is
## set `present()`/`fetch()` answer from it, and the version handshake runs
## against it unchanged — a stub that lies about its version is refused the
## same way a stale aar is.
var _override: Object = null
var _broker: Object = null
var _consent: Callable = Callable()
var _armed := false
var _connected: Object = null

# ── the cache, and the millisecond each half of it arrived ───────────────────
var _face := false
var _face_at := -1.0
var _upright := 0.0
var _upright_at := -1.0
## [lx, ly, rx, ry] in frame fractions, or empty; a wrist under MIN_VISIBILITY
## is left out, so the array is 4 floats or nothing.
var _wrists := PackedFloat32Array()
var _wrists_at := -1.0
var _marks := PackedFloat32Array()
var _marks_at := -1.0
var _thumb := PackedFloat32Array()
var _thumb_at := -1.0
## (lb1) Live's body reading: the face's four scalars [conf, smile, surprise,
## blink] and the last WORLD pose (33 x 4), each with its arrival.
var _scores := PackedFloat32Array()
var _scores_at := -1.0
var _world := PackedFloat32Array()
var _world_at := -1.0
## The last thing the plugin complained about. Kept so a workshop line can print
## it; nothing in this file changes behaviour because of it.
var last_fault := ""
## The method names [arm] actually sent, in order, for the test that pins the
## arm sequence against the one `body_sense.gd`/`pose_sense.gd` used.
var last_arm_calls: Array[String] = []

## ── THE FIRST-ARRIVAL LOG ────────────────────────────────────────────────────
##
## A Fold run showed the camera bind, `ImageAnalysis` go ACTIVE and every window
## still end `no_sample_yet`, with NOT ONE LINE in logcat saying whether a
## single plugin signal had ever crossed the boundary. Silence is not a
## diagnosis. So each signal kind announces itself ONCE, on its first arrival,
## under the same grep-able `hexy.<key>` prefix the rest of the app uses — once,
## because a face at 2/s would otherwise be a log file of its own.
const LOG_KEY := "hexy.vision"
## kind -> how many times it was PRINTED. One each, forever; a test says so.
var sig_prints: Dictionary = {}


## What the aar says it is, or "" with no plugin. Printed on arm, so a mismatch
## between the apk and the aar is visible in the same line that says the lens
## opened rather than only in a handshake nobody greps for.
func _plugin_version() -> String:
	return String(_call("plugin_version", [], ""))


func _sig_once(kind: String, detail: String = "") -> void:
	if sig_prints.has(kind):
		return
	sig_prints[kind] = 1
	if detail == "":
		print(LOG_KEY, " sig ", kind)
	else:
		print(LOG_KEY, " sig ", kind, " ", detail)


func _init(override: Object = null) -> void:
	super._init(REQUIRES, TAG, REAL, MOCK)
	_override = override


## The app hands the broker (may be null) and a `func(key) -> bool` consent
## resolver, exactly as it hands them to `mic_band_feed.gd`.
func bind_deps(broker: Object, consent: Callable) -> void:
	_broker = broker
	_consent = consent


# ── the three PluginAdapter asks ─────────────────────────────────────────────

func singleton_name() -> String:
	return SINGLETON


func present() -> bool:
	if _override != null:
		return true
	return native != null


func fetch() -> Object:
	if _override != null:
		return _override
	return native


# ── the gates ────────────────────────────────────────────────────────────────

## The singleton if the handshake passed, else null. Cheap to call twice:
## `PluginAdapter.attach` is deliberately not memoized, so this file keeps the
## one it took and asks the engine again only when it has nothing.
func plugin() -> Object:
	if node() != null:
		return node()
	return attach()


func vision_consent() -> bool:
	if _consent.is_valid():
		return bool(_consent.call(CONSENT_VISION))
	# Nobody bound a resolver, so nothing is being claimed as denied.
	return true


## THE ONE DOOR EVERY NATIVE CALL GOES THROUGH.
##
## Three refusals and no exceptions: no plugin, a name the Kotlin does not
## declare, or a stand-in that does not implement it. On the real aar the call
## goes out BARE once the name is known to exist — `has_method` is false for
## every `@UsedByGodot` method, so reflecting on the singleton would mean never
## calling it at all (see `scripts/seam.gd`). `fallback` is what a refusal
## answers, so a caller never has to tell "it said no" from "it was not asked".
func _call(method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not METHODS.has(method):
		push_error("ixbody: refused an unknown method '%s' — ixbody/4 has no such door" % method)
		return fallback
	if args.size() != int(METHODS[method]):
		push_error("ixbody: '%s' takes %d argument(s), got %d"
			% [method, int(METHODS[method]), args.size()])
		return fallback
	var got: Object = plugin()
	if got == null:
		return fallback
	# A script stand-in is reflected on; the real JNISingleton never is.
	if _override != null and not got.has_method(method):
		return fallback
	var out: Variant = got.callv(method, args)
	return fallback if out == null else out


## (ixbody/7) The torch on/off: "" when set, else why not ("no flash", "camera in use",
## "no plugin" off Android). Called bare through [_call], never has_method.
func torch_set(on: bool) -> String:
	if plugin() == null:
		return "no plugin"
	return String(_call("torch_set", [on], "no torch door"))


func torch_on() -> bool:
	return bool(_call("torch_on", [], false))


func has_permission() -> bool:
	return bool(_call(CALL_PERMISSION, [], false))


## (B3) No request of its own: the grant is only checked (has_permission).
## The one requester is the shell's Allow all. (pv1) The camera's permission
## is declared once, in addons/ixbody/export_plugin.gd.


## "" when the camera can really be opened here and now; otherwise the FIRST
## shut gate, in the order above.
func why_unavailable() -> String:
	if plugin() == null:
		return REASON_PLUGIN
	if not vision_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	if not _armed and _broker != null and _broker.has_method("holder_of") \
			and String(_broker.call("holder_of", FRONT_LENS)) != "":
		return REASON_BUSY
	return ""


## `{ok, reason}`, the shape every N9 source answers in.
func availability() -> Dictionary:
	var why := why_unavailable()
	if why == "":
		return {"ok": true, "reason": REASON_OK}
	return {"ok": false, "reason": why}


# ── arming ───────────────────────────────────────────────────────────────────

## ARMED, NOT RECORDED — the mic's rule. The lens comes up when the eye is
## SELECTED, because a camera takes a moment and a window whose first second
## has no frame is a voided window. Nothing is opened while a gate is shut.
##
## `rate_hz` is a request, not a promise: it becomes `gesture_every(n)`, frames
## per gesture inference against the window's own [ANALYZED_FPS].
func arm(rate_hz: float = RATE_HZ) -> bool:
	if _armed:
		return true
	var why := why_unavailable()
	if why != "":
		print(LOG_KEY, " arm ok=false version=", _plugin_version(), " calls= (", why, ")")
		return false
	if _broker != null and _broker.has_method("acquire"):
		if not bool(_broker.call("acquire", FRONT_LENS,
				HOLDER_FACE)):
			print(LOG_KEY, " arm ok=false version=", _plugin_version(), " calls= (",
				REASON_BUSY, ")")
			return false
	_connect_signals()
	# THE CALL LIST IS BUILT AS THE CALLS ARE MADE, in the order they are made,
	# so the printed line is a RECORD and not a restatement of the comments
	# below it. The order is `body_sense.gd`/`pose_sense.gd`'s own: the pose
	# lane and its sampling first, then both picture gates, then `start()`.
	var made: Array[String] = []
	# THE POSE LANE BEFORE THE CAMERA. `pose_set` loads two graphs and opens
	# nothing; doing it first means the first window already has a body in it.
	_call(CALL_POSE, [true], false)
	made.append(CALL_POSE)
	_call(CALL_GESTURE_EVERY, [gesture_every_for(rate_hz)])
	made.append(CALL_GESTURE_EVERY)
	# BOTH GATES ON `face_frame`, because the plugin AND-s them: a preview flag
	# alone sends no pixels (IxBody.facePreview / faceHeld). The BACK lens's
	# `preview_set` is deliberately NOT touched — it belongs to IxFinder and
	# turning it on here would arm a lane nobody asked for.
	_call(CALL_FACE_PREVIEW, [true])
	made.append(CALL_FACE_PREVIEW)
	_call(CALL_FACE_HOLD, [true])
	made.append(CALL_FACE_HOLD)
	_call(CALL_START, [])
	made.append(CALL_START)
	_armed = true
	last_arm_calls = made
	print(LOG_KEY, " arm ok=true version=", _plugin_version(), " calls=",
		", ".join(made))
	return true


## Camera frames per gesture inference for a requested rate. At least one:
## `gesture_every(0)` would be a division the plugin has to defend itself from.
static func gesture_every_for(rate_hz: float) -> int:
	if rate_hz <= 0.0:
		return 1
	return maxi(1, int(round(ANALYZED_FPS / rate_hz)))


func disarm() -> void:
	if not _armed:
		return
	# THE PICTURE GATES SHUT BEFORE THE CAMERA DOES, so the last frames of a
	# closing window are not compressed on the way out.
	# The graph's own count, poseFrames/handFrames/handMisses/dropped, read
	# BEFORE the pose lane closes: "0 hands in 400 poses" names a framing
	# problem no window can.
	var stats: String = String(_call(CALL_POSE_STATS, [], "?"))
	_call(CALL_FACE_HOLD, [false])
	_call(CALL_FACE_PREVIEW, [false])
	_call(CALL_POSE, [false], false)
	_call(CALL_STOP, [])
	_disconnect_signals()
	_forget()
	if _broker != null and _broker.has_method("release_door"):
		_broker.call("release_door", FRONT_LENS, HOLDER_FACE)
	_armed = false
	print(LOG_KEY, " disarm ok=true pose_stats=", stats, " calls=", ", ".join([CALL_FACE_HOLD,
		CALL_FACE_PREVIEW, CALL_POSE, CALL_STOP]))


func is_armed() -> bool:
	return _armed


## (port batch 3) LISTEN WITHOUT OPENING. Live's camera is now opened by the original
## seams (scripts/logic/body/body_sense.gd hold_open, pose_sense.gd set_on, as ix64-hexy's
## main.gd _borrow_the_eye does); this adapter only hears the same singleton's signals so
## its cache and [last_fault] stay filled. Makes no plugin call and takes no broker claim.
func listen() -> void:
	_connect_signals()


## (port batch 3) Stop hearing; the cache forgotten. No plugin call.
func unlisten() -> void:
	_disconnect_signals()
	_forget()


## True while the aar says the front lens is actually bound. Not the same as
## [is_armed]: a window can be asked for and not yet open.
func is_running() -> bool:
	return bool(_call(CALL_RUNNING, [], false))


# ── (pv1) the back lens: look, find, preview ─────────────────────────────────

## "" when the back lens may be asked for; else the first shut gate. The
## front lens's broker gate (plugin_busy) is the face's, not the finder's.
func _back_gate() -> String:
	if plugin() == null:
		return REASON_PLUGIN
	if not vision_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	return ""


## One look: one detector pass over one fresh back-camera frame
## (IxBody.look_start); the answer comes back as [found] signals.
func look() -> bool:
	if _back_gate() != "":
		return false
	_connect_back()
	return bool(_call("look_start", [], false))


## Find `label` on the back camera until [find_stop] (IxBody.find_start).
func find(label: String) -> bool:
	if label.strip_edges() == "" or _back_gate() != "":
		return false
	_connect_back()
	return bool(_call("find_start", [label], false))


func find_stop() -> void:
	_call("find_stop", [])
	_disconnect_back()


func find_running() -> bool:
	return bool(_call("find_running", [], false))


## The back lens's preview frames on or off (IxBody.preview_set). Forwards
## pixels that already exist; it opens no camera.
func preview(on: bool) -> void:
	_call("preview_set", [on])


var _back: Object = null


func _connect_back() -> void:
	var got: Object = plugin()
	if got == null or got == _back:
		return
	_disconnect_back()
	for sig: String in BACK_SIGNALS:
		if not got.has_signal(sig):
			print("body: ixbody has no ", sig, " — the finder stays partial")
			continue
		var to := Callable(self, "_on_" + sig)
		if not got.is_connected(sig, to):
			got.connect(sig, to)
	_back = got


func _disconnect_back() -> void:
	if _back == null:
		return
	if is_instance_valid(_back):
		for sig: String in BACK_SIGNALS:
			var to := Callable(self, "_on_" + sig)
			if _back.has_signal(sig) and _back.is_connected(sig, to):
				_back.disconnect(sig, to)
	_back = null


func _on_found_box(label: String, score: float, x: float, y: float, w: float, h: float) -> void:
	_sig_once("found_box", label)
	found.emit(label, score, x, y, w, h)


func _on_find_fault(why: String) -> void:
	last_fault = why
	_sig_once("find_fault", why)
	find_fault.emit(why)


# ── the wiring ───────────────────────────────────────────────────────────────

## Connect once. `_connected` remembers WHICH object was connected, so a plugin
## that was swapped (or a re-attach after a handshake failure) cannot leave a
## dangling Callable behind, and a second `arm()` cannot double-connect.
func _connect_signals() -> void:
	var got: Object = plugin()
	if got == null or got == _connected:
		return
	_disconnect_signals()
	for sig: String in SIGNALS:
		if not got.has_signal(sig):
			print("body: ixbody has no ", sig, " — the reading stays partial")
			continue
		var to := Callable(self, "_on_" + sig)
		if not got.is_connected(sig, to):
			got.connect(sig, to)
	_connected = got


func _disconnect_signals() -> void:
	if _connected == null:
		return
	if is_instance_valid(_connected):
		for sig: String in SIGNALS:
			if not _connected.has_signal(sig):
				continue
			var to := Callable(self, "_on_" + sig)
			if _connected.is_connected(sig, to):
				_connected.disconnect(sig, to)
	_connected = null


func _forget() -> void:
	_face = false
	_face_at = -1.0
	_upright = 0.0
	_upright_at = -1.0
	_wrists = PackedFloat32Array()
	_wrists_at = -1.0
	_marks = PackedFloat32Array()
	_marks_at = -1.0
	_thumb = PackedFloat32Array()
	_thumb_at = -1.0
	_scores = PackedFloat32Array()
	_scores_at = -1.0
	_world = PackedFloat32Array()
	_world_at = -1.0


static func _now_s() -> float:
	return float(Clock.now_ms()) / 1000.0


func _fresh(at_s: float) -> bool:
	return at_s >= 0.0 and (_now_s() - at_s) <= STALE_S


# ── the handlers ─────────────────────────────────────────────────────────────
#
# Every one of them is a pure write into the cache. Nothing here calls the
# plugin back, emits anything, or touches the broker: a signal handler that can
# re-enter the plugin is a signal handler that can deadlock the analysis thread.

## conf, smile, surprise, blink — all 0..1. (lb1) Presence, and the four
## scalars as they came: Live's mood word is read from them
## (scripts/logic/senses/body_read.gd mood). Four floats, never sent on.
func _on_face_seen(conf: float, smile: float, surprise: float,
		blink: float) -> void:
	_sig_once("face_seen")
	_face = true
	_face_at = _now_s()
	_scores = PackedFloat32Array([clampf(conf, 0.0, 1.0), clampf(smile, 0.0, 1.0),
		clampf(surprise, 0.0, 1.0), clampf(blink, 0.0, 1.0)])
	_scores_at = _face_at


func _on_face_gone() -> void:
	_sig_once("face_seen")
	_face = false
	_face_at = _now_s()
	_scores = PackedFloat32Array()
	_scores_at = _face_at


func _on_face_frame(jpeg: PackedByteArray, _w: int, _h: int) -> void:
	_sig_once("face_frame")
	_take_frame(jpeg)


## IxFinder's BACK lens. Taken when it arrives — a lane that opened it is a lane
## that is already looking at the room — but never asked for from here.
func _on_preview_frame(jpeg: PackedByteArray) -> void:
	_sig_once("face_frame")
	_take_frame(jpeg)


func _take_frame(jpeg: PackedByteArray) -> void:
	var thumb := _thumb_from_jpeg(jpeg)
	if thumb.size() != THUMB_N:
		return
	_thumb = thumb
	_thumb_at = _now_s()


## 33 landmarks of (x, y, z, visibility), twice: `world` in metres from the hip
## midpoint, `norm` in [0, 1] fractions of the frame. The posture is taken from
## `norm`, because "how upright" is a question about the picture, not about
## metres — and `norm` is honestly empty when the graph had no image-space list.
func _on_pose_seen(_at_ns: int, world: PackedFloat32Array,
		norm: PackedFloat32Array) -> void:
	_sig_once("pose_seen")
	# (lb1) The world pose as it came, for Live's posture (head over shoulders,
	# in metres: the frame's aspect does not bend it). Never sent on.
	if world.size() == POSE_FLOATS:
		_world = world.duplicate()
		_world_at = _now_s()
	var w := _wrists_from_pose(norm)
	if not w.is_empty():
		_wrists = w
		_wrists_at = _now_s()
	var v := _upright_from_pose(norm)
	if v < 0.0:
		return
	_upright = v
	_upright_at = _now_s()


## 21 landmarks of (x, y, z), WRIST-RELATIVE — see `IxPose.emitHand`. A hand of
## any other length is a hand this seam does not understand and is dropped
## whole, never trimmed into eight plausible pairs.
func _on_hand_seen(_side: String, lms: PackedFloat32Array) -> void:
	_sig_once("hand_seen")
	if lms.size() != HAND_FLOATS:
		return
	var out := PackedFloat32Array()
	out.resize(LANDMARK_N)
	for i in range(LANDMARK_PAIRS):
		# 0.5 + d: the plugin's deltas are fractions of the frame measured from
		# the wrist, so they straddle zero. Half is the wrist, and the mapping
		# is a shift — no scale, so nothing is stretched into looking bigger
		# than it was.
		out[i * 2] = clampf(0.5 + lms[i * 3], 0.0, 1.0)
		out[i * 2 + 1] = clampf(0.5 + lms[i * 3 + 1], 0.0, 1.0)
	_marks = out
	_marks_at = _now_s()


func _on_body_fault(why: String) -> void:
	last_fault = why
	_sig_once("body_fault", why)
	print("body: ixbody fault — ", why)


# ── the derivations ──────────────────────────────────────────────────────────

## 0..1 from the torso, or -1.0 for "this frame does not say".
##
## The shoulder midpoint over the hip midpoint: straight up is 1.0, lying along
## the frame's x axis is 0.0, and the angle in between is linear in the tilt off
## vertical. All four joints must be VISIBLE — an invisible hip is a hip the
## graph placed by habit, and a posture built on one would be a posture the
## person never held.
## Both wrists, image-space, only when the graph actually saw both.
static func _wrists_from_pose(norm: PackedFloat32Array) -> PackedFloat32Array:
	if norm.size() != POSE_FLOATS:
		return PackedFloat32Array()
	for idx in [LM_WRIST_L, LM_WRIST_R]:
		if norm[int(idx) * 4 + 3] < MIN_VISIBILITY:
			return PackedFloat32Array()
	var out := PackedFloat32Array()
	out.resize(4)
	out[0] = clampf(norm[LM_WRIST_L * 4], 0.0, 1.0)
	out[1] = clampf(norm[LM_WRIST_L * 4 + 1], 0.0, 1.0)
	out[2] = clampf(norm[LM_WRIST_R * 4], 0.0, 1.0)
	out[3] = clampf(norm[LM_WRIST_R * 4 + 1], 0.0, 1.0)
	return out


static func _upright_from_pose(norm: PackedFloat32Array) -> float:
	if norm.size() != POSE_FLOATS:
		return -1.0
	for idx in [LM_SHOULDER_L, LM_SHOULDER_R, LM_HIP_L, LM_HIP_R]:
		if norm[int(idx) * 4 + 3] < MIN_VISIBILITY:
			return -1.0
	var sx := (norm[LM_SHOULDER_L * 4] + norm[LM_SHOULDER_R * 4]) * 0.5
	var sy := (norm[LM_SHOULDER_L * 4 + 1] + norm[LM_SHOULDER_R * 4 + 1]) * 0.5
	var hx := (norm[LM_HIP_L * 4] + norm[LM_HIP_R * 4]) * 0.5
	var hy := (norm[LM_HIP_L * 4 + 1] + norm[LM_HIP_R * 4 + 1]) * 0.5
	# Image y runs DOWN, so a torso whose shoulders are above its hips has a
	# POSITIVE rise here.
	var rise := hy - sy
	var run := absf(hx - sx)
	if rise <= 0.0 and run <= 0.0:
		return -1.0
	var tilt := atan2(run, maxf(rise, 0.0))
	return clampf(1.0 - tilt / (PI * 0.5), 0.0, 1.0)


## A JPEG -> 256 luminance floats, or empty. The image is decoded, scaled to
## 16 x 16 and read out; the `Image` goes out of scope on the next line and
## nothing that leaves this function is image-shaped.
static func _thumb_from_jpeg(jpeg: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	# SOI FIRST. `load_jpg_from_buffer` on a blob that is not a JPEG prints two
	# engine errors of its own before returning, and a dropped frame is not an
	# event worth two lines in logcat — the same reason `Preview.jpeg` fails
	# silently on the other side of the boundary.
	if jpeg.size() < 4 or jpeg[0] != 0xFF or jpeg[1] != 0xD8:
		return out
	var img := Image.new()
	if img.load_jpg_from_buffer(jpeg) != OK or img.is_empty():
		return out
	img.resize(THUMB_W, THUMB_W, Image.INTERPOLATE_BILINEAR)
	out.resize(THUMB_N)
	for y in range(THUMB_W):
		for x in range(THUMB_W):
			out[y * THUMB_W + x] = clampf(img.get_pixel(x, y).get_luminance(),
				0.0, 1.0)
	return out


# ── the four readings ────────────────────────────────────────────────────────
#
# EVERY ONE OF THEM IS GATED TWICE: by the four gates above, and by the clock.
# A reading taken while a gate is shut would be a reading taken without consent;
# a reading older than STALE_S would be a reading of a moment that has passed.
# Both answer the empty value — false, 0.0, an empty array — and never a
# plausible one.


func face_on() -> bool:
	if why_unavailable() != "" or not _fresh(_face_at):
		return false
	return _face


## 0..1, clamped here so nothing downstream has to wonder. 0.0 also means "no
## body in frame": this seam has no second way to measure a posture, and an
## invented one would be worse than an honest zero.
func upright() -> float:
	if why_unavailable() != "" or not _fresh(_upright_at):
		return 0.0
	return clampf(_upright, 0.0, 1.0)


## Eight (x, y) pairs, normalised 0..1, in [LANDMARK_NAMES] order — or empty.
## Never padded: a zero landmark is a hand in the frame's corner, and the fly
## would learn that corner as part of the gesture.
func landmarks() -> PackedFloat32Array:
	if why_unavailable() != "" or not _fresh(_marks_at):
		return PackedFloat32Array()
	return _marks.duplicate()


## A 16x16 luminance frame, 0..1, or EMPTY. Anything that is not exactly 256
## cells never reached the cache in the first place: a short frame reshaped or
## padded would be a frame with motion in it that the world never had, and the
## optic lobe would read that motion as real.
## [lx, ly, rx, ry] or empty — see `_wrists`.
func wrists() -> PackedFloat32Array:
	if why_unavailable() != "" or not _fresh(_wrists_at):
		return PackedFloat32Array()
	return _wrists.duplicate()


func thumbnail() -> PackedFloat32Array:
	if why_unavailable() != "" or not _fresh(_thumb_at):
		return PackedFloat32Array()
	return _thumb.duplicate()


## (lb1) [conf, smile, surprise, blink] of the face now, or EMPTY (no face in
## view, a gate shut, or the reading went stale).
func face_scores() -> PackedFloat32Array:
	if why_unavailable() != "" or not _fresh(_scores_at):
		return PackedFloat32Array()
	return _scores.duplicate()


## (lb1) The last world pose (33 x (x, y, z, visibility)), or EMPTY.
func pose_world() -> PackedFloat32Array:
	if why_unavailable() != "" or not _fresh(_world_at):
		return PackedFloat32Array()
	return _world.duplicate()


## The whole seam in one read, so a caller takes ONE set of gated readings
## rather than four that could straddle a consent being switched off.
##
## `{ok, reason, face_on, upright, landmarks, thumbnail, at_s, age_s}` —
## `at_s` is the most recent arrival of anything in the cache and `age_s` how
## long ago that was, so a caller that wants to say "the camera went quiet" can,
## without this file having to guess what quiet means to it.
func read() -> Dictionary:
	var state := availability()
	var newest := maxf(maxf(_face_at, _upright_at), maxf(_marks_at, _thumb_at))
	var age := -1.0 if newest < 0.0 else _now_s() - newest
	if not bool(state["ok"]):
		return {
			"ok": false, "reason": String(state["reason"]),
			"face_on": false, "upright": 0.0, "pose_absent": true,
			"landmarks": PackedFloat32Array(), "thumbnail": PackedFloat32Array(),
			"at_s": newest, "age_s": age,
		}
	return {
		"ok": true, "reason": REASON_OK,
		"face_on": face_on(),
		"upright": upright(),
		# POSE ABSENT IS NOT POSTURE ZERO. `upright` answers 0.0 both for "lying
		# flat" and for "no pose graph ever spoke", and a chip that could not
		# tell them apart would void a face-only window over a body that was
		# simply never in frame. The flag is the difference, said out loud.
		"pose_absent": not _fresh(_upright_at),
		"landmarks": landmarks(),
		"wrists": wrists(),
		"thumbnail": thumbnail(),
		"at_s": newest, "age_s": age,
	}
