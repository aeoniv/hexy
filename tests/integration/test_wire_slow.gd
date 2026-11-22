extends SceneTree
## (b186, A22 fps: the ring's 'wire' ~100 ms, 'after_step' ~80 ms) the slow reads run once a
## WIRE_SLOW_MS, an act clears them so the next tick reads them fresh.
const Actions = preload("res://scripts/integration/actions.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	check(Actions.WIRE_SLOW_MS >= 500, "the slow reads wait at least half a second")
	check(Actions.slow_due(-1000000, 0) and not Actions.slow_due(0, 400) and Actions.slow_due(0, Actions.WIRE_SLOW_MS),
		"due on the first tick, not again within WIRE_SLOW_MS, due after it")
	check(Actions.slow_due(5000, 100), "a clock that went back reads fresh")
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/actions.gd").replace(char(13), "")
	check(src.contains("func act(id: String, args: Dictionary = {}) -> Dictionary:\n\t_wire_slow.clear()"), "an act clears the slow reads")
	quit(1 if failed else 0)
