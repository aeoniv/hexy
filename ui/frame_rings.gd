extends RefCounted
## THE RINGS OF 6, 8 AND 12 (wire-k): what the frame draws under every face,
## from the console's engine.ts (drawFrame, drawVotes), interface.css
## ("fixed 6 / 8 / 12 frame", .node-btn, .ring-edge) and ring.ts.
##
## Static and stateless: it reads no tick and no model. It is handed one plain
## dictionary, builds a plan (a list of drawing operations, which the tests
## read) and draws the plan on a CanvasItem (inside that item's draw).
##
##   view = {
##     layout   a layout of frame_geometry (ring_layout / screen_layout)  [required]
##     centre   the rings' centre in the item's px (default: layout.centre, else 0, 0)
##     u        px per CSS px for widths and marks (default 1)
##     show     {needs, parts, hours}: false hides a ring (default: all drawn)
##     needs    ring of 6: six {level 0..1 or null, flash 0..1, day bool}, line 1 first;
##              level null = absent (the track only), 0 = no fill
##     lowest   the index (0..5) of the lowest line, or -1
##     hours    ring of 12: twelve "lived" / "present" / "future", period 0 first; null = absent
##     seats    ring of 8, by seat index 0..7: {state "present" | "dim" | "absent", alpha, pulse}
##              (pulse 0..1 is the progress of the 0.9 s ring, absent or -1 = none)
##     plain    true on 01: the seats are plain circles, no state
##     links    the twelve links, in the order of frame_geometry.seat_links(): {on, shine}
##     votes    {human, hexy}: each a vote {seat, margin, present} or null
##   }
## Ring of 8 on 01: two marks per seat. The human's vote lights the circle of
## its seat, Hexy's vote lights its centre, at opacity 0.45 + 0.55 x margin; a
## vote that is absent, unfed or zero draws nothing.

const Kit = preload("res://ui/kit.gd")
const Frame = preload("res://ui/frame_geometry.gd")

## Dash and gap of an absent seat's rim.
const DASH: float = 3.0
const GAP: float = 2.5
## Where a line's mark on the day sits beyond its arc, and its size.
const DAY_OFFSET: float = 7.0
const DAY_RADIUS: float = 2.0
## The seat's pulse grows to this scale of its circle.
const PULSE_GROW: float = 0.8
## The hexy mark: a 16 px dot.
const HEXY_DOT: float = 8.0


## Draws the rings of `view` on `ci`.
static func draw(ci: CanvasItem, view: Dictionary) -> void:
	for op: Dictionary in plan(view):
		_run(ci, op)


# --- the plan ------------------------------------------------------------------------

## The drawing operations of `view`, back to front: hours, needs, links, seats, votes.
## Each is {op, ring, tag, ...}: op "line" (pts, color, width), "circle" (c, r,
## color, width, dash), "disc" (c, r, color), "glow" (c, r, color, blur) or
## "glow_line" (pts, color, width, blur).
static func plan(view: Dictionary) -> Array[Dictionary]:
	var ops: Array[Dictionary] = []
	var layout: Dictionary = view.get("layout", {})
	if layout.is_empty() or not layout.has("r"):
		return ops
	var at: Vector2 = view.get("centre", layout.get("centre", Vector2.ZERO))
	var u: float = float(view.get("u", 1.0))
	var show: Dictionary = view.get("show", {})
	if bool(show.get("hours", true)):
		_hours(ops, at, layout, view.get("hours"), u)
	if bool(show.get("needs", true)):
		_needs(ops, at, layout, view.get("needs"), int(view.get("lowest", -1)), u)
	if bool(show.get("parts", true)):
		_links(ops, at, layout, view.get("links"), u)
		_seats(ops, at, layout, view.get("seats"), bool(view.get("plain", false)), u)
		if bool(view.get("plain", false)):
			_votes(ops, at, layout, view.get("votes"), u)
		if view.get("teach") == "seat":
			var seat: int = Frame.SEAT_ORDER[0]
			var c: Vector2 = at + Frame.seat_point(seat, float(layout["r"]))
			ops.append({"op": "glow", "ring": "seats", "tag": "teach", "seat": seat, "c": c,
				"r": Frame.NODE_DRAWN * u, "color": Color(Kit.HEX_GLOW, 0.55), "blur": 3.0 * u})
			ops.append(_ring(seat, "teach", c, Frame.NODE_DRAWN * u, Kit.HEX_LIT, Kit.W_SEAT * u, false))
	if bool(view.get("plain", false)):
		_faint(ops, u)
	return ops


