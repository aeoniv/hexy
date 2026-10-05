extends RefCounted
## B4: a readout of cells. Only observe() advances the smoothing window.
## The table travels with a permutation; identities, never seats, break ties.
const TABLE: Array[Dictionary] = [
	{"key": "reward", "need": "reward", "chemical": "dopamine", "chemistry": "dopamine", "act": "practise a skill, or learn a new one", "sources": ["body", "sound"]},
	{"key": "seeking", "need": "seeking", "chemical": "NPF", "chemistry": "NPF", "act": "go somewhere new", "sources": ["place"]},
	{"key": "arousal", "need": "arousal", "chemical": "octopamine", "chemistry": "octopamine", "act": "move", "sources": ["body"]},
	{"key": "calm", "need": "calm", "chemical": "serotonin", "chemistry": "serotonin", "act": "rest", "sources": ["body"]},
	{"key": "heading", "need": "heading", "chemical": "acetylcholine", "chemistry": "acetylcholine", "act": "keep one direction for a while", "sources": ["body"]},
	{"key": "company", "need": "company", "chemical": "fruitless", "chemistry": "fruitless", "act": "meet a Hexy, or teach one", "sources": ["people"]},
]
const CEILING: float = 8.0
const WINDOW_MS: float = 500.0
const OPEN: float = 0.5

var table: Array = TABLE.duplicate(true)
var levels: Array = [null, null, null, null, null, null]
var last_feed_times: Dictionary = {}
var _history: Array = []
var _duration: float = 0.0

func _init(entries: Array = []) -> void:
	if not entries.is_empty():
		table = entries.duplicate(true)
	levels.resize(table.size())
	levels.fill(null)

func observe(rates: PackedFloat32Array, roles: Dictionary, dt_ms: float) -> void:
	var means: Array = []
	for row: Dictionary in table:
		var ids: PackedInt32Array = roles.get("readout_line_" + String(row.key), PackedInt32Array())
		var total: float = 0.0
		var valid: bool = not ids.is_empty()
		for id: int in ids:
			if id < 0 or id >= rates.size() or not is_finite(rates[id]):
				valid = false
				break
			total += clampf(rates[id], 0.0, CEILING)
		means.append(total / (ids.size() * CEILING) if valid else null)
	if dt_ms <= 0.0:
		if _history.is_empty():
			levels = means
		return
	_history.append({"ms": minf(dt_ms, WINDOW_MS), "means": means})
	_duration += minf(dt_ms, WINDOW_MS)
	while _duration > WINDOW_MS:
		var trim: float = minf(_duration - WINDOW_MS, float(_history[0].ms))
		_history[0].ms -= trim
		_duration -= trim
		if float(_history[0].ms) <= 0.000001:
			_history.pop_front()
	for i in range(table.size()):
		var total: float = 0.0
		var present: bool = true
		for sample: Dictionary in _history:
			if sample.means[i] == null:
				present = false
				break
			total += float(sample.means[i]) * float(sample.ms)
		levels[i] = total / _duration if present else null

func opened() -> Array:
	var out: Array = []
	for level: Variant in levels:
		out.append(float(level) >= OPEN if level != null else null)
	return out

func figure() -> Variant:
	var bits: int = 0
	for i in range(levels.size()):
		if levels[i] == null:
			return null
		if float(levels[i]) >= OPEN:
			bits |= 1 << i
	return bits

func lowest(sensed: Dictionary = {}) -> Variant:
	var best: int = -1
	for i in range(levels.size()):
		if levels[i] == null:
			continue
		if best < 0 or float(levels[i]) < float(levels[best]) or (levels[i] == levels[best] and _tie_before(i, best, sensed)):
			best = i
	return best + 1 if best >= 0 else null

func _tie_before(i: int, best: int, sensed: Dictionary) -> bool:
	var key: String = String(table[i].key)
	var old_key: String = String(table[best].key)
	var at: Variant = last_feed_times.get(key)
	var old_at: Variant = last_feed_times.get(old_key)
	if at != old_at:
		return at == null or (old_at != null and int(at) < int(old_at))
	var can: bool = bool((sensed.get(key, {}) as Dictionary).get("ok", false))
	var old_can: bool = bool((sensed.get(old_key, {}) as Dictionary).get("ok", false))
	if can != old_can:
		return can
	return key < old_key

func ask(sensed: Dictionary, frame: Variant = null) -> Dictionary:
	var line: Variant = lowest(sensed)
	if line == null:
		return {"line": null, "key": null, "act": null, "can_sense": false, "why": "no line cells", "text": "The six lines are absent: no line cells are loaded.", "frame": frame}
	var row: Dictionary = table[int(line) - 1]
	var sense: Dictionary = sensed.get(row.key, {"ok": false, "why": "no confirming sense in this build"})
	var confirmed: bool = bool(sense.get("ok", false))
	var why: String = "" if confirmed else String(sense.get("why", "no confirming sense in this build"))
	return {"line": line, "key": row.key, "act": row.act, "can_sense": confirmed, "why": why,
		"text": "%s is lowest: %s" % [row.key, row.act if confirmed else "cannot be sensed: " + why], "frame": frame}

func tiles() -> Array:
	var out: Array = []
	for i in range(table.size()):
		var row: Dictionary = table[i].duplicate(true)
		row.merge({"line": i + 1, "level": levels[i], "open": opened()[i]}, true)
		out.append(row)
	return out
