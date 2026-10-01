class_name LearningCoordinator
extends Node

## Foreground personal-learning lifecycle. Capture and optimization are
## injected real services. This class does not fabricate samples or optimize.

const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const StoreScript := preload("res://scripts/logic/brain/learning/store.gd")
const TeachingScript := preload("res://scripts/logic/brain/learning/teaching_support.gd")
const MOTION_SCHEMA := "motion.temporal.v1"
const TEMPORAL_ARCHITECTURE := "ix64.temporal-cnn.v1"
const ENGINE_MNN := "mnn_temporal_cnn"
const ENGINES := [ENGINE_MNN]
const MOTION_CHANNELS := ["linear_accel_x", "linear_accel_y", "linear_accel_z",
	"gyro_x", "gyro_y", "gyro_z", "gravity_unit_x", "gravity_unit_y", "gravity_unit_z"]

signal state_changed(snapshot: Dictionary)
signal candidate_ready(candidate: Dictionary)
signal training_progress(progress: Dictionary)
signal evaluation_completed(result: Dictionary)
signal learning_error(error: Dictionary)

var _capture: Object = null
var _backend: Object = null
var _store: RefCounted = null
var _organism_store: Object = null
var _teaching: RefCounted = TeachingScript.new()
var _jobs: Dictionary = {}
var _terminal_jobs: Dictionary = {}
var _terminal_job_order: Array[String] = []
var _attempts: Dictionary = {}
var _serial := 0
var _recovery: Dictionary = {"ok": true, "interrupted": 0, "failures": []}
var _evaluation_active := false
var _evaluation_abort_reason := ""
var _evaluation_consent_keys: Array[String] = []
var _consent_resolver: Callable = func(key: String) -> bool:
	return consents != null and bool(consents.resolve(key, false))

## HAND-IN (brain may load only itself and q6; the frozen file named the
## senses' Consents): Consents (scripts/logic/senses/consents.gd), set by
## scripts/integration/hand_ins.gd and read at call time by the default
## resolver above. None: every consent reads NOT granted (the fallback the
## frozen resolver passed), so nothing is captured or evaluated.
static var consents: Script = null
## Consents.BODY / Consents.VOICE, as literals (brain may not load senses).
const CONSENT_BODY := "body"
const CONSENT_VOICE := "voice"


func bind(capture: Object, backend: Object, store: RefCounted = null,
		organism_store: Object = null) -> void:
	_capture = capture
	_backend = backend
	_store = store if store != null else StoreScript.new()
	_organism_store = organism_store
	_recovery = _store.reconcile_interrupted_candidates()
	if _backend != null and _backend.has_signal("training_progress") \
			and not _backend.is_connected("training_progress", _on_backend_progress):
		_backend.connect("training_progress", _on_backend_progress)
	if _backend != null and _backend.has_signal("training_result") \
			and not _backend.is_connected("training_result", _on_backend_result):
		_backend.connect("training_result", _on_backend_result)
	_emit_state()


func capabilities() -> Dictionary:
	var capture_cap := {"available": false, "reason_code": "trainable_capture_contract_missing",
		"reason": "The bound capture service does not expose ordered trainable trial windows."}
	if _capture != null and _capture.has_method("learning_capabilities"):
		capture_cap = _as_dictionary(_capture.call("learning_capabilities"), "invalid_capture_capabilities")
	var backend_cap := {"available": false, "reason_code": "backend_unavailable",
		"reason": "No learning backend is bound."}
	if _backend != null and _backend.has_method("learning_capabilities"):
		backend_cap = _as_dictionary(_backend.call("learning_capabilities"), "invalid_backend_capabilities")
	var capture_ready := bool(capture_cap.get("available", false))
	var backend_ready := bool(backend_cap.get("available", false))
	var reasons: Array = []
	if not bool(_recovery.get("ok", false)):
		reasons.append("reconciliation_failure")
	if not capture_ready:
		reasons.append(String(capture_cap.get("reason_code", "capture_unavailable")))
	if not backend_ready:
		reasons.append(String(backend_cap.get("reason_code", "backend_unavailable")))
	return {"available": capture_ready and backend_ready and bool(_recovery.get("ok", false)),
		"capture": capture_cap, "backend": backend_cap, "recovery": _recovery.duplicate(true),
		"reason_codes": reasons}


func begin_training(skill_id: String, feature_manifest: Dictionary, model_manifest: Dictionary,
		evidence: Array, split: Dictionary) -> Dictionary:
	if _store == null:
		return _fail("not_bound", "Learning coordinator is not bound.")
	if not _jobs.is_empty():
		return _fail("training_busy", "Only one bounded personal-training job may run at a time.")
	if not Contracts.safe_id(skill_id):
		return _fail("invalid_skill_id", "Skill id is invalid.")
	var manifest_error := _validate_temporal_manifests(feature_manifest, model_manifest)
	if manifest_error != "":
		return _fail(manifest_error, "Training manifests do not match the fixed temporal model contract.")
	var use_engine := String(model_manifest.get("engine", ENGINE_MNN))
	var caps := capabilities()
	var capture_ready := bool((caps["capture"] as Dictionary).get("available", false))
	var backend_ready := bool((caps["backend"] as Dictionary).get("available", false))
	if not (capture_ready and backend_ready and bool(_recovery.get("ok", false))):
		return _fail("backend_unavailable", "Trainable capture and the requested engine must both be available.", caps)
	var declared_labels: Variant = model_manifest.get("labels", null)
	var label_set: Dictionary = {}
	for label_value in declared_labels as Array:
		if typeof(label_value) != TYPE_STRING or String(label_value).is_empty() or label_set.has(String(label_value)):
			return _fail("invalid_model_manifest", "Model labels must be unique nonempty strings.")
		label_set[String(label_value)] = true
	var feature_hash := _temporal_feature_hash(feature_manifest)
	var model_hash := Contracts.snapshot_hash(model_manifest)
	var evidence_by_id: Dictionary = {}
	for value in evidence:
		if typeof(value) != TYPE_DICTIONARY:
			return _fail("invalid_evidence", "Every evidence record must be a dictionary.")
		var record: Dictionary = value
		var evidence_error := Contracts.validate_evidence(record)
		if evidence_error != "":
			return _fail(evidence_error, "Evidence failed validation.")
		if String(record["skill_id"]) != skill_id or String(record["feature_manifest_hash"]) != feature_hash:
			return _fail("manifest_evidence_mismatch", "Evidence belongs to a different skill or feature manifest.")
		var tensor_error := _validate_motion_tensor_reference(record)
		if tensor_error != "":
			return _fail(tensor_error, "Evidence does not reference an intact ordered motion tensor.")
		if evidence_by_id.has(String(record["evidence_id"])):
			return _fail("duplicate_evidence_id", "Evidence ids must be unique.")
		evidence_by_id[String(record["evidence_id"])] = record.duplicate(true)
		if not label_set.has(String(record["label"])):
			return _fail("label_manifest_mismatch", "Evidence label is absent from the immutable model label order.")
	var snapshot_id := _next_id("snapshot")
	var snapshot := {"version": Contracts.V_SNAPSHOT, "snapshot_id": snapshot_id,
		"skill_id": skill_id, "feature_manifest_hash": feature_hash,
		"model_manifest_hash": model_hash, "split": split.duplicate(true)}
	var snapshot_error := Contracts.validate_snapshot(snapshot, evidence_by_id)
	if snapshot_error != "":
		return _fail(snapshot_error, "Dataset split failed validation.")
	for record in evidence_by_id.values():
		var saved_evidence: Dictionary = _store.save_evidence(record)
		if not bool(saved_evidence.get("ok", false)):
			return _fail(String(saved_evidence.get("error", "persistence_failure")), "Evidence could not be persisted.")
	var saved_snapshot: Dictionary = _store.save_snapshot(snapshot, evidence_by_id)
	if not bool(saved_snapshot.get("ok", false)):
		return _fail(String(saved_snapshot.get("error", "persistence_failure")), "Snapshot could not be persisted.")
	var backend_cap: Dictionary = caps["backend"]
	var candidate_id := _next_id("candidate")
	var candidate := {"version": Contracts.V_CANDIDATE, "candidate_id": candidate_id,
		"skill_id": skill_id, "revision_id": _next_id("revision"), "snapshot_id": snapshot_id,
		"dataset_hash": Contracts.snapshot_hash({"snapshot": snapshot, "evidence": evidence_by_id}),
		"feature_manifest_hash": feature_hash, "model_manifest_hash": model_hash,
		"backend_id": String(backend_cap.get("provider", "unknown")),
		"backend_version": String(backend_cap.get("runtime", {}).get("trainer_version", "unknown")),
		"engine": use_engine,
		"state": "training", "update_count": 0, "created_at_usec": Time.get_ticks_usec(),
		"feature_manifest": feature_manifest.duplicate(true), "model_manifest": model_manifest.duplicate(true)}
	var saved_candidate: Dictionary = _store.save_candidate(candidate)
	if not bool(saved_candidate.get("ok", false)):
		return _fail(String(saved_candidate.get("error", "persistence_failure")), "Candidate could not be persisted.")
	var optimizer_ids: Array = []
	optimizer_ids.append_array(split.get("training", []) as Array)
	optimizer_ids.append_array(split.get("validation", []) as Array)
	var optimizer_evidence: Dictionary = {}
	for evidence_id in optimizer_ids:
		optimizer_evidence[String(evidence_id)] = evidence_by_id[String(evidence_id)].duplicate(true)
	var optimizer_split := {"training": (split["training"] as Array).duplicate(),
		"validation": (split["validation"] as Array).duplicate()}
	var request := {"schema_version": 1, "candidate_id": candidate_id,
		"revision_id": candidate["revision_id"], "snapshot_id": snapshot_id,
		"dataset_hash": candidate["dataset_hash"], "feature_manifest": feature_manifest,
		"feature_manifest_sha256": feature_hash, "model_manifest": model_manifest,
		"model_sha256": model_hash, "split": optimizer_split, "evidence": optimizer_evidence}
	var response := _as_dictionary(_backend.call("learning_train", request), "invalid_training_response")
	if not bool(response.get("ok", false)):
		candidate["state"] = "failed"
		candidate["error"] = response.get("error", {"code": "training_rejected"})
		_store.save_candidate(candidate)
		return _fail(_response_error_code(response), "Native training request was rejected.", response)
	var job_id := String(response.get("job_id", ""))
	if not Contracts.safe_id(job_id):
		candidate["state"] = "failed"
		candidate["error"] = {"code": "invalid_job_id"}
		_store.save_candidate(candidate)
		return _fail("invalid_job_id", "Native backend did not return a valid job id.")
	candidate["job_id"] = job_id
	var saved_job_candidate: Dictionary = _store.save_candidate(candidate)
	if not bool(saved_job_candidate.get("ok", false)):
		_backend.call("learning_cancel", job_id)
		return _fail(String(saved_job_candidate.get("error", "persistence_failure")),
			"Accepted native job was cancelled because its identity could not be persisted.")
	_jobs[job_id] = {"candidate": candidate.duplicate(true), "snapshot": snapshot.duplicate(true)}
	_jobs[job_id]["consent_keys"] = _consent_keys_for_evidence(evidence_by_id)
	_emit_state()
	return {"ok": true, "job_id": job_id, "candidate_id": candidate_id,
		"revision_id": candidate["revision_id"]}


