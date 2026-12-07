extends SceneTree
## OWN TEST (ws3): the shot together, wired (scripts/integration/together.gd shot
## parts, scripts/logic/mesh/mesh.gd room_offsets). Three phones, each a holder on
## a stand-in mesh that passes the others' wallet messages (the air), one room
## clock for all, each phone's own clock readings handed in, and each with the
## real camera door (IxCapAdapter) on a stand-in plugin with the ixcap/7 surface
## and its own local clock (room = local + offset):
##   - the seam: the door's own why (plugin_unavailable, consent_missing,
##     permission_denied, plugin_busy), ready when all hold
##   - the own reading: a start refused with the gate's words when this phone's
##     clock is over the jitter; a join refused when it is too old
##   - the take: a and b arm, book the shutter at the instant (start + 2 s), open
##     it on the room's instant, stop it at the end, and release after frame export; c (refused) never
##     opens its camera; the stamps from the door pinned to the room clock
##   - the result: ShotGate.result_of(nearest(..)) reported (clean on the send
##     road), the journal's evidence ShotGate.moment, one said line each
##   - leave and a fault close and release the camera; nothing left streaming
##   - (ws4) the frames kept together: each phone of the shot offers its JPEG to
##     the others on the piece road under the shot's allowance; MP4s stay local;
##     the journal row names
##     the takers held, never a byte or a path; a corrupt and an exhausted transfer
##     said once, nothing written

const Together = preload("res://scripts/integration/together.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const ShotGate = preload("res://scripts/logic/mesh/shot_gate.gd")
const Clean = preload("res://scripts/logic/mesh/clean.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Proof = preload("res://scripts/logic/floor/proof.gd")

var failed: bool = false
var fail_labels: Array = []


class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var log: Array = []
	## A clip's pieces to this phone: one character changed (corrupt_to) or lost (drop_to).
	var corrupt_to: String = ""
	var drop_to: String = ""
	var fault_from: String = ""
	## This phone's own clip (its offer and pieces) kept back (held) until released.
	var hold_from: String = ""
	var held: Array = []

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if String(row.msg.m).begins_with("track_") and String(row.msg.m) != "track_want" and row.from == hold_from:
				held.append(row)
				continue
			if String(row.msg.m) == "track_chunk" and row.to == drop_to and row.from == fault_from:
				continue
			if String(row.msg.m) == "track_chunk" and row.to == corrupt_to and row.from == fault_from:
				var d: String = row.msg.track_chunk.data
				row.msg.track_chunk.data = ("B" if d.left(1) == "A" else "A") + d.substr(1)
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


	## The ixcap/7 surface: the first frame first_ms after record() on this phone's
## local clock, the take done on stop_record().
class FakeCap:
	extends RefCounted
	signal cap_ready()
	signal cap_started(path: String, t_first_ns: int)
	signal cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
	signal cap_exported(take: String, where: String)
	signal cap_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool)
	signal cap_fault(why: String)
	var first_ms: int = 0
	var calls: Array = []
	var permission: bool = true
	var rolling: bool = false
	var path: String = ""
	var first_ns: int = 0
	var local: Callable = Callable()
	## Where this stand-in writes its takes: 4096 bytes of its tag and the take's name.
	var dir: String = ""
	var tag: String = ""
	var takes: Dictionary = {}
	var pending_finish: bool = false
	var pending_export: Dictionary = {}

	func plugin_version() -> String:
		return "ixcap/7"
	func available() -> bool:
		return true
	func has_permission() -> bool:
		return permission
	## (build 720) a camera that binds slowly: cap_ready is emitted by the test.
	var slow_bind: bool = false
	func prepare_lens(_l: String) -> void:
		calls.append("prepare_lens")
		if not slow_bind:
			cap_ready.emit()
	func record(sid: String) -> void:
		calls.append("record")
		rolling = true
		path = dir.path_join(sid + ".mp4")
		var bytes := PackedByteArray()
		while bytes.size() < 4096:
			bytes.append_array(("%s %s " % [tag, sid]).to_utf8_buffer())
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_buffer(bytes.slice(0, 4096))
		f.close()
		takes[sid] = path
		first_ns = (int(local.call()) + first_ms) * 1000000
		cap_started.emit(path, first_ns)
	func stop_record() -> void:
		calls.append("stop_record")
		if rolling:
			rolling = false
			pending_finish = true
	func tick() -> void:
		if pending_finish:
			pending_finish = false
			cap_done.emit(path, 4096, int(local.call()) - first_ns / 1000000, first_ns)
		elif not pending_export.is_empty():
			var request: Dictionary = pending_export
			pending_export = {}
			var image := Image.create(320, 240, false, Image.FORMAT_RGB8)
			var rng := RandomNumberGenerator.new()
			# each take its own picture (a pool already holding a hash fetches nothing)
			rng.seed = (12031 if tag == "a" else 93017) + String(request.sid).hash()
			for y in range(240):
				for x in range(320):
					image.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
			var target: String = String(request.path)
			var quality: float = 0.9
			while quality >= 0.3:
				image.save_jpg(target, quality)
				if FileAccess.get_file_as_bytes(target).size() <= 48 * 1024: break
				quality -= 0.1
			cap_frame_exported.emit(String(request.sid), target, int(request.at_ms), FileAccess.file_exists(target))
	func release() -> void:
		calls.append("release")
	func recording() -> bool:
		return rolling
	func take_dir() -> String:
		return "/takes"
	func export_take(t: String, p: String) -> void:
		calls.append("export_take")
		if takes.has(t):
			var f := FileAccess.open(p, FileAccess.WRITE)
			f.store_buffer(FileAccess.get_file_as_bytes(takes[t]))
			f.close()
	func export_frame(t: String, at_ms: int, p: String) -> bool:
		calls.append("export_frame")
		if not takes.has(t) or at_ms < 0:
			return false
		pending_export = {"sid": t, "at_ms": at_ms, "path": p}
		return true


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
		cap.dir = dir.path_join(names[i])
		DirAccess.make_dir_recursive_absolute(cap.dir)
		cap.tag = names[i]
		var clk := FakeClock.new()
		clk.offset = int(offsets[i])
		var off: int = int(offsets[i])
		cap.local = func() -> int: return room - off
		var door = IxCap.new(cap)
		var ph: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "cap": cap, "door": door, "consent": true}
		door.bind_deps(func(_k: String) -> bool: return bool(ph.consent), clk, func() -> int: return room - off)
		hold.camera = door
		hold.moments_dir = dir.path_join("moments_%s" % names[i])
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
	_test_clips()
	_test_late_frame()
	_test_leave_and_fault()
	_test_late_bind()
	_test_stale_own_act()
	# The old multi-shot clip cases exercised MP4 transfer, which shot no longer offers.
	for ph: Dictionary in phones:
		ph.hold.close()
	for l: String in fail_labels:
		print("FAILED: " + l)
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
	for ph: Dictionary in phones:
		ph.cap.tick()
	air.flush()
	_haul()
	return out


