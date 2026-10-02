extends "res://ui/face.gd"
## 03 Learn (extras.ts FACES.match). Nothing taught: the empty drawing -- the
## track ring r 46 dashed 3 3 (.fc-track.absent, svg at opacity 0.6) -- with
## "nothing taught yet — show me something" and Teach (data-jump 04).
## A skill on the ring (tick.learn / tick.skills): the track, the progress
## arc, "{skill} · step k/n", the match bar (gold, emerald at >= 0.7),
## "match m", the step dots. The prototype's two traces are drawn from its
## simulated world (sin waves); the ring has no trace, so none is drawn.


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		# .fc-track: stroke rgba(142,163,181,0.25) 1; .fc-empty > svg opacity 0.6.
		circle(v(0, 0), vl(46.0), Color(Kit.GREY, 0.25 * 0.6), false, vl(1.0), vl(3.0), vl(3.0))
		missing(String(v["line"]), String(v["button"]), {"do": "jump", "n": int(v["jump"])})
		return
	var steps: int = int(v["steps"])
	var done: int = int(v["done"])
	var pct: float = float(done) / float(maxi(1, steps))
	circle(v(0, 0), vl(46.0), Color(Kit.GREY, 0.25), false, vl(1.0))
	if pct > 0.0:
		arc(v(0, 0), vl(46.0), -PI / 2.0, -PI / 2.0 + TAU * pct, Kit.ACCENT, vl(4.0))
	hit_ring(v(0, 0), vl(46.0), vl(9.0), {"do": "ring"})
	label(v(0, -31), "%s · step %d/%d" % [v["name"], maxi(1, mini(steps, done)), steps], vfs(6.0), Kit.INK, true, Kit.bold())
	var m: Variant = v["match"]
	box(Rect2(v(-30, 8), Vector2(vl(60), vl(4))), Color(Kit.GREY, 0.2), Color(0, 0, 0, 0), 0.0, vl(2))
	if m != null:
		box(Rect2(v(-30, 8), Vector2(vl(60.0 * float(m)), vl(4))), Kit.EMERALD if float(m) >= 0.7 else Kit.GOLD, Color(0, 0, 0, 0), 0.0, vl(2))
	label(v(0, 19), "match " + ("—" if m == null else "%.1f" % float(m)), vfs(5.0), Kit.MUTED, true, Kit.bold())
	hit(Rect2(v(-30, 6), Vector2(vl(60), vl(16))), {"do": "match"})
	var gap: float = 16.0
	var x0: float = -float(steps - 1) * gap / 2.0
	for i in range(steps):
		circle(v(x0 + gap * i, 24), vl(2.6), Kit.ACCENT if i < done else Color(Kit.GREY, 0.3), true)
		hit(Rect2(v(x0 + gap * i - 8, 16), Vector2(vl(16), vl(16))), {"do": "dot", "i": i})
