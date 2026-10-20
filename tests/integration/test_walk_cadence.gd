extends "res://tests/integration/test_wiring_mesh.gd"
## (sf1) A WALK IS SEEN ON SCREEN. The view's frames feed the step detector, the
## 1 s ring tick reads it, and Share's rhythm asks Actions.together_cadence().
## One real ring under the app's own view code; a synthetic accelerometer
## through the seam's engine door (Input.set_accelerometer): 60 samples a
## second, a 1.8 Hz walk (108 steps a minute), 1.5 m/s^2 above gravity, 10 s.
## Before the fix only the 1 s tick sampled, every gap was over MAX_GAP_MS and
## no step was ever read: "no step cadence on this phone".
## (sf2) THE FOLD'S WALK: a phone held in front of the eyes, its sensor reading
## 0.4 m/s^2 under 9.80665 at rest (its own gravity), a heel-strike shape (two
## harmonics) of 1.3 m/s^2 a step, the sensor's value new every 20 ms (50 Hz,
## as dumpsys showed), frames at 60 a second and the frame the 1 s tick runs
## in lasting 250 ms. Before sf2 (magnitude minus the constant 9.80665, |peak|
## threshold, MAX_GAP_MS 150) it read no step; now a cadence within 10 s, and
## the phone's proof line "hexy proof: step_feed ..." says what was fed. A
## phone held still in the hand on the same sensor reads no step.
## (sf3) THE TWO FEET (the Fold's real walk, build 656: crests of 2 to 3.3
## m/s^2, about half the steps read): one foot strikes at 3.0 m/s^2, the other
## at 1.2, each step a narrow heel strike, a trough and a push-off bump, 108 a
## minute, frames 40 to 49 a second with jitter, the sensor new every 20 ms.
## Both feet count: 108 +- 5, not 54. Then the walker stops: the rhythm keeps
## the cadence for 15 s (held), the live step stream shows the stop.
## (sf4) THE REAL HAND-HELD WALK (build 658: 60 to 100 crests counted a
## minute, the spacing cadence 132 to 186): the cadence comes from the
## signal's autocorrelation. Walks with 30 to 50 % of the crests at a third,
## two feet 3.0 / 1.2 m/s^2, 7 % spread of the steps, 36 to 51 samples a
## second, a 250 ms frame each second: 108 +- 6 within 8 s and on at least
## 90 % of the ticks after; and a replay of the r6a walk's own amplitude and
## frame rate, 2 s by 2 s (11:20:19 to 11:20:54). The hold is 30 s.
const HexyView = preload("res://scripts/integration/hexy_view.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const IxMnnAdapter = preload("res://scripts/logic/senses/adapters/ixmnn_adapter.gd")


## (sf5) A stand-in for IxMnn's step_events: Android's step detector reports
## each step `latency_ms` after it happened, stamped with its own instant; the
## answer is each undrained step's age now, as StepStream.kt drains them.
class FakeStepSensor:
	extends RefCounted
	var clock: Clock
	var present: bool = true
	var permission: String = "granted"
	var latency_ms: int = 300
	var steps: Array = []
	var calls: int = 0

	## The lux and battery doors the senses also read through this node: none here.
	func get_ambient_lux_sample() -> String:
		return "{}"

	## (gd4) the proximity, pressure and inventory doors the readers read: none here.
	func get_proximity_sample() -> String:
		return "{}"

	func get_pressure_sample() -> String:
		return "{}"

	func get_sensor_inventory_json() -> String:
		return "[]"

	func get_battery_level_sample() -> String:
		return "{}"

	func step_events() -> String:
		calls += 1
		var now: int = clock.ticks_ms()
		var ages: Array = []
		var keep: Array = []
		for t: int in steps:
			if t + latency_ms <= now:
				ages.append(float(now - t))
			else:
				keep.append(t)
		steps = keep
		var registered: bool = present and permission == "granted"
		return JSON.stringify({"present": present, "permission": permission, "registered": registered,
			"steps": ages if registered else [], "dropped": 0})
const WALK_HZ: float = 1.8
const FRAME_MS: float = 1000.0 / 60.0
const SECONDS: int = 10

var view = null


func _walk(r: Object, seconds: int, on_frames: bool) -> void:
	var t0: int = clock.ticks_ms()
	var frames: int = int(float(seconds) * 60.0)
	var done_ms: int = 0
	var next_tick_ms: int = 1000
	for i in range(1, frames + 1):
		var at_ms: int = int(round(float(i) * FRAME_MS))
		clock.advance_ms(at_ms - done_ms)
		done_ms = at_ms
		var sec: float = float(at_ms) / 1000.0
		Input.set_accelerometer(Vector3(0, 0, 9.80665 + 1.5 * sin(2.0 * PI * WALK_HZ * sec)))
		if on_frames:
			view._process(0.016)
		if at_ms >= next_tick_ms:
			next_tick_ms += 1000
			view.step()


## (sf2) The Fold's walk (see the head), `seconds` long, through the view's
## frames and its 1 s step(). `amp` 0: the phone held still (noise and a slow
## sway of the hand only). Returns the first instant a cadence was read (-1 none).
func _phone_walk(seconds: int, amp: float, offset: float, hitch_ms: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var t0: int = clock.ticks_ms()
	var t: float = 0.0
	var next_tick: float = 1000.0
	var first: int = -1
	var noise := Vector3.ZERO
	var held_at: int = -1
	while t < float(seconds) * 1000.0:
		var frame_ms: float = FRAME_MS
		var sensor_ms: int = int(floor(t / 20.0)) * 20
		if sensor_ms != held_at:
			held_at = sensor_ms
			noise = Vector3(rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08))
		var sec: float = float(sensor_ms) / 1000.0
		var ph: float = 2.0 * PI * WALK_HZ * sec
		var swing: float = amp * (0.8 * sin(ph) + 0.35 * sin(2.0 * ph + 0.6)) + 0.1 * sin(2.0 * PI * 0.3 * sec)
		# the phone tilted toward the eyes: gravity on y and z, the step along
		# gravity (a turn of the phone moves no magnitude; the hand's own drift is small)
		var g: float = 9.80665 + offset + swing
		Input.set_accelerometer(Vector3(0.0, g * 0.6, g * 0.8) + noise)
		view._process(0.016)
		if t >= next_tick:
			next_tick += 1000.0
			view.step()
			frame_ms = float(hitch_ms)
			if first < 0 and r_cadence() != null:
				first = clock.ticks_ms() - t0
		var to: float = t + frame_ms
		clock.advance_ms(int(round(to)) - int(round(t)))
		t = to
	return first


## (sf3) The two feet (see the head) for `seconds`, or standing still (`walk`
## false), through the view's frames at 40 to 49 a second and its 1 s step().
## Returns the first instant (ms from the start) a cadence was read, -1 none.
func _two_feet(seconds: int, walk: bool, seed: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var t0: int = clock.ticks_ms()
	var t: float = 0.0
	var next_tick: float = 1000.0
	var first: int = -1
	var held_at: int = -1
	var noise := Vector3.ZERO
	var period: float = 60000.0 / 108.0
	while t < float(seconds) * 1000.0:
		var sensor_ms: int = int(floor(t / 20.0)) * 20
		if sensor_ms != held_at:
			held_at = sensor_ms
			noise = Vector3(rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08))
		var v: float = 0.0
		if walk:
			var k: int = int(floor(float(sensor_ms) / period))
			var ph: float = fmod(float(sensor_ms), period) / period
			var a: float = 3.0 if k % 2 == 0 else 1.2
			v = a * (exp(-pow((ph - 0.1) / 0.09, 2.0)) - 0.45 * exp(-pow((ph - 0.3) / 0.12, 2.0))
				+ 0.4 * exp(-pow((ph - 0.55) / 0.07, 2.0)) - 0.1)
		var g: float = 9.80665 - 0.2 + v
		Input.set_accelerometer(Vector3(0.0, g * 0.6, g * 0.8) + noise)
		view._process(0.022)
		if t >= next_tick:
			next_tick += 1000.0
			view.step()
			if first < 0 and r_cadence() != null:
				first = clock.ticks_ms() - t0
		var to: float = t + 1000.0 / rng.randf_range(40.0, 49.0)
		clock.advance_ms(int(round(to)) - int(round(t)))
		t = to
	return first


## (sf4) A hand-held walk through the view's frames and its 1 s step(): 108 a
## minute, two feet `strong` and 0.4 x strong, `miss` of the crests at a third,
## the steps' spacing spread 7 %, frames at `hz` (a range [lo, hi], or one rate
## per 2 s from `plan`), one frame of 250 ms at each tick. `plan`: rows
## [strong, hz] per 2 s (the r6a replay). Returns {first, ticks, good}: the
## first instant (ms) the cadence read right, and after 8 s the ticks and how
## many read right: within 6 of the walk's own cadence over the last 8 s (108
## drawn with a 7 % spread) and within 10 of 108.
func _hand_walk(seconds: int, strong: float, miss: float, hz: Array, seed: int, plan: Array = []) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var t0: int = clock.ticks_ms()
	var t: float = 0.0
	var next_tick: float = 1000.0
	var first: int = -1
	var ticks: int = 0
	var good: int = 0
	var held_at: int = -1
	var noise := Vector3.ZERO
	var period: float = 60000.0 / 108.0
	# the steps' instants and crests, drawn once
	var at: Array[float] = ([] as Array[float])
	var amp: Array[float] = ([] as Array[float])
	var s_ms: float = 0.0
	var i_step: int = 0
	while s_ms < float(seconds) * 1000.0 + 2000.0:
		at.append(s_ms)
		var row: int = mini(int(s_ms / 2000.0), plan.size() - 1)
		var a: float = float(plan[row][0]) if not plan.is_empty() else strong
		a = a if i_step % 2 == 0 else 0.4 * a
		amp.append(a / 3.0 if rng.randf() < miss else a)
		s_ms += period * (1.0 + rng.randfn(0.0, 0.07))
		i_step += 1
	var k: int = 0
	while t < float(seconds) * 1000.0:
		var sensor_ms: float = floor(t / 20.0) * 20.0
		if int(sensor_ms) != held_at:
			held_at = int(sensor_ms)
			noise = Vector3(rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08), rng.randfn(0.0, 0.08))
		while k + 1 < at.size() and at[k + 1] <= sensor_ms:
			k += 1
		var ph: float = (sensor_ms - at[k]) / (at[k + 1] - at[k])
		var a: float = amp[k]
		var v: float = a * (exp(-pow((ph - 0.1) / 0.09, 2.0)) - 0.45 * exp(-pow((ph - 0.3) / 0.12, 2.0))
			+ 0.4 * exp(-pow((ph - 0.55) / 0.07, 2.0)) - 0.1)
		var g: float = 9.80665 - 0.2 + v
		Input.set_accelerometer(Vector3(0.0, g * 0.6, g * 0.8) + noise)
		view._process(0.022)
		var frame_ms: float
		if not plan.is_empty():
			var rate: float = float(plan[mini(int(t / 2000.0), plan.size() - 1)][1])
			frame_ms = 1000.0 / (rate * rng.randf_range(0.9, 1.1))
		else:
			frame_ms = 1000.0 / rng.randf_range(float(hz[0]), float(hz[1]))
		if t >= next_tick:
			next_tick += 1000.0
			view.step()
			var c: Variant = r_cadence()
			# the walk's own cadence over the last 8 s (the 7 % spread moves it by a few)
			var inside: Array[float] = ([] as Array[float])
			for s_at in at:
				if s_at > sensor_ms - 8000.0 and s_at <= sensor_ms:
					inside.append(s_at)
			var truth: float = 108.0
			if inside.size() >= 3:
				truth = float(inside.size() - 1) * 60000.0 / (inside[inside.size() - 1] - inside[0])
			var ok: bool = c != null and absf(float(c) - truth) <= 6.0 and absf(float(c) - 108.0) <= 10.0
			if first < 0 and ok:
				first = clock.ticks_ms() - t0
			if t >= 8000.0:
				ticks += 1
				good += 1 if ok else 0
			frame_ms = 250.0
		var to: float = t + frame_ms
		clock.advance_ms(int(round(to)) - int(round(t)))
		t = to
	return {"first": first, "ticks": ticks, "good": good}


