extends SceneTree

## FLY ALONE (decision 2026-09-22, night). `ffbrain-mb/1` is the ONLY engine
## in the skill path. There is no prototype_dtw inside the lesson, no referee,
## no driver flag and no second verdict: `score()` returns the fly's numbers at
## top level, a missing pack makes the lesson UNAVAILABLE rather than falling
## back to a distance, and the expression, the observation row and
## `rolling_play` all read the one fly verdict.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_fly_alone"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


func _initialize() -> void:
	_test_no_pack_makes_the_lesson_unavailable()
	_test_thin_window_is_teachable_alone()
	_test_fly_verdict_is_the_lesson_verdict()
	_test_no_dtw_fields_anywhere()
	_test_expression_and_rolling_read_the_fly()
	quit(0 if _failures == 0 else 1)


## skill-contract §1a: mb needs C >= 6 continuous channels. Six in-tree channels:
## magnetic x/y/z + light + proximity + pressure, one grid for the fixture.
func _manifest_c6() -> Array:
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	return channels


func _window(seed_value: float, samples := 40, channels: Array = []) -> Dictionary:
	_seq += 1
	if channels.is_empty():
		channels = _manifest_c6()
	var c := channels.size()
	var values := PackedFloat32Array()
	values.resize(c * samples)
	for ch in c:
		for t in samples:
			values[ch * samples + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "mb-lesson-%04d" % _seq
	var built := SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})
	return built


func _new_lesson() -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-gesture-mb", "test gesture mb")
	return lesson


## A missing pack is not a fallback to a second ruler: the lesson says so and
## answers `unsure` with the reason, and teach() refuses outright.
func _test_no_pack_makes_the_lesson_unavailable() -> void:
	var lesson := _new_lesson()
	lesson.set_mb_pack_dir_for_test("res://tests/golden/does-not-exist")
	lesson.set_consent(true)
	var built := _window(0.0)
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(not bool(result.get("ok", true)), "teach() refuses with no pack")
	_check(String((result.get("error", {}) as Dictionary).get("code", "")) == "mb_unavailable",
		"and names mb_unavailable as the reason")
	_check(lesson.mb == null, "mb stays null when the pack cannot be found")
	_check(lesson.mb_status.begins_with("unavailable:"),
		"mb_status names why it is unavailable")
	var scored := lesson.score(built["values"])
	_check(not bool(scored.get("ok", true)), "score() is not ok with no pack")
	_check(String(scored.get("verdict", "")) == "unsure",
		"score() answers unsure with no pack, never a DTW fallback")
	_check(String(scored.get("reason", "")) == lesson.mb_status,
		"and carries mb_status as the reason (%s)" % String(scored.get("reason", "")))
	_check(not scored.has("D") and not scored.has("reject_distance"),
		"there is no distance and no reject line anywhere in the result")
	var snapshot := lesson.snapshot()
	_check(String(snapshot.get("mb_status", "")).begins_with("unavailable:"),
		"snapshot reports the unavailable mb_status")
	_check(String(snapshot.get("expression", "")) == "idle",
		"an unavailable lesson strikes no pose but idle")
	lesson.free()


## skill-contract 1a revised 2026-09-23: one sensor is teachable alone.
func _test_thin_window_is_teachable_alone() -> void:
	var lesson := _new_lesson()
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var built := _window(0.0, 40, [Light.channel_manifest(false)])
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(bool(result.get("ok", false)), "teach() accepts a C=1 window: %s" % str(result))
	_check(lesson.mb != null, "mb is mounted on a one-channel window")
	_check(lesson.mb != null and lesson.mb.thin, "the engine says the window is thin (C < 6)")
	_check(lesson.mb_status != "unavailable:window_too_thin",
		"a thin window is not a refusal, got %s" % lesson.mb_status)
	lesson.free()


