extends SceneTree

## N10 step 3 — THE VISION CHIP'S FOUR GATES, IN ORDER, plus its rows and its
## manifest.
##
## The order is the mic's (N9) and it is an ORDER, not a set:
##
##   plugin_unavailable -> consent_missing -> permission_denied -> plugin_busy
##
## Each test below shuts exactly one more gate than the last and asserts the
## FIRST shut one is the one named. A person with no camera plugin must never
## be told they denied a permission they were never asked for.

const VisionSourceScript := preload("res://scripts/logic/senses/learning/sources/vision_source.gd")
const IxBodyAdapterScript := preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")

const RATE_HZ := 32.0
const SAMPLES := 64

var _failures := 0


func _init() -> void:
	_test_gate_order()
	_test_rows_and_manifest()
	_test_window_is_nineteen_rows()
	_test_a_face_only_window_still_samples()
	_test_the_hand_block_is_all_or_none()
	_test_an_empty_frame_is_still_no_sample()
	_test_wrists_absent_is_neutral()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------- stubs
## A stand-in IxBody with the surface the REAL `ixbody/2` has: the same
## signals, the same methods, and not one of the invented getters the first
## draft of the adapter polled. It answers the version handshake honestly, so
## the adapter's own `Seam.check` runs against it exactly as against an aar.
##
## `tick()` is what a camera does: it pushes. Nothing here can be asked for a
## reading, because the aar cannot be either.
class StubBody extends RefCounted:
	signal face_seen(conf: float, smile: float, surprise: float, blink: float)
	signal face_gone()
	signal face_frame(jpeg: PackedByteArray, w: int, h: int)
	signal preview_frame(jpeg: PackedByteArray)
	signal pose_seen(at_ns: int, world: PackedFloat32Array, norm: PackedFloat32Array)
	signal hand_seen(side: String, lms: PackedFloat32Array)
	signal body_fault(why: String)

	var permission := true
	var running := false
	var face := true
	## 21 wrist-relative (x, y, z), the shape `IxPose.emitHand` sends. Set it to
	## anything else to watch the adapter drop it whole.
	var hand := PackedFloat32Array()
	## Whether `tick()` sends a hand at all. False is a person facing their own
	## phone with both hands on it — the case the whole change exists for.
	var hands := true
	## Whether the pose graph's wrist landmarks are visible enough to count.
	## False is a framing the pose graph could not resolve a wrist in.
	var wrists_visible := true
	## Distinct from the neutral 0.5, so a test can tell "the adapter's own
	## reading" from "the neutral vision_source falls back to" apart.
	var wrist_lx := 0.2
	var wrist_ly := 0.3
	var wrist_rx := 0.7
	var wrist_ry := 0.6

	func _init() -> void:
		hand.resize(IxBodyAdapterScript.HAND_FLOATS)
		for i in range(21):
			hand[i * 3] = float(i) * 0.01
			hand[i * 3 + 1] = float(i) * -0.01

	func plugin_version() -> String:
		return IxBodyAdapterScript.REQUIRES

	func has_camera_permission() -> bool:
		return permission

	func start() -> void:
		running = true

	func stop() -> void:
		running = false

	func is_running() -> bool:
		return running

	func face_preview_set(_on: bool) -> void:
		pass

	func face_hold(_on: bool) -> void:
		pass

	func pose_set(on: bool) -> bool:
		return on

	func gesture_every(_n: int) -> void:
		pass

	## One camera frame's worth of signals: a face, a body standing straight up,
	## and a hand.
	func tick() -> void:
		if face:
			face_seen.emit(0.9, 0.0, 0.0, 0.0)
		else:
			face_gone.emit()
		pose_seen.emit(0, PackedFloat32Array(), wrist_pose())
		if hands:
			hand_seen.emit("right", hand)

	## 33 landmarks of (x, y, z, visibility) in normalised image space, with the
	## shoulders straight above the hips — an upright of exactly 1.0.
	static func upright_pose() -> PackedFloat32Array:
		var out := PackedFloat32Array()
		out.resize(IxBodyAdapterScript.POSE_FLOATS)
		for i in range(33):
			out[i * 4] = 0.5
			out[i * 4 + 1] = 0.5
			out[i * 4 + 3] = 1.0
		for idx in [IxBodyAdapterScript.LM_SHOULDER_L,
				IxBodyAdapterScript.LM_SHOULDER_R]:
			out[int(idx) * 4 + 1] = 0.4
		for idx in [IxBodyAdapterScript.LM_HIP_L, IxBodyAdapterScript.LM_HIP_R]:
			out[int(idx) * 4 + 1] = 0.7
		return out

	## The same pose array, with the wrist landmarks set (and visible, unless
	## `wrists_visible` is off) to this stub's own distinct wrist values.
	func wrist_pose() -> PackedFloat32Array:
		var out := upright_pose()
		var vis := 1.0 if wrists_visible else 0.0
		out[IxBodyAdapterScript.LM_WRIST_L * 4] = wrist_lx
		out[IxBodyAdapterScript.LM_WRIST_L * 4 + 1] = wrist_ly
		out[IxBodyAdapterScript.LM_WRIST_L * 4 + 3] = vis
		out[IxBodyAdapterScript.LM_WRIST_R * 4] = wrist_rx
		out[IxBodyAdapterScript.LM_WRIST_R * 4 + 1] = wrist_ry
		out[IxBodyAdapterScript.LM_WRIST_R * 4 + 3] = vis
		return out


