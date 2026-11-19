extends "res://ui/face.gd"
## 04 LEARN (gd6, build 152, owner: "recover the standard icons, the design has to be coherent,
## improve the navigation"). THE SAME STRUCTURE AS 03 TEACH (ui/faces/face_teach.gd): one centre
## cell and six cells 60 deg around it on Teach's hex lattice (ui/teach_grid.gd, CELL_FRAC), the
## same cell size, stroke, colours and active highlight; a red centre stop while something runs;
## the selected sense's overlay drawn in the centre area (Teach draws its overlay on the picture).
##   cell     the sense's standard glyph (ui/sense_glyph.gd, the same mark on the card) and its
##            word; gold-filled while selected; its level arc (skills known); dashed = no reader
##   centre   Hexy; the red stop while a try runs; the old roads (save / pause / resume /
##            discard); with a sense selected and idle: teach (one try now)
##   overlay  the reading (value), the target, the step (ready / countdown ring / caught /
##            missed), the round dots, the live trace
## Navigation: one click = select (chat: teach / rules / practise / forget / more); rules opens
## the card full-face with a back hex; "more" turns the six cells to the next six senses.

const TeachGrid = preload("res://ui/teach_grid.gd")
const SenseGlyph = preload("res://ui/sense_glyph.gd")
const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
const CELL_FRAC: float = 0.17  # face_teach.gd CELL_FRAC
const PASS_C: Color = Color("#22c55e")
const FAIL_C: Color = Color("#ef4444")
var _focus_told: String = ""


func swipe_mode(_p: Vector2) -> String:
	return ""


func _side() -> float:
	return side() / 2.0 * CELL_FRAC


func _hex(at: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(6):
		pts.append(at + Vector2.from_angle(deg_to_rad(60.0 * k)) * s)
	return pts


## Slot k's centre (Teach's lattice: ring 1 of the grid, 60 deg apart).
func slot_at(k: int) -> Vector2:
	return size / 2.0 + Vector2(TeachGrid.layout(7, _side())[k + 1]["at"])


func build(v: Dictionary) -> void:
	var s: float = _side()
	var c0: Vector2 = size / 2.0
	var slots: Array = v.get("slots", []) if v.get("slots") is Array else []
	var f: Dictionary = v.get("focus", {}) if v.get("focus") is Dictionary else {}
	if not f.is_empty():
		_overlay(f, c0, side() / 2.0, s)
	_centre(v, f, c0, s)
	for k in range(mini(6, slots.size())):
		var sl: Dictionary = slots[k]
		var at: Vector2 = slot_at(k)
		_cell(sl, at, s)
		hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), {"do": "learn_slot", "id": String(sl.get("id", ""))})


## The centre cell (Teach's look cell): Hexy, the red stop, or the old roads.
func _centre(v: Dictionary, f: Dictionary, at: Vector2, s: float) -> void:
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var act: Dictionary = v.get("centre", {"do": "learn_stop"}) if v.get("centre") is Dictionary else {"do": "learn_stop"}
	var running: bool = String(v.get("active", "")) != ""
	if running:
		act = {"do": "learn_stop"}
		poly(pts, Color(FAIL_C, 0.35), FAIL_C, px(2.5))
		var q: float = s * 0.26
		poly(PackedVector2Array([at + Vector2(-q, -q), at + Vector2(q, -q), at + Vector2(q, q), at + Vector2(-q, q)]), FAIL_C, FAIL_C, px(1.0))
	elif String(act.do) == "learn_keep":
		poly(pts, Color(PASS_C, 0.3), PASS_C, px(2.5))
		polyline(PackedVector2Array([at + Vector2(-s * 0.35, 0), at + Vector2(-s * 0.08, s * 0.28), at + Vector2(s * 0.4, -s * 0.3)]), Kit.INK, px(3.0))
	elif String(act.do) in ["learn_record_pause", "learn_record_resume", "learn_record_discard"]:
		poly(pts, Color(Kit.GOLD, 0.45), Kit.GOLD, px(2.5))
		if String(act.do) == "learn_record_pause":
			line(at + Vector2(-s * 0.15, -s * 0.3), at + Vector2(-s * 0.15, s * 0.3), Kit.INK, px(4.0))
			line(at + Vector2(s * 0.15, -s * 0.3), at + Vector2(s * 0.15, s * 0.3), Kit.INK, px(4.0))
		elif String(act.do) == "learn_record_resume":
			poly(PackedVector2Array([at + Vector2(-s * 0.2, -s * 0.3), at + Vector2(s * 0.3, 0), at + Vector2(-s * 0.2, s * 0.3)]), Kit.INK, Kit.INK, px(1.0))
		else:
			line(at + Vector2(-s * 0.3, -s * 0.3), at + Vector2(s * 0.3, s * 0.3), Kit.INK, px(3.0))
			line(at + Vector2(s * 0.3, -s * 0.3), at + Vector2(-s * 0.3, s * 0.3), Kit.INK, px(3.0))
	elif not f.is_empty():
		# a sense selected: the centre is its teach (one try now), a play mark
		poly(pts, Color(Kit.GOLD, 0.45), Kit.GOLD, px(3.0))
		poly(PackedVector2Array([at + Vector2(-s * 0.2, -s * 0.3), at + Vector2(s * 0.3, 0), at + Vector2(-s * 0.2, s * 0.3)]), Kit.INK, Kit.INK, px(1.0))
		act = {"do": "learn_run", "id": String(f.get("id", "")), "how": "teach"}
	else:
		poly(pts, Color(0, 0, 0, 0.55), Kit.GOLD, px(2.0))
		circle(at, s * 0.34, Kit.GOLD, false, px(2.5))
		circle(at, s * 0.14, Kit.GOLD, true)
	hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6), act)


