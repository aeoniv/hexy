extends RefCounted
## (gd6, owner GO 2026-10-29) A SOCIAL SKILL: WHO + optional WHERE / WHEN + optional
## hand gesture -> THEN, a shared act. Pure: every function takes the skill (a plain
## Dictionary, as it is kept on disk) and the moment, and answers a new value; no
## clock, no file, no mesh is read here (the caller hands them in).
##   who    {kind: "peer" | "group" | "any", ids: [hexy ids], names: [shown names]}
##          peer: that one Hexy near; group: every id of the set near (at least 2);
##          any: any Hexy near (meeting strangers; a bought skill's WHO)
##   where  {lat, lon, r_m} or null: a circle, metres, haversine (Geo.distance_m)
##   when   {min, win_min} or null: minute of the local day, +/- window on a 24 h circle
##   hand   "" or the name of a hand skill (motion, light, near, tilt, mic) seen just before
##   then   one of THEN: a shared act only
##   level  0 forgotten (kept, never asked or advertised), 1 saved, 2 at 3 yes, 3 a habit
##          (yes on 3 days in a row); fades one level per FADE_DAYS without a yes
const Spine = preload("res://scripts/logic/floor/spine.gd")

const HI: String = "hi"
const THEN: PackedStringArray = [Spine.DOOR_SONG, Spine.DOOR_SHOT, Spine.DOOR_RHYTHM, HI, Spine.DOOR_PAY]
const WHO_KINDS: PackedStringArray = ["peer", "group", "any"]
const WHERE_R_M: float = 50.0
const WHERE_MIN_M: float = 25.0
const WHERE_MAX_M: float = 200.0
const WHEN_WIN_MIN: float = 15.0
const WHEN_MIN_WIN: float = 10.0
const WHEN_MAX_WIN: float = 90.0
const DAY_MIN: float = 1440.0
const DAY_MS: int = 86400000
## How far one answer moves a bound toward its target (gently, both ways).
const RATE: float = 0.25
const L2_YES: int = 3
const HABIT_DAYS: int = 3
const FADE_DAYS: int = 7
const YES_KEEP: int = 32
const NEEDS_SHARED: String = "needs a shared act"


## Why `then` cannot be a skill's THEN ("" = it can).
static func then_why(then: String) -> String:
	return "" if THEN.has(then) else NEEDS_SHARED


## Why `who` is not a WHO ("" = it is).
static func who_why(who: Variant) -> String:
	if not (who is Dictionary) or not WHO_KINDS.has(String((who as Dictionary).get("kind", ""))):
		return "pick who: a Hexy, the group near, or any Hexy"
	var w: Dictionary = who
	var ids: Array = w.get("ids", []) if w.get("ids") is Array else []
	if String(w.kind) == "peer" and ids.size() != 1:
		return "pick one Hexy"
	if String(w.kind) == "group" and ids.size() < 2:
		return "a group is at least 2 Hexys near"
	return ""


## A new skill at level 1. `here` {lat, lon} or {} (WHERE saved now), `minute` the local
## minute of the day or -1 (WHEN saved now). {} with `why` set when it cannot be made.
static func make(name: String, who: Dictionary, then: String, here: Dictionary, minute: int, hand: String, now_ms: int, day: int) -> Dictionary:
	var why: String = who_why(who)
	if why == "":
		why = then_why(then)
	if why == "" and name.strip_edges() == "":
		why = "a skill needs a name"
	if why != "":
		return {"why": why}
	var s: Dictionary = {"name": name.strip_edges(), "who": who.duplicate(true), "then": then, "hand": hand,
		"where": null, "when": null, "level": 1, "yes": [], "yes_n": 0, "no_n": 0, "days": [],
		"saved_ms": now_ms, "last_yes_ms": now_ms, "fade_ms": now_ms, "saved_day": day}
	if _is_fix(here):
		s["where"] = {"lat": float(here.lat), "lon": float(here.lon), "r_m": WHERE_R_M}
	if minute >= 0:
		s["when"] = {"min": float(minute % 1440), "win_min": WHEN_WIN_MIN}
	return s


