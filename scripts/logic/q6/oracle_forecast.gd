extends RefCounted

## THE ORACLE OF THE LINES (B8; interface.json: oracle; D44, D45, D46, D47):
## a forecast of Hexy's six lines from the recorded history of the lines, its
## score when its hour comes, the mark for new, and the cast while there is
## no forecast. Pure: the history is handed in as plain arrays; it reads no
## sensor, no clock, no file, draws no random number, and loads nothing
## outside q6 (tests/test_q6_pure.gd).
##
## A ROW is one hourly sample: [day, hour, l1, ..., l6] -- the local day (days
## since epoch in the local zone) and the local hour (0..23), both from the
## one clock's frame, then the six levels, 0 to 1, line 1 first. A history is
## an Array of rows; an hour with no row is a HOLE and stays one. A row's hour
## index is t = day * 24 + hour, so the same local hour is the same t mod 24.
## Mine is one history; the Hexys met are a Dictionary {hexy id: history}.
##
## THE FORECAST (oracle.method) for one horizon, `ahead` hours after NOW, the
## latest row of my history (oracle.questions: Claude's reading):
##  1. the latest stretch is my LENGTH rows ending at now, every hour present;
##  2. a candidate is any stretch of that length, in my history or a met
##     Hexy's, every hour present, that ended at the same local hour as now and
##     whose row `ahead` hours after its end is recorded (its future is known);
##     in mine it ends at least `ahead` hours before now;
##  3. the distance is dynamic time warping with a band of BAND sample
##     (DtwRuler.dtw_distance over the six lines);
##  4. the BEST most alike vote: least distance first; equal distances: mine
##     before another Hexy's, then the newer (the later end), then the lower id;
##  5. each line is what most of them had at the horizon (open at OPEN_AT or
##     more); a tie keeps the line as it is now;
##  6. no latest stretch, or no candidate: the original's 64 x 64 table
##     (OracleTendency), counted over every history at the horizon's own gap
##     (6 or 24 hours); the figure that most often followed in one transition.
##  7. a figure the table never saw followed at that gap: no forecast, {}.
##
## A forecast is its own record: {made, for (hour indexes), ahead, horizon,
## from, figure, method ("stretch" | "table"), used, stretches}. settle()
## scores it once, when a row of mine is recorded at its `for` hour: came,
## right (lines right out of six), surprise, new. A cast is never scored.

const DtwRulerScript := preload("res://scripts/logic/q6/dtw_ruler.gd")
const TendencyScript := preload("res://scripts/logic/q6/oracle_tendency.gd")
const CastScript := preload("res://scripts/logic/q6/cast.gd")
const OracleRigScript := preload("res://scripts/logic/q6/oracle_rig.gd")

const LINES: int = 6
const HOURS: int = 24
## Last whole day whose 23rd hour is at most 2^53 - 1, the contiguous
## exact-integer range of a 64-bit float.
const MAX_EXACT_FLOAT_INT: int = (1 << 53) - 1
const MAX_DAY: int = (MAX_EXACT_FLOAT_INT - (HOURS - 1)) / HOURS
const MAX_T: int = MAX_DAY * HOURS + HOURS - 1
## The latest stretch: the last 24 hours, one row an hour.
const LENGTH: int = 24
## The warping's band, in samples: a sample meets only samples at most one away.
const BAND: int = 1
## How many of the most alike stretches vote.
const BEST: int = 3
## A line is open at this level or more (interface.json model.figures.hexy;
## the brain's Character reads its lines the same way).
const OPEN_AT: float = 0.5
## What came is new above this surprise: the level the original's oracle wakes
## at (OracleRig.WAKE_SURPRISE).
const NEW_ABOVE: float = OracleRigScript.WAKE_SURPRISE
## The two horizons (interface.json oracle.horizons; D45). One table transition
## at each horizon's own gap (B8, AC-H11).
const HORIZONS: Array[Dictionary] = [
	{"key": "today", "ahead": 6},
	{"key": "tomorrow", "ahead": 24},
]


## The figure of six levels: line i open when its level is OPEN_AT or more.
static func figure(levels: Variant) -> int:
	var f: int = 0
	for i in range(LINES):
		if float(levels[i]) >= OPEN_AT:
			f |= 1 << i
	return f


## Lines right out of six: the lines the two figures share.
static func lines_right(a: int, b: int) -> int:
	var wrong: int = (a ^ b) & 63
	var n: int = 0
	while wrong != 0:
		wrong &= wrong - 1
		n += 1
	return LINES - n


## The hour index of a local day and hour.
static func hour_index(day: Variant, hour: Variant) -> int:
	if not _whole_in_range(day, 0, MAX_DAY) or not _whole_in_range(hour, 0, HOURS - 1):
		return -1
	return int(day) * HOURS + int(hour)


## Only numeric whole values in the stated range may become timestamps.
static func _whole_in_range(value: Variant, first: int, last: int) -> bool:
	if not (value is int or value is float):
		return false
	var n: float = float(value)
	return is_finite(n) and n >= float(first) and n <= float(last) and floor(n) == n


