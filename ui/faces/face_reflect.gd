extends "res://ui/face.gd"
## 07 Reflect (extras.ts FACES.iching): sections scrolling in the face, one
## in view (.ich scroll-snap, 12 px kept for the rail), each titled (.ich-h
## 700 9px muted, uppercase); the dot rail on the right (7 px dots, gap 6;
## the section in view accent, sections the journal cannot draw at 0.3).
## With the journal empty only pair and neighbours are drawn (states[6].face).
##   pair        human and hexy as six-line bars (38 px, lines 4 px, gap 3,
##               bottom line first; yin = two bars, gap 5), ○ / × on changing
##               lines, the two trigrams, "#n name"; absent: six dashed lines
##               and "—"
##   neighbours  hexy with line i flipped, one per need (small bars 22 px,
##               lines 3 px, gap 2), "{need} #n"; absent: "{need} —"
## A vertical swipe in the face scrolls the sections (engine.ts: the .ich
## area is [data-scroll], the cube does not move); every bar, name and
## trigram says its line.

const SECTIONS: PackedStringArray = ["pair", "becoming", "neighbours", "symmetries", "board", "time"]

var scroll_rect: Rect2 = Rect2()


func swipe_mode(p: Vector2) -> String:
	if scroll_rect.has_point(p):
		return "scroll"
	return super.swipe_mode(p)


func build(v: Dictionary) -> void:
	var drawn: PackedStringArray = v["drawn"]
	var sec: String = drawn[clampi(int(v["section"]), 0, drawn.size() - 1)]
	scroll_rect = Rect2(Vector2.ZERO, Vector2(size.x - px(12), size.y))
	# The rail.
	var dot: float = px(7)
	var rail_h: float = SECTIONS.size() * dot + (SECTIONS.size() - 1) * px(6)
	var y0: float = size.y / 2.0 - rail_h / 2.0
	for i in range(SECTIONS.size()):
		var c: Vector2 = Vector2(size.x - dot / 2.0, y0 + i * (dot + px(6)) + dot / 2.0)
		var on: bool = SECTIONS[i] == sec
		var absent: bool = not drawn.has(SECTIONS[i])
		var col: Color = Kit.ACCENT if on else Color(Kit.GREY, 0.35)
		circle(c, dot / 2.0, Color(col, col.a * (0.3 if absent else 1.0)), true)
		hit(Rect2(c - Vector2(dot, dot) / 2.0, Vector2(dot, dot)), {"do": "goto", "sec": SECTIONS[i]})
	var area: Rect2 = scroll_rect
	var h_fs: int = fpx(9)
	var body_h: float = 0.0
	if sec == "pair":
		body_h = _pair_height(v)
	elif sec == "time":
		body_h = (v["history"] as Array).size() * px(26)
	else:
		body_h = _nbrs_height()
	var title_h: float = Kit.bold().get_height(h_fs)
	var top: float = area.get_center().y - (title_h + px(4) + body_h) / 2.0
	label(Vector2(area.get_center().x, top + Kit.bold().get_ascent(h_fs)), sec.to_upper(), h_fs, Kit.MUTED, true, Kit.bold())
	var y: float = top + title_h + px(4)
	if sec == "pair":
		_pair(v, area, y)
	elif sec == "time":
		_time(v, area, y)
	else:
		_nbrs(v, area, y)


# --- bars ------------------------------------------------------------------------------

## Height of a six-line figure: 6 lines, 5 gaps.
func _bars_h(small: bool) -> float:
	return 6.0 * px(3 if small else 4) + 5.0 * px(2 if small else 3)


## The bars of `bits` (line 1 at the bottom) with their top-left at `at`.
func _bars(at: Vector2, bits: Variant, moving: int, color: Color, small: bool, who: String) -> void:
	var w: float = px(22 if small else 38)
	var lh: float = px(3 if small else 4)
	var gap: float = px(2 if small else 3)
	for i in range(6):
		var y: float = at.y + (5 - i) * (lh + gap)
		var r: Rect2 = Rect2(Vector2(at.x, y), Vector2(w, lh))
		if bits == null:
			line(Vector2(at.x, y + px(1)), Vector2(at.x + w, y + px(1)), Color(Kit.GREY, 0.5), px(2), px(4), px(2))
		else:
			var yang: bool = ((int(bits) >> i) & 1) == 1
			if yang:
				box(r, color, Color(0, 0, 0, 0), 0.0, px(1))
			else:
				var half: float = (w - px(5)) / 2.0
				box(Rect2(r.position, Vector2(half, lh)), color, Color(0, 0, 0, 0), 0.0, px(1))
				box(Rect2(Vector2(r.end.x - half, y), Vector2(half, lh)), color, Color(0, 0, 0, 0), 0.0, px(1))
			if ((moving >> i) & 1) == 1:
				label(Vector2(r.end.x + px(2), y + px(5)), "×" if yang else "○", fpx(10), Color.WHITE, false, Kit.bold())
		if not small and who != "":
			hit(Rect2(Vector2(at.x, y - gap / 2.0), Vector2(w, lh + gap)), {"do": "hline", "who": who, "i": i})


func _pair_height(v: Dictionary) -> float:
	var nh: float = Kit.bold().get_height(fpx(9))
	var tri: float = (Kit.sans().get_height(fpx(10)) + px(3)) * 2.0 if v["X"] != null or v["H"] != null else 0.0
	var note: float = nh if String(v.get("unfed_note", "")) != "" else 0.0
	return _bars_h(false) + px(3) + tri + nh + note


