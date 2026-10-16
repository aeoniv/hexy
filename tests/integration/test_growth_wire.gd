extends SceneTree
const Gates = preload("res://scripts/logic/q6/growth_gates.gd")
const Habits = preload("res://scripts/logic/journal/habits.gd")
const Corners = preload("res://scripts/logic/journal/corners.gd")
const Stage = preload("res://scripts/creature/stage.gd")
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectome = preload("res://scripts/logic/brain/fly_connectome.gd")
const Scratch = preload("res://tests/support/scratch.gd")
var failures: int = 0
var bad_labels: Array = []

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1
		bad_labels.append(label)

func _initialize() -> void:
	var stage = Stage.new()
	for skills in [0, 1]:
		for days in [0, 6, 7]:
			for rate in [0.0, 0.49, 0.5]:
				for weeks in [0, 3, 4]:
					var evidence: Dictionary = {"skills": skills, "tendency_days": days,
						"reply_rate": rate, "surprise_falling_weeks": weeks}
					var growth: Dictionary = Gates.evaluate(evidence)
					stage.set_growth(int(growth.phase) - 1)
					check(stage.creature.body.growth == Character.growth_from_evidence(evidence),
						"stage and creature agree at gate boundary")
	var absent: Dictionary = Gates.evaluate({"skills": 1})
	check(absent.gates["tendency_days"] == "absent" and absent.gates["reply_rate"] == "absent"
		and absent.gates["surprise_falling_weeks"] == "absent", "missing sources stay absent")
	var rows: Array = [{"line": 3, "day": 20}, {"line": 3, "day": 21}, {"line": 3, "day": 22}]
	var measured: Dictionary = Habits.measure(rows, 22, 3)
	check(measured.count == 1 and Gates.evaluate({"skills": 0, "habits": measured}).phase == 1,
		"three actual days form a habit and open no phase")
	var kept: Array = Corners.habit_formed([], measured.count > 0)
	stage.set_corners(kept)
	check(stage.creature.body.brain.corners == [9], "habit corner reaches tip 8")
	kept = Corners.hexy_linked(kept, true)
	stage.set_corners(kept)
	var lit: StandardMaterial3D = stage.creature.body.brain.tips[5].material_override
	var dim: StandardMaterial3D = stage.creature.body.brain.tips[4].material_override
	check(lit.emission_energy_multiplier > dim.emission_energy_multiplier, "linked corner lights its fixed tip")
	var dir: String = Scratch.make("wg_growth_wire")
	if dir != "":
		var old_pack: String = FlyConnectome.override_pack_dir
		FlyConnectome.override_pack_dir = "res://packs/ffbrain-flywire-v2"
		var old_consents: String = Consents.path()
		Consents.use_path(dir.path_join("consents.json"))
		var old_key: String = Ledger.key_path
		Ledger.key_path = dir.path_join("key.pem")
		var clock: Clock = Clock.fake(0, 100_000_000)
		var ring = Ring.new(dir.path_join("receipts.json"), clock)
		check(not ring.actions.corners.has(1), "no reading before a tick leaves corner 1 dark")
		ring.actions.commit_links([{"id": "linked-hexy", "name": "linked"}], ring.clock_ms())
		check(ring.actions.corners.has(6) and not ring.actions.corners.has(3) and not ring.actions.corners.has(11),
			"link receipt lights 6, not completed-act corners 3 or 11")
		var gathering: Dictionary = {"kind": "sensed", "completion_id": "gathering:start", "act": "gathering start",
			"source": "mesh", "addon": "people", "line": 6, "feeds": false}
		ring.actions.commit(gathering, ring.clock_ms())
		check(not ring.actions.corners.has(3) and not ring.actions.corners.has(11),
			"gathering start is not a sensed act completed")
		var tick: Dictionary = ring.tick(ring.clock_ms())
		check(ring.actions.growth_evidence({"mock": true, "skills": [{"steps": 10}]}) == {"mock": true},
			"laboratory tick is refused by the production evidence road")
		check(ring.actions.growth_evidence({"skills": [{"steps": 10}, {"steps": 0}, {"steps": 10, "mock": true}]}).get("skills") == 1,
			"the one production builder counts only confirmed real skills")
		check(ring.actions.corners.has(1), "first six-line reading lights corner 1")
		check(not ring.actions.corners.has(2), "ask before Allow all leaves corner 2 dark (asked=%s, ask=%s, path=%s)" %
			[str(ring.actions.asked()), str(tick.get("ask")), Consents.path()])
		ring.actions.is_android = false
		ring.act("allow_all")
		ring.tick(ring.clock_ms())
		check(ring.actions.corners.has(2), "first ask after Allow all lights corner 2")
		ring.actions._learned({})
		check(not ring.actions.corners.has(4), "learning without confirmation leaves corner 4 dark")
		ring.actions._learned({"completion": {"completion_id": "teach:confirmed", "name": "test", "senses": ["body"],
			"match": 0.8, "held_s": 2.5, "steps": 1, "skill": "test", "to_ms": 3000, "from_ms": 0}, "reason": "confirmed"})
		check(ring.actions.corners.has(4), "confirmed learning lights corner 4")
		var walk: Dictionary = {"kind": "sensed", "completion_id": "walk:first", "act": "walk", "source": "accelerometer+gyroscope",
			"addon": "body", "line": 3, "frame": {"place": null, "time": {"t_ms": 0}, "body": {"moving": true}}}
		ring.actions.commit(walk, ring.clock_ms())
		check(ring.actions.corners.has(3) and not ring.actions.corners.has(11),
			"completed walk lights 3, without an earlier missed day for 11")
		clock.set_wall_ms(100_000_000 + 2 * 86_400_000)
		ring.actions.commit_links([{"id": "another-link", "name": "other"}], ring.clock_ms())
		check(not ring.actions.corners.has(11), "link after missed day does not light corner 11")
		walk.completion_id = "walk:after-gap"
		ring.actions.commit(walk, ring.clock_ms())
		check(ring.actions.corners.has(11), "completed walk after missed day lights corner 11")
		check(tick.get("growth") is Dictionary and tick.growth.gates["tendency_days"] != "passed"
			and tick.growth.gates["reply_rate"] == "absent", "ring tick preserves absent growth inputs")
		check(tick.get("habits") is Dictionary and tick.habits.count == 0 and tick.get("corners") is Array,
			"ring tick carries readable empty habits and corners")
		# Named seeded growth history, separate from any phone's data.
		for day in range(7):
			ring.tick_time.history.record([0.8, 0.2, 0.8, 0.2, 0.8, 0.2], 20500 + day, 12)
		ring.actions.reply_rate.offered()
		ring.actions.reply_rate.answered()
		tick = ring.tick(ring.clock_ms())
		check(tick.growth.gates["tendency_days"] == "passed" and tick.growth.gates["reply_rate"] == "passed"
			and tick.growth.gates["surprise_falling_weeks"] == "absent", "recorded days and reply counter reach growth; unscored weeks stay absent")
		ring.actions.commit_links([{"id": "linked-hexy", "name": "linked"}], ring.clock_ms())
		check(ring.actions.corners.has(6), "the confirmed link event lights corner six")
		ring.close()
		var restored = Ring.new(dir.path_join("receipts.json"))
		stage.set_corners(restored.actions.corners)
		check(restored.actions.corners.has(6) and stage.creature.body.brain.corners.has(6),
			"linked corner survives restart and reaches the stage")
		restored.close()
		_test_reopen_alignment(dir)
		Ledger.key_path = old_key
		FlyConnectome.override_pack_dir = old_pack
		Consents.use_path(old_consents)
		Scratch.remove(dir)
	else:
		check(false, "growth scratch folder available")
	stage.free()
	if not bad_labels.is_empty():
		print("FAILED LABELS: ", bad_labels)
	quit(1 if failures else 0)

