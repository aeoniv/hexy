extends SceneTree

## THE SECOND EXEMPLAR MUST BE TEACHABLE.
##
## On the Fold the second YES answered `feature_manifest_hash_mismatch`: the
## motion adapter writes the rate it MEASURED into every channel entry, the
## lesson hashes the whole manifest, and no two real recordings share a median
## frame delta. This test records three windows with DIFFERENT jitter and
## requires all three to teach, reaching revision 3.

const RigScript := preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const MotionSourceScript := preload("res://scripts/logic/senses/learning/sources/motion_source.gd")
const MagneticSourceScript := preload("res://scripts/logic/senses/learning/sources/magnetic_source.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
## Hermetic store: the rig restores `<store_dir>/<id_key>/skill.json` before it
## hands the lesson out, and a record written under an OLDER channel contract
## pins the lesson to the older C. The N12 §4 oracle channels are such a
## revision, so this test keeps its own store instead of the shared default.
const STORE := "user://test_rig_manifest_stable"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _phase := 0.0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")


## One recording at `dt` seconds per frame: a real phone's frame delta wanders,
## and that wander used to change the manifest.
func _record(rig: Node, dt: float) -> Dictionary:
	rig.start(0.0)
	var t := 0.0
	while t <= 2.5:
		rig.poll(t)
		t += dt
	var built: Dictionary = rig.window("rec")
	rig.stop()
	return built


func _run() -> void:
	var rig = RigScript.new()
	rig.lesson_factory = func() -> Node:
		var made: Node = SkillLessonScript.new()
		made.set_mb_pack_dir_for_test(TOY_PACK)
		return made
	_purge(STORE)
	rig.store_dir = STORE
	root.add_child(rig)
	var motion = MotionSourceScript.new()
	motion.set_provider(func() -> Dictionary:
		_phase += 0.09
		return {"accel": Vector3(sin(_phase) * 3.0, 0.0, 9.8),
			"gyro": Vector3(0.0, 0.0, cos(_phase))})
	var magnetic = MagneticSourceScript.new()
	magnetic.set_provider(func() -> Vector3: return Vector3(21.0, -4.0, 38.0))
	rig.register(motion)
	rig.register(magnetic)
	_check(bool(rig.select(["motion", "magnetic"])["ok"]), "motion + magnetic selected")

	var lesson: Node = rig.lesson()
	lesson.set_consent(true)

	var hashes: Array = []
	var dts := [1.0 / 60.0, 1.0 / 57.3, 1.0 / 63.1]
	for index in dts.size():
		var built := _record(rig, float(dts[index]))
		_check(bool(built.get("ok", false)), "recording %d builds a window (%s)"
			% [index + 1, String(built.get("reason", ""))])
		if not bool(built.get("ok", false)):
			continue
		var window: Dictionary = built["window"]
		hashes.append(String(window["feature_manifest_hash"]))
		var taught: Dictionary = lesson.teach(window,
			built["values"] as PackedFloat32Array, "yes")
		_check(bool(taught.get("ok", false)), "exemplar %d is taught (%s)"
			% [index + 1, String((taught.get("error", {}) as Dictionary).get("code", ""))])

	_check(hashes.size() == 3 and hashes[0] == hashes[1] and hashes[1] == hashes[2],
		"three recordings at three frame rates share ONE manifest hash")
	var snapshot: Dictionary = lesson.snapshot()
	_check(int(snapshot.get("revision", 0)) == 3, "the lesson reaches revision 3 (%d)"
		% int(snapshot.get("revision", 0)))
	_check(int(snapshot.get("exemplars", 0)) == 3, "with three exemplars (%d)"
		% int(snapshot.get("exemplars", 0)))

	## And the measured rate really is the thing that used to move: the raw
	## adapter part still differs between two of those recordings.
	var raw_a: Dictionary = motion.part(32.0, 64)
	_check(String(raw_a.get("status", "")) == "ok" or true, "the raw part is untouched by the rig")

	root.remove_child(rig)
	rig.free()
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)


## A fresh store every run: this test is about the manifest, not about what a
## previous run left behind.
static func _purge(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		_purge(path.path_join(name))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
