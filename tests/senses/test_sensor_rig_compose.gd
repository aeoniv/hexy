extends SceneTree

## N9 §4: the rig composes selected sources into ONE window on the one grid,
## in the fixed channel order, refuses two plugin sessions, keeps set_key /
## skill_id stable under selection order, and keeps one lesson per set.

const SensorRigScript := preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const MotionSourceScript := preload("res://scripts/logic/senses/learning/sources/motion_source.gd")
const LightSourceScript := preload("res://scripts/logic/senses/learning/sources/light_source.gd")
const MagneticSourceScript := preload("res://scripts/logic/senses/learning/sources/magnetic_source.gd")
const TiltSourceScript := preload("res://scripts/logic/senses/learning/sources/tilt_source.gd")
const ClockSourceScript := preload("res://scripts/logic/senses/learning/sources/clock_source.gd")
const PressureSourceScript := preload("res://scripts/logic/senses/learning/sources/pressure_source.gd")
const ProximitySourceScript := preload("res://scripts/logic/senses/learning/sources/proximity_source.gd")
const BatterySourceScript := preload("res://scripts/logic/senses/learning/sources/battery_source.gd")
const MicSourceScript := preload("res://scripts/logic/senses/learning/sources/mic_source.gd")

const NATIVE_DT := 1.0 / 50.0
const RUN_S := 3.0
const STORE := "user://test_sensor_rig_compose"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _t := 0.0


func _init() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	_test_grid()
	_test_motion_light_c7()
	_test_motion_mic_light_c11()
	_test_set_key_is_order_free()
	_test_two_plugin_sources_refused()
	_test_lesson_per_set()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------- tests
func _test_grid() -> void:
	var rig = _rig()
	var grid: Dictionary = rig.grid()
	_check(float(grid["rate_hz"]) == 32.0 and int(grid["samples"]) == 64,
		"one grid for everything: 32 Hz, T = 64")
	_check(rig.window("teach").get("ok", true) == false,
		"an empty selection builds no window")
	rig.free()


func _test_motion_light_c7() -> void:
	var rig = _rig()
	var selection: Dictionary = rig.select(["motion", "light"])
	_check(bool(selection["ok"]), "select([motion, light]) is accepted: %s"
		% String(selection.get("reason", "")))
	_drive(rig)
	var built: Dictionary = rig.window("teach")
	_check(bool(built.get("ok", false)), "motion + light builds one window: %s"
		% str(built.get("reason", "")))
	if bool(built.get("ok", false)):
		var window: Dictionary = built["window"]
		## N12 §4: 7 sensed + oracle.novelty + oracle.surprise.
		_check((window["channels"] as Array).size() == 9, "[9,64]: C = 7 sensed + 2 derived")
		_check(int(window["samples"]) == 64 and float(window["rate_hz"]) == 32.0,
			"[7,64]: T = 64 at 32 Hz")
		_check((built["values"] as PackedFloat32Array).size() == 9 * 64,
			"values are [9,64]")
		_check(_ids(window) == ["accel.x", "accel.y", "accel.z", "gyro.x", "gyro.y", "gyro.z",
			"light.log_lux", "oracle.novelty", "oracle.surprise"],
			"channel order is motion then light, oracle last")
	rig.stop()
	rig.free()


func _test_motion_mic_light_c11() -> void:
	var rig = _rig()
	# Tapped light-first: the composition order is still motion, mic, light.
	_check(bool(rig.select(["light", "mic", "motion"])["ok"]),
		"select([light, mic, motion]) is accepted")
	_check(rig.selected() == ["motion", "mic", "light"],
		"selection is held in the fixed order")
	_drive(rig)
	var built: Dictionary = rig.window("teach")
	_check(bool(built.get("ok", false)), "motion + mic + light builds one window: %s"
		% str(built.get("reason", "")))
	if bool(built.get("ok", false)):
		var window: Dictionary = built["window"]
		_check((window["channels"] as Array).size() == 13,
			"the ideal window is [11,64] sensed + 2 derived = [13,64]")
		_check(_ids(window) == ["accel.x", "accel.y", "accel.z", "gyro.x", "gyro.y", "gyro.z",
			"mic.band0", "mic.band1", "mic.band2", "mic.band3", "light.log_lux",
			"oracle.novelty", "oracle.surprise"],
			"fixed channel order: motion, mic, light, then the two derived")
	rig.stop()
	rig.free()


func _test_set_key_is_order_free() -> void:
	var rig = _rig()
	rig.select(["light", "motion"])
	var first_key: String = rig.set_key()
	var first_id: String = rig.skill_id()
	var first_name: String = rig.skill_name()
	rig.select(["motion", "light"])
	_check(rig.set_key() == first_key and rig.set_key() == "motion+light",
		"set_key is stable under selection order: %s" % rig.set_key())
	_check(rig.skill_id() == first_id and rig.skill_id() == "skill-motion-light",
		"skill_id is stable: %s" % rig.skill_id())
	_check(rig.skill_name() == first_name and rig.skill_name() == "Motion + Light",
		"skill_name joins the labels: %s" % rig.skill_name())
	rig.free()


