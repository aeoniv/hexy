extends SceneTree

## N11 step 5.1 (software half) — `ChirpClock` offset + drift on synthetic
## samples. Pins: `observe` feeds the median, `drift_ppm` recovers a planted
## slope, refuses a short baseline, `stable(60, 2)` PASSES for an offset that
## wanders within 2 ms over 60 s and FAILS for a 50 ppm drift (3 ms over 60 s),
## and `offset_at_ms` carries the offset along the slope. The device gate —
## two phones, real chirps — stays open; this is the arithmetic it will use.

const ClockScript := preload("res://scripts/logic/mesh/chirp_clock.gd")

var _failures := 0


func _init() -> void:
	_test_observe_feeds_median()
	_test_short_baseline_refused()
	_test_planted_slope()
	_test_stable_passes_within_2ms()
	_test_drift_fails_stable()
	_test_outlier_ignored_by_median()
	_test_offset_at_and_clear()
	_test_note_still_works()
	print("DONE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS  ", what)
	else:
		_failures += 1
		print("FAIL  ", what)


## `n` readings every `step_ms`, remote = local + base + ppm-slope + jitter.
static func _feed(c: ChirpClock, n: int, step_ms: int, base_ms: int, ppm: float,
		jitter: Array = []) -> void:
	for i in range(n):
		var local := 1_000_000 + i * step_ms
		var drift_ms := ppm * float(i * step_ms) / 1_000_000.0
		var j := int(jitter[i % jitter.size()]) if not jitter.is_empty() else 0
		c.observe(local, local + base_ms + int(round(drift_ms)) + j)


func _test_observe_feeds_median() -> void:
	var c := ClockScript.new()
	_check(is_nan(c.drift_ppm()), "no readings -> drift NAN")
	_check(c.observe(1000, 1500) == 500, "observe returns remote - local")
	_check(c.offset_ms() == 500 and c.sample_count() == 1, "median of one")
	c.observe(2000, 2510)
	c.observe(3000, 3490)
	_check(c.offset_ms() == 500 and c.drift_points() == 3, "median of three, three drift points")
	_check(is_equal_approx(c.jitter_ms(), 10.0), "jitter = MAD (%.1f)" % c.jitter_ms())


func _test_short_baseline_refused() -> void:
	var c := ClockScript.new()
	_feed(c, 10, 1000, 500, 30.0)  # 9 s span
	var d := c.drift()
	_check(not bool(d["ok"]) and String(d["why"]).contains("seconds"), "9 s baseline refused with a reason")
	_check(is_nan(c.drift_ppm()), "drift_ppm NAN when refused")
	_check(not c.stable(60.0, 2.0), "9 s of readings cannot claim 60 s of calm")
	_check(is_equal_approx(c.offset_at_ms(2_000_000), float(c.offset_ms())), "no slope -> offset_at is the median")


func _test_planted_slope() -> void:
	var c := ClockScript.new()
	# 40 ppm over 120 s: 4.8 ms of walk, 61 points at 2 s.
	_feed(c, 61, 2000, 500, 40.0)
	var d := c.drift()
	_check(bool(d["ok"]) and is_equal_approx(float(d["span_s"]), 120.0), "120 s baseline accepted")
	_check(absf(float(d["ppm"]) - 40.0) < 3.0, "slope ~40 ppm (%.1f)" % float(d["ppm"]))
	var c2 := ClockScript.new()
	_feed(c2, 61, 2000, -300, -25.0)
	_check(absf(c2.drift_ppm() + 25.0) < 3.0, "negative slope ~-25 ppm (%.1f)" % c2.drift_ppm())
	var c3 := ClockScript.new()
	_feed(c3, 4, 30000, 0, 5000.0)
	_check(not bool(c3.drift()["ok"]) and String(c3.drift()["why"]).contains("crystal"), ">200 ppm is not a crystal")


func _test_stable_passes_within_2ms() -> void:
	var c := ClockScript.new()
	# 65 s of readings, zero drift, ±1 ms of jitter: spread 2 ms.
	_feed(c, 66, 1000, 1234, 0.0, [0, 1, -1, 0, 1, 0, -1])
	_check(c.stable(60.0, 2.0), "offset within 2 ms over 60 s -> stable")
	_check(c.offset_ms() == 1234, "median holds the true offset")
	_check(not c.stable(60.0, 1.0), "the same data is not stable within 1 ms")
	_check(not c.stable(70.0, 2.0), "65 s of data cannot claim 70 s")
	var d := c.drift()
	_check(bool(d["ok"]) and absf(float(d["ppm"])) < 5.0, "no planted drift -> ~0 ppm (%.1f)" % float(d["ppm"]))


func _test_drift_fails_stable() -> void:
	var c := ClockScript.new()
	# 50 ppm is 3 ms over 60 s: a real pocket crystal, and it fails the gate.
	_feed(c, 66, 1000, 1234, 50.0)
	_check(not c.stable(60.0, 2.0), "50 ppm drift -> not stable within 2 ms over 60 s")
	_check(absf(c.drift_ppm() - 50.0) < 3.0, "and the slope names it (%.1f ppm)" % c.drift_ppm())
	# The gate reads the LAST 60 s: a clock that drifted, then settled, passes.
	var c2 := ClockScript.new()
	for i in range(130):
		var local := 1_000_000 + i * 1000
		var off := 1000 + (i * 3 if i < 60 else 180)
		c2.observe(local, local + off)
	_check(c2.stable(60.0, 2.0), "settled for the last 60 s -> stable (history 130 s)")


func _test_outlier_ignored_by_median() -> void:
	var c := ClockScript.new()
	_feed(c, 20, 1000, 500, 0.0)
	c.observe(1_020_000, 1_020_000 + 900)  # one 400 ms radio stall
	_check(c.offset_ms() == 500, "one wild sample does not move the median")
	_check(c.spread_ms() == 400, "but the spread shows it")


func _test_offset_at_and_clear() -> void:
	var c := ClockScript.new()
	_feed(c, 61, 2000, 0, 30.0)  # 120 s, 30 ppm
	var newest := 1_000_000 + 60 * 2000
	var later := c.offset_at_ms(newest + 100_000)
	# 30 ppm for 100 s moves the offset 3 ms past the median.
	_check(absf((later - float(c.offset_ms())) - 3.0) < 0.5, "offset_at: +3 ms after 100 s at 30 ppm (%.2f)" % (later - float(c.offset_ms())))
	c.clear()
	_check(c.sample_count() == 0 and c.drift_points() == 0 and is_nan(c.drift_ppm()), "clear empties both tables")


func _test_note_still_works() -> void:
	var c := ClockScript.new()
	# The old four-timestamp door is untouched: symmetric 20 ms flight cancels.
	var est := c.note(2020, 1040, 2020, 1000)
	_check(est == 1000 and c.offset_ms() == 1000, "note() round trip cancels flight")
	_check(c.drift_points() == 0, "note() does not book a drift point")
