class_name LearningContracts
extends RefCounted

## Pure validation and hashing for personal-learning records. Fixtures can
## exercise these contracts, but `unit_fixture` evidence is never promotable.

const V_EVIDENCE := "hexy/learning-evidence/1"
const V_SNAPSHOT := "hexy/learning-snapshot/1"
const V_CANDIDATE := "hexy/learning-candidate/1"
const V_EVALUATION := "hexy/learning-evaluation/2"
const V_ACTIVE := "hexy/learning-active/1"
const V_ATTEMPT := "hexy/learning-action-attempt/1"

const EVIDENCE_PROVENANCE := ["live", "recording_heldout"]
const LABEL_PROVENANCE := ["human_confirmed", "validated_external", "unlabeled_perform"]
const SPLIT_NAMES := ["training", "validation", "test"]
const CANDIDATE_STATES := ["training", "ready", "evaluated", "rejected", "cancelled", "failed"]
const HASH_LENGTH := 64


static func validate_evidence(value: Dictionary, allow_fixture: bool = false) -> String:
	if String(value.get("version", "")) != V_EVIDENCE:
		return "version_mismatch"
	for key in ["evidence_id", "trial_id", "skill_id", "recording_group_id", "source",
			"schema_id", "feature_manifest_hash", "model_revision_id", "label", "label_provenance", "provenance",
			"tensor_ref"]:
		if not _nonempty_string(value, key):
			return "missing_%s" % key
	for key in ["evidence_id", "trial_id", "skill_id", "recording_group_id"]:
		if not safe_id(String(value[key])):
			return "invalid_%s" % key
	if not EVIDENCE_PROVENANCE.has(String(value["provenance"])):
		return "invalid_provenance"
	if not LABEL_PROVENANCE.has(String(value["label_provenance"])):
		return "invalid_label_provenance"
	if not valid_sha256(String(value["feature_manifest_hash"])):
		return "invalid_feature_manifest_hash"
	if typeof(value.get("capture_quality", null)) != TYPE_DICTIONARY:
		return "invalid_capture_quality"
	var capture_quality: Dictionary = value["capture_quality"]
	if not ["valid", "degraded", "invalid"].has(String(capture_quality.get("status", ""))) \
			or typeof(capture_quality.get("flags", null)) != TYPE_ARRAY:
		return "invalid_capture_quality"
	if typeof(capture_quality.get("score", null)) != TYPE_FLOAT \
			and typeof(capture_quality.get("score", null)) != TYPE_INT:
		return "invalid_capture_quality"
	var quality := float(capture_quality["score"])
	if is_nan(quality) or is_inf(quality) or quality < 0.0 or quality > 1.0:
		return "invalid_capture_quality"
	if not _int_like(value.get("started_at_usec", null)) \
			or not _int_like(value.get("ended_at_usec", null)):
		return "invalid_capture_times"
	if int(value["started_at_usec"]) < 0 or int(value["ended_at_usec"]) <= int(value["started_at_usec"]):
		return "invalid_capture_times"
	if typeof(value.get("unit_fixture", null)) != TYPE_BOOL:
		return "missing_unit_fixture"
	if bool(value["unit_fixture"]) and not allow_fixture:
		return "fixture_is_not_physical_evidence"
	if String(capture_quality["status"]) != "valid" and not allow_fixture:
		return "capture_quality_not_valid"
	return ""


