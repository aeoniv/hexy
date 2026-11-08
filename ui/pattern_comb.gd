extends "res://ui/face.gd"
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (sh1) 03 TEACH AND 04 LEARN: ONE HONEYCOMB, ONE METRIC SET (owner decision,
## v8 wireframe parts N1-N6 / T1-T6, NO1-NO6 / TO1-TO6). The 19 flat-top cells
## of ui/hex_grid.gd, ring 2's corners touching the disc:
##   centre   the pattern: the skill in hand (03) or the draft (04); its six-line
##            signature as the vector equilibrium glyph (ui/ico_glyph.gd), grey while
##            no signature is held
##   ring 1   the six doors chat audio vision movement payment people (lit = an
##            add-on behind it is on; the bound door = the pattern's, gold)
##   ring 2   the twelve inputs (bright = reporting, hollow = silent, dashed = no
##            reader in this build)
##   metrics  the centre and the doors: match 0..1 as a gauge arc inside the cell
##            (a gold tick at 0.7), reward as one gold dot; the count (3 = habit)
##            is the ladder's habit rung (gd2: the row of 3 dots is gone)
##   (gd2) a SENSE cell is the summary of its card (scripts/integration/model/sense.gd):
##            inside the hexagon a small live trace of the sense (flat when quiet);
##            its six edges six skill slots (lit = a known skill, brightness = how
##            well known; partly drawn = a skill being caught, a third per example;
##            dark = free); dashed = no reader on this phone. A tap opens the card.
##            (gd3) the trace is drawn bright in a band under the word, scaled to its
##            own peak over the quiet floor (a still phone stays a flat line), and
##            the match gauge is back where it carries a reading: the fly's best last
##            score of the sense's skills (no gauge on a sense with none)
##   arrows   hairlines between touching cells; 03 runs inputs -> pattern -> door,
##            04 is the same cells with every arrow flipped (equivariant under the
##            flip): `inward` says which
## While a pattern is in hand (03 practising, 04 recording or reviewing) the
## face is the OPENED frame: the pattern big with its signature and metrics, the
## doors on one ring, the inputs on the next, flows from the used inputs and to
## the bound door, six stations around with the progress arc.
const HexGrid = preload("res://ui/hex_grid.gd")
## (cl2, test_layers) teach.gd MATCH_PASS and comb.gd PORTS / SENSE_PORT; tests/ui/test_ui_tables.gd holds them equal.
const MATCH_PASS: float = 0.7
const PORTS: PackedStringArray = Spine.PATTERN_PORTS
const SENSE_PORT: Dictionary = Spine.SENSE_PORT


## comb.gd door_of: the door a skill row's senses open.
static func door_of(senses: Array) -> String:
	for s in senses:
		var d: String = String(SENSE_PORT.get(String(s).to_lower(), ""))
		if d != "":
			return d
	return ""
const Ico = preload("res://ui/ico_glyph.gd")
const CELL_LIT: Color = Color(Style.LINE, 0.16)
const RIM: Color = Color(Style.LINE, 0.85)
const RIM_DIM: Color = Color(Style.DIM, 0.45)
const GOLD: Color = Style.AMBER
const TRACK: Color = Color(Style.DIM, 0.4)
## (gd1) a chosen input's fill: solid against the others' outline.
const CHOSEN_FILL: Color = Color(Style.AMBER, 0.32)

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


## (cl2, A22 1080 x 2408: ring 2's cells and words crossed the disc's edge) the comb fits
## COMB_FILL of the disc, so ring 2's corners and its words stay inside it.
const COMB_FILL: float = 0.86
func comb_radius() -> float:
	return side() / 2.0 * COMB_FILL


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
		# a is the inner cell. (cl2, build 538: the phones showed Teach's inner arrows outward and
		# Learn's inward) EVERY arrow on 03 points inward, toward the centre; on 04 every arrow
		# points outward. No ring is an exception.
		var from: Vector2 = c0 + Vector2(b["at"])
		var to: Vector2 = c0 + Vector2(a["at"])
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
			var picked: bool = bool(row.get("chosen", false))
			# (gd1) the chosen sense is solid (gold fill), the others outline, the silent dim;
			# (gd2) the sense whose card is open has a gold rim
			var carded: bool = String(comb.get("card", "")) == String(row["name"])
			_cell(at, s, st == "on", GOLD if picked or carded else (RIM if st == "on" else RIM_DIM), st == "none", CHOSEN_FILL if picked else Style.NONE)
			_word(at + Vector2(0.0, -s * 0.22), s, String(row["name"]), st == "on" or picked)
			_hit(box_r, input_action(v, i))
			_summary(at, s, row)
			if row.get("skill_match") != null:
				_metrics(at, s, {"match": row.skill_match, "reward": false})
			continue
		_metrics(at, s, row)


func _lines(row: Dictionary) -> Array:
	var l: Array = row.get("lines", [])
	return l if l.size() == 6 else [null, null, null, null, null, null]


func _cell(at: Vector2, s: float, lit: bool, rim: Color, dashed: bool, fill: Color = Style.NONE) -> void:
	var f: Color = fill if fill.a > 0.0 else (CELL_LIT if lit else Style.NONE)
	poly(HexGrid.hexagon(at, s), f, rim, (1.4 if fill.a > 0.0 else (1.0 if lit else 0.7)) * u, 3.0 * u if dashed else 0.0, 3.0 * u if dashed else 0.0)


func _word(at: Vector2, s: float, w: String, lit: bool) -> void:
	# (cl2) fitted to the cell's width (elided), never past its hexagon.
	var fs: int = Style.type_px(Style.SMALL, u)
	text(Rect2(at + Vector2(-s * 0.9, s * 0.12 - float(fs) * 0.8), Vector2(s * 1.8, float(fs) * 1.4)), w, fs, Kit.INK if lit else Kit.MUTED, true, 1)


## The three metrics, the same marks on every cell.
func _metrics(at: Vector2, s: float, row: Dictionary) -> void:
	var r: float = s * 0.8
	var a0: float = deg_to_rad(-210.0)
	var a1: float = deg_to_rad(30.0)
	arc(at, r, a0, a1, TRACK, Style.LINE_W * u)
	var m: Variant = row.get("match")
	if m != null:
		arc(at, r, a0, a0 + (a1 - a0) * float(m), GOLD if float(m) >= MATCH_PASS else RIM, Style.STRUT * u)
	var th: float = a0 + (a1 - a0) * MATCH_PASS
	line(at + Vector2.from_angle(th) * (r - 2.5 * u), at + Vector2.from_angle(th) * (r + 2.5 * u), GOLD, Style.LINE_W * u)
	if bool(row.get("reward", false)):
		circle(at + Vector2(s * 0.55, -s * 0.42), maxf(1.6, s * 0.06), GOLD, true)


## (gd2) A sense cell's summary: the live trace inside, the six edges as skill slots.
var _cells_told: Dictionary = {}
## (gd3) The cell trace's scale floor: a level under it is drawn as under it (quiet stays flat).
const TRACE_FLOOR: float = 0.15
func _summary(at: Vector2, s: float, row: Dictionary) -> void:
	var tr: Array = row.get("trace", [])
	# (gd3) the band: under the word, inside the hexagon (its half width at 0.62 s down is 0.64 s)
	var w: float = s * 1.1
	var h: float = s * 0.42
	var base: Vector2 = at + Vector2(-w / 2.0, s * 0.62)
	var peak: float = TRACE_FLOOR
	for val in tr:
		if val != null:
			peak = maxf(peak, clampf(float(val), 0.0, 1.0))
	if not tr.is_empty():
		line(base, base + Vector2(w, 0.0), Color(Style.DIM, 0.6), Style.HAIR * u)
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(tr.size()):
		var val: Variant = tr[i]
		if val == null:
			if pts.size() >= 2:
				polyline(pts, Style.BRIGHT, Style.STRUT * u)
			pts = PackedVector2Array()
			continue
		pts.append(base + Vector2(w * float(i) / float(maxi(1, tr.size() - 1)), -h * clampf(float(val), 0.0, 1.0) / peak))
	if pts.size() >= 2:
		polyline(pts, Style.BRIGHT, Style.STRUT * u)
	var hex: PackedVector2Array = HexGrid.hexagon(at, s)
	var slots: Array = row.get("slots", [])
	for k in range(mini(6, slots.size())):
		var sl: Dictionary = slots[k]
		var a: Vector2 = hex[k]
		var b: Vector2 = hex[(k + 1) % hex.size()]
		# pulled a hair inside the rim, so a slot never sits on the neighbour's edge
		a = a.lerp(at, 0.08)
		b = b.lerp(at, 0.08)
		match String(sl.get("kind", "free")):
			"known":
				if bool(sl.get("habit", false)):
					# (gd6 B) a habit: the edge solid gold, wider
					line(a, b, GOLD, Style.HABIT_W * u)
				else:
					line(a, b, Color(Style.BRIGHT, clampf(float(sl.get("level", 0.35)), 0.2, 1.0)), Style.STRUT * u)
			"caught":
				var f: float = clampf(float(sl.get("level", 0.0)), 0.0, 1.0)
				if f > 0.0:
					line(a, a.lerp(b, f), GOLD, Style.STRUT * u)
				line(a.lerp(b, f), b, Color(GOLD, 0.3), Style.HAIR * u, 2.0 * u, 2.0 * u)
	var told: String = "%d|%s" % [int(row.get("skills", 0)), str(bool(row.get("reader", true)))]
	var name: String = String(row.get("name", ""))
	if String(_cells_told.get(name, "")) != told:
		_cells_told[name] = told
		print("hexy drawn: cell %s skills=%d reader=%s" % [name, int(row.get("skills", 0)), str(bool(row.get("reader", true))).to_lower()])


func _arrow(from: Vector2, to: Vector2) -> void:
	var a: Vector2 = from.lerp(to, 0.38)
	var b: Vector2 = from.lerp(to, 0.62)
	line(a, b, RIM, Style.LINE_W * u)
	# (cl2, two-phone test of build 524: Learn read as Teach) a chevron head at the arrow's
	# end, so the way it runs is seen at a glance: inward on Teach, outward on Learn.
	var d: Vector2 = (b - a).normalized()
	var n: Vector2 = d.orthogonal()
	var hl: float = 4.0 * u
	polyline(PackedVector2Array([b - d * hl + n * hl * 0.7, b, b - d * hl - n * hl * 0.7]), RIM, Style.LINE_W * u)


## The opened frame: the pattern big, the doors ring, the inputs ring, six stations.
func _opened(v: Dictionary, comb: Dictionary) -> void:
	var c0: Vector2 = size / 2.0
	var R: float = comb_radius()
	var row: Dictionary = comb["pattern"]
	circle(c0, R * 0.26, GOLD, false, 1.0 * u)
	_centre_mark(v, c0, R, row)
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
		if bool(d.get("chosen", false)):
			circle(p, R * 0.065, CHOSEN_FILL, true)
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
		arc(c0, R * 0.985, deg_to_rad(-150.0), deg_to_rad(-150.0 + 60.0 * float(reached - 1)), GOLD, Style.STRUT * u)


## (t9) What the opened frame's centre circle shows: the pattern's six-line signature. 03 Teach
## overrides it to show the recorded movement while a step is practised.
func _centre_mark(_v: Dictionary, c0: Vector2, R: float, row: Dictionary) -> void:
	Ico.add_to(self, c0, R * 0.19, _lines(row))


## A used flow: 03 runs it as given (input -> pattern -> door), 04 flips it.
func _flow(a: Vector2, b: Vector2, R: float) -> void:
	var from: Vector2 = a if inward else b
	var to: Vector2 = b if inward else a
	var d: Vector2 = (to - from).normalized()
	from += d * R * 0.08
	to -= d * R * 0.1
	line(from, to, GOLD, Style.HAIR * u, 3.0 * u, 2.0 * u)
	circle(to, 1.8 * u, GOLD, true)


## (N5 / T5) The ladder, one line of small type at the foot of the disc:
## pattern > skill > habit > body, the rungs the pattern has reached lit
## (skill: match >= the pass; habit: count 3; body: a reward minted).
## Teach enters at the inputs, Learn at the doors: the same ladder.
const LADDER: PackedStringArray = ["pattern", "skill", "habit", "body"]
func _ladder(row: Dictionary) -> void:
	var m: Variant = row.get("match")
	var reached: int = 1
	if m != null and float(m) >= MATCH_PASS:
		reached = 2
	if int(row.get("count", 0)) >= 3:
		reached = 3
	if bool(row.get("reward", false)):
		reached = 4
	# (cl1) the ladder pattern > skill > habit > body as four rungs, no words:
	# a dot each at the disc's foot, the reached ones filled, inside the disc.
	var step: float = 12.0 * u
	var y: float = size.y / 2.0 + comb_radius() - 6.0 * u
	for k in range(LADDER.size()):
		var at: Vector2 = Vector2(size.x / 2.0 + (float(k) - 1.5) * step, y)
		circle(at, 2.5 * u, Kit.INK if k < reached else Kit.MUTED, k < reached, Style.LINE_W * u)


## (gd5, owner on build 687: "19 overlapping cells with ~30 arrows mixing senses with
## concepts ... no numbers") 04'S OWN COMB: only the senses Hexy reads (comb.learn,
## sense.gd learn_comb), the doors are not on 04. Each cell: its name, its live number
## in its unit (the cover's 362 lx -> 0 lx is seen), its trace, its six edges six rule
## slots (lit = a rule on); dashed = no reader. Arrows only for the rules on: the centre
## to each cell the rule reads. No arrow fan otherwise.
## (gd6, owner yes) 03 Teach draws the same comb, its arrows inward (cell -> centre).
## False when the view carries no sense comb (the caller draws the old one).
func _closed_senses(v: Dictionary, comb: Dictionary) -> bool:
	var lc: Dictionary = comb.get("learn", {})
	if lc.is_empty():
		return false
	var s: float = HexGrid.side_to_touch(comb_radius(), 2)
	cell_side = s
	var c0: Vector2 = size / 2.0
	var at_of: Dictionary = {}
	var cells: Array[Dictionary] = HexGrid.cells(2, s)
	for c: Dictionary in cells:
		var ring: int = int(c["ring"])
		var row: Dictionary = {}
		if ring == 1:
			row = (lc.get("ring1", []) as Array)[int(c["i"])]
		elif ring == 2:
			row = (lc.get("ring2", []) as Array)[int(c["i"])]
		if not row.is_empty():
			at_of[String(row.name)] = c0 + Vector2(c["at"])
	# the rules on: the centre -> each cell the rule reads (04 runs outward, every arrow
	# away from the centre: a light + near rule is two arrows, one to each)
	var told: PackedStringArray = PackedStringArray()
	for rule in lc.get("rules", []):
		var names: Array = (rule as Array).filter(func(n): return at_of.has(String(n)))
		for k in range(names.size()):
			if inward:
				_arrow(at_of[String(names[k])], c0)
			else:
				_arrow(c0, at_of[String(names[k])])
		told.append("+".join(PackedStringArray(names)))
	_tell_rules(told)
	_ladder(comb["pattern"])
	for c: Dictionary in cells:
		var at: Vector2 = c0 + Vector2(c["at"])
		var ring: int = int(c["ring"])
		var box_r: Rect2 = Rect2(at - Vector2(s, s) * 0.8, Vector2(s, s) * 1.6)
		if ring == 0:
			var pat: Dictionary = comb["pattern"]
			_cell(at, s, true, GOLD, false)
			Ico.add_to(self, at + Vector2(0, -s * 0.08), s * 0.42, _lines(pat))
			_metrics(at, s, pat)
			_hit(box_r, centre_action(v))
			continue
		var row: Dictionary = (lc.get("ring1", []) as Array)[int(c["i"])] if ring == 1 else (lc.get("ring2", []) as Array)[int(c["i"])]
		if row.is_empty():
			continue  # an empty place of ring 2: nothing is drawn there
		var st: String = String(row.get("state", "off"))
		var carded: bool = String(lc.get("card", "")) != "" and String(lc.get("card", "")) == String(row.get("card", ""))
		var rim: Color = GOLD if carded or bool(row.get("active", false)) else (RIM if st == "on" else RIM_DIM)
		_cell(at, s, st == "on", rim, st == "none")
		_sense_words(at, s, String(row.name), String(row.get("value", "")), st == "on")
		_summary(at, s, row)
		_hit(box_r, {"do": "sense", "sense": String(row.name)})
	return true


## The cell's name over its number: the name small, the number in its unit bold and bright.
func _sense_words(at: Vector2, s: float, name: String, value: String, lit: bool) -> void:
	var fs: int = Style.type_px(Style.SMALL, u)
	var w: float = s * 1.45
	text(Rect2(at + Vector2(-w / 2.0, -s * 0.5 - float(fs) * 0.7), Vector2(w, float(fs) * 1.4)), name, fs, Kit.INK if lit else Kit.MUTED, true, 1)
	if value != "":
		w = s * 1.6  # the hexagon is wider at its middle (1.9 s), a margin kept
		# (gd5) the number fits its hexagon whole: the size steps down until it does (never cut)
		var vfs: int = fs
		var floor_fs: int = maxi(6, int(float(fs) * 0.6))
		while vfs > floor_fs and Kit.width_of(value, vfs, Kit.bold()) > w:
			vfs -= 1
		text(Rect2(at + Vector2(-w / 2.0, -s * 0.08 - float(vfs) * 0.7), Vector2(w, float(vfs) * 1.4)), value, vfs, Kit.INK, true, 1, Kit.bold())


var _rules_told: String = "-"
func _tell_rules(told: PackedStringArray) -> void:
	var t: String = ",".join(told)
	if t != _rules_told:
		_rules_told = t
		print("hexy drawn: %s rules %s" % ["teach" if inward else "learn", t if t != "" else "none"])