func _pair(v: Dictionary, area: Rect2, y: float) -> void:
	var col_w: float = px(72)
	var gap: float = px(12)
	var x_user: float = area.get_center().x - gap / 2.0 - col_w
	var x_hexy: float = area.get_center().x + gap / 2.0
	_figure(v["H"], "H", Kit.ACCENT, Rect2(Vector2(x_user, y), Vector2(col_w, 0)), v)
	_figure(v["X"], "X", Kit.EMERALD, Rect2(Vector2(x_hexy, y), Vector2(col_w, 0)), v)
	var note: String = String(v.get("unfed_note", ""))
	if note != "" and v["X"] != null:
		text(Rect2(Vector2(area.position.x, y + _pair_height(v) - Kit.bold().get_height(fpx(9))), Vector2(area.size.x, 0)),
			note, fpx(9), Kit.GOLD, true, 1, Kit.bold())


## One side of the pair: bars (38 px, margin-right 10), trigrams, name.
func _figure(f: Variant, who: String, color: Color, col: Rect2, v: Dictionary) -> void:
	var bx: float = col.get_center().x - (px(38) + px(10)) / 2.0
	var bits: Variant = null if f == null else int((f as Dictionary)["bits"])
	var moving: int = 0 if f == null else int((f as Dictionary)["moving"])
	_bars(Vector2(bx, col.position.y), bits, moving, color, false, who)
	var y: float = col.position.y + _bars_h(false) + px(3)
	var nfs: int = fpx(9)
	if f != null:
		var fd: Dictionary = f
		var tfs: int = fpx(10)
		for t in [[fd["upper"], 4], [fd["lower"], 1]]:
			var key: String = String(t[0])
			var s: String = "%s %s" % [_tri(key), _tri_name(key)]
			var r: Rect2 = label(Vector2(col.get_center().x, y + Kit.sans().get_ascent(tfs)), s, tfs, color, true, Kit.sans())
			hit(r, {"do": "tri", "name": _tri_name(key), "lines": "%d %d %d" % [int(t[1]), int(t[1]) + 1, int(t[1]) + 2]})
			y += Kit.sans().get_height(tfs) + px(3)
		var name: String = "#%d %s" % [int(fd["number"]), fd["name"]]
		var nr: Rect2 = text(Rect2(Vector2(col.position.x - px(8), y), Vector2(col.size.x + px(16), 0)), name, nfs, Kit.INK, true, 1, Kit.bold())
		hit(nr, {"do": "kw", "who": who})
	else:
		var nr2: Rect2 = text(Rect2(Vector2(col.position.x, y), Vector2(col.size.x, 0)), "—", nfs, Kit.MUTED, true, 1, Kit.bold())
		hit(nr2, {"do": "kw", "who": who})


func _tri(k: String) -> String:
	var m: Dictionary = {"111": "☰", "110": "☱", "101": "☲", "100": "☳", "011": "☴", "010": "☵", "001": "☶", "000": "☷"}
	return String(m.get(k, ""))


func _tri_name(k: String) -> String:
	var m: Dictionary = {"111": "Qian", "110": "Dui", "101": "Li", "100": "Zhen", "011": "Xun", "010": "Kan", "001": "Gen", "000": "Kun"}
	return String(m.get(k, ""))


func _nbrs_height() -> float:
	return 2.0 * (_bars_h(true) + px(2) + Kit.bold().get_height(fpx(9))) + px(6)


## .ich-nbrs: 3 columns, gap 6 x 10; each cell small bars + "{need} #n".
func _nbrs(v: Dictionary, area: Rect2, y: float) -> void:
	var nbs: Array = v["neighbours"]
	var cell_w: float = minf(px(72), (area.size.x - 2.0 * px(10)) / 3.0)
	var cell_h: float = _bars_h(true) + px(2) + Kit.bold().get_height(fpx(9))
	var x0: float = area.get_center().x - (3.0 * cell_w + 2.0 * px(10)) / 2.0
	for i in range(nbs.size()):
		var nb: Dictionary = nbs[i]
		var cx: float = x0 + (i % 3) * (cell_w + px(10))
		var cy: float = y + floorf(i / 3.0) * (cell_h + px(6))
		var present: bool = nb.has("bits")
		_bars(Vector2(cx + cell_w / 2.0 - px(11), cy), nb["bits"] if present else null, 0, Kit.EMERALD, true, "")
		var name: String = "%s #%d" % [nb["need"], int(nb["number"])] if present else "%s —" % nb["need"]
		text(Rect2(Vector2(cx, cy + _bars_h(true) + px(2)), Vector2(cell_w, 0)), name, fpx(9), Kit.INK if present else Kit.MUTED, true, 1, Kit.bold())
		hit(Rect2(Vector2(cx, cy), Vector2(cell_w, cell_h)), {"do": "nbr", "need": nb["need"], "line": int(nb["line"])})


## time: the journal's receipts, newest first -- act → need, applied or not.
func _time(v: Dictionary, area: Rect2, y: float) -> void:
	for row in v["history"]:
		var r: Dictionary = row
		var t: String = "%s → %s%s" % [r.get("act", ""), r.get("need", ""), " ✓" if r.get("applied", false) else ""]
		var rr: Rect2 = text(Rect2(Vector2(area.position.x + px(4), y), Vector2(area.size.x - px(8), 0)), t, fpx(9),
			Kit.EMERALD if r.get("applied", false) else Kit.INK, true, 1, Kit.bold())
		hit(Rect2(Vector2(area.position.x, y), Vector2(area.size.x, px(24))), {"do": "receipt", "row": r})
		y += px(26)
