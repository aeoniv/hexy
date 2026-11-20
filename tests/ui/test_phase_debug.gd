extends SceneTree
const PD := preload("res://ui/phase_debug.gd")
const Char := preload("res://ui/rd_build/rd_build_character_3d.gd")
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
	var c = Char.new()
	c.character_model = Char.CharacterModel.DRAGON
	root.add_child(c)
	c.set_growth(1)
	check(c.dragon_phase == 1, "real phase applied")
	c.set_phase_override(5)
	check(c.dragon_phase == 5 and c.cells_visible() == 16 and c.moment_stretch == 1.0, "override draws elder's 16 cells, stretches")
	c.set_growth(2)
	check(c.dragon_phase == 5, "override holds over the real phase")
	c.set_phase_override(0)
	check(c.dragon_phase == 0 and c.cells_visible() == 1, "egg: one cell")
	c.set_phase_override(-1)
	check(c.dragon_phase == 2, "auto returns to the real rhythm phase")
	c.queue_free()
	quit(1 if failures else 0)