func accept_backend_result(result_value: Variant) -> Dictionary:
	var result := _as_dictionary(result_value, "invalid_training_result")
	var job_id := String(result.get("job_id", ""))
	if not _jobs.has(job_id):
		return _fail("unknown_job", "Training result does not belong to an active job.")
	var job: Dictionary = _jobs[job_id]
	var candidate: Dictionary = job["candidate"]
	if String(result.get("candidate_id", "")) != String(candidate["candidate_id"]) \
			or String(result.get("revision_id", "")) != String(candidate["revision_id"]) \
			or String(result.get("dataset_hash", "")) != String(candidate["dataset_hash"]):
		return _terminal_job_failure(job_id, candidate, "stale_training_result",
			"Training result does not match its immutable request.")
	if not bool(result.get("ok", false)):
		return _terminal_job_failure(job_id, candidate, _response_error_code(result),
			"Native training failed.", result)
	if not _positive_int(result.get("update_count", null)):
		return _terminal_job_failure(job_id, candidate, "no_verified_weight_updates",
			"Backend did not report real optimizer updates.")
	var artifact_hash := String(result.get("artifact_sha256", ""))
	var model_hash := String(result.get("model_sha256", ""))
	var feature_hash := String(result.get("feature_manifest_sha256", ""))
	if not Contracts.valid_sha256(artifact_hash) or model_hash != String(candidate["model_manifest_hash"]) \
			or feature_hash != String(candidate["feature_manifest_hash"]):
		return _terminal_job_failure(job_id, candidate, "backend_manifest_mismatch",
			"Backend result does not match the immutable manifests.")
	var artifact_path := String(result.get("artifact_path", ""))
	if not FileAccess.file_exists(artifact_path):
		return _terminal_job_failure(job_id, candidate, "artifact_unavailable",
			"Backend artifact is not visible in app-private storage.")
	if FileAccess.get_sha256(artifact_path) != artifact_hash:
		return _terminal_job_failure(job_id, candidate, "artifact_hash_mismatch",
			"Backend artifact bytes do not match its hash.")
	candidate["state"] = "ready"
	candidate["update_count"] = int(result["update_count"])
	candidate["training_metrics"] = _training_metrics_from_result(result,
		int(result["update_count"]))
	candidate["artifact_hash"] = artifact_hash
	candidate["artifact_path"] = artifact_path
	candidate["completed_at_usec"] = Time.get_ticks_usec()
	var saved: Dictionary = _store.save_candidate(candidate)
	if not bool(saved.get("ok", false)):
		_remember_terminal_job(job_id, candidate)
		_jobs.erase(job_id)
		_emit_state()
		return _fail(String(saved.get("error", "persistence_failure")), "Candidate could not be persisted.")
	_remember_terminal_job(job_id, candidate)
	_jobs.erase(job_id)
	candidate_ready.emit(candidate.duplicate(true))
	_emit_state()
	return {"ok": true, "candidate": candidate.duplicate(true)}


func _training_metrics_from_result(result: Dictionary, update_count: int) -> Dictionary:
	# Diagnostics only. These fields never participate in model/policy hashes or
	# acceptance. Unknown, non-finite, or out-of-range backend values are omitted.
	var metrics := {"schema_version": 1, "optimization_steps": update_count}
	var epochs: Variant = result.get("epochs_completed", null)
	if _nonnegative_int(epochs): metrics["epochs_completed"] = int(epochs)
	for key in ["initial_train_loss", "initial_validation_loss", "best_validation_loss",
			"final_train_loss", "weight_delta_l2"]:
		var value: Variant = result.get(key, null)
		if _finite_metric(value, 0.0, INF): metrics[key] = float(value)
	var accuracy: Variant = result.get("best_validation_accuracy", null)
	if _finite_metric(accuracy, 0.0, 1.0):
		metrics["best_validation_accuracy"] = float(accuracy)
	return metrics


func _on_backend_progress(value: Dictionary) -> void:
	var job_id := String(value.get("job_id", ""))
	if not _jobs.has(job_id):
		return
	var candidate: Dictionary = (_jobs[job_id] as Dictionary)["candidate"]
	if String(value.get("candidate_id", "")) != String(candidate["candidate_id"]) \
			or String(value.get("revision_id", "")) != String(candidate["revision_id"]) \
			or String(value.get("dataset_hash", "")) != String(candidate["dataset_hash"]):
		return
	training_progress.emit(value.duplicate(true))


func _on_backend_result(value: Dictionary) -> void:
	var job_id := String(value.get("job_id", ""))
	if not _jobs.has(job_id) and _terminal_jobs.has(job_id):
		var terminal: Dictionary = _terminal_jobs[job_id]
		if String(value.get("candidate_id", "")) == String(terminal["candidate_id"]) \
				and String(value.get("revision_id", "")) == String(terminal["revision_id"]) \
				and String(value.get("dataset_hash", "")) == String(terminal["dataset_hash"]):
			return
	accept_backend_result(value)


func cancel_training(job_id: String) -> Dictionary:
	if not _jobs.has(job_id):
		return _fail("unknown_job", "No active training job has this id.")
	if _backend == null or not _backend.has_method("learning_cancel"):
		return _fail("cancel_unavailable", "Backend cannot acknowledge cancellation.")
	var response := _as_dictionary(_backend.call("learning_cancel", job_id), "invalid_cancel_response")
	if not bool(response.get("ok", false)):
		return _fail(_response_error_code(response), "Backend did not acknowledge cancellation.", response)
	var job: Dictionary = _jobs[job_id]
	var candidate: Dictionary = job["candidate"]
	candidate["state"] = "cancelled"
	candidate["cancelled_at_usec"] = Time.get_ticks_usec()
	var saved: Dictionary = _store.save_candidate(candidate)
	_remember_terminal_job(job_id, candidate)
	_jobs.erase(job_id)
	_emit_state()
	if not bool(saved.get("ok", false)):
		return _fail(String(saved.get("error", "persistence_failure")), "Cancelled candidate could not be persisted.")
	return {"ok": true, "job_id": job_id, "state": "cancelled"}


