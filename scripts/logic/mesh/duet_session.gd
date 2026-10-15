class_name DuetSession
extends Node
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
## One-shot duet. v2 binds both process epochs; v1 cannot safely resume it.

const _DuetCue := preload("res://scripts/logic/mesh/duet_cue.gd")
## PORT CUT (s3 mesh): a lesson was typed SkillLesson
## (scripts/core/learning/skill_lesson.gd, brain's memory corner -- not mesh,
## not ported). A lesson is duck-typed here: whatever is bound must answer
## state_changed, consent_granted(), score(values), exemplar_count(), skill_id,
## confirmed_skill_name(), revision() and last_scored_ms(), as SkillLesson does.
## Nothing else in this file changed.

signal session_changed(session_id: String)

const WIRE_KIND := Spine.RADIO.duet_session
const WIRE_VERSION := 2
const WIRE_TTL := 1
const PROV_SELF := "self"
const INVITE_TTL_MS := 15000
## Wall-clock disagreement tolerated on a remote invite's expiry.
const MAX_EXPIRY_SKEW_MS := 60000
const SESSION_TTL_MS := 60000
const RESEND_MS := 500
const HELLO_MS := 2000
const PENDING_CAP := 64
const REJECT := 0
const APPLIED := 1
const WAIT := 2
const DUP := 3

var clock_ms: Callable = func(): return Clock.now_ms()
var wall_ms: Callable = func(): return Clock.wall_now_ms()
var _fabric: MeshFabric = null
var _sessions: Dictionary = {}
var _seen: Dictionary = {}
var _pending: Dictionary = {}
var _outbox: Dictionary = {}
var _peer_epochs: Dictionary = {}
var _retired: Dictionary = {}
var _local_lessons: Dictionary = {}
var _issued_cues: Dictionary = {}
var _exchange: RefCounted = null
var _event_number := 0
var _epoch := Crypto.new().generate_random_bytes(12).hex_encode()
var _next_hello := 0
var _last_peer_count := -1
var _paused := false
var _os_paused := false
var _tree_was_paused := false


func attach(fabric: MeshFabric) -> void:
	if not is_instance_valid(fabric):
		return
	if is_instance_valid(_fabric) and _fabric != fabric:
		push_error("DuetSession cannot attach to a different fabric")
		return
	_fabric = fabric
	if not fabric.fabric_event.is_connected(_on_fabric_event):
		fabric.fabric_event.connect(_on_fabric_event)
	if not fabric.stopping.is_connected(pause):
		fabric.stopping.connect(pause)
	if not fabric.started.is_connected(resume):
		fabric.started.connect(resume)
	if not fabric.peer_lost_src.is_connected(_on_peer_lost):
		fabric.peer_lost_src.connect(_on_peer_lost)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	_last_peer_count = fabric.peer_count()
	_hello()


func register_exchange(exchange: RefCounted) -> bool:
	if is_instance_valid(_exchange) and _exchange != exchange:
		return false
	_exchange = exchange
	return true


func _process(_delta: float) -> void:
	tick()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_os_paused = true
		pause()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_os_paused = false
		if not _tree_was_paused:
			resume()


func _exit_tree() -> void:
	pause()


func _mono() -> int:
	return int(clock_ms.call())


func _wall() -> int:
	return int(wall_ms.call())


func _new_id() -> String:
	var id := "%s:%d" % [_epoch, _event_number]
	_event_number += 1
	return id


func _hello() -> void:
	if not is_instance_valid(_fabric) or _paused:
		return
	_fabric.emit_event(WIRE_KIND, {"v": WIRE_VERSION, "op": "hello",
		"event_id": _new_id(), "epoch": _epoch}, WIRE_TTL)
	_next_hello = _mono() + HELLO_MS


func invite(peer_id: String) -> String:
	if not is_instance_valid(_fabric) or _paused or peer_id.is_empty() or peer_id == _fabric.fabric_id:
		return ""
	var sid := "%s:%s" % [_fabric.fabric_id,
		Crypto.new().generate_random_bytes(16).hex_encode()]
	var host := _fabric.fabric_id
	_sessions[sid] = {"host": host, "guest": peer_id, "status": "invited",
		"accepted": false, "ready": {host: false, peer_id: false}, "cues": {}, "withdrawn": {},
		"deadline_ms": _mono() + INVITE_TTL_MS, "expires_ms": _wall() + INVITE_TTL_MS,
		"host_epoch": _epoch, "guest_epoch": "", "invite_sent": false}
	_seen[sid] = {}
	session_changed.emit(sid)
	_try_invite(sid)
	return sid


