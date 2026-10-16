extends SceneTree
## Two linked phones pick a real WAV through Share's debug song door, then
## exchange its bytes and use the room instant for play, pause and resume.

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

class Air:
	extends RefCounted
	var by_id: Dictionary = {}
	var queue: Array = []
	var sent: Array = []
	var drop_chunks: bool = false

	func flush(limit: int = 8) -> void:
		for _i in range(mini(limit, queue.size())):
			var row: Dictionary = queue.pop_front()
			if drop_chunks and row.msg.m == "track_chunk":
				continue
			if by_id.has(row.to):
				by_id[row.to].wallet_heard.emit(row.from, row.msg)


class Wire:
	extends RefCounted
	signal wallet_heard(id: String, msg: Dictionary)
	signal linked(id: String)
	signal pumped(now_ms: int)
	var key: CryptoKey
	var id: String = ""
	var air: Air
	var now: int = 100000
	var offset: int = 0
	var who: Array = []
	var peers: Dictionary = {}

	func room_time() -> Dictionary:
		return {"ready": who.size() >= 2, "instant_ms": now - offset if who.size() >= 2 else null}

	func gathering() -> Dictionary:
		return {"gathered": who.size() >= 2, "who": who.duplicate(), "count": who.size()}

	func is_linked(peer: String) -> bool:
		return peers.has(peer)

	func send_wallet(to: String, msg: Dictionary) -> bool:
		if not peers.has(to):
			return false
		var row: Dictionary = {"from": id, "to": to, "msg": msg.duplicate(true)}
		air.queue.append(row)
		air.sent.append(row)
		return true


class Host:
	extends RefCounted
	var dir: String = ""
	var entries: Array = []

	func together_songs_dir() -> String:
		return dir

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry)
		return {"ok": true}

	func together_happened() -> void:
		pass


class Player:
	extends "res://scripts/integration/song_player.gd"
	var starts: Array = []
	var stops: int = 0
	var on: bool = false

	func play_from(ms: float) -> bool:
		if _stream == null:
			return false
		starts.append(ms)
		on = true
		return true

	func playing() -> bool:
		return on

	func stop() -> void:
		if on:
			stops += 1
		on = false


class Ring:
	extends RefCounted
	var together = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start":
				var kind: String = String(args.get("kind", ""))
				var act_args: Dictionary = args.get("args", {})
				return together.pick_song(String(act_args.get("peer", ""))) if kind == "song" else together.start(kind, act_args)
			"act_join": return together.join(String(args.get("by", "")))
			"song_pause": return together.song_transport(false)
			"song_resume": return together.song_transport(true)
		return {"ok": false, "reason": "unknown act"}


