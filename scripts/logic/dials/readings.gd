extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE THREE DIALS AS READINGS (dl1). Pure: a tick in, the 18 readings out
## (three dials, six arcs each), each a fraction 0..1 of its arc or null when
## the phone does not hold it (never a default). The owner's pick (2026-10-06):
## "Human · World · Hexy": the person's body today, the world around the
## phone, Hexy itself. Every value is read from a tick key named below; a key
## the ring does not send yet leaves its arc absent.
##
##   human  0 steps today / a usual day   steps.today, steps.usual (the journal's median)
##          1 cadence now                 steps.cadence, full at CADENCE_FULL steps a minute
##          2 calm around the person      1 - human_signals[1].value (line 2, the sound level)
##          3 sleep                       sleep (0..1), only a real reading
##          4 stillness                   1 - frame.body.level (line 3, the body's movement)
##          5 light on the person         lux, full at LUX_FULL
##   world  0 the hour figure             hour.bits: its lit lines over 6
##          1 ambient light               lux, full at LUX_FULL
##          2 Hexys near                  peers (null while the mesh is off): count over 6
##          3 battery                     battery_pct over 100
##          4 charging                    charging (bool): full or empty
##          5 the room clock held         room_time.ready (null while the mesh is off)
##   hexy   0 arousal                     levels[2] (the brain's line 3)
##          1 reward                      levels[0]
##          2 calm                        levels[3]
##          3 energy                      energy (absent: the brain has no energy or
##                                        metabolic level on the tick; levels are the six
##                                        lines only, brain.gd l.33)
##          4 growth                      growth.phase over 5
##          5 company                     levels[5]
##
## The live arc: the reading that changed most over the last LIVE_MS (a
## history of flat samples the caller keeps), else the lowest present reading
## when nothing moves, else none.

const CADENCE_FULL: float = 120.0
const LUX_FULL: float = 1000.0
const PHASES: float = 5.0
const LIVE_MS: int = 60_000
const STILL: float = 0.001

const NAMES: Array = [
	["steps today", "cadence", "calm", "sleep", "stillness", "light"],
	["the hour figure", "light", "Hexys near", "battery", "charging", "room clock"],
	[Spine.LINE_AROUSAL, Spine.LINE_REWARD, Spine.LINE_CALM, "energy", "growth", Spine.LINE_COMPANY],
]
const SUBJECTS: PackedStringArray = ["Human", "World", "Hexy"]


static func _num(v: Variant) -> Variant:
	return float(v) if (v is int or v is float) and not is_nan(float(v)) else null


static func _d(t: Dictionary, k: String) -> Dictionary:
	var v: Variant = t.get(k)
	return v if v is Dictionary else {}


static func _clamp01(v: Variant) -> Variant:
	return null if v == null else clampf(float(v), 0.0, 1.0)


static func bits(x: int) -> int:
	var n: int = 0
	for i in range(6):
		n += (x >> i) & 1
	return n


static func _r(value: Variant, raw: Variant) -> Dictionary:
	return {"value": value, "raw": raw if value != null else null}


