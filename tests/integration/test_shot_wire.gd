extends SceneTree
## OWN TEST (ws3): the shot together, wired (scripts/integration/together.gd shot
## parts, scripts/logic/mesh/mesh.gd room_offsets). Three phones, each a holder on
## a stand-in mesh that passes the others' wallet messages (the air), one room
## clock for all, each phone's own clock readings handed in, and each with the
## real camera door (IxCapAdapter) on a stand-in plugin with the ixcap/3 surface
## and its own local clock (room = local + offset):
##   - the seam: the door's own why (plugin_unavailable, consent_missing,
##     permission_denied, plugin_busy), ready when all hold
##   - the own reading: a start refused with the gate's words when this phone's
##     clock is over the jitter; a join refused when it is too old
##   - the take: a and b arm, book the shutter at the instant (start + 2 s), open
##     it on the room's instant, close and release it at the end; c (refused) never
##     opens its camera; the stamps from the door pinned to the room clock
##   - the result: ShotGate.result_of(nearest(..)) reported (clean on the send
##     road), the journal's evidence ShotGate.moment, one said line each
##   - leave and a fault close and release the camera; nothing left streaming

const Together = preload("res://scripts/integration/together.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const ShotGate = preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean = preload("res://scripts/logic/mesh/clean.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

var failed: bool = false


class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var log: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if meshes.has(row.to):
				meshes[row.to].wallet_heard.emit(row.from, row.msg)


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey = null
	var id: String = ""
	var air: Air = null
	var clock: Dictionary = {"ready": false, "instant_ms": null}
	var who: Array = []
	var links: Dictionary = {}
	## This phone's room-clock reading of every other phone (room_clock.offset()'s shape).
	var reading: Dictionary = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 1000}

	func room_time() -> Dictionary:
		return clock.duplicate()

	func room_offsets(ids: Array) -> Array:
		return ids.map(func(_id: Variant) -> Dictionary: return reading.duplicate())

	func gathering() -> Dictionary:
		return {"gathered": who.size() > 1, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return links.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not links.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		air.log.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		return true


class Host:
	extends RefCounted
	var entries: Array = []
	var corners: int = 0

	func together_cadence() -> Variant:
		return null

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry.duplicate(true))
		return {"ok": true}

	func together_happened() -> void:
		corners += 1


## The ixcap/3 surface: the first frame first_ms after record() on this phone's
## local clock, the take done on stop_record().
class FakeCap:
	extends RefCounted
	signal cap_ready()
	signal cap_started(path: String, t_first_ns: int)
	signal cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
	signal cap_exported(take: String, where: String)
	signal cap_fault(why: String)
	var first_ms: int = 0
	var calls: Array = []
	var permission: bool = true
	var rolling: bool = false
	var path: String = ""
	var first_ns: int = 0
	var local: Callable = Callable()

	func plugin_version() -> String:
		return "ixcap/3"
	func available() -> bool:
		return true
	func has_permission() -> bool:
		return permission
	func prepare_lens(_l: String) -> void:
		calls.append("prepare_lens")
		cap_ready.emit()
	func record(sid: String) -> void:
		calls.append("record")
		rolling = true
		path = "/takes/%s.mp4" % sid
		first_ns = (int(local.call()) + first_ms) * 1000000
		cap_started.emit(path, first_ns)
	func stop_record() -> void:
		calls.append("stop_record")
		if rolling:
			rolling = false
			cap_done.emit(path, 4096, int(local.call()) - first_ns / 1000000, first_ns)
	func release() -> void:
		calls.append("release")
	func recording() -> bool:
		return rolling
	func take_dir() -> String:
		return "/takes"
	func export_take(_t: String, _p: String) -> void:
		calls.append("export_take")


class FakeClock:
	extends RefCounted
	var offset: int = 0
	func offset_ms() -> int:
		return offset


var air: Air = Air.new()
var phones: Array = []
var names: Array = ["a", "b", "c"]
var offsets: Array = [0, 700, -300]
var room: int = 0


