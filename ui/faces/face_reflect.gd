extends "res://ui/faces/face_connect.gd"
## 07 REFLECT (gd6 redesign, owner-approved), drawn in Share's native look (face_connect.gd
## helpers, face.gd act_cell): one disc, read from the outside in.
##   gates     the outer ring: the 64 gates of the rave wheel in the Human Design mandala order
##             (gate 41 first, clockwise from the top), each its number; the Sun's gate GOLD,
##             the Moon's BRIGHT, each with its dot at its live place and its word
##   hours     the inner ring: the 12 double-hours (hour_figure.gd), each its start hour; the
##             one now is the ready cell with the GOLD rim
##   mandala   six need arcs between the hours and the middle (mandala.gd's six, its sweep)
##   cast      the middle cell: one tap = one line (oracle_cast.gd); above it the result
##             (the future: what the last cast becomes), below it the previous cast (the past)
##   around    later (forecast), habit (tendency), grow (growth phase): three act cells
## A hexagram tapped opens it alone, big, with a visible back (one level deep).
## The ui loads no logic: every number comes in the view's `rw`.

const WEDGE_TRIGRAM: Array[int] = [0, 1, 3, 2, 6, 7, 5, 4]
const GATE_R: float = 0.90
const HOUR_R: float = 0.62
const HOUR_S: float = 0.10
const NEED_R: float = 0.49
const SIDE_R: float = 0.33
const SIDE_S: float = 0.10
const MID_S: float = 0.15
const HEX_DY: float = 0.30
const ARC_SWEEP: float = 44.0
const HAIR: Color = Color(Style.LINE, 0.6)


static func matrix_point(figure: int) -> Vector2:
	return Vector2(Frame.seat_place(figure & 7) - 3.5, Frame.seat_place(figure >> 3) - 3.5) * 8.0


static func plate_radii(side_px: float) -> Dictionary:
	var s: float = side_px / 388.0
	return {"scale": s, "outer": 187 * s}


func swipe_mode(_p: Vector2) -> String:
	return ""


## The plate's radius: inside the cube's ring of 8 parts (its seats keep their own taps).
const PLATE: float = 0.86
func _r() -> float:
	return side() / 2.0 * PLATE


## A place on the disc: `f` of the radius out, `deg` clockwise from the top.
func at_deg(f: float, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return _ctr() + Vector2(sin(a), -cos(a)) * _r() * f


## A hexagram of `lines` (bottom first, bool yang) about `at`, `w` px wide; moving lines GOLD;
## slots past the lines given are hairlines (a cast still building).
func hexagram(at: Vector2, w: float, lines: Array, moving: Array = [], width: float = 1.6) -> void:
	var step: float = w * 0.14
	for j in range(6):
		var y: float = at.y + (2.5 - j) * step
		var a: Vector2 = Vector2(at.x - w / 2.0, y)
		var b: Vector2 = Vector2(at.x + w / 2.0, y)
		if j >= lines.size():
			line(a, b, HAIR, px(0.6), px(3.0), px(3.0))
			continue
		var col: Color = Kit.GOLD if j < moving.size() and bool(moving[j]) else Style.BRIGHT
		if bool(lines[j]):
			line(a, b, col, px(width))
		else:
			line(a, Vector2(at.x - w * 0.12, y), col, px(width))
			line(Vector2(at.x + w * 0.12, y), b, col, px(width))


func build(v: Dictionary) -> void:
	if side() < 1.0:
		return
	var rw: Dictionary = v.get("rw", {}) if v.get("rw") is Dictionary else {}
	if rw.is_empty():
		return
	var focus: String = String(rw.get("focus", ""))
	if focus != "":
		_focus(rw, focus)
		return
	_gates(rw)
	_hours(rw)
	_mandala(rw)
	_cast(rw)
	_around(rw)


func _gates(rw: Dictionary) -> void:
	var c: Vector2 = _ctr()
	var r: float = _r()
	circle(c, r * (GATE_R - 0.06), HAIR, false, px(0.6))
	circle(c, r * (GATE_R + 0.06), HAIR, false, px(0.6))
	var w: Dictionary = rw.get("wheel", {})
	var sun: Dictionary = w.get("sun", {})
	var moon: Dictionary = w.get("moon", {})
	var gates: Array = rw.get("gates", [])
	var fs: int = Style.type_px(Style.SMALL, u)
	var fo: Font = Kit.bold()
	for i in range(gates.size()):
		var g: int = int(gates[i])
		var p: Vector2 = at_deg(GATE_R, (i + 0.5) * 5.625)
		var col: Color = Kit.GOLD if g == int(sun.get("gate", 0)) else (Style.BRIGHT if g == int(moon.get("gate", 0)) else Kit.MUTED)
		label(p + Vector2(0, (fo.get_ascent(fs) - fo.get_descent(fs)) / 2.0), str(g), fs, col, true, fo if col != Kit.MUTED else null)
		var hw: float = maxf(r * 0.05, px(8.0))
		hit(Rect2(p - Vector2(hw, hw), Vector2(hw, hw) * 2.0), {"do": "rf_gate", "id": g})
	for body: Array in [[sun, "sun", true], [moon, "moon", false]]:
		var b: Dictionary = body[0]
		if b.is_empty():
			continue
		var dp: Vector2 = at_deg(GATE_R - 0.10, float(b.deg))
		if body[2]:
			circle(dp, px(4.0), Kit.GOLD, true)
		else:
			circle(dp, px(4.0), Style.BRIGHT, false, px(1.4))
		label(at_deg(GATE_R - 0.17, float(b.deg)) + Vector2(0, fs * 0.35), String(body[1]), fs, Kit.GOLD if body[2] else Style.BRIGHT, true)


func _hours(rw: Dictionary) -> void:
	var now: int = int((rw.get("wheel", {}) as Dictionary).get("hour", -1))
	var s: float = _r() * HOUR_S
	for k in range(12):
		var p: Vector2 = at_deg(HOUR_R, k * 30.0)
		act_cell(p, s, k == now, k == now, str(posmod(k * 2 - 1, 24)))
		hit(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), {"do": "rf_hour", "i": k})


