extends RefCounted

## Event-family sensor adapter for `hexy/skill-contract/1` (P5).
##
## Members: step_detector(18), significant_motion(17), tilt(22), stationary(29),
## motion_detect(30). Events are rendered as a **rate channel**: the count of
## events falling inside a fixed grid bin divided by the bin duration. Rates are
## never interpolated, never held forward and never extrapolated.
##
## Missing vs zero: once the sensor is confirmed registered, a bin with no events
## is a valid `0.0` events/s. `sample_count == 0` over the whole window is a real
## observation, not missing data. An unregistered/unconfirmed sensor produces no
## window at all: the window is rejected with `no_sample_yet`.
##
## Clock domain is `elapsed_realtime` only; `godot_poll` sources may not be mixed
## into an event window. Consent is `BODY`, plus `ACTIVITY_RECOGNITION` where
## Android requires it (step sensors). Consent and permission are checked at
## window open **and** at window close; a revocation mid-window voids the window.

const WINDOW_VERSION := "hexy/skill-window/1"
const CHANNEL_VERSION := "hexy/channel-manifest/1"
const FAMILY := "event"
const UNIT := "events_per_second"
const LAYOUT := "CT"
const DTYPE := "float32"
const CLOCK_DOMAIN := "elapsed_realtime"
const NATIVE_RATE_HZ := 0.0
const NORM_HINT := "robust_zscore"
const MAX_SAMPLES := 4096
const MAX_RATE_HZ := 100.0

const STATUS_OK := "ok"
const STATUS_REJECTED := "rejected"

# sensor_input_id -> descriptor. `activity_recognition` marks the rows where
# Android gates the sensor behind ACTIVITY_RECOGNITION (the step sensors).
const SENSORS := {
	"sensor.step_detector": {
		"android_sensor_type": 18, "channel_id": "step_detector.rate",
		"activity_recognition": true,
	},
	"sensor.significant_motion": {
		"android_sensor_type": 17, "channel_id": "significant_motion.rate",
		"activity_recognition": false,
	},
	"sensor.tilt_detector": {
		"android_sensor_type": 22, "channel_id": "tilt_detector.rate",
		"activity_recognition": false,
	},
	"sensor.stationary_detect": {
		"android_sensor_type": 29, "channel_id": "stationary_detect.rate",
		"activity_recognition": false,
	},
	"sensor.motion_detect": {
		"android_sensor_type": 30, "channel_id": "motion_detect.rate",
		"activity_recognition": false,
	},
}

# Registration values that count as "confirmed registered". Anything else means
# the adapter has no evidence a callback could ever have arrived.
const CONFIRMED_REGISTRATION := ["registered", "registered_validated"]


static func supports(sensor_input_id: String) -> bool:
	return SENSORS.has(sensor_input_id)


static func members() -> Array:
	var ids: Array = SENSORS.keys()
	ids.sort()
	return ids


static func channel_manifest(sensor_input_id: String) -> Dictionary:
	if not SENSORS.has(sensor_input_id):
		return {}
	var row: Dictionary = SENSORS[sensor_input_id]
	return {
		"version": CHANNEL_VERSION,
		"channel_id": String(row["channel_id"]),
		"sensor_input_id": sensor_input_id,
		"android_sensor_type": int(row["android_sensor_type"]),
		"family": FAMILY,
		"axis": "",
		"unit": UNIT,
		"native_rate_hz": NATIVE_RATE_HZ,
		"norm_hint": NORM_HINT,
		"invariance": ["time_warp"],
		"age_channel": false,
	}


## Consent keys this sensor requires, in a stable order.
static func required_consent(sensor_input_id: String) -> Array:
	if not SENSORS.has(sensor_input_id):
		return []
	var keys: Array = ["body"]
	var row: Dictionary = SENSORS[sensor_input_id]
	if bool(row["activity_recognition"]):
		keys.append("activity_recognition")
	return keys


