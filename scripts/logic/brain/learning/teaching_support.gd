class_name TeachingSupport
extends RefCounted

## Evidence-grounded teaching selection for the personal learner.
##
## This object is deliberately outside the organism, language and optimizer
## owners.  It reads validated trial evidence, selects one reproducible request,
## and records measured outcomes.  It never feeds/rewards the brain, changes the
## six need channels, calls Qwen, or treats organism context as confidence.

const PROPOSAL_SCHEMA := "hexy.teaching_proposal.v1"
const OUTCOME_SCHEMA := "hexy.learning_outcome.v1"
const Contracts := preload("res://scripts/logic/brain/learning/contracts.gd")
const PHRASE_PLAIN := "measured_confusion_plain"
const PHRASE_GENTLE := "measured_confusion_gentle"
const PHRASE_KEYS: Array[String] = [PHRASE_PLAIN, PHRASE_GENTLE]

const REQUIRED_EVIDENCE_KEYS: Array[String] = [
	"evidence_id", "trial_id", "skill_id", "recording_group_id", "source",
	"schema_id", "feature_manifest_hash", "label", "label_provenance",
	"capture_quality", "started_at_usec", "ended_at_usec", "prediction",
	"rejected", "validation_set_id", "model_revision_id", "unit_fixture",
]

## N8 step 10 -- the BOUNDED MENU. The local Qwen never writes a request: it
## picks one of these keys, and the lesson renders it from a template. The
## authoritative kind is computed by `SkillLesson.qwen_menu()`; anything the
## model returns that is not letter-for-letter that kind is rejected, which is
## what makes free text impossible rather than merely discouraged.
const MENU_SCHEMA := "hexy.qwen_menu.v1"
const MENU_REQUEST_KINDS: Array[String] = [
	"none", "show_again", "show_contrast", "hold_still", "name_skill",
]
## The teaching-proposal path (`select_proposal`) has always had exactly one
## kind; it stays valid alongside the menu.
const PROPOSAL_REQUEST_KIND := "confusing_negative"
const MENU_KEYS: Array[String] = [
	"schema", "skill_id", "phrase_key", "request_kind", "evidence",
]
const SKILL_NAME_MAX := 24

const QWEN_KEYS: Array[String] = [
	"schema", "proposal_id", "phrase_key", "skill_id", "validation_set_id", "model_revision_id",
	"evidence_ids", "trial_ids", "target_label", "contrast_label",
	"observed_error_count", "observed_trial_count", "request_kind",
	"reference_evidence_id", "reference_trial_id", "reference_context_id",
]


## Select the most repeatedly measured label confusion.  Counts are rebuilt
## from individual validation trials; callers cannot supply a summary count.
## Ties prefer the pair observed in more distinct permitted contexts, then a
## lexical key so the same evidence always produces the same proposal.
func select_proposal(evidence: Array, allowed_labels: Array[String],
		current_organism_context: Dictionary = {}) -> Dictionary:
	var labels_error := _validate_labels(allowed_labels)
	if labels_error != "":
		return _failure(labels_error)
	var rows: Array[Dictionary] = []
	var seen_evidence: Dictionary = {}
	var seen_trials: Dictionary = {}
	var one_skill := ""
	var one_validation_set := ""
	var one_model_revision := ""
	for raw in evidence:
		if not raw is Dictionary:
			return _failure("evidence entries must be dictionaries")
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		var error := _validate_evidence(row, allowed_labels)
		if error != "":
			return _failure(error)
		var evidence_id := String(row["evidence_id"])
		var trial_id := String(row["trial_id"])
		if seen_evidence.has(evidence_id):
			return _failure("duplicate evidence_id: " + evidence_id)
		if seen_trials.has(trial_id):
			return _failure("duplicate trial_id: " + trial_id)
		seen_evidence[evidence_id] = true
		seen_trials[trial_id] = true
		var skill_id := String(row["skill_id"])
		var validation_set_id := String(row["validation_set_id"])
		var model_revision_id := String(row["model_revision_id"])
		if one_skill != "" and skill_id != one_skill:
			return _failure("evidence spans more than one skill_id")
		if one_validation_set != "" and validation_set_id != one_validation_set:
			return _failure("evidence spans more than one validation_set_id")
		if one_model_revision != "" and model_revision_id != one_model_revision:
			return _failure("evidence spans more than one model_revision_id")
		one_skill = skill_id
		one_validation_set = validation_set_id
		one_model_revision = model_revision_id
		rows.append(row)
	if rows.is_empty():
		return _failure("at least one evidence row is required")

	var groups: Dictionary = {}
	for row in rows:
		if bool(row["rejected"]):
			continue
		var actual := String(row["label"])
		var predicted := String(row["prediction"])
		if actual == predicted:
			continue
		var key := actual + "\u001f" + predicted
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(row)
	if groups.is_empty():
		return _failure("no measured confusion is present")

	var keys: Array = groups.keys()
	keys.sort()
	var best_key := ""
	var best_count := -1
	var best_contexts := -1
	for raw_key in keys:
		var key := String(raw_key)
		var pair_rows: Array = groups[key]
		var context_count := _distinct_context_count(pair_rows)
		if pair_rows.size() > best_count or (pair_rows.size() == best_count and context_count > best_contexts):
			best_key = key
			best_count = pair_rows.size()
			best_contexts = context_count

	var chosen: Array = groups[best_key]
	chosen.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["evidence_id"]) < String(b["evidence_id"]))
	var reference := _select_context_reference(chosen, current_organism_context)
	var evidence_ids: Array[String] = []
	var trial_ids: Array[String] = []
	for row in chosen:
		evidence_ids.append(String(row["evidence_id"]))
		trial_ids.append(String(row["trial_id"]))
	var pair: PackedStringArray = best_key.split("\u001f", false, 1)
	var target := String(pair[0])
	var contrast := String(pair[1])
	var context_id := _context_id(reference.get("organism_context", {}))
	var proposal_seed := "|".join([one_skill, one_validation_set, one_model_revision, target, contrast,
		",".join(evidence_ids), str(best_count)])
	var proposal_id := "teach-" + proposal_seed.sha256_text().substr(0, 16)
	return {"ok": true, "value": {
		"schema": PROPOSAL_SCHEMA,
		"proposal_id": proposal_id,
		"phrase_key": PHRASE_PLAIN,
		"skill_id": one_skill,
		"validation_set_id": one_validation_set,
		"model_revision_id": one_model_revision,
		"evidence_ids": evidence_ids,
		"trial_ids": trial_ids,
		"target_label": target,
		"contrast_label": contrast,
		"observed_error_count": best_count,
		"observed_trial_count": rows.size(),
		"request_kind": "confusing_negative",
		"reference_evidence_id": String(reference["evidence_id"]),
		"reference_trial_id": String(reference["trial_id"]),
		"reference_context_id": context_id,
	}}


