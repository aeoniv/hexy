extends SceneTree
const Gates := preload("res://scripts/logic/q6/growth_gates.gd")
const Tendency := preload("res://scripts/logic/q6/oracle_tendency.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	var stats: Dictionary = {}
	var empty: Dictionary = Gates.evaluate(stats)
	check(empty.phase == 1 and empty.cells == 1, "no evidence is phase 1")
	var below: Array = [0, 6, 0.499, 3]
	for i in Gates.KEYS.size():
		var key: String = Gates.KEYS[i]
		check(empty.gates[key] == Gates.ABSENT, key + " omitted is absent")
		check(Gates.evaluate({key: null}).gates[key] == Gates.ABSENT, key + " null is absent")
		check(Gates.evaluate({key: below[i]}).gates[key] == Gates.NOT_PASSED, key + " below threshold not passed")
		check(Gates.evaluate({key: Gates.THRESHOLDS[i]}).gates[key] == Gates.PASSED, key + " threshold passed")
		stats[key] = Gates.THRESHOLDS[i]
		var result: Dictionary = Gates.evaluate(stats)
		check(result.phase == i + 2 and result.cells == Gates.CELLS[i + 1], "ordered phase %d" % (i + 2))
	for i in Gates.KEYS.size():
		var gap: Dictionary = stats.duplicate()
		gap[Gates.KEYS[i]] = null
		check(Gates.evaluate(gap).phase == i + 1, "absent prerequisite blocks later gates %d" % i)
		gap[Gates.KEYS[i]] = below[i]
		check(Gates.evaluate(gap).phase == i + 1, "failed prerequisite blocks later gates %d" % i)
	check(Gates.evaluate({"skills": 0, "tendency_days": 0, "reply_rate": 0.0, "surprise_falling_weeks": 0}).phase == 1, "all gates not passed is phase 1")
	check(Gates.evaluate({"skills": 1, "habits": 6}).phase == 2, "habits never advance growth")
	stats.mock = true
	check(Gates.evaluate(stats).phase == 1, "laboratory evidence cannot grow creature")
	var tendency := Tendency.new()
	for day in [10, 10, 11, 14, 15, 17, 19, 22]:
		tendency.observe(0, 1, 12, day)
	check(tendency.stats().days == 7, "tendency counts observed days, not consecutive days")
	tendency.week_means = [5.0, 4.0, 3.0, 2.0, 1.0]
	check(tendency.surprise_falling_weeks() == 4, "four falls require five completed week means")
	tendency.week_means = [5.0, 4.0, 3.0, 3.0, 2.0]
	check(tendency.surprise_falling_weeks() == 1, "equal mean breaks strict falling streak")
	quit(1 if failures else 0)
