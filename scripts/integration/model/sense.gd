extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## (gd2, owner: "record what? learn and teach what? what about the other skills?")
## THE SENSE CARD'S READINGS, one builder for 03 Teach and 04 Learn (not a face, no
## TAPS: learn.gd answers the card's taps). A tap on a sense cell of the honeycomb
## opens that sense as a card over the comb; a tap outside it closes it:
##   header   the sense's name, its status (live / off / no sensor / allow) and its
##            live trace with the value in its unit
##   SKILLS   the saved skills of this sense: name, how well known (gd3: the fly's last
##            score when Hexy saw it, 0..5), "seen n×" (gd3: the times Hexy recognised
##            it), the yes k/5 to its trigger, mine / from <peer>, and its "then": the
##            trigger it is bound to (a chip that cycles them, trigger.gd); the picked
##            one's button [do] (gd3: [share] is gone, no share act exists: the mesh
##            advertises a skill at its save)
##   NEW SKILL  Hexy catching examples by itself (practice.gd auto capture): the
##            examples caught of EXAMPLES_NEEDED, their traces, then [name it] [discard]
##   TEACH    the practice streak (the habits' reward line, which every practised
##            skill feeds) and, while a skill of this sense is practised, its step
## Learn opens the card on NEW SKILL, Teach on TEACH (the focus: when the card does not
## fit, the other sections fold to their title line, a tap on one opens it).
## The CELL is the card's summary (cell()): a live trace inside the hexagon, its six
## edges six skill slots (lit = a known skill, brightness = how well known; partly
## drawn = a skill being caught, a third per example; dark = free), dashed = no reader.
## Everything is read from the tick and the model; nothing is made up: a reading the
## tick does not hold is left out.

## The cells that can learn in this build, and the sense they record (learn.gd can_record).
const LEARNS: Dictionary = {"motion": Spine.SENSE_BODY, "mic": Spine.SENSE_SOUND}
## (gd4, owner: "everything") THE HELD SENSES' CELLS, each with the senses it records
## (practice.gd LEVEL: a gesture or a state, the kind picked from the signal). The
## light cell carries its natural partner, the proximity sensor ("covered" = near AND
## dark: two senses, one skill); a partner the phone lacks is left out at the start
## (practice keeps only the senses on the rows). The reader each cell's card reads.
const HELD: Dictionary = {"light": ["light", "near"], "tilt": ["tilt"], "baro": ["baro"], "loc": ["loc"],
	"peer": ["peer"], "body": ["pose"]}
const READER: Dictionary = {"motion": "motion", "mic": "mic", "light": "light", "tilt": "tilt", "baro": "baro",
	"loc": "loc", "peer": "peer", "body": "pose", "clock": "clock"}
## What to do to show Hexy an example, per held cell.
const HINT: Dictionary = {"light": "cover the top of the phone, or change the light", "tilt": "tilt the phone and hold it",
	"baro": "go up or down a floor", "loc": "go somewhere and stay", "peer": "bring a Hexy near", "body": "hold a pose for the camera"}
## Why a cell with no skill reader cannot learn.
const CANNOT: Dictionary = {"camera": "the camera is read as your pose: the body cell",
	"words": "words are typed, not sensed", "sight": "an add-on sense: its add-on learns",
	"clock": "a time is set, not shown: a time skill comes later"}
## A skill without an input of its own shows on the cell of its first sense.
const SENSE_INPUT: Dictionary = {Spine.SENSE_BODY: "motion", Spine.SENSE_SOUND: "mic", Spine.SENSE_SIGHT: "camera",
	Spine.SENSE_PLACE: "loc", Spine.SENSE_PEOPLE: "peer", Spine.SENSE_PROMPT: "words"}
## The six edges of a cell: six skill slots.
const SLOTS: int = 6
## The how-well bar: segments, filled by the practices completed.
const WELL_SEGMENTS: int = 5
## Samples of a cell's live trace kept (one per tick).
const TRACE_N: int = 48
## After this long with nothing caught, NEW SKILL says nothing moved (the original's WAIT_MAX_S).
const WAIT_SAY_S: float = 6.0
const STATUS_LIVE: String = "live"
const STATUS_OFF: String = "off"
const STATUS_NONE: String = "no sensor"
const STATUS_ALLOW: String = "allow"
const SECTIONS: PackedStringArray = ["skills", "new", "teach"]


