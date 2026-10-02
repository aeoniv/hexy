extends "res://ui/face.gd"
## 06 Share (extras.ts FACES.exchange). Nothing to send: the empty arrow
## (M-30 0 H26, head 21 -5 / 28 0 / 21 5; dashed 3 3, svg opacity 0.6) with
## "nothing to send — no link yet" and Connect (data-jump 05).
## Records / peers on the ring: the record chip (tap cycles), the arrow with
## its name (tap raises the offer), the peers (linked lit, tap picks), the
## state chip of the last event.


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		var c: Color = Color(Kit.GREY, 0.45 * 0.6)
		line(v(-30, 0), v(26, 0), c, vl(2.0), vl(3.0), vl(3.0))
		polyline(PackedVector2Array([v(21, -5), v(28, 0), v(21, 5)]), c, vl(2.0), vl(3.0), vl(3.0))
		missing(String(v["line"]), String(v["button"]), {"do": "jump", "n": int(v["jump"])})
		return
	var fs: int = fpx(10)
	var mid_y: float = size.y / 2.0
	var rec: String = String(v["record"])
	if rec != "":
		var w: float = Kit.width_of(rec, fs, Kit.bold()) + px(14)
		var r: Rect2 = Rect2(Vector2(px(4), mid_y - px(20)), Vector2(w, px(40)))
		box(r, Kit.GOLD, Kit.GOLD, 1.0 * u, px(9))
		label(Vector2(r.get_center().x, mid_y + px(4)), rec, fs, Color("#1a1204"), true, Kit.bold())
		hit(r, {"do": "pick"})
	line(Vector2(size.x * 0.38, mid_y), Vector2(size.x * 0.6, mid_y), Kit.ACCENT, px(2))
	polyline(PackedVector2Array([Vector2(size.x * 0.58, mid_y - px(4)), Vector2(size.x * 0.6, mid_y), Vector2(size.x * 0.58, mid_y + px(4))]), Kit.ACCENT, px(2))
	label(Vector2(size.x * 0.49, mid_y - px(8)), rec, fpx(9), Kit.GOLD, true, Kit.bold())
	hit(Rect2(Vector2(size.x * 0.38, mid_y - px(12)), Vector2(size.x * 0.22, px(24))), {"do": "arrow"})
	var y: float = mid_y - px(40)
	for p in v["peers"]:
		if not (p is Dictionary):
			continue
		var pd: Dictionary = p
		var name: String = String(pd.get("name", ""))
		var linked: bool = pd.get("linked", false) == true
		var w2: float = Kit.width_of(name, fs, Kit.bold()) + px(14)
		var r2: Rect2 = Rect2(Vector2(size.x - w2 - px(4), y), Vector2(w2, px(40)))
		var col: Color = Kit.EMERALD if linked else Color("#64748b")
		var sel: bool = name == String(v["to"])
		box(r2, Kit.EMERALD if sel else Color(0, 0, 0, 0), Kit.EMERALD if linked else Color("#334155"), 1.0 * u, px(9))
		label(Vector2(r2.get_center().x, r2.position.y + px(24)), name, fs, Kit.DARK if sel else col, true, Kit.bold())
		hit(r2, {"do": "to", "name": name, "linked": linked})
		y += px(44)
	var ev: Variant = v["event"]
	if ev is Dictionary:
		var st: String = String((ev as Dictionary).get("state", ""))
		var w3: float = Kit.width_of(st, fs, Kit.bold()) + px(14)
		var r3: Rect2 = Rect2(Vector2(size.x / 2.0 - w3 / 2.0, size.y - px(44)), Vector2(w3, px(40)))
		var sc: Color = Kit.EMERALD if st == "delivered" else Kit.GOLD
		box(r3, Color(0, 0, 0, 0), sc, 1.0 * u, px(9))
		label(Vector2(r3.get_center().x, r3.position.y + px(24)), st, fs, sc, true, Kit.bold())
		hit(r3, {"do": "state"})
