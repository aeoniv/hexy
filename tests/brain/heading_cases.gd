extends RefCounted
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
const Held = preload("res://scripts/logic/senses/held_acts.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const Brain = preload("res://scripts/logic/brain/brain.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
## D88: a hold counts only while the phone is held in the hand (frame body).
const IN_HAND: Dictionary = {"body": {"held": true}}
const ON_DESK: Dictionary = {"body": {"held": false}}
static func run(first: int, last: int) -> bool:
	FC.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var probe_pack: String = OS.get_environment("HEXY_HEADING_PACK")
	if not probe_pack.is_empty(): FC.override_pack_dir = probe_pack
	var ok: bool = true
	for k in range(first, last):
		var f: RefCounted = FC.new()
		if not f.is_loaded():
			print("FAIL real heading pack did not load")
			return false
		var maximum: float = 0.0
		for i in range(500):
			f.feed({"heading_deg": k * 45.0}, 0.016)
			maximum = maxf(maximum, float(f.line_readout.levels[4]))
		var settled: float = absf(rad_to_deg(wrapf(f._heading_rad - deg_to_rad(k * 45.0), -PI, PI)))
		var target: float = deg_to_rad(k * 45.0 + 90.0)
		var e0: float = absf(wrapf(f._heading_rad - target, -PI, PI))
		var t63: float = -1.0
		for i in range(375):
			f.feed({"heading_deg": k * 45.0 + 90.0}, 0.016)
			maximum = maxf(maximum, float(f.line_readout.levels[4]))
			if t63 < 0.0 and absf(wrapf(f._heading_rad - target, -PI, PI)) <= e0 / exp(1.0):
				t63 = (i + 1) * 0.016
		var end_error: float = absf(rad_to_deg(wrapf(f._heading_rad - target, -PI, PI)))
		var pass_case: bool = maximum < 0.5 and settled <= 22.5 and t63 >= 1.5 and t63 <= 2.5 and end_error <= 22.5
		print(("PASS " if pass_case else "FAIL ") + "real ring start=%d settle_error=%.4f t63=%.3f turn_error_6s=%.4f bare_max=%.6f margin=%.6f" % [k * 45, settled, t63, end_error, maximum, 0.5 - maximum])
		ok = ok and pass_case
		if probe_pack.is_empty():
			if k == 0: ok = _episodes() and ok
			if k == 1: ok = _hold() and ok
			if k == 2: ok = _turning(0.25) and ok
			if k == 3: ok = _turning(0.5) and ok
			if k == 4: ok = _absent() and ok
			if k == 5:
				ok = _in_hand() and ok
				ok = _fused() and ok
			ok = _fused_ring(k) and ok
		if k == 6: ok = _gyro(0.25, 1.0209) and ok
		if k == 7: _gyro(0.5, 1.5904)
	FC.override_pack_dir = ""
	return ok

static func _episodes() -> bool:
	var h: RefCounted = Held.new()
	var count: int = 0
	for s in range(601): count += h.step({"compass": 359.0, "frame": IN_HAND}, s * 1000, s * 1000, true).size()
	var once: bool = count == 1
	# Absence, a clock gap and wrapping through north do not prove a new hold.
	h.step({}, 610000, 610000, true)
	for s in range(611, 681): count += h.step({"compass": 1.0, "frame": IN_HAND}, s * 1000, s * 1000, true).size()
	var latched: bool = count == 1
	for s in range(681, 743): count += h.step({"compass": 45.0, "frame": IN_HAND}, s * 1000, s * 1000, true).size()
	var ok: bool = once and latched and count == 2
	print(("PASS " if ok else "FAIL ") + "ten minutes still gives one hold; gap/absence/wrap stay latched; leaving tolerance permits one new hold (count=%d)" % count)
	return ok

static func _hold() -> bool:
	var ch: RefCounted = CharacterScript.new()
	var h: RefCounted = Held.new()
	var completions: Array = []
	var bare_max: float = 0.0
	# Hold detector receives one sample per two seconds, cells every 16 ms.
	for i in range(3751):
		ch.feed_senses({"heading_deg": 0.0}, 0.016)
		bare_max = maxf(bare_max, float(ch.get_fullness(4)))
		if i % 125 == 0: completions.append_array(h.step({"compass": 0.0, "frame": IN_HAND}, i * 16, i * 16, true))
	var queued: Dictionary = ch.stimulate(5, String(completions[0].source) if completions.size() == 1 else "")
	var current: float = float(ch.fly_brain.line_input.get("heading", 0.0))
	var opened_s: float = 0.0
	var first: float = -1.0
	var last: float = -1.0
	var peak: float = 0.0
	for i in range(375):
		ch.feed_senses({"heading_deg": 0.0, "line_drives": ch.fly_brain.line_input.duplicate()}, 0.016)
		# Exactly one 1 s beat (rounded to the next complete 16 ms cell step).
		if i == 62: ch.fly_brain.line_input.clear()
		peak = maxf(peak, float(ch.get_fullness(4)))
		if ch.is_open(5):
			opened_s += 0.016
			if first < 0: first = (i + 1) * 0.016
			last = (i + 1) * 0.016
	var ok: bool = bare_max < 0.5 and completions.size() == 1 and bool(queued.ok) and current == 6.0 and opened_s > 0.0 and not ch.is_open(5)
	print(("PASS " if ok else "FAIL ") + "completed 60 s hold queues +6; bare_max=%.6f peak=%.6f open=%.3f s first=%.3f last=%.3f" % [bare_max, peak, opened_s, first, last])
	return ok

static func _turning(rate: float) -> bool:
	var f: RefCounted = FC.new()
	var h: RefCounted = Held.new()
	var count: int = 0
	var maximum: float = 0.0
	for i in range(7501):
		var bearing: float = fposmod(rad_to_deg(rate * i * 0.016), 360.0)
		f.feed({"heading_deg": bearing}, 0.016)
		maximum = maxf(maximum, float(f.line_readout.levels[4]))
		if i % 125 == 0: count += h.step({"compass": bearing, "frame": IN_HAND}, i * 16, i * 16, true).size()
	var ok: bool = count == 0 and maximum < 0.5
	print(("PASS " if ok else "FAIL ") + "120 s turning compass rate=%.2f rad/s holds=%d max=%.6f margin=%.6f" % [rate, count, maximum, 0.5 - maximum])
	return ok

static func _absent() -> bool:
	var ch: RefCounted = CharacterScript.new()
	var brain: RefCounted = Brain.new(ch)
	var state: Dictionary = brain.step({"time_ms": 1000, "compass_present": false}, 0.016)
	var ok: bool = state.heading_rad == null and is_nan(ch.fly_brain._sketch._heading_deg)
	print(("PASS " if ok else "FAIL ") + "absent compass reads absent on the real pack")
	return ok

## MEASUREMENT, NOT A GATE (coordinator decision A3). The yaw injected into
## the P-EN cells is not the fast path in this build: the fused bearing is
## (_fused). A prior absolute bearing seeds both networks, then ONLY the gyro
## supplies the turn to one of them; the control receives the moving compass
## alone. Printed as REPORT lines for the record: the ring turn in 4 s, its
## gain against the pre-B4 no-compass capacity, and when each reaches 20 deg.
static func _gyro(rate: float, prior_turn: float) -> bool:
	var gyro: RefCounted = FC.new()
	var compass: RefCounted = FC.new()
	for i in range(500):
		gyro.feed({"heading_deg": 0.0}, 0.016)
		compass.feed({"heading_deg": 0.0}, 0.016)
	var prev_g: float = gyro._heading_rad
	var prev_c: float = compass._heading_rad
	var turn_g: float = 0.0
	var turn_c: float = 0.0
	var t_g: float = -1.0
	var t_c: float = -1.0
	var readings: Array = []
	for i in range(250):
		gyro.feed({"gyro_yaw_rate": rate}, 0.016)
		compass.feed({"heading_deg": rad_to_deg(rate * (i + 1) * 0.016)}, 0.016)
		turn_g += wrapf(gyro._heading_rad - prev_g, -PI, PI)
		turn_c += wrapf(compass._heading_rad - prev_c, -PI, PI)
		prev_g = gyro._heading_rad
		prev_c = compass._heading_rad
		if t_g < 0 and turn_g >= deg_to_rad(20.0): t_g = (i + 1) * 0.016
		if t_c < 0 and turn_c >= deg_to_rad(20.0): t_c = (i + 1) * 0.016
		if i in [30, 61, 124, 249]: readings.append([snappedf(rad_to_deg(turn_g), 0.0001), snappedf(rad_to_deg(turn_c), 0.0001)])
	print("REPORT P-EN yaw path rate=%.2f rad/s: true=%.4f deg in 4 s, ring via P-EN=%.4f deg (gain %.4f; pre-B4 no-compass %.4f deg), moving compass alone=%.4f deg; samples_0.496_0.992_2_4s=%s" % [rate, rad_to_deg(4.0 * rate), rad_to_deg(turn_g), turn_g / (4.0 * rate), rad_to_deg(prior_turn), rad_to_deg(turn_c), str(readings)])
	print("REPORT P-EN yaw path rate=%.2f rad/s reaches 20 deg at %.3f s, moving compass alone at %.3f s (-1 means never in 4 s)" % [rate, t_g, t_c])
	# Waived gate: the measured 0.25 rad/s P-EN gain was 0.0576; allow 0.005 drift.
	var floor_ok: bool = rate != 0.25 or turn_g / (4.0 * rate) >= 0.0526
	if rate == 0.25:
		print(("PASS " if floor_ok else "FAIL ") + "waived P-EN gate gain >= 0.0526 (measured 0.0576, margin 0.005)")
	return floor_ok


## B (D88): the 60 s hold counts only while the phone is held in the hand.
## The hand is the frame body's `held` (Senses.frame: the grip sense, human 3).
static func _in_hand() -> bool:
	var cases: Array = [["held, steady", IN_HAND, 0.0, 1], ["on a desk, steady", ON_DESK, 0.0, 0], ["held, turning 0.25 rad/s", IN_HAND, 0.25, 0]]
	var ok: bool = true
	for c: Array in cases:
		var h: RefCounted = Held.new()
		var count: int = 0
		for second in range(121):
			var bearing: float = fposmod(30.0 + rad_to_deg(float(c[2]) * second), 360.0)
			count += h.step({"compass": bearing, "frame": c[1]}, second * 1000, second * 1000, true).size()
		var one: bool = count == int(c[3])
		print(("PASS " if one else "FAIL ") + "120 s of one direction %s: %d hold completions (want %d)" % [c[0], count, int(c[3])])
		ok = ok and one
	# The source: the senses' own frame says held for a hand, not for a desk.
	var hand: Array = []
	for pose: Array in [[Vector3(0, 0, 9.8), Vector3(0, 0, 9.8), Vector3(0, 0, 9.8)], [Vector3(0, 9.8, 0), Vector3(0, 10.15, 0), Vector3(0, 9.6, 0)]]:
		var senses: Object = SensesScript.new()
		senses.period_ms = 100
		for i in range(12): senses.tick(1_000_000 + i * 100, {"accel": pose[1 + i % 2], "gravity": pose[0]})
		var body: Variant = senses.sample(1_001_100).frame.body
		hand.append(body.get("held") if body is Dictionary else null)
		senses.free()
	var source_ok: bool = hand[0] == false and hand[1] == true
	print(("PASS " if source_ok else "FAIL ") + "the frame body reads held from the grip sense: lying flat %s, upright with a hand's jitter %s" % [str(hand[0]), str(hand[1])])
	return ok and source_ok


static func _halteres(f: RefCounted, yaw: float, bearing_deg: float) -> void:
	var value: Dictionary = {"gyro_yaw_rate": yaw}
	if not is_nan(bearing_deg): value["heading_deg"] = bearing_deg
	f.route_sense({"kind": "sense", "organ": "halteres", "door": "imu", "value": value})


static func _err_deg(a_rad: float, b_rad: float) -> float:
	return absf(rad_to_deg(wrapf(a_rad - b_rad, -PI, PI)))


## A: THE FUSED BEARING (the original's FlyBrain.feed step 2), through bus_tick.
## 1. A 90 deg turn in 1 s (the gyro at PI/2 rad/s) while the compass lags the
##    true bearing by 16 steps (0.256 s): the fused bearing reads the turn at
##    once. The lag a 2 s pull leaves is wL(1 - e^(-t/2)) = 9.06 deg at 1 s, so the
##    tolerance is 11.25 deg (the hold tolerance); the gyro-silent control is
##    then still more than 45 deg behind.
## 2. Gyro silent, the compass steps by 90 deg: 63% of the way at 2 s (+-0.1 s).
## 3. No compass at all: the bearing reads absent while the gyro turns, and a
##    compass that is cleared makes it absent again.
static func _fused() -> bool:
	var dt: float = 0.016
	var n: int = 62
	var w: float = (PI / 2.0) / (n * dt)
	var lag_steps: int = 16
	var fused: RefCounted = FC.new()
	var silent: RefCounted = FC.new()
	for f: RefCounted in [fused, silent]:
		for i in range(125):
			_halteres(f, 0.0, 0.0)
			f.bus_tick(dt)
	var mid: float = -1.0
	for i in range(n):
		var lagged: float = rad_to_deg(w * maxi(i - lag_steps, 0) * dt)
		_halteres(fused, w, lagged)
		_halteres(silent, 0.0, lagged)
		fused.bus_tick(dt)
		silent.bus_tick(dt)
		if i == n / 2 - 1: mid = _err_deg(fused.bearing_rad, w * (i + 1) * dt)
	var at_once: float = _err_deg(fused.bearing_rad, PI / 2.0)
	var behind: float = _err_deg(silent.bearing_rad, PI / 2.0)
	var ch: RefCounted = CharacterScript.new()
	ch.fly_brain = fused
	var read_heading: Variant = ch.get_fly_state().get("heading_rad")
	var turn_ok: bool = at_once <= 11.25 and mid <= 11.25 and behind > 45.0 and read_heading is float and _err_deg(float(read_heading), fused.bearing_rad) < 0.001
	print(("PASS " if turn_ok else "FAIL ") + "fused bearing: 90 deg in 1 s, compass 0.256 s late: error %.4f deg at 1 s (%.4f at 0.5 s; tolerance 11.25), gyro-silent control %.4f deg behind" % [at_once, mid, behind])
	var pull: RefCounted = FC.new()
	for i in range(125):
		_halteres(pull, 0.0, 0.0)
		pull.bus_tick(dt)
	var t63: float = -1.0
	for i in range(250):
		_halteres(pull, 0.0, 90.0)
		pull.bus_tick(dt)
		if t63 < 0.0 and _err_deg(pull.bearing_rad, PI / 2.0) <= 90.0 / exp(1.0): t63 = (i + 1) * dt
	var pull_ok: bool = t63 >= 1.9 and t63 <= 2.1
	print(("PASS " if pull_ok else "FAIL ") + "fused bearing, gyro silent: the compass pulls a 90 deg step 63%% of the way in %.3f s (want 2 +- 0.1)" % t63)
	var none: RefCounted = FC.new()
	var absent_ok: bool = true
	for i in range(62):
		_halteres(none, 0.5, NAN)
		none.bus_tick(dt)
		absent_ok = absent_ok and is_nan(none.bearing_rad)
	_halteres(none, 0.0, 30.0)
	none.bus_tick(dt)
	var seen: bool = absf(rad_to_deg(none.bearing_rad) - 30.0) < 1e-3
	none.clear_compass()
	none.bus_tick(dt)
	ch.fly_brain = none
	absent_ok = absent_ok and seen and is_nan(none.bearing_rad) and ch.get_fly_state().get("heading_rad") == null
	print(("PASS " if absent_ok else "FAIL ") + "fused bearing: no compass, the gyro turning, reads absent; a compass seeds it; cleared, absent again")
	return turn_ok and pull_ok and absent_ok


## A: THE RING FOLLOWS THE FUSED BEARING (the first round's ring case, driven
## through bus_tick, so the compass current is the fused bearing). Settle at
## the wedge for 8 s; turn 90 deg in 1 s by the gyro with the compass
## following; hold 5 s. The ring's 63% time is the step bounds 1.5..2.5 s
## shifted by the ramp's mean delay (0.5 s): 2.0..3.0 s. The ring turns by two
## wedges (90 +- 22.5 deg) and ends within 22.5 deg of the fused bearing.
static func _fused_ring(k: int) -> bool:
	var dt: float = 0.016
	var f: RefCounted = FC.new()
	var start: float = k * 45.0
	for i in range(500):
		_halteres(f, 0.0, start)
		f.bus_tick(dt)
	var settled: float = _err_deg(f._heading_rad, f.bearing_rad)
	var ring0: float = f._heading_rad
	var target: float = deg_to_rad(start + 90.0)
	var e0: float = absf(wrapf(f._heading_rad - target, -PI, PI))
	var n: int = 62
	var w: float = (PI / 2.0) / (n * dt)
	var t63: float = -1.0
	for i in range(375):
		if i < n: _halteres(f, w, start + rad_to_deg(w * (i + 1) * dt))
		else: _halteres(f, 0.0, start + 90.0)
		f.bus_tick(dt)
		if t63 < 0.0 and absf(wrapf(f._heading_rad - target, -PI, PI)) <= e0 / exp(1.0): t63 = (i + 1) * dt
	var turned: float = rad_to_deg(wrapf(f._heading_rad - ring0, -PI, PI))
	var end_error: float = _err_deg(f._heading_rad, f.bearing_rad)
	var ok: bool = settled <= 22.5 and t63 >= 2.0 and t63 <= 3.0 and absf(turned - 90.0) <= 22.5 and end_error <= 22.5
	print(("PASS " if ok else "FAIL ") + "ring follows the fused bearing start=%d settle_error=%.4f t63=%.3f turned=%.4f end_error_6s=%.4f" % [k * 45, settled, t63, turned, end_error])
	return ok
