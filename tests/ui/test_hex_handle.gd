extends SceneTree
## THE HEXAGON HANDLE (wire-k, ui/hex_handle.gd), against interface.css
## (.hex-handle polygon, .honey-cell 40 x 46, the 44 x 51 centre, the edge
## vertices of learnteach.ts):
##   shape   the console's polygon and its 1 px inset path; edge 0 is the top
##   hit     a hexagon cuts the corners of its box; the touch box is never under 40
##   level   the part filled from the bottom (a quarter of a 40 x 46 hexagon = 287.5 px2)
##   draw    every mode, and every option, builds on an off-screen canvas item
##           (a Control drawn inside its own _draw) without error, at u = 1 and 0.874

const Hex = preload("res://ui/hex_handle.gd")
const Kit = preload("res://ui/kit.gd")

var failed: bool = false


## An off-screen canvas item: its _draw hands itself to each handle.
class Canvas:
	extends Control
	var handles: Array = []
	var drawn: int = 0

	func _draw() -> void:
		drawn = 0
		for h in handles:
			h.draw(self)
			drawn += 1


func _initialize() -> void:
	_shape()
	_hit()
	_level()
	await _draws()
	quit(1 if failed else 0)


func _shape() -> void:
	var cell: PackedVector2Array = Hex.shape(Vector2.ZERO, 40.0, 46.0)
	check(cell == PackedVector2Array([Vector2(-10, -23), Vector2(10, -23), Vector2(20, 0), Vector2(10, 23), Vector2(-10, 23), Vector2(-20, 0)]),
		"a 40 x 46 cell is polygon(25% 0, 75% 0, 100% 50%, 75% 100%, 25% 100%, 0 50%) about its centre")
	var inset: PackedVector2Array = Hex.shape(Vector2(20, 23), 40.0, 46.0, 1.0)
	check(inset == PackedVector2Array([Vector2(10, 1), Vector2(30, 1), Vector2(39, 23), Vector2(30, 45), Vector2(10, 45), Vector2(1, 23)]),
		"inset 1 gives the console's outline path M10 1 H30 L39 23 L30 45 H10 L1 23 Z")
	var c: Vector2 = Vector2(100, 50)
	var moved: PackedVector2Array = Hex.shape(c, 44.0, 51.0)
	check(is_equal_approx(moved[0].x, c.x - 11.0) and is_equal_approx(moved[1].y, c.y - 25.5) and is_equal_approx(moved[2].x, c.x + 22.0), "the centre hexagon (44 x 51) follows its centre")
	var edges_ok: bool = true
	for i in range(6):
		var a: Vector2 = moved[i]
		var b: Vector2 = moved[(i + 1) % 6]
		edges_ok = edges_ok and a != b
	check(edges_ok and is_equal_approx(moved[0].y, moved[1].y) and moved[0].y < c.y, "edge 0 runs along the top, left to right, then clockwise")
	check(Hex.HANDLE == Vector2(40, 40) and Hex.ALLOW == Vector2(76, 40) and Hex.CELL == Vector2(40, 46) and Hex.CENTRE == Vector2(44, 51), "the sizes: handle 40 x 40, Allow all 76 x 40, cell 40 x 46, centre 44 x 51")
	var h: Hex = Hex.new()
	h.centre = Vector2(50, 60)
	h.size = Hex.CELL
	h.u = 2.0
	check(h.points() == Hex.shape(Vector2(50, 60), 80.0, 92.0), "u scales the shape about its centre")


func _hit() -> void:
	var h: Hex = Hex.new()
	h.centre = Vector2(100, 100)
	h.size = Hex.CELL
	check(h.hit(Vector2(100, 100)) and h.hit(Vector2(118.5, 100)) and not h.hit(Vector2(120.5, 100)), "the hit shape holds the centre and the side tips, not past them")
	check(h.hit(Vector2(100, 122.5)) and not h.hit(Vector2(100, 123.5)) and h.hit(Vector2(100, 77.5)) and not h.hit(Vector2(100, 76.5)), "and the flat top and bottom")
	check(not h.hit(Vector2(119.5, 122.0)) and not h.hit(Vector2(80.5, 78.0)), "a hexagon cuts the corners of its box")
	h.size = Hex.HANDLE
	var r: Rect2 = h.touch_rect()
	check(r.size.x >= 40.0 and r.size.y >= 40.0 and r.get_center() == Vector2(100, 100), "the touch box of a 40 x 40 handle is 48 x 48 (ly1: 48 dp) about its centre")
	h.size = Vector2(30, 20)
	check(h.touch_rect().size == Vector2(48, 48), "a smaller hexagon still has a 48 px touch box (ly1)")
	h.size = Hex.ALLOW
	check(h.touch_rect().size == Vector2(76, 48), "Allow all's is 76 x 48 (ly1)")


func _level() -> void:
	var cell: PackedVector2Array = Hex.shape(Vector2.ZERO, 40.0, 46.0)
	check(is_equal_approx(_area(Hex.clip_below(cell, -23.0)), 1380.0) and is_equal_approx(_area(Hex.clip_below(cell, 0.0)), 690.0) and is_equal_approx(_area(Hex.clip_below(cell, 11.5)), 287.5),
		"cut at the top, the middle and three quarters down, the hexagon keeps 1380, 690 and 287.5 px2")
	check(Hex.clip_below(cell, 23.0).size() < 3 or _area(Hex.clip_below(cell, 23.0)) < 1e-6, "cut at the bottom, nothing is left")
	var low: PackedVector2Array = Hex.clip_below(cell, 11.5)
	var ok: bool = true
	for v in low:
		ok = ok and v.y >= 11.5 - 1e-9 and v.y <= 23.0 + 1e-9
	check(ok, "the part filled from the bottom lies between the level line and the bottom edge")


