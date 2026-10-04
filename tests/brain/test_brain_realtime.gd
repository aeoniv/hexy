extends SceneTree
## THE BRAIN IN REAL TIME (B1; the plan's ten-minute accounting gate, AC-SIXG2).
##
## Today's bug (found 2026-10-03): the app ticks once a second and the brain
## took ONE step of 1000 ms against cells that live on 20 ms (dt/tau = 50), so
## the potentials hit the clamp and the giant fibre fired a false startle every
## tick. Here the cells are stepped in steps of their own size (the pack's
## config.json dt_ms) and the remainder is carried.
##
## On the toy pack (tests/golden/ffbrain-toy-pack: 104 cells, tau 20 ms, dt
## 16 ms), through the whole ring, on a FAKE clock the app ticks once a second:
##   - over ten minutes the time the cells live through equals the time that
##     passed on the clock, within one cell step (passed = lived + skipped +
##     owed, exactly; nothing skipped);
##   - no startle in ten minutes of a phone lying still (no motion reaches the
##     brain before step B3);
##   - CONTROL: the same pack stepped the old way (one 1000 ms step a tick)
##     startles, so the silence above means the stepping, not a deaf detector;
##   - a gap the cells cannot be stepped through (the app was not running) is
##     counted as skipped, with its reason, never hidden;
##   - the step is the pack's own (config.json dt_ms).

const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_brain_realtime_receipts.json"
const TEN_MIN_MS: int = 600_000

var failed: bool = false


func _initialize() -> void:
	FlyConnectomeScript.override_pack_dir = TOY
	_control_old_stepping()
	_ten_minutes()
	_gap()
	FlyConnectomeScript.override_pack_dir = ""
	Clock.use(null)
	quit(1 if failed else 0)


## The old way, on the same pack: one step of 1000 ms per tick.
func _control_old_stepping() -> void:
	var fc = FlyConnectomeScript.new()
	check(fc.is_loaded() and fc.net != null, "the toy pack loads on the reference step")
	var startles: Array = [0]
	fc.startled.connect(func(_i: float, _r: String) -> void: startles[0] += 1)
	for i in range(30):
		fc.feed({"accel": Vector3(0.0, -9.8, 0.0)}, 1.0)
	check(startles[0] > 0, "CONTROL: one 1000 ms step a tick against 20 ms cells startles (%d in 30 s)" % startles[0])
	check(is_equal_approx(fc.cell_step_ms, 16.0) and String(fc.cell_clock().step_from).contains("config.json"),
		"the cells' step is the pack's own: config.json dt_ms = %.1f ms" % fc.cell_step_ms)


func _ten_minutes() -> void:
	var iso: Array = Isolate.paths("rt")
	var clock: Clock = Clock.fake(30_000)
	var ring = Ring.new(RECEIPTS, clock)
	ring.has_motion_sensors = false
	ring.actions.live.has_motion_sensors = false
	var fb = ring.brain.character.fly_brain
	check(String(ring.brain.character.ffbrain_tier()) == "real" and fb.has_method("cell_clock"),
		"the ring's brain runs the connectome tier on the toy pack")
	var startles: Array = [0]
	fb.startled.connect(func(_i: float, _r: String) -> void: startles[0] += 1)
	var t0: int = ring.clock_ms()
	ring.tick(t0)
	var worst_ms: float = 0.0
	for i in range(TEN_MIN_MS / 1000):
		clock.advance_ms(1000)
		ring.tick(ring.clock_ms())
		var cc: Dictionary = fb.cell_clock()
		worst_ms = maxf(worst_ms, absf(float(cc.passed_ms) - float(cc.lived_ms)))
	var cc: Dictionary = fb.cell_clock()
	var passed_on_clock: int = ring.clock_ms() - t0
	var step: float = float(cc.step_ms)
	check(passed_on_clock == TEN_MIN_MS and is_equal_approx(float(cc.passed_ms), float(passed_on_clock)),
		"the brain was handed exactly the time that passed on the clock (%.0f ms of %d)" % [float(cc.passed_ms), passed_on_clock])
	check(float(cc.lived_ms) <= float(passed_on_clock) and float(passed_on_clock) - float(cc.lived_ms) < step,
		"over ten minutes the cells lived %.0f ms of %d ms: equal within one cell step (%.0f ms)" % [float(cc.lived_ms), passed_on_clock, step])
	check(worst_ms < step, "at every tick of the ten minutes, lived and passed differ by less than one step (worst %.1f ms)" % worst_ms)
	check(is_equal_approx(float(cc.passed_ms), float(cc.lived_ms) + float(cc.skipped_ms) + float(cc.owed_ms))
		and float(cc.skipped_ms) == 0.0 and cc.skip_why == null,
		"passed = lived + skipped + owed, and nothing was skipped")
	check(int(cc.steps) == int(float(cc.lived_ms) / step) and int(cc.steps) >= 37_499,
		"the cells took %d steps of %.0f ms, not 600 steps of 1000 ms" % [int(cc.steps), step])
	check(startles[0] == 0, "ten minutes of a phone lying still: no startle (%d)" % startles[0])
	ring.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(RECEIPTS))
	Isolate.clean(iso)


## A gap the cells are not stepped through, counted and said.
func _gap() -> void:
	var fc = FlyConnectomeScript.new()
	fc.bus_tick(1.0)
	var before: Dictionary = fc.cell_clock()
	fc.bus_tick(600.0)
	var cc: Dictionary = fc.cell_clock()
	var lived_gap: float = float(cc.lived_ms) - float(before.lived_ms)
	check(lived_gap <= float(FlyConnectomeScript.MAX_CATCHUP_MS) and lived_gap > float(FlyConnectomeScript.MAX_CATCHUP_MS) - 2.0 * float(cc.step_ms),
		"a ten-minute gap in one tick: the cells live through %.0f ms of it (MAX_CATCHUP_MS)" % lived_gap)
	check(is_equal_approx(float(cc.skipped_ms), 600_000.0 + float(before.owed_ms) - float(FlyConnectomeScript.MAX_CATCHUP_MS))
		and is_equal_approx(float(cc.passed_ms), float(cc.lived_ms) + float(cc.skipped_ms) + float(cc.owed_ms)),
		"the rest is counted as skipped (%.0f ms) and passed = lived + skipped + owed" % float(cc.skipped_ms))
	check(cc.skip_why != null and String(cc.skip_why).contains("not running") and int(cc.skip_events) == 1,
		"and said, with its reason (%s)" % str(cc.skip_why))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