func _test_reopen_alignment(dir: String) -> void:
	var path: String = dir.path_join("events.json")
	var first_clock: Clock = Clock.fake(0, 100_000_000)
	var first = Ring.new(path, first_clock)
	var walk: Dictionary = {"kind": "sensed", "completion_id": "event:walk:1", "act": "walk",
		"source": "accelerometer+gyroscope", "addon": "body", "line": 3,
		"frame": {"place": null, "time": {"t_ms": 0}, "body": {"moving": true}}}
	first.actions.commit(walk, 0)
	check(not first.actions.corners.has(1), "a feed without a six-line reading leaves corner 1 dark")
	first.close()
	var clock: Clock = Clock.fake(0, 100_000_000)
	var r = Ring.new(path, clock)
	r.tick(0)
	check(not r.actions.corners.has(12), "today's fed line and a different Hexy figure leave 12 dark")
	walk.completion_id = "event:walk:2"
	r.actions.commit(walk, 0)
	clock.advance_ms(1000)
	r.tick(1000)
	check(r.actions.corners.has(12), "matching held today and Hexy figures light corner 12")
	clock.advance_ms(4000)
	r.tick(5000)
	check(not r.actions.corners.has(10), "a close without a reopening leaves corner 10 dark")
	walk.completion_id = "event:walk:3"
	r.actions.commit(walk, 5000)
	clock.advance_ms(1000)
	r.tick(6000)
	check(r.actions.corners.has(10), "a fed line reopening after closure lights corner 10")
	r.close()
