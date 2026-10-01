extends MainLoop

## PORT SPLIT PART (s2 voice) of tests/test_device_profile.gd: the three
## chat_lane checks. They need the voice's RAM thresholds (ModelStore), which
## senses may not load; the shell hands ModelStore in as
## DeviceProfile.model_store (scripts/integration/hand_ins.gd), so this part
## calls HandIns.wire() first (TEST EDIT: one added line, the hand-in). The
## resolve calls and checks are the frozen ones, unchanged. Same harness as
## the frozen file.

const DeviceProfileScript := preload("res://scripts/logic/senses/device_profile.gd")
const HandIns := preload("res://scripts/integration/hand_ins.gd")

var passes := 0
var failures := 0

const GIB := 1024 * 1024 * 1024


func check(condition: bool, msg: String) -> void:
	if condition:
		passes += 1
		print("  PASS: %s" % msg)
	else:
		failures += 1
		printerr("  FAIL: %s" % msg)


func _process(_delta: float) -> bool:
	print("HEXY_TEST: Running Device Profile Test Suite (chat_lane part)...")
	OS.unset_environment("HEXY_DEVICE")
	HandIns.wire()

	_test_fold4_unfolded()
	_test_a22()
	_test_unknown_generic()

	print("\n=== DEVICE PROFILE TEST RESULTS ===")
	print("Passed: %d, Failed: %d" % [passes, failures])
	if failures == 0:
		print("=== ALL PASS === (Device Profile Verified)")
	return true


func _test_fold4_unfolded() -> void:
	print("\n• Fold 4 unfolded 1812x2176 + 12 GiB...")
	var r := DeviceProfileScript.resolve(int(12.0 * GIB), Vector2i(1812, 2176), "Android")
	check(r["chat_lane"] == "high", "chat_lane is high (got %s)" % r["chat_lane"])


func _test_a22() -> void:
	print("\n• Galaxy A22 720x1600 + 3.5 GiB...")
	var r := DeviceProfileScript.resolve(int(3.5 * GIB), Vector2i(720, 1600), "Android")
	check(r["chat_lane"] == "floor", "chat_lane is floor (got %s)" % r["chat_lane"])


func _test_unknown_generic() -> void:
	print("\n• Unknown device 1080x2400 + 6 GiB...")
	var r := DeviceProfileScript.resolve(int(6.0 * GIB), Vector2i(1080, 2400), "Android")
	check(r["chat_lane"] == "mid", "chat_lane is mid (got %s)" % r["chat_lane"])
