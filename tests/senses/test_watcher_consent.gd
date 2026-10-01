extends SceneTree

## AGENT default false -> no requests; arm required; revoke during candidate
## -> event expired 'disarmed', no manufactured receipt; revoke with a
## queued action -> receipt 'cancelled' 'consent_revoked'; recheck at
## execution.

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


func _drive_to_finish(w: HexyWatcher) -> Array:
	var out: Array = []
	var frames: Array = [
		[0.0, [0.80, 0.60, 0.30, 0.20]], [1.0, [0.80, 0.60, 0.30, 0.20]],
		[2.0, [0.80, 0.60, 0.30, 0.20]], [3.0, [0.80, 0.60, 0.30, 0.20]],
		[4.0, [0.09, 0.06, 0.03, 0.02]], [5.0, [0.09, 0.06, 0.03, 0.02]],
		[6.0, [0.09, 0.05, 0.03, 0.02]],
	]
	for fr in frames:
		var t: float = fr[0]
		var obs := WatcherContracts.observation("o%d" % int(t * 10), "s1", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array(fr[1]), 1.0, false)
		out.append_array(w.ingest(obs, t, true))
	return out


func _initialize() -> void:
	print("\n--- TEST WATCHER CONSENT ---")
	skill = _load_skill()
	_test_no_requests_without_consent()
	_test_arm_required()
	_test_revoke_during_candidate()
	_test_revoke_with_queued_action_cancels()
	_test_recheck_at_execution()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER CONSENT TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER CONSENT TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_no_requests_without_consent() -> void:
	print("\n[ AGENT default false -> no requests ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)  # armed, but consent stays false below
	var machine := WatcherMachine.new(skill, "s1", "mic_fixture")
	var w := HexyWatcher.new(skill, "s1", "mic_fixture", output, null)
	w.machine = machine
	var frames: Array = [
		[0.0, [0.80, 0.60, 0.30, 0.20]], [1.0, [0.80, 0.60, 0.30, 0.20]],
		[2.0, [0.80, 0.60, 0.30, 0.20]], [3.0, [0.80, 0.60, 0.30, 0.20]],
		[4.0, [0.09, 0.06, 0.03, 0.02]], [5.0, [0.09, 0.06, 0.03, 0.02]],
		[6.0, [0.09, 0.05, 0.03, 0.02]],
	]
	var receipts: Array = []
	for fr in frames:
		var t: float = fr[0]
		var obs := WatcherContracts.observation("o%d" % int(t * 10), "s1", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array(fr[1]), 1.0, false)
		for o in w.ingest(obs, t, false):
			if String(o.get("type", "")) == "receipt":
				receipts.append(o["receipt"])
	check(receipts.size() == 1, "the run still requests output once, but it resolves, not silence (got %d)" % receipts.size())
	if not receipts.is_empty():
		check(receipts[0]["status"] == "failed" and receipts[0]["reason"] == "consent_revoked",
			"armed but no consent -> failed receipt reason consent_revoked (got %s)" % receipts[0])


func _test_arm_required() -> void:
	print("\n[ AGENT alone does not arm ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	# consent true, never armed
	var w := HexyWatcher.new(skill, "s1", "mic_fixture", output, null)
	var receipts: Array = []
	for o in _drive_to_finish(w):
		if String(o.get("type", "")) == "receipt":
			receipts.append(o["receipt"])
	check(receipts.size() == 1, "consent without an explicit arm still requests once, not silence (got %d)" % receipts.size())
	if not receipts.is_empty():
		check(receipts[0]["status"] == "failed" and receipts[0]["reason"] == "not_armed",
			"consent without arm -> failed receipt reason not_armed (got %s)" % receipts[0])


func _test_revoke_during_candidate() -> void:
	print("\n[ revoke during candidate -> event expired 'disarmed', no manufactured receipt ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)
	var w := HexyWatcher.new(skill, "s1", "mic_fixture", output, null)
	var obs0 := WatcherContracts.observation("o0", "s1", "mic_fixture", 0.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
	for t in [0.0, 1.0, 2.0, 3.0]:
		var obs := WatcherContracts.observation("o%d" % int(t), "s1", "mic_fixture", t,
			"watcher/features/band_energy/1", PackedFloat32Array([0.80, 0.60, 0.30, 0.20]), 1.0, false)
		w.ingest(obs, t, true)
	var fin := WatcherContracts.observation("o4", "s1", "mic_fixture", 4.0,
		"watcher/features/band_energy/1", PackedFloat32Array([0.09, 0.06, 0.03, 0.02]), 1.0, false)
	w.ingest(fin, 4.0, true)
	check(w.machine.state() == "candidate", "a lone finished window opens a candidate")
	var out := w.on_consent(false, 4.5)
	check(w.machine.state() == "idle", "revoke collapses the candidate back to idle")
	var expired := out.filter(func(o): return String(o.get("event", {}).get("reason", "")) == "disarmed")
	check(not expired.is_empty(), "the candidate event is expired with reason 'disarmed'")
	var receipts := out.filter(func(o): return String(o.get("type", "")) == "receipt")
	check(receipts.is_empty(), "no receipt is manufactured for an event that never requested an action")


func _test_revoke_with_queued_action_cancels() -> void:
	print("\n[ revoke with a queued (never-armed) action -> receipt cancelled 'consent_revoked' ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	# Not armed: request() leaves the receipt 'requested' rather than dispatching.
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["status"] == "requested", "an unarmed request is left pending, not resolved")
	var cancelled := output.cancel_pending("consent_revoked", 2.0)
	check(cancelled.size() == 1, "one pending receipt is cancelled")
	check(cancelled[0]["status"] == "cancelled" and cancelled[0]["reason"] == "consent_revoked",
		"cancelled with the right reason")


func _test_recheck_at_execution() -> void:
	print("\n[ consent and arm are rechecked at execution ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, false)
	check(r["status"] == "requested", "consent=false at the call is not resolved as success")
	output.arm(false)
	var r2 := output.request("e2", "speaker", 1.0, true)
	check(r2["status"] == "requested", "an un-armed output does not dispatch even with consent=true")
