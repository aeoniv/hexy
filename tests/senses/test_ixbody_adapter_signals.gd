extends SceneTree

## N10 step 3 — THE ADAPTER AS A SIGNAL SINK, against a fake that has exactly
## the surface `ixbody/2` has and NOTHING ELSE.
##
## THE BUG THIS PINS. The first `ixbody_adapter.gd` polled `face_on()`,
## `last_posture()`, `last_landmarks()`, `last_thumbnail()` and `camera_start()`
## — five methods the real `IxBody.kt` has never had. On a desktop stub that
## was invisible (a `has_method` fence caught it); on a phone it was a SCRIPT
## ERROR twice a second, because a JNISingleton answers `has_method` FALSE for
## every method it owns and the fence therefore opened.
##
## So [FakeBody] below RECORDS EVERY CALL IT RECEIVES, and the last test asserts
## that every recorded name is one `ixbody/2` declares. A future edit that
## invents a method fails here instead of in logcat.

const IxBodyAdapterScript := preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
## (pv1) the shell's hand-in of the IxBody pointer.
const HandIns := preload("res://scripts/integration/hand_ins.gd")

var _failures := 0


func _init() -> void:
	_test_handshake_and_arming()
	_test_face_presence()
	_test_hand_landmarks()
	_test_pose_posture()
	_test_thumbnail_from_a_frame()
	_test_staleness()
	_test_disarm_disconnects()
	_test_no_unknown_method_was_ever_called()
	_test_first_arrival_prints_once()
	_test_arm_order_matches_the_original()
	_test_back_lens_and_hand_in()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------- the fake
## A JNISingleton-shaped stand-in: the same signals, the same methods, the same
## version string. It is a RefCounted rather than a Node because that is what
## the adapter has to cope with either way — it only ever connects and calls.
class FakeBody extends RefCounted:
	signal face_seen(conf: float, smile: float, surprise: float, blink: float)
	signal face_gone()
	signal face_frame(jpeg: PackedByteArray, w: int, h: int)
	signal preview_frame(jpeg: PackedByteArray)
	signal pose_seen(at_ns: int, world: PackedFloat32Array, norm: PackedFloat32Array)
	signal hand_seen(side: String, lms: PackedFloat32Array)
	signal gesture_seen(side: String, label: String)
	signal found_box(label: String, score: float, x: float, y: float, w: float, h: float)
	signal found_frame()
	signal body_fault(why: String)
	## (pv1) the finder's fault, ixbody/3.
	signal find_fault(why: String)

	## EVERY METHOD NAME THAT ARRIVED, in order. The whole point of this class.
	var calls: Array = []
	var permission := true
	var running := false
	var pose := false
	var preview := false
	var held := false
	var every := 0

	func _note(name: String) -> void:
		calls.append(name)

	func plugin_version() -> String:
		_note("plugin_version")
		return IxBodyAdapterScript.REQUIRES

	func available() -> bool:
		_note("available")
		return true

	func has_camera_permission() -> bool:
		_note("has_camera_permission")
		return permission

	func start() -> void:
		_note("start")
		running = true

	func stop() -> void:
		_note("stop")
		running = false

	func is_running() -> bool:
		_note("is_running")
		return running

	func look_start() -> bool:
		_note("look_start")
		return true

	func find_start(_label: String) -> bool:
		_note("find_start")
		return true

	func find_stop() -> void:
		_note("find_stop")

	func find_running() -> bool:
		_note("find_running")
		return false

	func preview_set(on: bool) -> void:
		_note("preview_set")
		preview = on

	func preview_on() -> bool:
		_note("preview_on")
		return preview

	func face_preview_set(on: bool) -> void:
		_note("face_preview_set")
		preview = on

	func face_preview_on() -> bool:
		_note("face_preview_on")
		return preview

	func face_hold(on: bool) -> void:
		_note("face_hold")
		held = on

	func face_held() -> bool:
		_note("face_held")
		return held

	func pose_set(on: bool) -> bool:
		_note("pose_set")
		pose = on
		return on

	func pose_on() -> bool:
		_note("pose_on")
		return pose

	func gesture_every(n: int) -> void:
		_note("gesture_every")
		every = n

	func pose_stats() -> String:
		_note("pose_stats")
		return "0/0/0/0"

	func process_video(_path: String) -> void:
		_note("process_video")

	func video_running() -> bool:
		_note("video_running")
		return false

	## (pv1) ixbody/3's finder frame feed.
	func frame_tap(_every_ms: int) -> void:
		_note("frame_tap")


