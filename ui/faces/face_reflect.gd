extends "res://ui/face.gd"
## 07: one concentric plate. Drawing units scale with the square, strokes with u.
const Geometry = preload("res://ui/frame_geometry.gd")
## (cl2, test_layers: the ui loads no logic) wedge_trigram.gd TRIGRAM, the Gray order; tests/ui/test_ui_tables.gd holds it equal.
const WEDGE_TRIGRAM: Array[int] = [0, 1, 3, 2, 6, 7, 5, 4]
const BASE: Color = Style.LINE
const LIT: Color = Style.BRIGHT
var scale_plate: float = 1.0
var centre: Vector2 = Vector2.ZERO
var _wheel_angles: Array = []
var _drawn_cast: Variant = null
var _drawn_pairs: String = ""


static func matrix_point(figure: int) -> Vector2:
	return Vector2(Geometry.seat_place(figure & 7) - 3.5, Geometry.seat_place(figure >> 3) - 3.5) * 8.0


static func plate_radii(side: float) -> Dictionary:
	var s: float = side / 388.0
	return {"scale": s, "matrix": sqrt(2.0) * 32 * s, "seats": 66 * s, "seatHalf": 12 * s,
		"today": 100 * s, "periodHalf": 10 * s, "forecast": 126 * s, "forecastHalf": 8 * s,
		"score": 139 * s, "wheel": 151 * s, "outer": 187 * s}


func swipe_mode(_p: Vector2) -> String:
	return ""


func hit_at(p: Vector2) -> Dictionary:
	var handle_at: Vector2 = centre + Vector2(0, 170) * scale_plate
	if Geometry.point_in_polygon(p, HexHandle.shape(handle_at, 26 * scale_plate, 26 * scale_plate)):
		return {"do": "rf_cast"}
	# The new cast remains readable when its wheel place equals another marker.
	for h in hits:
		if h.action.get("marker") == "cast" and p.distance_to(h.rect.get_center()) <= maxf(12 * scale_plate, Kit.touch_px() / 2.0):
			return h.action
	for h in hits:
		if h.action.get("kind") == "marker" and p.distance_to(h.rect.get_center()) <= maxf(12 * scale_plate, Kit.touch_px() / 2.0):  # (ly1) 48 dp
			return h.action
	# The cast cluster is central; its old square also swallowed the four
	# diagonal seat centres at radius 66, even with no cast to read.
	if p.distance_to(centre) <= 48 * scale_plate:
		var best: Dictionary = {}
		var best_distance: float = INF
		for h in hits:
			if h.action.get("kind") == "cell":
				var d: float = p.distance_to(h.rect.get_center())
				if d < best_distance:
					best = h.action
					best_distance = d
		if not best.is_empty():
			return best
	# rf9: the 64 wheel ticks and 8 trigram wedges answer on touch, found by geometry (no table built at first frame).
	var r: float = p.distance_to(centre) / scale_plate
	if r >= 143.0 and r <= 156.0:
		var tick: int = posmod(roundi(_deg_of(p - centre) / 5.625), 64)
		for f in range(_wheel_angles.size()):
			if absf(float(_wheel_angles[f]) - tick * 5.625) < 0.01:
				return {"do": "rf_read", "kind": "wheel", "i": f, "tick": tick}
	if r >= 104.0 and r <= 122.0:
		var w: int = posmod(roundi(_deg_of(p - centre) / 45.0), 8)
		if p.distance_to(point(113, w * 45.0)) <= 9 * scale_plate:
			return {"do": "rf_read", "kind": "trigram", "i": WEDGE_TRIGRAM[w]}
	return super.hit_at(p)


## Degrees clockwise from north, in [0, 360), matching Geometry.polar.
func _deg_of(rel: Vector2) -> float:
	return fposmod(rad_to_deg(atan2(rel.x, -rel.y)), 360.0)


func point(radius: float, angle: float) -> Vector2:
	return centre + Geometry.polar(radius * scale_plate, angle)


func tag(mark: String, index: int = -1) -> void:
	items[-1]["mark"] = mark
	items[-1]["index"] = index


func target(at: Vector2, radius: float, action: Dictionary) -> void:
	hit(Rect2(at - Vector2.ONE * radius * scale_plate, Vector2.ONE * 2 * radius * scale_plate), action)


## (cl2) An arc of the wheel at plate radius `r` from `a0` to `a1` degrees, the short way round.
func _wheel_arc(r: float, a0: float, a1: float, color: Color, mark: String) -> void:
	var d: float = fposmod(a1 - a0 + 180.0, 360.0) - 180.0
	if is_zero_approx(d):
		return
	plate_arc(r, minf(a0, a0 + d), maxf(a0, a0 + d), color, Style.LINE_W, mark)