func _exit_tree() -> void:
	if _backend == null or not _backend.has_method("learning_cancel"):
		return
	for job_id in _jobs.keys():
		_backend.call("learning_cancel", String(job_id))


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_cancel_all_jobs("application_paused")
		if _evaluation_active: _evaluation_abort_reason = "application_paused"


func _process(_delta: float) -> void:
	if _evaluation_active:
		for key in _evaluation_consent_keys:
			if not bool(_consent_resolver.call(key)):
				_evaluation_abort_reason = "consent_revoked"
				break
	for job_id in _jobs.keys():
		var job: Dictionary = _jobs[job_id]
		for key in job.get("consent_keys", []) as Array:
			if not bool(_consent_resolver.call(String(key))):
				cancel_training(String(job_id))
				return


func _cancel_all_jobs(_reason: String) -> void:
	for job_id in _jobs.keys().duplicate():
		cancel_training(String(job_id))


func _consent_keys_for_evidence(evidence_by_id: Dictionary) -> Array[String]:
	var found: Dictionary = {}
	for value in evidence_by_id.values():
		var source := String((value as Dictionary).get("source", ""))
		if source == "motion": found[CONSENT_BODY] = true
		elif source == "mic": found[CONSENT_VOICE] = true
	var out: Array[String] = []
	for key in found: out.append(String(key))
	return out


## Runs the sealed test set one bounded native prediction per rendered frame.
## Thresholds and acceptance limits come only from the candidate's immutable
## pre-training model manifest; the final test cannot tune either policy.
func evaluate_candidate_from_heldout(skill_id: String, candidate_id: String) -> Dictionary:
	if _evaluation_active:
		return _fail("evaluation_busy", "Only one held-out evaluation may run at a time.")
	if _store == null or _backend == null or not _backend.has_method("learning_predict"):
		return _fail("prediction_unavailable", "A real candidate prediction backend is required.")
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, candidate_id)
	if not bool(loaded_candidate.get("ok", false)):
		return _fail(String(loaded_candidate.get("error", "candidate_not_found")), "Candidate is unavailable.")
	var candidate: Dictionary = loaded_candidate["value"]
	if String(candidate.get("state", "")) != "ready":
		return _fail("candidate_not_ready", "Only a verified ready candidate can run held-out inference.")
	var active_pointer: Dictionary = _store.load_active(skill_id)
	if bool(active_pointer.get("ok", false)) \
			and String((active_pointer["value"] as Dictionary).get("revision_id", "")) != String(candidate["revision_id"]):
		return _fail("regression_evaluation_not_supported",
			"Replacing an active model requires measured old-skill regression coverage.")
	if not bool(active_pointer.get("ok", false)) and String(active_pointer.get("error", "")) != "not_found":
		return _fail("active_lineage_unavailable", "Existing active-model lineage could not be checked.")
	var feature_manifest: Dictionary = candidate.get("feature_manifest", {})
	var model_manifest: Dictionary = candidate.get("model_manifest", {})
	var manifest_error := _validate_temporal_manifests(feature_manifest, model_manifest)
	if manifest_error != "" or _temporal_feature_hash(feature_manifest) != String(candidate["feature_manifest_hash"]) \
			or Contracts.snapshot_hash(model_manifest) != String(candidate["model_manifest_hash"]):
		return _fail("candidate_manifest_mismatch", "Candidate manifests are missing, unsupported, or modified.")
	var loaded_snapshot: Dictionary = _store.load_snapshot(skill_id, String(candidate["snapshot_id"]))
	var loaded_evidence: Dictionary = _store.load_evidence(skill_id)
	if not bool(loaded_snapshot.get("ok", false)) or not bool(loaded_evidence.get("ok", false)):
		return _fail("lineage_unavailable", "Candidate snapshot or evidence is unavailable.")
	var snapshot_value: Dictionary = loaded_snapshot["value"]
	var evidence_by_id: Dictionary = {}
	for value in loaded_evidence["records"] as Array:
		if typeof(value) == TYPE_DICTIONARY:
			evidence_by_id[String((value as Dictionary).get("evidence_id", ""))] = value
	var snapshot_error := Contracts.validate_snapshot(snapshot_value, evidence_by_id)
	if snapshot_error != "":
		return _fail(snapshot_error, "Persisted held-out lineage failed validation.")
	var test_ids: Array = (snapshot_value.get("split", {}) as Dictionary).get("test", [])
	if test_ids.is_empty():
		return _fail("empty_test_split", "The sealed test split contains no trials.")
	_evaluation_active = true
	_evaluation_abort_reason = ""
	_evaluation_consent_keys = _consent_keys_for_evidence(evidence_by_id)
	var labels: Array = model_manifest["labels"]
	var action_label := String(model_manifest["action_label"])
	var background_label := String(model_manifest["background_label"])
	var policy: Dictionary = model_manifest["decision_policy"]
	var metrics := {"intended_correct": 0, "intended_attempts": 0,
		"confusable_false_activations": 0, "confusable_attempts": 0,
		"background_false_activations": 0, "background_duration_s": 0.0,
		"old_skill_regressions": 0, "old_skill_checks": 0}
	var heldout_trials: Array = []
	var group_set: Dictionary = {}
	var measured_predictions: Array = []
	var total_duration_s := 0.0
	for evidence_id in test_ids:
		# Native prediction is synchronous for one 900-float window. Yielding here
		# prevents a large sealed set from monopolizing the Godot main thread.
		await get_tree().process_frame
		if not _evaluation_abort_reason.is_empty():
			return _finish_evaluation(_fail(_evaluation_abort_reason,
				"Held-out evaluation stopped because foreground ownership ended."))
		var evidence: Dictionary = evidence_by_id.get(String(evidence_id), {})
		var prediction := _predict_heldout_window(candidate, evidence, labels)
		if not bool(prediction.get("ok", false)):
			return _finish_evaluation(prediction)
		var duration_s := float(int(evidence["ended_at_usec"]) - int(evidence["started_at_usec"])) / 1000000.0
		total_duration_s += duration_s
		var decision := _apply_decision_policy(prediction["probabilities"], labels, policy)
		var truth := String(evidence["label"])
		_accumulate_decision(metrics, truth, action_label, background_label, decision, duration_s)
		heldout_trials.append(String(evidence["trial_id"]))
		group_set[String(evidence["recording_group_id"])] = true
		measured_predictions.append({"evidence_id": String(evidence_id),
			"trial_id": String(evidence["trial_id"]), "label": truth,
			"prediction": String(decision["label"]), "rejected": bool(decision["rejected"]),
			"score": float(decision["score"]), "margin": float(decision["margin"])})
	var limits: Dictionary = (model_manifest["acceptance_limits"] as Dictionary).duplicate(true)
	var accepted := _meets_acceptance(metrics, limits)
	var groups: Array = group_set.keys()
	groups.sort()
	heldout_trials.sort()
	var report := {"version": Contracts.V_EVALUATION, "evaluation_id": _next_id("evaluation"),
		"evaluation_set_id": "%s-test" % String(snapshot_value["snapshot_id"]),
		"candidate_id": candidate["candidate_id"], "revision_id": candidate["revision_id"],
		"artifact_hash": candidate["artifact_hash"],
		"feature_manifest_hash": candidate["feature_manifest_hash"],
		"model_manifest_hash": candidate["model_manifest_hash"], "action_label": action_label,
		"accepted": accepted,
		"metrics": metrics, "acceptance_limits": limits,
		"tested_coverage": {"attempts": test_ids.size(),
			"recording_groups": groups.size(), "windows": test_ids.size(),
			"duration_s": total_duration_s,
			"scope": "measured held-out windows only; no long-term false-activation claim"},
		"heldout_trial_ids": heldout_trials, "heldout_recording_group_ids": groups,
		"measured_predictions": measured_predictions,
		"decision_policy": policy.duplicate(true), "measured_at_usec": Time.get_ticks_usec()}
	return _finish_evaluation(_record_evaluation(skill_id, candidate_id, report))


