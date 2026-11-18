extends SceneTree
## (port batch 4) 03 TEACH: FIND, the original pieces wired into the port, end to end over the
## real WorldSense with no camera (its mock: feed_box is the detector's frame): Teach in front
## raises the original see screen with the chip grid open; a chip arms the find (the camera
## looks); a box off to the left is guided "left" (the line, the felt pulse's bearing, Hexy
## turned toward it); a centred near box is "got it" (the triple, the hop, find_found); the
## stop on the status line disarms and the grid opens again; leaving Teach disarms. The proof
## lines the phone test reads are pinned here.
const TeachFind = preload("res://scripts/integration/teach_find.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const FindPulse = preload("res://scripts/logic/brain/find_pulse.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

var failed: bool = false
var _checks: int = 0


class FakeModel extends RefCounted:
	var state: int = 3


class FakeStage extends RefCounted:
	var looks: Array = []
	var cheers: int = 0
	func glance(to: Vector2) -> void:
		looks.append(to)
	func cheer() -> void:
		cheers += 1


func check(ok: bool, label: String) -> void:
	_checks += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _proof(prefix: String) -> String:
	for l: Variant in ProofScript.tail:
		if String(l).begins_with(ProofScript.PREFIX + prefix):
			return String(l)
	return ""


func _run() -> void:
	var model := FakeModel.new()
	var stage := FakeStage.new()
	var said: Array = []
	var tf: Node = TeachFind.new()
	tf.model_of = func() -> Object: return model
	tf.stage_of = func() -> Object: return stage
	tf.say = func(line: String) -> void: said.append(line)
	root.add_child(tf)
	var world: Node = WorldSense.new()
	root.add_child(world)
	world.set_consent(true)
	tf.bind(world)
	ProofScript.tail.clear()
	await process_frame
	await process_frame

	# Teach in front: the original's VISION tray, the grid open while nothing is armed.
	check(not tf.see.visible, "(gd6 teach grid) the chip menu is retired: the see screen stays down")
	check(tf.see.inventory_open(), "...with the chip grid open (nothing is being found)")
	check(tf.see.status_line() == tf.see.STATUS_IDLE, "...and the idle line: %s" % tf.see.status_line())
	check(not tf.find_pulse.active(), "no pulse before a find")

	# (build 148) Teach's Find skill, active on a chosen thing, arms the find: the camera looks.
	model.set_meta("teach_find_target", "bottle")
	model.set_meta("teach_active", "find")
	await process_frame
	await process_frame
	check(world.find_armed() and world.find_class() == "bottle", "the active Find skill arms world_sense.find on its class")
	check(tf.find_pulse.active(), "the find starts the pulse grammar (find_changed)")
	check(tf.see.status_line().find("finding bottle") != -1, "the status line says what is looked for: %s" % tf.see.status_line())
	check(tf.see.stop_showing(), "...with its stop")
	check(_proof("find_target target=bottle class=bottle armed=true") != "", "proof: find_target (%s)" % _proof("find_target"))

	# A box off to the left: guidance "left", Hexy turns left, the bearing is negative.
	var t0: int = Time.get_ticks_msec()
	world.feed_box("bottle", 0.9, 0.02, 0.4, 0.16, 0.2, t0)
	await process_frame
	check(said.has("left"), "the guidance is said on the line: %s" % str(said))
	check(not stage.looks.is_empty() and float((stage.looks[-1] as Vector2).x) < 0.0, "Hexy turns toward the thing (left)")
	check(tf._angle != null and float(tf._angle) < -FindPulse.AHEAD_DEG, "the bearing is measured off the box: %s" % str(tf._angle))
	check(tf.find_pulse.last_kind() == FindPulse.KIND_TICK, "...and felt as a tick (off axis)")
	check(_proof("find_guide phrase=left") != "", "proof: find_guide (%s)" % _proof("find_guide"))

	# One second later: the detections-per-second line.
	tf._proof_ms = Time.get_ticks_msec() - 1000
	await process_frame
	var rate: String = _proof("find_rate")
	check(rate.find("frames=1 hits=1") != -1 and rate.find("dps=") != -1, "proof: find_rate (%s)" % rate)

	# A centred near box: "got it", the triple, the hop, find_found.
	world.feed_box("bottle", 0.9, 0.3, 0.3, 0.4, 0.4, t0 + 5000)
	await process_frame
	check(String(said[-1]).begins_with("got it"), "the arrival is said: %s" % String(said[-1]))
	check(tf.find_pulse.log_kinds().has(FindPulse.KIND_TRIPLE) and not tf.find_pulse.active(), "...felt as the triple, then silence")
	check(stage.cheers == 1, "...and Hexy hops")
	check(_proof("find_found target=bottle") != "", "proof: find_found (%s)" % _proof("find_found"))

	# (build 148) Deselecting the skill disarms the find (one pipe at a time).
	model.set_meta("teach_active", "")
	await process_frame
	check(not world.find_armed(), "deselecting Find disarms the find")
	check(_proof("find_stop target=bottle why=disarmed") != "", "proof: find_stop (%s)" % _proof("find_stop"))

	# Leaving Teach takes the camera with it.
	model.set_meta("teach_find_target", "cup")
	model.set_meta("teach_active", "find")
	await process_frame
	check(world.find_armed(), "a second find")
	model.state = 2
	await process_frame
	check(not world.find_armed(), "leaving Teach disarms it (broker law 3: the screen's holds go with it)")
	check(not tf.see.visible, "...and the see screen is down")
	check(_proof("find_stop target=cup why=left teach") != "", "proof: find_stop left teach")

	# An unknown word is answered honestly, with no camera.
	model.set_meta("teach_active", "")
	model.state = 3
	await process_frame
	said.clear()
	check(not world.find("keys"), "a word the detector does not have arms nothing")
	check(not said.is_empty(), "...and the honest line is said: %s" % str(said))

	# The view mounts it the way it mounts live_glass, over net_shell's WorldSense.
	var hv: String = FileAccess.get_file_as_string("res://scripts/integration/hexy_view.gd")
	check(hv.find("_attach_teach_find()") != -1 and hv.find("teach_find.bind(net_shell.world)") != -1,
		"hexy_view mounts teach_find over net_shell.world")

	tf.queue_free()
	world.queue_free()
	await process_frame
	print("checks: %d" % _checks)
	quit(1 if failed else 0)
