extends RefCounted
## THE FRAME'S GEOMETRY (wire-k): the one place the rings, the seats, the
## honeycomb and the hexagon are placed. A port of the console's
## design/ring.ts, seats.ts, honeycomb.ts (the numbers of ring.test.ts,
## seats.test.ts and the honeycomb tests), static and pure: no node, no
## clock, no tick. Every face calls this; nobody makes a second placer.
##
## Angles are degrees clockwise from the top (screen y down); a point is
## relative to the rings' centre. polar(rho, a) = (rho sin a, -rho cos a).
##
##   ring of 6   the six needs, radius `needs`: six arcs, line i centred on need_angle(i)
##   ring of 8   the eight seats, radius `r`: Earlier Heaven clockwise from the top,
##               twelve links (six along the ring, six bowed across, `depth` deepest)
##   ring of 12  the twelve periods of the day, radius `hours`: midnight at the bottom
##   creature    a disc of radius `creature`; the face's content: a disc of radius `inner`
##
## Sizes at the console's two phones (screen 412 x 840 / 360 x 740, scene = the
## screen less its 1 px border and the two bands, 88 and 176):
##   scene 410 x 574 / 358 x 474:  hours 196 / 170, r 168 / 142, depth 144 / 118,
##   needs 124 / 98, creature 108 / 82, inner 116 / 90 (size 232 / 180).

## Radius of a seat's drawn circle (its touch target is NODE_PX).
const NODE_DRAWN: float = 13.0
const NODE_PX: float = 40.0
## How far inside the ring a chord bows at its deepest point.
const CHORD_DEPTH: float = 24.0
## Clearance kept between the face's content and any line or node of the ring.
const CLEAR: float = 5.0
## The phone's border and its two bands (interface.css: --band 176, padding-top 88).
const BORDER: float = 1.0
## (hm1 fix) Kept each side of the disc: with ring_layout's 9 px, the hours
## ring stands 16 dp in from the screen's edge.
const SIDE_MARGIN: float = 7.0
const DIALS_BAND: float = 72.0  # (hm1) two 56 dp dials: 6 + 4 + 56 + 6
const CHAT_BAND: float = 176.0
## The longest step of a drawn arc (a polyline stands in for an svg arc).
const ARC_STEP_PX: float = 3.0
## Where a link stops short of a seat's centre (the circle's radius + 3).
const LINK_TRIM: float = NODE_DRAWN + 3.0

## Earlier Heaven clockwise from the top, in the app's bottom-line-first
## indices: Heaven 7, Wind 6, Water 2, Mountain 4, Earth 0, Thunder 1, Fire 5, Lake 3.
const SEAT_ORDER: Array[int] = [7, 6, 2, 4, 0, 1, 5, 3]
## The trigram's name by seat index (an identifier: nothing draws it).
const SEAT_NAMES: Array[String] = ["Earth", "Thunder", "Water", "Lake", "Mountain", "Fire", "Wind", "Heaven"]
## Chord / arc touch width (svg .edge-hit stroke-width 10 / 14).
const LINK_HIT_ARC: float = 14.0
const LINK_HIT_CHORD: float = 10.0

## THE ONE HONEYCOMB SCALE. The console's cells are 40 x 46 on a grid whose
## neighbours lie 34.64 apart (scale 1): 02 drew them at 1, 03 and 08 at 1.85
## (pitch 64.09). At 1 neighbours overlap by 11.4 px (a 46 high cell on a
## 34.64 pitch), so every face takes the larger pitch that does not overlap.
const HONEYCOMB_SCALE: float = 1.85
## The cells' neighbour distance at scale 1: hypot(30, 10 sqrt 3) = 20 sqrt 3.
const HONEYCOMB_UNIT_PITCH: float = 34.64101615137755
## A cell's reach beyond its centre, as the console's capacity rule counts it.
const HONEYCOMB_REACH: float = 24.0

