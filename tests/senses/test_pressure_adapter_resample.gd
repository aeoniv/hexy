extends SceneTree

## P8: pressure adapter (Android type 6), `continuous` family resampling rules.

const PressureAdapter := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")

var _failures := 0


func _init() -> void:
	_test_manifest()
	_test_no_sample_yet()
	_test_linear_interpolation()
	_test_anti_alias_mean_pool()
	_test_extrapolation_forbidden()
	_test_gap_voids_window()
	_test_bad_samples()
	quit(1 if _failures > 0 else 0)


func _test_manifest() -> void:
	var channels := PressureAdapter.channel_manifest(5.0)
	_check(channels.size() == 1, "manifest declares one pressure channel")
	var channel: Dictionary = channels[0]
	_check(String(channel["channel_id"]) == "pressure.hpa", "channel id is pressure.hpa")
	_check(int(channel["android_sensor_type"]) == 6, "channel is Android type 6")
	_check(String(channel["family"]) == "continuous", "channel family is continuous")
	_check(String(channel["unit"]) == "hPa", "channel unit is hectopascal")
	_check(String(channel["sensor_input_id"]) == "sensor.pressure",
		"channel points at the catalog pressure row")
	var serialized := JSON.stringify(channels).to_lower()
	_check(not serialized.contains("altitude") and not serialized.contains("sea_level"),
		"no altitude or sea-level reference is derived")


func _test_no_sample_yet() -> void:
	var window: Dictionary = PressureAdapter.build_window([], {"rate_hz": 5.0, "samples": 10})
	_check(String(window["status"]) == "rejected", "no callback yet rejects the window")
	_check(String(window["status_reason"]) == "no_sample_yet",
		"no callback yet reports no_sample_yet")
	_check((window["tensor"] as PackedFloat32Array).is_empty(),
		"rejected window carries no tensor")


func _test_linear_interpolation() -> void:
	# "Lift up" ramp: 1013 hPa falling 0.1 hPa/s, native 10 Hz onto a 5 Hz grid.
	var samples: Array = []
	for i in 41:
		var t := float(i) * 0.1
		samples.append(_sample(t, 1013.0 - 0.1 * t))
	var window: Dictionary = PressureAdapter.build_window(samples,
		{"rate_hz": 5.0, "samples": 11, "native_rate_hz": 10.0})
	_check(String(window["status"]) == "ok", "well-formed pressure stream builds a window")
	_check(not bool(window["anti_aliased"]), "native 10 Hz onto a 5 Hz grid is not pooled")
	var tensor: PackedFloat32Array = window["tensor"]
	_check(tensor.size() == 11, "tensor is [C=1, T=11]")
	# grid_start = 4.0 - 2.0 = 2.0 s
	var ok := true
	for t in 11:
		var expected := 1013.0 - 0.1 * (2.0 + float(t) * 0.2)
		ok = ok and absf(tensor[t] - expected) < 1e-3
	_check(ok, "linear interpolation reproduces the pressure ramp on the fixed grid")
	_check(absf(float(window["rate_hz"]) - 5.0) < 1e-9 and int(window["samples"]) == 11,
		"window records its grid rate and sample count")


func _test_anti_alias_mean_pool() -> void:
	var samples: Array = []
	for i in 201:
		var t := float(i) * 0.02
		var ripple := 0.5 if i % 2 == 0 else -0.5
		samples.append(_sample(t, 1000.0 + ripple))
	var pooled: Dictionary = PressureAdapter.build_window(samples,
		{"rate_hz": 5.0, "samples": 11, "native_rate_hz": 50.0})
	_check(bool(pooled["anti_aliased"]), "native rate above 2x the grid enables mean pooling")
	var tensor: PackedFloat32Array = pooled["tensor"]
	var worst := 0.0
	for t in range(1, 10):
		worst = maxf(worst, absf(tensor[t] - 1000.0))
	_check(worst < 0.05, "mean pooling averages the ripple away")


func _test_extrapolation_forbidden() -> void:
	var samples: Array = []
	for i in 5:
		samples.append(_sample(float(i) * 0.1, 1000.0))
	var window: Dictionary = PressureAdapter.build_window(samples,
		{"rate_hz": 5.0, "samples": 11})
	_check(String(window["status"]) == "rejected", "a too-short observation is refused")
	_check(String(window["status_reason"]) == "observed_span_too_short",
		"refusal names the short span, never pads by extrapolation")


func _test_gap_voids_window() -> void:
	var samples: Array = []
	for i in 11:
		samples.append(_sample(float(i) * 0.2, 1000.0))
	for i in 11:
		samples.append(_sample(5.0 + float(i) * 0.2, 1000.0))
	var voided: Dictionary = PressureAdapter.build_window(samples,
		{"rate_hz": 5.0, "samples": 21, "max_gap_s": 1.0})
	_check(String(voided["status"]) == "rejected", "a gap inside the grid voids the window")
	_check(String(voided["status_reason"]) == "gap_exceeds_max_gap_s",
		"voided window names the gap")
	var tolerant: Dictionary = PressureAdapter.build_window(samples,
		{"rate_hz": 5.0, "samples": 21, "max_gap_s": 4.0})
	_check(String(tolerant["status"]) == "ok", "the same gap under max_gap_s is accepted")


func _test_bad_samples() -> void:
	var arity: Dictionary = PressureAdapter.build_window(
		[{"sensor_timestamp_ns": "0", "values": [1000.0, 2.0]},
		{"sensor_timestamp_ns": "200000000", "values": [1000.0, 2.0]}],
		{"rate_hz": 5.0, "samples": 2})
	_check(String(arity["status_reason"]) == "invalid_channel_arity",
		"a multi-value callback is refused, never truncated silently")
	var bad: Dictionary = PressureAdapter.build_window(
		[_sample(0.0, INF), _sample(0.5, 1000.0)], {"rate_hz": 5.0, "samples": 2})
	_check(String(bad["status_reason"]) == "non_finite_sample", "a non-finite value is refused")


func _sample(seconds: float, value: float) -> Dictionary:
	return {"sensor_timestamp_ns": str(int(round(seconds * 1_000_000_000.0))), "values": [value]}


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
