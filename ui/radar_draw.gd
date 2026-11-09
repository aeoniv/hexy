extends RefCounted
const Style = preload("res://ui/style.gd")
## THE RADAR'S ONE DRAWING (D111): what 05 Connect and 01's disc draw alike,
## into a face (ui/face.gd) handed a square. A disc of 200 drawing units
## across (one unit = side / 200); the hop circles 38 / 57 / 76 units out
## (19 + 19 h, connect.gd RADAR_RINGS); a Hexy near is a mark on the circle
## of its hops in a fixed layout slot, its light by how lately it was heard. 05 adds
## its sectors, rim, links, room and shell around these; any face draws the
## glance's blips from blips() (01 on its rim, no needle). Every constant of
## the drawing lives here, once.

const Frame = preload("res://ui/frame_geometry.gd")

## connectshare.css: the stroke of the drawing, the sector fill, the mark, a solid cell.
const STROKE: Color = Style.LINE
const SECTOR: Color = Style.DIM
const MARK: Color = Style.BRIGHT
const SOLID: Color = Style.LINE
## The sectors reach 78 units at level 1; the rim arcs sit at 90 units.
const SECTOR_UNITS: float = 78.0
const RIM_UNITS: float = 90.0
const MARK_UNITS: float = 3.0
const HIT_UNITS: float = 10.0
## The blur halo of an unsure place reaches HALO times the mark.
const HALO: float = 1.8


## The radius (drawing units) of hop circle h: 19 + 19 h = 38, 57, 76.
static func hop_radius(h: int) -> float:
	return 19.0 + 19.0 * float(h)


## One drawing unit in px of face `f`: its disc is 200 units across.
static func unit(f: Control) -> float:
	return f.call("side") / 200.0


## A hairline: the drawing's stroke in units, at least 1 px wide, its opacity scaled by the width it lost.
static func hair(f: Control, color: Color, units: float, opacity: float = 1.0) -> Dictionary:
	var w: float = units * unit(f)
	return {"color": Color(color, color.a * opacity * minf(1.0, w)), "width": maxf(1.0, w)}


## The three hop circles about the face's centre: dashed while the mesh holds no list.
static func hop_rings(f: Control, dashed: bool) -> void:
	var uu: float = unit(f)
	var hc: Dictionary = hair(f, STROKE, 0.6, 0.35)
	for h in range(1, 4):
		f.call("circle", f.size / 2.0, hop_radius(h) * uu, hc["color"], false, hc["width"], 3.0 * uu if dashed else 0.0, 3.0 * uu if dashed else 0.0)


## (ds1) The retired radar's three distance rings carried onto the three hop circles, inside out:
## TOUCH (<1 m) = circle 1 (38), ROOM (<8 m) = circle 2 (57), FAR (<25 m) = circle 3 (76). The map:
## a Hexy one hop away (heard directly) sits on ROOM, two hops on FAR, three hops on FAR too (no
## farther ring); TOUCH only when the link says the Hexy is within touch, and no tick key says that
## today, so nothing sits on TOUCH yet. Returns the circle (1..3) a mark sits on (05's marks,
## ds1 fix round: the one map).
const TOUCH: int = 1
const ROOM: int = 2
const FAR: int = 3


static func ring_of(hops: int, touch: bool = false) -> int:
	if touch:
		return TOUCH
	return ROOM if hops <= 1 else FAR


## The radius (drawing units) a Hexy of `hops` sits at (ring_of's circle).
static func mark_radius(hops: int, touch: bool = false) -> float:
	return hop_radius(ring_of(hops, touch))


## Where a Hexy of `hops` at `angle` (degrees clockwise from the top) sits, in the face's px.
static func mark_at(f: Control, hops: int, angle: float, touch: bool = false) -> Vector2:
	return f.size / 2.0 + Frame.place_cell(mark_radius(hops, touch) * unit(f), 0, 8, angle)


## A Hexy's mark: filled, or hollow when it sent no wedge; `light` its recency.
## The slot is layout and never claims a direction to the other phone.
static func mark(f: Control, p: Vector2, light: float, hollow: bool) -> void:
	var uu: float = unit(f)
	if hollow:
		f.call("circle", p, MARK_UNITS * uu, Color(MARK, light), false, maxf(1.0, 0.6 * uu))
	else:
		f.call("circle", p, MARK_UNITS * uu, Color(MARK, light), true)


## Facing is clockwise from north, independent of a blip's layout slot.
## A short stroke outside the centre creature leaves every radar ring visible.
static func needle(f: Control, deg: float) -> void:
	var direction: Vector2 = Vector2(sin(deg_to_rad(deg)), -cos(deg_to_rad(deg)))
	var centre: Vector2 = f.size / 2.0
	var stroke: Dictionary = hair(f, MARK, Style.STRUT)
	f.call("line", centre + direction * 35.0 * unit(f), centre + direction * 85.0 * unit(f), stroke.color, stroke.width)