## (vs2) On 01 the rings stand behind the BODY rim at the retired version's
## faint weight (D:/GitHub/hexy scripts/body_dial_2d.gd:69, the framing ring
## 1 px at alpha 0.18; measured on shots/prev-01.png: the thin rings behind
## the BODY dial): the hour and need tracks and the unlit links drawn 1 px at
## alpha at most FAINT_A. Readings (levels, lived hours, lit links), the
## seats and their taps are untouched.
const FAINT_A: float = 0.18
const FAINT_W: float = 1.0
static func _faint(ops: Array[Dictionary], u: float) -> void:
	for op: Dictionary in ops:
		var ring: String = String(op.get("ring", ""))
		var track: bool = (ring == "hours" or ring == "needs") and String(op.get("tag", "")) == "track"
		var unlit_link: bool = ring == "links" and op.get("op") == "line" and is_equal_approx(float(op.get("width", 0.0)), Kit.W_LINK * u)
		if track or unlit_link:
			op["width"] = FAINT_W * u
			var c: Color = op["color"]
			op["color"] = Color(c, minf(c.a, FAINT_A))


## Ring of 12: the day waxing. Lived periods lit, the present one brighter (with a glow), the future faint.
static func _hours(ops: Array[Dictionary], at: Vector2, layout: Dictionary, hours: Variant, u: float) -> void:
	if not (hours is Array) or (hours as Array).size() != 12:
		return
	var radius: float = float(layout["hours"])
	for i in range(12):
		var phase: String = String((hours as Array)[i])
		var pts: PackedVector2Array = _shift(Frame.hour_arc(radius, i), at)
		var color: Color = Color(Kit.EDGE, Kit.A_HOUR_TRACK)
		match phase:
			"lived":
				color = Color(Kit.HUMAN, Kit.A_HOUR_LIVED)
			"present":
				color = Kit.HOUR_PRESENT
				ops.append({"op": "glow_line", "ring": "hours", "tag": "glow", "pts": pts, "color": Kit.HUMAN, "width": Kit.W_HOUR * u, "blur": 3.0 * u})
			"future":
				color = Color(Kit.EDGE, Kit.A_HOUR_FUTURE)
		ops.append({"op": "line", "ring": "hours", "tag": phase if phase != "" else "track", "pts": pts, "color": color, "width": Kit.W_HOUR * u})


## Ring of 6: the six lines. A track each; the level filling it clockwise from
## the arc's start; the lowest line brighter. An absent level draws the track only.
## A fed line's flash lights its fill; a line fed today carries a small mark beside its arc.
static func _needs(ops: Array[Dictionary], at: Vector2, layout: Dictionary, needs: Variant, lowest: int, u: float) -> void:
	var radius: float = float(layout["needs"])
	for i in range(6):
		var e: Dictionary = {}
		if needs is Array and i < (needs as Array).size() and (needs as Array)[i] is Dictionary:
			e = (needs as Array)[i]
		var low: bool = i == lowest
		var angle: float = Frame.need_angle(i)
		var track: PackedVector2Array = _shift(Frame.cell_arc(radius, 0.0, 6, angle, 1.0, 10.0), at)
		ops.append({"op": "line", "ring": "needs", "tag": "track", "line": i, "pts": track,
			"color": Color(Kit.NEED_LOWEST, Kit.A_NEED_LOWEST_TRACK) if low else Color(Kit.EDGE, Kit.A_NEED_TRACK), "width": Kit.W_NEED * u})
		var level: Variant = e.get("level")
		if not _number(level):
			continue
		var fill: PackedVector2Array = _shift(Frame.cell_arc(radius, 0.0, 6, angle, float(level), 10.0), at)
		if fill.size() >= 2:
			ops.append({"op": "line", "ring": "needs", "tag": "level", "line": i, "pts": fill,
				"color": Kit.NEED_LOWEST if low else Color(Kit.EDGE, Kit.A_NEED_LEVEL), "width": Kit.W_NEED * u})
			var flash: float = clampf(float(e.get("flash", 0.0)), 0.0, 1.0) if _number(e.get("flash")) else 0.0
			if flash > 0.0:
				ops.append({"op": "line", "ring": "needs", "tag": "flash", "line": i, "pts": fill,
					"color": Color(Kit.EDGE_LIT, flash), "width": Kit.W_NEED * u})
		if bool(e.get("day", false)):
			var dot: Vector2 = at + Frame.polar(radius + DAY_OFFSET * u, angle)
			ops.append({"op": "glow", "ring": "needs", "tag": "day", "line": i, "c": dot, "r": DAY_RADIUS * u, "color": Kit.EDGE_LIT, "blur": 3.0 * u})
			ops.append({"op": "disc", "ring": "needs", "tag": "day", "line": i, "c": dot, "r": DAY_RADIUS * u, "color": Kit.EDGE_LIT})