## (h2h) THE ONE TAKE ROAD, as net_shell.haul_moment runs it: CamHaul pulls each other phone's
## take of the moment (mp4 and jpg) over the mesh's cam road into this phone's moment folder.
## Here the road is a file copy between the phones' folders (the transport is test_net_shell_wiring's).
func _haul() -> void:
	for ph: Dictionary in phones:
		var mo: Dictionary = ph.hold.shot_moment()
		if mo.is_empty():
			continue
		for other: Dictionary in phones:
			var oid: String = String(other.mesh.id)
			if other == ph or not (mo.roster as Array).has(oid):
				continue
			var src_dir: String = other.hold.moments_dir.path_join(String(mo.key))
			for ext: String in ["mp4", "jpg"]:
				var src: String = src_dir.path_join(oid + "." + ext)
				var dst: String = String(mo.dir).path_join(oid + "." + ext)
				if FileAccess.file_exists(src) and not FileAccess.file_exists(dst):
					DirAccess.copy_absolute(src, dst)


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
	# (ck4) a linked pair's meeting chirp talks on its own as time steps; what this checks is the reading, so the air starts empty after it
	air.log = []
	phones[0].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 3, "age_ms": 1000}
	var own: Dictionary = phones[0].hold.own_shot()
	check(own == {"ok": true, "jitter_ms": 3.0, "age_ms": 1000.0}, "own reading from the room clock's readings (%s)" % str(own))
	check(Together.shot_err_ms(own) == 3 and Together.shot_err_ms({"ok": false}) == -1, "the precision the shot is taken with, whole ms (best effort, build 722)")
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
		"the instant is the gate's (start + 4 s), the take lasts %d ms" % Together.SHOT_LEN_MS)
	check(phones[0].cap.calls == ["prepare_lens"] and phones[0].door.is_armed(), "the starter arms at its first tick in the act")
	# (owner 2026-11-14) a photo's shutter opens as soon as the camera is warm, 100 ms out
	check(phones[0].door.pending.get("room_ms") == 100100 and phones[0].door.pending.get("local_ms") == 100100, "the warm shutter booked 100 ms out, long before the instant (%s)" % str(phones[0].door.pending))
	check(tg[1].phase == "offered" and tg[2].phase == "offered", "b and c hold the offer")
	check(phones[1].cap.calls == ["prepare_lens"] and phones[1].door.is_armed(), "b's camera is prepared on the offer, before any join (build 720)")
	check(phones[2].cap.calls == ["prepare_lens"], "c, on offer too, prepares its camera: best effort, no clock refuses it")
	check(phones[1].hold.join(_id(0)).ok, "b joins (its own clock passes)")
	check(String(phones[2].hold.session.current(100000).get("state", "")) == "offered", "c does not tap: only offered")
	_step(100050)
	check(phones[1].door.pending.get("room_ms") == 100150 and int(phones[1].door.pending.get("local_ms")) == 100150 - int(offsets[1]), "b books its warm shutter in room time, on its own local clock (%s)" % str(phones[1].door.pending))
	check(not phones[0].cap.calls.has("record") and not phones[1].cap.calls.has("record"), "no shutter before the booked time")
	_step(100200)
	check(phones[0].cap.calls.count("record") == 1 and phones[1].cap.calls.count("record") == 1, "a and b open the shutter at the booked time, ahead of the instant")
	check(phones[0].hold._stamps.size() == 1 and float(phones[0].hold._stamps[0]) < 103500.0 and phones[1].hold._stamps.size() == 1 and float(phones[1].hold._stamps[0]) < 103500.0, "the first frame's room instant from shutter_opened, well before the instant (%s)" % str(phones[1].hold._stamps))
	check(not phones[2].cap.calls.has("record"), "c never opens its shutter")
	_step(105000)
	check(phones[0].cap.rolling and phones[1].cap.rolling, "rolling while records()")
	tg = _step(106500)
	for i in [0, 1]:
		var c: Array = phones[i].cap.calls
		check(c.has("stop_record") and c.has("export_frame") and not phones[i].cap.rolling and not phones[i].door.is_armed(),
			"[%s] stop and async finalize start frame export (%s)" % [names[i], str(c)])
	check(phones[1].hold._stamps.size() == 3 and float(phones[1].hold._stamps[2]) == 106500.0 and absf(float(phones[1].hold._stamps[1]) - 104000.0) <= 17.0, "the take's stamps: first frame, the frame nearest the instant, last (%s)" % str(phones[1].hold._stamps))
	var reports: Array = air.log.filter(func(row: Dictionary) -> bool: return String(row.msg.m) == "act_report")
	check(not reports.is_empty() and reports.all(func(row: Dictionary) -> bool: return Clean.refusal(row.msg, String(row.to)) == ""), "the reports left clean")
	var sent: Array = reports.map(func(row: Dictionary) -> Array: return [String(row.from), String(row.to)])
	var want_rows: Array = [[_id(0), _id(1)], [_id(0), _id(2)], [_id(1), _id(0)], [_id(1), _id(2)]]
	check(sent == want_rows, "the reports sent are exactly a's and b's, to each other phone of the act (%s)" % str(sent))
	check(reports.all(func(row: Dictionary) -> bool: return bool(row.msg.result.covered) and int(row.msg.result.spread_us) <= 17000 and absi(int(row.msg.result[ShotGate.FIRST_KEY]) - 104000) <= 17),
		"each result: the photo nearest the instant, within half a frame, covered (%s)" % str(reports.map(func(row: Dictionary) -> Dictionary: return row.msg.result)))
	check(not _texts(tg[0]).any(func(t: String) -> bool: return t.contains(" ms ·")) and Proof.tail.any(func(l: String) -> bool: return l.contains("shot_result spread_ms=") and l.contains("covered=true")), "the raw spread is logged, not said (build 726) (%s)" % str(_texts(tg[1])))
	check(Proof.tail.any(func(l: String) -> bool: return l.contains("shot_photo spread_ms=") and l.contains("covered=true")), "the photo is logged: shot_photo spread_ms covered")
	_step(106600)
	_step(106700)
	for i in range(24):
		_step(106800 + i * 100)
	for i in [0, 1]:
		var e: Array = phones[i].host.entries
		check(e.size() == 1 and e[0].act == "together shot", "[%s] one journal entry" % names[i])
		var ev: Dictionary = e[0].evidence.result
		var who: Array = [_id(0), _id(1)]
		who.sort()
		check(ev == ShotGate.moment(104000, who, phones[i].hold.session.results(106000)) or (ev.instant_ms == 104000 and ev.who == who),
			"[%s] the evidence is ShotGate.moment(instant, roster, results) (%s)" % [names[i], str(ev)])
	check(phones[2].host.entries.is_empty(), "c wrote nothing")
	check(phones[2].door.is_armed() == false and not phones[2].cap.calls.has("record") and phones[2].cap.calls.has("release"), "c's prepared camera let go, nothing recorded")


