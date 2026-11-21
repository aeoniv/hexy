extends SceneTree
## Windowed capture of the long: phases 0..5, then each state at phase 5. 718 px.
const StageScript := preload("res://scripts/creature/stage.gd")
const BOX: int = 718
const GROUND := Color(0.035, 0.06, 0.10)
const STATES: Array = [["idle", {"hex": 0b101101, "moving": 3}], ["active", {"hex": 63, "moving": 5}], ["listening", {"chat_open": true, "hex": 0b101101, "moving": -1}],
	["thinking", {"turn": "thinking", "hex": 0b101101, "moving": 3}], ["finding", {"find": true, "hex": 0b101101, "moving": -1}],
	["friend", {"peers": [{"d": 0, "wedge": 5}], "hex": 0b101101, "moving": -1}], ["resting", {"night": true, "hex": 0, "moving": -1}]]

func _initialize() -> void:
	call_deferred("run")

func _shot(stage, name: String) -> void:
	var img: Image = stage.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var bg := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	bg.fill(GROUND)
	bg.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	var path: String = "D:/ix64-work/hexy-build/tmp/dragon_phases/long_%s.png" % name
	print("long_shots: ", path, " ok=", bg.save_png(path) == OK)

func run() -> void:
	DirAccess.make_dir_recursive_absolute("D:/ix64-work/hexy-build/tmp/dragon_phases")
	var stage = StageScript.new()
	root.add_child(stage)
	await process_frame
	stage.show_ball(Vector2(BOX, BOX), Rect2(0, 0, BOX, BOX), true)
	stage._touched_ms = maxi(1, Time.get_ticks_msec())
	stage.mascot_tick({"hex": 0b101101})
	for p in range(6):
		stage.set_phase_override(p)
		for i in range(40):
			await process_frame
		_shot(stage, "phase%d" % p)
	for st: Array in STATES:
		stage._touched_ms = 0 if st[0] == "resting" else maxi(1, Time.get_ticks_msec())
		stage.mascot_tick((st[1] as Dictionary).duplicate(true))
		for i in range(50):
			await process_frame
		_shot(stage, "state_" + String(st[0]))
	quit(0)
