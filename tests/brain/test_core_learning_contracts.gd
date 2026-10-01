extends SceneTree

const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const Coordinator := preload("res://scripts/logic/brain/learning/coordinator.gd")
const StoreScript := preload("res://scripts/logic/brain/learning/store.gd")

class FakeCharacter:
	extends RefCounted
	var value: Dictionary
	func _init(state: Dictionary) -> void: value = state
	func get_fly_state() -> Dictionary: return value.duplicate(true)

class FakeOrganismStore:
	extends RefCounted
	var character: RefCounted
	func _init(state: Dictionary) -> void: character = FakeCharacter.new(state)
	func get_character() -> RefCounted: return character

class FakeLifecycleStore:
	extends RefCounted
	var saved: Array = []
	func reconcile_interrupted_candidates() -> Dictionary:
		return {"ok": true, "interrupted": 0, "failures": []}
	func save_candidate(candidate: Dictionary) -> Dictionary:
		saved.append(candidate.duplicate(true))
		return {"ok": true}

class FakeLifecycleBackend:
	extends RefCounted
	signal training_result(value: Dictionary)
	var cancelled: Array = []
	func learning_cancel(job_id: String) -> Dictionary:
		cancelled.append(job_id)
		return {"ok": true, "job_id": job_id}

var _failures := 0
var _hash := ""


func _initialize() -> void:
	_hash = Contracts.snapshot_hash({"schema": "ordered-motion", "channels": 9})
	_check(Contracts.valid_sha256(_hash), "canonical manifest hash is SHA-256")
	_check(Contracts.safe_id("trial-2026-09-17"), "ids containing digits are valid")
	var in_memory := {"ended_at_usec": 28062023984, "score": 0.25, "flags": [], "nested": {"count": 3}}
	var reloaded: Variant = JSON.parse_string(JSON.stringify(in_memory))
	_check(Contracts.snapshot_hash(in_memory) == Contracts.snapshot_hash(reloaded),
		"a record hashes the same before and after a JSON round-trip (ints become floats)")
	_check(Contracts.snapshot_hash({"v": 3}) != Contracts.snapshot_hash({"v": 3.5}),
		"non-integer floats still hash distinctly")
	var records := _records()
	var by_id: Dictionary = {}
	for row in records:
		by_id[row["evidence_id"]] = row
	var snapshot := {"version": Contracts.V_SNAPSHOT, "snapshot_id": "snapshot-1",
		"skill_id": "lean-1", "feature_manifest_hash": _hash,
		"model_manifest_hash": Contracts.snapshot_hash({"labels": ["lean", "turn"]}),
		"split": {"training": ["e-1"], "validation": ["e-2"], "test": ["e-3", "e-4"]}}
	_check(Contracts.validate_snapshot(snapshot, by_id, true) == "", "disjoint recording groups validate")
	var leaked := snapshot.duplicate(true)
	leaked["split"]["validation"] = ["e-1"]
	_check(Contracts.validate_snapshot(leaked, by_id, true) == "evidence_reused_across_splits",
		"evidence cannot cross splits")
	var group_leak_records: Dictionary = by_id.duplicate(true)
	group_leak_records["e-2"] = (by_id["e-2"] as Dictionary).duplicate(true)
	group_leak_records["e-2"]["recording_group_id"] = "group-1"
	_check(Contracts.validate_snapshot(snapshot, group_leak_records, true) == "recording_group_reused_across_splits",
		"cropped windows from one recording group cannot cross splits")
	var fixture := (by_id["e-1"] as Dictionary).duplicate(true)
	_check(Contracts.validate_evidence(fixture) == "fixture_is_not_physical_evidence",
		"unit fixture cannot become physical evidence")
	_test_evaluation(records, by_id, snapshot)
	_test_action_acknowledgement()
	_test_organism_context()
	_test_pause_cancels_training()
	quit(0 if _failures == 0 else 1)


func _test_evaluation(records: Array, by_id: Dictionary, snapshot: Dictionary) -> void:
	var artifact := "a".repeat(64)
	var candidate := {"version": Contracts.V_CANDIDATE, "candidate_id": "candidate-1",
		"skill_id": "lean-1", "revision_id": "revision-2", "snapshot_id": "snapshot-1",
		"dataset_hash": "d".repeat(64), "feature_manifest_hash": _hash,
		"model_manifest_hash": snapshot["model_manifest_hash"], "backend_id": "test-contract",
		"backend_version": "contract-1", "state": "ready", "update_count": 3,
		"model_manifest": {"action_label": "lean"},
		"artifact_hash": artifact, "artifact_path": "user://contract-fixture.mnn"}
	var report := {"version": Contracts.V_EVALUATION, "evaluation_id": "eval-1",
		"evaluation_set_id": "heldout-1", "candidate_id": "candidate-1",
		"revision_id": "revision-2", "artifact_hash": artifact,
		"feature_manifest_hash": _hash, "model_manifest_hash": snapshot["model_manifest_hash"],
		"action_label": "lean",
		"heldout_trial_ids": ["trial-3", "trial-4"],
		"heldout_recording_group_ids": ["group-3", "group-4"],
		"metrics": {"intended_correct": 9, "intended_attempts": 10,
			"confusable_false_activations": 0, "confusable_attempts": 10,
			"background_false_activations": 0, "background_duration_s": 3600.0,
			"old_skill_regressions": 0, "old_skill_checks": 4},
		"acceptance_limits": {"min_intended_recall": 0.9,
			"max_confusable_false_rate": 0.1,
			"max_background_false_activations_per_hour": 1.0,
			"max_old_skill_regression_rate": 0.0},
		"tested_coverage": {"attempts": 2, "recording_groups": 2}, "accepted": true}
	_check(Contracts.validate_evaluation(report, candidate, by_id, snapshot, true) == "",
		"accepted evaluation derives from measured limits and exact held-out lineage")
	var legacy := report.duplicate(true)
	legacy.erase("action_label")
	_check(Contracts.validate_evaluation(legacy, candidate, by_id, snapshot, true) == "missing_action_label",
		"legacy evaluation without immutable action semantics fails validation")
	var forged := report.duplicate(true)
	forged["metrics"]["intended_correct"] = 1
	_check(Contracts.validate_evaluation(forged, candidate, by_id, snapshot, true) == "acceptance_result_mismatch",
		"caller-supplied accepted cannot override measured failure")
	var wrong_lineage := report.duplicate(true)
	wrong_lineage["heldout_trial_ids"] = ["trial-other"]
	_check(Contracts.validate_evaluation(wrong_lineage, candidate, by_id, snapshot, true) == "heldout_lineage_mismatch",
		"evaluation must name the registered held-out trials")


