extends "res://ui/face.gd"
## (gd2) THE SENSE CARD (scripts/integration/model/sense.gd view): one component for
## 03 Teach and 04 Learn, drawn over the scene (not through the cube: it is not a face
## and is not masked to the disc), its panel centred on the disc, the scene's width
## less a 16 dp gutter each side. The scene hands every tap to it while it is open;
## a tap outside the panel closes it (cube_view tap). Every mark is a reading or a
## handle, no pictogram:
##   header     the sense's name, its status (live / off / no sensor / allow: a handle),
##              the live trace and the value in its unit
##   SKILLS k/6 one row per saved skill of this sense, two lines: its name and how well
##              Hexy knows it (a bar of 5: the fly's last score when it saw it);
##              "seen n×" (the times Hexy recognised it), the yes k/5 to its trigger,
##              mine / from <peer>; on the right "→" and its THEN chip, the trigger
##              it is bound to (a handle: a tap binds the next one, trigger.gd
##              ORDER; "nothing" when none), or "not watched" for a skill Hexy
##              cannot watch for. The row's left is a handle (it is picked); the
##              picked one's button [do] (gd3: no [share]: no share act exists)
##   NEW SKILL  the examples caught of the needed (filled / hollow dots), what to do,
##              the caught examples drawn; [name it] [discard] once caught; [allow]
##   TEACH      the practice streak: <skill> · day r/k -> habit, and the step in practice
## A section title is a handle: it becomes the focus. The focus (Learn: NEW SKILL,
## Teach: TEACH) is marked; when the panel does not fit the scene, only the focus is
## open and the others show their title line.
## Prints "hexy drawn: card <sense> <section>" when the sense or the focus drawn changes.

const GUTTER: float = 16.0
const PAD: float = 12.0
const ROW: float = 28.0
const TITLE_ROW: float = 34.0
const TRACE_H: float = 40.0
const BUTTON_H: float = 40.0
const BUTTON_W: float = 88.0
const BUTTON_GAP: float = 10.0
## (gd3) a skill row: two lines, its then chip on the right.
const SKILL_ROW: float = 48.0
const CHIP_H: float = 36.0
const RADIUS: float = 12.0
## Opaque: the cells under it are not handles while it is open, so they are not seen either.
const PANEL_FILL: Color = Style.GROUND
const RIM: Color = Color(Style.LINE, 0.85)
const FOCUS: Color = Style.AMBER

## The panel drawn now (this control's px); empty when none.
var panel: Rect2 = Rect2()
## The panel's top stays under this (the screen's name over the disc) while it fits.
var top_min: float = 0.0
var _told: String = ""


func _init() -> void:
	super()
	visible = false


## The card laid out for `v` (sense.gd view; {} hides it) in this control's size.
func show_card(v: Dictionary, unit: float) -> void:
	visible = not v.is_empty()
	show_view(v, unit)


## Inside the panel (a tap there is the card's, never the scene's).
func on_panel(p: Vector2) -> bool:
	return visible and panel.has_point(p)


