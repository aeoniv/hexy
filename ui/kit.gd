extends RefCounted
## THE DRAWING KIT (s6 screen): the prototype's colours and type
## (apps/hive/src/views/playground/design/interface.css, .hc-scope variables
## and the "discrete" cube block) and the one text rule every band and face
## uses -- a string is fitted to the width it is given (wrapped, then the last
## row elided), so no drawn text ever leaves its box.
## Sizes everywhere are CSS px of the prototype's phone times u (ui/screen.gd).

## interface.css:3 .hc-scope variables.
const INK := Color("#f0f6fc")
const MUTED := Color("#8ea3b5")
const LINE := Color("#213244")
const ACCENT := Color("#38bdf8")
const GOLD := Color("#f59e0b")
const EMERALD := Color("#10b981")
const PURPLE := Color("#a855f7")
const RED := Color("#ef4444")
## interface.css:317-325: face fill, active face fill, the one edge colour.
const FACE := Color("#0b1626")
const FACE_ACTIVE := Color("#16304a")
const EDGE := Color("#5aa9d6")
## interface.css:22 phone-frame radial-gradient(ellipse at 50% 40%, #0d1e30 0%, #02050b 70%).
const BG_IN := Color("#0d1e30")
const BG_OUT := Color("#02050b")
## rgba(142, 163, 181, a): the prototype's grey for empty / absent strokes.
const GREY := Color(142.0 / 255.0, 163.0 / 255.0, 181.0 / 255.0)
## Text greys: #e2e8f0 (component), #cbd5e1 (buttons), #94a3b8 (gear, close),
## #64748b (config sub).
const TEXT := Color("#e2e8f0")
const TEXT_2 := Color("#cbd5e1")
const SLATE := Color("#94a3b8")
const SLATE_DIM := Color("#64748b")
const DARK := Color("#04121c")

## Opacity of everything not on the active face (screen.cube "1.0 or 0.3").
const FAINT: float = 0.3

## THE FRAME (the 6 / 8 / 12 rings, the hexagon handle): colours, alphas and
## line widths the drawings use, in px at u = 1. Source: interface.css
## "Claude's reading: fixed 6 / 8 / 12 frame" (the need / hour arcs), the
## .node-btn / .node-ico seat rules, .hex-handle and .honey-cell, learnteach.css
## (.lt-fill, .lt-edge), connectshare.css (.cs-count).
## The human's vote (.seat-human), the hours lived (.hour-arc.lived).
const HUMAN := Color("#a8dbe8")
## The lowest need's arc (.need-cell.lowest).
const NEED_LOWEST := Color("#c3efff")
## The hour that is now (.hour-arc.present).
const HOUR_PRESENT := Color("#e1f7ff")
## The dark inside of an outlined hexagon (.source-hex::before) and of a seat (.node-ico).
const WELL := Color("#071321")
const SEAT_WELL := Color("#07101c")
## A word on a pale hexagon (.hex-handle), on a solid one (.honey-cell).
const HEX_TEXT := Color("#d7f3ff")
const HEX_TEXT_DARK := Color("#061521")
## A lit cell (.honey-cell.lit), the match fill (.lt-fill), the selected glow, a lit edge (.lt-edge.lit).
const HEX_LIT := Color("#d7f3ff")
const HEX_MATCH := Color("#a8e7ff")
const HEX_GLOW := Color("#bfeeff")
const EDGE_LIT := Color("#e2f8ff")
## A coin / a counted cell (.cs-count, .cs-coin).
const COIN := Color("#f5d285")
## rgba(56,189,248,a): the hexagon's body at its strengths (.hex-handle .28,
## recording .47, .honey-cell .65, solid .77, source level .66).
const HEX_FILL := Color(56.0 / 255.0, 189.0 / 255.0, 248.0 / 255.0, 0.28)
const HEX_REC := Color(56.0 / 255.0, 189.0 / 255.0, 248.0 / 255.0, 0.47)
const HEX_SOLID := Color(56.0 / 255.0, 189.0 / 255.0, 248.0 / 255.0, 0.65)
const HEX_LEVEL := Color(56.0 / 255.0, 189.0 / 255.0, 248.0 / 255.0, 0.66)
const HEX_SOLID_STRONG := Color(56.0 / 255.0, 189.0 / 255.0, 248.0 / 255.0, 0.77)
## rgba(142,163,181,a) at the alphas the seats and the dim hexagon use.
const SEAT_PLAIN := Color(142.0 / 255.0, 163.0 / 255.0, 181.0 / 255.0, 0.48)
const SEAT_ABSENT := Color(142.0 / 255.0, 163.0 / 255.0, 181.0 / 255.0, 0.75)
const SEAT_DIM := Color(142.0 / 255.0, 163.0 / 255.0, 181.0 / 255.0, 0.45)
const HEX_DIM := Color(142.0 / 255.0, 163.0 / 255.0, 181.0 / 255.0, 0.32)
## The dim hexagon is drawn at this opacity as a whole (.lt-skill.dim).
const HEX_DIM_OPACITY: float = 0.72

