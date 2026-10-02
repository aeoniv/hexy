extends "res://ui/face.gd"
## 07 REFLECT · I CHING (states[6].face, kind iching), drawn as wireframes
## card 07: the only face that draws hexagram lines.
##   pair        X (Hexy, left) and H (human, right) as six bars (26 x 4,
##               rx 1), line 1 at the bottom, ○ / × on moving lines; under
##               each its King Wen number + name and trigrams; H dashed and
##               "—" while absent
##   neighbours  six cells (12 x 8, rx 2): the vertices one line from X,
##               King Wen number each
## A dot rail on the left edge for the six sections (pair · becoming ·
## neighbours · symmetries · board · time); with an empty journal only pair
## and neighbours are drawn (states[6].face.elements) and the rail's other
## four dots are dim -- tapping one says why.


func build(v: Dictionary) -> void:
	var sections: Array = v.get("sections", [])
	for i in range(sections.size()):
		var sec: Dictionary = sections[i]
		var p: Vector2 = f(10, 40 + 16 * i)
		var on: bool = not bool(sec["absent"])
		circle(p, 2.5 * w, Kit.TEXT if on else Kit.EDGE, on, 1.0 * w)
		hit(Rect2(p - Vector2(6, 6) * w, Vector2(12, 12) * w), {"do": "say",
			"text": "%s%s" % [sec["name"], "" if on else " — " + String(sec.get("why", "no hexagram yet"))]})
	_figure(v.get("X"), 6.0, "X")
	_figure(v.get("H"), 56.0, "H")
	var nbs: Array = v.get("neighbours", [])
	var note: String = String(v.get("unfed_note", ""))
	label_at(g(50, 72), "neighbours of X" + (" · unfed" if note != "" else ""), gfs(5.5), Kit.DIM, gl(100))
	for i in range(6):
		var cell: Rect2 = gr(6 + 15 * i, 76, 12, 8)
		var has: bool = i < nbs.size()
		box(cell, Kit.TEXT if has else Kit.DIM, false, 1.0 * w, not has, gl(2))
		label_at(cell.get_center(), "#%d" % int(nbs[i]["number"]) if has else "—", gfs(5), Kit.TEXT if has else Kit.DIM, cell.size.x + gl(2))
		if has:
			hit(cell, {"do": "neighbour", "i": i})
	if bool(v.get("absent", false)):
		absent_line(v)
	else:
		var top: float = f(0, 166).y
		text(Rect2(strip_x(), top, size.x - 2.0 * strip_x(), 0), String(v.get("journal", "")), fs(7), Kit.DIM, true, rows_left(top, fs(7), 1))


## One figure: six bars at x0 (content group), line 1 at y 43, line 6 at y 8.
func _figure(fig: Variant, x0: float, who: String) -> void:
	for i in range(6):
		var row: Rect2 = gr(x0, 43 - 7 * i, 26, 4)
		if fig == null:
			box(row, Kit.DIM, false, 1.0 * w, true, gl(1))
		else:
			var on: bool = ((int(fig["bits"]) >> i) & 1) == 1
			if on:
				box(row, Kit.TEXT, true, 0.0, false, gl(1))
			else:
				box(gr(x0, 43 - 7 * i, 11, 4), Kit.TEXT, true, 0.0, false, gl(1))
				box(gr(x0 + 15, 43 - 7 * i, 11, 4), Kit.TEXT, true, 0.0, false, gl(1))
			if ((int(fig["moving"]) >> i) & 1) == 1:
				label_at(g(x0 + 31, 45 - 7 * i), "×" if on else "○", gfs(5), Kit.AMBER, gl(8))
		hit(Rect2(row.position - Vector2(0, gl(1.5)), Vector2(row.size.x, gl(7))), {"do": "line", "who": who, "i": i})
	var cx: float = x0 + 13
	if fig == null:
		label_at(g(cx, 59), "—", gfs(7), Kit.DIM, gl(44))
		return
	# The words under a figure use its half of the face (x 10..96 / 100..186).
	var half: Rect2 = Rect2(f(10 if who == "X" else 100, 0), Vector2(86, 0) * w)
	var nm: Rect2 = label_at(Vector2(half.get_center().x, g(0, 53).y), "#%d %s" % [int(fig["number"]), fig["name"]], fs(7), Kit.TEXT, half.size.x)
	var tg: Rect2 = text(Rect2(Vector2(half.position.x, nm.end.y), half.size), "%s / %s" % [fig["upper"], fig["lower"]], fs(6.5), Kit.DIM, true)
	if who == "X" and String(view.get("unfed_note", "")) != "":
		text(Rect2(Vector2(half.position.x, tg.end.y), half.size), String(view["unfed_note"]), fs(6.5), Kit.AMBER, true)
