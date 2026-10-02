extends RefCounted
## THE DRAWING KIT (s6 screen): the wireframes' colours and the one text rule
## every band and face uses -- a string is fitted to the width it is given
## (wrapped, then the last row elided), so no drawn text ever leaves its box.
## Colours are the wireframes' (sdlc/hexy/design/wireframes.json svg): flat
## fills, 1 px edges, no gradient, glow, blur or shadow (interface.screen.cube).

const BG := Color("#070b14")
const PANEL := Color("#0b1322")
const PANEL_2 := Color("#0d1626")
const EDGE := Color("#2b3a52")
const DIM := Color("#6b7d99")
const TEXT := Color("#c7d4ea")
const BRIGHT := Color("#e2e8f0")
const FACE := Color("#26375a")
const FACE_EDGE := Color("#8fb4e8")
const ACCENT := Color("#38bdf8")
const HEXY := Color("#34d399")
const PURPLE := Color("#a78bfa")
const AMBER := Color("#f59e0b")

## Opacity of everything not on the active face (interface.screen.cube).
const FAINT: float = 0.3

## The wireframes' type is monospace (font-family "Consolas, Menlo,
## monospace"). Consolas / Menlo are not on Android, so the screen bundles
## DejaVu Sans Mono (ui/fonts, Bitstream Vera licence + public-domain DejaVu
## changes: free to redistribute, ui/fonts/LICENSE_DEJAVU.txt). Glyphs it has
## not got (the colour emoji icons) come from the system fallback fonts.
const MONO: FontFile = preload("res://ui/fonts/DejaVuSansMono.ttf")


static func font() -> Font:
	return MONO


static func width_of(text: String, size: int) -> float:
	return font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## `text` in rows no wider than `width`, at most `max_rows`; the last row is
## elided with "…" when the text does not fit.
static func fit(text: String, size: int, width: float, max_rows: int = 1) -> PackedStringArray:
	var rows: PackedStringArray = PackedStringArray()
	if width <= 0.0 or max_rows <= 0:
		return rows
	var words: PackedStringArray = text.split(" ", false)
	var row: String = ""
	var i: int = 0
	while i < words.size():
		var trial: String = words[i] if row == "" else row + " " + words[i]
		if width_of(trial, size) <= width:
			row = trial
			i += 1
			continue
		if row == "":
			row = words[i]
			i += 1
		if rows.size() == max_rows - 1:
			break
		rows.append(_elide(row, size, width))
		row = ""
	var rest: String = row
	while i < words.size():
		rest += (" " if rest != "" else "") + words[i]
		i += 1
	if rest != "":
		rows.append(_elide(rest, size, width))
	return rows


static func _elide(text: String, size: int, width: float) -> String:
	if width_of(text, size) <= width:
		return text
	var t: String = text
	while t.length() > 0 and width_of(t + "…", size) > width:
		t = t.substr(0, t.length() - 1)
	return t + "…" if width_of(t + "…", size) <= width else ""


## A dashed segment a -> b (dash and gap in px).
static func dashed(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float, dash: float) -> void:
	var length: float = a.distance_to(b)
	if length <= 0.0:
		return
	var dir: Vector2 = (b - a) / length
	var t: float = 0.0
	while t < length:
		ci.draw_line(a + dir * t, a + dir * minf(t + dash, length), color, width)
		t += dash * 5.0 / 3.0


static func dashed_circle(ci: CanvasItem, c: Vector2, r: float, color: Color, width: float) -> void:
	var n: int = maxi(12, int(r / 2.0))
	for i in range(0, n, 2):
		ci.draw_arc(c, r, TAU * i / n, TAU * (i + 1) / n, 4, color, width)


static func dashed_rect(ci: CanvasItem, r: Rect2, color: Color, width: float, dash: float) -> void:
	dashed(ci, r.position, Vector2(r.end.x, r.position.y), color, width, dash)
	dashed(ci, Vector2(r.end.x, r.position.y), r.end, color, width, dash)
	dashed(ci, r.end, Vector2(r.position.x, r.end.y), color, width, dash)
	dashed(ci, Vector2(r.position.x, r.end.y), r.position, color, width, dash)


## The outline of a rounded rect (svg rect rx), clockwise from the top left.
static func round_points(r: Rect2, radius: float) -> PackedVector2Array:
	var rad: float = clampf(radius, 0.0, minf(r.size.x, r.size.y) / 2.0)
	var pts: PackedVector2Array = PackedVector2Array()
	if rad <= 0.01:
		return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var centres: Array[Vector2] = [Vector2(r.end.x - rad, r.position.y + rad), Vector2(r.end.x - rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.end.y - rad), Vector2(r.position.x + rad, r.position.y + rad)]
	var start: Array[float] = [-PI / 2.0, 0.0, PI / 2.0, PI]
	for c in range(4):
		for i in range(7):
			pts.append(centres[c] + Vector2.from_angle(start[c] + PI / 2.0 * i / 6.0) * rad)
	return pts


## A closed outline, solid or dashed (svg stroke-dasharray "3 2": dash, then
## two thirds of it as the gap).
static func outline(ci: CanvasItem, pts: PackedVector2Array, color: Color, width: float, dash: float = 0.0) -> void:
	if pts.size() < 2:
		return
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	if dash <= 0.0:
		ci.draw_polyline(closed, color, width, true)
		return
	var on: bool = true
	var left: float = dash
	for i in range(closed.size() - 1):
		var a: Vector2 = closed[i]
		var b: Vector2 = closed[i + 1]
		var seg: float = a.distance_to(b)
		var t: float = 0.0
		while t < seg:
			var step: float = minf(left, seg - t)
			if on:
				ci.draw_line(a.lerp(b, t / seg), a.lerp(b, (t + step) / seg), color, width)
			t += step
			left -= step
			if left <= 0.0001:
				on = not on
				left = dash if on else dash * 2.0 / 3.0


## A rounded rect: filled and / or stroked (dashed when dash > 0).
static func round_rect(ci: CanvasItem, r: Rect2, radius: float, fill: Color, stroke: Color, width: float, dash: float = 0.0) -> void:
	var pts: PackedVector2Array = round_points(r, radius)
	if fill.a > 0.0:
		ci.draw_colored_polygon(pts, fill)
	if stroke.a > 0.0 and width > 0.0:
		outline(ci, pts, stroke, width, dash)


## A circle outline as points (for dashed circles in the svg's dash rhythm).
static func circle_points(c: Vector2, r: float) -> PackedVector2Array:
	var n: int = clampi(int(r), 16, 72)
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(n):
		pts.append(c + Vector2.from_angle(TAU * i / n) * r)
	return pts
