extends RefCounted
## 07 REFLECT: the compass plate, supplied history and the cast's why.
## Compatibility keys and old tap ids remain for the split model's callers.
## Per-host metadata holds marker predecessors and the tapped dial/cast.

const KingWenScript = preload("res://scripts/logic/q6/king_wen.gd")
const Graph = preload("res://scripts/logic/q6/graph.gd")
const Distances = preload("res://scripts/logic/q6/dials.gd")
const DyadScript = preload("res://scripts/logic/q6/dyad.gd")
const CastScript = preload("res://scripts/logic/q6/cast.gd")
## (port batch 5) the original engine: ix64-hexy hexagram.gd (King Wen) and reading_words.gd (names).
const HexagramScript = preload("res://scripts/logic/q6/hexagram.gd")
const WordsScript = preload("res://scripts/logic/voice/reading_words.gd")
const ProofFloor = preload("res://scripts/logic/floor/proof.gd")
## (gd6 Reflect redesign) the controller, the rave wheel's order and the mandala's six words.
const CtlScript = preload("res://scripts/integration/reflect_oracle.gd")
const Huohoutu = preload("res://scripts/logic/q6/huohoutu_data.gd")
const MandalaWords = preload("res://scripts/integration/mandala_words.gd")
const Hour = preload("res://scripts/logic/q6/hour_figure.gd")

## extras.ts SECTIONS (07).
const SECTIONS: PackedStringArray = ["pair", "becoming", "neighbours", "symmetries", "board", "time"]
## extras.ts TRI / TRI_NAME.
const TRI: Dictionary = {"111": "☰", "110": "☱", "101": "☲", "100": "☳", "011": "☴", "010": "☵", "001": "☶", "000": "☷"}
const TRI_NAME: Dictionary = {"111": "Qian", "110": "Dui", "101": "Li", "100": "Zhen", "011": "Xun", "010": "Kan", "001": "Gen", "000": "Kun"}

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["goto", "scroll", "hline", "tri", "kw", "nbr", "receipt", "rf_read", "rf_cast", "rf_dial", "rf_pair", "rf_today",
	"rf_gate", "rf_hour", "rf_line", "rf_hex", "rf_need", "rf_back", "rf_fore", "rf_tend", "rf_grow"]
## The existing seventh state's card kind.
const CARDS: PackedStringArray = ["why"]


## 07 iching: the pair (human, hexy), the neighbours of hexy, and -- once the
## journal holds receipts -- the time section: the receipts, newest first.
static func view(m: Object) -> Dictionary:
	var x: Variant = bits(m.tick.get("X"))
	var h: Variant = bits(dict(m.tick.get("hour")).get("bits"))
	var moving: Variant = m.tick.get("moving")
	var neighbours: Array[Dictionary] = []
	for i in range(6):
		var nb: Dictionary = {"line": i + 1, "need": m.STRUTS[i]["need"]}
		if x != null:
			var b: int = Graph.neighbors(int(x))[i]
			nb["bits"] = b
			nb["number"] = KingWenScript.number(b)
			nb["name"] = KingWenScript.name(b)
		neighbours.append(nb)
	var drawn: PackedStringArray = ["pair", "neighbours"]
	var history: Array = receipts_history(m)
	if not history.is_empty():
		drawn.append("time")
	var out: Dictionary = {"kind": "iching", "absent": x == null and h == null,
		"H": _figure(h, null), "X": _figure(x, moving), "neighbours": neighbours, "drawn": drawn,
		"section": clampi(m.section, 0, drawn.size() - 1), "unfed_note": m.unfed_note(), "history": history,
		"journal": "journal empty" if history.is_empty() else "%d receipts" % int(m.tick.get("receipts_count", history.size()))}
	out.merge(plate(m, x, h))
	out["rw"] = wheel_view(m)
	return out


