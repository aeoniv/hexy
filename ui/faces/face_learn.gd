extends "res://ui/face.gd"
## 03 Learn (extras.ts FACES.match). Nothing taught: the empty drawing -- the
## track ring r 46 dashed 3 3 (svg opacity 0.6) -- with "nothing taught yet —
## show me something" and Teach (data-jump 04).
## Skills on the ring (tick.skills), none being practised: the list, one
## row each (name · need · n steps; an unavailable one dimmed with its why);
## tap starts it (learn_start).
## Practising (tick.learn): the track and progress arc, "{skill} · step i/n",
## the match bar (gold, emerald at >= 0.7; '—' with the backend's why while
## there is no live match), "held s", the step dots, and Done (learn_done --
## the backend refuses until the step really passed) and Skip (learn_skip).
## The prototype's two traces are simulated; the ring has none: not drawn.


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		circle(v(0, 0), vl(46.0), Color(Kit.GREY, 0.25 * 0.6), false, vl(1.0), vl(3.0), vl(3.0))
		missing(String(v["line"]), String(v["button"]), {"do": "jump", "n": int(v["jump"])})
		return
	if not bool(v["practising"]):
		_list(v["skills"])
		return
	var steps: int = int(v["steps"])
	var done: int = int(v["done"])
	var pct: float = float(done) / float(maxi(1, steps))
	circle(v(0, 0), vl(46.0), Color(Kit.GREY, 0.25), false, vl(1.0))
	if pct > 0.0:
		arc(v(0, 0), vl(46.0), -PI / 2.0, -PI / 2.0 + TAU * pct, Kit.ACCENT, vl(4.0))
	hit_ring(v(0, 0), vl(46.0), vl(9.0), {"do": "ring"})
	text(Rect2(v(-40, -36), Vector2(vl(80), 0)), "%s · step %d/%d" % [v["name"], int(v["step"]), steps], fpx(11), Kit.INK, true, 1, Kit.bold())
	var m: Variant = v["match"]
	box(Rect2(v(-30, -14), Vector2(vl(60), vl(4))), Color(Kit.GREY, 0.2), Color(0, 0, 0, 0), 0.0, vl(2))
	if m != null:
		box(Rect2(v(-30, -14), Vector2(vl(60.0 * float(m)), vl(4))), Kit.EMERALD if float(m) >= 0.7 else Kit.GOLD, Color(0, 0, 0, 0), 0.0, vl(2))
	var ml: String = "match " + ("—" if m == null else "%.1f" % float(m)) + " · held %.1f s" % float(v["held_s"])
	text(Rect2(v(-40, -8), Vector2(vl(80), 0)), ml, fpx(10), Kit.MUTED, true, 1, Kit.bold())
	if m == null and v["why"] != null:
		text(Rect2(v(-40, -1), Vector2(vl(80), 0)), str(v["why"]), fpx(9), Kit.SLATE_DIM, true, 2)
	hit(Rect2(v(-30, -16), Vector2(vl(60), vl(14))), {"do": "match"})
	var gap: float = 10.0
	var x0: float = -float(steps - 1) * gap / 2.0
	for i in range(steps):
		circle(v(x0 + gap * i, 12), vl(2.0), Kit.ACCENT if i < done else Color(Kit.GREY, 0.3), true)
		hit(Rect2(v(x0 + gap * i - 5, 7), Vector2(vl(10), vl(10))), {"do": "dot", "i": i})
	var bw: float = px(76)
	button_at(Rect2(Vector2(size.x / 2.0 - bw - px(4), v(0, 20).y), Vector2(bw, px(30))), "Done", {"do": "learn_done"})
	button_at(Rect2(Vector2(size.x / 2.0 + px(4), v(0, 20).y), Vector2(bw, px(30))), "Skip", {"do": "learn_skip"})


## The skills to start: rows of name · need · steps.
func _list(skills: Array) -> void:
	var fs: int = fpx(11)
	var y: float = px(4)
	text(Rect2(Vector2(0, y), Vector2(size.x, 0)), "SKILLS", fpx(9), Kit.MUTED, true, 1, Kit.bold())
	y += px(16)
	for row in skills:
		if not (row is Dictionary) or y + px(40) > size.y:
			continue
		var r: Dictionary = row
		var ok: bool = r.get("available", true) != false
		var rr: Rect2 = Rect2(Vector2(px(6), y), Vector2(size.x - px(12), px(40)))
		box(rr, Color(15.0 / 255.0, 23.0 / 255.0, 42.0 / 255.0, 0.6), Color(Kit.ACCENT, 0.4 if ok else 0.15), 1.0 * u, px(10))
		text(Rect2(rr.position + Vector2(px(10), px(4)), Vector2(rr.size.x - px(20), 0)), String(r.get("name", "")), fs,
			Kit.INK if ok else Kit.MUTED, false, 1, Kit.bold())
		var sub: String = "%s · %d steps · %s" % [r.get("need", ""), int(r.get("steps", 0)), ", ".join(PackedStringArray(r.get("senses", [])))] if ok else str(r.get("why", ""))
		text(Rect2(rr.position + Vector2(px(10), px(21)), Vector2(rr.size.x - px(20), 0)), sub, fpx(9), Kit.SLATE_DIM, false, 1)
		hit(rr, {"do": "skill", "row": r})
		y += px(46)
