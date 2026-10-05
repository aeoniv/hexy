extends SceneTree

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const DuetScript := preload("res://scripts/logic/mesh/duet_session.gd")
const SkillLessonScript := preload("res://scripts/logic/brain/learning/skill_lesson.gd")
const SkillWindowScript := preload("res://scripts/logic/brain/learning/skill_window.gd")
const Light := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")
const Magnetic := preload("res://scripts/logic/senses/learning/adapters/magnetic_adapter.gd")
const Proximity := preload("res://scripts/logic/senses/learning/adapters/proximity_adapter.gd")
const Pressure := preload("res://scripts/logic/senses/learning/adapters/pressure_adapter.gd")
const TOY_PACK := "res://tests/golden/ffbrain-toy-pack"
const DIR := "res://scratch/skill/lesson_windows_duet"
const HandIns = preload("res://scripts/integration/hand_ins.gd")

var _air = Air.new()
var _key_i := 0
var _checks := 0
var _fails := 0
var _seq := 0
var _token := ""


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


func _duet(peer: Node) -> Node:
	var duet: Node = DuetScript.new()
	root.add_child(duet)
	duet.attach(peer.fabric)
	return duet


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
	var suffix := "duet-%04d" % _seq
	return SkillWindowScript.build({
		"window_id": "window-" + suffix,
		"session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix,
		"recording_group_id": "group-" + suffix,
		"channels": channels, "values": values,
		"rate_hz": 10.0, "provenance": "fixture",
		"unit_fixture": true, "tensor_dir": DIR})


func _lesson(skill_id: String, name: String, seed_value: float) -> Dictionary:
	var lesson: SkillLesson = SkillLessonScript.new()
	lesson.configure(skill_id, name)
	lesson.set_mb_pack_dir_for_test(TOY_PACK)
	lesson.set_consent(true)
	var built := _fixture(seed_value)
	for i in 4:
		var taught: Dictionary = lesson.teach(built["window"], built["values"], "yes")
		_check(bool(taught.get("ok", false)), "%s teaches fixture %d" % [skill_id, i + 1])
	if name != "":
		_check(bool(lesson.confirm_skill_name(name).get("ok", false)), "%s confirms name" % skill_id)
	return {"lesson": lesson, "values": built["values"]}


func _ready(da: Node, db: Node, sid: String, aid: String, bid: String) -> bool:
	for duet in [da, db]:
		var ready: Dictionary = duet.state(sid).get("ready", {})
		if not bool(ready.get(aid, false)) or not bool(ready.get(bid, false)):
			return false
	return true


func _complete(da: Node, db: Node, sid: String) -> bool:
	return bool(da.shared_result(sid).get("complete", false)) and bool(db.shared_result(sid).get("complete", false))


func _withdrawn(da: Node, db: Node, sid: String, aid: String) -> bool:
	return not (da.shared_result(sid).get("cues", {}) as Dictionary).has(aid) and not (db.shared_result(sid).get("cues", {}) as Dictionary).has(aid)


func _wire_cue(duet: Node, sid: String, sender: String, cue: Dictionary, event_id: String) -> Dictionary:
	var session: Dictionary = duet.state(sid)
	var host := String(session["host"])
	var guest := String(session["guest"])
	var is_host := sender == host
	var epoch := String(session["host_epoch"]) if is_host else String(session["guest_epoch"])
	var to_epoch := String(session["guest_epoch"]) if is_host else String(session["host_epoch"])
	return {"v": 2, "sid": sid, "host": host, "guest": guest, "event_id": event_id,
		"epoch": epoch, "to_epoch": to_epoch, "op": "cue", "owner": sender,
		"cue": cue.duplicate(true)}


