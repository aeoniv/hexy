class_name PressureAdapter
extends RefCounted

## P8 adapter: Android barometer (type 6) -> skill_window/1.
##
## Family `continuous` (contract §1), identical resampling rules to the
## magnetometer: linear interpolation onto a fixed `rate_hz` grid, mean-pool
## anti-alias when the native rate exceeds 2x the grid, extrapolation
## forbidden, a gap longer than `max_gap_s` voids the window, and no callback
## yet is `no_sample_yet`. One channel, raw hectopascal; no altitude is
## derived and no sea-level reference is assumed.
##
## Honest absence: the A22 has no type 6 adapter at all. When the device
## inventory does not expose it, `inventory_disposition` reports
## `not_exposed` and `build_window_for_device` refuses. A synthesized,
## defaulted or substituted pressure stream is never produced.

const ADAPTER_VERSION := "hexy/sensor-adapter/1"
const WINDOW_VERSION := "hexy/skill-window/1"
const SENSOR_INPUT_ID := "sensor.pressure"
const ANDROID_SENSOR_TYPE := 6
const FAMILY := "continuous"
const UNIT := "hPa"
const CHANNEL_IDS := ["pressure.hpa"]
const AXES := [""]
const CHANNEL_COUNT := 1
const LAYOUT := "CT"
const DTYPE := "float32"
const DEFAULT_RATE_HZ := 5.0
const DEFAULT_SAMPLES := 40
const DEFAULT_MAX_GAP_S := 1.5
const NS_PER_S := 1_000_000_000.0

## Status reasons. `no_sample_yet` is the v3 §1.4 enum value reused verbatim.
const REASON_NO_SAMPLE := "no_sample_yet"
const REASON_GAP := "gap_exceeds_max_gap_s"
const REASON_SPAN := "observed_span_too_short"
const REASON_ARITY := "invalid_channel_arity"
const REASON_VALUE := "non_finite_sample"
const REASON_ORDER := "non_monotonic_timestamps"
const REASON_CONFIG := "invalid_window_config"
## Device honesty: the barometer is absent from the inventory entirely (A22),
## or present but with no usable public capture adapter.
const REASON_NOT_EXPOSED := "not_exposed"
const REASON_NOT_REGISTERED := "sensor_not_registered"


## Reads a `SensorCapture.sensors()` style inventory (rows carrying
## `input_id` / `type` / `disposition` / `registration_status`) and reports
## what this device actually offers. `disposition` is one of
## `available` | `not_exposed` | `not_registered`. Never guesses: an inventory
## without a type 6 row means the device has no barometer, and that is
## reported as such rather than papered over with a fabricated stream.
static func inventory_disposition(sensors: Array) -> Dictionary:
	var row: Dictionary = {}
	for value in sensors:
		if typeof(value) != TYPE_DICTIONARY:
			continue
		var candidate: Dictionary = value
		var type_matches := candidate.has("type") and int(candidate["type"]) == ANDROID_SENSOR_TYPE
		var id_matches := String(candidate.get("input_id", "")) == SENSOR_INPUT_ID
		if type_matches or id_matches:
			row = candidate
			break
	if row.is_empty():
		return {"available": false, "disposition": REASON_NOT_EXPOSED,
			"android_sensor_type": ANDROID_SENSOR_TYPE, "sensor_input_id": SENSOR_INPUT_ID,
			"reason": "This device exposes no Android type 6 pressure sensor."}
	if String(row.get("disposition", "")) != "supported":
		return {"available": false, "disposition": REASON_NOT_EXPOSED,
			"android_sensor_type": ANDROID_SENSOR_TYPE, "sensor_input_id": SENSOR_INPUT_ID,
			"reason": "The inventoried pressure sensor has no public capture adapter."}
	if String(row.get("registration_status", "")) != "registered":
		return {"available": false, "disposition": REASON_NOT_REGISTERED,
			"android_sensor_type": ANDROID_SENSOR_TYPE, "sensor_input_id": SENSOR_INPUT_ID,
			"reason": "The pressure sensor is inventoried but not registered."}
	return {"available": true, "disposition": "available",
		"android_sensor_type": ANDROID_SENSOR_TYPE, "sensor_input_id": SENSOR_INPUT_ID,
		"reason": ""}


## Device-gated entry point: refuses with an honest status before any
## resampling when the inventory has no usable barometer.
static func build_window_for_device(sensors: Array, samples: Array,
		config: Dictionary = {}) -> Dictionary:
	var disposition := inventory_disposition(sensors)
	if not bool(disposition.get("available", false)):
		var refusal := _rejected(String(disposition["disposition"]),
			float(config.get("rate_hz", DEFAULT_RATE_HZ)),
			int(config.get("samples", DEFAULT_SAMPLES)), 0.0)
		refusal["disposition"] = disposition
		return refusal
	var window := build_window(samples, config)
	window["disposition"] = disposition
	return window


