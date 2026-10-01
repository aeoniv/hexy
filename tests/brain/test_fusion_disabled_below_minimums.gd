extends SceneTree

## P3 §4 D5: fusion stays disabled (uniform weights) until
## n_exemplars >= 3 AND n_background >= 5.

const Fusion := preload("res://scripts/logic/brain/learning/fusion.gd")

var _failures := 0


func _initialize() -> void:
	_test_minimums_table()
	_test_disabled_gives_uniform_weights_even_with_skewed_stats()
	quit(0 if _failures == 0 else 1)


func _test_minimums_table() -> void:
	_check(not Fusion.fusion_enabled(0, 0), "0 exemplars / 0 background: disabled")
	_check(not Fusion.fusion_enabled(2, 10), "2 exemplars (below minimum): disabled regardless of background")
	_check(not Fusion.fusion_enabled(3, 4), "3 exemplars but only 4 background (below minimum): disabled")
	_check(Fusion.fusion_enabled(3, 5), "3 exemplars and 5 background: enabled (exactly at minimums)")
	_check(Fusion.fusion_enabled(10, 20), "well above minimums: enabled")


func _test_disabled_gives_uniform_weights_even_with_skewed_stats() -> void:
	var per_sensor := {
		"light": {"d": 1.0, "bg_median": 100.0, "bg_mad": 0.01, "ex_loo_median": 1.0},
		"mic": {"d": 1.0, "bg_median": 1.01, "bg_mad": 0.01, "ex_loo_median": 1.0},
	}
	var weights := Fusion.sensor_weights(per_sensor, 2, 20)
	_check(is_equal_approx(float(weights["light"]), 0.5) and is_equal_approx(float(weights["mic"]), 0.5),
		"below the exemplar minimum, weights stay uniform even when separation stats are extreme")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
