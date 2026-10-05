extends SceneTree

const DeckScript = preload("res://scripts/logic/mesh/deck.gd")

var _fails := 0
var _checks := 0

func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)

func _initialize() -> void:
	var instant = 10000
	var length = 60000
	
	# three phones answer the same start for one instant
	var p1 = DeckScript.placement(9000, instant, length, 0.0)
	var p2 = DeckScript.placement(9000, instant, length, 0.0)
	var p3 = DeckScript.placement(9000, instant, length, 0.0)
	
	_check(p1["action"] == "wait" and p1["wait_ms"] == 1000, "phone 1 waits 1000ms")
	_check(p2["action"] == "wait" and p2["wait_ms"] == 1000, "phone 2 waits 1000ms")
	_check(p3["action"] == "wait" and p3["wait_ms"] == 1000, "phone 3 waits 1000ms")
	
	# late joiner's seek lands where the others are
	var late = DeckScript.placement(11000, instant, length, 0.0)
	_check(late["action"] == "seek" and late["seek_ms"] == 1000, "late joiner seeks 1000ms")
	_check(DeckScript.placement(12000, instant, length, 0.0)["action"] == "refuse", "cue beyond 1500ms refused")
	
	# after 3 minutes of a stated drift the bend keeps them inside the stated error
	var drift_ppm = 30.0
	var bend = DeckScript.placement(10000, instant, length, drift_ppm)
	_check(bend["rate"] > 1.000029 and bend["rate"] < 1.000031, "rate is bended for 30ppm")
	
	# pause and resume flip at one instant 500 ms out
	var flip = DeckScript.pause_flip_ms(5000)
	_check(flip == 5500, "flip is 500ms out")

	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)
