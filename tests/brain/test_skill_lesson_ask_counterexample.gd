extends SceneTree

## N8 step 3 "Ask" -- on an UNSURE call the creature asks for the informative
## lesson, which is not another "yes": it is the window that already lights
## most of the skill's KC cells and that the human did NOT accept. The choice
## is the lesson's, made from mb's own `explain()` overlap; Qwen may narrate
## the sentence but never picks the window, and never supplies evidence.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_ask"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"

var _failures := 0
var _seq := 0


func _initialize() -> void:
	_test_no_pack_never_asks()
	_test_ask_picks_the_overlapping_unaccepted_window()
	_test_a_yes_window_is_never_the_counterexample()
	quit(0 if _failures == 0 else 1)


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
	var suffix := "ask-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _new_lesson(pack_dir: String) -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-ask", "test ask")
	lesson.set_mb_pack_dir_for_test(pack_dir)
	lesson.set_consent(true)
	return lesson


## Overlap is a fact about a KC code, and with no pack there is no code space.
## A packless creature says nothing rather than guessing.
func _test_no_pack_never_asks() -> void:
	var lesson := _new_lesson("res://tests/golden/does-not-exist")
	for i in 3:
		var built := _window(float(i) * 0.05)
		lesson.teach(built["window"], built["values"], "yes")
	var query := _window(1.7)
	lesson.score(query["values"])
	_check(lesson.ask_counterexample().is_empty(),
		"a lesson with no pack never asks for a counterexample")
	_check(lesson.ask_ring().is_empty(), "the ask ring stays empty with no pack")
	_check((lesson.snapshot().get("ask", {}) as Dictionary).is_empty(),
		"the snapshot's ask field is empty with no pack")
	lesson.free()


func _test_ask_picks_the_overlapping_unaccepted_window() -> void:
	var lesson := _new_lesson(TOY_PACK)
	for i in 3:
		var built := _window(float(i) * 0.05)
		lesson.teach(built["window"], built["values"], "yes")
	_check(lesson.mb_status == "ready", "mb_status is ready with the toy pack")
	# A near miss: close enough to share cells, rejected by the human.
	var near := _window(0.35)
	lesson.teach(near["window"], near["values"], "no")
	var ring_before := lesson.ask_ring().size()
	_check(ring_before >= 4, "every taught window is in the ask ring (%d)" % ring_before)

	var asked := {}
	for i in 8:
		var query := _window(0.4 + float(i) * 0.15)
		var scored := lesson.score(query["values"])
		if String(scored.get("verdict", "")) != "unsure":
			continue
		asked = lesson.ask_counterexample()
		if not asked.is_empty():
			break
	_check(not asked.is_empty(), "an unsure creature asks for a counterexample")
	if asked.is_empty():
		lesson.free()
		return
	_check(int(asked.get("window_index", 0)) > 0, "the request names a window index")
	_check(float(asked.get("overlap", 0.0)) > 0.0,
		"the window it asks for overlaps the skill's code (%.2f)" % float(asked.get("overlap", 0.0)))
	_check(String(asked.get("hint", "")) != "", "the request carries one rendered line")
	_check(String(asked.get("skill_id", "")) == "skill-test-ask",
		"the request names the skill it is about")
	# It is the MOST overlapping unaccepted window, not merely one of them.
	var best := 0.0
	for item in lesson.ask_ring():
		var entry: Dictionary = item
		if String(entry.get("user_label", "")) == "yes":
			continue
		best = maxf(best, float(entry["overlap"]))
	_check(is_equal_approx(float(asked["overlap"]), best),
		"the request is the MOST overlapping unaccepted window (%.3f vs %.3f)"
			% [float(asked["overlap"]), best])
	_check(lesson.ask_counterexample("skill-other").is_empty(),
		"a request for another skill's counterexample is refused")
	print("  ask -> %s" % String(asked["hint"]))
	lesson.free()


func _test_a_yes_window_is_never_the_counterexample() -> void:
	var lesson := _new_lesson(TOY_PACK)
	var yes_indices: Array = []
	for i in 4:
		var built := _window(float(i) * 0.05)
		lesson.teach(built["window"], built["values"], "yes")
	for item in lesson.ask_ring():
		var entry: Dictionary = item
		if String(entry.get("user_label", "")) == "yes":
			yes_indices.append(int(entry["window_index"]))
	_check(yes_indices.size() == 4, "all four accepted windows are labelled yes in the ring")
	for i in 6:
		var query := _window(0.5 + float(i) * 0.2)
		lesson.score(query["values"])
		var asked := lesson.ask_counterexample()
		if asked.is_empty():
			continue
		_check(not yes_indices.has(int(asked["window_index"])),
			"a window the human accepted is never asked for as a counterexample")
	# The ring is bounded: it is a short memory, never a store.
	for i in 30:
		var query := _window(2.0 + float(i) * 0.1)
		lesson.score(query["values"])
	_check(lesson.ask_ring().size() <= SkillLessonScript.ASK_RING,
		"the ask ring stays bounded at ASK_RING (%d)" % lesson.ask_ring().size())
	lesson.free()


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
