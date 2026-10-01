extends SceneTree

const Coordinator := preload("res://scripts/logic/brain/learning/coordinator.gd")
const MotionCapture := preload("res://scripts/logic/senses/learning/motion_capture.gd")
const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")

class ReplacementStore:
	extends RefCounted
	var candidate: Dictionary
	func _init(value: Dictionary) -> void: candidate = value
	func reconcile_interrupted_candidates() -> Dictionary:
		return {"ok": true, "interrupted": 0, "failures": []}
	func load_candidate(_skill_id: String, _candidate_id: String) -> Dictionary:
		return {"ok": true, "value": candidate.duplicate(true)}
	func load_active(_skill_id: String) -> Dictionary:
		return {"ok": true, "value": {"revision_id": "active-revision"}}

class PredictBackend:
	extends RefCounted
	func learning_predict(_request: Dictionary) -> Dictionary: return {"ok": false}

class MigrationStore:
	extends RefCounted
	var source: Dictionary
	var snapshot: Dictionary
	var records: Array
	var saved_snapshot: Dictionary = {}
	var saved_candidate: Dictionary = {}
	func _init(source_value: Dictionary, snapshot_value: Dictionary, evidence_value: Array) -> void:
		source = source_value
		snapshot = snapshot_value
		records = evidence_value
	func reconcile_interrupted_candidates() -> Dictionary:
		return {"ok": true, "interrupted": 0, "failures": []}
	func load_candidate(_skill_id: String, _candidate_id: String) -> Dictionary:
		return {"ok": true, "value": source.duplicate(true)}
	func load_snapshot(_skill_id: String, _snapshot_id: String) -> Dictionary:
		return {"ok": true, "value": snapshot.duplicate(true)}
	func load_evidence(_skill_id: String) -> Dictionary:
		return {"ok": true, "records": records.duplicate(true), "rejects": 0}
	func save_snapshot(value: Dictionary, _evidence_by_id: Dictionary) -> Dictionary:
		saved_snapshot = value.duplicate(true)
		return {"ok": true}
	func save_candidate(value: Dictionary) -> Dictionary:
		saved_candidate = value.duplicate(true)
		return {"ok": true}

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var coordinator := Coordinator.new()
	root.add_child(coordinator)
	var candidate := {"candidate_id": "candidate-1", "revision_id": "revision-1",
		"artifact_path": "user://learning/v1/a.mnn", "artifact_hash": "a".repeat(64),
		"model_manifest_hash": "b".repeat(64), "feature_manifest_hash": "c".repeat(64)}
	var request: Dictionary = coordinator.call("_build_prediction_request", candidate, [1.0, 2.0])
	_check(String(request["candidate_id"]) == "candidate-1"
		and String(request["revision_id"]) == "revision-1"
		and String(request["artifact_sha256"]) == "a".repeat(64)
		and String(request["model_sha256"]) == "b".repeat(64)
		and String(request["feature_manifest_sha256"]) == "c".repeat(64),
		"prediction request binds candidate, revision, artifact, model, and feature hashes")

	var policy := {"policy_id": "fixed-threshold-v1", "min_confidence": 0.8,
		"min_margin": 0.3, "rejection_label": "unknown"}
	var accepted: Dictionary = coordinator.call("_apply_decision_policy",
		[0.9, 0.1], ["wave", "background"], policy)
	var rejected: Dictionary = coordinator.call("_apply_decision_policy",
		[0.55, 0.45], ["wave", "background"], policy)
	_check(not bool(accepted["rejected"]) and String(accepted["label"]) == "wave",
		"immutable confidence and margin policy accepts a measured target")
	_check(bool(rejected["rejected"]) and String(rejected["label"]) == "unknown",
		"softmax winner below policy remains rejected")

	var metrics := _empty_metrics()
	coordinator.call("_accumulate_decision", metrics, "wave", "wave", "background",
		{"label": "background", "rejected": false}, 1.0)
	_check(int(metrics["intended_attempts"]) == 1 and int(metrics["intended_correct"]) == 0
		and int(metrics["confusable_false_activations"]) == 0,
		"background prediction on a positive window is a miss, not a false action")
	coordinator.call("_accumulate_decision", metrics, "wave", "wave", "background",
		{"label": "unknown", "rejected": true}, 1.0)
	_check(int(metrics["intended_attempts"]) == 2 and int(metrics["confusable_false_activations"]) == 0,
		"rejected target window is measured as a miss without invented activation")
	coordinator.call("_accumulate_decision", metrics, "confusable", "wave", "background",
		{"label": "confusable", "rejected": false}, 1.0)
	_check(int(metrics["confusable_attempts"]) == 1 and int(metrics["confusable_false_activations"]) == 0,
		"correctly classified confusable truth is not an intended attempt or false action")
	coordinator.call("_accumulate_decision", metrics, "confusable", "wave", "background",
		{"label": "wave", "rejected": false}, 1.0)
	_check(int(metrics["confusable_attempts"]) == 2 and int(metrics["confusable_false_activations"]) == 1,
		"confusable truth counts false activation only when the declared action is accepted")
	coordinator.call("_accumulate_decision", metrics, "background", "wave", "background",
		{"label": "confusable", "rejected": false}, 1.0)
	coordinator.call("_accumulate_decision", metrics, "background", "wave", "background",
		{"label": "wave", "rejected": false}, 1.0)
	_check(int(metrics["background_false_activations"]) == 1,
		"background counts only accepted action-label predictions as false activations")

	var evidence := {
		"e-positive": {"trial_id": "trial-positive", "label": "wave",
			"started_at_usec": 0, "ended_at_usec": 1000000},
		"e-confusable": {"trial_id": "trial-confusable", "label": "confusable",
			"started_at_usec": 0, "ended_at_usec": 1000000},
		"e-background": {"trial_id": "trial-background", "label": "background",
			"started_at_usec": 0, "ended_at_usec": 1000000},
	}
	var report_metrics := _empty_metrics()
	report_metrics["intended_attempts"] = 1
	report_metrics["confusable_attempts"] = 1
	report_metrics["background_duration_s"] = 1.0
	var report := {"measured_predictions": [
		{"evidence_id": "e-positive", "trial_id": "trial-positive", "label": "wave",
			"prediction": "background", "rejected": false, "score": 0.9, "margin": 0.8},
		{"evidence_id": "e-confusable", "trial_id": "trial-confusable", "label": "confusable",
			"prediction": "confusable", "rejected": false, "score": 0.9, "margin": 0.8},
		{"evidence_id": "e-background", "trial_id": "trial-background", "label": "background",
			"prediction": "background", "rejected": false, "score": 0.9, "margin": 0.8},
	], "action_label": "wave", "metrics": report_metrics,
		"tested_coverage": {"attempts": 3, "duration_s": 3.0}}
	var model := _model_manifest(policy)
	var measured_error: String = coordinator.call("_validate_measured_report", report,
		{"split": {"test": ["e-positive", "e-confusable", "e-background"]}}, evidence, model)
	_check(measured_error == "", "per-window outputs derive role-specific metrics over held-out windows")
	var forged := report.duplicate(true)
	forged["metrics"]["intended_attempts"] = 2
	forged["metrics"]["confusable_attempts"] = 0
	_check(String(coordinator.call("_validate_measured_report", forged,
		{"split": {"test": ["e-positive", "e-confusable", "e-background"]}}, evidence, model)) == "measured_metric_mismatch",
		"legacy metrics that treated a confusable truth as intended cannot be revalidated")
	var legacy_report := report.duplicate(true)
	legacy_report.erase("action_label")
	_check(String(coordinator.call("_validate_measured_report", legacy_report,
		{"split": {"test": ["e-positive", "e-confusable", "e-background"]}}, evidence, model)) == "action_label_mismatch",
		"legacy measured reports without immutable action semantics cannot be revalidated")

	coordinator.set("_evaluation_active", true)
	coordinator.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(String(coordinator.get("_evaluation_abort_reason")) == "application_paused",
		"application pause marks a yielded held-out evaluation for fail-closed termination")
	coordinator.set("_evaluation_active", false)

	var feature := MotionCapture.feature_manifest()
	_check(String(coordinator.call("_validate_temporal_manifests", feature, model)) == "",
		"capture feature factory matches the fixed trainer manifest")
	_test_fold_json_roundtrip(coordinator)
	_test_legacy_action_migration(coordinator, feature, policy)
	var replacement := candidate.duplicate(true)
	replacement["state"] = "ready"
	coordinator.bind(null, PredictBackend.new(), ReplacementStore.new(replacement))
	var replacement_result: Dictionary = await coordinator.evaluate_candidate_from_heldout("wave-skill", "candidate-1")
	_check(String((replacement_result.get("error", {}) as Dictionary).get("code", ""))
		== "regression_evaluation_not_supported",
		"active-model replacement cannot pass with zero old-skill checks")
	var stale_evaluated := replacement.duplicate(true)
	stale_evaluated["state"] = "evaluated"
	stale_evaluated["evaluation_id"] = "evaluation-before-active-change"
	coordinator.bind(null, PredictBackend.new(), ReplacementStore.new(stale_evaluated))
	var stale_promotion := coordinator.promote("wave-skill", "candidate-1")
	_check(String((stale_promotion.get("error", {}) as Dictionary).get("code", ""))
		== "regression_evaluation_not_supported",
		"promotion rechecks a different active revision after evaluation")

	root.remove_child(coordinator)
	coordinator.free()
	quit(0 if _failures == 0 else 1)