func _try_invite(sid: String) -> void:
	if not _sessions.has(sid):
		return
	_expire_due(sid)
	var s: Dictionary = _sessions[sid]
	if s["status"] != "invited" or bool(s["invite_sent"]):
		return
	var guest := String(s["guest"])
	if not _peer_epochs.has(guest):
		if _mono() >= _next_hello:
			_hello()
		return
	s["guest_epoch"] = String(_peer_epochs[guest])
	s["invite_sent"] = true
	_queue_send({"v": WIRE_VERSION, "sid": sid, "op": "invite",
		"event_id": _new_id(), "host": s["host"], "guest": guest,
		"epoch": _epoch, "to_epoch": s["guest_epoch"], "expires_ms": s["expires_ms"]})


func accept(sid: String) -> bool:
	var accepted := _send(sid, "accept")
	if not accepted:
		print("DuetSession refused accept %s status=%s" % [sid, state(sid).get("status", "unknown")])
	return accepted


func set_ready(sid: String, ready: bool) -> bool:
	return _send(sid, "ready") if ready else leave(sid)


## Bind one local lesson to this session before issuing learned cues.
func bind_lesson(sid: String, lesson: Object) -> bool:
	if not is_instance_valid(_fabric) or not _sessions.has(sid) or not is_instance_valid(lesson):
		return false
	if _terminal(String(_sessions[sid]["status"])):
		return false
	if _local_lessons.has(sid) and _local_lessons[sid] != lesson:
		return false
	_local_lessons[sid] = lesson
	var callback := _on_local_lesson_changed.bind(lesson)
	if not lesson.state_changed.is_connected(callback):
		lesson.state_changed.connect(callback)
	return true


## Score the bound lesson here; a caller supplied score cannot issue a cue.
func recognize_local(sid: String, values: PackedFloat32Array) -> Dictionary:
	_issued_cues.erase(sid)
	var s := state(sid)
	if _paused or s.is_empty() or not _local_lessons.has(sid) or not is_instance_valid(_fabric):
		return {}
	if (s["withdrawn"] as Dictionary).has(_fabric.fabric_id):
		return {}
	var lesson = _local_lessons[sid]
	if not is_instance_valid(lesson) or not lesson.consent_granted():
		return {}
	if s["status"] != "active" or not bool(s["ready"].get(s["host"], false)) \
			or not bool(s["ready"].get(s["guest"], false)):
		return {}
	var score: Dictionary = lesson.score(values)
	var cue: Dictionary = _DuetCue.from_lesson(lesson, score, Clock.now_ns())
	if not cue.is_empty():
		_issued_cues[sid] = cue.duplicate(true)
	return cue


func _local_cue_current(sid: String, cue: Dictionary) -> bool:
	if not _DuetCue.validate(cue) or not _local_lessons.has(sid):
		return false
	var lesson = _local_lessons[sid]
	return is_instance_valid(lesson) and lesson.consent_granted() \
		and lesson.exemplar_count() > 0 \
		and String(cue["skill_id"]) == lesson.skill_id \
		and String(cue["name"]) == lesson.confirmed_skill_name() \
		and int(cue["revision"]) == lesson.revision()


func contribute(sid: String, cue: Variant) -> bool:
	if cue is String:
		return not cue.is_empty() and _send(sid, "cue", {"cue": cue})
	if not cue is Dictionary or not is_instance_valid(_fabric) or not _sessions.has(sid):
		return false
	if (_sessions[sid]["withdrawn"] as Dictionary).has(_fabric.fabric_id):
		return false
	if not _issued_cues.has(sid) or cue != _issued_cues[sid] \
			or not _local_cue_current(sid, cue):
		return false
	var sent := _send(sid, "cue", {"cue": cue.duplicate(true), "owner": _fabric.fabric_id})
	if sent:
		_issued_cues.erase(sid)
	return sent


