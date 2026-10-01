extends SceneTree

## N10 STEP 1 -- A SKILL IS A REWARD.
##
## Recognising a taught gesture is a thing that HAPPENS to the creature, the
## same way a hand on the glass happens to it. `FlyBrain.REWARDS` therefore
## grows `skill_recognized` (0.5) and `skill_taught` (0.3), both tiers share
## the one table, and `SkillLesson` fires them through whatever living thing is
## attached -- a `Character`, a `FlyBrain` or a `FlyConnectome`, all three of
## which answer `reward_event(kind)` with the same arity.
##
## What is claimed here:
##   1. Both names exist in the table, on both tiers, with those valences.
##   2. After a RECOGNISED score the habit bias moved and `state().kc_active`
##      is non-empty -- a DAN fired on live Kenyon cells, not on nothing.
##   3. An UNSURE score pays nothing: nothing happened.
##   4. An accepted YES teach pays `skill_taught`; a NO teach pays nothing.
##   5. A lesson with no brain attached behaves exactly as it did before.

const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")
const FlyConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript := preload("res://scripts/logic/brain/character.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

const DIR := "res://scratch/skill/lesson_windows_reward"
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _seq := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	print("HEXY_TEST: N10 step 1 -- a skill is a reward")
	_test_table_has_both_names_on_both_tiers()
	_test_recognized_pays_and_the_dan_fires()
	_test_unsure_pays_nothing()
	_test_yes_teach_pays_and_no_teach_does_not()
	_test_no_brain_is_the_old_lesson()
	print("=== N10 STEP 1: %s ===" % ("ALL PASS" if _failures == 0 else "%d FAILED" % _failures))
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
	var suffix := "reward-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})


func _new_lesson() -> SkillLessonScript:
	var lesson: SkillLessonScript = SkillLessonScript.new()
	lesson.configure("skill-test-reward", "test reward gesture")
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	return lesson


## A brain with live Kenyon cells: one fed sample, so `learn()` has a pattern
## to reinforce rather than an empty context.
func _live_brain() -> RefCounted:
	var brain: RefCounted = FlyBrainScript.new()
	brain.feed({"accel": Vector3(0.1, 0.2, 9.7), "gyro": Vector3(0.02, 0.0, 0.01),
		"lux": 120.0, "solar_hour": 10.0, "touch": 0.4}, 0.1)
	return brain


static func _bias_sum(bias: Array) -> float:
	var total := 0.0
	for b in bias:
		total += absf(float(b))
	return total


# ------------------------------------------------------------------ 1. table

func _test_table_has_both_names_on_both_tiers() -> void:
	print("\n- the dopaminergic table")
	_check(FlyBrainScript.REWARDS.has("skill_recognized")
			and absf(float(FlyBrainScript.REWARDS["skill_recognized"]) - 0.5) < 1e-6,
		"FlyBrain.REWARDS.skill_recognized is 0.5")
	_check(FlyBrainScript.REWARDS.has("skill_taught")
			and absf(float(FlyBrainScript.REWARDS["skill_taught"]) - 0.3) < 1e-6,
		"FlyBrain.REWARDS.skill_taught is 0.3")
	_check(FlyConnectomeScript.REWARDS.has("skill_recognized")
			and FlyConnectomeScript.REWARDS.has("skill_taught"),
		"the connectome tier reads the same table, so both names are live there too")
	var brain := _live_brain()
	_check(absf(float(brain.reward_event("skill_recognized")) - 0.5) < 1e-6,
		"reward_event('skill_recognized') applies 0.5")
	_check(absf(float(brain.reward_event("skill_taught")) - 0.3) < 1e-6,
		"reward_event('skill_taught') applies 0.3")
	_check(float(brain.reward_event("skill_invented")) == 0.0,
		"an unknown name is ignored rather than guessed at")
	var ch: RefCounted = CharacterScript.new()
	_check(absf(float(ch.reward_event("skill_recognized")) - 0.5) < 1e-6,
		"Character.reward_event carries the same name through")


# ------------------------------------------------------- 2. recognized pays

func _test_recognized_pays_and_the_dan_fires() -> void:
	print("\n- a recognised window fires a DAN on live Kenyon cells")
	var lesson := _new_lesson()
	var brain := _live_brain()
	lesson.attach_senses(BusToBrain.new(brain))
	var built := _window(0.0)
	# Teach the same gesture until the column owns it.
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	var before: Array = brain.state()["habit_bias"]
	var before_sum := _bias_sum(before)
	var scored := lesson.score(built["values"])
	_check(String(scored.get("verdict", "")) == "recognized",
		"four YES windows later the fly recognises its own gesture")
	var after: Dictionary = brain.state()
	_check(_bias_sum(after["habit_bias"]) != before_sum,
		"the habit bias MOVED after the recognised score")
	_check((after["kc_active"] as Array).size() > 0,
		"state().kc_active is non-empty: the DAN fired on cells that were live")
	lesson.free()


# ------------------------------------------------------- 3. unsure pays none

func _test_unsure_pays_nothing() -> void:
	print("\n- an unsure window pays nothing")
	var lesson := _new_lesson()
	var brain := _live_brain()
	lesson.attach_senses(BusToBrain.new(brain))
	var taught := _window(0.0)
	lesson.teach(taught["window"], taught["values"], "yes")
	var other := _window(3.1)
	var before := _bias_sum(brain.state()["habit_bias"])
	var scored := lesson.score(other["values"])
	_check(String(scored.get("verdict", "")) != "recognized",
		"a window the column does not own is not recognised")
	_check(_bias_sum(brain.state()["habit_bias"]) == before,
		"nothing happened, so no dopamine and the habit bias did not move")
	lesson.free()


# ------------------------------------------------------------ 4. teach pays

func _test_yes_teach_pays_and_no_teach_does_not() -> void:
	print("\n- an accepted YES is itself an event")
	var lesson := _new_lesson()
	var counter := RewardCounter.new()
	lesson.attach_senses(counter)
	var built := _window(1.7)
	lesson.teach(built["window"], built["values"], "yes")
	_check(int(counter.seen.get("skill_taught", 0)) == 1,
		"one accepted YES teach pays skill_taught exactly once")
	var other := _window(4.4)
	lesson.teach(other["window"], other["values"], "no")
	_check(int(counter.seen.get("skill_taught", 0)) == 1,
		"a NO teach pays nothing: the human said this was not the gesture")
	# A refused teach (wrong shape) must not pay either.
	var thin := _window(1.7, 8)
	lesson.teach(thin["window"], thin["values"], "yes")
	_check(int(counter.seen.get("skill_taught", 0)) == 1,
		"a REFUSED teach pays nothing: the column never moved")
	lesson.free()


# ---------------------------------------------------------- 5. no brain, no change

func _test_no_brain_is_the_old_lesson() -> void:
	print("\n- a lesson with nothing attached is the pre-N10 lesson")
	var lesson := _new_lesson()
	var built := _window(2.2)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	var scored := lesson.score(built["values"])
	_check(bool(scored.get("ok", false)) and String(scored["verdict"]) == "recognized",
		"scoring still works with no brain to pay")
	lesson.free()


## The bus, one hop long: what the lesson publishes lands in `route_sense`,
## exactly as HexyTopic would deliver it to the living thing (W10a).
class BusToBrain extends RefCounted:
	var brain: RefCounted

	func _init(b: RefCounted) -> void:
		brain = b

	func publish(_topic: String, msg: Dictionary) -> bool:
		brain.route_sense(msg)
		return true


## A bus that only counts the reward each skill Sense would fire.
class RewardCounter extends RefCounted:
	var seen: Dictionary = {}

	func publish(_topic: String, msg: Dictionary) -> bool:
		var kind: String = FlyBrainScript.skill_reward_kind(msg)
		if kind != "":
			seen[kind] = int(seen.get(kind, 0)) + 1
		return true
