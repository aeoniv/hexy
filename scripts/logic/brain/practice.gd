extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (s7 actions, slice 4) LEARN AND TEACH: the two practice loops over the
## skill facade (skills.gd), on the ring's clock. Brain only: the live rows
## are handed in by the shell (senses), the saved records go out to the
## shell (journal). interface.json states[n=4] (Learn) and states[n=3]
## (Teach); sequences.mmd 04 Learn, 03 Teach; design review C12.
##
## A ROW is the live senses' {t_ms, motion: [6] | null, sound: float | null}.
## A skill's senses are "body" (the six motion channels) and/or "sound" (the
## mic level), in that order -- the channels the row vector carries.
##
## LEARN (a draft until the person says yes):
##   start(need, senses)  recording; refused for an unknown need, no sense
##                        live, no brain pack, or a draft already open
##   pause / resume       "pauses cut steps": a pause closes the step
##   finish               stops recording; refused when no step was recorded
##   save(name)           Skill.record -> the record for the journal; refused
##                        with no name, a step too short, a step that formed
##                        no code; the draft stays (retry or discard) on any
##                        refusal (C12: a failed save stays unsaved)
##   discard              the draft is dropped, nothing kept
## (gd2) AUTO CAPTURE: start(.., auto) catches the examples by itself (see
## "auto capture" below); EXAMPLES_NEEDED of them make the one step a save keeps.
## A sense that missed a row while recording is dropped from the skill; if
## none is left on every row the save is refused.
##
## TEACH (practice a saved skill, step by step):
##   start(record)        refused when the brain does not hold it or a sense
##                        it needs is not live
##   each tick            the last T rows, fresh and contiguous, carrying the
##                        skill's senses -> Skill.match = s; s >= 0.7 starts or
##                        continues the hold; anything else (lower s, a stale
##                        or broken window, a missing sense) RESETS it
##   done                 passes the step only while the hold has lasted
##                        >= 2 s on a fresh score; else refused with the
##                        match and the hold so far ("not yet, match 0.4")
##   skip                 next step, no credit
## The last step passed with no step skipped is a COMPLETION: {skill, name,
## senses, steps, match, held_s, completion_id} for the shell to commit and
## feed reward. A skill names no line. A skipped step means no completion.

const SkillsScript = preload("res://scripts/logic/brain/skills.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")

## A window is fresh when its last row is this recent, and contiguous when
## no two rows are further apart than this.
const FRESH_MS: int = 500
const MAX_ROW_GAP_MS: int = 250
## The most rows one recording keeps (5 min at 16 Hz).
const MAX_ROWS: int = 4800

var skills = SkillsScript.new()

var _draft: Dictionary = {}
var _teach: Dictionary = {}
## (gd2) The examples caught since the shell last asked (take_caught): {n, len_ms, input}.
var _caught: Array = []


## (gd2) The examples caught since the last call, for the shell's proof lines.
func take_caught() -> Array:
	var out: Array = _caught
	_caught = []
	return out


# -- helpers --------------------------------------------------------------------

static func need_line(need: String) -> int:
	var line: int = CharacterScript.NEED_NAMES.find(need) + 1
	# Recorded skill tags survive D26; completing any skill now feeds reward.
	if line == 0:
		line = Spine.LINE_LABELS.find(need) + 1
	return line


## (gd4, owner: "everything" the phone has) THE SENSES A SKILL CAN BE MADE OF, in
## channel order, each with its width and the row key the live senses write it under
## (live.gd rows; the readers' row, scripts/logic/senses/readers.gd, writes the level
## senses already normalised: light = log10(10 + lux) / 4 - 0.25, near = 1 near / 0 far,
## tilt = the unit gravity x 0.5 (3), baro = hPa, steps = steps a minute / 120,
## loc = metres from where Hexy woke / 1000, pose = [upright, face seen] (2),
## peer = Hexys near / 4). body and sound are the gesture senses of gd2.
const ORDER: PackedStringArray = ["body", "sound", "light", "near", "tilt", "baro", "steps", "loc", "pose", "peer"]
const WIDTH: Dictionary = {"body": 6, "sound": 1, "light": 1, "near": 1, "tilt": 3, "baro": 1, "steps": 1, "loc": 1, "pose": 2, "peer": 1}
const ROW_KEY: Dictionary = {"body": "motion", "sound": "sound"}
## The senses cut by the LEVEL gate (a held change: gesture or state), not the energy gate.
const LEVEL: PackedStringArray = ["light", "near", "tilt", "baro", "steps", "loc", "pose", "peer"]
## (gd4) The skill kinds (the original's contracts): a gesture is a change that comes
## back, a state a held plateau (enter / exit edges), a completion a count reached
## (not caught from examples: listed for later).
const KIND_GESTURE: String = "gesture"
const KIND_STATE: String = "state"


static func row_key(sense: String) -> String:
	return String(ROW_KEY.get(sense, sense))


## A sense's value on a row as its channel values, or [] when the row has none.
static func values_of(row: Dictionary, sense: String) -> Array:
	var w: int = int(WIDTH.get(sense, 0))
	var v: Variant = row.get(row_key(sense))
	if w == 1 and (v is float or v is int) and is_finite(float(v)):
		return [float(v)]
	if v is Array and (v as Array).size() == w and w > 0:
		return (v as Array).map(func(x): return float(x))
	return []


## The senses this row carries, in channel order.
static func row_senses(row: Dictionary) -> Array:
	var out: Array = []
	for s in ORDER:
		if not values_of(row, s).is_empty():
			out.append(s)
	return out


static func channels_of(senses: Array) -> int:
	var n: int = 0
	for s in senses:
		n += int(WIDTH.get(String(s), 0))
	return n


## Whether every sense of `senses` is cut by the level gate (not body or sound).
static func is_level(senses: Array) -> bool:
	if senses.is_empty():
		return false
	for s in senses:
		if not LEVEL.has(String(s)):
			return false
	return true


## The row as the skill's channel vector, or an empty array when a sense is missing.
static func vector_of(row: Dictionary, senses: Array) -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	for s in ORDER:
		if not senses.has(s):
			continue
		var x: Array = values_of(row, s)
		if x.is_empty():
			return PackedFloat32Array()
		for f in x:
			v.append(float(f))
	return v


# -- learn ----------------------------------------------------------------------

func learn_record_start(need: String, live_senses: Array, wanted: Array, now_ms: int, auto: bool = false, input: String = "", explicit: bool = false) -> Dictionary:
	if not _draft.is_empty():
		return {"ok": false, "reason": "a recording is already open: finish, save or discard it first"}
	if need != "" and need_line(need) <= 0:
		return {"ok": false, "reason": "no such need '%s' (body, food, breath, rest, focus, connection)" % need}
	var senses: Array = []
	for s in ORDER:
		if live_senses.has(s) and (wanted.is_empty() or wanted.has(s)):
			senses.append(s)
	if wanted.is_empty():
		# a recording with no sense named keeps the gesture senses (gd2's behaviour)
		senses = senses.filter(func(x): return not LEVEL.has(String(x)))
	if senses.is_empty():
		return {"ok": false, "reason": "nothing to record: no sense is reading now (Allow all)"}
	if not is_level(senses) and senses.any(func(x): return LEVEL.has(String(x))):
		return {"ok": false, "reason": "a skill is made of movement or sound, or of the held senses, not both"}
	var av: Dictionary = skills.available()
	if not bool(av.ok):
		return {"ok": false, "reason": String(av.reason)}
	_draft = {"state": "recording", "need": (need if need != "" else null), "line": maxi(0, need_line(need)), "senses": senses,
		"rows": [], "steps": [], "seg_from": 0, "elapsed_ms": 0, "seg_ms": now_ms}
	if auto:
		_draft.merge({"auto": true, "input": input, "gate": GATE_WAITING, "level": 0.0, "floor": NAN, "ring": [],
			"examples": [], "t0": -1, "rest_ms": 0, "last_t": -1, "since_ms": now_ms,
			"explicit": explicit, "armed_from": -1, "armed_until": -1, "tries": [], "onset_t": -1, "shown_last": null})
		if explicit:
			return {"ok": true, "reason": "show %s: press Do it now, then do it" % (input if input != "" else "it")}
		return {"ok": true, "reason": "catching %s: do it %d times" % [input if input != "" else ", ".join(PackedStringArray(senses)), EXAMPLES_NEEDED]}
	return {"ok": true, "reason": "recording (%s)" % ", ".join(PackedStringArray(senses))}


# -- (gd2) auto capture -----------------------------------------------------------
## THE ORIGINAL'S MOTION-GATED, VARIABLE-LENGTH WINDOWS (hexy skill_studio_panel.gd
## _segment, sensor_rig.gd activity, motion_source.gd / mic_source.gd levels), ported
## onto the live rows (16 Hz). An example starts when the sense's activity crosses
## ONSET_LEVEL (its window reaching PRE_ROLL_MS before the crossing: the gesture had
## begun) and ends once the activity stayed under REST_LEVEL for REST_HOLD_MS, or at
## MAX_SPAN_MS; its span is clamped to MIN_SPAN_MS..MAX_SPAN_MS (the rows of that span
## up to the end, as the original cut its window). The span goes onto the skill window
## grid (SkillsScript.SAMPLES rows at 16 Hz): a span the grid holds whole keeps its
## native rate (the last SAMPLES rows up to the end: the gesture and the rows about
## it; the Teach matcher scores raw 2 s windows, so a stretched short gesture would
## not match its own replay); a longer one is resampled onto it (linear, per channel).
## Activity: body = max(| |accel| - g | / 20, |gyro| / 3) with a peak-hold decay;
## sound = the level above a slow noise floor x 4, peak-held. The original's decay
## (0.92) and floor step (0.02) are per 60 Hz frame; per 16 Hz row the same time
## constants are 0.92^(60/16) and 1 - 0.98^(60/16).
## EXAMPLES_NEEDED examples close the catching; a save teaches them as ONE step.
const ONSET_LEVEL: float = 0.12
const REST_LEVEL: float = 0.06
const REST_HOLD_MS: int = 500
const PRE_ROLL_MS: int = 250
const MIN_SPAN_MS: int = 1000
const MAX_SPAN_MS: int = 8000
const KEEP_MS: int = MAX_SPAN_MS + PRE_ROLL_MS + 1000
const EXAMPLES_NEEDED: int = 3
const GRAVITY: float = 9.80665
const LEVEL_SCALE: float = 20.0
const GYRO_SCALE: float = 3.0
const MIC_GAIN: float = 4.0
const FRAME_PER_ROW: float = 60.0 / 16.0
## The points an example's activity trace is drawn with.
const TRACE_POINTS: int = 16
const GATE_WAITING: String = "waiting"
const GATE_MOVING: String = "moving"
const GATE_FULL: String = "full"


