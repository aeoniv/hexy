extends SceneTree
## (b192, b191 A22: every re-range failed "late 46152 ms" growing to 112 s) a meeting whose start
## is already past is planned again from the room time now, never started late.
const Together = preload("res://scripts/integration/together.gd")
const AirRound = preload("res://scripts/logic/mesh/air_round.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var t: int = 1_000_000
	check(not Together.meet_stale(float(t + 100), t), "a meeting planned at once is not stale")
	check(not Together.meet_stale(float(t + AirRound.LEAD_MS + AirRound.LATE_MS - 1), t), "within the start's slack it still runs")
	check(Together.meet_stale(float(t + 46152 + AirRound.LEAD_MS), t), "46 s after its instant it is planned again")
	check(not Together.meet_stale(-1.0, t), "no room clock: not judged")
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(src.contains("_meet_send(peer, \"replan (start past)\")"), "the smaller id sends a fresh instant")
	quit(1 if failed else 0)
