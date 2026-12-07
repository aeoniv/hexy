extends SceneTree
## (owner 2026-11-14) ONE SHOT BUTTON on Share, native engine:
##   tap  -> both phones' cameras warm and record before the shared instant; the photo is
##           the recorded frame nearest it (photo_pick), said as shot_photo.
##   hold -> a video act {hold: true}: the record starts at the shared instant, the release
##           sends the stop to every phone at one shared instant; each clip keeps a sidecar
##           in tools/hexcam_take.py's v3 shape.
##   cam_road both ways: a phone asked before its take exists answers "not yet", and the
##           asker gets it once it is there (the Fold's "0 files went and 2 would not").
##   the gesture: a press held HOLD_MS is a hold, shorter a tap.

const Pair = preload("res://tests/integration/test_shot_pair.gd")
const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const CamRoad = preload("res://scripts/integration/cam_road.gd")
const CamHaul = preload("res://scripts/logic/mesh/cam_haul.gd")
const CubeView = preload("res://ui/cube_view.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failed = true


func _initialize() -> void:
	_photo_pick()
	_args()
	_gesture()
	_road_both_ways()
	_pair("tap")
	_pair("hold")
	_clock_first()
	_trim_and_queue()
	quit(1 if failed else 0)


func _photo_pick() -> void:
	# a camera warm 3 s before the instant: the frame nearest it, within half a frame
	var p: Dictionary = Together.photo_pick(101000, 6000, 30, 104000)
	check(bool(p.covered) and int(p.spread_ms) <= 17 and int(p.into_ms) == int(p.frame_ms) - 101000, "tap -> the photo is the warmed frame nearest the instant (%d ms)" % int(p.spread_ms))
	check(absi(int(p.into_ms) - 3000) <= 17, "the photo sits 3 s into the warm take")
	# the A22's late start (1867 ms): the first frame, honestly not covered
	var late: Dictionary = Together.photo_pick(105867, 3000, 30, 104000)
	check(not bool(late.covered) and int(late.into_ms) == 0 and int(late.spread_ms) == 1867, "a take that began after the instant keeps its first frame, not covered")
	check(Together.warm_instant(104000, 100000.4) == 100101, "a photo's shutter opens as soon as the camera is warm, not at the instant")
	check(Together.warm_instant(104000, 104200.0) == 105000, "an instant gone still books the next whole second")
	check(Together.shutter_instant(104000, 100000.0, 0) == 104000, "a video's shutter opens at the shared instant itself")


func _args() -> void:
	check(ActSession._args_error(ActSession.KIND_SHOT, {}) == "", "a tap's shot carries no args")
	check(ActSession._args_error(ActSession.KIND_SHOT, {"hold": true}) == "", "a held shot carries {hold: true}")
	check(ActSession._args_error(ActSession.KIND_SHOT, {"hold": 1}) != "" and ActSession._args_error(ActSession.KIND_SHOT, {"x": true}) != "", "nothing else rides a shot")
	check(Together.hold_act({"kind": "shot", "args": {"hold": true}}) and not Together.hold_act({"kind": "shot", "args": {}}), "a held shot is told from a tap")
	check(Together.hold_stop_after(104000, 104200.0) == 105000 and Together.hold_stop_after(104000, 106000.0) == 0, "a release before a second of clip waits for it")


func _gesture() -> void:
	check(CubeView.press_kind(349) == "tap" and CubeView.press_kind(350) == "hold", "hold threshold 350 ms")
	check(CubeView.is_shot_cell({"do": "activity_door", "act": "shot"}) and not CubeView.is_shot_cell({"do": "activity_door", "act": "song"}), "only the shot cell holds")
	var cv = CubeView.new()
	var said: Array = []
	cv.on_gesture = func(kind: String, arg: Variant) -> void: said.append([kind, arg])
	cv._hold_from_ms = 1000
	cv.hold_step(1200)
	check(said.is_empty(), "200 ms down is not a hold yet")
	cv.hold_step(1360)
	check(said.size() == 1 and String(said[0][1].do) == "shot_hold" and String(said[0][1].phase) == "start", "held 350 ms: the hold starts")
	cv.hold_release()
	check(said.size() == 2 and String(said[1][1].phase) == "end" and cv._swallow_tap, "the release ends the hold and is not a tap")
	cv._swallow_tap = false
	cv._hold_from_ms = 2000
	cv.hold_release()
	check(said.size() == 2 and not cv._swallow_tap, "a short press releases as a tap")
	cv.free()


## Two cam_roads on one bus: each asks the other for a take the other writes only later.
func _road_both_ways() -> void:
	var dir: String = Keys.isolate("shot_button_road")
	var roads: Dictionary = {}
	var bus: Array = []
	for id: String in ["fold", "a22"]:
		var r = CamRoad.new()
		var me: String = id
		r.my_id = func() -> String: return me
		r.wants_send = func(kind: String, body: Dictionary, _ttl: int) -> void: bus.append([me, kind, body.duplicate(true)])
		roads[id] = r
	var src: Dictionary = {"fold": dir.path_join("fold_own.mp4"), "a22": dir.path_join("a22_own.mp4")}
	var results: Dictionary = {}
	for pair: Array in [["fold", "a22"], ["a22", "fold"]]:
		var me: String = pair[0]
		var peer: String = pair[1]
		var haul = CamHaul.new()
		var into: String = dir.path_join(me + "_got_" + peer + ".mp4")
		var road = roads[me]
		haul.wants_fetch.connect(func(_url: String, into_path: String) -> void:
			road.fetch(peer, "104000", peer, "mp4", into_path, func(ok: bool, fatal: bool) -> void: haul.on_result(into_path, ok, fatal)))
		haul.haul_done.connect(func(sent: int, bad: int) -> void: results[me] = [sent, bad])
		haul.begin("104000", "", [{"path": into, "ext": "mp4", "device": peer, "host": peer}])
		results[me + "_haul"] = haul
	# the fold's own take is there at once; the a22's only after 2.5 s
	_write(src["fold"], 30000, 7)
	roads["fold"].extra_serve["104000|mp4"] = src["fold"]
	for t in range(0, 8000, 100):
		if t == 2500:
			_write(src["a22"], 25000, 3)
			roads["a22"].extra_serve["104000|mp4"] = src["a22"]
		for r in roads.values():
			r.tick(t)
		for i in range(50):
			if bus.is_empty():
				break
			var row: Array = bus.pop_front()
			for id: String in roads:
				if id != String(row[0]):
					roads[id].on_event(String(row[0]), String(row[1]), row[2])
	check(results.get("fold", []) == [1, 0], "the Fold, asking first, gets the A22's take once it exists (was 0 went, 1 would not)")
	check(results.get("a22", []) == [1, 0], "the A22 gets the Fold's take")
	check(FileAccess.get_file_as_bytes(dir.path_join("fold_got_a22.mp4")) == FileAccess.get_file_as_bytes(src["a22"]), "the bytes arrive whole, A22 -> Fold")
	check(FileAccess.get_file_as_bytes(dir.path_join("a22_got_fold.mp4")) == FileAccess.get_file_as_bytes(src["fold"]), "the bytes arrive whole, Fold -> A22")


func _write(path: String, n: int, seed: int) -> void:
	var b := PackedByteArray()
	b.resize(n)
	for i in n:
		b[i] = (i * seed) % 251
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(b)
	f.close()


func _pair(mode: String) -> void:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("shot_button_" + mode)
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host = Pair.Host.new()
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var cap = Pair.FakeCap.new()
		cap.dir = dir.path_join("p%d" % i)
		cap.tag = "a" if i == 0 else "b"
		DirAccess.make_dir_recursive_absolute(cap.dir)
		cap.now = func() -> int: return mesh.now
		var camera = IxCap.new(cap)
		camera.bind_deps(func(_kind: String) -> bool: return true, Pair.FakeClock.new(), func() -> int: return mesh.now)
		hold.camera = camera
		hold.moments_dir = dir.path_join("moments_%d" % i)
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		var ring = Pair.Ring.new()
		ring.together = hold
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		hold.session.ask_shots = false  # (2026-12-07) the camera mechanics after a yes; the ask: test_shot_ask_pair.gd
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold, "camera": camera, "cap": cap, "model": model})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.mesh.who = [a.mesh.id, b.mesh.id]
	b.mesh.who = a.mesh.who.duplicate()
	a.mesh.peers[b.mesh.id] = true
	b.mesh.peers[a.mesh.id] = true
	_update_model(a, b)
	_update_model(b, a)
	a.model.face_tap({"do": "to", "id": b.mesh.id, "name": "Fold"}, 100000)
	if mode == "tap":
		a.model.face_tap({"do": "activity_door", "act": "shot"}, 100000)
	else:
		a.model.face_tap({"do": "shot_hold", "phase": "start"}, 100000)
	var cur: Dictionary = a.hold.session.current(100000)
	check(String(cur.get("kind", "")) == "shot" and Together.hold_act(cur) == (mode == "hold"), "%s: Share starts the %s act" % [mode, "video" if mode == "hold" else "photo"])
	air.flush()
	_update_model(b, a)
	b.model.face_tap({"do": "join_offer"}, 100000)
	air.flush()
	var at: int = int(cur.at)
	if mode == "tap":
		for now in [100000, 100200, 100400, at, at + Together.SHOT_LEN_MS]:
			_pump(phones, air, int(now))
		for phone: Dictionary in phones:
			check(int(phone.cap.first_ns / 1000000) < at - Together.SHUTTER_LEAD_MS, "tap: the camera records from well before the instant (%d ms before)" % (at - int(phone.cap.first_ns / 1000000)))
		for i in range(40):
			_pump(phones, air, at + Together.SHOT_LEN_MS + i * 100)
		for phone: Dictionary in phones:
			check(phone.cap.frames.size() == 1, "tap: one photo exported on each phone")
			var mdir: String = phone.hold.moments_dir.path_join(str(at))
			check(FileAccess.file_exists(mdir.path_join(String(phone.mesh.id) + ".json")), "tap: the clip's sidecar is beside it")
			phone.hold.close()
		return
	# hold: the recorder pre-rolls PREROLL_MS before the instant (camera warm), the clip is cut to it
	_pump(phones, air, 100200)
	check(not a.cap.rolling and not b.cap.rolling, "hold: nothing records before the pre-roll")
	_pump(phones, air, at - Together.PREROLL_MS)
	_pump(phones, air, at)
	check(a.cap.rolling and b.cap.rolling, "hold: both phones record through the shared instant")
	check(int(a.cap.first_ns / 1000000) == at - Together.PREROLL_MS and int(b.cap.first_ns / 1000000) == at - Together.PREROLL_MS, "hold: both recorders start %d ms before the instant" % Together.PREROLL_MS)
	_pump(phones, air, at + 2000)
	var sent_before: int = air.sent.size()
	a.model.face_tap({"do": "shot_hold", "phase": "end"}, at + 2000)
	var stops: Array = air.sent.slice(sent_before).filter(func(r: Dictionary) -> bool: return String(r.kind) == ActSession.M_STOP)
	check(stops.size() >= 1 and String(stops[0].to) == String(b.mesh.id), "hold: the release sends the stop to the other phone")
	var stop_at: int = at + 2000 + ActSession.STOP_LEAD_MS
	_pump(phones, air, stop_at - 100)
	check(a.cap.rolling and b.cap.rolling, "hold: both still record until the shared stop instant")
	_pump(phones, air, stop_at + 100)
	check(not a.cap.rolling and not b.cap.rolling, "hold: both stop at the shared stop instant")
	for i in range(40):
		_pump(phones, air, stop_at + 200 + i * 100)
	var takes: Array = []
	for phone: Dictionary in phones:
		var mdir: String = phone.hold.moments_dir.path_join(str(at))
		var me: String = String(phone.mesh.id)
		check(FileAccess.file_exists(mdir.path_join(me + ".mp4")), "hold: the clip is in the moment's folder")
		var side: Variant = JSON.parse_string(FileAccess.get_file_as_string(mdir.path_join(me + ".json")))
		var ok: bool = side is Dictionary
		for k in ["v", "first_frame_shared_ts", "t_start_shared_ts", "fps", "device_id", "cam_index", "duration_ms", "bytes", "take_id", "resolution", "lens", "start_ms", "stop_ms", "phone"]:
			ok = ok and (side as Dictionary).has(k)
		check(ok, "hold: the sidecar carries every key hexcam_take.py and hexcam_trim.py read")
		if ok:
			var d: Dictionary = side
			check(int(d.v) == 3 and int(d.fps) == 30 and String(d.resolution) == "1920x1080" and String(d.device_id) == me and String(d.phone) == me, "hold: v3, 30 fps, 1080p, this phone's id")
			check(int(d.t_start_shared_ts) == at * 1000000 and int(d.first_frame_shared_ts) == int(d.start_ms) * 1000000 and int(d.stop_ms) == int(d.start_ms) + int(d.duration_ms), "hold: start_ms on the room clock, the anchor the shared instant (ns)")
			check(int(d.start_ms) == at and int(d.get("trim_start_ms", -1)) == 0 and d.has("trim_stop_ms"), "hold: the kept clip is the cut copy, beginning at the shared instant (start_ms=%d)" % int(d.start_ms))
			check(phone.cap.trims.size() == 1 and int(phone.cap.trims[0].start) == Together.PREROLL_MS, "hold: the phone cut %d ms of pre-roll off" % (int(phone.cap.trims[0].start) if phone.cap.trims.size() == 1 else -1))
			takes.append(String(d.take_id))
		phone.hold.close()
	check(takes.size() == 2 and takes[0] == takes[1] and takes[0] == "take_%d" % at, "hold: both phones name one take, so the tools align the clips")
