extends SceneTree
## OWN TEST (b205b, mock v7): Teach opens on one practice (the journey's step as a stance), the ring
## holds the teachables, a held match finishes the step (done for Reflect, one line, the next step);
## Learn opens on the capture, the ring holds what Hexy learned and one "+", a capture fills a cell
## and grows Hexy; both faces draw the practice, not a menu; the chat one line with no chips.

const PR = preload("res://scripts/integration/model/practice_ring.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const SignPoses = preload("res://scripts/logic/body/sign_poses.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A body whose Havata lines read `sign`.
static func body_of(sign: int) -> PackedFloat32Array:
	var n := PackedFloat32Array()
	n.resize(132)
	for i in range(33):
		n[i * 4] = 0.5
		n[i * 4 + 1] = 0.5
		n[i * 4 + 3] = 0.95
	var put := func(i: int, p: Vector2) -> void:
		n[i * 4] = p.x
		n[i * 4 + 1] = p.y
	put.call(0, Vector2(0.5, 0.18))
	for side in [-1.0, 1.0]:
		var o: int = 0 if side < 0 else 1
		var sh := Vector2(0.5 + side * 0.08, 0.3)
		var hip := Vector2(0.5 + side * 0.06, 0.55)
		var yang := func(line: int) -> bool: return (sign >> line) & 1 == 1
		var thigh: Vector2 = Vector2(0, 1).rotated(-side * (0.0 if yang.call(2) else deg_to_rad(100.0))) * 0.18
		var knee: Vector2 = hip + thigh
		var shin: Vector2 = thigh.normalized().rotated(-side * (0.0 if yang.call(1) else deg_to_rad(120.0))) * 0.17
		var ank: Vector2 = knee + shin
		var foot: Vector2 = (-shin.normalized()).rotated(side * deg_to_rad(110.0 if yang.call(0) else 70.0)) * 0.05
		put.call(11 + o, sh)
		put.call(23 + o, hip)
		put.call(25 + o, knee)
		put.call(27 + o, ank)
		put.call(31 + o, ank + foot)
		var up: Vector2 = Vector2(0, 1).rotated(-side * deg_to_rad(80.0 if yang.call(3) else 5.0)) * 0.12
		var el: Vector2 = sh + up
		var fo: Vector2 = up.normalized().rotated(-side * (0.0 if yang.call(4) else deg_to_rad(120.0))) * 0.11
		var wr: Vector2 = el + fo
		var fi: Vector2 = fo.normalized().rotated(-side * (0.0 if yang.call(5) else deg_to_rad(45.0))) * 0.04
		put.call(13 + o, el)
		put.call(15 + o, wr)
		put.call(19 + o, wr + fi)
	return n


func _initialize() -> void:
	var dir: String = Scratch.make("practice_ring")
	var keep_c: String = Commands.path
	var keep_r: String = RemoteMap.path
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	var m = Model.new()
	m.ring = Fakes.FakeBackend.new()
	m.set_meta("learn_board_signs", SignPoses.new(dir.path_join("signs.json")))
	m.set_meta("journey_hour", 3)  # phase 1, Ordinary World: 41 Decrease first
	m.state = 3
	# TEACH: one practice, the journey's step as a stance
	var pick: String = PR.teach_pick(m)
	check(pick == "step:41", "Teach opens on the journey's step (%s)" % pick)
	var cells: Array = PR.cells(m)
	var ids: Array = cells.map(func(c): return String(c.id))
	check(String(cells[0].id) == "step:41" and bool(cells[0].gold) and ids.has("look") and ids.has("find") and ids.has("person")
		and ids.has("motion") and ids.has("loom") and ids.has("room") and ids.has("form") and ids.any(func(i): return String(i).begins_with("sign:")),
		"the ring holds the step (gold), the vision skills, form and sign (%s)" % str(ids))
	check(cells.size() <= 42, "every teachable fits the ring's 42 cells (%d)" % cells.size())
	var g: Dictionary = PR.guide(m)
	check(String(g.text).begins_with("41 ") and (g.chips as Array).is_empty(), "one line, no chips: %s" % String(g.text))
	var v: Dictionary = PR.view(m)
	check(int(v.sign) == KingWen.bits_of(41) and not (v.figure as Array).is_empty(), "the view: the target's figure")
	check(PR.wants_body(m), "the stance wants the camera on Teach")
	var sign: int = KingWen.bits_of(41)
	var body: PackedFloat32Array = body_of(sign)
	check(int(HavataSign.lines(body).mask) == sign, "the test body reads 41's lines (%d vs %d)" % [int(HavataSign.lines(body).mask), sign])
	var h: Dictionary = PR.teach_feed(m, body_of(sign ^ 63), 1.0, 1000)
	check(float(h.hold) == 0.0, "a body off the stance does not fill the hold")
	h = PR.teach_feed(m, body, 1.0, 2000)
	check(absf(float(h.hold) - 2.0 / 3.0) < 0.01, "one second matched: the hold ring two thirds full (%.2f)" % float(h.hold))
	PR.teach_feed(m, body, 1.0, 3000)
	check(PR.done_hexes(m) == [41], "matched two seconds: step 41 done for Reflect (%s)" % str(PR.done_hexes(m)))
	check(PR.teach_pick(m) == "step:19", "the next step is the practice now (%s)" % PR.teach_pick(m))
	PR.tap(m, {"do": "ring_cell", "id": "sign:%d" % KingWen.bits_of(2)}, 4000)
	check(PR.stance_of(PR.teach_pick(m)) == KingWen.bits_of(2), "a sign cell tapped is the practice")
	PR.tap(m, {"do": "ring_cell", "id": "form"}, 4100)
	check(not PR.wants_body(m) and PR.view(m).has("skill"), "a cell with no stance: no target, the camera let go")

	# LEARN: the capture, the cells, the "+"
	m.state = 4
	var lc: Array = PR.cells(m)
	check(lc.size() == 1 and String(lc[0].id) == "+" and not bool(lc[0].fill), "nothing learned: one empty + cell")
	check(PR.wants_body(m) and String(PR.guide(m).text).contains("+") and (PR.guide(m).chips as Array).is_empty(),
		"Learn opens on the mirror, one line: %s" % String(PR.guide(m).text))
	var lv: Dictionary = PR.view(m)
	check(int(lv.rounds) == 3 and int(lv.caught) == 0, "the capture ring: 3 ticks, none caught")
	PR.tap(m, {"do": "ring_cell", "id": "+"}, 5000)
	var ask: Dictionary = PR.guide(m)
	check(String(ask.text) == "What will you teach me?" and (ask.chips as Array).map(func(c): return c.label) == ["sign", "move", "pose", "sense"],
		"+ asks what to teach, each chip an answer (%s)" % str((ask.chips as Array).map(func(c): return c.label)))
	PR.tap(m, (ask.chips as Array)[0].taps[0], 5010)
	var LB: GDScript = load("res://scripts/integration/model/learn_board.gd")
	var p: Dictionary = LB.practice(m)
	check(not p.is_empty(), "sign starts a capture")
	var still: PackedFloat32Array = body_of(int(p.sign))
	var t: int = 6000
	for round in range(3):
		for k in range(40):
			t += 50
			LB.feed(m, still, t)
		for k in range(10):
			t += 50
			LB.feed(m, PackedFloat32Array(), t)
	check(int(LB.practice(m).get("caught", 0)) == 3, "three holds caught (%d)" % int(LB.practice(m).get("caught", 0)))
	PR.step(m, t)
	var lc2: Array = PR.cells(m)
	check(lc2.size() == 2 and bool(lc2[0].fill) and String(lc2[-1].id) == "+", "the sign learned fills a cell, + stays last (%s)" % str(lc2.map(func(c): return c.id)))
	check(int(m.get_meta("learned_count", 0)) == 1, "Hexy grows: learned_count 1")
	var teach_src: String = FileAccess.get_file_as_string("res://ui/faces/face_teach.gd")
	var learn_src: String = FileAccess.get_file_as_string("res://ui/faces/face_learn.gd")
	check(teach_src.contains("practice_draw.gd\").draw(self, p7, false)") and learn_src.contains("practice_draw.gd\").draw(self, p7, true)"),
		"both faces draw the practice, not the honeycomb, when the v7 view is there")
	Commands.path = keep_c
	RemoteMap.path = keep_r
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)
	quit(1 if failed else 0)
