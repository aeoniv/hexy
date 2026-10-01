extends SceneTree

## v3 sensor source adapters (scripts/core/watcher/sources/*_source.gd):
## missing sentinels, units/normalization, consent gating, and
## fixture -> live_eligible=false via a fixture-provenance observation.
## All windows built here must validate against WatcherContractsV3.
##
## Also covers confirmed review defects (docs/plans/claude-live-learning-result.md
## review-fixes section): real sentinel-adjacent values are usable (1), the
## sentinel/startup_default distinction is explicit per-sample (1), magnetic
## field_uT is the newest-by-time sample even out of order (7), motion with
## no gravity is unverified_zero (8), battery level_delta_per_h uses a
## trailing 10-min window and sample_count excludes sentinels everywhere (9),
## and consent/availability is an enum producing permission_denied /
## sensor_absent / stale_sample (10).

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST WATCHER SOURCES V3 ---")
	_test_light()
	_test_proximity()
	_test_battery()
	_test_motion()
	_test_magnetic()
	_test_fixture_twins_on_disk()
	print("\nFailures: %d" % failures)
	if failures == 0:
		print("--- ALL WATCHER SOURCES V3 TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- WATCHER SOURCES V3 TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_light() -> void:
	print("\n[ light ]")
	var missing := WatcherLightSource.window("o1", "s1", "cap1", 1.0, 1.0, [], "granted")
	check(missing["missing"] == true and missing["status_reason"] == "no_sample_yet",
		"no samples at all -> missing, no_sample_yet")
	check(WatcherContractsV3.validate("observation", missing, WatcherLightSource.DIM) == "",
		"the empty light window validates")

	var sentinel := WatcherLightSource.window("o2", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "lux": -1.0}, {"t": 0.9, "lux": 250.0, "startup_default": true}], "granted")
	check(sentinel["missing"] == true and sentinel["status_reason"] == "sentinel",
		"only sentinel(-1)/flagged-startup-default(250) samples -> missing, sentinel")

	# defect 1: a REAL 250 lux reading (no startup_default flag) is usable,
	# not dropped by value-equality with the cached default.
	var real_250 := WatcherLightSource.window("o2b", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.9, "lux": 250.0}], "granted")
	check(real_250["missing"] == false, "defect 1: a real 250 lux sample (no startup_default flag) is usable")
	check(WatcherContractsV3.validate("observation", real_250, WatcherLightSource.DIM) == "",
		"a real 250-lux light window validates")

	var real := WatcherLightSource.window("o3", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "lux": 99.0}, {"t": 0.9, "lux": 0.0}], "granted")
	check(real["missing"] == false, "a real (incl. physical-zero) lux sample is usable")
	check(WatcherContractsV3.validate("observation", real, WatcherLightSource.DIM) == "",
		"a real light window validates")
	check(abs(float(real["features"][2]) - log(1.0 + 99.0) / log(10.0)) < 1e-5,
		"log_lux_max matches log10(1+lux) pre-transform")

	var no_consent := WatcherLightSource.window("o4", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "lux": 99.0}], "permission_denied")
	check(no_consent["missing"] == true and no_consent["status_reason"] == "permission_denied",
		"defect 10: BODY permission denied -> missing, permission_denied")

	var no_sensor := WatcherLightSource.window("o4b", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "lux": 99.0}], "sensor_absent")
	check(no_sensor["missing"] == true and no_sensor["status_reason"] == "sensor_absent",
		"defect 10: sensor_absent enum value -> missing, sensor_absent")

	var stale := WatcherLightSource.window("o4c", "s1", "cap1", 100.0, 100.0,
		[{"t": 1.0, "lux": 99.0}], "granted", WatcherLightSource.DEFAULT_MAX_OBS_AGE_S)
	check(stale["missing"] == true and stale["status_reason"] == "stale_sample",
		"defect 10: last_sample_age_s > max_obs_age_s -> missing, stale_sample")

	var fixture := WatcherLightSource.window("o5", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "lux": 99.0}], "permission_denied", WatcherLightSource.DEFAULT_MAX_OBS_AGE_S, true)
	check(fixture["source"] == "light_fixture" and fixture["provenance"] == "fixture",
		"the fixture twin never consults consent and reports provenance=fixture")
	check(WatcherContractsV3.validate("observation", fixture, WatcherLightSource.DIM) == "",
		"the fixture light window validates")


