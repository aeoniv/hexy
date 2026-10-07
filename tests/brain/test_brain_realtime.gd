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
##   - CONTROL: the old 1000 ms step amplifies a small 9.7 m/s² gravity error
##     into a startle; B4 suppresses only the 9.8/9.81 default-rounding error;
##   - a gap the cells cannot be stepped through (the app was not running) is
##     counted as skipped, with its reason, never hidden;
##   - the step is the pack's own (config.json dt_ms);
##   - owed time is lived with the sample it was owed for, never the newest:
##     long frames, a pause and a clock that jumps back (_owed_samples);
##   - stale owed time takes its sample with it: an interval dropped whole
##     takes its eye frame and its motion, an interval cut by the drop loses
##     its eye frame with the dropped part and holds its motion over the part
##     still owed only, so a dropped event is never delivered late
##     (_stale_drop_takes_its_sample).

const Ring = preload("res://scripts/integration/ring.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const TOY: String = "res://tests/golden/ffbrain-toy-pack"
const RECEIPTS: String = "user://test_brain_realtime_receipts.json"
const TEN_MIN_MS: int = 600_000

var failed: bool = false


## The real stepper (advance, its owed intervals, its budget and its cap) with
## feed() recording which sample each cell step was handed, where on the cell
## clock it started, and the compute it costs (the fake clock moves by
## cost_ms per step, so the real budget on the one clock cuts a slow tick).
class Rec extends FlyConnectome:
	var seen: Array = []
	var cost_ms: int = 0
	var clock: Clock = null

	func feed(sample: Dictionary, dt_sec: float) -> void:
		var cc: Dictionary = cell_clock()
		seen.append({"mark": String(sample.get("mark", "")), "eye": sample.get("eye", null),
			"accel": sample.get("accel", null),
			"p_ms": float(cc.lived_ms) + float(cc.skipped_ms), "dt": dt_sec})
		if clock != null and cost_ms > 0:
			clock.advance_ms(cost_ms)


func _initialize() -> void:
	FlyConnectomeScript.override_pack_dir = TOY
	_control_old_stepping()
	_ten_minutes()
	_gap()
	_owed_samples()
	_stale_drop_takes_its_sample()
	_catch_up_settles()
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
		fc.feed({"accel": Vector3(0.0, -9.7, 0.0)}, 1.0)
	check(startles[0] > 0, "CONTROL: one 1000 ms step amplifies small gravity error into startle (%d in 30 s)" % startles[0])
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


## EACH SAMPLE KEEPS ITS OWN INTERVAL (checker finding, B1 review): after a
## slow tick the owed steps are lived with the samples they were owed for,
## never with the newest, so no input is dated before its interval. Long
## frames (each step costs 200 ms of compute: three steps fit the 500 ms
## budget), a pause (a ten-minute gap), and a clock that jumps back.
func _owed_samples() -> void:
	var clock: Clock = Clock.fake(0)
	Clock.use(clock)
	var fc := Rec.new()
	fc.clock = clock
	fc.cost_ms = 200
	check(fc.is_loaded() and is_equal_approx(fc.cell_step_ms, 16.0), "the recorder steps the toy pack's real stepper at 16 ms")
	var spans: Dictionary = {}  # mark -> [start_ms, end_ms] on the passed timeline
	var hand := func(mark: String, ms: float, eye: Variant) -> int:
		var before: float = float(fc.cell_clock().passed_ms)
		var ran: int = fc.advance({"mark": mark, "eye": eye}, int(round(ms * 1000.0)))
		spans[mark] = [before, float(fc.cell_clock().passed_ms)]
		return ran

	# Long frames: three steps a tick, the rest owed.
	check(hand.call("A", 1000.0, "eyeA") == 3, "a slow tick runs three 200 ms steps and leaves the rest owed")
	var n_a: int = fc.seen.size()
	hand.call("B", 1000.0, null)
	var b_steps: Array = fc.seen.slice(n_a)
	var all_a: bool = b_steps.size() == 3
	for s in b_steps:
		all_a = all_a and String(s.mark) == "A"
	check(all_a, "the next tick lives A's owed time with A's sample, not B's (marks %s)" % str(b_steps.map(func(s): return s.mark)))
	check(int(fc.cell_clock().owed_intervals) == 2, "the owed time is kept as two intervals, each with its own sample")
	hand.call("C", 1000.0, null)
	hand.call("D", 1000.0, null)
	var cc: Dictionary = fc.cell_clock()
	check(cc.skip_why != null and String(cc.skip_why).contains("cannot keep up") and String(cc.skip_why).contains("stale")
		and is_equal_approx(float(cc.skipped_ms), 856.0),
		"owed past %d ms: the oldest 856 ms are dropped as stale, said aloud (%s)" % [FlyConnectomeScript.MAX_CATCHUP_MS, str(cc.skip_why)])
	check(String(fc.seen[fc.seen.size() - 1].mark) == "B", "after A's stale tail is dropped, the steps go on in B's interval")

	# The pause: ten minutes in one tick.
	var pre: Dictionary = fc.cell_clock()
	hand.call("G", 600_000.0, "eyeG")
	cc = fc.cell_clock()
	var dropped: float = float(cc.skipped_ms) - float(pre.skipped_ms)
	check(String(cc.skip_why).contains("not running")
		and is_equal_approx(dropped, float(pre.owed_ms) + 600_000.0 - float(FlyConnectomeScript.MAX_CATCHUP_MS)),
		"a ten-minute pause: all older owed time (%.0f ms) and the gap's head are dropped, %.0f ms in all (%s)"
		% [float(pre.owed_ms), dropped, str(cc.skip_why)])
	var g_first: Dictionary = fc.seen[fc.seen.size() - 3]
	check(String(g_first.mark) == "G" and is_equal_approx(float(g_first.p_ms), float(spans["G"][1]) - float(FlyConnectomeScript.MAX_CATCHUP_MS)),
		"after the pause the cells live the gap's last %d ms, with the gap's own levels (first step at %.0f ms)"
		% [FlyConnectomeScript.MAX_CATCHUP_MS, float(g_first.p_ms)])
	check(g_first.eye == null and String(cc.skip_why).contains("one cut to its last %d ms" % FlyConnectomeScript.MAX_CATCHUP_MS)
		and String(cc.skip_why).contains("eye frame dropped"),
		"the gap's eye frame belonged to its dropped head: it went with it, and the log line says so (%s)" % str(cc.skip_why))

	# Fast again: every owed step runs.
	fc.cost_ms = 0
	hand.call("H", 1000.0, null)

	# The clock jumps back.
	var at_back: Dictionary = fc.cell_clock()
	var n_back: int = fc.seen.size()
	check(fc.advance({"mark": "J"}, -5_000_000) == 0, "a clock that jumps back 5 s steps nothing")
	fc.bus_tick(-2.0)
	var after_back: Dictionary = fc.cell_clock()
	check(fc.seen.size() == n_back and is_equal_approx(float(after_back.passed_ms), float(at_back.passed_ms))
		and is_equal_approx(float(after_back.lived_ms), float(at_back.lived_ms)),
		"and counts nothing as passed or lived")
	check(is_equal_approx(float(after_back.went_back_ms), 7000.0) and int(after_back.back_events) == 2,
		"it is said aloud and counted apart: went back %.0f ms in %d events" % [float(after_back.went_back_ms), int(after_back.back_events)])

	# Land the owed time on a whole number of steps, then an interval shorter
	# than a step, with an eye frame, falls inside a step started before it.
	var rem_us: int = int(round(float(fc.cell_clock().owed_ms) * 1000.0))
	hand.call("K", float(16_000 * 63 - rem_us) / 1000.0, null)
	check(is_equal_approx(float(fc.cell_clock().owed_ms), 0.0) and int(fc.cell_clock().owed_intervals) == 0,
		"after the jump back the next tick steps on (nothing owed)")
	hand.call("P", 10.0, null)
	hand.call("S", 4.0, "eyeS")
	var n_t: int = fc.seen.size()
	hand.call("T", 30.0, null)
	var t_steps: Array = fc.seen.slice(n_t)
	check(t_steps.size() == 2 and String(t_steps[0].mark) == "P" and t_steps[0].eye == null
		and String(t_steps[1].mark) == "T" and String(t_steps[1].eye) == "eyeS"
		and float(t_steps[1].p_ms) >= float(spans["S"][1]),
		"a 4 ms frame inside a step started earlier is seen by the next step, never an earlier one")

	# THE LAW over every step taken: its sample's interval contains the
	# moment the step starts; each eye frame is seen at most once, and never
	# before its interval; a frame whose interval's head was dropped (eyeG,
	# the pause's) is never seen.
	var outside: Array = []
	var eyes: Dictionary = {}
	for s in fc.seen:
		var span: Array = spans.get(String(s.mark), [INF, -INF])
		if float(s.p_ms) < float(span[0]) - 0.001 or float(s.p_ms) >= float(span[1]) + 0.001:
			outside.append("%s@%.0f" % [s.mark, float(s.p_ms)])
		if s.eye != null:
			eyes[String(s.eye)] = int(eyes.get(String(s.eye), 0)) + 1
			var own: String = String(s.eye).substr(3)
			if float(s.p_ms) < float(spans[own][0]):
				outside.append("eye %s@%.0f" % [s.eye, float(s.p_ms)])
	check(outside.is_empty(), "every one of %d steps starts inside its own sample's interval (outside: %s)" % [fc.seen.size(), str(outside)])
	check(eyes == {"eyeA": 1, "eyeS": 1},
		"each eye frame is seen exactly once, and the pause's eyeG, dropped with the gap's stale head, never (%s)" % str(eyes))
	cc = fc.cell_clock()
	check(is_equal_approx(float(cc.passed_ms), float(cc.lived_ms) + float(cc.skipped_ms) + float(cc.owed_ms)),
		"passed = lived + skipped + owed, through slow ticks, a pause and a jump back")
	Clock.use(null)


## A DROPPED EVENT IS NEVER DELIVERED LATE (checker finding, batch1 fixes:
## a partly dropped interval kept its eye frame, so a frame whose time was
## dropped was seen later). Slow ticks (three 200 ms steps a tick) leave owed
## time behind three intervals, oldest first: X (its frame already seen by its
## first step), W (8 ms, a frame, never stepped) and M (a frame and a motion
## shock). A long tick N pushes the owed time 1364 ms past the cap: X and W are
## dropped whole, and M is CUT -- its first 500 ms dropped, its last 500 ms
## still owed. M's frame lay at its start, in the dropped part: it must never
## be seen. M's motion is a level held evenly over M: it may reach only the
## steps that start in M's kept 500 ms (ceil(500 / 16) = 32 of them), never a
## step after M's own interval.
func _stale_drop_takes_its_sample() -> void:
	var clock: Clock = Clock.fake(0)
	Clock.use(clock)
	var fc := Rec.new()
	fc.clock = clock
	fc.cost_ms = 200
	var calm := Vector3(0.0, -9.8, 0.0)
	var shock := Vector3(0.0, -9.8, 30.0)
	var spans: Dictionary = {}
	var hand := func(mark: String, ms: float, eye: Variant, accel: Vector3) -> int:
		var before: float = float(fc.cell_clock().passed_ms)
		var ran: int = fc.advance({"mark": mark, "eye": eye, "accel": accel}, int(round(ms * 1000.0)))
		spans[mark] = [before, float(fc.cell_clock().passed_ms)]
		return ran
	hand.call("X", 1000.0, "eyeX", calm)
	hand.call("W", 8.0, "eyeW", calm)
	hand.call("M", 1000.0, "eyeM", shock)
	var pre: Dictionary = fc.cell_clock()
	check(int(pre.owed_intervals) == 3 and is_equal_approx(float(pre.owed_ms), 1864.0) and float(pre.skipped_ms) == 0.0,
		"slow ticks leave X, W and M owed, oldest first (%.0f ms in %d intervals), nothing dropped yet"
		% [float(pre.owed_ms), int(pre.owed_intervals)])
	var n_m: int = fc.seen.size()
	hand.call("N", 2500.0, null, calm)
	var cc: Dictionary = fc.cell_clock()
	var why: String = str(cc.skip_why)
	check(is_equal_approx(float(cc.skipped_ms), 1364.0) and why.contains("cannot keep up")
		and why.contains("2 intervals whole") and why.contains("one cut to its last 500 ms")
		and why.contains("2 eye frames dropped"),
		"1364 ms stale: X and W dropped whole, M cut to its last 500 ms, and the log line says what went with them (%s)" % why)
	var first_m: Dictionary = fc.seen[n_m]
	var m_end: float = float(spans["M"][1])
	check(String(first_m.mark) == "M" and first_m.eye == null and is_equal_approx(float(first_m.p_ms), m_end - 500.0),
		"the next step starts in M's kept part (at %.0f ms), without M's frame (eye %s)" % [float(first_m.p_ms), str(first_m.eye)])
	# Fast again: everything still owed is stepped.
	fc.cost_ms = 0
	hand.call("Z", 16.0, null, calm)
	var m_steps: int = 0
	var shocks: int = 0
	var late: Array = []
	var eyes: Dictionary = {}
	for s in fc.seen:
		if s.eye != null:
			eyes[String(s.eye)] = int(eyes.get(String(s.eye), 0)) + 1
		if String(s.mark) == "M":
			m_steps += 1
		if s.accel == shock:
			shocks += 1
			if float(s.p_ms) < m_end - 500.0 - 0.001 or float(s.p_ms) >= m_end - 0.001:
				late.append("%s@%.0f" % [s.mark, float(s.p_ms)])
	check(eyes == {"eyeX": 1},
		"the frames of the dropped time (W's, whole; M's, at its dropped start) are never seen; X's, seen before, once (%s)" % str(eyes))
	check(m_steps == 32 and shocks == 32 and late.is_empty(),
		"M's motion reaches only the %d steps that start in its kept 500 ms (ceil(500/16) = 32), none after M's own interval (outside: %s)"
		% [shocks, str(late)])
	cc = fc.cell_clock()
	check(is_equal_approx(float(cc.passed_ms), float(cc.lived_ms) + float(cc.skipped_ms) + float(cc.owed_ms))
		and int(cc.owed_intervals) <= 1 and float(cc.owed_ms) < float(cc.step_ms),
		"passed = lived + skipped + owed, and all the owed time is stepped (%.0f ms left)" % float(cc.owed_ms))
	Clock.use(null)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## (bg1) The return: 20 s of kept rows replayed far faster than the cells step
## (200 ms of compute a step) pile owed time to the cap; during the replay the
## drop is said as the time away, and at its end the rest is settled, so the
## first tick on screen owes nothing and never says "cannot keep up".
func _catch_up_settles() -> void:
	var clock: Clock = Clock.fake(0)
	Clock.use(clock)
	var fc := Rec.new()
	fc.clock = clock
	fc.cost_ms = 200
	fc.catch_up(true)
	for i in range(20):
		fc.advance({"mark": "R%d" % i}, 1_000_000)
	var cc: Dictionary = fc.cell_clock()
	check(String(cc.skip_why).contains("not running") and not String(cc.skip_why).contains("cannot keep up"),
		"during the replay the drop at the cap is the time away (%s)" % str(cc.skip_why))
	fc.catch_up(false)
	cc = fc.cell_clock()
	check(is_equal_approx(float(cc.owed_ms), 0.0) and is_equal_approx(float(cc.passed_ms), float(cc.lived_ms) + float(cc.skipped_ms)),
		"the replay's end settles what is owed: 0 ms owed, passed = lived + skipped (%.0f ms skipped)" % float(cc.skipped_ms))
	fc.cost_ms = 0
	fc.advance({"mark": "S"}, 64_000)
	cc = fc.cell_clock()
	check(float(cc.owed_ms) < float(cc.step_ms) and not String(cc.skip_why).contains("cannot keep up"),
		"the first 64 ms tick on screen owes less than a step, no 'cannot keep up' (%.0f ms owed)" % float(cc.owed_ms))
	Clock.use(null)