## A history as {t: PackedFloat32Array(six levels)}. A row that is not a
## sample (wrong length, an hour outside 0..23, a day before 0, a level
## outside 0..1) is left out, never repaired. Two rows of one hour: the later.
static func index(rows: Array) -> Dictionary:
	var out: Dictionary = {}
	for r: Variant in rows:
		if not (r is Array) or (r as Array).size() != 2 + LINES:
			continue
		var row: Array = r
		if not _whole_in_range(row[0], 0, MAX_DAY) or not _whole_in_range(row[1], 0, HOURS - 1):
			continue
		var day: int = int(row[0])
		var hour: int = int(row[1])
		var levels := PackedFloat32Array()
		levels.resize(LINES)
		var ok: bool = true
		for i in range(LINES):
			var v: float = float(row[2 + i])
			if not is_finite(v) or v < 0.0 or v > 1.0:
				ok = false
				break
			levels[i] = v
		if ok:
			out[hour_index(day, hour)] = levels
	return out


## The forecast for one horizon ({key, ahead}), or {} when there is
## none. `mine`: my history; `others`: {hexy id: history} of the Hexys met.
static func forecast(mine: Array, others: Dictionary, horizon: Dictionary) -> Dictionary:
	if not _whole_in_range(horizon.get("ahead", 0), 1, 87600):
		return {}
	var ahead: int = int(horizon.get("ahead", 0))
	var my_t: Dictionary = index(mine)
	if my_t.is_empty():
		return {}
	var now_t: int = _latest(my_t)
	if now_t > MAX_T - ahead:
		return {}
	var now_fig: int = figure(my_t[now_t])
	var ids: Array = others.keys()
	ids.sort()
	var theirs: Array[Dictionary] = []
	for id: Variant in ids:
		theirs.append(index(others[id] if others[id] is Array else []))
	var out: Dictionary = {"made": now_t, "for": now_t + ahead, "ahead": ahead,
		"horizon": String(horizon.get("key", "")), "from": now_fig}

	var latest: PackedFloat32Array = _stretch(my_t, now_t)
	if not latest.is_empty():
		var cands: Array[Dictionary] = []
		_candidates(cands, "", my_t, now_t, ahead, latest, now_t - ahead)
		for k in range(ids.size()):
			_candidates(cands, String(ids[k]), theirs[k], now_t, ahead, latest, -1)
		if not cands.is_empty():
			var top: Array[Dictionary] = _nearest(cands, BEST)
			var f: int = 0
			for i in range(LINES):
				var open: int = 0
				for c: Dictionary in top:
					if float((c["at"] as PackedFloat32Array)[i]) >= OPEN_AT:
						open += 1
				var bit: int = (now_fig >> i) & 1
				if 2 * open > top.size():
					bit = 1
				elif 2 * open < top.size():
					bit = 0
				f |= bit << i
			var used: Array = []
			for c: Dictionary in top:
				used.append({"hexy": c["hexy"], "end": c["end"], "distance": c["distance"]})
			out.merge({"figure": f, "method": "stretch", "used": top.size(), "stretches": used})
			return out

	var all: Array[Dictionary] = [my_t]
	all.append_array(theirs)
	var table: RefCounted = count_table(all, ahead)
	var g: int = table.follower(now_fig)
	if g < 0:
		return {}
	out.merge({"figure": g, "method": "table", "used": 0, "stretches": []})
	return out


