extends SceneTree

## LightAdapter zero-order hold / age / sentinel behaviour (universal skill
## contract §1, P1 row) and the full build_window() path (type 5, on_change,
## log10(1+lux), max_obs_age_s 10.0).

const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Contracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _failures := 0


func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	_test_hold_forward()
	_test_no_sample_yet_before_first_callback()
	_test_stale_sample_voids()
	_test_sentinel_never_a_sample()
	_test_cached_startup_default_never_a_sample()
	_test_transform_is_log10_1p_lux()
	_test_build_window_end_to_end()
	_test_build_window_voids_on_stale()
	_test_build_window_consent_revocation()
	quit(0 if _failures == 0 else 1)


func _test_hold_forward() -> void:
	var samples := [{"t": 0.0, "lux": 10.0}, {"t": 1.0, "lux": 40.0}]
	var grid := Light.resample(samples, 0.0, 2.0, 4)
	_check(bool(grid.get("ok", false)), "hold forward resample succeeds")
	if not bool(grid.get("ok", false)):
		return
	var values: PackedFloat32Array = grid["values"]
	# grid points at t=0,0.5,1.0,1.5 -> held from lux=10 at t<1, lux=40 at t>=1.
	_check(absf(float(values[0]) - Light.transform(10.0)) < 1e-5, "t=0 uses the first callback")
	_check(absf(float(values[1]) - Light.transform(10.0)) < 1e-5, "t=0.5 still holds the first callback")
	_check(absf(float(values[2]) - Light.transform(40.0)) < 1e-5, "t=1.0 picks up the new callback")
	_check(absf(float(values[3]) - Light.transform(40.0)) < 1e-5, "t=1.5 continues the hold")
	var ages: PackedFloat32Array = grid["ages"]
	_check(absf(float(ages[1]) - 0.5) < 1e-5, "age_s tracks distance from the held callback")
	_check(int(grid.get("held_count", 0)) > 0, "held_count reports grid points that were held")


func _test_no_sample_yet_before_first_callback() -> void:
	var samples := [{"t": 5.0, "lux": 20.0}]
	var grid := Light.resample(samples, 0.0, 2.0, 4)
	_check(not bool(grid.get("ok", true)), "a grid point before the first callback voids")
	_check(String(grid.get("status_reason", "")) == Contracts.REASON_NO_SAMPLE_YET,
		"reason is no_sample_yet, never back-filled")


func _test_stale_sample_voids() -> void:
	var samples := [{"t": 0.0, "lux": 20.0}]
	# Grid point at t=15 is 15s past the only callback; max_obs_age_s is 10.0.
	var grid := Light.resample(samples, 0.0, 1.0, 16)
	_check(not bool(grid.get("ok", true)), "a hold older than max_obs_age_s voids the window")
	_check(String(grid.get("status_reason", "")) == Contracts.REASON_STALE_SAMPLE,
		"reason is stale_sample")


func _test_sentinel_never_a_sample() -> void:
	_check(not Light.is_real_sample({"t": 0.0, "lux": -1.0}), "lux == -1 sentinel is never a sample")
	var samples := [{"t": 0.0, "lux": -1.0}]
	var grid := Light.resample(samples, 0.0, 2.0, 2)
	_check(not bool(grid.get("ok", true)), "all-sentinel input voids the window")
	_check(String(grid.get("status_reason", "")) == Contracts.REASON_SENTINEL,
		"reason is sentinel when every callback was a sentinel")
	_check(int(grid.get("sentinel_count", 0)) == 1, "sentinel_count counts the dropped sentinel")


func _test_cached_startup_default_never_a_sample() -> void:
	_check(not Light.is_real_sample({"t": 0.0, "lux": 250.0, "startup_default": true}),
		"cached startup default (lux=250, flagged) is never a sample")
	_check(Light.is_real_sample({"t": 0.0, "lux": 250.0}),
		"an unflagged real reading of 250 lux is still a legitimate sample")


func _test_transform_is_log10_1p_lux() -> void:
	_check(absf(Light.transform(0.0) - 0.0) < 1e-6, "transform(0) == log10(1) == 0")
	_check(absf(Light.transform(99.0) - 2.0) < 1e-6, "transform(99) == log10(100) == 2")
	_check(absf(Light.transform(-5.0) - 0.0) < 1e-6, "negative lux clamps to 0 before the log")


func _test_build_window_end_to_end() -> void:
	var samples: Array = []
	for k in 20:
		samples.append({"t": float(k) * 0.1, "lux": 30.0 + float(k)})
	var built := Light.build_window({
		"window_id": "window-light1", "session_id": "session-light1",
		"trial_id": "trial-light1", "recording_group_id": "group-light1",
		"samples": samples, "start_s": 0.0, "rate_hz": 10.0, "sample_count": 20,
		"provenance": "fixture", "unit_fixture": true,
		"tensor_dir": "res://scratch/skill/light_windows"})
	_check(bool(built.get("ok", false)), "build_window succeeds for a clean stream")
	if not bool(built.get("ok", false)):
		return
	var window: Dictionary = built["window"]
	_check(Contracts.validate_window(window) == "", "the produced window satisfies hexy/skill-window/1")
	_check((window["channels"] as Array).size() == 1, "single light.log_lux channel by default")
	_check(String((window["channels"] as Array)[0]["channel_id"]) == "light.log_lux",
		"channel id is light.log_lux")
	_check(String(built.get("clock_domain", "")) == "elapsed_realtime",
		"clock_domain is elapsed_realtime")


func _test_build_window_voids_on_stale() -> void:
	var samples := [{"t": 0.0, "lux": 20.0}]
	var built := Light.build_window({
		"window_id": "window-light2", "session_id": "session-light2",
		"trial_id": "trial-light2", "recording_group_id": "group-light2",
		"samples": samples, "start_s": 0.0, "rate_hz": 1.0, "sample_count": 16,
		"provenance": "fixture", "unit_fixture": true,
		"tensor_dir": "res://scratch/skill/light_windows"})
	_check(not bool(built.get("ok", true)), "build_window voids a window with a stale hold")
	_check(String(built.get("status_reason", "")) == Contracts.REASON_STALE_SAMPLE,
		"status_reason surfaces stale_sample through build_window")


func _test_build_window_consent_revocation() -> void:
	var samples: Array = [{"t": 0.0, "lux": 20.0}]
	var built := Light.build_window({
		"window_id": "window-light3", "session_id": "session-light3",
		"trial_id": "trial-light3", "recording_group_id": "group-light3",
		"samples": samples, "start_s": 0.0, "rate_hz": 1.0, "sample_count": 1,
		"provenance": "live", "consent_state_open": "granted",
		"consent_state_close": "revoked", "tensor_dir": "res://scratch/skill/light_windows"})
	_check(not bool(built.get("ok", true)),
		"consent revoked between window open and close voids the window")
	_check(String(built.get("error", {}).get("code", "")) == "consent_revoked",
		"error code names the consent revocation")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
