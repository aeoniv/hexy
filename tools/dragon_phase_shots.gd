extends SceneTree
## (owner build 163) Windowed capture of the home stage's dragon at every phase,
## in Hexy's 718 px box (1080x2408), over the app's dark ground.
## Usage: godot --path . -s res://tools/dragon_phase_shots.gd -- <out dir>
const StageScript := preload("res://scripts/creature/stage.gd")
const BOX: int = 718
const GROUND := Color(0.035, 0.06, 0.10)
const WORDS: Array[String] = ["egg", "hatch", "pup", "juv", "comp", "elder"]


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "D:/ix64-work/hexy-build/tmp/dragon_phases"
	if DisplayServer.get_name() == "headless":
		printerr("dragon_phase_shots: a window and real renderer are required")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(out_dir)
	var stage = StageScript.new()
	root.add_child(stage)
	await process_frame
	stage.show_ball(Vector2(BOX, BOX), Rect2(0, 0, BOX, BOX), true)
	for p in range(6):
		stage.rd.set_phase_override(p)
		for i in range(150):
			await process_frame
		var img: Image = stage.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		var bg := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
		bg.fill(GROUND)
		bg.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
		var path: String = "%s/phase_%d_%s.png" % [out_dir, p, WORDS[p]]
		print("dragon_phase_shots: ", path, " cells=", stage.rd.cells_drawn(), " ok=", bg.save_png(path) == OK)
	quit(0)
