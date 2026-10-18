extends SceneTree
## (st1) THE STEP DETECTOR: a walk of 90 and 120 a minute reads within 5; standing
## still reads none; one jolt at most one step; a gap of samples no false step;
## any walk from 60 to 140 a minute at 16 Hz reads within 5 and at 1 Hz reads
## absent (the rate is too slow to see a step; it never guesses); a stale sample
## gives no cadence; the telemetry carries steps_per_min and the stream is bounded;
## (sf2) knocks, taps and a car's sway read no cadence.

const Steps = preload("res://scripts/logic/senses/steps.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
var failed := false


func _initialize() -> void:
	# 90 and 120 a minute at 16 Hz.
	for spm in [90, 120]:
		var d = Steps.new()
		var n: int = _walk(d, spm, 62, 20000, 0)
		var c: Variant = d.cadence(20000)
		check(c != null and absf(float(c) - spm) <= 5.0, "%d a minute reads %s (%d steps)" % [spm, str(c), n])
	# Standing still: noise only.
	var still = Steps.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in range(320):
		still.feed(i * 62, Vector3(rng.randf_range(-.15, .15), rng.randf_range(-.15, .15), 9.80665 + rng.randf_range(-.2, .2)))
	check(still.steps_since(-1).is_empty() and still.cadence(20000) == null, "standing still: no step, no cadence")
	# One jolt: at most one step.
	var jolt = Steps.new()
	for i in range(100):
		jolt.feed(i * 62, Vector3(0, 0, 9.80665 + (15.0 if i == 40 else 0.0)))
	check(jolt.steps_since(-1).size() <= 1 and jolt.cadence(6200) == null, "one jolt: at most one step (%d)" % jolt.steps_since(-1).size())
	# A gap of samples: a walk, a gap of 5 s, a walk; no step inside the gap, none across it.
	var gap = Steps.new()
	_walk(gap, 100, 62, 8000, 0)
	var before: int = gap.steps_since(-1).size()
	gap.feed(13000, Vector3(0, 0, 9.80665 + 6.0))
	check(gap.steps_since(-1).size() == before, "the first sample after a gap is no step")
	check(gap.cadence(20000) == null, "no sample for 7 s: the cadence is absent (stale)")
	# The property: 60..140 a minute, two rates.
	var ok16: bool = true
	var ok1: bool = true
	for spm in range(60, 141, 10):
		var d16 = Steps.new()
		_walk(d16, spm, 62, 20000, 0)
		var c16: Variant = d16.cadence(20000)
		if c16 == null or absf(float(c16) - spm) > 5.0:
			ok16 = false
			print("  16 Hz %d -> %s" % [spm, str(c16)])
		var d1 = Steps.new()
		_walk(d1, spm, 1000, 60000, 0)
		if d1.cadence(60000) != null or not d1.steps_since(-1).is_empty():
			ok1 = false
			print("  1 Hz %d -> %s" % [spm, str(d1.cadence(60000))])
	check(ok16, "60..140 a minute at 16 Hz reads within 5")
	check(ok1, "the same walks at 1 Hz read absent, no step")
	# The stream is bounded to 60 s and ordered.
	var long = Steps.new()
	_walk(long, 100, 62, 90000, 0)
	var all: Array[int] = long.steps_since(-1)
	check(not all.is_empty() and all[0] >= 90000 - 62 - 60000 and all[all.size() - 1] <= 90000, "the stream holds the last 60 s")
	check(long.steps_since(all[all.size() - 3]).size() == 2, "steps since an instant: the ones after it")
	var rd: Dictionary = long.reading(90000)
	check(rd["cadence"] != null and rd["last"] == all[all.size() - 1], "reading: cadence and the last step")
	var quiet = Steps.new()
	_walk(quiet, 120, 62, 20000, 0)
	for t in range(20062, 90063, 1000):
		quiet.feed(t, null)
	check(quiet.steps_since(-1).is_empty() and quiet.cadence(90062) == null, "70 s of null samples after a walk: no step, no cadence")
	check(long.reading(95000)["last"] == null and long.reading(95000)["cadence"] == null, "a sample older than the seam's limit: nothing")
	_not_gaits()
	# The telemetry, on screen (the engine's value) on a fake clock.
	var clock: Clock = Clock.fake(1000)
	Clock.use(clock)
	MotionSeam.sample_source = Callable()
	HandIns.screen(false)
	var senses = SensesScript.new()
	var carried: bool = false
	var last_t: Dictionary = {}
	for i in range(320):
		var phase: float = float(i * 62) / 1000.0 * 2.0 * PI * 2.0
		Input.set_accelerometer(Vector3(0, 0, 9.80665 + 3.0 * sin(phase)))
		clock.advance_ms(62)
		last_t = senses.telemetry_from_input()
	var spm: Variant = last_t.get("steps_per_min")
	check(spm != null and absf(float(spm) - 120.0) <= 5.0, "telemetry carries steps_per_min on screen (%s)" % str(spm))
	var sr: Dictionary = senses.steps_reading()
	check(sr["cadence"] != null and sr["last"] != null and senses.step_instants_since(-1).size() > 10, "the senses' reading and stream")
	# Off screen at 1 Hz: no steps_per_min.
	var samples: Dictionary = {}
	MotionSeam.sample_source = func() -> Variant: return samples
	HandIns.screen(true)
	var off = SensesScript.new()
	var off_t: Dictionary = {}
	for i in range(40):
		samples = {"accelerometer": {"x": 0.0, "y": 0.0, "z": 9.80665 + 3.0 * sin(float(i) * 2.0), "age_ms": 5}}
		clock.advance_ms(1000)
		off_t = off.telemetry_from_input()
	check(not off_t.has("steps_per_min") and off.steps_reading()["cadence"] == null, "off screen at 1 Hz: no steps_per_min")
	# A sample handed with age 300 ms: its instant is 300 ms before the poll.
	var aged: Dictionary = {}
	MotionSeam.sample_source = func() -> Variant: return aged
	var polls: Dictionary = {}
	var late = SensesScript.new()
	for i in range(80):
		aged["accelerometer"] = ({"x": 0.0, "y": 0.0, "z": 9.80665 + 3.0 * sin(float(i * 62) / 1000.0 * 4.0 * PI), "age_ms": 300})
		clock.advance_ms(62)
		polls[clock.ticks_ms()] = true
		late.telemetry_from_input()
	var inst: Array[int] = late.step_instants_since(-1)
	var all_aged: bool = not inst.is_empty()
	for s in inst:
		all_aged = all_aged and polls.has(s + 300) and not polls.has(s)
	check(all_aged, "a sample of age 300 ms gives a step instant 300 ms before the poll (%d steps)" % inst.size())
	late.free()
	HandIns.screen(false)
	MotionSeam.sample_source = Callable()
	Clock.use(null)
	senses.free()
	off.free()
	_days()
	quit(1 if failed else 0)


## (rk1) The day's count: steps read are counted into the day handed in; the
## usual is the median of the last 7 full days, absent under 3; the counts
## persist on disk (tmp + rename) and come back, from the .tmp too; the tick's steps carry them.
func _days() -> void:
	var d = Steps.new()
	check(d.day_reading("2026-10-06") == {"today": 0, "usual": null}, "days: no step yet: today 0, no usual")
	check(d.day_reading("") == {"today": null, "usual": null}, "days: no day known: both absent")
	_walk(d, 120, 62, 10000, 0)
	var n: int = d.count_into("2026-10-06")
	check(n > 10 and d.count_into("2026-10-06") == 0 and int(d.day_reading("2026-10-06")["today"]) == n,
		"days: the steps read are counted once (%d)" % n)
	d.load_days({"2026-10-03": 4000, "2026-10-04": 6000, "bad": 3, "2026-10-05": -1})
	check(d.day_reading("2026-10-06")["usual"] == null, "days: two full days: no usual yet")
	d.load_days({"2026-09-27": 100, "2026-09-28": 9000, "2026-09-29": 1000, "2026-09-30": 2000,
		"2026-10-01": 3000, "2026-10-02": 4000, "2026-10-03": 5000, "2026-10-04": 8000, "2026-10-06": 50})
	var r: Dictionary = d.day_reading("2026-10-06")
	check(r["today"] == 50 and not d.days().has("2026-09-27"), "days: today, at most 8 days kept (%s)" % str(r))
	check(float(r["usual"]) == 4000.0, "days: the oldest of 8 earlier days is outside the 7")
	d.load_days({"2026-10-01": 1000, "2026-10-02": 3000, "2026-10-03": 2000, "2026-10-04": 6000})
	check(float(d.day_reading("2026-10-06")["usual"]) == 2500.0, "days: an even count of days: the mean of the middle two")
	# Through the senses, persisted and read back.
	var clock: Clock = Clock.fake(1000)
	Clock.use(clock)
	MotionSeam.sample_source = Callable()
	HandIns.screen(false)
	var path: String = "user://rk1_test/steps_days.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var a = SensesScript.new()
	a.steps_days_path = path
	for i in range(200):
		Input.set_accelerometer(Vector3(0, 0, 9.80665 + 3.0 * sin(float(i * 62) / 1000.0 * 4.0 * PI)))
		clock.advance_ms(62)
		a.telemetry_from_input()
	var sr: Dictionary = a.steps_reading()
	check(sr.get("today") != null and int(sr["today"]) > 10 and sr.has("usual") and sr["usual"] == null,
		"senses: the tick's steps carry today (%s) and an absent usual" % str(sr.get("today")))
	check(FileAccess.file_exists(path), "senses: the day's count is written to disk")
	var b = SensesScript.new()
	b.steps_days_path = path
	Input.set_accelerometer(Vector3.ZERO)
	clock.advance_ms(62)
	b.telemetry_from_input()
	check(b.steps_reading().get("today") != null and int(b.steps_reading()["today"]) >= 1, "senses: the count comes back from disk")
	# A kill between the remove and the rename: only the .tmp is left.
	var abs_path: String = ProjectSettings.globalize_path(path)
	DirAccess.rename_absolute(abs_path, abs_path + ".tmp")
	var c = SensesScript.new()
	c.steps_days_path = path
	clock.advance_ms(62)
	c.telemetry_from_input()
	check(c.steps_reading().get("today") != null and int(c.steps_reading()["today"]) >= 1, "senses: the count comes back from the .tmp when the main file is missing")
	c.free()
	a.free()
	b.free()
	Clock.use(null)


## (sf2) WHAT IS NOT A GAIT reads no cadence, at 60 samples a second:
## three knocks (1.0, 1.3, 9.5 s), random taps 200 to 500 ms apart at 2 and
## 4 m/s^2, and a car: 0.8 m/s^2 of vertical sway at 0.6 Hz, a 1.5 m/s^2
## swerve at 1.2 Hz (sideways, as a swerve is) and 0.5 m/s^2 of 15 Hz
## vibration. (sf3) The same 1.5 m/s^2 at 1.2 Hz ALONG gravity is no longer
## tested as "not a gait": with both feet counted it is, by |a| alone, a 72 a
## minute walk (a bounce of the seat and a step are the same magnitude). A
## walk that loses one crest in four still reads its cadence.
func _not_gaits() -> void:
	var knocks = Steps.new()
	var at: Array[int] = [1000, 1300, 9500]
	for i in range(0, 600):
		var t: int = i * 16
		var hit: bool = false
		for k in at:
			hit = hit or (t >= k and t < k + 48)
		knocks.feed(t, Vector3(0, 0, 9.6 + (6.0 if hit else 0.0)))
	check(knocks.steps_since(-1).size() == 3 and knocks.cadence(9600) == null,
		"three knocks (1.0, 1.3, 9.5 s): 3 steps, no cadence (%s)" % str(knocks.cadence(9600)))
	var tapped: int = 0
	var read: int = 0
	for amp in [2.0, 4.0]:
		for seed in range(1, 11):
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			var taps = Steps.new()
			var next: float = 500.0
			var pulse_end: float = -1.0
			var any: bool = false
			for i in range(0, 750):
				var t: float = float(i) * 16.0
				if t >= next:
					pulse_end = t + 32.0
					next = t + rng.randf_range(200.0, 500.0)
				var up: bool = t < pulse_end
				taps.feed(int(t), Vector3(0, 0, 9.80665 + (amp if up else 0.0) + rng.randfn(0.0, 0.05)))
				if i > 300 and taps.cadence(int(t)) != null:
					any = true
			tapped += taps.steps_since(-1).size()
			read += 1 if any else 0
	check(read == 0 and tapped > 100, "random taps 200 to 500 ms apart at 2 and 4 m/s^2: no cadence (%d of 20 trains read one, %d taps seen)" % [read, tapped])
	for along in [false]:
		var car = Steps.new()
		var said: Variant = null
		for i in range(0, 1250):
			var t: float = float(i) * 16.0
			var s: float = t / 1000.0
			var sway: float = 0.8 * sin(2.0 * PI * 0.6 * s) + 0.5 * sin(2.0 * PI * 15.0 * s)
			var swerve: float = 1.5 * sin(2.0 * PI * 1.2 * s)
			var a := Vector3(0.0 if along else swerve, 0.0, 9.80665 + sway + (swerve if along else 0.0))
			car.feed(int(t), a)
			if i > 300 and car.cadence(int(t)) != null and said == null:
				said = car.cadence(int(t))
		check(said == null, "a car's sway and a %s swerve: no cadence (%s, %d steps)" % [
			"vertical" if along else "sideways", str(said), car.steps_since(-1).size()])
	var lossy = Steps.new()
	var n: int = 0
	for i in range(0, 1250):
		var t: int = i * 16
		var ph: float = float(t) / 1000.0 * 2.0 * PI * 1.8
		var crest: bool = int(floor(ph / (2.0 * PI))) % 4 != 3
		lossy.feed(t, Vector3(0, 0, 9.80665 + (1.5 * sin(ph) if crest or sin(ph) < 0.0 else 0.0)))
	var lc: Variant = lossy.cadence(20000)
	check(lc != null and absf(float(lc) - 108.0) <= 5.0, "a walk losing one crest in four: about 108 a minute (%s)" % str(lc))


## A walk: `spm` steps a minute, one sine per step, amplitude 3 m/s^2 over
## gravity, a sample every `step_ms` from `t0` to `end_ms`. Returns the steps read.
func _walk(d: Object, spm: int, step_ms: int, end_ms: int, t0: int) -> int:
	var n: int = 0
	var t: int = t0
	while t <= end_ms:
		var phase: float = float(t) / 1000.0 * float(spm) / 60.0 * 2.0 * PI
		if d.feed(t + step_ms, Vector3(0, 0, 9.80665 + 3.0 * sin(phase))):
			n += 1
		t += step_ms
	return n


func check(ok: bool, name: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + name)
	if not ok:
		failed = true