func _test_fold_json_roundtrip(coordinator: Node) -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(
		"res://tests/brain/fixtures/fold-feature-json-roundtrip.json"))
	_check(typeof(parsed) == TYPE_DICTIONARY and bool((parsed as Dictionary).get("fixture_only", false)),
		"sanitized Fold numeric-roundtrip fixture parses")
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var fixture: Dictionary = parsed
	var feature: Dictionary = fixture["feature_manifest"]
	var stored_feature_hash := String(fixture["expected_feature_manifest_hash"])
	_check(Contracts.snapshot_hash(feature) == stored_feature_hash
		and String(coordinator.call("_temporal_feature_hash", feature)) == stored_feature_hash,
		"fixed feature hash survives the reproduced Fold JSON integer-to-float roundtrip")
	_check(typeof(feature["sample_count"]) == TYPE_FLOAT
		and typeof((fixture["unrelated_policy_float_probe"] as Dictionary)["max_background_false_activations_per_hour"]) == TYPE_FLOAT,
		"fixture reproduces JSON numeric types without retaining personal evidence")


func _test_legacy_action_migration(coordinator: Node, feature: Dictionary, policy: Dictionary) -> void:
	var legacy_model := {"architecture_id": "ix64.temporal-cnn.v1",
		"labels": ["target", "confusable", "background"],
		"target_labels": ["target", "confusable"], "background_label": "background",
		"decision_policy": policy.duplicate(true),
		"acceptance_limits": {"min_intended_recall": 0.8,
			"max_confusable_false_rate": 0.1,
			"max_background_false_activations_per_hour": 1.0,
			"max_old_skill_regression_rate": 0.0}}
	var feature_hash := Contracts.snapshot_hash(feature)
	var model_hash := Contracts.snapshot_hash(legacy_model)
	var artifact_path := "res://scratch/legacy-action-migration.mnn"
	var artifact := FileAccess.open(artifact_path, FileAccess.WRITE)
	artifact.store_buffer(PackedByteArray([1, 2, 3, 4]))
	artifact.close()
	var records: Array = [
		_migration_evidence("e-train", "trial-train", "group-train", "live", "target", feature_hash),
		_migration_evidence("e-validation", "trial-validation", "group-validation", "live", "confusable", feature_hash),
		_migration_evidence("e-test", "trial-test", "group-test", "recording_heldout", "background", feature_hash),
	]
	var split := {"training": ["e-train"], "validation": ["e-validation"], "test": ["e-test"]}
	var snapshot := {"version": Contracts.V_SNAPSHOT, "snapshot_id": "snapshot-legacy",
		"skill_id": "wave-skill", "feature_manifest_hash": feature_hash,
		"model_manifest_hash": model_hash, "split": split}
	var source := {"version": Contracts.V_CANDIDATE, "candidate_id": "candidate-legacy",
		"skill_id": "wave-skill", "revision_id": "revision-legacy",
		"snapshot_id": "snapshot-legacy", "dataset_hash": "d".repeat(64),
		"feature_manifest_hash": feature_hash, "model_manifest_hash": model_hash,
		"backend_id": "mnn", "backend_version": "trainer-1", "state": "ready",
		"update_count": 7, "artifact_path": artifact_path,
		"artifact_hash": FileAccess.get_sha256(artifact_path),
		"feature_manifest": feature.duplicate(true), "model_manifest": legacy_model.duplicate(true)}
	var store := MigrationStore.new(source, snapshot, records)
	coordinator.bind(null, null, store)
	var result: Dictionary = coordinator.migrate_legacy_action_candidate(
		"wave-skill", "candidate-legacy", "target")
	var migrated: Dictionary = result.get("candidate", {})
	_check(bool(result.get("ok", false)) and bool(result.get("requires_new_evaluation", false)),
		"legacy migration creates a ready candidate that requires a fresh evaluation")
	_check(String(migrated.get("candidate_id", "")) != "candidate-legacy"
		and String(migrated.get("revision_id", "")) != "revision-legacy"
		and String(migrated.get("artifact_hash", "")) == String(source["artifact_hash"])
		and String(migrated.get("artifact_path", "")) == artifact_path
		and String(migrated.get("dataset_hash", "")) == String(source["dataset_hash"]),
		"migration preserves frozen artifact and data while creating new identities")
	_check(String((migrated.get("model_manifest", {}) as Dictionary).get("action_label", "")) == "target"
		and (migrated["model_manifest"] as Dictionary).get("target_labels", []) == ["target"]
		and String(store.saved_snapshot.get("model_manifest_hash", "")) == String(migrated.get("model_manifest_hash", ""))
		and store.saved_snapshot.get("split", {}) == split,
		"migration versions action semantics without changing the sealed split")
	_check(not source["model_manifest"].has("action_label")
		and String((migrated.get("migration", {}) as Dictionary).get("source_candidate_id", "")) == "candidate-legacy",
		"migration preserves the legacy record and records explicit derivation provenance")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(artifact_path))


