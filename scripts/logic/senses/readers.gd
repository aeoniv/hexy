extends RefCounted
## (gd4, owner: "every sense the phone has can learn", "everything") THE READERS:
## one place that reads each sense a comb cell stands for, in its own unit, and
## writes the held senses onto the live rows (live.gd extra_provider) on the scale
## the skills' level gate cuts them on (practice.gd WIDTH / LEVEL).
##
##   sense   source (handed in by the shell)                 unit       row channels
##   motion  the engine's accelerometer + gyroscope (live)   m/s2       (live.gd: motion)
##   mic     the engine's microphone (live, D34: opened only  %          (live.gd: sound)
##           for a sound skill or a shared act)
##   light   ixmnn light sensor (get_ambient_lux_sample)     lx         log10(10 + lux) / 4 - 0.25
##   near    ixmnn proximity (get_proximity_sample, ixmnn/11  cm         1 near / 0 far
##           max_range: near below it)
##   tilt    the engine's gravity (MotionSeam.gravity)        deg        unit gravity x 0.5 (3)
##   baro    ixmnn barometer (get_pressure_sample, ixmnn/11)  hPa        hPa
##   steps   the step detector or the accelerometer's steps   steps/min  cadence / 120
##           (senses.steps_reading; IxMnn step_events)
##   loc     ixloc coarse fixes: metres from the first fix    m          metres / 1000
##           this run (kept in memory only, never stored)
##   pose    ixbody front camera on Live (body_live.gd):      pose       [upright, face seen]
##           posture's upright and whether a face is seen
##   peer    the mesh: Hexys linked directly near             peers      count / 4
##   clock   the phone's local time                           hh:mm      (not a skill channel)
##
## Each reader answers twice: PRESENT (the phone has the source at all: a sensor in
## Android's inventory, the plugin, the grant) and NOW (a value this instant, or why
## not). A sense a phone truly lacks stays dashed on its cell with its reason. The
## fast readers (light, near, tilt, baro) are read on every row (16 Hz); the slow ones
## once each SLOW_MS. Nothing is invented: no value -> null on the row, a gap.
##
## Logic layer: loads nothing; every source is a Callable the shell (actions.gd) or a
## test hands in: sources[name] -> raw (see raw_* below), present[name] -> why ("" =
## present).

const NAMES: PackedStringArray = ["motion", "mic", "light", "near", "tilt", "baro", "steps", "loc", "pose", "peer", "clock"]
## The unit on the card (and, ASCII, in the proof line).
const UNIT: Dictionary = {"motion": "m/s²", "mic": "%", "light": "lx", "near": "cm", "tilt": "°", "baro": "hPa",
	"steps": "steps/min", "loc": "m", "pose": "pose", "peer": "peers", "clock": "hh:mm"}
const UNIT_ASCII: Dictionary = {"motion": "m/s2", "mic": "pct", "light": "lx", "near": "cm", "tilt": "deg", "baro": "hPa",
	"steps": "steps/min", "loc": "m", "pose": "pose", "peer": "peers", "clock": "hh:mm"}
## The readers whose value goes onto every live row (cheap: one native answer each).
const FAST: PackedStringArray = ["light", "near", "tilt", "baro"]
## The readers whose value goes onto the rows from a cache refreshed each SLOW_MS.
const SLOW: PackedStringArray = ["steps", "loc", "pose", "peer"]
const SLOW_MS: int = 1000
## Below this light the sensor's steps (0, 2, 5 lx...) are one "dark" on the light channel.
const DARK_LX: float = 10.0
## The comb cell each reader stands on (the light cell carries its partner, near).
const CELL: Dictionary = {"motion": "motion", "mic": "mic", "light": "light", "near": "light", "tilt": "tilt",
	"baro": "baro", "steps": "motion", "loc": "loc", "pose": "body", "peer": "peer", "clock": "clock"}

## name -> Callable() -> the raw value (see channels_of for each shape) or null.
var sources: Dictionary = {}
## name -> Callable() -> String: "" when the phone has the source, else why not.
var present: Dictionary = {}
var _slow: Dictionary = {}
var _slow_ms: int = -1


## The raw value of `name` now (null when none), through its source.
func raw(name: String) -> Variant:
	var c: Variant = sources.get(name)
	if not (c is Callable) or not (c as Callable).is_valid():
		return null
	var v: Variant = (c as Callable).call()
	if v is Dictionary and (v as Dictionary).is_empty():
		return null
	return v


## Why the phone lacks `name` ("" = it has it).
func why_absent(name: String) -> String:
	var c: Variant = present.get(name)
	if not (c is Callable) or not (c as Callable).is_valid():
		return "no reader for %s in this build" % name
	return String((c as Callable).call())


# -- the conversions (pure) -------------------------------------------------------

## The row channels of a raw value: a float (width 1), an Array (wider), or null.
static func channels_of(name: String, v: Variant) -> Variant:
	if v == null:
		return null
	match name:
		"light":
			# log10(DARK_LX + lux) / 4 - 0.25: the sensor's coarse steps under DARK_LX read as one dark
			return clampf(log(DARK_LX + maxf(0.0, float(v))) / log(10.0) / 4.0 - 0.25, 0.0, 1.5) if _num(v) else null
		"near":
			return (1.0 if bool((v as Dictionary).get("near", false)) else 0.0) if v is Dictionary else null
		"tilt":
			if v is Vector3 and (v as Vector3).length() > 0.5:
				var g: Vector3 = (v as Vector3).normalized() * 0.5
				return [g.x, g.y, g.z]
			return null
		"baro":
			return float(v) if _num(v) and float(v) > 0.0 else null
		"steps":
			return clampf(float(v) / 120.0, 0.0, 2.0) if _num(v) else null
		"loc":
			return float(v) / 1000.0 if _num(v) else null
		"pose":
			if v is Dictionary and (v as Dictionary).get("upright") != null:
				return [clampf(float((v as Dictionary).upright), 0.0, 1.0), 1.0 if bool((v as Dictionary).get("face", false)) else 0.0]
			return null
		"peer":
			return float(int(v)) / 4.0 if _num(v) else null
	return null


