extends SceneTree
## (b185) The cast target: a tap on any of the 7 carriers' live screen positions (the camera's
## projection, radius >= 48 px) hits Hexy wherever the dragon has moved; a tap far away misses;
## the fixed cast handle beside the Sun starts a cast.
const Stage = preload("res://scripts/creature/stage.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Game = preload("res://scripts/integration/hexy_game.gd")
var failures: int = 0
var checks: int = 0


func check(ok: bool, label: String) -> void:
	checks += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok: failures += 1


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var stage = Stage.new()
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(720, 1280)
	var model = Model.new()
	screen.bind(model)
	screen.cube.set_creature_stage(stage)
	for i in range(5):
		await process_frame
	var cube = screen.cube
	var box: Vector2 = cube.size
	if stage.scene_box.x <= 0.0:
		stage.show_scene(box, true)
	for i in range(3):
		await process_frame
	var pts: Array = stage.carrier_px()
	check(pts.size() == 7, "7 carriers projected (%d)" % pts.size())
	var all_hit: bool = pts.size() == 7
	for p in pts:
		all_hit = all_hit and stage.hit_hexy(p + Vector2(40, 0), box)
	check(all_hit, "a tap 40 px off any carrier hits Hexy")
	var far: Vector2 = Vector2(-500, -500)
	check(not stage.hit_hexy(far, box), "a tap far away misses")
	# move the dragon: the hits follow
	stage.lung.position += Vector3(1.5, -1.0, 0.0)
	await process_frame
	var moved: Array = stage.carrier_px()
	check(moved.size() == 7 and stage.hit_hexy(moved[0], box) and Vector2(moved[0]).distance_to(pts[0]) > 20.0, "the target follows the moved dragon")
	# the cast handle
	var g: Node = Game.new()
	g.bind(model)
	var hd: Dictionary = cube.cast_handle()
	check(not hd.is_empty(), "a fixed cast handle beside the Sun")
	if not hd.is_empty():
		cube.tap(Vector2(hd.c))
		check(g.casting(), "the handle starts a cast")
		var c2: Dictionary = cube.cast_handle()
		check(Vector2(c2.c) == Vector2(hd.c), "the handle does not move")
	g.free()
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
