extends RefCounted

## PERSONAL MEMORY OVER THE RHYTHM LINES (owner plan 2026-11-19). Pure: my
## history rows [day, hour, l1..l6] are handed in (LinesHistory.mine()).
##
## THE NUDGE: OracleForecast.forecast over MY history only (the DTW stretch
## method, DtwRuler) finds the most alike past window; what followed it is
## read straight from the history: the line that rose most from that window's
## end to `ahead` hours later. A DIP is forecast when the forecast figure has
## fewer yang lines than now. The chat line only reports what the history
## shows; nothing rose -> no line ("" text).
##
## STEADINESS: a day is STEADY when it has at least MIN_HOURS rows and, over
## the hours both it and the day before hold, the figures share at least
## ALIKE_LINES of six on average. steady_days counts the unbroken run of
## steady days ending at the latest day; a day that breaks it resets it to 0.
## rhythm_phase 0..5 from steady_days (PHASE_DAYS thresholds).

const ForecastScript := preload("res://scripts/logic/q6/oracle_forecast.gd")

const AHEAD: int = 6
const MIN_HOURS: int = 12
const ALIKE_LINES: float = 4.0
const PHASE_DAYS: Array[int] = [1, 3, 7, 14, 28]
const ROSE: Array[String] = ["more movement", "more daylight", "livelier sound",
	"time away from home", "people near", "a better night's rest"]


## {dip, from_open, to_open, end, line (0..5 or -1), rise, text} or {} when the
## history gives no stretch forecast.
static func nudge(mine: Array) -> Dictionary:
	var f: Dictionary = ForecastScript.forecast(mine, {}, {"key": "today", "ahead": AHEAD})
	if f.is_empty() or String(f.get("method", "")) != "stretch" or (f.get("stretches", []) as Array).is_empty():
		return {}
	var idx: Dictionary = ForecastScript.index(mine)
	var end: int = int((f["stretches"] as Array)[0]["end"])
	var a: Variant = idx.get(end)
	var b: Variant = idx.get(end + AHEAD)
	var from_open: int = _open(int(f["from"]))
	var to_open: int = _open(int(f["figure"]))
	var out: Dictionary = {"dip": to_open < from_open, "from_open": from_open, "to_open": to_open,
		"end": end, "line": -1, "rise": 0.0, "text": ""}
	if a == null or b == null:
		return out
	var best: int = -1
	var rise: float = 0.0
	for i in range(ForecastScript.LINES):
		var d: float = float(b[i]) - float(a[i])
		if d > rise + 0.0001:
			rise = d
			best = i
	if best >= 0:
		out["line"] = best
		out["rise"] = rise
		out["text"] = "Last time your days looked like this, %s followed." % ROSE[best]
	return out


static func _open(bits: int) -> int:
	var n: int = 0
	for i in range(ForecastScript.LINES):
		n += (bits >> i) & 1
	return n


## {steady_days, phase (0..5), broke (the latest day broke a run)}.
static func steadiness(mine: Array) -> Dictionary:
	var by_day: Dictionary = {}
	for row: Variant in mine:
		if not (row is Array) or (row as Array).size() != 8:
			continue
		var d: int = int(row[0])
		if not by_day.has(d):
			by_day[d] = {}
		(by_day[d] as Dictionary)[int(row[1])] = ForecastScript.figure((row as Array).slice(2))
	var days: Array = by_day.keys()
	days.sort()
	var run: int = 0
	var broke: bool = false
	for k in range(1, days.size()):
		var d: int = int(days[k])
		var steady: bool = int(days[k - 1]) == d - 1 and _alike(by_day[d], by_day[d - 1])
		if steady:
			run += 1
			broke = false
		else:
			broke = run > 0
			run = 0
	var phase: int = 0
	for t: int in PHASE_DAYS:
		if run >= t:
			phase += 1
	return {"steady_days": run, "phase": phase, "broke": broke, "lines": steady_lines(by_day, days)}


## (b175) STEADY LINES TODAY: six bools, line i (bit i) steady when, over the hours the latest
## day and the day before both hold, its value matched yesterday's in at least ALIKE_LINES / 6
## of them (the same basis as a steady day). All false without two consecutive days.
static func steady_lines(by_day: Dictionary, days: Array) -> Array:
	var out: Array = [false, false, false, false, false, false]
	if days.size() < 2:
		return out
	var d: int = int(days[days.size() - 1])
	if int(days[days.size() - 2]) != d - 1:
		return out
	var today: Dictionary = by_day[d]
	var before: Dictionary = by_day[d - 1]
	var n: int = 0
	var same: Array = [0, 0, 0, 0, 0, 0]
	for h: Variant in today:
		if not before.has(h):
			continue
		n += 1
		for i in range(6):
			if ((int(today[h]) >> i) & 1) == ((int(before[h]) >> i) & 1):
				same[i] += 1
	if n == 0:
		return out
	for i in range(6):
		out[i] = float(same[i]) / float(n) >= ALIKE_LINES / 6.0
	return out


static func _alike(today: Dictionary, before: Dictionary) -> bool:
	if today.size() < MIN_HOURS:
		return false
	var sum: int = 0
	var n: int = 0
	for h: Variant in today:
		if before.has(h):
			sum += ForecastScript.lines_right(int(today[h]), int(before[h]))
			n += 1
	return n >= MIN_HOURS and float(sum) / float(n) >= ALIKE_LINES
