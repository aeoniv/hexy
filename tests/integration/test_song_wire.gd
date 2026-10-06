extends SceneTree
## OWN TEST (ws2): the song together, wired (scripts/integration/together.gd song
## parts, song_player.gd's contract through a stand-in). Three phones, each a
## holder on a stand-in mesh that passes the others' wallet messages (the air),
## one room clock for all, each with a stand-in player; a holds a song file (its
## own bytes, written here), b joins first, c late; the lags are handed in.
##   - the seam: no file -> not ready with its reason; a file -> ready with its
##     sha256 and length; the start carries {track} and a length
##   - the transfer: the offer only to the joined; the pieces to a joined phone
##     only, through Clean.split with the song's allowance (an outsider's piece
##     is refused on the send road); b holds it before the instant
##   - the play: the starter at the instant, b at the instant plus the starter's
##     lag minus its own, c (no lag, joined mid-song) at the deck's position; the
##     player plays only while the session plays; stop silences all
##   - the result: the played span and the lag used, one journal entry each
##   - a second song: a corrupted piece to b and lost pieces to c are said, once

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
		return 40000.0 if name.get_extension() == "mp3" else null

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
	check(not s.ready and s.why == "no song on this phone", "no file: the seam says why (%s)" % str(s))
	_put(0, "t.mp3", bytes1)
	s = phones[0].hold.song_seam()
	check(s.ready and s.track == hash1 and s.name == "t.mp3" and s.length_ms == 40000.0, "a file: ready with its sha256 and length (%s)" % str(s))
	_put(2, "bad.xyz", bytes1)
	check(not phones[2].hold.song_seam().ready, "a file the pool does not play is no song")
	var r: Dictionary = phones[1].hold.start("song")
	check(not r.ok and r.reason == "no song on this phone", "a phone with no song cannot start one")
	_step(99000)
	check(phones[0].hold.pool.status(hash1).ready == false, "nothing is held by the pool before a start")


