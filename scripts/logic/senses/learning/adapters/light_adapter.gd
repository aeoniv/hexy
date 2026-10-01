class_name LightAdapter
extends RefCounted

## HAND-IN (senses may load only itself): the brain's window builder,
## SkillWindow (scripts/logic/brain/learning/skill_window.gd), set by
## scripts/integration/hand_ins.gd. Read at call time by build_window(). With
## none handed in, resample() is unchanged and build_window() refuses with
## error code "skill_window_absent" (the frozen file preloaded it).
static var skill_window: Script = null

## The three skill-contract strings this adapter reports, as literals: the
## frozen file read them from SkillContracts (brain), which senses may not
## load. tests/senses/test_light_adapter_resample.gd holds them equal.
const _REASON_NO_SAMPLE_YET := "no_sample_yet"
const _REASON_STALE_SAMPLE := "stale_sample"
const _REASON_SENTINEL := "sentinel"

## `hexy/sensor-adapter/1` for Android ambient light (SensorManager type 5),
## family `on_change` (universal skill contract §1).
##
## The adapter is the only sensor-specific code on the path: it turns raw
## callbacks into one `[C,T]` grid and stops. It never normalizes, never
## substitutes a default, a zero or another sensor, and never extrapolates.
##
## Rules implemented here, copied from the frozen v3 light source
## (scripts/core/watcher/sources/light_source.gd, untouched):
##   * pre-transform `log10(1 + lux)`;
##   * the IxMnn sentinel `lux == -1.0` (no callback yet / read failure) and
##     the cached startup default (`lux == 250` flagged `startup_default`) are
##     `sentinel` and can never become a sample;
##   * `max_obs_age_s = 10.0`.
##
## `on_change` grid rule: zero-order hold forward from the last callback. Each
## grid sample carries its own `age_s`; a single grid sample older than
## `max_obs_age_s` voids the whole window.
##
## Raw sample: `{"t": float seconds (elapsed_realtime mono), "lux": float,
## "startup_default": bool}`. `t_ns` (int nanoseconds, as
## `sensor_capture.gd` delivers `sensor_timestamp_ns`) is accepted instead of
## `t`.

const ADAPTER_VERSION := "hexy/sensor-adapter/1"
const CHANNEL_ID := "light.log_lux"
const AGE_CHANNEL_ID := "light.age_s"
const SENSOR_INPUT_ID := "sensor.light"
const ANDROID_SENSOR_TYPE := 5
const FAMILY := "on_change"
const UNIT := "log10_1p_lux"
const AGE_UNIT := "s"
const NATIVE_RATE_HZ := 0.0
const NORM_HINT := "robust_zscore"
const INVARIANCE := ["time_warp", "amplitude", "offset"]

const MAX_OBS_AGE_S := 10.0
const STARTUP_DEFAULT_LUX := 250.0
const SENTINEL_LUX := -1.0

const CLOCK_DOMAIN := "elapsed_realtime"
const CONSENT_KEY := "body"  # SkillContracts.CONSENT_KEY
const CONSENT_GRANTED := "granted"

const DEFAULT_RATE_HZ := 10.0
const DEFAULT_SAMPLES := 40


static func channel_manifest(age_channel: bool = false) -> Dictionary:
	if age_channel:
		return {"channel_id": AGE_CHANNEL_ID, "sensor_input_id": SENSOR_INPUT_ID,
			"android_sensor_type": ANDROID_SENSOR_TYPE, "family": FAMILY, "axis": "",
			"unit": AGE_UNIT, "native_rate_hz": NATIVE_RATE_HZ, "norm_hint": "none",
			"invariance": [], "age_channel": true}
	return {"channel_id": CHANNEL_ID, "sensor_input_id": SENSOR_INPUT_ID,
		"android_sensor_type": ANDROID_SENSOR_TYPE, "family": FAMILY, "axis": "",
		"unit": UNIT, "native_rate_hz": NATIVE_RATE_HZ, "norm_hint": NORM_HINT,
		"invariance": INVARIANCE.duplicate(), "age_channel": false}


## `true` only for a callback that carries a real measured lux value.
## Everything else is a v3 sentinel and is never usable as a sample.
static func is_real_sample(sample: Variant) -> bool:
	if typeof(sample) != TYPE_DICTIONARY:
		return false
	var row: Dictionary = sample
	var lux_value: Variant = row.get("lux", SENTINEL_LUX)
	if typeof(lux_value) not in [TYPE_FLOAT, TYPE_INT]:
		return false
	var lux := float(lux_value)
	if not is_finite(lux) or lux < 0.0:
		return false
	if bool(row.get("startup_default", false)):
		return false
	return true


static func sample_time_s(sample: Dictionary) -> float:
	if sample.has("t"):
		return float(sample["t"])
	if sample.has("t_ns"):
		return float(sample["t_ns"]) / 1e9
	if sample.has("sensor_timestamp_ns"):
		return float(String(sample["sensor_timestamp_ns"]).to_int()) / 1e9
	return 0.0


## The one pre-transform: raw lux -> channel value.
static func transform(lux: float) -> float:
	return log(1.0 + maxf(lux, 0.0)) / log(10.0)