# --- the card's state (on the host model's meta) --------------------------------------------

## {face, input, section, pick} or {} when no card is open.
static func card(m: Object) -> Dictionary:
	var c: Variant = m.get_meta("sense_card", {})
	return c if c is Dictionary else {}


static func is_open(m: Object) -> bool:
	return not card(m).is_empty()


## Opens `input`'s card on the face shown: Learn on NEW SKILL, Teach on TEACH.
static func open(m: Object, input: String, now_ms: int) -> void:
	if not Comb.INPUTS.has(input):
		return
	m.set_meta("sense_card", {"face": int(m.state), "input": input, "section": "new" if int(m.state) == 4 else "teach", "pick": 0})
	m.set_meta("sense_start_why", "")
	m.set_meta("sense_last", input)
	step(m, now_ms)


## Closes the card: an auto draft still catching is dropped (a caught set waiting for
## its name stays: the chat's name card keeps it).
static func close(m: Object, _now_ms: int) -> void:
	_stop_catching(m)
	m.set_meta("sense_card", {})


static func set_section(m: Object, section: String, now_ms: int) -> void:
	var c: Dictionary = card(m)
	if c.is_empty() or not SECTIONS.has(section):
		return
	c["section"] = section
	m.set_meta("sense_card", c)
	m.set_meta("sense_start_why", "")
	if section != "new":
		_stop_catching(m)
	step(m, now_ms)


## Drops a draft still catching: as the tick shows it, or started since the last tick
## ("sense_catching": the tick may not show it yet). A caught set waiting for its name stays.
static func _stop_catching(m: Object) -> void:
	var t: Dictionary = m._dict("learn")
	var catching: bool = bool(t.get("auto", false)) and String(t.get("state", "")) == "recording"
	if (catching or bool(m.get_meta("sense_catching", false))) and m.saving == "":
		var r: Dictionary = m.act(Spine.ACT_LEARN_RECORD_DISCARD, {})
		if bool(r.get("ok", false)):
			m._draft_closed()
			m.log_line("catching stopped: " + String(t.get("input", "")))
	m.set_meta("sense_catching", false)


## Each tick and after a tap: a card left on another face closes; a card open on NEW
## SKILL of a sense that learns, with no draft, starts catching (practice.gd auto
## capture through learn_record_start {auto}); a refused start is kept as the card's
## why and not retried until the card or its section changes.
static func step(m: Object, now_ms: int) -> void:
	var c: Dictionary = card(m)
	if c.is_empty():
		return
	if int(c.get("face", 0)) != int(m.state):
		close(m, now_ms)
		return
	if String(m._dict("learn").get("state", "")) == "finished":
		m.set_meta("sense_catching", false)  # caught: it waits for its name, it is not dropped
	var input: String = String(c.get("input", ""))
	if String(c.get("section", "")) != "new" or not learns(input) or m.saving != "":
		return
	if not m._dict("learn").is_empty() or String(m.get_meta("sense_start_why", "")) != "":
		return
	if not can_record_input(m, input):
		return
	var senses: Array = (HELD[input] as Array).duplicate() if HELD.has(input) else [String(LEARNS[input])]
	m.set_meta("learn_saving", false)
	m.set_meta("learn_proposed", false)
	m.set_meta("learn_failed", false)
	m.folded.erase(4)
	m.learn_why = ""
	var r: Dictionary = m.act(Spine.ACT_LEARN_RECORD_START, {"senses": senses, "auto": true, "input": input})
	if bool(r.get("ok", false)):
		m.set_meta("sense_catching", true)
		m.log_line(String(r.get("reason", "")))
	else:
		m.set_meta("sense_start_why", String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "not built: learn_record_start")


## (gd4) Whether `input`'s cell learns at all in this build (motion, mic, the held cells).
static func learns(input: String) -> bool:
	return LEARNS.has(input) or HELD.has(input)


## The reader of `input`'s cell now ({} none): the tick's readers (actions.gd readers_view).
static func reader(m: Object, input: String) -> Dictionary:
	var r: Variant = m._dict("readers").get(String(READER.get(input, "")))
	return r if r is Dictionary else {}


