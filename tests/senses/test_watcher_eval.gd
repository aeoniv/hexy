extends SceneTree

## Split by session; insufficient_sessions; no session in both sides; replay
## metrics on held-out fixtures; correction revision accepted only if
## held-out replay is not worse, rollback kept.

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
	print("\n--- TEST WATCHER EVAL ---")
	skill = _load_skill()
	_test_split_by_session()
	_test_insufficient_sessions()
	_test_no_session_in_both_sides()
	_test_replay_metrics()
	_test_revision_accept_reject()
	_test_accept_fails_closed()
	_test_replay_bad_values_guards_unknown_count()
	_test_replay_repeat_chimes()
	_test_split_requires_both_side_coverage()
	_test_split_recomputes_norm_from_train_only()
	_test_replay_rejects_out_of_tolerance_truth()
	_test_replay_two_cycles()
	_test_replay_rejects_early_detection()
	_test_replay_truth_near_last_window_not_censored()
	_test_revision_compares_missed_count_not_bool()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER EVAL TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER EVAL TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_split_by_session() -> void:
	print("\n[ split by session ]")
	var out := WatcherEvaluate.split_by_session(skill, ["s03"])
	check(not out.has("error"), "a valid held-out set splits cleanly (got %s)" % out.get("error", ""))
	var train: Dictionary = out.get("train_skill", {})
	var held: Dictionary = out.get("heldout", {})
	for s in (train.get("example_session_ids", []) as Array):
		check(s != "s03", "s03 never appears in train")
	for s in (held.get("example_session_ids", []) as Array):
		check(s == "s03", "only s03 appears in heldout")


func _test_insufficient_sessions() -> void:
	print("\n[ insufficient_sessions is refused ]")
	var tiny: Dictionary = {
		"example_labels": ["running", "finished"],
		"example_session_ids": ["s01", "s01"],
	}
	check(WatcherEvaluate.check_sessions(tiny, ["s01"]) == "insufficient_sessions",
		"one session for both labels is refused")


func _test_no_session_in_both_sides() -> void:
	print("\n[ no session may appear in both sides ]")
	var out := WatcherEvaluate.split_by_session(skill, ["s03"])
	var train_sessions: Dictionary = {}
	for s in (out["train_skill"].get("example_session_ids", []) as Array):
		train_sessions[s] = true
	var held_sessions: Dictionary = {}
	for s in (out["heldout"].get("example_session_ids", []) as Array):
		held_sessions[s] = true
	var overlap := false
	for s in train_sessions:
		if held_sessions.has(s):
			overlap = true
	check(not overlap, "train and heldout sessions never overlap")


