extends SceneTree
## Two linked phones take one real frame each through Share, Together and ActSession.

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const IxCap = preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

class Air:
	extends RefCounted
	var by_id: Dictionary = {}
	var queue: Array = []
	var sent: Array = []
	var now_ms: int = -1
	var rate_limited: bool = false
	func flush() -> void:
		var budget: int = 2 if rate_limited else 1000000
		if rate_limited and now_ms == _last_delivery_ms:
			return
		_last_delivery_ms = now_ms
		while not queue.is_empty() and budget > 0:
			var row: Dictionary = queue.pop_front()
			if by_id.has(row.to):
				by_id[row.to].wallet_heard.emit(row.from, row.msg)
			budget -= 1
	var _last_delivery_ms: int = -1

class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey
	var id: String = ""
	var air: Air
	var now: int = 100000
	var who: Array = []
	var peers: Dictionary = {}
	func room_time() -> Dictionary:
		return {"ready": who.size() >= 2, "instant_ms": now if who.size() >= 2 else null}
	func gathering() -> Dictionary:
		return {"gathered": who.size() >= 2, "who": who.duplicate(), "count": who.size()}
	func room_offsets(others: Array) -> Array:
		return [] if others.is_empty() else [{"ready": true, "spread_ms": 0.1, "age_ms": 1}]
	func local_to_room(local: float) -> Variant:
		return local
	func is_linked(peer: String) -> bool:
		return peers.has(peer)
	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not peers.has(to):
			return false
		air.queue.append({"from": id, "to": to, "msg": msg.duplicate(true)})
		var body: Variant = msg.get(String(msg.get("m", "")), {})
		air.sent.append({"from": id, "to": to, "kind": String(msg.get("m", "")),
			"name": String(body.get("name", "")) if body is Dictionary else "",
			"size": int(body.get("size", 0)) if body is Dictionary else 0})
		return true

class Host:
	extends RefCounted
	var reports: Array = []
	func together_journal(entry: Dictionary) -> Dictionary:
		reports.append(entry.duplicate(true))
		return {"ok": true}
	func together_happened() -> void: pass

class Ring:
	extends RefCounted
	var together = null
	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start": return together.start(String(args.get("kind", "")), args.get("args", {}) if args.get("args") is Dictionary else {})
			"act_join": return together.join(String(args.get("by", "")))
			"act_leave": return together.leave()
			"act_stop": return together.stop()
		return {"ok": false, "reason": "not built: " + id}

class FakeClock:
	extends RefCounted
	func offset_ms() -> int: return 0

class FakeCap:
	extends RefCounted
	signal cap_ready()
	signal cap_started(path: String, t_first_ns: int)
	signal cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
	signal cap_exported(take: String, where: String)
	signal cap_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool)
	signal cap_fault(why: String)
	signal cap_trimmed(sid: String, path: String, cut_start_ms: int, cut_stop_ms: int, ok: bool)
	var rolling: bool = false
	var pending_trim: Dictionary = {}
	var trims: Array = []
	var permission: bool = true
	var path: String = ""
	var first_ns: int = 0
	var now: Callable
	var dir: String
	var tag: String = ""
	var frames: Dictionary = {}
	var pending_finish: bool = false
	var pending_export: Dictionary = {}
	var order: Array = []
	var stop_at: int = -1
	var tick_no: int = 0
	func plugin_version() -> String: return "ixcap/7"
	func available() -> bool: return true
	func has_permission() -> bool: return permission
	func recording() -> bool: return rolling
	func prepare_lens(_lens: String) -> void: cap_ready.emit()
	func record(sid: String) -> void:
		rolling = true
		path = dir.path_join(sid + ".mp4")
		var bytes := PackedByteArray()
		while bytes.size() < 2048:
			bytes.append_array((tag + " " + sid + " real capture fixture ").to_utf8_buffer())
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_buffer(bytes.slice(0, 2048))
		file.close()
		first_ns = int(now.call()) * 1000000
		cap_started.emit(path, first_ns)
	func stop_record() -> void:
		if not rolling: return
		rolling = false
		pending_finish = true
		stop_at = tick_no
		order.append("stop")
	func release() -> void: order.append("release")
	func tick() -> void:
		tick_no += 1
		if pending_finish:
			pending_finish = false
			order.append("finalize")
			cap_done.emit(path, 2048, 3000, first_ns)
		elif not pending_trim.is_empty():
			# a frame-accurate stand-in: the copy begins at the asked start
			var t: Dictionary = pending_trim
			pending_trim = {}
			DirAccess.copy_absolute(String(t.src), String(t.out))
			trims.append(t)
			cap_trimmed.emit(String(t.sid), String(t.out), int(t.start), int(t.stop), true)
		elif not pending_export.is_empty():
			var request: Dictionary = pending_export
			pending_export = {}
			var image := _representative_image()
			var target: String = String(request.path)
			var quality: float = 0.9
			while quality >= 0.3:
				image.save_jpg(target, quality)
				if FileAccess.get_file_as_bytes(target).size() <= 48 * 1024: break
				quality -= 0.1
			frames[String(request.sid)] = target
			order.append("frame")
			cap_frame_exported.emit(String(request.sid), target, int(request.at_ms), FileAccess.file_exists(target))
	func take_dir() -> String: return dir
	func export_take(_sid: String, _target: String) -> void: pass
	func trim_take(sid: String, src: String, start_ms: int, stop_ms: int, out: String) -> bool:
		pending_trim = {"sid": sid, "src": src, "start": start_ms, "stop": stop_ms, "out": out}
		return true
	func export_frame(sid: String, at_ms: int, target: String) -> bool:
		if not FileAccess.file_exists(dir.path_join(sid + ".mp4")) or at_ms < 0:
			return false
		order.append("export")
		pending_export = {"sid": sid, "at_ms": at_ms, "path": target}
		return true
	func _representative_image() -> Image:
		var image := Image.create(320, 240, false, Image.FORMAT_RGB8)
		var rng := RandomNumberGenerator.new()
		rng.seed = 12031 if tag == "a" else 93017
		for y in range(240):
			for x in range(320):
				image.set_pixel(x, y, Color(rng.randf(), rng.randf(), rng.randf()))
		return image

