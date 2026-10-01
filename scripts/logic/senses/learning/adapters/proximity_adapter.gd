class_name HexyProximityAdapter
extends RefCounted

## `hexy/sensor-adapter/1` — proximity adapter (Android sensor type 8) for
## `hexy/skill-window/1` (universal skill contract §1 `on_change`, §2).
##
## Proximity is an `on_change` source. Grid policy (§1 `on_change` row):
## zero-order hold forward from the last real callback; every grid sample
## carries its hold `age_s`; a grid sample with `age_s > max_obs_age_s`
## **voids the whole window** (`status_reason = stale_sample`). A grid sample
## with no preceding real callback voids it as `no_sample_yet` — the adapter
## never extrapolates backwards and never substitutes a default, a zero, or
## another sensor for a missing one (§1 adapter obligations).
##
## Sentinels: the `-1` sentinel and the cached startup default of 5 cm are
## never usable samples. As in frozen v3 (doc 1.4 / defect 1), a *real* 5 cm
## reading is usable — only a value the caller flags with
## `startup_default: true` is treated as the cached default.
##
## Wire unit (§1): centimetres normalised by `max_range`, clamped to [0,1].
## Raw pre-transformed only; normalization belongs to the skill.
##
## Consent (§9 D4): reuse the existing `body` key; no new key is added.
##
## Raw sample shape (same family as `WatcherProximitySource`):
##   {"t": float seconds, "distance_cm": float, "startup_default": bool (opt)}

const WINDOW_VERSION := "hexy/skill-window/1"
const CHANNEL_VERSION := "hexy/channel-manifest/1"
const ADAPTER_ID := "proximity_adapter"
const SENSOR_INPUT_ID := "sensor.proximity"
const CHANNEL_ID := "proximity.distance_norm"
const ANDROID_SENSOR_TYPE := 8
const CONSENT_KEY := "body" ## §9 D4: reuse the frozen v3 BODY consent key.
const FAMILY := "on_change"
const UNIT := "cm_over_max_range"
const LAYOUT := "CT"
const DTYPE := "float32"

const DEFAULT_RATE_HZ := 5.0
const DEFAULT_MAX_RANGE := 5.0
const DEFAULT_MAX_OBS_AGE_S := 30.0
const STARTUP_DEFAULT_CM := 5.0

const STATUS_VALID := "valid"
const STATUS_REJECTED := "rejected"

const REASON_NO_SAMPLE_YET := "no_sample_yet"
const REASON_STALE_SAMPLE := "stale_sample"
const REASON_INVALID_GRID := "invalid_grid"
const REASON_CONSENT_DENIED := "permission_denied"
const REASON_SENSOR_ABSENT := "sensor_absent"

const CONSENT_GRANTED := "granted"
const CONSENT_PERMISSION_DENIED := "permission_denied"
const CONSENT_SENSOR_ABSENT := "sensor_absent"


static func channel_manifest() -> Dictionary:
	return {
		"version": CHANNEL_VERSION,
		"channel_id": CHANNEL_ID,
		"sensor_input_id": SENSOR_INPUT_ID,
		"android_sensor_type": ANDROID_SENSOR_TYPE,
		"family": FAMILY,
		"axis": "",
		"unit": UNIT,
		"native_rate_hz": 0.0, ## event-driven
		"norm_hint": "robust_zscore",
		"invariance": [],
		"age_channel": false,
	}


## True when the sample carries a usable real reading. The `-1` sentinel and
## a caller-flagged cached startup default (5 cm) are never samples.
static func is_real_sample(sample: Dictionary) -> bool:
	var distance: float = float(sample.get("distance_cm", -1.0))
	if distance < 0.0:
		return false
	if bool(sample.get("startup_default", false)):
		return false
	return true


static func _rejected(reason: String, samples: int, rate_hz: float) -> Dictionary:
	return {
		"version": WINDOW_VERSION,
		"adapter_id": ADAPTER_ID,
		"consent_key": CONSENT_KEY,
		"channels": [channel_manifest()],
		"samples": samples,
		"rate_hz": rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": PackedFloat32Array(),
		"status": STATUS_REJECTED,
		"status_reason": reason,
		"age_s": PackedFloat32Array(),
	}


## Build a `hexy/skill-window/1` window on the grid
## `t_k = start_s + k / rate_hz`, k in [0, samples).
##
## `options`: {"max_range": float, "max_obs_age_s": float,
##             "consent_state": String, "consent_state_close": String}.
## Consent is checked at window open **and** at window close (§1): pass
## `consent_state_close` to model a mid-window revocation.
static func build_window(raw_samples: Array, start_s: float, samples: int,
		rate_hz: float = DEFAULT_RATE_HZ, options: Dictionary = {}) -> Dictionary:
	var max_range: float = float(options.get("max_range", DEFAULT_MAX_RANGE))
	var max_obs_age_s: float = float(options.get("max_obs_age_s", DEFAULT_MAX_OBS_AGE_S))
	var consent_open: String = String(options.get("consent_state", CONSENT_GRANTED))
	var consent_close: String = String(options.get("consent_state_close", consent_open))

	for state in [consent_open, consent_close]:
		if state != CONSENT_GRANTED:
			var reason := REASON_SENSOR_ABSENT if state == CONSENT_SENSOR_ABSENT \
					else REASON_CONSENT_DENIED
			return _rejected(reason, maxi(samples, 0), rate_hz)

	if samples <= 0 or rate_hz <= 0.0 or max_range <= 0.0:
		return _rejected(REASON_INVALID_GRID, maxi(samples, 0), rate_hz)

	var valid: Array = []
	for value in raw_samples:
		if typeof(value) != TYPE_DICTIONARY:
			continue
		var sample: Dictionary = value
		if is_real_sample(sample):
			valid.append(sample)
	valid.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))

	if valid.is_empty():
		return _rejected(REASON_NO_SAMPLE_YET, samples, rate_hz)

	var tensor := PackedFloat32Array()
	var ages := PackedFloat32Array()
	tensor.resize(samples)
	ages.resize(samples)

	var cursor := 0
	var held := 0.0
	var held_t := 0.0
	var have_held := false

	for k in samples:
		var t: float = start_s + float(k) / rate_hz
		while cursor < valid.size() and float((valid[cursor] as Dictionary).get("t", 0.0)) <= t:
			var sample: Dictionary = valid[cursor]
			held = clampf(float(sample.get("distance_cm", 0.0)) / max_range, 0.0, 1.0)
			held_t = float(sample.get("t", 0.0))
			have_held = true
			cursor += 1
		if not have_held:
			return _rejected(REASON_NO_SAMPLE_YET, samples, rate_hz)
		var age: float = maxf(0.0, t - held_t)
		if age > max_obs_age_s:
			return _rejected(REASON_STALE_SAMPLE, samples, rate_hz)
		tensor[k] = held
		ages[k] = age

	return {
		"version": WINDOW_VERSION,
		"adapter_id": ADAPTER_ID,
		"consent_key": CONSENT_KEY,
		"channels": [channel_manifest()],
		"samples": samples,
		"rate_hz": rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"status": STATUS_VALID,
		"status_reason": "",
		"age_s": ages,
	}