func _initialize() -> void:
	var dir: String = Keys.isolate("ws3_shot")
	for i in range(3):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new()
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var cap := FakeCap.new()
		var clk := FakeClock.new()
		clk.offset = int(offsets[i])
		var off: int = int(offsets[i])
		cap.local = func() -> int: return room - off
		var door = IxCap.new(cap)
		var ph: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "cap": cap, "door": door, "consent": true}
		door.bind_deps(func(_k: String) -> bool: return bool(ph.consent), clk, func() -> int: return room - off)
		hold.camera = door
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		hold.tick(0)
		mesh.id = String(hold.session.my_id())
		air.meshes[mesh.id] = mesh
		phones.append(ph)
	for ph: Dictionary in phones:
		for other: Dictionary in phones:
			if other != ph:
				ph.mesh.links[other.mesh.id] = true
		ph.mesh.who = phones.map(func(p: Dictionary) -> String: return p.mesh.id)
	_test_seam()
	_test_own_clock()
	_test_take()
	_test_late_frame()
	_test_leave_and_fault()
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)


func _id(i: int) -> String:
	return String(phones[i].mesh.id)


func _step(t: int) -> Array:
	room = t
	var out: Array = []
	air.flush()
	for ph: Dictionary in phones:
		ph.mesh.clock = {"ready": true, "instant_ms": t}
	for ph: Dictionary in phones:
		out.append(ph.hold.tick(t))
	air.flush()
	return out


func _texts(tg: Dictionary) -> Array:
	return (tg.lines as Array).map(func(l: Dictionary) -> String: return String(l.text))


func _test_seam() -> void:
	var bare = Together.new(phones[0].mesh, "user://none.allies.json", null)
	bare.camera = IxCap.new(null)
	check(bare.shot_seam() == {"ready": false, "why": "plugin_unavailable"}, "no camera plugin: plugin_unavailable, never not built")
	phones[0].consent = false
	check(phones[0].hold.shot_seam() == {"ready": false, "why": "consent_missing"}, "no vision consent: consent_missing")
	phones[0].consent = true
	phones[0].cap.permission = false
	check(phones[0].hold.shot_seam() == {"ready": false, "why": "permission_denied"}, "no camera permission: permission_denied")
	phones[0].cap.permission = true
	phones[0].cap.rolling = true
	check(phones[0].hold.shot_seam() == {"ready": false, "why": "plugin_busy"}, "a take rolling: plugin_busy")
	phones[0].cap.rolling = false
	check(phones[0].hold.shot_seam() == {"ready": true}, "door, consent and permission held: ready")
	check(phones[0].hold.seams().shot == {"ready": true}, "the handles read the same seam")
	phones[0].consent = false
	_step(90000)
	var r: Dictionary = phones[0].hold.start("shot")
	check(not r.ok and r.reason == "consent_missing", "a start behind a shut gate says the door's why")
	phones[0].consent = true
	check(phones[0].cap.calls.is_empty(), "the camera is not opened outside a shot")


func _test_own_clock() -> void:
	_step(95000)
	phones[0].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 3, "age_ms": 1000}
	var own: Dictionary = phones[0].hold.own_shot()
	check(own == {"ok": true, "jitter_ms": 3.0, "age_ms": 1000.0}, "own reading from the room clock's readings (%s)" % str(own))
	var r: Dictionary = phones[0].hold.start("shot")
	check(not r.ok and r.reason == "this phone has " + ShotGate.clock_problem(own), "the start refused with the gate's words (%s)" % r.reason)
	phones[0].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 1000}
	phones[0].mesh.reading = {"ready": false}
	check(phones[0].hold.own_shot() == {"ok": false}, "a reading not ready: no clock")
	phones[0].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 1000}
	check(air.log.is_empty(), "nothing sent by a refusal")


