class_name WatcherMachine
extends RefCounted

## Temporal state machine per skill+session (watcher-contracts.md v2,
## "Feature and detector specification" + Event). Pure: no Time.*, no engine
## access. Every clock value is injected via `now_mono`.
##
## States: idle / running / candidate. Deterministic: replaying the same
## observations in the same order produces the same outputs and event ids.

var _skill: Dictionary
var _session_id: String
var _source: String

var _state: String = "idle"
var _last_ts = null          # last time-accepted ts_mono (out-of-order guard)
var _last_accept_ts = null   # last time-accepted ts_mono (gap guard)

var _idle_run_start_ts = null
var _run_last_running_ts = null

var _candidate: Dictionary = {}
var _hold_s: float = 0.0
var _last_hold_ts = null

var _last_finish_ts_mono = null
var _event_counter: int = 0

var _status: String = "Watching"
var _counters: Dictionary = {}


func _init(skill: Dictionary, session_id: String, source: String) -> void:
	_skill = skill
	_session_id = session_id
	_source = source


func state() -> String:
	return _state


func status_text() -> String:
	return _status


func counters() -> Dictionary:
	return _counters.duplicate()


func _count(reason: String) -> void:
	_counters[reason] = int(_counters.get(reason, 0)) + 1


func _new_event_id() -> String:
	_event_counter += 1
	return "%s-ev-%d" % [_session_id, _event_counter]


func step(obs: Dictionary, now_mono: float) -> Array:
	var out: Array = []
	var usable_reason: String = WatcherDetector.usable(obs, _skill, now_mono, _session_id, _last_ts)

	if usable_reason == "stale" or usable_reason == "future" or usable_reason == "out_of_order" \
			or usable_reason.begins_with("invalid:"):
		_count(usable_reason.split(":")[0])
		if _state == "candidate":
			if now_mono >= float(_candidate.get("expiry_ts_mono", INF)):
				out.append_array(_expire_candidate(now_mono, "expiry"))
				out.append({"type": "dropped", "reason": usable_reason})
				return out
			_hold_s = 0.0
			_last_hold_ts = null
		out.append({"type": "dropped", "reason": usable_reason})
		return out

	var ts_mono: float = float(obs.get("ts_mono", 0.0))
	var gap: bool = _last_accept_ts != null and (ts_mono - float(_last_accept_ts)) > float(_skill.get("max_gap_s", 2.0))
	_last_accept_ts = ts_mono
	_last_ts = ts_mono

	var effective: String
	if usable_reason != "":
		_count(usable_reason)
		effective = "unusable"
	else:
		var cls: Dictionary = WatcherDetector.classify(
			WatcherContracts.floats_from_json(obs.get("features", []), int(_skill.get("feature_dim", -1))),
			_skill)
		effective = String(cls.get("verdict", "unknown"))
		obs["_score"] = float(cls.get("score", 0.0))

	if gap and _state == "candidate":
		effective = "unusable"

	match _state:
		"idle":
			out.append_array(_step_idle(obs, effective, ts_mono, now_mono))
		"running":
			out.append_array(_step_running(obs, effective, ts_mono, now_mono))
		"candidate":
			out.append_array(_step_candidate(obs, effective, ts_mono, now_mono))
	return out


func _step_idle(obs: Dictionary, effective: String, ts_mono: float, now_mono: float) -> Array:
	if effective != "running":
		_idle_run_start_ts = null
		return [{"type": "dropped", "reason": "not_running"}]
	if _last_finish_ts_mono != null and (ts_mono - float(_last_finish_ts_mono)) < float(_skill.get("dedupe_rearm_s", 0.0)):
		return [{"type": "suppressed"}]
	if _idle_run_start_ts == null:
		_idle_run_start_ts = ts_mono
	var elapsed: float = ts_mono - float(_idle_run_start_ts)
	if elapsed >= float(_skill.get("min_run_s", 0.0)):
		_state = "running"
		_run_last_running_ts = ts_mono
		_status = "Watching"
		return [{"type": "dropped", "reason": "entered_running"}]
	return [{"type": "dropped", "reason": "accumulating_run"}]


