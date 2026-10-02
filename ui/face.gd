extends Control
## ONE FACE'S DRAWING (s6 screen), the base of ui/faces/*. A face is drawn
## on the active cube face, clipped to it, in the wireframes' own geometry
## (sdlc/hexy/design/wireframes.json, the card svgs):
##   f(x, y)   face coordinates: the front face is 196 x 196 wireframe units
##             (svg rect x 22 y 96, 196 square), so f = (svg x - 22, svg y - 96)
##   g(x, y)   the content group every card draws its face in:
##             translate(49.4 123.4) scale(1.4) of a 100 x 100 box -- the
##             record's 14 % inset (interface.screen.cube faceContent), 72 %
##   fs(px)    an svg font size; never under 12 px at the 400 px design
## w = px per wireframe unit (face width / 196). Everything scales with the
## cube edge, so the face at 400 px matches the card, larger on a larger cube.
## A face is laid out in build() from the model's face view -- never in
## _draw -- into two lists:
##   items  what is drawn (text rows, lines, circles, rects), each with the
##          rect it covers, so a test can prove nothing leaves the face;
##   hits   tap targets {rect, action}; a tap lands on the nearest one
##          (interface.screen.cube hit: targets >= 40 px).
## The face takes no input itself (mouse_filter IGNORE): the cube under it
## reads every gesture and asks hit_at() what a tap landed on.

const Kit = preload("res://ui/kit.gd")
## The smallest face text at the 400 px design (cube edge 376, front 329).
const MIN_PX: float = 12.0
## The front face at the 400 px design: 0.875 x 376.
const DESIGN_FRONT: float = 329.0
const WIRE: float = 196.0

