extends "res://ui/face.gd"
## 08 OUT · CONFIG (states[7].face, kind settings): the groups of
## interface.config in the wireframe 08 order (Dials ▸ … Brain ▸). A tap opens
## a group: its rows are the values the ring and the config drawer really
## hold, "—" with the reason where they hold none; "‹ back" returns to the
## list. Leave holds Back (to the state the person came from) and Close.


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	var group: String = String(v.get("group", ""))
	if group == "":
		var groups: Array = Array(v.get("groups", PackedStringArray()))
		var row_h: float = h / float(groups.size())
		for i in range(groups.size()):
			var r: Rect2 = Rect2(0, row_h * i + 1.0 * u, s, row_h - 2.0 * u)
			box(r, Kit.DIM, false, 1.0 * u, true)
			text(Rect2(r.position + Vector2(5.0 * u, (r.size.y - Kit.font().get_height(fs(10))) / 2.0), Vector2(s - 10.0 * u, 0)),
				"%s ▸" % groups[i], fs(10), Kit.TEXT)
			hit(r, {"do": "out_row", "i": i})
		return
	var head: Rect2 = text(Rect2(0, 0, s, 0), "‹ " + group, fs(11), Kit.ACCENT)
	hit(Rect2(0, 0, s, head.size.y), {"do": "out_row", "i": -1})
	var rows: Array = v.get("rows", [])
	var top: float = head.end.y + 4.0 * u
	var row_h: float = (h - top) / float(maxi(1, rows.size()))
	for i in range(rows.size()):
		var row: Dictionary = rows[i]
		var r: Rect2 = Rect2(0, top + row_h * i, s, row_h)
		var label_w: float = s * 0.55
		var dim: bool = bool(row.get("disabled", false))
		text(Rect2(r.position, Vector2(label_w, 0)), String(row["label"]), fs(10), Kit.DIM if dim else Kit.TEXT)
		text(Rect2(r.position + Vector2(label_w, 0), Vector2(s - label_w, 0)), String(row["value"]), fs(10), Kit.BRIGHT)
		var why_top: float = r.position.y + Kit.font().get_height(fs(10))
		if String(row.get("why", "")) != "" and why_top + Kit.font().get_height(fs(8)) <= r.end.y:
			text(Rect2(Vector2(r.position.x, why_top), Vector2(s, 0)), String(row["why"]), fs(8), Kit.DIM)
		hit(r, {"do": "out_row", "i": i})