func withdraw_cue(sid: String, skill_id: String) -> bool:
	if not is_instance_valid(_fabric) or not _sessions.has(sid):
		return false
	var own := _fabric.fabric_id
	var cues: Dictionary = _sessions[sid]["cues"]
	if not cues.has(own) or not cues[own] is Dictionary:
		_issued_cues.erase(sid)
		return false
	if String(cues[own].get("skill_id", "")) != skill_id:
		return false
	var sent := _send(sid, "withdraw", {"owner": own, "skill_id": skill_id})
	if sent:
		_issued_cues.erase(sid)
	return sent


func _on_local_lesson_changed(_snapshot: Dictionary, lesson: Object) -> void:
	for sid in _local_lessons.keys():
		if _local_lessons[sid] == lesson:
			_sync_local_lesson(String(sid))


func _sync_local_lesson(sid: String) -> void:
	if _issued_cues.has(sid) and not _local_cue_current(sid, _issued_cues[sid]):
		_issued_cues.erase(sid)
	if not is_instance_valid(_fabric) or not _sessions.has(sid):
		return
	var own := _fabric.fabric_id
	var cues: Dictionary = _sessions[sid]["cues"]
	if cues.has(own) and cues[own] is Dictionary \
			and not _local_cue_current(sid, cues[own]):
		withdraw_cue(sid, String(cues[own]["skill_id"]))


func _strip_learned_cues(s: Dictionary) -> void:
	var cues: Dictionary = s["cues"]
	for owner in cues.keys():
		if cues[owner] is Dictionary:
			s["withdrawn"][owner] = String(cues[owner].get("skill_id", ""))
			cues.erase(owner)


func leave(sid: String) -> bool:
	return _send(sid, "leave")


func cancel(sid: String) -> bool:
	return _send(sid, "cancel")


func state(sid: String) -> Dictionary:
	if not is_instance_valid(_fabric):
		_finish(sid, "incomplete")
	_expire_due(sid)
	return (_sessions[sid] as Dictionary).duplicate(true) if _sessions.has(sid) else {}


func shared_result(sid: String) -> Dictionary:
	var s := state(sid)
	_sync_local_lesson(sid)
	s = state(sid)
	if s.is_empty():
		return {"complete": false, "cues": {}, "provenance": {}}
	var host := String(s["host"])
	var guest := String(s["guest"])
	var ready: Dictionary = s["ready"]
	var cues: Dictionary = s["cues"]
	var provenance := {}
	for peer_id in cues.keys():
		var epoch := String(s["host_epoch"]) if peer_id == host else String(s["guest_epoch"])
		provenance[peer_id] = {"peer_id": peer_id, "sid": sid, "epoch": epoch}
	return {"complete": s["status"] == "active" and bool(s["accepted"])
		and bool(ready.get(host, false)) and bool(ready.get(guest, false))
		and cues.has(host) and cues.has(guest), "cues": cues,
		"provenance": provenance}


func _terminal(status: String) -> bool:
	return status in ["left", "cancelled", "expired", "incomplete"]


func _finish(sid: String, status: String) -> void:
	if not _sessions.has(sid):
		return
	var s: Dictionary = _sessions[sid]
	if _terminal(String(s["status"])):
		return
	s["status"] = status
	if is_instance_valid(_exchange):
		_exchange.call("finish", sid)
	_strip_learned_cues(s)
	_issued_cues.erase(sid)
	_pending.erase(sid)
	for id in _outbox.keys():
		var queued: Dictionary = _outbox[id]["body"]
		if String(queued.get("sid", "")) == sid \
				and String(queued.get("op", "")) != "exchange_attempt":
			_outbox.erase(id)
	session_changed.emit(sid)


func _emit_abort_raw(sid: String) -> void:
	if not is_instance_valid(_fabric) or _paused or not _sessions.has(sid):
		return
	var s: Dictionary = _sessions[sid]
	var own := _fabric.fabric_id
	var own_epoch := String(s["host_epoch"]) if own == s["host"] else String(s["guest_epoch"])
	var to_epoch := String(s["guest_epoch"]) if own == s["host"] else String(s["host_epoch"])
	if own_epoch != _epoch or to_epoch.is_empty():
		return
	_fabric.emit_event(WIRE_KIND, {"v": WIRE_VERSION, "sid": sid, "op": "abort",
		"event_id": _new_id(), "epoch": _epoch, "to_epoch": to_epoch,
		"host": s["host"], "guest": s["guest"]}, WIRE_TTL)


