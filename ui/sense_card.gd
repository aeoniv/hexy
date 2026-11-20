extends "res://ui/face.gd"
## (gd2) THE SENSE CARD (scripts/integration/model/sense.gd view): one component for
## 03 Teach and 04 Learn, drawn over the scene (not through the cube: it is not a face
## and is not masked to the disc), its panel centred on the disc, the scene's width
## less a 16 dp gutter each side. The scene hands every tap to it while it is open;
## a tap outside the panel closes it (cube_view tap).
## (build 763, the owner's approved layout) THREE NUMBERED STEPS IN PLAIN SENTENCES,
## top to bottom; no labels, no skill names, no pills: only the card's frame and the
## one Do it now button are boxed:
##   NEAR · 5 cm                                    close
##   1  When I   cover the top
##   2  Hexy     says hi
##               rhythm · shot · song · hi · pay      (the picked one lit, each a handle)
##   3  Show me 3 times   ● ● ○                       (armed: "cover the top now")
##               [ Do it now ]
##   When I cover the top, Hexy says hi.             (the sentence, live with each pick)
##   When I cover the top, Hexy says hi.  on  forget  (one line per saved skill)
## The social cards (loc, clock, peer) take the same steps: 1 When I am here / am at
## 17:00 / meet, 2 with <who> (the Hexys near as words, each a handle), 3 Hexy <act>.
## A cell that cannot learn shows one plain line saying why.
## Prints "hexy drawn: card <cell> steps=<..> then=<x> phase=<..>" when it changes and
## "hexy drawn: card_line <the sentence>".

const GUTTER: float = 16.0
const PAD: float = 12.0
## A row a handle sits on: the 48 dp touch.
const ROW: float = 48.0
## A row of words only.
const TEXT_ROW: float = 30.0
## The step's number, and its first words ("When I", "Hexy"), each in its column.
const NUM_W: float = 22.0
const WORD_W: float = 64.0
const BUTTON_H: float = 48.0
## The space between two choices drawn as words ("rhythm · shot").
const CHOICE_GAP: float = 14.0
const DOT_R: float = 6.0
const RADIUS: float = 12.0
## Opaque: the cells under it are not handles while it is open, so they are not seen either.
const PANEL_FILL: Color = Style.GROUND
const RIM: Color = Color(Style.LINE, 0.85)
const SenseGlyph = preload("res://ui/sense_glyph.gd")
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


func _social(v: Dictionary) -> bool:
	return v.get("social") is Dictionary


func _learns(v: Dictionary) -> bool:
	return String((v.get("show", {}) as Dictionary).get("phase", "cannot")) != "cannot" or _social(v)


func _teach(v: Dictionary) -> bool:
	return String(v.get("teach", "")) != ""


## How tall the card is for `v`, with `saved_n` saved lines.
func _height(v: Dictionary, saved_n: int) -> float:
	var h: float = PAD + ROW + PAD  # the title row, the foot
	if not _learns(v):
		return (h + 2.0 * TEXT_ROW) * u
	h += ROW  # step 1
	if _social(v):
		h += TEXT_ROW + _choice_rows(v, "who") * ROW  # step 2: with whom, the Hexys
	h += TEXT_ROW + _choice_rows(v, "then") * ROW  # Hexy's act, its choices
	if not _social(v):
		h += TEXT_ROW + BUTTON_H + 8.0  # step 3: show me, the button
		if _try_said(v) != "":
			h += TEXT_ROW  # the last refused try's why, under the dots
	h += 2.0 * TEXT_ROW  # the sentence
	h += float(saved_n) * (ROW + (TEXT_ROW if _teach(v) else 0.0))
	return h * u


