class_name MotionSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Accelerometer (type 1) + gyroscope (type 4) -> `MotionAdapter`, 6 channels.
## Live feed: `Input.get_accelerometer()` / `Input.get_gyroscope()`.
## Provider seam: `func() -> {"accel": Vector3, "gyro": Vector3}`.

const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const _MotionAdapter := preload("res://scripts/logic/senses/learning/adapters/motion_adapter.gd")

const GRAVITY_MAGNITUDE := 9.80665
const LEVEL_SCALE := 20.0
const GYRO_SCALE := 3.0
const LEVEL_DECAY := 0.92


func id() -> String:
	return "motion"


func label() -> String:
	return "Motion"


func glyph() -> String:
	return "◉"


func channel_count() -> int:
	return 6


func family() -> String:
	return "continuous"


## The live Input feed always exists, so motion is never `no_provider`.
func _available() -> Dictionary:
	return {"ok": true, "reason": REASON_OK}


func _on_poll(elapsed_s: float) -> void:
	if not _accept_stamp(elapsed_s):
		return
	var accel := Vector3.ZERO
	var gyro := Vector3.ZERO
	if has_provider():
		var reading: Variant = _provider.call()
		if typeof(reading) != TYPE_DICTIONARY:
			return
		accel = (reading as Dictionary).get("accel", Vector3.ZERO)
		gyro = (reading as Dictionary).get("gyro", Vector3.ZERO)
	else:
		var accel_v: Variant = MotionSeam.accelerometer()
		var gyro_v: Variant = MotionSeam.gyroscope()
		if not (accel_v is Vector3 and gyro_v is Vector3):
			return  # absent (off screen, stale): no sample, never a zero
		accel = accel_v
		gyro = gyro_v
	_ring.append({
		"sensor_timestamp_ns": stamp_ns(elapsed_s),
		"values": [accel.x, accel.y, accel.z],
		"gyro": [gyro.x, gyro.y, gyro.z],
	})
	# A hand gesture is mostly ROTATION: a wave barely changes |a| but swings the
	# gyro by several rad/s. The onset gate reads level() once per frame, so a
	# single-sample level flickers under the threshold between peaks. Peak-hold
	# with decay turns the spiky signal into an envelope the gate can follow.
	var linear := absf(accel.length() - GRAVITY_MAGNITUDE) / LEVEL_SCALE
	var turning := gyro.length() / GYRO_SCALE
	_level = clampf(maxf(maxf(linear, turning), _level * LEVEL_DECAY), 0.0, 1.0)


func part(rate_hz: float, samples: int) -> Dictionary:
	var accel: Array = []
	var gyro: Array = []
	for entry in _ring:
		var row: Dictionary = entry
		accel.append({"sensor_timestamp_ns": row["sensor_timestamp_ns"], "values": row["values"]})
		gyro.append({"sensor_timestamp_ns": row["sensor_timestamp_ns"], "values": row["gyro"]})
	return _MotionAdapter.build_window(accel, gyro, {"rate_hz": rate_hz, "samples": samples})


## The motion level is already a peak-hold envelope of movement.
func activity() -> float:
	return level()