# -------------------------------------------------------------------- helpers
var _fake: FakeBody = null
var _adapter: Object = null


func _fresh_pair() -> void:
	_fake = FakeBody.new()
	_adapter = IxBodyAdapterScript.new(_fake)
	_adapter.bind_deps(null, func(_key: String) -> bool: return true)


## 33 landmarks of (x, y, z, visibility), all visible, with the torso placed
## where the caller asks. `lean` is how far the shoulders sit sideways of the
## hips as a fraction of the frame; 0.0 is straight up.
static func _pose_norm(lean: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(IxBodyAdapterScript.POSE_FLOATS)
	for i in range(33):
		out[i * 4] = 0.5
		out[i * 4 + 1] = 0.5
		out[i * 4 + 2] = 0.0
		out[i * 4 + 3] = 1.0
	for idx in [IxBodyAdapterScript.LM_SHOULDER_L, IxBodyAdapterScript.LM_SHOULDER_R]:
		out[int(idx) * 4] = 0.5 + lean
		out[int(idx) * 4 + 1] = 0.4
	for idx in [IxBodyAdapterScript.LM_HIP_L, IxBodyAdapterScript.LM_HIP_R]:
		out[int(idx) * 4] = 0.5
		out[int(idx) * 4 + 1] = 0.7
	return out


## 21 landmarks of (x, y, z), wrist-relative, the shape `IxPose.emitHand` sends.
static func _hand() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(IxBodyAdapterScript.HAND_FLOATS)
	for i in range(21):
		out[i * 3] = float(i) * 0.01
		out[i * 3 + 1] = float(i) * -0.01
		out[i * 3 + 2] = 0.0
	return out


## A real JPEG, made here rather than checked in: the adapter's decode path is
## the thing under test and a hand-written byte blob would exercise the failure
## branch instead.
static func _jpeg() -> PackedByteArray:
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.5, 0.5, 0.5))
	return img.save_jpg_to_buffer(0.9)


# --------------------------------------------------------------------- tests
func _test_handshake_and_arming() -> void:
	_fresh_pair()
	_check(_adapter.why_unavailable() == "",
		"a fake answering ixbody/2 opens every gate (got '%s')" % _adapter.why_unavailable())
	_check(_adapter.arm(), "arming succeeds")
	_check(_fake.running, "and the aar's own start() was the thing called")
	_check(_fake.held and _fake.preview,
		"both gates on face_frame are opened, because the plugin AND-s them")
	_check(_fake.pose, "the pose lane is switched on, so a posture can exist")
	_check(_fake.every == IxBodyAdapterScript.gesture_every_for(
			IxBodyAdapterScript.RATE_HZ),
		"the default rate became gesture_every(%d), got %d"
			% [IxBodyAdapterScript.gesture_every_for(IxBodyAdapterScript.RATE_HZ),
				_fake.every])

	## A RATE PASSED TO arm() IS A gesture_every, not a hertz the plugin never had.
	_fresh_pair()
	_adapter.arm(1.0)
	_check(_fake.every == IxBodyAdapterScript.gesture_every_for(1.0),
		"arm(1.0) -> gesture_every(%d), got %d"
			% [IxBodyAdapterScript.gesture_every_for(1.0), _fake.every])

	## ARMING TWICE CONNECTS ONCE. A doubled connection would double every
	## reading and Godot would print an error on the second connect.
	_fresh_pair()
	_adapter.arm()
	var before: int = _fake.calls.size()
	_check(_adapter.arm(), "a second arm() is a no-op that still says yes")
	_check(_fake.calls.size() == before, "and it speaks to the plugin not at all")
	_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
	_check(_adapter.face_on(), "one emit, one face — not two handlers")


func _test_face_presence() -> void:
	_fresh_pair()
	_adapter.arm()
	_check(not _adapter.face_on(), "before any signal there is no face, not a guess")
	_fake.face_seen.emit(0.8, 0.1, 0.0, 0.2)
	_check(_adapter.face_on(), "face_seen -> face_on")
	_fake.face_gone.emit()
	_check(not _adapter.face_on(), "face_gone -> no face")
	var seen: Dictionary = _adapter.read()
	_check(bool(seen["ok"]) and not bool(seen["face_on"]),
		"and one gated read says the same thing")


