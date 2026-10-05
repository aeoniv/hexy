extends RefCounted
## ONE RHYTHM (step B11, slice 3 "move to one rhythm") -- the pure half: the
## beat on the room's clock, and a person's own steps against it.
##
## Every joined phone buzzes one beat on the room's clock; each senses its own
## person's steps and says whether they fall on the beat; a phone sends only its
## RESULT, never a motion stream (B11 `what`, D55). No beat detection exists in
## the original or the first prototype, so the rule below is new and its numbers
## are chosen here (see TOLERANCE_MS).
##
## No radio, no sensor, no file, no timer, no system clock. Everything is handed
## in: the period and the act's instant (both from the start message, so every
## phone has the same two whole numbers), and the TIMES of the person's own
## steps, already sensed by the phone and already on the room's clock. A phone
## converts its own sensor stamps once, at the edge; nothing here sees an
## acceleration.
##
## NEVER AN ACCELERATION TURNED INTO A POSITION. A step is a time; this file
## takes times and nothing else. A consumer accelerometer's bias integrated twice
## is a parabola (0.03 m/s^2 gives 54 m after 60 s), and a one-degree tilt error
## injects six times that bias: ix64-hexy scripts/body/suit_solver.gd lines
## 15-31 write the arithmetic down. So no velocity, no distance and no position
## is made here, and none is kept.
##
## WHAT LEAVES THE PHONE is the result and only the result: {"on_beat": bool,
## "judged": int} -- on the beat or not, and how many beats it judged. Not a
## step time, not a count of steps, not which beats were missed. result_error()
## says whether a dictionary is exactly that, and the act's session refuses to
## send anything else for a rhythm.

## THE PERIOD (the number the starter's tap names): 500 to 2000 ms between
## beats, 120 down to 30 a minute. Chosen from the port's own walking sense
## (scripts/logic/senses/human/locomotion.gd lines 10-12: a cadence of 110 steps
## a minute is "full" and 25 is the floor of "walking"); a beat faster than 120
## a minute leaves no room for a tolerance of +-100 ms that is not mostly luck.
const MIN_PERIOD_MS: int = 500
const MAX_PERIOD_MS: int = 2000

## THE TOLERANCE: a step is on a beat when it falls within +-100 ms of it.
## NO SOURCE GIVES ONE (no beat detection in the original or the first
## prototype), so it is chosen, and it is one constant. Why 100 ms: people who
## follow a beat with a step land within some tens of milliseconds of it, and
## the phone's own step detection adds its lag and jitter on top, so a window
## narrower than +-100 ms would call a person off the beat for the phone's
## fault; a window wider would at 500 ms hold more than 40% of all random steps.
## TOLERANCE_MS + MIN_BEATS + HIT_PERCENT together keep a person who walks at
## their own pace from passing by luck: at the fastest period (500 ms) one
## random step per beat falls inside the window 40% of the time, and 6 hits in
## 8 beats then come by luck about 1 time in 20; at slower periods much less.
const TOLERANCE_MS: int = 100

## A phone says "on the beat" only when it judged at least this many beats...
const MIN_BEATS: int = 8
## ...and at least this share of them (in per cent) had a step inside the window.
const HIT_PERCENT: int = 75

## The most beats one call lists or judges (an hour at the fastest period is
## 7200): a window longer than that is a mistake, not a rhythm.
const MAX_BEATS: int = 10000
## What a result may hold for "judged": a whole number, 0 up to this.
const MAX_JUDGED: int = 100000
const RESULT_KEYS: PackedStringArray = ["on_beat", "judged"]


## Is this a period the rhythm may have? (a whole number of milliseconds)
static func valid_period(period_ms: Variant) -> bool:
	if not (period_ms is int or period_ms is float):
		return false
	var p: float = float(period_ms)
	return is_finite(p) and p == floorf(p) and p >= float(MIN_PERIOD_MS) and p <= float(MAX_PERIOD_MS)


## The beat instants on the room's clock, from `from_ms` to `to_ms` inclusive:
## at_ms, at_ms + period, at_ms + 2 * period, ... (none before the act's
## instant). Whole numbers, so every phone that holds the same period and
## instant lists the same ones. [] when the period is not valid or the window is
## not a window.
static func instants(period_ms: int, at_ms: int, from_ms: float, to_ms: float) -> Array[int]:
	var out: Array[int] = []
	if not valid_period(period_ms) or not _window(from_ms, to_ms):
		return out
	var k: int = maxi(0, int(ceilf((from_ms - float(at_ms)) / float(period_ms))))
	while out.size() < MAX_BEATS:
		var b: int = at_ms + k * period_ms
		if float(b) > to_ms:
			break
		out.append(b)
		k += 1
	return out


