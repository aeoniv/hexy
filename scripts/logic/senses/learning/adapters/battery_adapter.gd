class_name HexyBatteryAdapter
extends RefCounted

## `hexy/sensor-adapter/1` — battery level adapter for `hexy/skill-window/1`
## (universal skill contract §1 `on_change` family, §2 window schema).
##
## Battery is an `on_change` source: the OS pushes a new level only when it
## changes. The adapter therefore does a zero-order hold forward from the last
## real callback onto the fixed `rate_hz` grid, and records the hold `age_s`
## for every grid sample. Extrapolation *backwards* is forbidden: a grid
## sample with no preceding real callback voids the window
## (`status_reason = no_sample_yet`, v3 §1.4 enum reused verbatim).
##
## Sentinels (§1 `on_change` row): `level_pct < 0` and the cached startup
## default of 100% are **never** usable samples. A cached 100 is flagged by
## the caller via `startup_default: true` on that sample (frozen v3 doc 1.4 /
## defect 1: a *real* 100% reading is usable, only the cached one is not).
##
## Consent (§9 D4 / frozen v3 doc 1.5): battery has **no** consent key — the
## key is the empty string and no gate is applied.
##
## The adapter emits raw pre-transformed values only; normalization is the
## skill's job, from training exemplars only (§1 adapter obligations).
##
## Raw sample shape (same family as `WatcherBatterySource`):
##   {"t": float seconds, "level_pct": float, "startup_default": bool (opt)}

const WINDOW_VERSION := "hexy/skill-window/1"
const CHANNEL_VERSION := "hexy/channel-manifest/1"
const ADAPTER_ID := "battery_adapter"
const SENSOR_INPUT_ID := "sensor.battery"
const CHANNEL_ID := "battery.level_ratio"
const CONSENT_KEY := "" ## §9 D4: battery is ungated.
const FAMILY := "on_change"
const UNIT := "ratio"
const LAYOUT := "CT"
const DTYPE := "float32"

const DEFAULT_RATE_HZ := 1.0
const DEFAULT_MAX_OBS_AGE_S := 120.0
const STARTUP_DEFAULT_PCT := 100.0

const STATUS_VALID := "valid"
const STATUS_REJECTED := "rejected"

const REASON_NO_SAMPLE_YET := "no_sample_yet"
const REASON_STALE_SAMPLE := "stale_sample"
const REASON_INVALID_GRID := "invalid_grid"


static func channel_manifest() -> Dictionary:
	return {
		"version": CHANNEL_VERSION,
		"channel_id": CHANNEL_ID,
		"sensor_input_id": SENSOR_INPUT_ID,
		"android_sensor_type": null,
		"family": FAMILY,
		"axis": "",
		"unit": UNIT,
		"native_rate_hz": 0.0, ## event-driven
		"norm_hint": "robust_zscore",
		"invariance": [],
		"age_channel": false,
	}


## True when the sample carries a usable real reading. The cached startup
## default (100%) and the `-1` sentinel are never samples.
static func is_real_sample(sample: Dictionary) -> bool:
	var level: float = float(sample.get("level_pct", -1.0))
	if level < 0.0 or level > 100.0:
		return false
	if bool(sample.get("startup_default", false)):
		return false
	return true


static func _rejected(reason: String, samples: int, rate_hz: float) -> Dictionary:
	var channels: Array = [channel_manifest()]
	return {
		"version": WINDOW_VERSION,
		"adapter_id": ADAPTER_ID,
		"consent_key": CONSENT_KEY,
		"channels": channels,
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
## `options`: {"max_obs_age_s": float}.
static func build_window(raw_samples: Array, start_s: float, samples: int,
		rate_hz: float = DEFAULT_RATE_HZ, options: Dictionary = {}) -> Dictionary:
	var max_obs_age_s: float = float(options.get("max_obs_age_s", DEFAULT_MAX_OBS_AGE_S))

	if samples <= 0 or rate_hz <= 0.0:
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
	var held := -1.0
	var held_t := 0.0
	var have_held := false

	for k in samples:
		var t: float = start_s + float(k) / rate_hz
		while cursor < valid.size() and float((valid[cursor] as Dictionary).get("t", 0.0)) <= t:
			var sample: Dictionary = valid[cursor]
			held = float(sample.get("level_pct", 0.0)) / 100.0
			held_t = float(sample.get("t", 0.0))
			have_held = true
			cursor += 1
		if not have_held:
			# No real callback precedes this grid sample: never extrapolate back.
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
