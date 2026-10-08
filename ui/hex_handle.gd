extends RefCounted
const Style = preload("res://ui/style.gd")
## THE ONE HEXAGON HANDLE (wire-k): the flat-top hexagon every face uses for
## a handle or a cell -- the in / out handles, Allow all, the 02 source cells,
## the honeycomb cells, the 03 centre. interface.css .hex-handle:
## polygon(25% 0, 75% 0, 100% 50%, 75% 100%, 25% 100%, 0 50%), no glyph, no
## border; sizes: handle 40 x 40, Allow all 76 x 40, cell 40 x 46, centre 44 x 51.
##
## It draws on a CanvasItem handed in (inside that item's draw) and answers
## its hit shape. It holds no signal and no app state: the face keeps the
## action, this keeps the shape.
##
##   modes     FILLED   the body at `fill` (.28 pale, .65 / .77 solid, accent active)
##             OUTLINED a 2 px rim in `rim`, nothing inside (`well` paints the dark inside)
##             DIM      grey body, the whole thing at .72
##             DASHED   the rim dashed 4 3: empty / new
##   options   level      0..1 filled from the bottom (-1 = none)
##             lit_edges  a set of 0..5: the hexagon's edges lit, 0 = the top edge, clockwise
##             run_edge   one edge brightest (0..5, -1 = none)
##             count      small cells on the outer edge (above the top edge)
##             word       at most one word, inside it or under it (the kit's font)
##             glow       a soft glow around it (alpha 0 = none)
## Pixels are CSS px times `u`.

const Kit = preload("res://ui/kit.gd")
const Frame = preload("res://ui/frame_geometry.gd")

enum Mode { FILLED, OUTLINED, DIM, DASHED }

const HANDLE: Vector2 = Vector2(40.0, 40.0)
const ALLOW: Vector2 = Vector2(76.0, 40.0)
const CELL: Vector2 = Vector2(40.0, 46.0)
const CENTRE: Vector2 = Vector2(44.0, 51.0)
## The smallest touch target (a node, a handle).
const TOUCH_MIN: float = 48.0

var centre: Vector2 = Vector2.ZERO
var size: Vector2 = CELL
var mode: Mode = Mode.FILLED
var u: float = 1.0
var fill: Color = Kit.HEX_FILL
var rim: Color = Kit.ACCENT
## The dark inside (Kit.WELL) behind a level, as the 02 source hexagons have it.
var well: bool = false
var level: float = -1.0
var level_color: Color = Kit.HEX_LEVEL
var lit_edges: Array[int] = []
var show_edges: bool = false
var run_edge: int = -1
var count: int = 0
var count_color: Color = Kit.COIN
var word: String = ""
var word_under: bool = false
var font_px: int = Style.SMALL
var glow: Color = Style.NONE


# --- the shape -----------------------------------------------------------------------

## The hexagon of a w x h box about `centre`, shrunk `inset` px: the console's
## polygon(25% 0, 75% 0, 100% 50%, 75% 100%, 25% 100%, 0 50%), clockwise from the
## top-left, so edge i runs from point i to point i + 1 (edge 0 is the top).
## With inset 1 a 40 x 46 box gives the console's path M10 1 H30 L39 23 L30 45 H10 L1 23 Z.
static func shape(at: Vector2, w: float, h: float, inset: float = 0.0) -> PackedVector2Array:
	return PackedVector2Array([
		at + Vector2(-w / 4.0, -h / 2.0 + inset), at + Vector2(w / 4.0, -h / 2.0 + inset),
		at + Vector2(w / 2.0 - inset, 0.0), at + Vector2(w / 4.0, h / 2.0 - inset),
		at + Vector2(-w / 4.0, h / 2.0 - inset), at + Vector2(-w / 2.0 + inset, 0.0)])


## This handle's outline.
func points() -> PackedVector2Array:
	return shape(centre, size.x * u, size.y * u)


## True when `p` lies inside the hexagon: the hit shape.
func hit(p: Vector2) -> bool:
	return Frame.point_in_polygon(p, points())


## The box that holds the hexagon, never under the touch minimum on a side.
func touch_rect() -> Rect2:
	var w: float = maxf(size.x * u, TOUCH_MIN * u)
	var h: float = maxf(size.y * u, TOUCH_MIN * u)
	# (ly1) and never under 48 dp on a phone whose dp is larger than u.
	return Kit.touch_rect(Rect2(centre - Vector2(w, h) / 2.0, Vector2(w, h)))


# --- drawing -------------------------------------------------------------------------