static func _num(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


## The value in its unit, for the card ("" without one).
static func text_of(name: String, v: Variant) -> String:
	if v == null:
		return ""
	match name:
		"light":
			return "%d lx" % roundi(float(v)) if _num(v) else ""
		"near":
			if v is Dictionary:
				return "%s · %d cm" % ["near" if bool((v as Dictionary).get("near", false)) else "far", roundi(float((v as Dictionary).get("cm", 0.0)))]
		"tilt":
			if v is Vector3 and (v as Vector3).length() > 0.5:
				return "%d°" % roundi(rad_to_deg((v as Vector3).angle_to(Vector3(0.0, -1.0, 0.0))))
		"baro":
			return "%.1f hPa" % float(v) if _num(v) else ""
		"steps":
			return "%d steps/min" % roundi(float(v)) if _num(v) else ""
		"loc":
			return "%d m" % roundi(float(v)) if _num(v) else ""
		"pose":
			if v is Dictionary:
				var d: Dictionary = v
				# (gd6, Fold build 704: float(null) every 1.2 s) the upright may be null
				var up: Variant = d.get("upright")
				var posture: Variant = d.get("posture")
				var word: String = String(posture) if posture is String and String(posture) != "" else ("upright %.1f" % float(up) if _num(up) else "unseen")
				return "%s · %s" % [word, "face" if bool(d.get("face", false)) else "no face"]
		"peer":
			return "%d near" % int(v) if _num(v) else ""
		"clock":
			if _num(v):
				var mins: int = int(floor(float(v) * 60.0)) % (24 * 60)
				return "%02d:%02d" % [mins / 60, mins % 60]
	return ""


## (gd5) The number a comb cell shows (one reading in its unit, short): near in cm
## (the raw distance, not near / far), the pose's upright; else text_of.
static func short_of(name: String, v: Variant, text: String) -> String:
	if v == null:
		return ""
	match name:
		"near":
			if v is Dictionary and ((v as Dictionary).get("cm") is float or (v as Dictionary).get("cm") is int):
				return "%d cm" % roundi(float((v as Dictionary).cm))
			return ""
		"steps":
			return "%d/min" % roundi(float(v)) if _num(v) else ""
		"pose":
			if v is Dictionary and (v as Dictionary).get("upright") != null:
				return "%d %%" % roundi(clampf(float((v as Dictionary).upright), 0.0, 1.0) * 100.0)
			return ""
	return text


## The cell's level 0..1 (its live trace): the row channel's own scale.
static func level_of(name: String, v: Variant) -> Variant:
	var ch: Variant = channels_of(name, v)
	match name:
		"tilt":
			return clampf(rad_to_deg((v as Vector3).angle_to(Vector3(0.0, -1.0, 0.0))) / 180.0, 0.0, 1.0) if ch != null else null
		"pose":
			return float((ch as Array)[0]) if ch is Array else null
		"baro":
			return clampf(fposmod(float(v) * 4.0, 1.0), 0.0, 1.0) if ch != null else null  # 0.25 hPa a turn: a stair shows
		"clock":
			return clampf(float(v) / 24.0, 0.0, 1.0) if _num(v) else null
	return clampf(float(ch), 0.0, 1.0) if ch is float else null


# -- the rows ------------------------------------------------------------------------

## The held senses' channels for one live row: {light, near, tilt, baro, steps, loc,
## pose, peer} each its channels or null. The slow ones from a cache refreshed each SLOW_MS.
func row(now_ms: int) -> Dictionary:
	if _slow_ms < 0 or now_ms - _slow_ms >= SLOW_MS or now_ms < _slow_ms:
		_slow_ms = now_ms
		for n in SLOW:
			_slow[n] = channels_of(n, raw(n))
	var out: Dictionary = {}
	for n in FAST:
		out[n] = channels_of(n, raw(n))
	for n in SLOW:
		out[n] = _slow.get(n)
	return out


## Every reader now: name -> {ok (present), live (a value now), unit, text, level, why}.
func view() -> Dictionary:
	var out: Dictionary = {}
	for n in NAMES:
		var absent: String = why_absent(n)
		var v: Variant = raw(n) if absent == "" else null
		var text: String = text_of(n, v)
		if n == "motion" or n == "mic":
			text = ""  # the live rows' own (sense.gd value_text)
		out[n] = {"ok": absent == "", "live": v != null, "unit": String(UNIT[n]), "text": text, "short": short_of(n, v, text),
			"level": level_of(n, v) if v != null else null, "why": absent if absent != "" else ("" if v != null else "no reading yet"),
			"cell": String(CELL[n]), "line": line_of(n, absent, v != null)}
	return out


## One reader's proof line: "reader <sense> ok=<bool> unit=<ascii unit> why=<..>".
static func line_of(name: String, absent: String, reading: bool) -> String:
	var why: String = absent if absent != "" else ("reading" if reading else "no reading yet")
	return "reader %s ok=%s unit=%s why=%s" % [name, str(absent == "").to_lower(), String(UNIT_ASCII[name]), why]


## The boot proof line of each reader: "reader <sense> ok=<bool> unit=<u> why=<...>".
func proof_lines() -> Array:
	var out: Array = []
	for n in NAMES:
		var absent: String = why_absent(n)
		out.append(line_of(n, absent, absent == "" and raw(n) != null))
	return out