static func validate_snapshot(snapshot: Dictionary, evidence_by_id: Dictionary,
		allow_fixture: bool = false) -> String:
	if String(snapshot.get("version", "")) != V_SNAPSHOT:
		return "version_mismatch"
	for key in ["snapshot_id", "skill_id", "feature_manifest_hash", "model_manifest_hash"]:
		if not _nonempty_string(snapshot, key):
			return "missing_%s" % key
	if not safe_id(String(snapshot["snapshot_id"])) or not safe_id(String(snapshot["skill_id"])):
		return "invalid_id"
	if not valid_sha256(String(snapshot["feature_manifest_hash"])):
		return "invalid_feature_manifest_hash"
	if not valid_sha256(String(snapshot["model_manifest_hash"])):
		return "invalid_model_manifest_hash"
	var split: Variant = snapshot.get("split", null)
	if typeof(split) != TYPE_DICTIONARY:
		return "missing_split"
	var seen_ids: Dictionary = {}
	var groups_by_split: Dictionary = {}
	for split_name in SPLIT_NAMES:
		var ids: Variant = (split as Dictionary).get(split_name, null)
		if typeof(ids) != TYPE_ARRAY or (ids as Array).is_empty():
			return "empty_%s_split" % split_name
		var groups: Dictionary = {}
		for id_value in ids as Array:
			if typeof(id_value) != TYPE_STRING or not evidence_by_id.has(String(id_value)):
				return "unknown_evidence"
			var evidence: Dictionary = evidence_by_id[String(id_value)]
			var evidence_error := validate_evidence(evidence, allow_fixture)
			if evidence_error != "":
				return evidence_error
			if String(evidence.get("skill_id", "")) != String(snapshot["skill_id"]):
				return "skill_mismatch"
			if String(evidence.get("feature_manifest_hash", "")) != String(snapshot["feature_manifest_hash"]):
				return "feature_manifest_mismatch"
			if seen_ids.has(String(id_value)):
				return "evidence_reused_across_splits"
			seen_ids[String(id_value)] = true
			groups[String(evidence["recording_group_id"])] = true
		groups_by_split[split_name] = groups
	for left_index in SPLIT_NAMES.size():
		for right_index in range(left_index + 1, SPLIT_NAMES.size()):
			var left: Dictionary = groups_by_split[SPLIT_NAMES[left_index]]
			var right: Dictionary = groups_by_split[SPLIT_NAMES[right_index]]
			for group_id in left:
				if right.has(group_id):
					return "recording_group_reused_across_splits"
	for test_id in (split as Dictionary)["test"] as Array:
		if String((evidence_by_id[String(test_id)] as Dictionary).get("provenance", "")) != "recording_heldout":
			return "test_requires_heldout_recording"
	return ""


static func validate_candidate(candidate: Dictionary) -> String:
	if String(candidate.get("version", "")) != V_CANDIDATE:
		return "version_mismatch"
	for key in ["candidate_id", "skill_id", "revision_id", "snapshot_id", "dataset_hash",
			"feature_manifest_hash", "model_manifest_hash", "backend_id", "backend_version", "state"]:
		if not _nonempty_string(candidate, key):
			return "missing_%s" % key
	for key in ["candidate_id", "skill_id", "revision_id", "snapshot_id"]:
		if not safe_id(String(candidate[key])):
			return "invalid_%s" % key
	for key in ["dataset_hash", "feature_manifest_hash", "model_manifest_hash"]:
		if not valid_sha256(String(candidate[key])):
			return "invalid_%s" % key
	if not CANDIDATE_STATES.has(String(candidate["state"])):
		return "invalid_state"
	if not _int_like(candidate.get("update_count", null)) or int(candidate["update_count"]) < 0:
		return "invalid_update_count"
	var metrics_error := _validate_training_metrics(candidate)
	if not metrics_error.is_empty():
		return metrics_error
	var state := String(candidate["state"])
	if state in ["ready", "evaluated"]:
		if int(candidate["update_count"]) <= 0:
			return "no_verified_weight_updates"
		if not valid_sha256(String(candidate.get("artifact_hash", ""))):
			return "invalid_artifact_hash"
		if not _nonempty_string(candidate, "artifact_path"):
			return "missing_artifact_path"
	return ""


static func _validate_training_metrics(candidate: Dictionary) -> String:
	if not candidate.has("training_metrics"):
		return ""
	if typeof(candidate["training_metrics"]) != TYPE_DICTIONARY:
		return "invalid_training_metrics"
	var metrics: Dictionary = candidate["training_metrics"]
	var allowed := {
		"schema_version": true,
		"optimization_steps": true,
		"epochs_completed": true,
		"initial_train_loss": true,
		"initial_validation_loss": true,
		"best_validation_loss": true,
		"best_validation_accuracy": true,
		"final_train_loss": true,
		"weight_delta_l2": true,
	}
	for key: Variant in metrics.keys():
		if typeof(key) != TYPE_STRING or not allowed.has(String(key)):
			return "invalid_training_metrics"
	if not _int_like(metrics.get("schema_version", null)) \
			or int(metrics["schema_version"]) != 1:
		return "invalid_training_metrics"
	if not _positive_int(metrics.get("optimization_steps", null)) \
			or int(metrics["optimization_steps"]) != int(candidate["update_count"]):
		return "invalid_training_metrics"
	if metrics.has("epochs_completed") and not _nonnegative_int(metrics["epochs_completed"]):
		return "invalid_training_metrics"
	for key in ["initial_train_loss", "initial_validation_loss", "best_validation_loss",
			"final_train_loss", "weight_delta_l2"]:
		if metrics.has(key) and not _finite_number_in_range(metrics[key], 0.0, INF):
			return "invalid_training_metrics"
	if metrics.has("best_validation_accuracy") \
			and not _finite_number_in_range(metrics["best_validation_accuracy"], 0.0, 1.0):
		return "invalid_training_metrics"
	return ""


