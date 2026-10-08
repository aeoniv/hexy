extends "res://ui/face.gd"
## (sh1) 03 LEARN AND 04 TEACH: ONE HONEYCOMB, ONE METRIC SET (owner decision,
## v8 wireframe parts N1-N6 / T1-T6, NO1-NO6 / TO1-TO6). The 19 flat-top cells
## of ui/hex_grid.gd, ring 2's corners touching the disc:
##   centre   the pattern: the skill in hand (03) or the draft (04); its six-line
##            signature as the icosahedron glyph (ui/ico_glyph.gd), grey while
##            no signature is held
##   ring 1   the six doors chat audio vision movement payment people (lit = an
##            add-on behind it is on; the bound door = the pattern's, gold)
##   ring 2   the twelve inputs (bright = reporting, hollow = silent, dashed = no
##            reader in this build)
##   metrics  on EVERY cell, the same marks on both faces: match 0..1 as a gauge
##            arc inside the cell (a gold tick at 0.7), count as a row of 3 dots
##            (03 repetitions, 04 days; 3 = habit), reward as one gold dot
##   arrows   hairlines between touching cells; 03 runs inputs -> pattern -> door,
##            04 is the same cells with every arrow flipped (equivariant under the
##            flip): `inward` says which
## While a pattern is in hand (03 practising, 04 recording or reviewing) the
## face is the OPENED frame: the pattern big with its signature and metrics, the
## doors on one ring, the inputs on the next, flows from the used inputs and to
## the bound door, six stations around with the progress arc.
const HexGrid = preload("res://ui/hex_grid.gd")
const LearnModel = preload("res://scripts/integration/model/learn.gd")
const Ico = preload("res://ui/ico_glyph.gd")
const CELL_LIT: Color = Color(0.35, 0.77, 0.95, 0.16)
const RIM: Color = Color(0.35, 0.77, 0.95, 0.85)
const RIM_DIM: Color = Color(0.5, 0.6, 0.7, 0.45)
const GOLD: Color = Color("#f2d23a")
const TRACK: Color = Color(0.13, 0.19, 0.29, 1.0)

## 03: inputs -> pattern -> door (true); 04 flips every arrow (false).
var inward: bool = true
var cell_side: float = 0.0


## The disc's rim belongs to the face ring (its seats are touched there): a touch
## within 8 px of the edge goes to the cube, not to a cell.
func hit_at(p: Vector2) -> Dictionary:
	if p.distance_to(size / 2.0) > side() / 2.0 - 8.0 * u:
		return {}
	return super.hit_at(p)


func swipe_mode(_p: Vector2) -> String:
	return ""


## The kit's cell unit (the shell and the gesture tests read it): px per CSS px, at most side / 210.
func cell_unit() -> float:
	return minf(u, side() / 210.0)


func comb_radius() -> float:
	return side() / 2.0 - 1.0


## The opened frame is shown (a pattern in hand)? Overridden.
func opened(_v: Dictionary) -> bool:
	return false


## Tap actions, overridden: the centre, door i, input i, station i.
func centre_action(_v: Dictionary) -> Dictionary:
	return {}


func door_action(_v: Dictionary, _i: int) -> Dictionary:
	return {}


func input_action(_v: Dictionary, _i: int) -> Dictionary:
	return {}


func station_action(_v: Dictionary, _i: int) -> Dictionary:
	return {}


## The station reached, 0..6. Overridden.
func station(_v: Dictionary) -> int:
	return 0


func build(v: Dictionary) -> void:
	var comb: Dictionary = v.get("comb", {})
	if comb.is_empty():
		return
	if opened(v):
		_opened(v, comb)
	else:
		_closed(v, comb)


func _hit(r: Rect2, a: Dictionary) -> void:
	if not a.is_empty():
		hit(r, a)