func _finish_evaluation(result: Dictionary) -> Dictionary:
	_evaluation_active = false
	_evaluation_abort_reason = ""
	_evaluation_consent_keys.clear()
	evaluation_completed.emit(result.duplicate(true))
	return result


func cancel_evaluation(reason: String = "cancelled") -> Dictionary:
	if not _evaluation_active:
		return _fail("evaluation_idle", "No held-out evaluation is active.")
	_evaluation_abort_reason = reason if Contracts.safe_id(reason) else "cancelled"
	return {"ok": true, "state": "cancelling", "reason": _evaluation_abort_reason}


## Returns the immutable sealed-test evidence ids for one persisted candidate.
## This supports retrying a technical evaluation failure without training a new
## model or asking the user to record replacement held-outs.
func candidate_test_evidence_ids(skill_id: String, candidate_id: String) -> Dictionary:
	if _store == null or not Contracts.safe_id(skill_id) or not Contracts.safe_id(candidate_id):
		return _fail("invalid_candidate_identity", "Candidate test lineage is unavailable.")
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, candidate_id)
	if not bool(loaded_candidate.get("ok", false)):
		return _fail(String(loaded_candidate.get("error", "candidate_not_found")),
			"Candidate test lineage is unavailable.")
	var candidate: Dictionary = loaded_candidate["value"]
	if String(candidate.get("state", "")) != "ready":
		return _fail("candidate_not_ready", "Only a ready candidate can retry held-out measurement.")
	var loaded_snapshot: Dictionary = _store.load_snapshot(skill_id, String(candidate.get("snapshot_id", "")))
	if not bool(loaded_snapshot.get("ok", false)):
		return _fail(String(loaded_snapshot.get("error", "snapshot_not_found")),
			"Candidate test lineage is unavailable.")
	var split: Variant = (loaded_snapshot["value"] as Dictionary).get("split", null)
	if typeof(split) != TYPE_DICTIONARY or typeof((split as Dictionary).get("test", null)) != TYPE_ARRAY \
			or ((split as Dictionary)["test"] as Array).is_empty():
		return _fail("empty_test_split", "Candidate has no sealed test evidence.")
	var model_manifest: Dictionary = candidate.get("model_manifest", {})
	return {"ok": true, "candidate_id": candidate_id,
		"evidence_ids": ((split as Dictionary)["test"] as Array).duplicate(),
		"action_label": String(model_manifest.get("action_label", "")),
		"legacy_action_semantics": not model_manifest.has("action_label")}


## Creates a new immutable candidate lineage for a trained legacy artifact whose
## manifest predates explicit action semantics. The source candidate, artifact,
## thresholds, evidence, and split remain untouched; this does not train or
## reuse a legacy evaluation report.
func migrate_legacy_action_candidate(skill_id: String, source_candidate_id: String,
		action_label: String) -> Dictionary:
	if _store == null or not Contracts.safe_id(skill_id) or not Contracts.safe_id(source_candidate_id):
		return _fail("invalid_candidate_identity", "Legacy candidate migration requires valid identities.")
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, source_candidate_id)
	if not bool(loaded_candidate.get("ok", false)):
		return _fail(String(loaded_candidate.get("error", "candidate_not_found")),
			"Legacy candidate is unavailable.")
	var source: Dictionary = loaded_candidate["value"]
	if String(source.get("skill_id", "")) != skill_id or String(source.get("state", "")) not in ["ready", "evaluated", "rejected"]:
		return _fail("candidate_not_migratable", "Only a completed trained candidate can be migrated.")
	var source_model_value: Variant = source.get("model_manifest", null)
	var feature_value: Variant = source.get("feature_manifest", null)
	if typeof(source_model_value) != TYPE_DICTIONARY or typeof(feature_value) != TYPE_DICTIONARY:
		return _fail("candidate_manifest_mismatch", "Legacy candidate manifests are unavailable.")
	var source_model: Dictionary = source_model_value
	if source_model.has("action_label"):
		return _fail("candidate_not_legacy", "Candidate already declares immutable action semantics.")
	var labels_value: Variant = source_model.get("labels", null)
	var background := String(source_model.get("background_label", ""))
	if action_label != "target" or labels_value != ["target", "confusable", "background"] \
			or background != "background" \
			or source_model.get("target_labels", null) != ["target", "confusable"]:
		return _fail("unsupported_legacy_action_contract",
			"Migration applies only to the fixed target/confusable/background legacy contract.")
	if _temporal_feature_hash(feature_value) != String(source.get("feature_manifest_hash", "")) \
			or Contracts.snapshot_hash(source_model) != String(source.get("model_manifest_hash", "")):
		return _fail("candidate_manifest_mismatch", "Legacy candidate manifests no longer match their hashes.")
	var artifact_path := String(source.get("artifact_path", ""))
	if not FileAccess.file_exists(artifact_path) \
			or FileAccess.get_sha256(artifact_path) != String(source.get("artifact_hash", "")):
		return _fail("artifact_hash_mismatch", "Legacy candidate artifact is missing or changed.")
	var loaded_snapshot: Dictionary = _store.load_snapshot(skill_id, String(source.get("snapshot_id", "")))
	var loaded_evidence: Dictionary = _store.load_evidence(skill_id)
	if not bool(loaded_snapshot.get("ok", false)) or not bool(loaded_evidence.get("ok", false)):
		return _fail("lineage_unavailable", "Legacy snapshot or evidence is unavailable.")
	var source_snapshot: Dictionary = loaded_snapshot["value"]
	if String(source_snapshot.get("model_manifest_hash", "")) != String(source["model_manifest_hash"]) \
			or String(source_snapshot.get("feature_manifest_hash", "")) != String(source["feature_manifest_hash"]):
		return _fail("candidate_snapshot_mismatch", "Legacy snapshot does not match the source candidate.")
	var evidence_by_id: Dictionary = {}
	for value in loaded_evidence["records"] as Array:
		if typeof(value) == TYPE_DICTIONARY:
			evidence_by_id[String((value as Dictionary).get("evidence_id", ""))] = value
	var snapshot_error := Contracts.validate_snapshot(source_snapshot, evidence_by_id)
	if snapshot_error != "":
		return _fail(snapshot_error, "Legacy snapshot lineage failed validation.")
	var migrated_model := source_model.duplicate(true)
	migrated_model["action_label"] = action_label
	migrated_model["target_labels"] = [action_label]
	var manifest_error := _validate_temporal_manifests(feature_value, migrated_model)
	if manifest_error != "":
		return _fail(manifest_error, "Migrated manifest does not satisfy the fixed action contract.")
	var new_model_hash := Contracts.snapshot_hash(migrated_model)
	var migrated_snapshot := source_snapshot.duplicate(true)
	migrated_snapshot["snapshot_id"] = _next_id("snapshot-action")
	migrated_snapshot["model_manifest_hash"] = new_model_hash
	var migrated_snapshot_error := Contracts.validate_snapshot(migrated_snapshot, evidence_by_id)
	if migrated_snapshot_error != "":
		return _fail(migrated_snapshot_error, "Migrated snapshot lineage failed validation.")
	var saved_snapshot: Dictionary = _store.save_snapshot(migrated_snapshot, evidence_by_id)
	if not bool(saved_snapshot.get("ok", false)):
		return _fail(String(saved_snapshot.get("error", "persistence_failure")),
			"Migrated snapshot could not be persisted.")
	var migrated := source.duplicate(true)
	migrated["candidate_id"] = _next_id("candidate-action")
	migrated["revision_id"] = _next_id("revision-action")
	migrated["snapshot_id"] = migrated_snapshot["snapshot_id"]
	migrated["model_manifest_hash"] = new_model_hash
	migrated["model_manifest"] = migrated_model
	migrated["state"] = "ready"
	migrated["migration"] = {"version": "hexy/action-label-migration/1",
		"source_candidate_id": source["candidate_id"], "source_revision_id": source["revision_id"],
		"source_snapshot_id": source["snapshot_id"], "source_model_manifest_hash": source["model_manifest_hash"],
		"artifact_reused_without_training": true, "migrated_at_usec": Time.get_ticks_usec()}
	for key in ["evaluation_id", "error", "completed_at_usec", "cancelled_at_usec", "interrupted_at_usec"]:
		migrated.erase(key)
	var saved_candidate: Dictionary = _store.save_candidate(migrated)
	if not bool(saved_candidate.get("ok", false)):
		return _fail(String(saved_candidate.get("error", "persistence_failure")),
			"Migrated candidate could not be persisted.")
	return {"ok": true, "candidate": migrated.duplicate(true),
		"source_candidate_id": source_candidate_id, "requires_new_evaluation": true}


