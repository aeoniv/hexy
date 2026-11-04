extends "res://ui/face.gd"
## (gd2) THE SENSE CARD (scripts/integration/model/sense.gd view): one component for
## 03 Teach and 04 Learn, drawn over the scene (not through the cube: it is not a face
## and is not masked to the disc), its panel centred on the disc, the scene's width
## less a 16 dp gutter each side. The scene hands every tap to it while it is open;
## a tap outside the panel closes it (cube_view tap).
## (gd5, owner on build 687: "very difficult to grasp what it needs to do, the interface
## is very complicated, and the controls over simplified") ONE WHEN -> THEN RULE
## BUILDER, top to bottom; every mark a reading or a handle, no pictogram:
##   header    the sense's name and status (allow: a handle); its live number in its
##             unit, big, beside its trace
##   1 WHEN    the change's name (a handle: the chat's field names it) and the tries
##             accepted of 3 as dots
##   2 SHOW IT [Do it now] (a handle: one try armed); while armed the seconds left;
##             each try: "362 → 40 lx" and a check, or its why
##   3 THEN    the six actions as chips, one picked (a handle each)
##   rule      "cover → go quiet": what saves once 3 tries and an action are in
##   rules     this sense's rules: "name → action", [on] / [off] (a handle), [forget]
##             (Learn) or [practise] (Teach); (gd6) on Teach one line under each rule,
##             its daily coach: "day k/3" or "habit" (gold)
##   [close]
## When the panel does not fit the scene, the tries keep only the last one and the
## rules list keeps the rows that fit (the newest first).
## Prints "hexy drawn: card <sense> <phase>" when the sense or the SHOW IT phase drawn changes.

const GUTTER: float = 16.0
const PAD: float = 12.0
const ROW: float = 28.0
const LABEL_ROW: float = 20.0
const VALUE_ROW: float = 36.0
## The WHEN label's column, left of the name.
const LABEL_W: float = 64.0
const TRACE_H: float = 40.0
const BUTTON_H: float = 48.0
const BUTTON_W: float = 88.0
const BUTTON_GAP: float = 10.0
const CHIP_H: float = 40.0
const CHIP_GAP: float = 8.0
const RULE_ROW: float = 48.0
## (gd6) A rule's row on Teach: its coach line under the two.
const RULE_ROW_COACH: float = 66.0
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
var _line_told: String = ""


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


# --- the plan: how tall each part is -----------------------------------------------------------

func _header_h() -> float:
	return (PAD + CHIP_H + VALUE_ROW + 8.0) * u


func _when_h() -> float:
	return (8.0 + CHIP_H + 8.0) * u


func _show_h(v: Dictionary, tries_n: int) -> float:
	var sh: Dictionary = v.get("show", {})
	var button: bool = String(sh.get("phase", "")) in ["ready", "armed", "allow"]
	var chips: float = float(_chip_rows(sh.get("chips", []) as Array)) * (CHIP_H + CHIP_GAP)
	return (4.0 + LABEL_ROW + (BUTTON_H + 6.0 if button else 0.0) + chips + ROW + float(tries_n) * ROW + 6.0) * u


## (build 748) The social rows' height: the reading row (loc, clock), the WHO label and chips.
func _social_h(v: Dictionary) -> float:
	var s: Dictionary = v.get("social", {})
	var reading: float = (8.0 + CHIP_H + 8.0) if String(s.get("reading", "")) != "" else 0.0
	return (reading + 4.0 + LABEL_ROW + float(_chip_rows(s.get("chips", []) as Array)) * (CHIP_H + CHIP_GAP) + 6.0) * u