## Build a `hexy/skill-window/1` from an event stream.
##
## request:
##   sensor_input_id : String
##   samples         : int   (T grid bins)
##   rate_hz         : float (grid rate; bin duration = 1 / rate_hz)
##   window_start_ns : int   (elapsed_realtime, inclusive)
##   events          : Array of Dictionary or int; each carries
##                     `sensor_timestamp_ns` (String or int, elapsed_realtime)
##   registration    : String or Dictionary {status: ...}
##   clock_domain    : String, default "elapsed_realtime"
##   consent_open / consent_close     : Dictionary {key: bool}
##   permission_open / permission_close : String ("granted" / "not_applicable" / ...)
static func build_window(request: Dictionary) -> Dictionary:
	var sensor_input_id := String(request.get("sensor_input_id", ""))
	if not SENSORS.has(sensor_input_id):
		return _reject(sensor_input_id, 0, 0.0, "unsupported_event_sensor")
	var samples := int(request.get("samples", 0))
	var rate_hz := float(request.get("rate_hz", 0.0))
	if samples <= 0 or samples > MAX_SAMPLES or not is_finite(rate_hz) \
			or rate_hz <= 0.0 or rate_hz > MAX_RATE_HZ:
		return _reject(sensor_input_id, samples, rate_hz, "invalid_window_request")
	var clock_domain := String(request.get("clock_domain", CLOCK_DOMAIN))
	if clock_domain != CLOCK_DOMAIN:
		return _reject(sensor_input_id, samples, rate_hz, "clock_domain_mismatch")
	var window_start_ns := int(request.get("window_start_ns", -1))
	if window_start_ns < 0:
		return _reject(sensor_input_id, samples, rate_hz, "invalid_window_request")

	# Registration must be confirmed before a zero rate can mean zero.
	var registration_value: Variant = request.get("registration", "")
	var registration := ""
	if typeof(registration_value) == TYPE_DICTIONARY:
		var registration_row: Dictionary = registration_value
		registration = String(registration_row.get("status", ""))
	else:
		registration = String(registration_value)
	if not CONFIRMED_REGISTRATION.has(registration):
		return _reject(sensor_input_id, samples, rate_hz, "no_sample_yet")

	# Permission + consent at window open AND at window close.
	var needed: Array = required_consent(sensor_input_id)
	var consent_open: Dictionary = _as_dict(request.get("consent_open", request.get("consent", {})))
	var consent_close: Dictionary = _as_dict(request.get("consent_close", consent_open))
	for key in needed:
		if not bool(consent_open.get(key, false)):
			return _reject(sensor_input_id, samples, rate_hz, "sensor_consent_required")
	for key in needed:
		if not bool(consent_close.get(key, false)):
			return _reject(sensor_input_id, samples, rate_hz, "consent_revoked_mid_window")
	var permission_open := String(request.get("permission_open",
		request.get("permission_status", "not_applicable")))
	var permission_close := String(request.get("permission_close", permission_open))
	if not permission_open in ["granted", "not_applicable"]:
		return _reject(sensor_input_id, samples, rate_hz, "sensor_permission_required")
	if not permission_close in ["granted", "not_applicable"]:
		return _reject(sensor_input_id, samples, rate_hz, "permission_revoked_mid_window")

	var bin_ns := int(round(1_000_000_000.0 / rate_hz))
	if bin_ns <= 0:
		return _reject(sensor_input_id, samples, rate_hz, "invalid_window_request")
	var bin_seconds := float(bin_ns) / 1_000_000_000.0
	var window_end_ns := window_start_ns + bin_ns * samples

	var counts := PackedInt32Array()
	counts.resize(samples)
	var events_value: Variant = request.get("events", [])
	if typeof(events_value) != TYPE_ARRAY:
		return _reject(sensor_input_id, samples, rate_hz, "invalid_event_stream")
	var in_window := 0
	var last_ts := -1
	for event_value in events_value as Array:
		var ts := _event_timestamp_ns(event_value)
		if ts < 0:
			return _reject(sensor_input_id, samples, rate_hz, "invalid_event_stream")
		if ts < last_ts:
			return _reject(sensor_input_id, samples, rate_hz, "non_monotonic_event")
		last_ts = ts
		if ts < window_start_ns or ts >= window_end_ns:
			continue  # outside the window; never folded into an edge bin
		var index := int((ts - window_start_ns) / bin_ns)
		if index < 0 or index >= samples:
			continue
		counts[index] = counts[index] + 1
		in_window += 1

	var tensor := PackedFloat32Array()
	tensor.resize(samples)
	for i in range(samples):
		tensor[i] = float(counts[i]) / bin_seconds  # no events -> honest 0.0 rate

	var window := _base_window(sensor_input_id, samples, rate_hz)
	window["tensor"] = tensor
	window["status"] = STATUS_OK
	window["status_reason"] = ""
	window["event_counts"] = counts
	window["sample_count"] = in_window
	window["window_start_ns"] = window_start_ns
	window["window_end_ns"] = window_end_ns
	window["bin_duration_s"] = bin_seconds
	window["registration"] = registration
	return window


## Label-independent activity for `max_activity_v1`: for event channels the
## activity of a candidate span is the event count in that span (spec 2).
static func activity_score(window: Dictionary, start_index: int, span: int) -> float:
	if String(window.get("status", "")) != STATUS_OK:
		return 0.0
	var counts: PackedInt32Array = window.get("event_counts", PackedInt32Array())
	var total := 0
	for i in range(maxi(0, start_index), mini(counts.size(), start_index + span)):
		total += counts[i]
	return float(total)


static func _event_timestamp_ns(event_value: Variant) -> int:
	if typeof(event_value) == TYPE_DICTIONARY:
		var event: Dictionary = event_value
		if event.has("sensor_timestamp_ns"):
			return _timestamp_ns(event["sensor_timestamp_ns"])
		if event.has("timestamp_ns"):
			return _timestamp_ns(event["timestamp_ns"])
		return -1
	return _timestamp_ns(event_value)


static func _timestamp_ns(raw: Variant) -> int:
	match typeof(raw):
		TYPE_INT:
			var as_int := int(raw)
			return as_int if as_int >= 0 else -1
		TYPE_FLOAT:
			var as_float := float(raw)
			if not is_finite(as_float) or as_float < 0.0:
				return -1
			return int(as_float)
		TYPE_STRING:
			var text := String(raw)
			if text.is_empty() or not text.is_valid_int():
				return -1
			var parsed := text.to_int()
			return parsed if parsed >= 0 else -1
		_:
			return -1


static func _as_dict(value: Variant) -> Dictionary:
	return value if typeof(value) == TYPE_DICTIONARY else {}


static func _base_window(sensor_input_id: String, samples: int, rate_hz: float) -> Dictionary:
	var channels: Array = []
	var manifest := channel_manifest(sensor_input_id)
	if not manifest.is_empty():
		channels.append(manifest)
	return {
		"version": WINDOW_VERSION,
		"channels": channels,
		"samples": samples,
		"rate_hz": rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": PackedFloat32Array(),
		"status": STATUS_REJECTED,
		"status_reason": "",
		"family": FAMILY,
		"clock_domain": CLOCK_DOMAIN,
		"sample_count": 0,
		"event_counts": PackedInt32Array(),
	}


static func _reject(sensor_input_id: String, samples: int, rate_hz: float,
		reason: String) -> Dictionary:
	var window := _base_window(sensor_input_id, maxi(samples, 0), maxf(rate_hz, 0.0))
	window["status"] = STATUS_REJECTED
	window["status_reason"] = reason
	return window
