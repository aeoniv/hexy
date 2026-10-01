class_name ProximitySource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Proximity (Android type 8) -> `HexyProximityAdapter`, 1 channel,
## centimetres normalised by `max_range`. `on_change` (zero-order hold).
##
## Live feed: a `SensorCapture` session (ONE at a time, hence
## `needs_plugin_session()`). Provider seam: `func() -> float` distance in cm.

const _ProximityAdapter := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")

const ANDROID_TYPE := 8
const CONSENT_BODY := "body"

var _capture_rate_hz := 20.0
var _session_open := false
var _capture_error := ""
var _max_range := _ProximityAdapter.DEFAULT_MAX_RANGE


func id() -> String:
	return "proximity"


func label() -> String:
	return "Proximity"


func glyph() -> String:
	return "◍"


func channel_count() -> int:
	return 1


func family() -> String:
	return "on_change"


func needs_plugin_session() -> bool:
	return true


func consent_key() -> String:
	return CONSENT_BODY


func android_type() -> int:
	return ANDROID_TYPE


func capture_row() -> Dictionary:
	var capture := sensor_capture()
	if capture == null or not capture.has_method("sensors"):
		return {}
	for value in capture.call("sensors") as Array:
		if typeof(value) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = value
		if int(row.get("type", -1)) == android_type() \
				and String(row.get("disposition", "")) == "supported" \
				and String(row.get("registration_status", "registered")) == "registered":
			return row
	return {}


func _available() -> Dictionary:
	if has_provider():
		if not consent_granted():
			return _unavailable(REASON_CONSENT_MISSING)
		return {"ok": true, "reason": REASON_OK}
	var capture := sensor_capture()
	if capture == null:
		return _unavailable(REASON_PLUGIN_UNAVAILABLE)
	if capture.has_method("capabilities") \
			and not bool((capture.call("capabilities") as Dictionary).get("available", false)):
		return _unavailable(REASON_PLUGIN_UNAVAILABLE)
	if capture_row().is_empty():
		return _unavailable(REASON_NOT_ON_DEVICE)
	if not consent_granted():
		return _unavailable(REASON_CONSENT_MISSING)
	return {"ok": true, "reason": REASON_OK}


func _on_start(_elapsed_s: float) -> void:
	if has_provider():
		return
	var capture := sensor_capture()
	var row := capture_row()
	if capture == null or row.is_empty():
		return
	_max_range = maxf(float(row.get("max_range", _ProximityAdapter.DEFAULT_MAX_RANGE)), 0.01)
	if not capture.is_connected("sample_received", _on_capture_sample):
		capture.connect("sample_received", _on_capture_sample)
	var begun: Dictionary = capture.call("begin_capture", String(row["sensor_id"]),
		_capture_rate_hz) as Dictionary
	if not bool(begun.get("ok", true)):
		# The session never opened; say which code refused it rather than
		# letting the window void with a bare `no_sample_yet`.
		_capture_error = String(begun.get("code", begun.get("reason", "capture_refused")))
		if capture.is_connected("sample_received", _on_capture_sample):
			capture.disconnect("sample_received", _on_capture_sample)
		return
	_capture_error = ""
	_session_open = true


func _on_stop() -> void:
	var capture := sensor_capture()
	if capture == null:
		_session_open = false
		return
	if capture.is_connected("sample_received", _on_capture_sample):
		capture.disconnect("sample_received", _on_capture_sample)
	if _session_open:
		capture.call("stop", "complete")
	_session_open = false


func _on_capture_sample(sample: Dictionary) -> void:
	var values_value: Variant = sample.get("values", null)
	if typeof(values_value) != TYPE_ARRAY or (values_value as Array).is_empty():
		return
	var stamp_s := float(String(sample.get("sensor_timestamp_ns", "0")).to_int()) / NS_PER_S
	if not _accept_stamp(stamp_s):
		return
	_append(stamp_s, float((values_value as Array)[0]))


func _on_poll(elapsed_s: float) -> void:
	if not has_provider():
		return
	if not _accept_stamp(elapsed_s):
		return
	var reading: Variant = _provider.call()
	if typeof(reading) not in [TYPE_FLOAT, TYPE_INT]:
		return
	_append(elapsed_s, float(reading))


func _append(t: float, distance_cm: float) -> void:
	if distance_cm < 0.0:
		# The `-1` sentinel is never a sample.
		return
	_ring.append({"t": t, "distance_cm": distance_cm})
	_level = clampf(1.0 - clampf(distance_cm / _max_range, 0.0, 1.0), 0.0, 1.0)


func capture_error() -> String:
	return _capture_error


func diagnostic() -> Dictionary:
	var out := super.diagnostic()
	out["session"] = _session_open
	if _capture_error != "":
		out["capture_error"] = _capture_error
	if not has_provider():
		out["row"] = capture_row()
	return out


func part(rate_hz: float, samples: int) -> Dictionary:
	var start_s := _grid_start(rate_hz, samples)
	if not is_finite(start_s):
		return rejected("no_sample_yet", rate_hz, samples, [_ProximityAdapter.channel_manifest()])
	return normalize_status(_ProximityAdapter.build_window(_ring.duplicate(), start_s, samples,
		rate_hz, {"max_range": _max_range}))
