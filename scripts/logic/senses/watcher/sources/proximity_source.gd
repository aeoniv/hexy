class_name WatcherProximitySource
extends RefCounted

## v3 `watcher/features/proximity/1` window adapter. Pure: raw samples come
## from the IxMnn `get_proximity` seam (or a fixture). Sentinel `-1.0` is
## never a usable sample; a cached startup-default value is only excluded
## when the caller flags it via `startup_default: true` on that sample dict
## (frozen doc 1.4 / defect 1: real 5cm is a usable reading, not a sentinel).
##
## Raw sample shape: {"t": float, "distance_cm": float, "startup_default": bool (optional)}.

const SCHEMA := "watcher/features/proximity/1"
const DIM := 2
const DEFAULT_MAX_OBS_AGE_S := 30.0

## consent/availability enum (defect 10).
const CONSENT_GRANTED := "granted"
const CONSENT_PERMISSION_DENIED := "permission_denied"
const CONSENT_SENSOR_ABSENT := "sensor_absent"


static func _is_real(s: Dictionary) -> bool:
	var d: float = float(s.get("distance_cm", -1.0))
	if d < 0.0:
		return false
	if bool(s.get("startup_default", false)):
		return false
	return true


static func window(id: String, session_id: String, capability_id: String,
		ts_mono: float, receive_ts_mono: float, samples: Array,
		consent_state: String = CONSENT_GRANTED, max_range: float = 5.0,
		max_obs_age_s: float = DEFAULT_MAX_OBS_AGE_S, fixture: bool = false) -> Dictionary:
	var source := "proximity_fixture" if fixture else "proximity"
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
	for s in samples:
		if _is_real(s):
			valid.append(s)

	if valid.is_empty():
		return WatcherSourceCommon.make_observation({
			"id": id, "session_id": session_id, "capability_id": capability_id,
			"source": source, "provenance": provenance, "clock_domain": "godot_poll",
			"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
			"feature_schema": SCHEMA, "features": WatcherSourceCommon.zeros(DIM),
			"sample_count": samples.size(), "quality": 0.0, "missing": true,
			"status_reason": WatcherSourceCommon.missing_reason(samples.size()),
		})

	var near_count := 0
	var last_d: float = float((valid[0] as Dictionary)["distance_cm"])
	var last_t: float = -1.0
	for s in valid:
		var d: float = float((s as Dictionary)["distance_cm"])
		if d < max_range:
			near_count += 1
		var t: float = float((s as Dictionary).get("t", ts_mono))
		if t >= last_t:
			last_t = t
			last_d = d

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

	var near_fraction: float = float(near_count) / float(valid.size())
	var distance_norm_last: float = clampf(last_d / max_range, 0.0, 1.0) if max_range > 0.0 else 0.0

	return WatcherSourceCommon.make_observation({
		"id": id, "session_id": session_id, "capability_id": capability_id,
		"source": source, "provenance": provenance, "clock_domain": "godot_poll",
		"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
		"feature_schema": SCHEMA, "features": [near_fraction, distance_norm_last],
		"sample_count": valid.size(), "last_sample_age_s": last_sample_age_s,
		"quality": 1.0, "missing": false,
	})