## The fly's own result, at top level, in the lesson's vocabulary.
func _test_fly_verdict_is_the_lesson_verdict() -> void:
	var lesson := _new_lesson()
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var built := _window(0.0)
	lesson.clear_trace()
	var result := lesson.teach(built["window"], built["values"], "yes")
	_check(bool(result.get("ok", false)), "first teach() succeeds with the toy pack")
	_check(lesson.mb_status == "ready", "mb_status is ready once the toy pack loads")
	_check(lesson.trace() == ["score", "log", "absorb"],
		"teach() still runs score, then log, then absorb, in that exact order")
	var observation: Dictionary = result["observation"]
	_check(String(observation.get("engine", "")) == "ffbrain-mb/1",
		"the observation names the one engine that scored it")
	var engine_verdicts: Dictionary = observation.get("engine_verdicts", {}) as Dictionary
	_check(engine_verdicts.has("mb") and not engine_verdicts.has("dtw"),
		"only the mb verdict is logged; there is no dtw half")
	_check(bool((engine_verdicts["mb"] as Dictionary).get("ok", false)),
		"the mb verdict for a ready engine is ok")

	var scored := lesson.score(built["values"])
	for key in ["s", "verdict", "matched", "s_plus", "s_minus", "raw", "bag"]:
		_check(scored.has(key), "score() publishes %s at top level" % key)
	_check(scored.has("mb"), "score() still carries the engine's own dict under mb")
	var mb_score: Dictionary = scored["mb"]
	_check(float(scored["s"]) == float(mb_score.get("s", -1.0)),
		"the top-level s IS the fly's s")
	_check(String(scored["verdict"]) ==
			SkillLessonScript.mb_verdict_to_lesson(String(mb_score.get("verdict", ""))),
		"the verdict is the fly's, mapped to recognized/no/unsure")
	_check(SkillLessonScript.mb_verdict_to_lesson("recognized") == "recognized" \
			and SkillLessonScript.mb_verdict_to_lesson("background") == "no" \
			and SkillLessonScript.mb_verdict_to_lesson("") == "unsure",
		"the mapping is recognized -> recognized, background -> no, else unsure")
	var snapshot := lesson.snapshot()
	_check(String(snapshot.get("engine", "")) == "ffbrain-mb/1",
		"snapshot names the one engine")
	_check(snapshot.has("mb_s") and snapshot.has("mb_verdict"),
		"snapshot carries the last mb s and verdict")
	lesson.free()


## Nothing named driver, driving_verdict or referee survives anywhere the
## creature, a panel or a Receipt can read.
func _test_no_dtw_fields_anywhere() -> void:
	var lesson := _new_lesson()
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var gone := ["D", "reject_distance", "max_loo", "driver", "driving_verdict",
		"referee", "last_distance"]
	for i in 3:
		var built := _window(float(i) * 0.05)
		var taught := lesson.teach(built["window"], built["values"], "yes")
		var scored: Dictionary = taught["score"]
		var observation: Dictionary = taught["observation"]
		for key in gone:
			_check(not scored.has(key), "teach()'s score has no %s" % key)
			_check(not observation.has(key), "the observation row has no %s" % key)
	var query := _window(0.01)
	var s := lesson.score(query["values"])
	var snapshot := lesson.snapshot()
	for key in gone:
		_check(not s.has(key), "score() has no %s" % key)
		_check(not snapshot.has(key), "snapshot has no %s" % key)
	_check(String(lesson.qwen_state_line()).find("ref ") < 0,
		"the qwen state line carries no referee half")
	lesson.free()


func _test_expression_and_rolling_read_the_fly() -> void:
	var lesson := _new_lesson()
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var want := {"recognized": "delight", "unsure": "hesitate", "no": "idle"}
	for i in 9:
		var built := _window(float(i) * 0.02)
		var taught := lesson.teach(built["window"], built["values"], "yes")
		var verdict := String((taught["score"] as Dictionary).get("verdict", ""))
		var pose := String(lesson.expression())
		_check(pose.split("-")[0] == String(want.get(verdict, "idle")),
			"the pose follows the fly verdict (%s -> %s)" % [verdict, pose])
	_check(lesson.exemplar_count() == 9,
		"yes windows are counted, not stored (%d)" % lesson.exemplar_count())
	var rolling := lesson.rolling_play()
	_check(bool(rolling.get("may_activate", true)) == false,
		"rolling_play never authorizes activation")
	_check(int(rolling.get("n", 0)) > 0, "rolling_play counts the fly-graded trials")
	var snapshot := lesson.snapshot()
	_check(bool(snapshot.get("may_request_receipt", true)) == false,
		"a fly-alone lesson may still never request a Receipt")
	lesson.free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
