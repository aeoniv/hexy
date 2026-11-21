extends SceneTree

## (b176) The menu cells are small cubes: a cell hexagon gets its three inner edges and lit top.

const Face = preload("res://ui/face.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Style = preload("res://ui/style.gd")
var failed := false


func check(ok: bool, msg: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + msg)
	failed = failed or not ok


func _init() -> void:
	var hx: PackedVector2Array = HexGrid.hexagon(Vector2(100, 100), 20.0)
	check(Face.is_cell_hexagon(hx, 400.0), "a honeycomb cell is a cube cell")
	check(not Face.is_cell_hexagon(HexGrid.hexagon(Vector2(200, 200), 190.0), 400.0), "a face-sized hexagon is not")
	check(not Face.is_cell_hexagon(PackedVector2Array([Vector2.ZERO, Vector2(1, 0), Vector2(1, 1)]), 400.0), "a triangle is not")
	var a: Dictionary = Face.cube_lines(hx, 0)
	var b: Dictionary = Face.cube_lines(hx, 1)
	check((a.edges as Array).size() == 3 and (a.top as PackedVector2Array).size() == 4, "three inner edges and a top face")
	check(Vector2(a.edges[0][1]) != Vector2(b.edges[0][1]), "the other face's cubes show the other corner")
	for t in [0, 1]:
		var cl: Dictionary = Face.cube_lines(hx, t)
		var ty: float = Face._centroid(cl.top).y
		check(ty < Face._centroid(cl.left).y and ty < Face._centroid(cl.right).y, "(b178) turn %d: the lit top is the highest face" % t)
		check(Face._centroid(cl.left).x < Face._centroid(cl.right).x, "(b178) turn %d: a left and a right shaded face" % t)
	var f: Control = Face.new()
	f.size = Vector2(400, 400)
	f.poly(hx, Color(0, 0, 0, 0), Color(0.3, 0.8, 1.0), 2.0)
	check(f.items.size() == 2 and f.items[1].type == "cube_cell", "one cell poly draws as a cube: outline, then its top and three edges")
	var it: Dictionary = f.items[1]
	check(it.fill.a > it.left_fill.a and it.fill.get_luminance() > it.right_fill.get_luminance(), "(b178) the top is lit, the sides shaded")
	check(is_equal_approx(it.fill.r, Style.BRIGHT.r) and is_equal_approx(it.left_fill.r, Style.LINE.r), "(b178) the faces in Share's native stops")
	f.free()
	quit(1 if failed else 0)
