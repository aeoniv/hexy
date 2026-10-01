class_name WatcherMagneticSource
extends RefCounted

## v3 `watcher/features/magnetic/1` window adapter. Pure: raw samples come
## from `Input.get_magnetometer()`-shaped Dictionaries, read by the caller.
## An exact zero vector is `unverified_zero` (frozen doc 1.4). Heading is
## circular and is only ever represented as a sin/cos pair (frozen doc 3.1),
## never raw degrees, and is device-frame (not comparable across placements).
## `field_uT` is the newest-by-time sample's magnitude (defect 7): samples
## may arrive out of order, so this is computed from the time-sorted last
## sample, never array order.
##
## Raw sample shape: {"t": float, "mag": Vector3}.
## `Input` exposes no accuracy for the magnetometer, so `accuracy` is always
## null here (frozen doc: "null if not exposed").

const SCHEMA := "watcher/features/magnetic/1"
const DIM := 4
const DEFAULT_MAX_OBS_AGE_S := 5.0

const CONSENT_GRANTED := "granted"
const CONSENT_PERMISSION_DENIED := "permission_denied"
const CONSENT_SENSOR_ABSENT := "sensor_absent"


static func _heading_deg(mag: Vector3) -> float:
	return fposmod(rad_to_deg(atan2(-mag.x, -mag.y)), 360.0)


static func window(id: String, session_id: String, capability_id: String,
		ts_mono: float, receive_ts_mono: float, samples: Array,
		consent_state: String = CONSENT_GRANTED, fixture: bool = false,
		max_obs_age_s: float = DEFAULT_MAX_OBS_AGE_S) -> Dictionary:
	var source := "magnetic_fixture" if fixture else "magnetic"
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
		var mag: Vector3 = (s as Dictionary).get("mag", Vector3.ZERO)
		if mag == Vector3.ZERO:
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

	# Sort by time so "newest" is unambiguous regardless of arrival order
	# (defect 7 / unsorted-timestamp inputs).
	var sorted_valid: Array = valid.duplicate()
	sorted_valid.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))

	var mags: Array = []
	for s in sorted_valid:
		var mag: Vector3 = (s as Dictionary)["mag"]
		mags.append(mag.length())

	var last: Dictionary = sorted_valid[sorted_valid.size() - 1]
	var last_mag: Vector3 = last["mag"]
	var last_t: float = float(last.get("t", ts_mono))

	var last_sample_age_s: float = maxf(0.0, ts_mono - last_t)
	if last_sample_age_s > max_obs_age_s:
		return WatcherSourceCommon.make_observation({
			"id": id, "session_id": session_id, "capability_id": capability_id,
			"source": source, "provenance": provenance, "clock_domain": "godot_poll",
			"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
			"feature_schema": SCHEMA, "features": WatcherSourceCommon.zeros(DIM),
			"sample_count": sorted_valid.size(), "last_sample_age_s": last_sample_age_s,
			"quality": 0.0, "missing": true, "status_reason": "stale_sample",
		})

	var min_v: float = mags[0]
	var max_v: float = mags[0]
	for v in mags:
		min_v = minf(min_v, v)
		max_v = maxf(max_v, v)
	var field_uT: float = last_mag.length()
	var field_delta_uT: float = max_v - min_v
	var heading_rad: float = deg_to_rad(_heading_deg(last_mag))

	return WatcherSourceCommon.make_observation({
		"id": id, "session_id": session_id, "capability_id": capability_id,
		"source": source, "provenance": provenance, "clock_domain": "godot_poll",
		"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
		"feature_schema": SCHEMA,
		"features": [field_uT, field_delta_uT, sin(heading_rad), cos(heading_rad)],
		"sample_count": sorted_valid.size(), "last_sample_age_s": last_sample_age_s,
		"quality": 1.0, "missing": false,
	})