func build(v: Dictionary) -> void:
	panel = Rect2()
	if v.is_empty():
		return
	var w: float = maxf(0.0, size.x - 2.0 * GUTTER * u)
	var max_h: float = maxf(0.0, size.y - GUTTER * u)
	var saved: Array = v.get("saved", []) if _learns(v) and not _social(v) else []
	var saved_n: int = saved.size()
	while saved_n > 0 and _height(v, saved_n) > max_h:
		saved_n -= 1
	var h: float = minf(_height(v, saved_n), max_h)
	var top: float = clampf(size.y / 2.0 - h / 2.0, minf(top_min, maxf(0.0, size.y - h)), maxf(0.0, size.y - h))
	if bool(v.get("full", false)):
		# (build 152) Learn's rules: the card is the whole face, one level deep, back top-left
		top = minf(top_min, maxf(0.0, size.y - h))
		h = maxf(h, size.y * 0.62 - top)
		h = minf(h, size.y - top - GUTTER * u)
	panel = Rect2(GUTTER * u, top, w, h)
	box(panel, PANEL_FILL, RIM, Style.LINE_W * u, RADIUS * u)
	var x0: float = panel.position.x + PAD * u
	var iw: float = w - 2.0 * PAD * u
	var y: float = _title(v, x0, panel.position.y + PAD * u, iw)
	if not _learns(v):
		var sfs: int = Style.type_px(Style.SMALL, u)
		text(Rect2(x0, y, iw, 2.0 * TEXT_ROW * u), String((v.get("show", {}) as Dictionary).get("text", "")), sfs, Kit.MUTED, false, 2)
	else:
		y = _step(x0, y, iw, "1", "When I", String(v.get("condition", "")), ROW)
		if _social(v):
			y = _step(x0, y, iw, "2", "", String(v.get("who", "")), TEXT_ROW)
			y = _choices(x0 + (NUM_W + WORD_W) * u, y, iw - (NUM_W + WORD_W) * u, _who_choices(v))
			y = _step(x0, y, iw, "3", "Hexy", String(v.get("does", "")), TEXT_ROW)
		else:
			y = _step(x0, y, iw, "2", "Hexy", String(v.get("does", "")), TEXT_ROW)
		y = _choices(x0 + (NUM_W + WORD_W) * u, y, iw - (NUM_W + WORD_W) * u, _then_choices(v))
		if not _social(v):
			y = _show_me(v, x0, y, iw)
		y = _sentence(v, x0, y, iw)
		y = _saved(v, x0, y, iw, saved.slice(0, saved_n))
	var steps: String = ",".join(PackedStringArray(v.get("steps", []) as Array))
	var told: String = "%s steps=%s then=%s phase=%s" % [String(v.get("cell", v.get("input", ""))), steps, String(v.get("then", "")),
		String((v.get("show", {}) as Dictionary).get("phase", ""))]
	if told != _told:
		_told = told
		print("hexy drawn: card %s" % told)
	if String(v.get("line", "")) != _line_told:
		_line_told = String(v.get("line", ""))
		print("hexy drawn: card_line %s" % _line_told)


# --- the title: the cell tapped and its reading; close -----------------------------------------