## (gd4) Whether `input`'s cell can catch now: motion and mic by their grant (gd2); a
## held cell by its reader present and reading (place: a coarse fix now; peer: the
## mesh on; body: the camera on in Live).
static func can_record_input(m: Object, input: String) -> bool:
	if LEARNS.has(input):
		return _can_record(m, String(LEARNS[input]))
	if not HELD.has(input):
		return false
	var r: Dictionary = reader(m, input)
	return bool(r.get("ok", false)) and bool(r.get("live", false))


## Why a held cell cannot catch now ("" = it can).
static func held_why(m: Object, input: String) -> String:
	var r: Dictionary = reader(m, input)
	if r.is_empty():
		return "no reader for %s yet" % input
	if not bool(r.get("ok", false)):
		return String(r.get("why", ""))
	if not bool(r.get("live", false)):
		match input:
			"loc": return "no coarse fix now (allow place, then wait for a fix)"
			"peer": return "Hexys near are read once the mesh is on (Allow all)"
			"body": return "your pose is read while the camera is on in Live"
		return "no %s reading yet" % input
	return ""


## learn.gd can_record, without loading learn.gd.
static func _can_record(m: Object, sense: String) -> bool:
	if sense not in [Spine.SENSE_BODY, Spine.SENSE_SOUND] or m.rec_off.has(sense):
		return false
	if m._dict("permissions").get(sense) in ["denied", "no reader"]:
		return false
	return m._dict("grants").get(sense) == true


# --- the live traces -----------------------------------------------------------------------------

## One sample per input per tick into the model's sense_traces: the level 0..1, 0
## for an input that only says it reports, null for no reading (a gap in the line).
static func note_tick(m: Object) -> void:
	# (gd4) each time Learn comes up, every reader says what it reads (the boot lines
	# again, now with a reading): "hexy proof: reader <sense> ok=<bool> unit=<u> why=<..>"
	var was: int = int(m.get_meta("sense_face_was", 0))
	if int(m.state) == 4 and was != 4:
		for n in m._dict("readers"):
			var rd: Variant = m._dict("readers")[n]
			if rd is Dictionary and String((rd as Dictionary).get("line", "")) != "":
				ProofScript.raw(String(rd.line))
	m.set_meta("sense_face_was", int(m.state))
	var traces: Dictionary = m.sense_traces
	for name in Comb.INPUTS:
		var c: Dictionary = Comb.input_cell(m, name)
		var v: Variant = c.get("level")
		if v == null and String(c.get("state", "")) == "on":
			v = 0.0
		var row: Array = traces.get(name, [])
		row.append(v)
		if row.size() > TRACE_N:
			row = row.slice(row.size() - TRACE_N)
		traces[name] = row


static func trace(m: Object, input: String, n: int = TRACE_N) -> Array:
	var row: Array = (m.sense_traces as Dictionary).get(input, [])
	return row.slice(maxi(0, row.size() - n))


# --- readings -------------------------------------------------------------------------------------

## live / off / no sensor / allow, for one input.
static func status(m: Object, input: String) -> String:
	var c: Dictionary = Comb.input_cell(m, input)
	if String(c.get("state", "")) == "none":
		return STATUS_NONE
	if HELD.has(input):
		var r: Dictionary = reader(m, input)
		if not r.is_empty():
			return STATUS_NONE if not bool(r.get("ok", false)) else (STATUS_LIVE if bool(r.get("live", false)) else STATUS_OFF)
	var sense: String = String(Comb.INPUT_SENSE.get(input, ""))
	if sense in [Spine.SENSE_BODY, Spine.SENSE_SOUND, Spine.SENSE_SIGHT] and (m._dict("grants").get(sense) != true or m._dict("permissions").get(sense) == "denied"):
		return STATUS_ALLOW
	return STATUS_LIVE if String(c.get("state", "")) == "on" else STATUS_OFF


