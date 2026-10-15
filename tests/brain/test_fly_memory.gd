extends MainLoop

## DOPAMINE, SEED, AND SLEEP.
##
## Three claims, each of them about the mushroom body doing something real:
##   1. A named event moves the habit bias, because a DAN fired on live KCs.
##   2. The KC projection is seeded from disk, so yesterday's hash is today's.
##   3. Weights fade slower at night, when sleep both permits and protects.

const FlyBrainScript := preload("res://scripts/logic/brain/fly_brain.gd")
const FlyMushroomBodyScript := preload("res://scripts/logic/brain/fly_mushroom_body.gd")
const CharacterScript := preload("res://scripts/logic/brain/character.gd")
const ConnectomeScript := preload("res://scripts/logic/brain/fly_connectome.gd")
const TopicScript := preload("res://scripts/logic/mesh/topic.gd")

var passes := 0
var failures := 0


func check(condition: bool, msg: String) -> void:
	if condition:
		passes += 1
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)


func _process(_delta: float) -> bool:
	print("HEXY_TEST: Running Fly Memory Suite (dopamine, seed, sleep)...")
	_test_reward_events()
	_test_seed_persistence()
	_test_sleep_decay()

	print("\n=== FLY MEMORY RESULTS ===")
	print("Passed: %d, Failed: %d" % [passes, failures])
	if failures == 0:
		print("=== ALL PASS === (The Fly Remembers)")
	return true


func _senses(fill: float) -> PackedFloat32Array:
	var v := PackedFloat32Array()
	v.resize(16)
	v.fill(fill)
	return v


# ---------------------------------------------------------------- 1. dopamine

func _test_reward_events() -> void:
	print("\n• Testing that named events teach the mushroom body...")
	var brain: RefCounted = FlyBrainScript.new()
	check(FlyBrainScript.REWARDS.has("cast_confirmed"), "REWARDS table names cast_confirmed")
	check(float(FlyBrainScript.REWARDS["startle"]) < 0.0, "startle is a punishment, not a reward")

	# A pattern must be live before dopamine means anything.
	brain.feed({"senses": _senses(0.5), "solar_hour": 12.0}, 1.0 / 60.0)
	check(brain.mushroom_body.active_kcs.size() == 16, "A KC pattern is present before the reward")

	var before: Array[float] = brain.state()["habit_bias"]
	var sum_before := 0.0
	for b in before:
		sum_before += b
	for i in range(10):
		brain.reward_event("cast_confirmed")
	var after: Array[float] = brain.state()["habit_bias"]
	var sum_after := 0.0
	for b in after:
		sum_after += b
	check(sum_after > sum_before + 0.5,
		"cast_confirmed raised habit_bias on the live pattern (%.3f -> %.3f)" % [sum_before, sum_after])

	# Punishment pulls the other way.
	var brain2: RefCounted = FlyBrainScript.new()
	brain2.feed({"senses": _senses(0.5), "solar_hour": 12.0}, 1.0 / 60.0)
	for i in range(10):
		brain2.reward_event("battery_critical")
	var punished: Array[float] = brain2.state()["habit_bias"]
	var sum_punished := 0.0
	for b in punished:
		sum_punished += b
	check(sum_punished < 0.0, "battery_critical drove the habit bias negative (%.3f)" % sum_punished)

	check(brain.reward_event("no_such_event") == 0.0, "An unknown event name teaches nothing")

	# The startle wires itself: no caller has to call reward_event for it.
	var brain3: RefCounted = FlyBrainScript.new()
	brain3.feed({"senses": _senses(0.5), "accel": Vector3(0.0, -9.8, 0.0)}, 1.0 / 60.0)
	brain3.feed({"senses": _senses(0.5), "accel": Vector3.ZERO}, 1.0 / 60.0)
	var startled_bias: Array[float] = brain3.state()["habit_bias"]
	var sum_startled := 0.0
	for b in startled_bias:
		sum_startled += b
	check(sum_startled < 0.0, "A freefall startle punished the live pattern by itself (%.3f)" % sum_startled)

	# And the character forwards the whole thing.
	ConnectomeScript.override_pack_dir = "res://tests/no-pack"
	var ch: RefCounted = CharacterScript.new()
	check(ch.has_method("reward_event"), "Character exposes reward_event")
	ch.feed_senses({"senses": _senses(0.6), "solar_hour": 12.0}, 1.0 / 60.0)
	ch.readout().levels = [0.5, 0.5, 0.5, 0.5, 0.5, 0.5]
	var q_before: PackedFloat64Array = ch.to_q6_bias(true)
	for i in range(20):
		ch.reward_event("owner_tap")
	var q_after: PackedFloat64Array = ch.to_q6_bias(true)
	var moved := false
	for i in range(6):
		if absf(q_after[i] - q_before[i]) > 0.001:
			moved = true
	check(moved, "reward learning reaches the Q6 habit bias without changing cell levels")
	var topic: RefCounted = TopicScript.new()
	var through_bus: RefCounted = CharacterScript.new()
	through_bus.attach_bus(topic)
	through_bus.feed_senses({"senses": _senses(0.6), "solar_hour": 12.0}, 1.0 / 60.0)
	var habits_before: Array = through_bus.get_fly_state().habit_bias.duplicate()
	topic.publish("/sense", {"kind": "sense", "organ": "tarsi", "door": "skill", "t_ns": 1, "value": {"name": "wave", "s": 0.9}, "meta": {"event": "recognized"}})
	var habits_after: Array = through_bus.get_fly_state().habit_bias
	check(habits_after != habits_before and through_bus.fly_stage.get("_rewarded"), "a character on the bus routes skill dopamine to learning and stage")
	through_bus.detach_bus()
	ConnectomeScript.override_pack_dir = ""


