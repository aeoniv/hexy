extends SceneTree

const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const Coordinator := preload("res://scripts/logic/brain/learning/coordinator.gd")

class MetricStore:
	extends RefCounted
	var saved: Array[Dictionary] = []
	func reconcile_interrupted_candidates() -> Dictionary:
		return {"ok": true, "interrupted": 0, "failures": []}
	func save_candidate(candidate: Dictionary) -> Dictionary:
		var error := Contracts.validate_candidate(candidate)
		if not error.is_empty():
			return {"ok": false, "error": error}
		saved.append(candidate.duplicate(true))
		return {"ok": true}

var _failures := 0
var _artifact_path := "user://core-learning-training-metrics.mnn"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var artifact := FileAccess.open(_artifact_path, FileAccess.WRITE)
	_check(artifact != null, "metric fixture artifact can be written")
	if artifact == null:
		quit(1)
		return
	artifact.store_buffer(PackedByteArray([0x4d, 0x4e, 0x4e, 0x31]))
	artifact.close()
	var artifact_hash := FileAccess.get_sha256(_artifact_path)

	var store := MetricStore.new()
	var coordinator := Coordinator.new()
	coordinator.bind(null, null, store)
	var candidate := _candidate("candidate-metrics-1", "revision-metrics-1")
	coordinator.set("_jobs", {"job-metrics-1": {"candidate": candidate}})
	var result := _result(candidate, artifact_hash, "job-metrics-1")
	result.merge({
		"epochs_completed": 4,
		"initial_train_loss": 1.25,
		"initial_validation_loss": 1.5,
		"best_validation_loss": 0.75,
		"best_validation_accuracy": 0.625,
		"final_train_loss": 0.5,
		"weight_delta_l2": 2.25,
		"best_epoch": 3,
		"channel_mean": [1.0, 2.0],
	})
	var accepted: Dictionary = coordinator.accept_backend_result(result)
	if not bool(accepted.get("ok", false)):
		printerr("VALID_METRIC_RESULT ", accepted)
	_check(bool(accepted.get("ok", false)), "valid native diagnostic metrics do not block a ready candidate")
	var metrics: Dictionary = accepted.get("candidate", {}).get("training_metrics", {})
	_check(metrics == {
		"schema_version": 1,
		"optimization_steps": 21,
		"epochs_completed": 4,
		"initial_train_loss": 1.25,
		"initial_validation_loss": 1.5,
		"best_validation_loss": 0.75,
		"best_validation_accuracy": 0.625,
		"final_train_loss": 0.5,
		"weight_delta_l2": 2.25,
	}, "only the finite native allowlist is persisted")
	_check(not metrics.has("best_epoch") and not metrics.has("channel_mean"),
		"unavailable or raw diagnostic fields are not invented or persisted")
	_check(store.saved.size() == 1 and Contracts.validate_candidate(store.saved[0]) == "",
		"persisted metrics satisfy the candidate contract")
	var reloaded: Variant = JSON.parse_string(JSON.stringify(store.saved[0]))
	_check(typeof(reloaded) == TYPE_DICTIONARY \
			and Contracts.validate_candidate(reloaded as Dictionary) == "",
		"JSON-reloaded production candidate preserves valid diagnostics")

	var invalid_candidate := _candidate("candidate-metrics-2", "revision-metrics-2")
	coordinator.set("_jobs", {"job-metrics-2": {"candidate": invalid_candidate}})
	var invalid_result := _result(invalid_candidate, artifact_hash, "job-metrics-2")
	invalid_result.merge({
		"epochs_completed": -1,
		"initial_train_loss": NAN,
		"initial_validation_loss": "not-a-number",
		"best_validation_accuracy": 1.5,
		"weight_delta_l2": INF,
	})
	var filtered: Dictionary = coordinator.accept_backend_result(invalid_result)
	if not bool(filtered.get("ok", false)):
		printerr("FILTERED_METRIC_RESULT ", filtered)
	_check(bool(filtered.get("ok", false)), "invalid optional diagnostics do not discard a valid trained artifact")
	_check(filtered.get("candidate", {}).get("training_metrics", {}) == {
		"schema_version": 1, "optimization_steps": 21,
	}, "invalid optional diagnostics are omitted individually")

	var accepted_candidate: Dictionary = accepted.get("candidate", candidate).duplicate(true)
	var tampered: Dictionary = accepted_candidate.duplicate(true)
	tampered["training_metrics"]["best_validation_accuracy"] = 2.0
	_check(Contracts.validate_candidate(tampered) == "invalid_training_metrics",
		"persisted out-of-range diagnostics fail closed")
	tampered = accepted_candidate.duplicate(true)
	tampered["training_metrics"]["normalizer"] = [0.0]
	_check(Contracts.validate_candidate(tampered) == "invalid_training_metrics",
		"persisted metrics reject unknown or raw fields")
	var legacy: Dictionary = accepted_candidate.duplicate(true)
	legacy.erase("training_metrics")
	_check(Contracts.validate_candidate(legacy) == "",
		"older candidates without diagnostics remain valid")

	coordinator.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_artifact_path))
	print("CORE_LEARNING_TRAINING_METRICS checks=", 10 - _failures, " failures=", _failures)
	quit(0 if _failures == 0 else 1)


func _candidate(candidate_id: String, revision_id: String) -> Dictionary:
	return {
		"version": Contracts.V_CANDIDATE,
		"candidate_id": candidate_id,
		"skill_id": "skill-metrics-1",
		"revision_id": revision_id,
		"snapshot_id": "snapshot-metrics-1",
		"dataset_hash": "d".repeat(64),
		"feature_manifest_hash": "f".repeat(64),
		"model_manifest_hash": "c".repeat(64),
		"backend_id": "ixmnn",
		"backend_version": "ixmnn/8",
		"state": "training",
		"update_count": 0,
	}


func _result(candidate: Dictionary, artifact_hash: String, job_id: String) -> Dictionary:
	return {
		"ok": true,
		"job_id": job_id,
		"candidate_id": candidate["candidate_id"],
		"revision_id": candidate["revision_id"],
		"dataset_hash": candidate["dataset_hash"],
		"update_count": 21,
		"artifact_path": _artifact_path,
		"artifact_sha256": artifact_hash,
		"model_sha256": candidate["model_manifest_hash"],
		"feature_manifest_sha256": candidate["feature_manifest_hash"],
	}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
