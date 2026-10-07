extends "res://ui/face.gd"
## 01 Hexy (face-f): no word and no button on the face (the console's core()
## is an empty span: extras.ts:300, interface.test.ts:937-962). The creature
## is the 3D stage the scene host (ui/cube_view.gd) shows in the disc, framed
## inside the creature circle; a touch on a strut says its line in the chat,
## a tip stops the touch, anywhere else in the disc says the ask. The words
## the model's view still carries (the missing pack line, what is fed, the
## receipts) are for the chat, never drawn here. 01 keeps a glance of the
## radar (D78, D82) on the ring of twelve (the cube hands its radius in hour_px;
## the face draws past its own square, nothing else of it does; without it, the rim of the disc): the linked Hexys as blips at their
## bearing (05's own tick keys, view.glance), larger the nearer by hops, blurred
## by how unsure the place is, dim when not heard lately; no needle (the lean
## shows the heading), no word, no count; a touch on a blip opens 05.
const Frame = preload("res://ui/frame_geometry.gd")
## Blip radius in CSS px by hop count 1..3; the blur halo reaches HALO times it.
const BLIP_PX: Array[float] = [6.0, 4.5, 3.5]
const HALO: float = 1.8
const RIM_PX: float = 12.0
## The hour ring's radius in px (cube_view sets it); 0 = not handed: the disc's rim.
var hour_px: float = 0.0


func _init() -> void:
	super()
	clip_contents = false


func build(v: Dictionary) -> void:
	var glance: Variant = v.get("glance")
	if not (glance is Array):
		return
	var rim: float = hour_px if hour_px > 0.0 else side() / 2.0 - RIM_PX * u
	for g: Dictionary in glance:
		var a: float = deg_to_rad(float(g["angle"]))
		var c: Vector2 = size / 2.0 + Vector2(sin(a), -cos(a)) * rim
		var r: float = BLIP_PX[clampi(int(g["hops"]), 1, 3) - 1] * u
		var alpha: float = float(g["light"])
		items.append({"type": "blip", "rect": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), "c": c, "r": r, "blur": float(g["blur"]), "alpha": alpha})
		hit(Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "jump", "n": 5})


func _draw() -> void:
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
