extends SceneTree
## (B13 slice 2) THE ONE SEAM FOR MOTION AND COMPASS: on screen the engine's
## value; off screen the keep service's handed-in sample; a stale or missing
## sample is absent (null), a still phone reads still, an absent sensor moves
## no line; and no other file under scripts/, ui/, addons/ or scenes/ calls
## Input for the four readings (as tests/test_one_clock.gd does for the clock).

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const SensesScript = preload("res://scripts/logic/senses/senses.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const CALL := "Input\\.get_(accelerometer|gyroscope|magnetometer|gravity)\\s*\\("
const ROOTS: Array[String] = ["res://scripts", "res://ui", "res://addons", "res://scenes"]
const SEAM_PATH := "res://scripts/logic/senses/motion_seam.gd"
var failed := false
var samples: Variant = {}


func _initialize() -> void:
	MotionSeam.sample_source = func() -> Variant: return samples
	# On screen: the engine's value, whatever the service holds.
	HandIns.screen(false)
	samples = {"accelerometer": {"x": 1.0, "y": 2.0, "z": 3.0, "age_ms": 10}}
	check(MotionSeam.accelerometer() == Input.get_accelerometer() and MotionSeam.gyroscope() == Input.get_gyroscope()
		and MotionSeam.magnetometer() == Input.get_magnetometer() and MotionSeam.gravity() == Input.get_gravity(),
		"on screen each reading is the engine's")
	# Off screen: the handed-in sample.
	HandIns.screen(true)
	check(MotionSeam.accelerometer() == Vector3(1, 2, 3), "off screen the service's sample")
	check(MotionSeam.gyroscope() == null and MotionSeam.magnetometer() == null and MotionSeam.gravity() == null,
		"a sensor the service does not read is absent")
	samples = '{"magnetometer": {"x": -20.5, "y": 4, "z": -40, "age_ms": 2999}}'
	check(MotionSeam.magnetometer() == Vector3(-20.5, 4, -40), "the plugin's JSON answer is read, age 2999 ms fresh")
	samples = {"gravity": {"x": 0.0, "y": 0.0, "z": 9.8, "age_ms": 3001}}
	check(MotionSeam.gravity() == null, "a sample older than 3 s is absent, never stale passed as fresh")
	samples = {"gravity": {"x": 0.0, "y": null, "z": 9.8, "age_ms": 10}}
	check(MotionSeam.gravity() == null, "a malformed sample is absent")
	samples = "not json"
	check(MotionSeam.accelerometer() == null and MotionSeam.native_samples().is_empty(), "an unreadable answer is absent")
	MotionSeam.sample_source = Callable()
	check(MotionSeam.accelerometer() == null and MotionSeam.gravity() == null, "no source: absent off screen")
	MotionSeam.sample_source = func() -> Variant: return samples
	# A still phone lying face up off screen reads still, not absent.
	samples = {"accelerometer": {"x": 0.0, "y": 0.0, "z": -9.81, "age_ms": 200},
		"gyroscope": {"x": 0.0, "y": 0.0, "z": 0.0, "age_ms": 200},
		"gravity": {"x": 0.0, "y": 0.0, "z": -9.81, "age_ms": 200}}
	check(MotionSeam.accelerometer() == Vector3(0, 0, -9.81) and MotionSeam.gyroscope() == Vector3.ZERO,
		"a still phone reads still: accelerometer and a zero rotation, both present")
	var senses = SensesScript.new()
	var t: Dictionary = senses.telemetry_from_input()
	check(t.has("accel") and t.has("gravity") and (t["accel"] as Vector3).is_equal_approx(Vector3(0, 0, -9.81)),
		"the sixteen read the still phone's motion off screen")
	# Absent sensors move nothing: no key, never a zero.
	_door_json()
	samples = {}
	t = senses.telemetry_from_input()
	check(not t.has("accel") and not t.has("gravity") and not t.has("gyro") and not t.has("magnet") and not t.has("heading_deg"),
		"off screen with no sample the sixteen read no motion and no compass (%s)" % str(t.keys()))
	_replayed()
	senses.free()
	HandIns.screen(false)
	MotionSeam.sample_source = Callable()
	# The one seam: no other file calls the four readings.
	var re := RegEx.new()
	re.compile(CALL)
	check(re.search(_code("var a: Vector3 = Input.get_gravity()  # x")) != null, "control: a call is caught")
	check(re.search(_code("## Input.get_gravity() in a comment")) == null, "control: a comment is not a call")
	var offenders: PackedStringArray = PackedStringArray()
	var seen: int = 0
	for root in ROOTS:
		for path in _gd_files(root):
			seen += 1
			if path == SEAM_PATH:
				continue
			if re.search(_code(FileAccess.get_file_as_string(path))) != null:
				offenders.append(path)
	check(seen > 50, "the scan read %d files" % seen)
	check(offenders.is_empty(), "no file but the seam calls the four readings %s" % str(offenders))
	quit(1 if failed else 0)


## The text with every comment (from # to the line's end) removed.
static func _code(text: String) -> String:
	var out: PackedStringArray = PackedStringArray()
	for line in text.split("\n"):
		var at: int = line.find("#")
		out.append(line if at < 0 else line.substr(0, at))
	return "\n".join(out)


static func _gd_files(dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if sub.begins_with("."):
			continue
		out.append_array(_gd_files(dir.path_join(sub)))
	return out


## (cu1) A replayed row's sample stands in for the live door, and its age is
## the age at the row's instant: the 3 s rule is judged there, not now.
func _replayed() -> void:
	samples = {"accelerometer": {"x": 9.0, "y": 9.0, "z": 9.0, "age_ms": 10}}
	MotionSeam.replay_sample({"accelerometer": {"x": 1.0, "y": 0.0, "z": 0.0, "age_ms": 2500}})
	check(MotionSeam.accelerometer() == Vector3(1, 0, 0), "a replayed sample 2.5 s old at its row is the reading, not the live one")
	MotionSeam.replay_sample({"accelerometer": {"x": 1.0, "y": 0.0, "z": 0.0, "age_ms": 3500}})
	check(MotionSeam.accelerometer() == null, "a replayed sample 3.5 s old at its row is absent, though the live one is fresh")
	MotionSeam.replay_sample({})
	check(MotionSeam.accelerometer() == null and MotionSeam.gravity() == null, "a slice without senses reads absent")
	MotionSeam.end_replay()
	check(MotionSeam.accelerometer() == Vector3(9, 9, 9), "after the replay the live door again")


func check(ok: bool, name: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + name)
	if not ok:
		failed = true


## A stand-in for the IxMnn singleton's one door.
class Door extends RefCounted:
	var text: String = ""

	func keep_sensors() -> String:
		return text


## (b13s2c) THE DEFECT OF THE A22 RUN: the door as the shell hands it in
## (HandIns.keep_sensors_of, not a Callable bound to the singleton) answers a
## fresh sample as the Kotlin writes it. The keys and the shape below MUST MATCH
## HexyKeepService.sensorsJson (HexyKeepService.kt: org.json writes a double
## that is whole as an integer, "age_ms" a whole number of ms, no spaces).
func _door_json() -> void:
	var door := Door.new()
	door.text = '{"accelerometer":{"x":0.12,"y":-9.8,"z":2,"age_ms":38},"gravity":{"x":0,"y":-9.8,"z":0.5,"age_ms":38}}'
	var source: Callable = HandIns.keep_sensors_of(door)
	check(source.is_valid(), "the shell's door is a valid Callable")
	check(not HandIns.keep_sensors_of(null).is_valid(), "no plugin: no door")
	var held: Callable = MotionSeam.sample_source
	MotionSeam.sample_source = source
	HandIns.screen(true)
	check(MotionSeam.accelerometer() == Vector3(0.12, -9.8, 2), "the Kotlin's JSON of a fresh sample reads as a Vector3 (%s)" % str(MotionSeam.accelerometer()))
	check(MotionSeam.gravity() == Vector3(0, -9.8, 0.5) and MotionSeam.gyroscope() == null, "a whole number reads, a sensor not in the JSON is absent")
	MotionSeam.sample_source = held
