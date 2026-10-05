extends SceneTree

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const DuetScript := preload("res://scripts/logic/mesh/duet_session.gd")
const DUET_KIND := "duet_session"

var _air = Air.new()
var _key_i := 0
var _checks := 0
var _fails := 0
var _envelopes_b: Array[Dictionary] = []
var _token := ""
var _db_changes := [0]


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_fails += 1
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _wait_for(predicate: Callable, seconds: float = 4.0) -> void:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await create_timer(0.02).timeout


func _both_ready(da: Node, db: Node, sid: String, aid: String, bid: String) -> bool:
	var ra: Dictionary = da.state(sid).get("ready", {})
	var rb: Dictionary = db.state(sid).get("ready", {})
	return bool(ra.get(aid, false)) and bool(ra.get(bid, false)) and bool(rb.get(aid, false)) and bool(rb.get(bid, false))


func _make_peer(who: String) -> Dictionary:
	var wmn: Node = WmnScript.new()
	wmn.link = _air.link()
	wmn.key = Keys.key(_key_i)
	_key_i += 1
	wmn.keep_ledger = false
	wmn.bio_pulse = false
	root.add_child(wmn)
	_check(wmn.start(who) == OK, "%s starts over the link" % who)
	wmn.set_process(false)
	var duet: Node = DuetScript.new()
	root.add_child(duet)
	duet.attach(wmn.fabric)
	return {"wmn": wmn, "duet": duet}


