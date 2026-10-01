extends SceneTree

## P2 A22 gate: teach "in my pocket" from proximity + light and score it with
## `robust_state_v1`, end to end over synthetic samples.
##
## Proximity comes from the real P2 adapter. Light uses a small inline stub
## that follows the same §1 `on_change` rules (zero-order hold, age_s,
## `log10(1+lux)` on the wire) so this test does not depend on P1's
## `light_adapter.gd`.

const Prox := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Scorer := preload("res://scripts/logic/brain/learning/scorers/robust_state_v1.gd")

const RATE_HZ := 2.0
const SAMPLES := 8
const LIGHT_MAX_OBS_AGE_S := 10.0

var _failures := 0


# --- inline light stub (§1 on_change; not P1's adapter) ----------------------

func _light_channel() -> Dictionary:
	return {
		"version": "hexy/channel-manifest/1", "channel_id": "light.log_lux",
		"sensor_input_id": "sensor.light", "android_sensor_type": 5,
		"family": "on_change", "axis": "", "unit": "log10_1p_lux",
		"native_rate_hz": 0.0, "norm_hint": "robust_zscore",
		"invariance": [], "age_channel": false,
	}


func _light_window(raw: Array, start_s: float, samples: int, rate_hz: float) -> Dictionary:
	var base := {
		"version": "hexy/skill-window/1", "adapter_id": "light_stub",
		"consent_key": "body", "channels": [_light_channel()], "samples": samples,
		"rate_hz": rate_hz, "layout": "CT", "dtype": "float32",
	}
	var valid: Array = []
	for value in raw:
		var sample: Dictionary = value
		var lux: float = float(sample.get("lux", -1.0))
		if lux < 0.0 or bool(sample.get("startup_default", false)):
			continue # -1 sentinel and the cached 250 lux default are never samples
		valid.append(sample)
	valid.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))

	var tensor := PackedFloat32Array()
	var ages := PackedFloat32Array()
	var cursor := 0
	var held := 0.0
	var held_t := 0.0
	var have_held := false
	for k in samples:
		var t: float = start_s + float(k) / rate_hz
		while cursor < valid.size() and float((valid[cursor] as Dictionary).get("t", 0.0)) <= t:
			var sample: Dictionary = valid[cursor]
			held = log(1.0 + float(sample["lux"])) / log(10.0)
			held_t = float(sample.get("t", 0.0))
			have_held = true
			cursor += 1
		var reason := ""
		if not have_held:
			reason = "no_sample_yet"
		elif t - held_t > LIGHT_MAX_OBS_AGE_S:
			reason = "stale_sample"
		if reason != "":
			base.merge({"tensor": PackedFloat32Array(), "age_s": PackedFloat32Array(),
				"status": "rejected", "status_reason": reason})
			return base
		tensor.append(held)
		ages.append(maxf(0.0, t - held_t))
	base.merge({"tensor": tensor, "age_s": ages, "status": "valid", "status_reason": ""})
	return base


# --- multi-sensor window assembly -------------------------------------------

## Concatenate single-sensor `[1,T]` windows into one `[C,T]` window. Any
## rejected part voids the whole multi-sensor window (§1: the adapter never
## substitutes a default or another sensor for a missing one).
func _join(windows: Array) -> Dictionary:
	var channels: Array = []
	var tensor := PackedFloat32Array()
	var ages := PackedFloat32Array()
	var samples := -1
	for value in windows:
		var window: Dictionary = value
		if String(window["status"]) != "valid":
			return {"version": "hexy/skill-window/1", "channels": [], "samples": 0,
				"rate_hz": RATE_HZ, "layout": "CT", "dtype": "float32",
				"tensor": PackedFloat32Array(), "age_s": PackedFloat32Array(),
				"status": "rejected", "status_reason": String(window["status_reason"])}
		if samples < 0:
			samples = int(window["samples"])
		elif samples != int(window["samples"]):
			return {"version": "hexy/skill-window/1", "channels": [], "samples": 0,
				"rate_hz": RATE_HZ, "layout": "CT", "dtype": "float32",
				"tensor": PackedFloat32Array(), "age_s": PackedFloat32Array(),
				"status": "rejected", "status_reason": "grid_mismatch"}
		channels.append_array(window["channels"] as Array)
		tensor.append_array(window["tensor"] as PackedFloat32Array)
		ages.append_array(window["age_s"] as PackedFloat32Array)
	return {"version": "hexy/skill-window/1", "channels": channels, "samples": samples,
		"rate_hz": RATE_HZ, "layout": "CT", "dtype": "float32", "tensor": tensor,
		"age_s": ages, "status": "valid", "status_reason": ""}


## One synthetic 4-second observation: `distance_cm` covered/uncovered and lux.
func _observation(distance_cm: float, lux: float) -> Dictionary:
	var prox := Prox.build_window([{"t": 0.0, "distance_cm": distance_cm}],
		0.0, SAMPLES, RATE_HZ)
	var light := _light_window([{"t": 0.0, "lux": lux}], 0.0, SAMPLES, RATE_HZ)
	return _join([prox, light])