## Both horizons' forecasts, those there are.
static func forecasts(mine: Array, others: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for h: Dictionary in HORIZONS:
		var f: Dictionary = forecast(mine, others, h)
		if not f.is_empty():
			out.append(f)
	return out


## True when no horizon has a forecast: a shake may cast (D47).
static func no_forecast(mine: Array, others: Dictionary) -> bool:
	return forecasts(mine, others).is_empty()


## The 64 x 64 table over indexed histories ({t: levels}): figure at t ->
## figure at t + gap, both recorded. `before` >= 0 counts only the transitions
## that came before that hour (t + gap < before).
static func count_table(histories: Array[Dictionary], gap: Variant, before: Variant = -1) -> RefCounted:
	var table: RefCounted = TendencyScript.new()
	if not _whole_in_range(gap, 1, 87600) or not _whole_in_range(before, -1, MAX_T):
		return table
	var gap_h: int = int(gap)
	var before_t: int = int(before)
	for h: Dictionary in histories:
		var ts: Array = h.keys()
		ts.sort()
		for t: Variant in ts:
			if not _whole_in_range(t, 0, MAX_T - gap_h):
				continue
			var later: int = int(t) + gap_h
			if not h.has(later) or (before_t >= 0 and later >= before_t):
				continue
			table.add(figure(h[t]), figure(h[later]))
	return table


## -ln((count + 1) / (row + 64)): the original's formula (OracleTendency).
static func surprise(table: RefCounted, prev: int, came: int) -> float:
	return table.surprise(prev, came)


## New: a surprise above NEW_ABOVE.
static func is_new(s: float) -> bool:
	return s > NEW_ABOVE


## SCORE what is due: every forecast (not a cast) not yet scored whose `for`
## hour has a row in my history learns what came, the lines right out of six,
## and the surprise of what came after the figure it was made from, on the
## table at the horizon's own gap as it stood before that hour. A forecast is
## scored once: a record with `came` is never touched again. Changes the
## records in place; returns how many were scored now.
static func settle(records: Array, mine: Array, others: Dictionary) -> int:
	var my_t: Dictionary = index(mine)
	var all: Array[Dictionary] = [my_t]
	for id: Variant in others:
		all.append(index(others[id] if others[id] is Array else []))
	var n: int = 0
	for r: Variant in records:
		if not (r is Dictionary):
			continue
		var rec: Dictionary = r
		if String(rec.get("method", "")) == "cast" or rec.has("came"):
			continue
		if not rec.has("made") or not rec.has("for") or not rec.has("ahead"):
			continue
		if not _whole_in_range(rec["made"], 0, MAX_T) or not _whole_in_range(rec["for"], 0, MAX_T):
			continue
		if not _whole_in_range(rec["ahead"], 1, 87600):
			continue
		var due: int = int(rec["for"])
		if not my_t.has(due):
			continue
		var came: int = figure(my_t[due])
		var gap: int = int(rec["ahead"])
		var s: float = surprise(count_table(all, gap, due), int(rec.get("from", 0)), came)
		rec["came"] = came
		rec["right"] = lines_right(int(rec.get("figure", 0)), came)
		rec["surprise"] = s
		rec["new"] = is_new(s)
		n += 1
	return n


## For one horizon: the running average of lines right over the forecasts
## scored (never a cast) and how many; mean null with none.
static func running(records: Array, horizon_key: String) -> Dictionary:
	var sum: int = 0
	var n: int = 0
	for r: Variant in records:
		if not (r is Dictionary):
			continue
		var rec: Dictionary = r
		if String(rec.get("method", "")) == "cast" or String(rec.get("horizon", "")) != horizon_key or not rec.has("came"):
			continue
		sum += int(rec.get("right", 0))
		n += 1
	var mean: Variant = null
	if n > 0:
		mean = float(sum) / float(n)
	return {"mean": mean, "n": n}


## THE CAST (D47) as its record: the present figure (Hexy now), the bytes of
## noise (Cast.noise_cast) and the hour index it was made at. {} with no cast.
## Marked "cast", never scored, kept apart.
static func cast(present: int, noise: PackedByteArray, at_t: Variant) -> Dictionary:
	if not _whole_in_range(at_t, 0, MAX_T):
		return {}
	var c: Dictionary = CastScript.noise_cast(present, noise)
	if c.is_empty():
		return {}
	return {"made": int(at_t), "from": present & 63, "figure": int(c["figure"]), "moving": int(c["moving"]),
		"method": "cast", "coins": c["coins"]}


static func _latest(h: Dictionary) -> int:
	var best: int = -1
	for t: Variant in h:
		best = maxi(best, int(t))
	return best


## The LENGTH rows ending at `end`, channel-major (DtwRuler's [c * T + t]);
## empty when an hour of it is a hole.
static func _stretch(h: Dictionary, end: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(LINES * LENGTH)
	for j in range(LENGTH):
		var t: int = end - LENGTH + 1 + j
		if not h.has(t):
			return PackedFloat32Array()
		var levels: PackedFloat32Array = h[t]
		for c in range(LINES):
			out[c * LENGTH + j] = levels[c]
	return out


## Adds `who`'s candidates: stretches ending at now's local hour, whole, with
## the row `ahead` after the end recorded, ending at or before `last_end`
## (-1: any end).
static func _candidates(into: Array[Dictionary], who: String, h: Dictionary, now_t: int, ahead: int,
		latest: PackedFloat32Array, last_end: int) -> void:
	for t: Variant in h:
		var end: int = int(t)
		if posmod(end - now_t, HOURS) != 0 or (last_end >= 0 and end > last_end) or not h.has(end + ahead):
			continue
		var s: PackedFloat32Array = _stretch(h, end)
		if s.is_empty():
			continue
		into.append({"hexy": who, "end": end, "at": h[end + ahead],
			"distance": DtwRulerScript.dtw_distance(s, latest, LINES, LENGTH, BAND)})


## The `k` first candidates in the order of _before.
static func _nearest(cands: Array[Dictionary], k: int) -> Array[Dictionary]:
	var left: Array[Dictionary] = []
	left.assign(cands)
	var out: Array[Dictionary] = []
	while out.size() < k and not left.is_empty():
		var best: int = 0
		for i in range(1, left.size()):
			if _before(left[i], left[best]):
				best = i
		out.append(left[best])
		left.remove_at(best)
	return out


## Least distance first; equal: mine, then the newer, then the lower id.
static func _before(a: Dictionary, b: Dictionary) -> bool:
	if float(a["distance"]) != float(b["distance"]):
		return float(a["distance"]) < float(b["distance"])
	var a_mine: bool = String(a["hexy"]) == ""
	var b_mine: bool = String(b["hexy"]) == ""
	if a_mine != b_mine:
		return a_mine
	if int(a["end"]) != int(b["end"]):
		return int(a["end"]) > int(b["end"])
	return String(a["hexy"]) < String(b["hexy"])
