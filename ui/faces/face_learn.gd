extends "res://ui/face.gd"
## 04 LEARN (gd6, build 152, owner: "recover the standard icons, the design has to be coherent,
## improve the navigation"). THE SAME STRUCTURE AS 03 TEACH (ui/faces/face_teach.gd): one centre
## cell and six cells 60 deg around it on the one honeycomb (ui/hex_grid.gd, Share's act-cell size),
## drawn as Share's native act cells (face.gd act_cell): cyan, words only, no icons; a bold "stop" while something runs;
## the selected sense's overlay drawn in the centre area (Teach draws its overlay on the picture).
##   cell     the sense's word (ui/sense_glyph.gd word); gold rim while selected; its level arc
##            (skills known); dashed = no reader
##   centre   Hexy; the red stop while a try runs; the old roads (save / pause / resume /
##            discard); with a sense selected and idle: teach (one try now)
##   overlay  the reading (value), the target, the step (ready / countdown ring / caught /
##            missed), the round dots, the live trace
## Navigation: one click = select (chat: teach / rules / practise / forget / more); rules opens
## the card full-face with a back hex; "more" turns the six cells to the next six senses.

const HexGrid = preload("res://ui/hex_grid.gd")
const SenseGlyph = preload("res://ui/sense_glyph.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
var _focus_told: String = ""


func swipe_mode(_p: Vector2) -> String:
	return ""


func _side() -> float:
	return HexGrid.side_to_touch(side() / 2.0 * 0.5, 1)


func _hex(at: Vector2, s: float) -> PackedVector2Array:
	return HexGrid.hexagon(at, s)


## Slot k's centre (ring 1 of the one honeycomb, 60 deg apart).
func slot_at(k: int) -> Vector2:
	return size / 2.0 + HexGrid.point(k + 1, _side())


func build(v: Dictionary) -> void:
	# (b205b, mock v7) the capture: the ring with its ticks and your mirror; no honeycomb inside
	var p7: Dictionary = v.get("v7", {}) if v.get("v7") is Dictionary else {}
	if not p7.is_empty():
		var t7: Dictionary = load("res://ui/faces/practice_draw.gd").draw(self, p7, true)
		var w7: String = "learn_capture caught=%d/%d ghost=%d" % [int(p7.get("caught", 0)), int(t7.get("ticks", 0)), int(t7.ghost)]
		if w7 != _focus_told:
			_focus_told = w7
			print("hexy drawn: " + w7)
		return
	var s: float = _side()
	var c0: Vector2 = size / 2.0
	var slots: Array = v.get("slots", []) if v.get("slots") is Array else []
	var f: Dictionary = v.get("focus", {}) if v.get("focus") is Dictionary else {}
	var bv: Dictionary = v.get("board", {}) if v.get("board") is Dictionary else {}
	if not bv.is_empty():
		_board(bv, c0)
		return
	var rv: Dictionary = v.get("remote", {}) if v.get("remote") is Dictionary else {}
	if not rv.is_empty():
		_remote(rv, c0)
		return
	if not f.is_empty():
		_overlay(f, c0, side() / 2.0, s)
	_centre(v, f, c0, s)
	for k in range(mini(6, slots.size())):
		var sl: Dictionary = slots[k]
		var at: Vector2 = slot_at(k)
		_cell(sl, at, s)
		hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), {"do": "learn_slot", "id": String(sl.get("id", ""))})


## The centre cell: Share's native act cell, its action as a bold gold word.
func _centre(v: Dictionary, f: Dictionary, at: Vector2, s: float) -> void:
	var act: Dictionary = v.get("centre", {"do": "learn_stop"}) if v.get("centre") is Dictionary else {"do": "learn_stop"}
	var running: bool = String(v.get("active", "")) != ""
	var word: String = ""
	if running:
		act = {"do": "learn_stop"}
		word = "stop"
	elif String(act.do) == "learn_keep":
		word = "keep"
	elif String(act.do) in [Spine.ACT_LEARN_RECORD_PAUSE, Spine.ACT_LEARN_RECORD_RESUME, Spine.ACT_LEARN_RECORD_DISCARD]:
		word = String(act.do).trim_prefix("learn_record_")
	elif not f.is_empty():
		word = "teach"
		act = {"do": "learn_run", "id": String(f.get("id", "")), "how": "teach"}
	act_cell(at, s, true, false, "Hexy" if word == "" else "", word)
	hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), act)


