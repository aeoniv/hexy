extends "res://ui/face.gd"
## 03 LEARN (states[2].face, kind match), drawn as wireframes card 03: the
## progress ring (top right), the target and live traces of the step's main
## sense, the match bar with its number, the three step dots; the skill name
## and step i/n above the traces. With no skill records on the ring every
## mark is dashed and empty, and the face says "nothing taught yet — show me
## something", whose tap jumps to Teach (interface.honesty.absent.records).


func build(v: Dictionary) -> void:
	var dim: Color = Kit.DIM
	text(Rect2(g(6, 4), Vector2(gl(60), 0)), "skill — · step —/—", gfs(5), dim)
	circle(g(80, 20), gl(11), dim, false, 2.0 * w, true)
	label_at(g(80, 20), "—", gfs(8), dim, gl(18))
	line(g(6, 32), g(58, 32), dim, 1.5 * w, true)
	line(g(6, 52), g(58, 52), dim, 1.5 * w, true)
	box(gr(6, 68, 88, 7), dim, false, 1.0 * w, true, gl(3))
	# The match number, right-aligned on the bar (svg text-anchor end).
	var msz: int = gfs(6)
	var mw: float = Kit.width_of("—", msz)
	text(Rect2(Vector2(g(94, 0).x - mw, g(0, 66).y - Kit.font().get_height(msz)), Vector2(mw + 1.0, 0)), "—", msz, dim)
	for x in [30.0, 50.0, 70.0]:
		circle(g(x, 90), gl(4), dim, false, 1.5 * w, true)
	absent_line(v, -1.0, {"do": "absent"})
