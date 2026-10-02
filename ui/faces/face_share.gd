extends "res://ui/face.gd"
## 06 Share (extras.ts FACES.exchange over tick.records / peers / events).
## Nothing at all: the empty arrow (dashed, svg opacity 0.6) with "nothing to
## send — no link yet" and Connect (data-jump 05).
## Else, as the prototype lays it out (.fc-xchg: record | arrow | peers):
##   record   the picked skill (gold chip; tap cycles the records)
##   arrow    tap sends it to the picked Hexy (share_send; the backend's
##            reason when it cannot: not linked, mesh off, ...)
##   peers    each Hexy heard (linked emerald, else grey); tap picks a linked
##            one, an unlinked one says its link state (link_request)
##   events   the exchanges, newest first: item → peer · pending /
##            delivered / kept / refused; an offer that came in is a gold
##            "← item · from" chip (tap: Keep / Refuse in the card)


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		var c: Color = Color(Kit.GREY, 0.45 * 0.6)
		line(v(-30, 0), v(26, 0), c, vl(2.0), vl(3.0), vl(3.0))
		polyline(PackedVector2Array([v(21, -5), v(28, 0), v(21, 5)]), c, vl(2.0), vl(3.0), vl(3.0))
		missing(String(v["line"]), String(v["button"]), {"do": "jump", "n": int(v["jump"])})
		return
	var fs: int = fpx(10)
	var col_w: float = size.x * 0.36
	var top: float = px(6)
	# Record.
	var rec: String = String(v["record"])
	var rr: Rect2 = Rect2(Vector2(px(2), top), Vector2(col_w, px(40)))
	if rec != "":
		box(rr, Kit.GOLD, Kit.GOLD, 1.0 * u, px(9))
		text(Rect2(Vector2(rr.position.x + px(4), rr.get_center().y - Kit.bold().get_height(fs) / 2.0), Vector2(col_w - px(8), 0)), rec, fs,
			Color("#1a1204"), true, 1, Kit.bold())
		hit(rr, {"do": "pick"})
	else:
		box(rr, Color(0, 0, 0, 0), Color(Kit.GREY, 0.4), 1.0 * u, px(9), px(3), px(3))
		text(Rect2(Vector2(rr.position.x, rr.get_center().y - Kit.bold().get_height(fpx(9)) / 2.0), Vector2(col_w, 0)), "no skill yet", fpx(9),
			Kit.MUTED, true, 1, Kit.bold())
		hit(rr, {"do": "jump", "n": 4})
	# Arrow.
	var ay: float = rr.get_center().y
	var ax0: float = col_w + px(8)
	var ax1: float = size.x - col_w - px(8)
	line(Vector2(ax0, ay), Vector2(ax1, ay), Kit.ACCENT, px(2))
	polyline(PackedVector2Array([Vector2(ax1 - px(6), ay - px(5)), Vector2(ax1, ay), Vector2(ax1 - px(6), ay + px(5))]), Kit.ACCENT, px(2))
	hit(Rect2(Vector2(ax0, ay - px(14)), Vector2(ax1 - ax0, px(28))), {"do": "send"})
	# Peers.
	var y: float = top
	var peers: Array = v["peers"]
	if peers.is_empty():
		var why: String = "no Hexy near" if bool(v["mesh_on"]) else String(v["mesh_why"])
		text(Rect2(Vector2(size.x - col_w - px(2), y), Vector2(col_w, 0)), why, fpx(9), Kit.MUTED, true, 3)
		hit(Rect2(Vector2(size.x - col_w - px(2), y), Vector2(col_w, px(40))), {"do": "jump", "n": 5})
	for p in peers:
		if not (p is Dictionary) or y + px(40) > size.y * 0.5:
			continue
		var pd: Dictionary = p
		var name: String = String(pd.get("name", ""))
		var linked: bool = pd.get("linked", false) == true
		var r2: Rect2 = Rect2(Vector2(size.x - col_w - px(2), y), Vector2(col_w, px(40)))
		var sel: bool = name == String(v["to"])
		box(r2, Kit.EMERALD if sel else Color(0, 0, 0, 0), Kit.EMERALD if linked else Color("#334155"), 1.0 * u, px(9))
		text(Rect2(Vector2(r2.position.x + px(4), r2.get_center().y - Kit.bold().get_height(fs) / 2.0), Vector2(col_w - px(8), 0)), name, fs,
			Kit.DARK if sel else (Kit.EMERALD if linked else Color("#64748b")), true, 1, Kit.bold())
		hit(r2, {"do": "to", "name": name, "linked": linked})
		y += px(44)
	# The exchanges, newest first.
	var ey: float = maxf(y, top + px(48)) + px(4)
	var events: Array = v["events"]
	for k in range(events.size() - 1, -1, -1):
		var e: Variant = events[k]
		if not (e is Dictionary) or ey + px(32) > size.y:
			continue
		var ed: Dictionary = e
		var incoming: bool = String(ed.get("dir", "")) == "in"
		var st: String = String(ed.get("state", ""))
		var t: String = ("← %s · %s · %s" if incoming else "%s → %s · %s") % [ed.get("item", ""), ed.get("peer_name", ""), st]
		var sc: Color = Kit.EMERALD if st in ["delivered", "kept"] else (Kit.RED if st == "refused" else Kit.GOLD)
		var w: float = minf(size.x - px(8), Kit.width_of(t, fpx(9), Kit.bold()) + px(14))
		var r3: Rect2 = Rect2(Vector2(size.x / 2.0 - w / 2.0, ey), Vector2(w, px(28)))
		box(r3, Color(0, 0, 0, 0), sc, 1.0 * u, px(9))
		text(Rect2(Vector2(r3.position.x + px(4), r3.get_center().y - Kit.bold().get_height(fpx(9)) / 2.0), Vector2(w - px(8), 0)), t, fpx(9),
			sc, true, 1, Kit.bold())
		hit(r3, {"do": "incoming" if incoming and st == "offered" else "state", "event": ed})
		ey += px(32)
