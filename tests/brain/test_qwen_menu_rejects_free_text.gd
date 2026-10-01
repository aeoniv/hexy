extends SceneTree

## N8 step 10 -- the BOUNDED MENU. The local Qwen gets one state line in and
## gives one line plus one key back. The key is not a suggestion it invents:
## `SkillLesson.qwen_menu()` has already decided, and the validator accepts the
## model's proposal only when its `request_kind` is letter-for-letter that
## decision. Free text in the field, a different key off the menu, or a touched
## fact are all the same answer: rejected.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const TeachingSupportScript := preload("res://scripts/logic/brain/learning/teaching_support.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_menu"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0
var _support := TeachingSupportScript.new()


func _initialize() -> void:
	_test_the_menu_is_the_lessons_decision()
	_test_free_text_and_off_menu_keys_are_rejected()
	_test_a_still_window_never_asks_for_another_show()
	_test_name_skill_is_proposed_and_confirmed()
	quit(0 if _failures == 0 else 1)


func _manifest_c6() -> Array:
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	return channels


func _window(seed_value: float, amp := 1.0, samples := 16) -> Dictionary:
	_seq += 1
	var channels := _manifest_c6()
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = amp * sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "menu-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _new_lesson(pack_dir := TOY_PACK) -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-shadow-wave", "shadow wave")
	lesson.set_mb_pack_dir_for_test(pack_dir)
	lesson.set_consent(true)
	return lesson


func _taught() -> SkillLessonScript:
	var lesson := _new_lesson()
	for i in 3:
		var built := _window(float(i) * 0.05)
		lesson.teach(built["window"], built["values"], "yes")
	return lesson


## A well-formed answer: the model restates the record and picks the wording.
func _echo(menu: Dictionary, phrase := TeachingSupportScript.PHRASE_GENTLE) -> Dictionary:
	var value: Dictionary = (menu["value"] as Dictionary).duplicate(true)
	value["phrase_key"] = phrase
	return value


func _test_the_menu_is_the_lessons_decision() -> void:
	var lesson := _taught()
	var probe := _window(1.7)
	lesson.score(probe["values"])
	var menu := lesson.qwen_menu()
	var value: Dictionary = menu["value"]
	_check(String(value["schema"]) == TeachingSupportScript.MENU_SCHEMA,
		"the menu names its own schema")
	_check(String(value["request_kind"]) in TeachingSupportScript.MENU_REQUEST_KINDS,
		"the authoritative kind is on the menu (%s)" % value["request_kind"])
	var evidence: Dictionary = value["evidence"]
	_check(String(evidence["mb_line"]).begins_with("[mb "),
		"the evidence is the mb line (%s)" % evidence["mb_line"])
	_check(evidence.has("s") and evidence.has("verdict"),
		"and the fly's own s and verdict beside it, with no referee half")
	_check(not evidence.has("referee") and not evidence.has("driver"),
		"there is no referee and no driver in the evidence")
	_check(evidence.has("yes") and evidence.has("no") and evidence.has("counterexample"),
		"with the counts and whether a counterexample exists")
	_check(not String(evidence["mb_line"]).contains("kc_"),
		"and no KC ids anywhere in it")

	var accepted := _support.validate_qwen_proposal(_echo(menu), menu)
	_check(bool(accepted.get("ok", false)),
		"the model may restate the record and choose the wording (%s)" % accepted.get("error", ""))
	_check(String(accepted["value"]["phrase_key"]) == TeachingSupportScript.PHRASE_GENTLE,
		"the phrase key is the one thing it chose")
	_check(String(accepted["value"]["request_kind"]) == String(value["request_kind"]),
		"the kind is still the lesson's")
	lesson.free()


func _test_free_text_and_off_menu_keys_are_rejected() -> void:
	var lesson := _taught()
	var probe := _window(1.7)
	lesson.score(probe["values"])
	var menu := lesson.qwen_menu()
	var authoritative := String((menu["value"] as Dictionary)["request_kind"])

	var free_text := _echo(menu)
	free_text["request_kind"] = "please show me the wave one more time"
	var got := _support.validate_qwen_proposal(free_text, menu)
	_check(not bool(got.get("ok", true)), "free text in request_kind is rejected")
	_check(String(got.get("error", "")).contains("not on the menu"),
		"and the refusal says the field is a menu (%s)" % got.get("error", ""))

	var empty_kind := _echo(menu)
	empty_kind["request_kind"] = ""
	_check(not bool(_support.validate_qwen_proposal(empty_kind, menu).get("ok", true)),
		"an empty request_kind is rejected")
	var not_a_string := _echo(menu)
	not_a_string["request_kind"] = {"kind": "show_again"}
	_check(not bool(_support.validate_qwen_proposal(not_a_string, menu).get("ok", true)),
		"a request_kind that is not even a string is rejected")

	for kind in TeachingSupportScript.MENU_REQUEST_KINDS:
		if String(kind) == authoritative:
			continue
		var other := _echo(menu)
		other["request_kind"] = kind
		var refused := _support.validate_qwen_proposal(other, menu)
		_check(not bool(refused.get("ok", true)),
			"an on-menu key that is not the authoritative one is rejected (%s)" % kind)

	var tampered := _echo(menu)
	var evidence: Dictionary = (tampered["evidence"] as Dictionary).duplicate(true)
	evidence["mb_line"] = "[mb wave s .99 recognized | bag 9 gain 1 | yes 9 no 0]"
	tampered["evidence"] = evidence
	_check(not bool(_support.validate_qwen_proposal(tampered, menu).get("ok", true)),
		"a model that rewrites the evidence line is rejected")

	var extra := _echo(menu)
	extra["note"] = "I think it is a wave"
	_check(not bool(_support.validate_qwen_proposal(extra, menu).get("ok", true)),
		"an extra free-text field is rejected")
	var missing := _echo(menu)
	missing.erase("evidence")
	_check(not bool(_support.validate_qwen_proposal(missing, menu).get("ok", true)),
		"a missing field is rejected")
	var bad_phrase := _echo(menu)
	bad_phrase["phrase_key"] = "cheerful_improvised"
	_check(not bool(_support.validate_qwen_proposal(bad_phrase, menu).get("ok", true)),
		"an unapproved phrase key is rejected")
	lesson.free()


