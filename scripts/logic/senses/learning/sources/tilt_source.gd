class_name TiltSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Gravity (type 9) + gyro z -> `ContextAdapter.build_tilt_window`, 1 channel.
## THIS IS NOT NORTH: it is the direction "down" points in the device plane.
## Provider seam: `func() -> {"gravity": Vector3, "gyro": Vector3}`.

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const _ContextAdapter := preload("res://scripts/logic/senses/learning/adapters/context_adapter.gd")


func id() -> String:
	return "tilt"


func label() -> String:
	return "Tilt"


func glyph() -> String:
	return "◬"


func channel_count() -> int:
	return 1


func family() -> String:
	return "continuous"


func _available() -> Dictionary:
	return {"ok": true, "reason": REASON_OK}


func _on_poll(elapsed_s: float) -> void:
	if not _accept_stamp(elapsed_s):
		return
	var gravity := Vector3.ZERO
	var gyro := Vector3.ZERO
	if has_provider():
		var reading: Variant = _provider.call()
		if typeof(reading) != TYPE_DICTIONARY:
			return
		gravity = (reading as Dictionary).get("gravity", Vector3.ZERO)
		gyro = (reading as Dictionary).get("gyro", Vector3.ZERO)
	else:
		var gravity_v: Variant = MotionSeam.gravity()
		var gyro_v: Variant = MotionSeam.gyroscope()
		if not (gravity_v is Vector3 and gyro_v is Vector3):
			return  # absent (off screen, stale): no sample, never a zero
		gravity = gravity_v
		gyro = gyro_v
	_ring.append({
		"sensor_timestamp_ns": stamp_ns(elapsed_s),
		"values": [gravity.x, gravity.y, gravity.z],
		"gyro": [gyro.x, gyro.y, gyro.z],
	})
	_level = clampf(Vector2(gravity.x, gravity.y).length() / 9.80665, 0.0, 1.0)


func part(rate_hz: float, samples: int) -> Dictionary:
	var gravity: Array = []
	var gyro: Array = []
	for entry in _ring:
		var row: Dictionary = entry
		gravity.append({"sensor_timestamp_ns": row["sensor_timestamp_ns"], "values": row["values"]})
		gyro.append({"sensor_timestamp_ns": row["sensor_timestamp_ns"], "values": row["gyro"]})
	return _ContextAdapter.build_tilt_window(gravity, gyro,
		{"rate_hz": rate_hz, "samples": samples})
