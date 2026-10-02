extends "res://ui/face.gd"
## 08 OUT · CONFIG (states[7].face, kind settings), drawn as wireframes card
## 08: a panel (rx 4, #0d1626, 1.5 px light edge) over the outlined face, the
## groups of interface.config as dashed rows (rx 3) in the wireframe 08
## order (Dials ▸ … Brain ▸). A tap opens a group: its rows are the values
## the ring and the config drawer really hold, "—" with the reason where they
## hold none; "‹ back" returns to the list. Leave holds Back (to the state
## the person came from) and Close.


func build(v: Dictionary) -> void:
	var panel: Rect2 = Rect2(f(6, 6), Vector2(184, 184) * w)
	box(panel, Kit.PANEL_2, true, 0.0, false, 4.0 * w)
	box(panel, Kit.FACE_EDGE, false, 1.5 * w, false, 4.0 * w)
	var x0: float = f(10, 0).x
	var rw: float = 176.0 * w
	var group: String = String(v.get("group", ""))
	if group == "":
		var groups: Array = Array(v.get("groups", PackedStringArray()))
		var step: float = 18.0 * w * minf(1.0, 8.0 / float(maxi(1, groups.size())))
		for i in range(groups.size()):
			var r: Rect2 = Rect2(x0, f(0, 10).y + step * i, rw, step - 4.0 * w)
			box(r, Kit.DIM, false, 1.0 * w, true, 3.0 * w)
			var sz: int = fs(7)
			text(Rect2(r.position + Vector2(5.0 * w, (r.size.y - Kit.font().get_height(sz)) / 2.0), Vector2(rw - 10.0 * w, 0)),
				"%s ▸" % groups[i], sz, Kit.TEXT)
			hit(r, {"do": "out_row", "i": i})
		return
	var head: Rect2 = text(Rect2(x0, f(0, 10).y, rw, 0), "‹ " + group, fs(7.5), Kit.ACCENT)
	hit(Rect2(x0, head.position.y, rw, head.size.y), {"do": "out_row", "i": -1})
	var rows: Array = v.get("rows", [])
	var top: float = head.end.y + 3.0 * w
	var bottom: float = panel.end.y - 3.0 * w
	var row_h: float = (bottom - top) / float(maxi(1, rows.size()))
	var sz: int = fs(6.5)
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		var r: Rect2 = Rect2(x0, top + row_h * i, rw, row_h)
		var label_w: float = rw * 0.55
		var dim: bool = bool(row.get("disabled", false))
		text(Rect2(r.position, Vector2(label_w, 0)), String(row["label"]), sz, Kit.DIM if dim else Kit.TEXT)
		text(Rect2(r.position + Vector2(label_w, 0), Vector2(rw - label_w, 0)), String(row["value"]), sz, Kit.BRIGHT)
		var why_top: float = r.position.y + Kit.font().get_height(sz)
		if String(row.get("why", "")) != "" and why_top + Kit.font().get_height(sz) <= r.end.y:
			text(Rect2(Vector2(r.position.x, why_top), Vector2(rw, 0)), String(row["why"]), sz, Kit.DIM)
		hit(r, {"do": "out_row", "i": i})