## A sense cell: Share's native act cell, its word only.
func _cell(sl: Dictionary, at: Vector2, s: float) -> void:
	var id: String = String(sl.get("id", ""))
	var ready: bool = bool(sl.get("ready", true))
	var on: bool = bool(sl.get("open", false)) or String(sl.get("state", "")) == "teaching"
	var lvl: float = clampf(float(sl.get("level", 0.0)), 0.0, 1.0)
	act_cell(at, s, ready, on, SenseGlyph.word(id), "", null, not ready)
	if lvl > 0.0:
		arc(at, s * 0.8, -PI / 2.0, -PI / 2.0 + TAU * lvl, Color(Kit.GOLD, 0.6), px(Style.LINE_W))
	if String(sl.get("state", "")) == "teaching":
		var a0: float = float(Clock.now_ms() % 1200) / 1200.0 * TAU
		arc(at, s * 0.66, a0, a0 + PI * 0.6, Kit.GOLD, px(Style.LINE_W))


## THE OVERLAY of the selected sense, in the centre area (outside the ring of cells).
func _overlay(f: Dictionary, c0: Vector2, R: float, s: float) -> void:
	var phase: String = String(f.get("phase", "ready"))
	var fs: int = Style.type_px(Style.SMALL, u) + int(6.0 * u)
	var small: int = maxi(9, Style.type_px(Style.SMALL, u))
	# the reading and the target, above the ring
	label(c0 + Vector2(0, -R * 0.74), String(f.get("value", "")) if String(f.get("value", "")) != "" else "–", fs, Kit.INK, true)
	label(c0 + Vector2(0, -R * 0.6), String(f.get("target", "")), small, Color(Kit.INK, 0.75), true)
	# the countdown: a ring around the centre cell that empties while the try is open
	if phase == "armed":
		var frac: float = clampf(float(f.get("left_s", 0.0)) / maxf(0.001, float(f.get("span_s", 6.0))), 0.0, 1.0)
		arc(c0, s * 1.12, -PI / 2.0, -PI / 2.0 + TAU * frac, Kit.GOLD, px(Style.W_HEAVY))
	# the step mark and the round dots, under the ring
	var mk: Vector2 = c0 + Vector2(0, R * 0.52)
	match phase:
		"armed":
			label(mk, "%d" % ceili(float(f.get("left_s", 0.0))), fs, Kit.GOLD, true)
		"caught", "full", "saving":
			label(mk, "caught", small, Kit.GOLD, true, Kit.bold())
		"missed":
			label(mk, "missed", small, Kit.MUTED, true, Kit.bold())
	var caught: int = int(f.get("caught", 0))
	var rounds: int = int(f.get("rounds", 3))
	for i in range(rounds):
		peer_dot(c0 + Vector2((float(i) - float(rounds - 1) / 2.0) * s * 0.6, R * 0.64), i < caught)
	# the live trace, a band across the foot of the disc
	var tr: Array = f.get("trace", []) if f.get("trace") is Array else []
	var w: float = R * 1.1
	var base: float = c0.y + R * 0.86
	var hgt: float = R * 0.14
	var pts := PackedVector2Array()
	for i in range(tr.size()):
		if tr[i] != null:
			pts.append(Vector2(c0.x - w / 2.0 + w * float(i) / float(maxi(1, tr.size() - 1)), base - hgt * clampf(float(tr[i]), 0.0, 1.0)))
	if pts.size() >= 2:
		polyline(pts, Color(Style.LINE, 0.6), px(Style.LINE_W))
	var told: String = "%s %s %d" % [String(f.get("id", "")), phase, caught]
	if told != _focus_told:
		_focus_told = told
		print("hexy drawn: learn_focus id=%s phase=%s caught=%d" % [String(f.get("id", "")), phase, caught])