func _test_action_acknowledgement() -> void:
	var coordinator := Coordinator.new()
	var attempt_result := coordinator.record_action_attempt("event-1", "binding-1", "revision-1")
	_check(bool(attempt_result.get("ok", false)), "action attempt is separately recorded")
	var attempt_id := String(attempt_result["attempt"]["attempt_id"])
	var submitted := coordinator.acknowledge_action(attempt_id,
		{"attempt_id": attempt_id, "event_id": "event-1", "binding_id": "binding-1",
			"revision_id": "revision-1", "status": "submitted", "delivery_level": "none"})
	_check(not bool(submitted.get("ok", true)), "software submission is not execution acknowledgement")
	var executed := coordinator.acknowledge_action(attempt_id, {"attempt_id": attempt_id,
		"event_id": "event-1", "binding_id": "binding-1", "revision_id": "revision-1",
		"status": "executed", "delivery_level": "physical_actuation",
		"executed_at_usec": int(attempt_result["attempt"]["requested_at_usec"]) + 1})
	_check(bool(executed.get("executed", false)), "physical receipt acknowledges execution")
	coordinator.free()


func _test_organism_context() -> void:
	var state := {"kc_active": [9, 2, 5], "kc_count": 3,
		"dominant_trigram": "Thunder", "phase": "Day"}
	var coordinator := Coordinator.new()
	coordinator.bind(null, null, StoreScript.new("res://scratch/core-learning-context-test"),
		FakeOrganismStore.new(state))
	var first: Dictionary = coordinator.organism_context_snapshot()
	var second: Dictionary = coordinator.organism_context_snapshot()
	_check(String(first.get("context_id", "")).begins_with("orgctx-"),
		"coordinator derives a versioned organism context id")
	_check(first == second and first.get("kc_active", []) == [2, 5, 9],
		"organism context id uses stable sorted sparse state")
	coordinator.free()


func _test_pause_cancels_training() -> void:
	var backend := FakeLifecycleBackend.new()
	var store := FakeLifecycleStore.new()
	var coordinator := Coordinator.new()
	var emitted_errors: Array = []
	coordinator.learning_error.connect(func(value: Dictionary) -> void: emitted_errors.append(value))
	coordinator.bind(null, backend, store)
	coordinator.set("_jobs", {"job-foreground": {"candidate": {"state": "training",
		"candidate_id": "candidate-foreground", "revision_id": "revision-foreground",
		"dataset_hash": "d".repeat(64)}}})
	coordinator.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(backend.cancelled == ["job-foreground"],
		"application pause cancels native foreground training")
	_check((coordinator.get("_jobs") as Dictionary).is_empty() \
			and not store.saved.is_empty() and String(store.saved[0].get("state", "")) == "cancelled",
		"pause persists a terminal cancelled candidate instead of leaving a live job")
	backend.training_result.emit({"ok": false, "job_id": "job-foreground",
		"candidate_id": "candidate-foreground", "revision_id": "revision-foreground",
		"dataset_hash": "d".repeat(64), "error": {"code": "cancelled"}})
	_check(emitted_errors.is_empty() and store.saved.size() == 1,
		"identity-matched late cancellation completion is ignored without a false error")
	coordinator.free()


func _records() -> Array:
	return [
		_evidence("e-1", "trial-1", "group-1", "live", "lean"),
		_evidence("e-2", "trial-2", "group-2", "live", "turn"),
		_evidence("e-3", "trial-3", "group-3", "recording_heldout", "lean"),
		_evidence("e-4", "trial-4", "group-4", "recording_heldout", "turn"),
	]


func _evidence(evidence_id: String, trial_id: String, group_id: String,
		provenance: String, label: String) -> Dictionary:
	return {"version": Contracts.V_EVIDENCE, "evidence_id": evidence_id,
		"trial_id": trial_id, "skill_id": "lean-1", "recording_group_id": group_id,
		"source": "motion", "schema_id": "motion-ordered-1", "feature_manifest_hash": _hash,
		"model_revision_id": "baseline-1", "label": label, "label_provenance": "human_confirmed",
		"provenance": provenance, "tensor_ref": "user://fixtures/%s.tensor" % evidence_id,
		"capture_quality": {"score": 1.0, "status": "valid", "flags": []},
		"started_at_usec": 1, "ended_at_usec": 2, "unit_fixture": true}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