func _run() -> void:
	_token = "duet-cues-%d" % Time.get_ticks_usec()
	var wa: Node = _peer("cue-alpha")
	var wb: Node = _peer("cue-beta")
	await _wait_for(func(): return wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1)
	_check(wa.fabric.peer_count() == 1 and wb.fabric.peer_count() == 1, "the peers discover each other over the link")
	var da: Node = _duet(wa)
	var db: Node = _duet(wb)
	await _wait_for(func(): return da._peer_epochs.has(wb.fabric_id()) and db._peer_epochs.has(wa.fabric_id()))
	_check(da._peer_epochs.has(wb.fabric_id()) and db._peer_epochs.has(wa.fabric_id()), "peers exchange epochs")
	var lesson_a := _lesson("skill-alpha-wave", "alpha wave", 0.0)
	var lesson_b := _lesson("skill-beta-tilt", "beta tilt", 0.7)
	var la: SkillLesson = lesson_a["lesson"]
	var lb: SkillLesson = lesson_b["lesson"]
	var aid: String = wa.fabric_id()
	var bid: String = wb.fabric_id()
	var sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(sid).get("status", "")) == "invited")
	_check(db.accept(sid), "beta accepts")
	await _wait_for(func(): return String(da.state(sid).get("status", "")) == "active")
	_check(da.set_ready(sid, true) and db.set_ready(sid, true), "both peers become ready")
	await _wait_for(func(): return _ready(da, db, sid, aid, bid))
	_check(_ready(da, db, sid, aid, bid), "both peers see readiness")
	_check(da.bind_lesson(sid, la) and db.bind_lesson(sid, lb), "each peer binds its own lesson")
	var cue_a: Dictionary = da.recognize_local(sid, lesson_a["values"])
	var cue_b: Dictionary = db.recognize_local(sid, lesson_b["values"])
	_check(String(cue_a.get("skill_id", "")) == la.skill_id and String(cue_b.get("skill_id", "")) == lb.skill_id, "cues identify distinct lessons")
	_check(String(cue_a.get("name", "")) == "alpha wave" and String(cue_b.get("name", "")) == "beta tilt", "cues carry confirmed names")
	var event_a: Dictionary = cue_a.get("recognition", {})
	var event_b: Dictionary = cue_b.get("recognition", {})
	_check(String(event_a.get("verdict", "")) == "recognized" and String(event_b.get("verdict", "")) == "recognized" and int(event_a.get("t_ns", 0)) > 0 and int(event_b.get("t_ns", 0)) > 0 and float(event_a.get("s", -1.0)) >= 0.0 and float(event_b.get("s", -1.0)) >= 0.0, "each cue carries a recognized score and event time")
	_check(int(cue_a.get("revision", -1)) == la.revision() and int(cue_b.get("revision", -1)) == lb.revision() and bool(cue_a.get("consent", false)) and bool(cue_b.get("consent", false)), "cues carry revision and consent")
	_check(not da.contribute(sid, cue_b), "alpha cannot contribute beta's issued cue")
	var forged := _wire_cue(da, sid, aid, cue_b, "forged-owner")
	forged["owner"] = bid
	_check(db._apply(aid, forged) == DuetScript.REJECT, "beta rejects alpha's claim to beta's ownership")
	_check((db.shared_result(sid).get("cues", {}) as Dictionary).is_empty(), "forgery adds no cue")
	_check(da.contribute(sid, cue_a) and db.contribute(sid, cue_b), "both peers contribute their local cues")
	await _wait_for(func(): return _complete(da, db, sid))
	var result_a: Dictionary = da.shared_result(sid)
	var result_b: Dictionary = db.shared_result(sid)
	var cues_a: Dictionary = result_a.get("cues", {})
	var cues_b: Dictionary = result_b.get("cues", {})
	var provenance: Dictionary = result_a.get("provenance", {})
	_check(bool(result_a.get("complete", false)) and bool(result_b.get("complete", false)) and cues_a.has(aid) and cues_a.has(bid) and cues_b.has(aid) and cues_b.has(bid), "both peers share two cues")
	_check(String(cues_a.get(aid, {}).get("skill_id", "")) == la.skill_id and String(cues_a.get(bid, {}).get("skill_id", "")) == lb.skill_id and String(provenance.get(aid, {}).get("peer_id", "")) == aid and String(provenance.get(bid, {}).get("peer_id", "")) == bid and String(provenance.get(aid, {}).get("sid", "")) == sid and String(provenance.get(bid, {}).get("sid", "")) == sid, "shared result retains peer and session provenance")
	la.set_consent(false)
	await _wait_for(func(): return _withdrawn(da, db, sid, aid))
	result_a = da.shared_result(sid)
	result_b = db.shared_result(sid)
	cues_a = result_a.get("cues", {})
	cues_b = result_b.get("cues", {})
	_check(not bool(result_a.get("complete", false)) and not bool(result_b.get("complete", false)) and not cues_a.has(aid) and not cues_b.has(aid) and cues_a.has(bid) and cues_b.has(bid), "revocation withdraws alpha on both peers")
	var replay := _wire_cue(da, sid, aid, cue_a, "replayed-withdrawn-cue")
	db._apply(aid, replay)
	_check(not bool(db.shared_result(sid).get("complete", false)) and not (db.shared_result(sid).get("cues", {}) as Dictionary).has(aid), "replay cannot restore withdrawn cue")
	var unnamed_data := _lesson("skill-unnamed", "", 1.2)
	var unnamed: SkillLesson = unnamed_data["lesson"]
	var unnamed_sid: String = da.invite(bid)
	await _wait_for(func(): return String(db.state(unnamed_sid).get("status", "")) == "invited")
	_check(db.accept(unnamed_sid), "beta accepts unnamed session")
	await _wait_for(func(): return String(da.state(unnamed_sid).get("status", "")) == "active")
	_check(da.set_ready(unnamed_sid, true) and db.set_ready(unnamed_sid, true), "unnamed session becomes ready")
	await _wait_for(func(): return _ready(da, db, unnamed_sid, aid, bid))
	_check(da.bind_lesson(unnamed_sid, unnamed), "alpha binds unnamed lesson")
	var unnamed_cue: Dictionary = da.recognize_local(unnamed_sid, unnamed_data["values"])
	_check(unnamed_cue.is_empty() and not da.contribute(unnamed_sid, unnamed_cue), "unconfirmed name is refused")
	wa.stop()
	wb.stop()
	wa.free()
	wb.free()
	da.free()
	db.free()
	la.free()
	lb.free()
	unnamed.free()
	print("DUET CUES: %d checks, %d failures" % [_checks, _fails])
	quit(0 if _fails == 0 else 1)