## (gd6 Reflect redesign) what the new face draws: the wheel, the hours, the cast (future /
## building / past), forecast, tendency, growth and the mandala's six needs.
static func wheel_view(m: Object) -> Dictionary:
	var out: Dictionary = CtlScript.of(m).snapshot()
	out["gates"] = Huohoutu.HEAD_SEQUENCE
	var hours: Array = []
	for k in range(12):
		hours.append(int(Hour.reading_of_seconds(posmod(k * 7200 - 3600, 86400)).king_wen))
	out["hour_numbers"] = hours
	var f: Variant = bits(dict(m.tick.get("forecast_today")).get("figure"))
	out["forecast"] = null if f == null else KingWenScript.number(int(f))
	var g: Dictionary = dict(m.tick.get("growth"))
	out["growth"] = g.get("phase")
	var needs: Variant = m.tick.get("needs")
	var levels: Array = []
	for i in range(6):
		var lv: Variant = (needs as Array)[i] if needs is Array and (needs as Array).size() == 6 else null
		levels.append(float(lv) if lv is float or lv is int else null)
	out["needs"] = levels
	out["need_names"] = MandalaWords.need_names()
	out["focus"] = m.get_meta("reflect_focus") if m.has_meta("reflect_focus") else ""
	return out


## One short line for one touch of the new face; prints the reflect_tap proof.
static func wheel_tap(m: Object, a: Dictionary, now_ms: int) -> void:
	var d: String = String(a.get("do", ""))
	var kind: String = d.trim_prefix("rf_")
	var id: String = str(a.get("id", a.get("i", "")))
	print("hexy proof: reflect_tap kind=%s id=%s" % [kind, id])
	var rw: Dictionary = CtlScript.of(m).snapshot()
	var w: Dictionary = rw.wheel
	var said: String = ""
	match d:
		"rf_gate":
			var g: int = int(a.get("id", 0))
			var who: PackedStringArray = []
			if int(w.sun.gate) == g:
				who.append("the Sun is here (line %d)" % int(w.sun.line))
			if int(w.moon.gate) == g:
				who.append("the Moon is here (line %d)" % int(w.moon.line))
			said = "Gate %d, %s%s." % [g, KingWenScript.name(KingWenScript.bits_of(g)), (": " + " and ".join(who)) if not who.is_empty() else ""]
		"rf_hour":
			var k: int = clampi(int(a.get("i", 0)), 0, 11)
			var r: Dictionary = Hour.reading_of_seconds(posmod(k * 7200 - 3600, 86400))
			var start: int = posmod(k * 2 - 1, 24)
			said = "%02d to %02d h: figure %d, %s%s." % [start, (start + 2) % 24, int(r.king_wen), r.name, ", the hour now" if k == int(w.hour) else ""]
		"rf_line" when m.has_meta("hexy_game") and is_instance_valid(m.get_meta("hexy_game")):
			# (game) the middle cell starts the one cast: six shakes, never six thumb taps
			if not bool(m.get_meta("hexy_game").call("casting")):
				m.get_meta("hexy_game").call("start_cast", "tap")
		"rf_line":
			var t: Dictionary = CtlScript.of(m).line_tap(now_ms)
			var now: Dictionary = CtlScript.of(m).snapshot().now
			if t.done and not now.is_empty():
				said = "Cast %d, %s%s." % [int(now.number), now.name, "" if int(now.becomes) == int(now.number) else "; it becomes %d, %s" % [int(now.becomes), now.becomes_name]]
			else:
				said = "Line %d of 6." % int(t.lines)
		"rf_hex":
			var which: String = String(a.get("id", ""))
			var r: Dictionary = rw.past if which == "past" else rw.now
			if r.is_empty():
				said = "No cast yet: tap the middle six times."
			elif which == "future":
				said = "Becomes %d, %s." % [int(r.becomes), r.becomes_name]
			else:
				said = "%s %d, %s." % ["Before:" if which == "past" else "Now:", int(r.number), r.name]
			if not r.is_empty():
				m.set_meta("reflect_focus", which)
		"rf_back":
			if m.has_meta("reflect_focus"):
				m.remove_meta("reflect_focus")
		"rf_need":
			var i: int = clampi(int(a.get("i", 0)), 0, 5)
			var names: Array = MandalaWords.need_names()
			var row: Dictionary = MandalaWords.row_named(String(names[i]))
			var lv: Variant = wheel_view(m).needs[i]
			said = "%s: %s%s." % [names[i], String(row.get("what", "")), "" if lv == null else ", now %d%%" % int(round(clampf(float(lv), 0, 1) * 100))]
		"rf_fore":
			var f: Variant = bits(dict(m.tick.get("forecast_today")).get("figure"))
			said = "Later today: no recorded hours yet." if f == null else "Later today: %d, %s." % [KingWenScript.number(int(f)), KingWenScript.name(int(f))]
		"rf_tend":
			var now2: Dictionary = rw.now
			said = "No tendency yet: cast again." if rw.tendency == null else "After %d you most often cast %d." % [int(now2.number), int(rw.tendency)]
		"rf_grow":
			var gr: Dictionary = dict(m.tick.get("growth"))
			said = "Growth: not read yet." if gr.is_empty() else "Growth phase %d of 5." % int(gr.get("phase", 1))
	if said != "":
		m.say_reflect(said, now_ms)


