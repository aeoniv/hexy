extends "res://ui/face.gd"
## 06 SHARE (states[5].face, kind exchange), drawn as wireframes card 06: a
## record chip from memory on the left, a linked peer on the right (rx 4),
## the outgoing arrow between them and the incoming one under it. No records
## and no peers on the ring: both chips dashed with "—", the records line
## jumps to Teach, the peers line says "no Hexy near".


func build(v: Dictionary) -> void:
	var left: Rect2 = gr(4, 36, 28, 22)
	var right: Rect2 = gr(68, 36, 28, 22)
	box(left, Kit.DIM, false, 1.0 * w, true, gl(4))
	label_at(left.get_center(), "—", gfs(7), Kit.DIM, left.size.x - gl(2))
	box(right, Kit.DIM, false, 1.0 * w, true, gl(4))
	label_at(right.get_center(), "—", gfs(7), Kit.DIM, right.size.x - gl(2))
	line(g(34, 47), g(66, 47), Kit.DIM, 1.5 * w, true)
	line(g(66, 47) + Vector2(-gl(4), -gl(3)), g(66, 47), Kit.DIM, 1.0 * w)
	line(g(66, 47) + Vector2(-gl(4), gl(3)), g(66, 47), Kit.DIM, 1.0 * w)
	line(g(66, 62), g(34, 62), Kit.DIM, 1.0 * w, true)
	line(g(34, 62) + Vector2(gl(4), -gl(3)), g(34, 62), Kit.DIM, 1.0 * w)
	line(g(34, 62) + Vector2(gl(4), gl(3)), g(34, 62), Kit.DIM, 1.0 * w)
	hit(left, {"do": "absent"})
	var peers_say: Dictionary = {"do": "say", "text": String(v.get("peers_line", "")) + " — " + String(v.get("why", ""))}
	hit(right, peers_say)
	var x0: float = strip_x()
	var aw: float = size.x - 2.0 * x0
	var top: float = g(0, 72).y
	var r: Rect2 = text(Rect2(x0, top, aw, 0), String(v.get("line", "")), fs(7), Kit.TEXT, true)
	var p: Rect2 = text(Rect2(x0, r.end.y, aw, 0), String(v.get("peers_line", "")), fs(7), Kit.TEXT, true)
	hit(r, {"do": "absent"})
	hit(p, peers_say)
	text(Rect2(x0, p.end.y, aw, 0), String(v.get("why", "")), fs(6.5), Kit.DIM, true, rows_left(p.end.y, fs(6.5), 3))
