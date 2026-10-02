extends "res://ui/face.gd"
## 05 CONNECT (states[4].face, kind radar): the rings touch 0.30 / room 0.56
## / far 0.82, the heading bump and needle, one blip per Hexy near. With no
## peers and no heading on the ring: rings only and "no Hexy near"
## (interface.honesty.absent.peers); no needle.

const RINGS: Array[float] = [0.30, 0.56, 0.82]


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	var c: Vector2 = Vector2(s / 2.0, h * 0.40)
	var r: float = minf(s, h) * 0.38
	for k in RINGS:
		circle(c, r * k, Kit.EDGE, false, 1.0 * u)
	circle(c, 2.0 * u, Kit.DIM, true)
	hit(Rect2(c - Vector2(r, r) * 0.30, Vector2(r, r) * 0.60), {"do": "say", "text": "heading: absent — " + String(v.get("why", ""))})
	absent_line(v, h * 0.82)