static func decay_per_row() -> float:
	return pow(0.92, FRAME_PER_ROW)


static func floor_step_per_row() -> float:
	return 1.0 - pow(0.98, FRAME_PER_ROW)


## The activity of one row for `senses` (0..1), given the last activity and the
## sound floor (NAN before the first sound row). {level, floor}.
static func activity_of(row: Dictionary, senses: Array, last: float, sound_floor: float) -> Dictionary:
	var step: float = 0.0
	var fl: float = sound_floor
	if senses.has("body") and row.get("motion") is Array and (row["motion"] as Array).size() == 6:
		var m: Array = row["motion"]
		var accel: Vector3 = Vector3(float(m[0]), float(m[1]), float(m[2]))
		var gyro: Vector3 = Vector3(float(m[3]), float(m[4]), float(m[5]))
		step = maxf(step, maxf(absf(accel.length() - GRAVITY) / LEVEL_SCALE, gyro.length() / GYRO_SCALE))
	if senses.has("sound") and row.get("sound") != null:
		var now: float = float(row["sound"])
		fl = now if is_nan(fl) else fl + (now - fl) * floor_step_per_row()
		step = maxf(step, clampf((now - fl) * MIC_GAIN, 0.0, 1.0))
	return {"level": clampf(maxf(step, last * decay_per_row()), 0.0, 1.0), "floor": fl}


## (gd3) A FRESH GATE: the cut's state for one sense set (the auto capture keeps the
## same keys on its draft; the watcher and a gated practice hold their own).
static func new_gate() -> Dictionary:
	return {"gate": GATE_WAITING, "level": 0.0, "floor": NAN, "ring": [], "t0": -1, "rest_ms": 0, "last_t": -1,
		"base": [], "t_on": -1, "plateau": [], "base0": []}


## (gd4) One row into gate `g`: the level gate for the held senses, else the energy
## gate (gate_row). The window it closed (with its kind and edge "window" / "enter"),
## a state's exit edge {edge "exit"}, or {}.
static func cut_row(g: Dictionary, row: Dictionary, senses: Array) -> Dictionary:
	if is_level(senses):
		return level_row(g, row, senses)
	var w: Dictionary = gate_row(g, row, senses)
	if not w.is_empty():
		w["kind"] = KIND_GESTURE
		w["edge"] = "window"
	return w


# -- (gd4) the level gate: gesture or state ------------------------------------------
## THE HELD SENSES (light, proximity, tilt, pressure, cadence, place, pose, peers) are
## cut on their LEVEL, not on an activity: a slow baseline follows the readings while
## nothing happens (LEVEL_BASE_ROWS rows, 2 s); a departure of LEVEL_ONSET from it on
## any channel starts a change (its window reaching LEVEL_PRE_MS before). Then:
##   back   the readings come back within LEVEL_REST of the baseline the change left,
##          held REST_HOLD_MS: a GESTURE (a hand passed over the sensor), cut as the
##          energy gate cuts one (span MIN_SPAN_MS..MAX_SPAN_MS on the grid);
##   held   STATE_AFTER_MS after the onset the readings are still away from that
##          baseline and steady (every channel within STATE_BAND, or a quarter of the
##          departure when that is wider, over STATE_STEADY_MS):
##          a STATE starts, its ENTER edge: the window is the SAMPLES rows from the
##          onset's pre-roll (the change into the plateau: the shape the fly learns),
##          with the plateau (the steady rows' mean) and the baseline it left;
##   neither in MAX_SPAN_MS: capped (never a skill, never an example).
## A state holds until the readings leave the plateau by half the way back to the
## baseline (and at least LEVEL_ONSET): its EXIT edge; the baseline starts again
## there. Departure = the largest channel difference (the readers write each channel
## on a 0..1 scale; baro in hPa: 0.15 hPa is about 1.3 m of height).
const LEVEL_ONSET: float = 0.15
const LEVEL_REST: float = 0.07
const LEVEL_PRE_MS: int = 500
const LEVEL_BASE_ROWS: float = 32.0
const STATE_AFTER_MS: int = 1500
const STATE_STEADY_MS: int = 750
const STATE_BAND: float = 0.06
## A plateau far from its baseline may wobble more: the band is at least this share of
## the departure (a covered light sensor steps between 0 and 8 lx).
const STATE_BAND_FRAC: float = 0.25
const GATE_HOLDING: String = "holding"


static func departure(x: Array, b: Array) -> float:
	var d: float = 0.0
	for c in range(mini(x.size(), b.size())):
		d = maxf(d, absf(float(x[c]) - float(b[c])))
	return d


## The mean channel vector of `rows` for `senses` ([] with none).
static func mean_of(rows: Array, senses: Array) -> Array:
	var acc: Array = []
	var n: int = 0
	for r in rows:
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.is_empty():
			continue
		if acc.is_empty():
			acc.resize(v.size())
			acc.fill(0.0)
		for c in range(v.size()):
			acc[c] = float(acc[c]) + v[c]
		n += 1
	return acc.map(func(a): return float(a) / float(maxi(1, n)))


static func _rows_since(ring: Array, t_from: int) -> Array:
	return ring.filter(func(e): return int((e["row"] as Dictionary).get("t_ms", 0)) >= t_from)


static func level_row(g: Dictionary, row: Dictionary, senses: Array) -> Dictionary:
	var t: int = int(row.get("t_ms", 0))
	var v: PackedFloat32Array = vector_of(row, senses)
	var dt: int = t - int(g["last_t"]) if int(g["last_t"]) >= 0 else 0
	g["last_t"] = t
	if v.is_empty():
		return {}  # a row without the sense: nothing is cut on it
	var x: Array = Array(v)
	g["last_x"] = x  # (gd4 debug) the readings the gate saw last
	var ring: Array = g["ring"]
	ring.append({"row": row, "level": 0.0})
	while not ring.is_empty() and t - int((ring[0]["row"] as Dictionary).get("t_ms", 0)) > KEEP_MS:
		ring.pop_front()
	if not (g.get("base") is Array) or (g["base"] as Array).size() != x.size():
		g["base"] = x.duplicate()
	var gate: String = String(g["gate"])
	if gate == GATE_FULL:
		return {}
	if gate == GATE_HOLDING:
		var plateau: Array = g.get("plateau", [])
		var base0: Array = g.get("base0", [])
		g["level"] = clampf(departure(x, base0), 0.0, 1.0)
		ring[ring.size() - 1]["level"] = float(g["level"])
		if departure(x, plateau) >= maxf(LEVEL_ONSET, 0.5 * departure(plateau, base0)):
			g["gate"] = GATE_WAITING
			g["base"] = x.duplicate()
			g["hist"] = []  # (cq4) the room after a state is read afresh
			return {"edge": "exit", "kind": KIND_STATE, "to_t": t, "senses": senses.duplicate()}
		return {}
	if gate == GATE_WAITING:
		var d: float = departure(x, g["base"])
		g["level"] = clampf(d, 0.0, 1.0)
		ring[ring.size() - 1]["level"] = float(g["level"])
		if d >= LEVEL_ONSET:
			g["t_on"] = t
			g["t0"] = maxi(0, t - LEVEL_PRE_MS)
			g["base0"] = (g["base"] as Array).duplicate()
			# (cq4) THE LIVE BASELINE: the per-channel median of the room read while no
			# state held (LIVE_MS), never learnt data; with under LIVE_MIN_MS of it no
			# transition was seen (a reading already there when the watch began): unbased
			var hist: Array = (g.get("hist", []) as Array).filter(func(h): return int(h[0]) < t - 250)
			g["live"] = median_of(hist.map(func(h): return h[1]))
			g["based"] = not hist.is_empty() and int(hist[-1][0]) - int(hist[0][0]) >= LIVE_MIN_MS
			g["rest_ms"] = 0
			g["gate"] = GATE_MOVING
			return {}
		var hh: Array = g.get("hist", [])
		hh.append([t, x.duplicate()])
		while not hh.is_empty() and t - int(hh[0][0]) > LIVE_MS:
			hh.pop_front()
		g["hist"] = hh
		var b: Array = g["base"]
		for c in range(x.size()):
			b[c] = float(b[c]) + (float(x[c]) - float(b[c])) / LEVEL_BASE_ROWS
		return {}
	# moving: back (a gesture), held (a state), or capped
	var base0b: Array = g.get("base0", [])
	var d0: float = departure(x, base0b)
	g["level"] = clampf(d0, 0.0, 1.0)
	ring[ring.size() - 1]["level"] = float(g["level"])
	if d0 < LEVEL_REST:
		g["rest_ms"] = int(g["rest_ms"]) + dt
	else:
		g["rest_ms"] = 0
	if int(g["rest_ms"]) >= REST_HOLD_MS:
		var span: int = clampi(t - int(g["t0"]), MIN_SPAN_MS, MAX_SPAN_MS)
		var cut: Array = _rows_since(ring, t - span)
		g["gate"] = GATE_WAITING
		g["base"] = x.duplicate()
		return {"edge": "window", "kind": KIND_GESTURE, "len_ms": span,
			"rows": to_grid(ring.map(func(e): return e["row"]), cut.map(func(e): return e["row"])),
			"levels": cut.map(func(e): return float(e["level"])), "to_t": t, "capped": false}
	if t - int(g.get("t_on", t)) >= STATE_AFTER_MS and d0 >= LEVEL_ONSET:
		var steady: Array = _rows_since(ring, t - STATE_STEADY_MS).map(func(e): return e["row"])
		if steady_rows(steady, senses, maxf(STATE_BAND, STATE_BAND_FRAC * departure(mean_of(steady, senses), base0b))):
			var head: Array = _rows_since(ring, int(g["t0"])).slice(0, SkillsScript.SAMPLES)
			var rows: Array = head.map(func(e): return e["row"])
			if rows.size() != SkillsScript.SAMPLES:
				rows = resample_rows(rows, SkillsScript.SAMPLES)
			var plateau2: Array = mean_of(steady, senses)
			g["plateau"] = plateau2
			g["gate"] = GATE_HOLDING
			return {"edge": "enter", "kind": KIND_STATE, "len_ms": t - int(g["t0"]), "rows": rows,
				"levels": head.map(func(e): return float(e["level"])), "to_t": t, "capped": false,
				"plateau": plateau2.duplicate(), "base": base0b.duplicate(), "t_on": int(g.get("t_on", t)),
				"live": (g.get("live", []) as Array).duplicate(), "based": bool(g.get("based", false))}
	if t - int(g["t0"]) >= MAX_SPAN_MS:
		var cut2: Array = _rows_since(ring, t - MAX_SPAN_MS)
		g["gate"] = GATE_WAITING
		g["base"] = x.duplicate()
		return {"edge": "window", "kind": KIND_GESTURE, "len_ms": MAX_SPAN_MS,
			"rows": to_grid(ring.map(func(e): return e["row"]), cut2.map(func(e): return e["row"])),
			"levels": cut2.map(func(e): return float(e["level"])), "to_t": t, "capped": true}
	return {}