func _expire_due(sid: String) -> void:
	if not _sessions.has(sid):
		return
	var s: Dictionary = _sessions[sid]
	var status := String(s["status"])
	if status in ["invited", "active"] and _mono() >= int(s["deadline_ms"]):
		var result := "expired" if status == "invited" else "incomplete"
		_finish(sid, result)
		if status == "active":
			_emit_abort_raw(sid)
		print("DuetSession %s %s" % [sid, result])


func _send(sid: String, op: String, extra: Dictionary = {}) -> bool:
	if not is_instance_valid(_fabric) or _paused or not _sessions.has(sid):
		return false
	_expire_due(sid)
	var s: Dictionary = _sessions[sid]
	if _terminal(String(s["status"])):
		return false
	var own := _fabric.fabric_id
	if op == "cancel" and s["status"] == "invited" and s["host"] == own and String(s["guest_epoch"]).is_empty():
		_finish(sid, "cancelled")
		return true
	var own_epoch := String(s["host_epoch"]) if own == s["host"] else String(s["guest_epoch"])
	var to_epoch := String(s["guest_epoch"]) if own == s["host"] else String(s["host_epoch"])
	if own_epoch != _epoch or to_epoch.is_empty():
		return false
	var body := extra.duplicate()
	body.merge({"v": WIRE_VERSION, "sid": sid, "op": op,
		"event_id": _new_id(), "epoch": _epoch, "to_epoch": to_epoch,
		"host": s["host"], "guest": s["guest"]}, true)
	if _apply(own, body) != APPLIED:
		return false
	if op in ["invite", "accept", "ready", "cue", "withdraw"]:
		_queue_send(body)
	else:
		_fabric.emit_event(WIRE_KIND, body, WIRE_TTL)
	_drain(sid)
	return true


func send_exchange(sid: String, op: String, extra: Dictionary) -> String:
	if not is_instance_valid(_exchange) or not is_instance_valid(_fabric) or _paused \
			or not _sessions.has(sid) or op not in ["exchange_call", "exchange_response", "exchange_attempt"]:
		return ""
	var s: Dictionary = _sessions[sid]
	var terminal_attempt := op == "exchange_attempt" and _terminal(String(s["status"]))
	if _terminal(String(s["status"])) and not terminal_attempt:
		return ""
	if not terminal_attempt:
		_expire_due(sid)
		if _terminal(String(s["status"])):
			return ""
	var own := _fabric.fabric_id
	var own_epoch := String(s["host_epoch"]) if own == s["host"] else String(s["guest_epoch"])
	var to_epoch := String(s["guest_epoch"]) if own == s["host"] else String(s["host_epoch"])
	if own_epoch != _epoch or to_epoch.is_empty():
		return ""
	var body := extra.duplicate(true)
	body.merge({"v": WIRE_VERSION, "sid": sid, "op": op, "event_id": _new_id(),
		"epoch": _epoch, "to_epoch": to_epoch, "host": s["host"], "guest": s["guest"]}, true)
	if _apply(own, body) != APPLIED:
		return ""
	_queue_send(body)
	_drain(sid)
	return String(body["event_id"])


func _queue_send(body: Dictionary) -> void:
	var id := String(body["event_id"])
	_outbox[id] = {"body": body.duplicate(true), "next_ms": _mono() + RESEND_MS}
	_fabric.emit_event(WIRE_KIND, body, WIRE_TTL)


