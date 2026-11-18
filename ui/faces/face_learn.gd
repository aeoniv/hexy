extends "res://ui/face.gd"
## 04 LEARN (gd6): Hexy at the centre, SIX SKILL SLOTS evenly around it (60 deg apart,
## clockwise from the top: motion light mic tilt baro loc; model/learn_slots.gd), the eight other
## sense cells of the old honeycomb small on the outer ring (each opens its card).
##   empty     faint dashed hexagon, the sense's glyph
##   teaching  gold hexagon, round dots (filled = caught), a turning arc
##   learned   solid hexagon, its level arc
## (build 151, owner: "impossible to teach anything, not enough information") A SLOT OPEN is
## THE FOCUS: the big hexagon at the centre holds the live reading (trace + value), the target,
## the step (ready -> now with its countdown ring -> caught / missed) and the three round dots;
## its tap is do it now (or the stop while it runs); a small handle under it opens the card
## (rules: THEN, on/off, forget, practise). The six slots move to the outer ring.
## The centre otherwise: Hexy, or the old roads (save / pause / resume / discard), or the stop.

const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
const FAIL_C: Color = Color("#ef4444")
const PASS_C: Color = Color("#22c55e")
const RING_FRAC: float = 0.6
const SLOT_FRAC: float = 0.24
const FOCUS_RING: float = 0.8
const FOCUS_SLOT: float = 0.15
const EXTRA_RING: float = 0.9
const EXTRA_FRAC: float = 0.08
var _focus_told: String = ""


func swipe_mode(_p: Vector2) -> String:
	return ""


