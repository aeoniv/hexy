extends "res://ui/face.gd"
## 02 Live (extras.ts FACES.hexagon): six sense tiles on a hexagon at the
## add-ons' angles (R 33 of the viewBox, tile 26 cqmin square, radius 22 %),
## each: icon (10 cqmin), level bar (2.4 cqmin), "+ install" (2.6 cqmin).
## An add-on with no grant is .off (opacity 0.4, grey dashed border); the
## Prompt tile is .fixed on (accent dashed border). The outline polygon is
## dashed while absent. (B3) A tile's foot is its state: the reading, "denied:
## open Settings" (.tile-denied, gold; a tap opens Android's page), "no
## reader in this build", "unknown" (no Allow all tap on record), or the
## backend's few words. No Allow
## all here: with no sense ever granted the centre (.hex-centre, 34 cqmin)
## says "no sense granted yet: Allow all is on 01" with the jump to 01.
## Taps: tile -> its reading (or "— (no add-on granted)"); Prompt tile ->
## focus the prompt; bar -> value vs θ; "+ install" -> 06; hold a tile ->
## "{title}: off · no add-on granted" (held line).

const R: float = 33.0
const S: float = 26.0


func build(v: Dictionary) -> void:
	var tiles: Array = v["tiles"]
	var pts: PackedVector2Array = PackedVector2Array()
	for t in tiles:
		var a: float = deg_to_rad(float(t["angle"]))
		pts.append(v(cos(a) * R, sin(a) * R))
	# interface.css:230 polygon stroke rgba(56,189,248,0.2) 0.6; absent: dashed 3 3.
	var absent: bool = bool(v["absent"])
	poly(pts, Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.2), vl(0.6), vl(3.0) if absent else 0.0, vl(3.0))
	for i in range(tiles.size()):
		var t: Dictionary = tiles[i]
		var c: Vector2 = pts[i]
		var side_px: float = cq(S)
		var r: Rect2 = Rect2(c - Vector2(side_px, side_px) / 2.0, Vector2(side_px, side_px))
		var on: bool = bool(t["on"])
		var fixed: bool = bool(t["fixed"])
		var alpha: float = 1.0 if on else 0.4
		var border: Color = Kit.ACCENT if on else Color(Kit.GREY, 0.35)
		# .addon-chip background rgba(10,18,30,0.75); .sense-tile 2px border, radius 22 %.
		box(r, Color(10.0 / 255.0, 18.0 / 255.0, 30.0 / 255.0, 0.75 * alpha), Color(border, border.a * alpha), 2.0 * u,
			side_px * 0.22, (4.0 * u) if (fixed or not on) else 0.0, 3.0 * u)
		var pad: float = cq(2.0)
		var inner: Rect2 = r.grow(-pad)
		var install_h: float = cq(2.6)
		var bar_h: float = cq(2.4)
		var gap: float = cq(1.0)
		var icon_h: float = inner.size.y - install_h - bar_h - 2.0 * gap
		var icon_fs: int = maxi(6, int(round(cq(10.0))))
		var ir: Rect2 = Rect2(inner.position, Vector2(inner.size.x, icon_h))
		text(Rect2(Vector2(ir.position.x, ir.get_center().y - Kit.font().get_height(icon_fs) / 2.0), Vector2(ir.size.x, 0)),
			String(t["icon"]), icon_fs, Color(1, 1, 1, alpha), true)
		var br: Rect2 = Rect2(Vector2(inner.position.x, ir.end.y + gap), Vector2(inner.size.x, bar_h))
		box(br, Color(Kit.GREY, 0.2 * alpha), Color(0, 0, 0, 0), 0.0, bar_h)
		var lvl: float = clampf(float(t["level"]), 0.0, 1.0)
		if lvl > 0.0:
			box(Rect2(br.position, Vector2(br.size.x * lvl, bar_h)), Color(Kit.ACCENT, alpha), Color(0, 0, 0, 0), 0.0, bar_h)
		var inst_fs: int = maxi(5, int(round(cq(2.6))))
		# The tile's real state where the prototype writes "+ install": the
		# reading, "allow" (the OS has not granted it), or the backend's why.
		var hint: String = String(t.get("hint", "+ install"))
		var st: String = String(t.get("status", ""))
		var hint_col: Color = Kit.ACCENT if st == "live" else (Kit.GOLD if st in ["denied", "unknown", "allow"] else Kit.MUTED)
		var hfs: int = maxi(inst_fs, fpx(8))
		var lr: Rect2 = text(Rect2(Vector2(inner.position.x - pad, br.end.y + gap), Vector2(inner.size.x + 2.0 * pad, 0)), hint, hfs,
			Color(hint_col, maxf(alpha, 0.8)), true, 1, Kit.bold())
		var hold: String = "%s: on, always" % t["title"] if fixed else "%s: %s" % [t["title"], ("%.2f" % float(t["value"])) if t["value"] != null else (String(t["why"]) if String(t["why"]) != "" else "no reading")]
		# .tile-bar::after inset -14px -4px: the bar's own hit strip.
		hit(Rect2(br.position - Vector2(4, 14) * u, br.size + Vector2(8, 28) * u), {"do": "bar", "i": i, "hold": hold})
		hit(r, {"do": "tile", "i": i, "hold": hold})
	if String(v["button"]) != "" or absent:
		var w: float = cq(34.0)
		var area: Rect2 = Rect2(size / 2.0 - Vector2(w, w) / 2.0, Vector2(w, w))
		_centre(area, String(v["line"]), String(v["button"]))


