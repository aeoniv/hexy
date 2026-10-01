class_name ContextAdapter
extends RefCounted

## P12 adapter: derived context channels for the ring (EPG wedges) and the
## clock cells (`lnv`). Two products, both `[1, T]` on the shared grid:
##
##   context.tilt_heading   rad, circular, from gravity (type 9) + gyro z (type 4)
##   context.clock_phase    [0,1), circular, one value held across the window
##
## TILT-HEADING IS NOT NORTH. It is the direction "down" points inside the
## device's own x-y plane: `atan2(g.y, g.x)`. Rotating the phone about the
## gravity axis (a yaw) leaves it unchanged; the magnetometer is never an
## input; no azimuth, bearing or declination exists here. When the phone is
## flat (`|g.xy|` below `FLAT_EPS`) the direction is undefined and the gyro
## z rate carries the last defined value forward (integration inside the
## window only). A window that is flat from its first grid point has no
## heading to carry and is refused (`tilt_undefined`) rather than defaulted.
##
## CLOCK PHASE is pure: the caller passes `seconds_of_day`; no `Time.*` read
## happens in this file. `phase(s) == phase(s + 86400)` and the value is
## declared `circular_sincos` so 23:59 and 00:01 sit next to each other.

const _MotionAdapter := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")

const ADAPTER_VERSION := "hexy/sensor-adapter/1"
const WINDOW_VERSION := "hexy/skill-window/1"
const LAYOUT := "CT"
const DTYPE := "float32"

const TILT_CHANNEL_ID := "context.tilt_heading"
const TILT_INPUT_ID := "sensor.gravity"
const GRAVITY_TYPE := 9
const GYRO_TYPE := 4
const TILT_UNIT := "rad"
const FLAT_EPS := 0.5 # m/s^2 of gravity in the x-y plane (~3 deg of tilt)

const CLOCK_CHANNEL_ID := "context.clock_phase"
const CLOCK_INPUT_ID := "clock.wall"
const CLOCK_UNIT := "day_fraction"
const SECONDS_PER_DAY := 86400.0

const DEFAULT_RATE_HZ := 32.0
const DEFAULT_SAMPLES := 64
const DEFAULT_MAX_GAP_S := 0.25

const REASON_NO_SAMPLE := "no_sample_yet"
const REASON_GAP := "gap_exceeds_max_gap_s"
const REASON_SPAN := "observed_span_too_short"
const REASON_ORDER := "non_monotonic_timestamps"
const REASON_CONFIG := "invalid_window_config"
const REASON_FLAT := "tilt_undefined"


static func tilt_channel(native_rate_hz: float = 0.0) -> Dictionary:
	return {
		"channel_id": TILT_CHANNEL_ID,
		"sensor_input_id": TILT_INPUT_ID,
		"android_sensor_type": GRAVITY_TYPE,
		"family": "continuous",
		"axis": "",
		"unit": TILT_UNIT,
		"native_rate_hz": float(native_rate_hz),
		"norm_hint": "none",
		"invariance": ["circular_sincos"],
		"age_channel": false,
	}


static func clock_channel() -> Dictionary:
	return {
		"channel_id": CLOCK_CHANNEL_ID,
		"sensor_input_id": CLOCK_INPUT_ID,
		"family": "on_change",
		"axis": "",
		"unit": CLOCK_UNIT,
		"native_rate_hz": 0.0,
		"norm_hint": "none",
		"invariance": ["circular_sincos"],
		"age_channel": false,
	}


