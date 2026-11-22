extends SceneTree

## (b176 freeze) The one-second tick is spread over frames: the ring ticks on one frame and
## the screen refreshes on a later one, never all in one stall.

var passes := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


func _init() -> void:
	load("res://tests/integration/support/isolate.gd").call("pack_root", "spread")
	change_scene_to_packed(load("res://scenes/hexy.tscn") as PackedScene)
	var f: int = 0
	while (current_scene == null or String(current_scene.get("boot_stage")) != "done") and f < 4000:
		await process_frame
		f += 1
	var app: Node = current_scene
	check(String(app.get("boot_stage")) == "done", "the app booted")
	await process_frame
	while int(app.get("_spread")) >= 0:
		await process_frame
	var before: Dictionary = app.get("last")
	app.call("step_spread")
	check(int(app.get("_spread")) == 1, "the timer's tick ran one stage (the ring) on this frame")
	check(app.get("last") != before, "the ring ticked")
	var frames: int = 0
	while int(app.get("_spread")) >= 0 and frames < 10:
		await process_frame
		frames += 1
	check(frames >= 3 and int(app.get("_spread")) == -1, "the model, creature and screen came on later frames (%d)" % frames)
	var worst: Array = app.get("spread_worst")
	print("worst stage %s %d us" % [worst[1], int(worst[0])])
	check(String(worst[1]) != "", "each stage was timed")
	# (b187, A22 13.6 fps) the ring itself is three frames: the reading, the mesh pump, the rest
	check(int(app.get("SPREAD_STAGES")) == 6 and app.ring.has_method("tick_a") and app.ring.has_method("tick_mesh") and app.ring.has_method("tick_b"),
		"the ring's tick is split over three frames (six stages in all)")
	print("TOTAL: %d passed, %d failed" % [passes, failures])
	quit(1 if failures > 0 else 0)