func tick() -> void:
	if not is_instance_valid(_fabric):
		for sid in _sessions.keys():
			_finish(sid, "incomplete")
		return
	var tree_paused := get_tree() != null and get_tree().paused
	if tree_paused:
		if not _tree_was_paused:
			_tree_was_paused = true
			pause()
		return
	if _tree_was_paused:
		_tree_was_paused = false
		if not _os_paused:
			resume()
	if _paused:
		return
	var now := _mono()
	for sid in _local_lessons.keys():
		_sync_local_lesson(String(sid))
	if now >= _next_hello:
		_hello()
	var count := _fabric.peer_count()
	# A count drop without a mapped identity is conservatively a failed duet.
	if count >= 0 and _last_peer_count >= 0 and count < _last_peer_count:
		for sid in _sessions.keys():
			_finish(sid, "incomplete")
	if count >= 0:
		_last_peer_count = count
	for sid in _sessions.keys():
		_expire_due(sid)
		if _sessions[sid]["status"] == "invited" and _sessions[sid]["host"] == _fabric.fabric_id:
			_try_invite(sid)
	for sid in _pending.keys():
		for key in (_pending[sid] as Dictionary).keys():
			if now - int(_pending[sid][key]["at_ms"]) >= INVITE_TTL_MS:
				_pending[sid].erase(key)
		if (_pending[sid] as Dictionary).is_empty():
			_pending.erase(sid)
	for id in _outbox.keys():
		if not _outbox.has(id):
			continue
		var entry: Dictionary = _outbox[id]
		var body: Dictionary = entry["body"]
		var sid := String(body["sid"])
		if not _sessions.has(sid) or (_terminal(String(_sessions[sid]["status"])) \
				and String(body.get("op", "")) != "exchange_attempt"):
			_outbox.erase(id)
		elif now >= int(entry["next_ms"]):
			entry["next_ms"] = now + RESEND_MS
			_fabric.emit_event(WIRE_KIND, body, WIRE_TTL)


func pause() -> void:
	if _paused:
		return
	for sid in _sessions.keys():
		if _terminal(String(_sessions[sid]["status"])):
			continue
		_finish(sid, "incomplete")
		_emit_abort_raw(sid)
	_paused = true
	_outbox.clear()
	_pending.clear()


func resume() -> void:
	if not _paused or _os_paused or _tree_was_paused:
		return
	_epoch = Crypto.new().generate_random_bytes(12).hex_encode()
	_event_number = 0
	_peer_epochs.clear()
	_paused = false
	_last_peer_count = _fabric.peer_count() if is_instance_valid(_fabric) else -1
	_hello()


func _on_peer_lost(id: String) -> void:
	# Retain the epoch: reconnecting the same process must still work.
	for sid in _sessions.keys():
		var s: Dictionary = _sessions[sid]
		if s["host"] == id or s["guest"] == id:
			_finish(sid, "incomplete")


func _on_fabric_event(src: String, kind: String, body: Dictionary, prov: String) -> void:
	if not is_instance_valid(_fabric) or _paused or kind != WIRE_KIND or prov != PROV_SELF or src == _fabric.fabric_id:
		return
	if not _wire_version_ok(body):
		return
	var op := String(body.get("op", ""))
	if op == "hello":
		var epoch := String(body.get("epoch", ""))
		if epoch.is_empty() or (_retired.has(src) and (_retired[src] as Dictionary).has(epoch)):
			return
		var old := String(_peer_epochs.get(src, ""))
		if old != "" and old != epoch:
			if not _retired.has(src):
				_retired[src] = {}
			_retired[src][old] = true
			_on_peer_lost(src)
		_peer_epochs[src] = epoch
		for sid in _sessions.keys():
			if _sessions[sid]["host"] == _fabric.fabric_id and _sessions[sid]["guest"] == src:
				_try_invite(sid)
		for sid in _pending.keys():
			_drain(sid)
		return
	if String(body.get("to_epoch", "")) != _epoch:
		return
	if op == "ack":
		var id := String(body.get("ack_id", ""))
		if _outbox.has(id):
			var sent: Dictionary = _outbox[id]["body"]
			var other := String(sent["guest"]) if sent["host"] == _fabric.fabric_id else String(sent["host"])
			if src == other and String(body.get("epoch", "")) == String(sent["to_epoch"]) \
					and String(body.get("sid", "")) == String(sent["sid"]) \
					and String(body.get("host", "")) == String(sent["host"]) \
					and String(body.get("guest", "")) == String(sent["guest"]):
				_outbox.erase(id)
		return
	var result := _apply(src, body)
	var sid := String(body.get("sid", ""))
	if result == APPLIED or result == DUP:
		_ack(body)
		if result == APPLIED:
			_drain(sid)
	elif result == WAIT:
		_enqueue(src, body)