## (sf5) A walk read by the phone's own step sensor: steps every 60000/spm ms
## with a 6 % spread, the accelerometer held STILL (it reads nothing), 60
## frames a second with a 250 ms frame at each tick. Returns {first, ticks,
## good}: the first instant the cadence read within 6 of `spm`, and after 8 s
## the ticks and how many did.
func _hw_walk(sensor: FakeStepSensor, seconds: int, spm: float, seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var t0: int = clock.ticks_ms()
	var next_step: float = 300.0
	var t: float = 0.0
	var next_tick: float = 1000.0
	var first: int = -1
	var ticks: int = 0
	var good: int = 0
	while t < float(seconds) * 1000.0:
		while next_step <= t:
			sensor.steps.append(t0 + int(roundf(next_step)))
			next_step += 60000.0 / spm * (1.0 + rng.randfn(0.0, 0.06))
		Input.set_accelerometer(Vector3(0.0, 5.88, 7.84))
		view._process(0.016)
		var frame_ms: float = FRAME_MS
		if t >= next_tick:
			next_tick += 1000.0
			view.step()
			var c: Variant = r_cadence()
			var ok: bool = c != null and absf(float(c) - spm) <= 6.0
			if first < 0 and ok:
				first = clock.ticks_ms() - t0
			if t >= 8000.0:
				ticks += 1
				good += 1 if ok else 0
			frame_ms = 250.0
		var to: float = t + frame_ms
		clock.advance_ms(int(round(to)) - int(round(t)))
		t = to
	return {"first": first, "ticks": ticks, "good": good}


func _hw_ring(idx: int, sensor: FakeStepSensor) -> Object:
	var hr = new_ring(idx)
	hr.senses.steps_days_path = dir.path_join("steps_days%d.json" % idx)
	hr.senses.ixmnn = IxMnnAdapter.new(sensor, true)
	view = HexyView.new()
	view.ring = hr
	view.model = ScreenModel.new()
	view.model.config = hr.config
	view.model.ring = hr
	return hr


func r_cadence() -> Variant:
	return view.ring.actions.together_cadence()


func run_case() -> void:
	MotionSeam.sample_source = Callable()
	MotionSeam.off_screen = false
	Input.set_accelerometer(Vector3.ZERO)
	var r = new_ring(0)
	r.senses.steps_days_path = dir.path_join("steps_days0.json")
	view = HexyView.new()
	view.ring = r
	view.model = ScreenModel.new()
	view.model.config = r.config
	view.model.ring = r
	# The old path alone: ticks at 1 Hz, no frame feed. No step is read.
	_walk(r, SECONDS, false)
	check(r.actions.together_cadence() == null and r.senses.step_instants_since(-1).is_empty(),
		"the 1 s tick alone reads no step (cadence %s)" % str(r.actions.together_cadence()))
	# The frames feed the detector.
	_walk(r, SECONDS, true)
	var spm: Variant = r.actions.together_cadence()
	check(spm != null and absf(float(spm) - 108.0) <= 6.0, "a 1.8 Hz walk at 60 samples a second: about 108 spm (%s)" % str(spm))
	var steps: int = r.senses.step_instants_since(-1).size()
	check(steps >= 14 and steps <= 22, "the stream holds the steps of the 10 s (%d)" % steps)
	var tick_spm: Variant = r.last_tick.get("steps", {}).get("cadence")
	check(tick_spm != null and absf(float(tick_spm) - 108.0) <= 6.0, "the 1 s tick reads the same cadence (%s)" % str(tick_spm))
	check(view._proof_spm > 0.0 and absf(view._proof_spm - 108.0) <= 6.0, "the proof line was said at the cadence (%s)" % str(view._proof_spm))
	# The ring's own polls never double a frame's instant.
	var before: int = steps
	var again: Variant = r.senses.telemetry_from_input().get("steps_per_min")
	check(r.senses.step_instants_since(-1).size() == before and again != null, "a poll between frames adds no sample and no step")
	# Off screen at the keep service's 1 Hz: the frames feed nothing; the stream is the earlier one.
	MotionSeam.off_screen = true
	view._process(0.016)
	clock.advance_ms(1000)
	view._process(0.016)
	check(r.senses.step_instants_since(-1).size() == before, "off screen the frame feed reads no step")
	MotionSeam.off_screen = false
	Input.set_accelerometer(Vector3.ZERO)
	view.free()
	# (sf2) The Fold's walk on a fresh ring: a cadence within 10 s.
	var fr = new_ring(1)
	fr.senses.steps_days_path = dir.path_join("steps_days1.json")
	view = HexyView.new()
	view.ring = fr
	view.model = ScreenModel.new()
	view.model.config = fr.config
	view.model.ring = fr
	var held: int = _phone_walk(12, 0.0, -0.4, 250)
	check(fr.senses.step_instants_since(-1).is_empty() and fr.actions.together_cadence() == null,
		"the Fold held still in the hand: no step (%d)" % fr.senses.step_instants_since(-1).size())
	var at: int = _phone_walk(20, 1.3, -0.4, 250)
	var fold_spm: Variant = fr.actions.together_cadence()
	check(at >= 0 and at <= 10000, "the Fold's hand-held walk: a cadence within 10 s (first at %d ms)" % at)
	check(fold_spm != null and absf(float(fold_spm) - 108.0) <= 12.0, "the Fold's hand-held walk: about 108 spm (%s)" % str(fold_spm))
	check(view.feed_proofs >= 10, "the step_feed proof line is said every 2 s on screen (%d)" % view.feed_proofs)
	fr.senses.step_feed_window(fr.clock_ms())
	for i in range(30):
		Input.set_accelerometer(Vector3(0.0, 9.40665 * 0.6, 9.40665 * 0.8))
		clock.advance_ms(16)
		fr.senses.feed_steps(fr.clock_ms())
	var w: Dictionary = fr.senses.step_feed_window(fr.clock_ms())
	check(w["mag"] != null and absf(float(w["mag"]) - 9.40665) < 0.01 and absf(float(w["hz"]) - 62.5) < 1.0,
		"the proof window: the sensor's own gravity and the feed's rate (%s)" % str(w))
	MotionSeam.off_screen = false
	Input.set_accelerometer(Vector3.ZERO)
	view.free()
	# (sf3) The two feet, three walks on fresh rings: 108 +- 5 each, not 54.
	for seed in [3, 4, 5]:
		var tr = new_ring(2 + seed)
		tr.senses.steps_days_path = dir.path_join("steps_days%d.json" % (2 + seed))
		view = HexyView.new()
		view.ring = tr
		view.model = ScreenModel.new()
		view.model.config = tr.config
		view.model.ring = tr
		var first: int = _two_feet(20, true, seed)
		var both: Variant = tr.actions.together_cadence()
		var n10: int = tr.senses.step_instants_since(tr.clock_ms() - 10000).size()
		check(first >= 0 and first <= 10000 and both != null and absf(float(both) - 108.0) <= 5.0 and n10 >= 16,
			"two feet 3.0 / 1.2 m/s^2 at 40-49 Hz (seed %d): %s spm, %d steps in 10 s, first at %d ms" % [seed, str(both), n10, first])
		if seed == 5:
			# The walker stops: 8 s still, the rhythm holds the cadence; the live stream shows the stop.
			_two_feet(8, false, seed)
			var still_spm: Variant = tr.actions.together_cadence()
			var live: Variant = tr.senses.steps_reading().get("cadence")
			check(live == null and still_spm != null and absf(float(still_spm) - 108.0) <= 5.0
				and tr.senses.step_instants_since(tr.clock_ms() - 6000).is_empty(),
				"stopped 8 s: the live cadence is gone (%s), the rhythm holds %s" % [str(live), str(still_spm)])
			# (sf4) 30 s after the last cadence read (the window outlives the stop by a few seconds)
			_two_feet(29, false, seed)
			check(tr.actions.together_cadence() == null, "stopped 37 s: the hold of 30 s is over (%s)" % str(tr.actions.together_cadence()))
		Input.set_accelerometer(Vector3.ZERO)
		view.free()
	# (sf4) Hand-held walks with lost crests, and the r6a replay, each on a fresh ring.
	var cases: Array = [[0.3, 11], [0.4, 12], [0.5, 13], [0.3, 14], [0.5, 15]]
	var idx: int = 20
	for cs: Array in cases:
		var hr = new_ring(idx)
		hr.senses.steps_days_path = dir.path_join("steps_days%d.json" % idx)
		idx += 1
		view = HexyView.new()
		view.ring = hr
		view.model = ScreenModel.new()
		view.model.config = hr.config
		view.model.ring = hr
		var res: Dictionary = _hand_walk(30, 3.0, float(cs[0]), [36.0, 51.0], int(cs[1]))
		check(int(res["first"]) >= 0 and int(res["first"]) <= 8000 and float(res["good"]) >= 0.9 * float(res["ticks"]),
			"hand-held walk, %d %% of the crests lost (seed %d): right (+- 6) first at %d ms, on %d of %d ticks after 8 s" % [
				int(float(cs[0]) * 100.0), int(cs[1]), int(res["first"]), int(res["good"]), int(res["ticks"])])
		Input.set_accelerometer(Vector3.ZERO)
		view.free()
	# The r6a walk's own amplitude (the step_feed amp) and frame rate (hz), 2 s by 2 s.
	var r6a: Array = [[4.84, 37], [2.36, 40], [1.87, 42], [1.99, 50], [1.84, 41], [1.89, 41], [2.13, 43],
		[1.64, 51], [2.87, 33], [1.53, 39], [1.33, 51], [1.52, 36], [1.69, 39], [2.76, 43], [1.96, 30],
		[4.79, 37], [1.23, 37]]
	var rr = new_ring(idx)
	rr.senses.steps_days_path = dir.path_join("steps_days%d.json" % idx)
	view = HexyView.new()
	view.ring = rr
	view.model = ScreenModel.new()
	view.model.config = rr.config
	view.model.ring = rr
	var rres: Dictionary = _hand_walk(34, 0.0, 0.4, [], 21, r6a)
	check(int(rres["first"]) >= 0 and int(rres["first"]) <= 8000 and float(rres["good"]) >= 0.9 * float(rres["ticks"]),
		"the r6a walk replayed (its amp and hz, 40 %% of crests lost): right (+- 6) first at %d ms, on %d of %d ticks after 8 s" % [
			int(rres["first"]), int(rres["good"]), int(rres["ticks"])])
	Input.set_accelerometer(Vector3.ZERO)
	view.free()
	# (sf5) THE PHONE'S OWN STEP SENSOR: the cadence from its spacings, the accelerometer still.
	for hw_spm: float in [110.0, 125.0, 60.0]:
		var hw_sensor := FakeStepSensor.new()
		hw_sensor.clock = clock
		var hr = _hw_ring(40 + int(hw_spm), hw_sensor)
		var hw_res: Dictionary = _hw_walk(hw_sensor, 30, hw_spm, int(hw_spm))
		check(hr.senses.step_source() == "hw" and int(hw_res["first"]) >= 0 and int(hw_res["first"]) <= 8000
			and float(hw_res["good"]) >= 0.9 * float(hw_res["ticks"]),
			"the step sensor at %d a minute: src=hw, within 6 first at %d ms, on %d of %d ticks after 8 s" % [
				int(hw_spm), int(hw_res["first"]), int(hw_res["good"]), int(hw_res["ticks"])])
		var hw_n10: int = hr.senses.step_instants_since(hr.clock_ms() - 10000).size()
		check(absi(hw_n10 - int(roundf(hw_spm / 6.0))) <= 2, "the judged stream holds the sensor's steps (%d in 10 s at %d a minute)" % [hw_n10, int(hw_spm)])
		if hw_spm == 110.0:
			var hw_w: Dictionary = hr.senses.step_feed_window(hr.clock_ms())
			check(String(hw_w["src"]) == "hw" and view.feed_proofs > 0, "the proof window says src=hw")
			check(hw_sensor.calls > 0 and hw_sensor.calls <= 30 * 1000 / hr.senses.STEP_SENSOR_POLL_MS + 5,
				"the sensor is read at most once each %d ms (%d reads in 30 s)" % [hr.senses.STEP_SENSOR_POLL_MS, hw_sensor.calls])
			# off screen it is never read
			var hw_before: int = hw_sensor.calls
			MotionSeam.off_screen = true
			for i in 60:
				clock.advance_ms(16)
				view._process(0.016)
			MotionSeam.off_screen = false
			check(hw_sensor.calls == hw_before, "off screen the step sensor is not read")
		Input.set_accelerometer(Vector3.ZERO)
		view.free()
	# No sensor, or no grant: the accelerometer, as before.
	for hw_why: String in ["absent", "denied"]:
		var hw_sensor := FakeStepSensor.new()
		hw_sensor.clock = clock
		# absent: no step detector on this phone; denied: the grant was refused
		hw_sensor.present = hw_why == "denied"
		if hw_why == "denied":
			hw_sensor.permission = "denied"
		var fr2 = _hw_ring(60 + (0 if hw_why == "absent" else 1), hw_sensor)
		var at2: int = _phone_walk(20, 1.3, -0.4, 250)
		var spm2: Variant = fr2.actions.together_cadence()
		check(fr2.senses.step_source() == "acc" and at2 >= 0 and spm2 != null and absf(float(spm2) - 108.0) <= 12.0,
			"step sensor %s: the accelerometer reads the walk (src=acc, %s spm, first at %d ms)" % [hw_why, str(spm2), at2])
		check(String(fr2.senses.step_sensor.get("permission", "")) == ("denied" if hw_why == "denied" else "granted")
			and bool(fr2.senses.step_sensor.get("present", true)) == (hw_why == "denied"),
			"the proof line can say why (%s)" % str(fr2.senses.step_sensor))
		Input.set_accelerometer(Vector3.ZERO)
		view.free()
