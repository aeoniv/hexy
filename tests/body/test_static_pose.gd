extends SceneTree
## (b204, owner: "always not detected pose") THE STATIC POSE: a still stance held 1 s is caught (its
## mean frame); nobody in view is never caught; a moving body is never stable; the hold rests after
## a catch. THE BOARD: 64 cells, upper trigram rows, lower trigram columns, King Wen order, each
## sign once; every sign has a figure. PRACTISE ON THE BOARD: three still holds teach the sign
## (sign_poses: your own version), the round dots count, the limbs light when the lines match.
## THE FORM: built by taps in order, named in the chat, run as the game's quest in that order.
const StaticPose := preload("res://scripts/logic/body/static_pose.gd")
const SignBoard := preload("res://scripts/logic/body/sign_board.gd")
const SignPoses := preload("res://scripts/logic/body/sign_poses.gd")
const LearnBoard := preload("res://scripts/integration/model/learn_board.gd")
const Forms := preload("res://scripts/logic/q6/forms.gd")
const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A standing body, all joints seen; `jit` moves every joint by up to that much.
func body(jit: float, seed_v: int, vis: float = 1.0) -> PackedFloat32Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var n := PackedFloat32Array()
	for i in range(33):
		var x: float = 0.5 + 0.08 * sin(float(i) * 1.3)
		var y: float = 0.15 + float(i) / 45.0
		n.append_array([x + r.randf_range(-jit, jit), y + r.randf_range(-jit, jit), 0.0, vis])
	for p in [[11, 0.45, 0.4], [12, 0.55, 0.4], [23, 0.46, 0.7], [24, 0.54, 0.7]]:
		n[int(p[0]) * 4] = float(p[1]) + r.randf_range(-jit, jit)
		n[int(p[0]) * 4 + 1] = float(p[2]) + r.randf_range(-jit, jit)
	return n


class FakeGame extends RefCounted:
	var signs = null
	var forms = null
	var quest: Dictionary = {}
	var given: Array = []
	func _give(q: Dictionary) -> void:
		quest = q
		given.append(q)


class FakeModel extends Object:
	var state: int = 4
	var lines: Array = []
	var tick: Dictionary = {}
	var acts: Array = []
	func _dict(k: String) -> Dictionary:
		return tick.get(k, {}) if tick.get(k) is Dictionary else {}
	func act(id: String, args: Dictionary = {}) -> Dictionary:
		acts.append([id, args])
		return {"ok": true}
	func say(t: String, _n: int = 0, _a = null, _b = null, _c = null) -> void:
		lines.append(t)
	func go(s: int, _n: int) -> void:
		state = s


