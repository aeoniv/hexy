extends SceneTree
## OWN TEST (s5 ring): Senses.sample(), contract NEW (sdlc/hexy/design/
## contracts.json, Senses corner: "signals[6] | null per add-on"; glossary H:
## "six add-on lines, s_i >= theta_i"). The six slots are filled ONLY by
## Senses.put_signal(line, value, source, now_ms) -- a reading with a named
## source. Nothing else (the sixteen, Input, the clock) writes a slot.
##   - a fresh Senses: six nulls, no lines, H absent;
##   - five lines: five lines read, H still absent (a vertex needs six);
##   - six lines: H is the six-bit figure of value >= theta, line i = bit i-1;
##   - unnamed source, line out of 1..6, NaN: refused, slot unchanged;
##   - a value outside [0, 1] (or not finite) is refused;
##   - a reading stamped after the latest clock the Senses has seen is
##     refused, and a slot stamped after the sampled now is absent;
##   - a reading older than the freshness window is absent again; the window
##     is SIGNAL_FRESH_MS (not from the records) or the drawer's
##     senses.signal_fresh_ms;
##   - ticking the sixteen with desktop telemetry writes no slot.

const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")

var failed: bool = false


func _initialize() -> void:
	var s = SensesScript.new()
	var t0: int = 1_000_000
	var a: Dictionary = s.sample(t0)
	check(a.time_ms == t0 and a.clock.source == "system_clock", "the clock is sensed")
	check(a.signals.size() == 6 and a.signals.all(func(v): return v == null), "fresh: six absent signals")
	check(a.lines.size() == 6 and a.lines.all(func(v): return v == null), "fresh: six absent lines")
	check(a.human == null, "fresh: H absent")

	# The sixteen read whatever the host has; they never fill a signal slot.
	s.tick(t0, s.telemetry_from_input())
	s.tick(t0 + 4000, s.telemetry_from_input())
	check(s.sample(t0 + 4000).signals.all(func(v): return v == null), "ticking the sixteen writes no signal")

	var vals: Array[float] = [0.9, 0.1, 0.5, 0.49, 0.7, 0.0]
	for i in range(5):
		check(s.put_signal(i + 1, vals[i], "test_source_%d" % (i + 1), t0), "line %d accepted from a named source" % (i + 1))
	var five: Dictionary = s.sample(t0)
	check(five.lines == [1, 0, 1, 0, 1, null], "five lines read, the sixth absent")
	check(five.human == null, "five lines: H stays absent")
	check(five.signals[0].source == "test_source_1" and is_equal_approx(float(five.signals[0].value), 0.9),
		"a signal carries its value and its named source")

	check(not s.put_signal(6, 0.9, "", t0), "an unnamed source is refused")
	check(not s.put_signal(0, 0.9, "x", t0) and not s.put_signal(7, 0.9, "x", t0), "lines outside 1..6 are refused")
	check(not s.put_signal(6, NAN, "x", t0) and not s.put_signal(6, INF, "x", t0), "NaN and INF are refused")
	check(not s.put_signal(6, 1.5, "x", t0) and not s.put_signal(6, -0.1, "x", t0), "a value outside [0, 1] is refused")
	check(not s.put_signal(6, 0.9, "x", t0 + 4001), "a reading stamped after the latest clock (t0 + 4000, the last tick) is refused")
	check(s.sample(t0).human == null, "refused readings leave the slot absent")

	check(s.put_signal(6, vals[5], "test_source_6", t0), "line 6 accepted")
	var six: Dictionary = s.sample(t0 + 10)
	var want: int = 0b010101
	check(six.human == want, "six lines: H = %d (value >= theta, line i = bit i-1), got %s" % [want, str(six.human)])
	check(is_equal_approx(SensesScript.LINE_THETA, 0.5), "theta defaults to 0.5 (glossary)")

	var late: Dictionary = s.sample(t0 + SensesScript.SIGNAL_FRESH_MS + 1)
	check(late.human == null and late.signals.all(func(v): return v == null),
		"a reading older than SIGNAL_FRESH_MS is absent again")
	s.free()

	# Before any clock, a stamp cannot be judged at put time; the sample still
	# never reads a slot from its future.
	var f = SensesScript.new()
	check(f.put_signal(1, 0.9, "test_source", 5000), "no clock seen yet: the reading is held")
	check(f.sample(4000).signals[0] == null, "sampled before its stamp: the slot is absent")
	check(f.sample(5000).signals[0] != null, "sampled at its stamp: the slot reads")
	f.free()

	# The window from the drawer.
	ConfigScript.forget()
	var cfg = ConfigScript.instance()
	cfg.autosave = false
	cfg.set_value("senses.signal_fresh_ms", 2000)
	var c = SensesScript.new()
	check(c.signal_fresh_ms() == 2000, "the drawer's senses.signal_fresh_ms is the window (2000)")
	c.sample(t0)
	c.put_signal(2, 0.9, "test_source", t0)
	check(c.sample(t0 + 1500).signals[1] != null and c.sample(t0 + 2500).signals[1] == null,
		"a reading 1.5 s old reads, 2.5 s old is absent")
	c.free()
	ConfigScript.forget()
	cfg.free()
	var d = SensesScript.new()
	check(d.signal_fresh_ms() == SensesScript.SIGNAL_FRESH_MS, "no drawer: the const window")
	d.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