## A late first frame: the shutter booked at 103500; the stand-in camera's first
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
	# (owner 2026-11-14) the result is the photo: the recorded frame nearest the instant
	var inst: int = t0 + ShotGate.ARM_LEAD_MS
	check(bool(res.get("covered", false)) and int(res.get("spread_us", -1)) <= 17000 and absi(int(res.get(ShotGate.FIRST_KEY, 0)) - inst) <= 17, "a late first frame: the result is the frame nearest the instant, carried (%s)" % str(res))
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
	# (2026-12-07, owner) a shot is always asked, an ally's too: b holds the offer until its yes
	check(String(cur_b.get("state", "")) == "offered", "b (an ally now) is asked, not joined by itself (%s)" % String(cur_b.get("state", "")))
	check(phones[1].hold.join(_id(0)).ok, "b answers yes: joins with its own reading")
	_step(200000)
	cur_b = phones[1].hold.session.current(200000)
	check(String(cur_b.get("state", "")) == "joined", "b joined on its yes")
	check(phones[1].cap.calls == ["prepare_lens"], "b arms")
	check(phones[1].hold.leave().ok, "b leaves in the count")
	_step(202500)
	check(phones[1].cap.calls.count("release") == 1 and not phones[1].door.is_armed() and phones[1].door.pending.is_empty(), "b's camera released once on leave, nothing booked (%s)" % str(phones[1].cap.calls))
	_step(204000)
	check(not phones[1].cap.calls.has("record"), "b never opens its shutter after leaving")
	check(phones[0].cap.rolling, "a goes on")
	phones[0].cap.rolling = false
	phones[0].cap.cap_fault.emit("camera_disconnected")
	var tg: Array = _step(204500)
	check(_texts(tg[0]).has("shot · camera_disconnected"), "a fault said (%s)" % str(_texts(tg[0])))
	check(phones[0].cap.calls.count("release") == 1 and not phones[0].door.is_armed(), "the camera released once on the fault (%s)" % str(phones[0].cap.calls))
	tg = _step(205000)
	check(_texts(tg[0]).count("shot · camera_disconnected") == 1, "said once")
	check(not phones[0].door.is_armed() and phones[0].cap.calls.count("prepare_lens") == 1, "not armed again in the same act")
	phones[0].hold.stop()
	_step(205100)
	_step(205700)
	for ph: Dictionary in phones:
		check(not ph.cap.rolling and not ph.door.is_armed(), "nothing left streaming (%s %s %s)" % [str(ph.cap.rolling), str(ph.door.is_armed()), str(ph.cap.calls)])