## Stroke opacities (stroke-opacity of the same rules).
const A_NEED_TRACK: float = 0.12
const A_NEED_LEVEL: float = 0.5
const A_NEED_LOWEST_TRACK: float = 0.65
const A_HOUR_LIVED: float = 0.5
const A_HOUR_FUTURE: float = 0.08
const A_HOUR_TRACK: float = 0.12
const A_LINK: float = 0.25
const A_LINK_CHORD: float = 0.1

## Line widths: the need arc, the hour arc, a link, a lit link, a seat's rim,
## the human's mark on a seat, a hexagon's rim, an edge, a lit edge, the running edge.
const W_NEED: float = 4.0
const W_HOUR: float = 3.0
const W_LINK: float = 1.0
const W_LINK_ON: float = 2.0
const W_SEAT: float = 1.75
const W_SEAT_STATE: float = 1.5
const W_SEAT_HUMAN: float = 2.5
const W_HEX: float = 2.0
const W_EDGE: float = 2.0
const W_EDGE_LIT: float = 3.0
const W_EDGE_RUN: float = 4.0

## --mono "JetBrains Mono", ui-monospace (design.css:134): not on Android, so
## the screen bundles DejaVu Sans Mono (ui/fonts, free licence,
## ui/fonts/LICENSE_DEJAVU.txt). Emoji come from the system fallback fonts.
const MONO: FontFile = preload("res://ui/fonts/DejaVuSansMono.ttf")

static var _bold: FontVariation = null
static var _sans: SystemFont = null
static var _sans_bold: FontVariation = null


static func font() -> Font:
	return MONO


## The mono at weight 600 / 700 (the prototype's labels): emboldened.
static func bold() -> Font:
	if _bold == null:
		_bold = FontVariation.new()
		_bold.base_font = MONO
		_bold.variation_embolden = 0.6
	return _bold


## --sans Inter, system-ui: the system sans (08's labels).
static func sans() -> Font:
	if _sans == null:
		_sans = SystemFont.new()
		_sans.font_names = PackedStringArray(["Inter", "Roboto", "Segoe UI", "sans-serif"])
	return _sans


static func sans_bold() -> Font:
	if _sans_bold == null:
		_sans_bold = FontVariation.new()
		_sans_bold.base_font = sans()
		_sans_bold.variation_embolden = 0.8
	return _sans_bold


static func width_of(text: String, size: int, f: Font = null) -> float:
	return (font() if f == null else f).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Draws `text` centred on (x, baseline y) (svg text-anchor middle).
