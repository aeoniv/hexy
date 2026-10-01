class_name WatcherBatterySource
extends RefCounted

## v3 `watcher/features/battery/1` window adapter. Pure: raw samples come
## from the IxMnn `get_battery_level` seam (+ a plugged flag the caller
## reads from the sticky `ACTION_BATTERY_CHANGED` intent), or a fixture.
## Sentinel `-1.0` is always dropped; a cached startup-default value (100%)
## is only dropped when the caller flags it via `startup_default: true`
## (frozen doc 1.4 / defect 1: a real 100% reading is usable). No consent
## key gates battery (frozen doc 1.5): only the fixture/live distinction
## applies.
##
## Raw sample shape: {"t": float, "level_pct": float, "plugged": bool,
## "startup_default": bool (optional)}.

const SCHEMA := "watcher/features/battery/1"
const DIM := 3
const DEFAULT_MAX_OBS_AGE_S := 120.0
const TRAILING_WINDOW_S := 600.0 ## 10 minutes (defect 9).


static func _is_real(s: Dictionary) -> bool:
	var lvl: float = float(s.get("level_pct", -1.0))
	if lvl < 0.0:
		return false
	if bool(s.get("startup_default", false)):
		return false
	return true


static func window(id: String, session_id: String, capability_id: String,
		ts_mono: float, receive_ts_mono: float, samples: Array,
		fixture: bool = false, max_obs_age_s: float = DEFAULT_MAX_OBS_AGE_S) -> Dictionary:
	var source := "battery_fixture" if fixture else "battery"
	var provenance := "fixture" if fixture else "live"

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

	valid.sort_custom(func(a, b): return float(a.get("t", 0.0)) < float(b.get("t", 0.0)))
	var last: Dictionary = valid[valid.size() - 1]
	var last_level: float = float(last.get("level_pct"))
	var last_t: float = float(last.get("t", ts_mono))
	var plugged: float = 1.0 if bool(last.get("plugged", false)) else 0.0
	var level_frac: float = last_level / 100.0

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

	# level_delta_per_h over the trailing 10-minute window only (defect 9):
	# samples older than TRAILING_WINDOW_S before the newest sample are
	# excluded from the delta calculation (they still count in sample_count).
	var trailing: Array = []
	for s in valid:
		var t: float = float((s as Dictionary).get("t", ts_mono))
		if last_t - t <= TRAILING_WINDOW_S:
			trailing.append(s)

	var delta_per_h := 0.0
	if trailing.size() >= 2:
		var first: Dictionary = trailing[0]
		var first_frac: float = float(first.get("level_pct")) / 100.0
		var dt: float = last_t - float(first.get("t", ts_mono))
		if dt > 0.0:
			delta_per_h = (level_frac - first_frac) * (3600.0 / dt)

	return WatcherSourceCommon.make_observation({
		"id": id, "session_id": session_id, "capability_id": capability_id,
		"source": source, "provenance": provenance, "clock_domain": "godot_poll",
		"ts_mono": ts_mono, "receive_ts_mono": receive_ts_mono,
		"feature_schema": SCHEMA, "features": [level_frac, plugged, delta_per_h],
		"sample_count": valid.size(), "last_sample_age_s": last_sample_age_s,
		"quality": 1.0, "missing": false,
	})
