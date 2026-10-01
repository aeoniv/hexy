extends SceneTree

## `hexy/skill-window/1` schema builder + validator (universal skill contract §2).

const Contracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")

const DIR := "res://scratch/skill/windows"

var _failures := 0


func _initialize() -> void:
	_test_build_and_validate()
	_test_hash_is_manifest_only()
	_test_rejections()
	_test_wilson()
	quit(0 if _failures == 0 else 1)


func _values(channels: int, samples: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(channels * samples)
	for c in channels:
		for t in samples:
			out[c * samples + t] = sin(float(t) * 0.3 + float(c))
	return out


func _config(overrides: Dictionary = {}) -> Dictionary:
	var config := {
		"window_id": "window-a1", "session_id": "session-a1", "trial_id": "trial-a1",
		"recording_group_id": "group-a1",
		"channels": [Light.channel_manifest(false)],
		"values": _values(1, 40), "rate_hz": 10.0, "provenance": "fixture",
		"unit_fixture": true, "tensor_dir": DIR}
	for key in overrides.keys():
		config[key] = overrides[key]
	return config


func _test_build_and_validate() -> void:
	var built := SkillWindowScript.build(_config())
	_check(bool(built.get("ok", false)), "window builds")
	if not bool(built.get("ok", false)):
		return
	var window: Dictionary = built["window"]
	_check(String(window["version"]) == Contracts.V_SKILL_WINDOW, "version is skill-window/1")
	_check(String(window["layout"]) == "CT1" and String(window["dtype"]) == "float32_le",
		"layout CT1 dtype float32_le")
	_check(int(window["samples"]) == 40, "samples T derived from values")
	_check(absf(float(window["span_s"]) - 4.0) < 1e-6, "span_s == T / rate_hz")
	_check(Contracts.validate_window(window) == "", "validator accepts a well-formed window")
	_check(LearningContracts.valid_sha256(String(window["feature_manifest_hash"])),
		"feature_manifest_hash is a sha256")
	_check(String(window["feature_manifest_hash"])
		== Contracts.feature_manifest_hash(window), "hash is reproducible")

	var contract := SkillWindowScript.window_contract(window)
	_check(int(contract["C"]) == 1 and int(contract["T"]) == 40,
		"window_contract reports [C,T]")
	_check((contract["channels"] as Array)[0] == Light.CHANNEL_ID,
		"window_contract keeps channel order")

	var reread := SkillWindowScript.read_tensor(String(window["tensor_ref"]), 40)
	_check(reread.size() == 40, "tensor_ref round-trips as float32_le CT1")

	var manifest: Dictionary = (window["channels"] as Array)[0]
	_check(Contracts.validate_channel(manifest) == "", "channel manifest validates")
	_check(String(manifest["channel_id"]) == "light.log_lux"
		and String(manifest["sensor_input_id"]) == "sensor.light"
		and int(manifest["android_sensor_type"]) == 5
		and String(manifest["family"]) == "on_change"
		and String(manifest["unit"]) == "log10_1p_lux"
		and float(manifest["native_rate_hz"]) == 0.0,
		"light channel manifest matches the contract row")


func _test_hash_is_manifest_only() -> void:
	var a := SkillWindowScript.build(_config())
	var b := SkillWindowScript.build(_config({"window_id": "window-a2", "session_id": "session-a2",
		"trial_id": "trial-a2", "values": _values(1, 40)}))
	_check(bool(a.get("ok", false)) and bool(b.get("ok", false)), "both hash windows build")
	if not (bool(a.get("ok", false)) and bool(b.get("ok", false))):
		return
	_check(String((a["window"] as Dictionary)["feature_manifest_hash"])
		== String((b["window"] as Dictionary)["feature_manifest_hash"]),
		"hash ignores ids and tensor bytes")
	var c := SkillWindowScript.build(_config({"window_id": "window-a3", "session_id": "session-a3",
		"trial_id": "trial-a3", "rate_hz": 20.0}))
	## The grid rate is a fact about ONE capture: with motion-gated windows it
	## is 64 / gesture-span, so a slow and a fast take of one gesture differ
	## only there and must still share a manifest.
	_check(String((c["window"] as Dictionary)["feature_manifest_hash"])
		== String((a["window"] as Dictionary)["feature_manifest_hash"]),
		"hash is invariant to rate_hz")
	var two_channel := SkillWindowScript.build(_config({"window_id": "window-a4", "session_id": "session-a4",
		"trial_id": "trial-a4",
		"channels": [Light.channel_manifest(false), Light.channel_manifest(true)],
		"values": _values(2, 40)}))
	_check(String((two_channel["window"] as Dictionary)["feature_manifest_hash"])
		!= String((a["window"] as Dictionary)["feature_manifest_hash"]),
		"hash changes with the channel set")


func _test_rejections() -> void:
	_check(not bool(SkillWindowScript.build(_config({"channels": []})).get("ok", true)),
		"empty channel list refused")
	_check(not bool(SkillWindowScript.build(_config({"values": _values(1, 40), "rate_hz": 0.0})).get("ok", true)),
		"non-positive rate refused")
	var bad_length := PackedFloat32Array(_values(1, 40))
	bad_length.append(1.0)
	_check(not bool(SkillWindowScript.build(_config({
		"channels": [Light.channel_manifest(false), Light.channel_manifest(true)],
		"values": bad_length})).get("ok", true)),
		"values not divisible by C refused")

	var built := SkillWindowScript.build(_config())
	var window: Dictionary = (built["window"] as Dictionary).duplicate(true)
	window["span_s"] = 99.0
	_check(Contracts.validate_window(window) == "window_span_mismatch",
		"span_s must equal T / rate_hz")
	window = (built["window"] as Dictionary).duplicate(true)
	window["rate_hz"] = 20.0
	_check(Contracts.validate_window(window) != "", "mutated rate breaks the hash/span")
	window = (built["window"] as Dictionary).duplicate(true)
	window["window_id"] = "not a safe id"
	_check(Contracts.validate_window(window) == "window_bad_window_id", "ids must be safe_id")
	window = (built["window"] as Dictionary).duplicate(true)
	window["unit_fixture"] = false
	_check(Contracts.validate_window(window) == "window_fixture_not_marked",
		"fixture provenance must be marked unit_fixture")
	window = (built["window"] as Dictionary).duplicate(true)
	(window["selection"] as Dictionary)["policy"] = "whatever_v9"
	_check(Contracts.validate_window(window) == "window_selection_policy_invalid",
		"unknown selection policy refused")
	window = (built["window"] as Dictionary).duplicate(true)
	var channel: Dictionary = ((window["channels"] as Array)[0] as Dictionary).duplicate(true)
	channel["family"] = "gated"
	window["channels"] = [channel]
	_check(Contracts.validate_window(window) == "channel_family_unsupported",
		"gated family unsupported in /1")
	window = (built["window"] as Dictionary).duplicate(true)
	channel = ((window["channels"] as Array)[0] as Dictionary).duplicate(true)
	channel["invariance"] = ["teleport"]
	window["channels"] = [channel]
	_check(Contracts.validate_window(window) == "channel_invariance_unknown",
		"unknown invariance refused")


func _test_wilson() -> void:
	var empty := Contracts.wilson_interval(0, 0)
	_check(float(empty["low"]) == 0.0 and float(empty["high"]) == 1.0,
		"empty sample gives the full band")
	var half := Contracts.wilson_interval(10, 20)
	_check(float(half["low"]) < 0.5 and float(half["high"]) > 0.5,
		"Wilson interval brackets the point estimate")
	var perfect := Contracts.wilson_interval(20, 20)
	_check(float(perfect["low"]) > 0.8 and float(perfect["high"]) <= 1.0,
		"20/20 still reports an interval below 1.0")
	var wide := Contracts.wilson_interval(3, 3)
	_check(float(wide["low"]) < float(perfect["low"]),
		"small n gives a wider interval")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