## .hex-centre: .fc-missing at 9px (max-width 100 %), gap 4, the button.
func _centre(area: Rect2, line_text: String, button: String) -> void:
	var fs: int = fpx(9)
	var lh: float = 1.3 * 9.0 * u
	var rows: PackedStringArray = Kit.fit(line_text, fs, area.size.x, 3, Kit.bold())
	if button == "":
		var rows0: PackedStringArray = Kit.fit(line_text, fs, area.size.x, 3, Kit.bold())
		for i in range(rows0.size()):
			text(Rect2(Vector2(area.position.x, area.get_center().y - rows0.size() * lh / 2.0 + i * lh), Vector2(area.size.x, 0)),
				rows0[i], fs, Kit.MUTED, true, 1, Kit.bold(), lh)
		return
	var btn_fs: int = fpx(11)
	var bw: float = Kit.width_of(button, btn_fs, Kit.bold()) + 26.0 * u
	var btn_rows: PackedStringArray = Kit.fit(button, btn_fs, area.size.x - 26.0 * u, 2, Kit.bold())
	var bh: float = maxf(30.0 * u, btn_rows.size() * Kit.bold().get_height(btn_fs) + 6.0 * u)
	bw = minf(bw, area.size.x)
	var total: float = rows.size() * lh + 4.0 * u + bh
	var top: float = area.get_center().y - total / 2.0
	for i in range(rows.size()):
		var tw: float = Kit.width_of(rows[i], fs, Kit.bold())
		var r: Rect2 = Rect2(Vector2(area.get_center().x - tw / 2.0, top + i * lh), Vector2(tw, lh))
		items.append({"type": "text", "rect": r, "text": rows[i], "size": fs, "color": Kit.MUTED, "font": Kit.bold(),
			"base": r.position.y + (lh - Kit.bold().get_height(fs)) / 2.0 + Kit.bold().get_ascent(fs)})
	var br: Rect2 = Rect2(Vector2(area.get_center().x - bw / 2.0, top + rows.size() * lh + 4.0 * u), Vector2(bw, bh))
	box(br, Color(0, 0, 0, 0), Kit.ACCENT, 1.0 * u, 10.0 * u)
	var lh2: float = Kit.bold().get_height(btn_fs)
	var t0: float = br.get_center().y - btn_rows.size() * lh2 / 2.0
	for k in range(btn_rows.size()):
		var tw2: float = Kit.width_of(btn_rows[k], btn_fs, Kit.bold())
		items.append({"type": "text", "rect": Rect2(Vector2(br.get_center().x - tw2 / 2.0, t0 + k * lh2), Vector2(tw2, lh2)),
			"text": btn_rows[k], "size": btn_fs, "color": Kit.ACCENT, "font": Kit.bold(), "base": t0 + k * lh2 + Kit.bold().get_ascent(btn_fs)})
	hit(br, {"do": "jump", "n": 1})
