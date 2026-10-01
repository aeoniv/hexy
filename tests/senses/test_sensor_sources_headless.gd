extends SceneTree

## N9 §4: every SensorSource is drivable headless through `set_provider`,
## `part()` on the one 32 Hz / T=64 grid returns an `ok` part, and the
## availability reasons are honest before a provider exists.

const SensorSourceScript := preload("res://scripts/logic/senses/learning/sources/sensor_source.gd")
const MotionSourceScript := preload("res://scripts/logic/senses/learning/sources/motion_source.gd")
const LightSourceScript := preload("res://scripts/logic/senses/learning/sources/light_source.gd")
const MagneticSourceScript := preload("res://scripts/logic/senses/learning/sources/magnetic_source.gd")
const TiltSourceScript := preload("res://scripts/logic/senses/learning/sources/tilt_source.gd")
const ClockSourceScript := preload("res://scripts/logic/senses/learning/sources/clock_source.gd")
const PressureSourceScript := preload("res://scripts/logic/senses/learning/sources/pressure_source.gd")
const ProximitySourceScript := preload("res://scripts/logic/senses/learning/sources/proximity_source.gd")
const BatterySourceScript := preload("res://scripts/logic/senses/learning/sources/battery_source.gd")
const MicSourceScript := preload("res://scripts/logic/senses/learning/sources/mic_source.gd")

const RATE := 32.0
const T := 64
const NATIVE_DT := 1.0 / 50.0
const RUN_S := 3.0
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _t := 0.0
var _mic_gain := 1.0


func _init() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	_test_reasons_before_provider()
	_test_every_source_builds_a_part()
	_test_consent_and_sentinels()
	_test_mic_rests_on_room_noise()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------- availability
func _test_reasons_before_provider() -> void:
	# The Input/Time feeds always exist, so these four are never `no_provider`.
	for source in [MotionSourceScript.new(), MagneticSourceScript.new(),
			TiltSourceScript.new(), ClockSourceScript.new()]:
		var availability: Dictionary = source.availability()
		_check(bool(availability["ok"]) and String(availability["reason"]) == "ok",
			"%s is available from the live Input/Time feed" % source.id())

	for source2 in [LightSourceScript.new(), BatterySourceScript.new(), MicSourceScript.new()]:
		var availability2: Dictionary = source2.availability()
		_check(not bool(availability2["ok"])
			and String(availability2["reason"]) == "no_provider",
			"%s reports no_provider before a provider is set" % source2.id())

	for source3 in [PressureSourceScript.new(), ProximitySourceScript.new()]:
		var availability3: Dictionary = source3.availability()
		_check(not bool(availability3["ok"])
			and String(availability3["reason"]) == "plugin_unavailable",
			"%s reports plugin_unavailable with no SensorCapture" % source3.id())
		_check(source3.needs_plugin_session(),
			"%s needs the one plugin session" % source3.id())


# ------------------------------------------------------------------- parts
func _test_every_source_builds_a_part() -> void:
	var sources := _all_with_providers()
	for source in sources:
		source.start(0.0)
	_t = 0.0
	var steps := int(round(RUN_S / NATIVE_DT))
	for i in steps + 1:
		_t = float(i) * NATIVE_DT
		for source2 in sources:
			source2.poll(_t)

	var expected_channels := {"motion": 6, "mic": 4, "magnetic": 3, "light": 1, "tilt": 1,
		"clock": 1, "proximity": 1, "pressure": 1, "battery": 1}
	for source3 in sources:
		var part: Dictionary = source3.part(RATE, T)
		var ok := bool(part.get("ok", false)) if part.has("window") \
			else String(part.get("status", "")) == "ok"
		_check(ok, "%s part() is ok: %s" % [source3.id(),
			str(part.get("status_reason", part.get("error", "")))])
		if not ok:
			continue
		var channels: Array = (part["window"] as Dictionary)["channels"] if part.has("window") \
			else part["channels"] as Array
		var values := _values_of(part)
		_check(channels.size() == int(expected_channels[source3.id()]),
			"%s declares C = %d" % [source3.id(), int(expected_channels[source3.id()])])
		_check(values.size() == channels.size() * T,
			"%s part is [C,64] on the shared grid" % source3.id())
		_check(source3.channel_count() == channels.size(),
			"%s channel_count() matches the manifest" % source3.id())
		var level: float = source3.level()
		_check(level >= 0.0 and level <= 1.0, "%s level() is in 0..1" % source3.id())

	# The ring is honest about time: a duplicate stamp is skipped, never nudged.
	var motion: SensorSourceScript = _by_id(sources, "motion")
	var before := motion.ring_size()
	motion.poll(_t)
	_check(motion.ring_size() == before, "a repeated stamp is skipped, not nudged forward")

	# Trimming the WATCH ring drops the old half and voids the window rather
	# than padding it.
	motion.trim(_t - 0.25)
	_check(motion.ring_size() < before, "trim() drops samples older than the cutoff")
	var short_part: Dictionary = motion.part(RATE, T)
	_check(String(short_part.get("status", "")) == "rejected",
		"a trimmed-to-short ring refuses rather than pads")

	for source4 in sources:
		source4.stop()


