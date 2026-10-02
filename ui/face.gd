extends Control
## ONE FACE'S DRAWING (s6 screen), the base of ui/faces/*. A face is drawn
## inside the active cube face, inset 14 %, clipped (interface.screen.cube
## faceContent). It is laid out in build() from the model's face view --
## never in _draw -- into two lists:
##   items  what is drawn (text rows, lines, circles, rects), each with the
##          rect it covers, so a test can prove nothing leaves the face;
##   hits   tap targets {rect, action}; a tap lands on the nearest one
##          (interface.screen.cube hit: targets >= 40 px).
## The face takes no input itself (mouse_filter IGNORE): the cube under it
## reads every gesture and asks hit_at() what a tap landed on.

const Kit = preload("res://ui/kit.gd")
## The smallest face text at the 400 px design (cube edge 376).
const MIN_PX: float = 12.0

var items: Array[Dictionary] = []
var hits: Array[Dictionary] = []
## The cube's unit (edge / 376): sizes, insets, strokes and fonts scale by it.
var u: float = 1.0
var view: Dictionary = {}


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Lay the face out for `v` (the model's face view) at the current size.
func show_view(v: Dictionary, unit: float) -> void:
	view = v
	u = unit
	items.clear()
	hits.clear()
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


# --- the layout primitives ------------------------------------------------------

## A face's font size: the design size, never below MIN_PX, times the cube's
## unit (u here = edge / 376, handed in by ui/cube_view.gd), so face text
## grows with the cube and is never under 12 px at the 400 px design.
func fs(px: float) -> int:
	return int(round(maxf(px, MIN_PX) * u))


## Text fitted into `box` (rows of `size`), aligned left / centre. Returns the
## rect the rows really cover.
func text(box: Rect2, s: String, size: int, color: Color, centred: bool = false, max_rows: int = 1) -> Rect2:
	var rows: PackedStringArray = Kit.fit(s, size, box.size.x, max_rows)
	var line_h: float = Kit.font().get_height(size)
	var covered: Rect2 = Rect2(box.position, Vector2.ZERO)
	for i in range(rows.size()):
		var w: float = Kit.width_of(rows[i], size)
		var x: float = box.position.x + ((box.size.x - w) / 2.0 if centred else 0.0)
		var r: Rect2 = Rect2(Vector2(x, box.position.y + i * line_h), Vector2(w, line_h))
		items.append({"type": "text", "rect": r, "text": rows[i], "size": size, "color": color})
		covered = r if i == 0 else covered.merge(r)
	return covered


func line(a: Vector2, b: Vector2, color: Color, width: float = 1.0, is_dashed: bool = false) -> void:
	var r: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(width / 2.0)
	items.append({"type": "line", "rect": r, "a": a, "b": b, "color": color, "width": width, "dashed": is_dashed})


func circle(c: Vector2, r: float, color: Color, filled: bool = false, width: float = 1.0, is_dashed: bool = false) -> void:
	items.append({"type": "circle", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0).grow(width / 2.0),
		"c": c, "r": r, "color": color, "filled": filled, "width": width, "dashed": is_dashed})


func box(r: Rect2, color: Color, filled: bool = false, width: float = 1.0, is_dashed: bool = false) -> void:
	# The stroke is drawn inside the box, so the box is all it covers.
	items.append({"type": "rect", "rect": r, "box": r if filled else r.grow(-width / 2.0),
		"color": color, "filled": filled, "width": width, "dashed": is_dashed})


func hit(r: Rect2, action: Dictionary) -> void:
	hits.append({"rect": r, "action": action})


## The face's absent line: what is missing (bright) and why (dim), centred in
## the lower part of the face; tapping it takes the face's one action.
func absent_line(v: Dictionary, top: float, action: Dictionary = {"do": "absent"}) -> void:
	var w: float = size.x
	var r1: Rect2 = text(Rect2(0, top, w, 0), String(v.get("line", "")), fs(12), Kit.TEXT, true, rows_left(top, fs(12), 2))
	var why_top: float = r1.end.y + 2.0 * u
	var r2: Rect2 = text(Rect2(0, why_top, w, 0), String(v.get("why", "")), fs(10), Kit.DIM, true, rows_left(why_top, fs(10), 3))
	hit(r1.merge(r2) if r2.size != Vector2.ZERO else r1, action)


## How many rows of `font_size` still fit between `top` and the face's bottom
## (at most `most`): what does not fit is elided, never drawn outside.
func rows_left(top: float, font_size: int, most: int) -> int:
	return clampi(int(floor((size.y - top) / Kit.font().get_height(font_size))), 0, most)


# --- drawing -----------------------------------------------------------------------

func _draw() -> void:
	for it in items:
		var col: Color = it["color"]
		match String(it["type"]):
			"text":
				var r: Rect2 = it["rect"]
				draw_string(Kit.font(), Vector2(r.position.x, r.position.y + Kit.font().get_ascent(int(it["size"]))),
					String(it["text"]), HORIZONTAL_ALIGNMENT_LEFT, -1, int(it["size"]), col)
			"line":
				if bool(it["dashed"]):
					Kit.dashed(self, it["a"], it["b"], col, float(it["width"]), 4.0 * u)
				else:
					draw_line(it["a"], it["b"], col, float(it["width"]))
			"circle":
				if bool(it["filled"]):
					draw_circle(it["c"], float(it["r"]), col)
				elif bool(it["dashed"]):
					Kit.dashed_circle(self, it["c"], float(it["r"]), col, float(it["width"]))
				else:
					draw_arc(it["c"], float(it["r"]), 0.0, TAU, 32, col, float(it["width"]))
			"rect":
				var b: Rect2 = it["box"]
				if bool(it["filled"]):
					draw_rect(b, col, true)
				elif bool(it["dashed"]):
					Kit.dashed_rect(self, b, col, float(it["width"]), 4.0 * u)
				else:
					draw_rect(b, col, false, float(it["width"]))