func _test_proximity() -> void:
	print("\n[ proximity ]")
	var sentinel := WatcherProximitySource.window("o1", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "distance_cm": -1.0}, {"t": 0.9, "distance_cm": 5.0, "startup_default": true}],
		"granted", 5.0)
	check(sentinel["missing"] == true and sentinel["status_reason"] == "sentinel",
		"sentinel(-1)/flagged-startup-default(5cm) -> missing")

	# defect 1: a REAL 5 cm proximity reading is a usable window.
	var real_5cm := WatcherProximitySource.window("o1b", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.9, "distance_cm": 5.0}], "granted", 5.0)
	check(real_5cm["missing"] == false, "defect 1: a real 5cm proximity sample is usable")

	var real := WatcherProximitySource.window("o2", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "distance_cm": 0.0}, {"t": 0.9, "distance_cm": 4.0}], "granted", 5.0)
	check(real["missing"] == false, "a real reading (incl. physical-zero distance) is usable")
	check(WatcherContractsV3.validate("observation", real, WatcherProximitySource.DIM) == "",
		"a real proximity window validates")
	check(float(real["features"][0]) == 1.0, "both real samples were near -> near_fraction 1.0")
	check(abs(float(real["features"][1]) - 4.0 / 5.0) < 1e-5, "distance_norm_last uses the last sample")

	var no_sensor := WatcherProximitySource.window("o3", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "distance_cm": 4.0}], "sensor_absent", 5.0)
	check(no_sensor["missing"] == true and no_sensor["status_reason"] == "sensor_absent",
		"defect 10: sensor_absent -> missing, sensor_absent")

	var stale := WatcherProximitySource.window("o4", "s1", "cap1", 100.0, 100.0,
		[{"t": 1.0, "distance_cm": 4.0}], "granted", 5.0, WatcherProximitySource.DEFAULT_MAX_OBS_AGE_S)
	check(stale["missing"] == true and stale["status_reason"] == "stale_sample",
		"defect 10: stale proximity sample -> missing, stale_sample")


func _test_battery() -> void:
	print("\n[ battery ]")
	var sentinel := WatcherBatterySource.window("o1", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "level_pct": -1.0}, {"t": 0.9, "level_pct": 100.0, "startup_default": true}])
	check(sentinel["missing"] == true and sentinel["status_reason"] == "sentinel",
		"sentinel(-1)/flagged-startup-default(100%) -> missing")

	# defect 1: a REAL 100% battery reading is a usable window.
	var real_100 := WatcherBatterySource.window("o1b", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.9, "level_pct": 100.0}])
	check(real_100["missing"] == false, "defect 1: a real 100% battery sample is usable")

	var one_poll := WatcherBatterySource.window("o2", "s1", "cap1", 1.0, 1.0,
		[{"t": 1.0, "level_pct": 42.0, "plugged": false}])
	check(one_poll["missing"] == false, "a single real poll is usable")
	check(float(one_poll["features"][2]) == 0.0, "delta_per_h stays 0 until a second poll exists")
	check(WatcherContractsV3.validate("observation", one_poll, WatcherBatterySource.DIM) == "",
		"a single-poll battery window validates")

	# defect 9: level_delta_per_h is computed only over the trailing 10-minute
	# (600s) window. A 10-point rise over exactly 600s -> 0.6/h.
	var two_polls := WatcherBatterySource.window("o3", "s1", "cap1", 601.0, 601.0,
		[{"t": 1.0, "level_pct": 40.0, "plugged": true}, {"t": 601.0, "level_pct": 50.0, "plugged": true}])
	check(abs(float(two_polls["features"][2]) - 0.6) < 1e-4,
		"a 10-point rise over exactly 600s -> level_delta_per_h ~= 0.6")
	check(float(two_polls["features"][1]) == 1.0, "plugged reflects the last sample")

	# defect 9: level_delta_per_h only over the trailing 10-minute window; a
	# poll from >10 min ago must not distort the delta even though it still
	# counts toward sample_count.
	var trailing := WatcherBatterySource.window("o4", "s1", "cap1", 3600.0, 3600.0, [
		{"t": 0.0, "level_pct": 10.0, "plugged": false},
		{"t": 3000.0, "level_pct": 40.0, "plugged": false},
		{"t": 3600.0, "level_pct": 50.0, "plugged": false},
	])
	check(int(trailing["sample_count"]) == 3, "defect 9: sample_count still counts every real poll")
	check(abs(float(trailing["features"][2]) - 0.6) < 1e-4,
		"defect 9: delta_per_h uses only the trailing 600s window (3000s..3600s: 40->50%, not the 0s sample)")

	var stale := WatcherBatterySource.window("o5", "s1", "cap1", 10000.0, 10000.0,
		[{"t": 1.0, "level_pct": 42.0, "plugged": false}], false, WatcherBatterySource.DEFAULT_MAX_OBS_AGE_S)
	check(stale["missing"] == true and stale["status_reason"] == "stale_sample",
		"defect 10: a stale battery poll -> missing, stale_sample")


