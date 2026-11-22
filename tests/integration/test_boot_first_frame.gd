extends SceneTree

## (st2) THE FIRST FRAME COMES FIRST. hexy_view._ready builds the ring on the
## sketch brain with the voice held, ticks it once and draws: nothing of the
## brain pack is read or copied before that. After the first frame the boot
## runs by frames: the pack installed, the connectome takes over, the voice let
## go; until each is ready the ring ticks on the sketch tier.

const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")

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
	var iso: Script = load("res://tests/integration/support/isolate.gd")
	iso.call("pack_root", "bff")
	FlyConnectomeScript._remove_dir(FlyConnectomeScript.bundled_install_dir())  # a killed run's copy
	await process_frame  # the tree is up: add_child runs _ready at once
	var weights: String = FlyConnectomeScript.bundled_install_dir().path_join(FlyConnectomeScript.WEIGHTS_FILE)
	check(not FileAccess.file_exists(weights), "before launch no pack is installed in this test's folder")
	var app: Node = (load("res://scenes/hexy.tscn") as PackedScene).instantiate()
	root.add_child(app)
	# right after _ready, before any frame
	var ring: Variant = app.get("ring")
	check(ring != null and app.get("screen") != null, "_ready built the ring and the screen")
	var ch: Variant = ring.brain.character if ring != null else null
	check(ch != null and ch.ffbrain_tier() == "sketch" and String(ch.ffbrain_why()).begins_with("held:"),
		"the first frame's brain is the sketch tier, held (%s)" % (ch.ffbrain_why() if ch != null else "none"))
	check(not FileAccess.file_exists(weights), "nothing of the pack is copied before the first frame")
	check(FlyConnectomeScript.held == "", "the hold is let go once the ring is built")
	check(app.get("creature_stage") == null, "(cl2) the creature's 3D stage waits for the first frame")
	check(bool(ring.actions.voice_held), "the voice is held for the first frame")
	check(String(app.get("boot_stage")) == "wait", "the boot waits for the first frame (%s)" % app.get("boot_stage"))
	check(not (app.get("last") as Dictionary).is_empty() and String((app.get("last") as Dictionary).get("tier", "")) == "sketch",
		"the first tick ran on the sketch tier and was handed to the screen")
	var frames: int = 0
	while String(app.get("boot_stage")) != "done" and frames < 3000:
		await process_frame
		frames += 1
	check(String(app.get("boot_stage")) == "done", "the boot finished after the first frame (%d frames)" % frames)
	check(app.get("creature_stage") != null, "(cl2) the creature's stage is up after the first frame")
	check(bool((app.get("boot_pack") as Dictionary).get("ok", false)) and FileAccess.file_exists(weights),
		"the pack was installed by the boot (%s)" % str(app.get("boot_pack")))
	check(ch.ffbrain_tier() == "real" and ch.ffbrain_why() == "" and ch.fly_brain is FlyConnectome,
		"the connectome took over the same character (%s)" % ch.ffbrain_why())
	check(not bool(ring.actions.voice_held), "the voice is let go")
	var before: int = int(ch.brain_steps())
	app.call("step")
	await process_frame
	app.call("step")
	# (b180) the steps run on the brain thread: give it frames to take them
	var waited: int = 0
	while int(ch.brain_steps()) <= before and waited < 600:
		await process_frame
		waited += 1
	check(int(ch.brain_steps()) > before and String((app.get("last") as Dictionary).get("tier", "")) == "real",
		"the ring ticks on the real tier after the boot")
	# (fx1, g544) As the main scene the first frame draws the screen only; the ring, the model and the
	# first tick come one per frame after it.
	app.queue_free()
	await process_frame
	change_scene_to_packed(load("res://scenes/hexy.tscn") as PackedScene)
	await process_frame
	await process_frame
	var staged: Node = current_scene
	check(staged != null and staged.get("screen") != null, "(fx1) the main scene's first frame has its screen")
	check(staged.get("ring") == null and staged.get("model") == null, "(fx1) ... and no ring and no model yet")
	var seen: Array = []
	frames = 0
	while String(staged.get("boot_stage")) != "creature" and String(staged.get("boot_stage")) != "pack" and frames < 600:
		var st: String = String(staged.get("boot_stage"))
		if seen.is_empty() or seen[seen.size() - 1] != st:
			seen.append(st)
		await process_frame
		frames += 1
	check(seen.has("ring") and seen.has("model") and seen.has("tick") and seen.find("ring") < seen.find("model") and seen.find("model") < seen.find("tick"), "(fx1) the ring, the model and the first tick are boot stages, in order (%s)" % str(seen))
	check(staged.get("ring") != null and staged.get("model") != null and not (staged.get("last") as Dictionary).is_empty(), "(fx1) after them the ring, the model and a first tick are there")
	staged.queue_free()
	await process_frame
	print("Passed: %d, Failed: %d" % [passes, failures])
	iso.call("clean_pack")
	quit(0 if failures == 0 else 1)
