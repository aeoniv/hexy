extends SceneTree
## Windowed capture of Hexy the mascot in each state (elder), 718 px, over the dark ground.
const StageScript := preload("res://scripts/creature/stage.gd")
const BOX: int = 718
const GROUND := Color(0.035, 0.06, 0.10)
const STATES: Array = [["idle", {}], ["listening", {"chat_open": true}], ["thinking", {"turn": "thinking"}],
	["finding", {"find": true, "find_bearing": 0.6}], ["friend", {"peers": [{"d": 0, "wedge": 5}]}], ["resting", {"night": true}]]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var out_dir: String = "D:/ix64-work/hexy-build/tmp/dragon_phases"
	DirAccess.make_dir_recursive_absolute(out_dir)
	var stage = StageScript.new()
	root.add_child(stage)
	await process_frame
	stage.show_ball(Vector2(BOX, BOX), Rect2(0, 0, BOX, BOX), true)
	stage.set_phase_override(5)
	for st: Array in STATES:
		stage._touched_ms = 0 if st[0] == "resting" else maxi(1, Time.get_ticks_msec())
		stage.mascot_tick((st[1] as Dictionary).duplicate(true))
		for i in range(70):
			await process_frame
		var img: Image = stage.get_texture().get_image()
		img.convert(Image.FORMAT_RGBA8)
		var bg := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
		bg.fill(GROUND)
		bg.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
		var path: String = "%s/mascot_%s.png" % [out_dir, st[0]]
		print("mascot_shots: ", path, " state=", stage.mascot.state, " ok=", bg.save_png(path) == OK)
	quit(0)