static func validate_evaluation(report: Dictionary, candidate: Dictionary,
		evidence_by_id: Dictionary, snapshot: Dictionary, allow_fixture: bool = false) -> String:
	if String(report.get("version", "")) != V_EVALUATION:
		return "version_mismatch"
	for key in ["evaluation_id", "evaluation_set_id", "candidate_id", "revision_id",
			"artifact_hash", "feature_manifest_hash", "model_manifest_hash", "action_label"]:
		if not _nonempty_string(report, key):
			return "missing_%s" % key
	if String(report["candidate_id"]) != String(candidate.get("candidate_id", "")) \
			or String(report["revision_id"]) != String(candidate.get("revision_id", "")):
		return "candidate_mismatch"
	for key in ["artifact_hash", "feature_manifest_hash", "model_manifest_hash"]:
		if String(report[key]) != String(candidate.get(key, "")):
			return "%s_mismatch" % key
	var candidate_manifest: Variant = candidate.get("model_manifest", null)
	if typeof(candidate_manifest) != TYPE_DICTIONARY \
			or String((candidate_manifest as Dictionary).get("action_label", "")) != String(report["action_label"]):
		return "action_label_mismatch"
	if typeof(report.get("accepted", null)) != TYPE_BOOL:
		return "missing_accepted"
	if typeof(report.get("metrics", null)) != TYPE_DICTIONARY:
		return "missing_measured_metrics"
	if typeof(report.get("acceptance_limits", null)) != TYPE_DICTIONARY:
		return "missing_acceptance_limits"
	var metrics: Dictionary = report["metrics"]
	var limits: Dictionary = report["acceptance_limits"]
	for key in ["intended_correct", "intended_attempts", "confusable_false_activations",
			"confusable_attempts", "background_false_activations", "old_skill_regressions",
			"old_skill_checks"]:
		if not _nonnegative_int(metrics.get(key, null)):
			return "invalid_metric_%s" % key
	for key in ["intended_attempts", "confusable_attempts"]:
		if int(metrics[key]) <= 0:
			return "empty_metric_%s" % key
	if int(metrics["intended_correct"]) > int(metrics["intended_attempts"]) \
			or int(metrics["confusable_false_activations"]) > int(metrics["confusable_attempts"]):
		return "invalid_metric_count"
	if not _positive_number(metrics.get("background_duration_s", null)):
		return "empty_background_duration"
	for key in ["min_intended_recall", "max_confusable_false_rate",
			"max_background_false_activations_per_hour", "max_old_skill_regression_rate"]:
		if not _bounded_rate(limits.get(key, null), key == "max_background_false_activations_per_hour"):
			return "invalid_acceptance_limit_%s" % key
	var intended_recall := float(metrics["intended_correct"]) / float(metrics["intended_attempts"])
	var confusable_rate := float(metrics["confusable_false_activations"]) / float(metrics["confusable_attempts"])
	var background_rate := float(metrics["background_false_activations"]) * 3600.0 / float(metrics["background_duration_s"])
	var old_regression_rate := 0.0
	if int(metrics["old_skill_checks"]) > 0:
		old_regression_rate = float(metrics["old_skill_regressions"]) / float(metrics["old_skill_checks"])
	elif int(metrics["old_skill_regressions"]) > 0:
		return "invalid_old_skill_metrics"
	var measured_acceptance := intended_recall >= float(limits["min_intended_recall"]) \
			and confusable_rate <= float(limits["max_confusable_false_rate"]) \
			and background_rate <= float(limits["max_background_false_activations_per_hour"]) \
			and old_regression_rate <= float(limits["max_old_skill_regression_rate"])
	if bool(report["accepted"]) != measured_acceptance:
		return "acceptance_result_mismatch"
	if typeof(report.get("tested_coverage", null)) != TYPE_DICTIONARY:
		return "missing_tested_coverage"
	var coverage: Dictionary = report["tested_coverage"]
	if not _positive_int(coverage.get("attempts", null)) \
			or not _positive_int(coverage.get("recording_groups", null)):
		return "empty_tested_coverage"
	var heldout_ids: Variant = report.get("heldout_trial_ids", null)
	var heldout_groups: Variant = report.get("heldout_recording_group_ids", null)
	if typeof(heldout_ids) != TYPE_ARRAY or (heldout_ids as Array).is_empty() \
			or typeof(heldout_groups) != TYPE_ARRAY or (heldout_groups as Array).is_empty():
		return "missing_heldout_lineage"
	var expected_ids: Dictionary = {}
	var expected_groups: Dictionary = {}
	var split: Dictionary = snapshot.get("split", {})
	for evidence_id in split.get("test", []) as Array:
		var evidence: Dictionary = evidence_by_id.get(String(evidence_id), {})
		var evidence_error := validate_evidence(evidence, allow_fixture)
		if evidence_error != "":
			return evidence_error
		expected_ids[String(evidence.get("trial_id", ""))] = true
		expected_groups[String(evidence.get("recording_group_id", ""))] = true
	if not _same_string_set(heldout_ids as Array, expected_ids) \
			or not _same_string_set(heldout_groups as Array, expected_groups):
		return "heldout_lineage_mismatch"
	var measured_windows := (split.get("test", []) as Array).size()
	if int(coverage["attempts"]) != measured_windows \
			or int(coverage["recording_groups"]) != expected_groups.size():
		return "coverage_lineage_mismatch"
	return ""