## Every channel of `rows` within `band` (and at least 4 rows).
static func steady_rows(rows: Array, senses: Array, band: float = STATE_BAND) -> bool:
	if rows.size() < 4:
		return false
	var lo: Array = []
	var hi: Array = []
	for r in rows:
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.is_empty():
			return false
		if lo.is_empty():
			lo = Array(v)
			hi = Array(v)
		for c in range(v.size()):
			lo[c] = minf(float(lo[c]), v[c])
			hi[c] = maxf(float(hi[c]), v[c])
	for c in range(lo.size()):
		if float(hi[c]) - float(lo[c]) > band:
			return false
	return true


## (gd4, cq2 fix) WHETHER A PLATEAU IS THE STATE A SKILL WAS LEARNT ON: EVERY channel
## inside its learnt band around the learnt plateau (band_of). cq2 on the A22: "Light 1"
## (covered = dark AND near) entered on near alone in a bright room (x [0.50, 1.00]
## against the learnt [0.16, 1.00]) because the old test asked only "nearer the plateau
## than the baseline" on the largest channel. A single channel matching is never the
## state. Nothing learnt to hold it to: true (the fly alone decides).
## Per channel: tolerance = max(STATE_TOL_MIN, 2 x the examples' spread), never past
## STATE_TOL_FRAC of the way back to the learnt baseline (when that is wider than the floor).
const STATE_TOL_MIN: float = 0.12
## (cq4) THE LIVE ROOM: the median of the last LIVE_MS of readings while no state held;
## a change seen with under LIVE_MIN_MS of it is unbased (never a state).
const LIVE_MS: int = 5000
const LIVE_MIN_MS: int = 1500
## A learnt channel that changed less than this is a channel the state does not move.
const LEARNT_CHANGE_MIN: float = 0.1
## The discrete senses: one already at its learnt plateau counts as in the state.
const DISCRETE: PackedStringArray = ["near"]


static func median_of(vs: Array) -> Array:
	if vs.is_empty():
		return []
	var out: Array = []
	for c in range((vs[0] as Array).size()):
		var col: Array = vs.map(func(v): return float(v[c]))
		col.sort()
		out.append(float(col[col.size() / 2]))
	return out


## The sense of each channel of `senses` (light, near, tilt x3 ...).
static func channel_senses(senses: Array) -> Array:
	var out: Array = []
	for s in ORDER:
		if senses.has(s):
			for i in range(int(WIDTH[s])):
				out.append(s)
	return out


## The light channel back in lux (readers.gd: log10(10 + lux) / 4 - 0.25).
static func lux_of(ch: float) -> float:
	return maxf(0.0, pow(10.0, 4.0 * (ch + 0.25)) - 10.0)


## (cq4, owner rule) A STATE IS THE LEARNT CHANGE FROM THE LIVE ROOM, in the local frame:
## the plateau now `x` against the live baseline `live` (the room just before, median_of),
## channel by channel against the learnt change (plateau - learnt base):
##   a channel the state moves (|learnt change| >= LEARNT_CHANGE_MIN) must show the
##   learnt sign and at least half the learnt magnitude -- the light in lux: down to
##   half the live room's light or less (up: double it), so a cover reads the same in a
##   1000 lx room and a 60 lx one; a discrete channel (near) already at its learnt
##   plateau (inside its band) also counts, so a cover with the phone already near passes;
##   a channel the state does not move must not have moved;
##   and at least one channel must show the change.
## No live baseline (unbased) is never a state: a reading already there when the watch
## began, with no transition seen, can never enter.
static func state_fits(x: Array, live: Array, based: bool, learnt: Variant, senses: Array) -> bool:
	if not (learnt is Dictionary):
		return based
	var p: Variant = (learnt as Dictionary).get("plateau")
	var b: Variant = (learnt as Dictionary).get("base")
	if not based or not (p is Array) or not (b is Array) or (p as Array).size() != x.size() or (b as Array).size() != x.size() or live.size() != x.size():
		return false
	var names: Array = channel_senses(senses)
	var band: Array = band_of(learnt as Dictionary)
	var shown: int = 0
	for c in range(x.size()):
		var dl: float = float(p[c]) - float(b[c])
		var dn: float = float(x[c]) - float(live[c])
		var name: String = String(names[c]) if c < names.size() else ""
		if absf(dl) < LEARNT_CHANGE_MIN:
			if absf(dn) >= LEVEL_ONSET:
				return false
			continue
		var moved: bool = false
		if name == "light":
			var now_lx: float = lux_of(float(x[c]))
			var room_lx: float = lux_of(float(live[c]))
			moved = (now_lx <= 0.5 * room_lx and room_lx - now_lx >= 5.0) if dl < 0.0 else (now_lx >= 2.0 * room_lx + 5.0)
		else:
			moved = signf(dn) == signf(dl) and absf(dn) >= 0.5 * absf(dl)
		if moved:
			shown += 1
			continue
		if DISCRETE.has(name) and absf(float(x[c]) - float(p[c])) <= float(band[c]):
			continue
		return false
	return shown >= 1
const STATE_TOL_FRAC: float = 0.5


static func plateau_fits(plateau: Array, learnt: Variant) -> bool:
	if not (learnt is Dictionary):
		return true
	var p: Variant = (learnt as Dictionary).get("plateau")
	if not (p is Array) or (p as Array).size() != plateau.size() or plateau.is_empty():
		return true
	var band: Array = band_of(learnt as Dictionary)
	for c in range(plateau.size()):
		if absf(float(plateau[c]) - float(p[c])) > float(band[c]):
			return false
	return true


## The per-channel tolerance of a learnt state (its own "band", else from its plateau
## and baseline with no spread: an older record).
static func band_of(learnt: Dictionary) -> Array:
	var p: Array = learnt.get("plateau", []) as Array
	var b: Variant = learnt.get("base")
	var spread: Variant = learnt.get("spread")
	var out: Array = []
	for c in range(p.size()):
		var sp: float = float((spread as Array)[c]) if spread is Array and (spread as Array).size() == p.size() else 0.0
		var tol: float = maxf(STATE_TOL_MIN, 2.0 * sp)
		if b is Array and (b as Array).size() == p.size():
			var gap: float = absf(float(p[c]) - float(b[c]))
			if gap * STATE_TOL_FRAC > STATE_TOL_MIN:
				tol = minf(tol, gap * STATE_TOL_FRAC)
		out.append(tol)
	return out


## (gd3) THE CUT ITSELF, one row into gate `g` for `senses` (see "auto capture"):
## the window it closed {len_ms, rows (on the grid), levels, to_t, capped} or {};
## capped = closed by the MAX_SPAN_MS length cap, not by the stillness after it (a
## walk or a long handling, not one gesture: the watcher never recognises it). A closed
## window leaves the gate waiting for the next onset; a full gate (the auto
## capture's third example) cuts nothing more.
static func gate_row(g: Dictionary, row: Dictionary, senses: Array) -> Dictionary:
	var t: int = int(row.get("t_ms", 0))
	var a: Dictionary = activity_of(row, senses, float(g["level"]), float(g["floor"]))
	var level: float = float(a["level"])
	g["level"] = level
	g["floor"] = a["floor"]
	var ring: Array = g["ring"]
	ring.append({"row": row, "level": level})
	while not ring.is_empty() and t - int((ring[0]["row"] as Dictionary).get("t_ms", 0)) > KEEP_MS:
		ring.pop_front()
	var dt: int = t - int(g["last_t"]) if int(g["last_t"]) >= 0 else 0
	g["last_t"] = t
	var gate: String = String(g["gate"])
	if gate == GATE_FULL:
		return {}
	if gate == GATE_WAITING:
		if level >= ONSET_LEVEL:
			g["t0"] = maxi(0, t - PRE_ROLL_MS)
			g["rest_ms"] = 0
			g["gate"] = GATE_MOVING
		return {}
	if level < REST_LEVEL:
		g["rest_ms"] = int(g["rest_ms"]) + dt
	else:
		g["rest_ms"] = 0
	if int(g["rest_ms"]) < REST_HOLD_MS and t - int(g["t0"]) < MAX_SPAN_MS:
		return {}
	var span: int = clampi(t - int(g["t0"]), MIN_SPAN_MS, MAX_SPAN_MS)
	var cut: Array = ring.filter(func(e): return int((e["row"] as Dictionary).get("t_ms", 0)) >= t - span)
	var rows: Array = cut.map(func(e): return e["row"])
	var capped: bool = int(g["rest_ms"]) < REST_HOLD_MS
	g["gate"] = GATE_WAITING
	return {"len_ms": span, "rows": to_grid(ring.map(func(e): return e["row"]), rows),
		"levels": cut.map(func(e): return float(e["level"])), "to_t": t, "capped": capped}