## Predicts one newly captured foreground window with the immutable active
## revision. This does not register the window as training or held-out evidence.
func predict_active_window(skill_id: String, evidence: Dictionary) -> Dictionary:
	if _store == null or _backend == null or not _backend.has_method("learning_predict"):
		return _fail("prediction_unavailable", "A real active-model prediction backend is required.")
	if not Contracts.safe_id(skill_id):
		return _fail("invalid_skill_id", "Skill id is invalid.")
	if not bool(_consent_resolver.call(CONSENT_BODY)):
		return _fail("body_consent_required", "Body-sensor consent was revoked before prediction.")
	var evidence_error := Contracts.validate_evidence(evidence)
	if evidence_error != "" or String(evidence.get("skill_id", "")) != skill_id \
			or String(evidence.get("provenance", "")) != "live" \
			or String(evidence.get("schema_id", "")) != MOTION_SCHEMA \
			or bool(evidence.get("unit_fixture", true)) \
			or String(evidence.get("label", "")) != "unlabeled-perform" \
			or String(evidence.get("label_provenance", "")) != "unlabeled_perform":
		return _fail("invalid_live_evidence", "Perform prediction requires one physical live motion window.")
	var loaded_active: Dictionary = _store.load_active(skill_id)
	if not bool(loaded_active.get("ok", false)):
		return _fail(String(loaded_active.get("error", "active_model_not_found")),
			"No verified active model is available for this skill.")
	var active: Dictionary = loaded_active["value"]
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, String(active["candidate_id"]))
	if not bool(loaded_candidate.get("ok", false)):
		return _fail(String(loaded_candidate.get("error", "candidate_not_found")),
			"The active candidate lineage is unavailable.")
	var candidate: Dictionary = loaded_candidate["value"]
	for key in ["revision_id", "candidate_id", "artifact_hash", "feature_manifest_hash", "model_manifest_hash"]:
		if String(candidate.get(key, "")) != String(active.get(key, "")):
			return _fail("active_candidate_mismatch", "Active pointer and candidate identities disagree.")
	if String(evidence.get("feature_manifest_hash", "")) != String(active["feature_manifest_hash"]):
		return _fail("perform_feature_manifest_mismatch",
			"Perform evidence does not match the active feature manifest.")
	if String(evidence.get("model_revision_id", "")) != String(active["revision_id"]):
		return _fail("perform_revision_mismatch", "Perform evidence belongs to another model revision.")
	var feature_manifest: Dictionary = candidate.get("feature_manifest", {})
	var model_manifest: Dictionary = candidate.get("model_manifest", {})
	if _validate_temporal_manifests(feature_manifest, model_manifest) != "" \
			or _temporal_feature_hash(feature_manifest) != String(active["feature_manifest_hash"]) \
			or Contracts.snapshot_hash(model_manifest) != String(active["model_manifest_hash"]):
		return _fail("active_manifest_mismatch", "Active model manifests are missing or changed.")
	candidate = candidate.duplicate(true)
	candidate["artifact_path"] = active["artifact_path"]
	candidate["artifact_hash"] = active["artifact_hash"]
	var labels: Array = model_manifest["labels"]
	var prediction := _predict_candidate_window(candidate, evidence, labels, "perform")
	if not bool(prediction.get("ok", false)):
		return prediction
	var decision := _apply_decision_policy(prediction["probabilities"], labels,
		model_manifest["decision_policy"])
	return {"ok": true, "candidate_id": active["candidate_id"],
		"revision_id": active["revision_id"], "artifact_hash": active["artifact_hash"],
		"prediction": decision["label"], "rejected": decision["rejected"],
		"score": decision["score"], "margin": decision["margin"],
		"probabilities": prediction["probabilities"].duplicate(),
		"diagnostics": (prediction.get("diagnostics", {}) as Dictionary).duplicate(true)}


func _predict_heldout_window(candidate: Dictionary, evidence: Dictionary, labels: Array) -> Dictionary:
	if String(evidence.get("provenance", "")) != "recording_heldout" \
			or bool(evidence.get("unit_fixture", true)) \
			or String(evidence.get("schema_id", "")) != MOTION_SCHEMA:
		return _fail("invalid_heldout_evidence", "Prediction accepts only registered physical held-out motion windows.")
	return _predict_candidate_window(candidate, evidence, labels, "heldout")


func _predict_candidate_window(candidate: Dictionary, evidence: Dictionary, labels: Array,
		context: String) -> Dictionary:
	var tensor_path := String(evidence.get("tensor_ref", ""))
	var tensor_hash := String(evidence.get("tensor_sha256", ""))
	if not Contracts.valid_sha256(tensor_hash) or not FileAccess.file_exists(tensor_path) \
			or FileAccess.get_sha256(tensor_path) != tensor_hash:
		return _fail("%s_tensor_unavailable" % context, "Motion tensor bytes are missing or changed.")
	var file := FileAccess.open(tensor_path, FileAccess.READ)
	if file == null or file.get_length() != 3600:
		return _fail("invalid_%s_tensor_size" % context, "Motion tensor must contain exactly 900 float32 values.")
	var bytes := file.get_buffer(3600)
	var values: Array = []
	values.resize(900)
	for index in 900:
		var number := bytes.decode_float(index * 4)
		if not is_finite(number) or absf(number) > 1000000.0:
			return _fail("invalid_%s_tensor_value" % context, "Motion tensor contains an invalid numeric value.")
		values[index] = number
	var request := _build_prediction_request(candidate, values)
	var response := _as_dictionary(_backend.call("learning_predict", request), "invalid_prediction_response")
	if not bool(response.get("ok", false)):
		return _fail(_response_error_code(response), "Native candidate prediction failed.", response)
	if String(response.get("candidate_id", "")) != String(candidate["candidate_id"]) \
			or String(response.get("revision_id", "")) != String(candidate["revision_id"]) \
			or String(response.get("artifact_sha256", "")) != String(candidate["artifact_hash"]) \
			or String(response.get("model_sha256", "")) != String(candidate["model_manifest_hash"]) \
			or String(response.get("feature_manifest_sha256", "")) != String(candidate["feature_manifest_hash"]) \
			or String(response.get("schema_id", "")) != MOTION_SCHEMA:
		return _fail("prediction_identity_mismatch", "Prediction does not match the immutable candidate.")
	var probabilities_value: Variant = response.get("probabilities", null)
	if typeof(probabilities_value) != TYPE_ARRAY or (probabilities_value as Array).size() != labels.size():
		return _fail("invalid_prediction_probabilities", "Prediction probability count does not match label order.")
	var probabilities: Array = probabilities_value
	var total := 0.0
	var best_index := 0
	for index in probabilities.size():
		var value: Variant = probabilities[index]
		if typeof(value) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(value)) \
				or float(value) < 0.0 or float(value) > 1.0:
			return _fail("invalid_prediction_probabilities", "Prediction returned an invalid probability.")
		total += float(value)
		if float(value) > float(probabilities[best_index]): best_index = index
	if absf(total - 1.0) > 0.01 or not _nonnegative_json_int(response.get("predicted_class", null)) \
			or int(response["predicted_class"]) != best_index:
		return _fail("invalid_prediction_probabilities", "Prediction class and normalized probabilities disagree.")
	# Diagnostics are display-only; no decision below ever reads them.
	var diagnostics: Dictionary = response.get("diagnostics", {}) 		if typeof(response.get("diagnostics", null)) == TYPE_DICTIONARY else {}
	return {"ok": true, "probabilities": probabilities.duplicate(),
		"diagnostics": diagnostics.duplicate(true)}


func _apply_decision_policy(probabilities: Array, labels: Array, policy: Dictionary) -> Dictionary:
	var best := 0
	var second := -1
	for index in probabilities.size():
		if float(probabilities[index]) > float(probabilities[best]):
			second = best
			best = index
		elif index != best and (second < 0 or float(probabilities[index]) > float(probabilities[second])):
			second = index
	var score := float(probabilities[best])
	var runner_up := float(probabilities[second]) if second >= 0 else 0.0
	var margin := score - runner_up
	var rejected := score < float(policy["min_confidence"]) or margin < float(policy["min_margin"])
	return {"label": String(policy["rejection_label"]) if rejected else String(labels[best]),
		"rejected": rejected, "score": score, "margin": margin}


