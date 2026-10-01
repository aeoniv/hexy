extends SceneTree

## P11: a dropout on EITHER motion stream inside the grid voids the window.

const MotionAdapter := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")

var _failures := 0


func _init() -> void:
	var clean := _stream(0.0, 3.0)
	var gap_accel := _stream(0.0, 1.0) + _stream(1.6, 3.0)
	var gap_gyro := _stream(0.0, 2.0) + _stream(2.5, 3.0)
	var config := {"rate_hz": 32.0, "samples": 64, "max_gap_s": 0.25}

	var ok: Dictionary = MotionAdapter.build_window(clean, clean, config)
	_check(String(ok["status"]) == "ok", "clean streams build")

	var a: Dictionary = MotionAdapter.build_window(gap_accel, clean, config)
	_check(String(a["status"]) == "rejected" and String(a["status_reason"]) == "gap_exceeds_max_gap_s",
		"accel gap inside the grid voids the window")
	var g: Dictionary = MotionAdapter.build_window(clean, gap_gyro, config)
	_check(String(g["status"]) == "rejected" and String(g["status_reason"]) == "gap_exceeds_max_gap_s",
		"gyro gap inside the grid voids the window")
	_check((g["tensor"] as PackedFloat32Array).is_empty(), "voided window carries no tensor")

	# Same gap, but before the grid (grid = last 2 s of a 5 s stream): ignored.
	var early := _stream(0.0, 1.0) + _stream(1.6, 5.0)
	var e: Dictionary = MotionAdapter.build_window(early, _stream(0.0, 5.0), config)
	_check(String(e["status"]) == "ok", "a gap outside the selected grid does not void it")

	# Tolerance raised above the gap: accepted.
	var loose: Dictionary = MotionAdapter.build_window(gap_accel, clean,
		{"rate_hz": 32.0, "samples": 64, "max_gap_s": 1.0})
	_check(String(loose["status"]) == "ok", "the same gap under max_gap_s is accepted")
	quit(1 if _failures > 0 else 0)


func _stream(from_s: float, to_s: float) -> Array:
	var out: Array = []
	var n := int(round((to_s - from_s) * 50.0))
	for i in n + 1:
		var t := from_s + float(i) / 50.0
		out.append({"sensor_timestamp_ns": str(int(round(t * 1e9))), "values": [1.0, 2.0, 3.0]})
	return out


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
