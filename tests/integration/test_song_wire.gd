extends SceneTree
## OWN TEST (ws2): three joined phones carry the song through the wallet air.
## Both receivers decode before the fresh cue, and the track pieces need the
## joined song allowance. A second transfer corrupts one receiver's bytes and
## drops the other's; the act ends without another play on any phone.

const Together = preload("res://scripts/integration/together.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
const Clean = preload("res://scripts/logic/mesh/clean.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

var failed: bool = false


class Air:
	extends RefCounted
	var meshes: Dictionary = {}
	var queue: Array = []
	var log: Array = []
	## (row) -> row or null (lost): the test's hand on the air.
	var tamper: Callable = Callable()

	func flush() -> void:
		while not queue.is_empty():
			var row: Dictionary = queue.pop_front()
			if tamper.is_valid():
				var t: Variant = tamper.call(row)
				if t == null:
					continue
				row = t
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

	func room_time() -> Dictionary:
		return clock.duplicate()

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
	var dir: String = ""
	var entries: Array = []
	var corners: int = 0

	func together_songs_dir() -> String:
		return dir

	func together_cadence() -> Variant:
		return null

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(entry: Dictionary) -> Dictionary:
		entries.append(entry.duplicate(true))
		return {"ok": true}

	func together_happened() -> void:
		corners += 1


## The stand-in player: what it was asked, in order.
class Player:
	extends RefCounted
	var calls: Array = []
	var pitches: Array = []
	var loaded: Array = []
	var stops: int = 0
	var on: bool = false

	func length_ms(name: String, _bytes: PackedByteArray) -> Variant:
		# (gd6) Hexy's tune is a WAV every phone can play (16 s)
		return 40000.0 if name.get_extension() == "mp3" else (16000.0 if name.get_extension() == "wav" else null)

	func load_track(name: String, _bytes: PackedByteArray) -> bool:
		loaded.append(name)
		return true

	func play_from(ms: float) -> bool:
		calls.append(ms)
		on = true
		return true

	func stop() -> void:
		if on:
			stops += 1
		on = false

	func playing() -> bool:
		return on

	func set_pitch(rate: float) -> void:
		pitches.append(rate)

	func close() -> void:
		pass


var air: Air = Air.new()
var phones: Array = []
var names: Array = ["a", "b", "c"]
var lags: Array = [30000000, 10000000, null]
var bytes1: PackedByteArray = PackedByteArray()
var bytes2: PackedByteArray = PackedByteArray()
var hash1: String = ""
var hash2: String = ""


func _initialize() -> void:
	var dir: String = Keys.isolate("ws2_song")
	for i in range(3):
		var mesh := Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		var host := Host.new()
		host.dir = dir.path_join("songs_%s" % names[i])
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var pl := Player.new()
		hold.player = pl
		var lag: Variant = lags[i]
		hold.lag_ns = func() -> Variant: return lag
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		hold.tick(0)
		mesh.id = String(hold.session.my_id())
		air.meshes[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold, "player": pl})
	for ph: Dictionary in phones:
		for other: Dictionary in phones:
			if other != ph:
				ph.mesh.links[other.mesh.id] = true
		ph.mesh.who = phones.map(func(p: Dictionary) -> String: return p.mesh.id)
	bytes1.resize(2000)
	bytes2.resize(1700)
	for i in range(2000):
		bytes1[i] = (i * 7 + 3) % 251
	for i in range(1700):
		bytes2[i] = (i * 11 + 5) % 241
	hash1 = TrackPoolScript.hash_bytes(bytes1)
	hash2 = TrackPoolScript.hash_bytes(bytes2)
	_test_seam()
	_test_first_song()
	_test_late_join()
	_test_second_song()
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)


func _id(i: int) -> String:
	return String(phones[i].mesh.id)


func _step(t: int) -> Array:
	var out: Array = []
	air.flush()
	for ph: Dictionary in phones:
		ph.mesh.clock = {"ready": true, "instant_ms": t}
	for ph: Dictionary in phones:
		out.append(ph.hold.tick(t))
	air.flush()
	return out