func _test_two_plugin_sources_refused() -> void:
	var rig = _rig()
	var refused: Dictionary = rig.select(["pressure", "proximity"])
	_check(not bool(refused["ok"]) and String(refused["reason"]) == "plugin_busy",
		"two plugin sources are refused plugin_busy")
	_check(String(refused.get("holder", "")) != "" and String(refused.get("source", "")) != "",
		"the refusal names which source holds the session")
	_check(rig.selected().is_empty(), "a refused selection changes nothing")
	_check(bool(rig.select(["pressure", "motion"])["ok"]),
		"one plugin source alongside a plain one is fine")
	rig.free()


func _test_lesson_per_set() -> void:
	var rig = _rig()
	_purge(STORE)
	rig.store_dir = STORE
	rig.lesson_factory = func():
		var made: Node = SkillLessonScript.new()
		# Fly alone: a lesson with no mushroom body cannot teach at all, so the
		# composed rig gets the toy pack the same way every other test does.
		made.set_mb_pack_dir_for_test("res://tests/golden/ffbrain-toy-pack")
		return made

	rig.select(["motion", "light"])
	var lesson_a: Node = rig.lesson()
	_check(lesson_a != null, "lesson() creates a lesson through the factory")
	_check(String(lesson_a.get("skill_id")) == "skill-motion-light",
		"the lesson is configured with the set's skill_id")
	_check(rig.lesson() == lesson_a, "lesson() is one per set, created once")

	rig.select(["motion", "magnetic"])
	var lesson_b: Node = rig.lesson()
	_check(lesson_b != null and lesson_b != lesson_a,
		"a different set gets its own lesson")

	rig.select(["motion", "light"])
	_check(rig.lesson() == lesson_a, "reselecting a set returns its own lesson")

	# The lesson actually teaches the composed window.
	_drive(rig)
	var built: Dictionary = rig.window("teach")
	_check(bool(built.get("ok", false)), "the set's window builds for teaching: %s"
		% str(built.get("reason", "")))
	if bool(built.get("ok", false)):
		lesson_a.set_consent(true)
		var taught: Dictionary = lesson_a.teach(built["window"], built["values"], "yes")
		_check(bool(taught.get("ok", false)), "teach() absorbs the composed window: %s"
			% str(taught.get("error", "")))
		_check(lesson_a.exemplar_count() == 1, "one yes counted after one YES")

	var empty_rig = _rig()
	empty_rig.select(["motion"])
	_check(empty_rig.lesson() == null, "no lesson_factory: lesson() is null")
	_drive(empty_rig)
	_check(bool(empty_rig.window("teach").get("ok", false)),
		"window() still works without a lesson_factory")
	empty_rig.stop()
	empty_rig.free()

	rig.stop()
	rig.free()


# ----------------------------------------------------------------- helpers
func _rig() -> Node:
	var rig = SensorRigScript.new()

	var motion = MotionSourceScript.new()
	motion.set_provider(func() -> Dictionary: return {
		"accel": Vector3(sin(_t * 3.0), 9.6, cos(_t * 3.0)),
		"gyro": Vector3(0.1 * sin(_t), 0.05, 0.2 * cos(_t))})
	var mic = MicSourceScript.new()
	mic.set_provider(func() -> Array: return [0.1, 0.2, 0.3 + 0.1 * sin(_t), 0.4])
	var magnetic = MagneticSourceScript.new()
	magnetic.set_provider(func() -> Vector3: return Vector3(20.0 + sin(_t), -5.0, 30.0))
	var light = LightSourceScript.new()
	light.set_provider(func() -> float: return 250.0 + 10.0 * sin(_t))
	var tilt = TiltSourceScript.new()
	tilt.set_provider(func() -> Dictionary: return {
		"gravity": Vector3(6.0 + sin(_t), 7.0, 1.0), "gyro": Vector3(0.0, 0.0, 0.1)})
	var clock = ClockSourceScript.new()
	clock.set_provider(func() -> float: return 3600.0 * 9.0 + _t)
	var proximity = ProximitySourceScript.new()
	proximity.set_provider(func() -> float: return 3.0 + sin(_t))
	var pressure = PressureSourceScript.new()
	pressure.set_provider(func() -> float: return 1013.2 + 0.01 * sin(_t))
	var battery = BatterySourceScript.new()
	battery.set_provider(func() -> float: return 0.77)

	for source in [motion, mic, magnetic, light, tilt, clock, proximity, pressure, battery]:
		rig.register(source)
	return rig


func _drive(rig: Node) -> void:
	rig.start(0.0)
	var steps := int(round(RUN_S / NATIVE_DT))
	for i in steps + 1:
		_t = float(i) * NATIVE_DT
		rig.poll(_t)


func _ids(window: Dictionary) -> Array:
	var out: Array = []
	for entry in window["channels"] as Array:
		out.append(String((entry as Dictionary)["channel_id"]))
	return out


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)


## A fresh store every run: a taught lesson from a previous run must not
## pin this one.
static func _purge(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		_purge(path.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