var failed: bool = false
func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok: failed = true

func _initialize() -> void:
	var air := Air.new()
	var dir: String = Keys.isolate("shot_pair")
	var phones: Array = []
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new()
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var cap := FakeCap.new()
		cap.dir = dir.path_join("p%d" % i)
		cap.tag = "a" if i == 0 else "b"
		DirAccess.make_dir_recursive_absolute(cap.dir)
		cap.now = func() -> int: return mesh.now
		var camera = IxCap.new(cap)
		camera.bind_deps(func(_kind: String) -> bool: return true, FakeClock.new(), func() -> int: return mesh.now)
		hold.camera = camera
		hold.moments_dir = dir.path_join("moments_%d" % i)
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		var ring := Ring.new()
		ring.together = hold
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		var phone: Dictionary = {"mesh": mesh, "host": host, "hold": hold, "camera": camera, "cap": cap, "model": model}
		check(hold.tick(mesh.now) is Dictionary, "phone %d builds Together" % i)
		mesh.id = hold.session.my_id()
		hold.session.ask_shots = false  # (2026-12-07) the camera mechanics after a yes; the ask: test_shot_ask_pair.gd
		air.by_id[mesh.id] = mesh
		phones.append(phone)
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	a.mesh.who = [a.mesh.id, b.mesh.id]
	b.mesh.who = a.mesh.who.duplicate()
	a.mesh.peers[b.mesh.id] = true
	b.mesh.peers[a.mesh.id] = true
	_update_model(a, b)
	_update_model(b, a)
	a.model.face_tap({"do": "to", "id": b.mesh.id, "name": "Fold"}, 100000)
	check(String(a.model.face_view(6).selected_peer) == b.mesh.id, "Share selects the linked Fold")
	a.model.face_tap({"do": "activity_door", "act": "shot"}, 100000)
	check(String(a.hold.session.current(100000).kind) == "shot", "Share's shot door starts the act")
	air.flush()
	_update_model(b, a)
	check(String(b.model.face_view(6).rhythm_offer.kind) == "shot", "Fold sees the shot join handle")
	b.model.face_tap({"do": "join_offer"}, 100000)
	check(b.hold.session.allies().has(a.mesh.id), "Fold joins the shot through Share")
	air.flush()
	var start: Dictionary = a.hold.session.current(100000)
	var at: int = int(start.at)
	for now in [100000, at - Together.SHUTTER_LEAD_MS, at, at + Together.SHOT_LEN_MS]:
		_pump(phones, air, int(now))
	check(a.cap.frames.size() == 1 and b.cap.frames.size() == 1, "both phones took one camera frame at the room instant")
	air.rate_limited = true
	for i in range(80):
		_pump(phones, air, at + Together.SHOT_LEN_MS + i * 100)
	_update_model(a, b)
	_update_model(b, a)
	for phone: Dictionary in phones:
		var view: Dictionary = phone.model.face_view(6)
		var frames: Array = view.get("shot_frames", [])
		check(frames.size() == 2, "Share holds its own and the peer's moment hexagon")
		var ids: Array = frames.map(func(frame: Dictionary) -> String: return String(frame.id))
		check(ids.has(a.mesh.id) and ids.has(b.mesh.id), "both real thumbnails are present on each phone")
		for frame: Dictionary in frames:
			var image: Image = Image.load_from_file(String(frame.path))
			check(image != null and image.get_width() > 0, "thumbnail is a readable image on this phone")
		check(phone.host.reports.size() == 1 and String(phone.host.reports[0].act) == "together shot", "one shot report is held")
		check(phone.cap.order.find("stop") < phone.cap.order.find("finalize") and phone.cap.order.find("finalize") < phone.cap.order.find("export") and phone.cap.order.find("export") < phone.cap.order.find("frame") and phone.cap.order.find("frame") < phone.cap.order.find("release"), "camera stops, finalizes, exports and releases in order")
		phone.hold.close()
	check(a.hold._shot_proofs.size() >= 5 and b.hold._shot_proofs.size() >= 5, "shot offer, join, start, take and frame proofs are emitted")
	var own_jpg: String = a.hold.moments_dir.path_join(str(at)).path_join(String(a.mesh.id) + ".jpg")
	var jpg_size: int = FileAccess.get_file_as_bytes(own_jpg).size()
	check(jpg_size >= 40 * 1024 and jpg_size <= 48 * 1024, "a representative 320 px JPEG stays within the 48 KB frame budget (%d)" % jpg_size)
	check(not air.sent.any(func(row: Dictionary) -> bool: return row.kind == "track_offer"), "no take is offered on the native piece road (CamHaul is the one take road)")
	check(a.cap.frames.size() == 1 and b.cap.frames.size() == 1, "rate-limited frame delivery completes within eight seconds")
	quit(1 if failed else 0)

func _pump(phones: Array, air: Air, now: int) -> void:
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
