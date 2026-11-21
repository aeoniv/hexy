extends SceneTree
## (gd6 live cleanup) LIVE'S LAYOUT: the skeleton owns the screen.
##   dials    the three dials (screen_model.dials_view) are not drawn nor hit on Live, even with
##            all three readings held (the dial code stays for Connect)
##   rings    no growth station, no near Hexy's ring, no word inside Live's disc
##   chest    Hexy's on-screen centre follows a synthetic chest point (the shoulders' midpoint,
##            slightly below), smoothed; with no body it returns to the disc's centre
##   birth    the birth gates are two hexagram figures above the disc, outside the skeleton's
##            square; none when no birth is entered
##   proof    hexy proof: live_layout hexy_at=<x,y> chest=<x,y|none> dials_drawn=false birth=<..>

const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Live = preload("res://ui/faces/face_live.gd")
const LiveGlass = preload("res://scripts/integration/live_glass.gd")
const PoseSense = preload("res://scripts/logic/body/pose_sense.gd")
const Overlay = preload("res://scripts/integration/skeleton_overlay.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


## A body in normalized image space: shoulders at (lx, sy) and (rx, sy), hips at sy + 0.3.
func _pose(lx: float, rx: float, sy: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(PoseSense.POSE_FLOATS)
	for i in range(PoseSense.POSE_POINTS):
		out[i * 4] = 0.5
		out[i * 4 + 1] = 0.5
		out[i * 4 + 3] = 1.0
	for row: Array in [[LiveGlass.L_SHOULDER, lx, sy], [LiveGlass.R_SHOULDER, rx, sy], [LiveGlass.L_HIP, lx, sy + 0.3], [LiveGlass.R_HIP, rx, sy + 0.3]]:
		out[int(row[0]) * 4] = float(row[1])
		out[int(row[0]) * 4 + 1] = float(row[2])
	return out


func _tick() -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	tk["X"] = 45
	tk["k"] = 3
	tk["hour"] = {"bits": 12}
	var lived: Array = []
	for i in range(12):
		lived.append({"figure": (7 + i) % 64})
	tk["periods"] = {"present": 2, "lived": lived}
	return tk


func _run() -> void:
	# dials: all three held, none drawn on Live
	var m = Model.new()
	m.turn_until_ms = 0
	m.update(_tick(), 1000)
	m.go(2, 1000)
	m.turn_until_ms = 0
	check(m.face_view(2)["dials"].size() == 3, "the model still reads the three dials (kept for Connect)")
	var f: Control = Live.new()
	root.add_child(f)
	f.size = Vector2(600, 600)
	f.show_view(m.face_view(2), 1.0)
	check(f.items.filter(func(it: Dictionary) -> bool: return it.has("dial")).is_empty(), "Live draws no dial")
	check(f.hits.filter(func(h: Dictionary) -> bool: return h.action.get("do", "") == "dial").is_empty(), "Live hit-tests no dial")
	check(not f.dials_drawn(), "Live's face says no dial is drawn")
	check(f.items.is_empty(), "nothing else inside Live's disc either: no station, ring or word (%d items)" % f.items.size())
	f.free()

	# chest: the pure point
	var c: Variant = LiveGlass.chest_norm(_pose(0.4, 0.6, 0.3))
	check(c is Vector2 and (c as Vector2).distance_to(Vector2(0.5, 0.3 + 0.3 * LiveGlass.CHEST_DOWN)) < 0.001, "chest = the shoulders' midpoint, slightly below toward the hips (%s)" % str(c))
	var hidden := _pose(0.4, 0.6, 0.3)
	hidden[LiveGlass.L_SHOULDER * 4 + 3] = 0.1
	check(LiveGlass.chest_norm(hidden) == null, "a shoulder unseen: no chest")
	check(LiveGlass.chest_norm(PackedFloat32Array()) == null, "no body: no chest")

	# chest: Hexy on the real screen follows it, smoothed, and returns home without a body
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(412, 840)
	var model = Model.new()
	screen.bind(model)
	model.update(_tick(), 1000)
	model.go(2, 1000)
	model.turn_until_ms = 0
	screen.refresh(1000)
	await process_frame
	var cube: Control = screen.cube
	var glass = LiveGlass.new()
	glass.model_of = func() -> Object: return model
	glass.screen_of = func() -> Object: return screen
	root.add_child(glass)
	await process_frame
	var home: Vector2 = cube.centre
	check(glass.hexy_at().distance_to(home) < 0.5, "no body: Hexy at the disc's centre")
	glass._on_pose(0, PackedFloat32Array(), _pose(0.25, 0.45, 0.35))
	var want: Vector2 = glass.chest_point()
	var sq: Rect2 = cube.face_square(2)
	var expect: Vector2 = sq.position + Overlay.at_norm(0.35, 0.35 + 0.3 * LiveGlass.CHEST_DOWN, sq.size, true)
	check(want.distance_to(expect) < 0.5, "the chest on the glass: mirrored, in Live's square (%s vs %s)" % [str(want), str(expect)])
	glass.step(1.0 / 60.0)
	var one: Vector2 = glass.hexy_at()
	check(one.distance_to(home) > 0.5 and one.distance_to(want) > 1.0, "smoothed: one frame moves Hexy part of the way (%s)" % str(one))
	for i in range(120):
		glass.step(1.0 / 60.0)
	check(glass.hexy_at().distance_to(want) < 1.0, "Hexy rides the chest (%s vs %s)" % [str(glass.hexy_at()), str(want)])
	# (gd6, phone build 172: Hexy missing, the skeleton over its top half) Hexy stays in its band
	# on top like on every page; the skeleton is the disc's, below it.
	var hr: Rect2 = cube.hexy_rect()
	check(is_equal_approx(cube.creature_radius(2), cube.hexy_r()) and hr.size.x > 0.0 and hr.end.y <= cube.face_square(2).position.y + 1.0,
		"on Live Hexy is drawn in its band on top, clear of the skeleton's disc (%s vs %s)" % [str(hr), str(cube.face_square(2))])
	glass.forget_pose()
	for i in range(240):
		glass.step(1.0 / 60.0)
	check(glass.hexy_at().distance_to(home) < 1.0, "body gone: Hexy back at the centre (%s)" % str(glass.hexy_at()))

	# birth: none entered -> nothing; entered -> two figures above the disc
	check(cube.birth_plan().is_empty(), "no birth entered: no birth figure drawn")
	var tk: Dictionary = _tick()
	tk["birth"] = {"figure": 0b101011, "king_wen": 41, "line": 3, "design": {"figure": 0b011001, "king_wen": 30, "line": 5}}
	model.update(tk, 2000)
	screen.refresh(2000)
	var plan: Array = cube.birth_plan()
	check(plan.size() == 2, "birth: personality and design, two figures (%d)" % plan.size())
	var outside: bool = true
	var lines_ok: bool = true
	for fig: Dictionary in plan:
		lines_ok = lines_ok and (fig["bars"] as Array).size() >= 6
		for bar: Dictionary in fig["bars"]:
			for p: Vector2 in [bar["a"], bar["b"]]:
				outside = outside and not sq.grow(-0.5).has_point(p)
	check(lines_ok and outside, "birth: six lines each, every mark outside the skeleton's square")
	check(int(plan[0]["king_wen"]) == 41 and int(plan[1]["king_wen"]) == 30, "birth: the figures read tick.birth (41, 30)")

	# proof
	ProofScript.tail.clear()
	glass._proof_layout(true)
	var said: String = ""
	for l: Variant in ProofScript.tail:
		if String(l).contains("live_layout "):
			said = String(l)
	check(said.contains("dials_drawn=false") and said.contains("birth=41.3/30.5") and said.contains("chest=none") and said.contains("hexy_at="), "proof line: %s" % said)
	glass.queue_free()
	screen.queue_free()
	await process_frame
	quit(1 if failed else 0)