func _test_hand_landmarks() -> void:
	_fresh_pair()
	_adapter.arm()
	_fake.hand_seen.emit("right", _hand())
	var marks: PackedFloat32Array = _adapter.landmarks()
	_check(marks.size() == IxBodyAdapterScript.LANDMARK_N,
		"hand_seen -> eight (x, y) pairs (got %d floats)" % marks.size())
	var in_range := true
	for v in marks:
		if v < 0.0 or v > 1.0:
			in_range = false
	_check(in_range, "every landmark is inside 0..1")
	_check(absf(marks[0] - 0.5) < 1e-5 and absf(marks[1] - 0.5) < 1e-5,
		"landmark 0 is the WRIST, and wrist-relative means it sits at 0.5, 0.5")
	_check(absf(marks[2] - 0.51) < 1e-5,
		"landmark 1 is thumb_cmc, shifted by its own delta (got %f)" % marks[2])

	## A HAND OF THE WRONG LENGTH IS DROPPED WHOLE, never trimmed into eight
	## plausible pairs.
	_fresh_pair()
	_adapter.arm()
	_fake.hand_seen.emit("right", PackedFloat32Array([0.1, 0.2, 0.3]))
	_check(_adapter.landmarks().size() == 0,
		"a hand that is not 63 floats leaves the cache empty")


func _test_pose_posture() -> void:
	_fresh_pair()
	_adapter.arm()
	_check(_adapter.upright() == 0.0, "no pose yet is an honest zero")
	_fake.pose_seen.emit(1_000, PackedFloat32Array(), _pose_norm(0.0))
	_check(absf(_adapter.upright() - 1.0) < 1e-5,
		"shoulders straight above hips -> 1.0 (got %f)" % _adapter.upright())
	_fake.pose_seen.emit(2_000, PackedFloat32Array(), _pose_norm(0.3))
	var leaning: float = _adapter.upright()
	_check(leaning > 0.0 and leaning < 1.0,
		"a lean is between the two, not either (got %f)" % leaning)

	## AN INVISIBLE HIP IS NOT A POSTURE. The frame is refused and the last
	## good reading stands rather than being overwritten with a guess.
	var blind := _pose_norm(0.0)
	blind[IxBodyAdapterScript.LM_HIP_L * 4 + 3] = 0.1
	_fake.pose_seen.emit(3_000, PackedFloat32Array(), blind)
	_check(absf(_adapter.upright() - leaning) < 1e-5,
		"a frame whose joints are guesses changes nothing")

	## AN EMPTY IMAGE-SPACE LIST IS HONEST EMPTY, and says nothing at all.
	_fake.pose_seen.emit(4_000, PackedFloat32Array(), PackedFloat32Array())
	_check(absf(_adapter.upright() - leaning) < 1e-5,
		"an empty norm array is silence, not zero")


func _test_thumbnail_from_a_frame() -> void:
	_fresh_pair()
	_adapter.arm()
	_check(_adapter.thumbnail().size() == 0, "no frame yet, no thumbnail")
	_fake.face_frame.emit(_jpeg(), 64, 64)
	var thumb: PackedFloat32Array = _adapter.thumbnail()
	_check(thumb.size() == IxBodyAdapterScript.THUMB_N,
		"face_frame -> 256 luminance cells (got %d)" % thumb.size())
	var mid := true
	for v in thumb:
		if v < 0.0 or v > 1.0:
			mid = false
	_check(mid, "and every cell is 0..1")

	## THE BACK LENS'S PREVIEW IS TAKEN TOO when a lane already opened it.
	_fresh_pair()
	_adapter.arm()
	_fake.preview_frame.emit(_jpeg())
	_check(_adapter.thumbnail().size() == IxBodyAdapterScript.THUMB_N,
		"preview_frame fills the same cache")

	## RUBBISH IS NOT A PICTURE. A blob that does not decode leaves the cache
	## alone rather than filling it with a black frame the lobe would read as
	## a room with the lights off.
	_fresh_pair()
	_adapter.arm()
	_fake.preview_frame.emit(PackedByteArray([1, 2, 3, 4]))
	_check(_adapter.thumbnail().size() == 0, "an undecodable frame is no frame")