## A sense cell, drawn as Teach's skill cell.
func _cell(sl: Dictionary, at: Vector2, s: float) -> void:
	var id: String = String(sl.get("id", ""))
	var ready: bool = bool(sl.get("ready", true))
	var on: bool = bool(sl.get("open", false)) or String(sl.get("state", "")) == "teaching"
	var lvl: float = clampf(float(sl.get("level", 0.0)), 0.0, 1.0)
	poly(_hex(at, s * 0.94), Color(Kit.GOLD, 0.45) if on else Color(0, 0, 0, 0.55),
		Kit.GOLD if ready else Color(Style.LINE, 0.6), px(3.0 if on else 1.5), 0.0 if ready else px(3.0), px(3.0))
	if lvl > 0.0:
		arc(at, s * 0.8, -PI / 2.0, -PI / 2.0 + TAU * lvl, Kit.GOLD, px(2.0))
	if String(sl.get("state", "")) == "teaching":
		var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
		arc(at, s * 0.66, a0, a0 + PI * 0.6, Kit.GOLD, px(3.0))
	SenseGlyph.draw(self, id, at, s * 0.36, Kit.INK, px(2.0))
	label(at + Vector2(0.0, s * 0.78), SenseGlyph.word(id), maxi(8, int(Style.type_px(Style.SMALL, u) * 0.75)), Kit.INK, true)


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
		var frac: float = clampf(float(f.get("left_s", 0.0)) / (float(LearnSlots.PracticeScript.TRY_MS) / 1000.0), 0.0, 1.0)
		arc(c0, s * 1.12, -PI / 2.0, -PI / 2.0 + TAU * frac, Kit.GOLD, px(4.0))
	# the step mark and the round dots, under the ring
	var mk: Vector2 = c0 + Vector2(0, R * 0.52)
	var q: float = s * 0.3
	match phase:
		"armed":
			label(mk, "%d" % ceili(float(f.get("left_s", 0.0))), fs, Kit.GOLD, true)
		"caught", "full", "saving":
			polyline(PackedVector2Array([mk + Vector2(-q, 0), mk + Vector2(-q * 0.3, q * 0.7), mk + Vector2(q, -q * 0.7)]), PASS_C, px(3.5))
		"missed":
			line(mk + Vector2(-q, -q), mk + Vector2(q, q), FAIL_C, px(3.5))
			line(mk + Vector2(q, -q), mk + Vector2(-q, q), FAIL_C, px(3.5))
	var caught: int = int(f.get("caught", 0))
	var rounds: int = int(f.get("rounds", 3))
	for i in range(rounds):
		circle(c0 + Vector2((float(i) - float(rounds - 1) / 2.0) * s * 0.6, R * 0.64), s * 0.13, PASS_C if i < caught else Color(Style.LINE, 0.8), i < caught, px(2.0))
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
		polyline(pts, Style.BRIGHT, px(2.5))
	var told: String = "%s %s %d" % [String(f.get("id", "")), phase, caught]
	if told != _focus_told:
		_focus_told = told
		print("hexy drawn: learn_focus id=%s phase=%s caught=%d" % [String(f.get("id", "")), phase, caught])
