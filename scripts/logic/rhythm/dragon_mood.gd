extends RefCounted

## THE DRAGON'S MOOD LAYER (owner plan 2026-11-19). Pure: six rhythm levels in,
## six mood values 0..1 out, eased SLOWLY (time constant TAU_S, minutes) so it
## never flickers. The reflex layer (sensors) stays in the character; this is
## the slow layer over it.
##   line 1 body   -> gait    springy (1) / heavy (0)
##   line 2 light  -> glow    bright / dim
##   line 3 sound  -> breath  quick / slow
##   line 4 place  -> gaze    curious (wanders) / settled on the user
##   line 5 people -> tail    open / curled
##   line 6 rest   -> head    up / low

const KEYS: Array[String] = ["gait", "glow", "breath", "gaze", "tail", "head"]
const TAU_S: float = 120.0


static func neutral() -> Dictionary:
	var out: Dictionary = {}
	for k: String in KEYS:
		out[k] = 0.5
	return out


## The mood a rhythm asks for: each line's level, clamped; a missing or
## non-finite level keeps 0.5 (neither).
static func targets(levels: Variant) -> Dictionary:
	var out: Dictionary = neutral()
	if not (levels is Array) or (levels as Array).size() != KEYS.size():
		return out
	for i in range(KEYS.size()):
		var v: Variant = levels[i]
		if (v is float or v is int) and is_finite(float(v)):
			out[KEYS[i]] = clampf(float(v), 0.0, 1.0)
	return out


## One easing step of `dt` seconds toward `target` (exponential, TAU_S).
static func step(current: Dictionary, target: Dictionary, dt: float) -> Dictionary:
	var a: float = 1.0 - exp(-maxf(dt, 0.0) / TAU_S)
	var out: Dictionary = {}
	for k: String in KEYS:
		var c: float = float(current.get(k, 0.5))
		out[k] = c + (float(target.get(k, 0.5)) - c) * a
	return out


## The animation numbers of a mood: clock (breath rate x), gait (walk x),
## glow (shader rim), head and tail pitch (rad), gaze wander (0..1).
static func pose(m: Dictionary) -> Dictionary:
	return {
		"clock": lerpf(0.8, 1.25, float(m.breath)),
		"gait": lerpf(0.75, 1.3, float(m.gait)),
		"glow": lerpf(0.15, 0.6, float(m.glow)),
		"head": lerpf(0.14, -0.10, float(m.head)),
		"tail": lerpf(-0.22, 0.10, float(m.tail)),
		"wander": float(m.gaze),
	}


## The moments one tick holds: friend (a near Hexy in tune: its figure at most
## IN_TUNE lines from mine), dip (the rhythm nudge's window end when a dip is
## forecast, else -1), bpm (a shared act going: 60000 / its period, else 0).
const IN_TUNE: int = 1
const SHARED_BPM: float = 90.0

static func moments(tick: Dictionary) -> Dictionary:
	var friend: float = 0.0
	if tick.get("peers") is Array:
		for p: Variant in tick["peers"]:
			if p is Dictionary and ((p as Dictionary).get("d") is int or (p as Dictionary).get("d") is float) and int(p["d"]) <= IN_TUNE:
				friend = 1.0
	var dip: int = -1
	var r: Variant = tick.get("rhythm")
	if r is Dictionary and (r as Dictionary).get("nudge") is Dictionary:
		var n: Dictionary = r["nudge"]
		if bool(n.get("dip", false)):
			dip = int(n.get("end", -1))
	var bpm: float = 0.0
	var t: Variant = tick.get("together")
	if t is Dictionary and bool((t as Dictionary).get("go", false)):
		var pm: Variant = (t as Dictionary).get("period_ms")
		bpm = 60000.0 / float(pm) if (pm is int or pm is float) and float(pm) > 0.0 else SHARED_BPM
	return {"friend": friend, "dip": dip, "bpm": bpm}


## "dragon_mood .." proof text (without the prefix).
static func proof(m: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k: String in KEYS:
		parts.append("%s=%.2f" % [k, float(m.get(k, 0.5))])
	return "dragon_mood " + " ".join(parts)
