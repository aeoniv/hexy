extends SceneTree
## (cl2, owner 2026-10-08 "cube has 6 faces!!! up, down and sides!!!!") THE CUBE IS A CUBE:
## a Node3D cube (ui/cube3d.gd) with the six faces' canvases on its sides; the resting
## face is Connect; a quarter each way brings the named side (left Teach, right Share,
## down pulls the top Live, up the bottom Reflect); (cr1) a swipe lands on the ring's face
## (left Teach, right Live, down Live, up Reflect), two lefts reach the back, Learn; a drag
## turns it with the finger and a short one springs back; six rim marks, one bright.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Cube3D = preload("res://ui/cube3d.gd")
const Style = preload("res://ui/style.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false
var s: Control
var m: Object
var cube: Control
var t: int = 100000


func _initialize() -> void:
	# The pure cube.
	check(Cube3D.front_of(Basis.IDENTITY) == 5, "at rest Connect looks at the camera")
	var named: Dictionary = {"left": 3, "right": 6, "down": 2, "up": 7}
	for dir: String in named:
		var q: Array = Cube3D.quarter(dir)
		check(Cube3D.front_of(Basis(q[0], q[1])) == named[dir], "a quarter %s brings face %02d" % [dir, named[dir]])
	for st: int in [2, 3, 4, 5, 6, 7]:
		check(Cube3D.front_of(Cube3D.face_basis(st).inverse()) == st, "the cube turned to face %02d shows it" % st)
	# The screen's cube.
	m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	s = ScreenScript.new()
	root.add_child(s)
	s.size = Vector2(412, 840)
	m.wake(0)
	s.call("bind", m)
	cube = s.get("cube")
	check(m.state == 1 and int(cube.face_state) == 5 and int(cube.cube3d.front()) == 5, "the resting face is Connect")
	# (cr1) a swipe walks the six-face ring: right from Connect is Live, not the left side's Share.
	var ring: Dictionary = {"left": 3, "right": 2, "down": 2, "up": 7}
	for dir: String in ring:
		_reset()
		_swipe(dir)
		check(CubeOf(m.state) == ring[dir], "a swipe %s lands on %02d (%02d)" % [dir, ring[dir], m.state])
	_reset()
	_swipe("left")
	_swipe("left")
	check(CubeOf(m.state) == 4, "two swipes left reach the back, Learn (%02d)" % m.state)
	_reset()
	var c: Vector2 = cube.centre
	cube.press(c)
	cube.move(c + Vector2(-12, 0))
	cube.move(c + Vector2(-30, 0))
	check(cube.cube_moving() and float(cube.cube3d.turn_angle) < 0.0, "a drag turns the cube with the finger")
	cube.release(c + Vector2(-30, 0))
	t += 1000
	cube.cube_step(t)
	check(m.state == 1 and not cube.cube_moving() and is_zero_approx(float(cube.cube3d.turn_angle)), "a short drag springs back to Connect")
	var marks: Array = cube.rim_marks()
	check(marks.size() == 6 and marks.filter(func(k): return k.color == Style.BRIGHT).size() == 1, "six rim marks, one bright")
	var top: float = cube.centre.y + Vector2(marks[0].c).y
	check(top < cube.centre.y - cube.inner and top < 120.0 * cube.u, "(b176) the page tiles sit in a row at the top (y %.0f)" % top)
	var m3: Dictionary = marks[2]
	check(cube.tile_at(cube.centre + Vector2(m3.c)) == int(m3.face), "(b176) a tap on a tile names its page")
	var mc: Dictionary = cube.moon_circle()
	var half: float = float(marks[0].r)
	check(top - half >= cube.SYSTEM_EDGE_DP * cube.u, "(b178) the page row clears the status bar")
	check(float(mc.r) <= 0.0 or top + half < float(mc.c.y) - float(mc.r), "(b178) the page row clears the Moon's circle")
	check(float(marks[0].gap) >= 44.0 * cube.u - 0.01 or float(marks[0].gap) >= (cube.size.x - 48.0 * cube.u) / 6.0 - 0.01, "(b178) each tile's tap target is >= 44 dp wide (as room allows)")
	check(half >= 5.0 * cube.u, "(b178) the tiles are visible marks, not dots (half %.1f px)" % half)
	check(cube.handle_key_at(cube.centre + Vector2(m3.c)) == ["tile", int(m3.face)], "(b178) a press on a tile is a handle")
	s.free()
	quit(1 if failed else 0)


func CubeOf(st: int) -> int:
	return 5 if st == 1 else st


func _reset() -> void:
	m.wake(t)
	s.call("bind", m)
	s.refresh(t)


func _swipe(dir: String) -> void:
	var c: Vector2 = cube.centre
	var d: Vector2 = {"left": Vector2(-120, 0), "right": Vector2(120, 0), "down": Vector2(0, 120), "up": Vector2(0, -120)}[dir]
	cube.press(c - d * 0.5)
	cube.move(c - d * 0.5 + d * 0.1)
	cube.move(c + d * 0.5)
	cube.release(c + d * 0.5)
	t += 1000
	cube.cube_step(t)
	s.refresh(t)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
