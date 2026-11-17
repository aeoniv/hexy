extends "res://ui/pattern_comb.gd"
## 03 Teach (sh1): the pattern honeycomb of ui/pattern_comb.gd with its arrows
## inward (inputs -> pattern -> door). The centre is the skill in hand; a tap on
## it practises it (opened frame: stations pick inputs / record / practise /
## match >= 0.7 held 2 s / door bound / done). A door cell picks the next held
## skill that opens that door; with none it says the match rule.
## (t9) Two more readings. The recorded movement: while a step is practised the centre
## shows the stored step's prototype window, one thin line per channel (gold), and the
## person's own last two seconds on the same lanes (ink): the movement to copy. The
## practice log: a row of dots at the foot, one per saved skill, drawn fainter the
## longer since it was practised (hollow = never); a gold core = a Hexy recognised it in
## practice; a gold ring = the skill in hand. A dot is a handle: it picks that skill.


## The practice log's row: on an arc at the foot of the disc, clear of the comb (COMB_FILL).
const DOT_RADIUS: float = 0.915
const DOT_STEP_DEG: float = 10.0
## A dot fades to this alpha after FADE_DAYS without practice.
const FADE_DAYS: float = 7.0
const FADE_MIN: float = 0.25

## Each dot / lesson reading is logged when first drawn (the phone harness reads "hexy drawn:").
var _dots_told: Dictionary = {}
var _demo_told: String = ""
var _progress_told: String = ""


func _init() -> void:
	super()
	inward = true


func build(v: Dictionary) -> void:
	super.build(v)
	_dots(v)


## (gd6, owner yes) 03's comb is 04's: the senses with their live numbers, arrows only
## for the rules on (inward), a habit's edge gold; the practise handle is on the card.
func _closed(v: Dictionary, comb: Dictionary) -> void:
	if not _closed_senses(v, comb):
		super._closed(v, comb)


func opened(v: Dictionary) -> bool:
	return bool(v.get("practising", false))


func centre_action(v: Dictionary) -> Dictionary:
	var chosen: Dictionary = v.get("chosen", {})
	if chosen.get("allow", false):
		return {"do": "teach_allow"}
	if (v.get("cells", []) as Array).is_empty():
		return {"do": "teach_empty"}
	if opened(v) or chosen.is_empty() or chosen.get("offer", false):
		return {"do": "teach_centre"}
	return {"do": "skill", "row": chosen}


func door_action(v: Dictionary, i: int) -> Dictionary:
	var door: String = PORTS[i]
	var cells: Array = v.get("cells", [])
	var chosen: Dictionary = v.get("chosen", {})
	var start: int = cells.find(chosen)
	for k in range(1, cells.size() + 1):
		var row: Dictionary = cells[(start + k) % cells.size()]
		if not row.get("offer", false) and door_of(row.get("senses", [])) == door:
			return {"do": "skill", "row": row}
	return {"do": "match"}


## (gd2) A sense cell opens its card (sense.gd) on TEACH.
func input_action(v: Dictionary, i: int) -> Dictionary:
	return {"do": "sense", "sense": String(v["comb"]["inputs"][i].get("name", ""))}


func station_action(_v: Dictionary, i: int) -> Dictionary:
	return {"do": "dot", "i": i}


func station(v: Dictionary) -> int:
	if (v.get("chosen", {}) as Dictionary).is_empty():
		return 0
	var n: int = 2 if int(v.get("steps", 0)) > 0 else 1
	if bool(v.get("practising", false)):
		n = 3
	var m: Variant = v.get("match")
	if m != null and float(m) >= 0.7:
		n = 4
	if bool(v.get("glow", false)):
		n = 5
	if int(v.get("steps", 0)) > 0 and int(v.get("done", 0)) >= int(v.get("steps", 0)):
		n = 6
	return n


## (t9) The centre of the opened frame: the recorded movement and the person's own on the same lanes.
## With no stored prototype (an older record) the six-line signature stays: nothing is made up.
func _centre_mark(v: Dictionary, c0: Vector2, R: float, row: Dictionary) -> void:
	_progress(v, c0, R)
	var demo: Array = v.get("demo", [])
	if demo.is_empty():
		super._centre_mark(v, c0, R, row)
		return
	var live: Array = v.get("live", [])
	var w: float = R * 0.36
	var h: float = R * 0.34
	var n: int = demo.size()
	var slots: int = (demo[0] as Array).size()
	for k in range(n):
		var y: float = c0.y - h / 2.0 + (float(k) + 0.5) * h / float(n)
		var amp: float = h / float(n) * 0.45
		_lane(demo[k] as Array, Vector2(c0.x - w / 2.0, y), w, amp, 0, slots, Color(GOLD, 0.7))
		if k < live.size():
			_lane(live[k] as Array, Vector2(c0.x - w / 2.0, y), w, amp, maxi(0, slots - (live[k] as Array).size()), slots, Kit.INK)
	var told: String = "%s|%d" % [String(v.get("name", "")), int(v.get("step", 0))]
	if told != _demo_told:
		_demo_told = told
		print("hexy drawn: teach demo %s" % String(v.get("name", "")))


