extends RefCounted
## B4: sensed episodes; missing samples break holds. A walk permits a 20 s
## pause and at most 20% still samples. Local night is 22:00..06:00, in front.
const THETA: float = 0.5
const MAX_GAP_MS: int = 5000
const HEADING_TOLERANCE: float = 11.25
const RULES: Dictionary = {
	"walk": {"need": "arousal", "line": 3, "addon": "body"},
	"night": {"need": "calm", "line": 4, "addon": "body"},
	"heading": {"need": "heading", "line": 5, "addon": "body"},
}
var hold_s: Dictionary = {"walk": 600, "night": 21600, "heading": 60}
var _since: Dictionary = {}
var _last_ms: int = -1
## A completed direction stays latched across gaps/absence: only an observed
## bearing outside its tolerance proves that a new hold can start.
var _completed_bearing: Variant = null

func step(sample: Dictionary, now_ms: int, wall_ms: int, focused: bool) -> Array:
	var out: Array = []
	var gap: int = now_ms - _last_ms if _last_ms >= 0 else 0
	if gap < 0 or gap > MAX_GAP_MS:
		_since.clear()
	_last_ms = now_ms
	var signals: Array = sample.get("signals", [])
	var body: Variant = signals[2] if signals.size() > 2 else null
	var present: bool = body is Dictionary and (body as Dictionary).has("value") and not String((body as Dictionary).get("source", "")).is_empty()
	var moving: bool = present and float(body.value) >= THETA
	var hour: float = float(sample.get("local_hour", -1.0))
	var night: bool = hour >= 22.0 or (hour >= 0.0 and hour < 6.0)
	var compass: Variant = sample.get("compass")
	var frame: Variant = sample.get("frame")
	var hand: Variant = (frame as Dictionary).get("body") if frame is Dictionary else null
	var held: bool = hand is Dictionary and (hand as Dictionary).get("held") == true
	for rule: String in RULES:
		var ok: bool = present
		if rule == "walk":
			ok = present and moving
			if present and not moving and _since.has(rule):
				var walk: Dictionary = _since[rule]
				walk.pause_ms += gap
				walk.quiet_ms += gap
				if int(walk.pause_ms) <= 20_000:
					continue
		elif rule == "night":
			ok = present and not moving and night and focused
		elif rule == "heading":
			# D88: a direction counts only while held in the hand (frame body: grip).
			ok = compass != null and held
			if ok and _completed_bearing != null:
				if absf(wrapf(float(compass) - float(_completed_bearing), -180.0, 180.0)) <= HEADING_TOLERANCE:
					continue
				_completed_bearing = null
			if ok and _since.has(rule):
				ok = absf(wrapf(float(compass) - float(_since[rule].bearing), -180.0, 180.0)) <= HEADING_TOLERANCE
		if not ok:
			_since.erase(rule)
			continue
		if not _since.has(rule):
			_since[rule] = {"start_ms": now_ms, "start_wall_ms": wall_ms, "bearing": compass, "pause_ms": 0, "quiet_ms": 0}
			continue
		var start: Dictionary = _since[rule]
		start.pause_ms = 0
		var elapsed: int = now_ms - int(start.start_ms)
		if elapsed < int(hold_s.get(rule, 600)) * 1000:
			continue
		if rule == "walk" and int(start.quiet_ms) > elapsed / 5:
			_since.erase(rule)
			continue
		var spec: Dictionary = RULES[rule]
		out.append({"kind": "sensed", "completion_id": "%s:%d" % [rule, int(start.start_wall_ms)],
			"act": rule, "need": spec.need, "line": spec.line, "addon": spec.addon,
			"source": "magnetometer+gravity" if rule == "heading" else String(body.source),
			"held_s": float(elapsed) / 1000.0, "from_ms": start.start_ms, "to_ms": now_ms,
			"frame": sample.get("frame"), "time_ms": wall_ms})
		if rule == "heading":
			_completed_bearing = start.bearing
		_since.erase(rule)
	return out

func holding(now_ms: int) -> Dictionary:
	var out: Dictionary = {}
	for rule: String in _since:
		out[rule] = float(now_ms - int(_since[rule].start_ms)) / 1000.0
	return out