func _title(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var fs: int = Style.type_px(Style.BODY, u)
	var sfs: int = Style.type_px(Style.SMALL, u)
	var cy: float = y + ROW * u / 2.0
	var head: String = String(v.get("title", ""))
	if String(v.get("value", "")) != "":
		head += " · " + String(v.value)
	var cw: float = maxf(Kit.TOUCH_DP * u, Kit.width_of("close", sfs) + 16.0 * u)
	if bool(v.get("full", false)):
		# the back hex (top-left), the sense's glyph, then its name and reading
		var bc: Vector2 = Vector2(x0 + cw / 2.0, cy)
		var hr: float = ROW * u * 0.42
		var pts := PackedVector2Array()
		for k in range(6):
			pts.append(bc + Vector2.from_angle(deg_to_rad(60.0 * k)) * hr)
		poly(pts, Color(Kit.GOLD, 0.2), Kit.GOLD, 2.0 * u)
		polyline(PackedVector2Array([bc + Vector2(hr * 0.25, -hr * 0.45), bc + Vector2(-hr * 0.25, 0), bc + Vector2(hr * 0.25, hr * 0.45)]), Kit.INK, Style.W_MID * u)
		hit(Rect2(x0, y, cw, ROW * u), {"do": "sense_close"})
		SenseGlyph.draw(self, String(v.get("cell", v.get("input", ""))), Vector2(x0 + cw + ROW * u * 0.4, cy), ROW * u * 0.22, Kit.INK, 2.0 * u)
		var hx: float = x0 + cw + ROW * u * 0.8
		text(Rect2(hx, cy - float(fs) * 0.7, maxf(0.0, iw - (hx - x0)), float(fs) * 1.4), head, fs, Kit.INK, false, 1, Kit.bold())
		return y + ROW * u
	var hw: float = minf(Kit.width_of(head, fs, Kit.bold()) + 4.0 * u, iw - cw)
	text(Rect2(x0, cy - float(fs) * 0.7, hw, float(fs) * 1.4), head, fs, Kit.INK, false, 1, Kit.bold())
	var two: String = String(v.get("value2", ""))
	if two != "":
		text(Rect2(x0 + hw + 8.0 * u, cy - float(sfs) * 0.7, maxf(0.0, iw - cw - hw - 8.0 * u), float(sfs) * 1.4), two, sfs, Kit.MUTED)
	var cr: Rect2 = Rect2(x0 + iw - cw, y, cw, ROW * u)
	text(Rect2(cr.position.x, cr.get_center().y - float(sfs) * 0.7, cr.size.x, float(sfs) * 1.4), "close", sfs, Kit.MUTED, true)
	hit(cr, {"do": "sense_close"})
	return y + ROW * u


# --- a step: its number, its first words, its words ---------------------------------------------

func _step(x0: float, y: float, iw: float, num: String, first: String, words: String, row: float) -> float:
	var fs: int = Style.type_px(Style.BODY, u)
	var sfs: int = Style.type_px(Style.SMALL, u)
	var cy: float = y + row * u / 2.0
	text(Rect2(x0, cy - float(sfs) * 0.7, NUM_W * u, float(sfs) * 1.4), num, sfs, Kit.MUTED, false, 1, Kit.bold())
	var wx: float = x0 + NUM_W * u
	if first != "":
		text(Rect2(wx, cy - float(fs) * 0.7, WORD_W * u, float(fs) * 1.4), first, fs, Kit.MUTED)
		wx += WORD_W * u
	text(Rect2(wx, cy - float(fs) * 0.7, x0 + iw - wx, float(fs) * 1.4), words, fs, Kit.INK, false, 1, Kit.bold())
	return y + row * u


# --- choices drawn as words: each a handle, the picked one lit ---------------------------------

func _then_choices(v: Dictionary) -> Array:
	var out: Array = []
	for a in v.get("actions", []):
		out.append({"label": String(a.get("label", "")), "lit": bool(a.get("picked", false)), "action": {"do": "rule_then", "key": String(a.get("key", ""))}})
	return out


func _who_choices(v: Dictionary) -> Array:
	var out: Array = []
	for ch in (v.get("social", {}) as Dictionary).get("chips", []):
		out.append({"label": String(ch.get("label", "")), "lit": bool(ch.get("lit", false)), "action": ch.get("action", {})})
	return out


## The choice rows the words of `kind` take (they wrap at the card's width).
func _choice_rows(v: Dictionary, kind: String) -> float:
	var items: Array = _who_choices(v) if kind == "who" else _then_choices(v)
	if items.is_empty():
		return 0.0
	var sfs: int = Style.type_px(Style.SMALL, u)
	var room: float = maxf(1.0, size.x - 2.0 * (GUTTER + PAD) * u - (NUM_W + WORD_W) * u)
	var rows: int = 1
	var x: float = 0.0
	for it in items:
		var cw: float = _choice_w(String(it.label), sfs)
		if x > 0.0 and x + cw > room:
			rows += 1
			x = 0.0
		x += cw + CHOICE_GAP * u
	return float(rows)


func _choice_w(label: String, sfs: int) -> float:
	return maxf(Kit.TOUCH_DP * u, Kit.width_of(label, sfs, Kit.bold()) + 12.0 * u)


func _choices(x0: float, y: float, iw: float, items: Array) -> float:
	if items.is_empty():
		return y
	var sfs: int = Style.type_px(Style.SMALL, u)
	var x: float = x0
	for i in range(items.size()):
		var it: Dictionary = items[i]
		var cw: float = _choice_w(String(it.label), sfs)
		if x > x0 and x + cw > x0 + iw:
			x = x0
			y += ROW * u
		var r: Rect2 = Rect2(x, y, cw, ROW * u)
		var lit: bool = bool(it.get("lit", false))
		text(Rect2(r.position.x, r.get_center().y - float(sfs) * 0.7, r.size.x, float(sfs) * 1.4), String(it.label), sfs,
			FOCUS if lit else Kit.MUTED, true, 1, Kit.bold() if lit else null)
		if lit:
			line(Vector2(r.position.x + 8.0 * u, r.get_center().y + float(sfs) * 0.85), Vector2(r.end.x - 8.0 * u, r.get_center().y + float(sfs) * 0.85), FOCUS, Style.STRUT * u)
		if i < items.size() - 1:
			text(Rect2(r.end.x, r.get_center().y - float(sfs) * 0.7, CHOICE_GAP * u, float(sfs) * 1.4), "·", sfs, Kit.MUTED, true)
		hit(r, it.get("action", {}))
		x += cw + CHOICE_GAP * u
	return y + ROW * u


# --- 3 show me 3 times: the dots, the one button -----------------------------------------------

func _show_me(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var sh: Dictionary = v.get("show", {})
	var phase: String = String(sh.get("phase", ""))
	var fs: int = Style.type_px(Style.BODY, u)
	var sfs: int = Style.type_px(Style.SMALL, u)
	var cy: float = y + TEXT_ROW * u / 2.0
	text(Rect2(x0, cy - float(sfs) * 0.7, NUM_W * u, float(sfs) * 1.4), "3", sfs, Kit.MUTED, false, 1, Kit.bold())
	var words: String = "%s now" % String(v.get("condition", "")) if phase == "armed" else "Show me %d times" % int(v.get("needed", 3))
	var ww: float = Kit.width_of(words, fs, Kit.bold()) + 12.0 * u
	text(Rect2(x0 + NUM_W * u, cy - float(fs) * 0.7, ww, float(fs) * 1.4), words, fs, Kit.INK, false, 1, Kit.bold())
	var dx: float = x0 + NUM_W * u + ww
	var dots: Array = v.get("dots", [])
	for i in range(dots.size()):
		circle(Vector2(dx + DOT_R * u + float(i) * DOT_R * u * 3.2, cy), DOT_R * u, FOCUS if bool(dots[i]) else Style.DIM, bool(dots[i]), Style.LINE_W * u)
	y += TEXT_ROW * u
	var why: String = _try_said(v)
	if why != "":
		text(Rect2(x0 + NUM_W * u, y + TEXT_ROW * u / 2.0 - float(sfs) * 0.7, iw - NUM_W * u, float(sfs) * 1.4), why, sfs, Kit.MUTED)
		y += TEXT_ROW * u
	var br: Rect2 = Rect2(x0 + NUM_W * u, y, iw - NUM_W * u, BUTTON_H * u)
	match phase:
		"ready":
			_button(br, "Do it now", {"do": "rule_try"})
		"allow":
			_button(br, "allow", {"do": "sense_allow"})
		"armed":
			box(br, Color(FOCUS, 0.14), FOCUS, Style.STRUT * u, BUTTON_H * u / 2.0)
			text(Rect2(br.position.x, br.get_center().y - float(fs) * 0.7, br.size.x, float(fs) * 1.4), "watching · %d s" % ceili(float(sh.get("armed_s", 0.0))), fs, Kit.INK, true, 1, Kit.bold())
		_:
			# full, saving, refused: no handle; what it is doing, plainly, in the button's place
			text(Rect2(br.position.x, br.get_center().y - float(sfs) * 0.7, br.size.x, float(sfs) * 1.4), String(sh.get("text", "")), sfs, Kit.MUTED, true)
	return y + (BUTTON_H + 8.0) * u


## Beside the dots: the last refused try's why, or the save under way (the count is the dots).
func _try_said(v: Dictionary) -> String:
	var r: Dictionary = v.get("rule", {})
	if bool(r.get("saving", false)):
		return "saving"
	if String(v.get("saved_why", "")) != "":
		return "not saved: " + String(v.saved_why)
	return String(r.get("last_why", ""))


# --- the sentence, and the saved skills --------------------------------------------------------

func _sentence(v: Dictionary, x0: float, y: float, iw: float) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var words: String = String(v.get("line", ""))
	if _social(v):
		var r: Dictionary = v.get("rule", {})
		if String(r.get("social_left", "")) == "" and String(r.get("social_words", "")) != "":
			words += "  saved"
	text(Rect2(x0, y + 4.0 * u, iw, 2.0 * TEXT_ROW * u), words, sfs, Kit.INK, false, 2, Kit.bold())
	return y + 2.0 * TEXT_ROW * u


## One line per saved skill: its sentence, small "on" / "off" and "forget" ("practise" on
## Teach); on Teach its daily coach under it.
func _saved(v: Dictionary, x0: float, y: float, iw: float, rows: Array) -> float:
	var sfs: int = Style.type_px(Style.SMALL, u)
	var face: int = int(v.get("face", 4))
	for r in rows:
		var row: Dictionary = r
		var name: String = String(row.get("name", ""))
		var on: bool = bool(row.get("on", false))
		var cy: float = y + ROW * u / 2.0
		var bw: float = maxf(Kit.TOUCH_DP * u, Kit.width_of("practise", sfs) + 12.0 * u)
		var lw: float = iw - 2.0 * bw
		text(Rect2(x0, cy - float(sfs) * 1.4, lw, 2.0 * float(sfs) * 1.4), String(row.get("line", "")), sfs, Kit.INK if on else Kit.MUTED, false, 2)
		var tr: Rect2 = Rect2(x0 + lw, y, bw, ROW * u)
		if bool(row.get("can", true)):
			text(Rect2(tr.position.x, tr.get_center().y - float(sfs) * 0.7, tr.size.x, float(sfs) * 1.4), "on" if on else "off", sfs, FOCUS if on else Kit.MUTED, true, 1, Kit.bold() if on else null)
			hit(tr, {"do": "rule_toggle", "name": name, "on": not on})
		else:
			text(Rect2(tr.position.x, tr.get_center().y - float(sfs) * 0.7, tr.size.x, float(sfs) * 1.4), "off", sfs, Kit.MUTED, true)
		var fr: Rect2 = Rect2(tr.end.x, y, bw, ROW * u)
		text(Rect2(fr.position.x, fr.get_center().y - float(sfs) * 0.7, fr.size.x, float(sfs) * 1.4), "practise" if face == 3 else "forget", sfs, Kit.MUTED, true)
		hit(fr, {"do": "rule_practise" if face == 3 else "rule_forget", "name": name})
		y += ROW * u
		if _teach(v):
			var cw: String = String(row.get("coach", ""))
			text(Rect2(x0, y, lw, float(sfs) * 1.4), cw if cw != "" else "day 0/3", sfs, FOCUS if bool(row.get("habit", false)) else Kit.INK, false, 1, Kit.bold())
			y += TEXT_ROW * u
	return y


## The card's one boxed button.
func _button(r: Rect2, word: String, action: Dictionary) -> void:
	var fs: int = Style.type_px(Style.BODY, u)
	box(r, Color(Style.LINE, 0.16), Style.LINE, Style.STRUT * u, r.size.y / 2.0)
	text(Rect2(r.position.x, r.get_center().y - float(fs) * 0.7, r.size.x, float(fs) * 1.4), word, fs, Kit.INK, true, 1, Kit.bold())
	hit(r, action)