## (gd6) BODY open: the gestures on rings 1 and 2 of the one honeycomb (16 of 18 cells), each a
## native act cell (its word; its action in gold when on; dashed when off; gold rim when picked);
## the centre is back.
## (gd6 gesture_learn) the person's own gestures and "+ new" may pass 18 cells: ring 3 then.
var _grings: int = 2


func _gside() -> float:
	return HexGrid.side_to_touch(side() / 2.0 * 0.82, _grings)


func gesture_at(i: int) -> Vector2:
	return size / 2.0 + HexGrid.point(i + 1, _gside())


func _remote(rv: Dictionary, c0: Vector2) -> void:
	var gs: Array = rv.get("gestures", []) if rv.get("gestures") is Array else []
	_grings = 2 if gs.size() <= 18 else 3
	var s: float = _gside()
	act_cell(c0, s, true, false, "", "back")
	hit(Rect2(c0 - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), {"do": "learn_remote", "set": "back"})
	# (gd6 gesture_learn) a new gesture's rounds: the round dots under the centre, gold = caught
	var lv: Dictionary = rv.get("learn", {}) if rv.get("learn") is Dictionary else {}
	if String(lv.get("phase", "idle")) in ["armed", "now", "caught", "missed", "name", "action"]:
		var rounds: int = int(lv.get("rounds", 3))
		for k in range(rounds):
			peer_dot(c0 + Vector2((float(k) - float(rounds - 1) / 2.0) * s * 0.5, s * 0.55), k < int(lv.get("caught", 0)))
	for i in range(mini(36, gs.size())):
		var g: Dictionary = gs[i]
		var at: Vector2 = gesture_at(i)
		var on: bool = bool(g.get("on", false))
		act_cell(at, s, on, String(g.get("id", "")) == String(rv.get("pick", "")), String(g.get("word", "")),
			String(g.get("action", "")) if on else "", null, not on)
		hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), {"do": "learn_remote", "id": String(g.get("id", ""))})


# ── (b204, owner) THE BOARD OF THE 64 SIGN POSES ──────────────────────────────
## 8 x 8 in the disc: each cell a small stick figure of its pose (sign_board.gd figure), bright when
## learned, dim when not; no words. A form in progress joins its cells in order like a path.
## Practising: the live skeleton in the centre, each limb lit when its line matches the sign, the
## target's figure faint behind it, a hold ring filling over the second, three round dots.
## MediaPipe bones per line (bottom up: ankle, knee, hip, shoulder, elbow, wrist), both sides.
const BONES: Array = [[[27, 31], [28, 32]], [[25, 27], [26, 28]], [[23, 25], [24, 26]],
	[[11, 13], [12, 14]], [[13, 15], [14, 16]], [[15, 19], [16, 20]]]
const TRUNK: Array = [[11, 12], [23, 24], [11, 23], [12, 24]]
var _board_told: String = ""


func board_cell_at(row: int, col: int) -> Rect2:
	var R: float = side() / 2.0
	var span: float = R * 1.36
	var cs: float = span / 8.0
	var o: Vector2 = size / 2.0 - Vector2(span, span) / 2.0
	return Rect2(o + Vector2(col * cs, row * cs), Vector2(cs, cs))


func _figure_at(fig: Array, r: Rect2, color: Color, w: float) -> void:
	var sc: float = r.size.y * 0.27
	var c: Vector2 = r.get_center() + Vector2(0, sc * 0.35)
	for pl: PackedVector2Array in fig:
		var pts := PackedVector2Array()
		for q: Vector2 in pl:
			pts.append(c + q * sc)
		polyline(pts, color, w)