## ------------------------------------------------------------ tilt-heading
## `gravity` and `gyro` are native callbacks `{"sensor_timestamp_ns", "values":
## [x, y, z]}`. Returns the raw adapter window shape (`status`, `tensor`).
static func build_tilt_window(gravity: Array, gyro: Array, config: Dictionary = {}) -> Dictionary:
	var rate_hz := float(config.get("rate_hz", DEFAULT_RATE_HZ))
	var count := int(config.get("samples", DEFAULT_SAMPLES))
	var max_gap_s := float(config.get("max_gap_s", DEFAULT_MAX_GAP_S))
	if not is_finite(rate_hz) or rate_hz <= 0.0 or count <= 0 \
			or not is_finite(max_gap_s) or max_gap_s <= 0.0:
		return _rejected(tilt_channel(), REASON_CONFIG, rate_hz, count)

	var g := _MotionAdapter._parse(gravity)
	if not bool(g.get("ok", false)):
		return _rejected(tilt_channel(), String(g["reason"]), rate_hz, count)
	var w := _MotionAdapter._parse(gyro)
	if not bool(w.get("ok", false)):
		return _rejected(tilt_channel(), String(w["reason"]), rate_hz, count)
	var g_times: Array = g["times"]
	var w_times: Array = w["times"]
	var g_rate := float(config.get("gravity_rate_hz", _MotionAdapter._estimate_rate(g_times)))
	var w_rate := float(config.get("gyro_rate_hz", _MotionAdapter._estimate_rate(w_times)))
	if g_times.size() < 2 or w_times.size() < 2:
		return _rejected(tilt_channel(g_rate), REASON_SPAN, rate_hz, count)

	var span_s := float(count - 1) / rate_hz
	var grid_end := minf(float(g_times[g_times.size() - 1]), float(w_times[w_times.size() - 1]))
	var grid_start := grid_end - span_s
	if float(g_times[0]) > grid_start + 1e-9 or float(w_times[0]) > grid_start + 1e-9:
		return _rejected(tilt_channel(g_rate), REASON_SPAN, rate_hz, count)
	for stream in [g_times, w_times]:
		var times: Array = stream
		for i in range(1, times.size()):
			var previous := float(times[i - 1])
			var current := float(times[i])
			if current <= previous:
				return _rejected(tilt_channel(g_rate), REASON_ORDER, rate_hz, count)
			if current <= grid_start:
				continue
			if previous >= grid_end:
				break
			if current - previous > max_gap_s:
				return _rejected(tilt_channel(g_rate), REASON_GAP, rate_hz, count)

	var g_series: Array = g["series"]
	var w_series: Array = w["series"]
	var g_pooled := g_rate > 2.0 * rate_hz
	var w_pooled := w_rate > 2.0 * rate_hz
	var half_bin := 0.5 / rate_hz
	var dt := 1.0 / rate_hz
	var tensor := PackedFloat32Array()
	tensor.resize(count)
	var last := NAN
	for t in count:
		var when := grid_start + float(t) / rate_hz
		var gx := _at(g_times, g_series[0], when, half_bin, g_pooled)
		var gy := _at(g_times, g_series[1], when, half_bin, g_pooled)
		var heading := NAN
		if sqrt(gx * gx + gy * gy) >= FLAT_EPS:
			heading = atan2(gy, gx)
		elif is_finite(last):
			# Flat: carry the last defined direction with the gyro z rate.
			var wz := _at(w_times, w_series[2], when, half_bin, w_pooled)
			heading = wrapf(last + wz * dt, -PI, PI)
		else:
			return _rejected(tilt_channel(g_rate), REASON_FLAT, rate_hz, count)
		tensor[t] = heading
		last = heading

	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": [tilt_channel(g_rate)],
		"samples": count,
		"rate_hz": rate_hz,
		"span_s": float(count) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"anti_aliased": g_pooled or w_pooled,
		"grid_start_s": grid_start,
		"grid_end_s": grid_end,
		"status": "ok",
		"status_reason": "",
	}


static func _at(times: Array, values: Array, when: float, half_bin: float, pooled: bool) -> float:
	if pooled:
		return _MotionAdapter._mean_pool(times, values, when - half_bin, when + half_bin, when)
	return _MotionAdapter._interpolate(times, values, when)


## ------------------------------------------------------------- clock phase
## Fraction of the day in [0, 1). Wraps: any whole number of days added to
## `seconds_of_day` gives the same phase; negative inputs wrap backwards.
static func clock_phase(seconds_of_day: float) -> float:
	if not is_finite(seconds_of_day):
		return NAN
	return fposmod(seconds_of_day, SECONDS_PER_DAY) / SECONDS_PER_DAY


## One value held across the whole window (`on_change`, no age channel).
static func build_clock_window(seconds_of_day: float, config: Dictionary = {}) -> Dictionary:
	var rate_hz := float(config.get("rate_hz", DEFAULT_RATE_HZ))
	var count := int(config.get("samples", DEFAULT_SAMPLES))
	if not is_finite(rate_hz) or rate_hz <= 0.0 or count <= 0:
		return _rejected(clock_channel(), REASON_CONFIG, rate_hz, count)
	var phase := clock_phase(seconds_of_day)
	if not is_finite(phase):
		return _rejected(clock_channel(), REASON_NO_SAMPLE, rate_hz, count)
	var tensor := PackedFloat32Array()
	tensor.resize(count)
	tensor.fill(phase)
	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": [clock_channel()],
		"samples": count,
		"rate_hz": rate_hz,
		"span_s": float(count) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"anti_aliased": false,
		"phase": phase,
		"status": "ok",
		"status_reason": "",
	}


static func _rejected(channel: Dictionary, reason: String, rate_hz: float, count: int) -> Dictionary:
	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": [channel],
		"samples": count,
		"rate_hz": rate_hz,
		"span_s": (float(count) / rate_hz) if rate_hz > 0.0 else 0.0,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": PackedFloat32Array(),
		"anti_aliased": false,
		"status": "rejected",
		"status_reason": reason,
	}
