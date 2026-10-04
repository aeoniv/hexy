extends SceneTree
## Windowed capture of the real state 01 screen at every creature growth phase.
const APP_SCENE: String = "res://scenes/hexy.tscn"
const SIZE: Vector2i = Vector2i(412, 915)
var out_dir: String = ""
var phone: SubViewport
var app: Control


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1 or args[0].is_empty():
		printerr("creature_shots: give one output folder")
		quit(2)
		return
	out_dir = ProjectSettings.globalize_path(args[0])
	if DisplayServer.get_name() == "headless":
		printerr("creature_shots: a window and real renderer are required")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(out_dir) != OK:
		printerr("creature_shots: cannot create ", out_dir)
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	phone = SubViewport.new()
	phone.size = SIZE
	phone.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(phone)
	var view := TextureRect.new()
	view.texture = phone.get_texture()
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	app = (load(APP_SCENE) as PackedScene).instantiate() as Control
	phone.add_child(app)
	call_deferred("capture")


func capture() -> void:
	for _warm in range(12):
		await process_frame
	var model: Object = app.get("model")
	var stage: SubViewport = app.get("creature_stage")
	if model == null or stage == null or int(model.get("state")) != 1 or not bool(model.get("core_mode")) or stage.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		printerr("creature_shots: real state 01 did not open")
		quit(1)
		return
	# The live tick would reapply evidence during a five-phase preview.
	for child in app.get_children():
		if child is Timer:
			child.stop()
	for phase in range(5):
		stage.call("set_growth", phase)
		for _frame in range(8):
			await process_frame
		await RenderingServer.frame_post_draw
		var shown: int = 0
		var creature: Node3D = stage.get("creature")
		var body: Node3D = creature.get("body")
		var cells: Dictionary = body.get("cells")
		for cell: Node3D in cells.values():
			if cell.visible:
				shown += 1
		var expected: int = [1, 3, 5, 7, 11][phase]
		var stage_image: Image = stage.get_texture().get_image()
		if shown != expected or stage_image == null or stage_image.is_empty() or not _has_detail(stage_image):
			printerr("creature_shots: phase %d did not render its %d cells" % [phase + 1, expected])
			quit(1)
			return
		var image: Image = phone.get_texture().get_image()
		if image == null or image.is_empty() or not _has_detail(image):
			printerr("creature_shots: phase %d has no rendered image" % (phase + 1))
			quit(1)
			return
		var path: String = out_dir.path_join("phase-%d.png" % (phase + 1))
		if image.save_png(path) != OK:
			printerr("creature_shots: could not save ", path)
			quit(1)
			return
		print("creature_shots: ", path)
	quit(0)


func _has_detail(image: Image) -> bool:
	var first: Color = image.get_pixel(0, 0)
	var different: int = 0
	for y in range(0, image.get_height(), 7):
		for x in range(0, image.get_width(), 7):
			if image.get_pixel(x, y) != first:
				different += 1
	return different > 40