func _migration_evidence(evidence_id: String, trial_id: String, group_id: String,
		provenance: String, label: String, feature_hash: String) -> Dictionary:
	return {"version": Contracts.V_EVIDENCE, "evidence_id": evidence_id, "trial_id": trial_id,
		"skill_id": "wave-skill", "recording_group_id": group_id, "source": "motion",
		"schema_id": "motion.temporal.v1", "feature_manifest_hash": feature_hash,
		"model_revision_id": "revision-legacy", "label": label,
		"label_provenance": "human_confirmed", "provenance": provenance,
		"tensor_ref": "user://learning/%s.tensor" % evidence_id,
		"capture_quality": {"score": 1.0, "status": "valid", "flags": []},
		"started_at_usec": 1, "ended_at_usec": 2, "unit_fixture": false}


func _empty_metrics() -> Dictionary:
	return {"intended_correct": 0, "intended_attempts": 0,
		"confusable_false_activations": 0, "confusable_attempts": 0,
		"background_false_activations": 0, "background_duration_s": 0.0,
		"old_skill_regressions": 0, "old_skill_checks": 0}


func _model_manifest(policy: Dictionary) -> Dictionary:
	return {"architecture_id": "ix64.temporal-cnn.v1", "labels": ["wave", "confusable", "background"],
		"action_label": "wave", "target_labels": ["wave"], "background_label": "background",
		"decision_policy": policy.duplicate(true),
		"acceptance_limits": {"min_intended_recall": 0.8,
			"max_confusable_false_rate": 0.1,
			"max_background_false_activations_per_hour": 1.0,
			"max_old_skill_regression_rate": 0.0}}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
