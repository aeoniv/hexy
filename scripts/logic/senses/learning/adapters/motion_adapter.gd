class_name MotionAdapter
extends RefCounted

## P11 adapter: Android accelerometer (type 1) + gyroscope (type 4) ->
## one `continuous` 6-channel skill_window/1 on the shared 32 Hz grid.
##
## Two native streams, one grid. Each stream is resampled independently with
## the §1 `continuous` rules (linear interpolation, mean-pool anti-alias when
## native > 2x grid, extrapolation forbidden, gap > `max_gap_s` voids the
## window), then stacked accel-first. The grid ends at the EARLIER of the two
## last timestamps so no grid point is ever outside either observed interval.
##
## Values stay raw SI (m/s^2, rad/s). No gravity removal, no orientation,
## no heading: normalization and invariances belong to the skill. The legacy
## motion lesson (`motion_capture.gd`, 9-channel `motion.temporal.v1`) is not
## touched and not read by this file (contract §1a, P4 untouched).

const ADAPTER_VERSION := "hexy/sensor-adapter/1"
const WINDOW_VERSION := "hexy/skill-window/1"
const FAMILY := "continuous"
const LAYOUT := "CT"
const DTYPE := "float32"

const ACCEL_INPUT_ID := "sensor.accelerometer"
const GYRO_INPUT_ID := "sensor.gyroscope"
const ACCEL_TYPE := 1
const GYRO_TYPE := 4
const ACCEL_UNIT := "m_s2"
const GYRO_UNIT := "rad_s"
const AXES := ["x", "y", "z"]
const CHANNEL_IDS := ["accel.x", "accel.y", "accel.z", "gyro.x", "gyro.y", "gyro.z"]
const CHANNEL_COUNT := 6
const AXES_PER_STREAM := 3

## Contract §1a: one 32 Hz grid, T = 64 (2 s), 50 Hz native mean-pooled.
const DEFAULT_RATE_HZ := 32.0
const DEFAULT_SAMPLES := 64
const DEFAULT_MAX_GAP_S := 0.25
const NS_PER_S := 1_000_000_000.0

const REASON_NO_SAMPLE := "no_sample_yet"
const REASON_GAP := "gap_exceeds_max_gap_s"
const REASON_SPAN := "observed_span_too_short"
const REASON_ARITY := "invalid_channel_arity"
const REASON_VALUE := "non_finite_sample"
const REASON_ORDER := "non_monotonic_timestamps"
const REASON_CONFIG := "invalid_window_config"


static func channel_manifest(accel_rate_hz: float = 0.0, gyro_rate_hz: float = 0.0) -> Array:
	var out: Array = []
	for i in AXES_PER_STREAM:
		out.append(_channel(CHANNEL_IDS[i], ACCEL_INPUT_ID, ACCEL_TYPE, AXES[i], ACCEL_UNIT,
			accel_rate_hz))
	for i in AXES_PER_STREAM:
		out.append(_channel(CHANNEL_IDS[AXES_PER_STREAM + i], GYRO_INPUT_ID, GYRO_TYPE, AXES[i],
			GYRO_UNIT, gyro_rate_hz))
	return out


static func _channel(id: String, input_id: String, android_type: int, axis: String,
		unit: String, native_rate_hz: float) -> Dictionary:
	return {
		"channel_id": id,
		"sensor_input_id": input_id,
		"android_sensor_type": android_type,
		"family": FAMILY,
		"axis": axis,
		"unit": unit,
		"native_rate_hz": float(native_rate_hz),
		"norm_hint": "robust_zscore",
		"invariance": ["time_warp"],
		"age_channel": false,
	}


## `accel` and `gyro` are Arrays of native callbacks, each
## `{"sensor_timestamp_ns": String|int, "values": [x, y, z]}` (extra fields
## ignored; the plugin's SensorCapture sample JSON qualifies as-is).
## `config`: `rate_hz`, `samples`, `max_gap_s`, `accel_rate_hz`, `gyro_rate_hz`.
static func build_window(accel: Array, gyro: Array, config: Dictionary = {}) -> Dictionary:
	var rate_hz := float(config.get("rate_hz", DEFAULT_RATE_HZ))
	var count := int(config.get("samples", DEFAULT_SAMPLES))
	var max_gap_s := float(config.get("max_gap_s", DEFAULT_MAX_GAP_S))
	if not is_finite(rate_hz) or rate_hz <= 0.0 or count <= 0 \
			or not is_finite(max_gap_s) or max_gap_s <= 0.0:
		return _rejected(REASON_CONFIG, rate_hz, count, 0.0, 0.0)

	var a := _parse(accel)
	if not bool(a.get("ok", false)):
		return _rejected(String(a["reason"]), rate_hz, count, 0.0, 0.0)
	var g := _parse(gyro)
	if not bool(g.get("ok", false)):
		return _rejected(String(g["reason"]), rate_hz, count, 0.0, 0.0)
	var a_times: Array = a["times"]
	var g_times: Array = g["times"]
	var a_rate := float(config.get("accel_rate_hz", _estimate_rate(a_times)))
	var g_rate := float(config.get("gyro_rate_hz", _estimate_rate(g_times)))

	if a_times.size() < 2 or g_times.size() < 2:
		return _rejected(REASON_SPAN, rate_hz, count, a_rate, g_rate)

	# The grid must lie inside BOTH observed intervals: end at the earlier
	# last stamp, and require both starts to be at or before grid_start.
	var span_s := float(count - 1) / rate_hz
	var grid_end := minf(float(a_times[a_times.size() - 1]), float(g_times[g_times.size() - 1]))
	var grid_start := grid_end - span_s
	if float(a_times[0]) > grid_start + 1e-9 or float(g_times[0]) > grid_start + 1e-9:
		return _rejected(REASON_SPAN, rate_hz, count, a_rate, g_rate)

	for stream in [a_times, g_times]:
		var times: Array = stream
		for i in range(1, times.size()):
			var previous := float(times[i - 1])
			var current := float(times[i])
			if current <= previous:
				return _rejected(REASON_ORDER, rate_hz, count, a_rate, g_rate)
			if current <= grid_start:
				continue
			if previous >= grid_end:
				break
			if current - previous > max_gap_s:
				return _rejected(REASON_GAP, rate_hz, count, a_rate, g_rate)

	var tensor := PackedFloat32Array()
	tensor.resize(CHANNEL_COUNT * count)
	var a_pooled := _fill(tensor, 0, a_times, a["series"], a_rate, rate_hz, count, grid_start)
	var g_pooled := _fill(tensor, AXES_PER_STREAM, g_times, g["series"], g_rate, rate_hz, count,
		grid_start)

	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": channel_manifest(a_rate, g_rate),
		"samples": count,
		"rate_hz": rate_hz,
		"span_s": float(count) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"anti_aliased": a_pooled or g_pooled,
		"grid_start_s": grid_start,
		"grid_end_s": grid_end,
		"status": "ok",
		"status_reason": "",
	}


