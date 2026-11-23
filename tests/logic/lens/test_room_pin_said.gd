extends SceneTree
## (b190, A22: "Pinned this spot" was said while ARCore refused the pin) a pin is said once the
## room holds it; a refused pin says so.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Teach = preload("res://scripts/integration/model/teach.gd")
const ArRoom = preload("res://scripts/logic/lens/ar_room.gd")
const MockAr = preload("res://tests/logic/lens/mock_ar.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class RefusingAr extends "res://tests/logic/lens/mock_ar.gd":
	signal ar_state(state: String, why: String)
	func place_anchor() -> String:
		ar_state.emit("fault", "place: null")
		return "zz"


func said(m: Object) -> Array:
	return (m.stream_view() as Array).map(func(d): return String(d.get("text", "")))


func _initialize() -> void:
	for refuse in [false, true]:
		var m = ScreenModel.new()
		m.update({"time_ms": 1000}, 1000)
		var mock: Object = RefusingAr.new() if refuse else MockAr.new()
		var r: Object = ArRoom.new(mock)
		m.set_meta("ar_room", r)
		m.set_meta("anchor_feed", r)
		Teach._run_room(m, "try", 1000)
		var c: Dictionary = {}
		m.update({"time_ms": 1500}, 1500)
		Teach._room_cell(m, c)
		var lines: Array = said(m)
		if refuse:
			check(not lines.any(func(t): return t.begins_with("Pinned")) and lines.any(func(t): return t.begins_with("I could not pin")),
				"a refused pin is not said as pinned (%s)" % str(lines.slice(-2)))
		else:
			check(lines.any(func(t): return t.begins_with("Pinned this spot (1")), "a held pin is said with its count (%s)" % str(lines.slice(-2)))
	quit(1 if failed else 0)