func _test_motion() -> void:
	print("\n[ motion ]")
	var all_zero := WatcherMotionSource.window("o1", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "accel": Vector3.ZERO, "gravity": Vector3.ZERO, "gyro": Vector3.ZERO}], "granted")
	check(all_zero["missing"] == true and all_zero["status_reason"] == "unverified_zero",
		"an exact-zero accelerometer vector is unverified_zero, not a still phone")
	check(WatcherContractsV3.validate("observation", all_zero, WatcherMotionSource.DIM) == "",
		"the unverified_zero motion window validates")

	# defect 8: non-zero accel but zero gravity must also be unverified_zero
	# (no gravity reading means the platform never resolved orientation).
	var no_gravity := WatcherMotionSource.window("o1b", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "accel": Vector3(0, 9.8, 0.5), "gravity": Vector3.ZERO, "gyro": Vector3(0.1, 0, 0)}],
		"granted")
	check(no_gravity["missing"] == true and no_gravity["status_reason"] == "unverified_zero",
		"defect 8: motion with no gravity reading is unverified_zero, not usable")

	var real := WatcherMotionSource.window("o2", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "accel": Vector3(0, 9.8, 0.5), "gravity": Vector3(0, 9.8, 0),
			"gyro": Vector3(0.1, 0.0, 0.0)}], "granted")
	check(real["missing"] == false, "a real motion sample is usable")
	check(WatcherContractsV3.validate("observation", real, WatcherMotionSource.DIM) == "",
		"a real motion window validates")
	check(abs(float(real["features"][0]) - 0.5) < 1e-4, "lin_acc_rms subtracts gravity from accel")

	var stale := WatcherMotionSource.window("o3", "s1", "cap1", 100.0, 100.0,
		[{"t": 1.0, "accel": Vector3(0, 9.8, 0.5), "gravity": Vector3(0, 9.8, 0), "gyro": Vector3.ZERO}],
		"granted", false, WatcherMotionSource.DEFAULT_MAX_OBS_AGE_S)
	check(stale["missing"] == true and stale["status_reason"] == "stale_sample",
		"defect 10: a stale motion sample -> missing, stale_sample")

	var no_sensor := WatcherMotionSource.window("o4", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "accel": Vector3(0, 9.8, 0.5), "gravity": Vector3(0, 9.8, 0), "gyro": Vector3.ZERO}],
		"sensor_absent")
	check(no_sensor["missing"] == true and no_sensor["status_reason"] == "sensor_absent",
		"defect 10: sensor_absent -> missing, sensor_absent")


func _test_magnetic() -> void:
	print("\n[ magnetic ]")
	var zero := WatcherMagneticSource.window("o1", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "mag": Vector3.ZERO}], "granted")
	check(zero["missing"] == true and zero["status_reason"] == "unverified_zero",
		"an exact-zero magnetometer vector is unverified_zero")

	var real := WatcherMagneticSource.window("o2", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "mag": Vector3(10.0, 0.0, 0.0)}, {"t": 0.9, "mag": Vector3(20.0, 0.0, 0.0)}], "granted")
	check(real["missing"] == false, "a real magnetic sample is usable")
	check(WatcherContractsV3.validate("observation", real, WatcherMagneticSource.DIM) == "",
		"a real magnetic window validates")
	var sin_v: float = real["features"][2]
	var cos_v: float = real["features"][3]
	check(abs(sin_v * sin_v + cos_v * cos_v - 1.0) < 1e-4, "heading is a unit sin/cos pair, never raw degrees")
	check(abs(float(real["features"][0]) - 20.0) < 1e-4,
		"field_uT is the newest-by-time (t=0.9) sample's magnitude")

	# defect 7: samples arrive OUT OF ORDER (newest first in the array).
	# field_uT must still come from the newest by *time*, not array order.
	var unsorted := WatcherMagneticSource.window("o2b", "s1", "cap1", 1.0, 1.0, [
		{"t": 0.9, "mag": Vector3(20.0, 0.0, 0.0)},
		{"t": 0.5, "mag": Vector3(10.0, 0.0, 0.0)},
	], "granted")
	check(abs(float(unsorted["features"][0]) - 20.0) < 1e-4,
		"defect 7: field_uT is newest-by-time even when samples arrive out of order")
	check(int(unsorted["sample_count"]) == 2, "defect 7: sample_count unaffected by input order")

	var fixture := WatcherMagneticSource.window("o3", "s1", "cap1", 1.0, 1.0,
		[{"t": 0.5, "mag": Vector3(10.0, 0.0, 0.0)}], "permission_denied", true)
	check(fixture["source"] == "magnetic_fixture" and fixture["provenance"] == "fixture",
		"the fixture twin reports source=magnetic_fixture, provenance=fixture")

	var stale := WatcherMagneticSource.window("o4", "s1", "cap1", 100.0, 100.0,
		[{"t": 1.0, "mag": Vector3(10.0, 0.0, 0.0)}], "granted", false, WatcherMagneticSource.DEFAULT_MAX_OBS_AGE_S)
	check(stale["missing"] == true and stale["status_reason"] == "stale_sample",
		"defect 10: a stale magnetic sample -> missing, stale_sample")


func _load_fixture(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	var d: Dictionary = JSON.parse_string(f.get_as_text())
	f.close()
	return d


func _test_fixture_twins_on_disk() -> void:
	print("\n[ fixture twin skills on disk ]")
	for name in ["proximity", "battery", "motion", "magnetic"]:
		var path := "res://tests/senses/fixtures/watcher/v3/skill_%s_fixture_r1.json" % name
		var skill := _load_fixture(path)
		check(WatcherContractsV3.validate("skill", skill) == "", "%s fixture skill validates" % name)
		check(skill["live_eligible"] == false, "%s fixture skill is never live_eligible" % name)
		check(String(skill["source"]).ends_with("_fixture"), "%s fixture skill uses the _fixture source" % name)