# --- the geometry ------------------------------------------------------------------------------

## A fix: finite lat in [-90, 90] and lon in [-180, 180].
static func _is_fix(d: Variant) -> bool:
	if not (d is Dictionary):
		return false
	var a: Variant = (d as Dictionary).get("lat")
	var o: Variant = (d as Dictionary).get("lon")
	return (a is float or a is int) and (o is float or o is int) and is_finite(float(a)) and is_finite(float(o)) 		and absf(float(a)) <= 90.0 and absf(float(o)) <= 180.0


## Great-circle metres (haversine, as geo.gd distance_m: the journal may not load senses).
static func _distance_m(a: Dictionary, b: Dictionary) -> float:
	if not (_is_fix(a) and _is_fix(b)):
		return -1.0
	var lat1: float = deg_to_rad(float(a.lat))
	var lat2: float = deg_to_rad(float(b.lat))
	var dlat: float = lat2 - lat1
	var dlon: float = deg_to_rad(float(b.lon) - float(a.lon))
	var h: float = sin(dlat / 2.0) * sin(dlat / 2.0) + cos(lat1) * cos(lat2) * sin(dlon / 2.0) * sin(dlon / 2.0)
	return 2.0 * 6371008.8 * asin(sqrt(clampf(h, 0.0, 1.0)))

## Minutes between two minutes of the day on the 24 h circle (23:50 and 00:10: 20).
static func hour_gap_min(a: float, b: float) -> float:
	var d: float = fposmod(a - b, DAY_MIN)
	return minf(d, DAY_MIN - d)


## The circular mean of minutes of the day (23:50 and 00:10: 00:00); -1 with none.
static func hour_mean_min(mins: Array) -> float:
	if mins.is_empty():
		return -1.0
	var x: float = 0.0
	var y: float = 0.0
	for v in mins:
		var a: float = float(v) / DAY_MIN * TAU
		x += cos(a)
		y += sin(a)
	if absf(x) < 1e-9 and absf(y) < 1e-9:
		return -1.0
	return fposmod(atan2(y, x) / TAU * DAY_MIN, DAY_MIN)


## The circular standard deviation of minutes of the day, minutes.
static func hour_sigma_min(mins: Array) -> float:
	if mins.size() < 2:
		return 0.0
	var x: float = 0.0
	var y: float = 0.0
	for v in mins:
		var a: float = float(v) / DAY_MIN * TAU
		x += cos(a)
		y += sin(a)
	var r: float = clampf(sqrt(x * x + y * y) / float(mins.size()), 1e-9, 1.0)
	return sqrt(-2.0 * log(r)) / TAU * DAY_MIN


## The spread of fixes around their centre: 2 sigma, metres (0 with fewer than 2).
static func place_2sigma_m(fixes: Array) -> float:
	if fixes.size() < 2:
		return 0.0
	var lat: float = 0.0
	var lon: float = 0.0
	for f in fixes:
		lat += float(f.lat)
		lon += float(f.lon)
	var c: Dictionary = {"lat": lat / fixes.size(), "lon": lon / fixes.size()}
	var ss: float = 0.0
	for f in fixes:
		var d: float = _distance_m(c, f)
		ss += d * d
	return 2.0 * sqrt(ss / float(fixes.size()))


static func in_where(s: Dictionary, here: Dictionary) -> bool:
	var w: Variant = s.get("where")
	if not (w is Dictionary):
		return true
	if not _is_fix(here):
		return false
	var d: float = _distance_m(w, here)
	return d >= 0.0 and d <= float(w.r_m)


static func in_when(s: Dictionary, minute: int) -> bool:
	var w: Variant = s.get("when")
	if not (w is Dictionary):
		return true
	return minute >= 0 and hour_gap_min(float(minute), float(w.min)) <= float(w.win_min)


# --- who is near -------------------------------------------------------------------------------

