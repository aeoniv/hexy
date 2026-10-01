extends SceneTree

## TEST SENSE SKILL HOP -- N10 STEP 7, the missing wire.
##
## SkillLesson publishes a recognised skill as one ordinary tarsi/skill Sense
## on the /sense topic. Senses.bind_bus subscribes to that same topic, so the
## event reaches the real Senses.tick() -- through the same telemetry Dictionary
## every other sense reads, not a side channel -- and SenseGrip rises on it.
## It is evidence for a MOMENT: three seconds after it lands, gone, whether or
## not another tick has run.

const SensesScript = preload("res://scripts/logic/senses/senses.gd")

var failures: int = 0
var _fake_ms: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST SENSE SKILL HOP ---")
	_test_hop_reaches_grip()
	_test_fades_after_3s()
	_test_callers_own_skill_key_wins()
	print("\n%d failing" % failures)
	quit(1 if failures > 0 else 0)


func _hand_telemetry() -> Dictionary:
	return {"accel": Vector3(0.0, 9.2, 3.4), "touch_rate": 0.2}


func _test_hop_reaches_grip() -> void:
	print("\n- a published skill reaches SenseGrip through the real tick")
	var topic := HexyTopic.new()
	var senses: Senses = SensesScript.new()
	senses.period_ms = 1
	senses.bind_bus(topic)
	_fake_ms = 0
	senses.skill_clock_ms = Callable(self, "_clock")

	# baseline, no skill on the bus at all.
	senses.tick(100, _hand_telemetry())
	var plain_score: float = senses.sense(Sense.HUMAN, 3).score()

	topic.publish(HexyTopic.TOPIC_SENSE,
		HexyMsg.sense("tarsi", "skill", 1, 0.8, {"name": "slow grip", "skill_id": "x"}))

	senses.tick(200, _hand_telemetry())
	var with_skill_score: float = senses.sense(Sense.HUMAN, 3).score()
	check(with_skill_score > plain_score,
		"grip rises once the skill event is on the bus")


func _test_fades_after_3s() -> void:
	print("\n- the evidence is a moment, not a state")
	var topic := HexyTopic.new()
	var senses: Senses = SensesScript.new()
	senses.period_ms = 1
	senses.bind_bus(topic)
	_fake_ms = 0
	senses.skill_clock_ms = Callable(self, "_clock")

	# a second Senses run through the exact same ticks, but with no skill
	# ever published, so its history matches tick-for-tick and its score is
	# the honest "nothing happened" baseline to compare the faded one against.
	# Sense's own score() is an exponential mean (Sense.ALPHA), so the raw
	# telemetry key disappearing at 3s does not snap the score back that same
	# tick -- it decays into the baseline over the ticks after, same as a
	# finger lifted off the glass would.
	var never: Senses = SensesScript.new()
	never.period_ms = 1

	topic.publish(HexyTopic.TOPIC_SENSE,
		HexyMsg.sense("tarsi", "skill", 1, 0.8, {"name": "slow grip"}))
	senses.tick(100, _hand_telemetry())
	never.tick(100, _hand_telemetry())
	var fresh: float = senses.sense(Sense.HUMAN, 3).score()

	# past the fade window: the raw "skill" key stops appearing in telemetry
	# from this tick on.
	_fake_ms = 3100
	for i in 30:
		senses.tick(200 + i * 100, _hand_telemetry())
		never.tick(200 + i * 100, _hand_telemetry())
	var faded: float = senses.sense(Sense.HUMAN, 3).score()
	var never_score: float = never.sense(Sense.HUMAN, 3).score()

	check(faded < fresh, "the score has fallen back once 3s have passed")
	check(absf(faded - never_score) < 0.001,
		"and, given ticks to decay, it converges on exactly what no skill ever read")


func _test_callers_own_skill_key_wins() -> void:
	print("\n- a caller who already carries 'skill' is never overwritten")
	var topic := HexyTopic.new()
	var senses: Senses = SensesScript.new()
	senses.period_ms = 1
	senses.bind_bus(topic)
	_fake_ms = 0
	senses.skill_clock_ms = Callable(self, "_clock")

	topic.publish(HexyTopic.TOPIC_SENSE,
		HexyMsg.sense("tarsi", "skill", 1, 0.9, {"name": "slow grip"}))
	var t: Dictionary = _hand_telemetry()
	t["skill"] = {"name": "shadow wave", "s": 0.9}
	senses.tick(100, t)
	check(String(t.get("skill", {}).get("name", "")) == "shadow wave",
		"the caller's own telemetry.skill is untouched by the bus event")


func _clock() -> int:
	return _fake_ms