static func validate_active(pointer: Dictionary) -> String:
	if String(pointer.get("version", "")) != V_ACTIVE:
		return "version_mismatch"
	for key in ["skill_id", "revision_id", "candidate_id", "artifact_path", "artifact_hash",
			"feature_manifest_hash", "model_manifest_hash", "evaluation_id"]:
		if not _nonempty_string(pointer, key):
			return "missing_%s" % key
	for key in ["artifact_hash", "feature_manifest_hash", "model_manifest_hash"]:
		if not valid_sha256(String(pointer[key])):
			return "invalid_%s" % key
	return ""


static func valid_sha256(value: String) -> bool:
	if value.length() != HASH_LENGTH:
		return false
	for character in value.to_lower():
		if not String(character) in "0123456789abcdef":
			return false
	return true


static func safe_id(value: String) -> bool:
	if value.is_empty() or value.length() > 128:
		return false
	for character in value:
		var ch := String(character)
		if not ("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-".contains(ch)):
			return false
	return true


static func snapshot_hash(value: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(_canonical_json(value).to_utf8_buffer())
	return context.finish().hex_encode()


static func _canonical_json(value: Variant) -> String:
	if typeof(value) == TYPE_DICTIONARY:
		var dictionary: Dictionary = value
		var keys: Array = dictionary.keys()
		keys.sort()
		var parts: Array[String] = []
		for key in keys:
			parts.append("%s:%s" % [JSON.stringify(String(key)), _canonical_json(dictionary[key])])
		return "{%s}" % ",".join(parts)
	if typeof(value) == TYPE_ARRAY:
		var parts: Array[String] = []
		for item in value as Array:
			parts.append(_canonical_json(item))
		return "[%s]" % ",".join(parts)
	# JSON round-trips ints as floats (5 -> 5.0); hash both spellings the same
	# so a record persisted and reloaded still matches its in-memory twin.
	if typeof(value) == TYPE_FLOAT and is_finite(value) and value == floorf(value) \
			and absf(value) < 9007199254740992.0:
		return JSON.stringify(int(value))
	return JSON.stringify(value)


static func _nonempty_string(value: Dictionary, key: String) -> bool:
	return typeof(value.get(key, null)) == TYPE_STRING and not String(value[key]).is_empty()


static func _int_like(value: Variant) -> bool:
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and floor(number) == number


static func _positive_int(value: Variant) -> bool:
	return _int_like(value) and int(value) > 0


static func _nonnegative_int(value: Variant) -> bool:
	return _int_like(value) and int(value) >= 0


static func _positive_number(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) and number > 0.0


static func _finite_number_in_range(value: Variant, minimum: float, maximum: float) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) \
		and number >= minimum and number <= maximum


static func _bounded_rate(value: Variant, unbounded_max: bool = false) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	if is_nan(number) or is_inf(number) or number < 0.0:
		return false
	return unbounded_max or number <= 1.0


static func _same_string_set(values: Array, expected: Dictionary) -> bool:
	var actual: Dictionary = {}
	for value in values:
		if typeof(value) != TYPE_STRING or String(value).is_empty():
			return false
		actual[String(value)] = true
	if actual.size() != expected.size():
		return false
	for key in expected:
		if not actual.has(key):
			return false
	return true
