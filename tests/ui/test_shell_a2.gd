extends SceneTree
## (b205a2, the A22 check of b205a against mock v7) on the real screen at the two phones' sizes:
## the ring redraws only when it changes (never per frame), the cells and the gold dot are read
## once per tick; Live without the camera says one line with one chip, and no face shows the old
## generic chips; the gold dot draws at a size a phone shows; Hexy is short enough to ride the
## chest inside the disc on Live and to swim off the ring elsewhere.

const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const LiveRing = preload("res://scripts/integration/model/live_ring.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir: String = Scratch.make("a2")
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	# the A22 (1080 x 2408 at 2.625) and the Fold's cover (904 x 2316 at 2.2), in logical px
	for sz: Vector2 in [Vector2(411, 917), Vector2(411, 1053)]:
		await _one(sz)
	Commands.path = Commands.DEFAULT_PATH
	RemoteMap.path = RemoteMap.DEFAULT_PATH
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)
	quit(1 if failed else 0)


func _one(sz: Vector2) -> void:
	var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
	for f: String in [Commands.path, RemoteMap.path]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)
	Commands.reset_cache()
	RemoteMap.reset_cache()
	var screen = Screen.new()
	root.add_child(screen)
	screen.size = sz
	var model = Model.new()
	model.set_meta("connect_birth_asked", true)
	screen.bind(model)
	var tk: Dictionary = Fakes.nothing()
	tk["permissions"] = {Spine.SENSE_SIGHT: "denied"}
	model.update(tk, 1000)
	model.go(2, 1000)
	model.turn_until_ms = 0
	screen.refresh(1000)
	await process_frame
	await process_frame
	var cube: Control = screen.cube

	# 1. the ring: drawn once, then not again while nothing changes
	var d0: int = int(cube.ring_draws)
	for i in range(10):
		cube.animate(1000 + i * 16)
		await process_frame
	check(int(cube.ring_draws) - d0 <= 1, tag + ": ten frames, the ring not redrawn (%d draws)" % (int(cube.ring_draws) - d0))
	model.command_found("fist")
	cube.animate(1200)
	await process_frame
	check(int(cube.ring_draws) > d0 and (cube.ring_cells() as Array).size() == 1, tag + ": a command found redraws it once with its cell")

	# 2 + 4. Live without the camera: one line, one chip; no generic chips anywhere
	model.update(tk, 3000)
	var g: Dictionary = model.guide_view()
	check(String(g.get("text", "")) == LiveRing.CAMERA_LINE and (g.chips as Array).size() == 1 and String(g.chips[0].label) == "open settings",
		tag + ": camera denied: the one line and its one chip (%s)" % str(g))
	tk["permissions"] = {Spine.SENSE_SIGHT: "unknown"}
	model.update(tk, 3100)
	g = model.guide_view()
	check((g.chips as Array).size() == 1 and String(g.chips[0].label) == "Allow all", tag + ": camera not asked: Allow all")
	for st in [2, 3, 4, 5, 6, 7]:
		model.turn_until_ms = 0
		model.go(st, 3200)
		model.turn_until_ms = 0
		var generic: Array = []
		for b in model.chat_view(3200).bubbles:
			for c in b.chips:
				if String(c.id).begins_with("act|"):
					generic.append(String(c.label))
		check(generic.is_empty(), tag + ": no generic chips on %d (%s)" % [st, str(generic)])

	# 5. the gold dot: on another face, after a find, at a size a phone shows
	model.turn_until_ms = 0
	model.go(3, 3300)
	model.turn_until_ms = 0
	model.update(tk, 3300)
	screen.refresh(3300)
	await process_frame
	var wd: Dictionary = screen.dials.waiting_dot()
	check(not wd.is_empty() and float(wd.r) >= 4.0, tag + ": the gold dot on the menu cube (%s)" % str(wd))

	# 3. Hexy's length: inside the disc on Live, off the ring elsewhere
	model.turn_until_ms = 0
	model.go(2, 3400)
	model.turn_until_ms = 0
	check(float(cube.hexy_len()) <= float(cube.inner) * 0.6, tag + ": on Live Hexy fits the chest inside the disc (%.0f of %.0f)" % [cube.hexy_len(), cube.inner])
	model.turn_until_ms = 0
	model.go(3, 3500)
	model.turn_until_ms = 0
	check(float(cube.hexy_len()) < float(cube.shell_r) and float(cube.hexy_keep_r()) >= float(cube.shell_r),
		tag + ": elsewhere Hexy is shorter than the ring and swims outside it (%.0f, keep %.0f)" % [cube.hexy_len(), cube.hexy_keep_r()])
	print("hexy proof: shell_a2 %s ring_draws=%d hexy_len=%.0f disc=%.0f" % [tag, int(cube.ring_draws), cube.hexy_len(), cube.inner])
	screen.queue_free()
	model.free() if not (model is RefCounted) else null
	await process_frame
