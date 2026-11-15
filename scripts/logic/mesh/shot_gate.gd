extends RefCounted
## ONE MOMENT (step B11, slice 5 "shoot one moment") -- the pure half: the arm
## gate, the frame nearest the instant, and the moment's record.
##
## The camera, the shutter and the clips are not here (they are the lens
## plugin's and the shell's). What is here is a few decisions that need no
## device:
##   clock_problem()  what is wrong with ONE phone's clock reading (over 1 ms of
##              jitter, over 5 minutes old, none): each phone judges its own at
##              its own join, the starter at its start (act_session.gd), with
##              the reading own_quality() makes from room_clock.gd's answers.
##   instant()  the take's instant: the starter's, plus ARM_LEAD_MS (four seconds).
##   arm()      the same gate asked of several phones at once, naming the late
##              one(s): the standalone refusal of the first prototype's rig. The
##              act session no longer asks it (the starter does not judge
##              anyone else's clock); it stays for a caller that holds every
##              phone's reading.
##   nearest()  of one phone's frames, which one is nearest the instant, and by
##              how much (the spread).
##   moment()   the record: who took part, the instant, each phone's spread.
##
## No radio, no file, no timer, no system clock: the instant and every time
## stamp are handed in, on the room's clock (a camera's stamps already pinned to
## the clock's base by the phone, step B1), and what a phone says to the others
## is a small result (result_of()): a spread and whether the take covered the
## instant. Never a frame, never a time stamp list.
##
## THE GATE IS PORTED from the first prototype's HexCam (ix64-hexy
## scripts/net/cam_session.gd): the lead of the arm is LEAD_MS (line 151, two
## seconds: the camera must bind, the encoder spin up and exposure settle before
## the shutter opens), the jitter limit MAX_JITTER_MS (line 161, one millisecond:
## 3% of a frame at 30 fps) and the age limit MAX_CLOCK_AGE_MS (line 179, five
## minutes: two crystals walk apart at 10-50 ppm, up to 3 ms a minute). The
## refusal's shape is sync_report() (lines 687-742): a phone with no clock, a
## phone whose jitter is over the limit, a phone whose reading is too old; the
## first is named, and "a bad take is worse than no take".
##
## CHANGED from the source, one thing: a reading that carries no age is refused
## ("no age"); the source took an oracle that reported none as not old (lines
## 712-716). Here a value the phone does not hold is absent, never a default, so
## a clock whose age is not known cannot be called under five minutes.

## The arm names an instant this far ahead of the starter's tap. The first
## prototype's two seconds (cam_session.gd line 151, LEAD_MS) were spent binding
## the camera (cam_deck.gd prepare at the arm); (gd6, build 720) on the A22 the bind
## alone took about two seconds and the instant was gone before the shutter could
## be booked, so the lead is four: the bind, then the shutter's own lead.
const ARM_LEAD_MS: int = 4000
## (gd6, batch122 phone test: a 9 s hold gave 4.9 s clips) a HELD shot's instant is
## this far after the press: the cameras are warm from the offer, and the room clock
## was made good by a chirp round before the press (together.gd _shot_pre_round), so
## the lead is the shortest that still reaches the other phone and books its shutter.
## (gd6, phone test: the A22 heard the start 1.2 s after the arm, its lead -169 ms)
## three seconds, so the start reaches the other phone and both shutters book ahead.
const HOLD_LEAD_MS: int = 3000
## A phone's clock is refused when its jitter is OVER this (cam_session.gd line
## 161, MAX_JITTER_MS), in milliseconds.
const MAX_JITTER_MS: float = 1.0
## ...or when the reading is OVER this old (cam_session.gd line 179,
## MAX_CLOCK_AGE_MS), in milliseconds: five minutes.
const MAX_CLOCK_AGE_MS: int = 300000
const SHORT_ID: int = 8