## Validate an optional language-model proposal.  The model gets no free-text
## field: it may choose one approved phrase key, while every factual field must
## exactly equal the authoritative proposal.  This makes rendered wording
## bounded without pretending to semantically validate arbitrary prose.
func validate_qwen_proposal(candidate: Dictionary, authoritative: Dictionary) -> Dictionary:
	var proposal: Dictionary = authoritative.get("value", {}) if bool(authoritative.get("ok", false)) else authoritative
	var schema := String(proposal.get("schema", ""))
	if proposal.is_empty() or schema not in [PROPOSAL_SCHEMA, MENU_SCHEMA]:
		return _failure("authoritative proposal is invalid")
	var is_menu := schema == MENU_SCHEMA
	var required: Array[String] = MENU_KEYS if is_menu else QWEN_KEYS
	var allowed_kinds: Array[String] = MENU_REQUEST_KINDS if is_menu 		else ([PROPOSAL_REQUEST_KIND] as Array[String])
	# `skill_name` is the ONE field the model may add, and only when the
	# authoritative kind asks for a name. The human confirms it afterwards.
	var wants_name := is_menu and String(proposal.get("request_kind", "")) == "name_skill"
	var extra := 1 if (wants_name and candidate.has("skill_name")) else 0
	if candidate.keys().size() != required.size() + extra:
		return _failure("Qwen proposal has missing or extra fields")
	for key in required:
		if not candidate.has(key):
			return _failure("Qwen proposal is missing field: " + key)
	if candidate.has("skill_name") and not wants_name:
		return _failure("Qwen proposal named a skill that was not asked for")
	if String(candidate["phrase_key"]) not in PHRASE_KEYS:
		return _failure("Qwen phrase_key is not approved")
	# The menu, twice: the value must BE one of the keys (no free text), and it
	# must be the key the authoritative record already chose (no picking).
	if not candidate["request_kind"] is String or String(candidate["request_kind"]) not in allowed_kinds:
		return _failure("Qwen request_kind is not on the menu")
	for key in required:
		if key == "phrase_key":
			continue
		if candidate[key] != proposal.get(key):
			return _failure("Qwen proposal changed authoritative field: " + key)
	var accepted := proposal.duplicate(true)
	accepted["phrase_key"] = String(candidate["phrase_key"])
	if wants_name and candidate.has("skill_name"):
		var name_error := validate_skill_name(candidate["skill_name"])
		if name_error != "":
			return _failure(name_error)
		accepted["skill_name"] = String(candidate["skill_name"]).strip_edges()
	return {"ok": true, "value": accepted, "text": template_text(accepted)}


