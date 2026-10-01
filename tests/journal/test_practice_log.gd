extends SceneTree

## K3/K5: practice reports persist atomically, bounded; "days since" uses the
## later of recognised/practised and says "never" (-1) when neither is known.

const PracticeLogScript := preload("res://scripts/logic/journal/practice_log.gd")
const PATH := "user://test_practice_log.json"

var _failures := 0


func _initialize() -> void:
	for p in [PATH, PATH + ".bak", PATH + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	var log = PracticeLogScript.new(PATH)
	_check(log.rows().is_empty(), "a fresh log is empty")
	_check(log.append({"provenance": "self_reported", "skill_id": "wave", "skill_name": "wave",
		"duration_ms": 1200}, 1_000_000), "append lands on disk")
	var again = PracticeLogScript.new(PATH)
	_check(again.rows().size() == 1, "the report survives a reload")
	_check(again.last_practice_ms("wave") == 1_000_000, "last practice is read back")
	var r0: Dictionary = again.rows()[0]
	_check(r0.has("sensor_confirmed") and r0["sensor_confirmed"] == null, "no sensor -> sensor_confirmed null")
	_check(r0.get("self_reported") == true, "self_reported is its own bool")
	_check(int(r0.get("elapsed_ms", -1)) == 1200, "elapsed_ms is its own field")
	again.append({"skill_id": "wave", "sensor_confirmed": 3, "self_reported": false, "elapsed_ms": 900}, 1_500_000)
	again.append({"skill_id": "wave", "sensor_confirmed": true, "self_reported": true, "elapsed_ms": 50}, 1_600_000)
	var sep: Array = PracticeLogScript.new(PATH).rows()
	_check(int(sep[1]["sensor_confirmed"]) == 3 and sep[1]["self_reported"] == false and int(sep[1]["elapsed_ms"]) == 900,
		"a sensor count survives a reload next to self_reported=false")
	_check(sep[2]["sensor_confirmed"] == true and sep[2]["self_reported"] == true and int(sep[2]["elapsed_ms"]) == 50,
		"sensor bool and self-report coexist, never merged")
	_check(again.last_practice_ms("nod") == -1, "an unpractised skill reads never")
	for i in PracticeLogScript.MAX_ROWS + 5:
		again.append({"skill_id": "nod"}, 2_000_000 + i)
	var bounded = PracticeLogScript.new(PATH)
	_check(bounded.rows().size() == PracticeLogScript.MAX_ROWS, "the log is bounded")
	_check(bounded.last_practice_ms("wave") == -1, "the oldest row is the one dropped")

	var day := 86_400_000
	_check(PracticeLogScript.days_since(-1, -1, 10 * day) < 0.0, "neither known -> never, not fresh")
	_check(is_equal_approx(PracticeLogScript.days_since(2 * day, -1, 10 * day), 8.0), "recognised only")
	_check(is_equal_approx(PracticeLogScript.days_since(2 * day, 7 * day, 10 * day), 3.0),
		"the later of recognised and practised wins")
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
