class_name HexyMsg
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## W8a — "msg + topic bus", the ROS shape without ROS.
##
## THE FLOOR (step B6, the hand-in layer fix): this schema is the one shared
## vocabulary, so it lives under every tech and loads nothing. It was mesh's
## (it sat in the mesh folder) and was handed into journal while mesh loads
## journal: a cycle. Any tech may load scripts/logic/floor/ (tests/test_layers.gd).
##
## Four message kinds, all plain Dictionaries so they cross the wmn wire and
## JSON.stringify/parse unchanged (no Vector2, no typed Array, no custom
## objects inside a msg -- ints, floats, Strings, bools, Arrays and
## Dictionaries only). This file only builds and checks dictionaries; it must
## never preload anything under scripts/brain or scripts/glass -- the glass
## only looks and the organs know topics, not each other.

const KIND_SENSE := Spine.RADIO.sense
const KIND_BODY := Spine.RADIO.body
const KIND_PHASE := Spine.RADIO.phase
const KIND_ACT := Spine.RADIO.act

# B11 room-clock wire block. Numbers are whole milliseconds on a named
# sender's local base, never a comparison against this phone's uptime.
const KIND_ROOM_CLOCK := Spine.RADIO.wmn_room_clock_1

static func clock_stamp(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) \
		and float(value) >= 0.0 and float(value) <= 9007199254740991.0 \
		and float(value) == floorf(float(value))

static func room_clock_valid(body: Dictionary) -> bool:
	if not body.get("chirp") is Dictionary:
		return false
	var p: Dictionary = body.chirp
	if not clock_stamp(p.get("s")) or not p.get("e") is Dictionary:
		return false
	for who in p.e:
		var pair: Variant = p.e[who]
		if not who is String or not pair is Array or pair.size() != 2:
			return false
		if not clock_stamp(pair[0]) or not clock_stamp(pair[1]):
			return false
	var room: Variant = p.get("room", {})
	if not room is Dictionary:
		return false
	if not room.is_empty():
		if not room.get("epoch") is String or room.epoch.is_empty():
			return false
		var bias: Variant = room.get("bias_ms")
		if not (bias is int or bias is float) or not is_finite(float(bias)):
			return false
		# (ck1) the pair rounds this phone stepped its bias to: id -> round id.
		var aligned: Variant = room.get("air", {})
		if not aligned is Dictionary:
			return false
		for who in aligned:
			if not who is String or not aligned[who] is String or String(aligned[who]).length() > 64:
				return false
	# (ck1) a pair round's own microphone stamps, per peer: {r, s: [4], o: [4] (b196: AirRound.TRAIN), u}.
	var air: Variant = p.get("air", {})
	if not air is Dictionary:
		return false
	for who in air:
		var a: Variant = air[who]
		if not who is String or not a is Dictionary or not a.get("r") is String or String(a.r).length() > 64:
			return false
		for k in ["s", "o"]:
			if not a.get(k) is Array or a[k].size() != 4:
				return false
			for v in a[k]:
				if not clock_stamp(v):
					return false
		var u: Variant = a.get("u")
		if not (u is int or u is float) or not is_finite(float(u)) or float(u) < 0.0:
			return false
	return true
# End B11 room-clock wire block.

const SENSE_ORGANS := ["ocelli", "halteres", "tarsi", "compound_eye", "antenna", "pheromone", "words"]
const ACT_DOORS := Spine.OUTS


## ---------------------------------------------------------------- Sense ----
## {kind:"sense", organ, door, t_ns, value, meta}
static func sense(organ: String, door: String, t_ns: int, value, meta: Dictionary = {}) -> Dictionary:
	return {
		"kind": KIND_SENSE,
		"organ": organ,
		"door": door,
		"t_ns": t_ns,
		"value": value,
		"meta": meta,
	}