## The value now in its unit ("" without a reading in a unit).
static func value_text(m: Object, input: String) -> String:
	var t: Dictionary = m.tick
	var now: Dictionary = m._dict("sense_now")
	# (gd4) the readers' own value in its unit (the light cell with its partner)
	var rd: Dictionary = reader(m, input)
	if input == "light" and String(rd.get("text", "")) != "":
		var near: Variant = m._dict("readers").get("near")
		var nt: String = String((near as Dictionary).get("text", "")) if near is Dictionary else ""
		return String(rd.text) + (" · " + nt if nt != "" else "")
	if input in ["tilt", "baro", "loc", "peer", "body", "clock"] and String(rd.get("text", "")) != "":
		return String(rd.text)
	match input:
		"motion":
			if now.get("accel_ms2") is float:
				var st: Variant = m._dict("readers").get("steps")
				var stt: String = String((st as Dictionary).get("text", "")) if st is Dictionary else ""
				return ("%.1f m/s²" % float(now["accel_ms2"])) + (" · " + stt if stt != "" else "")
		"mic":
			if now.get("sound") is float:
				return "%d %%" % roundi(float(now["sound"]) * 100.0)
		"light":
			if t.get("lux") is float or t.get("lux") is int:
				return "%d lx" % roundi(float(t["lux"]))
		"tilt":
			var g: Variant = t.get("gravity")
			if g is Vector3 and (g as Vector3).length() > 0.0:
				return "%d°" % roundi(rad_to_deg((g as Vector3).angle_to(Vector3(0.0, -1.0, 0.0))))
	var c: Dictionary = Comb.input_cell(m, input)
	if c.get("level") != null:
		return "%d %%" % roundi(float(c["level"]) * 100.0)
	return ""


## The input a skill row shows on: its own (a skill caught on a cell), else its first sense's cell.
static func input_of(row: Dictionary) -> String:
	if String(row.get("input", "")) != "":
		return String(row["input"])
	for s in row.get("senses", []):
		var i: String = String(SENSE_INPUT.get(String(s).to_lower(), ""))
		if i != "":
			return i
	return ""


## The peer's said name for a skill's origin ("" = mine).
static func from_name(m: Object, from_id: String) -> String:
	if from_id == "":
		return ""
	for p in m._list("peers"):
		if p is Dictionary and String(p.get("id", "")) == from_id and String(p.get("name", "")) != "":
			return String(p["name"])
	return from_id.substr(0, 8)


## The saved skills of `input`: [{name, from, examples, done, well, available, why,
## then, seen, confirmed, score, watch}] (gd3: well = the last score x 5, rounded;
## watch = why Hexy cannot watch for it, "" when it can).
static func skills_of(m: Object, input: String) -> Array:
	var done: Dictionary = {}
	for d in m._list("teach_dots"):
		if d is Dictionary:
			done[String(d.get("name", ""))] = int(d.get("done", 0))
	var out: Array = []
	for r in m._list("skills"):
		if not (r is Dictionary) or input_of(r) != input:
			continue
		var name: String = String(r.get("name", ""))
		var n: int = int(done.get(name, 0))
		var score: Variant = r.get("score") if (r.get("score") is float or r.get("score") is int) else null
		out.append({"name": name, "from": from_name(m, String(r.get("from_id", ""))), "examples": int(r.get("examples", 0)),
			"done": n, "well": roundi(clampf(float(score), 0.0, 1.0) * float(WELL_SEGMENTS)) if score != null else 0,
			"available": r.get("available", true) != false, "why": String(r.get("why", "")) if r.get("why") != null else "",
			"then": String(r.get("then", "")), "then_words": String(Trigger.ASK_WORDS.get(String(r.get("then", "")), "")), "seen": int(r.get("seen", 0)), "confirmed": int(r.get("confirmed", 0)),
			"score": score, "watch": String(r.get("watch", "")) if r.get("watch") != null else "",
			"kind": String(r.get("kind", "gesture")), "held": r.get("held") == true})
	return out


## The draft caught on `input` now ({} none): the learn state of an auto draft of this input.
static func draft_of(m: Object, input: String) -> Dictionary:
	var t: Dictionary = m._dict("learn")
	if bool(t.get("auto", false)) and String(t.get("input", "")) == input:
		return t
	return {}