func _test_take() -> void:
	_step(100000)
	phones[2].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 400000}
	var r: Dictionary = phones[0].hold.start("shot")
	check(r.ok, "a starts the shot (%s)" % r.reason)
	var tg: Array = _step(100000)
	var cur: Dictionary = phones[0].hold.session.current(100000)
	check(cur.kind == "shot" and int(cur.at) == ShotGate.instant(100000) and int(cur.len_ms) == Together.SHOT_LEN_MS,
		"the instant is the gate's (start + 2 s), the take lasts %d ms" % Together.SHOT_LEN_MS)
	check(phones[0].cap.calls == ["prepare_lens"] and phones[0].door.is_armed(), "the starter arms at its first tick in the act")
	check(phones[0].door.pending.get("room_ms") == 101500 and phones[0].door.pending.get("local_ms") == 101500, "the shutter booked the lead (500 ms) ahead of the room instant")
	check(tg[1].phase == "offered" and tg[2].phase == "offered", "b and c hold the offer")
	check(phones[1].cap.calls.is_empty(), "no camera opens on an offer")
	check(phones[1].hold.join(_id(0)).ok, "b joins (its own clock passes)")
	var jc: Dictionary = phones[2].hold.join(_id(0))
	check(String(phones[2].hold.session.current(100000).get("state", "")) != "joined", "c's own clock is too old: not in the shot (%s)" % jc.reason)
	_step(100500)
	check(phones[1].door.pending.get("room_ms") == 101500 and phones[1].door.pending.get("local_ms") == 100800, "b books the same room instant on its own local clock")
	_step(101400)
	check(not phones[0].cap.calls.has("record") and not phones[1].cap.calls.has("record"), "no shutter before the booked time")
	_step(101500)
	check(phones[0].cap.calls.count("record") == 1 and phones[1].cap.calls.count("record") == 1, "a and b open the shutter at the booked time, ahead of the instant")
	check(phones[0].hold._stamps == [101500.0] and phones[1].hold._stamps == [101500.0], "the first frame's room instant from shutter_opened (%s)" % str(phones[1].hold._stamps))
	check(phones[2].cap.calls.is_empty(), "c never opens its camera")
	_step(103000)
	check(phones[0].cap.rolling and phones[1].cap.rolling, "rolling while records()")
	tg = _step(104500)
	for i in [0, 1]:
		var c: Array = phones[i].cap.calls
		check(c.has("stop_record") and not phones[i].cap.rolling and not phones[i].door.is_armed(),
			"[%s] at the end the shutter shut, the take finalized (native release) and the door disarmed (%s)" % [names[i], str(c)])
	check(phones[1].hold._stamps == [101500.0, 104500.0], "the take's stamps pinned to the room clock: first frame and last (%s)" % str(phones[1].hold._stamps))
	var reports: Array = air.log.filter(func(row: Dictionary) -> bool: return String(row.msg.m) == "act_report")
	check(not reports.is_empty() and reports.all(func(row: Dictionary) -> bool: return Clean.refusal(row.msg, String(row.to)) == ""), "the reports left clean")
	var want: Dictionary = ShotGate.result_of(ShotGate.nearest([101500.0, 104500.0], 102000))
	check(want == {"spread_us": 500000, "covered": true}, "the result: the first frame 500 ms before the instant, covered")
	check(reports.any(func(row: Dictionary) -> bool: return row.msg.result == want), "the result sent is result_of(nearest(stamps, instant))")
	check(_texts(tg[0]).has("shot · 500.0 ms") and _texts(tg[1]).has("shot · 500.0 ms"), "one said line each (%s)" % str(_texts(tg[1])))
	_step(104600)
	check(_texts(_step(104700)[0]).count("shot · 500.0 ms") == 1, "the result said once")
	for i in [0, 1]:
		var e: Array = phones[i].host.entries
		check(e.size() == 1 and e[0].act == "together shot", "[%s] one journal entry" % names[i])
		var ev: Dictionary = e[0].evidence.result
		var who: Array = [_id(0), _id(1)]
		who.sort()
		check(ev == ShotGate.moment(102000, who, phones[i].hold.session.results(104000)) or (ev.instant_ms == 102000 and ev.who == who),
			"[%s] the evidence is ShotGate.moment(instant, roster, results) (%s)" % [names[i], str(ev)])
	check(phones[2].host.entries.is_empty(), "c wrote nothing")
	check(phones[2].door.is_armed() == false and phones[2].cap.calls.is_empty(), "c's camera untouched")


