extends SceneTree
const M := preload("res://scripts/creature/mascot.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	check(M.select({}) == "idle", "nothing: idle")
	check(M.select({"turn": "thinking", "chat_open": true, "find": true}) == "thinking", "a thinking turn wins")
	check(M.select({"turn": "speaking"}) == "thinking", "speaking reads as thinking")
	check(M.select({"find": true, "chat_open": true}) == "finding", "find before listening")
	check(M.select({"chat_open": true, "friend": true}) == "listening", "chat open: listening")
	check(M.select({"turn": "listening"}) == "listening", "listening turn")
	check(M.select({"friend": true, "night": true}) == "friend", "friend before resting")
	check(M.select({"idle_s": 61.0}) == "resting" and M.select({"night": true}) == "resting", "idle a minute or night: resting")
	check(M.select({"idle_s": 59.0}) == "idle", "under a minute: idle")
	var fr: Dictionary = M.friend_of([{"d": 3}, {"d": 1, "wedge": 1}])
	check(bool(fr.near) and is_equal_approx(float(fr.bearing), PI / 3.0), "in-tune peer near, bearing from its wedge")
	check(not bool(M.friend_of([{"d": 2}]).near) and not bool(M.friend_of(null).near), "no in-tune peer")
	check(M.lid(1.0) == 1.0 and M.lid(3.2 - M.BLINK_S * 0.5) < 0.01, "blink: open, shut at the first edge (3.2 s)")
	check(M.lid(3.2 + 4.7 - 0.08) < 0.01 and M.lid(3.2 + 1.0) == 1.0, "second blink 4.7 s later")
	var total: float = 0.0
	for b: float in M.BLINKS:
		total += b
	check(M.lid(total + 1.0) == M.lid(1.0) and M.lid(10.0) == M.lid(10.0), "deterministic, repeating")
	var blinks: int = 0
	var was: bool = true
	for i in range(int(total * 100.0)):
		var open: bool = M.lid(float(i) / 100.0) > 0.5
		if was and not open: blinks += 1
		was = open
	check(blinks == M.BLINKS.size(), "one blink per interval, every 3..6 s (%d)" % blinks)
	check(M.drag_clamp(Vector2(10000, -10000), 400.0) == Vector2(M.DRAG_YAW, -M.DRAG_PITCH), "drag clamped")
	check(absf(M.drag_clamp(Vector2(50, 0), 400.0).x - 0.2) < 0.001, "small drag follows the finger")
	var m = M.new()
	m.drag(Vector2(400, 0), 400.0)
	for i in range(60): m.step(1.0 / 60.0)
	check(absf(m.yaw - M.DRAG_YAW) < 0.01, "drag turns the body to the clamp")
	m.release()
	for i in range(60): m.step(1.0 / 60.0)
	check(absf(m.yaw) < 0.01, "release eases back")
	m.set_state("resting")
	m.step(1.0 / 60.0)
	check(m.lid_cap > 0.9, "one frame never snaps")
	for i in range(30): m.step(1.0 / 60.0)
	check(m.lid_cap < 0.5, "0.5 s: resting eyes half closed")
	m.tap()
	var peak: float = 0.0
	for i in range(30):
		m.step(1.0 / 60.0)
		peak = maxf(peak, m.bounce)
	check(peak > 0.05 and m.eye_scale > 1.05, "tap: bounce and wide eyes")
	check(m.proof(1.0).begins_with("mascot state=resting gaze="), "proof line")
	quit(1 if failures else 0)