## THE CELL'S SUMMARY: {skills, slots [SLOTS x {kind known|caught|free, level 0..1}],
## reader, trace, skill_match}. A known skill's level is how well known (0.35 .. 1 by
## its last score); the slot after them, while this input catches, is the share
## caught. (gd3, gd2 check D5) skill_match: the best last score of this input's skills
## (the fly's, when Hexy saw one), null without one: the cell's match gauge.
static func cell(m: Object, input: String) -> Dictionary:
	var rows: Array = skills_of(m, input)
	var slots: Array = []
	for k in range(SLOTS):
		if k < rows.size():
			slots.append({"kind": "known", "level": 0.35 + 0.65 * float(int(rows[k].well)) / float(WELL_SEGMENTS)})
		else:
			slots.append({"kind": "free", "level": 0.0})
	var d: Dictionary = draft_of(m, input)
	if not d.is_empty() and rows.size() < SLOTS:
		var needed: int = maxi(1, int(d.get("needed", 3)))
		slots[rows.size()] = {"kind": "caught", "level": clampf(float((d.get("examples", []) as Array).size()) / float(needed), 0.0, 1.0)}
	var c: Dictionary = Comb.input_cell(m, input)
	var best: Variant = null
	for r in rows:
		if r.score != null and (best == null or float(r.score) > float(best)):
			best = float(r.score)
	return {"skills": rows.size(), "slots": slots, "reader": String(c.get("state", "")) != "none", "trace": trace(m, input, 16),
		"skill_match": best}


## Each input cell of a honeycomb dressed with its summary (03 and 04's views).
static func dress(m: Object, comb: Dictionary) -> void:
	for c: Dictionary in comb.get("inputs", []):
		var s: Dictionary = cell(m, String(c.get("name", "")))
		c["slots"] = s.slots
		c["skills"] = s.skills
		c["reader"] = s.reader
		c["trace"] = s.trace
		c["skill_match"] = s.skill_match
	var open: Dictionary = card(m)
	comb["card"] = String(open.get("input", ""))


# --- the card ----------------------------------------------------------------------------------

## The card's view ({} when none is open on the face shown).
static func view(m: Object) -> Dictionary:
	var c: Dictionary = card(m)
	if c.is_empty() or int(c.get("face", 0)) != int(m.state):
		return {}
	var input: String = String(c.get("input", ""))
	var rows: Array = skills_of(m, input)
	var pick: int = clampi(int(c.get("pick", 0)), 0, maxi(0, rows.size() - 1))
	for i in range(rows.size()):
		rows[i]["picked"] = i == pick
	var st: String = status(m, input)
	return {"face": int(c.get("face", 0)), "input": input, "title": input.to_upper(), "status": st,
		"value": value_text(m, input), "trace": trace(m, input), "focus": String(c.get("section", "new")),
		"skills": rows, "pick": pick, "slots": SLOTS, "near": _near(m),
		"new": new_view(m, input, st), "teach": teach_view(m, input, rows, pick)}


static func _near(m: Object) -> Array:
	var out: Array = []
	for p in m._list("peers"):
		if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
			out.append(String(p.get("name", p.get("id", ""))))
	return out


