extends SceneTree

## P2: `robust_state_v1` scorer — robust stats, LOO reject distance, the fixed
## acceptance policy (confidence >= 0.8, margin >= 0.2) and explicit
## "ambiguous" output when two labels are too close to separate.

const Scorer := preload("res://scripts/logic/brain/learning/scorers/robust_state_v1.gd")

var _failures := 0


func _window(channel_values: Array, samples: int) -> Dictionary:
	var channels: Array = []
	var tensor := PackedFloat32Array()
	for c in channel_values.size():
		channels.append({
			"version": "hexy/channel-manifest/1", "channel_id": "ch%d" % c,
			"sensor_input_id": "sensor.test", "android_sensor_type": null,
			"family": "on_change", "axis": "", "unit": "ratio",
			"native_rate_hz": 0.0, "norm_hint": "robust_zscore",
			"invariance": [], "age_channel": false,
		})
		var value: float = float(channel_values[c])
		for t in samples:
			tensor.append(value + (0.001 if t % 2 == 0 else -0.001))
	var ages := PackedFloat32Array()
	ages.resize(samples)
	return {
		"version": "hexy/skill-window/1", "channels": channels, "samples": samples,
		"rate_hz": 5.0, "layout": "CT", "dtype": "float32", "tensor": tensor,
		"status": "valid", "status_reason": "", "age_s": ages,
	}


func _initialize() -> void:
	_test_robust_stats()
	_test_summarize()
	_test_fit_and_recognize()
	_test_ambiguous()
	_test_rejection()
	_test_policy_constants()
	_test_error_paths()

	if _failures == 0:
		print("ALL PASS test_robust_state_scorer")
		quit(0)
	else:
		printerr("FAILURES: %d" % _failures)
		quit(1)


func _test_robust_stats() -> void:
	_check(is_equal_approx(Scorer.median([3.0, 1.0, 2.0]), 2.0), "median of an odd set")
	_check(is_equal_approx(Scorer.median([1.0, 2.0, 3.0, 4.0]), 2.5), "median of an even set")
	_check(is_equal_approx(Scorer.median([]), 0.0), "median of an empty set is 0")
	_check(is_equal_approx(Scorer.mad([1.0, 1.0, 1.0]), 0.0), "MAD of a constant set is 0")
	_check(is_equal_approx(Scorer.mad([1.0, 2.0, 3.0, 100.0]), 1.0),
		"MAD ignores a single wild outlier")


func _test_summarize() -> void:
	var window := _window([0.2, 0.9], 8)
	var summary := Scorer.summarize_window(window)
	_check(bool(summary["ok"]), "a valid window summarizes")
	_check(absf(float((summary["median"] as Array)[0]) - 0.2) < 1e-3
		and absf(float((summary["median"] as Array)[1]) - 0.9) < 1e-3,
		"per-channel medians recover each channel's level")

	var rejected := _window([0.2], 8)
	rejected["status"] = "rejected"
	rejected["status_reason"] = "stale_sample"
	var rejected_summary := Scorer.summarize_window(rejected)
	_check(not bool(rejected_summary["ok"])
		and String(rejected_summary["error"]) == "stale_sample",
		"a rejected window carries its reason out of summarize")

	var malformed := _window([0.2], 8)
	malformed["samples"] = 7
	_check(String(Scorer.summarize_window(malformed)["error"]) == "malformed_window",
		"a tensor whose size does not equal C*T is malformed")


func _test_fit_and_recognize() -> void:
	var model := Scorer.fit({
		"pocket": [_window([0.05, 0.10], 10), _window([0.06, 0.12], 10),
			_window([0.04, 0.09], 10)],
		"table": [_window([0.95, 0.90], 10), _window([0.92, 0.88], 10),
			_window([0.97, 0.93], 10)],
	})
	_check(bool(model["ok"]) and int(model["channels"]) == 2, "a two-label state model fits")
	var labels: Dictionary = model["labels"]
	_check(float((labels["pocket"] as Dictionary)["max_loo"]) > 0.0,
		"leave-one-out distances are computed from exemplars only")
	_check(float((labels["pocket"] as Dictionary)["reject_distance"])
		>= float((labels["pocket"] as Dictionary)["max_loo"]),
		"reject_distance = margin x max_loo admits the exemplars themselves")

	var near_pocket := Scorer.score(model, _window([0.05, 0.11], 10))
	_check(String(near_pocket["label"]) == "pocket", "a pocket-like window scores as pocket")
	_check(String(near_pocket["verdict"]) == Scorer.VERDICT_RECOGNIZED,
		"a clean match is recognized")
	_check(bool(near_pocket["accepted"]), "a recognized match passes the acceptance policy")
	_check(float(near_pocket["confidence"]) >= Scorer.ACCEPT_CONFIDENCE
		and float(near_pocket["margin"]) >= Scorer.ACCEPT_MARGIN,
		"an accepted match meets confidence >= 0.8 and margin >= 0.2")
	_check((near_pocket["contributions"] as Array).size() == 2,
		"per-channel distance contributions are retained for diagnostics")

	var near_table := Scorer.score(model, _window([0.94, 0.91], 10))
	_check(String(near_table["label"]) == "table" and bool(near_table["accepted"]),
		"a table-like window scores as table")