func _test_staleness() -> void:
	_fresh_pair()
	_adapter.arm()
	_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
	_fake.hand_seen.emit("right", _hand())
	_fake.pose_seen.emit(1_000, PackedFloat32Array(), _pose_norm(0.0))
	_fake.face_frame.emit(_jpeg(), 64, 64)
	var fresh: Dictionary = _adapter.read()
	_check(bool(fresh["face_on"]) and (fresh["landmarks"] as PackedFloat32Array).size() == 16
			and (fresh["thumbnail"] as PackedFloat32Array).size() == 256
			and float(fresh["upright"]) > 0.0,
		"a fresh cache reads as four live readings")
	_check(float(fresh["age_s"]) >= 0.0 and float(fresh["age_s"]) < 1.0,
		"and carries an age (got %f)" % float(fresh["age_s"]))

	## AGE THE CACHE PAST THE GAP RULE. 1.5 s is the number `vision_source.gd`
	## voids a window over, so the two must agree.
	## The engine's clock starts at zero, so a stamp "1.6 s ago" is only a real
	## instant once 1.6 s of it have happened. Wait for the clock rather than
	## inventing a negative one — a negative stamp is the cache's own "never",
	## and a test that used it would be testing the wrong branch.
	var want := int((IxBodyAdapterScript.STALE_S + 0.3) * 1000.0)
	if Time.get_ticks_msec() < want:
		OS.delay_msec(want - Time.get_ticks_msec())
	var old := float(Time.get_ticks_msec()) / 1000.0 - IxBodyAdapterScript.STALE_S - 0.1
	for field in ["_face_at", "_upright_at", "_marks_at", "_thumb_at"]:
		_adapter.set(field, old)
	_check(not _adapter.face_on(), "a stale face is no face")
	_check(_adapter.upright() == 0.0, "a stale posture is 0.0")
	_check(_adapter.landmarks().size() == 0, "stale landmarks are empty")
	_check(_adapter.thumbnail().size() == 0, "a stale thumbnail is empty")
	var stale: Dictionary = _adapter.read()
	_check(bool(stale["ok"]), "the GATE is still open — staleness is not a gate")
	_check(not bool(stale["face_on"]) and float(stale["age_s"]) > IxBodyAdapterScript.STALE_S,
		"but the read is empty and says how old it is (face=%s age=%f)"
			% [str(stale["face_on"]), float(stale["age_s"])])


func _test_disarm_disconnects() -> void:
	_fresh_pair()
	_adapter.arm()
	_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
	_check(_adapter.face_on(), "armed, the face arrives")
	_adapter.disarm()
	_check(not _adapter.is_armed(), "disarm gives the door back")
	_check(not _fake.running, "and the aar's stop() was called")
	_check(not _fake.held and not _fake.preview,
		"both picture gates are shut before the camera is")
	_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
	_check(not _adapter.face_on(),
		"a signal after disarm reaches nobody — the handler is disconnected")
	_adapter.disarm()
	_check(true, "disarming twice is silently nothing")


func _test_no_unknown_method_was_ever_called() -> void:
	## Everything the adapter can be asked to do, in one go, against one fake.
	_fresh_pair()
	_adapter.availability()
	_adapter.arm()
	_adapter.is_running()
	_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
	_fake.hand_seen.emit("right", _hand())
	_fake.pose_seen.emit(1_000, PackedFloat32Array(), _pose_norm(0.0))
	_fake.face_frame.emit(_jpeg(), 64, 64)
	_adapter.read()
	_adapter.face_on()
	_adapter.upright()
	_adapter.landmarks()
	_adapter.thumbnail()
	_adapter.disarm()

	var unknown: Array = []
	for name in _fake.calls:
		if not IxBodyAdapterScript.METHODS.has(String(name)):
			unknown.append(name)
	_check(unknown.is_empty(),
		"every method the adapter called exists on ixbody/2 (strays: %s)" % str(unknown))

	## AND THE FIVE INVENTED ONES ARE GONE BY NAME, because those five are the
	## bug this test was written for.
	var invented := ["face_on", "last_posture", "last_landmarks",
		"last_thumbnail", "camera_start", "camera_stop"]
	var ghosts: Array = []
	for name in invented:
		if _fake.calls.has(name) or IxBodyAdapterScript.METHODS.has(name):
			ghosts.append(name)
	_check(ghosts.is_empty(),
		"the invented surface is neither called nor declared (found: %s)" % str(ghosts))


