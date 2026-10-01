extends SceneTree

const MotionCapture := preload("res://scripts/logic/senses/learning/motion_capture.gd")
const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

class FakeV6:
	extends RefCounted
	var capability_calls := 0
	func plugin_version() -> String: return "ixmnn/6"
	func motion_training_capabilities() -> String:
		capability_calls += 1
		return JSON.stringify({"available": true})

class FakeV8:
	extends RefCounted
	signal motion_training_state(value: String)
	signal motion_training_ready(value: String)
	signal motion_training_error(value: String)
	var starts: Array = []
	var stops: Array = []
	var include_window_selection := true
	var window_policies: Array = ["default", "motion_onset"]
	func plugin_version() -> String: return "ixmnn/8"
	func motion_training_capabilities() -> String:
		var value := {"schema_version": 1, "provider": "android_sensor_manager",
			"window_policies": window_policies.duplicate(),
			"available": true, "reason_code": "", "schema_id": "motion.temporal.v1",
			"tensor": {"dtype": "float32_le", "shape": [9, 100, 1], "layout": "CT1",
				"sample_count": 100, "target_hz": 50,
				"channels": ["linear_accel_x", "linear_accel_y", "linear_accel_z",
					"gyro_x", "gyro_y", "gyro_z", "gravity_unit_x", "gravity_unit_y", "gravity_unit_z"]}}
		if include_window_selection:
			value["window_selection"] = {"policy_id": "max-motion-energy-v1", "label_independent": true}
		return JSON.stringify(value)
	func motion_training_start(value: String) -> String:
		var request: Dictionary = JSON.parse_string(value)
		starts.append(request)
		return JSON.stringify({"ok": true, "session_id": request["session_id"],
			"trial_id": request["trial_id"]})
	func motion_training_stop(session_id: String, reason: String) -> String:
		stops.append({"session_id": session_id, "reason": reason})
		return JSON.stringify({"ok": true, "session_id": session_id, "state": "stopped",
			"reason": reason})

var _failures := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")


func _run() -> void:
	_test_version_gate()
	_test_foreground_lifecycle_and_stale_callbacks()
	_test_window_selection_provenance()
	_test_window_policy_validation_and_fallback()
	_check(MotionCapture.json_integer(JSON.parse_string("1234567890")),
		"JSON integer-form timestamp is accepted after numeric round-trip")
	_check(not MotionCapture.json_integer(1.5), "fractional JSON timestamp is rejected")
	quit(0 if _failures == 0 else 1)


func _test_version_gate() -> void:
	var plugin := FakeV6.new()
	var capture := MotionCapture.new(plugin)
	capture.set_consent_resolver_for_test(func() -> bool: return true)
	root.add_child(capture)
	var capabilities: Dictionary = capture.learning_capabilities()
	_check(not bool(capabilities.get("available", true)), "ixmnn/6 is unavailable for motion capture")
	_check(String(capabilities.get("reason_code", "")) == "capture_plugin_version_missing",
		"version gate reports the exact missing capture surface")
	_check(plugin.capability_calls == 0, "adapter never calls absent capture methods on ixmnn/6")
	root.remove_child(capture)
	capture.free()
	var stale_v8 := FakeV8.new()
	stale_v8.include_window_selection = false
	capture = MotionCapture.new(stale_v8)
	capture.set_consent_resolver_for_test(func() -> bool: return true)
	root.add_child(capture)
	capabilities = capture.learning_capabilities()
	_check(not bool(capabilities.get("available", true))
		and String(capabilities.get("reason_code", "")) == "invalid_capture_contract",
		"ixmnn/8 without label-independent active-window provenance is unavailable")
	root.remove_child(capture)
	capture.free()


