extends SceneTree
const Corners := preload("res://scripts/logic/journal/corners.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	var handlers: Array[String] = ["born", "asked", "act_completed", "skill_practised", "skill_recorded", "hexy_linked", "skill_paid", "shared_act", "habit_formed"]
	var kept: Array = []
	for i in handlers.size():
		var event: Callable = Callable(Corners, handlers[i])
		check(event.call([], false) == [], "no event: " + handlers[i])
		check(event.call([], true) == [i + 1], "only its own corner: " + handlers[i])
		var previous: Array = kept.duplicate()
		var lit: Array = event.call(kept, true)
		check(kept == previous and lit.size() == kept.size() + 1, "input retained: " + handlers[i])
		kept = lit
		check(event.call(kept, true) == kept and event.call(kept, false) == kept, "once and for good: " + handlers[i])
	check(Corners.line_reopened([], false, true).is_empty(), "initial opening is not reopening")
	check(Corners.line_reopened([], true, false).is_empty(), "closed line alone lights nothing")
	kept = Corners.line_reopened(kept, true, true)
	check(kept.has(10) and Corners.line_reopened(kept, true, true) == kept, "reopening lights corner 10 once")
	check(Corners.act_after_missed_day([], null, 40).is_empty(), "first-ever act is not a return")
	for day in [38, 39, 40]:
		check(Corners.act_after_missed_day([], 39, day).is_empty(), "no whole missed day at %d" % day)
	kept = Corners.act_after_missed_day(kept, 39, 41)
	check(kept.has(11) and Corners.act_after_missed_day(kept, 39, 41) == kept, "act after whole missed day lights 11 once")
	check(Corners.aligned_today([], null, 0).is_empty() and Corners.aligned_today([], 0, null).is_empty(), "absent figures cannot align")
	check(Corners.aligned_today([], 1, 3).is_empty(), "a mark prevents alignment")
	check(Corners.aligned_today([], 64, 64).is_empty(), "invalid figures cannot align")
	check(Corners.aligned_today([], 0, 0) == [12], "real zero figures are aligned")
	kept = Corners.aligned_today(kept, 21, 21)
	check(kept.size() == 12 and Corners.aligned_today(kept, 0, 1) == kept, "alignment corner stays when alignment ends")
	var restored: Array = JSON.parse_string(JSON.stringify(kept))
	check(Corners.born(restored, true) == kept, "kept set survives JSON out and in without duplicates")
	check(Corners.born(restored, false) == kept, "restoration alone retains every lit corner")
	quit(1 if failures else 0)