## The clips of the moment at 104000 (a and b took it; c did not).
func _test_clips() -> void:
	var who: Array = [_id(0), _id(1)]
	who.sort()
	for i in [0, 1]:
		var folder: String = phones[i].hold.moments_dir.path_join("104000")
		var local_mp4: PackedByteArray = FileAccess.get_file_as_bytes(folder.path_join(_id(i) + ".mp4"))
		var local_src: PackedByteArray = FileAccess.get_file_as_bytes(phones[i].cap.takes[(phones[i].cap.takes.keys() as Array).filter(func(k: Variant) -> bool: return int(String(k).trim_prefix("take_")) < 104000).front()])
		check(local_src.size() == 4096 and local_mp4 == local_src and FileAccess.file_exists(folder.path_join(_id(1 - i) + ".mp4")),
			"[%s] the own MP4 is kept; the other's comes by the one take road (CamHaul)" % names[i])
		check(Array(DirAccess.get_files_at(folder)).filter(func(f: String) -> bool: return f.get_extension() in ["mp4", "jpg"]).size() == 4, "[%s] the two JPEG frames and the two MP4s are held" % names[i])
		check(FileAccess.file_exists(folder.path_join(_id(i) + ".json")), "[%s] the own clip's sidecar is beside it (owner 2026-11-14)" % names[i])
		check(FileAccess.file_exists(folder.path_join(_id(0) + ".jpg")) and FileAccess.file_exists(folder.path_join(_id(1) + ".jpg")),
			"[%s] both moment thumbnails are held" % names[i])
		var e: Dictionary = phones[i].host.entries[0]
		check(e.evidence.takers == who, "[%s] the journal row names the takers held (%s)" % [names[i], str(e.evidence.get("takers"))])
		var text: String = JSON.stringify(e)
		check(Clean.refusal(e) == "" and text.find(".mp4") == -1 and text.find("moments") == -1 and text.find("take_") == -1, "[%s] the row holds ids only, no byte, no path" % names[i])
		var other: String = _id(1 - i)
		check(phones[i].hold._shot_proofs.keys().any(func(k: Variant) -> bool: return String(k).begins_with("shot_frame:" + other)), "[%s] the JPEG arrival is proved once" % names[i])
	check(phones[0].cap.calls.count("export_frame") == 1 and phones[1].cap.calls.count("export_frame") == 1, "each phone exports one real-frame thumbnail")
	check(not DirAccess.dir_exists_absolute(phones[2].hold.moments_dir.path_join("104000")), "c, not in the shot, holds nothing")
	# (h2h) one take road: nothing of the take goes on the native piece road any more
	check(not air.log.any(func(row: Dictionary) -> bool: return String(row.msg.m).begins_with("track_")), "no take is offered on the native piece road (CamHaul is the one take road)")
	var hold = phones[0].hold
	check(hold._allowance() == Clean.allowance("shot", who) and hold._allowance() != Clean.allowance("song", who) and hold._allowance().get("kind") == "shot", "the one allowance names the shot, not the song, while the shot is current (%s)" % str(hold._allowance()))