func _run() -> void:
	_token = "duet-session-%d" % Time.get_ticks_usec()
	var a := _make_peer("duet-alpha")
	var b := _make_peer("duet-beta")
	var wa: Node = a["wmn"]
	var wb: Node = b["wmn"]
	var da: Node = a["duet"]
	var db: Node = b["duet"]
	db.session_changed.connect(func(_sid): _db_changes[0] += 1)
	wb.fabric.envelope_received.connect(func(env):
		if String(env.get("kind", "")) == DUET_KIND:
			_envelopes_b.append(env.duplicate(true)))

	await _wait_for(func(): return wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1)
	_check(wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1,
		"two independent peers discover each other")

	# A completed call-and-response proves the absent-peer assertions below
	# are not passing simply because the result path never completes.
	var complete_sid: String = da.invite(wb.fabric_id())
	await _wait_for(func(): return String(db.state(complete_sid).get("status", "")) == "invited")
	_check(String(db.state(complete_sid).get("host", "")) == wa.fabric_id(),
		"the invitation names its actual host")
	_check(db.accept(complete_sid), "the invited peer accepts")
	await _wait_for(func(): return String(da.state(complete_sid).get("status", "")) == "active")
	_check(da.set_ready(complete_sid, true), "alpha can declare itself ready")
	await _wait_for(func(): return bool((db.state(complete_sid).get("ready", {}) as Dictionary).get(wa.fabric_id(), false)))
	var ready_a: Dictionary = da.state(complete_sid).get("ready", {})
	_check(bool(ready_a.get(wa.fabric_id(), false))
		and not bool(ready_a.get(wb.fabric_id(), false)),
		"alpha readiness is independent of beta readiness")
	_check(not bool(da.shared_result(complete_sid).get("complete", false)),
		"one ready participant cannot complete a shared result")
	_check(db.set_ready(complete_sid, true), "beta can declare itself ready")
	await _wait_for(func(): return _both_ready(da, db, complete_sid,
		wa.fabric_id(), wb.fabric_id()))
	_check(_both_ready(da, db, complete_sid, wa.fabric_id(), wb.fabric_id()),
		"both peers independently report both readiness events")
	_check(da.contribute(complete_sid, "visual-cue-alpha"), "alpha contributes its visual cue")
	_check(db.contribute(complete_sid, "visual-cue-beta"), "beta contributes its visual cue")
	await _wait_for(func(): return bool(da.shared_result(complete_sid).get("complete", false)) and bool(db.shared_result(complete_sid).get("complete", false)))
	var full_a: Dictionary = da.shared_result(complete_sid)
	var full_b: Dictionary = db.shared_result(complete_sid)
	var full_cues: Dictionary = full_a.get("cues", {}).duplicate(true)
	_check(bool(full_a.get("complete", false)) and bool(full_b.get("complete", false)),
		"both peers independently complete the shared result")
	_check(String(full_cues.get(wa.fabric_id(), "")) == "visual-cue-alpha"
		and String(full_cues.get(wb.fabric_id(), "")) == "visual-cue-beta",
		"both ready peers' real contributions make the shared result")

	# Replay the exact envelope, then its body under a new fabric eid. The
	# second replay must be rejected by duet event_id dedupe.
	var contribution_env: Dictionary = {}
	var contribution_body: Dictionary = {}
	for env in _envelopes_b:
		var body: Dictionary = env.get("body", {})
		if String(env.get("src", "")) == wa.fabric_id() \
				and String(body.get("sid", "")) == complete_sid \
				and String(body.get("op", "")) == "cue":
			contribution_env = env
			contribution_body = body.duplicate(true)
			break
	_check(not contribution_env.is_empty() and not contribution_body.is_empty(),
		"beta captured alpha's cue envelope")
	var receiver_cues: Dictionary = db.shared_result(complete_sid).get("cues", {}).duplicate(true)
	var changes_before_replay: int = _db_changes[0]
	if not contribution_env.is_empty():
		wa.fabric._send(contribution_env)
		wa.fabric.emit_event(DUET_KIND, contribution_body, 1)
		await create_timer(0.25).timeout
	var after_replay: Dictionary = db.shared_result(complete_sid)
	_check(after_replay.get("cues", {}) == receiver_cues
		and _db_changes[0] == changes_before_replay,
		"fabric and application replays do not change the receiver state")
	_check(not da.set_ready("unknown-session", true),
		"unknown sessions cannot acquire readiness")

	# A second session ends after one genuine cue and beta's leave.
	var leave_sid: String = da.invite(wb.fabric_id())
	await _wait_for(func(): return String(db.state(leave_sid).get("status", "")) == "invited")
	_check(db.accept(leave_sid), "beta accepts the second invitation")
	await _wait_for(func(): return String(da.state(leave_sid).get("status", "")) == "active")
	_check(da.set_ready(leave_sid, true), "alpha is ready for the second duet")
	_check(db.set_ready(leave_sid, true), "beta independently becomes ready")
	await _wait_for(func(): return _both_ready(da, db, leave_sid,
		wa.fabric_id(), wb.fabric_id()))
	_check(_both_ready(da, db, leave_sid, wa.fabric_id(), wb.fabric_id()),
		"both peers receive readiness before the second cue")
	_check(da.contribute(leave_sid, "visual-cue-present"), "present peer contributes")
	await _wait_for(func():
		return db.shared_result(leave_sid).get("cues", {}).has(wa.fabric_id()))
	_check(db.leave(leave_sid), "beta leaves during the session")
	await _wait_for(func(): return String(da.state(leave_sid).get("status", "")) == "left")
	var left_result: Dictionary = da.shared_result(leave_sid)
	var left_cues: Dictionary = left_result.get("cues", {})
	_check(not bool(left_result.get("complete", false)),
		"a leave cannot complete the shared result")
	_check(left_cues.size() == 1
		and String(left_cues.get(wa.fabric_id(), "")) == "visual-cue-present",
		"the result contains only alpha's contribution")
	_check(not left_cues.has(wb.fabric_id()),
		"the absent beta is never credited with a contribution")
	_check(not da.contribute(leave_sid, "late-cue"),
		"a participant cannot contribute after the session ends")

	# A wire-level late cue from the departed peer must not revive its contribution.
	var received_after_leave := [0]
	wa.fabric.envelope_received.connect(func(env):
		if String(env.get("kind", "")) == DUET_KIND \
				and String(env.get("body", {}).get("sid", "")) == leave_sid:
			received_after_leave[0] += 1)
	wb.fabric.emit_event(DUET_KIND, {
		"v": 1, "sid": leave_sid, "host": wa.fabric_id(), "guest": wb.fabric_id(),
		"event_id": "late-after-leave", "op": "cue", "cue": "forged-late-cue"
	}, 1)
	await _wait_for(func(): return received_after_leave[0] > 0)
	var after_late_cue: Dictionary = da.shared_result(leave_sid)
	_check(received_after_leave[0] > 0
		and String(da.state(leave_sid).get("status", "")) == "left",
		"the departed peer's late cue reached the host after leave")
	_check(after_late_cue.get("cues", {}) == left_cues
		and not after_late_cue.get("cues", {}).has(wb.fabric_id()),
		"a late wire cue cannot revive the absent participant")

	# The host can cancel a fresh invitation; the invited peer cannot then accept.
	var cancel_sid: String = da.invite(wb.fabric_id())
	await _wait_for(func(): return String(db.state(cancel_sid).get("status", "")) == "invited")
	_check(da.cancel(cancel_sid), "host cancels a pending invitation")
	await _wait_for(func(): return String(db.state(cancel_sid).get("status", "")) == "cancelled")
	_check(String(da.state(cancel_sid).get("status", "")) == "cancelled"
		and String(db.state(cancel_sid).get("status", "")) == "cancelled",
		"cancellation is shared by both peers")
	_check(not db.accept(cancel_sid), "a cancelled invitation cannot be accepted")

	wa.stop()
	wb.stop()
	wa.queue_free()
	wb.queue_free()
	da.queue_free()
	db.queue_free()
	print("DUET SESSION: %d checks, %d failures" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
