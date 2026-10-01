class_name WatcherLightSource
extends RefCounted

## v3 `watcher/features/light/1` window adapter. Pure: takes raw samples the
## caller already read from the IxMnn `get_ambient_lux` seam (or a fixture
## script), and an injected `ts_mono`. No engine reads happen here.
##
## Raw sample shape: {"t": float (mono time of the callback), "lux": float,
## "startup_default": bool (optional)}.
## `lux == -1.0` is the IxMnn sentinel before the first callback / on
## failure -- always dropped. A cached startup-default value (e.g. 250 lux)
## is only dropped when the caller flags it via `startup_default: true`
## (frozen doc 1.4 / defect 1: a real 250 lux reading is usable).

const SCHEMA := "watcher/features/light/1"
const DIM := 3
const DEFAULT_MAX_OBS_AGE_S := 10.0

const CONSENT_GRANTED := "granted"
const CONSENT_PERMISSION_DENIED := "permission_denied"
const CONSENT_SENSOR_ABSENT := "sensor_absent"


static func _is_real(s: Dictionary) -> bool:
	var lux: float = float(s.get("lux", -1.0))
	if lux < 0.0:
		return false
	if bool(s.get("startup_default", false)):
		return false
	return true


## `consent_state`: BODY consent/availability enum (defect 10). `fixture`:
## true for the `light_fixture` twin (never gated, provenance forced to fixture).
static func window(id: String, session_id: String, capability_id: String,
		ts_mono: float, receive_ts_mono: float, samples: Array,
		consent_state: String = CONSENT_GRANTED,
		max_obs_age_s: float = DEFAULT_MAX_OBS_AGE_S, fixture: bool = false) -> Dictionary:
	var source := "light_fixture" if fixture else "light"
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

	var logs: Array = []
	var last_t: float = -1.0
	for s in valid:
		var lux: float = float((s as Dictionary)["lux"])
		logs.append(log(1.0 + lux) / log(10.0))
		last_t = maxf(last_t, float((s as Dictionary).get("t", ts_mono)))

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

	var mean_v := 0.0
	var min_v: float = logs[0]
	var max_v: float = logs[0]
	for v in logs:
		mean_v += v
		min_v = minf(min_v, v)
		max_v = maxf(max_v, v)
	mean_v /= logs.size()

	return WatcherSourceCommon.make_observation({
		"id": id, "session_id": session_id, "capability_id": capability_id,
		"source": source, "provenance": provenance, "clock_domain": "godot_poll",
		"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
		"feature_schema": SCHEMA, "features": [mean_v, min_v, max_v],
		"sample_count": valid.size(), "last_sample_age_s": last_sample_age_s,
		"quality": 1.0, "missing": false,
	})