## The first beat instant at or after `now_ms` (the one to buzz next); null when
## the period is not valid or the time is not a number.
static func next_instant(period_ms: int, at_ms: int, now_ms: Variant) -> Variant:
	if not valid_period(period_ms) or not (now_ms is int or now_ms is float) or not is_finite(float(now_ms)):
		return null
	if float(now_ms) <= float(at_ms):
		return at_ms
	return at_ms + int(ceilf((float(now_ms) - float(at_ms)) / float(period_ms))) * period_ms


## The beats a person's steps are judged against: those whose whole window
## (beat +- TOLERANCE_MS) lies inside the span the phone sensed steps over, from
## `from_ms` to `to_ms`. A beat at the edge, where steps could not have been
## seen, is not judged.
static func judged_beats(period_ms: int, at_ms: int, from_ms: float, to_ms: float) -> Array[int]:
	if not _window(from_ms, to_ms):
		return ([] as Array[int])
	return instants(period_ms, at_ms, from_ms + float(TOLERANCE_MS), to_ms - float(TOLERANCE_MS))


## {"judged": beats judged, "hits": of them with a step inside the window} for
## the person's steps (an Array of times on the room's clock, in any order; a
## value that is not a finite number is skipped). {} when the period or the
## window is not valid. `hits` is for the phone's own use and tests; it is never
## sent (result_of() leaves it out).
static func count(steps: Array, period_ms: int, at_ms: int, from_ms: float, to_ms: float) -> Dictionary:
	if not valid_period(period_ms) or not _window(from_ms, to_ms):
		return {}
	var times: PackedFloat64Array = PackedFloat64Array()
	for v: Variant in steps:
		if (v is int or v is float) and is_finite(float(v)):
			times.append(float(v))
	times.sort()
	var beats: Array[int] = judged_beats(period_ms, at_ms, from_ms, to_ms)
	var hits: int = 0
	for b: int in beats:
		if _near(times, float(b)):
			hits += 1
	return {"judged": beats.size(), "hits": hits}


## THE RESULT: {"on_beat": bool, "judged": int}, or {} when the period or the
## window is not valid (nothing is judged, nothing is said). No steps (a phone
## lying still) is not on the beat; so is a phone that judged fewer than
## MIN_BEATS beats (it has not seen enough to say).
static func judge(steps: Array, period_ms: int, at_ms: int, from_ms: float, to_ms: float) -> Dictionary:
	var c: Dictionary = count(steps, period_ms, at_ms, from_ms, to_ms)
	if c.is_empty():
		return {}
	var judged: int = int(c["judged"])
	var on: bool = judged >= MIN_BEATS and int(c["hits"]) * 100 >= judged * HIT_PERCENT
	return {"on_beat": on, "judged": judged}


## "" when `result` is exactly a rhythm's result (the two keys, a bool and a
## whole number 0..MAX_JUDGED), else why not. It is what the session asks before
## a rhythm's report may leave.
static func result_error(result: Variant) -> String:
	if not result is Dictionary:
		return "a result is a dictionary"
	var r: Dictionary = result
	if r.size() != RESULT_KEYS.size():
		return "a result holds the two keys %s and nothing else" % str(Array(RESULT_KEYS))
	for k: String in RESULT_KEYS:
		if not r.has(k):
			return "a result holds the two keys %s and nothing else" % str(Array(RESULT_KEYS))
	if not r["on_beat"] is bool:
		return "on_beat is a bool"
	var j: Variant = r["judged"]
	if not (j is int or j is float) or not is_finite(float(j)) or float(j) != floorf(float(j)) or float(j) < 0.0 or float(j) > float(MAX_JUDGED):
		return "judged is a whole number from 0 to %d" % MAX_JUDGED
	return ""


static func _window(from_ms: float, to_ms: float) -> bool:
	return is_finite(from_ms) and is_finite(to_ms) and to_ms >= from_ms


## Is some time in `sorted` within TOLERANCE_MS of `b` (the edge counts)?
static func _near(sorted: PackedFloat64Array, b: float) -> bool:
	if sorted.is_empty():
		return false
	var i: int = sorted.bsearch(b)
	var tol: float = float(TOLERANCE_MS)
	if i < sorted.size() and absf(sorted[i] - b) <= tol:
		return true
	return i > 0 and absf(sorted[i - 1] - b) <= tol