static func channel_manifest(native_rate_hz: float = 0.0) -> Array:
	var out: Array = []
	for i in CHANNEL_COUNT:
		out.append({
			"channel_id": CHANNEL_IDS[i],
			"sensor_input_id": SENSOR_INPUT_ID,
			"android_sensor_type": ANDROID_SENSOR_TYPE,
			"family": FAMILY,
			"axis": AXES[i],
			"unit": UNIT,
			"native_rate_hz": float(native_rate_hz),
			"norm_hint": "robust_zscore",
			"invariance": ["time_warp"],
			"age_channel": false,
		})
	return out


## `samples` is an Array of native sensor callbacks, each
## `{"sensor_timestamp_ns": String|int, "values": [hpa]}` (extra fields are
## ignored). `config` accepts `rate_hz`, `samples`, `max_gap_s`,
## `native_rate_hz`. Returns a skill_window/1 Dictionary; on refusal `status`
## is `rejected` and `tensor` is empty.
static func build_window(samples: Array, config: Dictionary = {}) -> Dictionary:
	var rate_hz := float(config.get("rate_hz", DEFAULT_RATE_HZ))
	var count := int(config.get("samples", DEFAULT_SAMPLES))
	var max_gap_s := float(config.get("max_gap_s", DEFAULT_MAX_GAP_S))
	if not is_finite(rate_hz) or rate_hz <= 0.0 or count <= 0 \
			or not is_finite(max_gap_s) or max_gap_s <= 0.0:
		return _rejected(REASON_CONFIG, rate_hz, count, 0.0)

	var parsed := _parse(samples)
	if not bool(parsed.get("ok", false)):
		return _rejected(String(parsed["reason"]), rate_hz, count, 0.0)
	var times: Array = parsed["times"]
	var series: Array = parsed["series"]
	var native_rate := float(config.get("native_rate_hz", _estimate_rate(times)))

	if times.size() < 2:
		# One callback is not an interval; there is nothing to interpolate over.
		return _rejected(REASON_SPAN, rate_hz, count, native_rate)

	# Extrapolation is forbidden: the grid must be fully inside the observed
	# interval, so a short observation is refused rather than padded.
	var span_s := float(count - 1) / rate_hz
	var observed := float(times[times.size() - 1]) - float(times[0])
	if observed + 1e-9 < span_s:
		return _rejected(REASON_SPAN, rate_hz, count, native_rate)

	var grid_start := float(times[times.size() - 1]) - span_s
	for i in range(1, times.size()):
		var previous := float(times[i - 1])
		var current := float(times[i])
		if current <= previous:
			return _rejected(REASON_ORDER, rate_hz, count, native_rate)
		# Only gaps that overlap the selected grid can void the window.
		if current <= grid_start:
			continue
		if current - previous > max_gap_s:
			return _rejected(REASON_GAP, rate_hz, count, native_rate)

	var pooled := native_rate > 2.0 * rate_hz
	var tensor := PackedFloat32Array()
	tensor.resize(CHANNEL_COUNT * count)
	var half_bin := 0.5 / rate_hz
	for t in count:
		var when := grid_start + float(t) / rate_hz
		for c in CHANNEL_COUNT:
			var value := 0.0
			if pooled:
				value = _mean_pool(times, series[c], when - half_bin, when + half_bin, when)
			else:
				value = _interpolate(times, series[c], when)
			tensor[c * count + t] = value

	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": channel_manifest(native_rate),
		"samples": count,
		"rate_hz": rate_hz,
		"span_s": float(count) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"anti_aliased": pooled,
		"status": "ok",
		"status_reason": "",
	}


static func _parse(samples: Array) -> Dictionary:
	var times: Array = []
	var series: Array = [[]]
	for entry in samples:
		if typeof(entry) != TYPE_DICTIONARY:
			return {"ok": false, "reason": REASON_ARITY}
		var sample: Dictionary = entry
		var values_value: Variant = sample.get("values", null)
		if typeof(values_value) != TYPE_ARRAY or (values_value as Array).size() != CHANNEL_COUNT:
			return {"ok": false, "reason": REASON_ARITY}
		var stamp := _timestamp_s(sample.get("sensor_timestamp_ns", null))
		if not is_finite(stamp):
			return {"ok": false, "reason": REASON_VALUE}
		times.append(stamp)
		for c in CHANNEL_COUNT:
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


## Anti-alias: average every native sample whose timestamp falls in the grid
## bin. An empty bin (possible near the edges) falls back to interpolation —
## never to a substituted default.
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


static func _rejected(reason: String, rate_hz: float, count: int, native_rate: float) -> Dictionary:
	return {
		"version": WINDOW_VERSION,
		"adapter_version": ADAPTER_VERSION,
		"channels": channel_manifest(native_rate),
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