## ----------------------------------------------------------------- Body ----
## THE ONE BODY SHAPE for store, wire and radar.
##
## {kind:"body", t_ns, bits:int|null, lines:Array[float]x6, heading_rad:float|null,
##  activity:Array[float]x8, glow:float|null, phase:String, stage:String}
## Null bits is a partial body: its six levels have not formed a figure.
##
## Field mapping, read from the code that exists today:
##  - bits         -> HexyStore.body["bits"] / body_bits() / HexyStore.set_body().
##                     Six lines, hexagram bits & 63. Also the wmn wire's
##                     "body" byte (Wmn.broadcast payload["body"]).
##  - lines[6]      -> Character._fullness (LINE_BODY..LINE_CONNECTION, 0..1
##                     each), the same six needs get_neuromodulators() reads
##                     out as dopamine/npf/octopamine/gaba/serotonin/
##                     fruitless. Independent of bits: bits is the hexagram
##                     the needs cast, lines are the needs themselves.
##  - heading_rad   -> FlyCentralComplex.current_heading via
##                     Character.get_fly_state()["heading_rad"]; also
##                     Wmn.peers()[x]["heading_rad"] (a peer's bio pulse).
##  - activity[8]   -> the calcium bump FlyCalciumRadar2D rebuilds from
##                     heading_rad + coherence (bump_of()); stored here
##                     pre-baked so a Body carries what the radar would show
##                     without needing the radar object.
##  - glow          -> get_fly_state()["coherence"] (0..1), also feeds
##                     activity's sharpness.
##  - phase         -> get_fly_state()["phase"] (circadian phase NAME today,
##                     e.g. "Day"/"Night") is a string, not 0..1 -- kept here
##                     as the String Character actually produces; the 0..1
##                     circadian fraction lives on the Phase message instead
##                     (see below), so nothing is invented that state() does
##                     not already hand out.
##  - stage         -> Character.stage(), the organism's own FIRST-PERSON stage
##                     machine (scripts/brain/fly_stage.gd): "" while nothing
##                     pulls, then "approach" / "refusal" / "reward". Written
##                     by the brain on every Body and read by the glass; the
##                     per-peer "stage" int on peers() is the journey chapter
##                     of somebody else's walk and is a different thing.
static func body(t_ns: int, bits: int, lines: Array, heading_rad: float,
		activity: Array, glow: float, phase: String, stage: String = "") -> Dictionary:
	var lines6: Array = lines.duplicate()
	lines6.resize(6)
	for i in 6:
		if lines6[i] == null:
			lines6[i] = 0.0
		lines6[i] = clampf(float(lines6[i]), 0.0, 1.0)
	var activity8: Array = activity.duplicate()
	activity8.resize(8)
	for i in 8:
		if activity8[i] == null:
			activity8[i] = 0.0
		activity8[i] = float(activity8[i])
	return {
		"kind": KIND_BODY,
		"t_ns": t_ns,
		"bits": int(bits) & 63,
		"lines": lines6,
		"heading_rad": heading_rad,
		"activity": activity8,
		"glow": clampf(glow, 0.0, 1.0),
		"phase": phase,
		"stage": stage,
	}


## Build a Body from a Character.get_fly_state()-shaped dict plus the store
## bits the hexagram is standing on. `fs` is exactly what
## Character.get_fly_state() returns (fly_brain.state() merged with
## get_neuromodulators()): heading_rad, coherence, phase (name), plus
## dopamine/npf/octopamine/gaba/serotonin/fruitless.
##
## The eight-wedge activity is rebuilt with the same cosine-hill formula
## FlyCalciumRadar2D.bump_of() uses, so body_to_radar_state() round-trips the
## same picture the radar would draw -- duplicated here on purpose so msg.gd
## never preloads scripts/brain.
static func body_from_fly_state(fs: Dictionary, bits: int, t_ns: int = 0,
		stage: String = "") -> Dictionary:
	var heading: float = float(fs.get("heading_rad", 0.0))
	var coherence: float = clampf(float(fs.get("coherence", 0.0)), 0.0, 1.0)
	var lines: Array = []
	for row: Dictionary in Spine.LINES:
		lines.append(float(fs.get(row.body_chemical, 0.0)))
	var activity := _bump_of(heading, coherence)
	return body(t_ns, bits, lines, heading, activity, coherence,
		String(fs.get("phase", "Day")), stage)


