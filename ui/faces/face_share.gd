extends "res://ui/face.gd"
## 06 SHARE (states[5].face, kind exchange): record chips from memory on the
## left, the arrow with the picked record, linked peers on the right, the
## state chip. No records and no peers on the ring: every chip dashed with
## "—", the records line jumps to Teach, the peers line says "no Hexy near".


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	var cw: float = s * 0.32
	var ch: float = h * 0.12
	var left: Rect2 = Rect2(0, h * 0.18, cw, ch)
	var right: Rect2 = Rect2(s - cw, h * 0.18, cw, ch)
	box(left, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(left.position + Vector2(3, 3) * u, Vector2(cw - 6.0 * u, 0)), "record —", fs(9), Kit.DIM, true)
	box(right, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(right.position + Vector2(3, 3) * u, Vector2(cw - 6.0 * u, 0)), "Hexy —", fs(9), Kit.DIM, true)
	var y: float = left.get_center().y
	line(Vector2(left.end.x + 4.0 * u, y), Vector2(right.position.x - 4.0 * u, y), Kit.DIM, 1.0 * u, true)
	line(Vector2(right.position.x - 10.0 * u, y - 5.0 * u), Vector2(right.position.x - 4.0 * u, y), Kit.DIM, 1.0 * u)
	line(Vector2(right.position.x - 10.0 * u, y + 5.0 * u), Vector2(right.position.x - 4.0 * u, y), Kit.DIM, 1.0 * u)
	var state_chip: Rect2 = Rect2(s * 0.34, h * 0.36, s * 0.32, h * 0.09)
	box(state_chip, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(state_chip.position + Vector2(2, 2) * u, Vector2(state_chip.size.x - 4.0 * u, 0)), "—", fs(9), Kit.DIM, true)
	hit(left, {"do": "absent"})
	hit(right, {"do": "say", "text": String(v.get("peers_line", "")) + " — " + String(v.get("why", ""))})
	var top: float = h * 0.52
	var r: Rect2 = text(Rect2(0, top, s, 0), String(v.get("line", "")), fs(12), Kit.TEXT, true)
	var p: Rect2 = text(Rect2(0, r.end.y + 4.0 * u, s, 0), String(v.get("peers_line", "")), fs(12), Kit.TEXT, true)
	hit(r, {"do": "absent"})
	hit(p, {"do": "say", "text": String(v.get("peers_line", "")) + " — " + String(v.get("why", ""))})
	text(Rect2(0, p.end.y + 4.0 * u, s, 0), String(v.get("why", "")), fs(10), Kit.DIM, true, rows_left(p.end.y + 4.0 * u, fs(10), 3))
