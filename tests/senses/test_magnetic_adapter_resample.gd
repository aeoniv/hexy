extends SceneTree

## P7: magnetic adapter (Android type 2), `continuous` family resampling rules.

const MagneticAdapter := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")

var _failures := 0


func _init() -> void:
	_test_manifest()
	_test_no_sample_yet()
	_test_linear_interpolation()
	_test_anti_alias_mean_pool()
	_test_extrapolation_forbidden()
	_test_gap_voids_window()
	_test_invalid_arity_and_values()
	quit(1 if _failures > 0 else 0)


func _test_manifest() -> void:
	var channels := MagneticAdapter.channel_manifest(50.0)
	_check(channels.size() == 3, "manifest declares three magnetometer channels")
	var ids: Array = []
	for entry in channels:
		var channel: Dictionary = entry
		ids.append(String(channel["channel_id"]))
		_check(int(channel["android_sensor_type"]) == 2, "channel is Android type 2")
		_check(String(channel["family"]) == "continuous", "channel family is continuous")
		_check(String(channel["unit"]) == "uT", "channel unit is microtesla")
		_check(String(channel["sensor_input_id"]) == "sensor.magnetic_field",
			"channel points at the catalog magnetometer row")
	_check(ids == ["mag.x", "mag.y", "mag.z"], "channel ids are mag.x/y/z")
	# Absolute direction is never exposed: a disturbed field is a pattern.
	var serialized := JSON.stringify(channels).to_lower()
	_check(not serialized.contains("heading") and not serialized.contains("azimuth")
			and not serialized.contains("bearing") and not serialized.contains("north"),
		"manifest exposes no heading, azimuth, bearing or north field")


func _test_no_sample_yet() -> void:
	var window: Dictionary = MagneticAdapter.build_window([], {"rate_hz": 10.0, "samples": 8})
	_check(String(window["status"]) == "rejected", "no callback yet rejects the window")
	_check(String(window["status_reason"]) == "no_sample_yet",
		"no callback yet reports no_sample_yet")
	_check((window["tensor"] as PackedFloat32Array).is_empty(),
		"rejected window carries no tensor")
	_check(String(window["version"]) == "hexy/skill-window/1", "window version is skill-window/1")


func _test_linear_interpolation() -> void:
	# 20 Hz native ramp, 10 Hz grid: exactly at the interpolation regime
	# (native <= 2 x grid means no pooling), so grid values must land on the
	# straight line between the bracketing callbacks.
	var samples: Array = []
	for i in 41:
		var t := float(i) * 0.05
		samples.append(_sample(t, [t, 2.0 * t, -t]))
	var window: Dictionary = MagneticAdapter.build_window(samples,
		{"rate_hz": 10.0, "samples": 11, "native_rate_hz": 20.0})
	_check(String(window["status"]) == "ok", "well-formed continuous stream builds a window")
	_check(not bool(window["anti_aliased"]), "native 20 Hz onto a 10 Hz grid is not pooled")
	var tensor: PackedFloat32Array = window["tensor"]
	_check(tensor.size() == 33, "tensor is [C=3, T=11] in CT layout")
	# grid_start = last_ts - span = 2.0 - 1.0 = 1.0
	var ok := true
	for t in 11:
		var expected := 1.0 + float(t) * 0.1
		ok = ok and absf(tensor[t] - expected) < 1e-5
		ok = ok and absf(tensor[11 + t] - 2.0 * expected) < 1e-5
		ok = ok and absf(tensor[22 + t] + expected) < 1e-5
	_check(ok, "linear interpolation reproduces the ramp on the fixed grid")


