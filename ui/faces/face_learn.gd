extends "res://ui/pattern_comb.gd"
## 04 Learn (sh1): the same honeycomb as 03 with every arrow flipped (door ->
## pattern -> inputs; equivariant under the flip). The centre is the draft:
## a tap records (or keeps a finished one); an input cell picks the sense it
## records from (motion / tilt / body -> body, mic -> sound; the others say they
## have no skill reader yet). While recording or reviewing it is the opened
## frame: stations ask through a door / do it / inputs confirm / day counted /
## habit at 3 / body grows.
## (gd1) While recording the centre is the recorder: a ring that fills once every
## RING_S seconds (a pulse ring beats each second) and the elapsed m:ss inside;
## paused, the ring stands still, dashed. The next action is the guide line under
## the comb (learn.gd guide, drawn by the chat).

## One turn of the recording ring, s.
const RING_S: float = 10.0
var _ring_told: String = ""


func _init() -> void:
	super()
	inward = false


## (gd2) A draft Hexy catches by itself stays on the honeycomb: its cell is the reading.
func opened(v: Dictionary) -> bool:
	if bool(v.get("auto", false)):
		return false
	return String(v.get("phase", "idle")) in ["recording", "captured", "saving"] or String(v.get("state", "")) in ["paused", "finished"]


## (gd2) No record button: the centre keeps a caught set (save), and otherwise opens the
## card of the sense last used (motion at first), where Hexy catches by itself. A draft
## recorded the old way (from the chat) keeps its pause / resume on the centre.
func centre_action(v: Dictionary) -> Dictionary:
	var phase: String = String(v.get("phase", "idle"))
	if phase == "saving":
		return {}
	if phase == "captured":
		return {"do": "learn_keep"}
	if phase == "failed" and String(v.get("state", "")) == "finished":
		return {"do": "learn_record_discard"}
	if phase == "recording" and not bool(v.get("auto", false)):
		return {"do": "learn_record_pause"} if String(v.get("state", "")) == "recording" else {"do": "learn_record_resume"}
	return {"do": "sense", "sense": String(v.get("card_input", "motion"))}


func door_action(v: Dictionary, i: int) -> Dictionary:
	if (v.get("held", []) as Array).any(func(r): return r.door == PORTS[i]):
		return {"do": "learn_offer", "i": i}
	return {"do": "trace"}


## (gd5, owner on build 687: "19 overlapping cells with ~30 arrows mixing senses with
## concepts ... no numbers") 04'S OWN COMB: only the senses Hexy reads (comb.learn,
## sense.gd learn_comb), the doors are not on 04. Each cell: its name, its live number
## in its unit (the cover's 362 lx -> 0 lx is seen), its trace, its six edges six rule
## slots (lit = a rule on); dashed = no reader. Arrows only for the rules on: the centre
## to each cell the rule reads. No arrow fan otherwise.
func _closed(v: Dictionary, comb: Dictionary) -> void:
	var lc: Dictionary = comb.get("learn", {})
	if lc.is_empty():
		super._closed(v, comb)
		return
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
		print("hexy drawn: learn rules %s" % (t if t != "" else "none"))


## (gd2) A sense cell opens its card (sense.gd), every one of the twelve.
func input_action(v: Dictionary, i: int) -> Dictionary:
	return {"do": "sense", "sense": String(v["comb"]["inputs"][i].get("name", ""))}


func station_action(v: Dictionary, i: int) -> Dictionary:
	if i == 5 and String(v.get("state", "")) in ["recording", "paused"] and not bool(v.get("auto", false)):
		return {"do": "learn_record_finish"}
	return {"do": "mark", "k": i + 1}


func station(v: Dictionary) -> int:
	var phase: String = String(v.get("phase", "idle"))
	var n: int = 1
	if phase == "recording":
		n = 2
	if int(v.get("steps", 0)) > 0:
		n = 3
	if phase in ["captured", "saving"]:
		n = 4
	if phase == "saved":
		n = 5
	return n


## (gd1) The opened frame's centre while a draft is recorded or paused: the ring and the seconds.
func _centre_mark(v: Dictionary, c0: Vector2, R: float, row: Dictionary) -> void:
	var st: String = String(v.get("state", ""))
	if st not in ["recording", "paused"]:
		super._centre_mark(v, c0, R, row)
		_tell_ring(st)
		return
	var secs: float = float(v.get("elapsed")) if (v.get("elapsed") is float or v.get("elapsed") is int) else 0.0
	var r: float = R * 0.2
	var top: float = -PI / 2.0
	var live: bool = st == "recording"
	arc(c0, r, 0.0, TAU, TRACK, Style.STRUT * u)
	var turn: float = fmod(secs, RING_S) / RING_S
	if turn > 0.0:
		arc(c0, r, top, top + TAU * turn, GOLD if live else RIM, Style.STRUT * u)
	if live:
		# the beat: a thin ring just outside, on every other second
		if int(v.get("pulse", 0)) % 2 == 0:
			circle(c0, r + 4.0 * u, Color(GOLD, 0.7), false, Style.LINE_W * u)
		circle(c0 + Vector2(0.0, -r - 4.0 * u), R * 0.02, GOLD, true)
	else:
		circle(c0, r + 4.0 * u, RIM, false, Style.LINE_W * u, 3.0 * u, 3.0 * u)
	var fs: int = Style.type_px(Style.SMALL, u) + int(4.0 * u)
	text(Rect2(c0 + Vector2(-R * 0.25, -float(fs) * 0.7), Vector2(R * 0.5, float(fs) * 1.4)), "%d:%02d" % [int(secs) / 60, int(secs) % 60], fs, Kit.INK, true, 1)
	_tell_ring(st)


func _tell_ring(st: String) -> void:
	if st != _ring_told:
		_ring_told = st
		if st in ["recording", "paused"]:
			print("hexy drawn: learn ring %s" % st)
