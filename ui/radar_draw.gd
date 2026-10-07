extends RefCounted
## THE RADAR'S ONE DRAWING (D111): what 05 Connect and 01's disc draw alike,
## into a face (ui/face.gd) handed a square. A disc of 200 drawing units
## across (one unit = side / 200); the hop circles 38 / 57 / 76 units out
## (19 + 19 h, connect.gd RADAR_RINGS); a Hexy near is a mark on the circle
## of its hops at its bearing, its light by how lately it was heard. 05 adds
## its sectors, rim, links, room and shell around these; any face draws the
## glance's blips from blips() (01 on its rim, no needle). Every constant of
## the drawing lives here, once.

const Frame = preload("res://ui/frame_geometry.gd")

## connectshare.css: the stroke of the drawing, the sector fill, the mark, a solid cell.
const STROKE: Color = Color("#72cde3")
const SECTOR: Color = Color("#58deac")
const MARK: Color = Color("#b9f8e7")
const SOLID: Color = Color("#6bcbe1")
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
## today, so nothing sits on TOUCH yet. Returns the circle (1..3) a mark would sit on. NOT YET
## APPLIED to 05's marks (they stay on circle = hops): tests/ui/test_face_connect_draw.gd pins
## the console's places (hop 1 on 38) in some fifteen checks, another lane's file.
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
static func mark_at(f: Control, hops: int, angle: float) -> Vector2:
	return f.size / 2.0 + Frame.place_cell(hop_radius(clampi(hops, 1, 3)) * unit(f), 0, 8, angle)


## A Hexy's mark: filled, or hollow when it sent no bearing; `light` its recency.
static func mark(f: Control, p: Vector2, light: float, hollow: bool) -> void:
	var uu: float = unit(f)
	if hollow:
		f.call("circle", p, MARK_UNITS * uu, Color(MARK, light), false, maxf(1.0, 0.6 * uu))
	else:
		f.call("circle", p, MARK_UNITS * uu, Color(MARK, light), true)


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
