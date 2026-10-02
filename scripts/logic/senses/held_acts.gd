extends RefCounted
## (s7 actions, slice 3) THE ACTS AN ADD-ON SENSES, held on the ring's clock.
##
## The records name, per need, the act and the add-on that senses it
## (interface.json loop.acts):
##   body       walk / move        ixbody · ixloc
##   food       meal check-in      prompt · ixvoice
##   breath     breathe 2 min      mic (hexy add-on)
##   rest       phone dark at night clock · light sensor
##   focus      still 20 min       ixbody · accelerometer
##   connection another Hexy near  ixmesh
## They do not say how long, how still or how loud a reading must be. This
## build senses two of them, each by the narrowest rule its one real source
## allows (listed as decisions for the owner; the hold lengths are config
## keys acts.body_hold_s / acts.focus_hold_s):
##   walk   the body add-on (human line 3, accelerometer + gyroscope) reads
##          MOVING (>= theta) on every sample for hold["walk"] seconds without
##          a gap -> need body (Hexy line 1) was acted on.
##   still  the body add-on reads STILL (< theta) on every sample for
##          hold["still"] seconds without a gap, while Hexy is in front
##          (the app has the screen focus) -> need focus (Hexy line 5).
## NOT SENSED here, and why (the shell says so): food (a typed meal is not a
## sensed act -- AC-ECO1 -- and ixvoice is not in this build), breath (no
## breath detector over the mic in this port), rest (no light sensor; the
## clock alone is a timer, not an act), connection (the mesh's own act: a
## link -- see scripts/integration/actions.gd).
##
## A HOLD IS ONE EPISODE. It starts on the first qualifying sample, breaks on
## any sample that does not qualify (absent body reading, the other state,
## the screen lost) and on a gap of more than MAX_GAP_MS between samples (the
## app was paused: nobody sensed what happened). When it completes the act
## is emitted once and a new hold starts from that sample. The act's
## completion_id is "<rule>:<wall-clock ms the hold started>": stable across
## a replay of the same episode, distinct for the next one.

const THETA: float = 0.5
const LINE_BODY_ADDON: int = 3
const MAX_GAP_MS: int = 5000

const RULES: Dictionary = {
	"walk": {"need": "body", "line": 1, "addon": "body", "moving": true, "focused": false},
	"still": {"need": "focus", "line": 5, "addon": "body", "moving": false, "focused": true},
}

## rule -> seconds the hold must last.
var hold_s: Dictionary = {"walk": 600, "still": 1200}

## rule -> {start_ms, start_wall_ms}
var _since: Dictionary = {}
var _last_ms: int = -1


## One sample. `wall_ms` is the wall clock (unix ms) at `now_ms`; `focused`
## whether the app has the screen. Returns the acts completed on this sample:
## {kind: "sensed", completion_id, act, need, line, addon, source, held_s,
## from_ms, to_ms, frame}.
func step(sample: Dictionary, now_ms: int, wall_ms: int, focused: bool) -> Array:
	var out: Array = []
	if _last_ms >= 0 and now_ms - _last_ms > MAX_GAP_MS:
		_since.clear()
	_last_ms = now_ms
	var signals: Array = sample.get("signals", []) as Array
	var body: Variant = signals[LINE_BODY_ADDON - 1] if signals.size() >= LINE_BODY_ADDON else null
	for rule in RULES:
		var spec: Dictionary = RULES[rule]
		var ok: bool = body is Dictionary
		if ok:
			var moving: bool = float((body as Dictionary).get("value", 0.0)) >= THETA
			ok = moving == bool(spec["moving"]) and (focused or not bool(spec["focused"]))
		if not ok:
			_since.erase(rule)
			continue
		if not _since.has(rule):
			_since[rule] = {"start_ms": now_ms, "start_wall_ms": wall_ms}
			continue
		var start: Dictionary = _since[rule]
		var held_ms: int = now_ms - int(start["start_ms"])
		if held_ms < int(hold_s.get(rule, 0)) * 1000:
			continue
		out.append({
			"kind": "sensed",
			"completion_id": "%s:%d" % [rule, int(start["start_wall_ms"])],
			"act": rule, "need": String(spec["need"]), "line": int(spec["line"]),
			"addon": String(spec["addon"]), "source": String((body as Dictionary).get("source", "")),
			"held_s": float(held_ms) / 1000.0, "from_ms": int(start["start_ms"]), "to_ms": now_ms,
			"frame": sample.get("frame"),
		})
		_since[rule] = {"start_ms": now_ms, "start_wall_ms": wall_ms}
	return out


## How long each running hold has lasted, in seconds (for the screen).
func holding(now_ms: int) -> Dictionary:
	var out: Dictionary = {}
	for rule in _since:
		out[rule] = float(now_ms - int((_since[rule] as Dictionary)["start_ms"])) / 1000.0
	return out