func build(v: Dictionary) -> void:
	panel = Rect2()
	if v.is_empty():
		return
	var w: float = maxf(0.0, size.x - 2.0 * GUTTER * u)
	var max_h: float = maxf(0.0, size.y - GUTTER * u)
	var focus: String = String(v.get("focus", "new"))
	var sections: Array = ["skills", "new"]
	if not (v.get("teach", {}) as Dictionary).is_empty():
		sections.append("teach")
	if not sections.has(focus):
		# (gd3, gd2 check D7) Teach's focus without a streak to show: SKILLS is the open section
		focus = "skills"
	var header_h: float = (PAD + ROW + TRACE_H + PAD) * u
	var full: float = header_h + PAD * u
	for s in sections:
		full += TITLE_ROW * u + _body_h(v, String(s))
	var open_all: bool = full <= max_h
	var h: float = header_h + PAD * u
	for s in sections:
		h += TITLE_ROW * u + (_body_h(v, String(s)) if open_all or String(s) == focus else 0.0)
	h = minf(h, max_h)
	var top: float = clampf(size.y / 2.0 - h / 2.0, minf(top_min, maxf(0.0, size.y - h)), maxf(0.0, size.y - h))
	panel = Rect2(GUTTER * u, top, w, h)
	box(panel, PANEL_FILL, RIM, Style.LINE_W * u, RADIUS * u)
	var x0: float = panel.position.x + PAD * u
	var iw: float = w - 2.0 * PAD * u
	var y: float = _header(v, x0, panel.position.y + PAD * u, iw)
	for s in sections:
		var open: bool = open_all or String(s) == focus
		line(Vector2(panel.position.x, y), Vector2(panel.end.x, y), Color(Style.DIM, 0.6), Style.HAIR * u)
		y = _title(v, String(s), x0, y, iw, String(s) == focus)
		if open:
			y = _body(v, String(s), x0, y, iw)
	var told: String = "%s %s" % [String(v.get("input", "")), focus]
	if told != _told:
		_told = told
		print("hexy drawn: card %s" % told)


# --- the header --------------------------------------------------------------------------------

func _header(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var fs: int = Style.type_px(Style.BODY, u)
	var sfs: int = Style.type_px(Style.SMALL, u)
	text(Rect2(x0, y + (ROW * u - float(fs) * 1.3) / 2.0, iw * 0.5, float(fs) * 1.4), String(v.get("title", "")), fs, Kit.INK, false, 1, Kit.bold())
	var st: String = String(v.get("status", ""))
	var sw: float = Kit.width_of(st, sfs) + 18.0 * u
	var sr: Rect2 = Rect2(x0 + iw - sw, y, sw, ROW * u)
	var dot: Vector2 = Vector2(sr.position.x + 5.0 * u, sr.get_center().y)
	match st:
		"live":
			circle(dot, 4.0 * u, Style.LINE, true)
		"allow":
			circle(dot, 4.0 * u, FOCUS, false, Style.STRUT * u)
			box(sr.grow(2.0 * u), Style.NONE, FOCUS, Style.LINE_W * u, ROW * u / 2.0)
			hit(sr, {"do": "sense_allow"})
		"no sensor":
			circle(dot, 4.0 * u, Style.DIM, false, Style.LINE_W * u, 2.0 * u, 2.0 * u)
		_:
			circle(dot, 4.0 * u, Style.DIM, false, Style.LINE_W * u)
	text(Rect2(sr.position.x + 14.0 * u, sr.get_center().y - float(sfs) * 0.7, sw - 14.0 * u, float(sfs) * 1.4), st, sfs, FOCUS if st == "allow" else Kit.MUTED if st != "live" else Kit.INK)
	y += ROW * u
	var value: String = String(v.get("value", ""))
	var vw: float = (Kit.width_of(value, fs) + 8.0 * u) if value != "" else 0.0
	_trace(v.get("trace", []), Rect2(x0, y + 4.0 * u, iw - vw, TRACE_H * u - 8.0 * u), Kit.ACCENT)
	if value != "":
		text(Rect2(x0 + iw - vw + 8.0 * u, y + (TRACE_H * u - float(fs) * 1.3) / 2.0, vw, float(fs) * 1.4), value, fs, Kit.INK)
	return y + TRACE_H * u + PAD * u


## A trace of levels 0..1 across `r` (a null is a gap); flat at the foot when quiet.
func _trace(vals: Array, r: Rect2, color: Color) -> void:
	line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.end.y), Color(Style.DIM, 0.5), Style.HAIR * u)
	var pts: PackedVector2Array = PackedVector2Array()
	var n: int = vals.size()
	for i in range(n):
		var val: Variant = vals[i]
		if val == null:
			if pts.size() >= 2:
				polyline(pts, color, Style.LINE_W * u)
			pts = PackedVector2Array()
			continue
		var x: float = r.position.x + r.size.x * float(i) / float(maxi(1, n - 1))
		pts.append(Vector2(x, r.end.y - r.size.y * clampf(float(val), 0.0, 1.0)))
	if pts.size() >= 2:
		polyline(pts, color, Style.LINE_W * u)


