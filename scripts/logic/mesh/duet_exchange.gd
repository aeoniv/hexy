class_name DuetExchange
extends RefCounted
## One visual call and response per duet. The host commits the sole outcome.

const _DuetCue := preload("res://scripts/logic/mesh/duet_cue.gd")
const _DuetSession := preload("res://scripts/logic/mesh/duet_session.gd")

signal attempt_settled(sid: String, attempt: Dictionary)

var _session: Node = null
var _records: Dictionary = {}


func attach(session: Node) -> void:
	if not is_instance_valid(session):
		return
	if is_instance_valid(_session) and _session != session:
		push_error("DuetExchange cannot attach to a different session")
		return
	if session.register_exchange(self):
		_session = session


func _own() -> String:
	if not is_instance_valid(_session) or not is_instance_valid(_session._fabric):
		return ""
	return String(_session._fabric.fabric_id)


func _record(sid: String) -> Dictionary:
	if not _records.has(sid):
		_records[sid] = {"call": {}, "response": {}, "attempt": {}, "t_response": -1}
	return _records[sid]


func _ready(s: Dictionary) -> bool:
	if String(s.get("status", "")) != "active" or not bool(s.get("accepted", false)):
		return false
	var ready: Dictionary = s.get("ready", {})
	return bool(ready.get(s["host"], false)) and bool(ready.get(s["guest"], false))


func _cue_matches(s: Dictionary, owner: String, cue: Variant) -> bool:
	if not cue is Dictionary or not _DuetCue.validate(cue):
		return false
	var contributed: Variant = (s.get("cues", {}) as Dictionary).get(owner, null)
	return contributed is Dictionary and contributed == cue


func _ref(body: Dictionary) -> Dictionary:
	return {"event_id": String(body["event_id"]), "epoch": String(body["epoch"])}


