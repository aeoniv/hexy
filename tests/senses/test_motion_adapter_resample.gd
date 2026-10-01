extends SceneTree

## P11: motion adapter (accel type 1 + gyro type 4) -> [6, T] on one grid.

const MotionAdapter := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")

var _failures := 0


func _init() -> void:
	_test_manifest()
	_test_no_sample_yet()
	_test_ramp_interpolation()
	_test_mean_pool()
	_test_grid_inside_both_streams()
	_test_arity_and_values()
	quit(1 if _failures > 0 else 0)


func _test_manifest() -> void:
	var channels := MotionAdapter.channel_manifest(50.0, 50.0)
	_check(channels.size() == 6, "manifest declares six channels")
	var ids: Array = []
	for entry in channels:
		ids.append(String((entry as Dictionary)["channel_id"]))
	_check(ids == ["accel.x", "accel.y", "accel.z", "gyro.x", "gyro.y", "gyro.z"],
		"accel first, then gyro")
	_check(int((channels[0] as Dictionary)["android_sensor_type"]) == 1, "accel is type 1")
	_check(int((channels[3] as Dictionary)["android_sensor_type"]) == 4, "gyro is type 4")
	_check(String((channels[0] as Dictionary)["unit"]) == "m_s2", "accel unit m/s^2")
	_check(String((channels[5] as Dictionary)["unit"]) == "rad_s", "gyro unit rad/s")
	_check(MotionAdapter.DEFAULT_RATE_HZ == 32.0 and MotionAdapter.DEFAULT_SAMPLES == 64,
		"defaults are the 1a grid: 32 Hz, T=64")
	var serialized := JSON.stringify(channels).to_lower()
	_check(not serialized.contains("heading") and not serialized.contains("gravity"),
		"no heading or gravity channel is exposed")


func _test_no_sample_yet() -> void:
	var w: Dictionary = MotionAdapter.build_window([], [], {"rate_hz": 32.0, "samples": 8})
	_check(String(w["status"]) == "rejected" and String(w["status_reason"]) == "no_sample_yet",
		"no accel callback yet -> no_sample_yet")
	var w2: Dictionary = MotionAdapter.build_window(_ramp(0.0, 1.0, 50.0), [],
		{"rate_hz": 32.0, "samples": 8})
	_check(String(w2["status_reason"]) == "no_sample_yet", "no gyro callback yet -> no_sample_yet")
	_check((w2["tensor"] as PackedFloat32Array).is_empty(), "rejected window has no tensor")


func _test_ramp_interpolation() -> void:
	# 50 Hz native onto a 32 Hz grid: 50 < 64 -> interpolation, not pooling.
	var accel := _ramp(0.0, 3.0, 50.0)
	var gyro := _ramp(0.0, 3.0, 50.0, 10.0)
	var w: Dictionary = MotionAdapter.build_window(accel, gyro,
		{"rate_hz": 32.0, "samples": 64, "accel_rate_hz": 50.0, "gyro_rate_hz": 50.0})
	_check(String(w["status"]) == "ok", "3 s of 50 Hz accel+gyro builds a [6,64] window")
	_check(not bool(w["anti_aliased"]), "50 Hz onto 32 Hz is interpolated (native <= 2x grid)")
	var tensor: PackedFloat32Array = w["tensor"]
	_check(tensor.size() == 6 * 64, "tensor is [6,64] CT")
	var start := float(w["grid_start_s"])
	var ok := true
	for t in 64:
		var when := start + float(t) / 32.0
		ok = ok and absf(tensor[t] - when) < 1e-4
		ok = ok and absf(tensor[64 + t] - 2.0 * when) < 1e-4
		ok = ok and absf(tensor[3 * 64 + t] - (when + 10.0)) < 1e-4
	_check(ok, "ramp reproduced on the grid for accel and gyro rows")