## A proposed skill name: at most 24 characters of letters, digits and single
## spaces. It is a LABEL, never evidence -- the human confirms it before the
## lesson's record stores it, and mb's own export never carries it.
static func validate_skill_name(raw: Variant) -> String:
	if not raw is String:
		return "Qwen skill_name must be a string"
	var name := String(raw).strip_edges()
	if name.is_empty() or name.length() > SKILL_NAME_MAX:
		return "Qwen skill_name must be 1..%d characters" % SKILL_NAME_MAX
	for c in name:
		if not (c == " " or "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789".contains(c)):
			return "Qwen skill_name must be letters, digits and spaces"
	return ""


## Local, deterministic fallback and the only renderer for Qwen phrase keys.
func template_text(proposal_or_result: Dictionary) -> String:
	var proposal: Dictionary = proposal_or_result.get("value", {}) \
		if bool(proposal_or_result.get("ok", false)) else proposal_or_result
	if String(proposal.get("schema", "")) == MENU_SCHEMA:
		return menu_text(proposal)
	var target := String(proposal.get("target_label", ""))
	var contrast := String(proposal.get("contrast_label", ""))
	if target == "" or contrast == "":
		return ""
	if String(proposal.get("phrase_key", PHRASE_PLAIN)) == PHRASE_GENTLE:
		return "I mixed up %s and %s in measured validation. Please show me %s once more as a contrast example." % [target, contrast, target]
	return "Validation confused %s with %s. Please record %s once more as a contrast example." % [target, contrast, target]


## The menu rendered as one sentence. The KIND is the lesson's, the WORDING is
## the phrase key's; the model supplies neither the request nor the facts.
static func menu_text(proposal: Dictionary) -> String:
	var gentle := String(proposal.get("phrase_key", PHRASE_PLAIN)) == PHRASE_GENTLE
	match String(proposal.get("request_kind", "none")):
		"show_again":
			return "Could you show me that once more?" if gentle else "Show me that again."
		"show_contrast":
			return "Could you show me one that is NOT it, and tell me no?" if gentle 				else "Show me one that is not it and say no."
		"hold_still":
			return "Nothing moved -- shall we hold still a moment?" if gentle 				else "Nothing moved. Hold still."
		"name_skill":
			var named := String(proposal.get("skill_name", ""))
			if named == "":
				return "What should I call this?" if gentle else "Name this skill."
			return "Shall I call this \"%s\"?" % named if gentle else "Call this \"%s\"?" % named
		_:
			return ""


## Create an immutable outcome record for delayed credit.  The outcome must
## explicitly point back to the proposal and source trials and carry measured
## held-out before/after counts plus the old-skill regression result.
func record_outcome(proposal_or_result: Dictionary, outcome: Dictionary) -> Dictionary:
	var proposal: Dictionary = proposal_or_result.get("value", {}) \
		if bool(proposal_or_result.get("ok", false)) else proposal_or_result
	if String(proposal.get("schema", "")) != PROPOSAL_SCHEMA:
		return _failure("proposal is invalid")
	var required: Array[String] = [
		"proposal_id", "event_id", "teaching_trial_ids", "candidate_revision_id",
		"evaluation_set_id", "held_out_before_errors", "held_out_after_errors",
		"held_out_trial_count", "prior_regression_evaluation_id",
		"prior_regression_passed", "status",
	]
	for key in required:
		if not outcome.has(key):
			return _failure("outcome is missing field: " + key)
	if String(outcome["proposal_id"]) != String(proposal["proposal_id"]):
		return _failure("outcome proposal_id does not match")
	for key in ["event_id", "candidate_revision_id", "evaluation_set_id", "prior_regression_evaluation_id"]:
		if not _valid_id(outcome[key]):
			return _failure("outcome has invalid " + key)
	if not outcome["teaching_trial_ids"] is Array or (outcome["teaching_trial_ids"] as Array).is_empty():
		return _failure("outcome requires at least one teaching trial_id")
	var teaching_trials: Array[String] = []
	for raw_id in outcome["teaching_trial_ids"]:
		if not _valid_id(raw_id) or String(raw_id) in teaching_trials:
			return _failure("outcome has invalid or duplicate teaching trial_id")
		teaching_trials.append(String(raw_id))
	if not _is_nonnegative_integer(outcome["held_out_before_errors"]) \
			or not _is_nonnegative_integer(outcome["held_out_after_errors"]) \
			or not _is_nonnegative_integer(outcome["held_out_trial_count"]):
		return _failure("held-out error counts must be finite integers")
	if not outcome["prior_regression_passed"] is bool:
		return _failure("prior_regression_passed must be boolean")
	var before := int(outcome["held_out_before_errors"])
	var after := int(outcome["held_out_after_errors"])
	var total := int(outcome["held_out_trial_count"])
	if before < 0 or after < 0 or total <= 0 or before > total or after > total:
		return _failure("held-out error counts are invalid")
	var status := String(outcome["status"])
	if status not in ["approved", "rejected", "more_evidence_needed"]:
		return _failure("outcome status is invalid")
	if status == "approved" and (after >= before or not bool(outcome["prior_regression_passed"])):
		return _failure("approval requires measured improvement and passed prior regression")
	var value := {
		"schema": OUTCOME_SCHEMA,
		"proposal_id": String(proposal["proposal_id"]),
		"source_evidence_ids": (proposal["evidence_ids"] as Array).duplicate(),
		"source_trial_ids": (proposal["trial_ids"] as Array).duplicate(),
		"event_id": String(outcome["event_id"]),
		"teaching_trial_ids": teaching_trials,
		"candidate_revision_id": String(outcome["candidate_revision_id"]),
		"evaluation_set_id": String(outcome["evaluation_set_id"]),
		"held_out_before_errors": before,
		"held_out_after_errors": after,
		"held_out_trial_count": total,
		"prior_regression_evaluation_id": String(outcome["prior_regression_evaluation_id"]),
		"prior_regression_passed": bool(outcome["prior_regression_passed"]),
		"status": status,
	}
	return {"ok": true, "value": value}