## (build 748) WHEN / WHERE: the card's own sense as a reading ("10:04 ±15 min", "here ·
## 50 m"), no handle; WHO: one chip per Hexy near, the group, any Hexy (the picked one lit).
func _social(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var s: Dictionary = v.get("social", {})
	var sfs: int = Style.type_px(Style.SMALL, u)
	var fs: int = Style.type_px(Style.BODY, u)
	var reading: String = String(s.get("reading", ""))
	if reading != "":
		y = _rule_line_sep(y)
		y += 8.0 * u
		text(Rect2(x0, y + CHIP_H * u / 2.0 - float(sfs) * 0.7, LABEL_W * u, float(sfs) * 1.4), String(s.get("label", "")), sfs, Kit.MUTED, false, 1, Kit.bold())
		text(Rect2(x0 + LABEL_W * u, y + CHIP_H * u / 2.0 - float(fs) * 0.7, iw - LABEL_W * u, float(fs) * 1.4), reading, fs, Kit.INK, false, 1, Kit.bold())
		y += (CHIP_H + 8.0) * u
	y = _rule_line_sep(y)
	y = _label(x0, y + 4.0 * u, iw, "WHO")
	var chips: Array = s.get("chips", [])
	var cw: float = (iw - float(SOCIAL_COLS - 1) * CHIP_GAP * u) / float(SOCIAL_COLS)
	for i in range(chips.size()):
		var ch: Dictionary = chips[i]
		var r: Rect2 = Rect2(x0 + float(i % SOCIAL_COLS) * (cw + CHIP_GAP * u), y + float(i / SOCIAL_COLS) * (CHIP_H + CHIP_GAP) * u, cw, CHIP_H * u)
		var lit: bool = bool(ch.get("lit", false))
		box(r, Color(FOCUS, 0.22) if lit else Style.NONE, FOCUS if lit else Style.DIM, (Style.STRUT if lit else Style.LINE_W) * u, CHIP_H * u / 2.0)
		text(Rect2(r.position.x, r.get_center().y - float(sfs) * 0.7, r.size.x, float(sfs) * 1.4), String(ch.get("label", "")), sfs, Kit.INK if lit else Kit.MUTED, true, 1, Kit.bold() if lit else null)
		hit(r, ch.get("action", {}))
	y += float(_chip_rows(chips)) * (CHIP_H + CHIP_GAP) * u
	return y + 6.0 * u


## (gd6, build 736) the social card's WHO / WHERE / WHEN chips: three to a row.
const SOCIAL_COLS: int = 3
func _chip_rows(chips: Array) -> int:
	return ceili(float(chips.size()) / float(SOCIAL_COLS))


func _then_h() -> float:
	return (4.0 + LABEL_ROW + CHIP_H + 4.0) * u


func _rule_h() -> float:
	return (2.0 * ROW + 6.0) * u


func _rules_h(n: int, teach: bool) -> float:
	if n == 0:
		return 0.0
	return (4.0 + LABEL_ROW + float(n) * (RULE_ROW_COACH if teach else RULE_ROW) + 6.0) * u


func _close_h() -> float:
	return PAD * u


func build(v: Dictionary) -> void:
	panel = Rect2()
	if v.is_empty():
		return
	var w: float = maxf(0.0, size.x - 2.0 * GUTTER * u)
	var max_h: float = maxf(0.0, size.y - GUTTER * u)
	var tries: Array = v.get("tries", [])
	var rules: Array = v.get("rules", [])
	var teach: bool = String(v.get("teach", "")) != ""
	var learns: bool = String((v.get("show", {}) as Dictionary).get("phase", "cannot")) != "cannot"
	var fixed: float = _header_h() + _close_h()
	# (gd6, build 748: "save now" beside the Hexy chips "looks badly designed") the social card
	# reads as one sentence, three rows: WHEN / WHERE (a reading), WHO (chips), THEN (chips)
	var social: bool = v.get("social") is Dictionary
	if social:
		fixed += _social_h(v) + _then_h() + _rule_h()
	elif learns:
		fixed += _when_h() + _then_h() + _rule_h()
	# the tries all (or only the last), the rules that fit
	var tries_n: int = tries.size()
	var rules_n: int = rules.size()
	var show_h: Callable = func(n: int) -> float: return 0.0 if social else _show_h(v, n)
	var h: float = fixed + show_h.call(tries_n) + _rules_h(rules_n, teach)
	if h > max_h and tries_n > 1:
		tries_n = 1
		h = fixed + show_h.call(tries_n) + _rules_h(rules_n, teach)
	while h > max_h and rules_n > 0:
		rules_n -= 1
		h = fixed + show_h.call(tries_n) + _rules_h(rules_n, teach)
	h = minf(h, max_h)
	var top: float = clampf(size.y / 2.0 - h / 2.0, minf(top_min, maxf(0.0, size.y - h)), maxf(0.0, size.y - h))
	panel = Rect2(GUTTER * u, top, w, h)
	box(panel, PANEL_FILL, RIM, Style.LINE_W * u, RADIUS * u)
	var x0: float = panel.position.x + PAD * u
	var iw: float = w - 2.0 * PAD * u
	var y: float = _header(v, x0, panel.position.y + PAD * u, iw)
	# (build 761) the rows in one order on every card: WHEN, THEN, the sense's own rows,
	# TRIES; the line under them says the whole skill in words
	if social:
		y = _social(v, x0, y, iw)
		y = _rule_line_sep(y)
		y = _then(v, x0, y, iw)
	else:
		if learns:
			y = _rule_line_sep(y)
			y = _when(v, x0, y, iw)
			y = _rule_line_sep(y)
			y = _then(v, x0, y, iw)
		y = _rule_line_sep(y)
		y = _show(v, x0, y, iw, tries.slice(tries.size() - tries_n))
	if learns or social:
		y = _rule_line_sep(y)
		y = _rule(v, x0, y, iw)
	if rules_n > 0:
		y = _rule_line_sep(y)
		# the rows that fit, from the page the person turned to (rule_page: the next rows)
		var start: int = (int(v.get("page", 0)) * rules_n) % maxi(1, rules.size())
		var shown: Array = []
		for k in range(rules_n):
			shown.append(rules[(start + k) % rules.size()])
		y = _rules(v, x0, y, iw, shown, teach, rules_n < rules.size())
	var told: String = "%s %s rows=%s then=%s" % [String(v.get("cell", v.get("input", ""))), String((v.get("show", {}) as Dictionary).get("phase", "")),
		",".join(PackedStringArray(v.get("rows", []) as Array)), String(v.get("then", ""))]
	if told != _told:
		_told = told
		print("hexy drawn: card %s" % told)
	if String(v.get("line", "")) != _line_told:
		_line_told = String(v.get("line", ""))
		print("hexy drawn: card_line %s" % _line_told)


func _rule_line_sep(y: float) -> float:
	line(Vector2(panel.position.x, y), Vector2(panel.end.x, y), Color(Style.DIM, 0.6), Style.HAIR * u)
	return y


# --- the header --------------------------------------------------------------------------------

func _header(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var fs: int = Style.type_px(Style.BODY, u)
	var sfs: int = Style.type_px(Style.SMALL, u)
	var title: String = String(v.get("title", ""))
	var tw: float = Kit.width_of(title, fs, Kit.bold()) + 4.0 * u
	var ry: float = y + CHIP_H * u / 2.0
	text(Rect2(x0, ry - float(fs) * 0.7, tw, float(fs) * 1.4), title, fs, Kit.INK, false, 1, Kit.bold())
	# the close handle on the right of the title row
	var cw: float = maxf(BUTTON_W * u, Kit.width_of("close", sfs) + 28.0 * u)
	var cr: Rect2 = Rect2(x0 + iw - cw, y, cw, CHIP_H * u)
	box(cr, Style.NONE, Style.DIM, Style.LINE_W * u, CHIP_H * u / 2.0)
	text(Rect2(cr.position.x, cr.get_center().y - float(sfs) * 0.7, cr.size.x, float(sfs) * 1.4), "close", sfs, Kit.MUTED, true)
	hit(cr, {"do": "sense_close"})
	var st: String = String(v.get("status", ""))
	var sw: float = Kit.width_of(st, sfs) + 18.0 * u
	var sr: Rect2 = Rect2(x0 + tw + 12.0 * u, y + (CHIP_H - ROW) * u / 2.0, sw, ROW * u)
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
	y += CHIP_H * u
	# the live number, big, and the trace beside it
	var big: int = Style.type_px(Style.BODY, u) * 2
	var value: String = String(v.get("value", ""))
	var vw: float = minf(iw * 0.62, Kit.width_of(value, big, Kit.bold()) + 8.0 * u) if value != "" else 0.0
	if value != "":
		text(Rect2(x0, y + (VALUE_ROW * u - float(big) * 1.3) / 2.0, vw, float(big) * 1.4), value, big, Kit.INK, false, 1, Kit.bold())
	# a second reading (the light card's near), small, beside the number
	var v2: String = String(v.get("value2", ""))
	if v2 != "":
		var w2: float = Kit.width_of(v2, sfs) + 12.0 * u
		text(Rect2(x0 + vw + 4.0 * u, y + (VALUE_ROW * u - float(sfs) * 1.3) / 2.0, w2, float(sfs) * 1.4), v2, sfs, Kit.INK)
		vw += w2
	_trace(v.get("trace", []), Rect2(x0 + vw + 8.0 * u, y + 4.0 * u, maxf(0.0, iw - vw - 8.0 * u), VALUE_ROW * u - 8.0 * u), Kit.ACCENT)
	return y + (VALUE_ROW + 8.0) * u


## A trace of levels 0..1 across `r` (a null is a gap); flat at the foot when quiet.
func _trace(vals: Array, r: Rect2, color: Color) -> void:
	if r.size.x <= 2.0:
		return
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


func _label(x0: float, y: float, iw: float, words: String, color: Color = Kit.MUTED) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	text(Rect2(x0, y + (LABEL_ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), words, sfs, color, false, 1, Kit.bold())
	return y + LABEL_ROW * u


# --- 1 WHEN ------------------------------------------------------------------------------------

func _when(v: Dictionary, x0: float, y: float, iw: float) -> float:
	y += 8.0 * u
	var sfs: int = Style.type_px(Style.SMALL, u)
	text(Rect2(x0, y + CHIP_H * u / 2.0 - float(sfs) * 0.7, LABEL_W * u, float(sfs) * 1.4), "WHEN", sfs, Kit.MUTED, false, 1, Kit.bold())
	var fs: int = Style.type_px(Style.BODY, u)
	var dots: Array = v.get("dots", [])
	var dr: float = 6.0 * u
	var dots_w: float = float(dots.size()) * dr * 3.4
	var nx: float = x0 + LABEL_W * u
	var nr: Rect2 = Rect2(nx, y, x0 + iw - nx - dots_w - 8.0 * u, CHIP_H * u)
	var naming: bool = bool(v.get("naming", false))
	box(nr, Color(Style.LINE, 0.08), FOCUS if naming else Style.DIM, Style.LINE_W * u, CHIP_H * u / 2.0)
	text(Rect2(nr.position.x + 14.0 * u, nr.get_center().y - float(fs) * 0.7, nr.size.x - 28.0 * u, float(fs) * 1.4), String(v.get("when", "")), fs, Kit.INK, false, 1, Kit.bold())
	if int(v.get("face", 4)) == 4:
		hit(nr, {"do": "rule_name"})  # the chat's field names it (04's name card); on 03 a reading
	for i in range(dots.size()):
		var c: Vector2 = Vector2(x0 + iw - dots_w + dr + float(i) * dr * 3.4, y + CHIP_H * u / 2.0)
		circle(c, dr, FOCUS if bool(dots[i]) else Style.DIM, bool(dots[i]), Style.LINE_W * u)
	return y + (CHIP_H + 8.0) * u


# --- 2 SHOW IT ---------------------------------------------------------------------------------

func _show(v: Dictionary, x0: float, y: float, iw: float, tries: Array) -> float:
	var sh: Dictionary = v.get("show", {})
	var phase: String = String(sh.get("phase", ""))
	var sfs: int = Style.type_px(Style.SMALL, u)
	var waits: String = _waits(v)
	y = _label(x0, y + 4.0 * u, iw, "TRIES" if waits == "" else "TRIES · " + waits)
	match phase:
		"ready":
			_button(Rect2(x0, y, iw, BUTTON_H * u), "Do it now", {"do": "rule_try"}, true)
			y += (BUTTON_H + 6.0) * u
		"armed":
			# armed: the seconds left; no handle (the try is open)
			var br: Rect2 = Rect2(x0, y, iw, BUTTON_H * u)
			box(br, Color(FOCUS, 0.14), FOCUS, Style.STRUT * u, BUTTON_H * u / 2.0)
			var fs: int = Style.type_px(Style.BODY, u)
			text(Rect2(br.position.x, br.get_center().y - float(fs) * 0.7, br.size.x, float(fs) * 1.4), "watching · %d s" % ceili(float(sh.get("armed_s", 0.0))), fs, Kit.INK, true, 1, Kit.bold())
			y += (BUTTON_H + 6.0) * u
		"allow":
			_button(Rect2(x0, y, iw, BUTTON_H * u), "allow", {"do": "sense_allow"}, true)
			y += (BUTTON_H + 6.0) * u
		"social":
			# (gd6, build 736: the WHO chips were in the chat, not on the card) each a handle
			# here, the one picked lit
			var chips: Array = sh.get("chips", [])
			var cw: float = (iw - float(SOCIAL_COLS - 1) * CHIP_GAP * u) / float(SOCIAL_COLS)
			var cfs: int = Style.type_px(Style.SMALL, u)
			for i in range(chips.size()):
				var ch: Dictionary = chips[i]
				var r: Rect2 = Rect2(x0 + float(i % SOCIAL_COLS) * (cw + CHIP_GAP * u), y + float(i / SOCIAL_COLS) * (CHIP_H + CHIP_GAP) * u, cw, CHIP_H * u)
				var lit: bool = bool(ch.get("lit", false))
				box(r, Color(FOCUS, 0.22) if lit else Style.NONE, FOCUS if lit else Style.DIM, (Style.STRUT if lit else Style.LINE_W) * u, CHIP_H * u / 2.0)
				text(Rect2(r.position.x, r.get_center().y - float(cfs) * 0.7, r.size.x, float(cfs) * 1.4), String(ch.get("label", "")), cfs, Kit.INK if lit else Kit.MUTED, true, 1, Kit.bold() if lit else null)
				hit(r, ch.get("action", {}))
			y += float(_chip_rows(chips)) * (CHIP_H + CHIP_GAP) * u
	text(Rect2(x0, y + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), String(sh.get("text", "")), sfs, Kit.INK if phase in ["ready", "armed"] else Kit.MUTED)
	y += ROW * u
	for t in tries:
		y = _try_row(t as Dictionary, x0, y, iw)
	return y + 6.0 * u


## One try: its number, "362 → 40 lx", and a check (accepted) or its why.
func _try_row(t: Dictionary, x0: float, y: float, iw: float) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var ok: bool = bool(t.get("ok", false))
	var cy: float = y + ROW * u / 2.0
	text(Rect2(x0, cy - float(sfs) * 0.7, 24.0 * u, float(sfs) * 1.4), "%d" % int(t.get("n", 0)), sfs, Kit.MUTED)
	var words: String = String(t.get("words", ""))
	var ww: float = iw * 0.5
	text(Rect2(x0 + 24.0 * u, cy - float(sfs) * 0.7, ww, float(sfs) * 1.4), words, sfs, Kit.INK if ok else Kit.MUTED, false, 1, Kit.bold() if ok else null)
	var rx: float = x0 + 24.0 * u + ww + 8.0 * u
	if ok:
		var k: float = 6.0 * u
		polyline(PackedVector2Array([Vector2(rx, cy), Vector2(rx + k * 0.8, cy + k * 0.8), Vector2(rx + k * 2.2, cy - k)]), FOCUS, Style.STRUT * u)
	else:
		text(Rect2(rx, cy - float(sfs) * 0.7, x0 + iw - rx, float(sfs) * 1.4), String(t.get("why", "")), sfs, Kit.MUTED)
	return y + ROW * u


# --- 3 THEN ------------------------------------------------------------------------------------

func _then(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var next: bool = bool(v.get("then_next", false))
	var then_w: String = "THEN"
	y = _label(x0, y + 4.0 * u, iw, then_w + " · pick what it does" if next else then_w, FOCUS if next else Kit.MUTED)
	var acts: Array = v.get("actions", [])
	var cols: int = maxi(1, acts.size())
	var cw: float = (iw - float(cols - 1) * CHIP_GAP * u) / float(cols)
	var sfs: int = Style.type_px(Style.SMALL, u)
	for i in range(acts.size()):
		var a: Dictionary = acts[i]
		var r: Rect2 = Rect2(x0 + float(i % cols) * (cw + CHIP_GAP * u), y + float(i / cols) * (CHIP_H + CHIP_GAP) * u, cw, CHIP_H * u)
		var picked: bool = bool(a.get("picked", false))
		# (gd5) after the third try the chips are the next step: amber, bright
		box(r, Color(FOCUS, 0.22) if picked else (Color(FOCUS, 0.08) if next else Style.NONE), FOCUS if picked or next else Style.DIM, (Style.STRUT if picked or next else Style.LINE_W) * u, CHIP_H * u / 2.0)
		text(Rect2(r.position.x, r.get_center().y - float(sfs) * 0.7, r.size.x, float(sfs) * 1.4), String(a.get("label", "")), sfs, Kit.INK if picked or next else Kit.MUTED, true, 1, Kit.bold() if picked or next else null)
		hit(r, {"do": "rule_then", "key": String(a.get("key", ""))})
	return y + (CHIP_H + 4.0) * u


## (build 761) The rule being made, whole, in words ("When you cover the top of the phone,
## Hexy says hi."), on up to two lines, never cut. What it waits for is on the TRIES label.
func _rule(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	if v.get("social") is Dictionary:
		# a social rule has no TRIES row: what it saved (or how to save it) under the line
		text(Rect2(x0, y + 4.0 * u, iw, ROW * u), String(v.get("line", "")), sfs, Kit.INK, false, 1, Kit.bold())
		text(Rect2(x0, y + ROW * u + (ROW * u - float(sfs) * 1.3) / 2.0, iw, float(sfs) * 1.4), _waits(v), sfs, Kit.MUTED)
	else:
		text(Rect2(x0, y + 4.0 * u, iw, 2.0 * ROW * u), String(v.get("line", "")), sfs, Kit.INK, false, 2, Kit.bold())
	return y + (2.0 * ROW + 6.0) * u


## What the rule waits for: "1/3", "no change seen, try again", "saving", "not saved: ..";
## a social rule: what it saved or how to save it.
func _waits(v: Dictionary) -> String:
	var r: Dictionary = v.get("rule", {})
	if r.has("social_words"):
		return String(r.get("social_left", "")) if String(r.get("social_left", "")) != "" else String(r.social_words)
	if bool(r.get("saving", false)):
		return "saving"
	if String(v.get("saved_why", "")) != "":
		return "not saved: " + String(v.saved_why)
	if String(r.get("last_why", "")) != "":
		return String(r.last_why)
	if not bool(r.get("ready", false)):
		return "%d/%d" % [int(v.get("accepted", 0)), int(v.get("needed", 3))]
	return ""


# --- the rules of this sense -------------------------------------------------------------------

func _rules(v: Dictionary, x0: float, y: float, iw: float, rows: Array, teach: bool, more: bool) -> float:
	var all: Array = v.get("rules", [])
	var ly: float = y + 4.0 * u
	y = _label(x0, ly, iw * 0.6, "RULES %d/%d" % [all.size(), int(v.get("slots", 6))])
	if more:
		# not all rows fit: "more" turns to the next ones
		var sfs0: int = Style.type_px(Style.SMALL, u)
		var mr: Rect2 = Rect2(x0 + iw - BUTTON_W * u, ly, BUTTON_W * u, LABEL_ROW * u)
		text(Rect2(mr.position.x, mr.get_center().y - float(sfs0) * 0.7, mr.size.x, float(sfs0) * 1.4), "more %d" % (all.size() - rows.size()), sfs0, Kit.INK, true, 1, Kit.bold())
		hit(mr, {"do": "rule_page"})
	var sfs: int = Style.type_px(Style.SMALL, u)
	var rh: float = (RULE_ROW_COACH if teach else RULE_ROW) * u
	var face: int = int(v.get("face", 4))
	for r in rows:
		var row: Dictionary = r
		var name: String = String(row.get("name", ""))
		var then_w: String = String(row.get("then_words", ""))
		var cy: float = y + RULE_ROW * u / 2.0
		var on: bool = bool(row.get("on", false))
		var words: String = "%s → %s" % [String(row.get("label", name)), then_w if then_w != "" else "nothing"]
		var sub: String = "seen %d× · %d/5" % [int(row.get("seen", 0)), mini(int(row.get("confirmed", 0)), 5)]
		if String(row.get("from", "")) != "":
			sub = "seen %d× · from %s" % [int(row.get("seen", 0)), String(row.from)]
		if bool(row.get("held", false)):
			sub = "now · " + sub
		var bw: float = maxf(BUTTON_W * u * 0.8, Kit.width_of("practise", sfs) + 24.0 * u)
		var lw: float = iw - 2.0 * bw - 2.0 * BUTTON_GAP * u
		text(Rect2(x0, cy - float(sfs) * 1.25, lw, float(sfs) * 1.4), words, sfs, Kit.INK if on else Kit.MUTED, false, 1, Kit.bold() if on else null)
		text(Rect2(x0, cy + float(sfs) * 0.05, lw, float(sfs) * 1.4), sub, sfs, Kit.MUTED)
		if teach:
			# (gd6 B) the rule's daily coach, under it: "day k/3", or "habit" in gold
			var cw: String = String(row.get("coach", ""))
			if cw == "":
				cw = "day 0/3"
			text(Rect2(x0, cy + float(sfs) * 1.35, lw, float(sfs) * 1.4), cw, sfs, FOCUS if bool(row.get("habit", false)) else Kit.INK, false, 1, Kit.bold())
		var tr: Rect2 = Rect2(x0 + lw + BUTTON_GAP * u, y + (RULE_ROW * u - CHIP_H * u) / 2.0, bw, CHIP_H * u)
		if bool(row.get("can", true)):
			box(tr, Color(FOCUS, 0.22) if on else Style.NONE, FOCUS if on else Style.DIM, (Style.STRUT if on else Style.LINE_W) * u, CHIP_H * u / 2.0)
			text(Rect2(tr.position.x, tr.get_center().y - float(sfs) * 0.7, tr.size.x, float(sfs) * 1.4), "on" if on else "off", sfs, Kit.INK if on else Kit.MUTED, true, 1, Kit.bold() if on else null)
			hit(tr, {"do": "rule_toggle", "name": name, "on": not on})
		else:
			text(Rect2(tr.position.x, tr.get_center().y - float(sfs) * 0.7, tr.size.x, float(sfs) * 1.4), "not watched", sfs, Kit.MUTED, true)
		var fr: Rect2 = Rect2(tr.end.x + BUTTON_GAP * u, tr.position.y, bw, CHIP_H * u)
		var word: String = "practise" if face == 3 else "forget"
		box(fr, Style.NONE, Style.DIM, Style.LINE_W * u, CHIP_H * u / 2.0)
		text(Rect2(fr.position.x, fr.get_center().y - float(sfs) * 0.7, fr.size.x, float(sfs) * 1.4), word, sfs, Kit.MUTED, true)
		hit(fr, {"do": "rule_practise" if face == 3 else "rule_forget", "name": name})
		y += rh
	return y + 6.0 * u


## A button (a rounded rect, its word) over `r`.
func _button(r: Rect2, word: String, action: Dictionary, strong: bool) -> void:
	var fs: int = Style.type_px(Style.BODY if strong else Style.SMALL, u)
	box(r, Color(Style.LINE, 0.16 if strong else 0.08), Style.LINE, (Style.STRUT if strong else Style.LINE_W) * u, r.size.y / 2.0)
	text(Rect2(r.position.x, r.get_center().y - float(fs) * 0.7, r.size.x, float(fs) * 1.4), word, fs, Kit.INK, true, 1, Kit.bold())
	hit(r, action)
