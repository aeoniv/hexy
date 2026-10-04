extends "res://ui/face.gd"
## 04 Teach (extras.ts FACES.record over tick.teach). No sense reading at
## all: the empty drawing -- red dot dashed, the dash, the flat dashed trace
## -- with the model's line ("nothing to record: no sense granted yet" and
## the jump to 01, where Allow all lives, while it was never asked; else
## "nothing to record — no add-on granted"). No Allow all here (B3).
## Else the recorder (practice.gd's loop, through act):
##   need     "this skill restores:" over six chips (body … connection), the
##            picked one filled; tap picks
##   red dot  idle: start (teach_start {need}); recording: pause (teach_pause,
##            cuts a step); paused: resume (teach_resume) -- filled while
##            recording, dark otherwise
##   elapsed  the recording's seconds; steps so far; a hint line saying what
##            is recorded (movement / sound); the senses it records
##   Finish   teach_finish -> the chat card asks the name (Save / Discard)
##   Discard  teach_discard
## Every refusal (no brain pack, nothing reading, ...) is the backend's own
## reason in the chat line.


func build(v: Dictionary) -> void:
	if bool(v["absent"]):
		var a: float = 0.6
		circle(v(-26, -36), vl(5.0), Color(Kit.RED, 0.6 * a), false, vl(1.0), vl(2.0), vl(2.0))
		label(v(-16, -33), "—", vfs(6.0), Color(Kit.INK, a), false, Kit.bold())
		line(v(-38, -4), v(38, -4), Color(Kit.GREY, 0.45 * a), vl(1.4), vl(3.0), vl(3.0))
		# (B3) No Allow all here: never asked, the jump to 01 where it lives.
		missing(String(v["line"]), String(v["button"]), {"do": "jump", "n": int(v.get("jump", 1))})
		return
	var st: String = String(v["state"])
	# The need chips (pick before recording), under the line saying what the
	# pick means: the need this skill restores when it is completed in 03.
	var fs: int = fpx(10)
	var needs: Array = v["needs"]
	var x: float = px(2)
	var lab: Rect2 = text(Rect2(Vector2(px(2), px(2)), Vector2(size.x - px(4), 0)), String(v.get("needs_label", "")), fpx(10), Kit.MUTED, false, 1, Kit.bold())
	var y: float = lab.end.y + px(4)
	for n in needs:
		var name: String = str(n)
		var w: float = Kit.width_of(name, fs, Kit.bold()) + px(12)
		if x + w > size.x - px(2):
			x = px(2)
			y += px(34)
		var r: Rect2 = Rect2(Vector2(x, y), Vector2(w, px(30)))
		var sel: bool = name == String(v["need"])
		box(r, Kit.EMERALD if sel else Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.4) if not sel else Kit.EMERALD, 1.0 * u, px(9))
		text(Rect2(Vector2(r.position.x, r.get_center().y - Kit.bold().get_height(fs) / 2.0), Vector2(w, 0)), name, fs,
			Kit.DARK if sel else Kit.ACCENT, true, 1, Kit.bold())
		if st == "":
			hit(r, {"do": "need", "need": name})
		x += w + px(4)
	# The red dot and the elapsed time.
	var top: float = y + px(44)
	var dot_c: Vector2 = Vector2(size.x / 2.0 - px(60), top + px(14))
	circle(dot_c, px(11), Kit.RED if st == "recording" else Color("#7f1d1d"), true)
	if st == "":
		circle(dot_c, px(11), Color(Kit.RED, 0.8), false, 1.0 * u)
	hit(Rect2(dot_c - Vector2(px(20), px(20)), Vector2(px(40), px(40))), {"do": "rec"})
	var el: Variant = v["elapsed"]
	var verb: String = {"": "tap to record", "recording": "recording", "paused": "paused", "finished": "finished"}.get(st, st)
	text(Rect2(Vector2(dot_c.x + px(20), top), Vector2(size.x - dot_c.x - px(22), 0)),
		"%s%s" % ["—" if el == null else "%ds" % int(float(el)), "  " + verb], fpx(12), Kit.INK, false, 1, Kit.bold())
	text(Rect2(Vector2(dot_c.x + px(20), top + px(18)), Vector2(size.x - dot_c.x - px(22), 0)),
		"steps %d" % int(v["steps"]), fpx(10), Kit.MUTED, false, 1, Kit.bold())
	# The trace line with a mark per step.
	var ly: float = top + px(52)
	line(Vector2(px(8), ly), Vector2(size.x - px(8), ly), Kit.ACCENT if st == "recording" else Color(Kit.GREY, 0.45), px(1.4),
		0.0 if st == "recording" else px(4), px(4))
	var steps: int = int(v["steps"])
	for k in range(steps):
		var mx: float = px(8) + (size.x - px(16)) * float(k + 1) / float(maxi(1, steps))
		line(Vector2(mx, ly - px(10)), Vector2(mx, ly + px(10)), Kit.GOLD, px(1), px(3), px(3))
		hit(Rect2(Vector2(mx - px(7), ly - px(10)), Vector2(px(14), px(20))), {"do": "mark", "k": k + 1})
	# What is recorded, in words, then the senses it records.
	var hint: Rect2 = text(Rect2(Vector2(px(4), ly + px(14)), Vector2(size.x - px(8), 0)), String(v.get("hint", "")), fpx(10), Kit.MUTED, false, 2, Kit.bold())
	var sx: float = px(4)
	var sy: float = maxf(ly + px(18), hint.end.y + px(4))
	for s in v["senses"]:
		var sn: String = str(s)
		var w2: float = Kit.width_of(sn, fs, Kit.bold()) + px(12)
		var r2: Rect2 = Rect2(Vector2(sx, sy), Vector2(w2, px(26)))
		box(r2, Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.4), 1.0 * u, px(9))
		text(Rect2(Vector2(sx, r2.get_center().y - Kit.bold().get_height(fs) / 2.0), Vector2(w2, 0)), sn, fs, Kit.ACCENT, true, 1, Kit.bold())
		hit(r2, {"do": "chip", "sense": sn})
		sx += w2 + px(4)
	# Finish / Discard.
	if st in ["recording", "paused"]:
		var bw: float = px(80)
		var by: float = minf(size.y - px(32), sy + px(36))
		button_at(Rect2(Vector2(size.x / 2.0 - bw - px(4), by), Vector2(bw, px(30))), "Finish", {"do": "teach_finish"})
		button_at(Rect2(Vector2(size.x / 2.0 + px(4), by), Vector2(bw, px(30))), "Discard", {"do": "teach_discard"})
