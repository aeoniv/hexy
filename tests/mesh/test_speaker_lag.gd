extends SceneTree

const SpeakerLagScript = preload("res://scripts/logic/mesh/speaker_lag.gd")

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
	var follower = SpeakerLagScript.new(246)
	var starter_lag = 203
	var res = follower.correction_for(starter_lag)
	
	_check(res["corrected"] == true, "it corrected the start")
	_check(res["ms"] == -43, "the second starts 43 ms early")
	
	var unknown_self = SpeakerLagScript.new()
	var res2 = unknown_self.correction_for(203)
	_check(res2["corrected"] == false, "unknown self lag means not corrected")
	_check(res2["ms"] == 0, "shift is 0")
	_check(String(res2["reason"]).find("unknown") != -1, "and says so")
	
	var res3 = follower.correction_for(null)
	_check(res3["corrected"] == false, "unknown starter lag means not corrected")
	_check(res3["ms"] == 0, "shift is 0")
	_check(String(res3["reason"]).find("unknown") != -1, "and says so")
	
	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)