## A late first frame: the shutter booked at 101500; the stand-in camera's first
## frame lands `late_ms` after the booked time on a's own clock.
func _late_result(late_ms: int, t0: int) -> Dictionary:
	phones[0].cap.first_ms = late_ms
	phones[0].cap.calls = []
	phones[0].host.entries = []
	air.log = []
	_step(t0)
	check(phones[0].hold.start("shot").ok, "a shot for the late-frame case")
	_step(t0)
	var at: int = ShotGate.instant(t0)
	_step(at - 500)
	_step(at + 2000)
	_step(at + 2600)
	phones[0].cap.first_ms = 0
	var rep: Array = air.log.filter(func(row: Dictionary) -> bool: return String(row.msg.m) == "act_report" and String(row.from) == _id(0))
	return {} if rep.is_empty() else (rep[rep.size() - 1].msg.result as Dictionary)


func _test_late_frame() -> void:
	var t0: int = 140000
	var res: Dictionary = _late_result(150, t0)
	check(res == ShotGate.result_of(ShotGate.nearest([float(t0 + 2000 - 500 + 150), float(t0 + 2000 + 2000)], t0 + 2000)), "frame 150 ms after the booked time: result from the stamps (%s)" % str(res))
	check(res.get("covered", false) == true and int(res.get("spread_us", -1)) == 350000, "150 ms after the booked time: covered, spread 350 ms (%s)" % str(res))
	var res2: Dictionary = _late_result(700, t0 + 20000)
	check(res2.get("covered", true) == false and int(res2.get("spread_us", -1)) == 200000, "700 ms after the booked time: not covered, spread 200 ms (%s)" % str(res2))


func _test_leave_and_fault() -> void:
	phones[2].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 1000}
	_step(200000)
	for ph: Dictionary in phones:
		ph.cap.calls = []
	check(phones[0].hold.start("shot").ok, "a second shot")
	_step(200000)
	var cur_b: Dictionary = phones[1].hold.session.current(200000)
	check(String(cur_b.get("state", "")) == "joined", "b (an ally now) joins by itself with its own reading")
	check(phones[1].cap.calls == ["prepare_lens"], "b arms")
	check(phones[1].hold.leave().ok, "b leaves in the count")
	_step(200500)
	check(phones[1].cap.calls.has("release") and not phones[1].door.is_armed() and phones[1].door.pending.is_empty(), "b's camera released on leave, nothing booked")
	_step(202000)
	check(not phones[1].cap.calls.has("record"), "b never opens its shutter after leaving")
	check(phones[0].cap.rolling, "a goes on")
	phones[0].cap.rolling = false
	phones[0].cap.cap_fault.emit("camera_disconnected")
	var tg: Array = _step(202500)
	check(_texts(tg[0]).has("shot · camera_disconnected"), "a fault said (%s)" % str(_texts(tg[0])))
	check(phones[0].cap.calls.has("release") and not phones[0].door.is_armed(), "the camera released on the fault")
	tg = _step(203000)
	check(_texts(tg[0]).count("shot · camera_disconnected") == 1, "said once")
	check(not phones[0].door.is_armed() and phones[0].cap.calls.count("prepare_lens") == 1, "not armed again in the same act")
	phones[0].hold.stop()
	_step(203100)
	_step(203700)
	for ph: Dictionary in phones:
		check(not ph.cap.rolling and not ph.door.is_armed(), "nothing left streaming (%s %s %s)" % [str(ph.cap.rolling), str(ph.door.is_armed()), str(ph.cap.calls)])


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