func _closed(v: Dictionary, comb: Dictionary) -> void:
	var s: float = HexGrid.side_to_touch(comb_radius(), 2)
	cell_side = s
	var c0: Vector2 = size / 2.0
	var cells: Array[Dictionary] = HexGrid.cells(2, s)
	for pr: Vector2i in HexGrid.touching(2, s):
		var a: Dictionary = cells[pr.x]
		var b: Dictionary = cells[pr.y]
		if a["ring"] == b["ring"]:
			continue
		# a is the inner cell. 03: ring 2 -> ring 1 inward, centre -> ring 1 outward; 04 flipped.
		var from: Vector2 = c0 + Vector2(b["at"])
		var to: Vector2 = c0 + Vector2(a["at"])
		if int(a["ring"]) == 0:
			var t: Vector2 = from
			from = to
			to = t
		if not inward:
			var t2: Vector2 = from
			from = to
			to = t2
		_arrow(from, to)
	_ladder(comb["pattern"])
	for c: Dictionary in cells:
		var at: Vector2 = c0 + Vector2(c["at"])
		var ring: int = int(c["ring"])
		var i: int = int(c["i"])
		var row: Dictionary
		var box_r: Rect2 = Rect2(at - Vector2(s, s) * 0.8, Vector2(s, s) * 1.6)
		if ring == 0:
			row = comb["pattern"]
			_cell(at, s, true, GOLD, false)
			Ico.add_to(self, at + Vector2(0, -s * 0.08), s * 0.42, _lines(row))
			_metrics(at, s, row)
			_hit(box_r, centre_action(v))
			continue
		if ring == 1:
			row = comb["doors"][i]
			_cell(at, s, bool(row["lit"]), GOLD if bool(row.get("bound", false)) else RIM, false)
			_word(at, s, String(row["name"]), bool(row["lit"]))
			_hit(box_r, door_action(v, i))
		else:
			row = comb["inputs"][i]
			var st: String = String(row["state"])
			_cell(at, s, st == "on", GOLD if bool(row.get("chosen", false)) else (RIM if st == "on" else RIM_DIM), st == "none")
			_word(at, s, String(row["name"]), st == "on")
			_hit(box_r, input_action(v, i))
		_metrics(at, s, row)


func _lines(row: Dictionary) -> Array:
	var l: Array = row.get("lines", [])
	return l if l.size() == 6 else [null, null, null, null, null, null]


func _cell(at: Vector2, s: float, lit: bool, rim: Color, dashed: bool) -> void:
	poly(HexGrid.hexagon(at, s), CELL_LIT if lit else Color(0, 0, 0, 0), rim, (1.0 if lit else 0.7) * u, 3.0 * u if dashed else 0.0, 3.0 * u if dashed else 0.0)


func _word(at: Vector2, s: float, w: String, lit: bool) -> void:
	label(at + Vector2(0, s * 0.12), w, maxi(6, int(s * 0.26)), Kit.INK if lit else Kit.MUTED)


## The three metrics, the same marks on every cell.
func _metrics(at: Vector2, s: float, row: Dictionary) -> void:
	var r: float = s * 0.8
	var a0: float = deg_to_rad(-210.0)
	var a1: float = deg_to_rad(30.0)
	arc(at, r, a0, a1, TRACK, 1.0 * u)
	var m: Variant = row.get("match")
	if m != null:
		arc(at, r, a0, a0 + (a1 - a0) * float(m), GOLD if float(m) >= LearnModel.MATCH_PASS else RIM, 1.6 * u)
	var th: float = a0 + (a1 - a0) * LearnModel.MATCH_PASS
	line(at + Vector2.from_angle(th) * (r - 2.5 * u), at + Vector2.from_angle(th) * (r + 2.5 * u), GOLD, 0.8 * u)
	var n: int = int(row.get("count", 0))
	for k in range(3):
		circle(at + Vector2((k - 1) * s * 0.18, s * 0.55), maxf(1.2, s * 0.045), RIM if k < n else RIM_DIM, k < n, 0.6 * u)
	if bool(row.get("reward", false)):
		circle(at + Vector2(s * 0.55, -s * 0.42), maxf(1.6, s * 0.06), GOLD, true)


func _arrow(from: Vector2, to: Vector2) -> void:
	var a: Vector2 = from.lerp(to, 0.38)
	var b: Vector2 = from.lerp(to, 0.62)
	line(a, b, RIM_DIM, 0.6 * u)
	circle(b, 1.4 * u, RIM_DIM, true)