func _test_mean_pool() -> void:
	# Pooling engages only when the native rate exceeds 2x the grid. At
	# 200 Hz (6 native samples per 32 Hz bin) an alternation must vanish
	# instead of aliasing through.
	var accel: Array = []
	var gyro: Array = []
	for i in 601:
		var t := float(i) * 0.005
		var ripple := 5.0 if i % 2 == 0 else -5.0
		accel.append(_sample(t, [9.8 + ripple, ripple, 0.0]))
		gyro.append(_sample(t, [ripple, 0.0, 1.0]))
	var w: Dictionary = MotionAdapter.build_window(accel, gyro,
		{"rate_hz": 32.0, "samples": 64, "accel_rate_hz": 200.0, "gyro_rate_hz": 200.0})
	_check(String(w["status"]) == "ok", "200 Hz stream builds")
	_check(bool(w["anti_aliased"]), "native above 2x grid enables mean pooling")
	var tensor: PackedFloat32Array = w["tensor"]
	var worst := 0.0
	for t in range(1, 63):
		worst = maxf(worst, absf(tensor[t] - 9.8))
		worst = maxf(worst, absf(tensor[3 * 64 + t]))
	_check(worst < 1.0, "pooling averages the alternation away on both streams")


func _test_grid_inside_both_streams() -> void:
	# Gyro stops 0.5 s before accel: grid must end at the gyro last stamp.
	var accel := _ramp(0.0, 3.0, 50.0)
	var gyro := _ramp(0.0, 2.5, 50.0)
	var w: Dictionary = MotionAdapter.build_window(accel, gyro, {"rate_hz": 32.0, "samples": 64})
	_check(String(w["status"]) == "ok", "unequal stream ends still build")
	_check(absf(float(w["grid_end_s"]) - 2.5) < 1e-6, "grid ends at the earlier last stamp")
	# Gyro starts late: grid_start would precede its first stamp -> refused.
	var late := _ramp(1.5, 3.0, 50.0)
	var w2: Dictionary = MotionAdapter.build_window(accel, late, {"rate_hz": 32.0, "samples": 64})
	_check(String(w2["status_reason"]) == "observed_span_too_short",
		"a stream that starts after grid_start is refused, never extrapolated")
	var short := _ramp(0.0, 1.0, 50.0)
	var w3: Dictionary = MotionAdapter.build_window(short, short, {"rate_hz": 32.0, "samples": 64})
	_check(String(w3["status_reason"]) == "observed_span_too_short",
		"1 s observed cannot fill a 2 s grid")


func _test_arity_and_values() -> void:
	var two := [_sample(0.0, [1.0, 2.0]), _sample(0.1, [1.0, 2.0])]
	var ok3 := _ramp(0.0, 1.0, 50.0)
	var r1: Dictionary = MotionAdapter.build_window(two, ok3, {"samples": 4})
	_check(String(r1["status_reason"]) == "invalid_channel_arity", "two-axis accel refused")
	var nan_g := [_sample(0.0, [1.0, NAN, 1.0]), _sample(0.5, [1.0, 1.0, 1.0])]
	var r2: Dictionary = MotionAdapter.build_window(ok3, nan_g, {"samples": 4})
	_check(String(r2["status_reason"]) == "non_finite_sample", "NaN gyro refused")
	var back := [_sample(0.0, [1.0, 1.0, 1.0]), _sample(0.5, [1.0, 1.0, 1.0]),
		_sample(0.4, [1.0, 1.0, 1.0])]
	var r3: Dictionary = MotionAdapter.build_window(back, back, {"samples": 3})
	_check(String(r3["status"]) == "rejected", "non-monotonic stamps refused")


func _ramp(from_s: float, to_s: float, rate_hz: float, offset: float = 0.0) -> Array:
	var out: Array = []
	var n := int(round((to_s - from_s) * rate_hz))
	for i in n + 1:
		var t := from_s + float(i) / rate_hz
		out.append(_sample(t, [t + offset, 2.0 * t + offset, -t + offset]))
	return out


func _sample(seconds: float, values: Array) -> Dictionary:
	return {"sensor_timestamp_ns": str(int(round(seconds * 1_000_000_000.0))), "values": values}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
