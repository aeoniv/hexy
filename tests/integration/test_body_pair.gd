extends SceneTree
## (lb1) Live = BODY between two phones: each phone's one handle turns its
## front-camera body sense on, the camera's own landmark and blendshape signals
## (an IxBody stand-in with exactly the plugin's surface, fed landmark sets
## COMPUTED from a head-and-shoulders geometry, tests/senses/test_body_read.gd)
## become posture and mood words, the words feed the sixteen (SensePosture,
## SenseGaze), and a signed summary (two words, conf, at_ms; never an image or a
## point) crosses simulated air to the linked Hexy, whose Live face draws it
## beside its own. Both directions; a camera not granted is refused in words.
## (port batch 3) The camera is opened by the original seams in ix64-hexy's own order
## (body_sense.hold_open: start, face_hold; set_face_preview; pose_sense.set_on: pose_set), so
## "the tap starts the camera" reads the last four calls instead of `calls[-1] == "start"`.
const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const HitTable = preload("res://ui/hit_table.gd")
const BodyLive = preload("res://scripts/integration/body_live.gd")
const BodyRead = preload("res://scripts/logic/senses/body_read.gd")
const BodyFixtures = preload("res://tests/senses/test_body_read.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const IxBodyAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const FlyConnectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"

var failed: bool = false
var clock = Clock.fake(100_000)
var t: int = 100_000
var a_mesh: Object
var b_mesh: Object


## The IxBody surface the adapter speaks (ixbody/4), recording every call.
class FakeBody extends RefCounted:
	signal face_seen(conf: float, smile: float, surprise: float, blink: float)
	signal face_gone()
	signal face_frame(jpeg: PackedByteArray, w: int, h: int)
	signal preview_frame(jpeg: PackedByteArray)
	signal pose_seen(at_ns: int, world: PackedFloat32Array, norm: PackedFloat32Array)
	signal hand_seen(side: String, lms: PackedFloat32Array)
	signal body_fault(why: String)
	var calls: Array = []
	var permission: bool = true
	var running: bool = false
	func plugin_version() -> String:
		return IxBodyAdapterScript.REQUIRES
	func available() -> bool:
		return true
	func has_camera_permission() -> bool:
		return permission
	func start() -> void:
		calls.append("start")
		running = permission
	func stop() -> void:
		calls.append("stop")
		running = false
	func is_running() -> bool:
		return running
	func pose_set(on: bool) -> bool:
		calls.append("pose_set")
		return on
	func gesture_every(_n: int) -> void:
		calls.append("gesture_every")
	func face_preview_set(_on: bool) -> void:
		calls.append("face_preview_set")
	func face_hold(_on: bool) -> void:
		calls.append("face_hold")
	func pose_stats() -> String:
		return "0/0/0/0"


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Clock.use(clock)
	var key_dir: String = Keys.isolate("body_pair")
	var air = Air.new()
	air.auto = false
	FlyConnectome.override_pack_dir = TOY_PACK
	var a_iso: Array = Isolate.paths("body_pair_a")
	var a_receipts: String = "user://test_body_pair_a_receipts.json"
	_receipt_paths(a_iso, a_receipts)
	var a = Ring.new(a_receipts, clock)
	var b_iso: Array = Isolate.paths("body_pair_b")
	var b_receipts: String = "user://test_body_pair_b_receipts.json"
	_receipt_paths(b_iso, b_receipts)
	var b = Ring.new(b_receipts, clock)
	a.config.autosave = false
	b.config.autosave = false
	a_mesh = a.mesh
	b_mesh = b.mesh
	a_mesh.link = air.link()
	b_mesh.link = air.link()
	a_mesh.key = Keys.key(0)
	b_mesh.key = Keys.key(1)
	a_mesh.link_after_ms = 0
	b_mesh.link_after_ms = 0
	check(bool(a.actions._start_mesh().ok) and bool(b.actions._start_mesh().ok), "two real Mesh peers start over simulated air")
	a_mesh.link_after_ms = 0
	b_mesh.link_after_ms = 0
	air.flush()
	_pump(air)
	var a_id: String = a_mesh.my_id()
	var b_id: String = b_mesh.my_id()
	check(a_mesh.is_linked(b_id) and b_mesh.is_linked(a_id), "the two Hexys are linked by signed figures")

	# Each phone's own camera: the plugin's stand-in, behind the real adapter.
	var cam_a := FakeBody.new()
	var cam_b := FakeBody.new()
	a.actions.body.close()
	a.actions.body = BodyLive.new(a_mesh, cam_a)
	b.actions.body.close()
	b.actions.body = BodyLive.new(b_mesh, cam_b)

	# A camera not granted: refused in plain words, nothing opened.
	cam_a.permission = false
	var refused: Dictionary = a.act("body_sense", {"on": true})
	check(not bool(refused.ok) and String(refused.reason).begins_with("the camera is not allowed yet") and cam_a.calls.is_empty(),
		"a camera never allowed is refused in words and never opened: %s" % String(refused.reason))
	cam_a.permission = true

	# A turns on; its camera sees a person sitting up and smiling.
	ProofScript.tail.clear()
	var tail_at: int = 0
	var turned: Dictionary = a.act("body_sense", {"on": true})
	check(bool(turned.ok) and bool(a.actions.body.on) and cam_a.calls.has("start") and cam_a.calls.has("pose_set"),
		"the handle turns A's body sense on: the front camera and the pose graph start")
	check(_said(tail_at, "hexy proof: body_on src=front"), "A logs body_on src=front")
	var upright: PackedFloat32Array = BodyFixtures.pose(0.0, 0.0, 0.0)
	cam_a.pose_seen.emit(0, upright, PackedFloat32Array())
	cam_a.face_seen.emit(0.9, 0.72, 0.1, 0.05)
	a.tick(t)
	check(_said(tail_at, "hexy proof: body_read posture=upright mood=smile conf=0.90"), "A reads upright and smile from its own landmarks")
	check(_said(tail_at, "hexy proof: body_sent " + b_id.left(8)), "A sends its signed summary to B at once")
	air.flush()
	_pump(air)
	check(_said(tail_at, "hexy proof: body_heard %s posture=upright mood=smile" % a_id.left(8)), "B hears A's summary over the signed path")
	b.tick(t)
	var b_view: Dictionary = b.last_tick.get("body", {})
	var peer: Dictionary = b_view.get("peer", {})
	check(String(peer.get("posture", "")) == "upright" and String(peer.get("mood", "")) == "smile" and String(peer.get("id8", "")) == a_id.left(8)
		and (peer.get("lines", []) as Array).size() == 5, "B's tick holds A's reading and its schematic lines %s" % str(peer))
	check(not b_view.get("on", true) and not b_view.has("posture"), "B's own sense stays off: only A's words arrived")

	# The sixteen hear A's posture and face.
	clock.advance_ms(3600)
	t += 3600
	cam_a.pose_seen.emit(0, upright, PackedFloat32Array())
	cam_a.face_seen.emit(0.9, 0.72, 0.1, 0.05)
	a.tick(t)
	var posture_sense: Object = a.senses.sense(Sense.HUMAN, 7)
	var gaze_sense: Object = a.senses.sense(Sense.HUMAN, 5)
	check(posture_sense.present() and posture_sense.score() > 0.6 and String(posture_sense.sentence()) == "sitting up, spine against gravity",
		"SensePosture (human 7) reads A's posture: %s" % String(posture_sense.sentence()))
	check(gaze_sense.present() and String(gaze_sense.sentence()).begins_with("looking at the glass"), "SenseGaze (human 5) reads A's face")

	# B turns on; its person slumps toward the phone, face resting. Both ways.
	ProofScript.tail.clear()
	check(bool(b.act("body_sense", {}).ok) and bool(b.actions.body.on), "B's handle (no 'on': the switch turns) turns B on")
	cam_b.pose_seen.emit(0, BodyFixtures.pose(60.0, 0.0, 0.0), PackedFloat32Array())
	cam_b.face_seen.emit(0.8, 0.1, 0.1, 0.1)
	b.tick(t)
	air.flush()
	_pump(air)
	check(_said(tail_at, "hexy proof: body_read posture=slumped mood=neutral") and _said(tail_at, "hexy proof: body_sent " + a_id.left(8)),
		"B reads slumped and neutral and sends it")
	check(_said(tail_at, "hexy proof: body_heard %s posture=slumped mood=neutral" % b_id.left(8)), "A hears B's summary")
	a.tick(t)
	var a_view: Dictionary = a.last_tick.get("body", {})
	check(String(a_view.get("posture", "")) == "upright" and String((a_view.get("peer", {}) as Dictionary).get("posture", "")) == "slumped",
		"A's tick holds its own reading and B's beside it")
	check((a_view.get("lines", []) as Array).size() == BodyRead.BONES.size() + 1, "A's own lines are the camera's points (%d)" % (a_view.get("lines", []) as Array).size())

	# A's Live face at the A22's and the Fold's sizes: its body, B's, the handle.
	for phone in [Vector2(1080, 2408), Vector2(1812, 2176)]:
		var model = ScreenModel.new()
		model.update(a.last_tick, t)
		model.turn_until_ms = 0
		model.go(2, t)
		model.turn_until_ms = 0
		var screen: Control = Screen.new()
		root.add_child(screen)
		screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
		screen.size = phone
		screen.call("bind", model)
		screen.call("refresh", t)
		clock.advance_ms(1000)
		t += 1000
		screen.call("animate", t)
		screen.call("refresh", t)
		var face: Control = screen.cube.face
		# (gd6 live cleanup, owner) the skeleton owns Live: no own ring and no ring of B's heard
		# body over it (B's summary stays in the tick, checked above)
		check(String(face.get("_drawn_body")) == "" and String(face.get("_drawn_peer")) == "",
			"(gd6 live cleanup) %s: A's Live face draws no body ring over the skeleton" % str(phone))
		var handles: Array = HitTable.collect(screen, "live").map(func(e): return String(e.handle))
		check(not handles.has("body_sense"), "(gd6) %s: no body_sense handle: the sense follows Live; the handle prints as hexy hit: live body_sense" % str(phone))
		screen.free()
		model.ring = null

	# A summary from a Hexy not linked, or carrying points, is not heard.
	var heard_before: Dictionary = a.actions.body._heard.duplicate()
	a.actions.body.hear("not-a-linked-hexy", {"m": "body_read", "posture": "tilted", "mood": "smile", "conf": 0.5, "at_ms": 1})
	var shaped: Dictionary = BodyRead.summary("tilted", "smile", 0.5, 1)
	shaped["m"] = "body_read"
	shaped["pose"] = BodyFixtures.pose(0.0, 25.0, 0.0)
	a.actions.body.hear(b_id, shaped)
	check(a.actions.body._heard == heard_before, "an unlinked sender and a summary carrying a pose are not heard")

	# Off: the camera stops, the sixteen lose the reading, B's drawing ages out.
	ProofScript.tail.clear()
	check(bool(a.act("body_sense", {"on": false}).ok) and not bool(a.actions.body.on) and cam_a.calls[-1] == "stop"
		and _said(tail_at, "hexy proof: body_off"), "the handle turns A off and the camera stops")
	check(a.actions.body.telemetry().is_empty(), "off: no body telemetry reaches the sixteen")
	clock.advance_ms(BodyLive.PEER_FRESH_MS + 1000)
	t += BodyLive.PEER_FRESH_MS + 1000
	b.tick(t)
	check((b.last_tick.get("body", {}).get("peer", {}) as Dictionary).is_empty(), "a summary older than PEER_FRESH_MS is no longer drawn")

	# (lb1 fix) The cube leaves Live: the camera is let go at once, nothing more is sent,
	# and back on Live the ring reads off until the owner taps it again.
	var lm = ScreenModel.new()
	lm.ring = a
	a.tick(t)
	lm.update(a.last_tick, t)
	lm.turn_until_ms = 0
	lm.go(2, t)
	lm.turn_until_ms = 0
	lm.face_tap({"do": "body_sense"}, t)
	check(bool(a.actions.body.on) and cam_a.calls.slice(-4) == ["start", "face_hold", "face_preview_set", "pose_set"], "the ring's tap on Live turns A on again")
	cam_a.pose_seen.emit(0, upright, PackedFloat32Array())
	cam_a.face_seen.emit(0.9, 0.72, 0.1, 0.05)
	a.tick(t)
	lm.update(a.last_tick, t)
	ProofScript.tail.clear()
	lm.go(5, t)
	lm.turn_until_ms = 0
	check(lm.state != 2 and not bool(a.actions.body.on) and cam_a.calls[-1] == "stop" and not bool(cam_a.running)
		and _said(0, "hexy proof: body_off"), "turning the cube away from Live releases the front camera at once")
	for i in range(3):
		clock.advance_ms(BodyLive.RESEND_MS + 500)
		t += BodyLive.RESEND_MS + 500
		cam_a.pose_seen.emit(0, upright, PackedFloat32Array())
		cam_a.face_seen.emit(0.9, 0.72, 0.1, 0.05)
		a.tick(t)
		lm.update(a.last_tick, t)
		air.flush()
		_pump(air)
	check(not _said(0, "hexy proof: body_sent") and not _said(0, "hexy proof: body_read") and a.actions.body.telemetry().is_empty(),
		"on another face no body_read and no body_sent follow, and the sixteen hear nothing")
	lm.go(2, t)
	lm.turn_until_ms = 0
	a.tick(t)
	lm.update(a.last_tick, t)
	check(not bool(a.actions.body.on) and not bool((lm.face_view(2).body as Dictionary).on) and cam_a.calls[-1] == "stop",
		"back on Live the ring reads off: no restart without the owner's tap")
	# The app paused: the sense turns off too, and stays off on return.
	lm.face_tap({"do": "body_sense"}, t)
	check(bool(a.actions.body.on), "the tap turns it on before the pause")
	MotionSeam.off_screen = true
	a.tick(t)
	MotionSeam.off_screen = false
	clock.advance_ms(1000)
	t += 1000
	a.tick(t)
	check(not bool(a.actions.body.on) and cam_a.calls[-1] == "stop", "a paused app releases the camera, and it stays off on return")
	lm.update(a.last_tick, t)
	lm.face_tap({"do": "body_sense"}, t)
	check(bool(a.actions.body.on) and cam_a.calls.slice(-4) == ["start", "face_hold", "face_preview_set", "pose_set"], "after the pause one tap on the ring starts the camera again")
	# Android's dialog answered no while on: the sense stops, says why, and one tap tries again.
	a.tick(t)
	lm.update(a.last_tick, t)
	cam_a.body_fault.emit("camera permission denied")
	clock.advance_ms(1000)
	t += 1000
	a.tick(t)
	lm.update(a.last_tick, t)
	check(not bool(a.actions.body.on) and cam_a.calls[-1] == "stop" and String(lm.chat_line(t).text).contains("denied"),
		"a denial stops the camera and the chat says so")
	lm.face_tap({"do": "body_sense"}, t)
	check(bool(a.actions.body.on) and cam_a.calls.slice(-4) == ["start", "face_hold", "face_preview_set", "pose_set"], "after the denial one tap on the ring starts the camera again")
	lm.face_tap({"do": "body_sense"}, t)
	check(not bool(a.actions.body.on), "and the next tap turns it off")
	# (gd6, build 754: the Fold's pose model did not build, body went off without a word) a model
	# fault stops the sense, the chat says why in one line, and a tap tries again
	lm.face_tap({"do": "body_sense"}, t)
	a.tick(t)
	lm.update(a.last_tick, t)
	cam_a.body_fault.emit("pose model missing or unloadable: IOException: no space left on device")
	clock.advance_ms(1000)
	t += 1000
	a.tick(t)
	lm.update(a.last_tick, t)
	var line: String = String(lm.chat_line(t).text)
	check(not bool(a.actions.body.on) and line.contains("body is off") and line.contains("could not load") and line.contains("tap body to try again"),
		"a model fault: body off, said plainly with a retry (%s)" % line)
	lm.face_tap({"do": "body_sense"}, t)
	check(bool(a.actions.body.on), "the retry tap starts it again")
	lm.ring = null

	a.close()
	b.close()
	FlyConnectome.override_pack_dir = ""
	Isolate.clean(a_iso)
	Isolate.clean(b_iso)
	Keys.release(key_dir)
	quit(1 if failed else 0)


func _said(from: int, prefix: String) -> bool:
	for i in range(from, ProofScript.tail.size()):
		if String(ProofScript.tail[i]).begins_with(prefix):
			return true
	return false


func _pump(air: Object) -> void:
	for _i in range(3):
		a_mesh.pump(t, 3)
		b_mesh.pump(t, 3)
		air.flush()
		a_mesh.pump(t, 3)
		b_mesh.pump(t, 3)


func _receipt_paths(paths: Array, base: String) -> void:
	for suffix in ["", ".feeds.jsonl", ".lines_history.json", ".birth.json", ".allies.json",
			".wallet.json", ".corners.json", ".reply_rate.json", ".relations.json"]:
		paths.append(base + String(suffix))