# ------------------------------------------------------------------- 2. seed

func _test_seed_persistence() -> void:
	print("\n• Testing that the KC projection is seeded from disk...")
	var seed_a: int = FlyMushroomBodyScript.install_seed()
	var seed_b: int = FlyMushroomBodyScript.install_seed()
	check(seed_a == seed_b, "install_seed() is stable across calls (%d)" % seed_a)
	check(FileAccess.file_exists(FlyMushroomBodyScript.SEED_PATH), "The seed file exists after first run")

	var mb_a: RefCounted = FlyMushroomBodyScript.new()
	var mb_b: RefCounted = FlyMushroomBodyScript.new()
	check(mb_a.seed == seed_a, "FlyMushroomBody.seed exposes the install seed")

	var ctx := [0.1, 0.8, 0.2, 0.9, 0.0, 0.5, 0.3, 0.4, 0.7, 0.6, 0.2, 0.1, 0.9, 0.8, 0.5, 0.3]
	mb_a.encode_context(ctx)
	mb_b.encode_context(ctx)
	check(FlyMushroomBodyScript.hamming_distance(mb_a.context_hash, mb_b.context_hash) == 0,
		"Two bodies on the same install hash the same context identically")

	var mb_other: RefCounted = FlyMushroomBodyScript.new(12345)
	mb_other.encode_context(ctx)
	check(mb_other.seed == 12345, "An explicit seed overrides the install seed")
	check(FlyMushroomBodyScript.hamming_distance(mb_a.context_hash, mb_other.context_hash) > 0,
		"A different seed wires a different projection")


# ------------------------------------------------------------------ 3. sleep

func _test_sleep_decay() -> void:
	print("\n• Testing that sleep prunes slower than noon...")
	var ctx := [0.1, 0.8, 0.2, 0.9, 0.0, 0.5, 0.3, 0.4, 0.7, 0.6, 0.2, 0.1, 0.9, 0.8, 0.5, 0.3]

	var noon: RefCounted = FlyBrainScript.new()
	noon.feed({"senses": _senses(0.5), "solar_hour": 12.0}, 1.0 / 60.0)
	for i in range(20):
		noon.learn(1.0)
	var night: RefCounted = FlyBrainScript.new()
	night.feed({"senses": _senses(0.5), "solar_hour": 2.0}, 1.0 / 60.0)
	for i in range(20):
		night.learn(1.0)

	var noon_start: float = noon.state()["habit_bias"][0]
	var night_start: float = night.state()["habit_bias"][0]
	check(absf(noon_start - night_start) < 0.001, "Both brains start from the same learned weight")

	# One simulated hour of the clock they are each under.
	for i in range(360):
		noon.feed({"senses": _senses(0.5), "solar_hour": 12.0}, 10.0)
		night.feed({"senses": _senses(0.5), "solar_hour": 2.0}, 10.0)
	var noon_end: float = noon.state()["habit_bias"][0]
	var night_end: float = night.state()["habit_bias"][0]
	check(noon_end < noon_start, "Noon weights faded (%.4f -> %.4f)" % [noon_start, noon_end])
	check(night_end > noon_end,
		"Night weights decayed slower than noon (night %.4f > noon %.4f)" % [night_end, noon_end])

	# And the bare unit does the arithmetic it claims.
	var mb: RefCounted = FlyMushroomBodyScript.new()
	mb.encode_context(ctx)
	mb.learn([1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var w0: float = mb.predict_habit_bias()[0]
	mb.decay(100.0, 1.0)
	check(is_equal_approx(mb.predict_habit_bias()[0], w0), "Full protection decays nothing")
	mb.decay(100.0, 0.0)
	check(mb.predict_habit_bias()[0] < w0 * 0.9, "Zero protection sheds 0.002/s of the weight")
