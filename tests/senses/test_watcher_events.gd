extends SceneTree

## Event transition table incl. expiry; illegal transitions refused;
## correction links supersedes_id; terminal immutability.

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _new_candidate() -> Dictionary:
	return {
		"version": WatcherContracts.V_EVENT, "id": "e1", "skill_id": "sk1",
		"skill_revision": 1, "detector_version": WatcherDetector.VERSION,
		"source": "mic_fixture", "session_id": "s1", "kind": "finish_detected",
		"supersedes_id": null, "correction_label": null, "observation_ids": ["o1"],
		"score": 0.9, "created_ts_mono": 0.0, "expiry_ts_mono": 20.0,
		"state": "candidate", "state_ts_mono": 0.0, "reason": "",
	}


func _initialize() -> void:
	print("\n--- TEST WATCHER EVENTS ---")
	_test_legal_transitions()
	_test_illegal_transitions_refused()
	_test_expiry()
	_test_correction_links_supersedes()
	_test_terminal_immutability()
	_test_is_historical()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER EVENTS TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER EVENTS TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_legal_transitions() -> void:
	print("\n[ legal transitions ]")
	var ev := _new_candidate()
	check(WatcherEventRules.can_transition("candidate", "finished"), "candidate -> finished is legal")
	check(WatcherEventRules.can_transition("candidate", "rejected"), "candidate -> rejected is legal")
	check(WatcherEventRules.can_transition("candidate", "expired"), "candidate -> expired is legal")
	var done := WatcherEventRules.transition(ev, "finished", 5.0, "")
	check(not done.is_empty() and done["state"] == "finished", "transition() moves the record")
	check(done["state_ts_mono"] == 5.0, "state_ts_mono is the injected now_mono")


func _test_illegal_transitions_refused() -> void:
	print("\n[ illegal transitions refused ]")
	check(not WatcherEventRules.can_transition("finished", "candidate"), "finished is terminal")
	check(not WatcherEventRules.can_transition("candidate", "candidate"), "no self-loop")
	var ev := _new_candidate()
	ev["state"] = "finished"
	var out := WatcherEventRules.transition(ev, "expired", 5.0, "x")
	check(out.is_empty(), "transition() from a terminal state returns {}")


func _test_expiry() -> void:
	print("\n[ expiry ]")
	var ev := _new_candidate()
	var expired := WatcherEventRules.transition(ev, "expired", 21.0, "expiry")
	check(expired["state"] == "expired", "expiry is a legal candidate transition")
	check(expired["reason"] == "expiry", "reason is carried")


func _test_correction_links_supersedes() -> void:
	print("\n[ correction links supersedes_id ]")
	var prior := _new_candidate()
	prior["state"] = "finished"
	var corr := WatcherEventRules.correction(prior, "only_pause", "c1", 9.0)
	check(corr["kind"] == "correction", "kind is correction")
	check(corr["supersedes_id"] == "e1", "supersedes_id points at the prior event")
	check(corr["correction_label"] == "only_pause", "correction_label carried")
	check(corr["state"] == "recorded", "a correction lands as 'recorded'")
	check(WatcherContracts.validate("event", corr) == "", "the correction record validates")


func _test_terminal_immutability() -> void:
	print("\n[ terminal immutability ]")
	for term in ["finished", "rejected", "expired", "recorded"]:
		check(not WatcherEventRules.can_transition(term, "candidate"),
			"%s admits no further transition" % term)


func _test_is_historical() -> void:
	print("\n[ historical session ]")
	var ev := _new_candidate()
	check(not WatcherEventRules.is_historical(ev, "s1"), "same session is not historical")
	check(WatcherEventRules.is_historical(ev, "s2"), "a different session is historical")
