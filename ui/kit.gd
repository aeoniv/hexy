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


static func font() -> Font:
	return ThemeDB.fallback_font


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
		t += dash * 1.6


static func dashed_circle(ci: CanvasItem, c: Vector2, r: float, color: Color, width: float) -> void:
	var n: int = maxi(12, int(r / 2.0))
	for i in range(0, n, 2):
		ci.draw_arc(c, r, TAU * i / n, TAU * (i + 1) / n, 4, color, width)


static func dashed_rect(ci: CanvasItem, r: Rect2, color: Color, width: float, dash: float) -> void:
	dashed(ci, r.position, Vector2(r.end.x, r.position.y), color, width, dash)
	dashed(ci, Vector2(r.end.x, r.position.y), r.end, color, width, dash)
	dashed(ci, r.end, Vector2(r.position.x, r.end.y), color, width, dash)
	dashed(ci, Vector2(r.position.x, r.end.y), r.position, color, width, dash)