func _validate_evidence(row: Dictionary, allowed_labels: Array[String]) -> String:
	var lifecycle_error: String = Contracts.validate_evidence(row)
	if lifecycle_error != "":
		return "lifecycle evidence failed validation: " + lifecycle_error
	for key in REQUIRED_EVIDENCE_KEYS:
		if not row.has(key):
			return "evidence is missing field: " + key
	for key in ["evidence_id", "trial_id", "skill_id", "recording_group_id", "source",
			"schema_id", "feature_manifest_hash", "validation_set_id", "model_revision_id"]:
		if not _valid_id(row[key]):
			return "evidence has invalid " + key
	if String(row["label"]) not in allowed_labels:
		return "evidence label is not allowed: " + String(row["label"])
	if String(row["prediction"]) not in allowed_labels:
		return "evidence prediction is not allowed: " + String(row["prediction"])
	if String(row["label_provenance"]) not in ["human_confirmed", "validated_external"]:
		return "evidence label_provenance is not validated"
	if not row["rejected"] is bool:
		return "evidence rejected must be boolean"
	if not _is_nonnegative_integer(row["started_at_usec"]) \
			or not _is_nonnegative_integer(row["ended_at_usec"]) \
			or int(row["ended_at_usec"]) <= int(row["started_at_usec"]):
		return "evidence timestamps are invalid"
	if not row["unit_fixture"] is bool or bool(row["unit_fixture"]):
		return "unit fixture evidence cannot drive a teaching proposal"
	if not _valid_capture_quality(row["capture_quality"]):
		return "evidence capture_quality is not accepted"
	return ""


func _validate_labels(labels: Array[String]) -> String:
	if labels.size() < 2:
		return "at least two allowed labels are required"
	var seen: Dictionary = {}
	for label in labels:
		if not _valid_id(label) or seen.has(label):
			return "allowed labels must be unique non-empty identifiers"
		seen[label] = true
	return ""


func _select_context_reference(rows: Array, current: Dictionary) -> Dictionary:
	var current_id := _context_id(current)
	if current_id != "":
		for row in rows:
			if _context_id((row as Dictionary).get("organism_context", {})) != current_id:
				return row
	return rows[0]


func _distinct_context_count(rows: Array) -> int:
	var found: Dictionary = {}
	for row in rows:
		var context_id := _context_id((row as Dictionary).get("organism_context", {}))
		if context_id != "":
			found[context_id] = true
	return found.size()


func _context_id(raw: Variant) -> String:
	if not raw is Dictionary:
		return ""
	var context: Dictionary = raw
	return String(context.get("context_id", "")) if _valid_id(context.get("context_id", "")) else ""


func _valid_id(raw: Variant) -> bool:
	if not raw is String:
		return false
	var value := String(raw)
	if value.is_empty() or value.length() > 160:
		return false
	for c in value:
		if not "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.:".contains(c):
			return false
	return true


func _valid_capture_quality(raw: Variant) -> bool:
	if not raw is Dictionary:
		return false
	var quality: Dictionary = raw
	if not quality.has("score") or not (quality["score"] is int or quality["score"] is float):
		return false
	var score := float(quality["score"])
	if not is_finite(score) or score < 0.0 or score > 1.0:
		return false
	if String(quality.get("status", "")) != "valid" or not quality.get("flags", null) is Array:
		return false
	for flag in quality["flags"]:
		if not flag is String:
			return false
	return true


func _is_nonnegative_integer(raw: Variant) -> bool:
	if not (raw is int or raw is float):
		return false
	var value := float(raw)
	return is_finite(value) and value >= 0.0 and value == floor(value)


func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message}