## The journal's receipts, newest first (read through the ring), at most 6.
static func receipts_history(m: Object) -> Array:
	var out: Array = []
	if m.ring == null or not is_instance_valid(m.ring):
		var rows: Variant = m.tick.get("receipts")
		return (rows as Array).slice(0, 6) if rows is Array else out
	var rc: Object = m.ring.get("receipts")
	if rc == null:
		return out
	var recs: Array = rc.get("records") if rc.get("records") is Array else []
	for i in range(recs.size() - 1, maxi(-1, recs.size() - 7), -1):
		var r: Dictionary = recs[i] if recs[i] is Dictionary else {}
		out.append({"act": String(r.get("act", "")), "need": String(r.get("need", "")), "applied": r.get("applied", false) == true,
			"day": String(r.get("day", ""))})
	return out


static func _figure(b: Variant, moving: Variant) -> Variant:
	if b == null:
		return null
	var v: int = int(b)
	var out: Dictionary = {"bits": v, "number": KingWenScript.number(v), "name": KingWenScript.name(v),
		"lower": _tri3(v & 7), "upper": _tri3((v >> 3) & 7),
		}
	if moving != null:
		out["moving"] = int(moving)
	return out


## A trigram (3 bits, line 1 lowest) as extras.ts TRI keys ("111" bottom→top).
static func _tri3(t: int) -> String:
	return "%d%d%d" % [t & 1, (t >> 1) & 1, (t >> 2) & 1]


## A figure's line i (0 = line 1) in words: "yang" or "yin", ", changing" when
## its moving mask says so. "" when the figure or its bits are absent: absent
## bits are no figure, never figure zero (every line yin).
static func hline_words(f: Variant, li: int) -> String:
	if not (f is Dictionary) or (f as Dictionary).get("bits") == null:
		return ""
	var fig: Dictionary = f
	var yang: bool = ((int(fig["bits"]) >> li) & 1) == 1
	var moving: Variant = fig.get("moving")
	var ch: bool = moving != null and ((int(moving) >> li) & 1) == 1
	return ("yang" if yang else "yin") + (", changing" if ch else "")


## The held cast is a reading in the existing why card, never on the plate.
static func card(m: Object) -> Dictionary:
	var c: Dictionary = dict(m.tick.get("cast"))
	var path: Dictionary = change(c.get("from"), c.get("figure"))
	if path.is_empty():
		return {}
	return {"visible": not m.folded.get(7, false), "kind": "why", "text":
		"Figure %d becomes figure %d.\n%d lines change." % [path.a, path.b, path.count],
		"accept": "Tell", "dismiss": "×", "field": false}


static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	m.say_reflect(String(c.get("text", "")), now_ms)
	return true