## The peer's own facing tick. Empty or invalid readings produce no tick.
static func facing_tick(f: Control, p: Vector2, reading: Variant, light: float) -> void:
	if not (reading is Dictionary):
		return
	var deg: Variant = reading.get("deg")
	var accuracy: Variant = reading.get("accuracy_level")
	if not (deg is float or deg is int) or not is_finite(float(deg)):
		return
	if not (accuracy is int) or int(accuracy) < 1 or int(accuracy) > 3:
		return
	var direction: Vector2 = Vector2(sin(deg_to_rad(float(deg))), -cos(deg_to_rad(float(deg))))
	var stroke: Dictionary = hair(f, MARK, Style.LINE_W, light)
	f.call("line", p + direction * MARK_UNITS * unit(f), p + direction * (MARK_UNITS + 5.0) * unit(f), stroke.color, stroke.width)


## The touch square of a mark (HIT_UNITS each way), at least the touch minimum across.
static func hit_rect(f: Control, p: Vector2, min_px: float = 0.0) -> Rect2:
	var h: float = maxf(HIT_UNITS * unit(f), min_px / 2.0)
	return Rect2(p - Vector2(h, h), Vector2(h, h) * 2.0)


## Blip radius in CSS px by hop count 1..3 (01's glance: the nearer, the larger).
const BLIP_PX: Array[float] = [6.0, 4.5, 3.5]


## (ds1) The blips of a glance (screen_model.radar_glance entries) about `centre` on the circle
## of radius `rim` px, at scale `u`: [{id, name, c, r, blur, light}], so any face can draw them.
static func blips(glance: Array, centre: Vector2, rim: float, u: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for g: Dictionary in glance:
		var a: float = deg_to_rad(float(g["angle"]))
		out.append({"id": String(g.get("id", "")), "name": String(g.get("name", "")),
			"c": centre + Vector2(sin(a), -cos(a)) * rim, "r": BLIP_PX[clampi(int(g["hops"]), 1, 3) - 1] * u,
			"blur": float(g["blur"]), "light": float(g["light"])})
	return out


## (connect refactor, owner 2026-11-09) THE CALCIUM RADAR AS A COMPASS ROSE ON CONNECT. The eight
## wedges are fixed to the world: wedge 0 is north, clockwise, the rose turned by my phone's compass
## (`my_deg`) so each wedge stays on its true direction; a tiny N on the rim, nothing else written.
## The wedge fill is the brain's activity (its eight levels); the rim's bump lights the wedge the
## brain is turning toward (its heading); the needle is Hexy's attention (the brain's heading, which
## a Hexy near pulls as its goal): short and thin with a dot at its tip. `v`: sectors, bump,
## brain_deg. Returns the needle's screen degrees or null.
static func calcium(f: Control, v: Dictionary, my_deg: Variant = null) -> Variant:
	var uu: float = unit(f)
	var c: Vector2 = f.size / 2.0
	var rot: float = -float(my_deg) if (my_deg is float or my_deg is int) else 0.0
	var sec: Variant = v.get("sectors")
	if sec is Array and (sec as Array).size() == 8:
		for i in range(8):
			var lv: Variant = (sec as Array)[i]
			if (lv is float or lv is int) and is_finite(float(lv)) and float(lv) > 0.0:
				var pts: PackedVector2Array = PackedVector2Array([c])
				for p in Frame.arc_points(SECTOR_UNITS * uu * minf(1.0, float(lv)), float(i) * 45.0 - 22.5 + rot, float(i) * 45.0 + 22.5 + rot):
					pts.append(c + p)
				f.call("poly", pts, Color(SECTOR, 0.12))
	var bump: Variant = v.get("bump")
	for k in range(8):
		var a: float = 0.12
		if bump is Array and (bump as Array).size() == 8:
			a = 0.12 + 0.88 * clampf(float(bump[k]), 0.0, 1.0)
		var arc_pts: PackedVector2Array = PackedVector2Array()
		for p in Frame.cell_arc(RIM_UNITS * uu, k, 8, rot, 1.0, 6.0):
			arc_pts.append(c + p)
		if arc_pts.size() >= 2:
			f.call("polyline", arc_pts, Color(STROKE, a), Style.STRUT * uu)
	var na: float = deg_to_rad(rot - 90.0)
	# the N: three strokes just inside the rim at north (a mark, not a word)
	var np: Vector2 = c + Vector2(cos(na), sin(na)) * (RIM_UNITS - 8.0) * uu
	var h: float = 2.5 * uu
	var nc: Color = Color(STROKE, 0.85)
	f.call("line", np + Vector2(-h, h), np + Vector2(-h, -h), nc, maxf(1.0, 0.8 * uu))
	f.call("line", np + Vector2(-h, -h), np + Vector2(h, h), nc, maxf(1.0, 0.8 * uu))
	f.call("line", np + Vector2(h, h), np + Vector2(h, -h), nc, maxf(1.0, 0.8 * uu))
	var brain: Variant = v.get("brain_deg")
	if brain is float or brain is int:
		var deg: float = fposmod(float(brain) + rot, 360.0)
		var d: Vector2 = Vector2(sin(deg_to_rad(deg)), -cos(deg_to_rad(deg)))
		var stroke: Dictionary = hair(f, MARK, Style.LINE_W)
		f.call("line", c + d * 30.0 * uu, c + d * 62.0 * uu, stroke.color, stroke.width)
		f.call("circle", c + d * 62.0 * uu, 2.6 * uu, MARK, true)
		return deg
	return null
