extends SceneTree
## Exchange transport test: valid synthetic DuetCues enter through the trusted session seam.
## This checks LAN ordering and settlement, not lesson recognition.
const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const DuetScript := preload("res://scripts/logic/mesh/duet_session.gd")
const ExchangeScript := preload("res://scripts/logic/mesh/duet_exchange.gd")
const CueScript := preload("res://scripts/logic/mesh/duet_cue.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const DIR := "res://scratch/skill/lesson_windows_duet_exchange"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _air = Air.new()
var _key_i := 0
var _checks := 0
var _fails := 0
var _token := ""
var _now := 0
var _seq := 0
var _host: Node
var _guest: Node
var _ds_host: Node
var _ds_guest: Node
var _ex_host
var _ex_guest
var _cues: Dictionary = {}
var _captured: Array = []
var _host_signals: Array = []
var _guest_signals: Array = []

func _initialize() -> void:
	HandIns.wire()  # (port) the shell's hand-ins: see scripts/integration/hand_ins.gd
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])

func _wait_for(predicate: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 4000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout

func _peer(who: String) -> Node:
	var peer: Node = WmnScript.new()
	peer.link = _air.link()
	peer.key = Keys.key(_key_i)
	_key_i += 1
	peer.keep_ledger = false
	peer.bio_pulse = false
	root.add_child(peer)
	_check(peer.start(who) == OK, "%s starts over the link" % who)
	peer.set_process(false)
	return peer

func _fixture(seed_value: float) -> Dictionary:
	_seq += 1
	var channels: Array = []
	channels.append_array(Magnetic.channel_manifest())
	channels.append(Light.channel_manifest(false))
	channels.append(Proximity.channel_manifest())
	channels.append_array(Pressure.channel_manifest())
	var values := PackedFloat32Array()
	values.resize(channels.size() * 40)
	for ch in channels.size():
		for t in 40:
			values[ch * 40 + t] = sin(float(t) * 0.3 + seed_value + float(ch) * 0.7)
	var suffix := "exchange-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix, "session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix, "recording_group_id": "group-" + suffix,
		"channels": channels, "values": values, "rate_hz": 10.0,
		"provenance": "fixture", "unit_fixture": true, "tensor_dir": DIR})

func _lesson(skill_id: String, name: String, seed_value: float) -> Dictionary:
	var lesson: SkillLesson = SkillLessonScript.new()
	lesson.configure(skill_id, name)
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var built := _fixture(seed_value)
	for i in 4:
		lesson.teach(built["window"], built["values"], "yes")
	lesson.confirm_skill_name(name)
	return {"lesson": lesson, "values": built["values"]}

func _ready(sid: String) -> bool:
	for duet in [_ds_host, _ds_guest]:
		var ready: Dictionary = duet.state(sid).get("ready", {})
		if not bool(ready.get(_host.fabric_id(), false)) or not bool(ready.get(_guest.fabric_id(), false)):
			return false
	return true

func _active() -> String:
	var sid: String = _ds_host.invite(_guest.fabric_id())
	await _wait_for(func(): return String(_ds_guest.state(sid).get("status", "")) == "invited")
	if String(_ds_guest.state(sid).get("status", "")) != "invited":
		_check(false, "guest receives invite")
		return ""
	_check(_ds_guest.accept(sid), "guest accepts")
	await _wait_for(func(): return String(_ds_host.state(sid).get("status", "")) == "active")
	if String(_ds_host.state(sid).get("status", "")) != "active":
		_check(false, "host sees active session")
		return ""
	_check(_ds_host.set_ready(sid, true) and _ds_guest.set_ready(sid, true), "both peers ready")
	await _wait_for(func(): return _ready(sid))
	if not _ready(sid):
		_check(false, "both peers see readiness")
		return ""
	var lesson_h := _lesson("skill-host-" + sid.left(6), "host wave", 0.0)
	var lesson_g := _lesson("skill-guest-" + sid.left(6), "guest tilt", 0.7)
	_check(_ds_host.bind_lesson(sid, lesson_h["lesson"]) and _ds_guest.bind_lesson(sid, lesson_g["lesson"]), "each peer binds its own lesson")
	var a: Dictionary = _ds_host.recognize_local(sid, lesson_h["values"])
	var b: Dictionary = _ds_guest.recognize_local(sid, lesson_g["values"])
	_cues[sid] = {"host": a, "guest": b}
	_check(CueScript.validate(a) and CueScript.validate(b), "recognized cues validate")
	_check(_ds_host.contribute(sid, a), "host cue enters trusted transport")
	_check(_ds_guest.contribute(sid, b), "guest cue enters trusted transport")
	await _wait_for(func(): return bool(_ds_host.shared_result(sid).get("complete", false)) and bool(_ds_guest.shared_result(sid).get("complete", false)))
	if not bool(_ds_host.shared_result(sid).get("complete", false)) or not bool(_ds_guest.shared_result(sid).get("complete", false)):
		_check(false, "both peers receive cues")
		return ""
	return sid