static func dismiss(_m: Object, _c: Dictionary, _now_ms: int) -> bool:
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	if String(a.get("do", "")) in ["rf_gate", "rf_hour", "rf_line", "rf_hex", "rf_need", "rf_back", "rf_fore", "rf_tend", "rf_grow"]:
		wheel_tap(m, a, now_ms)
		return {}
	match String(a.get("do", "")):
		"rf_read":
			m.say_reflect(reading(v, a), now_ms)
		"rf_cast":
			var result: Dictionary = m.act("cast")
			if result.get("ok") == true:
				m._now_ms = now_ms
				m.set_meta("reflect_cast_started", now_ms)
				m.folded[7] = false
				if result.get("cast") is Dictionary:
					m.tick["cast"] = result.cast.duplicate(true)
					m.say_reflect("Cast figure %d; lines %s" % [result.cast.figure, line_digits(int(result.cast.figure))], now_ms)
			else:
				m.say_reflect(String(result.get("reason", "Cast absent")), now_ms)
		"rf_pair":
			var pair_id: String = String(a.get("id", ""))
			var shown: bool = false
			for d: Dictionary in pair_dials(m.tick):
				if d.id == pair_id:
					shown = true
					var lines: String = line_list(d.lines)
					var fed: Variant = fed_lines(m.tick)
					print("hexy proof: pair_dial %s mine=%d theirs=%d differ=%d lines=%s fed=%s" % [d.id.substr(0, 8), d.a, d.b, d.count, lines,
						"none" if fed == null else "%d/6" % int(fed)])
					ProofFloor.raw(pair_proof(d))
					m.say_reflect("%d lines differ: %s. My figure %d; theirs %d.%s" % [d.count, lines, d.a, d.b,
						" None of my lines has been fed since launch, so my figure is the resting one." if fed == 0 else ""], now_ms)
			if not shown:
				var why: String = pair_why(m.tick, pair_id)
				print("hexy proof: pair_dial %s absent why=%s" % [pair_id.substr(0, 8), why])
				m.say_reflect(why, now_ms)
		"rf_today":
			var f: Dictionary = dict(m.tick.get("forecast_today"))
			var figure: Variant = bits(f.get("figure"))
			var flat: bool = figure != null and f.get("distinct") != null and int(f.get("distinct")) == 1
			print("hexy proof: forecast today %s history=%d distinct=%s now=%s" % [str(figure) if figure != null else "none", int(f.get("history", 0)),
				str(f.get("distinct")) if f.get("distinct") != null else "none", str(f.get("now")) if f.get("now") != null else "none"])
			m.say_reflect(("Later today: figure %d.%s" % [int(figure), " Every one of the %d recorded hours read figure %d." % [int(f.get("history", 0)), int(f.get("now"))] if flat else ""])
				if figure != null else String(f.get("reason", "Later today: no recorded history.")), now_ms)
		"rf_dial":
			var index: int = clampi(int(a.get("i", 0)), 0, 2)
			m.set_meta("reflect_dial", index)
			var d: Dictionary = v["reflect_dials"][index]
			m.say("Figure %d to %d: %d lines differ\nArc joins their places on the wheel" % [d.a, d.b, d.count]
				if not d.absent else "Figures absent\nNo distance", now_ms)
		"goto":
			var sec: String = String(a["sec"])
			var drawn: PackedStringArray = v.get("drawn", PackedStringArray())
			var at2: int = drawn.find(sec)
			if at2 < 0:
				m.say("%s: — (journal empty)" % sec, now_ms)
			else:
				m.section = at2
		"scroll":
			var dr: PackedStringArray = v.get("drawn", PackedStringArray())
			var by: int = int(a["by"])
			# At the first / last section a swipe leaves the face (the
			# prototype's [data-scroll] would trap the person in 07).
			if (by < 0 and m.section <= 0) or (by > 0 and m.section >= dr.size() - 1):
				m.section = 0
				m.flip_time(-1.0 if by > 0 else 1.0, now_ms)
			else:
				m.section = clampi(m.section + by, 0, dr.size() - 1)
		"hline":
			var f: Variant = v[String(a["who"])]
			var li: int = int(a["i"])
			var words: String = hline_words(f, li)
			if words == "":
				m.say("line %d: — (%s)" % [li + 1, m._human_why(li) if String(a["who"]) == "H" and m._human_why(li) != "" else "no hexagram yet"], now_ms)
			else:
				m.say("line %d: %s" % [li + 1, words], now_ms)
		"tri":
			m.say("%s = lines %s" % [a["name"], a["lines"]], now_ms)
		"kw":
			var f2: Variant = v[String(a["who"])]
			m.say("— (no hexagram yet)" if f2 == null else "#%d %s" % [int(f2["number"]), f2["name"]], now_ms)
		"nbr":
			if not m.hexy_here():
				m.say("%s: — (no brain pack)" % a["need"], now_ms)
			else:
				m.raise_card(now_ms, "", false)
		"receipt":
			var rr: Dictionary = a.get("row", {})
			m.say("%s → %s%s" % [rr.get("act", ""), rr.get("need", ""), " (applied)" if rr.get("applied", false) else ""], now_ms)
	return {}


static func dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func bits(value: Variant) -> Variant:
	return value if Distances.is_figure(value) else null


## The 64 -> 4096 -> 64 path and its geodesic belong to the app's Q6.
static func change(a: Variant, b: Variant) -> Dictionary:
	if bits(a) == null or bits(b) == null:
		return {}
	var out: Dictionary = Distances.pair(a, b)
	out["index"] = DyadScript.hypergram_index(a, b)
	out["reached"] = CastScript.transform(a, out.mask)
	out["path"] = Graph.path(a, out.mask)
	return out