# --- the sections ------------------------------------------------------------------------------

func _title(v: Dictionary, s: String, x0: float, y: float, iw: float, focused: bool) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var words: String = ""
	match s:
		"skills":
			words = "SKILLS  %d/%d" % [(v.get("skills", []) as Array).size(), int(v.get("slots", 6))]
		"new":
			words = "NEW SKILL"
		"teach":
			words = "TEACH  " + _teach_words(v.get("teach", {}))
	var r: Rect2 = Rect2(x0, y, iw, TITLE_ROW * u)
	if focused:
		line(Vector2(x0 - PAD * u + 2.0 * u, y + 6.0 * u), Vector2(x0 - PAD * u + 2.0 * u, y + TITLE_ROW * u - 6.0 * u), FOCUS, Style.STRUT * u)
	text(Rect2(x0, r.get_center().y - float(sfs) * 0.7, iw * (0.45 if s == "new" else 1.0), float(sfs) * 1.4), words, sfs, Kit.INK if focused else Kit.MUTED, false, 1, Kit.bold())
	if s == "new":
		_caught_dots(v.get("new", {}), Vector2(x0 + iw * 0.45, r.get_center().y), iw * 0.55)
	hit(r, {"do": "sense_section", "name": s})
	return y + TITLE_ROW * u


func _teach_words(t: Dictionary) -> String:
	if t.is_empty():
		return ""
	var head: String = String(t.get("skill", ""))
	var streak: String = ("habit · day %d" % int(t.run)) if bool(t.get("habit", false)) else "day %d/%d → habit" % [int(t.run), int(t.days)]
	return streak if head == "" else "%s · %s" % [head, streak]


func _body_h(v: Dictionary, s: String) -> float:
	match s:
		"skills":
			var n: int = (v.get("skills", []) as Array).size()
			return ((float(n) * SKILL_ROW if n > 0 else ROW) + (BUTTON_H + 8.0 if n > 0 else 0.0) + 6.0) * u
		"new":
			var nv: Dictionary = v.get("new", {})
			var buttons: bool = String(nv.get("phase", "")) in ["captured", "failed", "allow"]
			# (gd3) waiting: its words on their own line over the activity bar (never cut beside the dots)
			var bar: bool = String(nv.get("phase", "")) == "waiting" and nv.get("level") != null
			return (ROW + (ROW if bar else 0.0) + (ROW if not (nv.get("traces", []) as Array).is_empty() else 0.0) + (BUTTON_H + 8.0 if buttons else 0.0) + 6.0) * u
		"teach":
			var t: Dictionary = v.get("teach", {})
			return (ROW + 6.0) * u if int(t.get("steps", 0)) > 0 else 0.0
	return 0.0


func _body(v: Dictionary, s: String, x0: float, y: float, iw: float) -> float:
	match s:
		"skills":
			return _skills(v, x0, y, iw)
		"new":
			return _new(v.get("new", {}), x0, y, iw)
		"teach":
			var t: Dictionary = v.get("teach", {})
			if int(t.get("steps", 0)) > 0:
				var sfs: int = Style.type_px(Style.SMALL, u)
				var m: Variant = t.get("match")
				var words: String = "practising step %d/%d%s" % [int(t.step), int(t.steps), (" · match %.2f" % float(m)) if m != null else ""]
				text(Rect2(x0, y + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), words, sfs, Kit.INK)
				return y + (ROW + 6.0) * u
	return y


