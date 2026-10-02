extends "res://ui/face.gd"
## 03 LEARN (states[2].face, kind match): skill name + step i/n, the target
## and live traces of the step's main sense, the match bar, the step dots, the
## progress ring. With no skill records on the ring the face shows its empty
## drawing and "nothing taught yet — show me something", whose tap jumps to
## Teach (interface.honesty.absent.records).


func build(v: Dictionary) -> void:
	var s: float = size.x
	var h: float = size.y
	text(Rect2(0, 0, s * 0.62, 0), "skill —  ·  step —/—", fs(11), Kit.DIM)
	circle(Vector2(s * 0.86, h * 0.08), minf(s, h) * 0.07, Kit.DIM, false, 2.0 * u, true)
	var traces: Rect2 = Rect2(0, h * 0.18, s, h * 0.30)
	box(traces, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(traces.position + Vector2(4, 4) * u, Vector2(s * 0.5, 0)), "target · live", fs(9), Kit.DIM)
	var bar: Rect2 = Rect2(0, h * 0.52, s, h * 0.05)
	box(bar, Kit.DIM, false, 1.0 * u, true)
	text(Rect2(0, bar.end.y + 2.0 * u, s, 0), "match —", fs(9), Kit.DIM, true)
	for i in range(3):
		circle(Vector2(s * (0.38 + 0.12 * i), h * 0.70), 4.0 * u, Kit.DIM, false, 1.0 * u, true)
	absent_line(v, h * 0.76, {"do": "absent"})