func _test_first_song() -> void:
	_step(100000)
	var r: Dictionary = phones[0].hold.start("song")
	check(r.ok, "a starts the song (%s)" % r.reason)
	var tg: Array = _step(100000)
	var cur: Dictionary = phones[0].hold.session.current(100000)
	check(cur.kind == "song" and cur.args == {"track": hash1} and int(cur.len_ms) == 40000 and int(cur.at) == 105000,
		"the act carries {track} and the song's length (%s)" % str(cur.args))
	check(tg[1].phase == "offered" and tg[2].phase == "offered", "b and c hold the offer")
	check(air.log.all(func(row: Dictionary) -> bool: return not String(row.msg.m).begins_with("track_")), "no piece before anyone joined")
	check(phones[1].hold.join(_id(0)).ok, "b joins")
	var jb: Dictionary = phones[1].hold.session.current(100000)
	check(String(jb.state) == "joined" and String(jb.kind) == "song", "after the join b's session state is joined (%s)" % str(jb))
	_step(100100)
	_step(100200)
	check(phones[1].hold.pool.ready(hash1), "b holds the track after the transfer")
	var sent: Array = air.log.filter(func(row: Dictionary) -> bool: return String(row.msg.m).begins_with("track_"))
	var kinds: Array = sent.map(func(row: Dictionary) -> String: return String(row.msg.m))
	check(kinds.count("track_offer") == 1 and kinds.count("track_want") == 1 and kinds.count("track_chunk") == 3, "one offer, one want, three pieces (%s)" % str(kinds))
	check(sent.all(func(row: Dictionary) -> bool: return row.to == _id(1) or row.to == _id(0)), "every song message went to a joined phone, none to c")
	var chunk: Dictionary = (sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk"))[0]
	var hold0 = phones[0].hold
	check(hold0._refusal_of(chunk.msg, _id(1)) == "" and hold0._refusal_of(chunk.msg, _id(2)) != "",
		"a piece is clean to the joined phone and refused to c on the send road (%s)" % hold0._refusal_of(chunk.msg, _id(2)))
	check(Clean.refusal(chunk.msg, _id(1)) != "", "the same piece is refused without the allowance")
	check(phones[1].player.loaded == ["t.mp3"] and phones[0].player.loaded == ["t.mp3"], "both players hold the track")
	_step(104000)
	check(phones[0].player.calls.is_empty() and phones[1].player.calls.is_empty(), "no sound before the instant")
	_step(105000)
	check(phones[0].player.calls == [0.0], "the starter plays at the instant, from 0 (%s)" % str(phones[0].player.calls))
	check(phones[1].player.calls.is_empty(), "b waits the starter's lag minus its own (20 ms)")
	_step(105250)
	check(phones[1].player.calls == [230.0], "b plays from the deck's position (%s)" % str(phones[1].player.calls))
	check(phones[0].player.pitches == [1.0] and phones[1].player.pitches == [1.0], "pitch as the deck gives it")
	# c joins mid-song, without a lag, and fetches the track.
	_step(110000)
	var mark: int = air.log.size()
	check(phones[2].hold.join(_id(0)).ok, "c joins mid-song")
	for t in [110250, 110500]:
		_step(t)
	var late: Array = phones[2].player.calls
	check(phones[2].hold.pool.ready(hash1) and late.size() == 1, "c holds the track and plays (%s)" % str(late))
	check(late == [5500.0], "c starts at the deck's position, the tick it holds the track (%s)" % str(late))
	check(air.log.slice(mark).any(func(row: Dictionary) -> bool: return row.to == _id(2) and row.msg.m == "track_offer"), "the offer reached c once it joined")
	tg = _step(115000)
	var lc: Array = _texts(tg[2])
	check(lc.filter(func(s: String) -> bool: return s.contains("no speaker lag")).size() == 1, "c says once it has no speaker lag (%s)" % str(lc))
	check(_texts(tg[0]).filter(func(s: String) -> bool: return s.contains("no speaker lag")).is_empty(), "a, with a lag, says nothing of it")
	_step(120000)
	r = phones[0].hold.stop()
	check(r.ok, "a stops it for all")
	for t in [120250, 120500, 120750]:
		tg = _step(t)
	check(tg[0].phase == "ended" and tg[1].phase == "ended" and tg[2].phase == "ended", "ended on all three")
	check(not phones[0].player.on and not phones[1].player.on and not phones[2].player.on, "every player is silent")
	check(phones[0].player.stops == 1 and phones[1].player.stops == 1 and phones[2].player.stops == 1, "each stopped once")
	var want_ms: Array = [15250, 15000]
	for i in [0, 1]:
		var e: Array = phones[i].host.entries
		check(e.size() == 1 and String(e[0].act) == "together song" and e[0].feeds == false and phones[i].host.corners == 1, "[%s] one journal entry, corner 8" % names[i])
		var res: Dictionary = e[0].evidence.result
		check(res.track == hash1 and res.played_ms == want_ms[i] and absf(float(res.lag_ms) - float(lags[i]) / 1e6) < 0.001,
			"[%s] result: the played span and the lag used (%s)" % [names[i], str(res)])
		check(_texts(tg[i]).any(func(s: String) -> bool: return s == "song · %d s" % int(roundf(want_ms[i] / 1000.0))), "[%s] the result is a said line" % names[i])
	var rc: Dictionary = phones[2].host.entries[0].evidence.result
	check(rc.lag_ms == null and rc.played_ms > 0, "c's result holds no lag (%s)" % str(rc))


func _test_second_song() -> void:
	DirAccess.remove_absolute(String(phones[0].host.dir).path_join("t.mp3"))
	_put(0, "a_second.mp3", bytes2)
	air.tamper = func(row: Dictionary) -> Variant:
		var m: Dictionary = row.msg
		if m.m != "track_chunk":
			return row
		var c: Dictionary = m["track_chunk"]
		if row.to == _id(2):
			return null
		if row.to == _id(1) and int(c.index) == 0:
			var d: String = c.data
			c["data"] = ("B" if d[0] == "A" else "A") + d.substr(1)
		return row
	_step(200000)
	var r: Dictionary = phones[0].hold.start("song")
	check(r.ok, "a starts a second song (%s)" % r.reason)
	_step(200000)
	check(phones[1].hold.join(_id(0)).ok and phones[2].hold.join(_id(0)).ok, "b and c join")
	check(String(phones[1].hold.session.current(200000).state) == "joined" and String(phones[2].hold.session.current(200000).state) == "joined", "b and c are joined after joining")
	var t: int = 200100
	var tg: Array = []
	for i in range(6):
		tg = _step(t)
		t += 2600
	var lb: Array = _texts(tg[1])
	check(lb.has("song · sha256 mismatch; file discarded"), "a corrupted piece is said as one line on b (%s)" % str(lb))
	check(lb.filter(func(s: String) -> bool: return s.contains("sha256")).size() == 1, "said once")
	check(not phones[1].hold.pool.ready(hash2) and phones[1].player.calls.size() == 1, "b holds nothing of it and plays nothing more")
	var lc: Array = _texts(tg[2])
	check(lc.has("song · retry limit exhausted after 3 re-asks"), "retry exhaustion is said as one line on c (%s)" % str(lc))
	check(not phones[2].hold.pool.ready(hash2), "c holds no file it did not get whole")
	check(phones[0].player.calls == [0.0, 300.0], "the starter plays its second song (first from 0, then the deck position 300) (%s)" % str(phones[0].player.calls))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