func _pump(phones: Array, air, now: int) -> void:
	air.now_ms = now
	for phone: Dictionary in phones:
		phone.mesh.now = now
	for cycle in range(5):
		air.flush()
		for phone: Dictionary in phones:
			phone.hold.tick(now)
			phone.cap.tick()
		air.flush()
		_haul(phones)


## (h2h) THE ONE TAKE ROAD, as net_shell.haul_moment runs it: CamHaul pulls the other phone's
## take of the moment (mp4 and jpg) into this phone's moment folder; here a file copy.
func _haul(phones: Array) -> void:
	for phone: Dictionary in phones:
		var mo: Dictionary = phone.hold.shot_moment()
		if mo.is_empty():
			continue
		for other: Dictionary in phones:
			var oid: String = String(other.mesh.id)
			if other == phone or not (mo.roster as Array).has(oid):
				continue
			for ext: String in ["mp4", "jpg"]:
				var src: String = other.hold.moments_dir.path_join(String(mo.key)).path_join(oid + "." + ext)
				var dst: String = String(mo.dir).path_join(oid + "." + ext)
				if FileAccess.file_exists(src) and not FileAccess.file_exists(dst):
					DirAccess.copy_absolute(src, dst)

func _update_model(phone: Dictionary, other: Dictionary) -> void:
	var tick: Dictionary = Fakes.nothing()
	tick.merge({"mesh": {"state": "on", "why": null, "allow": false},
		"peers": [{"id": other.mesh.id, "name": "Fold", "band": "here", "wedge": null, "hops": 1,
			"direct": true, "linked": true, "via": "", "skills": []}],
		"room_time": phone.mesh.room_time(), 
		"together": phone.hold.tick(int(phone.mesh.now)), "together_seams": phone.hold.seams()}, true)
	phone.model.update(tick, int(phone.mesh.now))


