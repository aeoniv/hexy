extends SceneTree
## (b194, b193 phones: a round's request arrived 40-100 s late over BLE) the routine bio beat is
## thinned on the phone (BLE only), and a meeting's request logs its travel time.
const Wmn = preload("res://scripts/logic/mesh/wmn.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	check(Wmn.BIO_PERIOD_BLE_MS >= 8 * Wmn.BIO_PERIOD_MS, "over BLE the bio beat is at least 8 times thinner")
	var w = Wmn.new()
	check(w.bio_period_ms == (Wmn.BIO_PERIOD_BLE_MS if OS.get_name() == "Android" else Wmn.BIO_PERIOD_MS), "the phone uses the BLE period, the desktop the original")
	var src: String = FileAccess.get_file_as_string("res://scripts/logic/mesh/wmn.gd")
	check(src.contains("_bio_next_ms = now + bio_period_ms"), "the beat is scheduled by the period in use")
	var tg: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(tg.contains("travel_ms="), "a meeting's request logs its travel time on the room clock")
	if w is Node:
		w.free()
	quit(1 if failed else 0)