func _test_foreground_lifecycle_and_stale_callbacks() -> void:
	var plugin := FakeV8.new()
	var capture := MotionCapture.new(plugin)
	capture.set_consent_resolver_for_test(func() -> bool: return true)
	root.add_child(capture)
	var request := _request("session-1", "trial-1")
	var started: Dictionary = capture.begin_trial(request)
	_check(bool(started.get("ok", false)) and capture.snapshot()["state"] == "capturing",
		"explicit consented foreground trial starts through ixmnn/8")
	plugin.motion_training_error.emit(JSON.stringify({"session_id": "old-session", "trial_id": "old-trial",
		"code": "old_error", "message": "stale"}))
	_check(bool(capture.snapshot()["active"]), "stale native error cannot terminate the current trial")
	plugin.motion_training_ready.emit(JSON.stringify({"session_id": "old-session", "trial_id": "old-trial"}))
	_check(bool(capture.snapshot()["active"]), "stale native ready callback cannot consume the current trial")
	capture.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(not bool(capture.snapshot()["active"]), "application pause stops foreground capture")
	_check(String((plugin.stops.back() as Dictionary)["reason"]) == "application_paused",
		"pause reason reaches native ownership boundary")

	var second := capture.begin_trial(_request("session-1", "trial-2"))
	_check(bool(second.get("ok", false)), "a new trial can start after acknowledged interruption")
	plugin.motion_training_state.emit(JSON.stringify({"session_id": "session-1", "trial_id": "trial-1",
		"state": "stopped", "reason": "late"}))
	_check(bool(capture.snapshot()["active"]), "stale state with reused session id cannot stop a new trial")
	capture.on_body_consent_changed(false)
	_check(not bool(capture.snapshot()["active"]), "body-consent revocation stops capture")
	_check(String((plugin.stops.back() as Dictionary)["reason"]) == "consent_revoked",
		"consent-revoke reason reaches native ownership boundary")
	capture.begin_trial(_request("session-finalizing", "trial-finalizing"))
	var wrong_release: Dictionary = capture.abandon_trial("session-finalizing", "trial-stale",
		"capture_completion_timeout")
	_check(not bool(wrong_release.get("ok", true)) and bool(capture.snapshot()["active"]),
		"completion timeout cannot release another trial identity")
	var stop_count := plugin.stops.size()
	var released: Dictionary = capture.abandon_trial("session-finalizing", "trial-finalizing",
		"capture_completion_timeout")
	_check(bool(released.get("released", false)) and not bool(capture.snapshot()["active"])
		and plugin.stops.size() == stop_count,
		"completion timeout releases local ownership without stopping a later native session")
	root.remove_child(capture)
	capture.free()


func _test_window_selection_provenance() -> void:
	var plugin := FakeV8.new()
	var capture := MotionCapture.new(plugin)
	capture.set_consent_resolver_for_test(func() -> bool: return true)
	root.add_child(capture)
	var evidence_received: Array = []
	capture.evidence_ready.connect(func(evidence: Dictionary): evidence_received.append(evidence.duplicate(true)))
	var request := _request("session-window", "trial-window")
	capture.begin_trial(request)
	var tensor_path := "res://scratch/motion-window-selection.f32"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(tensor_path.get_base_dir()))
	var tensor_file := FileAccess.open(tensor_path, FileAccess.WRITE)
	for index in 900: tensor_file.store_float(float(index % 13) / 10.0)
	tensor_file.close()
	var metadata := {"session_id": request["session_id"], "trial_id": request["trial_id"],
		"skill_id": request["skill_id"], "recording_group_id": request["recording_group_id"],
		"schema_id": "motion.temporal.v1", "placement_id": request["placement_id"],
		"calibration_id": request["calibration_id"], "tensor_path": tensor_path,
		"tensor_sha256": FileAccess.get_sha256(tensor_path), "tensor_bytes": 3600,
		"unit_fixture": false, "start_elapsed_ns": 1020000000, "end_elapsed_ns": 3000000000,
		"capture_quality": {"status": "valid", "score": 0.9, "flags": []},
		"tensor": MotionCapture.feature_manifest(),
		"window_selection": {"policy_id": "max-motion-energy-v1",
			"observation_start_elapsed_ns": 0, "observation_end_elapsed_ns": 3500000000,
			"selected_start_elapsed_ns": 1020000000, "selected_end_elapsed_ns": 3000000000,
			"candidate_count": 77, "activity": {"score": 2.4,
				"linear_accel_std_norm": 0.7, "gyro_std_norm": 1.2,
				"gravity_path_radians": 0.5}}}
	plugin.motion_training_ready.emit(JSON.stringify(metadata))
	_check(evidence_received.size() == 1
		and String((evidence_received[0]["window_selection"] as Dictionary).get("policy_id", "")) \
			== "max-motion-energy-v1",
		"validated label-independent active-window provenance is retained on evidence")
	capture.begin_trial(_request("session-bad-window", "trial-bad-window"))
	metadata["session_id"] = "session-bad-window"
	metadata["trial_id"] = "trial-bad-window"
	metadata["recording_group_id"] = "group-trial-bad-window"
	(metadata["window_selection"] as Dictionary)["selected_end_elapsed_ns"] = 4000000000
	plugin.motion_training_ready.emit(JSON.stringify(metadata))
	_check(evidence_received.size() == 1 and String(capture.snapshot()["state"]) == "failed",
		"out-of-observation active-window provenance fails closed")
	capture.begin_trial(_request("session-time-mismatch", "trial-time-mismatch"))
	metadata["session_id"] = "session-time-mismatch"
	metadata["trial_id"] = "trial-time-mismatch"
	metadata["recording_group_id"] = "group-trial-time-mismatch"
	(metadata["window_selection"] as Dictionary)["selected_end_elapsed_ns"] = 3000000000
	metadata["end_elapsed_ns"] = 2990000000
	plugin.motion_training_ready.emit(JSON.stringify(metadata))
	_check(evidence_received.size() == 1 and String(capture.snapshot()["state"]) == "failed",
		"top-level tensor span must match selected-window provenance exactly")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tensor_path))
	root.remove_child(capture)
	capture.free()