## The three dials' readings: [[{value, raw}] x 6] x 3; value 0..1 or null,
## raw the reading in its own unit (for the words), null when absent.
static func of_tick(t: Dictionary) -> Array:
	var steps: Dictionary = _d(t, "steps")
	var today: Variant = _num(steps.get("today"))
	var usual: Variant = _num(steps.get("usual"))
	var has_steps: bool = today != null and usual != null and float(usual) > 0.0
	var cadence: Variant = _num(steps.get("cadence"))
	var sigs: Variant = t.get("human_signals")
	var sound: Variant = null
	if sigs is Array and (sigs as Array).size() == 6 and sigs[1] is Dictionary:
		sound = _num((sigs[1] as Dictionary).get("value"))
	var body: Variant = _d(t, "frame").get("body")
	var level: Variant = _num((body as Dictionary).get("level")) if body is Dictionary else null
	var sleep: Variant = _num(t.get("sleep"))
	var lux: Variant = _num(t.get("lux"))
	var human: Array = [
		_r(_clamp01(float(today) / float(usual)) if has_steps else null, [today, usual] if has_steps else null),
		_r(_clamp01(float(cadence) / CADENCE_FULL) if cadence != null else null, cadence),
		_r(_clamp01(1.0 - float(sound)) if sound != null else null, sound),
		_r(_clamp01(sleep), sleep),
		_r(_clamp01(1.0 - float(level)) if level != null else null, level),
		_r(_clamp01(float(lux) / LUX_FULL) if lux != null else null, lux),
	]
	var hour: Variant = _num(_d(t, "hour").get("bits"))
	var peers: Variant = t.get("peers")
	var batt: Variant = _num(t.get("battery_pct"))
	var charging: Variant = t.get("charging")
	var room: Variant = t.get("room_time")
	var ready: Variant = (room as Dictionary).get("ready") if room is Dictionary else null
	var world: Array = [
		_r(bits(int(hour)) / 6.0 if hour != null else null, int(hour) if hour != null else null),
		_r(_clamp01(float(lux) / LUX_FULL) if lux != null else null, lux),
		_r(minf(1.0, (peers as Array).size() / 6.0) if peers is Array else null, (peers as Array).size() if peers is Array else null),
		_r(_clamp01(float(batt) / 100.0) if batt != null else null, batt),
		_r((1.0 if bool(charging) else 0.0) if charging is bool else null, charging),
		_r((1.0 if bool(ready) else 0.0) if ready is bool else null, ready),
	]
	var lv: Variant = t.get("levels")
	var levels: Array = [null, null, null, null, null, null]
	if lv is Array and (lv as Array).size() == 6:
		for i in range(6):
			levels[i] = _num(lv[i])
	var phase: Variant = _num(_d(t, "growth").get("phase"))
	var hexy: Array = [
		_r(_clamp01(levels[2]), levels[2]),
		_r(_clamp01(levels[0]), levels[0]),
		_r(_clamp01(levels[3]), levels[3]),
		_r(_clamp01(_num(t.get("energy"))), _num(t.get("energy"))),
		_r(_clamp01(float(phase) / PHASES) if phase != null else null, int(phase) if phase != null else null),
		_r(_clamp01(levels[5]), levels[5]),
	]
	return [human, world, hexy]


## The 18 values in one flat array (dial * 6 + arc), for the history.
static func flat(readings: Array) -> Array:
	var out: Array = []
	for dial in readings:
		for r in dial:
			out.append((r as Dictionary)["value"])
	return out


## The history after a sample at now_ms: samples older than LIVE_MS dropped,
## one sample per instant (a second sample at the same instant replaces it).
static func note(history: Array, values: Array, now_ms: int) -> Array:
	var out: Array = []
	for h in history:
		if int(h["t"]) > now_ms - LIVE_MS and int(h["t"]) < now_ms:
			out.append(h)
	out.append({"t": now_ms, "v": values.duplicate()})
	return out


## The live arc of dial d: the reading that changed most over the history
## (its oldest held value to now), else the lowest present one, else null.
static func live_arc(history: Array, d: int) -> Variant:
	if history.is_empty():
		return null
	var now_v: Array = history[history.size() - 1]["v"]
	var best: int = -1
	var best_change: float = STILL
	for s in range(6):
		var cur: Variant = now_v[d * 6 + s]
		if cur == null:
			continue
		for h in history:
			var old: Variant = (h["v"] as Array)[d * 6 + s]
			if old != null:
				var ch: float = absf(float(cur) - float(old))
				if ch > best_change:
					best_change = ch
					best = s
				break
	if best >= 0:
		return best
	var low: int = -1
	for s in range(6):
		var cur: Variant = now_v[d * 6 + s]
		if cur != null and (low < 0 or float(cur) < float(now_v[d * 6 + low])):
			low = s
	return low if low >= 0 else null


## One reading in words (for the chat line).
static func words(readings: Array, d: int, s: int) -> String:
	var name: String = String(NAMES[d][s])
	var r: Dictionary = readings[d][s]
	var raw: Variant = r["raw"]
	if r["value"] == null:
		return "%s: — (not on the phone)" % name
	var pct: int = int(round(float(r["value"]) * 100.0))
	var key: int = d * 6 + s
	match key:
		0:
			return "%d steps today, a usual day %d" % [int(raw[0]), int(raw[1])]
		1:
			return "cadence %d steps a minute" % int(round(float(raw)))
		5, 7:
			return "light %d lux" % int(round(float(raw)))
		6:
			return "the hour figure, %d of 6 lines lit" % bits(int(raw))
		8:
			return "1 Hexy near" if int(raw) == 1 else "%d Hexys near" % int(raw)
		9:
			return "battery %d percent" % int(round(float(raw)))
		10:
			return "charging" if bool(raw) else "not charging"
		11:
			return "the room clock held" if bool(raw) else "the room clock not held"
		16:
			return "growth phase %d of 5" % int(raw)
	return "%s %d percent" % [name, pct]