func _test_ambiguous() -> void:
	var model := Scorer.fit({
		"a": [_window([0.30], 10), _window([0.32], 10), _window([0.28], 10)],
		"b": [_window([0.70], 10), _window([0.72], 10), _window([0.68], 10)],
	})
	# Exactly between the two labels: the distances differ by well under 10%.
	var between := Scorer.score(model, _window([0.50], 10))
	_check(String(between["verdict"]) == Scorer.VERDICT_AMBIGUOUS,
		"a window midway between two labels is explicitly ambiguous")
	_check((between["ambiguous_labels"] as Array).size() == 2,
		"both competing labels are named so the UI can show the confusion")
	_check(not bool(between["accepted"]), "an ambiguous verdict is never accepted")
	_check(float(between["margin"]) < Scorer.ACCEPT_MARGIN,
		"an ambiguous window's margin is below the fixed 0.2 bound")


func _test_rejection() -> void:
	var model := Scorer.fit({
		"pocket": [_window([0.05], 10), _window([0.06], 10), _window([0.04], 10)],
	})
	var far := Scorer.score(model, _window([50.0], 10))
	_check(String(far["verdict"]) == Scorer.VERDICT_REJECTED,
		"a window far outside reject_distance is rejected")
	_check(not bool(far["accepted"]), "a rejected verdict is never accepted")
	_check(float(far["distance"]) > float(far["reject_distance"]),
		"rejection is decided by D > reject_distance")

	var single := Scorer.score(model, _window([0.055], 10))
	_check(String(single["verdict"]) == Scorer.VERDICT_RECOGNIZED,
		"a single-label model can still recognize its own state")


func _test_policy_constants() -> void:
	_check(is_equal_approx(Scorer.ACCEPT_CONFIDENCE, 0.8), "acceptance confidence is fixed at 0.8")
	_check(is_equal_approx(Scorer.ACCEPT_MARGIN, 0.2), "acceptance margin is fixed at 0.2")
	_check(Scorer.ENGINE == "robust_state_v1" and Scorer.KIND == "state",
		"the scorer declares engine robust_state_v1 for kind state")
	_check(not Scorer.accepts({"ok": true, "verdict": "recognized",
		"confidence": 0.79, "margin": 0.9}), "confidence below 0.8 is not accepted")
	_check(not Scorer.accepts({"ok": true, "verdict": "recognized",
		"confidence": 0.99, "margin": 0.19}), "margin below 0.2 is not accepted")


func _test_error_paths() -> void:
	_check(not bool(Scorer.fit({})["ok"]), "fitting with no exemplars fails")
	_check(String(Scorer.fit({"a": []})["error"]).begins_with("empty_label"),
		"a label with no exemplars fails the fit")
	var mixed := Scorer.fit({"a": [_window([0.1], 4), _window([0.1, 0.2], 4)]})
	_check(String(mixed["error"]) == "channel_count_mismatch",
		"exemplars with different channel counts are refused")

	var model := Scorer.fit({"a": [_window([0.1], 4), _window([0.12], 4)]})
	var wrong_dims := Scorer.score(model, _window([0.1, 0.2], 4))
	_check(String(wrong_dims["verdict"]) == Scorer.VERDICT_ERROR
		and String(wrong_dims["error"]) == "channel_count_mismatch",
		"scoring a window with the wrong channel count errors instead of guessing")

	var voided := _window([0.1], 4)
	voided["status"] = "rejected"
	voided["status_reason"] = "no_sample_yet"
	var voided_result := Scorer.score(model, voided)
	_check(String(voided_result["verdict"]) == Scorer.VERDICT_ERROR
		and String(voided_result["error"]) == "no_sample_yet",
		"a voided window never produces a verdict")
	_check(not bool(Scorer.accepts(voided_result)), "a voided window is never accepted")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