var items: Array[Dictionary] = []
var hits: Array[Dictionary] = []
## The cube's unit (edge / 376), handed in by ui/cube_view.gd.
var u: float = 1.0
## px per wireframe unit.
var w: float = 1.0
var view: Dictionary = {}
## Text the face hands the cube to draw under it (01's caption, svg y 304),
## {} when none: {"text", "color"}.
var below: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Lay the face out for `v` (the model's face view) at the current size.
func show_view(v: Dictionary, unit: float) -> void:
	view = v
	u = unit
	w = size.x / WIRE
	items.clear()
	hits.clear()
	below = {}
	build(v)
	queue_redraw()


## Overridden by each face.
func build(_v: Dictionary) -> void:
	pass


## The action under `p` (face-local), or {}.
func hit_at(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for h in hits:
		var r: Rect2 = h["rect"]
		var grown: Rect2 = r.grow(maxf(0.0, (40.0 * u - minf(r.size.x, r.size.y)) / 2.0))
		if grown.has_point(p):
			var d: float = p.distance_to(r.get_center())
			if d < best_d:
				best_d = d
				best = h["action"]
	return best


# --- the wireframe frames -------------------------------------------------------

## Face coordinates (svg minus the face's top left 22, 96) -> px.
func f(x: float, y: float) -> Vector2:
	return Vector2(x, y) * w


## The content group (translate 49.4 123.4, scale 1.4): its 0..100 -> px.
func g(x: float, y: float) -> Vector2:
	return Vector2(27.4 + 1.4 * x, 27.4 + 1.4 * y) * w


## A length in the content group -> px.
func gl(n: float) -> float:
	return 1.4 * n * w


## A rect in the content group -> px.
func gr(x: float, y: float, rw: float, rh: float) -> Rect2:
	return Rect2(g(x, y), Vector2(gl(rw), gl(rh)))


## An svg font size in face units -> px, never under 12 px at the design.
func fs(px: float) -> int:
	return int(round(maxf(px * w, MIN_PX * size.x / DESIGN_FRONT)))


## An svg font size inside the content group (scaled 1.4) -> px.
func gfs(px: float) -> int:
	return fs(px * 1.4)


## The svg "3 2" dash in face units.
func dash() -> float:
	return 3.0 * w


# --- the layout primitives ------------------------------------------------------

## Text fitted into `box` (rows of `size`), aligned left / centre. Returns the
## rect the rows really cover.
func text(box: Rect2, s: String, size: int, color: Color, centred: bool = false, max_rows: int = 1) -> Rect2:
	var rows: PackedStringArray = Kit.fit(s, size, box.size.x, max_rows)
	var line_h: float = Kit.font().get_height(size)
	var covered: Rect2 = Rect2(box.position, Vector2.ZERO)
	for i in range(rows.size()):
		var tw: float = Kit.width_of(rows[i], size)
		var x: float = box.position.x + ((box.size.x - tw) / 2.0 if centred else 0.0)
		var r: Rect2 = Rect2(Vector2(x, box.position.y + i * line_h), Vector2(tw, line_h))
		items.append({"type": "text", "rect": r, "text": rows[i], "size": size, "color": color})
		covered = r if i == 0 else covered.merge(r)
	return covered


## One row centred on a point (svg text-anchor middle, y = the row's middle).
func label_at(c: Vector2, s: String, size: int, color: Color, max_w: float) -> Rect2:
	var h: float = Kit.font().get_height(size)
	return text(Rect2(Vector2(c.x - max_w / 2.0, c.y - h / 2.0), Vector2(max_w, 0)), s, size, color, true)


func line(a: Vector2, b: Vector2, color: Color, width: float = 1.0, is_dashed: bool = false) -> void:
	var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(width / 2.0)
	items.append({"type": "line", "rect": r, "a": a, "b": b, "color": color, "width": width, "dashed": is_dashed})


func circle(c: Vector2, r: float, color: Color, filled: bool = false, width: float = 1.0, is_dashed: bool = false) -> void:
	items.append({"type": "circle", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0).grow(width / 2.0),
		"c": c, "r": r, "color": color, "filled": filled, "width": width, "dashed": is_dashed})


## A rect, optionally rounded (svg rx, in px). The stroke is drawn inside the
## box, so the box is all it covers.
func box(r: Rect2, color: Color, filled: bool = false, width: float = 1.0, is_dashed: bool = false, radius: float = 0.0) -> void:
	items.append({"type": "rect", "rect": r, "box": r if filled else r.grow(-width / 2.0),
		"color": color, "filled": filled, "width": width, "dashed": is_dashed, "radius": radius})


## A closed polygon outline (the svg path / polygon).
func poly(pts: PackedVector2Array, color: Color, width: float = 1.0, is_dashed: bool = false) -> void:
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	items.append({"type": "poly", "rect": r.grow(width / 2.0), "pts": pts, "color": color, "width": width, "dashed": is_dashed})


func hit(r: Rect2, action: Dictionary) -> void:
	hits.append({"rect": r, "action": action})


## The face's absent line: what is missing (bright) and why (dim), centred in
## the strip under the content group (svg text y 272.6 = face 176.6);
## tapping it takes the face's one action.
func absent_line(v: Dictionary, top: float = -1.0, action: Dictionary = {"do": "absent"}) -> void:
	var t: float = f(0, 166).y if top < 0.0 else top
	var x0: float = strip_x()
	var aw: float = size.x - 2.0 * x0
	var r1: Rect2 = text(Rect2(x0, t, aw, 0), String(v.get("line", "")), fs(7), Kit.TEXT, true, rows_left(t, fs(7), 2))
	var why_top: float = r1.end.y if r1.size != Vector2.ZERO else t
	var r2: Rect2 = text(Rect2(x0, why_top, aw, 0), String(v.get("why", "")), fs(6.5), Kit.DIM, true, rows_left(why_top, fs(6.5), 3))
	hit(r1.merge(r2) if r2.size != Vector2.ZERO else r1, action)


## The left edge of the text strip under the content: clear of the front
## corners' discs (r 14 face units) on both sides.
func strip_x() -> float:
	return f(16, 0).x


## How many rows of `font_size` still fit between `top` and the face's bottom
## (at most `most`): what does not fit is elided, never drawn outside.
func rows_left(top: float, font_size: int, most: int) -> int:
	return clampi(int(floor((size.y - top) / Kit.font().get_height(font_size))), 0, most)


# --- drawing -----------------------------------------------------------------------

func _draw() -> void:
	for it in items:
		var col: Color = it["color"]
		var d: float = dash() if bool(it.get("dashed", false)) else 0.0
		match String(it["type"]):
			"text":
				var r: Rect2 = it["rect"]
				draw_string(Kit.font(), Vector2(r.position.x, r.position.y + Kit.font().get_ascent(int(it["size"]))),
					String(it["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(it["size"]), col)
			"line":
				if d > 0.0:
					Kit.dashed(self, it["a"], it["b"], col, float(it["width"]), d)
				else:
					draw_line(it["a"], it["b"], col, float(it["width"]), true)
			"circle":
				if bool(it["filled"]):
					draw_circle(it["c"], float(it["r"]), col)
				elif d > 0.0:
					Kit.outline(self, Kit.circle_points(it["c"], float(it["r"])), col, float(it["width"]), d)
				else:
					draw_arc(it["c"], float(it["r"]), 0.0, TAU, 48, col, float(it["width"]), true)
			"rect":
				var b: Rect2 = it["box"]
				if bool(it["filled"]):
					Kit.round_rect(self, b, float(it["radius"]), col, Color(0, 0, 0, 0), 0.0)
				else:
					Kit.round_rect(self, b, float(it["radius"]), Color(0, 0, 0, 0), col, float(it["width"]), d)
			"poly":
				Kit.outline(self, it["pts"], col, float(it["width"]), d)
