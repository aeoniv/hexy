extends SceneTree
## OWN TEST (b205b fix, A22 0709d6f): Teach's stance and Learn's mirror keep the body sense on.
## On the phone the front camera turned on and straight back off every SENSE_RETRY_MS on Teach:
## live_glass lit the body sense for the practice (practice_ring.wants_body) and teach_find's
## pause (build 149) put it out again, so no white skeleton ever reached the gold target.
## Here both nodes run frame by frame on one fake clock over a real BodyLive (a stand-in
## camera) and a real screen model: on Teach with a stance and on Learn the body sense stays on
## (one switch on, no body_off), the pose reaches the practice's mirror, Teach's own camera
## (the centre's switch) still pauses it, and leaving for a face with no practice lets it go.

const BodyLive = preload("res://scripts/integration/body_live.gd")
const LiveGlass = preload("res://scripts/integration/live_glass.gd")
const TeachFind = preload("res://scripts/integration/teach_find.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const PoseSense = preload("res://scripts/logic/body/pose_sense.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const IxBodyAdapterScript = preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
const PR = preload("res://scripts/integration/model/practice_ring.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const SignPoses = preload("res://scripts/logic/body/sign_poses.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


class FakeCam extends RefCounted:
	signal face_seen(conf: float, smile: float, surprise: float, blink: float)
	signal face_gone()
	signal face_frame(jpeg: PackedByteArray, w: int, h: int)
	signal preview_frame(jpeg: PackedByteArray)
	signal pose_seen(at_ns: int, world: PackedFloat32Array, norm: PackedFloat32Array)
	signal hand_seen(side: String, lms: PackedFloat32Array)
	signal body_fault(why: String)
	func plugin_version() -> String:
		return IxBodyAdapterScript.REQUIRES
	func available() -> bool:
		return true
	func has_camera_permission() -> bool:
		return true
	func start() -> void:
		pass
	func stop() -> void:
		pass
	func is_running() -> bool:
		return true
	func pose_set(on: bool) -> bool:
		return on
	func gesture_every(_n: int) -> void:
		pass
	func face_preview_set(_on: bool) -> void:
		pass
	func face_hold(_on: bool) -> void:
		pass
	func pose_stats() -> String:
		return "0/0/0/0"


## The ring's one door to the body sense, as actions.gd's body_sense act.
class BodyRing extends RefCounted:
	var actions: Dictionary = {}
	var ons: int = 0
	var offs: int = 0
	func act(id: String, args: Dictionary) -> Dictionary:
		if id != "body_sense":
			return {"ok": false, "reason": "not here"}
		var want: bool = bool(args.get("on", false))
		if want:
			ons += 1
		else:
			offs += 1
		return actions.body.switch(want, Clock.now_ms(), "")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _norm() -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(PoseSense.POSE_FLOATS)
	for i in range(PoseSense.POSE_POINTS):
		out[i * 4] = 0.5
		out[i * 4 + 1] = 0.2 + float(i) * 0.02
		out[i * 4 + 3] = 1.0
	return out


func _count(prefix: String) -> int:
	var n: int = 0
	for l: Variant in ProofScript.tail:
		if String(l).begins_with(ProofScript.PREFIX + prefix):
			n += 1
	return n


## `ms` of frames, 50 ms apart; true when the body sense was on in every frame.
func _frames(clock: Clock, bl: Object, ms: int) -> bool:
	var always: bool = true
	for k in range(ms / 50):
		clock.advance_ms(50)
		await process_frame
		always = always and bool(bl.on)
	return always


func _run() -> void:
	Consents.store = null
	var clock: Clock = Clock.fake(10_000)
	Clock.use(clock)
	var dir: String = Scratch.make("practice_body")
	var keep_c: String = Commands.path
	var keep_r: String = RemoteMap.path
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	var m = Model.new()
	m.ring = Fakes.FakeBackend.new()
	m.set_meta("learn_board_signs", SignPoses.new(dir.path_join("signs.json")))
	m.set_meta("journey_hour", 3)
	m.state = 3

	var cam := FakeCam.new()
	var bl = BodyLive.new(null, cam)
	var ring := BodyRing.new()
	ring.actions = {"body": bl}
	var glass = LiveGlass.new()
	glass.model_of = func() -> Object: return m
	glass.screen_of = func() -> Object: return null
	glass.ring_of = func() -> Object: return ring
	root.add_child(glass)
	glass.bind(bl)
	var tf: Node = TeachFind.new()
	tf.model_of = func() -> Object: return m
	tf.ring_of = func() -> Object: return ring
	tf.say = func(_line: String) -> void: pass
	root.add_child(tf)
	var world: Node = WorldSense.new()
	root.add_child(world)
	world.set_consent(true)
	tf.bind(world)
	ProofScript.tail.clear()

	# TEACH, the journey's step as a stance: the practice wants the body sense.
	check(PR.wants_body(m), "Teach opens on a stance: the practice wants the body sense")
	await _frames(clock, bl, 300)
	var held: bool = await _frames(clock, bl, 5000)
	check(held, "Teach, 5 s: the body sense stays on in every frame (ons=%d offs=%d)" % [ring.ons, ring.offs])
	check(ring.ons == 1 and ring.offs == 0 and _count("body_off") == 0,
		"...one switch on, never off: no on/off fight with teach_pause (ons=%d offs=%d body_off=%d)" % [ring.ons, ring.offs, _count("body_off")])
	check(_count("teach_pause body=off") == 0, "Teach's practice is not paused")
	cam.pose_seen.emit(1, PoseSense.mock_pose(), _norm())
	var gs: RefCounted = load("res://scripts/integration/gesture_skill.gd").of(m)
	check((gs.get("_pose") as PackedFloat32Array).size() == 132, "the white skeleton's pose reaches the practice's mirror")
	# (b210, A22: Teach's match at 2.6-3.9 fps while Live drew every body) every body reaches the
	# match, even several delivered in one engine frame, and on its arrival, not the next poll
	m.set_meta("teach7_live", true)
	await _frames(clock, bl, 100)
	var f0: int = int((m.get_meta("teach7", {}) as Dictionary).get("frames", 0))
	for k in range(4):
		var n: PackedFloat32Array = _norm()
		n[0] = 0.5 + 0.01 * float(k)
		cam.pose_seen.emit(2 + k, PoseSense.mock_pose(), n)
	var f1: int = int((m.get_meta("teach7", {}) as Dictionary).get("frames", 0))
	check(f1 - f0 == 4, "Teach: four bodies in one engine frame are four match frames, fed on arrival (%d -> %d)" % [f0, f1])
	var gpm: int = int(gs.get("_pose_ms"))
	check(gpm == Clock.now_ms() + 3, "each body its own increasing stamp: the fourth at now + 3 (%d at %d)" % [gpm, Clock.now_ms()])

	# Teach's own camera (the centre's switch): the body sense is paused, and stays paused.
	m.set_meta("teach_cam", true)
	check(not PR.wants_body(m), "Teach's own camera on: the practice does not want the body sense")
	await _frames(clock, bl, 200)
	var offs_at: int = ring.offs
	var ons_at: int = ring.ons
	await _frames(clock, bl, 4000)
	check(not bool(bl.on) and ring.ons == ons_at and ring.offs == offs_at,
		"...the body sense off and left off, no retry fight (ons %d->%d offs %d->%d)" % [ons_at, ring.ons, offs_at, ring.offs])
	# a stance picked again: Teach's camera let go, the body sense back for the practice
	PR.tap(m, {"do": "ring_cell", "id": "sign:5"}, Clock.now_ms())
	check(not bool(m.get_meta("teach_cam", true)) and PR.wants_body(m), "a stance picked: Teach's own camera let go, the body wanted")
	await _frames(clock, bl, 2000)
	check(bool(bl.on), "...and the body sense is on again")

	# LEARN: the mirror keeps it on.
	m.state = 4
	ring.ons = 0
	ring.offs = 0
	ProofScript.tail.clear()
	held = await _frames(clock, bl, 5000)
	check(held and ring.offs == 0 and _count("body_off") == 0, "Learn, 5 s: the body sense stays on (ons=%d offs=%d)" % [ring.ons, ring.offs])

	# Leaving for a face with no practice: released, as Live does.
	m.state = 5
	await _frames(clock, bl, 300)
	check(not bool(bl.on) and _count("body_off") == 1, "leaving for Share: the body sense let go once (body_off=%d)" % _count("body_off"))
	await _frames(clock, bl, 3000)
	check(not bool(bl.on) and ring.ons == 0, "...and not lit again (ons=%d)" % ring.ons)

	# (A22, Connect's chat: "cover 3: near has no skill reader") a sense with no skill reader is
	# the build's note: the chat line is worded, the note never said.
	var Teach: GDScript = load("res://scripts/integration/model/teach.gd")
	m.tick["skills"] = [{"name": "cover 3", "senses": ["near"]}]
	var row: Dictionary = (Teach.view(m).cells as Array)[0]
	Teach.tap(m, {"do": "skill", "row": row}, Teach.view(m), Clock.now_ms())
	check(m._last_said.begins_with("cover 3: ") and not m._last_said.contains("skill reader"),
		"a skill with no reader says it in words, not the build note: %s" % m._last_said)

	Commands.path = keep_c
	RemoteMap.path = keep_r
	Commands.reset_cache()
	RemoteMap.reset_cache()
	tf.queue_free()
	glass.queue_free()
	world.queue_free()
	Clock.use(null)
	await process_frame
	quit(1 if failed else 0)