func _lines(i: int) -> Array:
	return (phones[i].hold._lines as Array).map(func(l: Dictionary) -> String: return String(l.text))


## A shot from a with b; the air spoils (corrupt) or loses (drop) a's pieces to b.
func _clip_fault(t0: int, corrupt: bool) -> void:
	air.log = []
	for ph: Dictionary in phones:
		ph.hold._lines = []
	_step(t0)
	check(phones[0].hold.start("shot").ok, "a shot for the clip fault case")
	_step(t0)
	if String(phones[1].hold.session.current(t0).get("state", "")) != "joined":
		phones[1].hold.join(_id(0))
	air.fault_from = _id(0)
	if corrupt:
		air.corrupt_to = _id(1)
	else:
		air.drop_to = _id(1)
	var at: int = ShotGate.instant(t0)
	_step(at - 500)
	_step(at + 2500)
	for k in range(6):
		_step(at + 2600 + k * Together.TrackPoolScript.RETRY_MS)
	air.corrupt_to = ""
	air.drop_to = ""


func _test_clip_faults() -> void:
	var t0: int = 300000
	_clip_fault(t0, true)
	var at: int = ShotGate.instant(t0)
	var bad: String = "shot · sha256 mismatch; file discarded"
	check(_lines(1).count(bad) == 1, "a corrupt clip said once (%s)" % str(_lines(1)))
	check(not FileAccess.file_exists(phones[1].hold.moments_dir.path_join(str(at)).path_join(_id(0) + ".jpg")), "nothing written of a corrupt JPEG")
	check(FileAccess.file_exists(phones[0].hold.moments_dir.path_join(str(at)).path_join(_id(1) + ".jpg")), "the other JPEG arrives whole")
	var eb: Array = phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at)
	check(eb.size() == 1 and not (eb[0].evidence.takers as Array).has(_id(0)) and (eb[0].evidence.takers as Array).has(_id(1)), "b's row names only the clips it holds (%s)" % str(eb))
	t0 = 400000
	_clip_fault(t0, false)
	at = ShotGate.instant(t0)
	var gone: String = "shot · retry limit exhausted after 3 re-asks"
	check(_lines(1).count(gone) == 1, "an exhausted transfer said once (%s)" % str(_lines(1)))
	check(not FileAccess.file_exists(phones[1].hold.moments_dir.path_join(str(at)).path_join(_id(0) + ".jpg")), "nothing written of a lost JPEG")
	eb = phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at)
	check(eb.size() == 1 and not (eb[0].evidence.takers as Array).has(_id(0)), "b's row written without the lost clip (%s)" % str(eb))