func _ack(body: Dictionary) -> void:
	_fabric.emit_event(WIRE_KIND, {"v": WIRE_VERSION, "op": "ack",
		"sid": body["sid"], "host": body["host"], "guest": body["guest"],
		"epoch": _epoch, "to_epoch": body["epoch"],
		"event_id": _new_id(), "ack_id": body["event_id"]}, WIRE_TTL)


func _enqueue(src: String, body: Dictionary) -> void:
	var sid := String(body.get("sid", ""))
	if not _shape(src, body):
		return
	var total := 0
	for pending_sid in _pending:
		total += (_pending[pending_sid] as Dictionary).size()
	if total >= PENDING_CAP:
		return
	if not _pending.has(sid):
		_pending[sid] = {}
	var key := src + ":" + String(body["event_id"])
	if not _pending[sid].has(key):
		_pending[sid][key] = {"src": src, "body": body.duplicate(true), "at_ms": _mono()}


func _drain(sid: String) -> void:
	var progress := true
	while progress and _pending.has(sid):
		progress = false
		for key in (_pending[sid] as Dictionary).keys():
			if not _pending.has(sid):
				return
			var item: Dictionary = _pending[sid][key]
			var result := _apply(String(item["src"]), item["body"])
			if result == APPLIED or result == DUP:
				_ack(item["body"])
			if not _pending.has(sid):
				return
			if result != WAIT:
				_pending[sid].erase(key)
				progress = true
		if (_pending[sid] as Dictionary).is_empty():
			_pending.erase(sid)


func _shape(src: String, body: Dictionary) -> bool:
	var sid := String(body.get("sid", ""))
	var host := String(body.get("host", ""))
	var guest := String(body.get("guest", ""))
	var op := String(body.get("op", ""))
	return (not sid.is_empty() and not host.is_empty() and not guest.is_empty()
		and sid.begins_with(host + ":") and host != guest
		and not String(body.get("event_id", "")).is_empty()
		and not String(body.get("epoch", "")).is_empty()
		and (src == host or src == guest)
		and (_fabric.fabric_id == host or _fabric.fabric_id == guest)
		and op in ["invite", "accept", "ready", "cue", "withdraw", "leave", "cancel", "abort",
			"exchange_call", "exchange_response", "exchange_attempt"])


## Remote "v" may be any JSON value; int() on a non-number would error.
static func _wire_version_ok(body: Dictionary) -> bool:
	var v: Variant = body.get("v", null)
	return (typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT) and float(v) == float(WIRE_VERSION)


## A remote invite's wall-clock expiry, or -1 when it is not a finite whole
## number of ms in a sane window (past values stay valid so the caller can
## log them as expired; far-future ones are refused).
func _remote_expiry(value: Variant) -> int:
	var t := typeof(value)
	if t != TYPE_INT and t != TYPE_FLOAT:
		return -1
	var f := float(value)
	if is_nan(f) or is_inf(f) or f < 0.0 or f != floorf(f):
		return -1
	if f > float(_wall()) + float(INVITE_TTL_MS + MAX_EXPIRY_SKEW_MS):
		return -1
	return int(f)