func _hex(at: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(6):
		pts.append(at + Vector2.from_angle(deg_to_rad(60.0 * k + 30.0)) * s)
	return pts


func _focused() -> bool:
	return view.get("focus") is Dictionary and not (view.get("focus") as Dictionary).is_empty()


## Slot k's centre (k = 0 at the top, clockwise, 60 deg apart).
func slot_at(k: int) -> Vector2:
	var R: float = side() / 2.0
	return size / 2.0 + Vector2.from_angle(deg_to_rad(-90.0 + 60.0 * float(k))) * R * (FOCUS_RING if _focused() else RING_FRAC)


func build(v: Dictionary) -> void:
	var R: float = side() / 2.0
	var c0: Vector2 = size / 2.0
	var focused: bool = _focused()
	var s: float = R * (FOCUS_SLOT if focused else SLOT_FRAC)
	var slots: Array = v.get("slots", []) if v.get("slots") is Array else []
	var running: String = String(v.get("active", ""))
	if not focused:
		for k in range(slots.size()):
			var at: Vector2 = slot_at(k)
			var on: bool = String((slots[k] as Dictionary).get("id", "")) == running
			line(c0 + (at - c0).normalized() * s * 0.95, at - (at - c0).normalized() * s * 0.95,
				Kit.GOLD if on else Color(Style.LINE, 0.35), px(2.5 if on else 1.0))
		_centre(v, c0, s, running)
		_extras(v, R)
	else:
		_focus(v.get("focus"), c0, R)
	for k in range(slots.size()):
		var sl: Dictionary = slots[k]
		var at: Vector2 = slot_at(k)
		_slot(sl, at, s)
		hit(Rect2(at - Vector2.ONE * s, Vector2.ONE * s * 2.0), {"do": "learn_slot", "id": String(sl.get("id", ""))})


func _centre(v: Dictionary, c0: Vector2, s: float, running: String) -> void:
	var hx: PackedVector2Array = _hex(c0, s * 1.05)
	var act: Dictionary = v.get("centre", {"do": "learn_stop"}) if v.get("centre") is Dictionary else {"do": "learn_stop"}
	if running != "":
		act = {"do": "learn_stop"}
		poly(hx, Color(FAIL_C, 0.35), FAIL_C, px(2.5))
		var q: float = s * 0.3
		poly(PackedVector2Array([c0 + Vector2(-q, -q), c0 + Vector2(q, -q), c0 + Vector2(q, q), c0 + Vector2(-q, q)]), FAIL_C, FAIL_C, px(1.0))
	elif String(act.do) == "learn_keep":
		poly(hx, Color(PASS_C, 0.3), PASS_C, px(2.5))
		polyline(PackedVector2Array([c0 + Vector2(-s * 0.35, 0), c0 + Vector2(-s * 0.08, s * 0.28), c0 + Vector2(s * 0.4, -s * 0.3)]), Kit.INK, px(3.0))
	elif String(act.do) in ["learn_record_pause", "learn_record_resume", "learn_record_discard"]:
		poly(hx, Color(Kit.GOLD, 0.3), Kit.GOLD, px(2.5))
		if String(act.do) == "learn_record_pause":
			line(c0 + Vector2(-s * 0.15, -s * 0.3), c0 + Vector2(-s * 0.15, s * 0.3), Kit.INK, px(4.0))
			line(c0 + Vector2(s * 0.15, -s * 0.3), c0 + Vector2(s * 0.15, s * 0.3), Kit.INK, px(4.0))
		elif String(act.do) == "learn_record_resume":
			poly(PackedVector2Array([c0 + Vector2(-s * 0.2, -s * 0.3), c0 + Vector2(s * 0.3, 0), c0 + Vector2(-s * 0.2, s * 0.3)]), Kit.INK, Kit.INK, px(1.0))
		else:
			line(c0 + Vector2(-s * 0.3, -s * 0.3), c0 + Vector2(s * 0.3, s * 0.3), Kit.INK, px(3.0))
			line(c0 + Vector2(s * 0.3, -s * 0.3), c0 + Vector2(-s * 0.3, s * 0.3), Kit.INK, px(3.0))
	else:
		poly(hx, Color(Kit.GOLD, 0.12), Kit.GOLD, px(2.0))
		circle(c0, s * 0.32, Kit.GOLD, false, px(2.0))
		circle(c0, s * 0.1, Kit.GOLD, true)
	hit(Rect2(c0 - Vector2.ONE * s, Vector2.ONE * s * 2.0), act)


## The old honeycomb's other cells, small on the outer ring: each opens its card.
func _extras(v: Dictionary, R: float) -> void:
	var ex: Array = v.get("extra", []) if v.get("extra") is Array else []
	var e: float = R * EXTRA_FRAC
	for k in range(ex.size()):
		var at: Vector2 = size / 2.0 + Vector2.from_angle(deg_to_rad(-90.0 + 30.0 + 45.0 * float(k))) * R * EXTRA_RING
		var c: Dictionary = ex[k]
		var reader: bool = bool(c.get("reader", false))
		poly(_hex(at, e), Color(Kit.GOLD, 0.35) if bool(c.get("active", false)) else Style.NONE,
			Color(Style.LINE, 0.7 if reader else 0.35), px(1.0), 0.0 if reader else px(2.0), px(2.0))
		circle(at, e * 0.25, Color(Kit.INK, 0.7 if reader else 0.35), true)
		hit(Rect2(at - Vector2.ONE * e, Vector2.ONE * e * 2.0), {"do": "sense", "sense": String(c.get("id", ""))})


## THE FOCUS: the open slot, big at the centre.
func _focus(f: Dictionary, c0: Vector2, R: float) -> void:
	var id: String = String(f.get("id", ""))
	var big: float = R * 0.5
	var phase: String = String(f.get("phase", "ready"))
	var running: bool = bool(f.get("running", false))
	var edge: Color = Kit.GOLD
	match phase:
		"caught", "full", "saving":
			edge = PASS_C
		"missed", "allow", "cannot", "refused":
			edge = FAIL_C
	poly(_hex(c0, big), Color(0, 0, 0, 0.55), edge, px(3.0))
	# the countdown: a ring that empties while the try is open
	if phase == "armed":
		var frac: float = clampf(float(f.get("left_s", 0.0)) / (float(LearnSlots.PracticeScript.TRY_MS) / 1000.0), 0.0, 1.0)
		arc(c0, big * 1.08, -PI / 2.0, -PI / 2.0 + TAU * frac, Kit.GOLD, px(5.0))
	# the live trace, its band the upper half of the hexagon
	var tr: Array = f.get("trace", []) if f.get("trace") is Array else []
	var w: float = big * 1.3
	var top: float = c0.y - big * 0.6
	var hgt: float = big * 0.55
	line(Vector2(c0.x - w / 2.0, top + hgt), Vector2(c0.x + w / 2.0, top + hgt), Color(Style.LINE, 0.5), px(1.0), px(3.0), px(3.0))
	var pts := PackedVector2Array()
	for i in range(tr.size()):
		if tr[i] == null:
			continue
		pts.append(Vector2(c0.x - w / 2.0 + w * float(i) / float(maxi(1, tr.size() - 1)), top + hgt - hgt * clampf(float(tr[i]), 0.0, 1.0)))
	if pts.size() >= 2:
		polyline(pts, Style.BRIGHT, px(3.0))
	var fs: int = Style.type_px(Style.SMALL, u) + int(6.0 * u)
	var small: int = maxi(9, Style.type_px(Style.SMALL, u))
	_glyph(id, c0 + Vector2(0, -big * 0.82), big * 0.1, Kit.INK)
	label(c0 + Vector2(0, big * 0.12), String(f.get("value", "")) if String(f.get("value", "")) != "" else "–", fs, Kit.INK, true)
	label(c0 + Vector2(0, big * 0.34), String(f.get("target", "")), small, Color(Kit.INK, 0.75), true)
	# the step mark: ready (a play triangle), now (the seconds), caught (a check), missed (a cross)
	var mk: Vector2 = c0 + Vector2(0, big * 0.58)
	var q: float = big * 0.11
	match phase:
		"armed":
			label(mk, "%d" % ceili(float(f.get("left_s", 0.0))), fs, Kit.GOLD, true)
		"caught", "full", "saving":
			polyline(PackedVector2Array([mk + Vector2(-q, 0), mk + Vector2(-q * 0.3, q * 0.7), mk + Vector2(q, -q * 0.7)]), PASS_C, px(3.5))
		"missed":
			line(mk + Vector2(-q, -q), mk + Vector2(q, q), FAIL_C, px(3.5))
			line(mk + Vector2(q, -q), mk + Vector2(-q, q), FAIL_C, px(3.5))
		_:
			if running:
				var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
				arc(mk, q, a0, a0 + PI, Kit.GOLD, px(3.0))
			else:
				poly(PackedVector2Array([mk + Vector2(-q * 0.7, -q), mk + Vector2(q, 0), mk + Vector2(-q * 0.7, q)]), Kit.GOLD, Kit.GOLD, px(1.0))
	# the round dots: one per round, filled green = caught; red marks the misses beside them
	var caught: int = int(f.get("caught", 0))
	var rounds: int = int(f.get("rounds", 3))
	for i in range(rounds):
		var d: Vector2 = c0 + Vector2((float(i) - float(rounds - 1) / 2.0) * big * 0.26, big * 0.8)
		circle(d, big * 0.06, PASS_C if i < caught else Color(Style.LINE, 0.8), i < caught, px(2.0))
	var misses: int = (f.get("marks", []) as Array).count("miss")
	for i in range(mini(misses, 3)):
		var d2: Vector2 = c0 + Vector2(big * 0.55 + float(i) * big * 0.12, big * 0.8)
		line(d2 + Vector2(-big * 0.035, -big * 0.035), d2 + Vector2(big * 0.035, big * 0.035), FAIL_C, px(2.0))
		line(d2 + Vector2(big * 0.035, -big * 0.035), d2 + Vector2(-big * 0.035, big * 0.035), FAIL_C, px(2.0))
	# the stop while it runs: a red square top-right of the focus
	if running:
		var sp: Vector2 = c0 + Vector2(big * 0.62, -big * 0.62)
		poly(PackedVector2Array([sp + Vector2(-q, -q), sp + Vector2(q, -q), sp + Vector2(q, q), sp + Vector2(-q, q)]), FAIL_C, FAIL_C, px(1.0))
		hit(Rect2(sp - Vector2.ONE * q * 2.0, Vector2.ONE * q * 4.0), {"do": "learn_stop"})
	# the card handle (rules: THEN, on / off, forget, practise): three short bars, bottom-left
	var cp: Vector2 = c0 + Vector2(-big * 0.62, -big * 0.62)
	for i in range(3):
		line(cp + Vector2(-q, (float(i) - 1.0) * q * 0.7), cp + Vector2(q, (float(i) - 1.0) * q * 0.7), Kit.INK, px(2.0))
	hit(Rect2(cp - Vector2.ONE * q * 2.0, Vector2.ONE * q * 4.0), {"do": "learn_card"})
	# the big hexagon itself: do it now (the stop while a try is open)
	hit(Rect2(c0 - Vector2.ONE * big * 0.5, Vector2.ONE * big), {"do": "learn_stop"} if phase == "armed" else {"do": "learn_run", "id": id, "how": "teach"})
	var told: String = "%s %s %d" % [id, phase, caught]
	if told != _focus_told:
		_focus_told = told
		print("hexy drawn: learn_focus id=%s phase=%s caught=%d" % [id, phase, caught])


func _slot(sl: Dictionary, at: Vector2, s: float) -> void:
	var st: String = String(sl.get("state", "empty"))
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var ink: Color = Kit.INK
	match st:
		"teaching":
			poly(pts, Color(Kit.GOLD, 0.4), Kit.GOLD, px(3.0))
			var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
			arc(at, s * 0.8, a0, a0 + PI * 0.6, Kit.GOLD, px(3.0))
			for i in range(LearnSlots.ROUNDS):
				circle(at + Vector2((float(i) - 1.0) * s * 0.3, s * 0.62), s * 0.08, ink, i < int(sl.get("caught", 0)), px(1.5))
		"learned":
			poly(pts, Color(Kit.GOLD, 0.15), Kit.GOLD, px(2.0))
			arc(at, s * 0.8, -PI / 2.0, -PI / 2.0 + TAU * clampf(float(sl.get("level", 0.0)), 0.0, 1.0), Kit.GOLD, px(3.0))
		_:
			var ready: bool = bool(sl.get("ready", true))
			poly(pts, Style.NONE, Color(Style.LINE, 0.6 if ready else 0.3), px(1.0), px(3.0), px(3.0))
			ink = Color(Kit.INK, 0.75 if ready else 0.4)
	if bool(sl.get("open", false)):
		poly(_hex(at, s * 1.08), Style.NONE, Kit.GOLD, px(2.0))
	_glyph(String(sl.get("id", "")), at + Vector2(0, -s * 0.08), s * 0.36, ink)


## A distinct glyph per sense.
func _glyph(id: String, at: Vector2, g: float, ink: Color) -> void:
	var wd: float = px(2.0)
	match id:
		"motion":
			poly(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.7), at + Vector2(g * 0.35, -g * 0.7),
				at + Vector2(g * 0.35, g * 0.7), at + Vector2(-g * 0.35, g * 0.7)]), Style.NONE, ink, wd)
			arc(at, g * 0.85, -PI * 0.2, PI * 0.2, ink, wd)
			arc(at, g * 0.85, PI * 0.8, PI * 1.2, ink, wd)
		"light":
			circle(at, g * 0.35, ink, false, wd)
			for k in range(6):
				var d: Vector2 = Vector2.from_angle(TAU * float(k) / 6.0)
				line(at + d * g * 0.55, at + d * g * 0.9, ink, wd)
		"mic":
			for k in range(3):
				var h: float = g * (0.35 + 0.3 * float(k))
				var x: float = (float(k) - 1.0) * g * 0.45
				line(at + Vector2(x, h), at + Vector2(x, -h), ink, wd)
		"tilt":
			line(at + Vector2(-g, g * 0.5), at + Vector2(g, g * 0.5), ink, wd)
			line(at + Vector2(-g * 0.8, g * 0.2), at + Vector2(g * 0.8, -g * 0.6), ink, wd)
		"baro":
			line(at + Vector2(-g, -g * 0.7), at + Vector2(g * 0.2, -g * 0.7), ink, wd)
			line(at + Vector2(-g, g * 0.7), at + Vector2(g * 0.2, g * 0.7), ink, wd)
			line(at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.6, g * 0.8), ink, wd)
			polyline(PackedVector2Array([at + Vector2(g * 0.35, -g * 0.5), at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.85, -g * 0.5)]), ink, wd)
			polyline(PackedVector2Array([at + Vector2(g * 0.35, g * 0.5), at + Vector2(g * 0.6, g * 0.8), at + Vector2(g * 0.85, g * 0.5)]), ink, wd)
		"loc":
			circle(at + Vector2(0, -g * 0.3), g * 0.4, ink, false, wd)
			polyline(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.1), at + Vector2(0, g * 0.9), at + Vector2(g * 0.35, -g * 0.1)]), ink, wd)
