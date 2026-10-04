extends SceneTree
const Cases = preload("res://tests/brain/heading_cases.gd")
func _initialize() -> void:
	var start: int = Time.get_ticks_msec()
	var ok: bool = Cases.run(0, 1)
	print("HEADING_RUNTIME_MS=", Time.get_ticks_msec() - start)
	quit(0 if ok else 1)