func _build_prediction_request(candidate: Dictionary, values: Array) -> Dictionary:
	return {"candidate_id": candidate["candidate_id"], "revision_id": candidate["revision_id"],
		"artifact_path": candidate["artifact_path"], "artifact_sha256": candidate["artifact_hash"],
		"model_sha256": candidate["model_manifest_hash"],
		"feature_manifest_sha256": candidate["feature_manifest_hash"],
		"engine": String(candidate.get("engine", ENGINE_MNN)),
		"schema_id": MOTION_SCHEMA, "values": values}


func _accumulate_decision(metrics: Dictionary, truth: String, action_label: String, background: String,
		decision: Dictionary, duration_s: float) -> void:
	var rejected := bool(decision["rejected"])
	var prediction := String(decision["label"])
	if truth == background:
		metrics["background_duration_s"] = float(metrics["background_duration_s"]) + duration_s
		if not rejected and prediction == action_label:
			metrics["background_false_activations"] = int(metrics["background_false_activations"]) + 1
	elif truth == action_label:
		metrics["intended_attempts"] = int(metrics["intended_attempts"]) + 1
		if not rejected and prediction == action_label:
			metrics["intended_correct"] = int(metrics["intended_correct"]) + 1
	else:
		metrics["confusable_attempts"] = int(metrics["confusable_attempts"]) + 1
		if not rejected and prediction == action_label:
			metrics["confusable_false_activations"] = int(metrics["confusable_false_activations"]) + 1


func _meets_acceptance(metrics: Dictionary, limits: Dictionary) -> bool:
	if int(metrics["intended_attempts"]) <= 0 or int(metrics["confusable_attempts"]) <= 0 \
			or float(metrics["background_duration_s"]) <= 0.0:
		return false
	var recall := float(metrics["intended_correct"]) / float(metrics["intended_attempts"])
	var confusable := float(metrics["confusable_false_activations"]) / float(metrics["confusable_attempts"])
	var background_hour := float(metrics["background_false_activations"]) * 3600.0 / float(metrics["background_duration_s"])
	var regression := 0.0 if int(metrics["old_skill_checks"]) == 0 else \
		float(metrics["old_skill_regressions"]) / float(metrics["old_skill_checks"])
	return recall >= float(limits["min_intended_recall"]) \
		and confusable <= float(limits["max_confusable_false_rate"]) \
		and background_hour <= float(limits["max_background_false_activations_per_hour"]) \
		and regression <= float(limits["max_old_skill_regression_rate"])


func _record_evaluation(skill_id: String, candidate_id: String, report: Dictionary) -> Dictionary:
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, candidate_id)
	if not bool(loaded_candidate.get("ok", false)):
		return _fail(String(loaded_candidate.get("error", "candidate_not_found")), "Candidate is unavailable.")
	var candidate: Dictionary = loaded_candidate["value"]
	if String(candidate.get("state", "")) != "ready":
		return _fail("candidate_not_ready", "Only a verified ready candidate can be evaluated.")
	var loaded_snapshot: Dictionary = _store.load_snapshot(skill_id, String(candidate["snapshot_id"]))
	var loaded_evidence: Dictionary = _store.load_evidence(skill_id)
	if not bool(loaded_snapshot.get("ok", false)) or not bool(loaded_evidence.get("ok", false)):
		return _fail("lineage_unavailable", "Candidate snapshot or evidence is unavailable.")
	var evidence_by_id: Dictionary = {}
	for value in loaded_evidence["records"] as Array:
		evidence_by_id[String((value as Dictionary)["evidence_id"])] = value
	var model_manifest: Dictionary = candidate.get("model_manifest", {})
	if Contracts.snapshot_hash(report.get("acceptance_limits", {})) \
			!= Contracts.snapshot_hash(model_manifest.get("acceptance_limits", {})) \
			or Contracts.snapshot_hash(report.get("decision_policy", {})) \
			!= Contracts.snapshot_hash(model_manifest.get("decision_policy", {})):
		return _fail("evaluation_policy_mismatch",
			"Evaluation policy and acceptance limits must match the immutable candidate manifest.")
	var measured_error := _validate_measured_report(report, loaded_snapshot["value"],
		evidence_by_id, model_manifest)
	if measured_error != "":
		return _fail(measured_error, "Evaluation metrics do not derive from its per-window predictions.")
	var error := Contracts.validate_evaluation(report, candidate, evidence_by_id, loaded_snapshot["value"])
	if error != "":
		return _fail(error, "Evaluation report failed validation.")
	var saved_report: Dictionary = _store.save_evaluation(skill_id, candidate_id, report)
	if not bool(saved_report.get("ok", false)):
		return _fail(String(saved_report.get("error", "persistence_failure")), "Evaluation could not be persisted.")
	candidate["state"] = "evaluated" if bool(report["accepted"]) else "rejected"
	candidate["evaluation_id"] = String(report["evaluation_id"])
	var saved_candidate: Dictionary = _store.save_candidate(candidate)
	if not bool(saved_candidate.get("ok", false)):
		return _fail(String(saved_candidate.get("error", "persistence_failure")), "Evaluated candidate could not be persisted.")
	return {"ok": true, "accepted": bool(report["accepted"]),
		"candidate": candidate.duplicate(true), "report": report.duplicate(true)}


func _validate_measured_report(report: Dictionary, snapshot_value: Dictionary,
		evidence_by_id: Dictionary, model_manifest: Dictionary) -> String:
	var outputs_value: Variant = report.get("measured_predictions", null)
	var test_ids: Array = (snapshot_value.get("split", {}) as Dictionary).get("test", [])
	if typeof(outputs_value) != TYPE_ARRAY or (outputs_value as Array).size() != test_ids.size():
		return "measured_prediction_coverage_mismatch"
	var outputs_by_id: Dictionary = {}
	for value in outputs_value as Array:
		if typeof(value) != TYPE_DICTIONARY:
			return "invalid_measured_prediction"
		var output: Dictionary = value
		var evidence_id := String(output.get("evidence_id", ""))
		if evidence_id.is_empty() or outputs_by_id.has(evidence_id):
			return "invalid_measured_prediction"
		outputs_by_id[evidence_id] = output
	var labels: Array = model_manifest.get("labels", [])
	var label_set: Dictionary = {}
	for label in labels: label_set[String(label)] = true
	var background := String(model_manifest.get("background_label", ""))
	var action_label := String(model_manifest.get("action_label", ""))
	if String(report.get("action_label", "")) != action_label:
		return "action_label_mismatch"
	var policy: Dictionary = model_manifest.get("decision_policy", {})
	var rejection := String(policy.get("rejection_label", ""))
	var derived := {"intended_correct": 0, "intended_attempts": 0,
		"confusable_false_activations": 0, "confusable_attempts": 0,
		"background_false_activations": 0, "background_duration_s": 0.0,
		"old_skill_regressions": 0, "old_skill_checks": 0}
	var total_duration_s := 0.0
	for evidence_id in test_ids:
		var id := String(evidence_id)
		if not outputs_by_id.has(id) or not evidence_by_id.has(id):
			return "measured_prediction_lineage_mismatch"
		var evidence: Dictionary = evidence_by_id[id]
		var output: Dictionary = outputs_by_id[id]
		if String(output.get("trial_id", "")) != String(evidence["trial_id"]) \
				or String(output.get("label", "")) != String(evidence["label"]) \
				or typeof(output.get("rejected", null)) != TYPE_BOOL \
				or not _bounded_number(output.get("score", null), 0.0, 1.0) \
				or not _bounded_number(output.get("margin", null), 0.0, 1.0):
			return "invalid_measured_prediction"
		var prediction := String(output.get("prediction", ""))
		var rejected := bool(output["rejected"])
		var passes_policy := float(output["score"]) >= float(policy["min_confidence"]) \
			and float(output["margin"]) >= float(policy["min_margin"])
		if rejected == passes_policy or (rejected and prediction != rejection) \
				or (not rejected and not label_set.has(prediction)):
			return "measured_prediction_policy_mismatch"
		var duration_s := float(int(evidence["ended_at_usec"]) - int(evidence["started_at_usec"])) / 1000000.0
		total_duration_s += duration_s
		var truth := String(evidence["label"])
		if not label_set.has(truth):
			return "invalid_measured_prediction"
		_accumulate_decision(derived, truth, action_label, background,
			{"label": prediction, "rejected": rejected}, duration_s)
	var metrics_value: Variant = report.get("metrics", null)
	if typeof(metrics_value) != TYPE_DICTIONARY:
		return "missing_measured_metrics"
	var metrics: Dictionary = metrics_value
	for key in derived:
		if key == "background_duration_s":
			if not is_equal_approx(float(metrics.get(key, -1.0)), float(derived[key])):
				return "measured_metric_mismatch"
		elif int(metrics.get(key, -1)) != int(derived[key]):
			return "measured_metric_mismatch"
	var coverage: Dictionary = report.get("tested_coverage", {})
	if int(coverage.get("attempts", -1)) != test_ids.size() \
			or not is_equal_approx(float(coverage.get("duration_s", -1.0)), total_duration_s):
		return "measured_coverage_mismatch"
	return ""


