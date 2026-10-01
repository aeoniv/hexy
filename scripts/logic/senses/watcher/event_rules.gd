class_name WatcherEventRules
extends RefCounted

## Event transition table (watcher-contracts.md v2, "Event"). Pure: no
## Time.*, no engine access. `now_mono` is always injected.

const _TABLE := {
	"candidate": ["finished", "rejected", "expired"],
}


static func can_transition(from: String, to: String) -> bool:
	if from == "":
		return to == "candidate" or to == "recorded"
	if not _TABLE.has(from):
		return false
	return (_TABLE[from] as Array).has(to)


## Returns a new Event dict with state `to`, or `{}` if the transition is
## illegal for `ev`'s current state.
static func transition(ev: Dictionary, to: String, now_mono: float, reason: String) -> Dictionary:
	var from := String(ev.get("state", ""))
	if not can_transition(from, to):
		return {}
	var out := (ev as Dictionary).duplicate(true)
	out["state"] = to
	out["state_ts_mono"] = now_mono
	out["reason"] = reason
	return out


## A correction event: a new `recorded` event superseding `prior`.
static func correction(prior: Dictionary, label: String, id: String, now_mono: float) -> Dictionary:
	return {
		"version": WatcherContracts.V_EVENT,
		"id": id,
		"skill_id": prior.get("skill_id", ""),
		"skill_revision": prior.get("skill_revision", 1),
		"detector_version": prior.get("detector_version", "watcher/detector/nearest_example/2"),
		"source": prior.get("source", ""),
		"session_id": prior.get("session_id", ""),
		"kind": "correction",
		"supersedes_id": String(prior.get("id", "")),
		"correction_label": label,
		"observation_ids": [],
		"score": 0.0,
		"created_ts_mono": now_mono,
		"expiry_ts_mono": now_mono,
		"state": "recorded",
		"state_ts_mono": now_mono,
		"reason": "",
	}


## True when `ev` belongs to a session other than the watcher's current one.
static func is_historical(ev: Dictionary, session_id: String) -> bool:
	return String(ev.get("session_id", "")) != session_id
