extends SceneTree

## Fixture receipt provenance=fixture; request != success; screen/radio ->
## failed door_noop; broker holds speaker -> failed speaker_contention; no
## receipt ever executed without perform true; no peer fields (Receipt v2
## carries none, and this asserts none creep in).

## PORT (s3 senses, s3 mesh): the live dispatch shapes its Act with HexyMsg
## (mesh), handed to WatcherOutput.msg_schema by the shell -- wired first --
## and _test_haptic_accepted_by_real_hexy_acts performs it on the real HexyActs
## (scripts/logic/mesh/acts.gd). Those two checks are the ledger part
## tests/test_watcher_output_acts.gd. With no schema handed in a live dispatch
## refuses as refused:no_schema before perform() is ever asked.

const HandIns = preload("res://scripts/integration/hand_ins.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	HandIns.wire()
	print("\n--- TEST WATCHER OUTPUT ---")
	_test_fixture_provenance()
	_test_request_is_not_success()
	_test_screen_radio_noop()
	_test_broker_contention()
	_test_no_receipt_executed_without_perform_true()
	_test_no_peer_fields()
	_test_no_sink_refused()
	_test_live_with_null_acts_fails()
	_test_haptic_accepted_by_real_hexy_acts()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER OUTPUT TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER OUTPUT TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_fixture_provenance() -> void:
	print("\n[ fixture receipt provenance=fixture ]")
	var output := WatcherOutput.new("fixture", null, func(_r): return true, "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["provenance"] == "fixture", "provenance is fixture")
	check(r["status"] == "executed", "an accepting fixture sink executes")


func _test_request_is_not_success() -> void:
	print("\n[ requesting is never itself success ]")
	var output := WatcherOutput.new("fixture", null, func(_r): return false, "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["status"] == "failed", "a fixture sink that refuses fails, not executes")
	check(WatcherContracts.validate("receipt", r) == "", "the failed receipt still validates (has a reason)")


func _test_screen_radio_noop() -> void:
	print("\n[ screen/radio always door_noop ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)
	var r1 := output.request("e1", "screen", 1.0, true)
	check(r1["status"] == "failed" and r1["reason"] == "door_noop", "screen is a no-op")
	var r2 := output.request("e2", "radio", 1.0, true)
	check(r2["status"] == "failed" and r2["reason"] == "door_noop", "radio is a no-op")


class _FakeBroker:
	func holder(door: String) -> String:
		return "someone_else" if door == "speaker" else ""


class _FakeActs:
	var last_refusal := ""
	func perform(_msg: Dictionary) -> bool:
		return false


func _test_broker_contention() -> void:
	print("\n[ a held speaker -> failed speaker_contention ]")
	var acts := _FakeActs.new()
	var broker := _FakeBroker.new()
	var output := WatcherOutput.new("live", acts, Callable(), "s1", broker)
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["status"] == "failed" and r["reason"] == "speaker_contention",
		"a broker-held speaker fails as contention (got %s)" % r)


func _test_no_receipt_executed_without_perform_true() -> void:
	print("\n[ no receipt is ever executed without perform() true ]")
	var acts := _FakeActs.new()  # perform() always false
	var output := WatcherOutput.new("live", acts, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "haptic", 1.0, true)
	check(r["status"] != "executed", "perform()==false never yields executed (got %s)" % r["status"])


func _test_no_peer_fields() -> void:
	print("\n[ a receipt carries no peer state ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	for k in ["peer", "peer_id", "ack", "acked_by", "delivered_to"]:
		check(not r.has(k), "receipt has no '%s' field" % k)
	check(WatcherContracts.validate("receipt", r) == "", "and it still validates as a plain local Receipt")


func _test_no_sink_refused() -> void:
	print("\n[ no acts and no sink -> refused, never a silent executed ]")
	var output := WatcherOutput.new("fixture", null, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["status"] == "failed" and r["reason"] == "refused:no_sink",
		"no sink at all fails as refused:no_sink (got %s)" % r)


func _test_live_with_null_acts_fails() -> void:
	print("\n[ live provenance with null acts -> failed, not a fixture-shaped success ]")
	var output := WatcherOutput.new("live", null, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "speaker", 1.0, true)
	check(r["status"] == "failed" and r["reason"] == "refused:no_sink",
		"live provenance with no HexyActs fails, not executes (got %s)" % r)


## Uses the real HexyActs class (scripts/core/acts.gd), not a fake, so this
## catches drift between what WatcherOutput sends and what HexyActs._buzz
## actually accepts. _buzz refuses `value == null` ("a haptic act with no
## duration") since int(null) clamps to 0ms; WatcherOutput must supply a
## bounded, nonzero, validated haptic value instead.
func _test_haptic_accepted_by_real_hexy_acts() -> void:
	print("\n[ a live haptic act is accepted by the real HexyActs._buzz, not just a fake ]")
	var acts := HexyActs.new()
	var output := WatcherOutput.new("live", acts, Callable(), "s1")
	output.arm(true)
	var r := output.request("e1", "haptic", 1.0, true)
	check(r["status"] == "executed",
		"HexyActs.perform() accepts the watcher's haptic message (got status=%s reason=%s, last_refusal=%s)" %
		[r["status"], r.get("reason", ""), acts.last_refusal])
	check(acts.buzzes == 1, "HexyActs recorded exactly one buzz")
	check(acts.refused == 0, "HexyActs recorded no refusal")
	acts.free()