## a's pieces held back on the air from the shot's end; b's row written by the
## 10 s timeout with its own clip; a song started on a; then a's clip let through.
func _test_clip_late() -> void:
	air.log = []
	for ph: Dictionary in phones:
		ph.hold._lines = []
	var t0: int = 500000
	phones[2].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 400000}
	_step(t0)
	check(phones[0].hold.start("shot").ok, "a shot for the late clip")
	_step(t0)
	if String(phones[1].hold.session.current(t0).get("state", "")) != "joined":
		phones[1].hold.join(_id(0))
	air.hold_from = _id(0)
	var at: int = ShotGate.instant(t0)
	var who: Array = [_id(0), _id(1)]
	who.sort()
	_step(at - 500)
	_step(at + 2500)
	_step(at + 2600)
	_step(at + 2700)
	var ea: Array = phones[0].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at)
	check(ea.size() == 1 and ea[0].evidence.takers == who, "a holds every clip: its row written (%s)" % str(ea))
	check(not phones[0].hold._moment.is_empty(), "a's moment still held for serving after its row")
	_step(at + 2500 + Together.CLIP_WAIT_MS - 100)
	check(phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at).is_empty(), "b waits the 10 s for a's clip")
	_step(at + 2500 + Together.CLIP_WAIT_MS)
	var eb: Array = phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at)
	check(eb.size() == 1 and eb[0].evidence.takers == [_id(1)], "the 10 s timeout writes b's row with the takers held (%s)" % str(eb))
	var ha = phones[0].hold
	var now: int = at + 2500 + Together.CLIP_WAIT_MS
	var r: Dictionary = ha._answer(ha.session.start("song", ha._clock(), phones.map(func(ph: Dictionary) -> String: return ph.mesh.id), {"track": "0".repeat(64)}, {}, -1, 40000))
	check(r.ok and String(ha.session.current(now).get("kind", "")) == "song", "a song is the current act on a while a's clip still travels (%s)" % r.reason)
	check(ha._clip_allowance() == Clean.allowance("shot", who) and ha._clip_allowance().get("kind") == "shot", "the clip road's allowance is the shot's (its own roster) while a song is current (%s)" % str(ha._clip_allowance()))
	check(ha._allowance().get("kind") == "song" and ha._allowance() == Clean.allowance("song", ha.session.roster(now)), "the song road's allowance is the song's during the shot's clip travel (%s)" % str(ha._allowance()))
	check(phones[1].hold._clip_allowance() == Clean.allowance("shot", who), "b's clip road names the shot's roster")
	var own_h: String = String(ha._moment["frame_hash"])
	var c_bytes: PackedByteArray = "c clip".to_utf8_buffer()
	var c_h: String = Together.TrackPoolScript.hash_bytes(c_bytes)
	var before_c: int = air.log.size()
	for msg: Dictionary in [Together.TrackPoolScript.make_want(own_h, [0]), Together.TrackPoolScript.make_offer(c_h, "c.jpg", c_bytes.size()),
			Together.TrackPoolScript.make_chunk(own_h, 0, c_bytes)]:
		phones[0].mesh.wallet_heard.emit(_id(2), msg)
	air.flush()
	check(air.log.slice(before_c).all(func(row: Dictionary) -> bool: return not String(row.msg.m).begins_with("track_")), "a clip message from c (not in the shot) answers nothing (%s)" % str(air.log.slice(before_c).map(func(row: Dictionary) -> String: return String(row.msg.m))))
	check(not FileAccess.file_exists(phones[0].hold.moments_dir.path_join(str(at)).path_join(_id(2) + ".jpg")) and not ha.clips.status(c_h).receiving, "c's JPEG neither fetched nor stored")
	check(not ha.pool.status(c_h).receiving and not ha.pool.status(c_h).ready and not ha.pool.status(own_h).receiving, "the song road sees nothing of c's clip messages")
	air.hold_from = ""
	air.queue.append_array(air.held)
	air.held = []
	air.log = []
	for k in range(20):
		_step(now + 100 * (k + 1))
	var folder: String = phones[1].hold.moments_dir.path_join(str(at))
	var src: PackedByteArray = FileAccess.get_file_as_bytes(phones[0].cap.takes[phones[0].cap.takes.keys().back()])
	check(FileAccess.file_exists(folder.path_join(_id(0) + ".jpg")) and not FileAccess.file_exists(folder.path_join(_id(0) + ".mp4")), "a JPEG arriving after b's row is written is still kept whole")
	check(air.log.any(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk" and row.from == _id(0) and row.to == _id(1)), "a answers b's wants after it holds every other clip and wrote its row")
	check(air.log.all(func(row: Dictionary) -> bool: return not String(row.msg.m).begins_with("track_") or Clean.refusal(row.msg, String(row.to), Clean.allowance("shot", who)) == ""), "the clip pieces under the shot's allowance while the song is current")
	check(phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at).size() == 1, "b's row written once")
	_step(now + Together.SERVE_WAIT_MS + 500)
	check(ha._moment.is_empty(), "a releases the moment after the serve window closes")
	var piece: Dictionary = air.log.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk")[0]
	var before_n: int = air.log.size()
	ha._clip_send({"send": [{"to": String(piece.to), "msg": piece.msg}]})
	check(ha._clip_allowance().is_empty() and ha._clip_allowance().get("kind") != "song",
		"with no moment the clip road names no allowance (%s)" % str(ha._clip_allowance()))
	check(air.log.size() == before_n and String(ha._why).begins_with("not clean"), "no piece leaves the clip road under the song's allowance (%s)" % str(ha._why))
	ha.stop()
	_step(now + 1000)
	_step(now + 2000)


## a's pieces held back from the end; a second shot started before b's moment
## closes: b's first row written as it stands, the second gathered whole.
func _test_clip_second_shot() -> void:
	air.log = []
	for ph: Dictionary in phones:
		ph.hold._lines = []
	var t0: int = 600000
	phones[2].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 400000}
	_step(t0)
	check(phones[0].hold.start("shot").ok, "a shot before the second")
	_step(t0)
	if String(phones[1].hold.session.current(t0).get("state", "")) != "joined":
		phones[1].hold.join(_id(0))
	air.hold_from = _id(0)
	var at: int = ShotGate.instant(t0)
	_step(at - 500)
	_step(at + 2500)
	_step(at + 2600)
	check(phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at).is_empty(), "b's first moment still open")
	var t1: int = at + 3000
	_step(t1)
	check(phones[0].hold.start("shot").ok, "a second shot started before b's first moment closes")
	_step(t1)
	if String(phones[1].hold.session.current(t1).get("state", "")) != "joined":
		phones[1].hold.join(_id(0))
	air.hold_from = ""
	air.held = []
	var at2: int = ShotGate.instant(t1)
	check(at2 + 2500 < at + 2500 + Together.CLIP_WAIT_MS, "the second ends inside the first's 10 s")
	_step(at2 - 500)
	_step(at2 + 2500)
	_step(at2 + 2600)
	_step(at2 + 2700)
	for k in range(8):
		_step(at2 + 2800 + k * 100)
	var who: Array = [_id(0), _id(1)]
	who.sort()
	var e1: Array = phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at)
	check(e1.size() == 1 and e1[0].evidence.takers == [_id(1)], "b's first row written as it stood (%s)" % str(e1))
	var e2: Array = phones[1].host.entries.filter(func(e: Dictionary) -> bool: return int(e.evidence.at) == at2)
	check(e2.size() == 1 and e2[0].evidence.takers == who, "b's second row holds both clips (%s)" % str(e2))
	check(FileAccess.file_exists(phones[1].hold.moments_dir.path_join(str(at2)).path_join(_id(0) + ".jpg")), "a's second JPEG held by b")
	check(not FileAccess.file_exists(phones[1].hold.moments_dir.path_join(str(at)).path_join(_id(0) + ".jpg")), "nothing of the first written later")