static func wheel_angle(figure: int, start: float = 0.0) -> float:
	return Graph.wheel_index(figure, "head") * 360.0 / 64.0 + start


static func arc_distance(a: int, b: int, start: float = 0.0) -> float:
	var d: float = fposmod(wheel_angle(b, start) - wheel_angle(a, start), 360.0)
	return minf(d, 360.0 - d)


static func tendency(figure: Variant, previous: Variant) -> Variant:
	if bits(figure) == null:
		return null
	return {"light": 0.15 + 0.65 * Graph.popcount(figure) / 6.0,
		"lean": null if bits(previous) == null else signi(Graph.popcount(figure) - Graph.popcount(previous))}


static func move_opacity(age: int) -> float:
	return maxf(0.0, 1.0 - maxf(0, age) / 60000.0)


## Advance view animation using the caller's clock; return whether a redraw is needed.
static func tick(m: Object, now_ms: int) -> bool:
	m._now_ms = now_ms
	var x: Variant = bits(m.tick.get("X"))
	var old_x: Variant = m.get_meta("reflect_x", null) if m.has_meta("reflect_x") else null
	if x != null and old_x != null and x != old_x:
		m.set_meta("reflect_x_previous", old_x)
		m.set_meta("reflect_x_moved_at", now_ms)
	if x == null:
		for key in ["reflect_x", "reflect_x_previous", "reflect_x_moved_at"]:
			if m.has_meta(key):
				m.remove_meta(key)
	else:
		m.set_meta("reflect_x", x)
	var last: int = int(m.get_meta("reflect_tick_ms", now_ms))
	m.set_meta("reflect_tick_ms", now_ms)
	var active: bool = x != old_x
	var started: Variant = m.get_meta("reflect_cast_started") if m.has_meta("reflect_cast_started") else null
	if started != null and (now_ms - int(started) < 2800 or last - int(started) < 2800):
		active = true
	var moved_at: Variant = m.get_meta("reflect_x_moved_at") if m.has_meta("reflect_x_moved_at") else null
	if moved_at != null and (now_ms - int(moved_at) < 60000 or last - int(moved_at) < 60000):
		active = true
	return active


static func cast_step(started: Variant, now: int) -> int:
	return 0 if started == null else clampi(int(floor(float(now - int(started)) / 350.0)) + 1, 0, 8)


