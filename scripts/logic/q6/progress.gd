extends RefCounted
## THE GAME'S PROGRESS (steps 6, 7, 9 of the game, owner GO 2026-11-21). Pure: the journal's
## rows (journal/moves.gd) are handed in.
##   journal  the path across the board: date, hexagram -> hexagram, quest, done/skipped
##   xp       each SENSED done quest: body/rest 10, place 20, person 25, form 30, skip 0
##   level    0..5 from the xp (the dragon's growth phase; size only)
##   goal     the shortest Q6 path toward a chosen hexagram: the lowest differing line first

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const Q6Graph := preload("res://scripts/logic/q6/graph.gd")

const XP: Dictionary = {"body": 10, "rest": 10, "place": 20, "person": 25, "form": 30, "bond": 25}
## The xp at which each level starts (level 0 = the egg).
const LEVEL_XP: Array[int] = [0, 50, 150, 300, 500, 800]


static func xp_of(row: Dictionary) -> int:
	if String(row.get("kind", "")) != "quest" or String(row.get("result", "")) != "done" or not bool(row.get("sensed", false)):
		return 0
	return int(XP.get(String(row.get("lens", "")), 0))


static func total_xp(rows: Array) -> int:
	var s: int = 0
	for r in rows:
		if r is Dictionary:
			s += xp_of(r)
	return s


static func level(xp: int) -> int:
	var lv: int = 0
	for i in LEVEL_XP.size():
		if xp >= LEVEL_XP[i]:
			lv = i
	return lv


## The growth phase shown (0..5): the higher of the xp level and the steady-days growth.
static func growth(xp: int, steady_phase: int) -> int:
	return clampi(maxi(level(xp), steady_phase), 0, 5)


## (b186) the local day of an instant, handed in by the game (the one Clock's local_date_of): q6
## names no class outside itself. Unset (pure tests), the day is the UTC day's number.
static var day_of: Callable = Callable()


static func _date(ms: int) -> String:
	if ms <= 0:
		return "?"
	return String(day_of.call(ms)) if day_of.is_valid() else "day %d" % int(ms / 86_400_000)


static func _hex(bits: int) -> String:
	return "%d %s" % [KingWen.number(bits), KingWen.name(bits)]


## One line per move, newest first: "2026-11-21  11 Peace -> 19 Approach  Squat ...  done".
static func journal_lines(rows: Array, n: int = 8) -> Array[String]:
	var out: Array[String] = []
	var i: int = rows.size() - 1
	while i >= 0 and out.size() < n:
		var r: Dictionary = rows[i]
		var d: String = _date(int(r.get("at", 0)))
		match String(r.get("kind", "")):
			"cast":
				out.append("%s  cast %d -> %d" % [d, int(r.get("number", 0)), int(r.get("relating_number", 0))])
			"quest":
				out.append("%s  %s -> %s  %s  %s" % [d, _hex(int(r.get("hex", 0))), _hex(int(r.get("to", r.get("hex", 0)))),
					String(r.get("text", "")), "done" if String(r.get("result", "")) == "done" else "skipped"])
			"place":
				out.append("%s  walked %d m, %s" % [d, int(r.get("metres", 0)), "arrived" if bool(r.get("arrived", false)) else "not there"])
		i -= 1
	return out


## One line for today: casts, quests done and skipped, the xp gained.
static func today_line(rows: Array, now_ms: int) -> String:
	var day: String = _date(now_ms)
	var casts: int = 0
	var done: int = 0
	var skipped: int = 0
	var xp: int = 0
	for r in rows:
		if not (r is Dictionary) or _date(int((r as Dictionary).get("at", 0))) != day:
			continue
		match String(r.get("kind", "")):
			"cast": casts += 1
			"quest":
				if String(r.get("result", "")) == "done":
					done += 1
				else:
					skipped += 1
				xp += xp_of(r)
	return "Today: %d casts, %d quests done, %d skipped, +%d XP." % [casts, done, skipped, xp]


## The next line to turn toward the goal (-1 there): the lowest differing line.
static func goal_line(bits: int, goal: int) -> int:
	var m: int = (bits ^ goal) & 63
	for i in range(6):
		if (m >> i) & 1 == 1:
			return i
	return -1


static func goal_distance(bits: int, goal: int) -> int:
	return Q6Graph.distance(bits, goal)


## A goal from what the user typed: a King Wen number (1..64) or a name; -1 none.
static func parse_goal(text: String) -> int:
	var t: String = text.strip_edges().to_lower()
	if t.is_valid_int():
		var n: int = int(t)
		return KingWen.bits_of(n) if n >= 1 and n <= 64 else -1
	if t == "":
		return -1
	for b in range(64):
		var nm: String = KingWen.name(b).to_lower()
		if nm == t or (t.length() >= 3 and nm.contains(t)):
			return b
	return -1


## The shared quest of a bond (step 8): from the LOWEST changing line of you XOR them, the
## same on both phones. Lines 1-2 walk together, 3-4 mirror a pose, 5-6 meet; same figure: meet.
static func bond_quest(mask: int, peer_name: String) -> Dictionary:
	var ln: int = goal_line(0, mask)
	var kind: String = "meet" if ln < 0 or ln >= 4 else ("walk" if ln < 2 else "mirror")
	var text: String = {"meet": "Meet %s: stand together for a moment.", "walk": "Walk 50 m together with %s.",
		"mirror": "Mirror a pose with %s: one leads, one copies, 10 seconds."}[kind] % peer_name
	var check: String = {"meet": "near", "walk": "walk_near", "mirror": "motion_near"}[kind]
	return {"lens": "bond", "bond": kind, "text": text, "check": check, "line": ln, "steps": 70, "need_s": 10}