func _test_anti_alias_mean_pool() -> void:
	# 100 Hz native with a +/-10 uT alternation on a 10 Hz grid (native > 2x
	# grid): mean pooling must cancel the alternation instead of aliasing it.
	var samples: Array = []
	for i in 201:
		var t := float(i) * 0.01
		var ripple := 10.0 if i % 2 == 0 else -10.0
		samples.append(_sample(t, [30.0 + ripple, ripple, -ripple]))
	var config := {"rate_hz": 10.0, "samples": 11, "native_rate_hz": 100.0}
	var pooled: Dictionary = MagneticAdapter.build_window(samples, config)
	_check(String(pooled["status"]) == "ok", "high-rate stream builds a window")
	_check(bool(pooled["anti_aliased"]), "native rate above 2x the grid enables mean pooling")
	var tensor: PackedFloat32Array = pooled["tensor"]
	var worst := 0.0
	for t in range(1, 10):
		worst = maxf(worst, absf(tensor[t] - 30.0))
		worst = maxf(worst, absf(tensor[11 + t]))
	_check(worst < 1.0, "mean pooling averages the alternating ripple away")
	var raw: Dictionary = MagneticAdapter.build_window(samples,
		{"rate_hz": 10.0, "samples": 11, "native_rate_hz": 10.0})
	var raw_tensor: PackedFloat32Array = raw["tensor"]
	var aliased := 0.0
	for t in range(1, 10):
		aliased = maxf(aliased, absf(raw_tensor[t] - 30.0))
	_check(aliased > 5.0, "without pooling the same stream aliases the ripple through")


func _test_extrapolation_forbidden() -> void:
	# Observed interval 0.4 s, requested grid span 1.0 s.
	var samples: Array = []
	for i in 9:
		samples.append(_sample(float(i) * 0.05, [1.0, 2.0, 3.0]))
	var window: Dictionary = MagneticAdapter.build_window(samples,
		{"rate_hz": 10.0, "samples": 11})
	_check(String(window["status"]) == "rejected", "a too-short observation is refused")
	_check(String(window["status_reason"]) == "observed_span_too_short",
		"refusal names the short span, never pads by extrapolation")
	var single: Dictionary = MagneticAdapter.build_window([_sample(0.0, [1.0, 1.0, 1.0])],
		{"rate_hz": 10.0, "samples": 4})
	_check(String(single["status"]) == "rejected", "a single callback cannot form a window")


func _test_gap_voids_window() -> void:
	var samples: Array = []
	for i in 21:
		samples.append(_sample(float(i) * 0.05, [5.0, 5.0, 5.0]))
	# Drop the stream for 0.6 s, then resume.
	for i in 21:
		samples.append(_sample(1.6 + float(i) * 0.05, [5.0, 5.0, 5.0]))
	var voided: Dictionary = MagneticAdapter.build_window(samples,
		{"rate_hz": 10.0, "samples": 21, "max_gap_s": 0.3})
	_check(String(voided["status"]) == "rejected", "a gap inside the grid voids the window")
	_check(String(voided["status_reason"]) == "gap_exceeds_max_gap_s",
		"voided window names the gap")
	var tolerant: Dictionary = MagneticAdapter.build_window(samples,
		{"rate_hz": 10.0, "samples": 21, "max_gap_s": 1.0})
	_check(String(tolerant["status"]) == "ok", "the same gap under max_gap_s is accepted")


func _test_invalid_arity_and_values() -> void:
	var short_axes: Array = [_sample(0.0, [1.0, 2.0]), _sample(0.1, [1.0, 2.0])]
	var arity: Dictionary = MagneticAdapter.build_window(short_axes,
		{"rate_hz": 10.0, "samples": 2})
	_check(String(arity["status_reason"]) == "invalid_channel_arity",
		"a two-axis callback is refused, never zero-filled")
	var nan_values: Array = [_sample(0.0, [1.0, 2.0, NAN]), _sample(0.5, [1.0, 2.0, 3.0])]
	var bad: Dictionary = MagneticAdapter.build_window(nan_values, {"rate_hz": 10.0, "samples": 2})
	_check(String(bad["status_reason"]) == "non_finite_sample", "a non-finite value is refused")
	var backwards: Array = [_sample(0.0, [1.0, 1.0, 1.0]), _sample(0.5, [1.0, 1.0, 1.0]),
		_sample(0.4, [1.0, 1.0, 1.0])]
	var out_of_order: Dictionary = MagneticAdapter.build_window(backwards,
		{"rate_hz": 10.0, "samples": 3})
	_check(String(out_of_order["status"]) == "rejected", "non-monotonic timestamps are refused")


func _sample(seconds: float, values: Array) -> Dictionary:
	return {"sensor_timestamp_ns": str(int(round(seconds * 1_000_000_000.0))), "values": values}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