func _apply(src: String, body: Dictionary) -> int:
	if not is_instance_valid(_fabric) or not _wire_version_ok(body) or not _shape(src, body):
		return REJECT
	var own := _fabric.fabric_id
	if src != own:
		if String(body.get("to_epoch", "")) != _epoch:
			return REJECT
		if not _peer_epochs.has(src):
			return WAIT
		if String(_peer_epochs[src]) != String(body["epoch"]):
			return REJECT
	var sid := String(body["sid"])
	var op := String(body["op"])
	var host := String(body["host"])
	var guest := String(body["guest"])
	var key := src + ":" + String(body["event_id"])
	if op == "invite":
		if src != host:
			return REJECT
		if _sessions.has(sid):
			_expire_due(sid)
			var existing: Dictionary = _sessions[sid]
			if existing["host"] != host or existing["guest"] != guest \
					or String(existing["host_epoch"]) != String(body["epoch"]):
				return REJECT
			return DUP if (_seen[sid] as Dictionary).has(key) else REJECT
		var expires_ms := _remote_expiry(body.get("expires_ms", null))
		if expires_ms < 0:
			print("DuetSession refused malformed invite expiry %s" % sid)
			return REJECT
		if _wall() >= expires_ms:
			print("DuetSession refused expired invite %s" % sid)
			return REJECT
		var remaining := mini(INVITE_TTL_MS, expires_ms - _wall())
		_sessions[sid] = {"host": host, "guest": guest, "status": "invited",
			"accepted": false, "ready": {host: false, guest: false}, "cues": {}, "withdrawn": {},
			"deadline_ms": _mono() + remaining, "expires_ms": expires_ms,
			"host_epoch": body["epoch"], "guest_epoch": _epoch, "invite_sent": true}
		_seen[sid] = {key: true}
		session_changed.emit(sid)
		return APPLIED
	if not _sessions.has(sid):
		if op == "exchange_response":
			return REJECT
		if op in ["exchange_call", "exchange_attempt"]:
			return WAIT
		if op != "leave" and op != "abort" and not (op == "cancel" and src == host):
			return WAIT
		_sessions[sid] = {"host": host, "guest": guest,
			"status": "incomplete" if op == "abort" else ("left" if op == "leave" else "cancelled"),
			"accepted": false, "ready": {host: false, guest: false}, "cues": {}, "withdrawn": {},
			"deadline_ms": 0, "expires_ms": 0,
			"host_epoch": String(body["epoch"]) if src == host else "",
			"guest_epoch": String(body["epoch"]) if src == guest else "",
			"invite_sent": false}
		_seen[sid] = {key: true}
		_pending.erase(sid)
		session_changed.emit(sid)
		return APPLIED
	_expire_due(sid)
	var s: Dictionary = _sessions[sid]
	if s["host"] != host or s["guest"] != guest:
		return REJECT
	var pinned := String(s["host_epoch"]) if src == host else String(s["guest_epoch"])
	if pinned != String(body["epoch"]):
		return REJECT
	if (_seen[sid] as Dictionary).has(key):
		return DUP
	if op in ["exchange_call", "exchange_response", "exchange_attempt"]:
		if not is_instance_valid(_exchange):
			return REJECT
		var exchange_result := int(_exchange.call("apply", src, body, s))
		if exchange_result != APPLIED:
			return exchange_result
		_seen[sid][key] = true
		session_changed.emit(sid)
		_exchange.call("committed", src, body)
		return APPLIED
	if _terminal(String(s["status"])):
		return REJECT
	match op:
		"accept":
			if src != guest or s["status"] != "invited":
				return REJECT
			s["accepted"] = true
			s["status"] = "active"
			s["deadline_ms"] = _mono() + SESSION_TTL_MS
		"ready":
			if s["status"] != "active":
				return WAIT
			if bool(s["ready"][src]):
				return REJECT
			s["ready"][src] = true
		"cue":
			var candidate: Variant = body.get("cue", null)
			if (s["withdrawn"] as Dictionary).has(src):
				return REJECT
			if candidate is Dictionary:
				if String(body.get("owner", "")) != src or not _DuetCue.validate(candidate):
					return REJECT
			elif not candidate is String or String(candidate).is_empty():
				return REJECT
			if s["status"] != "active" or not bool(s["ready"][host]) or not bool(s["ready"][guest]):
				return WAIT
			if s["cues"].has(src):
				return REJECT
			s["cues"][src] = candidate.duplicate(true) if candidate is Dictionary else candidate
		"withdraw":
			if s["status"] != "active" or String(body.get("owner", "")) != src:
				return REJECT
			var withdrawn_id := String(body.get("skill_id", ""))
			if withdrawn_id.is_empty() or (s["withdrawn"] as Dictionary).has(src):
				return REJECT
			if s["cues"].has(src):
				if not s["cues"][src] is Dictionary \
						or String(s["cues"][src].get("skill_id", "")) != withdrawn_id:
					return REJECT
				s["cues"].erase(src)
			s["withdrawn"][src] = withdrawn_id
		"leave":
			s["status"] = "left"
		"cancel":
			if src != host:
				return REJECT
			s["status"] = "cancelled"
		"abort":
			s["status"] = "incomplete"
		_:
			return REJECT
	_seen[sid][key] = true
	if _terminal(String(s["status"])):
		if is_instance_valid(_exchange):
			_exchange.call("finish", sid)
		_strip_learned_cues(s)
		_pending.erase(sid)
	session_changed.emit(sid)
	return APPLIED
