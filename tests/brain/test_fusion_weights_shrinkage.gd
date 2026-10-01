extends SceneTree

## P3: Fusion.sensor_weights few-shot shrinkage toward uniform (§3), and
## Fusion.reject_line's shrink toward the YES-only line with little
## background vs. more background.

const Fusion := preload("res://scripts/logic/brain/learning/fusion.gd")

var _failures := 0


func _initialize() -> void:
	_test_reject_line_zero_background_is_yes_only()
	_test_reject_line_shrinks_toward_midpoint_as_background_grows()
	_test_sensor_weights_uniform_at_one_exemplar()
	_test_sensor_weights_favor_separating_sensor_with_enough_data()
	quit(0 if _failures == 0 else 1)


func _test_reject_line_zero_background_is_yes_only() -> void:
	var line := Fusion.reject_line(7.17, INF, 0, 1.5)
	_check(is_equal_approx(float(line["reject_distance"]), 1.5 * 7.17),
		"zero background: reject line equals MARGIN * max_loo exactly")
	_check(float(line["shrink"]) == 0.0, "zero background: shrink is zero")


func _test_reject_line_shrinks_toward_midpoint_as_background_grows() -> void:
	var max_loo := 7.17
	var nearest_no := 10.3
	var margin := 1.5
	var one := Fusion.reject_line(max_loo, nearest_no, 1, margin)
	var many := Fusion.reject_line(max_loo, nearest_no, 8, margin)
	var yes_line := margin * max_loo
	var midpoint := (max_loo + nearest_no) * 0.5
	_check(float(one["shrink"]) < float(many["shrink"]),
		"more background exemplars shrink further toward the midpoint")
	_check(absf(float(many["reject_distance"]) - midpoint) < absf(float(one["reject_distance"]) - midpoint),
		"more background pulls the reject line closer to the YES/NO midpoint")
	_check(float(one["reject_distance"]) < yes_line and float(many["reject_distance"]) < yes_line,
		"a lower nearest_no than the yes-only line always pulls the reject line down")


func _test_sensor_weights_uniform_at_one_exemplar() -> void:
	var per_sensor := {
		"light": {"d": 1.0, "bg_median": 5.0, "bg_mad": 1.0, "ex_loo_median": 1.0},
		"mic": {"d": 1.0, "bg_median": 5.0, "bg_mad": 1.0, "ex_loo_median": 1.0},
	}
	var weights := Fusion.sensor_weights(per_sensor, 1, 0)
	_check(is_equal_approx(float(weights["light"]), 0.5) and is_equal_approx(float(weights["mic"]), 0.5),
		"below fusion minimums, weights are uniform (1/S each)")


func _test_sensor_weights_favor_separating_sensor_with_enough_data() -> void:
	var per_sensor := {
		"light": {"d": 1.0, "bg_median": 10.0, "bg_mad": 1.0, "ex_loo_median": 1.0},
		"mic": {"d": 1.0, "bg_median": 1.2, "bg_mad": 1.0, "ex_loo_median": 1.0},
	}
	var weights := Fusion.sensor_weights(per_sensor, 6, 8)
	var total := float(weights["light"]) + float(weights["mic"])
	_check(is_equal_approx(total, 1.0), "weights normalize to 1.0")
	_check(float(weights["light"]) > float(weights["mic"]),
		"the sensor with better YES/NO separation gets more weight once fusion is enabled")
	_check(float(weights["mic"]) >= 0.05, "no sensor weight drops below the floor")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