func _test_consent_and_sentinels() -> void:
	var mic = MicSourceScript.new()
	mic.set_provider(func() -> Array: return [0.1, 0.2, 0.3, 0.4])
	mic.bind({"consent": func(_key: String) -> bool: return false})
	var availability: Dictionary = mic.availability()
	_check(not bool(availability["ok"]) and String(availability["reason"]) == "consent_missing",
		"mic without voice consent reports consent_missing")
	_check(mic.consent_key() == "voice", "mic declares the voice consent key")

	var battery = BatterySourceScript.new()
	battery.set_provider(func() -> float: return -1.0)
	battery.start(0.0)
	for i in 10:
		battery.poll(float(i) * NATIVE_DT)
	_check(battery.ring_size() == 0, "the battery -1 sentinel never becomes a sample")
	var part: Dictionary = battery.part(RATE, T)
	_check(String(part["status"]) == "rejected"
		and String(part["status_reason"]) == "no_sample_yet",
		"an empty battery ring refuses with no_sample_yet")
	battery.stop()


# ----------------------------------------------------------------- helpers
func _all_with_providers() -> Array:
	var motion = MotionSourceScript.new()
	motion.set_provider(func() -> Dictionary: return {
		"accel": Vector3(sin(_t * 3.0), 9.6, cos(_t * 3.0)),
		"gyro": Vector3(0.1 * sin(_t), 0.05, 0.2 * cos(_t))})

	var tilt = TiltSourceScript.new()
	tilt.set_provider(func() -> Dictionary: return {
		"gravity": Vector3(6.0 + sin(_t), 7.0, 1.0),
		"gyro": Vector3(0.0, 0.0, 0.1)})

	var magnetic = MagneticSourceScript.new()
	magnetic.set_provider(func() -> Vector3: return Vector3(20.0 + sin(_t), -5.0, 30.0))

	var light = LightSourceScript.new()
	light.set_provider(func() -> float: return 250.0 + 10.0 * sin(_t))

	var clock = ClockSourceScript.new()
	clock.set_provider(func() -> float: return 3600.0 * 9.0 + _t)

	var pressure = PressureSourceScript.new()
	pressure.set_provider(func() -> float: return 1013.2 + 0.01 * sin(_t))

	var proximity = ProximitySourceScript.new()
	proximity.set_provider(func() -> float: return 3.0 + sin(_t))

	var battery = BatterySourceScript.new()
	battery.set_provider(func() -> float: return 0.77)

	var mic = MicSourceScript.new()
	mic.set_provider(func() -> Array: return [0.1, 0.2, 0.3 + 0.1 * sin(_t), 0.4])

	return [motion, mic, magnetic, light, tilt, clock, proximity, pressure, battery]


# ------------------------------------------------------------------- mic rest
## THE MIC MUST REST. `_level` is the band total, so a quiet room used to hold
## activity above the studio's 0.06 rest gate and every take ran to the 8 s
## timeout. Activity is now the level ABOVE a slow noise floor.
func _test_mic_rests_on_room_noise() -> void:
	var mic = MicSourceScript.new()
	# A lambda captures by value, so the gain lives on the test instead.
	_mic_gain = 1.0
	mic.set_provider(func() -> Array:
		return [0.10 * _mic_gain, 0.12 * _mic_gain, 0.09 * _mic_gain, 0.11 * _mic_gain])
	mic.bind({"consent": func(_key: String) -> bool: return true})
	mic.start(0.0)
	var t := 0.0
	var dt := 1.0 / 32.0
	for _i in 60:
		t += dt
		mic.poll(t)
	_check(mic.activity() < 0.06, "steady room noise decays to rest (%.3f)" % mic.activity())

	_mic_gain = 5.0
	for _i in 6:
		t += dt
		mic.poll(t)
	_check(mic.activity() >= 0.12, "a burst above the floor reads as onset (%.3f)"
		% mic.activity())

	_mic_gain = 1.0
	var rested := false
	for _i in 40:
		t += dt
		mic.poll(t)
		if mic.activity() < 0.06:
			rested = true
			break
	_check(rested, "and falls back to rest within 40 polls (%.3f)" % mic.activity())
	mic.stop()


func _by_id(sources: Array, id: String) -> SensorSourceScript:
	for source in sources:
		if source.id() == id:
			return source
	return null


func _values_of(part: Dictionary) -> PackedFloat32Array:
	if part.has("window"):
		return part["values"] as PackedFloat32Array
	return part["tensor"] as PackedFloat32Array


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
