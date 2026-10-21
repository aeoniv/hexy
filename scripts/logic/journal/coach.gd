extends RefCounted
## (gd6, owner round 4 B) TEACH = COACH RULES INTO HABITS. One rule's daily streak,
## kept on its skill record (skill_store, field "coach"), pure: no clock is read here,
## the caller hands in the local day (Clock.the().local_day(): {day, date}).
##   a day counts  when the rule was recognised at least once that local day: a yes to
##                 its ask, a direct fire, or a Teach practice scored at or above the
##                 pass line (the caller says which: via)
##   habit         HABIT_DAYS local days in a row (run >= HABIT_DAYS)
##   a missed day  the run goes to 0 (and the habit mark with it); the best run stays
##   same day      counted once
## The record's field: {run, best, habit, last (yyyy-mm-dd), last_i (local day index)}.

const HABIT_DAYS: int = 3


## The coach state of a record, its fields filled (an old record has none: nothing yet).
static func of(rec: Dictionary) -> Dictionary:
	var c: Variant = rec.get("coach")
	var d: Dictionary = (c as Dictionary) if c is Dictionary else {}
	var li: Variant = d.get("last_i")
	return {"run": int(d.get("run", 0)), "best": int(d.get("best", 0)), "habit": bool(d.get("habit", false)),
		"last": String(d.get("last", "")), "last_i": int(li) if (li is int or li is float) else -1}


## One recognition on local day `today_i` (date `date`): {coach, counted, run, habit_new, reset, best}.
## counted false: this day was counted already. reset: the run before it had a gap (best kept).
static func count(c: Dictionary, today_i: int, date: String) -> Dictionary:
	var cur: Dictionary = c.duplicate()
	if int(cur.last_i) == today_i:
		return {"coach": cur, "counted": false, "run": int(cur.run), "habit_new": false, "reset": false, "best": int(cur.best)}
	var reset: bool = int(cur.run) > 0 and int(cur.last_i) >= 0 and int(cur.last_i) < today_i - 1
	var run: int = int(cur.run) + 1 if (int(cur.last_i) == today_i - 1 and int(cur.run) > 0) else 1
	cur.run = run
	cur.best = maxi(int(cur.best), run)
	var was_habit: bool = bool(cur.habit) and not reset
	cur.habit = run >= HABIT_DAYS
	cur.last = date
	cur.last_i = today_i
	return {"coach": cur, "counted": true, "run": run, "habit_new": bool(cur.habit) and not was_habit, "reset": reset, "best": int(cur.best)}


## The streak as of `today_i` with no recognition today yet: a run whose last day is
## before yesterday is over. {coach, reset}: reset true when that run (> 0) ends now.
static func settle(c: Dictionary, today_i: int) -> Dictionary:
	var cur: Dictionary = c.duplicate()
	if int(cur.run) > 0 and int(cur.last_i) >= 0 and int(cur.last_i) < today_i - 1:
		cur.run = 0
		cur.habit = false
		return {"coach": cur, "reset": true}
	return {"coach": cur, "reset": false}


## What the card says under the rule: "habit" or "day k/3" (k = the run, 0 after a gap).
static func words(c: Dictionary, today_i: int) -> String:
	var s: Dictionary = settle(c, today_i).coach
	if bool(s.habit):
		return "habit"
	return "day %d/%d" % [int(s.run), HABIT_DAYS]


## The record's field to store.
static func field(c: Dictionary) -> Dictionary:
	return {"run": int(c.run), "best": int(c.best), "habit": bool(c.habit), "last": String(c.last), "last_i": int(c.last_i)}
