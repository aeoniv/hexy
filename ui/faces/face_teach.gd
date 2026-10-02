extends "res://ui/face.gd"
## 04 TEACH (states[3].face, kind record): the red dot + elapsed seconds, the
## live trace of the main sense, step marks, the sense chips. With no recorder
## on the ring the dot is drawn dashed and never records; the line says why.


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	var dot: Vector2 = Vector2(10.0 * u, h * 0.06)
	circle(dot, 6.0 * u, Kit.DIM, false, 1.5 * u, true)
	text(Rect2(dot.x + 12.0 * u, 0, s * 0.6, 0), "— s", fs(11), Kit.DIM)
	hit(Rect2(dot - Vector2(10, 10) * u, Vector2(20, 20) * u), {"do": "say", "text": "recording — " + String(v.get("why", ""))})
	var trace: Rect2 = Rect2(0, h * 0.16, s, h * 0.34)
	box(trace, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(trace.position + Vector2(4, 4) * u, Vector2(s * 0.6, 0)), "live trace —", fs(9), Kit.DIM)
	var chips: Array = v.get("chips", [])
	var cw: float = s / 3.0
	var ch: float = h * 0.09
	for i in range(chips.size()):
		var r: Rect2 = Rect2(cw * (i % 3), h * 0.54 + (ch + 3.0 * u) * int(i / 3), cw - 3.0 * u, ch)
		box(r, Kit.DIM, false, 1.0 * u, true)
		text(Rect2(r.position + Vector2(2, 2) * u, Vector2(r.size.x - 4.0 * u, 0)), String(chips[i]), fs(9), Kit.DIM, true)
	absent_line(v, h * 0.76)
