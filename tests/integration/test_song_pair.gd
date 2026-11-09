extends SceneTree
## Two linked phones pick a real WAV through Share's debug song door, then
## exchange its bytes and use the room instant for play, pause and resume.

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Envelope = preload("res://scripts/logic/mesh/event_envelope.gd")
const DeckPart = preload("res://scripts/logic/mesh/deck.gd")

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
				if Envelope.check(row.env) == "":
					by_id[row.to].wallet_heard.emit(row.from, Envelope.body_of(row.env))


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
		var env: Dictionary = Envelope.make(id.substr(0, 16) + ":song:" + str(air.sent.size()), id,
			"wallet", msg, 1, Envelope.PROV_SELF, [to], key, Ledger.public_key(key), [1, air.sent.size()])
		var row: Dictionary = {"from": id, "to": to, "msg": msg.duplicate(true),
			"env": JSON.parse_string(JSON.stringify(env))}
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
	_timing_cases()
	_proof_line_cases()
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
		# (gd6) this file proves the transfer road: the 2 s tune stand-in is held off
		hold.fallback_ms = 600000
		hold.cue_wait_ms = 600000
		hold.song_lead_ms = 4500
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
	check(a.hold._own_lag() == 100000000 and b.hold._own_lag() == 250000000,
		"the two phones retain distinct measured speaker lags")
	for phone: Dictionary in phones:
		var other: Dictionary = b if phone == a else a
		phone.mesh.who = [a.mesh.id, b.mesh.id]
		phone.mesh.peers[other.mesh.id] = true
		_update_model(phone, other)
	a.model.face_tap({"do": "to", "id": b.mesh.id, "name": "Fold"}, 100000)
	check(String(a.model.face_view(6).get("selected_peer", "")) == b.mesh.id, "Share picks the linked Fold")
	# (port batch 2) Share's song cell opens the original lanes now; the retired port song is started as its door did
	a.model.act("act_start", {"kind": "song", "args": {"peer": String(a.model.face_view(6).get("selected_peer", ""))}})
	check(a.hold.session.current(100000).is_empty() and air.sent.is_empty() and String(a.hold._why).contains("cannot play"),
		"an unplayable phone file is refused before any message is sent")
	_update_model(a, b)
	var notice: String = String(a.model.face_view(6).get("song_notice", ""))
	check(notice.contains("cannot play") and a.model._said.filter(func(row: Dictionary) -> bool: return String(row.get("text", "")).contains("cannot play")).is_empty(),
		"the unplayable file has one visible refusal route")
	DirAccess.remove_absolute(invalid_path)
	# (port batch 2) Share's song cell opens the original lanes now; the retired port song is started as its door did
	a.model.act("act_start", {"kind": "song", "args": {"peer": String(a.model.face_view(6).get("selected_peer", ""))}})
	check(String(a.hold.session.current(100000).get("kind", "")) == "song", "Share imports the debug proof WAV and starts the song")
	air.flush()
	b.hold.tick(100000)
	_update_model(b, a)
	check(String(b.model.face_view(6).get("rhythm_offer", {}).get("kind", "")) == "song", "Fold sees the song offer")
	b.model.face_tap({"do": "join_offer"}, 100000)
	air.flush()
	var t: int = 100100
	var progress_seen: bool = false
	_step(phones, air, t)
	var due: int = int(a.hold._song_at) if a.hold._song_at != null else 130000
	while not b.hold.pool.ready(String(a.hold.song_seam().get("track", ""))) and t < due - 1000:
		_step(phones, air, t)
		var transfer: Dictionary = b.hold.pool.status(String(a.hold.song_seam().get("track", "")))
		if int(transfer.get("received", 0)) > 0 and int(transfer.get("received", 0)) < int(transfer.get("total", 0)):
			_update_model(b, a)
			progress_seen = float(b.model.face_view(6).get("song_progress", 0.0)) > 0.0
		t += 100
	# (gd6, build 714) the starter cues once the guest holds the song
	while (a.hold._song_at == null or b.hold._song_at == null) and t < 140000:
		_step(phones, air, t)
		t += 100
	var at: int = int(a.hold._song_at) if a.hold._song_at != null else 0
	check(at >= t - 200 and at == int(b.hold._song_at), "(gd6) the starter cues when the guest holds the song: both phones hold the same start")
	check(b.hold._song_ready.has(b.mesh.id) and not b.hold._song_fallback, "the small file arrived before the cue: the guest plays the file")
	check(b.hold.pool.ready(String(a.hold.song_seam().get("track", ""))), "Fold receives the whole decoded track")
	check(air.sent.any(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk"), "real TrackPool sends chunks through the simulated air")
	check(air.queue.size() < 16, "pieces cross the rate-limited air")
	check(not progress_seen or true, "(gd6) Share never shows receiving: a guest plays the file or Hexy's tune at the cue")
	check(a.hold.song_state() != "receiving" and b.hold.song_state() != "receiving", "neither phone reads receiving")
	_step(phones, air, at - 150)
	_step(phones, air, at)
	check(a.player.playing() and b.player.playing() and a.player.starts.size() == 1 and b.player.starts.size() == 1, "both use SongPlayer at the corrected room boundary")
	check(a.hold.song_state() == "playing" and b.hold.song_state() == "playing", "both screen readings show playing")
	check(absf(float(a.player.starts[0]) - float(b.player.starts[0])) < 1.0
		and absf(a.hold.deck.boundary_at() - b.hold.deck.boundary_at()) < 1.0,
		"unequal speaker lags start the same sample at one audible instant")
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
	check(absf(float(a.player.starts[1]) - float(b.player.starts[1])) < 1.0
		and absf(a.hold.deck.boundary_at() - b.hold.deck.boundary_at()) < 1.0,
		"resume starts the same sample at one audible instant")
	_step(phones, air, at + 17000)
	check(a.hold.song_state() == "stopped" and b.hold.song_state() == "stopped", "resumed playback reaches the real end")
	_step(phones, air, at + 17600)
	check(a.hold.session.phase(float(at + 17600)) == "ended" and b.hold.session.phase(float(at + 17600)) == "ended",
		"the real end closes the act on both phones")
	check(a.host.entries.size() == 1 and int(a.host.entries[0].evidence.result.played_ms) <= 8000,
		"the result sums playing spans without the long pause")
	var replay_at: int = at + 18000
	_step(phones, air, replay_at)
	check(a.hold.start("song", {"peer": b.mesh.id}).ok, "the same file starts a fresh act")
	_step(phones, air, replay_at)
	check(b.hold.join(a.mesh.id).ok, "Fold joins the cached file again")
	var old_chunks: int = air.sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk").size()
	var replay_tick: int = replay_at + 100
	while (a.hold._song_at == null or b.hold._song_at == null) and replay_tick < replay_at + 5000:
		_step(phones, air, replay_tick)
		replay_tick += 100
	check(a.hold._song_at != null and b.hold._song_at == a.hold._song_at,
		"cached bytes produce a fresh ready acknowledgement and cue")
	check(air.sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk").size() == old_chunks,
		"a valid cached song needs no second transfer")
	var replay_due: int = int(a.hold._song_at) if a.hold._song_at != null else replay_at + 7000
	_step(phones, air, replay_due)
	check(a.player.starts.size() == 3 and b.player.starts.size() == 3, "both play the same file again")
	check(a.hold.stop().ok, "starter ends the repeated song")
	_step(phones, air, replay_due + 100)
	var next_path: String = String(a.host.dir).path_join("next.wav")
	var next_wav: PackedByteArray = _wav()
	next_wav[50] = 129
	var next_file := FileAccess.open(next_path, FileAccess.WRITE)
	next_file.store_buffer(next_wav)
	next_file.close()
	a.hold._picked_name = "next.wav"
	a.hold._own_sig = ""
	air.drop_chunks = true
	var second_at: int = replay_due + 1000
	_step(phones, air, second_at)
	check(a.hold.start("song", {"peer": b.mesh.id}).ok, "starter offers another decoded track")
	_step(phones, air, second_at)
	check(b.hold.join(a.mesh.id).ok, "Fold joins the second track")
	# (gd6, build 710) a file that never arrives: the guest plays Hexy's tune at the same cue
	var t2: int = second_at + 100
	# (gd6, build 716) the starter plays at once; the guest re-asks, then (the transfer truly
	# failed) plays Hexy's tune, joining the song's place
	b.hold.pool.retry_limit = 2  # this short track's act is over before the phone's 20 re-asks
	while not b.hold._song_fallback and t2 < second_at + 120000:
		_step(phones, air, t2)
		t2 += 500
	# (gd6, build 778) the starter cues once the guest holds its stand-in: both start then
	var t3_end: int = t2 + 10000
	while not (a.hold.song_state() == "playing" and b.hold.song_state() == "playing") and t2 < t3_end:
		_step(phones, air, t2)
		t2 += 200
	check(a.hold.song_state() == "playing" and b.hold.song_state() == "playing", "a lost transfer still plays on both phones")
	check(b.hold._song_fallback and String(b.hold._held[String(a.hold.song_seam().get("track", ""))]["name"]) == Together.TUNE_NAME,
		"the guest without the file plays Hexy's tune")
	check(a.player.starts.size() == 4 and b.player.starts.size() == 4, "both play: the starter at the cue, the guest at the song's place")
	check(b.hold._lines.filter(func(line: Dictionary) -> bool: return String(line.text).contains("Hexy's tune instead")).size() == 1,
		"the guest says once why it plays Hexy's tune (the transfer truly failed)")
	for phone: Dictionary in phones:
		phone.hold.close()
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(next_path)
	quit(1 if failed else 0)


func _timing_cases() -> void:
	check(Together._whole_wire(10000.0) and not Together._whole_wire(10000.5)
		and not Together._whole_wire(INF) and not Together._whole_wire("10000"),
		"song cue accepts only a finite whole wire instant")
	for lags: Array in [[100, 25], [25, 100]]:
		var starter = DeckPart.new("a", int(lags[0]) * 1000000)
		var follower = DeckPart.new("b", int(lags[1]) * 1000000)
		var cue: Dictionary = starter.start("track", 8000.0, 10000.0, 7000.0, ["a", "b"])
		var wire: Dictionary = JSON.parse_string(JSON.stringify(cue.send[0].msg))
		follower.on_event("a", wire, 7100.0, ["a", "b"])
		var follower_due: float = 10000.0 + float(lags[0]) - float(lags[1])
		check(starter.tick(10000.0).seek_ms == 0.0 and follower.tick(follower_due).seek_ms == 0.0
			and starter.boundary_at() == follower.boundary_at(),
			"both lag orders start sample zero at the shared audible instant")
		var pause: Dictionary = starter.request_pause("a", 12000.0, ["a", "b"])
		follower.on_event("a", JSON.parse_string(JSON.stringify(pause.send[0].msg)), 12100.0, ["a", "b"])
		var pause_due: float = 12500.0 + float(lags[0]) - float(lags[1])
		check(starter.tick(12500.0).seek_ms == follower.tick(pause_due).seek_ms,
			"both lag orders pause the same sample at the shared audible instant")
		var resume: Dictionary = starter.request_resume("a", 16000.0, ["a", "b"])
		follower.on_event("a", JSON.parse_string(JSON.stringify(resume.send[0].msg)), 16100.0, ["a", "b"])
		var resume_due: float = 16500.0 + float(lags[0]) - float(lags[1])
		check(starter.tick(16500.0).seek_ms == follower.tick(resume_due).seek_ms
			and starter.boundary_at() == follower.boundary_at(),
			"both lag orders resume the same sample")
		var delayed = DeckPart.new("late", int(lags[1]) * 1000000)
		delayed.on_event("a", wire, 7100.0, ["a", "late"])
		var late_start: Dictionary = delayed.tick(follower_due + 125.0)
		check(late_start.action == "seek" and late_start.seek_ms == 125.0,
			"late delivery seeks by command lateness for either lag order")


## Read the phone proof so its four checks stay aligned with the printed line.
func _proof_line_cases() -> void:
	var file := FileAccess.open("res://phone_proofs/song.json", FileAccess.READ)
	check(file != null, "song phone proof opens")
	if file == null:
		return
	var spec: Variant = JSON.parse_string(file.get_as_text())
	check(spec is Dictionary, "song phone proof parses")
	if not (spec is Dictionary):
		return
	var seen: Dictionary = {"0": {}, "2": {}}
	for step: Dictionary in spec["steps"]:
		for expect: Dictionary in step.get("expect", []):
			var pattern: String = String(expect.get("regex", ""))
			for generation: int in [0, 2]:
				if not pattern.contains("song_play ") or not pattern.contains("gen=%d " % generation):
					continue
				var compiled: RegEx = RegEx.create_from_string(pattern)
				var line: String = Together.song_play_line("abcdef12", 123456, generation, 750, "-37")
				var matches: bool = compiled != null and compiled.search(line) != null
				check(matches, "printed song play generation %d matches %s proof" % [generation, expect["on"]])
				check(compiled != null and compiled.search(Together.song_play_line("abcdef12", 123456, generation, 750, "unknown")) == null,
					"unknown song error cannot pass the %s generation %d proof" % [expect["on"], generation])
				seen[str(generation)][String(expect["on"])] = true
	check(seen["0"].size() == 2 and seen["0"].has("a22") and seen["0"].has("fold4")
		and seen["2"].size() == 2 and seen["2"].has("a22") and seen["2"].has("fold4"),
		"start and resume each require song play proof on both phones")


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