func _mandala(rw: Dictionary) -> void:
	var c: Vector2 = _ctr()
	var r: float = _r() * NEED_R
	var needs: Array = rw.get("needs", [])
	for i in range(6):
		var a0: float = deg_to_rad(i * 60.0 - ARC_SWEEP / 2.0 - 90.0)
		arc(c, r, a0, a0 + deg_to_rad(ARC_SWEEP), HAIR, px(0.6))
		var lv: Variant = needs[i] if i < needs.size() else null
		if lv != null and float(lv) > 0.0:
			arc(c, r, a0, a0 + deg_to_rad(ARC_SWEEP * clampf(float(lv), 0.0, 1.0)), Style.LINE, px(3.0))
		var hp: Vector2 = at_deg(NEED_R, i * 60.0)
		var hw: float = _r() * 0.07
		hit(Rect2(hp - Vector2(hw, hw), Vector2(hw, hw) * 2.0), {"do": "rf_need", "i": i})


func _cast(rw: Dictionary) -> void:
	var c: Vector2 = _ctr()
	var r: float = _r()
	var drawn: int = int(rw.get("drawn", 0))
	var now: Dictionary = rw.get("now", {})
	var past: Dictionary = rw.get("past", {})
	var s: float = r * MID_S
	act_cell(c, s, true, drawn > 0, "cast" if drawn == 0 and now.is_empty() else "")
	if drawn > 0:
		hexagram(c, r * 0.20, rw.get("building", []), rw.get("building_moving", []))
	elif not now.is_empty():
		hexagram(c, r * 0.20, now.lines, now.moving)
	hit(Rect2(c - Vector2(s, s), Vector2(s, s) * 2.0), {"do": "rf_line"})
	var top: Vector2 = c + Vector2(0, -r * HEX_DY)
	var bottom: Vector2 = c + Vector2(0, r * HEX_DY)
	var hw: Vector2 = Vector2(r * 0.12, r * 0.09)
	if not now.is_empty():
		hexagram(top, r * 0.16, now.becomes_lines, [], 1.2)
		hit(Rect2(top - hw, hw * 2.0), {"do": "rf_hex", "id": "future"})
	if not past.is_empty():
		hexagram(bottom, r * 0.16, past.lines, past.moving, 1.2)
		hit(Rect2(bottom - hw, hw * 2.0), {"do": "rf_hex", "id": "past"})


func _around(rw: Dictionary) -> void:
	var s: float = _r() * SIDE_S
	var cells: Array = [
		[60.0, "later", rw.get("forecast"), "rf_fore"],
		[120.0, "habit", rw.get("tendency"), "rf_tend"],
		[270.0, "grow", rw.get("growth"), "rf_grow"]]
	for cell: Array in cells:
		var p: Vector2 = at_deg(SIDE_R, float(cell[0]))
		var val: Variant = cell[2]
		act_cell(p, s, val != null, false, String(cell[1]), "" if val == null else str(int(val)))
		hit(Rect2(p - Vector2(s, s), Vector2(s, s) * 2.0), {"do": String(cell[3])})


## One hexagram alone, big, its number and name, and the back cell.
func _focus(rw: Dictionary, which: String) -> void:
	backdrop()
	var c: Vector2 = _ctr()
	var r: float = _r()
	var rec: Dictionary = rw.get("past" if which == "past" else "now", {})
	if rec.is_empty():
		hex_handle(c + Vector2(0, r * 0.55), "outline", "back", {"do": "rf_back"})
		return
	var future: bool = which == "future"
	hexagram(c + Vector2(0, -r * 0.08), r * 0.55, rec.becomes_lines if future else rec.lines, [] if future else rec.moving, 3.0)
	var fs: int = Style.type_px(Style.SMALL, u)
	label(c + Vector2(0, r * 0.30), "%d %s" % [int(rec.becomes if future else rec.number), String(rec.becomes_name if future else rec.name)], fs, Kit.INK, true)
	hex_handle(c + Vector2(0, r * 0.55), "outline", "back", {"do": "rf_back"})


## Connect's radar proof lines are Connect's: Reflect prints its own (reflect_* from the controller).
func _proof(_now_ms: int) -> void:
	pass