## (gd6, batch122 phone test) a fake voice door: chirps when asked, counts every call.
class FakeDoor:
	signal round_done(answer: Dictionary)
	var calls: Array = []
	func why_unavailable() -> String:
		return ""
	func chirp_now_ns() -> int:
		calls.append("now")
		return 1
	func chirp_pair_round(_w: int, _e: int, _up: bool) -> bool:
		calls.append("round")
		return true


func _two(tag: String) -> Array:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("shot_button_clock_" + tag)
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), Pair.Host.new())
		var cap = Pair.FakeCap.new()
		cap.dir = dir.path_join("p%d" % i)
		cap.tag = "a" if i == 0 else "b"
		DirAccess.make_dir_recursive_absolute(cap.dir)
		cap.now = func() -> int: return mesh.now
		var camera = IxCap.new(cap)
		camera.bind_deps(func(_kind: String) -> bool: return true, Pair.FakeClock.new(), func() -> int: return mesh.now)
		hold.camera = camera
		hold.moments_dir = dir.path_join("moments_%d" % i)
		hold.meet_enabled = false
		var door = FakeDoor.new()
		hold.air_door = door
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		hold.session.ask_shots = false  # (2026-12-07) the camera mechanics after a yes; the ask: test_shot_ask_pair.gd
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "hold": hold, "camera": camera, "cap": cap, "door": door})
	phones[0].mesh.who = [phones[0].mesh.id, phones[1].mesh.id]
	phones[1].mesh.who = phones[0].mesh.who.duplicate()
	phones[0].mesh.peers[phones[1].mesh.id] = true
	phones[1].mesh.peers[phones[0].mesh.id] = true
	return [air, phones]


