extends SceneTree
## (b178, owner go: the lóng's motion from AUTHORED CLIPS) the glb carries the six clips the
## AnimationTree blends; the clips really move the bones; Hexy's point travels the eight.

const Body := preload("res://scripts/creature/lung_body.gd")
const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failures: int = 0


func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var b = Body.new()
	root.add_child(b)
	for c: String in Body.TREE_CLIPS:
		check(b.anim.has_animation(c), "the clip %s is in the glb" % c)
	check(absf(b.anim.get_animation("swim").length - 2.0) < 0.05, "swim loops in 2 s")
	check(b.anim.get_animation("swim").loop_mode == Animation.LOOP_LINEAR and b.anim.get_animation("surge").loop_mode == Animation.LOOP_NONE, "swim loops, surge plays once")
	# the swim wave travels: the tail bone's pose changes over the loop, more than seg6's
	var i_tail: int = b.skel.find_bone("tail2")
	var i_s6: int = b.skel.find_bone("seg6")
	var q_tail: Array = []
	var q_s6: Array = []
	for f in range(8):
		b._process(0.25)
		q_tail.append(b.skel.get_bone_pose_rotation(i_tail))
		q_s6.append(b.skel.get_bone_pose_rotation(i_s6))
	var swing_tail: float = 0.0
	var swing_s6: float = 0.0
	for f in range(1, 8):
		swing_tail = maxf(swing_tail, (q_tail[0] as Quaternion).angle_to(q_tail[f]))
		swing_s6 = maxf(swing_s6, (q_s6[0] as Quaternion).angle_to(q_s6[f]))
	check(swing_tail > 0.2 and swing_tail > swing_s6, "the tail swings wider than the neck (%.2f > %.2f rad)" % [swing_tail, swing_s6])
	# heading: the head leads along the screen direction
	var hb: Basis = Body.travel_basis(Vector2.RIGHT, 1.0)
	var hl: Basis = Body.travel_basis(Vector2.LEFT, -1.0)
	check(hb.z.x > 0.3 and hl.z.x < -0.3 and hb.y.y > 0.5 and hl.y.y > 0.5, "heading right or left the head leads, the back up")
	b.set_travel(Vector2.LEFT, -0.6)
	for f in range(40):
		b._process(0.05)
	check(b.basis.z.x < 0.0 and b._turn < -0.3, "set_travel turns the body and blends the turn clip")
	b.queue_free()

	# the root travels the figure-eight
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(412, 840)
	var model = Model.new()
	screen.bind(model)
	model.update(Fakes.nothing(), 1000)
	model.go(3, 1000)
	model.turn_until_ms = 0
	screen.refresh(1000)
	await process_frame
	var cube = screen.cube
	cube._path_t = NAN
	var p0: Vector2 = cube.creature_centre(3)
	var far: float = 0.0
	for i in range(80):
		cube.path_step(0.1)
		far = maxf(far, cube.creature_centre(3).distance_to(p0))
	check(far > cube.size.x * 0.15, "in 8 s Hexy's point moves well along the eight (%.0f px)" % far)
	var lap: float = 0.0
	var t: float = 0.0
	cube._path_t = NAN
	var start: float = cube.hexy_t()
	var walked: float = 0.0
	while walked < TAU and lap < 120.0:
		var before: float = cube.hexy_t()
		cube.path_step(0.1)
		walked += fposmod(cube.hexy_t() - before, TAU)
		lap += 0.1
	check(lap >= 20.0 and lap <= 40.0, "one lap of the eight takes 20 to 40 s (%.1f s)" % lap)
	check(cube.hexy_r() * 2.0 >= cube.size.x * 0.5, "Hexy's disc is half the width or more (the body about a third)")
	var tr: Dictionary = cube.travel_at(start)
	check((tr["dir"] as Vector2).length() > 0.9, "the path's heading reaches the stage")
	screen.queue_free()
	await process_frame
	quit(1 if failures else 0)