## (gd3) The rows of `rows` newer than the gate's last one, cut in order: the windows
## they closed. A gate that has seen no row yet starts at the newest row (what came
## before it opened is not watched).
static func gate_rows(g: Dictionary, rows: Array, senses: Array) -> Array:
	var out: Array = []
	if int(g["last_t"]) < 0:
		if not rows.is_empty():
			g["last_t"] = int((rows[rows.size() - 1] as Dictionary).get("t_ms", 0))
		return out
	for r in rows:
		if int((r as Dictionary).get("t_ms", 0)) <= int(g["last_t"]):
			continue
		var w: Dictionary = cut_row(g, r as Dictionary, senses)
		if not w.is_empty():
			out.append(w)
	return out


## (gd3) A closed window as the skill's [C, T] window, or an empty array when a sense
## is missing on one of its rows.
static func window_values(rows: Array, senses: Array) -> PackedFloat32Array:
	var vecs: Array = []
	for r in rows:
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.is_empty():
			return PackedFloat32Array()
		vecs.append(v)
	if vecs.size() != SkillsScript.SAMPLES:
		return PackedFloat32Array()
	return SkillsScript.window_at(vecs, 0, channels_of(senses))


## One row of an auto draft: the gate's next step (gate_row on the draft). Returns
## the example this row closed ({n, len_ms, rows, trace}) or {}.
func _auto_row(row: Dictionary) -> Dictionary:
	var senses: Array = _draft["senses"] as Array
	if bool(_draft.get("explicit", false)):
		return _try_row(row, senses)
	var w: Dictionary = cut_row(_draft, row, senses)
	# (gd4) a state's exit edge only ends its hold (the next example can start); on the
	# held senses a capped change (8 s that neither came back nor settled) is no example
	if w.is_empty() or not w.has("rows") or (bool(w.get("capped", false)) and is_level(senses)):
		return {}
	var ex: Dictionary = {"n": (_draft["examples"] as Array).size() + 1, "len_ms": int(w["len_ms"]), "rows": w["rows"],
		"trace": resample_levels(w["levels"] as Array, TRACE_POINTS), "kind": String(w.get("kind", KIND_GESTURE))}
	if w.has("plateau"):
		ex["plateau"] = w["plateau"]
		ex["base"] = w["base"]
	(_draft["examples"] as Array).append(ex)
	if (_draft["examples"] as Array).size() >= EXAMPLES_NEEDED:
		_draft["gate"] = GATE_FULL
	elif String(_draft["gate"]) != GATE_HOLDING:
		_draft["gate"] = GATE_WAITING
	_draft["since_ms"] = int(w["to_t"])
	return ex


## (gd5, owner: "the controls over simplified that makes worst to the user") THE TRY:
## an explicit draft (the card's "Do it now") counts an example only when it is shown
## inside a try. learn_try arms TRY_MS; the change must START inside it (its onset at
## most TRY_PRE_MS before the press) and is then let to finish (a gesture comes back,
## a state settles, at most MAX_SPAN_MS). Each try ends once, ok or with its why:
##   ok        the change cut as an example (the gate's own gesture / state)
##   "no change seen"                       nothing started in the window
##   "it did not settle or come back"       capped (8 s neither back nor steady)
##   "already changed before the press"     a state held from before the press
##   "it was changing before the press"     an onset before the press, still moving
## The gate runs on every row (its baseline and the live room keep up); a change cut
## outside a try is no example. before = the sense's shown value on the last row before
## the press, after = the state's plateau row, or for a gesture the row farthest from
## before in the window (shown_of: lux, m/s2, %, deg ...).
const TRY_MS: int = 6000
const TRY_PRE_MS: int = 250
## A try that sees no row for this long after its window ends is closed ("no reading").
const TRY_STALE_MS: int = 3000
var _tries_said: Array = []


## Arms one try on the explicit draft. {ok, reason, n}.
func learn_try(now_ms: int) -> Dictionary:
	if _draft.is_empty() or not bool(_draft.get("auto", false)) or String(_draft["state"]) != "recording":
		return {"ok": false, "reason": "nothing is being shown: open a sense first"}
	if (_draft["examples"] as Array).size() >= EXAMPLES_NEEDED:
		return {"ok": false, "reason": "%d tries are in: pick what it does" % EXAMPLES_NEEDED}
	if int(_draft.get("armed_until", -1)) >= 0:
		return {"ok": false, "reason": "the try is open: do it now"}
	_draft["explicit"] = true
	_draft["armed_from"] = now_ms
	_draft["armed_until"] = now_ms + TRY_MS
	_draft["try_before"] = _draft.get("shown_last")
	_draft["try_far"] = null
	_draft["onset_t"] = -1
	_draft["gx"] = {}
	# (build 763: try 1 counted an uncover 64 -> 265, try 2 refused a real cover 265 -> 5)
	# a held sense's gate starts from the room at the press: a gate left holding a state
	# (or a baseline drifted to a covered phone) read the uncover as the change and the
	# next cover as that state's exit
	if is_level(_draft.get("senses", []) as Array) and String(_draft.get("gate", "")) != GATE_FULL:
		_draft["gate"] = GATE_WAITING
		if _draft.get("last_x") is Array:
			_draft["base"] = (_draft["last_x"] as Array).duplicate()
	return {"ok": true, "reason": "do it now", "n": (_draft["tries"] as Array).size() + 1}


# -- (gd6 fix, Fold build 694: every wave rejected) THE GESTURE TRY ---------------------
## On the gesture senses (motion, sound: not the level gate's held senses) a try is ONE
## EXCURSION above the room, not a change that starts after the press and settles:
##   ignore    the first TRY_IGNORE_MS after the press (the tap on the button shakes
##             the phone); nothing is ever "changing before the press"
##   baseline  the median of the shown value over the TRY_BASE_MS before the press,
##             leaving out its last TRY_BASE_SKIP_MS (the finger reaching the glass);
##             noise = 1.4826 x the median absolute deviation there
##   excursion the value above the baseline by at least max(TRY_FLOOR[sense], 4 x noise)
##             (motion: 1.5 m/s2 beyond gravity; sound: 10 %); it lasts from its first
##             row over the line until it falls under half its peak and stays there
##             TRY_RETURN_MS (the window then ends at once: no wait for the try's end);
##             an excursion shorter than TRY_MIN_MS is a knock, not a gesture: forgotten;
##             one that never comes back is still taken, trimmed to TRY_MAX_MS
##   example   the rows from PRE_ROLL_MS before the excursion to the row that ends it, on
##             the skill grid the watcher's own cut uses (to_grid over the kept rows), so
##             a later wave cut by the watcher is the same shape
##   words     before = the baseline, after = the peak value, plus peak and dur_ms
##             (the card: "peak 14.5 m/s² · 0.9 s"); nothing over the line: "no movement seen"
## The held senses (light cover, tilt, ...) keep the level gate's try (_try_row).
const TRY_IGNORE_MS: int = 700
const TRY_BASE_MS: int = 1500
const TRY_BASE_SKIP_MS: int = 300
const TRY_RETURN_MS: int = 800
const TRY_MIN_MS: int = 200
const TRY_MAX_MS: int = 3000
const TRY_NOISE_K: float = 4.0
const TRY_FLOOR: Dictionary = {"body": 1.5, "sound": 10.0}
const NO_MOVEMENT: String = "no movement seen"


static func _median(xs: Array) -> float:
	if xs.is_empty():
		return 0.0
	var s: Array = xs.duplicate()
	s.sort()
	var n: int = s.size()
	return float(s[n / 2]) if n % 2 == 1 else (float(s[n / 2 - 1]) + float(s[n / 2])) / 2.0


## The room before the press: {base, noise, line} for `sense` from the kept rows.
static func try_baseline(ring: Array, from: int, sense: String) -> Dictionary:
	var xs: Array = []
	for e in ring:
		var r: Dictionary = e["row"]
		var t: int = int(r.get("t_ms", 0))
		if t >= from - TRY_BASE_MS and t <= from - TRY_BASE_SKIP_MS:
			var v: Variant = shown_of(r, sense)
			if v != null:
				xs.append(float(v))
	var base: float = _median(xs)
	var dev: Array = xs.map(func(x): return absf(float(x) - base))
	var noise: float = 1.4826 * _median(dev)
	return {"base": base, "noise": noise, "line": maxf(float(TRY_FLOOR.get(sense, 1.5)), TRY_NOISE_K * noise), "rows": xs.size()}