func _test_window_policy_validation_and_fallback() -> void:
	var plugin := FakeV8.new()
	var capture := MotionCapture.new(plugin)
	capture.set_consent_resolver_for_test(func() -> bool: return true)
	root.add_child(capture)
	var live_states: Array = []
	capture.window_state_changed.connect(func(update: Dictionary): live_states.append(update.duplicate(true)))

	_check(capture.supports_window_policy("motion_onset"),
		"advertised window_policies capability enables the onset source")
	var unknown := _request("session-policy", "trial-policy")
	unknown["window_policy"] = "sliding_blocks"
	var rejected: Dictionary = capture.begin_trial(unknown)
	_check(not bool(rejected.get("ok", true))
		and String((rejected["error"] as Dictionary)["code"]) == "invalid_window_policy",
		"an unknown window_policy is rejected instead of silently falling back")

	var labelled := _request("session-policy", "trial-policy")
	labelled["window_policy"] = "motion_onset"
	rejected = capture.begin_trial(labelled)
	_check(not bool(rejected.get("ok", true))
		and String((rejected["error"] as Dictionary)["code"]) == "window_policy_requires_unlabeled_live",
		"motion_onset with a human label is refused")

	var watching := _request("session-watch", "trial-watch")
	watching["window_policy"] = "motion_onset"
	watching["label_provenance"] = "unlabeled_perform"
	var started: Dictionary = capture.begin_trial(watching)
	_check(bool(started.get("ok", false))
		and String((plugin.starts.back() as Dictionary).get("window_policy", "")) == "motion_onset",
		"an unlabeled live watch passes window_policy through to native")
	plugin.motion_training_state.emit(JSON.stringify({"session_id": "session-watch",
		"trial_id": "trial-watch", "state": "armed", "window_policy": "motion_onset"}))
	plugin.motion_training_state.emit(JSON.stringify({"session_id": "session-watch",
		"trial_id": "trial-watch", "state": "onset", "window_policy": "motion_onset"}))
	_check(live_states.size() == 2 and String(live_states[1]["state"]) == "onset"
		and bool(capture.snapshot()["active"]),
		"armed/onset liveness surfaces without ending the trial")
	capture.stop("stopped")

	# An older plugin that does not advertise the policy must make callers fall back.
	plugin.window_policies = ["default"]
	_check(not capture.supports_window_policy("motion_onset"),
		"a plugin without the capability reports the onset source as unavailable")
	var fallback := _request("session-old", "trial-old")
	fallback["window_policy"] = "motion_onset"
	fallback["label_provenance"] = "unlabeled_perform"
	rejected = capture.begin_trial(fallback)
	_check(not bool(rejected.get("ok", true))
		and String((rejected["error"] as Dictionary)["code"]) == "window_policy_unsupported",
		"motion_onset fails closed on an older plugin so the caller uses fixed blocks")
	var legacy: Dictionary = capture.begin_trial(_request("session-old", "trial-old"))
	_check(bool(legacy.get("ok", false)),
		"the default policy still starts on a plugin without the onset capability")
	capture.stop("stopped")
	root.remove_child(capture)
	capture.free()


func _request(session_id: String, trial_id: String) -> Dictionary:
	return {"session_id": session_id, "trial_id": trial_id, "skill_id": "lean-1",
		"recording_group_id": "group-%s" % trial_id, "label": "lean",
		"label_provenance": "human_confirmed", "provenance": "live",
		"placement_id": "chest-1", "calibration_id": "calibration-1",
		"feature_manifest_hash": Contracts.snapshot_hash({"schema": "motion.temporal.v1"}),
		"model_revision_id": "baseline-1"}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
