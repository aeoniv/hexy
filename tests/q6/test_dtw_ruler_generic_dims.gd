extends SceneTree

## Proves the dtw_ruler primitives (the oracle ruler, N12 §1) (build_metric,
## fit_normalization_for_metric, normalize_window, dtw_distance) are generic
## over [C,T] shape and are not hardcoded to motion's [9,100]. All data here
## is synthetic fixture data.

const DtwRuler := preload("res://scripts/logic/q6/dtw_ruler.gd")

var _failures := 0


func _wave(channels: int, samples: int, phase: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(channels * samples)
	for c in channels:
		for t in samples:
			out[c * samples + t] = sin(float(t) * 0.4 + phase + float(c) * 0.2)
	return out


func _flat(channels: int, samples: int, value: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(channels * samples)
	for i in out.size():
		out[i] = value
	return out


func _run_for_shape(channels: int, samples: int) -> void:
	var metric := DtwRuler.build_metric(DtwRuler.METRIC_DEFAULT, channels, samples,
		{"channels": [], "schema_id": "fixture.generic.v1"})
	_check(int(metric.get("band", 0)) > 0, "build_metric[%d,%d] yields a positive DTW band" % [channels, samples])

	var a := _wave(channels, samples, 0.0)
	var b := _wave(channels, samples, 0.1)
	var c := _flat(channels, samples, 5.0)
	var norm := DtwRuler.fit_normalization_for_metric([a, b, c], metric)
	_check((norm["mean"] as PackedFloat32Array).size() == channels
		and (norm["std"] as PackedFloat32Array).size() == channels,
		"fit_normalization_for_metric[%d,%d] returns per-channel mean/std" % [channels, samples])

	var na := DtwRuler.normalize_window(a, norm["mean"], norm["std"], channels, samples)
	var nb := DtwRuler.normalize_window(b, norm["mean"], norm["std"], channels, samples)
	var nc := DtwRuler.normalize_window(c, norm["mean"], norm["std"], channels, samples)
	_check(na.size() == channels * samples, "normalize_window[%d,%d] preserves length" % [channels, samples])

	var band := int(metric["band"])
	var d_similar := DtwRuler.dtw_distance(na, nb, channels, samples, band)
	var d_different := DtwRuler.dtw_distance(na, nc, channels, samples, band)
	_check(is_finite(d_similar) and d_similar >= 0.0,
		"dtw_distance[%d,%d] is finite and non-negative for similar windows" % [channels, samples])
	_check(d_similar < d_different,
		"dtw_distance[%d,%d] ranks a close phase-shifted wave nearer than an unrelated flat window" % [channels, samples])

	var d_self := DtwRuler.dtw_distance(na, na, channels, samples, band)
	_check(absf(d_self) < 1e-4, "dtw_distance[%d,%d] of a window against itself is ~0" % [channels, samples])


func _initialize() -> void:
	# Motion's own shape, for a baseline, plus shapes nothing in this repo
	# otherwise exercises through SkillLesson: single-channel light (C=1),
	# two-channel light+age, and an arbitrary wider sensor grid.
	_run_for_shape(9, 100)
	_run_for_shape(1, 40)
	_run_for_shape(2, 40)
	_run_for_shape(5, 17)
	_test_different_shapes_are_independent()
	quit(0 if _failures == 0 else 1)


func _test_different_shapes_are_independent() -> void:
	var metric_1x40 := DtwRuler.build_metric(DtwRuler.METRIC_DEFAULT, 1, 40, {})
	var metric_2x40 := DtwRuler.build_metric(DtwRuler.METRIC_DEFAULT, 2, 40, {})
	_check(int(metric_1x40.get("channels", -1)) == 1 and int(metric_2x40.get("channels", -2)) == 2,
		"build_metric records the channel count it was given, not a fixed constant")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