func _gesture_try_row(row: Dictionary, senses: Array) -> Dictionary:
	var t: int = int(row.get("t_ms", 0))
	var sense: String = shown_sense(senses)
	var shown: Variant = shown_of(row, sense)
	cut_row(_draft, row, senses)  # the gate keeps the rows (and its level) for the grid
	var until: int = int(_draft.get("armed_until", -1))
	var from: int = int(_draft.get("armed_from", -1))
	if until < 0 or t < from:
		if shown != null:
			_draft["shown_last"] = shown
		return {}
	var gx: Dictionary = _draft.get("gx", {})
	if gx.is_empty():
		gx = try_baseline(_draft["ring"] as Array, from, sense)
		gx.merge({"on_t": -1, "peak": 0.0, "peak_v": null, "below_t": -1}, true)
		_draft["gx"] = gx
	if t < from + TRY_IGNORE_MS or shown == null:
		return {}
	var e: float = float(shown) - float(gx.base)
	var ended: bool = false
	var end_t: int = t
	if int(gx.on_t) < 0:
		if e >= float(gx.line):
			gx.on_t = t
			gx.peak = e
			gx.peak_v = shown
			gx.below_t = -1
	else:
		if e > float(gx.peak):
			gx.peak = e
			gx.peak_v = shown
		if e < float(gx.peak) / 2.0:
			if int(gx.below_t) < 0:
				gx.below_t = t
			if t - int(gx.below_t) >= TRY_RETURN_MS:
				if int(gx.below_t) - int(gx.on_t) < TRY_MIN_MS:
					gx.on_t = -1  # a knock, not a gesture
					gx.peak = 0.0
					gx.below_t = -1
				else:
					ended = true
		else:
			gx.below_t = -1
		if not ended and t - int(gx.on_t) >= TRY_MAX_MS:
			ended = true  # it never came back: taken, trimmed
			end_t = int(gx.on_t) + TRY_MAX_MS
	if not ended and t > until:
		if int(gx.on_t) >= 0 and t - int(gx.on_t) >= TRY_MIN_MS:
			ended = true
		else:
			_try_end(false, NO_MOVEMENT, gx.base, null, sense)
			_draft["gx"] = {}
			return {}
	if not ended:
		return {}
	var on_t: int = int(gx.on_t)
	var dur: int = (int(gx.below_t) if int(gx.below_t) >= 0 else mini(t, end_t)) - on_t
	var kept: Array = (_draft["ring"] as Array).filter(func(x): return int((x["row"] as Dictionary).get("t_ms", 0)) <= end_t)
	var span: Array = kept.filter(func(x): return int((x["row"] as Dictionary).get("t_ms", 0)) >= on_t - PRE_ROLL_MS)
	var ex: Dictionary = {"n": (_draft["examples"] as Array).size() + 1, "len_ms": clampi(end_t - (on_t - PRE_ROLL_MS), MIN_SPAN_MS, MAX_SPAN_MS),
		"rows": to_grid(kept.map(func(x): return x["row"]), span.map(func(x): return x["row"])),
		"trace": resample_levels(span.map(func(x): return float(x["level"])), TRACE_POINTS), "kind": KIND_GESTURE}
	(_draft["examples"] as Array).append(ex)
	_draft["since_ms"] = t
	_try_end(true, "", gx.base, gx.peak_v, sense)
	var last: Dictionary = (_draft["tries"] as Array)[-1]
	last["peak"] = float(gx.peak_v)
	last["dur_ms"] = maxi(0, dur)
	(_tries_said[-1] as Dictionary)["peak"] = float(gx.peak_v)
	(_tries_said[-1] as Dictionary)["dur_ms"] = maxi(0, dur)
	_draft["gx"] = {}
	_draft["gate"] = GATE_FULL if (_draft["examples"] as Array).size() >= EXAMPLES_NEEDED else GATE_WAITING
	return ex


## The sense whose value a try shows: the draft's first (light before near, body ...).
static func shown_sense(senses: Array) -> String:
	for s in ORDER:
		if senses.has(s):
			return s
	return ""


const SHOWN_UNIT: Dictionary = {"body": "m/s2", "sound": "pct", "light": "lx", "near": "near", "tilt": "deg", "baro": "hPa",
	"steps": "steps/min", "loc": "m", "pose": "upright", "peer": "peers"}


## A row's value of `sense` in its unit (null when the row has none): light in lux, the
## body's acceleration magnitude, the sound in %, tilt in degrees from upright ...
static func shown_of(row: Dictionary, sense: String) -> Variant:
	var x: Array = values_of(row, sense)
	if x.is_empty():
		return null
	match sense:
		"body":
			# the card's own motion number (actions.gd sense_now): the acceleration beyond gravity
			return absf(Vector3(float(x[0]), float(x[1]), float(x[2])).length() - GRAVITY)
		"sound":
			return float(x[0]) * 100.0
		"light":
			return lux_of(float(x[0]))
		"tilt":
			var g: Vector3 = Vector3(float(x[0]), float(x[1]), float(x[2]))
			return rad_to_deg(g.angle_to(Vector3(0.0, -1.0, 0.0))) if g.length() > 0.0 else null
		"steps":
			return float(x[0]) * 120.0
		"loc":
			return float(x[0]) * 1000.0
		"peer":
			return float(x[0]) * 4.0
	return float(x[0])


func _try_row(row: Dictionary, senses: Array) -> Dictionary:
	if not is_level(senses):
		return _gesture_try_row(row, senses)
	var t: int = int(row.get("t_ms", 0))
	var sense: String = shown_sense(senses)
	var shown: Variant = shown_of(row, sense)
	var until: int = int(_draft.get("armed_until", -1))
	var from: int = int(_draft.get("armed_from", -1))
	var was: String = String(_draft["gate"])
	var w: Dictionary = cut_row(_draft, row, senses)
	var gate: String = String(_draft["gate"])
	if until < 0 or t < from:
		# no try open (or a row from before the press): the gate keeps up, nothing counts
		if shown != null:
			_draft["shown_last"] = shown
			if until >= 0:
				_draft["try_before"] = shown
		return {}
	if was == GATE_WAITING and (gate != GATE_WAITING or (not w.is_empty() and w.has("rows"))):
		_draft["onset_t"] = t
	var onset: int = int(_draft.get("onset_t", -1))
	var mine: bool = onset >= from - TRY_PRE_MS and onset <= until
	var before: Variant = _draft.get("try_before")
	if before == null and shown != null and gate == GATE_WAITING:
		before = shown  # no row before the press: the first one after it
		_draft["try_before"] = shown
	if mine and shown != null and before != null:
		var far: Variant = _draft.get("try_far")
		if far == null or absf(float(shown) - float(before)) > absf(float(far) - float(before)):
			_draft["try_far"] = shown
	if not w.is_empty() and w.has("rows") and mine:
		if bool(w.get("capped", false)):
			_try_end(false, "it did not settle or come back", before, _draft.get("try_far"), sense)
			return {}
		var ex: Dictionary = {"n": (_draft["examples"] as Array).size() + 1, "len_ms": int(w["len_ms"]), "rows": w["rows"],
			"trace": resample_levels(w["levels"] as Array, TRACE_POINTS), "kind": String(w.get("kind", KIND_GESTURE))}
		if w.has("plateau"):
			ex["plateau"] = w["plateau"]
			ex["base"] = w["base"]
		(_draft["examples"] as Array).append(ex)
		_draft["since_ms"] = int(w["to_t"])
		var after: Variant = shown if String(ex.kind) == KIND_STATE else _draft.get("try_far")
		# (gd6, build 761: light 1533 -> 1539 counted) the gate moved, the reading did not:
		# refused, its dot stays empty ("hexy proof: rule_try ... ok=false why=no_change")
		if not real_change(sense, before, after):
			_try_end(false, NO_CHANGE, before, after, sense)
			return {}
		_try_end(true, "", before, after, sense)
		if (_draft["examples"] as Array).size() >= EXAMPLES_NEEDED:
			_draft["gate"] = GATE_FULL
		return ex
	if t > until and not (mine and gate == GATE_MOVING):
		var why: String = "no change seen"
		if gate == GATE_HOLDING and not mine:
			why = "already changed before the press"
		elif gate == GATE_MOVING:
			why = "it was changing before the press"
		_try_end(false, why, before, _draft.get("try_far") if _draft.get("try_far") != null else shown, sense)
	if shown != null and t > until:
		_draft["shown_last"] = shown
	return {}


## (gd6, build 761) A try's why when its numbers did not move enough to be the change.
const NO_CHANGE: String = "no_change"
## The least change a try must show, per sense, in the card's unit: light by ratio (a
## cover: under half, or a flash: over double, and at least MIN_LUX_STEP lx), the others
## by an absolute step.
const MIN_LUX_STEP: float = 10.0
const MIN_STEP: Dictionary = {"body": 1.0, "sound": 10.0, "tilt": 15.0, "baro": 0.25, "steps": 20.0,
	"loc": 10.0, "near": 0.5, "pose": 0.2, "peer": 1.0}


## Whether before -> after is a real change of `sense` (a number missing: not judged, true).
static func real_change(sense: String, before: Variant, after: Variant) -> bool:
	if not (before is float or before is int) or not (after is float or after is int):
		return true
	var b: float = float(before)
	var a: float = float(after)
	if sense == "light":
		# (build 763) a cover is a DROP from the room before the press: under half of it
		# and at least MIN_LUX_STEP lx lower (an uncover, 64 -> 265, is no cover)
		return b - a >= MIN_LUX_STEP and a <= 0.5 * b
	return absf(a - b) >= float(MIN_STEP.get(sense, 0.0))


func _try_end(ok: bool, why: String, before: Variant, after: Variant, sense: String) -> void:
	var tries: Array = _draft["tries"]
	var tr: Dictionary = {"n": tries.size() + 1, "ok": ok, "why": why, "sense": sense, "unit": String(SHOWN_UNIT.get(sense, "")),
		"before": float(before) if before != null else null, "after": float(after) if after != null else null,
		"input": String(_draft.get("input", ""))}
	tries.append(tr)
	_tries_said.append(tr.duplicate())
	_draft["armed_until"] = -1
	_draft["armed_from"] = -1
	_draft["onset_t"] = -1
	_draft["try_far"] = null


## A try whose window ended with no row after it (the sense stopped reading): closed.
func try_stale(now_ms: int) -> void:
	if _draft.is_empty() or int(_draft.get("armed_until", -1)) < 0:
		return
	if now_ms > int(_draft["armed_until"]) + TRY_STALE_MS:
		_try_end(false, "no reading", _draft.get("try_before"), null, shown_sense(_draft["senses"] as Array))


## The tries ended since the last call (the shell's proof lines).
func take_tries() -> Array:
	var out: Array = _tries_said
	_tries_said = []
	return out


## (gd4) THE KIND NEW SKILL PICKED FROM THE SIGNAL: the kind most examples were cut as
## (a short change that came back = gesture, a held plateau = state).
static func kind_of(examples: Array) -> String:
	var states: int = 0
	for e in examples:
		if String((e as Dictionary).get("kind", KIND_GESTURE)) == KIND_STATE:
			states += 1
	return KIND_STATE if states * 2 > examples.size() else KIND_GESTURE