func _equal(sid: String, label: String) -> bool:
	var a: Array = _ex_host.attempts(sid)
	var b: Array = _ex_guest.attempts(sid)
	_check(a == b and a.size() == 1, "%s: peer attempt lists equal" % label)
	_check(_host_signals.count(sid) == 1 and _guest_signals.count(sid) == 1, "%s: one settlement signal per peer" % label)
	return a == b and a.size() == 1

func _call(sid: String) -> Dictionary:
	var event_id: String = _ex_host.issue_call(sid, _cues[sid]["host"])
	_check(not event_id.is_empty(), "host issues its contributed CALL")
	if event_id.is_empty():
		return {}
	var key: String = _host.fabric_id() + ":" + event_id
	await _wait_for(func(): return _ds_guest._seen.has(sid) and _ds_guest._seen[sid].has(key))
	_check(_ds_guest._seen.has(sid) and _ds_guest._seen[sid].has(key), "guest receives CALL over LAN")
	return {"event_id": event_id, "epoch": _ds_host.state(sid)["host_epoch"]}

func _respond(sid: String, call_ref: Dictionary) -> String:
	return _ex_guest.respond(sid, call_ref, _cues[sid]["guest"])

func _capture_event(src: String, kind: String, body: Dictionary, prov: String) -> void:
	if src == _host.fabric_id() and kind == DuetScript.WIRE_KIND and prov == DuetScript.PROV_SELF:
		_captured.append(body.duplicate(true))

func _captured_op(sid: String, op: String) -> Dictionary:
	for body in _captured:
		if String(body.get("sid", "")) == sid and String(body.get("op", "")) == op:
			return body
	return {}

func _queued_op(sid: String, op: String) -> Dictionary:
	for entry in _ds_host._outbox.values():
		var body: Dictionary = entry["body"]
		if String(body.get("sid", "")) == sid and String(body.get("op", "")) == op:
			return body.duplicate(true)
	return {}

