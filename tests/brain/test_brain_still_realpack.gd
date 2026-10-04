extends SceneTree
## THE PACK IN USE TODAY, LYING STILL (B1). The same check as
## test_brain_realtime.gd on the real FlyWire pack (2078 cells, tau 20 ms,
## config.json dt_ms 16) when it is on this computer at REAL_PACK:
##   - CONTROL: the old stepping (one 1000 ms step a tick) startles on it;
##   - stepped in its own steps, a phone lying still for STILL_S seconds
##     (default 60; HEXY_STILL_S=600 runs the ten minutes) gives no startle,
##     and the cells live through the time that passed, within one step;
##   - the cost of one second of brain on this computer's script step is
##     printed (FFBRAIN_SCRIPT_MS_PER_BRAIN_S), not asserted.
## The pack lives outside the repository; with no pack here the file says so
## and checks nothing else (tests/brain/test_skill_memory*.gd do the same).

const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const REAL_PACK: String = "D:/ix64-models/hexy/ffbrain-flywire-v1"

var failed: bool = false


func _initialize() -> void:
	if not FileAccess.file_exists(REAL_PACK.path_join("weights.csr")):
		print("SKIP real pack absent: ", REAL_PACK)
		check(true, "no real pack on this computer: nothing to step")
		quit(0)
		return
	var still_s: int = 60
	var env: String = OS.get_environment("HEXY_STILL_S").strip_edges()
	if env.is_valid_int() and env.to_int() > 0:
		still_s = env.to_int()
	FlyConnectomeScript.override_pack_dir = REAL_PACK
	# A fake clock: the step budget is spent on it, so this run steps every
	# cell step whatever this computer's speed (the cost is measured below).
	Clock.use(Clock.fake(10_000))

	var old = FlyConnectomeScript.new()
	check(old.is_loaded() and int(old.n) >= 2078, "the real pack loads (%d cells)" % int(old.n))
	var old_startles: Array = [0]
	old.startled.connect(func(_i: float, _r: String) -> void: old_startles[0] += 1)
	for i in range(10):
		old.feed({"accel": Vector3(0.0, -9.8, 0.0)}, 1.0)
	check(old_startles[0] > 0, "CONTROL: the old one-step-of-1000-ms startles on the real pack (%d in 10 s)" % old_startles[0])

	var fc = FlyConnectomeScript.new()
	check(is_equal_approx(fc.cell_step_ms, 16.0), "the real pack's step: %.1f ms (%s)" % [fc.cell_step_ms, String(fc.cell_clock().step_from)])
	var startles: Array = [0]
	fc.startled.connect(func(_i: float, _r: String) -> void: startles[0] += 1)
	var t0: int = Time.get_ticks_usec()
	for i in range(still_s):
		fc.bus_tick(1.0)
	var cost_us: int = Time.get_ticks_usec() - t0
	var cc: Dictionary = fc.cell_clock()
	print("FFBRAIN_SCRIPT_MS_PER_BRAIN_S %.1f (reference step, %d cells, %s)" % [float(cost_us) / 1000.0 / float(still_s), int(fc.n), OS.get_name()])
	check(startles[0] == 0, "%d s of a phone lying still on the real pack: no startle (%d)" % [still_s, startles[0]])
	check(float(cc.passed_ms) - float(cc.lived_ms) < float(cc.step_ms) and float(cc.skipped_ms) == 0.0,
		"the cells lived %.0f ms of %.0f ms, within one step" % [float(cc.lived_ms), float(cc.passed_ms)])
	FlyConnectomeScript.override_pack_dir = ""
	Clock.use(null)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