## A broker that says the lens is already held by somebody else.
class HeldBroker extends RefCounted:
	func holder_of(_resource: String) -> String:
		return "look"


# ------------------------------------------------------------------- tests
func _test_gate_order() -> void:
	## 1. NO PLUGIN AT ALL. Not consent, not permission — the plugin.
	var absent := _source(null, false, false)
	_check(_reason(absent) == "plugin_unavailable",
		"no plugin -> plugin_unavailable (got %s)" % _reason(absent))

	## 2. A PLUGIN, BUT NO CONSENT. The permission is not even asked about.
	var body := StubBody.new()
	body.permission = false
	var no_consent := _source(body, false, false)
	_check(_reason(no_consent) == "consent_missing",
		"plugin, consent off -> consent_missing (got %s)" % _reason(no_consent))

	## 3. CONSENT, BUT THE OS SAID NO.
	var denied := _source(body, true, false)
	_check(_reason(denied) == "permission_denied",
		"consent on, permission denied -> permission_denied (got %s)" % _reason(denied))

	## 4. EVERY GATE OPEN BUT SOMEBODY ELSE HOLDS THE LENS.
	var body2 := StubBody.new()
	var busy := _source(body2, true, true, HeldBroker.new())
	_check(_reason(busy) == "plugin_busy",
		"another holder -> plugin_busy (got %s)" % _reason(busy))

	## 5. EVERY GATE OPEN.
	var ready := _source(StubBody.new(), true, true)
	_check(_reason(ready) == "ok", "all four gates open -> ok (got %s)" % _reason(ready))
	_check(bool(ready.availability().get("ok", false)), "and availability says ok")

	## ARMING IS GATED TOO: a source whose gate is shut opens no lens.
	no_consent.arm()
	_check(not body.running, "a shut gate arms nothing")
	ready.arm()
	_check(bool(ready.adapter().is_armed()), "an open gate arms the lens")
	ready.disarm()
	_check(not bool(ready.adapter().is_armed()), "and disarm gives it back")


func _test_rows_and_manifest() -> void:
	var manifest: Array = VisionSourceScript.channels()
	_check(manifest.size() == 23, "the manifest is 23 rows (got %d)" % manifest.size())
	var probe := VisionSourceScript.new()
	_check(probe.channel_count() == 23,
		"channel_count() is 23 (got %d)" % probe.channel_count())
	var ids: Array = []
	for entry in manifest:
		ids.append(String((entry as Dictionary)["channel_id"]))
	var want: Array = ["vision.face_on", "vision.upright", "vision.hand_present"]
	for i in range(8):
		want.append("vision.lm_x%d" % i)
		want.append("vision.lm_y%d" % i)
	want.append_array(["vision.wrist_lx", "vision.wrist_ly", "vision.wrist_rx",
		"vision.wrist_ry"])
	_check(ids == want,
		"rows are [face_on, upright, hand_present, lm_x0..lm_y7, wrist_lx..wrist_ry], in that order")
	for entry in manifest:
		var row: Dictionary = entry
		_check_first(String(row["version"]) == "hexy/channel-manifest/1",
			"every row carries hexy/channel-manifest/1")
		_check_first(String(row["family"]) == "continuous", "every row is continuous")
		_check_first(String(row["sensor_input_id"]) == "camera",
			"every row names the camera as its input")
	_check(String((manifest[0] as Dictionary)["unit"]) == "indicator",
		"face_on is an indicator, not a measurement")
	_check(String((manifest[2] as Dictionary)["unit"]) == "indicator",
		"and so is hand_present — a z-scored 'no hand' is a gesture")