func _board(bv: Dictionary, c0: Vector2) -> void:
	var p: Dictionary = bv.get("practice", {}) if bv.get("practice") is Dictionary else {}
	if not p.is_empty():
		_practise(p, c0)
		return
	var form: Array = bv.get("form", []) if bv.get("form") is Array else []
	for cell: Dictionary in bv.get("cells", []):
		var r: Rect2 = board_cell_at(int(cell.row), int(cell.col))
		var on: bool = bool(cell.get("learned", false))
		var in_form: bool = form.has(int(cell.sign))
		box(r.grow(-r.size.x * 0.06), Color(Style.LINE, 0.08 if not in_form else 0.22), Color(Style.LINE, 0.25), px(Style.LINE_W))
		_figure_at(cell.get("figure", []), r, Color(Style.LINE if not on else Kit.GOLD, 1.0 if on else 0.38), px(Style.LINE_W))
		hit(r, {"do": "learn_board", "sign": int(cell.sign)})
	var path: Array = bv.get("path", []) if bv.get("path") is Array else []
	var pts := PackedVector2Array()
	for rc: Array in path:
		pts.append(board_cell_at(int(rc[0]), int(rc[1])).get_center())
	if pts.size() >= 2:
		polyline(pts, Kit.GOLD, px(Style.W_HEAVY))
	for q: Vector2 in pts:
		circle(q, px(Style.W_HEAVY), Kit.GOLD, true)
	var told: String = "board %d %d" % [form.size(), (bv.get("cells", []) as Array).filter(func(c): return bool(c.get("learned", false))).size()]
	if told != _board_told:
		_board_told = told
		print("hexy drawn: learn_board cells=%d learned=%s form=%d" % [(bv.get("cells", []) as Array).size(), told.get_slice(" ", 2), form.size()])


func _practise(p: Dictionary, c0: Vector2) -> void:
	var R: float = side() / 2.0
	var sign: int = int(p.get("sign", 0))
	# the target, faint, the size of the skeleton
	var tr := Rect2(c0 - Vector2(R, R) * 0.7, Vector2(R, R) * 1.4)
	_figure_at(p.get("figure", []), tr, Color(Style.LINE, 0.22), px(Style.W_HEAVY))
	# the live skeleton: centred on the hips, a torso long R * 0.36
	var sk: Array = p.get("skeleton", []) if p.get("skeleton") is Array else []
	var limbs: Array = p.get("limbs", []) if p.get("limbs") is Array else []
	if sk.size() == 66:
		var sc: float = tr.size.y * 0.27
		var hc: Vector2 = tr.get_center() + Vector2(0, sc * 0.35)
		var at := func(j: int) -> Vector2: return hc + Vector2(float(sk[j * 2]), float(sk[j * 2 + 1])) * sc
		for b: Array in TRUNK:
			line(at.call(int(b[0])), at.call(int(b[1])), Color(Kit.INK, 0.7), px(Style.W_HEAVY))
		for i in range(6):
			var ok: int = int(limbs[i]) if i < limbs.size() else -1
			var col: Color = Kit.GOLD if ok == 1 else (Color(Style.LINE, 0.55) if ok == 0 else Color(Style.LINE, 0.2))
			for b2: Array in BONES[i]:
				line(at.call(int(b2[0])), at.call(int(b2[1])), col, px(Style.W_HEAVY))
	# the hold ring and the round dots
	var hold: float = clampf(float(p.get("hold", 0.0)), 0.0, 1.0)
	arc(c0, R * 0.86, -PI / 2.0, -PI / 2.0 + TAU, Color(Style.LINE, 0.18), px(Style.LINE_W))
	if hold > 0.0:
		arc(c0, R * 0.86, -PI / 2.0, -PI / 2.0 + TAU * hold, Kit.GOLD, px(Style.W_HEAVY))
	var rounds: int = int(p.get("rounds", 3))
	for k in range(rounds):
		peer_dot(c0 + Vector2((float(k) - float(rounds - 1) / 2.0) * R * 0.16, R * 0.74), k < int(p.get("caught", 0)))
	hit(Rect2(c0 - Vector2(R, R), Vector2(R, R) * 2.0), {"do": "learn_board", "set": "back"})
	var told: String = "practise %d %s %d" % [sign, String(p.get("phase", "")), int(p.get("caught", 0))]
	if told != _board_told:
		_board_told = told
		print("hexy drawn: learn_practise sign=%d phase=%s caught=%d skeleton=%s" % [sign, String(p.get("phase", "")), int(p.get("caught", 0)), str(sk.size() == 66).to_lower()])