## The dict FlyCalciumRadar2D.set_state() accepts: heading_rad, coherence,
## is_startled, dopamine, serotonin, octopamine, gaba, acetylcholine (grep of
## fly_calcium_radar_2d.gd's `fs.get(` calls). A Body carries lines in the
## LINE_BODY..LINE_CONNECTION order (dopamine, npf, octopamine, gaba,
## serotonin, fruitless) -- acetylcholine (LINE_FOCUS) has no Body slot today,
## so it is passed through as 0.0; is_startled has no Body slot either and
## defaults false. Both are documented gaps, not silent inventions.
static func body_to_radar_state(b: Dictionary) -> Dictionary:
	var lines: Array = b.get("lines", [0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	return {
		"heading_rad": float(b.get("heading_rad", 0.0)),
		"coherence": float(b.get("glow", 0.0)),
		"is_startled": false,
		"dopamine": float(lines[0]) if lines.size() > 0 else 0.0,
		"serotonin": float(lines[4]) if lines.size() > 4 else 0.0,
		"octopamine": float(lines[2]) if lines.size() > 2 else 0.0,
		"gaba": float(lines[3]) if lines.size() > 3 else 0.0,
		"acetylcholine": 0.0,
	}


## The compact peer row Wmn.peers() puts on the wire: bits, heading_rad,
## phase, stage. cls/band/rssi/last_seen_ms are receiver-side (room
## presence), not part of the body itself, so they are not carried here.
static func body_to_wire(b: Dictionary) -> Dictionary:
	if b.get("bits") == null:
		return {}
	## (B6) THE SIX LINES RIDE TOO, each to a thousandth: the original sent the
	## six bits and dropped the six levels, so a received Body read all six
	## needs as zero (the fix the step names).
	var lines: Array = []
	for v in (b.get("lines", []) as Array):
		lines.append(snappedf(clampf(float(v), 0.0, 1.0), 0.001))
	return {
		"bits": (int(b["bits"]) & 63) if b.get("bits") != null else null,
		"lines": lines,
		"heading_rad": float(b.get("heading_rad", 0.0)),
		"phase": b.get("phase", null),
		"stage": b.get("stage", null),
		## GLOW RIDES BESIDE THE HEADING because a peer that is lit is a
		## different neighbour from a peer that is dim, and one float is a
		## price the presence pulse can pay. (see Wmn._presence_pulse)
		"glow": clampf(float(b.get("glow", 0.0)), 0.0, 1.0),
	}


## The inverse of body_to_wire(): a received peer row back into a (partial)
## Body. The six lines come back as sent (B6); the eight-wedge activity the
## wire never carried comes back zeroed. A row from a sender that put no lines
## on the wire (an older build) reads its lines as zero, as before. A row with
## no bits reads bits absent (null, a valid partial Body), never figure zero.
static func body_from_wire(row: Dictionary, t_ns: int = 0) -> Dictionary:
	var lines: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var sent: Variant = row.get("lines", [])
	if sent is Array and (sent as Array).size() == 6:
		lines = (sent as Array).duplicate()
	var got: Dictionary = body(t_ns, 0 if row.get("bits") == null else int(row["bits"]),
		lines,
		float(row.get("heading_rad", 0.0)),
		[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		float(row.get("glow", 0.0)),
		String(row.get("phase", "")) if row.get("phase") != null else "",
		String(row.get("stage", "")) if row.get("stage") != null else "")
	if row.get("bits") == null:
		got["bits"] = null
	return got


static func body_bits(b: Dictionary) -> Variant:
	return (int(b["bits"]) & 63) if b.get("bits") != null else null


static func body_from_bits(bits: int, t_ns: int = 0) -> Dictionary:
	return body(t_ns, bits, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
		0.0, [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0], 0.0, "")


## Same cosine-hill bump FlyCalciumRadar2D.bump_of() computes, kept local so
## msg.gd never preloads scripts/brain. See that function for the reasoning.
static func _bump_of(heading: float, coherence: float) -> Array:
	var out: Array = []
	var total: float = 0.0
	var sharp: float = 0.2 + 2.8 * clampf(coherence, 0.0, 1.0)
	for i in range(8):
		var ang: float = float(i) * TAU / 8.0
		var v: float = pow(maxf(0.0, 0.5 + 0.5 * cos(ang - heading)), sharp)
		out.append(v)
		total += v
	if total <= 0.0:
		return [0.125, 0.125, 0.125, 0.125, 0.125, 0.125, 0.125, 0.125]
	for i in range(8):
		out[i] = out[i] / total
	return out


## ---------------------------------------------------------------- Phase ----
## {kind:"phase", t_ns, seconds, day, weeks, life, together}
static func phase(t_ns: int, seconds: float, day: float, weeks: float,
		life: String, together: Array = []) -> Dictionary:
	return {
		"kind": KIND_PHASE,
		"t_ns": t_ns,
		"seconds": clampf(seconds, 0.0, 1.0),
		"day": clampf(day, 0.0, 1.0),
		"weeks": weeks,
		"life": life,
		"together": together.duplicate(),
	}


## ------------------------------------------------------------------ Act ----
## {kind:"act", t_ns, door, value, meta}
static func act(door: String, t_ns: int, value, meta: Dictionary = {}) -> Dictionary:
	return {
		"kind": KIND_ACT,
		"door": door,
		"t_ns": t_ns,
		"value": value,
		"meta": meta,
	}


## ------------------------------------------------------------- validate ----
static func kind_of(msg: Dictionary) -> String:
	return String(msg.get("kind", ""))


static func validate(msg: Variant) -> bool:
	if typeof(msg) != TYPE_DICTIONARY:
		push_error("HexyMsg.validate: not a Dictionary")
		return false
	var d: Dictionary = msg
	if not d.has("kind"):
		push_error("HexyMsg.validate: missing 'kind'")
		return false
	var kind: String = String(d["kind"])
	match kind:
		KIND_SENSE:
			return _validate_sense(d)
		KIND_BODY:
			return _validate_body(d)
		KIND_PHASE:
			return _validate_phase(d)
		KIND_ACT:
			return _validate_act(d)
		_:
			push_error("HexyMsg.validate: unknown kind '%s'" % kind)
			return false


static func _validate_sense(d: Dictionary) -> bool:
	if not (d.has("organ") and typeof(d["organ"]) == TYPE_STRING):
		push_error("HexyMsg.validate(sense): missing/bad 'organ'")
		return false
	if not SENSE_ORGANS.has(String(d["organ"])):
		push_error("HexyMsg.validate(sense): unknown organ '%s'" % String(d["organ"]))
		return false
	if not (d.has("door") and typeof(d["door"]) == TYPE_STRING):
		push_error("HexyMsg.validate(sense): missing/bad 'door'")
		return false
	if not (d.has("t_ns") and _is_int_like(d["t_ns"])):
		push_error("HexyMsg.validate(sense): missing/bad 't_ns'")
		return false
	if not d.has("value"):
		push_error("HexyMsg.validate(sense): missing 'value'")
		return false
	if not (d.has("meta") and typeof(d["meta"]) == TYPE_DICTIONARY):
		push_error("HexyMsg.validate(sense): missing/bad 'meta'")
		return false
	return true


static func _validate_body(d: Dictionary) -> bool:
	if not (d.has("t_ns") and _is_int_like(d["t_ns"])):
		push_error("HexyMsg.validate(body): missing/bad 't_ns'")
		return false
	if not (d.has("bits") and (d["bits"] == null or _is_int_like(d["bits"]))):
		push_error("HexyMsg.validate(body): missing/bad 'bits'")
		return false
	if not (d.has("lines") and typeof(d["lines"]) in [TYPE_ARRAY] and d["lines"].size() == 6):
		push_error("HexyMsg.validate(body): 'lines' must be an Array of 6")
		return false
	if not (d.has("heading_rad") and (d["heading_rad"] == null or _is_num_like(d["heading_rad"]))):
		push_error("HexyMsg.validate(body): missing/bad 'heading_rad'")
		return false
	if not (d.has("activity") and typeof(d["activity"]) in [TYPE_ARRAY] and d["activity"].size() == 8):
		push_error("HexyMsg.validate(body): 'activity' must be an Array of 8")
		return false
	if not (d.has("glow") and (d["glow"] == null or _is_num_like(d["glow"]))):
		push_error("HexyMsg.validate(body): missing/bad 'glow'")
		return false
	if not (d.has("phase") and typeof(d["phase"]) == TYPE_STRING):
		push_error("HexyMsg.validate(body): missing/bad 'phase'")
		return false
	if not (d.has("stage") and typeof(d["stage"]) == TYPE_STRING):
		push_error("HexyMsg.validate(body): missing/bad 'stage'")
		return false
	return true


static func _validate_phase(d: Dictionary) -> bool:
	if not (d.has("t_ns") and _is_int_like(d["t_ns"])):
		push_error("HexyMsg.validate(phase): missing/bad 't_ns'")
		return false
	if not (d.has("seconds") and _is_num_like(d["seconds"])):
		push_error("HexyMsg.validate(phase): missing/bad 'seconds'")
		return false
	if not (d.has("day") and _is_num_like(d["day"])):
		push_error("HexyMsg.validate(phase): missing/bad 'day'")
		return false
	if not (d.has("weeks") and _is_num_like(d["weeks"])):
		push_error("HexyMsg.validate(phase): missing/bad 'weeks'")
		return false
	if not (d.has("life") and typeof(d["life"]) == TYPE_STRING):
		push_error("HexyMsg.validate(phase): missing/bad 'life'")
		return false
	if not (d.has("together") and typeof(d["together"]) == TYPE_ARRAY):
		push_error("HexyMsg.validate(phase): missing/bad 'together'")
		return false
	return true


static func _validate_act(d: Dictionary) -> bool:
	if not (d.has("door") and typeof(d["door"]) == TYPE_STRING):
		push_error("HexyMsg.validate(act): missing/bad 'door'")
		return false
	if not ACT_DOORS.has(String(d["door"])):
		push_error("HexyMsg.validate(act): unknown door '%s'" % String(d["door"]))
		return false
	if not (d.has("t_ns") and _is_int_like(d["t_ns"])):
		push_error("HexyMsg.validate(act): missing/bad 't_ns'")
		return false
	if not d.has("value"):
		push_error("HexyMsg.validate(act): missing 'value'")
		return false
	if not (d.has("meta") and typeof(d["meta"]) == TYPE_DICTIONARY):
		push_error("HexyMsg.validate(act): missing/bad 'meta'")
		return false
	return true


static func _is_int_like(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT


static func _is_num_like(v) -> bool:
	return typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT
