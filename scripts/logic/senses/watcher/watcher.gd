class_name HexyWatcher
extends RefCounted

## Glue: composes WatcherMachine + WatcherOutput + (optional) WatcherStore.
## Consent is read by the caller (`Consents.resolve(Consents.AGENT, false)`
## lives at the edge, never in here) and passed into [method ingest] /
## [method on_consent]. This file is where the machine's "request_action"
## outcome becomes an actual [WatcherOutput] call -- the one place they meet.

var machine: WatcherMachine
var output
var store
var _skill: Dictionary
var _session_id: String
var _door: String


## `door` is a deployment/config choice (which physical output this watcher
## drives), not part of the Skill contract -- it is never read from `skill`.
func _init(skill: Dictionary, session_id: String, source: String, p_output, p_store = null,
		door: String = "speaker") -> void:
	_skill = skill
	_session_id = session_id
	machine = WatcherMachine.new(skill, session_id, source)
	output = p_output
	store = p_store
	_door = door


## Feeds one Observation through the machine and turns any `request_action`
## outcome into an actual output request, gated by `agent_consent` (the
## caller's own `Consents.resolve(Consents.AGENT, false)` read) AND the
## output's own arm flag. Returns the machine's outcomes, receipts appended.
func ingest(obs: Dictionary, now_mono: float, agent_consent: bool) -> Array:
	var out: Array = machine.step(obs, now_mono)
	return _handle(out, now_mono, agent_consent)


func _handle(outcomes: Array, now_mono: float, agent_consent: bool) -> Array:
	var out: Array = []
	for o in outcomes:
		var entry: Dictionary = o
		out.append(entry)
		match String(entry.get("type", "")):
			"event":
				if store != null:
					store.append_event(entry.get("event", {}))
			"request_action":
				var event_id: String = String(entry.get("event_id", ""))
				if output == null:
					continue
				# Always call output.request: a `requested` receipt is
				# written first (never itself success), then persisted again
				# as its resolved outcome -- executed/failed when consent and
				# arming allow immediate dispatch, or an explicit failure
				# (reason `not_armed` / `consent_revoked`) when they do not,
				# rather than leaving no receipt at all.
				var requested: Dictionary = output.request(event_id, _door, now_mono, agent_consent)
				if store != null:
					store.append_receipt(requested)
				var resolved: Dictionary = requested
				if String(requested.get("status", "")) == "requested":
					var reason: String = "not_armed" if not output.is_armed() else "consent_revoked"
					resolved = WatcherReceipts.failed(requested, reason)
					if store != null:
						store.append_receipt(resolved)
				out.append({"type": "receipt", "receipt": resolved})
	return out


## Drives expiry with no new observation (e.g. a periodic UI tick). Wires
## WatcherMachine.tick() through the same outcome handling as ingest(), so an
## expired candidate is persisted and reported exactly like one discovered
## inline.
func tick(now_mono: float) -> Array:
	var out: Array = machine.tick(now_mono)
	return _handle(out, now_mono, false)


## Historical (prior-session) events never resume and never notify: this
## watcher's machine always starts idle regardless of what a store holds. This
## reads the store's events explicitly through WatcherEventRules.is_historical
## so that guarantee is provable, not just incidental to nothing being loaded.
func historical_events() -> Array:
	if store == null:
		return []
	var loaded: Dictionary = store.load_events()
	var hist: Array = []
	for rec in (loaded.get("records", []) as Array):
		if WatcherEventRules.is_historical(rec, _session_id):
			hist.append(rec)
	return hist


## AGENT consent changed. `agent == false` disarms: the output is disarmed,
## any receipt still `requested` becomes `cancelled` (reason
## `consent_revoked`), and a pending candidate event is expired (reason
## `disarmed`) -- no receipt is manufactured for an event that never
## requested an action.
func on_consent(agent: bool, now_mono: float) -> Array:
	var out: Array = []
	if not agent:
		var expired: Array = machine.disarm(now_mono, "disarmed")
		out.append_array(_handle(expired, now_mono, false))
		if output != null:
			var cancelled: Array = output.cancel_pending("consent_revoked", now_mono)
			for r in cancelled:
				if store != null:
					store.append_receipt(r)
				out.append({"type": "receipt", "receipt": r})
			output.arm(false)
	return out


## Capability lost (VOICE/OS permission revoked): same shape as a consent
## revoke, different reason -- "unable_to_observe", never "consent_revoked".
func on_capability_lost(now_mono: float) -> Array:
	var expired: Array = machine.disarm(now_mono, "unable_to_observe")
	return _handle(expired, now_mono, false)


## Records a human correction of a prior event. `id` is caller-supplied
## (deterministic in replay: derived from session id + counter, never wall
## time). Persists and returns the new `kind = "correction"` Event.
func correct(event_id: String, label: String, now_mono: float) -> Dictionary:
	var prior: Dictionary = {"id": event_id, "skill_id": _skill.get("id", ""),
		"skill_revision": _skill.get("revision", 1),
		"detector_version": WatcherDetector.VERSION, "source": "", "session_id": _session_id}
	if store != null:
		var loaded: Dictionary = store.load_events()
		for rec in (loaded.get("records", []) as Array):
			if String((rec as Dictionary).get("id", "")) == event_id:
				prior = rec
				break
	var corrected: Dictionary = WatcherEventRules.correction(prior, label,
		"%s-corr-%d" % [event_id, int(now_mono * 1000.0)], now_mono)
	if store != null:
		store.append_event(corrected)
	return corrected
