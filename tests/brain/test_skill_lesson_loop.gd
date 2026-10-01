extends SceneTree

## SkillLesson teach loop, FLY ALONE (decision 2026-09-22, night): the
## score-then-absorb ordering, the consent gate, the yes/no counters (there is
## no exemplar store any more -- the column IS the memory), the rolling_play
## Wilson interval, and the fixed acceptance-policy separation (rolling_play
## never activates anything). Every teach needs the mushroom body, so the toy
## pack is mounted and the window carries the contract's six channels.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
const Contracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")

const DIR := "res://scratch/skill/lesson_windows"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


func _initialize() -> void:
	_test_consent_gate()
	_test_score_then_absorb_order()
	_test_yes_grows_exemplars_no_grows_background()
	_test_counts_are_counters_not_a_store()
	_test_rolling_play_wilson_and_no_activation()
	_test_shape_mismatch_rejected()
	quit(0 if _failures == 0 else 1)


## skill-contract 1a: the fly needs C >= 6 continuous channels.
func _manifest_c6() -> Array:
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	return channels


func _window(seed_value: float, samples := 40) -> Dictionary:
	_seq += 1
	var channels := _manifest_c6()
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "lesson-%04d" % _seq
	var built := SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})
	return built


func _new_lesson() -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-gesture", "test gesture")
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	return lesson


func _test_consent_gate() -> void:
	var lesson := _new_lesson()
	var built := _window(0.0)
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(not bool(result.get("ok", true)), "teach() refuses without consent")
	_check(String(result.get("error", {}).get("code", "")) == "consent_required",
		"refusal names consent_required")
	_check(lesson.exemplar_count() == 0, "no exemplar absorbed without consent")
	lesson.free()


func _test_score_then_absorb_order() -> void:
	var lesson := _new_lesson()
	lesson.set_consent(true)
	var built := _window(0.0)
	lesson.clear_trace()
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(bool(result.get("ok", false)), "first teach() succeeds")
	_check(lesson.trace() == ["score", "log", "absorb"],
		"teach() runs score, then log, then absorb, in that exact order")
	lesson.free()


func _test_yes_grows_exemplars_no_grows_background() -> void:
	var lesson := _new_lesson()
	lesson.set_consent(true)
	var w1 := _window(0.0)
	lesson.teach(w1["window"], w1["values"], "yes")
	_check(lesson.exemplar_count() == 1, "a yes label counts one yes window")
	_check(lesson.background_count() == 0, "a yes label does not count a no window")
	var w2 := _window(10.0)
	lesson.teach(w2["window"], w2["values"], "no")
	_check(lesson.exemplar_count() == 1, "a no label does not count a yes window")
	_check(lesson.background_count() == 1, "a no label counts one no window")
	_check(lesson.observations().size() == 2, "each teach() appends one immutable observation")
	for observation in lesson.observations():
		_check(bool(observation.get("absorbed", false)),
			"every logged observation ends up marked absorbed")
	lesson.free()


## Fly alone: there is no shelf to cap and nothing to prune. Every yes is a
## dopamine step into one column, so the counters just count, and undo_last()
## un-counts without pretending the column forgot.
func _test_counts_are_counters_not_a_store() -> void:
	var lesson := _new_lesson()
	lesson.set_consent(true)
	var n := Contracts.DEFAULT_MAX_EXEMPLARS + 5
	for i in n:
		lesson.set_now_days(float(i))
		var built := _window(float(i) * 0.05)
		lesson.teach(built["window"], built["values"], "yes")
	_check(lesson.exemplar_count() == n,
		"every taught yes is counted, uncapped (%d)" % lesson.exemplar_count())
	_check(not lesson.snapshot().has("last_distance"),
		"the snapshot carries no distance: there is no second ruler")
	var undone := lesson.undo_last()
	_check(bool(undone.get("ok", false)), "undo_last() un-counts the last window")
	_check(lesson.exemplar_count() == n - 1,
		"and the yes count drops by exactly one (%d)" % lesson.exemplar_count())
	lesson.free()


func _test_rolling_play_wilson_and_no_activation() -> void:
	var lesson := _new_lesson()
	lesson.set_consent(true)
	# Teach a stable cluster of exemplars first.
	for i in 3:
		var built := _window(float(i) * 0.02)
		lesson.teach(built["window"], built["values"], "yes")
	for i in 6:
		var built := _window(float(i) * 0.02 + 0.01)
		lesson.teach(built["window"], built["values"], "yes")
	var rolling := lesson.rolling_play()
	_check(String(rolling.get("mode", "")) == Contracts.ROLLING_PLAY_MODE,
		"rolling_play reports rolling_play mode")
	_check(int(rolling.get("n", -1)) <= Contracts.ROLLING_PLAY_N,
		"rolling_play window is capped at N=%d" % Contracts.ROLLING_PLAY_N)
	_check(float(rolling.get("recall_low", -1.0)) <= float(rolling.get("recall", 0.0))
		and float(rolling.get("recall", 0.0)) <= float(rolling.get("recall_high", 2.0)),
		"Wilson interval brackets the point recall estimate")
	_check(bool(rolling.get("may_activate", true)) == false,
		"rolling_play never authorizes activation")
	var snapshot := lesson.snapshot()
	_check(bool(snapshot.get("may_request_receipt", true)) == false,
		"a rolling_play lesson may never request a Receipt")
	lesson.free()


func _test_shape_mismatch_rejected() -> void:
	var lesson := _new_lesson()
	lesson.set_consent(true)
	var w1 := _window(0.0, 40)
	lesson.teach(w1["window"], w1["values"], "yes")
	var w2 := _window(0.0, 80)
	var result := lesson.teach(w2["window"], w2["values"], "yes")
	_check(not bool(result.get("ok", true)),
		"a window with a different [C,T] than the pinned contract is refused")
	_check(lesson.exemplar_count() == 1, "the mismatched window is never counted")
	lesson.free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
