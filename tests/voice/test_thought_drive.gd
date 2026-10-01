extends SceneTree

## Headless gating checks for ThoughtDrive: busy, card, typing, rest,
## startle, rate limit, and daily-before-thought priority.

var failures: int = 0
var calls: Array[String] = []
var daily_ok: bool = false
var thought_ok: bool = true


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _daily() -> bool:
	calls.append("daily")
	return daily_ok


func _thought() -> bool:
	calls.append("thought")
	return thought_ok


func _drive() -> ThoughtDrive:
	var d := ThoughtDrive.new()
	d.register("daily", _daily)
	d.register("thought", _thought)
	d.register("bogus", _thought)  # outside the bounded registry: ignored
	return d


func _open() -> Dictionary:
	return {"qwen_busy": false, "card_showing": false, "typing": false,
		"screen_on": true, "mood": "steady", "stillness": 0.2, "startled": false}


func _blocked_by(key: String, value: Variant, reason: String) -> void:
	var d := _drive()
	calls.clear()
	var f := _open()
	f[key] = value
	check(d.step(1000, f) == "" and calls.is_empty() and d.last_block == reason,
		"%s=%s blocks (%s)" % [key, str(value), reason])


func _initialize() -> void:
	print("\n--- TEST THOUGHT DRIVE ---")
	_blocked_by("qwen_busy", true, "busy")
	_blocked_by("card_showing", true, "card")
	_blocked_by("typing", true, "typing")
	_blocked_by("startled", true, "startle")
	_blocked_by("screen_on", false, "rest")
	_blocked_by("mood", "sluggish", "rest")

	# Long stillness = resting; brief stillness is not.
	var d := _drive()
	calls.clear()
	var f := _open()
	f["stillness"] = 1.0
	d.blocked(0, f)
	check(d.step(60000, f) == "thought", "brief stillness does not block")
	d = _drive()
	d.blocked(0, f)
	calls.clear()
	check(d.step(ThoughtDrive.REST_STILL_MS + 1, f) == "" and d.last_block == "rest",
		"stillness held 10 min blocks (rest)")

	# Open gates: thought fires, then the 20-min rate limit holds.
	d = _drive()
	calls.clear()
	check(d.step(1000, _open()) == "thought", "open gates -> thought")
	check(calls == ["daily", "thought"], "daily tried before thought")
	calls.clear()
	check(d.step(1000 + ThoughtDrive.MIN_GAP_MS - 1, _open()) == "" and d.last_block == "rate",
		"rate limit holds < 20 min")
	check(calls.is_empty(), "no action under rate limit")
	check(d.step(1000 + ThoughtDrive.MIN_GAP_MS, _open()) == "thought", "fires again at 20 min")

	# Daily line shares the limit and wins priority.
	daily_ok = true
	d = _drive()
	calls.clear()
	check(d.step(5000, _open()) == "daily" and calls == ["daily"], "daily spoke, thought skipped")
	check(d.step(6000, _open()) == "" and d.last_block == "rate", "daily stamps shared rate limit")

	# Rejected ask does not stamp the limit.
	daily_ok = false
	thought_ok = false
	d = _drive()
	check(d.step(1000, _open()) == "" and d.last_block == "silent", "rejected ask stays silent")
	thought_ok = true
	check(d.step(2000, _open()) == "thought", "rejected ask did not consume the limit")

	print("\n%s (%d failures)" % ["ALL PASS" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)