## An example's rows on the skill window grid (see "auto capture"): `span` its rows,
## `history` every kept row up to its end.
static func to_grid(history: Array, span: Array) -> Array:
	var n: int = SkillsScript.SAMPLES
	if span.size() <= n and history.size() >= n:
		return history.slice(history.size() - n)
	return resample_rows(span if span.size() > n else history, n)


## Rows resampled onto `n` rows, each channel linearly between its neighbours (a
## channel missing on a neighbour takes the nearer row's).
static func resample_rows(rows: Array, n: int) -> Array:
	var out: Array = []
	if rows.is_empty():
		return out
	for i in range(n):
		var x: float = float(i) * float(rows.size() - 1) / float(maxi(1, n - 1))
		var k: int = int(floor(x))
		var f: float = x - float(k)
		var a: Dictionary = rows[k]
		var b: Dictionary = rows[mini(k + 1, rows.size() - 1)]
		var near: Dictionary = a if f < 0.5 else b
		var r: Dictionary = {"t_ms": int(lerpf(float(a.get("t_ms", 0)), float(b.get("t_ms", 0)), f))}
		for sense in ORDER:
			var key: String = row_key(sense)
			var va: Array = values_of(a, sense)
			var vb: Array = values_of(b, sense)
			if va.is_empty() or vb.is_empty():
				r[key] = near.get(key)
			elif a.get(key) is Array:
				var m: Array = []
				for c in range(va.size()):
					m.append(lerpf(float(va[c]), float(vb[c]), f))
				r[key] = m
			else:
				r[key] = lerpf(float(va[0]), float(vb[0]), f)
		out.append(r)
	return out


## Levels averaged into `n` points (a trace to draw).
static func resample_levels(levels: Array, n: int) -> Array:
	var out: Array = []
	if levels.is_empty():
		return out
	for i in range(n):
		var from: int = int(floor(float(i) * levels.size() / n))
		var to: int = mini(levels.size(), maxi(from + 1, int(floor(float(i + 1) * levels.size() / n))))
		var sum: float = 0.0
		for k in range(from, to):
			sum += float(levels[k])
		out.append(sum / float(maxi(1, to - from)))
	return out


## The examples an auto draft caught: [{n, len_ms, trace}] (the rows stay here).
func learn_examples() -> Array:
	if _draft.is_empty() or not bool(_draft.get("auto", false)):
		return []
	return (_draft["examples"] as Array).map(func(e): return {"n": int(e["n"]), "len_ms": int(e["len_ms"]), "trace": (e["trace"] as Array).duplicate(),
		"kind": String(e.get("kind", KIND_GESTURE))})


## One live row while recording; ignored otherwise.
func learn_row(row: Dictionary) -> void:
	if _draft.is_empty() or String(_draft["state"]) != "recording":
		return
	if bool(_draft.get("auto", false)):
		var ex: Dictionary = _auto_row(row)
		if not ex.is_empty():
			_caught.append({"n": int(ex["n"]), "len_ms": int(ex["len_ms"]), "input": String(_draft.get("input", ""))})
		return
	var rows: Array = _draft["rows"]
	if rows.size() < MAX_ROWS:
		rows.append(row)


func _close_step(now_ms: int) -> void:
	var rows: Array = _draft["rows"]
	var from: int = int(_draft["seg_from"])
	if rows.size() > from:
		(_draft["steps"] as Array).append([from, rows.size()])
	_draft["seg_from"] = rows.size()
	_draft["elapsed_ms"] = int(_draft["elapsed_ms"]) + maxi(0, now_ms - int(_draft["seg_ms"]))


func learn_record_pause(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) != "recording":
		return {"ok": false, "reason": "not recording"}
	if bool(_draft.get("auto", false)):
		return {"ok": false, "reason": "Hexy cuts the examples by itself"}
	_close_step(now_ms)
	_draft["state"] = "paused"
	return {"ok": true, "reason": "paused: step %d cut" % (_draft["steps"] as Array).size()}


func learn_record_resume(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) != "paused":
		return {"ok": false, "reason": "not paused"}
	_draft["state"] = "recording"
	_draft["seg_ms"] = now_ms
	return {"ok": true, "reason": "recording step %d" % ((_draft["steps"] as Array).size() + 1)}


func learn_record_finish(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) == "finished":
		return {"ok": false, "reason": "nothing is being recorded"}
	if bool(_draft.get("auto", false)):
		var k: int = (_draft["examples"] as Array).size()
		if k < EXAMPLES_NEEDED:
			return {"ok": false, "reason": "Hexy needs %d examples, %d caught" % [EXAMPLES_NEEDED, k]}
		_draft["elapsed_ms"] = maxi(0, now_ms - int(_draft["seg_ms"]))
		_draft["state"] = "finished"
		return {"ok": true, "reason": "%d examples caught · what is this called?" % k}
	if String(_draft["state"]) == "recording":
		_close_step(now_ms)
	_draft["state"] = "finished"
	if (_draft["steps"] as Array).is_empty():
		return {"ok": false, "reason": "nothing recorded: no sense row arrived while recording", "state": "finished"}
	return {"ok": true, "reason": "%d steps recorded · what is this called?" % (_draft["steps"] as Array).size()}


## {ok, reason, record?}. record is what the journal keeps.
func learn_record_save(name: String, id: String, wall_ms: int) -> Dictionary:
	if _draft.is_empty():
		return {"ok": false, "reason": "nothing recorded to save"}
	if String(_draft["state"]) != "finished":
		return {"ok": false, "reason": "finish the recording first"}
	if name.strip_edges() == "":
		return {"ok": false, "reason": "a skill needs a name"}
	if bool(_draft.get("auto", false)):
		return _save_examples(name, id, wall_ms)
	var rows: Array = _draft["rows"]
	var senses: Array = []
	for s in _draft["senses"]:
		var everywhere: bool = not rows.is_empty()
		for r in rows:
			if not row_senses(r as Dictionary).has(s):
				everywhere = false
				break
		if everywhere:
			senses.append(s)
	if senses.is_empty():
		return {"ok": false, "reason": "no sense read on every row of the recording: nothing to keep"}
	var channels: int = channels_of(senses)
	var steps: Array = []
	var seconds: Array = []
	for seg in _draft["steps"]:
		var vecs: Array = []
		for i in range(int(seg[0]), int(seg[1])):
			vecs.append(vector_of(rows[i] as Dictionary, senses))
		steps.append(vecs)
		seconds.append(float(vecs.size()) / SkillsScript.RATE_HZ)
	if steps.is_empty():
		return {"ok": false, "reason": "nothing recorded to save"}
	var need_tag: String = "" if _draft["need"] == null else String(_draft["need"])
	var taught: Dictionary = skills.record(id, steps, channels, need_tag)
	if not bool(taught.ok):
		return {"ok": false, "reason": String(taught.reason)}
	if need_tag == "":
		# No need was named: the saved columns carry no need key at all (absence, not "").
		for col in taught.columns:
			(col as Dictionary).erase("need")
	var rec: Dictionary = {
		"id": id, "name": name.strip_edges(),
		"senses": senses, "channels": channels, "samples": SkillsScript.SAMPLES, "steps": steps.size(),
		"step_seconds": seconds, "at_ms": wall_ms, "columns": taught.columns,
	}
	return {"ok": true, "reason": "saved %s: %d steps (%s)" % [rec.name, steps.size(), ", ".join(PackedStringArray(senses))],
		"record": rec, "draft_samples": rows.size()}


## (gd2) An auto draft's save: its examples, each one window on the grid, taught as ONE
## step (one column, one YES per example: SkillsScript.record_examples).
func _save_examples(name: String, id: String, wall_ms: int) -> Dictionary:
	var examples: Array = _draft["examples"]
	if examples.size() < EXAMPLES_NEEDED:
		return {"ok": false, "reason": "Hexy needs %d examples, %d caught" % [EXAMPLES_NEEDED, examples.size()]}
	var senses: Array = []
	for s in _draft["senses"]:
		var everywhere: bool = true
		for e in examples:
			for r in e["rows"]:
				if not row_senses(r as Dictionary).has(s):
					everywhere = false
		if everywhere:
			senses.append(s)
	if senses.is_empty():
		return {"ok": false, "reason": "no sense read on every row of the examples: nothing to keep"}
	var channels: int = channels_of(senses)
	var windows: Array = []
	var samples: int = 0
	for e in examples:
		var vecs: Array = []
		for r in e["rows"]:
			vecs.append(vector_of(r as Dictionary, senses))
		samples += vecs.size()
		windows.append(vecs)
	var need_tag: String = "" if _draft["need"] == null else String(_draft["need"])
	var taught: Dictionary = skills.record_examples(id, windows, channels, need_tag)
	if not bool(taught.ok):
		return {"ok": false, "reason": String(taught.reason)}
	if need_tag == "":
		for col in taught.columns:
			(col as Dictionary).erase("need")
	var rec: Dictionary = {
		"id": id, "name": name.strip_edges(),
		"senses": senses, "channels": channels, "samples": SkillsScript.SAMPLES, "steps": 1,
		"step_seconds": [float(SkillsScript.SAMPLES) / SkillsScript.RATE_HZ], "at_ms": wall_ms, "columns": taught.columns,
		"examples": examples.size(), "example_ms": examples.map(func(e): return int(e["len_ms"])),
	}
	if String(_draft.get("input", "")) != "":
		rec["input"] = String(_draft["input"])
	# (gd4) the kind picked from the signal; a state keeps where it was learnt (the
	# plateaus' and baselines' means), the watcher's check that a state fits
	rec["kind"] = kind_of(examples)
	if rec.kind == KIND_STATE:
		var held: Array = examples.filter(func(e): return e.has("plateau"))
		var p: Array = _mean_vectors(held.map(func(e): return e["plateau"]))
		var b: Array = _mean_vectors(held.map(func(e): return e["base"]))
		if p.size() == channels and b.size() == channels:
			# (cq2 fix) each channel's spread over the examples' plateaus: its band (band_of)
			var spread: Array = []
			for c in range(channels):
				var lo: float = INF
				var hi: float = -INF
				for e in held:
					lo = minf(lo, float(e["plateau"][c]))
					hi = maxf(hi, float(e["plateau"][c]))
				spread.append(snappedf(maxf(0.0, hi - lo), 0.001))
			rec["state"] = {"plateau": p.map(func(x): return snappedf(float(x), 0.001)), "base": b.map(func(x): return snappedf(float(x), 0.001)),
				"spread": spread}
	return {"ok": true, "reason": "saved %s: %d examples (%s)" % [rec.name, examples.size(), ", ".join(PackedStringArray(senses))],
		"record": rec, "draft_samples": samples}


