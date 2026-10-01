extends SceneTree

## Repeated chimes in one run -> one event; a second legitimate cycle after a
## new running phase -> a second event (no blanket cooldown loss).

var failures: int = 0
var skill: Dictionary


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _load_skill() -> Dictionary:
	var f := FileAccess.open("res://tests/senses/fixtures/watcher/skill_washer_r1.json", FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed


func _run(fixture_path: String) -> Array:
	var fx: Dictionary = WatcherFixtureSource.load(fixture_path)
	var machine := WatcherMachine.new(skill, fx["session_id"], "mic_fixture")
	var all: Array = []
	for obs in (fx["observations"] as Array):
		all.append_array(machine.step(obs, float((obs as Dictionary)["ts_mono"])))
	return all


func _finishes(outcomes: Array) -> Array:
	var out: Array = []
	for o in outcomes:
		var d: Dictionary = o
		if String(d.get("type", "")) == "event" and String(d.get("event", {}).get("state", "")) == "finished":
			out.append(d["event"])
	return out


func _initialize() -> void:
	print("\n--- TEST WATCHER DEDUPE ---")
	skill = _load_skill()
	_test_repeat_chimes_one_event()
	_test_two_cycles_two_events()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER DEDUPE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER DEDUPE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_repeat_chimes_one_event() -> void:
	print("\n[ repeated finished chimes in one run -> exactly one event ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_repeat_chimes.json")
	var finishes := _finishes(outcomes)
	check(finishes.size() == 1, "one event, not one per chime (got %d)" % finishes.size())


func _test_two_cycles_two_events() -> void:
	print("\n[ a genuine new running phase after dedupe_rearm_s -> a second event ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_two_cycles.json")
	var finishes := _finishes(outcomes)
	check(finishes.size() == 2, "two real cycles, two events, no blanket cooldown loss (got %d)" % finishes.size())
	if finishes.size() == 2:
		check(float(finishes[0]["state_ts_mono"]) < float(finishes[1]["state_ts_mono"]),
			"the two events are time-ordered")
