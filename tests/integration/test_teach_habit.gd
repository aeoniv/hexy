extends SceneTree
## OWN TEST (gd6, owner round 4 B): TEACH = COACH RULES INTO HABITS, on a real ring and its
## real skill store, the one clock faked (its wall and zone are the local date).
##   pure     CoachScript: day 1, 2, 3 -> habit; the same day once; a gap resets the run
##            to 0 and keeps the best; "day k/3" / "habit" words; settle after a missed day
##   ring     actions.coach_day: "teach_day <name> day=<k> date=<yyyy-mm-dd> via=<..>",
##            "teach_habit <name>" on the third day in a row, "teach_reset <name> best=<n>"
##            after a gap; the streak on the record (a new store reads it back); a practice
##            (via=practise) counts as a yes does; the tick's row carries "day k/3" / "habit";
##            a day missed with no recognition settles to day 0/3 at the first tick of the
##            day after; the chat says "cover is a habit now" (the screen's notes)
const Ring = preload("res://scripts/integration/ring.gd")
const CoachScript = preload("res://scripts/logic/journal/coach.gd")
const SkillStoreScript = preload("res://scripts/logic/journal/skill_store.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const FlyConnectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY_PACK: String = "res://tests/golden/ffbrain-toy-pack"
const DAY_MS: int = 86_400_000

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_pure()
	_ring()
	quit(1 if failed else 0)


func _pure() -> void:
	var c: Dictionary = CoachScript.of({})
	check(int(c.run) == 0 and not bool(c.habit) and CoachScript.words(c, 100) == "day 0/3", "pure: a new rule reads day 0/3")
	var g: Dictionary = CoachScript.count(c, 100, "d100")
	check(bool(g.counted) and int(g.run) == 1 and not bool(g.habit_new), "pure: day 1")
	var again: Dictionary = CoachScript.count(g.coach, 100, "d100")
	check(not bool(again.counted) and int(again.run) == 1, "pure: the same day is counted once")
	g = CoachScript.count(g.coach, 101, "d101")
	check(int(g.run) == 2 and CoachScript.words(g.coach, 101) == "day 2/3" and CoachScript.words(g.coach, 102) == "day 2/3", "pure: day 2 (still 2/3 the next day, not yet done)")
	g = CoachScript.count(g.coach, 102, "d102")
	check(int(g.run) == 3 and bool(g.habit_new) and CoachScript.words(g.coach, 102) == "habit", "pure: day 3 in a row -> habit")
	g = CoachScript.count(g.coach, 103, "d103")
	check(int(g.run) == 4 and not bool(g.habit_new) and bool((g.coach as Dictionary).habit), "pure: day 4: still a habit, not said again")
	check(CoachScript.words(g.coach, 105) == "day 0/3" and bool(CoachScript.settle(g.coach, 105).reset), "pure: a missed day: day 0/3, the run over")
	g = CoachScript.count(g.coach, 105, "d105")
	check(bool(g.reset) and int(g.run) == 1 and int(g.best) == 4 and not bool((g.coach as Dictionary).habit), "pure: after a gap the run starts again at 1, the best kept (4)")


func _ring() -> void:
	var iso: Array = Isolate.paths("habit")
	var receipts: String = "user://test_habit_receipts.json"
	for p in iso + [receipts, receipts + ".corners.json", receipts + ".wallet.json", receipts + ".feeds.jsonl"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(String(p)))
	FlyConnectome.override_pack_dir = TOY_PACK
	# 2026-10-21 10:00 UTC, zone +60 min: the local date 2026-10-21
	var clock = Clock.fake(1_000_000, 1_792_576_800_000, 60)
	var ring = Ring.new(receipts, clock)
	ring.config.autosave = false
	var t: int = 1_000_000
	ring.tick(t)
	var store = ring.actions.skill_store
	check(bool(store.add({"id": "c-1", "name": "cover", "steps": 1, "channels": 2, "senses": ["light", "near"], "input": "light",
		"kind": "state", "examples": 3, "columns": [], "at_ms": 0, "trigger": {"then": "quiet", "on": true}}).ok), "a rule 'cover' on the store")
	var date0: String = String(Clock.the().local_day().date)
	check(date0 == "2026-10-21", "the local date from the one clock: %s" % date0)
	var m = ScreenModel.new()
	m.ring = ring
	m.update(ring.tick(t), t)
	# day 1 by a yes, a second yes the same day counts nothing
	ProofScript.tail.clear()
	ring.actions.coach_day("c-1", "yes")
	ring.actions.coach_day("c-1", "direct")
	var days: Array = _proof("teach_day ")
	check(days == ["hexy proof: teach_day cover day=1 date=2026-10-21 via=yes"], "day 1: 'teach_day cover day=1 date=2026-10-21 via=yes', once %s" % str(days))
	m.update(ring.tick(t), t)
	var row: Dictionary = _row(m, "cover")
	check(String(row.get("coach", "")) == "day 1/3" and bool(row.get("coach_today", false)), "the card's row reads day 1/3 %s" % str(row))
	# day 2 by a practice (Hexy shows the movement, the person copies it, scored >= the pass line)
	clock.advance_ms(DAY_MS)
	t += DAY_MS
	ring.tick(t)
	ProofScript.tail.clear()
	ring.actions.coach_day("c-1", "practise")
	check(_proof("teach_day ") == ["hexy proof: teach_day cover day=2 date=2026-10-22 via=practise"], "day 2 by a practice %s" % str(_proof("teach_day")))
	# the streak is on the record
	var again = SkillStoreScript.new(ActionsScript.skills_path)
	again.load_records()
	var kept: Dictionary = again.by_id("c-1").get("coach", {})
	check(int(kept.get("run", 0)) == 2 and String(kept.get("last", "")) == "2026-10-22", "the streak is kept on the record (a new store reads %s)" % str(kept))
	# day 3: a habit
	clock.advance_ms(DAY_MS)
	t += DAY_MS
	m.update(ring.tick(t), t)
	ProofScript.tail.clear()
	ring.actions.coach_day("c-1", "direct")
	check(_proof("teach_day ") == ["hexy proof: teach_day cover day=3 date=2026-10-23 via=direct"] and _proof("teach_habit ") == ["hexy proof: teach_habit cover"],
		"day 3 in a row: teach_habit cover %s" % str(_proof("teach_")))
	m.update(ring.tick(t), t)
	t += 1000
	clock.advance_ms(1000)
	m.update(ring.tick(t), t)
	row = _row(m, "cover")
	check(String(row.get("coach", "")) == "habit" and bool(row.get("habit", false)), "the card's row reads habit")
	var cell: Dictionary = Sense.learn_cell(m, "light")
	check((cell.slots as Array).any(func(s): return bool((s as Dictionary).get("habit", false))), "the light cell's edge for the rule is marked habit (drawn solid gold)")
	check(_said(m, "cover is a habit now"), "Hexy says 'cover is a habit now' %s" % str(m._said.map(func(d): return String(d.get("text", "")))))
	# two days with nothing: settled at the first tick of the day after, best kept
	clock.advance_ms(2 * DAY_MS)
	t += 2 * DAY_MS
	ProofScript.tail.clear()
	ring.actions.before_sample(t)
	check(_proof("teach_reset ") == ["hexy proof: teach_reset cover best=3"], "a missed day: 'teach_reset cover best=3' %s" % str(_proof("teach_")))
	m.update(ring.tick(t), t)
	check(String(_row(m, "cover").get("coach", "")) == "day 0/3", "after the gap the row reads day 0/3")
	ProofScript.tail.clear()
	ring.actions.coach_day("c-1", "yes")
	check(_proof("teach_day ") == ["hexy proof: teach_day cover day=1 date=2026-10-25 via=yes"], "and the next recognition starts at day 1 %s" % str(_proof("teach_")))
	again = SkillStoreScript.new(ActionsScript.skills_path)
	again.load_records()
	check(int((again.by_id("c-1").get("coach", {}) as Dictionary).get("best", 0)) == 3, "the best (3) is kept on the record")
	ring.close()
	FlyConnectome.override_pack_dir = ""
	Isolate.clean(iso)
	Clock.use(null)


func _row(m: Object, name: String) -> Dictionary:
	for r in Sense.skills_of(m, "light"):
		if String(r.name) == name:
			return r
	return {}


func _said(m: Object, text: String) -> bool:
	for d in m._said:
		if d is Dictionary and String(d.get("text", "")).contains(text):
			return true
	return false


func _proof(prefix: String) -> Array:
	return ProofScript.tail.filter(func(l): return String(l).begins_with("hexy proof: " + prefix))