## The opened frame: the pattern big, the doors ring, the inputs ring, six stations.
func _opened(v: Dictionary, comb: Dictionary) -> void:
	var c0: Vector2 = size / 2.0
	var R: float = comb_radius()
	var row: Dictionary = comb["pattern"]
	circle(c0, R * 0.26, GOLD, false, 1.0 * u)
	Ico.add_to(self, c0, R * 0.19, _lines(row))
	_metrics(c0, R * 0.3, row)
	_hit(Rect2(c0 - Vector2.ONE * R * 0.26, Vector2.ONE * R * 0.52), centre_action(v))
	var doors: Array = comb["doors"]
	var bound_at: Vector2 = Vector2.INF
	for i in range(6):
		var p: Vector2 = c0 + Vector2.from_angle(deg_to_rad(-90.0 + 60.0 * i)) * R * 0.5
		var d: Dictionary = doors[i]
		var b: bool = bool(d.get("bound", false))
		circle(p, R * 0.09, GOLD if b else (RIM if bool(d["lit"]) else RIM_DIM), false, (1.2 if b else 0.7) * u)
		_word(p, R * 0.09, String(d["name"]), b or bool(d["lit"]))
		_hit(Rect2(p - Vector2.ONE * R * 0.09, Vector2.ONE * R * 0.18), door_action(v, i))
		if b:
			bound_at = p
	var ins: Array = comb["inputs"]
	for i in range(12):
		var p: Vector2 = c0 + Vector2.from_angle(deg_to_rad(-75.0 + 30.0 * i)) * R * 0.76
		var d: Dictionary = ins[i]
		var st: String = String(d["state"])
		var used: bool = bool(d.get("chosen", false)) or (st == "on" and inward)
		circle(p, R * 0.065, GOLD if used else (RIM if st == "on" else RIM_DIM), false, 0.7 * u, 2.0 * u if st == "none" else 0.0, 2.0 * u)
		_hit(Rect2(p - Vector2.ONE * R * 0.065, Vector2.ONE * R * 0.13), input_action(v, i))
		if used:
			_flow(p, c0, R)
	if bound_at != Vector2.INF:
		_flow(c0, bound_at, R)
	var reached: int = station(v)
	for k in range(6):
		var p: Vector2 = c0 + Vector2.from_angle(deg_to_rad(-150.0 + 60.0 * k)) * R * 0.93
		circle(p, R * 0.045, GOLD if k == reached - 1 else (RIM if k < reached else RIM_DIM), k < reached, 0.8 * u)
		_hit(Rect2(p - Vector2.ONE * R * 0.05, Vector2.ONE * R * 0.1), station_action(v, k))
	if reached > 1:
		arc(c0, R * 0.985, deg_to_rad(-150.0), deg_to_rad(-150.0 + 60.0 * float(reached - 1)), GOLD, 1.6 * u)


## A used flow: 03 runs it as given (input -> pattern -> door), 04 flips it.
func _flow(a: Vector2, b: Vector2, R: float) -> void:
	var from: Vector2 = a if inward else b
	var to: Vector2 = b if inward else a
	var d: Vector2 = (to - from).normalized()
	from += d * R * 0.08
	to -= d * R * 0.1
	line(from, to, GOLD, 0.7 * u, 3.0 * u, 2.0 * u)
	circle(to, 1.8 * u, GOLD, true)


## (N5 / T5) The ladder, one line of small type at the foot of the disc:
## pattern > skill > habit > body, the rungs the pattern has reached lit
## (skill: match >= the pass; habit: count 3; body: a reward minted).
## Learn enters at the inputs, Teach at the doors: the same ladder.
const LADDER: PackedStringArray = ["pattern", "skill", "habit", "body"]
func _ladder(row: Dictionary) -> void:
	var m: Variant = row.get("match")
	var reached: int = 1
	if m != null and float(m) >= LearnModel.MATCH_PASS:
		reached = 2
	if int(row.get("count", 0)) >= 3:
		reached = 3
	if bool(row.get("reward", false)):
		reached = 4
	var fs: int = maxi(6, int(6.5 * u))
	var fo: Font = Kit.font()
	var sep: String = ">"
	var total: float = 0.0
	for k in range(LADDER.size()):
		total += Kit.width_of(LADDER[k], fs, fo) + (Kit.width_of(sep, fs, fo) + 4.0 * u if k < LADDER.size() - 1 else 0.0)
	# as low as the disc lets the whole line fit inside it
	var half: float = total / 2.0 + 2.0 * u
	var y: float = size.y / 2.0 + sqrt(maxf(0.0, comb_radius() * comb_radius() - half * half)) - float(fs) * 0.6
	var x: float = size.x / 2.0 - total / 2.0
	for k in range(LADDER.size()):
		var r: Rect2 = label(Vector2(x, y), LADDER[k], fs, Kit.INK if k < reached else Kit.MUTED, false, fo)
		x += r.size.x
		if k < LADDER.size() - 1:
			x += label(Vector2(x + 2.0 * u, y), sep, fs, Kit.MUTED, false, fo).size.x + 4.0 * u