## Zero-order hold of `samples` onto a fixed `rate_hz` grid of `sample_count`
## points starting at `start_s`. Returns
## `{"ok": true, "values", "ages", "sentinel_count", "held_count"}` or
## `{"ok": false, "status_reason": "no_sample_yet"|"stale_sample"|"sentinel",
##   "sentinel_count": int}`.
##
## Extrapolation is forbidden: a grid point before the first real callback has
## no held value at all and voids the window (`no_sample_yet`), it is never
## back-filled from a later sample.
static func resample(samples: Array, start_s: float, rate_hz: float, sample_count: int,
		max_obs_age_s: float = MAX_OBS_AGE_S) -> Dictionary:
	if rate_hz <= 0.0 or not is_finite(rate_hz):
		return {"ok": false, "status_reason": "invalid_rate", "sentinel_count": 0}
	if sample_count <= 0:
		return {"ok": false, "status_reason": "invalid_samples", "sentinel_count": 0}

	var real: Array = []
	var sentinel_count := 0
	for sample in samples:
		if typeof(sample) != TYPE_DICTIONARY:
			sentinel_count += 1
			continue
		if is_real_sample(sample):
			real.append({"t": sample_time_s(sample as Dictionary),
				"lux": float((sample as Dictionary)["lux"])})
		else:
			sentinel_count += 1
	real.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))

	if real.is_empty():
		var reason := _REASON_SENTINEL if sentinel_count > 0 \
			else _REASON_NO_SAMPLE_YET
		return {"ok": false, "status_reason": reason, "sentinel_count": sentinel_count}

	var values := PackedFloat32Array()
	var ages := PackedFloat32Array()
	values.resize(sample_count)
	ages.resize(sample_count)
	var cursor := -1
	var held_count := 0
	for k in sample_count:
		var grid_t := start_s + float(k) / rate_hz
		while cursor + 1 < real.size() and float(real[cursor + 1]["t"]) <= grid_t:
			cursor += 1
		if cursor < 0:
			# Before the first real callback. No hold exists; never extrapolated.
			return {"ok": false, "status_reason": _REASON_NO_SAMPLE_YET,
				"sentinel_count": sentinel_count}
		var source: Dictionary = real[cursor]
		var age := maxf(0.0, grid_t - float(source["t"]))
		if age > max_obs_age_s:
			return {"ok": false, "status_reason": _REASON_STALE_SAMPLE,
				"sentinel_count": sentinel_count, "max_age_s": age}
		if age > 0.0:
			held_count += 1
		values[k] = transform(float(source["lux"]))
		ages[k] = age
	return {"ok": true, "values": values, "ages": ages, "sentinel_count": sentinel_count,
		"held_count": held_count}


## Full adapter entry point: raw callbacks -> `hexy/skill-window/1`.
##
## `config`: `window_id`, `session_id`, `trial_id`, `recording_group_id`,
## `samples` (raw callbacks), `start_s`, `rate_hz`, `sample_count`,
## `consent_state_open`, `consent_state_close`, `provenance`, `tensor_dir` or
## `tensor_ref`, optional `include_age_channel`, optional `max_obs_age_s`.
##
## OS permission + consent are checked at window open AND at window close; a
## revocation mid-window voids the window (§1).
static func build_window(config: Dictionary) -> Dictionary:
	var provenance := String(config.get("provenance", "live"))
	var fixture := provenance == "fixture"
	var open_state := String(config.get("consent_state_open", CONSENT_GRANTED))
	var close_state := String(config.get("consent_state_close", open_state))
	if not fixture and (open_state != CONSENT_GRANTED or close_state != CONSENT_GRANTED):
		return {"ok": false, "error": {"code": "consent_revoked"},
			"status_reason": "permission_denied"}

	var rate_hz := float(config.get("rate_hz", DEFAULT_RATE_HZ))
	var sample_count := int(config.get("sample_count", DEFAULT_SAMPLES))
	var start_s := float(config.get("start_s", 0.0))
	var max_age := float(config.get("max_obs_age_s", MAX_OBS_AGE_S))
	var grid := resample(config.get("samples", []) as Array, start_s, rate_hz, sample_count,
		max_age)
	if not bool(grid.get("ok", false)):
		return {"ok": false, "error": {"code": "window_voided"},
			"status_reason": String(grid.get("status_reason", "")),
			"sentinel_count": int(grid.get("sentinel_count", 0))}

	var builder: Script = skill_window
	if builder == null:
		return {"ok": false, "error": {"code": "skill_window_absent"},
			"status_reason": "skill_window_absent"}
	var include_age := bool(config.get("include_age_channel", false))
	var lux_values: PackedFloat32Array = grid["values"]
	var channels: Array = [channel_manifest(false)]
	var values := PackedFloat32Array(lux_values)
	if include_age:
		channels.append(channel_manifest(true))
		values.append_array(grid["ages"] as PackedFloat32Array)

	var channel_count := channels.size()
	var start_ns := int(start_s * 1e9)
	var span_ns := int(float(sample_count) / rate_hz * 1e9)
	var build_config := {
		"window_id": String(config.get("window_id", "")),
		"session_id": String(config.get("session_id", "")),
		"trial_id": String(config.get("trial_id", "")),
		"recording_group_id": String(config.get("recording_group_id", "")),
		"channels": channels,
		"values": values,
		"rate_hz": rate_hz,
		"provenance": provenance,
		"unit_fixture": bool(config.get("unit_fixture", fixture)),
		"selection": builder.selection(builder.POLICY_MAX_ACTIVITY, start_ns,
			start_ns + span_ns, start_ns, 1,
			builder.activity_score(values, channel_count, sample_count)),
		"capture_quality": {"status": "valid", "score": 1.0,
			"flags": ["held"] if int(grid.get("held_count", 0)) > 0 else []},
	}
	if config.has("tensor_ref"):
		build_config["tensor_ref"] = String(config["tensor_ref"])
	if config.has("tensor_dir"):
		build_config["tensor_dir"] = String(config["tensor_dir"])
	var built: Dictionary = builder.build(build_config)
	if not bool(built.get("ok", false)):
		return built
	built["ages"] = grid["ages"]
	built["sentinel_count"] = int(grid.get("sentinel_count", 0))
	built["clock_domain"] = CLOCK_DOMAIN
	return built
