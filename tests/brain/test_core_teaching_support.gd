extends SceneTree

const TeachingSupportScript = preload("res://scripts/logic/brain/learning/teaching_support.gd")
const ContractsScript = preload("res://scripts/logic/brain/learning/contracts.gd")

var failures := 0
var support: RefCounted


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CORE TEACHING SUPPORT ---")
	support = TeachingSupportScript.new()
	_test_grounded_selection_and_context()
	_test_invalid_labels_and_fabrication()
	_test_constrained_qwen_schema()
	_test_delayed_outcome_and_regression()
	_test_the_bounded_menu()
	if failures == 0:
		print("--- ALL CORE TEACHING SUPPORT TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- CORE TEACHING SUPPORT TESTS FAILED: ", failures, " ---\n")
		quit(1)


func evidence(id: String, trial: String, actual: String, predicted: String,
		context_id: String = "desk") -> Dictionary:
	return {
		"version": ContractsScript.V_EVIDENCE,
		"evidence_id": id, "trial_id": trial, "skill_id": "lean-skill",
		"recording_group_id": "group-" + trial, "source": "motion",
		"schema_id": "motion-v1", "feature_manifest_hash": "a".repeat(64),
		"model_revision_id": "model-r7",
		"label": actual, "label_provenance": "human_confirmed",
		"provenance": "recording_heldout", "tensor_ref": "tensor-" + trial,
		"capture_quality": {"score": 0.9, "status": "valid", "flags": []}, "started_at_usec": 100.0,
		"ended_at_usec": 200, "prediction": predicted, "rejected": false,
		"validation_set_id": "validation-7", "unit_fixture": false,
		"organism_context": {"context_id": context_id, "needs": [9, 9, 9, 9, 9, 9]},
	}


func sample_rows() -> Array:
	return [
		evidence("ev-1", "trial-1", "turn-return", "left-lean-return", "desk"),
		evidence("ev-2", "trial-2", "turn-return", "left-lean-return", "outside"),
		evidence("ev-3", "trial-3", "left-lean-return", "left-lean-return", "desk"),
	]


func labels() -> Array[String]:
	return ["left-lean-return", "turn-return", "background"]


func _test_grounded_selection_and_context() -> void:
	var rows := sample_rows()
	var original := rows.duplicate(true)
	var result: Dictionary = support.select_proposal(rows, labels(), {"context_id": "desk"})
	check(bool(result.get("ok", false)), "measured confusion produces a proposal")
	var p: Dictionary = result.get("value", {})
	check(p.get("target_label") == "turn-return" and p.get("contrast_label") == "left-lean-return",
		"the request uses the actual measured confusion labels")
	check(p.get("evidence_ids") == ["ev-1", "ev-2"] and p.get("trial_ids") == ["trial-1", "trial-2"],
		"the proposal carries actual evidence and trial IDs")
	check(int(p.get("observed_error_count", -1)) == 2 and int(p.get("observed_trial_count", -1)) == 3,
		"counts are derived from raw trials")
	check(p.get("reference_evidence_id") == "ev-2" and p.get("reference_context_id") == "outside",
		"read-only context selects a context-diverse real episode")
	check(rows == original, "selection does not mutate evidence or organism context")
	check(not p.has("confidence") and not p.has("needs"),
		"proposal invents no confidence and copies no need channels")


func _test_invalid_labels_and_fabrication() -> void:
	var bad := sample_rows()
	bad[0]["label"] = "invented-wave"
	check(not bool(support.select_proposal(bad, labels()).get("ok", true)),
		"an unsupported ground-truth label is rejected")
	var bad_prediction := sample_rows()
	bad_prediction[0]["prediction"] = "invented-wave"
	check(not bool(support.select_proposal(bad_prediction, labels()).get("ok", true)),
		"an unsupported predicted label is rejected")
	var numbered := sample_rows()
	numbered[0]["evidence_id"] = "evidence-2026-09-17-42"
	check(bool(support.select_proposal(numbered, labels()).get("ok", false)),
		"real identifiers containing digits remain valid")
	var fixture := sample_rows()
	fixture[0]["unit_fixture"] = true
	check(not bool(support.select_proposal(fixture, labels()).get("ok", true)),
		"unit fixture evidence cannot drive a production proposal")
	var bad_quality := sample_rows()
	bad_quality[0]["capture_quality"] = {"score": 0.9, "status": "invalid", "flags": ["gap"]}
	check(not bool(support.select_proposal(bad_quality, labels()).get("ok", true)),
		"invalid capture quality cannot drive a proposal")
	var mixed_revision := sample_rows()
	mixed_revision[1]["model_revision_id"] = "model-r8"
	check(not bool(support.select_proposal(mixed_revision, labels()).get("ok", true)),
		"confusion evidence cannot mix evaluated model revisions")
	var no_confusion := [evidence("ev-ok", "trial-ok", "turn-return", "turn-return")]
	check(not bool(support.select_proposal(no_confusion, labels()).get("ok", true)),
		"a teaching request is not invented without measured confusion")


