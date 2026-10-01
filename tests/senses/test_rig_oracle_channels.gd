extends SceneTree

## N12 §4 — the rig appends the cast as TWO DERIVED CHANNELS, after the sensed
## ones, constant across T, flagged `derived: true`. They are channels only:
## the grading path never reads them (N12 "Laws kept"), so this test checks
## shape, order, flags and constancy — and that the cast reached the feed.

const RigScript := preload("res://scripts/logic/senses/learning/sensor_rig.gd")
const MotionSourceScript := preload("res://scripts/logic/senses/learning/sources/motion_source.gd")
const LightSourceScript := preload("res://scripts/logic/senses/learning/sources/light_source.gd")
const SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")

const NATIVE_DT := 1.0 / 50.0
const RUN_S := 3.0
const STORE := "user://test_rig_oracle_channels"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0
var _t := 0.0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")


func _run() -> void:
	var rig = RigScript.new()
	rig.store_dir = STORE
	root.add_child(rig)

	var motion = MotionSourceScript.new()
	motion.set_provider(func() -> Dictionary: return {
		"accel": Vector3(sin(_t * 3.0), 9.6, cos(_t * 3.0)),
		"gyro": Vector3(0.1 * sin(_t), 0.05, 0.2 * cos(_t))})
	var light = LightSourceScript.new()
	light.set_provider(func() -> float: return 250.0 + 10.0 * sin(_t))
	rig.register(motion)
	rig.register(light)
	_check(bool(rig.select(["motion", "light"])["ok"]), "motion + light selected")

	var seen: Array = []
	rig.oracle_cast.connect(func(result: Dictionary) -> void: seen.append(result))

	_drive(rig)
	var built: Dictionary = rig.window("teach")
	_check(bool(built.get("ok", false)), "the window builds (%s)"
		% String(built.get("reason", "")))
	if not bool(built.get("ok", false)):
		_finish(rig)
		return

	var window: Dictionary = built["window"]
	var channels: Array = window["channels"] as Array
	var values: PackedFloat32Array = built["values"]
	var samples := int(window["samples"])
	var c := channels.size()

	# --- shape and order ---------------------------------------------------
	_check(c == 9, "7 sensed + 2 derived = C 9 (%d)" % c)
	_check(String((channels[c - 2] as Dictionary)["channel_id"]) == "oracle.novelty",
		"oracle.novelty is the second-to-last channel")
	_check(String((channels[c - 1] as Dictionary)["channel_id"]) == "oracle.surprise",
		"oracle.surprise is the last channel")
	for i in c - 2:
		var id := String((channels[i] as Dictionary)["channel_id"])
		_check(not id.begins_with("oracle."),
			"sensed channel %d is untouched (%s)" % [i, id])

	# --- manifest flags ----------------------------------------------------
	for i in [c - 2, c - 1]:
		var entry: Dictionary = channels[i] as Dictionary
		var id := String(entry["channel_id"])
		_check(bool(entry.get("derived", false)), "%s is flagged derived" % id)
		_check(String(entry["family"]) == "continuous", "%s is continuous" % id)
		_check(SkillContracts.validate_channel(entry) == "",
			"%s is a valid channel manifest entry (%s)"
				% [id, SkillContracts.validate_channel(entry)])
	var sensed_derived := 0
	for i in c - 2:
		if bool((channels[i] as Dictionary).get("derived", false)):
			sensed_derived += 1
	_check(sensed_derived == 0, "no sensed channel claims to be derived")

	# --- constant across T -------------------------------------------------
	_check(values.size() == c * samples, "values are [%d,%d]" % [c, samples])
	for row in [c - 2, c - 1]:
		var first := values[row * samples]
		var flat := true
		for t in samples:
			if values[row * samples + t] != first:
				flat = false
		_check(flat, "%s is constant across T"
			% String((channels[row] as Dictionary)["channel_id"]))

	# --- it is the cast that landed there ----------------------------------
	_check(seen.size() == 1, "one window took exactly one cast (%d)" % seen.size())
	if seen.size() == 1:
		var result: Dictionary = seen[0]
		_check(is_equal_approx(values[(c - 2) * samples], float(result["novelty"])),
			"oracle.novelty carries the cast's novelty")
		_check(is_equal_approx(values[(c - 1) * samples], float(result["surprise"])),
			"oracle.surprise carries the cast's surprise")
	var feed: RefCounted = rig.oracle_feed()
	_check(feed != null and feed.has_result(), "the rig's own feed holds the cast")
	if feed != null and feed.has_result():
		_check(String(feed.oracle_row_strings(feed)["glyph_line"]).contains("novelty"),
			"and the feed can say it in one line")

	_finish(rig)


func _finish(rig: Node) -> void:
	rig.stop()
	root.remove_child(rig)
	rig.free()
	quit(0 if _failures == 0 else 1)


func _drive(rig: Node) -> void:
	rig.start(0.0)
	var steps := int(round(RUN_S / NATIVE_DT))
	for i in steps + 1:
		_t = float(i) * NATIVE_DT
		rig.poll(_t)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
