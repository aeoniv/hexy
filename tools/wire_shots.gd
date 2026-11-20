extends SceneTree
## Windowed capture of the long's wires (mobile renderer): calm vs restless, low vs high
## energy, lean in vs back. 718 px into tmp/dragon_phases/wire_*.png.
const StageScript := preload("res://scripts/creature/stage.gd")
const BOX: int = 718
const GROUND := Color(0.035, 0.06, 0.10)
const SHOTS: Array = [["calm", [1, 3, 3]], ["restless", [6, 3, 3]], ["energy_low", [3, 3, 6]],
	["energy_high", [3, 3, 0]], ["lean_in", [3, 0, 3]], ["lean_back", [3, 6, 3]]]

func _initialize() -> void:
	call_deferred("run")

func _shot(stage, name: String) -> void:
	var img: Image = stage.get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var bg := Image.create(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8)
	bg.fill(GROUND)
	bg.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i.ZERO)
	var path: String = "D:/ix64-work/hexy-build/tmp/dragon_phases/wire_%s.png" % name
	print("wire_shots: ", path, " ok=", bg.save_png(path) == OK)

func run() -> void:
	DirAccess.make_dir_recursive_absolute("D:/ix64-work/hexy-build/tmp/dragon_phases")
	var stage = StageScript.new()
	root.add_child(stage)
	await process_frame
	stage.show_ball(Vector2(BOX, BOX), Rect2(0, 0, BOX, BOX), true)
	for s: Array in SHOTS:
		var d: Array = s[1]
		stage._touched_ms = maxi(1, Time.get_ticks_msec())
		stage.wire_tick({"dial_figures": {"dials": {"human": {"distance": d[0]}, "world": {"distance": d[1]}, "hexy": {"distance": d[2]}}}})
		stage.mascot_tick({"hex": 0b101101})
		for i in range(90):
			await process_frame
		_shot(stage, String(s[0]))
	quit(0)