## (build 720) b's camera binds only after the booked time has passed: the shutter is
## re-booked at the next whole second instead of failing, the reason is logged,
## both phones take the shot and each says the photos kept and the phones in it.
func _test_late_bind() -> void:
	check(Together.shutter_instant(104000, 102000.0) == 103500 and Together.shutter_instant(104000, 103500.0) == 104000 and Together.shutter_instant(104000, 103620.0) == 104000 and Together.shutter_instant(104000, 104000.0) == 105000,
		"shutter_instant: the lead before the instant, else the next whole second")
	var door = phones[1].door
	door.pending = {}
	for ph: Dictionary in phones:
		ph.cap.calls = []
		ph.hold._lines = []
	air.log = []
	phones[2].mesh.reading = {"ready": true, "offset_ms": 0, "spread_ms": 0, "age_ms": 400000}
	phones[1].cap.slow_bind = true
	var t0: int = 300000
	_step(t0)
	check(phones[0].hold.start("shot").ok, "a starts a shot")
	_step(t0)
	if String(phones[1].hold.session.current(t0).get("state", "")) != "joined":
		phones[1].hold.join(_id(0))
	_step(t0 + 100)
	var at: int = ShotGate.instant(t0)
	check(phones[1].cap.calls.count("prepare_lens") == 1 and not door.is_armed(), "b's camera is still binding")
	_step(at - 400)
	check(phones[1].door.pending.is_empty() and phones[0].cap.calls.count("record") == 1, "a's shutter opened at the lead; b, still binding, has nothing booked")
	phones[1].cap.cap_ready.emit()
	_step(at - 380)
	check(int(door.pending.get("room_ms", -1)) == at - 280, "b, bound late but before the instant, books its warm shutter at once (%s)" % str(door.pending))
	check(not _texts(_step(at)[1]).any(func(t: String) -> bool: return t.contains("could not be booked")), "no failure said")
	check(phones[1].cap.calls.count("record") == 1, "b's shutter opens")
	for k in range(30):
		_step(at + 2500 + k * 100)
	for i in [0, 1]:
		var said: Array = _texts(_step(at + 6000)[i])
		var n: int = (phones[i].hold._last_moment.roster as Array).size()
		var gap: int = Together.shot_gap_ms(phones[i].hold.session.results(at + 6000), phones[i].hold._last_moment.roster)
		check(n == 2 and gap >= 0 and gap <= 34 and said.count("shot · 2 photos · 2 phones · ±%d ms" % gap) == 1 and not said.any(func(t: String) -> bool: return t.contains("1 photo")),
			"[%s] said once, all photos held, ± the gap between the two photos (at most a frame) (%s)" % [names[i], str(said)])
		check(phones[i].hold.moment_frames().size() == n, "[%s] every photo held for the screen" % names[i])
	check(Proof.tail.any(func(l: String) -> bool: return l.contains("shot_take")), "shot_take logged")
	phones[1].cap.slow_bind = false
	# the adapter names its refusal
	var late = IxCap.new(FakeCap.new())
	late.bind_deps(func(_k: String) -> bool: return true, FakeClock.new(), func() -> int: return 50000)
	late.arm()
	check(late.shutter_at(40000) == "" and String(late.last_fault).begins_with("shutter_instant_passed"), "shutter_at refuses a passed instant with a reason (%s)" % late.last_fault)