var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var path: String = "user://proof_song.wav"
	var invalid_path: String = "user://proof_song.mp3"
	var wav: PackedByteArray = _wav()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(wav)
	f.close()
	f = FileAccess.open(invalid_path, FileAccess.WRITE)
	f.store_buffer("not an MP3".to_utf8_buffer())
	f.close()
	var air := Air.new()
	var dir: String = Keys.isolate("song_pair")
	var phones: Array = []
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		mesh.offset = 37 if i == 0 else -83
		mesh.now = 100000 + mesh.offset
		var host := Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var player := Player.new()
		hold.player = player
		var own_lag: int = 100000000 if i == 0 else 250000000
		hold.lag_ns = func() -> Variant: return own_lag
		var ring := Ring.new()
		ring.together = hold
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold, "player": player, "model": model})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	for phone: Dictionary in phones:
		var other: Dictionary = b if phone == a else a
		phone.mesh.who = [a.mesh.id, b.mesh.id]
		phone.mesh.peers[other.mesh.id] = true
		_update_model(phone, other)
	a.model.face_tap({"do": "to", "id": b.mesh.id, "name": "Fold"}, 100000)
	check(String(a.model.face_view(6).get("selected_peer", "")) == b.mesh.id, "Share picks the linked Fold")
	a.model.face_tap({"do": "activity_door", "act": "song"}, 100000)
	check(a.hold.session.current(100000).is_empty() and air.sent.is_empty() and String(a.hold._why).contains("cannot play"),
		"an unplayable phone file is refused before any message is sent")
	_update_model(a, b)
	var notice: String = String(a.model.face_view(6).get("song_notice", ""))
	check(notice.contains("cannot play") and a.model._said.filter(func(row: Dictionary) -> bool: return String(row.get("text", "")).contains("cannot play")).is_empty(),
		"the unplayable file has one visible refusal route")
	DirAccess.remove_absolute(invalid_path)
	a.model.face_tap({"do": "activity_door", "act": "song"}, 100000)
	check(String(a.hold.session.current(100000).get("kind", "")) == "song", "Share imports the debug proof WAV and starts the song")
	air.flush()
	b.hold.tick(100000)
	_update_model(b, a)
	check(String(b.model.face_view(6).get("rhythm_offer", {}).get("kind", "")) == "song", "Fold sees the song offer")
	b.model.face_tap({"do": "join_offer"}, 100000)
	air.flush()
	var t: int = 100100
	var progress_seen: bool = false
	while a.hold._song_at == null and t < 130000:
		_step(phones, air, t)
		var transfer: Dictionary = b.hold.pool.status(String(a.hold.song_seam().get("track", "")))
		if int(transfer.get("received", 0)) > 0 and int(transfer.get("received", 0)) < int(transfer.get("total", 0)):
			_update_model(b, a)
			progress_seen = float(b.model.face_view(6).get("song_progress", 0.0)) > 0.0
		t += 100
	var at: int = int(a.hold._song_at) if a.hold._song_at != null else 0
	check(at >= t + 1400 and at == int(b.hold._song_at), "both decoded phones agree a fresh room start")
	check(a.hold._song_ready.has(b.mesh.id) and b.hold._song_ready.has(a.mesh.id), "both decoded-ready acknowledgements reached the other phone")
	check(b.hold.pool.ready(String(a.hold.song_seam().get("track", ""))), "Fold receives the whole decoded track")
	check(air.sent.any(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk"), "real TrackPool sends chunks through the simulated air")
	check(t > 100300 and air.queue.size() < 16, "pieces cross the rate-limited air over several ticks")
	check(progress_seen, "Share shows a partial transfer reading")
	_step(phones, air, at - 150)
	_step(phones, air, at)
	check(a.player.playing() and b.player.playing() and a.player.starts.size() == 1 and b.player.starts.size() == 1, "both use SongPlayer at the corrected room boundary")
	check(a.hold.song_state() == "playing" and b.hold.song_state() == "playing", "both screen readings show playing")
	check(absf(float(a.hold.deck.state(float(at))["position_ms"]) - float(b.hold.deck.state(float(at))["position_ms"])) < 1.0,
		"unequal speaker lags keep one shared position")
	check(a.hold.song_transport(false).ok, "A22 requests pause")
	air.flush()
	_step(phones, air, at + 500)
	check(not a.player.playing() and not b.player.playing() and a.hold.song_state() == "paused" and b.hold.song_state() == "paused", "both pause on the room clock")
	_step(phones, air, at + 8500)
	check(a.hold.song_state() == "paused" and b.hold.song_state() == "paused", "pause survives the original end")
	check(a.hold.song_transport(true).ok, "A22 requests resume")
	air.flush()
	_step(phones, air, at + 8850)
	_step(phones, air, at + 9000)
	check(a.player.playing() and b.player.playing() and a.player.starts.size() == 2 and b.player.starts.size() == 2, "both resume after the original end")
	check(absf(float(a.hold.deck.state(float(at + 9000))["position_ms"]) - float(b.hold.deck.state(float(at + 9000))["position_ms"])) < 1.0
		and absf(float(a.player.starts[1]) - float(b.player.starts[1])) < 1.0,
		"resume keeps equal shared positions with unequal lags")
	_step(phones, air, at + 17000)
	check(a.hold.song_state() == "stopped" and b.hold.song_state() == "stopped", "resumed playback reaches the real end")
	_step(phones, air, at + 17600)
	check(a.hold.session.phase(float(at + 17600)) == "ended" and b.hold.session.phase(float(at + 17600)) == "ended",
		"the real end closes the act on both phones")
	var next_path: String = String(a.host.dir).path_join("next.wav")
	var next_wav: PackedByteArray = _wav()
	next_wav[50] = 129
	var next_file := FileAccess.open(next_path, FileAccess.WRITE)
	next_file.store_buffer(next_wav)
	next_file.close()
	a.hold._picked_name = "next.wav"
	a.hold._own_sig = ""
	air.drop_chunks = true
	var second_at: int = at + 18000
	_step(phones, air, second_at)
	check(a.hold.start("song", {"peer": b.mesh.id}).ok, "starter offers another decoded track")
	_step(phones, air, second_at)
	check(b.hold.join(a.mesh.id).ok, "Fold joins the second track")
	for n in range(6):
		_step(phones, air, second_at + 100 + n * 2600)
	check(a.hold.song_state() == "failed" and b.hold.song_state() == "failed", "a failed transfer ends on both phones")
	check(a.player.starts.size() == 2 and b.player.starts.size() == 2, "failed transfer never plays")
	check(a.hold._lines.filter(func(line: Dictionary) -> bool: return String(line.text).contains("retry limit")).size() == 1
		and b.hold._lines.filter(func(line: Dictionary) -> bool: return String(line.text).contains("retry limit")).size() == 1,
		"both phones show one plain failure line")
	_update_model(a, b)
	_update_model(b, a)
	check(a.model._said.filter(func(line: Dictionary) -> bool: return String(line.get("text", "")).contains("retry limit")).size() == 1
		and b.model._said.filter(func(line: Dictionary) -> bool: return String(line.get("text", "")).contains("retry limit")).size() == 1,
		"the failure appears once in each phone's screen model")
	for phone: Dictionary in phones:
		phone.hold.close()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(next_path)
	quit(1 if failed else 0)


func _step(phones: Array, air: Air, t: int) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t + int(phone.mesh.offset)
		phone.hold.tick(int(phone.mesh.now))
	air.flush()


func _update_model(phone: Dictionary, other: Dictionary) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"mesh": {"state": "on", "why": null, "allow": false},
		"peers": [{"id": other.mesh.id, "name": "Fold", "band": "here", "wedge": null, "hops": 1,
			"direct": true, "linked": true, "via": "", "skills": []}],
		"room_time": phone.mesh.room_time(), "together": phone.hold.tick(int(phone.mesh.now)),
		"together_seams": phone.hold.seams()}, true)
	phone.model.update(tk, int(phone.mesh.now))


func _wav() -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(44 + 8000 * 8)
	for row: Dictionary in [{"at": 0, "text": "RIFF"}, {"at": 8, "text": "WAVE"},
		{"at": 12, "text": "fmt "}, {"at": 36, "text": "data"}]:
		var mark: PackedByteArray = String(row.text).to_ascii_buffer()
		for i in range(mark.size()):
			data[int(row.at) + i] = mark[i]
	data.encode_u32(4, data.size() - 8)
	data.encode_u32(16, 16)
	data.encode_u16(20, 1)
	data.encode_u16(22, 1)
	data.encode_u32(24, 8000)
	data.encode_u32(28, 8000)
	data.encode_u16(32, 1)
	data.encode_u16(34, 8)
	data.encode_u32(40, 8000 * 8)
	for i in range(44, data.size()):
		data[i] = 128
	return data