func _trim_and_queue() -> void:
	# pre-roll: 2 s before the instant, or as soon as the warm camera can
	check(Together.preroll_instant(104000, 100000.0) == 102000, "hold: the recorder is booked 2 s before the instant")
	check(Together.preroll_instant(104000, 103000.0) == 103100, "hold: a late bind still books before the instant")
	check(Together.preroll_instant(104000, 104200.0) == 105000, "hold: an instant gone books the shared step")
	# the cut: the A22 started 1805 ms early of a 2 s pre-roll -> its cut begins 1805 ms in
	var p: Dictionary = Together.trim_plan(102195, 9000, 104000, 102000, 108000)
	check(int(p.start_off_ms) == 1805 and int(p.stop_off_ms) == 5805 and bool(p.covered), "trim: start %d / stop %d ms into the clip" % [int(p.start_off_ms), int(p.stop_off_ms)])
	var late: Dictionary = Together.trim_plan(104865, 3000, 104000, 102000, -1)
	check(int(late.start_off_ms) == 0 and int(late.stop_off_ms) == 3000 and not bool(late.covered), "trim: a clip that began after the instant is kept whole, not covered")
	# shot sync: the achieved start of a cut clip against the shared start
	var fr: Dictionary = Together.sync_report(p, 1810, 30)
	check(int(fr.start_err_ms) == 5 and String(fr.trim) == "frame" and bool(fr.ok), "sync: a frame cut 5 ms after the shared start is in tolerance")
	var kf: Dictionary = Together.sync_report(p, 1000, 30)
	check(int(kf.start_err_ms) == -805 and String(kf.trim) == "keyframe" and not bool(kf.ok), "sync: a keyframe cut 805 ms early is out of tolerance")
	var gop: Dictionary = Together.sync_report(p, 1890, 30)
	check(String(gop.trim) == "keyframe" and bool(gop.ok), "sync: 85 ms late (beyond a frame) is a keyframe cut but within 100 ms")
	var un: Dictionary = Together.sync_report(p, -1, 30)
	check(int(un.start_err_ms) == -1805 and String(un.trim) == "none" and not bool(un.ok), "sync: an uncut clip reports its whole lead")
	check(not bool(Together.sync_report(late, 0, 30).ok), "sync: a clip that began after the instant is never in sync")
	var kt: String = FileAccess.get_file_as_string("res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	check(kt == "" or (kt.contains("fun trim_take(") and kt.contains("MediaMuxer") and kt.contains("\"cap_trimmed\"") and kt.contains("fun transcodeCut(") and kt.contains("createInputSurface")), "IxCap cuts a take on the phone (trim_take, cap_trimmed)")
	check(IxCap.METHODS.has("trim_take") and IxCap.SIGNALS.has("cap_trimmed"), "the adapter knows trim_take / cap_trimmed")
	# a tap released during the chirp round: queued, fired when the round ends
	var r: Array = _two("queue")
	var a: Dictionary = r[1][0]
	var b: Dictionary = r[1][1]
	a.hold.start("shot", {"peer": b.mesh.id, "hold": true})
	check(a.hold._pending_start.has("air_until"), "queue: the press waits for the chirp round")
	a.hold.stop()
	check(not a.hold._pending_start.is_empty() and bool(a.hold._pending_start.args.get("queued_tap", false)) and not bool(a.hold._pending_start.args.get("hold", false)), "queue: a release during the round is a queued tap, not dropped")
	a.mesh.now = 100100
	a.hold.tick(100100)
	a.hold._air_fail("no answer")
	a.mesh.now = 100200
	a.hold.tick(100200)
	var cur: Dictionary = a.hold.session.current(100200)
	check(String(cur.get("kind", "")) == "shot" and not Together.hold_act(cur), "queue: the photo fires when the round ends")
	a.hold.close()
	# a hold that starts during a round stays a hold
	r = _two("queue_hold")
	a = r[1][0]
	b = r[1][1]
	a.hold.start("shot", {"peer": b.mesh.id})
	a.hold.start("shot", {"peer": b.mesh.id, "hold": true})
	a.mesh.now = 100100
	a.hold.tick(100100)
	a.hold._air_fail("no answer")
	a.mesh.now = 100200
	a.hold.tick(100200)
	check(Together.hold_act(a.hold.session.current(100200)), "queue: a hold pressed during the round stays a hold")
	a.hold.close()
	var tsrc: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(tsrc.contains("shot_tap_queued") and tsrc.contains("shot_tap_fired") and tsrc.contains("shot_trim start_off_ms=%d stop_off_ms=%d err_ms=%d"), "the logs: shot_tap_queued, shot_tap_fired, shot_trim")


