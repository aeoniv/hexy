extends SceneTree
const CharacterScript = preload("res://scripts/logic/brain/character.gd")
const Msg = preload("res://scripts/logic/floor/msg.gd")
var failed: bool = false
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	failed = failed or not ok
func _initialize() -> void:
	var ch: RefCounted = CharacterScript.new()
	var control: RefCounted = CharacterScript.new()
	var before: Array = ch.readout().levels.duplicate()
	var cases: Array = [
		["barometer", "antenna", {"pressure_hpa": 1013.0}, {}],
		["wifi_csi", "antenna", {"presence": 1.0}, {}],
		["wifi", "antenna", {"presence": 1.0}, {}],
		["peer_bearing", "pheromone", {"bearing_rad": 1.0}, {}],
		["eye", "compound_eye", 0.0, {"source": "none"}],
	]
	for row: Array in cases:
		var msg: Dictionary = Msg.sense(String(row[1]), String(row[0]), 1, row[2], row[3])
		var routed: String = ch.route_sense(msg)
		check(ch.readout().levels == before and not ch._fed.has(true),
			"%s Sense does not move or feed a line" % String(row[0]))
		if row[0] == "peer_bearing" or row[0] == "eye":
			check(routed == "", "%s absent or bearing Sense is rejected" % String(row[0]))
	check(ch.fly_brain._eye_frame == null, "source none is never an eye frame")
	ch.bus_tick(1000, 0.016)
	control.bus_tick(1000, 0.016)
	check(ch.readout().levels == control.readout().levels and ch.lines() == control.lines(),
		"five add-on readings leave all six levels and the figure unchanged after a tick")
	quit(1 if failed else 0)
