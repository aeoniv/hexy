extends SceneTree

## Normalization, distance, score = 1/(1+d), reject_distance/threshold/margin
## -> unknown; quiet running still 'running' (silence != missing).

var failures: int = 0
var skill: Dictionary


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _load_skill() -> Dictionary:
	var d: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var f := FileAccess.open("res://tests/senses/fixtures/watcher/skill_washer_r1.json", FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed


func _initialize() -> void:
	print("\n--- TEST WATCHER DETECTOR ---")
	skill = _load_skill()
	_test_score_formula()
	_test_running_and_finished_classify()
	_test_reject_distance_and_threshold()
	_test_quiet_running_is_still_running()
	_test_usable_flags()
	_test_future_stale_checked_before_missing()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER DETECTOR TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER DETECTOR TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_score_formula() -> void:
	print("\n[ score = 1 / (1 + d) ]")
	check(is_equal_approx(WatcherFeatures.score(0.0), 1.0), "d=0 -> score 1")
	check(is_equal_approx(WatcherFeatures.score(1.0), 0.5), "d=1 -> score 0.5")
	check(WatcherFeatures.score(3.0) < WatcherFeatures.score(1.0), "score decreases with distance")


func _test_running_and_finished_classify() -> void:
	print("\n[ nearest-example classification ]")
	var running := WatcherDetector.classify(PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), skill)
	check(running["verdict"] == "running", "close-to-running-cluster -> running (got %s)" % running["verdict"])
	var finished := WatcherDetector.classify(PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), skill)
	check(finished["verdict"] == "finished", "close-to-finished-cluster -> finished (got %s)" % finished["verdict"])


func _test_reject_distance_and_threshold() -> void:
	print("\n[ reject_distance / threshold -> unknown ]")
	var far := WatcherDetector.classify(PackedFloat32Array([5.0, 5.0, 5.0, 5.0]), skill)
	check(far["verdict"] == "unknown", "far outlier -> unknown (got %s)" % far["verdict"])


func _test_quiet_running_is_still_running() -> void:
	print("\n[ silence != missing: quiet running still classifies as running ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_quiet_running.json")
	check(fx.get("error", "") == "", "quiet_running fixture loads")
	var obs: Dictionary = fx["observations"][0]
	check(obs["missing"] == false, "a quiet window is not flagged missing")
	var cls := WatcherDetector.classify(WatcherContracts.floats_from_json(obs["features"], 4), skill)
	check(cls["verdict"] == "running", "quiet but present energy still reads as running (got %s)" % cls["verdict"])


func _test_usable_flags() -> void:
	print("\n[ usable() ]")
	var obs := WatcherContracts.observation("o1", "s1", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.8, 0.6, 0.3, 0.2]), 1.0, false)
	check(WatcherDetector.usable(obs, skill, 2.0, "s1", null) == "", "a fresh in-session window is usable")
	check(WatcherDetector.usable(obs, skill, 2.0, "s2", null) == "invalid:session_mismatch",
		"a cross-session window is rejected")
	check(WatcherDetector.usable(obs, skill, 100.0, "s1", null) == "stale", "an old window is stale")
	var future := WatcherContracts.observation("o2", "s1", "mic_fixture", 10.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.8, 0.6, 0.3, 0.2]), 1.0, false)
	check(WatcherDetector.usable(future, skill, 2.0, "s1", null) == "future", "a future ts is rejected")
	check(WatcherDetector.usable(obs, skill, 2.0, "s1", 1.5) == "out_of_order",
		"a window not after last_ts is out of order")
	var missing := WatcherContracts.observation("o3", "s1", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0, true)
	check(WatcherDetector.usable(missing, skill, 2.0, "s1", null) == "missing", "a missing window is flagged")
	var low_q := WatcherContracts.observation("o4", "s1", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.8, 0.6, 0.3, 0.2]), 0.0, false)
	check(WatcherDetector.usable(low_q, skill, 2.0, "s1", null) == "low_quality",
		"a below-min_quality window is flagged")


func _test_future_stale_checked_before_missing() -> void:
	print("\n[ future/stale/out-of-order are checked before the missing flag ]")
	# A missing window with a bogus far-future ts_mono must not be accepted
	# as "missing" (which would poison _last_ts with 1e9) -- it must be
	# rejected as "future" first.
	var missing_future := WatcherContracts.observation("o1", "s1", "mic_fixture", 1e9,
		"watcher/features/band_energy/1", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0, true)
	check(WatcherDetector.usable(missing_future, skill, 2.0, "s1", null) == "future",
		"a missing window with ts far in the future reads as future, not missing")
	var missing_stale := WatcherContracts.observation("o2", "s1", "mic_fixture", -1000.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0, true)
	check(WatcherDetector.usable(missing_stale, skill, 2.0, "s1", null) == "stale",
		"a missing window with an ancient ts reads as stale, not missing")
	var missing_out_of_order := WatcherContracts.observation("o3", "s1", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0, true)
	check(WatcherDetector.usable(missing_out_of_order, skill, 2.0, "s1", 1.5) == "out_of_order",
		"a missing window not after last_ts reads as out_of_order, not missing")
	var missing_ok := WatcherContracts.observation("o4", "s1", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.0, 0.0, 0.0, 0.0]), 0.0, true)
	check(WatcherDetector.usable(missing_ok, skill, 2.0, "s1", null) == "missing",
		"a genuinely fresh, in-order missing window still reads as missing")