func _initialize() -> void:
	_test_window_assembly()
	_test_teach_and_recognize()
	_test_confusion_visible()
	_test_voided_sensor_voids_skill()

	if _failures == 0:
		print("ALL PASS test_state_skill_end_to_end")
		quit(0)
	else:
		printerr("FAILURES: %d" % _failures)
		quit(1)


func _test_window_assembly() -> void:
	var window := _observation(0.0, 0.0)
	_check(String(window["status"]) == "valid", "a proximity+light window assembles")
	_check((window["channels"] as Array).size() == 2
		and (window["tensor"] as PackedFloat32Array).size() == 2 * SAMPLES,
		"the joined tensor is C*T with C = 2")
	_check(String(((window["channels"] as Array)[0] as Dictionary)["channel_id"])
			== "proximity.distance_norm"
		and String(((window["channels"] as Array)[1] as Dictionary)["channel_id"])
			== "light.log_lux",
		"channel order in the manifest matches the tensor's channel order")
	_check((window["age_s"] as PackedFloat32Array).size() == 2 * SAMPLES,
		"both channels contribute their per-sample ages")


func _test_teach_and_recognize() -> void:
	# In the pocket: covered proximity (~0 cm) and dark (~0 lux).
	# On the desk: uncovered (5 cm) and bright (~300 lux).
	var model := Scorer.fit({
		"in_my_pocket": [_observation(0.0, 0.0), _observation(0.2, 1.0),
			_observation(0.0, 0.5)],
		"on_the_desk": [_observation(5.0, 300.0), _observation(5.0, 260.0),
			_observation(4.8, 340.0)],
	})
	_check(bool(model["ok"]) and int(model["channels"]) == 2,
		"a two-sensor state skill fits from three exemplars per label")

	var pocket := Scorer.score(model, _observation(0.1, 0.8))
	_check(String(pocket["label"]) == "in_my_pocket",
		"a fresh covered-and-dark window is scored as in_my_pocket")
	_check(String(pocket["verdict"]) == Scorer.VERDICT_RECOGNIZED and bool(pocket["accepted"]),
		"the in_my_pocket state is recognized under the fixed acceptance policy")

	var desk := Scorer.score(model, _observation(5.0, 290.0))
	_check(String(desk["label"]) == "on_the_desk" and bool(desk["accepted"]),
		"a fresh uncovered-and-bright window is recognized as on_the_desk")

	var contributions: Array = pocket["contributions"]
	_check(contributions.size() == 2,
		"per-channel contributions are reported for both sensors as diagnostics")
	_check((pocket["channel_ids"] as Array).size() == 2,
		"the result names the channels behind those contributions")


func _test_confusion_visible() -> void:
	# Two states with the same robust spread on both channels, so neither
	# label is artificially sharper than the other.
	var model := Scorer.fit({
		"in_my_pocket": [_observation(0.0, 0.0), _observation(0.5, 1.0),
			_observation(1.0, 3.0)],
		"in_my_bag": [_observation(4.0, 99.0), _observation(4.5, 199.0),
			_observation(5.0, 399.0)],
	})
	# Halfway between pocket and bag on both channels, in the units the
	# scorer actually compares: the creature must hesitate, not answer.
	var between := Scorer.score(model, _observation(2.5, 19.05))
	_check(String(between["verdict"]) == Scorer.VERDICT_AMBIGUOUS,
		"a window between two similar states reports ambiguous, not a recognition")
	_check((between["ambiguous_labels"] as Array).size() == 2,
		"the confusion names both candidate states for the UI")
	_check(not bool(between["accepted"]),
		"an ambiguous state never satisfies the acceptance policy")

	var elsewhere := Scorer.score(model, _observation(5.0, 500000.0))
	_check(String(elsewhere["verdict"]) == Scorer.VERDICT_REJECTED,
		"a state far from every exemplar is rejected, not forced into a label")


func _test_voided_sensor_voids_skill() -> void:
	var model := Scorer.fit({
		"in_my_pocket": [_observation(0.0, 0.0), _observation(0.2, 1.0),
			_observation(0.0, 0.5)],
	})
	# Proximity goes stale mid-window: the whole multi-sensor window is void.
	var stale_prox := Prox.build_window([{"t": 0.0, "distance_cm": 0.0}],
		0.0, SAMPLES, RATE_HZ, {"max_obs_age_s": 1.0})
	var joined := _join([stale_prox, _light_window([{"t": 0.0, "lux": 0.0}],
		0.0, SAMPLES, RATE_HZ)])
	_check(String(joined["status"]) == "rejected"
		and String(joined["status_reason"]) == "stale_sample",
		"one stale on_change sensor voids the whole multi-sensor window")

	var result := Scorer.score(model, joined)
	_check(String(result["verdict"]) == Scorer.VERDICT_ERROR and not bool(result["accepted"]),
		"a voided window produces no state verdict at all")

	var sentinel_prox := Prox.build_window([
		{"t": 0.0, "distance_cm": 5.0, "startup_default": true},
	], 0.0, SAMPLES, RATE_HZ)
	var sentinel_joined := _join([sentinel_prox,
		_light_window([{"t": 0.0, "lux": 0.0}], 0.0, SAMPLES, RATE_HZ)])
	_check(String(sentinel_joined["status_reason"]) == "no_sample_yet",
		"a sentinel-only sensor voids the skill rather than contributing a default")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