## Draws the handle on `ci` (call it inside that item's draw).
## The same geometry and state plan drives drawing and headless checks.
func plan() -> Array[Dictionary]:
	var ops: Array[Dictionary] = []
	var w: float = size.x * u
	var h: float = size.y * u
	var outer: PackedVector2Array = shape(centre, w, h)
	var rim_w: float = Kit.W_HEX * u
	if glow.a > 0.0:
		ops.append({"op": "glow", "pts": outer, "color": glow, "blur": 12.0 * u})
	if mode == Mode.FILLED:
		ops.append({"op": "fill", "pts": outer, "color": fill})
	elif mode == Mode.DIM:
		ops.append({"op": "fill", "pts": outer, "color": _faded(Kit.HEX_DIM, Kit.HEX_DIM_OPACITY)})
	elif well:
		ops.append({"op": "well", "pts": shape(centre, w, h, rim_w), "color": Kit.WELL})
	if level > 0.0:
		var cut: float = centre.y + h / 2.0 - clampf(level, 0.0, 1.0) * h
		var body: PackedVector2Array = shape(centre, w, h, rim_w) if mode in [Mode.OUTLINED, Mode.DASHED] else outer
		var inside: PackedVector2Array = clip_below(body, cut)
		if inside.size() >= 3:
			ops.append({"op": "level", "pts": inside, "color": level_color})
	if mode in [Mode.OUTLINED, Mode.DASHED]:
		ops.append({"op": "rim", "pts": shape(centre, w, h, rim_w / 2.0), "color": rim,
			"width": rim_w, "dash": 4.0 * u if mode == Mode.DASHED else 0.0, "gap": 3.0 * u})
	if show_edges or not lit_edges.is_empty() or run_edge >= 0:
		var ring: PackedVector2Array = shape(centre, w, h, u)
		for i in range(6):
			var running: bool = i == run_edge
			var lit: bool = lit_edges.has(i)
			ops.append({"op": "edge", "i": i, "a": ring[i], "b": ring[(i + 1) % 6],
				"color": Style.BRIGHT if running else (Kit.EDGE_LIT if lit else Color(Kit.ACCENT, 0.3)),
				"width": (Kit.W_EDGE_RUN if running else (Kit.W_EDGE_LIT if lit else Kit.W_EDGE)) * u,
				"blur": (5.0 if running else (3.0 if lit else 0.0)) * u})
	for i in range(count):
		var at: Vector2 = centre + Vector2((float(i % 8) - 3.5) * 3.0, -size.y / 2.0 + 0.5 - floorf(float(i) / 8.0) * 3.0) * u
		ops.append({"op": "count", "rect": Rect2(at - Vector2(1.0, 1.25) * u, Vector2(2.0, 2.5) * u), "color": count_color})
	return ops


func draw(ci: CanvasItem) -> void:
	for op in plan():
		match op.op:
			"fill", "well", "level":
				ci.draw_colored_polygon(op.pts, op.color)
			"glow":
				_glow(ci, op.pts, op.color, op.blur)
			"rim":
				Kit.outline(ci, op.pts, op.color, op.width, op.dash, op.gap)
			"edge":
				if op.blur > 0.0:
					Kit.glow_line(ci, op.a, op.b, Kit.HEX_MATCH, op.width, op.blur)
				ci.draw_line(op.a, op.b, op.color, op.width, true)
			"count":
				ci.draw_rect(op.rect, op.color)
	if word != "":
		_draw_word(ci, size.x * u, size.y * u, Kit.HEX_DIM_OPACITY if mode == Mode.DIM else 1.0)


func _draw_word(ci: CanvasItem, w: float, h: float, fade: float) -> void:
	var rows: PackedStringArray = Kit.fit(word, Style.type_px(font_px, u), maxf(8.0, w - 6.0 * u), 1, Kit.sans_bold())
	if rows.is_empty():
		return
	var solid: bool = mode == Mode.FILLED and fill.a >= 0.6
	var color: Color = _faded(Kit.HEX_TEXT_DARK if solid else Kit.HEX_TEXT, fade)
	var px: int = Style.type_px(font_px, u)
	if word_under:
		Kit.text_mid(ci, centre + Vector2(0.0, h / 2.0 + float(px) + 2.0 * u), rows[0], px, color, Kit.sans_bold())
	else:
		Kit.text_centre(ci, centre, rows[0], px, color, Kit.sans_bold())


static func _faded(c: Color, opacity: float) -> Color:
	return Color(c, c.a * opacity)


## A soft glow around a closed outline: three wide translucent strokes.
static func _glow(ci: CanvasItem, pts: PackedVector2Array, color: Color, blur: float) -> void:
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	for k in [1.0, 0.6, 0.3]:
		ci.draw_polyline(closed, Color(color, color.a * 0.12), blur * k * Style.STRUT, true)


## `pts` (a convex polygon) cut to the part at or below y = cut (screen y down): the part
## from the bottom up to the level line.
static func clip_below(pts: PackedVector2Array, cut: float) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for i in range(pts.size()):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % pts.size()]
		var a_in: bool = a.y >= cut
		var b_in: bool = b.y >= cut
		if a_in:
			out.append(a)
		if a_in != b_in:
			var t: float = (cut - a.y) / (b.y - a.y)
			out.append(a.lerp(b, t))
	return out
