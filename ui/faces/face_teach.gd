extends "res://ui/face.gd"
## 04 Teach (extras.ts FACES.record). No add-on granted: the empty drawing --
## the red dot dashed (.fc-rec.absent r 5 at -26, -36), the elapsed "—", the
## flat dashed trace -- with "nothing to record — no add-on granted" and
## Allow all (data-do allow).
## Recording on the ring (tick.teach): the red dot (paused: dark), the
## elapsed seconds, the step marks, the chips of the senses (tap: off for
## this record). The prototype's live trace is simulated; the ring has none,
## so the trace is a flat line.


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		var a: float = 0.6
		circle(v(-26, -36), vl(5.0), Color(Kit.RED, 0.6 * a), false, vl(1.0), vl(2.0), vl(2.0))
		label(v(-16, -33), "—", vfs(6.0), Color(Kit.INK, a), false, Kit.bold())
		line(v(-38, -4), v(38, -4), Color(Kit.GREY, 0.45 * a), vl(1.4), vl(3.0), vl(3.0))
		missing(String(v["line"]), String(v["button"]), {"do": "allow"})
		return
	var rec: bool = bool(v["recording"])
	circle(v(-26, -36), vl(5.0), Kit.RED if rec else Color("#7f1d1d"), true)
	hit(Rect2(v(-35, -45), Vector2(vl(18), vl(18))), {"do": "rec"})
	var el: Variant = v["elapsed"]
	label(v(-16, -33), "—" if el == null else "%ds" % int(el), vfs(6.0), Kit.INK, false, Kit.bold())
	line(v(-38, -4), v(38, -4), Kit.ACCENT, vl(1.4))
	hit(Rect2(v(-38, -11), Vector2(vl(76), vl(14))), {"do": "trace"})
	var steps: int = int(v["steps"])
	for k in range(steps):
		var mx: float = -38.0 + 76.0 * float(k + 1) / float(steps) - (3.0 if k == steps - 1 else 0.0)
		line(v(mx, -22), v(mx, 14), Kit.GOLD, vl(0.6), vl(1.5), vl(1.5))
		label(v(mx, 22), str(k + 1), vfs(5.0), Kit.MUTED, true, Kit.bold())
		hit(Rect2(v(mx - 7, -22), Vector2(vl(14), vl(36))), {"do": "mark", "k": k + 1})
	var off: Array = v["off"]
	var senses: Array = v["senses"]
	var fs: int = fpx(9)
	var x: float = px(4)
	var y: float = v(0, 30).y
	for s in senses:
		var name: String = str(s)
		var w: float = Kit.width_of(name, fs, Kit.bold()) + px(10)
		if x + w > size.x:
			break
		var r: Rect2 = Rect2(Vector2(x, y), Vector2(w, px(18)))
		var dim: bool = off.has(name)
		box(r, Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.4 * (0.4 if dim else 1.0)), 1.0 * u, px(9))
		label(Vector2(r.get_center().x, r.position.y + px(13)), name, fs, Color(Kit.ACCENT, 0.4 if dim else 1.0), true, Kit.bold())
		hit(r, {"do": "chip", "sense": name})
		x += w + px(4)