## The layouts already computed (the chord sweep behind `inner` runs once per scene size).
static var _layout_cache: Dictionary = {}


# --- the polar placer ----------------------------------------------------------------

## The point at radius `rho` and angle `deg` (clockwise from the top), centre at 0.
## A cardinal angle comes out exact.
static func polar(rho: float, deg: float) -> Vector2:
	var t: float = deg_to_rad(deg)
	return Vector2(_snap(rho * sin(t)), _snap(-rho * cos(t)))


static func _snap(v: float) -> float:
	return 0.0 if absf(v) < 1e-9 else v


## The shared placer: sector `sector` of `count` on ring `ring`, sector 0 at the
## top, clockwise. A zero that starts at the right (the add-on angles) is passed
## as angle + 90 in `start`. Invalid input is refused: push_error, Vector2.INF.
static func place_cell(ring: float, sector: float, count: int, start: float = 0.0) -> Vector2:
	if not is_finite(ring) or not is_finite(sector) or not is_finite(start) or count < 1:
		push_error("FrameGeometry.place_cell: invalid polar cell")
		return Vector2.INF
	return polar(ring, start + sector * 360.0 / float(count))


## Angle of ring place i: 45 degrees apart, place 0 at the top.
static func ring_angle(i: int) -> float:
	return 45.0 * float(i)


## Centre angle of line i's need arc (i = 0..5): line 1 at 300, then 240, 180, 120, 60, 0.
## (The add-on angles 210, 150, 90, 30, 330, 270 plus the 90 that moves a zero at the right to the top.)
static func need_angle(i: int) -> float:
	return fposmod(300.0 - 60.0 * float(i), 360.0)


# --- the ring layout -----------------------------------------------------------------

## A chord as one circular arc through two ring points `span` degrees apart: it
## meets the ring at both seats and is deepest (radius `depth`) halfway. Returns
## {c, R}: the circle's centre offset along the bisector (negative: past the
## ring's centre) and its radius.
static func lens_of(r: float, depth: float, span: float) -> Dictionary:
	var th: float = deg_to_rad(span / 2.0)
	var c: float = (r * r - depth * depth) / (2.0 * (r * cos(th) - depth))
	return {"c": c, "R": depth - c}


## The radius of a chord `psi` degrees from its bisector.
static func lens_radius(lens: Dictionary, psi: float) -> float:
	var c: float = float(lens["c"])
	var big: float = float(lens["R"])
	var t: float = deg_to_rad(psi)
	return c * cos(t) + sqrt(big * big - c * c * pow(sin(t), 2.0))


## The fixed concentric frame of a measured scene `w` x `h`:
## {r, depth, inner, size, node_px, needs, hours, creature}. The hours stroke
## clears the edge; the seats keep 40 px targets; the chords keep their 24 px
## bow; the needs lie inside the chords; the face is a disc inside the needs.
## An unusable scene (not finite, or under 1 px) gives {}.
static func ring_layout(w: float, h: float, node_px: float = NODE_PX) -> Dictionary:
	if not is_finite(w) or not is_finite(h) or w < 1.0 or h < 1.0 or not is_finite(node_px) or node_px <= 0.0:
		return {}
	var key: String = "%s|%s|%s" % [w, h, node_px]
	if _layout_cache.has(key):
		return (_layout_cache[key] as Dictionary).duplicate()
	var hours: float = minf(w, h) / 2.0 - 9.0
	var r: float = seat_radius(hours, node_px)
	var depth: float = r - CHORD_DEPTH
	var lens: Dictionary = lens_of(r, depth, 135.0)
	var rho: float = r - node_px / 2.0
	var deg: float = 0.0
	while deg < 360.0:
		for k in range(8):
			var psi: float = fposmod(deg - (67.5 + 45.0 * k) + 540.0, 360.0) - 180.0
			if absf(psi) <= 67.5:
				rho = minf(rho, lens_radius(lens, psi))
		deg += 0.5
	var needs: float = r - 44.0
	var inner: float = floorf(minf(rho - CLEAR, needs - 8.0))
	var out: Dictionary = {"r": r, "depth": depth, "inner": inner, "size": 2.0 * inner, "node_px": node_px,
		"needs": needs, "hours": hours, "creature": needs - 16.0}
	_layout_cache[key] = out
	return out.duplicate()