func _skills(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var rows: Array = v.get("skills", [])
	var sfs: int = Style.type_px(Style.SMALL, u)
	if rows.is_empty():
		text(Rect2(x0, y + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), "no skill of this sense yet", sfs, Kit.MUTED)
		return y + (ROW + 6.0) * u
	var rh: float = SKILL_ROW * u
	for i in range(rows.size()):
		var r: Dictionary = rows[i]
		var picked: bool = bool(r.get("picked", false))
		var t1: float = y + rh * 0.27 - float(sfs) * 0.7
		var t2: float = y + rh * 0.73 - float(sfs) * 0.7
		text(Rect2(x0, t1, iw * 0.3, float(sfs) * 1.4), String(r.get("name", "")), sfs, Kit.INK if picked else Kit.MUTED, false, 1, Kit.bold() if picked else null)
		# how well Hexy knows it: 5 segments, filled by the fly's last score when it saw it
		var seg: float = iw * 0.03
		for k in range(5):
			var sr: Rect2 = Rect2(x0 + iw * 0.31 + float(k) * seg * 1.3, y + rh * 0.27 - ROW * u * 0.2, seg, ROW * u * 0.4)
			box(sr, Style.LINE if k < int(r.get("well", 0)) else Style.NONE, Style.DIM, Style.HAIR * u)
		var from: String = String(r.get("from", ""))
		var who: String = "mine" if from == "" else "from " + from
		var watched: bool = String(r.get("watch", "")) == ""
		var sub: String = who
		if watched:
			sub = "seen %d× · %d/%d · %s" % [int(r.get("seen", 0)), mini(int(r.get("confirmed", 0)), CONFIRM_NEEDED), CONFIRM_NEEDED, who]
		elif int(r.get("examples", 0)) > 0:
			sub = "%d examples · %s" % [int(r.examples), who]
		# (gd4) a state skill says so, and "now" while its state holds
		if String(r.get("kind", "gesture")) == "state":
			sub = ("state now · " if bool(r.get("held", false)) else "state · ") + sub
		text(Rect2(x0, t2, iw * 0.58, float(sfs) * 1.4), sub, sfs, Kit.MUTED)
		hit(Rect2(x0, y, iw * 0.58, rh), {"do": "sense_pick", "i": i})
		if picked:
			line(Vector2(x0, y + rh - 2.0 * u), Vector2(x0 + iw * 0.3, y + rh - 2.0 * u), Style.LINE, Style.LINE_W * u)
		# THEN: "→" and the trigger chip (a handle), or why Hexy does not watch for it
		var cx: float = x0 + iw * 0.64
		if watched:
			text(Rect2(x0 + iw * 0.59, y + rh / 2.0 - float(sfs) * 0.7, iw * 0.05, float(sfs) * 1.4), "→", sfs, Kit.INK, true)
			var cr: Rect2 = Rect2(cx, y + (rh - CHIP_H * u) / 2.0, x0 + iw - cx, CHIP_H * u)
			var words: String = String(r.get("then_words", ""))
			var bound: bool = words != ""
			box(cr, Color(Style.AMBER, 0.14) if bound else Style.NONE, Style.AMBER if bound else Style.DIM, Style.LINE_W * u, CHIP_H * u / 2.0, 0.0 if bound else 3.0 * u, 3.0 * u)
			text(Rect2(cr.position.x, cr.get_center().y - float(sfs) * 0.7, cr.size.x, float(sfs) * 1.4), words if bound else "nothing", sfs, Kit.INK if bound else Kit.MUTED, true, 1, Kit.bold() if bound else null)
			hit(cr, {"do": "sense_then", "i": i})
		else:
			text(Rect2(cx, y + rh / 2.0 - float(sfs) * 0.7, x0 + iw - cx, float(sfs) * 1.4), "not watched", sfs, Kit.MUTED, true)
		y += rh
	var pick: int = int(v.get("pick", 0))
	if pick >= 0 and pick < rows.size():
		var row: Dictionary = rows[pick]
		if bool(row.get("available", true)):
			_button(Vector2(x0, y + 4.0 * u), "do", {"do": "sense_do", "i": pick})
		else:
			text(Rect2(x0, y + (BUTTON_H * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), String(row.get("why", "")), sfs, Kit.MUTED)
		y += (BUTTON_H + 8.0) * u
	return y + 6.0 * u


## (gd3) The yes a trigger asks before it fires directly (trigger.gd CONFIRM_NEEDED).
const CONFIRM_NEEDED: int = 5


func _caught_dots(nv: Dictionary, at: Vector2, _w: float) -> void:
	if not bool(nv.get("learns", false)) or String(nv.get("phase", "")) in ["allow", "cannot", "refused"]:
		return
	var n: int = int(nv.get("needed", 3))
	var k: int = int(nv.get("caught", 0))
	var r: float = 5.0 * u
	for i in range(n):
		var c: Vector2 = Vector2(at.x + r + float(i) * r * 3.2, at.y)
		circle(c, r, Style.AMBER if i < k else Style.DIM, i < k, Style.LINE_W * u)
		if i == k and bool(nv.get("moving", false)):
			circle(c, r + 3.0 * u, Style.AMBER, false, Style.HAIR * u)
	# (gd3) the dots alone here: the words are the body's first line, whole (they were cut beside the dots)


func _new(nv: Dictionary, x0: float, y: float, iw: float) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var phase: String = String(nv.get("phase", ""))
	var words: String = String(nv.get("text", ""))
	if phase == "waiting":
		# (gd3) what to do, whole on its own line; under it the live activity the gate reads: a bar, the onset mark on it
		text(Rect2(x0, y + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), words, sfs, Kit.INK)
		var lv: Variant = nv.get("level")
		if lv != null:
			y += ROW * u
			var br: Rect2 = Rect2(x0, y + ROW * u * 0.4, iw, ROW * u * 0.2)
			box(br, Style.NONE, Style.DIM, Style.HAIR * u)
			box(Rect2(br.position, Vector2(br.size.x * clampf(float(lv), 0.0, 1.0), br.size.y)), Style.LINE, Style.NONE)
			line(Vector2(br.position.x + br.size.x * 0.12, br.position.y - 3.0 * u), Vector2(br.position.x + br.size.x * 0.12, br.end.y + 3.0 * u), Style.AMBER, Style.LINE_W * u)
	else:
		text(Rect2(x0, y + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), words, sfs, Kit.INK if phase in ["captured", "saving"] else Kit.MUTED)
	y += ROW * u
	var traces: Array = nv.get("traces", [])
	if not traces.is_empty():
		var n: int = maxi(1, int(nv.get("needed", 3)))
		var tw: float = (iw - float(n - 1) * 8.0 * u) / float(n)
		for i in range(traces.size()):
			_trace(traces[i], Rect2(x0 + float(i) * (tw + 8.0 * u), y + 3.0 * u, tw, ROW * u - 6.0 * u), Style.AMBER)
		y += ROW * u
	if phase in ["captured", "failed"]:
		var bx: float = _button(Vector2(x0, y + 4.0 * u), "name it", {"do": "sense_name"})
		_button(Vector2(bx, y + 4.0 * u), "discard", {"do": "sense_discard"})
		y += (BUTTON_H + 8.0) * u
	elif phase == "allow":
		_button(Vector2(x0, y + 4.0 * u), "allow", {"do": "sense_allow"})
		y += (BUTTON_H + 8.0) * u
	return y + 6.0 * u


## A button (a rounded rect, its word) at `at`; returns the x after it.
func _button(at: Vector2, word: String, action: Dictionary) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var bw: float = maxf(BUTTON_W * u, Kit.width_of(word, sfs, Kit.bold()) + 28.0 * u)
	var r: Rect2 = Rect2(at, Vector2(bw, BUTTON_H * u))
	box(r, Color(Style.LINE, 0.12), Style.LINE, Style.LINE_W * u, BUTTON_H * u / 2.0)
	text(Rect2(r.position.x, r.get_center().y - float(sfs) * 0.7, r.size.x, float(sfs) * 1.4), word, sfs, Kit.INK, true, 1, Kit.bold())
	hit(r, action)
	return r.end.x + BUTTON_GAP * u