func _initialize() -> void:
	# ── the hold ──
	var h = StaticPose.new()
	var got: Dictionary = {}
	for k in range(40):
		var r: Dictionary = h.feed(body(0.002, k), k * 33)
		if String(r.phase) == "caught":
			got = r
			break
	check(not got.is_empty() and (got.pose as PackedFloat32Array).size() == 132, "a still stance held 1 s is caught, its mean frame kept")
	var h2 = StaticPose.new()
	var away: bool = true
	for k in range(60):
		away = away and String(h2.feed(body(0.002, k, 0.1), k * 33).phase) == "away"
	check(away, "nobody in view: never caught (away)")
	var h3 = StaticPose.new()
	var caught3: bool = false
	var moving: int = 0
	for k in range(90):
		var r3: Dictionary = h3.feed(body(0.08, k), k * 33)
		caught3 = caught3 or String(r3.phase) == "caught"
		moving += 1 if String(r3.phase) == "moving" else 0
	check(not caught3 and moving > 60, "a moving body is never stable (moving %d of 90)" % moving)
	var h4 = StaticPose.new()
	var n_caught: int = 0
	for k in range(150):
		if String(h4.feed(body(0.002, k), k * 33).phase) == "caught":
			n_caught += 1
	check(n_caught == 2, "after a catch the hold rests %d ms: 2 catches in 5 s (%d)" % [StaticPose.REST_MS, n_caught])
	# ── the board ──
	var cells: Array = SignBoard.cells()
	var seen: Dictionary = {}
	for c: Dictionary in cells:
		seen[int(c.sign)] = true
	check(cells.size() == 64 and seen.size() == 64, "64 cells, each sign once")
	check(int(cells[0].sign) == 63 and int(cells[0].kw) == 1 and SignBoard.sign_at(4, 4) == 0 and KingWen.number(0) == 2,
		"row 0 col 0 is Heaven over Heaven (King Wen 1); Earth over Earth is King Wen 2")
	check(SignBoard.sign_at(0, 1) == (7 << 3 | 1) and SignBoard.sign_at(1, 0) == (1 << 3 | 7), "rows the upper trigram, columns the lower, King Wen trigram order")
	var inv: bool = true
	for c2: Dictionary in cells:
		var at: Vector2i = SignBoard.cell_of(int(c2.sign))
		inv = inv and at == Vector2i(int(c2.col), int(c2.row)) and SignBoard.figure(int(c2.sign)).size() == 6
	check(inv, "every cell's sign finds its cell back, every sign has a stick figure")
	# (owner 2026-12-06) two legs from the front: a rest-leg sign is symmetric, a lifted one has one leg higher
	var rest18: Array = SignBoard.figure(KingWen.bits_of(18))
	var rl: PackedVector2Array = rest18[1]
	var rr: PackedVector2Array = rest18[2]
	var sym: bool = rest18.size() == 6 and rl.size() == 4 and rr.size() == 4
	for k in range(4):
		sym = sym and absf(rl[k].x + rr[k].x) < 1e-4 and absf(rl[k].y - rr[k].y) < 1e-4
	check(sym and rl[2].y > 1.5 and rr[0].x - rl[0].x > 0.1, "a rest-leg sign (18): two straight legs, mirror images, slightly apart")
	var up17: Array = SignBoard.figure(KingWen.bits_of(17))
	var ul: PackedVector2Array = up17[1]
	var ur: PackedVector2Array = up17[2]
	check(up17.size() == 6 and ur[1].y < ul[1].y - 0.5 and ur[2].y < ul[2].y - 0.3 and ul[2].y > 1.5,
		"a lifted-leg sign (17): the right knee and foot higher than the standing left leg (knees %.2f / %.2f)" % [ur[1].y, ul[1].y])
	check(SignBoard.limbs([1, 0, -1, 1, 1, 0], 0b011001) == [1, 1, -1, 1, 1, 1], "the limbs light where the body's lines match the sign")
	# ── practise on the board ──
	var dir: String = Scratch.make("board")
	var m := FakeModel.new()
	var g := FakeGame.new()
	g.signs = SignPoses.new(dir.path_join("sign_poses.json"))
	g.forms = Forms.FormStore.new(dir.path_join("forms.json"))
	m.set_meta("hexy_game", g)
	LearnBoard.show(m, 0)
	check(LearnBoard.open(m) and (LearnBoard.view(m).cells as Array).size() == 64, "Body opens the board of 64")
	LearnBoard.tap(m, {"do": "learn_board", "sign": 12}, 0)
	var t: int = 0
	for k in range(400):
		t += 33
		LearnBoard.feed(m, body(0.002, k), t)
		if int(LearnBoard.practice(m).get("caught", 0)) >= 3:
			break
	var p: Dictionary = LearnBoard.practice(m)
	check(int(p.caught) == 3 and String(p.phase) == "learned" and bool(g.signs.card(12).own), "three still holds: the round dots full, sign 12 is yours")
	check(bool((LearnBoard.view(m).cells as Array).filter(func(c): return int(c.sign) == 12)[0].learned), "the learned pose is bright on the board")
	LearnBoard.feed(m, body(0.002, 1, 0.1), t + 33)
	check(String(LearnBoard.practice(m).phase) == "away" and (LearnBoard.practice(m).skeleton as Array).is_empty(), "nobody in view: away, no skeleton drawn")
	# ── the form ──
	LearnBoard.tap(m, {"do": "learn_board", "set": "back"}, t)
	LearnBoard.tap(m, {"do": "learn_board", "set": "form"}, t)
	for s in [5, 12, 40]:
		LearnBoard.tap(m, {"do": "learn_board", "sign": s}, t)
	check(LearnBoard.form(m) == [5, 12, 40], "the form keeps the taps in order")
	LearnBoard.tap(m, {"do": "learn_board", "set": "save"}, t)
	check(LearnBoard.name_typed(m, "Morning", t) and (g.forms.all().get("morning", []) as Array).map(func(x): return int(x)) == [5, 12, 40], "named in the chat, saved in the form store")
	LearnBoard.tap(m, {"do": "learn_board", "set": "run"}, t)
	check(g.given.size() == 1 and Array(g.quest.poses) == [5, 12, 40] and String(g.quest.check) == "pose", "run gives the form as the game's pose quest, in order")
	# the run: each stance held in order moves the quest on, then it is done (the game pays its XP)
	var q: Dictionary = g.quest
	Forms.step(q, 12, 5.0)
	check(int(q.at) == 0, "a stance out of order does not count")
	for s2 in [5, 12, 40]:
		Forms.step(q, s2, Forms.HOLD_S)
	check(Forms.done(q), "held in order: the form is done")
	# (b204, Fold: body_off one tick after the board lit the camera: Live's tick let it go on Learn)
	var Live = load("res://scripts/integration/model/live.gd")
	var m2 := FakeModel.new()
	var g2 := FakeGame.new()
	g2.signs = g.signs
	g2.forms = g.forms
	m2.set_meta("hexy_game", g2)
	LearnBoard.show(m2, 0)
	LearnBoard.tap(m2, {"do": "learn_board", "sign": 3}, 0)
	m2.tick = {"body": {"on": true}}
	Live.tick(m2, 100)
	check(not m2.acts.any(func(a): return String(a[0]) == "body_sense"), "practising on the board keeps the camera on Learn %s" % str(m2.acts))
	LearnBoard.tap(m2, {"do": "learn_board", "set": "back"}, 100)
	# (b205b, mock v7) Learn keeps its mirror after a practice; the camera is let go off Learn
	Live.tick(m2, 200)
	check(not m2.acts.any(func(a): return String(a[0]) == "body_sense" and not bool(a[1].get("on", true))), "practice over: Learn's mirror keeps the camera")
	m2.state = 5
	Live.tick(m2, 300)
	check(m2.acts.any(func(a): return String(a[0]) == "body_sense" and not bool(a[1].get("on", true))), "practice over, Learn left: the camera is let go")
	m2.free()
	m.free()
	quit(1 if failed else 0)
