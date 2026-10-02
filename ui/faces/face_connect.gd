extends "res://ui/face.gd"
## 05 CONNECT (states[4].face, kind radar), drawn as wireframes card 05: the
## rings touch / room / far (r 13.8, 25.76, 37.72 of the content group), the
## centre dot, the heading needle and one blip per Hexy near. With no peers
## and no heading on the ring: rings only and "no Hexy near" under the centre
## (interface.honesty.absent.peers); no needle; the why under the radar.

const RINGS: Array[float] = [13.8, 25.76, 37.72]


func build(v: Dictionary) -> void:
	var c: Vector2 = g(50, 50)
	for r in RINGS:
		circle(c, gl(r), Kit.EDGE, false, 1.0 * w)
	circle(c, gl(2.5), Kit.DIM, true)
	var r1: Rect2 = label_at(g(50, 64), String(v.get("line", "")), gfs(6), Kit.DIM, gl(70))
	hit(Rect2(c - Vector2(gl(14), gl(14)), Vector2(gl(28), gl(28))), {"do": "say", "text": "heading: absent — " + String(v.get("why", ""))})
	hit(r1, {"do": "absent"})
	var top: float = f(0, 166).y
	var why: Rect2 = text(Rect2(strip_x(), top, size.x - 2.0 * strip_x(), 0), String(v.get("why", "")), fs(6.5), Kit.DIM, true,
		rows_left(top, fs(6.5), 3))
	hit(why, {"do": "absent"})
