extends SceneTree

const CoordinatorScript := preload("res://scripts/logic/brain/learning/coordinator.gd")
const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const MotionCapture := preload("res://scripts/logic/senses/learning/motion_capture.gd")

class PredictBackend:
	extends RefCounted
	var calls := 0
	func learning_predict(request: Dictionary) -> Dictionary:
		calls += 1
		return {"ok": true, "candidate_id": request["candidate_id"],
			"revision_id": request["revision_id"], "artifact_sha256": request["artifact_sha256"],
			"model_sha256": request["model_sha256"],
			"feature_manifest_sha256": request["feature_manifest_sha256"],
			"schema_id": request["schema_id"], "probabilities": [0.9, 0.05, 0.05],
			"predicted_class": 0}

class ActiveStore:
	extends RefCounted
	var active: Dictionary
	var candidate: Dictionary
	func reconcile_interrupted_candidates() -> Dictionary: return {"ok": true, "interrupted": 0, "failures": []}
	func load_active(_skill_id: String) -> Dictionary: return {"ok": true, "value": active.duplicate(true)}
	func load_candidate(_skill_id: String, _candidate_id: String) -> Dictionary:
		return {"ok": true, "value": candidate.duplicate(true)}

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var feature := MotionCapture.feature_manifest()
	var model := {"architecture_id": "ix64.temporal-cnn.v1",
		"labels": ["target", "confusable", "background"],
		"action_label": "target", "target_labels": ["target"], "background_label": "background",
		"decision_policy": {"policy_id": "fixed-threshold-v1", "min_confidence": 0.8,
			"min_margin": 0.2, "rejection_label": "rejected"},
		"acceptance_limits": {"min_intended_recall": 0.8,
			"max_confusable_false_rate": 0.1,
			"max_background_false_activations_per_hour": 1.0,
			"max_old_skill_regression_rate": 0.0}}
	var feature_hash := Contracts.snapshot_hash(feature)
	var model_hash := Contracts.snapshot_hash(model)
	var artifact_hash := "a".repeat(64)
	var active := {"candidate_id": "candidate-active", "revision_id": "revision-active",
		"artifact_path": "user://learning/v1/motion-test/revisions/revision-active/inference.mnn",
		"artifact_hash": artifact_hash, "feature_manifest_hash": feature_hash,
		"model_manifest_hash": model_hash}
	var candidate := active.duplicate(true)
	candidate["feature_manifest"] = feature
	candidate["model_manifest"] = model
	var store := ActiveStore.new()
	store.active = active
	store.candidate = candidate
	var backend := PredictBackend.new()
	var coordinator := CoordinatorScript.new()
	root.add_child(coordinator)
	coordinator.bind(null, backend, store)
	coordinator.set_consent_resolver_for_test(func(_key: String) -> bool: return true)

	var tensor_path := "res://scratch/active-perform-window.f32"
	var file := FileAccess.open(tensor_path, FileAccess.WRITE)
	for _index in 900: file.store_float(0.25)
	file.close()
	var evidence := {"version": Contracts.V_EVIDENCE, "evidence_id": "perform-evidence-1",
		"trial_id": "perform-trial-1", "skill_id": "motion-test",
		"recording_group_id": "perform-group-1", "source": "motion",
		"schema_id": "motion.temporal.v1", "feature_manifest_hash": feature_hash,
		"model_revision_id": "revision-active", "label": "unlabeled-perform",
		"label_provenance": "unlabeled_perform", "provenance": "live",
		"tensor_ref": tensor_path, "tensor_sha256": FileAccess.get_sha256(tensor_path),
		"capture_quality": {"status": "valid", "score": 1.0, "flags": []},
		"started_at_usec": 1000, "ended_at_usec": 2001000, "unit_fixture": false}
	var result: Dictionary = coordinator.predict_active_window("motion-test", evidence)
	_check(bool(result.get("ok", false)) and String(result.get("prediction", "")) == "target"
		and not bool(result.get("rejected", true)) and backend.calls == 1,
		"active prediction uses the real backend and immutable policy")

	var wrong_feature := evidence.duplicate(true)
	wrong_feature["feature_manifest_hash"] = "b".repeat(64)
	var before := backend.calls
	_check(_code(coordinator.predict_active_window("motion-test", wrong_feature))
		== "perform_feature_manifest_mismatch" and backend.calls == before,
		"wrong perform feature hash fails before backend inference")
	var stale := evidence.duplicate(true)
	stale["model_revision_id"] = "revision-stale"
	before = backend.calls
	_check(_code(coordinator.predict_active_window("motion-test", stale))
		== "perform_revision_mismatch" and backend.calls == before,
		"stale perform revision fails before backend inference")
	coordinator.set_consent_resolver_for_test(func(_key: String) -> bool: return false)
	before = backend.calls
	_check(_code(coordinator.predict_active_window("motion-test", evidence))
		== "body_consent_required" and backend.calls == before,
		"revoked body consent prevents active inference")
	var fabricated := evidence.duplicate(true)
	fabricated["label"] = "target"
	fabricated["label_provenance"] = "human_confirmed"
	coordinator.set_consent_resolver_for_test(func(_key: String) -> bool: return true)
	before = backend.calls
	_check(_code(coordinator.predict_active_window("motion-test", fabricated))
		== "invalid_live_evidence" and backend.calls == before,
		"Perform cannot masquerade as a human-confirmed target label")
	coordinator.set("_evaluation_active", true)
	var cancellation: Dictionary = coordinator.cancel_evaluation("lesson_closed")
	_check(bool(cancellation.get("ok", false))
		and String(coordinator.get("_evaluation_abort_reason")) == "lesson_closed",
		"lesson close can cancel a yielded held-out evaluation")
	coordinator.set("_evaluation_active", false)

	DirAccess.remove_absolute(ProjectSettings.globalize_path(tensor_path))
	root.remove_child(coordinator)
	coordinator.free()
	quit(0 if _failures == 0 else 1)


func _code(value: Dictionary) -> String:
	return String((value.get("error", {}) as Dictionary).get("code", ""))


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