static func text_mid(ci: CanvasItem, at: Vector2, text: String, size: int, color: Color, f: Font = null) -> void:
	var fo: Font = font() if f == null else f
	ci.draw_string(fo, Vector2(at.x - width_of(text, size, fo) / 2.0, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Draws `text` centred on a point both ways (dominant-baseline middle).
static func text_centre(ci: CanvasItem, at: Vector2, text: String, size: int, color: Color, f: Font = null) -> void:
	var fo: Font = font() if f == null else f
	text_mid(ci, Vector2(at.x, at.y + (fo.get_ascent(size) - fo.get_descent(size)) / 2.0), text, size, color, fo)


## `text` in rows no wider than `width`, at most `max_rows`; the last row is
## elided with "…" when the text does not fit.
static func fit(text: String, size: int, width: float, max_rows: int = 1, f: Font = null) -> PackedStringArray:
	var rows: PackedStringArray = PackedStringArray()
	if width <= 0.0 or max_rows <= 0:
		return rows
	var words: PackedStringArray = text.split(" ", false)
	var row: String = ""
	var i: int = 0
	while i < words.size():
		var trial: String = words[i] if row == "" else row + " " + words[i]
		if width_of(trial, size, f) <= width:
			row = trial
			i += 1
			continue
		if row == "":
			row = words[i]
			i += 1
		if rows.size() == max_rows - 1:
			break
		rows.append(_elide(row, size, width, f))
		row = ""
	var rest: String = row
	while i < words.size():
		rest += (" " if rest != "" else "") + words[i]
		i += 1
	if rest != "":
		rows.append(_elide(rest, size, width, f))
	return rows


static func _elide(text: String, size: int, width: float, f: Font = null) -> String:
	if width_of(text, size, f) <= width:
		return text
	var t: String = text
	while t.length() > 0 and width_of(t + "…", size, f) > width:
		t = t.substr(0, t.length() - 1)
	return t + "…" if width_of(t + "…", size, f) <= width else ""


## A dashed segment a -> b (svg stroke-dasharray dash gap).
static func dash_line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float, dash: float, gap: float) -> void:
	var length: float = a.distance_to(b)
	if length <= 0.0 or dash <= 0.0:
		return
	var dir: Vector2 = (b - a) / length
	var t: float = 0.0
	while t < length:
		ci.draw_line(a + dir * t, a + dir * minf(t + dash, length), color, width)
		t += dash + gap


## A dashed circle (dash and gap measured along the circumference).
static func dash_circle(ci: CanvasItem, c: Vector2, r: float, color: Color, width: float, dash: float, gap: float) -> void:
	if r <= 0.0 or dash <= 0.0:
		return
	var circ: float = TAU * r
	var t: float = 0.0
	while t < circ:
		var a0: float = t / r
		var a1: float = minf(t + dash, circ) / r
		ci.draw_arc(c, r, a0, a1, maxi(2, int((a1 - a0) * r / 3.0) + 2), color, width)
		t += dash + gap


## A dashed arc from a0 to a1 (radians).
static func dash_arc(ci: CanvasItem, c: Vector2, r: float, a0: float, a1: float, color: Color, width: float, dash: float, gap: float) -> void:
	var total: float = (a1 - a0) * r
	var t: float = 0.0
	while t < total:
		var s0: float = a0 + t / r
		var s1: float = a0 + minf(t + dash, total) / r
		ci.draw_arc(c, r, s0, s1, maxi(2, int((s1 - s0) * r / 3.0) + 2), color, width)
		t += dash + gap


## The outline of a rounded rect (CSS border-radius), clockwise from the top left.
static func round_points(r: Rect2, radius: float) -> PackedVector2Array:
	# Just under half the short side: at exactly half two arcs share points
	# and the polygon no longer triangulates (a 0.1 level bar on 02).
	var rad: float = clampf(radius, 0.0, minf(r.size.x, r.size.y) / 2.0 * 0.96)
	if rad <= 0.01:
		return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	var pts: PackedVector2Array = PackedVector2Array()
	var centres: Array[Vector2] = [Vector2(r.end.x - rad, r.position.y + rad), Vector2(r.end.x - rad, r.end.y - rad),
		Vector2(r.position.x + rad, r.end.y - rad), Vector2(r.position.x + rad, r.position.y + rad)]
	var start: Array[float] = [-PI / 2.0, 0.0, PI / 2.0, PI]
	for c in range(4):
		for i in range(7):
			pts.append(centres[c] + Vector2.from_angle(start[c] + PI / 2.0 * i / 6.0) * rad)
	return pts


## A closed outline, solid or dashed.
static func outline(ci: CanvasItem, pts: PackedVector2Array, color: Color, width: float, dash: float = 0.0, gap: float = -1.0) -> void:
	if pts.size() < 2:
		return
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	if dash <= 0.0:
		ci.draw_polyline(closed, color, width, true)
		return
	var g: float = dash if gap < 0.0 else gap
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
				left = dash if on else g


## A rounded rect: filled and / or stroked (dashed when dash > 0). The
## stroke is drawn inside the box (CSS border-box).
static func round_rect(ci: CanvasItem, r: Rect2, radius: float, fill: Color, stroke: Color, width: float, dash: float = 0.0, gap: float = -1.0) -> void:
	if r.size.x < 0.5 or r.size.y < 0.5:
		return
	if fill.a > 0.0:
		ci.draw_colored_polygon(round_points(r, radius), fill)
	if stroke.a > 0.0 and width > 0.0:
		var inner: Rect2 = r.grow(-width / 2.0)
		outline(ci, round_points(inner, maxf(0.0, radius - width / 2.0)), stroke, width, dash, gap)


## A soft glow (CSS box-shadow 0 0 blur colour) around a segment: a few wide
## translucent strokes. Cheap enough for the 01 core at 60 fps.
static func glow_line(ci: CanvasItem, a: Vector2, b: Vector2, color: Color, width: float, blur: float) -> void:
	for k in [1.0, 0.6, 0.3]:
		ci.draw_line(a, b, Color(color, color.a * 0.12), width + blur * k, true)


static func glow_circle(ci: CanvasItem, c: Vector2, r: float, color: Color, blur: float) -> void:
	for k in [1.0, 0.6, 0.3]:
		ci.draw_circle(c, r + blur * k, Color(color, color.a * 0.12))


# --- touch and press (ly1) -----------------------------------------------------------

## Canvas units per dp, set by ui/screen.gd layout from the display (the
## phone's density; on a desktop and in tests one CSS px of the design is one dp).
static var dp: float = 1.0
## The smallest touch target on a side, in dp (Material's 48 dp).
const TOUCH_DP: float = 48.0
## How long a pressed handle's mark stays bright.
const PRESS_MS: int = 120


## The touch minimum in canvas units now.
static func touch_px() -> float:
	return TOUCH_DP * dp


## `r` grown about its centre to the touch minimum on each side (never shrunk).
static func touch_rect(r: Rect2) -> Rect2:
	var m: float = touch_px()
	return r.grow_individual(maxf(0.0, (m - r.size.x) / 2.0), maxf(0.0, (m - r.size.y) / 2.0),
		maxf(0.0, (m - r.size.x) / 2.0), maxf(0.0, (m - r.size.y) / 2.0))


## How bright a mark pressed at `at_ms` is at `now_ms`: 1 on the press, 0 after PRESS_MS.
static func press_level(at_ms: int, now_ms: int) -> float:
	if at_ms < 0 or now_ms < at_ms:
		return 0.0
	return clampf(1.0 - float(now_ms - at_ms) / float(PRESS_MS), 0.0, 1.0)


## The press mark: the handle's hexagon brightened in the accent, fading with `level`.
static func draw_press(ci: CanvasItem, r: Rect2, level: float) -> void:
	if level <= 0.0 or r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var c: Vector2 = r.get_center()
	var w: float = r.size.x
	var h: float = r.size.y
	var pts: PackedVector2Array = PackedVector2Array([
		c + Vector2(-w / 4.0, -h / 2.0), c + Vector2(w / 4.0, -h / 2.0), c + Vector2(w / 2.0, 0.0),
		c + Vector2(w / 4.0, h / 2.0), c + Vector2(-w / 4.0, h / 2.0), c + Vector2(-w / 2.0, 0.0)])
	ci.draw_colored_polygon(pts, Color(ACCENT, 0.28 * level))
	pts.append(pts[0])
	ci.draw_polyline(pts, Color(ACCENT, level), maxf(1.0, 2.0 * dp))
