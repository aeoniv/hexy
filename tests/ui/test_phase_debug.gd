extends SceneTree
const PD := preload("res://ui/phase_debug.gd")
const Char := preload("res://ui/rd_build/rd_build_character_3d.gd")
const StageScript := preload("res://scripts/creature/stage.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	check(PD.stop_at(0.0, 600.0) == 0 and PD.stop_at(600.0, 600.0) == 6 and PD.stop_at(310.0, 600.0) == 3, "seven snap stops")
	check(PD.phase_of(6) == PD.AUTO and PD.phase_of(2) == 2, "seventh stop is auto")
	var s := PD.new()
	var got: Array = []
	s.picked.connect(func(p: int) -> void: got.append(p))
	s.pick(4)
	s.pick(4)
	s.pick(6)
	check(got == [4, PD.AUTO], "a pick emits once per change, auto returns -1")
	s.free()
	var stage = StageScript.new()
	root.add_child(stage)
	await process_frame
	await process_frame
	stage.show_ball(Vector2(720, 720), Rect2(160, 160, 400, 400), true)
	var c = stage.rd
	check(c.character_model == Char.CharacterModel.DRAGON and stage.rd_root.visible and not stage.ball.visible, "home shows the dragon, not the ball")
	stage.set_growth(1)
	check(c.dragon_phase == 1 and c.cells_drawn() == 4, "real phase 1 draws the hatchling, 4 cells (%d of %d shells, model_state %s, cells %d)" % [c.cells_drawn(), c.shell_mesh_instances.size(), c.model_state, c.dragon_cell_nodes.size()])
	c.set_phase_override(5)
	check(c.dragon_phase == 5 and c.cells_drawn() == 16 and c.moment_stretch == 1.0, "override elder draws its 16 cells, stretches (%d)" % c.cells_drawn())
	stage.set_growth(2)
	check(c.dragon_phase == 5, "override holds over the real phase")
	var counts: Array = []
	for p in range(6):
		c.set_phase_override(p)
		counts.append(c.cells_drawn())
	check(counts == [1, 4, 9, 10, 11, 16], "six stops draw each phase body %s" % str(counts))
	c.set_phase_override(-1)
	check(c.dragon_phase == 2 and c.cells_drawn() == 9, "auto returns to the real rhythm phase")
	stage.queue_free()
	quit(1 if failures else 0)
