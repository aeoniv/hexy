extends SceneTree
const Gates = preload("res://scripts/logic/q6/growth_gates.gd")
const Habits = preload("res://scripts/logic/journal/habits.gd")
const Corners = preload("res://scripts/logic/journal/corners.gd")
const Stage = preload("res://scripts/creature/stage.gd")
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const Scratch = preload("res://tests/support/scratch.gd")
class HeldRig extends RefCounted:
	func tendency_stats() -> Dictionary:
		return {"days": 7, "surprise_falling_weeks": 4}
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1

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
		var old_key: String = Ledger.key_path
		Ledger.key_path = dir.path_join("key.pem")
		var ring = Ring.new(dir.path_join("receipts.json"))
		var tick: Dictionary = ring.tick(ring.clock_ms())
		check(tick.get("growth") is Dictionary and tick.growth.gates["tendency_days"] == "absent"
			and tick.growth.gates["reply_rate"] == "absent", "ring tick preserves absent growth inputs")
		check(tick.get("habits") is Dictionary and tick.habits.count == 0 and tick.get("corners") is Array,
			"ring tick carries readable empty habits and corners")
		ring.actions.oracle_rig = HeldRig.new()
		ring.actions.reply_rate.offered()
		ring.actions.reply_rate.answered()
		tick = ring.tick(ring.clock_ms())
		check(tick.growth.gates["tendency_days"] == "passed" and tick.growth.gates["reply_rate"] == "passed"
			and tick.growth.gates["surprise_falling_weeks"] == "passed", "held rig and counter reach the growth tick")
		ring.actions.commit_links([{"id": "linked-hexy", "name": "linked"}], ring.clock_ms())
		check(ring.actions.corners.has(6), "the confirmed link event lights corner six")
		ring.close()
		var restored = Ring.new(dir.path_join("receipts.json"))
		stage.set_corners(restored.actions.corners)
		check(restored.actions.corners.has(6) and stage.creature.body.brain.corners.has(6),
			"linked corner survives restart and reaches the stage")
		restored.close()
		Ledger.key_path = old_key
		Scratch.remove(dir)
	else:
		check(false, "growth scratch folder available")
	stage.free()
	quit(1 if failures else 0)