func plate_arc(radius: float, start: float, end: float, color: Color, width: float, mark: String, dash: float = 0.0) -> void:
	if is_equal_approx(start, end):
		return
	var pts: PackedVector2Array = Geometry.arc_points(radius * scale_plate, start, end)
	for i in range(pts.size()):
		pts[i] += centre
	polyline(pts, color, px(width), dash * scale_plate, 3 * scale_plate if dash > 0 else 0.0)
	tag(mark)


func build(v: Dictionary) -> void:
	scale_plate = minf(size.x, size.y) / 388.0
	_wheel_angles = v.get("angles", [])
	centre = size / 2.0
	for radius in [66, 100, 126, 151]:
		circle(centre, radius * scale_plate, Color(BASE, 0.18), false, px(0.8))
		tag("ring", radius)
	# (cl2, A22: "long straight chords that cross the disc") the 32 diameters are gone.
	if v.get("heading") != null:
		# The tick is already clockwise from north; the SVG's extra -90 was wrong.
		line(centre, point(150.9, float(v.heading)), Color(LIT, 0.7), px(Style.HAIR))
		tag("needle")
	for edge: Vector2i in Geometry.one_line_pairs():
		var a: Vector2 = Geometry.seat_point(edge.x, 66 * scale_plate)
		var b: Vector2 = Geometry.seat_point(edge.y, 66 * scale_plate)
		var pts: PackedVector2Array = []
		for j in range(25):
			var t: float = j / 24.0
			pts.append(centre + (1 - t) * (1 - t) * a + t * t * b)
		polyline(pts, Color(BASE, 0.07), px(Style.LINE_W))
		tag("seat_link")
	var markers: Dictionary = v.get("markers", {})
	var angles: Array = v.get("angles", [])
	for key: String in markers:
		line(centre, point(148.9, angles[int(markers[key])]), Color(BASE, 0.16), px(Style.LINE_W))
		tag("spoke")
	var xb: Variant = null if v.get("X") == null else v.X.bits
	var hb: Variant = null if v.get("H") == null else v.H.bits
	# (sh1) no grid: the 8 x 8 matrix is gone; the centre holds the THREE CASTS,
	# each a hexagram (the only face with hexagram lines): of me by shake (top),
	# of the pair by meeting (lower right: my figure, its rows gold where theirs
	# differs, the changing mask of the 4096 pair), of the day by time (lower left).
	var casts: Array = v.get("casts", [])
	for ci in range(casts.size()):
		var cv: Dictionary = casts[ci]
		var at: Vector2 = centre + Geometry.polar(34 * scale_plate, ci * 120.0)
		var a_bits: Variant = cv.get("a")
		if a_bits == null:
			circle(at, 9 * scale_plate, Color(BASE, 0.25), false, px(0.8), 3 * scale_plate, 3 * scale_plate)
			tag("cast_absent", ci)
			continue
		var b_bits: Variant = cv.get("b")
		for j in range(6):
			var y: float = at.y + (7.5 - 3.0 * j) * scale_plate
			var yang: bool = ((int(a_bits) >> j) & 1) == 1
			var col: Color = Color(LIT, 0.9)
			if b_bits != null and (((int(a_bits) ^ int(b_bits)) >> j) & 1) == 1:
				col = Kit.GOLD
			if yang:
				line(Vector2(at.x - 8 * scale_plate, y), Vector2(at.x + 8 * scale_plate, y), col, px(Style.LINE_W))
				tag("cast_line", ci)
			else:
				line(Vector2(at.x - 8 * scale_plate, y), Vector2(at.x - 2 * scale_plate, y), col, px(Style.LINE_W))
				tag("cast_line", ci)
				line(Vector2(at.x + 2 * scale_plate, y), Vector2(at.x + 8 * scale_plate, y), col, px(Style.LINE_W))
				tag("cast_line", ci)
		target(at, 12, {"do": "rf_read", "kind": "cell", "i": int(a_bits)})
	# (sh1) the trigram ring in the Gray order of wedge_trigram.gd (wedge 0 = Kun,
	# one wedge step = one changing line), three lines per wedge between the
	# hour ring and the forecast ring (r 113), at the wedge's angle
	for w in range(8):
		var tg: int = WEDGE_TRIGRAM[w]
		var tp: Vector2 = point(113, w * 45.0)
		for j in range(3):
			var y: float = tp.y + (2.0 - 2.0 * j) * scale_plate
			if (tg >> j) & 1:
				line(Vector2(tp.x - 4 * scale_plate, y), Vector2(tp.x + 4 * scale_plate, y), Color(BASE, 0.7), px(Style.LINE_W))
				tag("trigram", w)
			else:
				line(Vector2(tp.x - 4 * scale_plate, y), Vector2(tp.x - 1.2 * scale_plate, y), Color(BASE, 0.7), px(Style.LINE_W))
				tag("trigram", w)
				line(Vector2(tp.x + 1.2 * scale_plate, y), Vector2(tp.x + 4 * scale_plate, y), Color(BASE, 0.7), px(Style.LINE_W))
				tag("trigram", w)
	if v.get("previous") != null and xb != null and float(v.get("move_opacity", 0)) > 0:
		var move_color: Color = Color(LIT, float(v.move_opacity))
		# (cl2) the move rides the wheel (an arc the short way round), no chord across the plate.
		_wheel_arc(143, float(angles[int(v.previous)]), float(angles[int(xb)]), move_color, "move")
		circle(point(143, angles[int(v.previous)]), 2 * scale_plate, move_color, true)
		tag("move_dot")
	if hb != null:
		circle(point(143, angles[int(hb)]), 2 * scale_plate, LIT, false, px(0.8))
		tag("hour_cell")
	var chg: Dictionary = v.get("change", {})
	if chg.get("path") is Array and (chg["path"] as Array).size() >= 2:
		var pth: Array = chg["path"]
		for j in range(pth.size() - 1):
			_wheel_arc(146, float(angles[int(pth[j])]), float(angles[int(pth[j + 1])]), Kit.GOLD, "path")
	var handle_at: Vector2 = centre + Vector2(0, 170) * scale_plate
	var handle_shape: PackedVector2Array = HexHandle.shape(handle_at, 26 * scale_plate, 26 * scale_plate)
	poly(handle_shape, Style.NONE, Color(LIT if v.get("cast_step", 0) > 0 else BASE, 0.8), px(0.8))
	tag("cast_handle")
	target(handle_at, 13, {"do": "rf_cast"})
	var seats: Dictionary = v.get("seats", {})
	for i in range(8):
		var seat: int = Geometry.SEAT_ORDER[i]
		var p: Vector2 = centre + Geometry.place_cell(66 * scale_plate, i, 8)
		for who: String in ["human", "hexy"]:
			var vote: Dictionary = seats.get(who, {})
			var on: bool = vote.get("present", false) == true and vote.get("seat") == seat
			var opacity: float = 0.45 + 0.55 * clampf(float(vote.get("margin", 0)), 0, 1) if on else 0.35
			circle(p, (8 if who == "human" else 4) * scale_plate, Color(LIT if on else BASE, opacity),
				on and who == "hexy", px(0.8))
			tag("seat" if who == "human" else "vote", seat)
		if i == 0 and v.get("teach") == "seat":
			circle(p, 8 * scale_plate, Color(Kit.HEX_GLOW, 0.55), false, px(3))
			tag("teach_glow", seat)
			circle(p, 8 * scale_plate, Kit.HEX_LIT, false, px(0.8))
			tag("teach_rim", seat)
		target(p, 12, {"do": "rf_read", "kind": "seat", "i": seat})
	for i in range(12):
		var row: Dictionary = v.periods[i]
		var p: Vector2 = centre + Geometry.place_cell(100 * scale_plate, i, 12, 180)
		var alpha: float = 1.0 if row.present else (0.68 if row.phase == "lived" else 0.12)
		circle(p, 10 * scale_plate, Color(BASE, alpha), false, px(0.8))
		tag("period", i)
		items[-1]["present"] = row.present
		if row.present:
			circle(p, 10 * scale_plate, Color(LIT, 0.15), false, px(3))
			tag("present")
		for j in range(6):
			var value: Variant = row.lines[j]
			if value == null:
				continue
			var left: Vector2 = p + Vector2(-7, 6 - 2.4 * j) * scale_plate
			line(left, left + Vector2(14 if value else 5, 0) * scale_plate, Color(BASE, alpha), px(Style.LINE_W))
			tag("period_line", i)
			if not value:
				line(left + Vector2(9, 0) * scale_plate, left + Vector2(14, 0) * scale_plate, Color(BASE, alpha), px(Style.LINE_W))
				tag("period_yin", i)
		target(p, 10, {"do": "rf_read", "kind": "period", "i": i})
		var forecast: Dictionary = v.forecast[i]
		var fp: Vector2 = centre + Geometry.place_cell(126 * scale_plate, i, 12, 180)
		var light: float = 0.1 if forecast.get("open") == null else 0.15 + 0.65 * float(forecast.open) / 6.0
		circle(fp, 8 * scale_plate, Color(BASE, light), false, px(0.8))
		tag("forecast", i)
		if forecast.get("open") != null and forecast.get("lean") != null:
			var rotation: float = deg_to_rad(i * 30 + 180)
			line(fp + Vector2(-3, 0).rotated(rotation) * scale_plate,
				fp + Vector2(3, -5 * float(forecast.lean)).rotated(rotation) * scale_plate, Color(BASE, light), px(Style.LINE_W))
			tag("forecast_tick", i)
		target(fp, 8, {"do": "rf_read", "kind": "forecast", "i": i})
	if v.get("score") != null and float(v.score) > 0:
		plate_arc(139, 0, 360 * float(v.score), Style.LINE, 0.8, "score")
	for i in range(64):
		line(point(148, i * 5.625), point(150.9, i * 5.625), Color(BASE, 0.4), px(Style.LINE_W))
		tag("tick", i)
	# (hx1) Each linked Hexy's latest received figure: a small hollow mark on
	# the wheel at its figure's angle, no new ring, no words.
	for f: Variant in v.get("peer_figures", []):
		circle(point(146.5, angles[int(f)]), 1.2 * scale_plate, Color(LIT, 0.75), false, px(0.8))
		tag("peer", int(f))
	if v.get("dial") != null:
		var d: Dictionary = v.reflect_dials[int(v.dial)]
		if not d.absent:
			var a: float = angles[d.a]
			var b: float = angles[d.b]
			if fposmod(b - a, 360) > 180:
				var swap: float = a
				a = b
				b = swap
			plate_arc(145, a, a + fposmod(b - a, 360), Style.BRIGHT, 2, "distance")
	for key: String in markers:
		var p: Vector2 = point(148.9, angles[int(markers[key])])
		circle(p, 2 * scale_plate, LIT, true)
		tag("marker")
		items[-1]["marker"] = key
		target(p, 2, {"do": "rf_read", "kind": "marker", "marker": key})
	# Linked pair dials sit on the plate edge, outside the wheel's handles.
	var pairs: Array = v.get("pair_dials", [])
	var pair_mark: String = ""
	for i in range(pairs.size()):
		var d: Dictionary = pairs[i]
		var at: Vector2 = point(174, -70 + i * 35)
		circle(at, 11 * scale_plate, Kit.GOLD, false, px(0.8))
		tag("pair_dial", i)
		label(at, str(d.count), Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		tag("pair_count", d.count)
		for j in range(6):
			var a: Vector2 = at + Geometry.polar(8 * scale_plate, j * 60)
			circle(a, scale_plate, Kit.GOLD if d.lines.has(j) else Color(BASE, 0.25), true)
			tag("pair_line", j)
		target(at, 12, {"do": "rf_pair", "id": d.id})
		pair_mark += "%s:%d:%d;" % [d.id, d.a, d.b]
	if pair_mark != _drawn_pairs and pair_mark != "":
		for d: Dictionary in pairs:
			print("hexy drawn: reflect pair %s differ=%d" % [d.id.substr(0, 8), d.count])
	_drawn_pairs = pair_mark
	# The inner arc is the six-hour forecast; a hollow mark means no reading.
	var today: Dictionary = v.get("forecast_today", {})
	var later: Vector2 = point(82, 180)
	circle(later, 7 * scale_plate, Color(BASE, 0.5), today.get("figure") != null, px(0.8))
	tag("forecast_today")
	if today.get("figure") != null:
		plate_arc(82, 150, 210, Kit.GOLD, 1.2, "today_arc")
	if today.get("score") != null:
		plate_arc(86, 150, 150 + 60 * float(today.score), LIT, 1.2, "today_score")
	target(later, 7, {"do": "rf_today"})
	var cast: Dictionary = v.get("cast", {})
	var step: int = int(v.get("cast_step", 0))
	if cast.get("figure") != null:
		if _drawn_cast != cast:
			print("hexy drawn: reflect figure %d" % int(cast.figure))
		_drawn_cast = cast.duplicate(true)
		for i in range(mini(6, step)):
			plate_arc(36 + 2 * i, 20 + 17 * i, 65 + 17 * i, Style.BRIGHT, 1.6, "cast_arc",
				0 if (int(cast.figure) >> i) & 1 else 4)
		if step >= 8 and cast.get("from") != null:
			line(point(150.9, angles[int(cast.from)]), point(150.9, angles[int(cast.figure)]), LIT, px(Style.LINE_W))
			tag("cast_move")
