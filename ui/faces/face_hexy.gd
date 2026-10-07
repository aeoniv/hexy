extends "res://ui/face.gd"
## 01 Hexy (face-f): no word and no button on the face (the console's core()
## is an empty span: extras.ts:300, interface.test.ts:937-962). The creature
## is the 3D stage the scene host (ui/cube_view.gd) shows in the disc, framed
## inside the creature circle; a touch on a strut says its line in the chat,
## a tip stops the touch, anywhere else in the disc says the ask. The words
## the model's view still carries (the missing pack line, what is fed, the
## receipts) are for the chat, never drawn here.
## (vs1) The disc is the retired BODY dial's rim (D:/GitHub/hexy, read only,
## scripts/body_dial_2d.gd): its gold rim (l.65) and cyan inner track (l.67),
## the 64-tick wheel on its edge (l.74-83, every 8th long and gold; lengths
## and widths ui/frame_geometry.gd rim_ticks), and the ring of 8's seats in
## the BODY's diamonds (l.107-130: a dark well and a cyan rim inside each
## seat's circle; the seat keeps its meaning and its touch, which the cube
## owns). Drawn past the face's own square (the seats lie on the ring of 8).
## 01 keeps a glance of the radar (D78, D82) on that rim: the linked Hexys as
## blips at their bearing (05's own tick keys, view.glance), larger the
## nearer by hops, blurred by how unsure the place is, dim when not heard
## lately; no needle (the lean shows the heading), no word, no count; a touch
## on a blip opens 05. Hook: when ds1's ui/radar_draw.gd blips lands, build() takes its blips here.
const Frame = preload("res://ui/frame_geometry.gd")
## Blip radius in CSS px by hop count 1..3; the blur halo reaches HALO times it.
const BLIP_PX: Array[float] = [6.0, 4.5, 3.5]
const HALO: float = 1.8
const RIM_PX: float = 12.0
## The retired BODY dial's colours (body_dial_2d.gd:65-67, 80, 126-130).
const RIM_GOLD: Color = Color(1.0, 0.78, 0.22, 0.45)
const TRACK_CYAN: Color = Color(0.18, 0.85, 1.0, 0.35)
const TICK_MAJOR: Color = Color(1.0, 0.85, 0.3, 0.95)
const TICK_MINOR: Color = Color(0.25, 0.75, 0.95, 0.45)
const DIAMOND_WELL: Color = Color(0.08, 0.18, 0.28, 0.8)
const DIAMOND_RIM: Color = Color(0.2, 0.7, 0.9, 0.6)
## The hour ring's radius in px (cube_view sets it): the seats' ring comes
## from it (Frame.seat_radius); 0 = not handed: no diamonds.
var hour_px: float = 0.0
## Draws done (the cost report: on a change only).
var redraws: int = 0
var _shown: Array = []


func _init() -> void:
	super()
	clip_contents = false


## Laid out and drawn again only when the view, the scale, the size or the
## hour ring changed (a tick that changed nothing on 01 draws nothing).
func show_view(v: Dictionary, unit: float) -> void:
	var key: Array = [v, unit, size, hour_px]
	if key == _shown:
		return
	_shown = key
	super(v, unit)


func build(v: Dictionary) -> void:
	var glance: Variant = v.get("glance")
	if not (glance is Array):
		return
	var rim: float = side() / 2.0 - RIM_PX * u
	for g: Dictionary in glance:
		var a: float = deg_to_rad(float(g["angle"]))
		var c: Vector2 = size / 2.0 + Vector2(sin(a), -cos(a)) * rim
		var r: float = BLIP_PX[clampi(int(g["hops"]), 1, 3) - 1] * u
		var alpha: float = float(g["light"])
		items.append({"type": "blip", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), "c": c, "r": r, "blur": float(g["blur"]), "alpha": alpha})
		hit(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "jump", "n": 5})


## The seats' diamonds, face-local (empty without the hour ring).
func diamond_points() -> Array[Vector2]:
	var out: Array[Vector2] = []
	if hour_px <= 0.0:
		return out
	var r: float = Frame.seat_radius(hour_px / u) * u
	for seat in Frame.SEAT_ORDER:
		out.append(size / 2.0 + Frame.seat_point(seat, r))
	return out


func _draw() -> void:
	redraws += 1
	var c0: Vector2 = size / 2.0
	var big_r: float = side() / 2.0
	var s: float = big_r / Frame.RETIRED_BODY_R
	draw_arc(c0, big_r, 0.0, TAU, 96, RIM_GOLD, maxf(0.75, 3.0 * s), true)
	draw_arc(c0, big_r - 22.0 * s, 0.0, TAU, 96, TRACK_CYAN, maxf(0.75, 1.5 * s), true)
	var major: PackedVector2Array = PackedVector2Array()
	var minor: PackedVector2Array = PackedVector2Array()
	var wm: float = 0.75
	var wn: float = 0.75
	for t: Dictionary in Frame.rim_ticks(big_r):
		var dir: Vector2 = Frame.polar(1.0, float(t["deg"]))
		var into: PackedVector2Array = major if bool(t["major"]) else minor
		into.append(c0 + dir * float(t["r0"]))
		into.append(c0 + dir * float(t["r1"]))
		if bool(t["major"]):
			wm = float(t["width"])
		else:
			wn = float(t["width"])
	draw_multiline(minor, TICK_MINOR, wn)
	draw_multiline(major, TICK_MAJOR, wm)
	var dz: float = Frame.NODE_DRAWN * u * 0.5
	for p: Vector2 in diamond_points():
		var pts := PackedVector2Array([p + Vector2(0, -dz), p + Vector2(dz, 0), p + Vector2(0, dz), p + Vector2(-dz, 0)])
		draw_colored_polygon(pts, DIAMOND_WELL)
		pts.append(pts[0])
		draw_polyline(pts, DIAMOND_RIM, maxf(0.75, 1.5 * u * 0.5))
	for it: Dictionary in items:
		var c: Vector2 = it["c"]
		var r: float = it["r"]
		var alpha: float = it["alpha"]
		var blur: float = it["blur"]
		# The falloff: the sharper the place, the fewer and tighter the rings; the core always shows.
		var steps: int = 1 + int(round(blur * 4.0))
		for k in range(steps, 0, -1):
			var f: float = float(k) / float(steps)
			draw_circle(c, r * (1.0 + (HALO - 1.0) * blur * f), Color(Kit.ACCENT, alpha * (1.0 - blur * 0.6) / float(steps) * (1.0 if k == 1 else 0.7)))
		draw_circle(c, r * (1.0 - 0.4 * blur), Color(Kit.ACCENT, alpha * (1.0 - 0.5 * blur)))
