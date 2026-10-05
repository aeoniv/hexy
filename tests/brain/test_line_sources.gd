extends SceneTree
const FC = preload("res://scripts/logic/brain/fly_connectome.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const Topic = preload("res://scripts/logic/mesh/topic.gd")
const Msg = preload("res://scripts/logic/floor/msg.gd")
const Oracle = preload("res://scripts/logic/senses/sensor_oracle.gd")
var failed: bool = false
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _initialize() -> void:
	FC.override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var a: RefCounted = FC.new()
	var b: RefCounted = FC.new()
	check(a.is_loaded() and b.is_loaded(), "source test uses real pack")
	for i in range(32):
		a.feed({}, 0.016)
		b.feed({"battery": 0.9, "charge": 1.0, "light": 1.0, "pressure": 2000.0, "signal": 1.0, "radio": 1.0, "words": "feed", "touch": 1.0}, 0.016)
	check(a._rates == b._rates and a.line_readout.levels == b.line_readout.levels, "battery, light, pressure, signal, text and touch cannot move the lines")
	var real_senses: PackedFloat32Array = PackedFloat32Array()
	real_senses.resize(16)
	real_senses[15] = 1.0
	var c: RefCounted = FC.new()
	var d: RefCounted = FC.new()
	for i in range(32):
		c.feed({}, 0.016)
		d.route_sense(Msg.sense("ocelli", "lux", i, {"lux": 1000.0}, {}))
		d.route_sense({"kind": "sense", "organ": "wificsi", "door": "radio", "value": {"presence": 1.0}})
		d.feed({"senses": real_senses}, 0.016)
	check(c.line_readout.levels == d.line_readout.levels, "the ocelli slot and ocelli/wificsi bus paths cannot feed a line")
	var topic: RefCounted = Topic.new()
	var ch: RefCounted = CharacterScript.new()
	ch.attach_bus(topic)
	ch.readout().levels = [0.7, 0.7, 0.7, 0.7, 0.7, 0.7]
	var before_tarsi: Array = ch.readout().levels.duplicate()
	var oracle: SensorOracle = Oracle.new()
	oracle.topic = topic
	Oracle.msg_schema = Msg
	oracle._reward("battery_critical")
	oracle._reward("thermal_throttle")
	check(ch.readout().levels == before_tarsi and ch.fly_brain.line_input.is_empty(), "sensor_oracle battery and thermal tarsi cannot write a line")
	ch.detach_bus()
	oracle.free()
	check(a.line_readout.levels == [0.0, 0.0, 0.0, 0.0, 0.0, 0.0], "no unobserved rest stimulus")
	b.feed({"line_drives": {"reward": 6.0}}, 0.5)
	check(b.line_readout.levels[0] > a.line_readout.levels[0], "negative control: a qualified act current really changes cell readout")
	var text: String = FileAccess.get_file_as_string("res://scripts/logic/brain/fly_connectome.gd")
	var start: int = text.find("func _build_input(")
	var stop: int = text.find("\nfunc ", start + 1)
	var input_code: String = text.substr(start, stop - start)
	var clean: bool = true
	for field: String in ["battery", "charge", "light", "pressure", "signal", "radio"]:
		if input_code.contains('sample.get("' + field + '"') or input_code.contains('sample["' + field + '"]'): clean = false
	check(start >= 0 and stop > start and clean, "code scan: no forbidden hardware field in the cell input builder")
	check(not FileAccess.file_exists("res://scripts/logic/brain/needs.gd") and not FileAccess.file_exists("res://scripts/logic/voice/needs_edge.gd"), "D26 needs engine and voice adapter removed")
	FC.override_pack_dir = ""
	quit(1 if failed else 0)