## (gd1) The practice's progress on the centre: the hold at the pass as a ring
## filling over MATCH_HOLD_S (gold once held), and "step k/n" at the circle's foot.
func _progress(v: Dictionary, c0: Vector2, R: float) -> void:
	var steps: int = int(v.get("steps", 0))
	if steps <= 0:
		return
	var r: float = R * 0.26 + 5.0 * u
	var top: float = -PI / 2.0
	var m: Variant = v.get("match")
	var held: float = float(v.get("held_s", 0.0)) if m != null and float(m) >= MATCH_PASS else 0.0
	arc(c0, r, 0.0, TAU, TRACK, Style.LINE_W * u)
	var f: float = clampf(held / 2.0, 0.0, 1.0)
	if f > 0.0:
		arc(c0, r, top, top + TAU * f, GOLD, Style.STRUT * u)
	var fs: int = Style.type_px(Style.SMALL, u)
	var k: int = clampi(int(v.get("step", 1)), 1, steps)
	text(Rect2(c0 + Vector2(-R * 0.2, R * 0.13), Vector2(R * 0.4, float(fs) * 1.4)), "%d/%d" % [k, steps], fs, Kit.INK, true, 1)
	var told: String = "%s|%d|%s" % [String(v.get("name", "")), k, "held" if f >= 1.0 else "hold"]
	if told != _progress_told:
		_progress_told = told
		print("hexy drawn: teach progress %d/%d %s" % [k, steps, "held" if f >= 1.0 else "holding" if f > 0.0 else "copying"])


## One lane: `vals` (0.5 = the lane's mid) at sample slots `from`.. of `slots` across `w` from `left`.
func _lane(vals: Array, left: Vector2, w: float, amp: float, from: int, slots: int, color: Color) -> void:
	if vals.size() < 2:
		return
	var pts: PackedVector2Array = PackedVector2Array()
	for i in range(vals.size()):
		var x: float = left.x + w * float(from + i) / float(maxi(1, slots - 1))
		var d: float = clampf((float(vals[i]) - 0.5) * 2.0, -1.25, 1.25)
		pts.append(Vector2(x, left.y - d * amp))
	polyline(pts, color, Style.LINE_W * u)


## (t9) The practice log, a row of dots on an arc at the foot of the disc.
func _dots(v: Dictionary) -> void:
	var dots: Array = v.get("dots", [])
	if dots.is_empty():
		return
	var c0: Vector2 = size / 2.0
	var rd: float = side() / 2.0
	var pr: float = rd * 0.032
	var step: float = deg_to_rad(minf(DOT_STEP_DEG, 100.0 / float(maxi(1, dots.size() - 1))))
	for i in range(dots.size()):
		var d: Dictionary = dots[i]
		var at: Vector2 = c0 + Vector2.from_angle(PI / 2.0 + (float(i) - float(dots.size() - 1) / 2.0) * step) * rd * DOT_RADIUS
		var days: float = float(d.get("days", -1.0))
		var alpha: float = FADE_MIN if days < 0.0 else clampf(1.0 - days / FADE_DAYS, FADE_MIN, 1.0)
		var ok: bool = d.get("available") != false
		circle(at, pr, Color(Style.LINE, alpha), days >= 0.0 and days < 1.0 and ok, Style.LINE_W * u, 0.0 if days >= 0.0 and ok else 2.0 * u, 2.0 * u)
		if bool(d.get("chosen", false)):
			circle(at, pr * 1.7, GOLD, false, Style.LINE_W * u)
		var taught: int = int(d.get("taught", 0))
		if taught > 0:
			circle(at, pr * 0.5, GOLD, true)
		hit(Rect2(at - Vector2.ONE * rd * 0.075, Vector2.ONE * rd * 0.15), {"do": "teach_pick", "i": i})
		var key: String = "%s|%d" % [String(d.get("name", "")), taught]
		if not _dots_told.has(key):
			_dots_told[key] = true
			print("hexy drawn: teach %s %s" % ["dot" if taught > 0 else "held", String(d.get("name", ""))])