func _valid_ref(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 2:
		return false
	return (typeof(value.get("event_id")) == TYPE_STRING
		and typeof(value.get("epoch")) == TYPE_STRING
		and not String(value["event_id"]).is_empty()
		and not String(value["epoch"]).is_empty())


func _integer(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) \
		and absf(number) <= 9007199254740991.0 and number == floor(number)


func issue_call(sid: String, cue: Dictionary) -> String:
	if not is_instance_valid(_session) or _own().is_empty():
		return ""
	var s: Dictionary = _session.state(sid)
	if (s.is_empty() or _own() != String(s["host"]) or not _ready(s)
			or not _cue_matches(s, _own(), cue)
			or not _record(sid)["call"].is_empty()):
		return ""
	return _session.send_exchange(sid, "exchange_call",
		{"cue": cue.duplicate(true), "t_call": _session._mono()})


func respond(sid: String, call_ref: Dictionary, cue: Dictionary) -> String:
	if not is_instance_valid(_session) or _own().is_empty():
		return ""
	var s: Dictionary = _session.state(sid)
	var r := _record(sid)
	if (s.is_empty() or _own() != String(s["guest"]) or not _ready(s)
			or not _cue_matches(s, _own(), cue)
			or not r["response"].is_empty() or not r["attempt"].is_empty()
			or r["call"].is_empty() or not _valid_ref(call_ref)
			or call_ref != _ref(r["call"])):
		return ""
	return _session.send_exchange(sid, "exchange_response",
		{"call_ref": call_ref.duplicate(true), "cue": cue.duplicate(true)})


func current_call(sid: String) -> Dictionary:
	if not _records.has(sid) or (_records[sid]["call"] as Dictionary).is_empty():
		return {}
	var body: Dictionary = _records[sid]["call"]
	return {"call_ref": _ref(body), "cue": (body["cue"] as Dictionary).duplicate(true),
		"t_call": int(body["t_call"])}


func attempts(sid: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if _records.has(sid) and not (_records[sid]["attempt"] as Dictionary).is_empty():
		result.append((_records[sid]["attempt"] as Dictionary).duplicate(true))
	return result


## Called by DuetSession before an exchange packet is seen or ACKed.
func apply(src: String, body: Dictionary, s: Dictionary) -> int:
	if not is_instance_valid(_session):
		return _DuetSession.REJECT
	var sid := String(body["sid"])
	var op := String(body["op"])
	var r := _record(sid)
	match op:
		"exchange_call":
			if src != String(s["host"]) or not r["call"].is_empty() \
					or not r["attempt"].is_empty():
				return _DuetSession.REJECT
			var call_cue: Variant = body.get("cue", null)
			if not call_cue is Dictionary or not _DuetCue.validate(call_cue) \
					or not _integer(body.get("t_call", null)) \
					or int(body["t_call"]) < 0:
				return _DuetSession.REJECT
			if String(s["status"]) in ["left", "cancelled", "expired", "incomplete"]:
				return _DuetSession.REJECT
			if not _ready(s):
				return _DuetSession.WAIT
			if not _cue_matches(s, src, call_cue):
				return _DuetSession.WAIT if not (s["cues"] as Dictionary).has(src) else _DuetSession.REJECT
			r["call"] = body.duplicate(true)
		"exchange_response":
			if src != String(s["guest"]) or not r["response"].is_empty() \
					or not r["attempt"].is_empty():
				return _DuetSession.REJECT
			var response_cue: Variant = body.get("cue", null)
			if not response_cue is Dictionary or not _DuetCue.validate(response_cue) \
					or not _valid_ref(body.get("call_ref", null)):
				return _DuetSession.REJECT
			if r["call"].is_empty() or body["call_ref"] != _ref(r["call"]):
				return _DuetSession.REJECT
			if String(s["status"]) in ["left", "cancelled", "expired", "incomplete"]:
				return _DuetSession.REJECT
			if not _ready(s):
				return _DuetSession.WAIT
			if not _cue_matches(s, src, response_cue):
				return _DuetSession.WAIT if not (s["cues"] as Dictionary).has(src) else _DuetSession.REJECT
			if src != _own() and _session._mono() - int(r["call"]["t_call"]) > _DuetSession.SESSION_TTL_MS:
				return _DuetSession.REJECT
			r["response"] = body.duplicate(true)
			if _own() == String(s["host"]):
				r["t_response"] = _session._mono()
		"exchange_attempt":
			if src != String(s["host"]) or not r["attempt"].is_empty():
				return _DuetSession.REJECT
			if _own() == String(s["host"]) and r["call"].is_empty():
				return _DuetSession.REJECT
			var attempt: Variant = body.get("attempt", null)
			if not _valid_attempt(attempt, s):
				return _DuetSession.REJECT
			if not r["call"].is_empty() \
					and (attempt["call_ref"] != _ref(r["call"]) \
					or int(attempt["t_call"]) != int(r["call"]["t_call"])):
				return _DuetSession.REJECT
			if bool(attempt["matched"]):
				if r["response"].is_empty() \
						or attempt["response_ref"] != _ref(r["response"]):
					return _DuetSession.REJECT
				if _own() == String(s["host"]) \
						and int(attempt["t_response"]) != int(r["t_response"]):
					return _DuetSession.REJECT
			elif _own() == String(s["host"]) and not r["response"].is_empty():
				return _DuetSession.REJECT
			var canonical: Dictionary = (attempt as Dictionary).duplicate(true)
			for field in ["t_call", "t_response", "latency_ms"]:
				canonical[field] = int(canonical[field])
			r["attempt"] = canonical
		_:
			return _DuetSession.REJECT
	return _DuetSession.APPLIED


func _valid_attempt(value: Variant, s: Dictionary) -> bool:
	if not value is Dictionary or value.size() != 7:
		return false
	var a: Dictionary = value
	for key in ["call_ref", "response_ref", "matched", "t_call",
			"t_response", "latency_ms", "status"]:
		if not a.has(key):
			return false
	if not _valid_ref(a["call_ref"]) \
			or String(a["call_ref"]["epoch"]) != String(s["host_epoch"]) \
			or typeof(a["matched"]) != TYPE_BOOL \
			or typeof(a["status"]) != TYPE_STRING \
			or not _integer(a["t_call"]) or not _integer(a["t_response"]) \
			or not _integer(a["latency_ms"]) or int(a["t_call"]) < 0:
		return false
	if bool(a["matched"]):
		return String(a["status"]) == "matched" and _valid_ref(a["response_ref"]) \
			and String(a["response_ref"]["epoch"]) == String(s["guest_epoch"]) \
			and int(a["t_response"]) >= int(a["t_call"]) \
			and int(a["latency_ms"]) == int(a["t_response"]) - int(a["t_call"]) \
			and int(a["latency_ms"]) <= _DuetSession.SESSION_TTL_MS
	return String(a["status"]) == "unanswered" and a["response_ref"] is Dictionary \
		and (a["response_ref"] as Dictionary).is_empty() \
		and int(a["t_response"]) == 0 and int(a["latency_ms"]) == -1


## Called only after DuetSession records the event ID, so retries cannot emit twice.
func committed(src: String, body: Dictionary) -> void:
	var sid := String(body["sid"])
	match String(body["op"]):
		"exchange_response":
			var s: Dictionary = _session.state(sid)
			if src == String(s.get("guest", "")) and _own() == String(s.get("host", "")):
				_settle(sid, true)
		"exchange_attempt":
			attempt_settled.emit(sid, (_record(sid)["attempt"] as Dictionary).duplicate(true))


## DuetSession calls this after marking a session terminal, before clearing transport.
func finish(sid: String) -> void:
	if not is_instance_valid(_session) or _own().is_empty():
		return
	var s: Dictionary = _session.state(sid)
	if s.is_empty() or _own() != String(s["host"]):
		return
	var r := _record(sid)
	if not r["call"].is_empty() and r["attempt"].is_empty():
		_settle(sid, not r["response"].is_empty())


func _settle(sid: String, matched: bool) -> void:
	var r := _record(sid)
	if r["call"].is_empty() or not r["attempt"].is_empty():
		return
	var call_body: Dictionary = r["call"]
	var t_call := int(call_body["t_call"])
	var response_ref := {}
	var t_response := 0
	var latency := -1
	if matched:
		if r["response"].is_empty():
			return
		response_ref = _ref(r["response"])
		t_response = int(r["t_response"])
		latency = t_response - t_call
		if latency < 0 or latency > _DuetSession.SESSION_TTL_MS:
			return
	var attempt := {"call_ref": _ref(call_body), "response_ref": response_ref,
		"matched": matched, "t_call": t_call, "t_response": t_response,
		"latency_ms": latency, "status": "matched" if matched else "unanswered"}
	_session.send_exchange(sid, "exchange_attempt", {"attempt": attempt})