static func _fill(tensor: PackedFloat32Array, channel_offset: int, times: Array, series: Array,
		native_rate: float, rate_hz: float, count: int, grid_start: float) -> bool:
	var pooled := native_rate > 2.0 * rate_hz
	var half_bin := 0.5 / rate_hz
	for t in count:
		var when := grid_start + float(t) / rate_hz
		for c in AXES_PER_STREAM:
			var value := 0.0
			if pooled:
				value = _mean_pool(times, series[c], when - half_bin, when + half_bin, when)
			else:
				value = _interpolate(times, series[c], when)
			tensor[(channel_offset + c) * count + t] = value
	return pooled


static func _parse(samples: Array) -> Dictionary:
	var times: Array = []
	var series: Array = [[], [], []]
	for entry in samples:
		if typeof(entry) != TYPE_DICTIONARY:
			return {"ok": false, "reason": REASON_ARITY}
		var sample: Dictionary = entry
		var values_value: Variant = sample.get("values", null)
		if typeof(values_value) != TYPE_ARRAY or (values_value as Array).size() != AXES_PER_STREAM:
			return {"ok": false, "reason": REASON_ARITY}
		var stamp := _timestamp_s(sample.get("sensor_timestamp_ns", null))
		if not is_finite(stamp):
			return {"ok": false, "reason": REASON_VALUE}
		times.append(stamp)
		for c in AXES_PER_STREAM:
			var raw: Variant = (values_value as Array)[c]
			if typeof(raw) not in [TYPE_FLOAT, TYPE_INT]:
				return {"ok": false, "reason": REASON_VALUE}
			var number := float(raw)
			if not is_finite(number):
				return {"ok": false, "reason": REASON_VALUE}
			(series[c] as Array).append(number)
	if times.is_empty():
		return {"ok": false, "reason": REASON_NO_SAMPLE}
	return {"ok": true, "times": times, "series": series}


static func _timestamp_s(value: Variant) -> float:
	match typeof(value):
		TYPE_STRING, TYPE_STRING_NAME:
			var text := String(value)
			if not text.is_valid_int():
				return NAN
			return float(text.to_int()) / NS_PER_S
		TYPE_INT, TYPE_FLOAT:
			return float(value) / NS_PER_S
		_:
			return NAN


static func _estimate_rate(times: Array) -> float:
	if times.size() < 2:
		return 0.0
	var deltas: Array = []
	for i in range(1, times.size()):
		deltas.append(float(times[i]) - float(times[i - 1]))
	deltas.sort()
	var median := float(deltas[deltas.size() / 2])
	if median <= 0.0:
		return 0.0
	return 1.0 / median


static func _interpolate(times: Array, values: Array, when: float) -> float:
	var last := times.size() - 1
	if when <= float(times[0]):
		return float(values[0])
	if when >= float(times[last]):
		return float(values[last])
	var low := 0
	var high := last
	while high - low > 1:
		var mid := (low + high) / 2
		if float(times[mid]) <= when:
			low = mid
		else:
			high = mid
	var t0 := float(times[low])
	var t1 := float(times[high])
	var span := t1 - t0
	if span <= 0.0:
		return float(values[low])
	var alpha := (when - t0) / span
	return float(values[low]) + alpha * (float(values[high]) - float(values[low]))


static func _mean_pool(times: Array, values: Array, from_s: float, to_s: float, when: float) -> float:
	var total := 0.0
	var n := 0
	for i in times.size():
		var stamp := float(times[i])
		if stamp < from_s:
			continue
		if stamp >= to_s:
			break
		total += float(values[i])
		n += 1
	if n == 0:
		return _interpolate(times, values, when)
	return total / float(n)


static func _rejected(reason: String, rate_hz: float, count: int, a_rate: float,
		g_rate: float) -> Dictionary:
	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": channel_manifest(a_rate, g_rate),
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