static func plate(m: Object, x: Variant, h: Variant) -> Dictionary:
	var previous_x: Variant = m.get_meta("reflect_x_previous") if m.has_meta("reflect_x_previous") else null
	var moved_at: Variant = m.get_meta("reflect_x_moved_at") if m.has_meta("reflect_x_moved_at") else null
	var markers: Dictionary = {}
	var birth: Dictionary = dict(m.tick.get("birth"))
	var cast: Dictionary = dict(m.tick.get("cast"))
	var supplied: Dictionary = {"hexy": x, "hour": h, "birth": bits(birth.get("figure")),
		"design": bits(dict(birth.get("design")).get("figure")), "cast": bits(cast.get("figure"))}
	for key: String in supplied:
		if supplied[key] != null:
			markers[key] = supplied[key]
	var old: Dictionary = m.get_meta("reflect_markers", {})
	var before: Dictionary = m.get_meta("reflect_before", {})
	for key: String in supplied:
		if not markers.has(key):
			before.erase(key)
		elif old.get(key) != markers[key]:
			before[key] = old.get(key)
	m.set_meta("reflect_markers", markers.duplicate())
	m.set_meta("reflect_before", before)
	var periods: Dictionary = dict(m.tick.get("periods"))
	var lived: Array = periods.get("lived", [])
	var today: Array = []
	var present: Variant = periods.get("present")
	for i in range(12):
		var row: Dictionary = dict(lived[i]) if i < lived.size() else {}
		if present == null or i > int(present):
			row = {}
		var ls: Array = row.get("lines", [])
		var lines: Array = []
		for j in range(6):
			var value: Variant = ls[j] if j < ls.size() else null
			lines.append(value if value is bool else null)
		today.append({"figure": bits(row.get("figure")), "lines": lines, "present": present == i,
			"phase": "absent" if present == null else ("lived" if i < int(present) else ("present" if i == int(present) else "future"))})
	var forecast: Array = []
	var predictions: Array = dict(m.tick.get("forecast")).get("periods", [])
	for i in range(12):
		forecast.append(dict(predictions[i]).duplicate(true) if i < predictions.size() else {})
	var score: Dictionary = dict(m.tick.get("forecast_score"))
	var score_fraction: Variant = null
	if score.get("lines_right") != null and float(score.get("of", 0)) > 0 and int(score.get("n", 0)) > 0:
		score_fraction = clampf(float(score.lines_right) / float(score.of), 0, 1)
	var df: Dictionary = dict(m.tick.get("dial_figures"))
	var dials: Array[Dictionary] = []
	for pair: Array in [[df.get("me"), df.get("hexy")], [df.get("world"), df.get("me")], [df.get("hexy"), df.get("world")]]:
		var d: Dictionary = Distances.pair(pair[0], pair[1])
		var segs: Array[bool] = []
		for i in range(6):
			segs.append(d.present and d.lines.has(i))
		d.merge({"absent": not d.present, "segments": segs, "needle": d.count if d.present else null,
			"label": str(d.count) if d.present else "", "name": ["human", "world", "hexy"][dials.size()],
			"who": ["user", "relation", "hexy"][dials.size()], "marks": ["", "", "", "", "", ""], "note": ""})
		dials.append(d)
	var angles: Array[float] = []
	for f in range(64):
		angles.append(wheel_angle(f))
	var heading: Variant = m.tick.get("heading")
	if not (heading is int or heading is float) or not is_finite(float(heading)):
		heading = null
	var started: Variant = m.get_meta("reflect_cast_started") if m.has_meta("reflect_cast_started") else null
	if started != null and m._now_ms - int(started) >= 2800:
		if m.has_meta("reflect_cast_started"):
			m.remove_meta("reflect_cast_started")
		started = null
	var age: Variant = null if moved_at == null else maxi(0, m._now_ms - int(moved_at))
	var pairs: Array[Dictionary] = pair_dials(m.tick)
	var peer_figures: Array = linked_figures(m.tick).map(func(peer): return peer.hexagram)
	# (sh1) reached = the becoming of the cast (the judgement's moving lines), not
	# A XOR B; the path A -> reached runs by those moving lines (Graph.path). The
	# A != B mask stays as the changing mask.
	var chg: Dictionary = change(x, h)
	var becoming: Variant = bits(m.tick.get("becoming"))
	if not chg.is_empty() and becoming != null:
		chg["reached"] = int(becoming)
		var mv: Variant = m.tick.get("moving")
		chg["path"] = Graph.path(int(x), int(mv)) if mv is int else [int(x), int(becoming)]
	# (sh1) the three casts: of me by shake (the cast), of the pair by meeting (my
	# figure and the first Hexy near's), of the day by time (the hour's figure).
	var casts: Array = [
		{"kind": "me", "a": cast.get("figure") if cast.get("figure") != null else x},
		{"kind": "pair", "a": x, "b": peer_figures[0] if not peer_figures.is_empty() else null},
		{"kind": "day", "a": h}]
	return {"pair_dials": pairs, "forecast_today": dict(m.tick.get("forecast_today")), "casts": casts, "markers": markers, "before": before.duplicate(), "seats": dict(m.tick.get("seats")).duplicate(true),
		"periods": today, "present": present, "forecast": forecast, "score": score_fraction,
		"heading": heading, "angles": angles, "change": chg, "previous": previous_x,
		"move_age": age, "move_opacity": move_opacity(int(age)) if age != null else 0.0, "cast": cast.duplicate(true),
		"cast_step": cast_step(started, m._now_ms), "reflect_dials": dials, "dial_figures": df.duplicate(true),
		"dial": m.get_meta("reflect_dial") if m.has_meta("reflect_dial") else null, "frame_rings": false,
		"peer_figures": peer_figures}


