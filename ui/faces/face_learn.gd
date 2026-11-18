extends "res://ui/face.gd"
## 04 LEARN (gd6, owner-approved redesign: "remove the rectangle inside dashboard; six skill
## slots only"). Geometry only: Hexy at the centre, SIX SKILL SLOTS evenly around it (60 deg
## apart, clockwise from the top: motion light mic tilt baro loc; model/learn_slots.gd).
##   empty     faint dashed hexagon, the sense's glyph
##   teaching  gold hexagon, three round dots (filled = caught), a turning arc
##   learned   solid hexagon, its level arc
## The centre: Hexy's hexagon; while a slot runs it is a red stop (one click ends it).
## One click on a slot = learn_slot (its sentence and chips in the chat). No long press.

const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
const FAIL_C: Color = Color("#ef4444")
## Slot ring radius and slot size, as fractions of the disc radius.
const RING_FRAC: float = 0.6
const SLOT_FRAC: float = 0.24


func swipe_mode(_p: Vector2) -> String:
	return ""


func _hex(at: Vector2, s: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in range(6):
		pts.append(at + Vector2.from_angle(deg_to_rad(60.0 * k + 30.0)) * s)
	return pts


## Slot k's centre (k = 0 at the top, clockwise, 60 deg apart).
func slot_at(k: int) -> Vector2:
	var R: float = side() / 2.0
	return size / 2.0 + Vector2.from_angle(deg_to_rad(-90.0 + 60.0 * float(k))) * R * RING_FRAC


func build(v: Dictionary) -> void:
	var R: float = side() / 2.0
	var c0: Vector2 = size / 2.0
	var s: float = R * SLOT_FRAC
	var slots: Array = v.get("slots", []) if v.get("slots") is Array else []
	var running: String = String(v.get("active", ""))
	# the six spokes: Hexy to each slot, gold to the one that runs
	for k in range(slots.size()):
		var at: Vector2 = slot_at(k)
		var on: bool = String((slots[k] as Dictionary).get("id", "")) == running
		line(c0 + (at - c0).normalized() * s * 0.95, at - (at - c0).normalized() * s * 0.95,
			Kit.GOLD if on else Color(Style.LINE, 0.35), px(2.5 if on else 1.0))
	# the centre: Hexy, or the red stop while a slot runs
	var hx: PackedVector2Array = _hex(c0, s * 1.05)
	if running != "":
		poly(hx, Color(FAIL_C, 0.35), FAIL_C, px(2.5))
		var q: float = s * 0.3
		poly(PackedVector2Array([c0 + Vector2(-q, -q), c0 + Vector2(q, -q), c0 + Vector2(q, q), c0 + Vector2(-q, q)]), FAIL_C, FAIL_C, px(1.0))
	else:
		poly(hx, Color(Kit.GOLD, 0.12), Kit.GOLD, px(2.0))
		circle(c0, s * 0.32, Kit.GOLD, false, px(2.0))
		circle(c0, s * 0.1, Kit.GOLD, true)
	hit(Rect2(c0 - Vector2.ONE * s, Vector2.ONE * s * 2.0), {"do": "learn_stop"})
	for k in range(slots.size()):
		var sl: Dictionary = slots[k]
		var at: Vector2 = slot_at(k)
		_slot(sl, at, s)
		hit(Rect2(at - Vector2.ONE * s, Vector2.ONE * s * 2.0), {"do": "learn_slot", "id": String(sl.get("id", ""))})


func _slot(sl: Dictionary, at: Vector2, s: float) -> void:
	var st: String = String(sl.get("state", "empty"))
	var pts: PackedVector2Array = _hex(at, s * 0.94)
	var ink: Color = Kit.INK
	match st:
		"teaching":
			poly(pts, Color(Kit.GOLD, 0.4), Kit.GOLD, px(3.0))
			var a0: float = float(Time.get_ticks_msec() % 1200) / 1200.0 * TAU
			arc(at, s * 0.8, a0, a0 + PI * 0.6, Kit.GOLD, px(3.0))
			var caught: int = int(sl.get("caught", 0))
			for i in range(LearnSlots.ROUNDS):
				var d: Vector2 = at + Vector2((float(i) - 1.0) * s * 0.3, s * 0.62)
				circle(d, s * 0.08, ink, i < caught, px(1.5))
		"learned":
			poly(pts, Color(Kit.GOLD, 0.15), Kit.GOLD, px(2.0))
			var lvl: float = clampf(float(sl.get("level", 0.0)), 0.0, 1.0)
			arc(at, s * 0.8, -PI / 2.0, -PI / 2.0 + TAU * lvl, Kit.GOLD, px(3.0))
		_:
			var ready: bool = bool(sl.get("ready", true))
			poly(pts, Style.NONE, Color(Style.LINE, 0.6 if ready else 0.3), px(1.0), px(3.0), px(3.0))
			ink = Color(Kit.INK, 0.75 if ready else 0.4)
	_glyph(String(sl.get("id", "")), at + Vector2(0, -s * 0.08), s * 0.36, ink)


## A distinct glyph per sense.
func _glyph(id: String, at: Vector2, g: float, ink: Color) -> void:
	var wd: float = px(2.0)
	match id:
		"motion":
			# a phone with two motion strokes
			poly(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.7), at + Vector2(g * 0.35, -g * 0.7),
				at + Vector2(g * 0.35, g * 0.7), at + Vector2(-g * 0.35, g * 0.7)]), Style.NONE, ink, wd)
			arc(at, g * 0.85, -PI * 0.2, PI * 0.2, ink, wd)
			arc(at, g * 0.85, PI * 0.8, PI * 1.2, ink, wd)
		"light":
			# a sun: a disc and six rays
			circle(at, g * 0.35, ink, false, wd)
			for k in range(6):
				var d: Vector2 = Vector2.from_angle(TAU * float(k) / 6.0)
				line(at + d * g * 0.55, at + d * g * 0.9, ink, wd)
		"mic":
			# sound: three bars of rising height
			for k in range(3):
				var h: float = g * (0.35 + 0.3 * float(k))
				var x: float = (float(k) - 1.0) * g * 0.45
				line(at + Vector2(x, h), at + Vector2(x, -h), ink, wd)
		"tilt":
			# a tilted bar over a level line
			line(at + Vector2(-g, g * 0.5), at + Vector2(g, g * 0.5), ink, wd)
			line(at + Vector2(-g * 0.8, g * 0.2), at + Vector2(g * 0.8, -g * 0.6), ink, wd)
		"baro":
			# floors: two levels and an up-down arrow
			line(at + Vector2(-g, -g * 0.7), at + Vector2(g * 0.2, -g * 0.7), ink, wd)
			line(at + Vector2(-g, g * 0.7), at + Vector2(g * 0.2, g * 0.7), ink, wd)
			line(at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.6, g * 0.8), ink, wd)
			polyline(PackedVector2Array([at + Vector2(g * 0.35, -g * 0.5), at + Vector2(g * 0.6, -g * 0.8), at + Vector2(g * 0.85, -g * 0.5)]), ink, wd)
			polyline(PackedVector2Array([at + Vector2(g * 0.35, g * 0.5), at + Vector2(g * 0.6, g * 0.8), at + Vector2(g * 0.85, g * 0.5)]), ink, wd)
		"loc":
			# a place pin
			circle(at + Vector2(0, -g * 0.3), g * 0.4, ink, false, wd)
			polyline(PackedVector2Array([at + Vector2(-g * 0.35, -g * 0.1), at + Vector2(0, g * 0.9), at + Vector2(g * 0.35, -g * 0.1)]), ink, wd)