## The ring of 8's radius for the ring of 12 at `hours`: the seats' 40 px
## targets and an 8 px gap inside the hours (vs1: 01's face finds the seats
## from the hour radius the cube hands it).
static func seat_radius(hours: float, node_px: float = NODE_PX) -> float:
	return hours - node_px / 2.0 - 8.0


## (vs1) The BODY dial's rim on 01's disc (the retired body_dial_2d.gd:62-83):
## the 64 ticks of a disc of radius `radius`, each [inner, outer] radii in px
## and major (every 8th, gold, long); lengths 18 / 8 and widths 2.5 / 1.2 of
## the retired dial's radius RETIRED_BODY_R px (its rim 653 px across on a22-prev.png), scaled to `radius`.
const RETIRED_BODY_R: float = 326.0
static func rim_ticks(radius: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var s: float = radius / RETIRED_BODY_R
	for i in range(64):
		var major: bool = i % 8 == 0
		out.append({"deg": 360.0 * i / 64.0, "r0": radius - (18.0 if major else 8.0) * s, "r1": radius,
			"major": major, "width": maxf(0.75, (2.5 if major else 1.2) * s)})
	return out


## The layout of a whole screen `w` x `h`: the scene is the screen less its 1 px
## border and the two bands. Adds `scene` (the scene's rect in screen px) and
## `centre` (the rings' centre in screen px) to ring_layout's keys.
static func screen_layout(w: float, h: float) -> Dictionary:
	var scene: Rect2 = Rect2(BORDER, BORDER + DIALS_BAND, w - 2.0 * BORDER, h - 2.0 * BORDER - DIALS_BAND - CHAT_BAND)
	var out: Dictionary = ring_layout(scene.size.x, scene.size.y)
	if out.is_empty():
		return out
	out["scene"] = scene
	out["centre"] = scene.get_center()
	return out


## The face's content square, centred on `centre`.
static func content_rect(layout: Dictionary, centre: Vector2) -> Rect2:
	var half: float = float(layout.get("inner", 0.0))
	return Rect2(centre - Vector2(half, half), Vector2(half, half) * 2.0)


# --- arcs ----------------------------------------------------------------------------

## An unbroken arc of ring cell `sector` of `count` (a polyline, each step no
## longer than ARC_STEP_PX): `gap` is angular padding, `fraction` how much of the
## cell it fills from its start (clockwise). A cell with nothing to fill gives [].
static func cell_arc(radius: float, sector: float, count: int, start: float = 0.0, fraction: float = 1.0, gap: float = 0.0) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	if count < 1 or not is_finite(radius) or not is_finite(sector) or not is_finite(start) or not is_finite(fraction) or not is_finite(gap):
		return pts
	var span: float = 360.0 / float(count) - gap
	var a0: float = start + sector * 360.0 / float(count) - span / 2.0
	var sweep: float = span * clampf(fraction, 0.0, 1.0)
	if sweep <= 0.0 or radius <= 0.0:
		return pts
	return arc_points(radius, a0, a0 + sweep)


## The points of a circle arc from angle `a0` to `a1` (degrees), steps of at most ARC_STEP_PX.
static func arc_points(radius: float, a0: float, a1: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var steps: int = maxi(2, ceili(radius * deg_to_rad(absf(a1 - a0)) / ARC_STEP_PX))
	for i in range(steps + 1):
		pts.append(polar(radius, lerpf(a0, a1, float(i) / float(steps))))
	return pts


# --- the twelve periods of the day ---------------------------------------------------

## The period (0..11) of a time of day handed in as seconds since local midnight.
## Zi, period 0, starts at 23:00 (as the app's HourFigure does). No clock is read.
## A value that is not finite gives -1.
static func hour_period(seconds: float) -> int:
	if not is_finite(seconds):
		return -1
	return int(floorf(fposmod(seconds + 3600.0, 86400.0) / 7200.0))


## "lived", "present" or "future" for period i at that time of day.
static func hour_phase(seconds: float, i: int) -> String:
	var now: int = hour_period(seconds)
	if now < 0:
		return ""
	return "lived" if i < now else ("present" if i == now else "future")


## The twelve phases at a time of day, period 0 first.
static func hour_phases(seconds: float) -> Array[String]:
	var out: Array[String] = []
	for i in range(12):
		out.append(hour_phase(seconds, i))
	return out


## Centre of period k on the clockwise dial: midnight (0) below, noon (6) above.
static func hour_center_angle(k: int) -> float:
	return fposmod(180.0 + 30.0 * float(k), 360.0)


## The arc of period k at `radius`: 26 of its 30 degrees.
static func hour_arc(radius: float, k: int) -> PackedVector2Array:
	return cell_arc(radius, k, 12, hour_center_angle(0), 1.0, 4.0)


# --- the eight seats and the twelve links --------------------------------------------

## Place (0..7 clockwise from the top) of a seat index, -1 when it is not a seat.
static func seat_place(seat: int) -> int:
	return SEAT_ORDER.find(seat)


## Angle of a seat: 0, 45, ... 315 clockwise from the top; NAN for a bad seat.
static func seat_angle(seat: int) -> float:
	var place: int = seat_place(seat)
	return NAN if place < 0 else 45.0 * float(place)


## The point of a seat on a ring of `radius`, relative to the centre.
static func seat_point(seat: int, radius: float) -> Vector2:
	var a: float = seat_angle(seat)
	return Vector2.INF if is_nan(a) else polar(radius, a)


## The twelve pairs of seats that differ in one bit (the cube's edges), each as
## Vector2i(low, high) of seat indices, in ascending order of the pair.
static func one_line_pairs() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for a in range(8):
		for b in range(a + 1, 8):
			var x: int = a ^ b
			if x == 1 or x == 2 or x == 4:
				out.append(Vector2i(a, b))
	return out


## Each pair of parts on the ring as {a, b, kind, from, span}: an arc when they
## are ring neighbours, else a chord, taken the short way round (`from` is the
## place the short way starts from, `span` the places it covers).
static func ring_edges(order: Array, pairs: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var n: int = order.size()
	for p in pairs:
		var a: Variant = p[0]
		var b: Variant = p[1]
		var i: int = order.find(a)
		var j: int = order.find(b)
		var fwd: int = posmod(j - i, n)
		var short_way: bool = float(fwd) <= float(n) / 2.0
		var from: int = i if short_way else j
		var span: int = fwd if short_way else n - fwd
		out.append({"a": a, "b": b, "kind": "arc" if span == 1 else "chord", "from": from, "span": span})
	return out


## The twelve links of the ring of 8, in the order of one_line_pairs(): six
## arcs between neighbours (spans of one place) and six chords across (four
## of two places, two of three). {a, b} are seat indices.
static func seat_links() -> Array[Dictionary]:
	var pairs: Array = []
	for pr in one_line_pairs():
		pairs.append([pr.x, pr.y])
	return ring_edges(SEAT_ORDER, pairs)


## A link drawn as a polyline, relative to the centre, trimmed `trim_px` at both
## ends so it stops short of its seats: an arc of the ring, or a chord (one
## circular arc, bowed along the ring inside it).
static func edge_points(edge: Dictionary, layout: Dictionary, trim_px: float = LINK_TRIM) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var r: float = float(layout.get("r", 0.0))
	if r <= 0.0:
		return pts
	var from: int = int(edge["from"])
	var span: int = int(edge["span"])
	var a0: float = ring_angle(from)
	var a1: float = ring_angle(from + span)
	if String(edge["kind"]) == "arc":
		var trim: float = rad_to_deg(trim_px / r)
		if a1 - a0 - 2.0 * trim <= 0.0:
			return pts
		return arc_points(r, a0 + trim, a1 - trim)
	var lens: Dictionary = lens_of(r, float(layout["depth"]), absf(a1 - a0))
	var big: float = float(lens["R"])
	var centre: Vector2 = polar(float(lens["c"]), (a0 + a1) / 2.0)
	var va: Vector2 = polar(r, a0) - centre
	var vb: Vector2 = polar(r, a1) - centre
	var ta: float = atan2(va.y, va.x)
	var tb: float = atan2(vb.y, vb.x)
	while tb - ta > PI:
		tb -= TAU
	while ta - tb > PI:
		tb += TAU
	var s: float = signf(tb - ta)
	var d: float = trim_px / big
	var t0: float = ta + s * d
	var t1: float = tb - s * d
	if (t1 - t0) * s <= 0.0:
		return pts
	var steps: int = maxi(2, ceili(big * absf(t1 - t0) / ARC_STEP_PX))
	for i in range(steps + 1):
		var t: float = lerpf(t0, t1, float(i) / float(steps))
		pts.append(centre + Vector2(cos(t), sin(t)) * big)
	return pts


# --- the election marks on the seats --------------------------------------------------

## The opacity of each side's mark on its seat: 0.45 + 0.55 x margin (margin
## clamped to 0..1, not finite = 0) when the vote is present; otherwise null.
## A vote is {seat, margin, present} or null. Presence is a gate, not a score.
## Returns {human, hexy}.
static func seat_marks(human: Variant, hexy: Variant) -> Dictionary:
	return {"human": _vote_opacity(human), "hexy": _vote_opacity(hexy)}


static func _vote_opacity(vote: Variant) -> Variant:
	if not (vote is Dictionary):
		return null
	var v: Dictionary = vote
	if not _is_whole(v.get("seat")) or int(v["seat"]) < 0 or int(v["seat"]) > 7:
		return null
	if not (v.get("present") is bool) or not bool(v["present"]):
		return null
	var m: Variant = v.get("margin")
	if not _is_number(m) or not is_finite(float(m)):
		return null
	var margin: float = clampf(float(m), 0.0, 1.0)
	return 0.45 + 0.55 * margin


static func _is_number(x: Variant) -> bool:
	return x is int or x is float


static func _is_whole(x: Variant) -> bool:
	return x is int or (x is float and is_finite(float(x)) and float(x) == floorf(float(x)))


# --- the honeycomb --------------------------------------------------------------------

## Cell k of the flat-top grid, cell 0 at the centre, shell n holding 6n cells:
## {shell, position, x, y} at scale 1 (neighbours 34.64 apart). A bad k gives {}.
static func honeycomb_cell(k: int) -> Dictionary:
	if k < 0:
		push_error("FrameGeometry.honeycomb_cell: invalid honeycomb cell")
		return {}
	if k == 0:
		return {"shell": 0, "position": 0, "x": 0.0, "y": 0.0}
	var shell: int = 1
	while k > 3 * shell * (shell + 1):
		shell += 1
	var position: int = k - (1 + 3 * (shell - 1) * shell)
	var q: int = shell
	var r: int = 0
	var left: int = position
	for d: Vector2i in [Vector2i(-1, 1), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(0, 1)]:
		var steps: int = mini(shell, left)
		q += d.x * steps
		r += d.y * steps
		left -= steps
		if left == 0:
			break
	return {"shell": shell, "position": position, "x": 30.0 * float(q), "y": 20.0 * sqrt(3.0) * (float(r) + float(q) / 2.0)}


## The shell (ring of 6n cells) cell k lies on.
static func honeycomb_shell(k: int) -> int:
	return int(honeycomb_cell(k).get("shell", -1))


## Where cell k sits relative to the honeycomb's centre, at `scale` (the shared one by default).
static func honeycomb_point(k: int, scale: float = HONEYCOMB_SCALE) -> Vector2:
	var c: Dictionary = honeycomb_cell(k)
	if c.is_empty():
		return Vector2.INF
	return Vector2(float(c["x"]), float(c["y"])) * scale


## The distance between neighbouring cells at `scale`.
static func honeycomb_pitch(scale: float = HONEYCOMB_SCALE) -> float:
	return HONEYCOMB_UNIT_PITCH * scale


## How many cells (not counting the centre) fit whole inside a disc of
## `face_diameter`, less the one the empty last cell takes: 3 s (s + 1) - 1,
## s the largest shell whose reach still fits. At scale 1 this is the console's
## 17 for 232 and 5 for 180.
static func honeycomb_capacity(face_diameter: float, scale: float = HONEYCOMB_SCALE) -> int:
	var radius: float = face_diameter / 2.0
	var shell: int = 0
	while (float(shell + 1) * honeycomb_pitch(scale)) + HONEYCOMB_REACH <= radius:
		shell += 1
	return 3 * shell * (shell + 1) - 1


# --- hexagons and hit tests ------------------------------------------------------------

## A regular hexagon of circumradius `radius` about `centre`, clockwise from the
## top-left (flat-top) or from the top (pointy-top).
static func hexagon_points(centre: Vector2, radius: float, flat_top: bool = true) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	var first: float = 240.0 if flat_top else 270.0
	for i in range(6):
		pts.append(centre + Vector2.from_angle(deg_to_rad(first + 60.0 * float(i))) * radius)
	return pts


## True when `p` lies inside the (convex or not) polygon `pts` (ray casting; the edge counts as outside).
static func point_in_polygon(p: Vector2, pts: PackedVector2Array) -> bool:
	return pts.size() >= 3 and Geometry2D.is_point_in_polygon(p, pts)


static func point_in_hexagon(p: Vector2, centre: Vector2, radius: float, flat_top: bool = true) -> bool:
	return point_in_polygon(p, hexagon_points(centre, radius, flat_top))


## True when `p` (relative to the rings' centre) lies on cell `sector` of `count`
## of the ring at `radius`, within `half_width` of its line and inside the cell's
## angular span (`gap` as in cell_arc).
static func point_on_ring_cell(p: Vector2, radius: float, sector: float, count: int, start: float = 0.0, gap: float = 0.0, half_width: float = 7.0) -> bool:
	if count < 1 or p == Vector2.ZERO or absf(p.length() - radius) > half_width:
		return false
	var span: float = 360.0 / float(count) - gap
	var centre: float = start + sector * 360.0 / float(count)
	var here: float = rad_to_deg(atan2(p.x, -p.y))
	var off: float = fposmod(here - centre + 180.0, 360.0) - 180.0
	return absf(off) <= span / 2.0


## The seat whose touch target (NODE_PX across) holds `p` (relative to the centre), or -1.
static func seat_at(p: Vector2, layout: Dictionary) -> int:
	var r: float = float(layout.get("r", 0.0))
	# (ly1) the screen adds `touch`: the 48 dp minimum in the layout's px.
	var reach: float = maxf(float(layout.get("node_px", NODE_PX)), float(layout.get("touch", 0.0))) / 2.0
	for seat in SEAT_ORDER:
		if p.distance_to(seat_point(seat, r)) <= reach:
			return seat
	return -1


## The link (index into seat_links()) whose touch band holds `p` (relative to the
## centre), or -1; a seat's target wins, so test seat_at first.
static func link_at(p: Vector2, layout: Dictionary) -> int:
	var links: Array[Dictionary] = seat_links()
	var best: int = -1
	var best_d: float = INF
	for i in range(links.size()):
		var pts: PackedVector2Array = edge_points(links[i], layout)
		var half: float = (LINK_HIT_ARC if String(links[i]["kind"]) == "arc" else LINK_HIT_CHORD) / 2.0
		for k in range(pts.size() - 1):
			var d: float = p.distance_to(Geometry2D.get_closest_point_to_segment(p, pts[k], pts[k + 1]))
			if d <= half and d < best_d:
				best_d = d
				best = i
	return best


# --- (cb1, D124) the one ring standard of the six faces --------------------------------

## Every face (02..07) draws the same ring of its parts at the face's edge: one
## thin circle (0.5 dp, the faint weight of vs2's rings), the eight seats as
## 3 dp dots on it, the twelve links as hairlines between them. No label, no
## larger mark. 01 draws none (the BODY rim with its blips is 01's mark).
const FACE_RING_STROKE: float = 0.5
const FACE_RING_DOT: float = 3.0
## (fx1) The clear gap (dp) between the ring's outermost mark and the disc's edge: the Fold's ring
## touched the edge (0.457 of the width, 4.4 dp on the Fold; g547 widened it to 6 dp against the disc's 0.4612).
const FACE_RING_INSET: float = 6.0
const FACE_RING_HAIR: float = 0.5
## The circle and an unlit link's alpha (vs2's FAINT_A); a lit link and a
## present seat draw at full alpha, a dim seat at half, an absent one faint.
const FACE_RING_FAINT: float = 0.18


## The ring's radius for a face disc of radius `inner` (CSS px): its edge, less
## half a dot so the dots stay inside the disc's mask.
static func face_ring_radius(inner: float) -> float:
	return inner - FACE_RING_DOT / 2.0 - FACE_RING_INSET


## The ring's drawing plan, relative to its centre, at `u` px per CSS px:
## {op "circle" | "line" | "disc", ...} back to front. `seats` (by seat index
## 0..7: {state, alpha}) and `links` (seat_links() order: {on, shine}) are the
## model's frame_view values, the same on every face; an absent value draws faint.
static func face_ring(inner: float, seats: Variant, links: Variant, u: float = 1.0) -> Array[Dictionary]:
	var ops: Array[Dictionary] = []
	var r: float = face_ring_radius(inner)
	if r <= 0.0:
		return ops
	ops.append({"op": "circle", "tag": "ring", "c": Vector2.ZERO, "r": r * u, "width": FACE_RING_STROKE * u, "alpha": FACE_RING_FAINT})
	var all: Array[Dictionary] = seat_links()
	for i in range(all.size()):
		var st: Dictionary = {}
		if links is Array and i < (links as Array).size() and (links as Array)[i] is Dictionary:
			st = (links as Array)[i]
		var lit: bool = bool(st.get("on", false)) or bool(st.get("shine", false))
		ops.append({"op": "line", "tag": "lit" if lit else "link", "link": i,
			"a": seat_point(int(all[i]["a"]), r) * u, "b": seat_point(int(all[i]["b"]), r) * u,
			"width": FACE_RING_HAIR * u, "alpha": 1.0 if lit else FACE_RING_FAINT})
	for seat in SEAT_ORDER:
		var s: Dictionary = {}
		if seats is Array and seat < (seats as Array).size() and (seats as Array)[seat] is Dictionary:
			s = (seats as Array)[seat]
		var state: String = String(s.get("state", "absent"))
		var a: float = {"present": 1.0, "dim": 0.5}.get(state, FACE_RING_FAINT)
		var own: Variant = s.get("alpha")
		if own is float or own is int:
			a *= clampf(float(own), 0.0, 1.0)
		ops.append({"op": "disc", "tag": state, "seat": seat, "c": seat_point(seat, r) * u,
			"r": FACE_RING_DOT / 2.0 * u, "alpha": a})
	return ops
