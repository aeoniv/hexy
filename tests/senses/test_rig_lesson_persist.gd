extends SceneTree

## TEACH MUST SURVIVE A RESET.
##
## On the Fold every lesson vanished when the app restarted: the rig held the
## lesson in memory only. The rig now writes `<store_dir>/<id_key>/skill.json`
## on every lesson change and reads it back when the lesson for that set is
## first asked for. Here a second rig, built from the same sources and the same
## selection, must come up already taught.

const RigScript := preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const MotionSourceScript := preload("res://scripts/logic/senses/learning/sources/motion_source.gd")
const MagneticSourceScript := preload("res://scripts/logic/senses/learning/sources/magnetic_source.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const STORE := "user://test_rig_lesson_persist"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _phase := 0.0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")


func _make_rig() -> Node:
	var rig = RigScript.new()
	rig.store_dir = STORE
	rig.lesson_factory = func() -> Node:
		var made: Node = SkillLessonScript.new()
		made.set_mb_pack_dir_for_test(TOY_PACK)
		return made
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
	return rig


func _record(rig: Node, dt: float) -> Dictionary:
	rig.start(0.0)
	var t := 0.0
	while t <= 2.5:
		rig.poll(t)
		t += dt
	var built: Dictionary = rig.window("rec")
	rig.stop()
	return built


func _drop_rig(rig: Node) -> void:
	root.remove_child(rig)
	rig.free()


func _run() -> void:
	_wipe()

	var first := _make_rig()
	var lesson: Node = first.lesson()
	lesson.set_consent(true)
	for index in 3:
		var built := _record(first, 1.0 / 60.0)
		_check(bool(built.get("ok", false)), "recording %d builds a window" % [index + 1])
		if not bool(built.get("ok", false)):
			continue
		var taught: Dictionary = lesson.teach(built["window"] as Dictionary,
			built["values"] as PackedFloat32Array, "yes")
		_check(bool(taught.get("ok", false)), "exemplar %d is taught (%s)"
			% [index + 1, String((taught.get("error", {}) as Dictionary).get("code", ""))])
	_check(int(lesson.snapshot().get("exemplars", 0)) == 3,
		"the first rig has 3 exemplars (%d)" % int(lesson.snapshot().get("exemplars", 0)))
	var path: String = first.lesson_path(first.set_key())
	_check(FileAccess.file_exists(path), "the set's skill.json is on disk (%s)" % path)
	_drop_rig(first)

	## RESTART. A fresh rig, same sources, same selection, same store.
	var second := _make_rig()
	var restored: Node = second.lesson()
	restored.set_consent(true)
	var snapshot: Dictionary = restored.snapshot()
	print("restored snapshot: exemplars=%d background=%d revision=%d mb_status=%s"
		% [int(snapshot.get("exemplars", 0)), int(snapshot.get("background", 0)),
			int(snapshot.get("revision", 0)), String(snapshot.get("mb_status", ""))])
	## 2026-09-23: the lesson pins C/T from the record (`pin_from_record`),
	## mounts the engine before any teach, and seeds its yes/no counters from
	## the restored column. The studio's WATCH gate reads 3/3 after a restart.
	_check(int(snapshot.get("exemplars", 0)) >= 3,
		"the restored lesson reads its 3 exemplars back (%d)"
		% int(snapshot.get("exemplars", 0)))
	_check(String(snapshot.get("mb_status", "")) == "ready",
		"and its engine is mounted before the first teach (%s)"
		% String(snapshot.get("mb_status", "")))
	## And it keeps learning on the same contract: a fourth window teaches.
	var again := _record(second, 1.0 / 60.0)
	var taught_again: Dictionary = restored.teach(again["window"] as Dictionary,
		again["values"] as PackedFloat32Array, "yes")
	_check(bool(taught_again.get("ok", false)), "a window after restore still teaches (%s)"
		% String((taught_again.get("error", {}) as Dictionary).get("code", "")))
	_check(int(restored.snapshot().get("exemplars", 0)) == 4,
		"and the count continues from 3 to 4 (%d)" % int(restored.snapshot().get("exemplars", 0)))
	_drop_rig(second)

	_wipe()
	quit(0 if _failures == 0 else 1)


## Headless tests leave nothing behind.
func _wipe(dir: String = STORE) -> void:
	var handle := DirAccess.open(dir)
	if handle == null:
		return
	handle.list_dir_begin()
	var name := handle.get_next()
	while name != "":
		var child := dir.path_join(name)
		if handle.current_is_dir():
			_wipe(child)
		else:
			DirAccess.remove_absolute(child)
		name = handle.get_next()
	handle.list_dir_end()
	DirAccess.remove_absolute(dir)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