## What a phone says of its own take: the two keys, nothing else.
const RESULT_KEYS: PackedStringArray = ["spread_us", "covered"]
## The one optional key of a result: the first frame's room instant, whole ms.
const FIRST_KEY: String = "first_ms"
## The largest spread a result may state, microseconds (an hour).
const MAX_SPREAD_US: int = 3600000000


## THE ARM GATE. `now_ms`: the starter's instant on the room's clock (a number;
## null when the clock is not ready). `joined`: the ids of the phones whose
## cameras this take will use. `quality`: for each of them, what the starter's
## clock knows of that phone's: {"ok": bool, "jitter_ms": number, "age_ms":
## number} (the shell builds it from the room's clock reading for that phone:
## ok = ready, jitter_ms = spread_ms, age_ms = age_ms); a phone with no entry
## has no clock.
## -> {"ok", "reason", "late": [ids, sorted], "why": {id: sentence},
##     "worst_ms": the largest jitter among the clocks that held (null when none),
##     "at": the instant of the take (now + ARM_LEAD_MS; null when refused)}.
static func arm(now_ms: Variant, joined: Array, quality: Dictionary) -> Dictionary:
	var out: Dictionary = {"ok": false, "reason": "", "late": [], "why": {}, "worst_ms": null, "at": null}
	if not (now_ms is int or now_ms is float) or not is_finite(float(now_ms)):
		out["reason"] = "the room's clock is not ready"
		return out
	var ids: Array = []
	for v: Variant in joined:
		if v is String and String(v) != "" and not ids.has(String(v)):
			ids.append(String(v))
	ids.sort()
	if ids.is_empty():
		out["reason"] = "no other phone has joined"
		return out
	var late: Array = []
	var why: Dictionary = {}
	var worst: Variant = null
	for id: String in ids:
		var s: String = _why_late(quality.get(id, null), id)
		if s != "":
			late.append(id)
			why[id] = s
		else:
			var j: float = float((quality[id] as Dictionary)["jitter_ms"])
			if worst == null or j > float(worst):
				worst = j
	out["late"] = late
	out["why"] = why
	out["worst_ms"] = worst
	if not late.is_empty():
		var first: String = String(late[0])
		out["reason"] = "cannot shoot yet: %s%s" % [String(why[first]), "" if late.size() == 1 else " (and %d more)" % (late.size() - 1)]
		return out
	out["ok"] = true
	out["at"] = instant(now_ms)
	return out


## THE INSTANT OF A TAKE, the gate's own: the starter's instant (rounded to a
## whole millisecond) plus ARM_LEAD_MS. No caller names another; null when `now_ms`
## is not a number. A shot's start carries this and nothing else (act_session.gd).
static func instant(now_ms: Variant, hold: bool = false) -> Variant:
	if not (now_ms is int or now_ms is float) or not is_finite(float(now_ms)):
		return null
	return int(roundf(float(now_ms))) + (HOLD_LEAD_MS if hold else ARM_LEAD_MS)


## What is wrong with one phone's clock, as a sentence naming the phone; "" when
## nothing is (sync_report, cam_session.gd 687-742).
static func _why_late(q: Variant, id: String) -> String:
	var problem: String = clock_problem(q)
	return "" if problem == "" else "%s has %s" % [short(id), problem]


## What is wrong with a clock reading `q` ({"ok", "jitter_ms", "age_ms"}), as the
## thing the phone has: "" when nothing is. The starter's gate asks it of each
## phone it checks, and a phone that joins a shot by a tap asks it of its own
## reading before it joins.
static func clock_problem(q: Variant) -> String:
	if not q is Dictionary:
		return "no clock this shot can trust"
	var d: Dictionary = q
	var jitter: Variant = d.get("jitter_ms", null)
	if not bool(d.get("ok", false)) or not (jitter is int or jitter is float) or not is_finite(float(jitter)):
		return "no clock this shot can trust"
	if float(jitter) > MAX_JITTER_MS:
		return "a clock only good to %.1f ms (the shot needs %.1f)" % [float(jitter), MAX_JITTER_MS]
	var age: Variant = d.get("age_ms", null)
	if not (age is int or age is float) or not is_finite(float(age)):
		return "a clock with no age, so it cannot be called fresh"
	if float(age) > float(MAX_CLOCK_AGE_MS):
		return "a clock measured %d minutes ago" % int(float(age) / 60000.0)
	return ""