func _draws() -> void:
	var canvas: Canvas = Canvas.new()
	canvas.size = Vector2(400, 400)
	root.add_child(canvas)
	var modes: Array = [Hex.Mode.FILLED, Hex.Mode.OUTLINED, Hex.Mode.DIM, Hex.Mode.DASHED]
	for u: float in [1.0, 0.874]:
		for m in modes:
			var plain: Hex = _handle(m, u)
			var level: Hex = _handle(m, u)
			level.level = 0.0
			var half: Hex = _handle(m, u)
			half.level = 0.5
			half.well = true
			var full: Hex = _handle(m, u)
			full.level = 1.0
			var edges: Hex = _handle(m, u)
			edges.lit_edges = [0, 2, 3]
			edges.run_edge = 4
			var counted: Hex = _handle(m, u)
			counted.count = 19
			var inside: Hex = _handle(m, u)
			inside.word = "Sight"
			var under: Hex = _handle(m, u)
			under.word = "Learn"
			under.word_under = true
			var long_word: Hex = _handle(m, u)
			long_word.word = "Supercalifragilistic"
			var glowing: Hex = _handle(m, u)
			glowing.glow = Kit.HEX_GLOW
			glowing.fill = Kit.ACCENT
			var centred: Hex = _handle(m, u)
			centred.size = Hex.CENTRE
			centred.show_edges = true
			var allow: Hex = _handle(m, u)
			allow.size = Hex.ALLOW
			allow.fill = Kit.ACCENT
			allow.word = "Allow"
			canvas.handles.append_array([plain, level, half, full, edges, counted, inside, under, long_word, glowing, centred, allow])
	for u: float in [1.0, 0.874]:
		for mode in modes:
			var h: Hex = _handle(mode, u)
			h.centre = Vector2(83, 121)
			h.size = Hex.CELL
			h.level = 0.5
			h.lit_edges = [0, 2]
			h.run_edge = 4
			h.count = 9
			var ops: Array = h.plan()
			var fills: Array = ops.filter(func(op): return op.op == "fill")
			var rims: Array = ops.filter(func(op): return op.op == "rim")
			var levels: Array = ops.filter(func(op): return op.op == "level")
			var correct: bool = fills.size() == (1 if mode in [Hex.Mode.FILLED, Hex.Mode.DIM] else 0)
			if not fills.is_empty():
				correct = correct and fills[0].pts == Hex.shape(h.centre, 40.0 * u, 46.0 * u)
				correct = correct and fills[0].color == (h.fill if mode == Hex.Mode.FILLED else Color(Kit.HEX_DIM, Kit.HEX_DIM.a * Kit.HEX_DIM_OPACITY))
			correct = correct and rims.size() == (1 if mode in [Hex.Mode.OUTLINED, Hex.Mode.DASHED] else 0)
			if not rims.is_empty():
				correct = correct and rims[0].pts == Hex.shape(h.centre, 40.0 * u, 46.0 * u, Kit.W_HEX * u / 2.0)
				correct = correct and rims[0].dash == (4.0 * u if mode == Hex.Mode.DASHED else 0.0)
			correct = correct and levels.size() == 1 and levels[0].color == h.level_color
			for point in levels[0].pts:
				correct = correct and point.y >= 121.0 and point.y <= 121.0 + 23.0 * u + 0.001
			var edges: Array = ops.filter(func(op): return op.op == "edge")
			var ring: PackedVector2Array = Hex.shape(h.centre, 40.0 * u, 46.0 * u, u)
			correct = correct and edges.size() == 6
			for edge in edges:
				correct = correct and edge.a == ring[edge.i] and edge.b == ring[(edge.i + 1) % 6]
				correct = correct and edge.color == (Kit.EDGE_LIT if edge.i == 4 else (Kit.EDGE_LIT if edge.i in [0, 2] else Color(Kit.ACCENT, 0.3)))
			var counts: Array = ops.filter(func(op): return op.op == "count")
			correct = correct and counts.size() == 9 and counts[8].rect.get_center().distance_to(h.centre + Vector2(-10.5, -25.5) * u) < 0.001
			check(correct, "draw plan mode %d scale %.3f: placed polygons, half fill, rim state, lit/run edges and ninth coin" % [mode, u])
	var want: int = canvas.handles.size()
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(canvas.drawn == want and want == 2 * 4 * 12, "all %d handles (4 modes x 12 options x 2 scales) draw to the end without error (%d drawn)" % [want, canvas.drawn])
	canvas.queue_free()


func _handle(m: Hex.Mode, u: float) -> Hex:
	var h: Hex = Hex.new()
	h.centre = Vector2(60, 60)
	h.mode = m
	h.u = u
	return h


func _area(pts: PackedVector2Array) -> float:
	var a: float = 0.0
	for i in range(pts.size()):
		var p: Vector2 = pts[i]
		var q: Vector2 = pts[(i + 1) % pts.size()]
		a += p.x * q.y - q.x * p.y
	return absf(a) / 2.0


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