static func _mean_vectors(vs: Array) -> Array:
	var acc: Array = []
	for v in vs:
		if not (v is Array):
			continue
		if acc.is_empty():
			acc.resize((v as Array).size())
			acc.fill(0.0)
		if (v as Array).size() != acc.size():
			continue
		for c in range(acc.size()):
			acc[c] = float(acc[c]) + float(v[c])
	return acc.map(func(a): return float(a) / float(maxi(1, vs.size())))


## The journal kept the record: the draft is done.
func learn_saved() -> void:
	_draft = {}


## The journal could not keep it: the brain forgets the columns, the draft stays.
func learn_unsaved(rec: Dictionary) -> void:
	skills.forget(String(rec.get("id", "")), int(rec.get("steps", 0)), int(rec.get("channels", 0)))


func learn_record_discard() -> Dictionary:
	if _draft.is_empty():
		return {"ok": false, "reason": "nothing to discard"}
	_draft = {}
	return {"ok": true, "reason": "discarded"}


## {state, need, elapsed_s, senses, steps} or null when no draft is open.
func learn_state(now_ms: int) -> Variant:
	if _draft.is_empty():
		return null
	var elapsed: int = int(_draft["elapsed_ms"])
	if String(_draft["state"]) == "recording":
		elapsed += maxi(0, now_ms - int(_draft["seg_ms"]))
	var steps: int = (_draft["steps"] as Array).size()
	if String(_draft["state"]) == "recording":
		steps += 1
	if bool(_draft.get("auto", false)):
		# (gd2) an auto draft: its examples are its parts; where the gate stands.
		var ex: Array = learn_examples()
		return {"state": String(_draft["state"]), "need": _draft["need"], "elapsed_s": float(elapsed) / 1000.0,
			"senses": (_draft["senses"] as Array).duplicate(), "steps": ex.size(), "auto": true,
			"input": String(_draft.get("input", "")), "gate": String(_draft["gate"]), "level": float(_draft["level"]),
			"examples": ex, "needed": EXAMPLES_NEEDED, "waiting_s": float(maxi(0, now_ms - int(_draft["since_ms"]))) / 1000.0,
			"kind": kind_of(_draft["examples"] as Array) if not (_draft["examples"] as Array).is_empty() else null,
			"holding": String(_draft["gate"]) == GATE_HOLDING,
			# (gd5) the card's tries: explicit, the one armed now (s left), each try's outcome
			"explicit": bool(_draft.get("explicit", false)), "armed": int(_draft.get("armed_until", -1)) >= 0,
			"armed_s": float(maxi(0, int(_draft.get("armed_until", -1)) - now_ms)) / 1000.0 if int(_draft.get("armed_until", -1)) >= 0 else 0.0,
			"tries": (_draft.get("tries", []) as Array).duplicate(true)}
	return {"state": String(_draft["state"]), "need": _draft["need"], "elapsed_s": float(elapsed) / 1000.0,
		"senses": (_draft["senses"] as Array).duplicate(), "steps": steps}


# -- teach ----------------------------------------------------------------------

func teach_practice_start(rec: Dictionary, live_senses: Array, now_ms: int, wall_ms: int) -> Dictionary:
	if rec.is_empty():
		return {"ok": false, "reason": "no such skill"}
	if not _teach.is_empty():
		return {"ok": false, "reason": "already practising %s: done or skip its steps first" % String(_teach["name"])}
	var senses: Array = rec.get("senses", []) as Array
	for s in senses:
		if not live_senses.has(s):
			return {"ok": false, "reason": "%s needs %s, and %s is not reading now" % [String(rec.name), String(s), String(s)]}
	var channels: int = int(rec.get("channels", 0))
	var held: Dictionary = skills.holds(String(rec.id), int(rec.get("steps", 0)), channels)
	if not bool(held.ok):
		return {"ok": false, "reason": String(held.reason)}
	_teach = {"id": String(rec.id), "name": String(rec.name),
		"senses": senses.duplicate(), "channels": channels, "steps": int(rec.steps), "step": 0,
		"s": null, "scored_ms": -1, "hold_from": -1, "credited": [], "skipped": [], "why": "no window yet",
		"wall_from": wall_ms, "from_ms": now_ms}
	if gated(rec):
		# (gd3, gd2 check D1) a skill caught as gestures is practised as gestures: the same cut
		_teach["gated"] = new_gate()
		_teach["why"] = "do the movement once"
	return {"ok": true, "reason": "step 1 of %d: %s" % [int(rec.steps), String(rec.name)]}


## (gd3) Whether a skill is practised and watched as caught gestures: one step taught
## from examples cut by the gate (practice.gd auto capture).
static func gated(rec: Dictionary) -> bool:
	return int(rec.get("examples", 0)) > 0 and int(rec.get("steps", 0)) == 1


## The last T rows of `rows` as a window for the skill's senses, or a reason.
func window_of(rows: Array, senses: Array, now_ms: int) -> Dictionary:
	var n: int = SkillsScript.SAMPLES
	if rows.size() < n:
		return {"why": "not enough rows yet (%d of %d)" % [rows.size(), n]}
	var tail: Array = rows.slice(rows.size() - n)
	if now_ms - int((tail[n - 1] as Dictionary)["t_ms"]) > FRESH_MS:
		return {"why": "the window is stale"}
	var vecs: Array = []
	var prev: int = -1
	for r in tail:
		var t: int = int((r as Dictionary)["t_ms"])
		if prev >= 0 and t - prev > MAX_ROW_GAP_MS:
			return {"why": "the window has a gap"}
		prev = t
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.is_empty():
			return {"why": "a sense dropped out of the window"}
		vecs.append(v)
	return {"window": SkillsScript.window_at(vecs, 0, channels_of(senses)),
		"from_t": int((tail[0] as Dictionary)["t_ms"]), "to_t": int((tail[n - 1] as Dictionary)["t_ms"])}


## One tick of practice over the live rows.
func teach_tick(rows: Array, now_ms: int) -> void:
	if _teach.is_empty():
		return
	if _teach.has("gated"):
		_gated_tick(rows)
		return
	var w: Dictionary = window_of(rows, _teach["senses"] as Array, now_ms)
	if not w.has("window"):
		_teach["s"] = null
		_teach["hold_from"] = -1
		_teach["why"] = String(w["why"])
		return
	var m: Dictionary = skills.match_step(String(_teach["id"]), int(_teach["step"]), w["window"], int(_teach["channels"]))
	if not bool(m.ok):
		_teach["s"] = null
		_teach["hold_from"] = -1
		_teach["why"] = String(m.reason)
		return
	var s: float = float(m.s)
	var prev_end: int = int(_teach["scored_ms"])
	_teach["s"] = s
	_teach["scored_ms"] = int(w["to_t"])
	_teach["why"] = ""
	# THE HOLD IS MEASURED IN ROWS: it runs from the last row of the first
	# passing window to the last row of this one, and continues only when this
	# window reaches back over the previous one's end (one contiguous run of
	# rows, every window of it passing); otherwise it starts again here.
	if s >= SkillsScript.PASS_S:
		if int(_teach["hold_from"]) < 0 or prev_end < 0 or int(w["from_t"]) > prev_end:
			_teach["hold_from"] = int(w["to_t"])
	else:
		_teach["hold_from"] = -1


## (gd3, gd2 check D1) A GATED PRACTICE: the live rows go through the cut Learn caught
## the examples with (onset, pre-roll, stillness), so a short gesture is scored as ONE
## window, the window it was learnt as -- not as sliding 2 s windows that a single
## wave never fills. The fly scores the whole caught window; a window scoring >= the
## pass line holds the step for the window's own length, the grid's SAMPLES rows
## (2 s at 16 Hz: the hold a sliding practice asks of every window). Between gestures
## the last window's score stands until the next one closes.
func _gated_tick(rows: Array) -> void:
	var senses: Array = _teach["senses"] as Array
	for w in gate_rows(_teach["gated"] as Dictionary, rows, senses):
		if not w.has("rows") or bool(w.get("capped", false)):
			continue  # (gd4) a state's exit, or a capped change: nothing to score
		var values: PackedFloat32Array = window_values(w["rows"] as Array, senses)
		if values.is_empty():
			_teach["s"] = null
			_teach["hold_from"] = -1
			_teach["why"] = "a sense dropped out of the window"
			continue
		var m: Dictionary = skills.match_step(String(_teach["id"]), int(_teach["step"]), values, int(_teach["channels"]))
		if not bool(m.ok):
			_teach["s"] = null
			_teach["hold_from"] = -1
			_teach["why"] = String(m.reason)
			continue
		_teach["s"] = float(m.s)
		_teach["scored_ms"] = int(w["to_t"])
		_teach["why"] = ""
		var window_ms: int = roundi(float(SkillsScript.SAMPLES) / SkillsScript.RATE_HZ * 1000.0)
		_teach["hold_from"] = int(w["to_t"]) - window_ms if float(m.s) >= SkillsScript.PASS_S else -1


func _held_s(now_ms: int) -> float:
	if _teach.is_empty() or int(_teach["hold_from"]) < 0:
		return 0.0
	return float(int(_teach["scored_ms"]) - int(_teach["hold_from"])) / 1000.0


