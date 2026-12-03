extends SceneTree
## (b173, owner go 2026-11-20) THE YIN-YANG LAYOUT: the cube centred at its largest, the Moon's
## circle above (yin), the Sun/Earth's below (yang), Hexy on a figure-eight S through the cube's
## centre; rest in the yin loop, active in the yang loop; Hexy never takes the cube's taps.

const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const CubeView = preload("res://ui/cube_view.gd")
const Style = preload("res://ui/style.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(412, 840)
	var model = Model.new()
	screen.bind(model)
	var tk: Dictionary = Fakes.nothing()
	model.update(tk, 1000)
	model.go(3, 1000)
	model.turn_until_ms = 0
	screen.refresh(1000)
	await process_frame
	var cube: Control = screen.cube

	# the cube: centred, as large as the width allows
	check(Vector2(cube.centre).distance_to(cube.size / 2.0) < 0.5, "the cube's disc sits at the scene's centre (%s in %s)" % [str(cube.centre), str(cube.size)])
	# (b205 A2, mock v7) the shell is as large as the scene allows; the ring of 42 cells fills it, the disc inside
	check(is_equal_approx(float(cube.shell_r), Style.disc_radius(cube.size, float(cube.u))), "the shell is as large as the scene allows (%.1f)" % float(cube.shell_r))
	check(is_equal_approx(float(cube.inner), (load("res://ui/hex_ring.gd") as GDScript).call("disc_for", float(cube.shell_r), Style.STRUT * float(cube.u))), "the disc is what the ring leaves (%.1f)" % float(cube.inner))
	check(not Rect2(cube.hexy_band).has_area(), "no half/half split: no Hexy band")

	# moon above, sun below
	var mc: Dictionary = cube.moon_circle()
	var sc: Dictionary = cube.sun_circle()
	check(float(mc.r) > 0.0 and Vector2(mc.c).y + float(mc.r) <= cube.centre.y - cube.inner + 0.5, "the Moon's circle above the cube, clear of it")
	check(float(sc.r) > 0.0 and Vector2(sc.c).y - float(sc.r) >= cube.centre.y + cube.inner - 0.5, "the Sun/Earth's circle below the cube, clear of it")

	# the figure-eight: crosses at the cube's centre, one loop round each circle
	check(cube.path_point(0.0).distance_to(cube.centre) < 0.5 and cube.path_point(PI).distance_to(cube.centre) < 0.5, "the S crosses at the cube's centre")
	var top: Vector2 = cube.path_point(PI / 2.0)
	var bot: Vector2 = cube.path_point(3.0 * PI / 2.0)
	check(top.y < Vector2(mc.c).y and bot.y > Vector2(sc.c).y and top.y >= 0.0 and bot.y <= cube.size.y, "the yin tip past the Moon's centre, the yang tip past the Sun's, both inside the scene")
	var loop_top: Array = []
	var loop_bot: Array = []
	for i in range(64):
		var t: float = PI * float(i) / 63.0
		loop_top.append(cube.path_point(t))
		loop_bot.append(cube.path_point(PI + t))
	check(Geometry2D.is_point_in_polygon(Vector2(mc.c), PackedVector2Array(loop_top)), "the upper loop rings the Moon")
	check(Geometry2D.is_point_in_polygon(Vector2(sc.c), PackedVector2Array(loop_bot)), "the lower loop rings the Sun")
	var minx: float = INF
	var maxx: float = -INF
	for p: Vector2 in loop_top:
		minx = minf(minx, p.x)
		maxx = maxf(maxx, p.x)
	check(minx < Vector2(mc.c).x - float(mc.r) and maxx > Vector2(mc.c).x + float(mc.r), "the loop is wider than the Moon")

	# rest in the yin loop, active in the yang loop, the yang count in between
	for n in range(7):
		var y: float = CubeView.eight_point(CubeView.eight_t(n, "resting"), Vector2.ZERO, 1.0, 1.0).y
		check(y < 0.0, "resting with %d yang: in the yin (Moon) loop" % n)
		var ya: float = CubeView.eight_point(CubeView.eight_t(n, "finding"), Vector2.ZERO, 1.0, 1.0).y
		check(ya > 0.0, "finding with %d yang: in the yang (Sun) loop" % n)
	check(is_equal_approx(CubeView.eight_t(0, "idle"), PI / 2.0) and is_equal_approx(CubeView.eight_t(6, "idle"), 1.5 * PI) and is_equal_approx(CubeView.eight_t(3, "idle"), PI),
		"idle: pure yin at the Moon's tip, pure yang at the Sun's, three yang at the cube's centre")
	tk = Fakes.nothing()
	tk["rhythm"] = {"hex": 0b111111}
	model.update(tk, 2000)
	screen.refresh(2000)
	check(cube.yang_count() == 6 and Rect2(cube.hexy_rect()).get_center().y > cube.centre.y + cube.inner, "six yang lines: Hexy in the Sun's loop, below the cube (%s)" % str(cube.hexy_rect()))
	tk["rhythm"] = {"hex": 0}
	model.update(tk, 3000)
	screen.refresh(3000)
	check(Rect2(cube.hexy_rect()).get_center().y < cube.centre.y - cube.inner, "no yang line: Hexy in the Moon's loop, above the cube")

	# no tap capture: Hexy at the cube's centre, a tap there is the face's
	tk["rhythm"] = {"hex": 0b000111}
	model.update(tk, 4000)
	screen.refresh(4000)
	var hc: Vector2 = Rect2(cube.hexy_rect()).get_center()
	check(hc.distance_to(cube.centre) < 1.0, "three yang: Hexy crosses the cube's centre")
	var src: String = (load("res://ui/cube_view.gd") as GDScript).source_code
	var fa: String = src.substr(src.find("func face_action_at"), 600)
	check(not fa.contains("ball_tap"), "the face's action never asks Hexy (no tap capture inside the disc)")
	check(src.contains("if not in_face(p) and hexy_rect().has_point(p)"), "Hexy's push only outside the cube's disc")

	# (b174) the drift: Hexy walks the whole eight, never stops, lingers at its rest point
	var rest: float = cube.rest_t()
	check(CubeView.drift_speed(rest, rest) > 0.0 and CubeView.drift_speed(rest + PI, rest) > 3.0 * CubeView.drift_speed(rest, rest),
		"never still; slowest at the rest point (yang count), fastest opposite it")
	cube._path_t = NAN
	var seen_top: bool = false
	var seen_bot: bool = false
	var seen_mid: bool = false
	var p0: Vector2 = cube.creature_centre(3)
	for i in range(1200):
		cube.path_step(0.1)
		var c: Vector2 = cube.creature_centre(3)
		seen_top = seen_top or c.y < Vector2(mc.c).y
		seen_bot = seen_bot or c.y > Vector2(sc.c).y
		seen_mid = seen_mid or c.distance_to(cube.centre) < cube.inner * 0.1
	check(seen_top and seen_bot and seen_mid, "in 120 s Hexy loops round the Moon, crosses the cube and loops round the Sun")
	cube._path_t = NAN
	cube.path_step(0.1)
	check(cube.creature_centre(3).distance_to(p0) > 0.0, "one frame moves it")
	check(src.contains("creature_layer.z_index = 4"), "Hexy drawn above the cube")
	cube._path_t = NAN

	# the sky: two circles drawn (not on Connect: its clocks take them)
	check(cube.sky_plan().size() == 2, "the Moon and the Sun/Earth circles drawn")
	# Triple-Loop Caduceus Pathfinder: orbits Moon & Sun while hugging the Cube's outer bezel rim (never blocking inner Cube!)
	var cad_min_cube: float = INF
	var cad_top_y: float = INF
	var cad_bot_y: float = -INF
	var cad_has_east: bool = false
	var cad_has_west: bool = false
	for ci in range(120):
		var cp: Vector2 = cube.caduceus_point(TAU * float(ci) / 120.0)
		cad_min_cube = minf(cad_min_cube, cp.distance_to(cube.centre))
		cad_top_y = minf(cad_top_y, cp.y)
		cad_bot_y = maxf(cad_bot_y, cp.y)
		if absf(cp.y - cube.centre.y) < cube.inner * 0.25:
			if cp.x > cube.centre.x + cube.inner * 0.90:
				cad_has_east = true
			if cp.x < cube.centre.x - cube.inner * 0.90:
				cad_has_west = true
	check(cad_min_cube >= cube.inner * 0.90 and cad_top_y < Vector2(mc.c).y and cad_bot_y > Vector2(sc.c).y and cad_has_east and cad_has_west,
		"Triple-Loop Caduceus Pathfinder: rings Moon & Sun and hugs East/West Cube bezel without blocking Cube face (min_d=%.1f >= %.1f)" % [cad_min_cube, cube.inner * 0.90])
	var cad_min_step: float = INF
	var cad_max_step: float = 0.0
	var prev_cp: Vector2 = cube.caduceus_point(0.0)
	for ci in range(1, 121):
		var cp2: Vector2 = cube.caduceus_point(TAU * float(ci) / 120.0)
		var ds: float = prev_cp.distance_to(cp2)
		cad_min_step = minf(cad_min_step, ds)
		cad_max_step = maxf(cad_max_step, ds)
		prev_cp = cp2
	var cad_ratio: float = cad_max_step / maxf(cad_min_step, 0.001)
	check(cad_ratio < 1.35, "Triple-Loop Caduceus Pathfinder: uniform arc-length velocity (max/min step ratio=%.2f < 1.35)" % cad_ratio)
	screen.queue_free()
	await process_frame
	quit(1 if failed else 0)