static func reading(v: Dictionary, a: Dictionary) -> String:
	var kind: String = String(a.get("kind", "cell"))
	var index: int = int(a.get("i", 0))
	var figure: Variant = null
	var previous: Variant = null
	var title: String = ""
	match kind:
		"cell":
			figure = index
			title = "Human %d x Hexy %d" % [index >> 3, index & 7]
		"seat":
			var seats: Dictionary = v.seats
			return "Seat %d: you %s; Hexy %s\nVotes held by the senses" % [index,
				str(dict(seats.get("human")).get("seat")), str(dict(seats.get("hexy")).get("seat"))]
		"period", "forecast":
			var rows: Array = v.periods if kind == "period" else v.forecast
			figure = rows[index].get("figure")
			previous = rows[index - 1].get("figure") if index > 0 else null
			title = "%s period %d" % ["Today" if kind == "period" else "Tomorrow", index + 1]
			if kind == "forecast" and rows[index].get("open") != null:
				var lean: Variant = rows[index].get("lean")
				title += ", %d open, %s" % [rows[index].open, "unknown trend" if lean == null else ("rising" if lean > 0 else ("falling" if lean < 0 else "level"))]
		"wheel":
			var fw: int = int(a.get("i", 0))
			return "Wheel place %d: figure %d, %s
Human %d x Hexy %d" % [int(a.get("tick", 0)), fw, KingWenScript.name(fw), fw >> 3, fw & 7]
		"trigram":
			var tg: int = int(a.get("i", 0))
			var key: String = _tri3(tg)
			return "%s: lines %s
One wedge step changes one line" % [TRI_NAME.get(key, ""), key]
		"marker":
			title = String(a.get("marker", ""))
			figure = v.markers.get(title)
			previous = v.before.get(title)
	return "%s: %s\n%s" % [title, "absent" if figure == null else "figure %d" % int(figure),
		"No earlier figure" if previous == null else "Moved from figure %d" % int(previous)]


## Current linked figures come from signed FIGURE adverts, never old history.
static func pair_dials(tk: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for peer: Dictionary in linked_figures(tk):
		var d: Dictionary = Distances.pair(bits(tk.get("X")), peer.hexagram)
		if d.present:
			d["id"] = String(peer.id)
			out.append(d)
	return out


## How many of my six lines were fed since launch (the tick's `fed` mask); null when the mask is absent.
static func fed_lines(tk: Dictionary) -> Variant:
	var fed: Variant = tk.get("fed")
	if not fed is Array or (fed as Array).size() != 6:
		return null
	return (fed as Array).filter(func(v): return v == true).size()


## Why a pair dial that was tapped has nothing to read now, in plain words.
static func pair_why(tk: Dictionary, id: String) -> String:
	var linked: bool = false
	var peers: Variant = tk.get("peers")
	for peer: Variant in (peers as Array) if peers is Array else []:
		if peer is Dictionary and String(peer.get("id", "")) == id and peer.get("linked") == true:
			linked = true
			if bits(peer.get("hexagram")) == null:
				return "Their figure has not arrived yet."
	if not linked:
		return "That Hexy is not linked now."
	return "My lines are not read yet, so there is no figure to compare."


## A known peer figure stays on the wheel even before my own lines are read.
static func linked_figures(tk: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var peers: Variant = tk.get("peers")
	if not peers is Array:
		return out
	for peer: Variant in peers:
		if peer is Dictionary and peer.get("linked") == true and bits(peer.get("hexagram")) != null and String(peer.get("id", "")) != "":
			out.append(peer)
	out.sort_custom(func(a, b): return a.id < b.id)
	return out


## Six bottom-first binary digits; line names shown to a person start at one.
static func line_digits(figure: int) -> String:
	var out: String = ""
	for i in range(6):
		out += str((figure >> i) & 1)
	return out


static func line_list(lines: Array) -> String:
	var out: PackedStringArray = []
	for i in lines:
		out.append(str(int(i) + 1))
	return ",".join(out) if not out.is_empty() else "none"


## (port batch 5) The pair's reading from the original engine: my figure is the cast, the lines
## that differ are its changing lines, theirs is the figure they lead to (ix64-hexy
## hexagram.gd numbers, reading_words.gd names).
static func pair_proof(d: Dictionary) -> String:
	var mine: int = HexagramScript.number(int(d.a))
	var theirs: int = HexagramScript.number(int(d.b))
	return "oracle_pair %s mine=%d %s · %s changing=%s result=%d %s · %s" % [String(d.id).substr(0, 8),
		mine, WordsScript.pinyin_of(mine), WordsScript.name_of(mine), line_list(d.lines),
		theirs, WordsScript.pinyin_of(theirs), WordsScript.name_of(theirs)]