## The ids of `near` (Hexys linked directly now) that make this skill's WHO present; [] when
## it is not. peer: that id; group: every id of the group near; any: every Hexy near.
static func who_near(s: Dictionary, near: Array) -> Array:
	var w: Dictionary = s.get("who", {}) if s.get("who") is Dictionary else {}
	var ids: Array = w.get("ids", []) if w.get("ids") is Array else []
	match String(w.get("kind", "")):
		"peer":
			return ids.duplicate() if not ids.is_empty() and near.has(ids[0]) else []
		"group":
			for id in ids:
				if not near.has(id):
					return []
			return ids.duplicate()
		"any":
			return near.duplicate()
	return []


## Whether Hexy asks now: never with no Hexy near, a forgotten skill, a solo THEN, or its
## WHO / WHERE / WHEN / hand not met. `hand_seen`: the hand skills seen just now.
static func should_ask(s: Dictionary, near: Array, here: Dictionary, minute: int, hand_seen: Array = []) -> bool:
	if near.is_empty() or int(s.get("level", 0)) < 1 or then_why(String(s.get("then", ""))) != "":
		return false
	if who_near(s, near).is_empty():
		return false
	if String(s.get("hand", "")) != "" and not hand_seen.has(String(s.hand)):
		return false
	return in_where(s, here) and in_when(s, minute)


# --- the answers and the levels ----------------------------------------------------------------

## A yes or a no: {skill, from, to} (to != from: the level moved). A yes sharpens the
## place circle toward max(25 m, 2 sigma of the yes fixes) and the hour window toward the
## circular sigma of the yes minutes (at least +/-10 min); a no widens both as gently.
static func answer(s0: Dictionary, yes: bool, here: Dictionary, minute: int, now_ms: int, day: int) -> Dictionary:
	var s: Dictionary = s0.duplicate(true)
	var from: int = int(s.get("level", 1))
	if yes:
		var yes_list: Array = s.get("yes", [])
		yes_list.append({"ms": now_ms, "lat": here.get("lat"), "lon": here.get("lon"), "min": minute})
		while yes_list.size() > YES_KEEP:
			yes_list.pop_front()
		s["yes"] = yes_list
		s["yes_n"] = int(s.get("yes_n", 0)) + 1
		s["last_yes_ms"] = now_ms
		s["fade_ms"] = now_ms
		var days: Array = s.get("days", [])
		if not days.has(day):
			days.append(day)
		days.sort()
		while days.size() > 8:
			days.pop_front()
		s["days"] = days
		if s.get("where") is Dictionary:
			var fixes: Array = yes_list.filter(func(y: Dictionary) -> bool: return _is_fix({"lat": y.get("lat"), "lon": y.get("lon")}))
			var target: float = maxf(WHERE_MIN_M, place_2sigma_m(fixes.map(func(y: Dictionary) -> Dictionary: return {"lat": y.lat, "lon": y.lon})))
			var r: float = float(s.where.r_m)
			s.where.r_m = clampf(r + RATE * (minf(target, r) - r), WHERE_MIN_M, WHERE_MAX_M)
		if s.get("when") is Dictionary:
			var mins: Array = yes_list.filter(func(y: Dictionary) -> bool: return int(y.get("min", -1)) >= 0).map(func(y: Dictionary) -> float: return float(y["min"]))
			var target_w: float = maxf(WHEN_MIN_WIN, hour_sigma_min(mins))
			var wv: float = float(s.when.win_min)
			s.when.win_min = clampf(wv + RATE * (minf(target_w, wv) - wv), WHEN_MIN_WIN, WHEN_MAX_WIN)
			if mins.size() >= 2:
				s.when.min = hour_mean_min(mins)
		var lv: int = from
		if from >= 1 and int(s.yes_n) >= L2_YES:
			lv = maxi(lv, 2)
		if lv >= 2 and habit(days):
			lv = 3
		s["level"] = lv
	else:
		s["no_n"] = int(s.get("no_n", 0)) + 1
		if s.get("where") is Dictionary:
			var r2: float = float(s.where.r_m)
			s.where.r_m = clampf(r2 + RATE * (minf(WHERE_MAX_M, r2 * 2.0) - r2) * 0.5, WHERE_MIN_M, WHERE_MAX_M)
		if s.get("when") is Dictionary:
			var w2: float = float(s.when.win_min)
			s.when.win_min = clampf(w2 + RATE * (minf(WHEN_MAX_WIN, w2 * 2.0) - w2) * 0.5, WHEN_MIN_WIN, WHEN_MAX_WIN)
	return {"skill": s, "from": from, "to": int(s.level)}


