extends SceneTree
## (cl1) THE ORIGINAL ON THE FACES: the retired app's CreatureBall3D
## (scripts/creature/creature_ball_original.gd) mounted in the stage as glass/app.gd did:
## RHOMBIC_DODECAHEDRON on day one (growth EGG or no phase), VECTOR_EQUILIBRIUM after; the
## brain's figure its hexagram_bits (an unfed line's strut unknown through the fresh
## mask), the judgement's k - 1 its moving line; shown at 0.35 of the disc on Connect
## and 01, filling it on Live, the stage dark elsewhere; a tap on it pushes it and on
## Live its strut opens that line.
const Stage = preload("res://scripts/creature/stage.gd")
const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Ball = preload("res://scripts/creature/creature_ball_original.gd")
var failed: bool = false


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var stage = Stage.new()
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(412, 840)
	var model = Model.new()
	screen.bind(model)
	screen.cube.set_creature_stage(stage)
	await process_frame
	var ball = stage.ball
	check(ball.get_script() == Ball and int(ball.geometry_mode) == Ball.GeometryMode.RHOMBIC_DODECAHEDRON, "no phase yet: the egg, the rhombic dodecahedron")
	check(int(ball.strut_fresh_mask) == 0, "no figure: every strut unknown (no mock figure)")
	stage.set_growth(0)
	check(int(ball.geometry_mode) == Ball.GeometryMode.RHOMBIC_DODECAHEDRON, "day one (EGG): rhombic dodecahedron")
	stage.set_growth(2)
	check(int(ball.geometry_mode) == Ball.GeometryMode.VECTOR_EQUILIBRIUM and ball.strut_nodes.size() == 6, "after day one: the vector equilibrium, six struts")
	stage.drive({"lines": [true, false, true, true, null, false], "moving": 2})
	check(int(ball.hexagram_bits) == 0b001101 and int(ball.strut_fresh_mask) == 0b101111 and int(ball.moving_line) == 2,
		"the figure's fed lines are its bits, line 5 unfed is unknown, the moving line is k - 1")
	var cube = screen.cube
	var R: float = float(cube.inner)
	var hr: float = cube.hexy_r()
	check(hr > 0.0 and is_equal_approx(cube.creature_radius(1), hr) and is_equal_approx(cube.creature_radius(5), hr)
		and is_equal_approx(cube.creature_radius(2), hr) and is_equal_approx(cube.creature_radius(3), hr) and is_equal_approx(cube.creature_radius(7), hr),
		"(gd7) Hexy on top above the cube on every face, Live too (gd6 build 172)")
	model.go(2, 0)
	model.turn_until_ms = 0
	screen.refresh(1000)
	check(stage.render_target_update_mode == SubViewport.UPDATE_ALWAYS and stage.transparent_bg, "Live: the stage renders, clear behind the creature")
	await process_frame
	# (owner build 159, DRAGON_HOME) the ball stays built but hidden: Hexy is the dragon/lóng.
	# Its struts no longer open lines (retired); a tap on Hexy is the mascot's bounce.
	var c: Vector2 = cube.centre
	var srcs: int = 0
	for k in range(400):
		var q: Vector2 = c + Vector2.from_angle(float(k) * 0.37) * R * (0.05 + 0.002 * float(k))
		if String(cube.face_action_at(q).get("do", "")) == "source":
			srcs += 1
	check(srcs == 0, "Live: no strut opens a line (the ball is retired for the dragon) (%d)" % srcs)
	# (gd6 build 172) on Live Hexy is in its band on top: a tap there is the mascot's bounce
	# (b173) Hexy crosses the cube's centre on its S path: a tap there is the cube's, never Hexy's
	cube.tap(cube.hexy_rect().get_center())
	check(not cube.in_face(cube.hexy_rect().get_center()) or int(stage.get("_touched_ms")) == 0, "Hexy over the cube never takes its tap")
	model.go(3, 2000)
	model.turn_until_ms = 0
	screen.refresh(3000)
	check(stage.render_target_update_mode == SubViewport.UPDATE_ALWAYS, "(gd7) Learn: Hexy renders on top")
	check(screen.creature_rect() == Rect2(), "no orbit: no square takes a drag")
	screen.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
