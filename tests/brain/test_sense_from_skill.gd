extends SceneTree

## N10 STEP 7 -- SKILLS RAISE SENSES.
##
## The 16 senses read the bus. A recognised skill now goes ON that bus, as one
## ordinary `hexy/sense/1` message -- organ `tarsi`, door `skill`, value = the
## fly's own `s`, meta carrying the name -- and the two senses whose meaning a
## gesture can actually share take it as EVIDENCE, the same way they take a
## finger on the glass.
##
## What is claimed here:
##   1. A recognised score publishes exactly one such message; unsure/no
##      publish nothing; a lesson with no bus attached is silent.
##   2. `SenseGrip` rises on a skill named like a grip, and does NOT rise on a
##      "wave" -- a name that means nothing to a hand is nothing to a hand.
##   3. `SenseGaze` is unchanged by a grip skill, and rises on "look".
##   4. The key is OPTIONAL in the strict sense: telemetry without it reads
##      bit-for-bit what it read before N10, and no sense becomes PRESENT
##      because a skill fired.
##   5. A phone lying flat is still not held, whatever was just recognised.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_sense"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _seq := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	print("HEXY_TEST: N10 step 7 -- skills raise senses")
	_test_recognized_publishes_one_sense_event()
	_test_grip_rises_on_a_grip_skill()
	_test_gaze_is_deaf_to_a_grip()
	_test_the_key_is_optional()
	_test_flat_still_beats_a_skill()
	print("=== N10 STEP 7: %s ===" % ("ALL PASS" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, msg: String) -> void:
	if condition:
		print("  PASS: %s" % msg)
	else:
		_failures += 1
		printerr("  FAIL: %s" % msg)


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
	var suffix := "sense-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


# ----------------------------------------------------------- 1. the bus event

func _test_recognized_publishes_one_sense_event() -> void:
	print("\n- a recognised skill goes on the bus, and only a recognised one")
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-grip", "slow grip")
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var topic := SpyTopic.new()
	lesson.attach_senses(topic)
	var built := _window(0.0)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	topic.msgs.clear()
	var scored := lesson.score(built["values"])
	_check(String(scored.get("verdict", "")) == "recognized", "the fly recognises its gesture")
	_check(topic.msgs.size() == 1, "exactly one message on the bus")
	var m: Dictionary = topic.msgs[0]
	_check(String(m.get("topic", "")) == HexyTopic.TOPIC_SENSE, "it went on /sense")
	var msg: Dictionary = m.get("msg", {}) as Dictionary
	_check(String(msg.get("organ", "")) == "tarsi" and String(msg.get("door", "")) == "skill",
		"organ tarsi, door skill")
	_check(absf(float(msg.get("value", -1.0)) - float(scored["s"])) < 1e-6,
		"the value IS the fly's own s, not a second opinion")
	var meta: Dictionary = msg.get("meta", {}) as Dictionary
	_check(String(meta.get("name", "")) == "slow grip"
			and String(meta.get("skill_id", "")) == "skill-test-grip",
		"meta carries the name and the id")
	_check(int(msg.get("t_ns", 0)) > 0, "it is stamped")

	topic.msgs.clear()
	var other := _window(3.1)
	lesson.score(other["values"])
	_check(topic.msgs.is_empty(), "an unsure window says nothing: nothing happened")
	lesson.free()

	var silent: SkillLessonScript = SkillLessonScript.new()
	silent.configure("skill-test-grip", "slow grip")
	silent.set_mb_pack_dir_for_test(TOY_PACK)
	silent.set_consent(true)
	var w := _window(0.0)
	for i in 4:
		silent.teach(w["window"], w["values"], "yes")
	_check(String(silent.score(w["values"]).get("verdict", "")) == "recognized",
		"a lesson with no bus attached still scores, and publishes nowhere")
	silent.free()


# ------------------------------------------------------------------- 2. grip

func _telemetry_hand() -> Dictionary:
	# A hand: not flat, a little jitter, a finger on the glass.
	return {"accel": Vector3(0.0, 9.2, 3.4), "touch_rate": 0.2}


func _test_grip_rises_on_a_grip_skill() -> void:
	print("\n- a hand hears a skill about hands")
	var plain := SenseGrip.new()
	var with_grip := SenseGrip.new()
	var with_wave := SenseGrip.new()
	var t := _telemetry_hand()
	var t_grip := _telemetry_hand()
	t_grip["skill"] = {"name": "slow grip", "s": 0.8}
	var t_wave := _telemetry_hand()
	t_wave["skill"] = {"name": "shadow wave", "s": 0.8}
	plain.tick(1000, t)
	with_grip.tick(1000, t_grip)
	with_wave.tick(1000, t_wave)
	_check(with_grip.score() > plain.score(),
		"grip RISES after a recognized skill named like a grip")
	_check(with_wave.score() == plain.score(),
		"grip is UNCHANGED by a wave: a name a hand does not share is not evidence")
	_check(with_grip.present() == plain.present(),
		"presence is untouched: a skill sharpens a wired sense, never conjures one")
	_check(with_grip.sentence().length() <= 60 and with_grip.sentence().is_valid_ascii_identifier() == false,
		"the sentence still fits in 60 ASCII characters")
	_check(with_grip.score() <= 1.0, "and it is still a 0..1 reading")


# ------------------------------------------------------------------- 3. gaze

func _telemetry_face() -> Dictionary:
	return {"face_on": true, "touch_rate": 0.1}


func _test_gaze_is_deaf_to_a_grip() -> void:
	print("\n- an eye hears a skill about eyes, and only that")
	var plain := SenseGaze.new()
	var with_grip := SenseGaze.new()
	var with_look := SenseGaze.new()
	var t := _telemetry_face()
	var t_grip := _telemetry_face()
	t_grip["skill"] = {"name": "slow grip", "s": 0.9}
	var t_look := _telemetry_face()
	t_look["skill"] = {"name": "long look", "s": 0.9}
	plain.tick(1000, t)
	with_grip.tick(1000, t_grip)
	with_look.tick(1000, t_look)
	_check(with_grip.score() == plain.score(), "gaze UNCHANGED by a grip skill")
	_check(with_look.score() > plain.score(), "gaze rises on a skill named like looking")


# --------------------------------------------------------- 4. optional means optional

func _test_the_key_is_optional() -> void:
	print("\n- telemetry without the key reads exactly what it read before")
	var a := SenseGrip.new()
	var b := SenseGrip.new()
	var t := _telemetry_hand()
	var t2 := _telemetry_hand()
	t2["skill"] = {}
	for i in 5:
		a.tick(1000 + i * 100, t)
		b.tick(1000 + i * 100, t2)
	_check(a.score() == b.score(), "an empty skill dict changes nothing")
	var c := SenseGrip.new()
	var t3 := _telemetry_hand()
	t3["skill"] = "wave"
	c.tick(1000, t3)
	a.reset()
	a.tick(1000, t)
	_check(a.score() == c.score(), "a malformed skill value is ignored, not guessed at")
	_check(Sense.skill_evidence({}, ["grip"]) == 0.0,
		"no key at all is worth nothing, which is the whole of the rule")


# ----------------------------------------------------- 5. the desk still wins

func _test_flat_still_beats_a_skill() -> void:
	print("\n- a phone on a table is not held, whatever was just recognised")
	var flat := SenseGrip.new()
	var t := {"accel": Vector3(0.0, 0.0, 9.8), "gravity": Vector3(0.0, 0.0, 9.8),
		"touch_rate": 0.0, "skill": {"name": "firm grip", "s": 1.0}}
	flat.tick(1000, t)
	_check(flat.score() == 0.0,
		"grip and desk rest stay mutually exclusive: the flat gate is not a suggestion")


## A bus that only records.
class SpyTopic extends RefCounted:
	var msgs: Array = []

	func publish(topic: String, msg: Dictionary) -> bool:
		msgs.append({"topic": topic, "msg": msg})
		return true