func promote(skill_id: String, candidate_id: String) -> Dictionary:
	var loaded_candidate: Dictionary = _store.load_candidate(skill_id, candidate_id)
	if not bool(loaded_candidate.get("ok", false)):
		return loaded_candidate
	var candidate: Dictionary = loaded_candidate["value"]
	if String(candidate.get("state", "")) != "evaluated":
		return _fail("candidate_not_accepted", "Candidate has no accepted measured evaluation.")
	# Recheck at the activation boundary. Another candidate may have become
	# active after this candidate completed a first-model evaluation.
	var active_pointer: Dictionary = _store.load_active(skill_id)
	if bool(active_pointer.get("ok", false)) \
			and String((active_pointer["value"] as Dictionary).get("revision_id", "")) != String(candidate["revision_id"]):
		return _fail("regression_evaluation_not_supported",
			"Promotion cannot replace the current active model without measured old-skill regression coverage.")
	if not bool(active_pointer.get("ok", false)) and String(active_pointer.get("error", "")) != "not_found":
		return _fail("active_lineage_unavailable", "Current active-model lineage could not be checked.")
	var loaded_report: Dictionary = _store.load_evaluation(skill_id, candidate_id, String(candidate.get("evaluation_id", "")))
	if not bool(loaded_report.get("ok", false)):
		return _fail(String(loaded_report.get("error", "evaluation_not_found")), "Evaluation is unavailable.")
	var loaded_snapshot: Dictionary = _store.load_snapshot(skill_id, String(candidate["snapshot_id"]))
	var loaded_evidence: Dictionary = _store.load_evidence(skill_id)
	if not bool(loaded_snapshot.get("ok", false)) or not bool(loaded_evidence.get("ok", false)):
		return _fail("lineage_unavailable", "Promotion lineage is unavailable.")
	var evidence_by_id: Dictionary = {}
	for value in loaded_evidence["records"] as Array:
		evidence_by_id[String((value as Dictionary)["evidence_id"])] = value
	var report: Dictionary = loaded_report["value"]
	var model_manifest: Dictionary = candidate.get("model_manifest", {})
	if Contracts.snapshot_hash(report.get("acceptance_limits", {})) \
			!= Contracts.snapshot_hash(model_manifest.get("acceptance_limits", {})) \
			or Contracts.snapshot_hash(report.get("decision_policy", {})) \
			!= Contracts.snapshot_hash(model_manifest.get("decision_policy", {})):
		return _fail("evaluation_policy_mismatch",
			"Persisted evaluation policy no longer matches the immutable candidate manifest.")
	var measured_error := _validate_measured_report(report, loaded_snapshot["value"],
		evidence_by_id, model_manifest)
	if measured_error != "":
		return _fail(measured_error, "Persisted per-window evaluation no longer derives its reported metrics.")
	var validation_error := Contracts.validate_evaluation(report, candidate,
		evidence_by_id, loaded_snapshot["value"])
	if validation_error != "":
		return _fail(validation_error, "Persisted evaluation no longer passes promotion validation.")
	return _store.activate(candidate, report)


func rollback(skill_id: String) -> Dictionary:
	return _store.rollback(skill_id) if _store != null else _fail("not_bound", "Learning coordinator is not bound.")


func propose_teaching(evidence: Array, allowed_labels: Array[String]) -> Dictionary:
	for value in evidence:
		if typeof(value) != TYPE_DICTIONARY:
			return _fail("invalid_evidence", "Teaching evidence must be dictionaries.")
		var error := Contracts.validate_evidence(value as Dictionary)
		if error != "":
			return _fail(error, "Teaching evidence failed the learning contract.")
	return _teaching.select_proposal(evidence.duplicate(true), allowed_labels,
		_read_organism_context())


func organism_context_snapshot() -> Dictionary:
	return _read_organism_context().duplicate(true)


func _read_organism_context() -> Dictionary:
	if _organism_store == null or not _organism_store.has_method("get_character"):
		return {}
	var character: Variant = _organism_store.call("get_character")
	if character == null or not character.has_method("get_fly_state"):
		return {}
	var raw: Variant = character.call("get_fly_state")
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	var state: Dictionary = raw
	if typeof(state.get("kc_active", null)) != TYPE_ARRAY \
			or typeof(state.get("kc_count", null)) != TYPE_INT \
			or typeof(state.get("dominant_trigram", null)) != TYPE_STRING \
			or typeof(state.get("phase", null)) != TYPE_STRING:
		return {}
	var cells: Array = []
	for value in state["kc_active"] as Array:
		if typeof(value) != TYPE_INT or int(value) < 0:
			return {}
		cells.append(int(value))
	cells.sort()
	if int(state["kc_count"]) != cells.size():
		return {}
	var selected := {"version": "hexy/organism-learning-context/1", "kc_active": cells,
		"kc_count": cells.size(), "dominant_trigram": String(state["dominant_trigram"]),
		"phase": String(state["phase"])}
	selected["context_id"] = "orgctx-" + Contracts.snapshot_hash(selected).substr(0, 24)
	return selected


func record_action_attempt(event_id: String, binding_id: String, revision_id: String) -> Dictionary:
	if not Contracts.safe_id(event_id) or not Contracts.safe_id(binding_id) or not Contracts.safe_id(revision_id):
		return _fail("invalid_action_identity", "Action attempt identity is invalid.")
	var attempt_id := _next_id("attempt")
	var attempt := {"version": Contracts.V_ATTEMPT, "attempt_id": attempt_id,
		"event_id": event_id, "binding_id": binding_id, "revision_id": revision_id,
		"status": "requested", "requested_at_usec": Time.get_ticks_usec(),
		"executed_at_usec": null, "delivery_level": "none"}
	_attempts[attempt_id] = attempt
	return {"ok": true, "attempt": attempt.duplicate(true)}


func acknowledge_action(attempt_id: String, receipt: Dictionary) -> Dictionary:
	if not _attempts.has(attempt_id):
		return _fail("unknown_attempt", "Execution receipt has no matching attempt.")
	var attempt: Dictionary = _attempts[attempt_id]
	if String(attempt.get("status", "")) != "requested":
		return _fail("attempt_already_terminal", "An action attempt accepts only one terminal acknowledgement.")
	if String(receipt.get("attempt_id", "")) != attempt_id:
		return _fail("receipt_attempt_mismatch", "Execution receipt references another attempt.")
	for key in ["event_id", "binding_id", "revision_id"]:
		if String(receipt.get(key, "")) != String(attempt[key]):
			return _fail("receipt_identity_mismatch", "Execution receipt identity does not match the attempt.")
	var status := String(receipt.get("status", ""))
	var level := String(receipt.get("delivery_level", "none"))
	if status == "executed":
		if not ["physical_actuation", "software_confirmed"].has(level) \
				or not _positive_int(receipt.get("executed_at_usec", null)) \
				or int(receipt["executed_at_usec"]) < int(attempt["requested_at_usec"]):
			return _fail("invalid_execution_acknowledgement", "Executed requires actual delivery and execution time.")
		attempt["status"] = "executed"
		attempt["delivery_level"] = level
		attempt["executed_at_usec"] = int(receipt["executed_at_usec"])
	elif status in ["failed", "cancelled"]:
		attempt["status"] = status
		attempt["reason"] = String(receipt.get("reason", "unspecified"))
	else:
		return _fail("not_an_execution_acknowledgement", "Submitted or requested state is not execution.")
	_attempts[attempt_id] = attempt
	return {"ok": true, "executed": status == "executed", "attempt": attempt.duplicate(true)}


func snapshot() -> Dictionary:
	return {"capabilities": capabilities(), "active_jobs": _jobs.keys(),
		"pending_action_attempts": _attempts.size()}


func set_consent_resolver_for_test(resolver: Callable) -> void:
	_consent_resolver = resolver