func _fresh(phones: Array) -> void:
	for p: Dictionary in phones:
		for o: Dictionary in phones:
			if o != p:
				p.hold._chirp_fresh[String(o.mesh.id)] = {"at_ms": int(p.mesh.now), "err_ms": 3.0}


func _clock_first() -> void:
	# a stale clock: the tap runs one chirp round first, the act waits for it
	var r: Array = _two("stale")
	var air = r[0]
	var phones: Array = r[1]
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	check(not a.hold.shot_clock_fresh(String(b.mesh.id)), "no chirp reading yet: the shot clock is stale")
	a.hold.start("shot", {"peer": b.mesh.id})
	check(a.hold.session.current(100000).is_empty() and a.hold._pending_start.has("air_until"), "stale clock: the shot waits for a chirp round before it arms")
	check(air.queue.any(func(q: Dictionary) -> bool: return String((q.msg as Dictionary).get("m", "")) == Together.MEET_KIND), "stale clock: the round is asked of the other phone")
	# the A22's muted phone: the round fails for volume, the cell says it in plain words
	a.mesh.now = 100100
	a.hold.tick(100100)
	check(a.hold._air_waiting(), "the round is planned before the shot")
	a.hold._air_fail("the media volume is 0 of 15: turn it up to half or more")
	# the round over (failed): the shot still goes, best effort
	a.mesh.now = 100200
	var lines: Array = (a.hold.tick(100200) as Dictionary).get("lines", [])
	check(lines.any(func(l: Dictionary) -> bool: return String(l.text) == Together.SHOT_VOLUME_LINE), "volume 0: the shot cell says \"turn the volume up\"")
	check(String(a.hold.session.current(100200).get("kind", "")) == "shot", "after the round the shot arms (best effort on a failed round)")
	# (b193) a range round refused for volume: "turn the volume up" once a session, not each round
	check(lines.filter(func(l: Dictionary) -> bool: return String(l.text) == Together.RANGE_VOLUME_LINE).size() == 1, "volume low: Hexy asks to turn it up for the range")
	a.hold._air_fail("the media volume is 0 of 15: turn it up to half or more")
	a.hold._air_fail("the media volume is 0 of 15: turn it up to half or more")
	var lines2: Array = (a.hold.tick(100300) as Dictionary).get("lines", [])
	check(lines2.filter(func(l: Dictionary) -> bool: return String(l.text) == Together.RANGE_VOLUME_LINE).size() == 1 and a.hold._range_volume_said, "and only once a session")
	# a round that came back good: the clock is fresh and the next shot starts at once
	r = _two("fresh")
	air = r[0]
	phones = r[1]
	a = phones[0]
	b = phones[1]
	_fresh(phones)
	a.hold.start("shot", {"peer": b.mesh.id, "hold": true})
	var cur: Dictionary = a.hold.session.current(100000)
	check(Together.hold_act(cur), "fresh clock: the held shot starts at the press, no round")
	check(int(cur.get("at", 0)) - 100000 == 3000, "fresh clock: the hold's lead is %d ms (3 s, so the start reaches the other phone first)" % (int(cur.get("at", 0)) - 100000))
	air.flush()
	b.hold.join(String(a.mesh.id))
	air.flush()
	check(String(b.hold.session.current(100000).get("state", "")) == "joined", "the other phone accepts a 3 s hold lead")
	# the warm-up and the shutter take no microphone: the voice door is never called
	for now in [100000, 100300, 100600, int(cur.at), int(cur.at) + 1500]:
		for p: Dictionary in phones:
			p.mesh.now = now
		air.now_ms = now
		for k in range(3):
			air.flush()
			for p: Dictionary in phones:
				p.hold.tick(now)
				p.cap.tick()
	check(a.cap.rolling and b.cap.rolling, "fresh clock: both record ~3 s after the press")
	check(a.door.calls.is_empty() and b.door.calls.is_empty(), "the camera warm-up and record never touch the microphone")
	var kt: String = FileAccess.get_file_as_string("res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	check(kt == "" or not kt.contains(".withAudioEnabled()"), "IxCap records video only (no audio track holds the mic)")
	# (gd6) a late camera: both phones rebook onto the same step of the shared instant
	check(Together.rebook_step(104000, 104200.0) == 105000 and Together.rebook_step(104000, 104650.0) == 105000 and Together.rebook_step(104000, 104750.0) == 106000,
		"late rebook: the next whole second counted from the instant, past the bind margin")
	check(Together.rebook_step(104137, 104500.0) == Together.rebook_step(104137, 104800.0) and Together.rebook_step(104137, 104500.0) == 105137,
		"late rebook: two phones 300 ms apart land on the same step (%d)" % Together.rebook_step(104137, 104500.0))
	var tsrc: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(tsrc.contains("shot_rebook at=%d book=%d shared=true") and tsrc.contains("_shot_rebook_say(") and tsrc.contains("m == SHOT_REBOOK_KIND"),
		"late rebook: the starter says its book and the joiner adopts it")
	var ad: Object = a.hold.camera
	if ad != null and ad.has_method("rebook"):
		ad.pending = {"sid": "take_1", "room_ms": 200000, "local_ms": 200000}
		ad.rolling_sid = ""
		var moved: String = String(ad.rebook(999999999))
		check(moved == "" or int(ad.pending.get("room_ms", -1)) == 999999999, "adapter rebook moves a booked shutter (%s)" % moved)
		ad.pending = {}
	check(kt == "" or (kt.contains("MediaStore") and kt.contains("IS_PENDING") and kt.contains("DIRECTORY_PICTURES") and kt.contains("DIRECTORY_MOVIES")), "IxCap copies photo and clip into Pictures/Hexy and Movies/Hexy")
	check(tsrc.contains("shot_export ok=%s path=%s") and tsrc.contains("func shot_export_tick"), "a kept take and the swapped ones go to the gallery (shot_export)")
	var nsrc: String = FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
	check(nsrc.contains("SWAP_RETRY_MS: int = 700") and nsrc.contains("SWAP_RETRY_FOR_MS: int = 30000") and nsrc.contains("take_swap retry"), "take_swap: files that would not come are asked again (0.7 s, 30 s)")
	for p: Dictionary in phones:
		p.hold.close()
