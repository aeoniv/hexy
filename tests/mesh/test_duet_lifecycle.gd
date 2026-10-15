extends SceneTree
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const DuetScript := preload("res://scripts/logic/mesh/duet_session.gd")
const KIND := "duet_session"
const PROV := "self"

var _air = Air.new()
var _key_i := 0
var _checks := 0
var _fails := 0
var _token := ""
var _mono := [0]
var _wall := [0]
var _rx_a: Array[Dictionary] = []
var _rx_b: Array[Dictionary] = []
var _changes := [0]


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _wait_for(predicate: Callable, seconds: float = 4.0) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout


func _record_a(env: Dictionary) -> void:
	if String(env.get("kind", "")) == KIND:
		_rx_a.append(env.duplicate(true))


func _record_b(env: Dictionary) -> void:
	if String(env.get("kind", "")) == KIND:
		_rx_b.append(env.duplicate(true))


func _changed(_sid: String) -> void:
	_changes[0] += 1


func _peer(name: String) -> Wmn:
	var w: Wmn = WmnScript.new()
	w.link = _air.link()
	# One key per name: a restarted peer is the same Hexy (its id is its key's).
	w.key = Keys.key(1 if name.ends_with("beta") else 0)
	w.keep_ledger = false
	w.bio_pulse = false
	root.add_child(w)
	_check(w.start(name) == OK, "%s starts" % name)
	w.set_process(false)
	return w


func _duet(w: Wmn) -> DuetSession:
	var d: DuetSession = DuetScript.new()
	d.clock_ms = func(): return _mono[0]
	d.wall_ms = func(): return _wall[0]
	root.add_child(d)
	d.attach(w.fabric)
	return d


func _advance(ms: int, a: DuetSession, b: DuetSession) -> void:
	_mono[0] += ms
	_wall[0] += ms
	a.tick()
	b.tick()


func _count(events: Array[Dictionary], sid: String, op: String) -> int:
	var n := 0
	for env in events:
		var body: Dictionary = env.get("body", {})
		if String(body.get("sid", "")) == sid and String(body.get("op", "")) == op:
			n += 1
	return n


func _body(events: Array[Dictionary], sid: String, op: String) -> Dictionary:
	for env in events:
		var body: Dictionary = env.get("body", {})
		if String(body.get("sid", "")) == sid and String(body.get("op", "")) == op:
			return body.duplicate(true)
	return {}


func _same_event_ids(events: Array[Dictionary], sid: String, op: String) -> bool:
	var id := ""
	var count := 0
	for env in events:
		var body: Dictionary = env.get("body", {})
		if String(body.get("sid", "")) != sid or String(body.get("op", "")) != op:
			continue
		var current := String(body.get("event_id", ""))
		if id.is_empty():
			id = current
		if id != current:
			return false
		count += 1
	return count >= 2 and not id.is_empty()


func _ready(d: DuetSession, sid: String, aid: String, bid: String) -> bool:
	var r: Dictionary = d.state(sid).get("ready", {})
	return bool(r.get(aid, false)) and bool(r.get(bid, false))


func _retry(sender: DuetSession, receiver: DuetSession, receiver_fabric: MeshFabric,
		events: Array[Dictionary], sid: String, op: String, action: Callable) -> void:
	receiver_fabric.fabric_event.disconnect(receiver._on_fabric_event)
	_check(bool(action.call()), "%s begins" % op)
	await _wait_for(func(): return _count(events, sid, op) >= 1)
	_advance(DuetSession.RESEND_MS + 1, sender, receiver)
	await _wait_for(func(): return _count(events, sid, op) >= 2)
	_check(_same_event_ids(events, sid, op), "%s retry keeps application event id" % op)
	receiver_fabric.fabric_event.connect(receiver._on_fabric_event)
	var sender_fabric: MeshFabric = sender._fabric
	sender_fabric.fabric_event.disconnect(sender._on_fabric_event)
	_advance(DuetSession.RESEND_MS + 1, sender, receiver)
	var body := _body(events, sid, op)
	var seen_key := "%s:%s" % [sender_fabric.fabric_id, String(body.get("event_id", ""))]
	await _wait_for(func(): return receiver._seen.get(sid, {}).has(seen_key))
	await create_timer(0.1).timeout
	var after_first_delivery := receiver.state(sid)
	_check(receiver._seen.get(sid, {}).has(seen_key), "%s reaches receiver without ACK" % op)
	_check(sender._outbox.has(String(body.get("event_id", ""))),
		"%s remains pending when ACK is lost" % op)
	sender_fabric.fabric_event.connect(sender._on_fabric_event)
	_advance(DuetSession.RESEND_MS + 1, sender, receiver)
	await _wait_for(func(): return not sender._outbox.has(String(body.get("event_id", ""))))
	_check(receiver.state(sid) == after_first_delivery,
		"%s duplicate leaves receiver state unchanged" % op)
	_check(not sender._outbox.has(String(body.get("event_id", ""))),
		"%s duplicate is re-ACKed" % op)
	var count_after_ack := _count(events, sid, op)
	_advance(DuetSession.RESEND_MS + 1, sender, receiver)
	await create_timer(0.08).timeout
	_check(_count(events, sid, op) == count_after_ack,
		"%s does not resend after acknowledgement" % op)


