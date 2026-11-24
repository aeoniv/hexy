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
	check(src.contains("_meet_request(peer, \"replan (start past)\")"), "the smaller id sends a fresh instant")
	# (b197, b196 duo) the instant goes out only when the sender can plan it at once
	check(not Together.meet_can_send(true, false), "an own round still running holds the instant")
	check(not Together.meet_can_send(false, true), "an act running holds the instant")
	check(Together.meet_can_send(false, false), "a free phone sends it")
	check(src.contains("_meet_request(peer, \"asked again\")"), "asked again waits for the own round too")
	_duo()
	quit(1 if failed else 0)


## The b196 log, replayed: the sender (smaller id) busy with a round when asked. Before b197 it
## sent at once, the receiver planned alone, and the two never met; now both plan one instant.
func _duo() -> void:
	var sender_busy_until: int = 9000
	var receiver_busy_until: int = 0
	var lead: int = AirRound.LEAD_MS
	var sent_at: int = -1
	var sender_plan: int = -1
	var receiver_plan: int = -1
	for now in range(0, 40000, 500):
		var asked: bool = now == 1000
		if sent_at < 0 and now >= 1000 and Together.meet_can_send(now < sender_busy_until, false):
			sent_at = now
			sender_plan = now + lead
		if sent_at >= 0 and receiver_plan < 0 and now >= sent_at and now >= receiver_busy_until 				and not Together.meet_stale(float(now), sent_at):
			receiver_plan = sent_at + lead
		if asked:
			check(sent_at < 0, "asked while its own round runs, the sender waits")
	check(sender_plan > 0 and sender_plan == receiver_plan, "both phones plan the one instant (%d, %d)" % [sender_plan, receiver_plan])