func _test_window_is_nineteen_rows() -> void:
	var body := StubBody.new()
	var source := _source(body, true, true)
	source.arm()
	source.start(0.0)
	## Poll across four seconds at the adapter's own 2/s, then a little faster
	## so the 32 Hz grid sits comfortably inside the observed span. The camera
	## PUSHES, so a frame is emitted before each poll — the adapter has nothing
	## to be asked for.
	var t := 0.0
	while t <= 4.0:
		body.tick()
		source.poll(t)
		t += 0.1
	var part: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(part.get("status", "")) == "ok",
		"a polled vision source builds a window (%s)" % String(part.get("status_reason", "")))
	_check((part.get("channels", []) as Array).size() == 23, "the window is [23, T]")
	var tensor: PackedFloat32Array = part.get("tensor", PackedFloat32Array())
	_check(tensor.size() == 23 * SAMPLES, "the tensor is 23 x %d (got %d)"
		% [SAMPLES, tensor.size()])
	_check(absf(tensor[2 * SAMPLES] - 1.0) < 1e-5,
		"row 2 says a hand was there (got %f)" % tensor[2 * SAMPLES])
	_check(absf(tensor[3 * SAMPLES] - 0.5) < 1e-5,
		"row 3 is the wrist, which is 0.5 wrist-relative (got %f)"
			% tensor[3 * SAMPLES])
	_check(absf(tensor[1 * SAMPLES] - 1.0) < 1e-5,
		"row 1 carries the upright reading the torso implied (got %f)"
			% tensor[1 * SAMPLES])
	_check(absf(tensor[0] - 1.0) < 1e-5, "row 0 carries face_on as 1.0")
	_check(absf(tensor[19 * SAMPLES] - 0.2) < 1e-5,
		"row 19 is the left wrist x from the stub's own pose (got %f)"
			% tensor[19 * SAMPLES])
	_check(absf(tensor[20 * SAMPLES] - 0.3) < 1e-5,
		"row 20 is the left wrist y from the stub's own pose (got %f)"
			% tensor[20 * SAMPLES])
	_check(absf(tensor[21 * SAMPLES] - 0.7) < 1e-5,
		"row 21 is the right wrist x from the stub's own pose (got %f)"
			% tensor[21 * SAMPLES])
	_check(absf(tensor[22 * SAMPLES] - 0.6) < 1e-5,
		"row 22 is the right wrist y from the stub's own pose (got %f)"
			% tensor[22 * SAMPLES])

	## THE CLOSE HALF OF THE CONSENT CHECK. A consent withdrawn between START
	## and the window drops what was collected rather than salvaging it.
	source.bind({"consent": func(_key: String) -> bool: return false})
	var voided: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(voided.get("status", "")) == "rejected"
			and String(voided.get("status_reason", "")) == "consent_missing",
		"consent withdrawn mid-recording voids the window")
	source.stop()


## THE DEFECT THIS WHOLE CHANGE CLOSES. A person facing their own phone, both
## hands on it, recorded window after window that ended
## `stop ok=false reason=no_sample_yet` — because the first build dropped every
## frame that did not carry exactly sixteen landmark floats. A FACE IS EVIDENCE.
func _test_a_face_only_window_still_samples() -> void:
	var body := StubBody.new()
	body.hands = false
	var source := _source(body, true, true)
	source.arm()
	source.start(0.0)
	var t := 0.0
	while t <= 4.0:
		body.tick()
		source.poll(t)
		t += 0.1
	var part: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(part.get("status", "")) == "ok",
		"a window with a face and no hand is a window (%s)"
			% String(part.get("status_reason", "")))
	var tensor: PackedFloat32Array = part.get("tensor", PackedFloat32Array())
	_check(tensor.size() == 23 * SAMPLES, "and it is still 23 rows")
	_check(absf(tensor[0] - 1.0) < 1e-5, "row 0 says the face was there")
	_check(absf(tensor[2 * SAMPLES]) < 1e-5,
		"row 2 says the hand was NOT (got %f)" % tensor[2 * SAMPLES])
	var neutral := true
	for r in range(3, 19):
		if absf(tensor[r * SAMPLES] - 0.5) > 1e-5:
			neutral = false
	_check(neutral,
		"and all sixteen landmark rows are the wrist-relative neutral 0.5")
	_check(absf(tensor[19 * SAMPLES] - 0.2) < 1e-5
			and absf(tensor[20 * SAMPLES] - 0.3) < 1e-5
			and absf(tensor[21 * SAMPLES] - 0.7) < 1e-5
			and absf(tensor[22 * SAMPLES] - 0.6) < 1e-5,
		"and the four wrist rows still carry the pose graph's own reading")
	source.stop()