func _next_id(prefix: String) -> String:
	_serial += 1
	var random_suffix := Crypto.new().generate_random_bytes(8).hex_encode()
	return "%s-%d-%d-%s" % [prefix, Time.get_ticks_usec(), _serial, random_suffix]


func _as_dictionary(value: Variant, failure_code: String) -> Dictionary:
	if typeof(value) == TYPE_DICTIONARY:
		return (value as Dictionary).duplicate(true)
	if typeof(value) == TYPE_STRING:
		var parsed: Variant = JSON.parse_string(String(value))
		if typeof(parsed) == TYPE_DICTIONARY:
			return parsed as Dictionary
	return {"ok": false, "available": false, "reason_code": failure_code,
		"error": {"code": failure_code}}


func _response_error_code(response: Dictionary) -> String:
	var value: Variant = response.get("error", {})
	return String((value as Dictionary).get("code", "backend_error")) if typeof(value) == TYPE_DICTIONARY else "backend_error"


func _terminal_job_failure(job_id: String, candidate: Dictionary, code: String,
		message: String, details: Dictionary = {}) -> Dictionary:
	candidate["state"] = "failed"
	candidate["error"] = {"code": code, "message": message}
	candidate["failed_at_usec"] = Time.get_ticks_usec()
	var saved: Dictionary = _store.save_candidate(candidate)
	_remember_terminal_job(job_id, candidate)
	_jobs.erase(job_id)
	_emit_state()
	if not bool(saved.get("ok", false)):
		return _fail("persistence_failure", "%s Candidate failure state could not be persisted." % message,
			{"terminal_code": code, "store_error": saved.get("error", "persistence_failure")})
	return _fail(code, message, details)


func _remember_terminal_job(job_id: String, candidate: Dictionary) -> void:
	_terminal_jobs[job_id] = {"candidate_id": String(candidate.get("candidate_id", "")),
		"revision_id": String(candidate.get("revision_id", "")),
		"dataset_hash": String(candidate.get("dataset_hash", ""))}
	_terminal_job_order.erase(job_id)
	_terminal_job_order.append(job_id)
	while _terminal_job_order.size() > 16:
		_terminal_jobs.erase(_terminal_job_order.pop_front())


func _validate_temporal_manifests(feature: Dictionary, model: Dictionary) -> String:
	if _normalized_temporal_feature_manifest(feature).is_empty():
		return "unsupported_feature_manifest"
	if String(model.get("architecture_id", "")) != TEMPORAL_ARCHITECTURE:
		return "unsupported_model_architecture"
	if model.has("engine") and not ENGINES.has(String(model.get("engine", ""))):
		return "invalid_engine"
	var labels_value: Variant = model.get("labels", null)
	if typeof(labels_value) != TYPE_ARRAY or (labels_value as Array).size() < 2:
		return "invalid_model_labels"
	var labels: Array = labels_value
	var label_set: Dictionary = {}
	for value in labels:
		if typeof(value) != TYPE_STRING or String(value).is_empty() or label_set.has(String(value)):
			return "invalid_model_labels"
		label_set[String(value)] = true
	var background := String(model.get("background_label", ""))
	if not label_set.has(background):
		return "invalid_background_label"
	var action_label := String(model.get("action_label", ""))
	if not label_set.has(action_label) or action_label == background:
		return "invalid_action_label"
	var targets_value: Variant = model.get("target_labels", null)
	if typeof(targets_value) != TYPE_ARRAY:
		return "invalid_target_labels"
	if (targets_value as Array).size() != 1 or typeof((targets_value as Array)[0]) != TYPE_STRING \
			or String((targets_value as Array)[0]) != action_label:
		return "invalid_target_labels"
	var policy_value: Variant = model.get("decision_policy", null)
	if typeof(policy_value) != TYPE_DICTIONARY:
		return "invalid_decision_policy"
	var policy: Dictionary = policy_value
	if String(policy.get("policy_id", "")) != "fixed-threshold-v1" \
			or not _bounded_number(policy.get("min_confidence", null), 0.0, 1.0) \
			or not _bounded_number(policy.get("min_margin", null), 0.0, 1.0):
		return "invalid_decision_policy"
	var rejection := String(policy.get("rejection_label", ""))
	if rejection.is_empty() or label_set.has(rejection):
		return "invalid_rejection_label"
	var limits_value: Variant = model.get("acceptance_limits", null)
	if typeof(limits_value) != TYPE_DICTIONARY:
		return "invalid_acceptance_limits"
	var limits: Dictionary = limits_value
	for key in ["min_intended_recall", "max_confusable_false_rate", "max_old_skill_regression_rate"]:
		if not _bounded_number(limits.get(key, null), 0.0, 1.0):
			return "invalid_acceptance_limits"
	var max_background: Variant = limits.get("max_background_false_activations_per_hour", null)
	if typeof(max_background) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(max_background)) \
			or float(max_background) < 0.0:
		return "invalid_acceptance_limits"
	return ""


## JSON stores all numbers as doubles, while a freshly constructed feature
## manifest uses integer Variants for its fixed dimensions and rates. Normalize
## only those strictly validated integer fields before hashing so a persisted
## manifest retains its original identity without changing intentional floats
## elsewhere (for example acceptance limits).
func _temporal_feature_hash(feature: Dictionary) -> String:
	var normalized := _normalized_temporal_feature_manifest(feature)
	return "" if normalized.is_empty() else Contracts.snapshot_hash(normalized)


func _normalized_temporal_feature_manifest(feature: Dictionary) -> Dictionary:
	var shape_value: Variant = feature.get("shape", null)
	if String(feature.get("schema_id", "")) != MOTION_SCHEMA \
			or String(feature.get("dtype", "")) != "float32_le" \
			or String(feature.get("layout", "")) != "CT1" \
			or typeof(shape_value) != TYPE_ARRAY or (shape_value as Array).size() != 3 \
			or not _json_int_equals((shape_value as Array)[0], 9) \
			or not _json_int_equals((shape_value as Array)[1], 100) \
			or not _json_int_equals((shape_value as Array)[2], 1) \
			or not _json_int_equals(feature.get("sample_count", null), 100) \
			or not _json_int_equals(feature.get("target_hz", null), 50) \
			or String(feature.get("normalization_id", "")) != "per-channel-population-v1" \
			or feature.get("channels", []) != MOTION_CHANNELS:
		return {}
	var normalized := feature.duplicate(true)
	normalized["shape"] = [9, 100, 1]
	normalized["sample_count"] = 100
	normalized["target_hz"] = 50
	return normalized


func _validate_motion_tensor_reference(evidence: Dictionary) -> String:
	if String(evidence.get("schema_id", "")) != MOTION_SCHEMA:
		return "unsupported_evidence_schema"
	var tensor_hash := String(evidence.get("tensor_sha256", ""))
	var tensor_path := String(evidence.get("tensor_ref", ""))
	if not Contracts.valid_sha256(tensor_hash):
		return "invalid_tensor_sha256"
	if not FileAccess.file_exists(tensor_path):
		return "tensor_unavailable"
	var file := FileAccess.open(tensor_path, FileAccess.READ)
	if file == null or file.get_length() != 3600:
		return "invalid_tensor_size"
	if FileAccess.get_sha256(tensor_path) != tensor_hash:
		return "tensor_hash_mismatch"
	return ""


func _bounded_number(value: Variant, minimum: float, maximum: float) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(value)) \
		and float(value) >= minimum and float(value) <= maximum


func _json_int_equals(value: Variant, expected: int) -> bool:
	return _nonnegative_json_int(value) and int(value) == expected


func _nonnegative_json_int(value: Variant) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(value)) \
		and floor(float(value)) == float(value) and int(value) >= 0


func _positive_int(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and not is_nan(float(value)) and not is_inf(float(value)) \
		and floor(float(value)) == float(value) and int(value) > 0


func _nonnegative_int(value: Variant) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and not is_nan(float(value)) and not is_inf(float(value)) \
		and floor(float(value)) == float(value) and int(value) >= 0


func _finite_metric(value: Variant, minimum: float, maximum: float) -> bool:
	return (typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT) \
		and not is_nan(float(value)) and not is_inf(float(value)) \
		and float(value) >= minimum and float(value) <= maximum


func _fail(code: String, message: String, details: Dictionary = {}) -> Dictionary:
	var error := {"ok": false, "error": {"code": code, "message": message}}
	if not details.is_empty():
		error["details"] = details.duplicate(true)
	learning_error.emit(error.duplicate(true))
	return error


func _emit_state() -> void:
	state_changed.emit(snapshot())
