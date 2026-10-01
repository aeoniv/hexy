extends SceneTree

## max_obs_age_s drop, future ts drop, out-of-order drop, cross-session
## windows dropped.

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


func _initialize() -> void:
	print("\n--- TEST WATCHER STALE ---")
	skill = _load_skill()
	_test_stale_batch_fixture()
	_test_cross_session_dropped()
	_test_stale_flood_expires_candidate()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER STALE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER STALE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_stale_batch_fixture() -> void:
	print("\n[ stale / future / out-of-order windows are dropped and counted, nothing finishes ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_stale_batch.json")
	var m := WatcherMachine.new(skill, fx["session_id"], "mic_fixture")
	var finishes := 0
	# Drive with a fixed "now" (12.0) so a t=100.0 window reads as future and
	# a t=30.0 window (older than max_obs_age_s=5.0 behind now) reads stale.
	var now_mono := 12.0
	for obs in (fx["observations"] as Array):
		for o in m.step(obs, now_mono):
			var d: Dictionary = o
			if String(d.get("type", "")) == "event" and String(d.get("event", {}).get("state", "")) == "finished":
				finishes += 1
	check(finishes == 0, "no finish comes out of a batch of stale/future/out-of-order windows")
	var counters := m.counters()
	# Fixed now_mono=12.0 against windows at t=[0.0, 1.0, 30.0, 2.0, 100.0],
	# max_obs_age_s=5.0: t=0.0/1.0/2.0 are stale (12-t>5), t=30.0/100.0 are
	# future (t>12); none are out-of-order because none of them ever pass the
	# usable() check that would advance _last_ts.
	check(int(counters.get("stale", 0)) == 3, "exactly 3 stale windows (got %s)" % counters.get("stale", 0))
	check(int(counters.get("future", 0)) == 2, "exactly 2 future windows (got %s)" % counters.get("future", 0))
	check(int(counters.get("out_of_order", 0)) == 0, "no out-of-order windows in this batch (got %s)" % counters.get("out_of_order", 0))
	var dropped_any := int(counters.get("stale", 0)) + int(counters.get("future", 0)) + int(counters.get("out_of_order", 0))
	check(dropped_any == 5, "every window in the batch was dropped and counted (counters: %s)" % counters)


func _test_cross_session_dropped() -> void:
	print("\n[ cross-session windows are dropped ]")
	var m := WatcherMachine.new(skill, "s_current", "mic_fixture")
	var foreign := WatcherContracts.observation("o1", "s_other", "mic_fixture", 1.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.8, 0.6, 0.3, 0.2]), 1.0, false)
	var out := m.step(foreign, 1.0)
	check(out.size() == 1 and String(out[0].get("reason", "")).begins_with("invalid"),
		"a window from a different session is dropped as invalid (got %s)" % out)
	check(m.state() == "idle", "the machine never left idle on a foreign-session window")


func _test_stale_flood_expires_candidate() -> void:
	print("\n[ a flood of stale windows expires a candidate through step() itself, not just tick() ]")
	var m := WatcherMachine.new(skill, "s_flood", "mic_fixture")
	for t in [0.0, 1.0, 2.0, 3.0]:
		var obs := WatcherContracts.observation("o%d" % int(t), "s_flood", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		m.step(obs, t)
	var fin := WatcherContracts.observation("o4", "s_flood", "mic_fixture", 4.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	m.step(fin, 4.0)
	check(m.state() == "candidate", "a lone finished window opens a candidate")
	var expiry: float = 4.0 + float(skill["candidate_ttl_s"])
	var expired_seen := false
	# Flood with old (stale relative to a rising now_mono), never-usable
	# windows well past the candidate's expiry -- no window here is ever
	# usable enough to reach the "finished"/"unknown" scoring path.
	for step_i in 10:
		var now_mono: float = expiry + 1.0 + float(step_i)
		var stale_obs := WatcherContracts.observation("stale%d" % step_i, "s_flood", "mic_fixture", 0.0,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		for o in m.step(stale_obs, now_mono):
			if String(o.get("type", "")) == "event" and String(o.get("event", {}).get("state", "")) == "expired":
				expired_seen = true
	check(expired_seen, "the candidate expires from within step()'s drop path, without ever calling tick()")
	check(m.state() == "idle", "the machine falls back to idle once the candidate expires")
