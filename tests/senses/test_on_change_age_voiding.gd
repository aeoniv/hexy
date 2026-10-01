extends SceneTree

## P2: `on_change` adapter rules (universal skill contract §1) for the
## proximity (type 8) and battery adapters — zero-order hold, per-grid-sample
## `age_s`, `max_obs_age_s` voiding the whole window, sentinels never being
## samples, and no backwards extrapolation.

const Prox := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Batt := preload("res://scripts/logic/senses/learning/adapters/battery_adapter.gd")

var _failures := 0


func _initialize() -> void:
	_test_proximity_hold_and_age()
	_test_proximity_sentinels()
	_test_proximity_voiding()
	_test_proximity_consent()
	_test_battery_hold()
	_test_battery_sentinel()
	_test_battery_voiding()
	_test_manifests()

	if _failures == 0:
		print("ALL PASS test_on_change_age_voiding")
		quit(0)
	else:
		printerr("FAILURES: %d" % _failures)
		quit(1)


# --- proximity ---------------------------------------------------------------

func _test_proximity_hold_and_age() -> void:
	# Callbacks at t = 0 (5 cm) and t = 2 (0 cm) on a 1 Hz, 4-sample grid.
	var window := Prox.build_window([
		{"t": 0.0, "distance_cm": 5.0},
		{"t": 2.0, "distance_cm": 0.0},
	], 0.0, 4, 1.0)
	_check(String(window["status"]) == "valid", "a held proximity window is valid")
	_check(String(window["version"]) == "hexy/skill-window/1"
		and String(window["layout"]) == "CT" and String(window["dtype"]) == "float32",
		"the window carries the skill-window/1 schema fields")
	var tensor: PackedFloat32Array = window["tensor"]
	_check(tensor.size() == 4 and int(window["samples"]) == 4,
		"the tensor is C*T for a single channel")
	_check(absf(tensor[0] - 1.0) < 1e-5 and absf(tensor[1] - 1.0) < 1e-5,
		"zero-order hold carries 5 cm / max_range = 1.0 forward")
	_check(absf(tensor[2]) < 1e-5 and absf(tensor[3]) < 1e-5,
		"the second callback replaces the held value from its own timestamp on")
	var ages: PackedFloat32Array = window["age_s"]
	_check(ages.size() == 4, "every grid sample carries an age_s")
	_check(absf(ages[0]) < 1e-5 and absf(ages[1] - 1.0) < 1e-5
		and absf(ages[2]) < 1e-5 and absf(ages[3] - 1.0) < 1e-5,
		"age_s counts the hold time since the last real callback")

	var normalised := Prox.build_window([{"t": 0.0, "distance_cm": 2.5}], 0.0, 2, 1.0,
		{"max_range": 10.0})
	_check(absf((normalised["tensor"] as PackedFloat32Array)[0] - 0.25) < 1e-5,
		"centimetres are normalised by max_range")


func _test_proximity_sentinels() -> void:
	var sentinel_only := Prox.build_window([{"t": 0.0, "distance_cm": -1.0}], 0.0, 2, 1.0)
	_check(String(sentinel_only["status"]) == "rejected"
		and String(sentinel_only["status_reason"]) == "no_sample_yet",
		"the -1 proximity sentinel is never a usable sample")

	var cached_only := Prox.build_window([
		{"t": 0.0, "distance_cm": 5.0, "startup_default": true},
	], 0.0, 2, 1.0)
	_check(String(cached_only["status"]) == "rejected"
		and String(cached_only["status_reason"]) == "no_sample_yet",
		"the cached startup default of 5 cm is never a usable sample")

	var real_five := Prox.build_window([{"t": 0.0, "distance_cm": 5.0}], 0.0, 2, 1.0)
	_check(String(real_five["status"]) == "valid",
		"a real 5 cm reading is a usable sample, unlike the cached default")

	_check(not Prox.is_real_sample({"distance_cm": -1.0})
		and not Prox.is_real_sample({"distance_cm": 5.0, "startup_default": true})
		and Prox.is_real_sample({"distance_cm": 5.0}),
		"is_real_sample separates sentinels from real readings")


func _test_proximity_voiding() -> void:
	# One callback at t = 0, then a 4-sample 1 Hz grid with max_obs_age_s = 2.
	var stale := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 4, 1.0,
		{"max_obs_age_s": 2.0})
	_check(String(stale["status"]) == "rejected"
		and String(stale["status_reason"]) == "stale_sample",
		"one grid sample older than max_obs_age_s voids the whole window")
	_check((stale["tensor"] as PackedFloat32Array).is_empty()
		and (stale["age_s"] as PackedFloat32Array).is_empty(),
		"a voided window carries no tensor and no ages")

	var inside := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 3, 1.0,
		{"max_obs_age_s": 2.0})
	_check(String(inside["status"]) == "valid",
		"a hold exactly at max_obs_age_s is still valid")

	var too_early := Prox.build_window([{"t": 1.5, "distance_cm": 0.0}], 0.0, 4, 1.0)
	_check(String(too_early["status"]) == "rejected"
		and String(too_early["status_reason"]) == "no_sample_yet",
		"a grid sample before the first callback voids the window; no back-extrapolation")

	var bad_grid := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 0, 1.0)
	_check(String(bad_grid["status_reason"]) == "invalid_grid", "an empty grid is refused")