## Yes on HABIT_DAYS days in a row (the newest run of the local days).
static func habit(days: Array) -> bool:
	if days.size() < HABIT_DAYS:
		return false
	var d: Array = days.duplicate()
	d.sort()
	var run: int = 1
	for i in range(d.size() - 1, 0, -1):
		if int(d[i]) - int(d[i - 1]) == 1:
			run += 1
			if run >= HABIT_DAYS:
				return true
		else:
			break
	return run >= HABIT_DAYS


## The fade: one level down per FADE_DAYS with no yes. {skill, from, to}.
static func fade(s0: Dictionary, now_ms: int) -> Dictionary:
	var s: Dictionary = s0.duplicate(true)
	var from: int = int(s.get("level", 0))
	var since: int = int(s.get("fade_ms", s.get("last_yes_ms", now_ms)))
	var lv: int = from
	while lv > 0 and now_ms - since >= FADE_DAYS * DAY_MS:
		lv -= 1
		since += FADE_DAYS * DAY_MS
	s["level"] = lv
	s["fade_ms"] = since
	return {"skill": s, "from": from, "to": lv}


## The edge of a cell for a level: dim, half, full.
static func edge_level(level: int) -> float:
	return [0.0, 0.34, 0.67, 1.0][clampi(level, 0, 3)]


# --- strangers ---------------------------------------------------------------------------------

## What a skill says of itself to the Hexys near: "then|hand|lat,lon" (lat/lon to 4
## places, "" without a WHERE); never its WHO.
static func advert(s: Dictionary) -> String:
	var w: Variant = s.get("where")
	var ll: String = ("%.5f,%.5f,%d" % [float(w.lat), float(w.lon), int(ceilf(float(w.get("r_m", WHERE_R_M))))]) if w is Dictionary else ""
	return "%s|%s|%s" % [String(s.get("then", "")), String(s.get("hand", "")), ll]


static func parse_advert(a: String) -> Dictionary:
	var p: PackedStringArray = a.split("|")
	if p.size() != 3 or not THEN.has(p[0]):
		return {}
	var out: Dictionary = {"then": p[0], "hand": p[1], "where": null}
	var ll: PackedStringArray = p[2].split(",")
	if ll.size() >= 2 and ll[0].is_valid_float() and ll[1].is_valid_float():
		out["where"] = {"lat": float(ll[0]), "lon": float(ll[1]),
			"r_m": maxf(WHERE_R_M, float(ll[2])) if ll.size() >= 3 and ll[2].is_valid_float() else WHERE_R_M}
	return out


## Whether a stranger's advert matches my skill: the same THEN and the same hand sense,
## or the same WHERE (the two circles overlap).
static func matches(mine: Dictionary, theirs: Dictionary) -> bool:
	if theirs.is_empty() or int(mine.get("level", 0)) < 1:
		return false
	if String(theirs.then) == String(mine.get("then", "")) and String(theirs.hand) != "" and String(theirs.hand) == String(mine.get("hand", "")):
		return true
	var w: Variant = mine.get("where")
	if w is Dictionary and theirs.get("where") is Dictionary:
		# (build 750) two circles overlap when d <= r1 + r2, each r = max(50 m, its fix's accuracy)
		var d: float = _distance_m(w, theirs.where)
		return d >= 0.0 and d <= maxf(WHERE_R_M, float(w.r_m)) + float((theirs.where as Dictionary).get("r_m", WHERE_R_M))
	return false


## What a skill does, in words: "plays a song", "takes a shot" ...
static func does(then: String) -> String:
	match then:
		Spine.DOOR_SONG:
			return "plays a song"
		Spine.DOOR_SHOT:
			return "takes a shot"
		Spine.DOOR_RHYTHM:
			return "keeps a rhythm"
		HI:
			return "says hi"
		Spine.DOOR_PAY:
			return "trades a skill"
	return then