func _step_running(obs: Dictionary, effective: String, ts_mono: float, now_mono: float) -> Array:
	if _run_last_running_ts != null and (ts_mono - float(_run_last_running_ts)) > float(_skill.get("max_run_gap_s", INF)):
		_state = "idle"
		_idle_run_start_ts = null
		_run_last_running_ts = null
		return _step_idle(obs, effective, ts_mono, now_mono)

	match effective:
		"running":
			_run_last_running_ts = ts_mono
			return [{"type": "dropped", "reason": "still_running"}]
		"finished":
			var ev: Dictionary = {
				"version": WatcherContracts.V_EVENT,
				"id": _new_event_id(),
				"skill_id": _skill.get("id", ""),
				"skill_revision": _skill.get("revision", 1),
				"detector_version": WatcherDetector.VERSION,
				"source": _source,
				"session_id": _session_id,
				"kind": "finish_detected",
				"supersedes_id": null,
				"correction_label": null,
				"observation_ids": [String(obs.get("id", ""))],
				"score": float(obs.get("_score", 0.0)),
				"created_ts_mono": now_mono,
				"expiry_ts_mono": now_mono + float(_skill.get("candidate_ttl_s", 30.0)),
				"state": "candidate",
				"state_ts_mono": now_mono,
				"reason": "",
			}
			_candidate = ev
			_hold_s = 0.0
			_last_hold_ts = ts_mono
			_state = "candidate"
			_status = "Uncertain"
			return [{"type": "event", "event": _candidate.duplicate(true)}]
		_:
			return [{"type": "dropped", "reason": "pause_or_unknown"}]


func _step_candidate(obs: Dictionary, effective: String, ts_mono: float, now_mono: float) -> Array:
	if now_mono >= float(_candidate.get("expiry_ts_mono", INF)):
		return _expire_candidate(now_mono, "expiry")

	match effective:
		"finished":
			_hold_s += (ts_mono - float(_last_hold_ts)) if _last_hold_ts != null else 0.0
			_last_hold_ts = ts_mono
			(_candidate["observation_ids"] as Array).append(String(obs.get("id", "")))
			if _hold_s >= float(_skill.get("min_finish_s", 0.0)):
				var done: Dictionary = WatcherEventRules.transition(_candidate, "finished", now_mono, "")
				_candidate = done
				_state = "idle"
				_last_finish_ts_mono = ts_mono
				_idle_run_start_ts = null
				_status = "Watching"
				_count("events_finished")
				return [
					{"type": "event", "event": done.duplicate(true)},
					{"type": "request_action", "event_id": String(done.get("id", ""))},
				]
			return [{"type": "event", "event": _candidate.duplicate(true)}]
		"running":
			var rejected: Dictionary = WatcherEventRules.transition(_candidate, "rejected", now_mono, "resumed")
			_candidate = {}
			_state = "running"
			_run_last_running_ts = ts_mono
			_status = "Watching"
			_count("events_rejected")
			return [{"type": "event", "event": rejected}]
		"pause":
			var rejected2: Dictionary = WatcherEventRules.transition(_candidate, "rejected", now_mono, "pause")
			_candidate = {}
			_state = "running"
			_run_last_running_ts = ts_mono
			_status = "Watching"
			_count("events_rejected")
			return [{"type": "event", "event": rejected2}]
		_:
			_hold_s = 0.0
			_last_hold_ts = null
			return [{"type": "dropped", "reason": "hold_reset"}]


func _expire_candidate(now_mono: float, reason: String) -> Array:
	if _candidate.is_empty():
		return []
	var expired: Dictionary = WatcherEventRules.transition(_candidate, "expired", now_mono, reason)
	_candidate = {}
	_state = "idle"
	_idle_run_start_ts = null
	_status = "Watching"
	_count("events_expired")
	return [{"type": "event", "event": expired}]


## Expiry with no input.
func tick(now_mono: float) -> Array:
	var out: Array = []
	if _state == "candidate" and now_mono >= float(_candidate.get("expiry_ts_mono", INF)):
		out.append_array(_expire_candidate(now_mono, "expiry"))
	if _state == "running" and _run_last_running_ts != null and \
			(now_mono - float(_run_last_running_ts)) > float(_skill.get("max_run_gap_s", INF)):
		_state = "idle"
		_idle_run_start_ts = null
		_run_last_running_ts = null
	return out


func disarm(now_mono: float, reason: String) -> Array:
	var out: Array = []
	if _state == "candidate":
		out.append_array(_expire_candidate(now_mono, reason))
	_state = "idle"
	_idle_run_start_ts = null
	_run_last_running_ts = null
	_status = "Unable to observe" if reason == "unable_to_observe" else "Paused"
	return out