## EVERY SIGNAL KIND ANNOUNCES ITSELF ONCE. The Fold run this was written for
## produced `no_sample_yet` on every window with NOTHING in logcat to say
## whether a single plugin signal had ever crossed the boundary — and a face at
## 2/s means the announcement has to be once, or it is a log file of its own.
func _test_first_arrival_prints_once() -> void:
	_fresh_pair()
	_adapter.arm()
	_check((_adapter.get("sig_prints") as Dictionary).is_empty(),
		"an armed adapter that has heard nothing has announced nothing")
	for i in range(5):
		_fake.face_seen.emit(0.9, 0.0, 0.0, 0.0)
		_fake.face_gone.emit()
		_fake.pose_seen.emit(i, PackedFloat32Array(), _pose_norm(0.0))
		_fake.hand_seen.emit("right", _hand())
		_fake.face_frame.emit(_jpeg(), 64, 64)
		_fake.preview_frame.emit(_jpeg())
		_fake.body_fault.emit("face graph: boom")
	var prints: Dictionary = _adapter.get("sig_prints")
	var want := ["face_seen", "pose_seen", "hand_seen", "face_frame", "body_fault"]
	for kind in want:
		_check(int(prints.get(kind, 0)) == 1,
			"'%s' announced exactly once over five frames (got %d)"
				% [kind, int(prints.get(kind, 0))])
	_check(prints.size() == want.size(),
		"and nothing else announced itself (%s)" % str(prints.keys()))
	_check(_adapter.get("last_fault") == "face graph: boom",
		"the fault is remembered as well as said")


## THE ARM SEQUENCE IS THE ORIGINAL'S. `body_sense.gd` calls `face_preview_set`
## and `face_hold` and then `start()`; `pose_sense.gd` calls `pose_set` and
## `gesture_every`. This seam makes all five, and the lane that loads graphs
## goes first so the first window already has a body in it.
func _test_arm_order_matches_the_original() -> void:
	_fresh_pair()
	_adapter.arm()
	var made: Array = _adapter.get("last_arm_calls")
	_check(made == ["pose_set", "gesture_every", "face_preview_set",
			"face_hold", "start"],
		"arm() is pose_set, gesture_every, face_preview_set, face_hold, start (got %s)"
			% str(made))
	## A SHUT GATE ARMS NOTHING AND RECORDS NOTHING.
	_fresh_pair()
	_adapter.bind_deps(null, func(_key: String) -> bool: return false)
	_check(not _adapter.arm(), "a shut consent gate refuses to arm")
	_check((_adapter.get("last_arm_calls") as Array).is_empty(),
		"and made no call on the way out")


# ------------------------------------------------------------------ harness
func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label)


## (pv1) THE BACK LENS'S DOORS AND THE HANDED-IN POINTER. look/find go out as
## look_start/find_start behind the gates; found_box and find_fault come back
## as `found` and `find_fault`; find_stop disconnects them; a pointer the shell
## hands in is the one spoken to, and a stale one is refused.
func _test_back_lens_and_hand_in() -> void:
	_fresh_pair()
	var boxes: Array = []
	var faults: Array = []
	_adapter.found.connect(func(l: String, sc: float, _x: float, _y: float, _w: float, _h: float):
		boxes.append([l, sc]))
	_adapter.find_fault.connect(func(w: String): faults.append(w))
	_check(_adapter.look() and _fake.calls.has("look_start"), "(pv1) look() -> look_start")
	_fake.found_box.emit("cup", 0.8, 0.1, 0.2, 0.3, 0.4)
	_check(boxes == [["cup", 0.8]], "(pv1) found_box passes through as found (%s)" % str(boxes))
	_check(_adapter.find("cup") and _fake.calls.has("find_start"), "(pv1) find(label) -> find_start")
	_check(not _adapter.find("  "), "(pv1) an empty label finds nothing")
	_fake.find_fault.emit("model_missing")
	_check(faults == ["model_missing"] and _adapter.last_fault == "model_missing", "(pv1) find_fault passes through")
	_adapter.preview(true)
	_check(_fake.preview, "(pv1) preview(true) -> preview_set(true)")
	_adapter.find_stop()
	_check(_fake.calls.has("find_stop") and _fake.found_box.get_connections().is_empty(),
		"(pv1) find_stop -> find_stop, and the back lens's signals are dropped")
	_fresh_pair()
	_fake.permission = false
	_check(not _adapter.look() and not _adapter.find("cup") and not _fake.calls.has("look_start")
		and not _fake.calls.has("find_start"), "(pv1) no camera grant: no look, no find")
	_check(not _adapter.has_method("request_permission"), "(pv1) the grant is only checked: no request of its own")
	# The hand-in.
	_check(HandIns.ixbody() == null and IxBodyAdapterScript.native == null, "(pv1) no IxBody singleton here: the hand-in is null")
	var fake := FakeBody.new()
	IxBodyAdapterScript.native = fake
	var handed: Object = IxBodyAdapterScript.new()
	handed.bind_deps(null, func(_key: String) -> bool: return true)
	var ok_handed: bool = handed.plugin() == fake and handed.arm()
	IxBodyAdapterScript.native = null
	_check(ok_handed and fake.running, "(pv1) a handed-in pointer is the one armed")
