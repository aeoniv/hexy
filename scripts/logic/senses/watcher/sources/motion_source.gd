class_name WatcherMotionSource
extends RefCounted

## v3 `watcher/features/motion/1` window adapter. Pure: raw samples come
## from `Senses.telemetry_from_input()`-shaped Dictionaries (accelerometer,
## gravity, gyroscope), read by the caller, not here. An exact zero
## accelerometer OR gravity vector is `unverified_zero` (frozen doc 1.4 /
## defect 8): Godot returns `Vector3.ZERO` when a sensor is absent, and a
## still phone still reports non-zero gravity, so a zero gravity reading is
## never a physical "no motion" verdict -- it is dropped from the window.
##
## Raw sample shape: {"t": float, "accel": Vector3, "gravity": Vector3, "gyro": Vector3}.
## Accel + gyro + gravity are one fused source per the frozen doc (0.1 #4):
## correlated inputs are not independent witnesses.

const SCHEMA := "watcher/features/motion/1"
const DIM := 5
const DEFAULT_MAX_OBS_AGE_S := 5.0

const CONSENT_GRANTED := "granted"
const CONSENT_PERMISSION_DENIED := "permission_denied"
const CONSENT_SENSOR_ABSENT := "sensor_absent"


static func window(id: String, session_id: String, capability_id: String,
		ts_mono: float, receive_ts_mono: float, samples: Array,
		consent_state: String = CONSENT_GRANTED, fixture: bool = false,
		max_obs_age_s: float = DEFAULT_MAX_OBS_AGE_S) -> Dictionary:
	var source := "motion_fixture" if fixture else "motion"
	var provenance := "fixture" if fixture else "live"

	if not fixture and consent_state != CONSENT_GRANTED:
		var reason := "permission_denied" if consent_state == CONSENT_PERMISSION_DENIED else "sensor_absent"
		return WatcherSourceCommon.make_observation({
			"id": id, "session_id": session_id, "capability_id": capability_id,
			"source": source, "provenance": provenance, "clock_domain": "godot_poll",
			"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
			"feature_schema": SCHEMA, "features": WatcherSourceCommon.zeros(DIM),
			"sample_count": samples.size(), "quality": 0.0, "missing": true,
			"status_reason": reason,
		})

	var valid: Array = []
	var any_zero := false
	for s in samples:
		var accel: Vector3 = (s as Dictionary).get("accel", Vector3.ZERO)
		var gravity: Vector3 = (s as Dictionary).get("gravity", Vector3.ZERO)
		if accel == Vector3.ZERO or gravity == Vector3.ZERO:
			any_zero = true
			continue
		valid.append(s)

	if valid.is_empty():
		return WatcherSourceCommon.make_observation({
			"id": id, "session_id": session_id, "capability_id": capability_id,
			"source": source, "provenance": provenance, "clock_domain": "godot_poll",
			"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
			"feature_schema": SCHEMA, "features": WatcherSourceCommon.zeros(DIM),
			"sample_count": samples.size(), "quality": 0.0, "missing": true,
			"status_reason": "unverified_zero" if any_zero else WatcherSourceCommon.missing_reason(samples.size()),
		})

	var lin_lens: Array = []
	var gyro_lens: Array = []
	var last_gravity: Vector3 = Vector3.ZERO
	var last_t: float = -1.0
	for s in valid:
		var accel: Vector3 = (s as Dictionary).get("accel", Vector3.ZERO)
		var gravity: Vector3 = (s as Dictionary).get("gravity", Vector3.ZERO)
		var gyro: Vector3 = (s as Dictionary).get("gyro", Vector3.ZERO)
		lin_lens.append((accel - gravity).length())
		gyro_lens.append(gyro.length())
		var t: float = float((s as Dictionary).get("t", ts_mono))
		if t >= last_t:
			last_t = t
			last_gravity = gravity

	var last_sample_age_s: float = maxf(0.0, ts_mono - last_t)
	if last_sample_age_s > max_obs_age_s:
		return WatcherSourceCommon.make_observation({
			"id": id, "session_id": session_id, "capability_id": capability_id,
			"source": source, "provenance": provenance, "clock_domain": "godot_poll",
			"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
			"feature_schema": SCHEMA, "features": WatcherSourceCommon.zeros(DIM),
			"sample_count": valid.size(), "last_sample_age_s": last_sample_age_s,
			"quality": 0.0, "missing": true, "status_reason": "stale_sample",
		})

	var lin_rms := 0.0
	var lin_peak := 0.0
	for v in lin_lens:
		lin_rms += v * v
		lin_peak = maxf(lin_peak, v)
	lin_rms = sqrt(lin_rms / lin_lens.size())

	var gyro_rms := 0.0
	var gyro_peak := 0.0
	for v in gyro_lens:
		gyro_rms += v * v
		gyro_peak = maxf(gyro_peak, v)
	gyro_rms = sqrt(gyro_rms / gyro_lens.size())

	var tilt_deg := 0.0
	if last_gravity != Vector3.ZERO:
		var down := Vector3(0.0, -1.0, 0.0)
		var cos_a: float = clampf(last_gravity.normalized().dot(down), -1.0, 1.0)
		tilt_deg = rad_to_deg(acos(cos_a))

	return WatcherSourceCommon.make_observation({
		"id": id, "session_id": session_id, "capability_id": capability_id,
		"source": source, "provenance": provenance, "clock_domain": "godot_poll",
		"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
		"feature_schema": SCHEMA,
		"features": [lin_rms, lin_peak, gyro_rms, gyro_peak, tilt_deg],
		"sample_count": valid.size(), "last_sample_age_s": last_sample_age_s,
		"quality": 1.0, "missing": false,
	})
