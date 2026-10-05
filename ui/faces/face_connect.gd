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
	if peers.is_empty():
		label(v(0, -R * 0.56 - 4.0), String(v["line"]), vfs(5.0), Kit.MUTED, true, Kit.bold())
	if not bool(v["mesh_on"]):
		# (b6w) The mesh starts by itself: where its button was, its state is a
		# reading (waiting / absent), and why; when the reason is a permission
		# not granted, the one handle there is Allow all (the same request).
		var bw: float = px(96)
		var at: Rect2 = Rect2(Vector2(size.x / 2.0 - bw / 2.0, v(0, 12).y), Vector2(bw, px(30)))
		if bool(v["allow"]):
			button_at(at, String(v["button"]), {"do": "allow"})
		else:
			text(Rect2(Vector2(at.position.x, at.get_center().y - Kit.bold().get_height(fpx(10)) / 2.0), Vector2(bw, 0)),
				String(v["mesh_state"]), fpx(10), Kit.MUTED, true, 1, Kit.bold())
		text(Rect2(Vector2(px(8), v(0, 12).y + px(34)), Vector2(size.x - px(16), 0)), String(v["mesh_why"]), fpx(9), Kit.MUTED, true, 2)
	# Peers heard: the mesh gives no bearing (no ecoloc), so they are listed
	# under the centre, not placed on the radar.
	var y: float = v(0, 8).y
	for p in peers:
		if not (p is Dictionary) or y + px(30) > size.y:
			continue
		var pd: Dictionary = p
		var linked: bool = pd.get("linked", false) == true
		var name: String = String(pd.get("name", ""))
		var sub: String = "linked" if linked else "near %ds" % int(float(pd.get("near_s", 0.0)))
		if pd.get("d") != null:
			sub += " · d%d" % int(pd["d"])
		var t: String = "%s · %s" % [name, sub]
		var w: float = minf(size.x - px(16), Kit.width_of(t, fpx(10), Kit.bold()) + px(16))
		var r: Rect2 = Rect2(Vector2(size.x / 2.0 - w / 2.0, y), Vector2(w, px(28)))
		box(r, Color(0, 0, 0, 0), Kit.EMERALD if linked else Kit.PURPLE, 1.0 * u, px(9))
		text(Rect2(Vector2(r.position.x, r.get_center().y - Kit.bold().get_height(fpx(10)) / 2.0), Vector2(w, 0)), t, fpx(10),
			Kit.EMERALD if linked else Kit.PURPLE, true, 1, Kit.bold())
		hit(r, {"do": "peer", "name": name})
		y += px(32)
	hit(Rect2(v(-8, -8), Vector2(vl(16), vl(16))), {"do": "me"})