## The twelve links: faint (chords fainter); lit and thick when `on` or `shine`.
static func _links(ops: Array[Dictionary], at: Vector2, layout: Dictionary, links: Variant, u: float) -> void:
	var all: Array[Dictionary] = Frame.seat_links()
	for i in range(all.size()):
		var st: Dictionary = {}
		if links is Array and i < (links as Array).size() and (links as Array)[i] is Dictionary:
			st = (links as Array)[i]
		var lit: bool = bool(st.get("on", false)) or bool(st.get("shine", false))
		var chord: bool = String(all[i]["kind"]) == "chord"
		var alpha: float = 1.0 if lit else (Kit.A_LINK_CHORD if chord else Kit.A_LINK)
		var pts: PackedVector2Array = _shift(Frame.edge_points(all[i], layout), at)
		if pts.size() >= 2:
			ops.append({"op": "line", "ring": "links", "tag": "lit" if lit else ("chord" if chord else "arc"), "link": i,
				"pts": pts, "color": Color(Kit.EDGE, alpha), "width": (Kit.W_LINK_ON if lit else Kit.W_LINK) * u})


## The eight seats, by seat index. Plain circles on 01; else absent (dashed), dim
## (solid, faint) or present (solid), at the seat's own opacity; a pulse is one ring growing and fading.
static func _seats(ops: Array[Dictionary], at: Vector2, layout: Dictionary, seats: Variant, plain: bool, u: float) -> void:
	var r: float = float(layout["r"])
	for seat in Frame.SEAT_ORDER:
		var st: Dictionary = {}
		if seats is Array and seat < (seats as Array).size() and (seats as Array)[seat] is Dictionary:
			st = (seats as Array)[seat]
		var c: Vector2 = at + Frame.seat_point(seat, r)
		var a: float = clampf(float(st.get("alpha", 1.0)), 0.0, 1.0) if _number(st.get("alpha")) else 1.0
		var state: String = "plain" if plain else String(st.get("state", "absent"))
		var drawn: float = Frame.NODE_DRAWN * u
		match state:
			"plain":
				ops.append(_ring(seat, "plain", c, drawn - Kit.W_SEAT * u / 2.0, _faded(Kit.SEAT_PLAIN, a), Kit.W_SEAT * u, false))
			"present":
				ops.append({"op": "disc", "ring": "seats", "tag": "well", "seat": seat, "c": c, "r": drawn, "color": _faded(Kit.SEAT_WELL, a)})
				ops.append(_ring(seat, "present", c, drawn - Kit.W_SEAT_STATE * u / 2.0, _faded(Kit.EDGE, a), Kit.W_SEAT_STATE * u, false))
			"dim":
				ops.append({"op": "disc", "ring": "seats", "tag": "well", "seat": seat, "c": c, "r": drawn, "color": _faded(Kit.SEAT_WELL, a)})
				ops.append(_ring(seat, "dim", c, drawn - Kit.W_SEAT_STATE * u / 2.0, _faded(Kit.SEAT_DIM, a), Kit.W_SEAT_STATE * u, false))
			_:
				ops.append({"op": "disc", "ring": "seats", "tag": "well", "seat": seat, "c": c, "r": drawn, "color": _faded(Kit.SEAT_WELL, a)})
				ops.append(_ring(seat, "absent", c, drawn - Kit.W_SEAT_STATE * u / 2.0, _faded(Kit.SEAT_ABSENT, a), Kit.W_SEAT_STATE * u, true))
		if not plain and _number(st.get("pulse")):
			var p: float = float(st["pulse"])
			if p >= 0.0 and p < 1.0:
				ops.append(_ring(seat, "pulse", c, drawn * (1.0 + PULSE_GROW * p), Color(Kit.EDGE, 1.0 - p), Kit.W_SEAT_STATE * u, false))


