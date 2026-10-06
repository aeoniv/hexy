class_name MagneticSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Magnetic field (type 2) -> `MagneticAdapter`, 3 channels. Never a heading.
## Provider seam: `func() -> Vector3` (microtesla).

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const _MagneticAdapter := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")

const LEVEL_SCALE := 100.0


func id() -> String:
	return "magnetic"


func label() -> String:
	return "Magnetic"


func glyph() -> String:
	return "⧉"


func channel_count() -> int:
	return 3


func family() -> String:
	return "continuous"


func _available() -> Dictionary:
	return {"ok": true, "reason": REASON_OK}


func _on_poll(elapsed_s: float) -> void:
	if not _accept_stamp(elapsed_s):
		return
	var field := Vector3.ZERO
	if has_provider():
		var reading: Variant = _provider.call()
		if typeof(reading) != TYPE_VECTOR3:
			return
		field = reading
	else:
		var field_v: Variant = MotionSeam.magnetometer()
		if not (field_v is Vector3):
			return  # absent (off screen, stale): no sample, never a zero
		field = field_v
	_ring.append({
		"sensor_timestamp_ns": stamp_ns(elapsed_s),
		"values": [field.x, field.y, field.z],
	})
	_level = clampf(field.length() / LEVEL_SCALE, 0.0, 1.0)


func part(rate_hz: float, samples: int) -> Dictionary:
	return _MagneticAdapter.build_window(_ring.duplicate(),
		{"rate_hz": rate_hz, "samples": samples})
