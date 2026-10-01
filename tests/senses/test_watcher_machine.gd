extends SceneTree

## Clean cycle finishes; pause does not finish; transients -> unknown and
## hold reset; missing windows reset hold; gap policy; expiry via tick;
## deterministic replay (two runs identical).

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


## Drives every window of a fixture through a fresh machine; returns the
## flat list of {type,...} outcomes across the whole run.
func _run(fixture_path: String) -> Array:
	var fx: Dictionary = WatcherFixtureSource.load(fixture_path)
	var machine := WatcherMachine.new(skill, fx["session_id"], "mic_fixture")
	var all: Array = []
	for obs in (fx["observations"] as Array):
		var now_mono: float = float((obs as Dictionary)["ts_mono"])
		all.append_array(machine.step(obs, now_mono))
	return all


func _finished_events(outcomes: Array) -> Array:
	var out: Array = []
	for o in outcomes:
		var d: Dictionary = o
		if String(d.get("type", "")) == "event" and String(d.get("event", {}).get("state", "")) == "finished":
			out.append(d["event"])
	return out


func _initialize() -> void:
	print("\n--- TEST WATCHER MACHINE ---")
	skill = _load_skill()
	_test_clean_cycle_finishes()
	_test_pause_does_not_finish()
	_test_transients_hold_reset()
	_test_missing_resets_hold()
	_test_expiry_via_tick()
	_test_deterministic_replay()
	_test_hold_resets_across_dropped_window()
	_test_watcher_tick_drives_expiry()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER MACHINE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER MACHINE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_clean_cycle_finishes() -> void:
	print("\n[ clean cycle finishes ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var finishes := _finished_events(outcomes)
	check(finishes.size() == 1, "exactly one finish (got %d)" % finishes.size())
	if not finishes.is_empty():
		check(float(finishes[0]["state_ts_mono"]) == 7.0, "finished at t=7.0 (got %s)" % finishes[0]["state_ts_mono"])
	var requests: Array = outcomes.filter(func(o): return String(o.get("type", "")) == "request_action")
	check(requests.size() == 1, "one request_action follows the one finish")


func _test_pause_does_not_finish() -> void:
	print("\n[ a mid-run pause does not finish early, cycle still completes ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_pause_mid_cycle.json")
	var finishes := _finished_events(outcomes)
	check(finishes.size() == 1, "the pause delays but does not prevent the eventual finish (got %d)" % finishes.size())


func _test_transients_hold_reset() -> void:
	print("\n[ loud transients read as unknown and reset the hold ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_loud_transients.json")
	var finishes := _finished_events(outcomes)
	check(finishes.size() == 1, "a spurious transient mid-hold delays but the cycle still finishes (got %d)" % finishes.size())


func _test_missing_resets_hold() -> void:
	print("\n[ missing windows never count toward a hold ]")
	var outcomes := _run("res://tests/senses/fixtures/watcher/session_dropouts.json")
	var finishes := _finished_events(outcomes)
	check(finishes.size() == 1, "a dropout during the hold still allows the run to finish (got %d)" % finishes.size())


func _test_expiry_via_tick() -> void:
	print("\n[ expiry via tick, no input ]")
	var m := WatcherMachine.new(skill, "s_expiry", "mic_fixture")
	for t in [0.0, 1.0, 2.0, 3.0, 4.0]:
		var obs := WatcherContracts.observation("o%d" % int(t), "s_expiry", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		m.step(obs, t)
	var candidate_obs := WatcherContracts.observation("o5", "s_expiry", "mic_fixture", 5.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	m.step(candidate_obs, 5.0)
	check(m.state() == "candidate", "a lone finished window opens a candidate")
	var out := m.tick(5.0 + float(skill["candidate_ttl_s"]) + 1.0)
	check(m.state() == "idle", "an expired candidate falls back to idle")
	var expired := out.filter(func(o): return String(o.get("event", {}).get("state", "")) == "expired")
	check(not expired.is_empty(), "tick() emits the expired event")


func _test_hold_resets_across_dropped_window() -> void:
	print("\n[ hold progress resets across a dropped window mid-candidate ]")
	var m := WatcherMachine.new(skill, "s_hold_drop", "mic_fixture")
	for t in [0.0, 1.0, 2.0, 3.0]:
		var obs := WatcherContracts.observation("o%d" % int(t), "s_hold_drop", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		m.step(obs, t)
	var fin5 := WatcherContracts.observation("o5", "s_hold_drop", "mic_fixture", 5.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	m.step(fin5, 5.0)
	check(m.state() == "candidate", "a lone finished window opens a candidate")
	var fin6 := WatcherContracts.observation("o6", "s_hold_drop", "mic_fixture", 6.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	var out6 := m.step(fin6, 6.0)
	var finished6 := out6.filter(func(o): return String(o.get("event", {}).get("state", "")) == "finished")
	check(finished6.is_empty(), "one second of hold (min_finish_s=2.0) is not yet enough to finish")

	# A dropped (out-of-order) window mid-hold must reset progress, not let
	# the next finished window silently span the gap as if it held all along.
	var dropped := WatcherContracts.observation("o_drop", "s_hold_drop", "mic_fixture", 6.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	var drop_out := m.step(dropped, 6.0)
	check(drop_out.size() == 1 and String(drop_out[0].get("reason", "")) == "out_of_order",
		"the injected window is dropped as out_of_order (got %s)" % drop_out)
	check(m.state() == "candidate", "the candidate survives a dropped window")

	var fin7 := WatcherContracts.observation("o7", "s_hold_drop", "mic_fixture", 7.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	var out7 := m.step(fin7, 7.0)
	var finished7 := out7.filter(func(o): return String(o.get("event", {}).get("state", "")) == "finished")
	check(finished7.is_empty(),
		"the window right after the drop must not finish -- the dropped window reset hold, it did not span it")

	var fin8 := WatcherContracts.observation("o8", "s_hold_drop", "mic_fixture", 8.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	var out8 := m.step(fin8, 8.0)
	var finished8 := out8.filter(func(o): return String(o.get("event", {}).get("state", "")) == "finished")
	check(finished8.is_empty(), "still not enough consecutive hold after the reset (t=7,8 is only 1s)")

	var fin9 := WatcherContracts.observation("o9", "s_hold_drop", "mic_fixture", 9.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	var out9 := m.step(fin9, 9.0)
	var finished9 := out9.filter(func(o): return String(o.get("event", {}).get("state", "")) == "finished")
	check(finished9.size() == 1, "a fresh 2s hold after the reset (t=7..9) finishes (got %d)" % finished9.size())


func _test_watcher_tick_drives_expiry() -> void:
	print("\n[ HexyWatcher.tick() wires WatcherMachine.tick() and persists the expiry ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s_wtick")
	output.arm(true)
	var w := HexyWatcher.new(skill, "s_wtick", "mic_fixture", output, null)
	for t in [0.0, 1.0, 2.0, 3.0]:
		var obs := WatcherContracts.observation("o%d" % int(t), "s_wtick", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		w.ingest(obs, t, true)
	var fin := WatcherContracts.observation("o5", "s_wtick", "mic_fixture", 5.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	w.ingest(fin, 5.0, true)
	check(w.machine.state() == "candidate", "a lone finished window opens a candidate")
	var out := w.tick(5.0 + float(skill["candidate_ttl_s"]) + 1.0)
	check(w.machine.state() == "idle", "HexyWatcher.tick() drives the machine's own expiry")
	var expired := out.filter(func(o): return String(o.get("event", {}).get("state", "")) == "expired")
	check(not expired.is_empty(), "the expired event is reported through tick()'s outcomes")


func _test_deterministic_replay() -> void:
	print("\n[ deterministic replay: two runs, identical outputs ]")
	var a := _run("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var b := _run("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	check(JSON.stringify(a) == JSON.stringify(b), "the same fixture replays to byte-identical outcomes")