## The device gate, headless: a still frame yields hold_still or none, never
## show_again. Nothing moved, so there is nothing to show again.
func _test_a_still_window_never_asks_for_another_show() -> void:
	var lesson := _taught()
	var still := _window(0.0, 0.0)
	lesson.score(still["values"])
	var kind := String((lesson.qwen_menu()["value"] as Dictionary)["request_kind"])
	_check(kind in ["hold_still", "none"],
		"a still window asks to hold still or asks nothing (%s)" % kind)
	_check(kind != "show_again", "and never asks for another show")

	# And an unsure window with a rejected near-miss in the ring asks for the
	# contrast, which is the informative lesson rather than a repeat.
	var near := _window(0.35)
	lesson.teach(near["window"], near["values"], "no")
	var drift := _window(1.1)
	lesson.score(drift["values"])
	var menu := lesson.qwen_menu()
	var value: Dictionary = menu["value"]
	var evidence: Dictionary = value["evidence"]
	if String(evidence["verdict"]) == "unsure":
		var want := "show_contrast" if bool(evidence["counterexample"]) else "show_again"
		_check(String(value["request_kind"]) == want,
			"an unsure window asks for %s" % want)
	else:
		_check(String(value["request_kind"]) != "show_again",
			"a window that is not unsure never asks for a repeat")
	lesson.free()


func _test_name_skill_is_proposed_and_confirmed() -> void:
	var lesson := _taught()
	var menu := {"ok": true, "value": {
		"schema": TeachingSupportScript.MENU_SCHEMA,
		"skill_id": "skill-shadow-wave",
		"phrase_key": TeachingSupportScript.PHRASE_PLAIN,
		"request_kind": "name_skill",
		"evidence": {"mb_line": "[mb wave s .9 recognized | bag 7 gain 1 | yes 3 no 0]"},
	}}
	var named := _echo(menu)
	named["skill_name"] = "shadow wave"
	var got := _support.validate_qwen_proposal(named, menu)
	_check(bool(got.get("ok", false)),
		"the model may PROPOSE a name when the menu asked for one (%s)" % got.get("error", ""))
	_check(String(got["value"].get("skill_name", "")) == "shadow wave",
		"and the proposal carries it")
	_check(String(got.get("text", "")).contains("shadow wave"),
		"the rendered line is the template's, with the name in it (%s)" % got.get("text", ""))

	var long_name := _echo(menu)
	long_name["skill_name"] = "a name far longer than twenty-four characters"
	_check(not bool(_support.validate_qwen_proposal(long_name, menu).get("ok", true)),
		"a name over 24 characters is rejected")
	var punctuated := _echo(menu)
	punctuated["skill_name"] = "wave; teach(1.0)"
	_check(not bool(_support.validate_qwen_proposal(punctuated, menu).get("ok", true)),
		"a name that is not letters, digits and spaces is rejected")

	var other_menu := {"ok": true, "value": (menu["value"] as Dictionary).duplicate(true)}
	(other_menu["value"] as Dictionary)["request_kind"] = "show_again"
	var unasked := _echo(other_menu)
	unasked["skill_name"] = "wave"
	_check(not bool(_support.validate_qwen_proposal(unasked, other_menu).get("ok", true)),
		"a name nobody asked for is rejected")

	# The HUMAN confirms; only then does the lesson's record wrapper carry it,
	# and the mb export never does.
	_check(lesson.confirmed_skill_name() == "", "no name is stored until a human confirms one")
	_check(not bool(lesson.confirm_skill_name("wave; drop").get("ok", true)),
		"the lesson holds a confirmed name to the same rule")
	_check(bool(lesson.confirm_skill_name("shadow wave").get("ok", false)),
		"a human may confirm a clean name")
	var record := lesson.export_skill_record()
	if bool(record.get("ok", false)):
		var rec: Dictionary = record["record"]
		_check(String(rec.get("name", "")) == "shadow wave",
			"the record wrapper carries the confirmed name")
		_check(not (rec["skill"] as Dictionary).has("name"),
			"and the mb export does not")
	else:
		_check(false, "the taught skill still exports (%s)" % record.get("reason", ""))
	lesson.free()


func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		_failures += 1
		print("FAIL: ", message)