func _run() -> void:
	_token = "duet-exchange-%d" % Time.get_ticks_usec()
	_host = _peer("exchange-host")
	_guest = _peer("exchange-guest")
	await _wait_for(func(): return _host.fabric.peer_count() == 1 and _guest.fabric.peer_count() == 1)
	if _host.fabric.peer_count() != 1 or _guest.fabric.peer_count() != 1:
		_check(false, "LAN peers discover each other")
		_done()
		return
	_ds_host = DuetScript.new()
	_ds_guest = DuetScript.new()
	root.add_child(_ds_host)
	root.add_child(_ds_guest)
	_ds_host.attach(_host.fabric)
	_ds_guest.attach(_guest.fabric)
	await _wait_for(func(): return _ds_host._peer_epochs.has(_guest.fabric_id()) and _ds_guest._peer_epochs.has(_host.fabric_id()))
	if not _ds_host._peer_epochs.has(_guest.fabric_id()) or not _ds_guest._peer_epochs.has(_host.fabric_id()):
		_check(false, "peers exchange epochs")
		_done()
		return
	_now = Time.get_ticks_msec()
	_ds_host.clock_ms = func(): return _now
	_ds_guest.clock_ms = func(): return _now
	_ex_host = ExchangeScript.new()
	_ex_guest = ExchangeScript.new()
	_ex_host.attach(_ds_host)
	_ex_guest.attach(_ds_guest)
	_ex_host.attempt_settled.connect(func(sid, _attempt): _host_signals.append(sid))
	_ex_guest.attempt_settled.connect(func(sid, _attempt): _guest_signals.append(sid))

	var sid := await _active()
	if sid.is_empty():
		_done()
		return
	var ref := await _call(sid)
	var response_id := _respond(sid, ref)
	_check(not response_id.is_empty(), "guest responds to known CALL reference")
	await _wait_for(func(): return _ex_host.attempts(sid).size() == 1 and _ex_guest.attempts(sid).size() == 1)
	if not _equal(sid, "matched"):
		_done()
		return
	var attempt: Dictionary = _ex_host.attempts(sid)[0]
	_check(bool(attempt.get("matched", false)) and String(attempt.get("status", "")) == "matched", "host accepts matching response")
	_check(attempt.get("call_ref", {}) == ref and attempt.get("response_ref", {}) == {"event_id": response_id, "epoch": _ds_guest.state(sid)["guest_epoch"]}, "attempt pins both event and process epochs")
	_check(int(attempt.get("t_response", -1)) >= int(attempt.get("t_call", 0)) and int(attempt.get("latency_ms", -1)) == int(attempt["t_response"]) - int(attempt["t_call"]), "attempt records nonnegative latency")
	_check(_respond(sid, ref).is_empty(), "duplicate RESPONSE refused")
	_check(_ex_host.issue_call(sid, _cues[sid]["host"]).is_empty(), "second CALL refused")
	_check(_ex_host.attempts(sid) == [attempt], "duplicate actions leave attempt immutable")

	sid = await _active()
	if sid.is_empty():
		_done()
		return
	ref = await _call(sid)
	_check(_respond(sid, {"event_id": "unknown-call", "epoch": ref["epoch"]}).is_empty(), "unknown CALL reference refused")
	_check(_ex_host.attempts(sid).is_empty(), "unknown reference settles nothing")
	_check(not _respond(sid, ref).is_empty(), "valid RESPONSE still accepted after unknown reference")
	await _wait_for(func(): return _ex_guest.attempts(sid).size() == 1)
	if not _equal(sid, "unknown reference"):
		_done()
		return

	sid = await _active()
	if sid.is_empty():
		_done()
		return
	ref = await _call(sid)
	var before_expiry: Dictionary = _ds_host.state(sid)
	_now += DuetScript.SESSION_TTL_MS + 1
	_check(String(_ds_host.state(sid).get("status", "")) == "incomplete", "session TTL expires")
	_check(_respond(sid, ref).is_empty(), "late RESPONSE refused")
	var late_wire := {"v": DuetScript.WIRE_VERSION, "sid": sid, "host": before_expiry["host"],
		"guest": before_expiry["guest"], "op": "exchange_response", "event_id": "late-response",
		"epoch": before_expiry["guest_epoch"], "to_epoch": before_expiry["host_epoch"],
		"call_ref": ref, "cue": _cues[sid]["guest"]}
	_check(_ds_host._apply(_guest.fabric_id(), late_wire) == DuetScript.REJECT, "late wire RESPONSE rejected at host")
	_check(_ex_host.attempts(sid).size() == 1, "expiry settles CALL once")
	await _wait_for(func(): return _ex_guest.attempts(sid).size() == 1)
	if not _equal(sid, "late"):
		_done()
		return
	_check(not bool(_ex_host.attempts(sid)[0].get("matched", true)) and String(_ex_host.attempts(sid)[0].get("status", "")) == "unanswered", "late CALL settles unanswered")

	sid = await _active()
	if sid.is_empty():
		_done()
		return
	ref = await _call(sid)
	_check(_ds_host.leave(sid), "host leaves before RESPONSE")
	await _wait_for(func(): return _ex_guest.attempts(sid).size() == 1)
	if not _equal(sid, "leave before"):
		_done()
		return
	_check(not bool(_ex_host.attempts(sid)[0].get("matched", true)), "leave before RESPONSE is unanswered")
	_check(_respond(sid, ref).is_empty(), "RESPONSE after leave refused")

	sid = await _active()
	if sid.is_empty():
		_done()
		return
	ref = await _call(sid)
	_check(not _respond(sid, ref).is_empty(), "guest responds before leave")
	await _wait_for(func(): return _ex_guest.attempts(sid).size() == 1)
	if not _equal(sid, "leave after"):
		_done()
		return
	attempt = _ex_host.attempts(sid)[0].duplicate(true)
	_check(_ds_host.leave(sid), "host leaves after settlement")
	await _wait_for(func(): return String(_ds_guest.state(sid).get("status", "")) == "left")
	_check(_ex_host.attempts(sid) == [attempt] and _ex_guest.attempts(sid) == [attempt], "leave preserves settled attempt")
	_check(_host_signals.count(sid) == 1 and _guest_signals.count(sid) == 1, "leave does not emit settlement twice")

	sid = await _active()
	if sid.is_empty():
		_done()
		return
	_captured.clear()
	_guest.fabric.fabric_event.connect(_capture_event)
	_guest.fabric.fabric_event.disconnect(_ds_guest._on_fabric_event)
	var delayed_id: String = _ex_host.issue_call(sid, _cues[sid]["host"])
	_check(not delayed_id.is_empty(), "host issues reorder CALL")
	var delayed_call: Dictionary = _queued_op(sid, "exchange_call")
	_check(not delayed_call.is_empty(), "CALL body retained for reordered delivery")
	if delayed_call.is_empty():
		_done()
		return
	_check(_ds_host.leave(sid), "host leaves before delayed CALL reaches guest")
	await _wait_for(func(): return not _captured_op(sid, "leave").is_empty())
	var leave_body: Dictionary = _captured_op(sid, "leave")
	var attempt_body: Dictionary = _queued_op(sid, "exchange_attempt")
	_check(not leave_body.is_empty() and not attempt_body.is_empty(), "capture LEAVE and terminal attempt bodies")
	if leave_body.is_empty() or attempt_body.is_empty():
		_done()
		return
	_ds_guest._on_fabric_event(_host.fabric_id(), DuetScript.WIRE_KIND, leave_body, DuetScript.PROV_SELF)
	_check(String(_ds_guest.state(sid).get("status", "")) == "left", "guest applies LEAVE first")
	_ds_guest._on_fabric_event(_host.fabric_id(), DuetScript.WIRE_KIND, attempt_body, DuetScript.PROV_SELF)
	_check(_ex_guest.attempts(sid).size() == 1, "self-contained attempt applies after LEAVE")
	_ds_guest._on_fabric_event(_host.fabric_id(), DuetScript.WIRE_KIND, delayed_call, DuetScript.PROV_SELF)
	_ds_guest._on_fabric_event(_host.fabric_id(), DuetScript.WIRE_KIND, attempt_body, DuetScript.PROV_SELF)
	_check(_equal(sid, "reordered terminal"), "reordered terminal attempt converges")
	_check(not bool(_ex_guest.attempts(sid)[0].get("matched", true)), "delayed CALL remains unanswered")
	_check(_guest_signals.count(sid) == 1, "replayed attempt emits settlement once")
	_guest.fabric.fabric_event.disconnect(_capture_event)
	_guest.fabric.fabric_event.connect(_ds_guest._on_fabric_event)
	_done()

func _done() -> void:
	if is_instance_valid(_host):
		_host.stop()
	if is_instance_valid(_guest):
		_guest.stop()
	for node in [_host, _guest, _ds_host, _ds_guest]:
		if is_instance_valid(node):
			node.free()
	print("DUET EXCHANGE: %d checks, %d failures" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