## (build 728: the first shot tap said "an earlier act holds the room") a stale act of
## this phone's own ends by itself on a new tap, and the new act starts once it has.
func _test_stale_own_act() -> void:
	var t0: int = 400000
	_step(t0)
	var r: Dictionary = phones[0].hold.start("rhythm")
	check(r.ok, "a starts a rhythm (%s)" % r.reason)
	_step(t0 + 6000)
	check(String(phones[0].hold.session.current(t0 + 6000).get("kind", "")) == "rhythm", "the rhythm runs")
	var s: Dictionary = phones[0].hold.start("shot")
	check(s.ok and s.reason == "", "the shot tap is taken, not refused (%s)" % s.reason)
	for k in range(8):
		_step(t0 + 6000 + 100 * (k + 1))
	var cur: Dictionary = phones[0].hold.session.current(t0 + 6800)
	check(String(cur.get("kind", "")) == "shot" and String(cur.get("by", "")) == _id(0) and not bool(phones[0].hold.session.lost(t0 + 6800).any(func(l: Dictionary) -> bool: return String(l.act) == String(cur.act))),
		"the rhythm ended by itself and the shot started after it (%s)" % str(cur))
	check(String(phones[1].hold.session.current(t0 + 6800).get("kind", "")) == "shot", "b reads the same shot")
	phones[0].hold.stop()
	for k in range(80):
		_step(t0 + 7000 + k * 100)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
		fail_labels.append(label.left(200))