## EIGHT LANDMARKS OR NONE, STILL — but it is the HAND BLOCK that is refused
## whole now, not the frame. A hand of the wrong length is a frame with no hand
## in it, never eight plausible pairs trimmed out of a longer list.
func _test_the_hand_block_is_all_or_none() -> void:
	var body := StubBody.new()
	# Two landmarks, not twenty-one.
	body.hand = PackedFloat32Array([0.1, 0.2, 0.3, 0.4, 0.5, 0.6])
	var source := _source(body, true, true)
	source.arm()
	source.start(0.0)
	var t := 0.0
	while t <= 4.0:
		body.tick()
		source.poll(t)
		t += 0.1
	var part: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(part.get("status", "")) == "ok",
		"a malformed hand no longer voids the window (%s)"
			% String(part.get("status_reason", "")))
	var tensor: PackedFloat32Array = part.get("tensor", PackedFloat32Array())
	_check(absf(tensor[2 * SAMPLES]) < 1e-5,
		"it is reported as NO hand (got %f)" % tensor[2 * SAMPLES])
	var untouched := true
	for r in range(3, 19):
		if absf(tensor[r * SAMPLES] - 0.5) > 1e-5:
			untouched = false
	_check(untouched, "and not one of its six floats reached a landmark row")
	source.stop()


## AND NOTHING AT ALL IS STILL NOTHING. No face, no hand, no frame: a shut
## shutter must not become a row of defaults the fly can learn.
func _test_an_empty_frame_is_still_no_sample() -> void:
	var body := StubBody.new()
	body.face = false
	body.hands = false
	var source := _source(body, true, true)
	source.arm()
	source.start(0.0)
	var t := 0.0
	while t <= 4.0:
		body.tick()
		source.poll(t)
		t += 0.1
	var part: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(part.get("status", "")) == "rejected"
			and String(part.get("status_reason", "")) == "no_sample_yet",
		"an empty frame is no_sample_yet, not a window of neutrals (%s/%s)"
			% [String(part.get("status", "")), String(part.get("status_reason", ""))])
	source.stop()


## WRISTS ABSENT NEVER VOIDS THE WINDOW. Same convention as a hand-absent
## frame: the four wrist rows carry the neutral 0.5, not a rejected window.
func _test_wrists_absent_is_neutral() -> void:
	var body := StubBody.new()
	body.wrists_visible = false
	var source := _source(body, true, true)
	source.arm()
	source.start(0.0)
	var t := 0.0
	while t <= 4.0:
		body.tick()
		source.poll(t)
		t += 0.1
	var part: Dictionary = source.part(RATE_HZ, SAMPLES)
	_check(String(part.get("status", "")) == "ok",
		"a window with no visible wrists is still a window (%s)"
			% String(part.get("status_reason", "")))
	var tensor: PackedFloat32Array = part.get("tensor", PackedFloat32Array())
	_check(tensor.size() == 23 * SAMPLES, "and it is still 23 rows")
	var neutral := true
	for r in range(19, 23):
		if absf(tensor[r * SAMPLES] - 0.5) > 1e-5:
			neutral = false
	_check(neutral, "and all four wrist rows are the neutral 0.5, not a void")
	source.stop()


# ------------------------------------------------------------------ harness
func _source(body: Object, consent: bool, permission: bool,
		broker: Object = null) -> Object:
	if body != null:
		(body as Object).set("permission", permission)
	var adapter = IxBodyAdapterScript.new(body)
	adapter.bind_deps(broker, func(_key: String) -> bool: return consent)
	var source = VisionSourceScript.new()
	source.bind({"consent": func(_key: String) -> bool: return consent})
	source.set_adapter(adapter)
	return source


func _reason(source: Object) -> String:
	return String((source.availability() as Dictionary).get("reason", ""))


var _seen: Dictionary = {}

func _check_first(ok: bool, label: String) -> void:
	if _seen.has(label):
		if not ok:
			_check(false, label)
		return
	_seen[label] = true
	_check(ok, label)


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label)
