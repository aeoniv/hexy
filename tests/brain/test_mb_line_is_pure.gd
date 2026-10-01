extends SceneTree

## N8 step 10 -- `FlySkillMemory.mb_line()` is the ONE thing a 0.6B model is
## allowed to read about a skill, and it is a PURE READ. The proof here is the
## only one that matters: a hundred calls wedged between two identical
## `score()` calls leave the score, the column and the teach counts
## bit-for-bit what they were. A line that could teach would be a back door
## into the plastic weights, which no model ever gets.

const FlySkillMemoryScript := preload("res://scripts/logic/brain/fly_skill_memory.gd")

const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const C := 6
const T := 16

var _failures := 0


func _initialize() -> void:
	_test_line_shape()
	_test_a_hundred_reads_change_nothing()
	_test_a_quiet_window_reads_as_background()
	quit(0 if _failures == 0 else 1)


func _window(phase: float, amp := 1.0) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	values.resize(C * T)
	for ch in C:
		for t in T:
			values[ch * T + t] = amp * sin(float(t) * 0.3 + phase + float(ch) * 0.7)
	return values


func _mb() -> RefCounted:
	var mb: RefCounted = FlySkillMemoryScript.new()
	mb.load_pack(TOY_PACK)
	mb.configure(C, T, 8)
	return mb


func _taught() -> RefCounted:
	var mb := _mb()
	for i in 3:
		mb.teach("skill-shadow-wave", _window(float(i) * 0.05), "yes")
	mb.teach("skill-shadow-wave", _window(1.9), "no")
	return mb


func _test_line_shape() -> void:
	var mb := _taught()
	mb.score("skill-shadow-wave", _window(0.02))
	var line: String = mb.mb_line("skill-shadow-wave")
	_check(line.length() <= FlySkillMemoryScript.MB_LINE_MAX,
		"the line fits in 60 characters (%d): %s" % [line.length(), line])
	_check(line.begins_with("[mb wave "),
		"it names the skill by the short end of its id: %s" % line)
	_check(line.contains("bag ") and line.contains("gain "),
		"it carries the bag size and the window gain")
	_check(line.contains("yes 3 no 1"),
		"it carries the teach counts (%s)" % line)
	_check(not line.contains("kc") and not line.contains("["+"proto"),
		"it carries no KC ids and no raw window")
	var never: String = mb.mb_line("skill-never-scored")
	_check(never.contains("none") and never.contains("yes 0 no 0"),
		"an unscored skill reads as none, not as a number nobody measured: %s" % never)



func _test_a_hundred_reads_change_nothing() -> void:
	var mb := _taught()
	var probe := _window(0.02)
	var before: Dictionary = mb.score("skill-shadow-wave", probe)
	var column_before: Dictionary = mb.export_skill("skill-shadow-wave")
	var line: String = mb.mb_line("skill-shadow-wave")
	var stable := true
	for _i in 100:
		if mb.mb_line("skill-shadow-wave") != line:
			stable = false
	_check(stable, "a hundred reads give the same line")
	var after: Dictionary = mb.score("skill-shadow-wave", probe)
	var column_after: Dictionary = mb.export_skill("skill-shadow-wave")
	_check(is_equal_approx(float(before["s"]), float(after["s"])) \
			and float(before["s"]) == float(after["s"]),
		"the score is identical across the reads (%f vs %f)" % [before["s"], after["s"]])
	_check(String(before["verdict"]) == String(after["verdict"]),
		"and so is the verdict")
	_check(column_before["kc_index"] == column_after["kc_index"] \
			and column_before["kc_weight"] == column_after["kc_weight"],
		"the approach column did not move")
	_check(column_before["kc_index_minus"] == column_after["kc_index_minus"] \
			and column_before["kc_weight_minus"] == column_after["kc_weight_minus"],
		"the avoid column did not move")
	_check(int(column_before["yes"]) == int(column_after["yes"]) \
			and int(column_before["no"]) == int(column_after["no"]),
		"and nothing was counted as a teach")



## A still phone is silence, not a weak gesture: the line must say so.
func _test_a_quiet_window_reads_as_background() -> void:
	var mb := _taught()
	var still := PackedFloat32Array()
	still.resize(C * T)
	still.fill(0.0)
	var scored: Dictionary = mb.score("skill-shadow-wave", still)
	var line: String = mb.mb_line("skill-shadow-wave")
	_check(String(scored["verdict"]) == "background" and line.contains("background"),
		"a quiet window reads background in the line: %s" % line)
	_check(line.contains("bag 0"), "with an empty bag (%s)" % line)



func _check(condition: bool, message: String) -> void:
	if condition:
		print("PASS: ", message)
	else:
		_failures += 1
		print("FAIL: ", message)