func teach_practice_done(now_ms: int) -> Dictionary:
	if _teach.is_empty():
		return {"ok": false, "reason": "not practising"}
	var fresh: bool = int(_teach["scored_ms"]) >= 0 and now_ms - int(_teach["scored_ms"]) <= 1500 + FRESH_MS
	var held: float = _held_s(now_ms)
	if _teach["s"] == null or not fresh:
		return {"ok": false, "reason": "not yet: no live match (%s)" % String(_teach["why"])}
	if held < SkillsScript.PASS_HOLD_S:
		return {"ok": false, "reason": "not yet, match %.1f, held %.1f s of %.0f" % [float(_teach["s"]), held, SkillsScript.PASS_HOLD_S],
			"match": float(_teach["s"]), "held_s": held}
	(_teach["credited"] as Array).append(int(_teach["step"]))
	return _next(now_ms, "%s: %d of %d" % [String(_teach["name"]), int(_teach["step"]) + 1, int(_teach["steps"])],
		float(_teach["s"]), held)


func teach_practice_skip(now_ms: int) -> Dictionary:
	if _teach.is_empty():
		return {"ok": false, "reason": "not practising"}
	(_teach["skipped"] as Array).append(int(_teach["step"]))
	return _next(now_ms, "skipped step %d of %d: no credit" % [int(_teach["step"]) + 1, int(_teach["steps"])], -1.0, 0.0)


func _next(now_ms: int, reason: String, s: float, held: float) -> Dictionary:
	_teach["step"] = int(_teach["step"]) + 1
	_teach["hold_from"] = -1
	_teach["s"] = null
	_teach["scored_ms"] = -1
	if int(_teach["step"]) < int(_teach["steps"]):
		return {"ok": true, "reason": reason}
	var done: Dictionary = _teach
	_teach = {}
	if not (done["skipped"] as Array).is_empty():
		return {"ok": true, "reason": reason + " · finished without credit (%d skipped)" % (done["skipped"] as Array).size(),
			"finished": true}
	return {"ok": true, "reason": reason, "finished": true, "completion": {
		"skill": String(done["id"]), "name": String(done["name"]),
		"senses": done["senses"], "steps": int(done["steps"]),
		"match": s, "held_s": held, "from_ms": int(done["from_ms"]), "to_ms": now_ms,
		"completion_id": "teach:%s:%d" % [String(done["id"]), int(done["wall_from"])]}}


## Saved completion ids from the old Learn name still identify the same practice.
static func completion_aliases(id: String) -> PackedStringArray:
	if id.begins_with("teach:"):
		return PackedStringArray([id, "learn:" + id.substr(6)])
	if id.begins_with("learn:"):
		return PackedStringArray([id, "teach:" + id.substr(6)])
	return PackedStringArray([id])


## (t9) Where practice stands: {id, step (0-based), channels, senses}, or {} when not practising.
func teach_at() -> Dictionary:
	if _teach.is_empty():
		return {}
	return {"id": String(_teach["id"]), "step": int(_teach["step"]), "channels": int(_teach["channels"]),
		"senses": (_teach["senses"] as Array).duplicate()}


## The last SAMPLES rows of `rows` as one lane per channel of `senses`, each value
## placed on a demo's lanes (mid and span from SkillsScript.demo_of), 0.5 the mid.
## Fewer rows than that give shorter lanes; a row missing a sense ends the lane there.
static func lanes_of(rows: Array, senses: Array, mid: Array, span: Array) -> Array:
	var lanes: Array = []
	for c in range(mid.size()):
		lanes.append([])
	var tail: Array = rows.slice(maxi(0, rows.size() - SkillsScript.SAMPLES))
	for r in tail:
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.size() != mid.size():
			continue
		for c in range(mid.size()):
			(lanes[c] as Array).append(0.5 + (float(v[c]) - float(mid[c])) / float(span[c]))
	return lanes


## {skill, step, steps, match, held_s, why} or null when not practising.
func teach_state(now_ms: int) -> Variant:
	if _teach.is_empty():
		return null
	return {"skill": String(_teach["name"]), "step": int(_teach["step"]) + 1, "steps": int(_teach["steps"]),
		"match": _teach["s"], "held_s": _held_s(now_ms), "why": String(_teach["why"]) if _teach["s"] == null else null}


# -- (gd3) the watcher ----------------------------------------------------------
## owner: "it needs to trigger something". WHILE THE APP IS OPEN (the shell decides
## when: foreground, nothing caught or practised), the live rows go through the same
## cut as Learn's capture, one gate per sense set, and each window it closes is
## scored by the fly against the skills watched (Skill.match on step 0, the one KC
## code of the window scored for each). The fly decides: its verdict "recognized"
## (FlySkillMemory recognize_at) is a recognition; no second model, no label of our own.
## A target is {id, name, channels, senses}. Each closed window gives
## {len_ms, to_t, capped, rows, senses, channels, window, best: {id, name, s, verdict} or {}}.
var _watch: Dictionary = {}


func watch_reset() -> void:
	_watch = {}


## (gd4 debug) The level gates watched now: key -> {gate, level, x (last readings),
## base, s (the fly's last score on a closed window, null none)}.
func watch_gates() -> Dictionary:
	var out: Dictionary = {}
	for key in _watch:
		var g: Dictionary = _watch[key]
		if not g.has("last_x") and not is_level(String(key).split(",")):
			continue
		out[key] = {"gate": String(g.get("gate", "")), "level": float(g.get("level", 0.0)), "x": (g.get("last_x", []) as Array).duplicate(),
			"base": (g.get("base", []) as Array).duplicate(), "s": g.get("last_s")}
	return out


func watch(rows: Array, targets: Array) -> Array:
	var by: Dictionary = {}
	for t in targets:
		var key: String = ",".join(PackedStringArray((t as Dictionary).get("senses", [])))
		if not by.has(key):
			by[key] = []
		(by[key] as Array).append(t)
	for key in _watch.keys():
		if not by.has(key):
			_watch.erase(key)
	var out: Array = []
	for key in by:
		var group: Array = by[key]
		var senses: Array = (group[0] as Dictionary).get("senses", []) as Array
		var channels: int = channels_of(senses)
		if not _watch.has(key):
			_watch[key] = new_gate()  # (cq4) never seeded: the live room is read afresh
		for w in gate_rows(_watch[key] as Dictionary, rows, senses):
			if String(w.get("edge", "")) == "exit":
				# (gd4) a state ended on this sense set: the shell ends the states it held
				out.append({"edge": "exit", "kind": KIND_STATE, "key": key, "to_t": int(w["to_t"]), "senses": senses.duplicate(), "best": {}})
				continue
			var values: PackedFloat32Array = window_values(w["rows"] as Array, senses)
			if values.is_empty():
				continue
			var kind: String = String(w.get("kind", KIND_GESTURE))
			# (gd4) a state's enter is scored only against state skills (whose learnt
			# plateau it fits), a gesture only against gesture skills
			var fit: Array = group.filter(func(t): return String((t as Dictionary).get("kind", KIND_GESTURE)) == kind 				and (kind != KIND_STATE or state_fits(w.get("plateau", []) as Array, w.get("live", []) as Array, bool(w.get("based", false)), (t as Dictionary).get("state"), senses)))
			if kind == KIND_STATE and fit.is_empty():
				# a plateau no state skill was learnt on (a dim room against a learnt
				# bright baseline): not held, the baseline starts again from it
				(_watch[key] as Dictionary)["gate"] = GATE_WAITING
				(_watch[key] as Dictionary)["base"] = (w.get("plateau", []) as Array).duplicate()
				# (cq4) that plateau was reached by a change seen and held steady: it is the
				# live room now, read from its onset to its enter
				(_watch[key] as Dictionary)["hist"] = [[int(w.get("t_on", w["to_t"])), (w.get("plateau", []) as Array).duplicate()],
					[int(w["to_t"]), (w.get("plateau", []) as Array).duplicate()]]
			var best: Dictionary = {}
			# a window closed by the length cap is not a gesture: not scored, never recognised
			for sc: Dictionary in ([] if bool(w["capped"]) or fit.is_empty() else skills.match_many(fit.map(func(t): return String((t as Dictionary).id)), 0, values, channels)):
				if bool(sc.ok) and (best.is_empty() or float(sc.s) > float(best.s)):
					for t in fit:
						if String((t as Dictionary).id) == String(sc.id):
							best = {"id": String(sc.id), "name": String((t as Dictionary).get("name", "")), "s": float(sc.s), "verdict": String(sc.verdict)}
			if kind == KIND_STATE and not fit.is_empty():
				# (cq3) A STATE IS RECOGNISED BY ITS BAND, NOT THE FLY: every learnt channel
				# inside its learnt band (plateau_fits) is the state; the fly's score on the
				# still enter window is noisy (cq1 0.93 / 0.73, cq3 0.55 on the same cover),
				# so it is kept for the log ("fly"), never the gate. The shell then asks the
				# state to have held STATE_HOLD_MS before it fires.
				if best.is_empty():
					var t0: Dictionary = fit[0]
					best = {"id": String(t0.id), "name": String(t0.get("name", "")), "s": float(t0.get("score", 0.0)) if t0.get("score") != null else 0.0, "verdict": "recognized"}
				best["fly"] = String(best.get("verdict", ""))
				best["verdict"] = "recognized"
				best["by"] = "band"
			(_watch[key] as Dictionary)["last_s"] = float(best.s) if not best.is_empty() else null
			out.append({"edge": String(w.get("edge", "window")), "kind": kind, "key": key, "len_ms": int(w["len_ms"]), "to_t": int(w["to_t"]), "fit_n": fit.size(), "t_on": int(w.get("t_on", w["to_t"])),
				"capped": bool(w["capped"]), "rows": w["rows"], "senses": senses.duplicate(), "plateau": w.get("plateau", []), "live": w.get("live", []), "based": bool(w.get("based", false)),
				"channels": channels, "window": values, "best": best})
	return out