## NEW SKILL: {learns, phase, caught, needed, traces, text, name, level, moving}.
## phase  cannot · allow · refused · waiting · captured · saving · failed
static func new_view(m: Object, input: String, st: String) -> Dictionary:
	var out: Dictionary = {"learns": learns(input), "phase": "cannot", "caught": 0, "needed": 3, "traces": [],
		"text": String(CANNOT.get(input, "this sense cannot learn yet")), "name": "", "level": null, "moving": false, "kind": null}
	if not learns(input):
		return out
	if HELD.has(input):
		var why: String = held_why(m, input)
		if why != "":
			out.text = why
			if st == STATUS_NONE:
				out.learns = false  # the phone lacks it: the cell stays dashed with its reason
			else:
				out.phase = "refused"
			return out
	var sense: String = String(LEARNS.get(input, ""))
	var what: String = "the movement" if sense == Spine.SENSE_BODY else ("the sound" if sense == Spine.SENSE_SOUND else String(HINT.get(input, "the change")))
	if not HELD.has(input) and (st == STATUS_ALLOW or not _can_record(m, sense)):
		out.phase = "allow"
		out.text = "allow %s first" % ("motion" if sense == Spine.SENSE_BODY else "sound")
		if m._dict("permissions").get(sense) == "denied":
			out.text += " (Android's settings: denied)"
		return out
	var t: Dictionary = m._dict("learn")
	var d: Dictionary = draft_of(m, input)
	if m.saving != "" and not d.is_empty():
		out.phase = "saving"
		out.text = "saving %s" % String(m.saving)
		out.name = String(m.saving)
	if d.is_empty():
		var why: String = String(m.get_meta("sense_start_why", ""))
		if why != "":
			out.phase = "refused"
			out.text = why
		elif not t.is_empty():
			out.phase = "refused"
			out.text = "a recording is open: finish it first"
		else:
			out.phase = "waiting"
			out.text = "open NEW SKILL to catch %s" % what
		var learned: String = String(m.get_meta("learn_learned", ""))
		if learned != "" and m.get_meta("learn_saving", false):
			out.text = "%s is saved" % learned
		return out
	var ex: Array = d.get("examples", [])
	out.caught = ex.size()
	out.kind = d.get("kind")
	out.needed = int(d.get("needed", 3))
	out.traces = ex.map(func(e): return (e as Dictionary).get("trace", []))
	out.level = float(d.get("level", 0.0))
	out.moving = String(d.get("gate", "")) == "moving"
	if out.phase == "saving":
		return out
	if String(d.get("state", "")) == "finished":
		out.name = String(m.card_field).strip_edges()
		if out.name == "":
			out.name = proposed(m._list("skills"), input)
		if m.learn_why != "":
			out.phase = "failed"
			out.text = "not saved: %s" % String(m.learn_why)
		else:
			out.phase = "captured"
			out.text = ("%s? · %s" % [out.name, String(out.kind)]) if HELD.has(input) and out.kind != null else "%s?" % out.name
		return out
	out.phase = "waiting"
	var left: int = out.needed - out.caught
	if out.moving:
		out.text = "catching"
	elif bool(d.get("holding", false)):
		out.text = "%s held · let it go" % (String(out.kind) if out.kind != null else "state")
	elif out.caught == 0:
		if HELD.has(input):
			out.text = ("nothing changed yet: %s" % what) if float(d.get("waiting_s", 0.0)) >= WAIT_SAY_S else "%s, about 2 s" % what
		else:
			out.text = ("nothing moved yet: do %s" % what) if float(d.get("waiting_s", 0.0)) >= WAIT_SAY_S else "do %s once" % what
	else:
		out.text = "do it once more" if left == 1 else "do it %s more" % ("twice" if left == 2 else str(left) + " times")
		if HELD.has(input) and out.kind != null:
			out.text = "%s · %s" % [String(out.kind), out.text]
	return out


## TEACH: {} without habits data; else {skill, run, days, habit, step, steps, match}.
static func teach_view(m: Object, _input: String, rows: Array, pick: int) -> Dictionary:
	var lines: Variant = m._dict("habits").get("lines")
	if not (lines is Dictionary):
		return {}
	var row: Variant = (lines as Dictionary).get(1, (lines as Dictionary).get("1"))
	if not (row is Dictionary) or not (row.get("run") is int or row.get("run") is float):
		return {}
	var days: Variant = m.settings.get("k")
	var k: int = int(days) if (days is int or days is float) and int(days) >= 1 else 3
	var out: Dictionary = {"skill": String(rows[pick].name) if pick < rows.size() else "", "run": int(row.run), "days": k,
		"habit": bool(row.get("habit", false)), "step": 0, "steps": 0, "match": null}
	var p: Dictionary = m._dict("teach")
	for r in rows:
		if String(r.name) == String(p.get("skill", "")) and String(r.name) != "":
			out.skill = String(r.name)
			out.step = int(p.get("step", 0))
			out.steps = int(p.get("steps", 0))
			out.match = p.get("match")
	return out


## The proposed name of a caught skill: "<Input> <n>", the first n not taken.
static func proposed(skills: Array, input: String) -> String:
	var names: Array = skills.map(func(s): return String(s.get("name", "")).to_lower())
	var n: int = 1
	while names.has(("%s %d" % [input.capitalize(), n]).to_lower()):
		n += 1
	return "%s %d" % [input.capitalize(), n]