func _put(i: int, name: String, bytes: PackedByteArray) -> void:
	var f := FileAccess.open(String(phones[i].host.dir).path_join(name), FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()


func _texts(tg: Dictionary) -> Array:
	return (tg.lines as Array).map(func(l: Dictionary) -> String: return String(l.text))


func _test_seam() -> void:
	var s: Dictionary = phones[0].hold.song_seam()
	# (gd6, 195e705: the song always plays) no song of its own: Hexy's tune is written and held
	check(s.ready and s.name == "hexy_tune.wav" and s.length_ms == 16000.0, "no file: Hexy's tune is held (%s)" % str(s))
	_put(0, "t.mp3", bytes1)
	s = phones[0].hold.song_seam()
	check(s.ready and s.track == hash1 and s.name == "t.mp3" and s.length_ms == 40000.0, "a file: ready with its sha256 and length (%s)" % str(s))
	_put(2, "bad.xyz", bytes1)
	var s2: Dictionary = phones[2].hold.song_seam()
	check(String(s2.get("name", "")) != "bad.xyz" and String(s2.get("name", "")) == "hexy_tune.wav", "a file the pool does not play is no song: Hexy's tune instead (%s)" % str(s2))
	check(String(phones[1].hold.song_seam().get("name", "")) == "hexy_tune.wav", "a phone with no song holds Hexy's tune to start with")
	_step(99000)
	check(phones[0].hold.pool.status(hash1).ready == false, "nothing is held by the pool before a start")


func _test_first_song() -> void:
	_step(100000)
	check(phones[0].hold.start("song").ok, "the starter offers its held track")
	var tg: Array = _step(100000)
	var cur: Dictionary = phones[0].hold.session.current(100000)
	# (gd6, build 742) the act lasts its track: its length is never shorter than the track's
	check(cur.kind == "song" and cur.args == {"track": hash1} and int(cur.get("len_ms", 0)) >= 40000,
		"the offer carries the track, its length no shorter than the track %s" % str(cur))
	check(tg[1].phase == "offered" and tg[2].phase == "offered", "both receivers see the offer")
	check(phones[1].hold.join(_id(0)).ok and phones[2].hold.join(_id(0)).ok, "both receivers join")
	_step(100100)
	_step(100200)
	_step(100300)
	var at: int = int(phones[0].hold._song_at) if phones[0].hold._song_at != null else 0
	check(at > 101800 and at == int(phones[1].hold._song_at) and at == int(phones[2].hold._song_at),
		"all three decode before the starter sends a fresh instant")
	check(phones[1].hold.pool.ready(hash1) and phones[2].hold.pool.ready(hash1), "both receivers hold complete files")
	var sent: Array = air.log.filter(func(row: Dictionary) -> bool: return String(row.msg.m).begins_with("track_"))
	check(sent.any(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk" and row.to == _id(1))
		and sent.any(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk" and row.to == _id(2)),
		"pieces reach joined receivers only")
	var chunk: Dictionary = sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk")[0]
	check(phones[0].hold._refusal_of(chunk.msg, _id(1)) == "" and Clean.refusal(chunk.msg, _id(1)) != "",
		"the piece needs its song allowance")
	check(phones.all(func(ph: Dictionary) -> bool: return ph.player.loaded.has("t.mp3")), "each player decoded the track")
	_step(at)
	_step(at + 20)
	check(phones.all(func(ph: Dictionary) -> bool: return ph.player.calls.size() == 1), "each phone starts once at its corrected boundary")
	check(phones[0].hold.stop().ok, "starter stops the act")
	tg = _step(at + 600)
	check(tg.all(func(row: Dictionary) -> bool: return row.phase == "ended"), "the act ends on all three")
	check(phones.all(func(ph: Dictionary) -> bool: return not ph.player.on), "all players are silent")
	check(phones.all(func(ph: Dictionary) -> bool: return ph.host.entries.size() == 1), "all three hold a journal result")


func _test_late_join() -> void:
	phones[2].hold.session.set_allies([])
	_step(150000)
	check(phones[0].hold.start("song").ok, "starter offers the cached song to a fresh room")
	_step(150000)
	check(phones[1].hold.join(_id(0)).ok, "first receiver joins before the cue")
	for i in range(5):
		_step(150100 + i * 100)
	var at: int = int(phones[0].hold._song_at) if phones[0].hold._song_at != null else 0
	check(at > 150000, "the first receiver gets a fresh cue")
	_step(at + 100)
	var offers_before: int = air.log.filter(func(row: Dictionary) -> bool: return row.to == _id(2) and row.msg.m == "track_offer").size()
	var late: Dictionary = phones[2].hold.join(_id(0))
	_step(at + 200)
	var offers_after: int = air.log.filter(func(row: Dictionary) -> bool: return row.to == _id(2) and row.msg.m == "track_offer").size()
	# (gd6, build 742: "song_now during a song already on: joins it") a phone that joins
	# mid-song is in it: it is offered the track to play from the deck's position
	check(late.ok and offers_after == offers_before + 1, "mid-song join is taken and offered the track (%s, %d -> %d)" % [str(late), offers_before, offers_after])


func _test_second_song() -> void:
	var play_counts: Array = phones.map(func(ph: Dictionary) -> int: return ph.player.calls.size())
	DirAccess.remove_absolute(String(phones[0].host.dir).path_join("t.mp3"))
	_put(0, "a_second.mp3", bytes2)
	air.tamper = func(row: Dictionary) -> Variant:
		if row.msg.m != "track_chunk":
			return row
		if row.to == _id(2):
			return null
		if row.to == _id(1) and int(row.msg.track_chunk.index) == 0:
			var c: Dictionary = row.msg.track_chunk
			var d: String = c.data
			c["data"] = ("B" if d[0] == "A" else "A") + d.substr(1)
		return row
	_step(200000)
	check(phones[0].hold.start("song").ok, "starter offers a second track")
	_step(200000)
	# (gd6, 195e705) the first song is still holding the room: the starter ends it (act_end
	# why=a new song) and its new act starts half a second later; the receivers join that
	_step(200600)
	check(phones[1].hold.join(_id(0)).ok and phones[2].hold.join(_id(0)).ok, "both receivers join the second track")
	var tg: Array = []
	for i in range(6):
		tg = _step(200100 + i * 2600)
	check(phones.all(func(ph: Dictionary) -> bool: return ph.hold.session.phase(213100) not in ["counting", "running"])
		and tg.all(func(row: Dictionary) -> bool: return _texts(row).filter(func(s: String) -> bool: return s.contains("sha256") or s.contains("retry limit")).size() == 1),
		"bad or lost transfer ends with one plain line on all three")
	check(not phones[1].hold.pool.ready(hash2) and not phones[2].hold.pool.ready(hash2), "neither receiver accepts incomplete bytes")
	check(phones[0].player.calls.size() == play_counts[0] and phones[1].player.calls.size() == play_counts[1]
		and phones[2].player.calls.size() == play_counts[2], "no phone plays the failed track")
	check(_texts(tg[1]).filter(func(s: String) -> bool: return s.contains("sha256")).size() == 1,
		"corrupt bytes are said once")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
