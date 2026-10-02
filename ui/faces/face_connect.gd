extends "res://ui/face.gd"
## 05 Connect (extras.ts FACES.radar): the calcium radar in the viewBox --
## disc r 46 (fill rgba(56,189,248,0.05), stroke 0.35 / 0.4), the touch /
## room / far rings (0.30 / 0.56 / 0.82 of 46, dashed 1 1.2), 8 rim wedges
## (opacity 0.12 with no bump; bump 1, its neighbours 0.45), the needle at
## the heading, "me" at the centre, peers as blips at bearing and ring.
## No heading: no bump, no needle. No peer: "no Hexy near" over the room
## ring (.radar-none, 5 units). Taps: a ring -> its value; the centre ->
## "you; frame heading-up"; the bump / needle -> the heading; a blip ->
## the person card.

const R: float = 46.0


func build(v: Dictionary) -> void:
	var n: int = int(v["wedges"])
	var step: float = 360.0 / float(n)
	var heading: Variant = v["heading"]
	var bump: int = -1 if heading == null else (int(round(float(heading) / step)) % n + n) % n
	circle(v(0, 0), vl(R), Color(Kit.ACCENT, 0.05), true)
	circle(v(0, 0), vl(R), Color(Kit.ACCENT, 0.35), false, vl(0.4))
	for ring in v["rings"]:
		var rr: float = R * float(ring["v"])
		circle(v(0, 0), vl(rr), Color(Kit.GREY, 0.22), false, vl(0.3), vl(1.0), vl(1.2))
		hit_ring(v(0, 0), vl(rr), vl(9.0), {"do": "ring", "ring": ring["k"], "v": ring["v"]})
	for i in range(n):
		var c: float = step * i - 90.0
		var op: float = 0.12
		if bump >= 0:
			var d: int = mini((i - bump + n) % n, (bump - i + n) % n)
			op = 1.0 if d == 0 else (0.45 if d == 1 else 0.12)
		var a0: float = deg_to_rad(c - step / 2.0 + 2.0)
		var a1: float = deg_to_rad(c + step / 2.0 - 2.0)
		var outer: PackedVector2Array = PackedVector2Array()
		var inner: PackedVector2Array = PackedVector2Array()
		for k in range(9):
			var a: float = lerpf(a0, a1, k / 8.0)
			outer.append(v(cos(a) * R, sin(a) * R))
			inner.append(v(cos(a) * (R - 5.0), sin(a) * (R - 5.0)))
		# The annular wedge as 8 convex quads (one polygon would not triangulate reliably).
		for k in range(8):
			poly(PackedVector2Array([outer[k], outer[k + 1], inner[k + 1], inner[k]]), Color(Kit.ACCENT, op))
		var pts: PackedVector2Array = outer
		if i == bump:
			hit(Rect2(pts[4] - Vector2(vl(5), vl(5)), Vector2(vl(10), vl(10))), {"do": "heading"})
	if bump >= 0:
		var na: float = deg_to_rad(bump * step - 90.0)
		line(v(0, 0), v(cos(na) * (R - 8.0), sin(na) * (R - 8.0)), Kit.GOLD, vl(0.8))
	circle(v(0, 0), vl(2.0), Kit.ACCENT, true)
	var peers: Array = v["peers"]
	for p in peers:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var ring_v: float = 0.82
		for ring2 in v["rings"]:
			if String(ring2["k"]) == String(pd.get("ring", "far")):
				ring_v = float(ring2["v"])
		var ba: float = deg_to_rad(float(pd.get("bearing", 0.0)) - 90.0)
		var at: Vector2 = Vector2(cos(ba), sin(ba)) * (R - 6.0) * ring_v
		var linked: bool = pd.get("linked", false) == true
		circle(v(at.x, at.y), vl(3.0), Kit.EMERALD if String(pd.get("ring", "")) == "room" else Kit.PURPLE, true)
		if linked:
			circle(v(at.x, at.y), vl(5.5), Kit.EMERALD, false, vl(0.8))
		label(v(at.x, at.y + 10.0), String(pd.get("name", "")), vfs(5.0), Kit.INK, true, Kit.bold())
		hit(Rect2(v(at.x - 8, at.y - 8), Vector2(vl(16), vl(16))), {"do": "peer", "name": String(pd.get("name", ""))})
	if peers.is_empty():
		label(v(0, -R * 0.56 - 4.0), String(v["line"]), vfs(5.0), Kit.MUTED, true, Kit.bold())
	hit(Rect2(v(-8, -8), Vector2(vl(16), vl(16))), {"do": "me"})