## The election marks (01): the human lights the circle of its seat, Hexy its centre.
static func _votes(ops: Array[Dictionary], at: Vector2, layout: Dictionary, votes: Variant, u: float) -> void:
	if not (votes is Dictionary):
		return
	var v: Dictionary = votes
	var marks: Dictionary = Frame.seat_marks(v.get("human"), v.get("hexy"))
	var r: float = float(layout["r"])
	if marks["human"] != null:
		var a: float = float(marks["human"])
		var c: Vector2 = at + Frame.seat_point(int((v["human"] as Dictionary)["seat"]), r)
		ops.append({"op": "glow", "ring": "votes", "tag": "human", "c": c, "r": Frame.NODE_DRAWN * u, "color": Color(Kit.HUMAN, a), "blur": 10.0 * u})
		ops.append({"op": "circle", "ring": "votes", "tag": "human", "c": c, "r": (Frame.NODE_DRAWN - Kit.W_SEAT_HUMAN / 2.0) * u,
			"color": Color(Kit.HUMAN, a), "width": Kit.W_SEAT_HUMAN * u, "dash": false})
	if marks["hexy"] != null:
		var a2: float = float(marks["hexy"])
		var c2: Vector2 = at + Frame.seat_point(int((v["hexy"] as Dictionary)["seat"]), r)
		ops.append({"op": "glow", "ring": "votes", "tag": "hexy", "c": c2, "r": HEXY_DOT * u, "color": Color(Kit.ACCENT, a2), "blur": 8.0 * u})
		ops.append({"op": "disc", "ring": "votes", "tag": "hexy", "c": c2, "r": HEXY_DOT * u, "color": Color(Kit.ACCENT, a2)})


static func _ring(seat: int, tag: String, c: Vector2, radius: float, color: Color, width: float, dash: bool) -> Dictionary:
	return {"op": "circle", "ring": "seats", "tag": tag, "seat": seat, "c": c, "r": radius, "color": color, "width": width, "dash": dash}


static func _faded(c: Color, a: float) -> Color:
	return Color(c, c.a * a)


static func _number(x: Variant) -> bool:
	return (x is int or x is float) and is_finite(float(x))


static func _shift(pts: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	if by == Vector2.ZERO:
		return pts
	var out: PackedVector2Array = PackedVector2Array()
	out.resize(pts.size())
	for i in range(pts.size()):
		out[i] = pts[i] + by
	return out


# --- drawing -------------------------------------------------------------------------

static func _run(ci: CanvasItem, op: Dictionary) -> void:
	match String(op["op"]):
		"line":
			ci.draw_polyline(op["pts"], op["color"], float(op["width"]), true)
		"glow_line":
			for k in [1.0, 0.6, 0.3]:
				var c: Color = op["color"]
				ci.draw_polyline(op["pts"], Color(c, c.a * 0.12), float(op["width"]) + float(op["blur"]) * k, true)
		"circle":
			if bool(op["dash"]):
				Kit.dash_circle(ci, op["c"], float(op["r"]), op["color"], float(op["width"]), DASH, GAP)
			else:
				ci.draw_arc(op["c"], float(op["r"]), 0.0, TAU, 48, op["color"], float(op["width"]), true)
		"disc":
			ci.draw_circle(op["c"], float(op["r"]), op["color"])
		"glow":
			Kit.glow_circle(ci, op["c"], float(op["r"]), op["color"], float(op["blur"]))