func _test_proximity_consent() -> void:
	var denied := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 2, 1.0,
		{"consent_state": "permission_denied"})
	_check(String(denied["status"]) == "rejected"
		and String(denied["status_reason"]) == "permission_denied",
		"consent denied at window open voids the window")

	var revoked := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 2, 1.0,
		{"consent_state": "granted", "consent_state_close": "permission_denied"})
	_check(String(revoked["status"]) == "rejected",
		"a revocation between window open and close voids the window")

	var absent := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}], 0.0, 2, 1.0,
		{"consent_state": "sensor_absent"})
	_check(String(absent["status_reason"]) == "sensor_absent",
		"an absent sensor is reported honestly, never substituted")


# --- battery -----------------------------------------------------------------

func _test_battery_hold() -> void:
	var window := Batt.build_window([
		{"t": 0.0, "level_pct": 80.0},
		{"t": 2.0, "level_pct": 79.0},
	], 0.0, 4, 1.0)
	_check(String(window["status"]) == "valid", "a held battery window is valid")
	var tensor: PackedFloat32Array = window["tensor"]
	_check(absf(tensor[0] - 0.8) < 1e-5 and absf(tensor[1] - 0.8) < 1e-5,
		"battery level is emitted as a ratio in 0..1 and held forward")
	_check(absf(tensor[2] - 0.79) < 1e-5 and absf(tensor[3] - 0.79) < 1e-5,
		"a later callback replaces the held battery level")
	var ages: PackedFloat32Array = window["age_s"]
	_check(absf(ages[1] - 1.0) < 1e-5 and absf(ages[3] - 1.0) < 1e-5,
		"battery grid samples carry their hold age")

	for value in tensor:
		_check(value >= 0.0 and value <= 1.0, "battery ratio stays within 0..1")
		break


func _test_battery_sentinel() -> void:
	var cached := Batt.build_window([
		{"t": 0.0, "level_pct": 100.0, "startup_default": true},
	], 0.0, 2, 1.0)
	_check(String(cached["status"]) == "rejected"
		and String(cached["status_reason"]) == "no_sample_yet",
		"the cached startup default of 100% is never a usable sample")

	var real_full := Batt.build_window([{"t": 0.0, "level_pct": 100.0}], 0.0, 2, 1.0)
	_check(String(real_full["status"]) == "valid"
		and absf((real_full["tensor"] as PackedFloat32Array)[0] - 1.0) < 1e-5,
		"a real 100% reading is a usable sample")

	var sentinel := Batt.build_window([{"t": 0.0, "level_pct": -1.0}], 0.0, 2, 1.0)
	_check(String(sentinel["status_reason"]) == "no_sample_yet",
		"the -1 battery sentinel is never a usable sample")


func _test_battery_voiding() -> void:
	var stale := Batt.build_window([{"t": 0.0, "level_pct": 50.0}], 0.0, 4, 1.0,
		{"max_obs_age_s": 2.0})
	_check(String(stale["status_reason"]) == "stale_sample",
		"a battery hold beyond max_obs_age_s voids the window")

	var early := Batt.build_window([{"t": 3.0, "level_pct": 50.0}], 0.0, 2, 1.0)
	_check(String(early["status_reason"]) == "no_sample_yet",
		"a battery grid sample before the first callback voids the window")


func _test_manifests() -> void:
	var prox := Prox.channel_manifest()
	_check(String(prox["family"]) == "on_change" and int(prox["android_sensor_type"]) == 8,
		"proximity declares family on_change and Android sensor type 8")
	_check(is_equal_approx(float(prox["native_rate_hz"]), 0.0),
		"an on_change channel reports native_rate_hz 0 (event-driven)")
	_check(Prox.CONSENT_KEY == "body", "proximity reuses the existing body consent key")

	var batt := Batt.channel_manifest()
	_check(batt["android_sensor_type"] == null and String(batt["family"]) == "on_change",
		"battery is on_change with no Android sensor type")
	_check(Batt.CONSENT_KEY == "", "battery has no consent key")
	_check(String(batt["unit"]) == "ratio", "battery is on the wire as a 0..1 ratio")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