func _wire(_src: String, sid: String, host: String, guest: String,
		epoch: String, to_epoch: String, op: String, event_id: String,
		cue: String = "") -> Dictionary:
	var b := {
		"v": 2, "sid": sid, "host": host, "guest": guest,
		"epoch": epoch, "to_epoch": to_epoch, "op": op,
		"event_id": event_id,
	}
	if op == "cue":
		b["cue"] = cue
	return b


func _run() -> void:
	_token = "duet-lifecycle-%d" % Time.get_ticks_usec()
	_mono[0] = Time.get_ticks_msec()
	_wall[0] = int(Time.get_unix_time_from_system() * 1000.0)
	var wa := _peer("lifecycle-alpha")
	var wb := _peer("lifecycle-beta")
	await _wait_for(func(): return wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1)
	_check(wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1,
		"both LAN peers discover the link")
	wa.fabric.envelope_received.connect(_record_a)
	wb.fabric.envelope_received.connect(_record_b)
	var da := _duet(wa)
	var db := _duet(wb)
	await _wait_for(func(): return da._peer_epochs.has(wb.fabric_id()) and db._peer_epochs.has(wa.fabric_id()))
	if not da._peer_epochs.has(wb.fabric_id()) or not db._peer_epochs.has(wa.fabric_id()):
		_advance(DuetSession.HELLO_MS + 1, da, db)
		await _wait_for(func(): return da._peer_epochs.has(wb.fabric_id()) and db._peer_epochs.has(wa.fabric_id()))
	_check(da._peer_epochs.has(wb.fabric_id()) and db._peer_epochs.has(wa.fabric_id()),
		"hello exchanges both epochs")
	var aid := wa.fabric_id()
	var bid := wb.fabric_id()

	# Invitation TTL is a local clock decision on both participants.
	var expired_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(expired_sid).get("status", "")) == "invited")
	_check(String(db.state(expired_sid).get("status", "")) == "invited",
		"guest receives a bounded invitation")
	_advance(DuetSession.INVITE_TTL_MS + 1, da, db)
	_check(String(da.state(expired_sid).get("status", "")) == "expired"
		and String(db.state(expired_sid).get("status", "")) == "expired",
		"invitation expires on both clocks")
	_check(not db.accept(expired_sid), "late accept is refused")
	_check(not bool(da.shared_result(expired_sid).get("complete", false)),
		"expired invitation never completes")

	# Drop only the application handler: the LAN still records retries.
	wb.fabric.fabric_event.disconnect(db._on_fabric_event)
	var sid: String = da.invite(bid)
	await _wait_for(func(): return _count(_rx_b, sid, "invite") >= 1)
	_advance(DuetSession.RESEND_MS + 1, da, db)
	await _wait_for(func(): return _count(_rx_b, sid, "invite") >= 2)
	_check(_same_event_ids(_rx_b, sid, "invite"), "invite retry keeps event id")
	wb.fabric.fabric_event.connect(db._on_fabric_event)
	_advance(DuetSession.RESEND_MS + 1, da, db)
	await _wait_for(func(): return String(db.state(sid).get("status", "")) == "invited")
	_check(String(db.state(sid).get("status", "")) == "invited",
		"guest receives retried invitation")
	await _wait_for(func(): return da._outbox.is_empty())
	_check(da._outbox.is_empty(), "invite acknowledgement stops resend")
	var invites_after_ack := _count(_rx_b, sid, "invite")
	_advance(DuetSession.RESEND_MS + 1, da, db)
	await create_timer(0.08).timeout
	_check(_count(_rx_b, sid, "invite") == invites_after_ack, "invite does not resend after acknowledgement")

	await _retry(db, da, wa.fabric, _rx_a, sid, "accept",
		func(): return db.accept(sid))
	await _wait_for(func(): return String(da.state(sid).get("status", "")) == "active")
	_check(String(da.state(sid).get("status", "")) == "active",
		"retried accept activates host")
	await _retry(da, db, wb.fabric, _rx_b, sid, "ready",
		func(): return da.set_ready(sid, true))
	await _wait_for(func(): return bool(db.state(sid).get("ready", {}).get(aid, false)))
	_check(db.set_ready(sid, true), "guest independently becomes ready")
	await _wait_for(func(): return _ready(da, sid, aid, bid) and _ready(db, sid, aid, bid))
	_check(_ready(da, sid, aid, bid) and _ready(db, sid, aid, bid),
		"both peers record both readiness events")
	await _retry(da, db, wb.fabric, _rx_b, sid, "cue",
		func(): return da.contribute(sid, "host-cue"))
	await _wait_for(func(): return db.shared_result(sid).get("cues", {}).has(aid))
	_check(db.contribute(sid, "guest-cue"), "guest contributes its own cue")
	await _wait_for(func(): return bool(da.shared_result(sid).get("complete", false)) and bool(db.shared_result(sid).get("complete", false)))
	_check(bool(da.shared_result(sid).get("complete", false))
		and bool(db.shared_result(sid).get("complete", false)),
		"acknowledged retries complete the same result")
	var before: Dictionary = db.state(sid)
	db.session_changed.connect(_changed)
	var changes_before: int = _changes[0]
	var duplicate := _body(_rx_b, sid, "cue")
	db._on_fabric_event(aid, KIND, duplicate, PROV)
	_check(db.state(sid) == before and _changes[0] == changes_before,
		"duplicate cue is idempotent")

	# Active sessions also have a deadline and cannot finish by expiration.
	var ttl_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(ttl_sid).get("status", "")) == "invited")
	_check(db.accept(ttl_sid), "guest accepts TTL session")
	await _wait_for(func(): return String(da.state(ttl_sid).get("status", "")) == "active")
	_check(da.set_ready(ttl_sid, true) and db.set_ready(ttl_sid, true),
		"both ready for TTL session")
	await _wait_for(func(): return _ready(da, ttl_sid, aid, bid) and _ready(db, ttl_sid, aid, bid))
	_check(da.contribute(ttl_sid, "single-cue"), "one cue precedes active TTL")
	_advance(DuetSession.SESSION_TTL_MS + 1, da, db)
	_check(String(da.state(ttl_sid).get("status", "")) == "incomplete"
		and String(db.state(ttl_sid).get("status", "")) == "incomplete",
		"active session TTL ends incomplete on both peers")
	_check(not bool(da.shared_result(ttl_sid).get("complete", false))
		and not da.shared_result(ttl_sid).get("cues", {}).has(bid),
		"active expiry cannot invent the missing cue")

	# Deliberately reorder valid wire messages at the host's application entry.
	var order_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(order_sid).get("status", "")) == "invited")
	var cue := _wire(bid, order_sid, aid, bid, db._epoch, da._epoch,
		"cue", "order-cue", "ordered-cue")
	var ready := _wire(bid, order_sid, aid, bid, db._epoch, da._epoch,
		"ready", "order-ready")
	var accept := _wire(bid, order_sid, aid, bid, db._epoch, da._epoch,
		"accept", "order-accept")
	da._on_fabric_event(bid, KIND, cue, PROV)
	da._on_fabric_event(bid, KIND, ready, PROV)
	_check(String(da.state(order_sid).get("status", "")) == "invited"
		and da.state(order_sid).get("cues", {}).is_empty(),
		"early ready and cue do not bypass accept")
	da._on_fabric_event(bid, KIND, accept, PROV)
	_check(da.set_ready(order_sid, true), "host readiness drains queued guest events")
	await _wait_for(func(): return da.state(order_sid).get("cues", {}).has(bid))
	_check(String(da.state(order_sid).get("cues", {}).get(bid, "")) == "ordered-cue",
		"out-of-order guest cue is applied once after both readiness events")
	var ordered_state := da.state(order_sid)
	da._on_fabric_event(bid, KIND, accept, PROV)
	da._on_fabric_event(bid, KIND, ready, PROV)
	da._on_fabric_event(bid, KIND, cue, PROV)
	_check(da.state(order_sid) == ordered_state,
		"reordered duplicates leave the same result")
	var canonical_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(canonical_sid).get("status", "")) == "invited")
	var canonical_accept := _wire(bid, canonical_sid, aid, bid, db._epoch, da._epoch,
		"accept", "canonical-accept")
	var canonical_ready := _wire(bid, canonical_sid, aid, bid, db._epoch, da._epoch,
		"ready", "canonical-ready")
	var canonical_cue := _wire(bid, canonical_sid, aid, bid, db._epoch, da._epoch,
		"cue", "canonical-cue", "ordered-cue")
	da._on_fabric_event(bid, KIND, canonical_accept, PROV)
	da._on_fabric_event(bid, KIND, canonical_ready, PROV)
	_check(da.set_ready(canonical_sid, true), "canonical host becomes ready")
	da._on_fabric_event(bid, KIND, canonical_cue, PROV)
	_check(da.state(order_sid) == da.state(canonical_sid),
		"reordered and canonical delivery yield identical state")
	_check(da.leave(canonical_sid), "canonical session can end")
	_check(da.leave(order_sid), "ordered session can end")

	# A transport drop after one cue makes the result incomplete.
	var drop_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(drop_sid).get("status", "")) == "invited")
	_check(db.accept(drop_sid), "guest accepts before transport drop")
	await _wait_for(func(): return String(da.state(drop_sid).get("status", "")) == "active")
	_check(da.set_ready(drop_sid, true) and db.set_ready(drop_sid, true),
		"both ready before transport drop")
	await _wait_for(func(): return _ready(da, drop_sid, aid, bid) and _ready(db, drop_sid, aid, bid))
	_check(da.contribute(drop_sid, "only-host"), "host contributes before drop")
	await _wait_for(func(): return db.shared_result(drop_sid).get("cues", {}).has(aid))
	var old_invite := _body(_rx_b, drop_sid, "invite")
	var stable_id := bid
	# Suppress the graceful abort to test an abrupt transport loss.
	wb.fabric.stopping.disconnect(db.pause)
	wb.stop()
	await _wait_for(func(): return wa.fabric.peer_count() == 0, 6.0)
	_check(wa.fabric.peer_count() == 0, "survivor observes peer count drop")
	await _wait_for(func(): return String(da.state(drop_sid).get("status", "")) == "incomplete")
	_check(String(da.state(drop_sid).get("status", "")) == "incomplete"
		and not bool(da.shared_result(drop_sid).get("complete", false))
		and not da.shared_result(drop_sid).get("cues", {}).has(bid),
		"peer count drop cannot invent absent cue")
	db.free()
	wb.free()
	wb = _peer("lifecycle-beta")
	_check(wb.fabric_id() == stable_id, "restart preserves fabric identity")
	await _wait_for(func(): return wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1)
	var restarted := _duet(wb)
	_advance(DuetSession.HELLO_MS + 1, da, restarted)
	await _wait_for(func(): return da._peer_epochs.get(bid, "") == restarted._epoch and restarted._peer_epochs.get(aid, "") == da._epoch)
	_check(restarted.state(drop_sid).is_empty()
		and String(da.state(drop_sid).get("status", "")) == "incomplete",
		"restart never resumes old incomplete session")
	wa.fabric.emit_event(KIND, old_invite, 1)
	await create_timer(0.1).timeout
	_check(restarted.state(drop_sid).is_empty(),
		"old invite bound to previous epoch is rejected")
	var expired_wire := old_invite.duplicate(true)
	var wire_sid := "%s:expired-wire-%d" % [aid, Time.get_ticks_usec()]
	expired_wire["sid"] = wire_sid
	expired_wire["event_id"] = "expired-wire-%d" % Time.get_ticks_usec()
	expired_wire["epoch"] = da._epoch
	expired_wire["to_epoch"] = restarted._epoch
	expired_wire["expires_ms"] = _wall[0] - 1
	restarted._on_fabric_event(aid, KIND, expired_wire, PROV)
	_check(restarted.state(wire_sid).is_empty(),
		"fresh expired wire invitation is refused")
	var bad_expiries := [null, "abc", [1], {"ms": 1}, true, NAN, INF,
		float(_wall[0]) + 0.5, _wall[0] + 3_600_000]
	for i in range(bad_expiries.size()):
		var bad := expired_wire.duplicate(true)
		bad["sid"] = "%s:bad-expiry-%d-%d" % [aid, i, Time.get_ticks_usec()]
		bad["event_id"] = "bad-expiry-%d-%d" % [i, Time.get_ticks_usec()]
		bad["expires_ms"] = bad_expiries[i]
		restarted._on_fabric_event(aid, KIND, bad, PROV)
		_check(restarted.state(String(bad["sid"])).is_empty(),
			"malformed invite expiry %s is dropped" % str(bad_expiries[i]))
	for bad_v in [null, "1", [1]]:
		var bad := expired_wire.duplicate(true)
		bad["sid"] = "%s:bad-v-%d" % [aid, Time.get_ticks_usec()]
		bad["event_id"] = "bad-v-%d" % Time.get_ticks_usec()
		bad["expires_ms"] = _wall[0] + 5000
		bad["v"] = bad_v
		restarted._on_fabric_event(aid, KIND, bad, PROV)
		_check(restarted.state(String(bad["sid"])).is_empty(),
			"non-numeric wire version %s is dropped" % str(bad_v))

	# Resume permits a new session, never the previous attempt.
	var pause_sid: String = da.invite(bid)
	await _wait_for(func(): return String(restarted.state(pause_sid).get("status", "")) == "invited")
	_check(restarted.accept(pause_sid), "restarted guest accepts a new session")
	await _wait_for(func(): return String(da.state(pause_sid).get("status", "")) == "active")
	var epoch_before := da._epoch
	da.pause()
	await _wait_for(func(): return String(restarted.state(pause_sid).get("status", "")) == "incomplete")
	_check(String(da.state(pause_sid).get("status", "")) == "incomplete"
		and String(restarted.state(pause_sid).get("status", "")) == "incomplete",
		"pause aborts both views of incomplete session")
	da.resume()
	_advance(DuetSession.HELLO_MS + 1, da, restarted)
	await _wait_for(func(): return da._peer_epochs.get(bid, "") == restarted._epoch and restarted._peer_epochs.get(aid, "") == da._epoch)
	_check(da._epoch != epoch_before and not bool(da.shared_result(pause_sid).get("complete", false)),
		"resume rotates epoch without reviving old result")
	var new_sid: String = da.invite(bid)
	await _wait_for(func(): return String(restarted.state(new_sid).get("status", "")) == "invited")
	_check(not new_sid.is_empty() and new_sid != pause_sid,
		"resume requires a fresh invitation")
	_check(restarted.accept(new_sid), "fresh invitation can be accepted")
	await _wait_for(func(): return String(da.state(new_sid).get("status", "")) == "active")
	_check(da.set_ready(new_sid, true) and restarted.set_ready(new_sid, true),
		"fresh session becomes ready")
	await _wait_for(func(): return _ready(da, new_sid, aid, bid) and _ready(restarted, new_sid, aid, bid))
	_check(da.contribute(new_sid, "new-host") and restarted.contribute(new_sid, "new-guest"),
		"both contribute only to new session")
	await _wait_for(func(): return bool(da.shared_result(new_sid).get("complete", false)) and bool(restarted.shared_result(new_sid).get("complete", false)))
	_check(bool(da.shared_result(new_sid).get("complete", false))
		and bool(restarted.shared_result(new_sid).get("complete", false)),
		"new epoch completes a genuinely new duet")
	_check(not bool(da.shared_result(pause_sid).get("complete", false)),
		"old session stays incomplete after fresh completion")

	wa.stop()
	wb.stop()
	wa.free()
	wb.free()
	da.free()
	restarted.free()
	print("DUET LIFECYCLE: %d checks, %d failures" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
