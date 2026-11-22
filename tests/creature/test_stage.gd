extends SceneTree
const Stage = preload("res://scripts/creature/stage.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var stage = Stage.new()
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(720,1280)
	var model = Model.new()
	screen.bind(model)
	screen.cube.set_creature_stage(stage)
	await process_frame
	check(screen.cube.creature_stage==stage and stage.creature.body.brain.tips.size()==12, "01 centre owns a real 3D stage")
	check(stage.camera.get_parent()==stage and not stage.creature.is_ancestor_of(stage.camera), "K3: camera outside the breathing creature")
	var camera_before: Transform3D = stage.camera.global_transform
	stage.creature.breath=1.0
	stage.creature.wake()
	stage.creature._process(0.4)
	check(stage.creature.scale!=Vector3.ONE and stage.camera.global_transform.is_equal_approx(camera_before), "breath scales the body without scaling its camera")
	stage.creature.breath=null
	stage.creature._process(0.0)
	var env: Environment = stage.world.environment
	check(env.background_mode == Environment.BG_CLEAR_COLOR and env.glow_enabled and is_equal_approx(env.glow_intensity,1.05) and is_equal_approx(env.glow_bloom,0.36), "hm1: the RD page's glow, enriched (b185) (cl1: the background clear, the creature drawn over the face)")
	check(stage.key.light_color==Color(1.0,0.97,0.90) and is_equal_approx(stage.key.light_energy,1.55) and not stage.key.shadow_enabled and is_equal_approx(stage.fill.light_energy,0.85) and not stage.fill.shadow_enabled and stage.camera.fov==44.0, "hm1: the retired RD page's light colours, energies, no shadows and 44 degree camera")
	check((-stage.key.basis.z).y<0, "K2 corrected key light points downward")
	var brain = stage.creature.body.brain
	brain.set_lines([null, false, false, false, false, false])
	var hidden_mid: Vector2 = stage.camera.unproject_position(brain.struts[0].global_position)
	var absent_hit: Dictionary = stage.hit_at(hidden_mid, Vector2(stage.size))
	check(not (absent_hit.get("do") == "strut" and absent_hit.get("i") == 0), "absent marker cannot be hit as its strut")
	brain.set_lines([])
	brain.heading=1.0
	brain.yaw=0
	brain.advance(1.0)
	var once: Vector3 = brain.rotation
	brain.yaw=0
	for i in range(60): brain.advance(1.0/60.0)
	check(brain.rotation.is_equal_approx(once) and is_equal_approx(brain.rotation.x,-0.25), "K4: fixed tilt, heading convergence independent of frame rate")
	brain.heading=null
	var held: Vector3 = brain.rotation
	brain.advance(20.0)
	check(brain.rotation==held, "absent heading does not invent a turn")
	for phase in range(5):
		stage.set_growth(phase)
		stage.show_in(Vector2(720,900),Rect2(150,200,420,420),true)
		var fits: bool = true
		for shell: MeshInstance3D in stage.creature.body.shells.values():
			if shell.get_parent().visible:
				for v: Vector3 in shell.mesh.get_mesh_arrays()[Mesh.ARRAY_VERTEX]:
					fits = fits and stage.field.has_point(stage.camera.unproject_position(shell.to_global(v)))
		check(fits,"phase %d fits its field through the actual perspective camera" % phase)
	# -- hm1: home's body is the RD dragon --------------------------------
	const Character = preload("res://scripts/creature/hexy_character_3d.gd")
	const RdBody = preload("res://ui/rd_build/rd_build_character_3d.gd")
	check(not stage.creature.visible and stage.rd.is_inside_tree() and stage.rd.shell_mesh_instances.size() == 51,
		"hm1: the RD dragon's 51 cells are home's body; the cr1 creature is kept, hidden")
	stage.set_growth(0)
	check(stage.rd.cells_drawn() == 1, "(owner build 166) phase 0 draws only the egg body, 1 cell (%d)" % stage.rd.cells_drawn())
	stage.set_growth(5)
	check(stage.rd.cells_drawn() == 16, "(owner build 166) phase 5 draws only the elder body, 16 cells (%d)" % stage.rd.cells_drawn())
	var poses: Array = []
	for st in [Character.State.SLEEP, Character.State.WALK, Character.State.ALERT, Character.State.IDLE, Character.State.SQUAT]:
		stage.drive({"state": st})
		poses.append(stage.rd.current_state)
	check(poses == [RdBody.State.SLEEP, RdBody.State.WALK, RdBody.State.ALERT, RdBody.State.IDLE, RdBody.State.IDLE],
		"hm1: the pose map rest SLEEP, seeking WALK, alert ALERT, else IDLE (%s)" % str(poses))
	stage.drive({"gravity": Vector3(3.0, -9.0, 0.0)})
	check(stage.rd.accel() == Vector3(3.0, -9.0, 0.0), "hm1: the drive's gravity (tilt plus the bearing lean) leans the humanoid")
	# (mascot) a drag turns Hexy toward the finger, clamped (mascot.gd); release eases back
	stage.ball_disc = Rect2(0, 0, 400, 400)
	stage.orbit(Vector2(100, 0))
	check(stage.mascot.dragging() and stage.mascot._drag.x > 0.0, "mascot: a drag turns Hexy toward the finger")
	stage.orbit(Vector2(100000, 10000))
	check(is_equal_approx(stage.mascot._drag.x, stage.MascotScript.DRAG_YAW) and is_equal_approx(stage.mascot._drag.y, stage.MascotScript.DRAG_PITCH), "mascot: the drag is clamped")
	stage.rd_root.rotation = Vector3.ZERO
	# (gd7, 6391cf3) Hexy is drawn on top of every page 01..07 now: the stage renders there
	# and stops only where no Hexy is drawn (08 Out).
	model.state=3
	screen.refresh(1000)
	var on_teach: bool = stage.render_target_update_mode==SubViewport.UPDATE_ALWAYS
	model.state=8
	screen.refresh(2000)
	check(on_teach and stage.render_target_update_mode==SubViewport.UPDATE_DISABLED, "(gd7) 3D stage renders where Hexy is drawn (03) and stops on 08 Out")
	var code: String = FileAccess.get_file_as_string("res://ui/cube_view.gd")
	check(not code.contains("func _tensegrity") and not code.contains("func _tens_points"), "old hand-projected core drawing removed")
	# run1.sh forces --headless: dummy rendering has no image to save.
	stage.show_in(Vector2(720,900),Rect2(150,200,420,420),true)
	await process_frame
	var texture: ViewportTexture = stage.get_texture()
	var picture: Image = texture.get_image()
	if picture == null or picture.is_empty():
		print("PICTURES unavailable: DisplayServer=%s; ViewportTexture.get_image() returned %s. No phase PNGs fabricated." % [DisplayServer.get_name(), "null" if picture==null else "empty"])
	else:
		print("PICTURES: rendering available; phase capture can use set_growth(0..4)")
	var capture_script: Script = load("res://tools/creature_shots.gd")
	check(capture_script != null, "windowed phase capture tool parses")
	screen.free()
	quit(1 if failed else 0)