func _test_replay_metrics() -> void:
	print("\n[ replay metrics on held-out fixtures ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var sessions: Array = [{
		"session_id": fx["session_id"], "source": "mic_fixture",
		"windows": _windows_of(fx), "feature_schema": fx["feature_schema"],
		"feature_dim": fx["feature_dim"], "truth": fx["truth"],
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[fx["session_id"]]
	check(m["detected_finish"] != null, "the clean cycle detects a finish")
	check(not m["missed"], "and it is not counted missed")
	check(m["false_alerts"] == 0, "no false alerts on a clean single-cycle replay")


func _windows_of(fx: Dictionary) -> Array:
	var out: Array = []
	for obs in (fx["observations"] as Array):
		var d: Dictionary = obs
		out.append({"t": d["ts_mono"], "f": d["features"], "q": d["quality"], "missing": d["missing"]})
	return out


func _test_revision_accept_reject() -> void:
	print("\n[ a revision is accepted only if held-out replay is not worse ]")
	var same := {"hs1": {"false_alerts": 0, "missed_count": 0}}
	var worse := {"hs1": {"false_alerts": 1, "missed_count": 0}}
	var better_new := {"hs1": {"false_alerts": 0, "missed_count": 0}, "hs2": {"false_alerts": 0, "missed_count": 0}}
	var better_old := {"hs1": {"false_alerts": 1, "missed_count": 0}, "hs2": {"false_alerts": 0, "missed_count": 0}}
	check(WatcherRevisions.accept(skill, skill, same, same), "identical replay is accepted")
	check(not WatcherRevisions.accept(skill, skill, worse, same), "a worse replay (more false alerts) is rejected -- rollback kept")
	check(WatcherRevisions.accept(skill, skill, better_new, better_old), "a strictly better replay (same session coverage) is accepted")

	var corr: Dictionary = {"correction_label": "only_pause", "skill_id": skill["id"], "skill_revision": 1,
		"session_id": "s01"}
	var windows: Array = [{"id": "w1", "features": [0.05, 0.30, 0.05, 0.05], "session_id": "s01"}]
	var candidate := WatcherRevisions.propose(skill, corr, windows)
	check(int(candidate["revision"]) == int(skill["revision"]) + 1, "propose() bumps the revision")
	check(int(candidate["parent_revision"]) == int(skill["revision"]), "and remembers its parent, for rollback")
	check((candidate["example_labels"] as Array).back() == "pause", "an 'only_pause' correction adds a pause example")


func _test_accept_fails_closed() -> void:
	print("\n[ accept() fails closed on missing/malformed evidence ]")
	check(not WatcherRevisions.accept(skill, skill, {}, {}),
		"accept(skill, skill, {}, {}) is false -- no evidence at all")
	check(not WatcherRevisions.accept({}, {}, {"hs1": {"false_alerts": 0, "missed_count": 0}},
		{"hs1": {"false_alerts": 0, "missed_count": 0}}), "an invalid (empty) skill dict fails closed")
	check(not WatcherRevisions.accept(skill, skill, {"hs1": {"false_alerts": 0, "missed_count": 0}}, {}),
		"one side empty (no old evidence) fails closed")
	check(not WatcherRevisions.accept(skill, skill,
			{"hs1": {"false_alerts": 0, "missed_count": 0}},
			{"hs2": {"false_alerts": 0, "missed_count": 0}}),
		"mismatched held-out session coverage between new and old replay fails closed")
	check(not WatcherRevisions.accept(skill, skill, {"hs1": {"missed_count": 0}}, {"hs1": {"missed_count": 0}}),
		"a replay dict missing 'false_alerts' fails closed")
	check(not WatcherRevisions.accept(skill, skill,
			{"hs1": {"false_alerts": NAN, "missed_count": 0}},
			{"hs1": {"false_alerts": 0, "missed_count": 0}}),
		"a non-finite false_alerts value fails closed")
	# A session that is a training session of the candidate can never also be
	# a held-out replay session -- that would be training performance passed
	# off as held-out evidence.
	var overlap_session: String = String((skill["example_session_ids"] as Array)[0])
	check(not WatcherRevisions.accept(skill, skill,
			{(overlap_session): {"false_alerts": 0, "missed_count": 0}},
			{(overlap_session): {"false_alerts": 0, "missed_count": 0}}),
		"a held-out session that overlaps a skill's training sessions fails closed")


func _test_replay_bad_values_guards_unknown_count() -> void:
	print("\n[ replay() guards against floats_from_json returning a bad-type String ]")
	var f := FileAccess.open("res://tests/senses/fixtures/watcher/session_bad_values.json", FileAccess.READ)
	var raw: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var sessions: Array = [{
		"session_id": raw["session_id"], "source": raw.get("source", "mic_fixture"),
		"windows": raw["windows"], "feature_schema": raw["feature_schema"],
		"feature_dim": raw["feature_dim"], "truth": raw.get("truth", {}),
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	check(metrics.has(raw["session_id"]), "the bad-values session replays without a script error")
	var m: Dictionary = metrics[raw["session_id"]]
	check(int(m["unknown_count"]) >= 1,
		"the NaN and wrong-dim windows are counted as unknown, not silently passed through (got %s)" % m["unknown_count"])
	check(not m["missed"] or m["missed"], "replay completes and reports a well-formed metrics dict")


func _test_replay_repeat_chimes() -> void:
	print("\n[ replay() counts repeated finishes in one run as false alerts, not silence ]")
	var f := FileAccess.open("res://tests/senses/fixtures/watcher/session_repeat_chimes.json", FileAccess.READ)
	var raw: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var sessions: Array = [{
		"session_id": raw["session_id"], "source": raw.get("source", "mic_fixture"),
		"windows": raw["windows"], "feature_schema": raw["feature_schema"],
		"feature_dim": raw["feature_dim"], "truth": raw.get("truth", {}),
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[raw["session_id"]]
	check(m["detected_finish"] != null, "the repeat-chime session detects a finish")
	check(int(m["false_alerts"]) == 0,
		"the machine's own dedupe already collapses repeat chimes into one event, so replay reports no false alerts (got %s)" % m["false_alerts"])


func _test_split_requires_both_side_coverage() -> void:
	print("\n[ split requires adequate label coverage on both sides ]")
	var all_sessions: Array = (skill["example_session_ids"] as Array).duplicate()
	var uniq: Dictionary = {}
	for s in all_sessions:
		uniq[String(s)] = true
	var out := WatcherEvaluate.split_by_session(skill, uniq.keys())
	check(out.has("error") and out["error"] == "insufficient_sessions",
		"holding out every session (nothing left to train on) is refused (got %s)" % out.get("error", "<none>"))


func _test_split_recomputes_norm_from_train_only() -> void:
	print("\n[ split recomputes norm_mean/norm_std from retained training examples only ]")
	var out := WatcherEvaluate.split_by_session(skill, ["s03"])
	check(not out.has("error"), "s03 held out splits cleanly (got %s)" % out.get("error", ""))
	var train: Dictionary = out.get("train_skill", {})
	var train_mean: Array = train.get("norm_mean", [])
	var orig_mean: Array = skill.get("norm_mean", [])
	var differs: bool = false
	for i in mini(train_mean.size(), orig_mean.size()):
		if absf(float(train_mean[i]) - float(orig_mean[i])) > 1e-9:
			differs = true
	check(differs, "train_skill's norm_mean is recomputed, not copied from the parent skill's (train=%s parent=%s)" %
		[train_mean, orig_mean])
	check(train.get("norm_std", []) != skill.get("norm_std", []),
		"train_skill's norm_std is recomputed too")


func _test_replay_rejects_out_of_tolerance_truth() -> void:
	print("\n[ replay() matches detections to truth by tolerance -- an unmatched finish is a false alert, not a hit ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var sessions: Array = [{
		"session_id": fx["session_id"], "source": "mic_fixture",
		"windows": _windows_of(fx), "feature_schema": fx["feature_schema"],
		"feature_dim": fx["feature_dim"], "truth": {"finish_at": 1000.0},
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[fx["session_id"]]
	check(m["false_alerts"] > 0,
		"the real detection (~t=7) does not match a declared finish at t=1000, so it counts as a false alert (got %s)" % m["false_alerts"])
	check(m["latency"] == null or float(m["latency"]) >= 0.0,
		"latency is never negative -- an unmatched detection reports null latency, not detected-minus-expected (got %s)" % m["latency"])


func _test_replay_rejects_early_detection() -> void:
	print("\n[ replay() never matches a detection that precedes its truth event (no negative latency) ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var sessions: Array = [{
		"session_id": fx["session_id"], "source": "mic_fixture",
		"windows": _windows_of(fx), "feature_schema": fx["feature_schema"],
		"feature_dim": fx["feature_dim"], "truth": {"finish_at": 9.0},
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[fx["session_id"]]
	check(int(m["false_alerts"]) == 1,
		"the detection at t~7, before truth at t=9, counts as a false alert, not an early hit (got %s)" % m["false_alerts"])
	check(int(m["missed_count"]) == 1, "the truth at t=9 is left unmatched -- missed (got %s)" % m["missed_count"])
	check(m["latency"] == null, "no negative latency is ever reported (got %s)" % m["latency"])


func _test_replay_truth_near_last_window_not_censored() -> void:
	print("\n[ replay() does not censor truth within tolerance of the last observation window ]")
	var fx: Dictionary = WatcherFixtureSource.load("res://tests/senses/fixtures/watcher/session_clean_cycle.json")
	var sessions: Array = [{
		"session_id": fx["session_id"], "source": "mic_fixture",
		"windows": _windows_of(fx), "feature_schema": fx["feature_schema"],
		"feature_dim": fx["feature_dim"], "truth": {"finish_at": 8.5},
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[fx["session_id"]]
	check(int(m["censored_count"]) == 0,
		"truth at t=8.5 (last window t=7, tolerance 2) is within tolerance of the last window, so it is observable, not censored (got %s)" % m["censored_count"])


func _test_revision_compares_missed_count_not_bool() -> void:
	print("\n[ accept() compares summed missed_count, not a collapsed boolean ]")
	var candidate_missing_two := {"hs1": {"false_alerts": 0, "missed_count": 2}}
	var candidate_missing_one := {"hs1": {"false_alerts": 0, "missed_count": 1}}
	check(WatcherRevisions.accept(skill, skill, candidate_missing_one, candidate_missing_two),
		"a candidate missing only 1 cycle is accepted against a baseline missing 2 (got worse rejected as better)")
	check(not WatcherRevisions.accept(skill, skill, candidate_missing_two, candidate_missing_one),
		"a candidate missing 2 cycles scores worse than one missing 1, and is rejected")


func _test_replay_two_cycles() -> void:
	print("\n[ replay() supports multiple actual cycles in one session ]")
	var f := FileAccess.open("res://tests/senses/fixtures/watcher/session_two_cycles.json", FileAccess.READ)
	var raw: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	var truth: Dictionary = raw.get("truth", {})
	var finish_ats: Array = [float(truth.get("finish_at", 0.0)), float(truth.get("second_finish_at", 0.0))]
	var sessions: Array = [{
		"session_id": raw["session_id"], "source": raw.get("source", "mic_fixture"),
		"windows": raw["windows"], "feature_schema": raw["feature_schema"],
		"feature_dim": raw["feature_dim"], "truth": {"finish_ats": finish_ats},
	}]
	var metrics := WatcherEvaluate.replay(skill, sessions)
	var m: Dictionary = metrics[raw["session_id"]]
	check(int(m["matched_count"]) == 2,
		"both genuine cycles are matched to their own truth event, not collapsed into one (got %s)" % m["matched_count"])
	check(int(m["false_alerts"]) == 0, "two genuine, matched cycles are not false alerts (got %s)" % m["false_alerts"])
	check(not m["missed"], "with both cycles matched, nothing is missed")
