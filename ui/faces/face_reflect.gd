extends "res://ui/face.gd"
## 07 REFLECT · I CHING (states[6].face, kind iching): the only face that
## draws hexagram lines. A dot rail for the six sections (pair · becoming ·
## neighbours · symmetries · board · time); with an empty journal only pair and
## neighbours are drawn (states[6].face.elements) and the rail's other four
## dots are dim -- tapping one says why.
##   pair        X (Hexy) and H (human) as six bars, line 1 at the bottom,
##               ○ / × on moving lines, King Wen number + name, trigrams;
##               H dashed and "—" while absent
##   neighbours  the six vertices one line from X, King Wen number each


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	var sections: Array = v.get("sections", [])
	var rail_x: float = 4.0 * u
	for i in range(sections.size()):
		var sec: Dictionary = sections[i]
		var p: Vector2 = Vector2(rail_x, h * (0.08 + 0.10 * i))
		var on: bool = not bool(sec["absent"])
		circle(p, 3.0 * u, Kit.TEXT if on else Kit.EDGE, on, 1.0 * u)
		hit(Rect2(p - Vector2(6, 6) * u, Vector2(12, 12) * u), {"do": "say",
			"text": "%s%s" % [sec["name"], "" if on else " — " + String(sec.get("why", "no hexagram yet"))]})
	var col_w: float = (s - 14.0 * u) / 2.0
	_figure(v.get("X"), "X · Hexy", Rect2(14.0 * u, 0, col_w, h * 0.56), "X")
	_figure(v.get("H"), "H · human", Rect2(14.0 * u + col_w, 0, col_w, h * 0.56), "H")
	var nbs: Array = v.get("neighbours", [])
	var top: float = h * 0.60
	var note: String = String(v.get("unfed_note", ""))
	var head: Rect2 = text(Rect2(14.0 * u, top, s - 14.0 * u, 0), "neighbours" + ((" of X (" + note + ")") if note != "" else ""), fs(9), Kit.DIM)
	var cells_top: float = maxf(top + 14.0 * u, head.end.y)
	var cell_w: float = (s - 14.0 * u) / 6.0
	var cell: Rect2
	for i in range(6):
		cell = Rect2(14.0 * u + cell_w * i, cells_top, cell_w - 3.0 * u, h * 0.10)
		var has: bool = i < nbs.size()
		box(cell, Kit.TEXT if has else Kit.DIM, false, 1.0 * u, not has)
		text(Rect2(cell.position + Vector2(1, 2) * u, Vector2(cell.size.x - 2.0 * u, 0)),
			"#%d" % int(nbs[i]["number"]) if has else "—", fs(9), Kit.TEXT if has else Kit.DIM, true)
		if has:
			hit(cell, {"do": "neighbour", "i": i})
	var bottom: float = cells_top + h * 0.10 + 4.0 * u
	if bool(v.get("absent", false)):
		absent_line(v, bottom)
	else:
		text(Rect2(0, bottom, s, 0), String(v.get("journal", "")), fs(10), Kit.DIM, true, rows_left(bottom, fs(10), 1))


func _figure(f: Variant, title: String, r: Rect2, who: String) -> void:
	var head: Rect2 = text(Rect2(r.position, Vector2(r.size.x, 0)), title, fs(9), Kit.DIM, true)
	var bar_w: float = r.size.x * 0.62
	var x0: float = r.position.x + (r.size.x - bar_w) / 2.0
	var bar_h: float = maxf(2.0, r.size.y * 0.045)
	var step: float = r.size.y * 0.085
	var base: float = maxf(r.position.y + 16.0 * u, head.end.y + bar_h) + step * 5.0
	for i in range(6):
		var y: float = base - step * i
		var row: Rect2 = Rect2(x0, y, bar_w, bar_h)
		if f == null:
			box(row, Kit.DIM, false, 1.0 * u, true)
		else:
			var on: bool = ((int(f["bits"]) >> i) & 1) == 1
			if on:
				box(row, Kit.TEXT, true)
			else:
				box(Rect2(x0, y, bar_w * 0.42, bar_h), Kit.TEXT, true)
				box(Rect2(x0 + bar_w * 0.58, y, bar_w * 0.42, bar_h), Kit.TEXT, true)
			if ((int(f["moving"]) >> i) & 1) == 1:
				text(Rect2(x0 + bar_w + 2.0 * u, y - 5.0 * u, 10.0 * u, 0), "×" if on else "○", fs(9), Kit.AMBER)
		hit(Rect2(x0, y - step * 0.4, bar_w, step * 0.8), {"do": "line", "who": who, "i": i})
	var name_top: float = base + bar_h + 6.0 * u
	if f == null:
		text(Rect2(r.position.x, name_top, r.size.x, 0), "—", fs(10), Kit.DIM, true)
	else:
		var nm: Rect2 = text(Rect2(r.position.x, name_top, r.size.x, 0), "#%d %s" % [int(f["number"]), f["name"]], fs(10), Kit.TEXT, true)
		var tg: Rect2 = text(Rect2(r.position.x, nm.end.y, r.size.x, 0), "%s / %s" % [f["upper"], f["lower"]], fs(9), Kit.DIM, true)
		if who == "X" and String(view.get("unfed_note", "")) != "":
			text(Rect2(r.position.x, tg.end.y, r.size.x, 0), String(view["unfed_note"]), fs(8), Kit.AMBER, true)
