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
	check(not stage.transparent_bg and env.background_color==Color("0f1520") and env.glow_enabled and is_equal_approx(env.glow_intensity,0.6) and is_equal_approx(env.glow_bloom,0.25), "source home environment and glow")
	check(stage.key.light_color==Color(0.9,0.95,1) and is_equal_approx(stage.key.light_energy,1.2) and not stage.key.shadow_enabled and is_equal_approx(stage.fill.light_energy,0.6) and not stage.fill.shadow_enabled and stage.camera.fov==52.0, "source home light colours, energies, no shadows and 52 degree camera")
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
	model.state=2
	screen.refresh(1000)
	check(stage.render_target_update_mode==SubViewport.UPDATE_DISABLED, "3D stage stops rendering outside state 01")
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
