extends "res://ui/face.gd"
## 04 TEACH (states[3].face, kind record), drawn as wireframes card 04: the
## record dot + elapsed seconds, the live trace of the main sense, the sense
## chips (rx 5 pills). With no recorder on the ring the dot is drawn dashed
## and never records; the line says why.


func build(v: Dictionary) -> void:
	var dot: Vector2 = g(14, 14)
	circle(dot, gl(7), Kit.DIM, false, 1.5 * w, true)
	var sz: int = gfs(7)
	text(Rect2(g(26, 14) - Vector2(0, Kit.font().get_height(sz) / 2.0), Vector2(gl(40), 0)), "— s", sz, Kit.DIM)
	hit(Rect2(dot - Vector2(gl(8), gl(8)), Vector2(gl(16), gl(16))), {"do": "say", "text": "recording — " + String(v.get("why", ""))})
	line(g(6, 50), g(94, 50), Kit.DIM, 1.5 * w, true)
	var chips: Array = v.get("chips", [])
	for i in range(chips.size()):
		var r: Rect2 = gr(8 + 30 * (i % 3), 62 + 14 * int(i / 3), 26, 11)
		box(r, Kit.DIM, false, 1.0 * w, true, gl(5))
		label_at(r.get_center(), String(chips[i]), gfs(5.5), Kit.DIM, r.size.x - gl(2))
	absent_line(v)