func _test_constrained_qwen_schema() -> void:
	var authoritative: Dictionary = support.select_proposal(sample_rows(), labels())
	var candidate: Dictionary = (authoritative["value"] as Dictionary).duplicate(true)
	candidate["phrase_key"] = TeachingSupportScript.PHRASE_GENTLE
	var accepted: Dictionary = support.validate_qwen_proposal(candidate, authoritative)
	check(bool(accepted.get("ok", false)) and String(accepted.get("text", "")).contains("turn-return"),
		"an approved phrase key renders authoritative substitutions")
	var forged_count := candidate.duplicate(true)
	forged_count["observed_error_count"] = 99
	check(not bool(support.validate_qwen_proposal(forged_count, authoritative).get("ok", true)),
		"a fabricated count is rejected")
	var forged_ids := candidate.duplicate(true)
	forged_ids["evidence_ids"] = ["ev-made-up"]
	check(not bool(support.validate_qwen_proposal(forged_ids, authoritative).get("ok", true)),
		"fabricated evidence IDs are rejected")
	var free_text := candidate.duplicate(true)
	free_text["text"] = "Accuracy is now perfect."
	check(not bool(support.validate_qwen_proposal(free_text, authoritative).get("ok", true)),
		"free factual text and every extra key are rejected")


## N8 step 10: the menu schema goes through the SAME validator as the teaching
## proposal, so the proposal path must keep its own single kind and the menu
## path must not leak into it.
func _test_the_bounded_menu() -> void:
	var authoritative: Dictionary = support.select_proposal(sample_rows(), labels())
	var candidate: Dictionary = (authoritative["value"] as Dictionary).duplicate(true)
	check(String(candidate["request_kind"]) == TeachingSupportScript.PROPOSAL_REQUEST_KIND,
		"the teaching proposal still carries its one kind")
	var menu_kind := candidate.duplicate(true)
	menu_kind["request_kind"] = "show_contrast"
	check(not bool(support.validate_qwen_proposal(menu_kind, authoritative).get("ok", true)),
		"a menu key is not valid on the teaching-proposal path")
	var named := candidate.duplicate(true)
	named["skill_name"] = "wave"
	check(not bool(support.validate_qwen_proposal(named, authoritative).get("ok", true)),
		"a skill name is not valid on the teaching-proposal path either")

	var menu := {"ok": true, "value": {
		"schema": TeachingSupportScript.MENU_SCHEMA,
		"skill_id": "skill-shadow-wave",
		"phrase_key": TeachingSupportScript.PHRASE_PLAIN,
		"request_kind": "show_contrast",
		"evidence": {"mb_line": "[mb wave s .38 unsure | bag 11 gain .6 | yes 6 no 0]"},
	}}
	var echo: Dictionary = (menu["value"] as Dictionary).duplicate(true)
	var ok_menu: Dictionary = support.validate_qwen_proposal(echo, menu)
	check(bool(ok_menu.get("ok", false)),
		"a menu echo is accepted (%s)" % ok_menu.get("error", ""))
	check(String(ok_menu.get("text", "")) != "" and not String(ok_menu["text"]).contains("mb"),
		"and renders from the template, not from the evidence (%s)" % ok_menu.get("text", ""))
	var wrong_schema := echo.duplicate(true)
	check(not bool(support.validate_qwen_proposal(wrong_schema, {"schema": "hexy.made.up"}).get("ok", true)),
		"an authoritative record of an unknown schema is refused")
	check(TeachingSupportScript.validate_skill_name("shadow wave 2") == "",
		"a clean name validates")
	check(TeachingSupportScript.validate_skill_name("") != "" 			and TeachingSupportScript.validate_skill_name(7) != "" 			and TeachingSupportScript.validate_skill_name("x".repeat(25)) != "",
		"empty, non-string and over-long names do not")


func _test_delayed_outcome_and_regression() -> void:
	var proposal: Dictionary = support.select_proposal(sample_rows(), labels())
	var delayed := {
		"proposal_id": proposal["value"]["proposal_id"], "event_id": "event-44",
		"teaching_trial_ids": ["trial-later-9"], "candidate_revision_id": "revision-8",
		"evaluation_set_id": "heldout-2", "held_out_before_errors": 5,
		"held_out_after_errors": 2, "held_out_trial_count": 20,
		"prior_regression_evaluation_id": "regression-11",
		"prior_regression_passed": true, "status": "approved",
	}
	var recorded: Dictionary = support.record_outcome(proposal, delayed)
	check(bool(recorded.get("ok", false)), "delayed measured credit is recorded")
	var value: Dictionary = recorded.get("value", {})
	check(value.get("event_id") == "event-44" and value.get("teaching_trial_ids") == ["trial-later-9"],
		"outcome stays linked to its later event and teaching trial")
	check(value.get("source_trial_ids") == ["trial-1", "trial-2"],
		"outcome retains the original confusion trials instead of current context")
	var regressed := delayed.duplicate(true)
	regressed["prior_regression_passed"] = false
	check(not bool(support.record_outcome(proposal, regressed).get("ok", true)),
		"an improving target cannot be approved when prior skills regress")
	var no_improvement := delayed.duplicate(true)
	no_improvement["held_out_after_errors"] = 5
	check(not bool(support.record_outcome(proposal, no_improvement).get("ok", true)),
		"approval requires measured held-out improvement")
	var wrong_proposal := delayed.duplicate(true)
	wrong_proposal["proposal_id"] = "teach-forged"
	check(not bool(support.record_outcome(proposal, wrong_proposal).get("ok", true)),
		"delayed credit cannot attach to a different proposal")
	var string_counts := delayed.duplicate(true)
	string_counts["held_out_after_errors"] = "2"
	check(not bool(support.record_outcome(proposal, string_counts).get("ok", true)),
		"numeric strings are not silently cast into evidence")
	var fractional_counts := delayed.duplicate(true)
	fractional_counts["held_out_after_errors"] = 1.5
	check(not bool(support.record_outcome(proposal, fractional_counts).get("ok", true)),
		"fractional held-out counts are rejected")
	var string_regression := delayed.duplicate(true)
	string_regression["prior_regression_passed"] = "false"
	check(not bool(support.record_outcome(proposal, string_regression).get("ok", true)),
		"regression booleans are not silently cast")