## THIS PHONE'S OWN READING of the room's clock, the one it judges itself by
## (the starter at its start, every other phone at its own join): from
## room_clock.gd's answers. `ready`: status().ready. `readings`: offset(who, now)
## for every other member of the room, each as the clock gave it ({} when it holds
## none). -> {"ok": ready and every reading is held and ready, "jitter_ms": the
## largest spread_ms, "age_ms": the largest age_ms}; with a clock that is not
## ready, no other member, or any reading missing or not ready: {"ok": false}
## alone (nothing is filled in, and clock_problem() says no clock).
static func own_quality(ready: bool, readings: Array) -> Dictionary:
	if not ready or readings.is_empty():
		return {"ok": false}
	var jitter: float = 0.0
	var age: float = 0.0
	for r: Variant in readings:
		if not r is Dictionary or (r as Dictionary).is_empty() or not bool((r as Dictionary).get("ready", false)):
			return {"ok": false}
		var spread: Variant = (r as Dictionary).get("spread_ms", null)
		var old: Variant = (r as Dictionary).get("age_ms", null)
		if not (spread is int or spread is float) or not is_finite(float(spread)) or not (old is int or old is float) or not is_finite(float(old)):
			return {"ok": false}
		jitter = maxf(jitter, float(spread))
		age = maxf(age, float(old))
	return {"ok": true, "jitter_ms": jitter, "age_ms": age}


## An id as a person is told it (the first eight characters, as the source's
## _short does).
static func short(id: String) -> String:
	return id.substr(0, SHORT_ID) if id.length() > SHORT_ID else id


## THE KEPT FRAME. `frames`: the time stamps (room clock, milliseconds) of one
## phone's frames, in any order; a value that is not a finite number is skipped.
## `instant_ms`: the moment. The kept frame is the one whose stamp is nearest the
## instant; two equally near, the earlier stamp. -> {"index": its place in
## `frames`, "at_ms": its stamp, "offset_ms": stamp - instant (signed),
## "spread_ms": |offset| (how far the kept frame is from the instant),
## "covered": the phone's frames run from before the instant to after it,
## "n": frames counted}; {} when there is no frame or no instant (nothing is
## kept, nothing is made up).
static func nearest(frames: Array, instant_ms: Variant) -> Dictionary:
	if not (instant_ms is int or instant_ms is float) or not is_finite(float(instant_ms)):
		return {}
	var instant: float = float(instant_ms)
	var best_i: int = -1
	var best_t: float = 0.0
	var best_d: float = INF
	var low: float = INF
	var high: float = -INF
	var n: int = 0
	for i in frames.size():
		var v: Variant = frames[i]
		if not (v is int or v is float) or not is_finite(float(v)):
			continue
		var t: float = float(v)
		n += 1
		low = minf(low, t)
		high = maxf(high, t)
		var d: float = absf(t - instant)
		if d < best_d or (d == best_d and t < best_t):
			best_i = i
			best_t = t
			best_d = d
	if best_i < 0:
		return {}
	return {"index": best_i, "at_ms": best_t, "offset_ms": best_t - instant, "spread_ms": best_d,
		"covered": low <= instant and instant <= high, "n": n}


## What a phone says of its take to the others, from nearest()'s answer:
## {"spread_us": whole microseconds, "covered": bool}. {} (an empty answer; the
## reason is result_reason()) when `kept` lacks the spread or the coverage, or
## holds them as something that is not a number and a bool: nothing is filled in.
static func result_of(kept: Variant) -> Dictionary:
	if result_reason(kept) != "":
		return {}
	var k: Dictionary = kept
	return {"spread_us": int(roundf(float(k["spread_ms"]) * 1000.0)), "covered": bool(k["covered"])}


