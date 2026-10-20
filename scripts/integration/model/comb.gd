extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (sh1) THE PATTERN HONEYCOMB'S READINGS, one builder for 03 Teach and 04
## Learn (owner: "Teach and Learn share one topology and one metric set").
## Centre = the pattern (the skill in hand on 03, the draft on 04); ring 1 =
## the six doors; ring 2 = the twelve inputs. Every cell carries the same three
## metrics: match 0..1 (null = no reading), count 0..3 (repetitions on 03,
## days on 04; 3 = habit), reward (a coin minted for it: bool). Everything is
## read from the tick; nothing is made up: a reading the build has no reader
## for is state "none" (drawn dashed).

## The six doors (v8 wireframe), each with the sense source (addon_share.SOURCES,
## the add-ons' "source" key) whose add-ons stand behind it; payment is the
## wallet, which no add-on source feeds ("").
const PORTS: PackedStringArray = Spine.PATTERN_PORTS
const PORT_SOURCE: Dictionary = Spine.PATTERN_SOURCE
## The twelve inputs and the sense key a tap records from (04's chips; "" none).
## (cl2, A22: "vision" read twice, a door and an input) the camera input is "camera", the door "vision".
const INPUTS: PackedStringArray = ["motion", "tilt", "light", "mic", "camera", "clock", "loc", "peer", "words", "baro", "sight", "body"]
const INPUT_SENSE: Dictionary = {"motion": Spine.SENSE_BODY, "mic": Spine.SENSE_SOUND, "camera": Spine.SENSE_SIGHT, "loc": Spine.SENSE_PLACE, "peer": Spine.SENSE_PEOPLE, "words": Spine.SENSE_PROMPT,
	"tilt": Spine.SENSE_BODY, "light": "", "clock": "", "baro": "", Spine.SENSE_SIGHT: Spine.SENSE_SIGHT, Spine.SENSE_BODY: Spine.SENSE_BODY}
## Inputs that say only that they report (no 0..1 reading): drawn on, never a match arc.
const PRESENCE_ONLY: PackedStringArray = ["tilt", "clock", "sight", "body", "baro"]
## (gd4) The reader whose level draws a cell's live trace (actions.gd readers_view);
## the barometer's cell is known only when the phone has one.
const TRACE_READER: Dictionary = {"tilt": "tilt", "baro": "baro", "body": "pose"}
## A skill's sense -> the door a learnt skill opens.
const SENSE_PORT: Dictionary = Spine.SENSE_PORT


static func _sig(m: Object, i: int) -> Variant:
	return m._signal_value(m.human_signals()[i])


## One input cell: {name, state "on" | "off" | "none", level 0..1 or null}.
static func input_cell(m: Object, name: String) -> Dictionary:
	var t: Dictionary = m.tick
	var v: Variant = null
	var known: bool = true
	match name:
		"motion": v = _sig(m, 2)
		"tilt":
			v = 1.0 if t.get("gravity") != null else null
		"light":
			v = clampf(float(t["lux"]) / 1000.0, 0.0, 1.0) if t.get("lux") is float or t.get("lux") is int else null
		"mic":
			v = _sig(m, 1)
			if v == null and t.get("mic_open") == true:
				v = 0.0
		"camera": v = _sig(m, 0)
		"clock":
			v = 1.0 if t.has("time_ms") else null
		"loc": v = _sig(m, 3)
		"peer":
			v = _sig(m, 4)
		"words": v = _sig(m, 5)
		"baro":
			var rb: Variant = m._dict("readers").get("baro")
			known = rb is Dictionary and bool((rb as Dictionary).get("ok", false))
			v = 1.0 if known and bool((rb as Dictionary).get("live", false)) else null
		"sight", "body":
			v = 1.0 if _addon_on(m, name) else null
			known = not _addons_of(m, name).is_empty()
			if name == "body":
				# (gd4) the front camera's pose reader (Live = BODY) stands on this cell too
				var rp: Variant = m._dict("readers").get("pose")
				if rp is Dictionary and bool((rp as Dictionary).get("ok", false)):
					known = true
					if bool((rp as Dictionary).get("live", false)):
						v = 1.0
	var perm: String = String(m._dict("permissions").get(INPUT_SENSE.get(name, ""), ""))
	if perm == "no reader":
		known = false
	var state: String = "none" if not known else ("on" if v != null else "off")
	# Presence is not a match: tilt, clock and the add-on cells report but carry no level.
	if name in PRESENCE_ONLY:
		v = null
	var level: Variant = clampf(float(v), 0.0, 1.0) if v != null else null
	if TRACE_READER.has(name) and state == "on":
		var rl: Variant = m._dict("readers").get(String(TRACE_READER[name]))
		if rl is Dictionary and (rl as Dictionary).get("level") != null:
			level = clampf(float((rl as Dictionary).level), 0.0, 1.0)
	return {"name": name, "state": state, "level": level,
		"match": clampf(float(v), 0.0, 1.0) if v != null else null, "count": 0, "reward": false, "sense": INPUT_SENSE.get(name, "")}


static func _addons_of(m: Object, source: String) -> Array:
	var out: Array = []
	var raw: Variant = m.tick.get("addons", [])
	for a in (raw if raw is Array else []):
		if a is Dictionary and String(a.get("source", "")) == source:
			out.append(a)
	return out


static func _addon_on(m: Object, source: String) -> bool:
	for a in _addons_of(m, source):
		if bool(a.get("on", false)):
			return true
	return false


## One door cell: {name, lit, addons [ids from the tick], match, count, reward}.
static func door_cell(m: Object, name: String) -> Dictionary:
	var src: String = String(PORT_SOURCE[name])
	var ids: Array = []
	for a in _addons_of(m, src):
		ids.append(String(a.get("id", "")))
	var lit: bool = _addon_on(m, src)
	if name == "chat":
		lit = lit or m.tick.get("voice_available") == true
	elif name == "payment":
		lit = m.tick.get("wallet") is Dictionary
	return {"name": name, "lit": lit, "addons": ids, "match": null, "count": 0, "reward": false}


## The honeycomb for `mode` "teach" | "learn". `pattern` = the centre's
## {name, lines (6, or [] when no signature is held), match, count, reward},
## `bound` = the door the pattern opens ("" none).
static func build(m: Object, pattern: Dictionary, bound: String) -> Dictionary:
	var doors: Array = []
	for d in PORTS:
		var c: Dictionary = door_cell(m, d)
		if d == bound:
			c["match"] = pattern.get("match")
			c["count"] = int(pattern.get("count", 0))
			c["reward"] = bool(pattern.get("reward", false))
			c["bound"] = true
		doors.append(c)
	var inputs: Array = []
	for n in INPUTS:
		inputs.append(input_cell(m, n))
	return {"pattern": pattern, "doors": doors, "inputs": inputs, "bound": bound}


## The door a skill row opens: its first sense with a door.
static func door_of(senses: Array) -> String:
	for s in senses:
		var d: String = String(SENSE_PORT.get(String(s).to_lower(), ""))
		if d != "":
			return d
	return ""