## "" when `kept` holds what a result is made of (a spread that is a finite
## number from 0, and whether the frames covered the instant, a bool); else why
## not.
static func result_reason(kept: Variant) -> String:
	if not kept is Dictionary or (kept as Dictionary).is_empty():
		return "nothing was kept"
	var k: Dictionary = kept
	var s: Variant = k.get("spread_ms", null)
	if not (s is int or s is float) or not is_finite(float(s)) or float(s) < 0.0:
		return "the kept frame states no spread"
	if not k.get("covered", null) is bool:
		return "the kept frame states no coverage"
	return ""


## "" when `result` is exactly a shot's result (a whole spread 0..MAX_SPREAD_US
## in microseconds and a bool), else why not. The session asks it before a
## shot's report may leave, and again before one heard is kept.
static func result_error(result: Variant) -> String:
	if not result is Dictionary:
		return "a result is a dictionary"
	var r: Dictionary = result
	# (gd6, build 726) one more key may ride along: FIRST_KEY, the room ms of the
	# phone's first frame, so every phone can say how far apart the cameras started
	if r.has(FIRST_KEY):
		var f: Variant = r[FIRST_KEY]
		if not (f is int or f is float) or not is_finite(float(f)) or float(f) != floorf(float(f)) or float(f) < 0.0:
			return "%s is a whole number of ms from 0" % FIRST_KEY
		r = r.duplicate()
		r.erase(FIRST_KEY)
	if r.size() != RESULT_KEYS.size():
		return "a result holds the two keys %s and nothing else" % str(Array(RESULT_KEYS))
	for k: String in RESULT_KEYS:
		if not r.has(k):
			return "a result holds the two keys %s and nothing else" % str(Array(RESULT_KEYS))
	if not r["covered"] is bool:
		return "covered is a bool"
	var s: Variant = r["spread_us"]
	if not (s is int or s is float) or not is_finite(float(s)) or float(s) != floorf(float(s)) or float(s) < 0.0 or float(s) > float(MAX_SPREAD_US):
		return "spread_us is a whole number from 0 to %d" % MAX_SPREAD_US
	return ""


## THE MOMENT'S RECORD, kept on every phone that took part. `instant_ms`: the
## moment (room clock). `took_part`: the ids of the phones in the shot.
## `results`: what each said (result_of()'s shape), by id; a phone with none, or
## one that is not exactly a result, has its spread absent (null).
## -> {"instant_ms": whole, "who": [ids, sorted], "taken": [{"id", "spread_us":
##     int or null, "covered": bool or null}, in id order], "worst_us": the
##     largest spread stated (null when none is), "complete": every phone stated
##     one}; {} when there is no instant or nobody took part.
static func moment(instant_ms: Variant, took_part: Array, results: Dictionary) -> Dictionary:
	if not (instant_ms is int or instant_ms is float) or not is_finite(float(instant_ms)):
		return {}
	var who: Array = []
	for v: Variant in took_part:
		if v is String and String(v) != "" and not who.has(String(v)):
			who.append(String(v))
	if who.is_empty():
		return {}
	who.sort()
	var taken: Array = []
	var worst: Variant = null
	var complete: bool = true
	for id: String in who:
		var r: Variant = results.get(id, null)
		if r != null and result_error(r) == "":
			var us: int = int((r as Dictionary)["spread_us"])
			taken.append({"id": id, "spread_us": us, "covered": bool((r as Dictionary)["covered"])})
			if worst == null or us > int(worst):
				worst = us
		else:
			taken.append({"id": id, "spread_us": null, "covered": null})
			complete = false
	return {"instant_ms": int(roundf(float(instant_ms))), "who": who, "taken": taken, "worst_us": worst, "complete": complete}
