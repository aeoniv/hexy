extends SceneTree
## OWN TEST (gd6, build 768: the link dropped while the song picker was open; the picked song was
## refused, and Share said "no Hexy linked directly" and "no song held"). A SONG PICKED WITH NO
## LINK WAITS, AND GOES WHEN THE NEXT HEXY LINKS:
##   dropped  the link drops while the picker is open: the picked song is held, not lost, and one
##            line is said: "song ready, it plays when a Hexy links"
##   no link  Share's song door with no Hexy linked opens the picker (no "not linked yet"); the
##            song picked waits the same way
##   linked   the first tick with a Hexy linked directly and the room's clock ready offers the
##            waiting song to it (the act's track is the picked file), and nothing waits after
##   share    while a song waits, the song's "no song held" and "no Hexy linked directly" are the
##            one line; with nothing waiting they are what they were

const Together = preload("res://scripts/integration/together.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/piece_pool.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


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

	func together_songs_dir() -> String:
		return dir

	func together_cadence() -> Variant:
		return null

	func together_steps(_from_ms: float, _to_ms: float) -> Array:
		return []

	func together_journal(_entry: Dictionary) -> Dictionary:
		return {"ok": true}

	func together_happened() -> void:
		pass


class Player:
	extends RefCounted
	var on: bool = false

	func length_ms(name: String, _bytes: PackedByteArray) -> Variant:
		return 40000.0 if name.get_extension() == "mp3" else (16000.0 if name.get_extension() == "wav" else null)

	func load_track(_name: String, _bytes: PackedByteArray) -> bool:
		return true

	func play_from(_ms: float) -> bool:
		on = true
		return true

	func stop() -> void:
		on = false

	func playing() -> bool:
		return on

	func set_pitch(_rate: float) -> void:
		pass

	func close() -> void:
		pass


## Share's host model, as far as kind_reason reads it.
class Model:
	extends RefCounted
	var tick: Dictionary = {}
	var records: Array = []

	func _list(key: String) -> Array:
		return records if key == "records" else []


var air: Air = Air.new()
var phones: Array = []


func _initialize() -> void:
	var dir: String = Keys.isolate("song_pending")
	for i in range(2):
		var mesh := Wire.new()
		mesh.key = Keys.key(5 + i)
		mesh.air = air
		var host := Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		hold.player = Player.new()
		hold.lag_ns = func() -> Variant: return null
		hold.voice = func(_line: String) -> bool: return true
		hold.buzz = func(_ms: int) -> bool: return true
		hold.tick(0)
		mesh.id = String(hold.session.my_id())
		mesh.who = [mesh.id]
		air.meshes[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold})
	var bytes := PackedByteArray()
	bytes.resize(2400)
	for i in range(bytes.size()):
		bytes[i] = (i * 13 + 1) % 251
	var f := FileAccess.open(String(phones[0].host.dir).path_join("Over_the_Horizon.mp3"), FileAccess.WRITE)
	f.store_buffer(bytes)
	f.close()
	var hash: String = TrackPoolScript.hash_bytes(bytes)
	var a = phones[0].hold
	var b_id: String = String(phones[1].mesh.id)

	# dropped: the picker was opened for B while linked; the link dropped before the pick came back
	a._pick_peer = b_id
	a._song_picked({"name": "Over_the_Horizon.mp3"})
	var tg: Dictionary = a.tick(1000)
	check(a.pending_song == "Over_the_Horizon.mp3" and String(tg.get("song_pending", "")) == "Over_the_Horizon.mp3",
		"the link dropped while the picker was open: the picked song waits (%s)" % str(tg.get("song_pending")))
	var said: Array = (tg.lines as Array).map(func(l: Dictionary) -> String: return String(l.text))
	check(said.has(Together.SONG_READY) and Together.SONG_READY == "song ready, it plays when a Hexy links",
		"one line is said: '%s' %s" % [Together.SONG_READY, str(said)])
	check(not said.any(func(t: String) -> bool: return t.contains("no song held") or t.contains("no Hexy linked directly")),
		"and not 'no song held' nor 'no Hexy linked directly'")
	check(a.session.current(1000).is_empty(), "nothing starts while no Hexy is linked")

	# share: the lines while it waits, and with nothing waiting
	var m := Model.new()
	m.tick = {"together": tg}
	m.records = [{"name": "wave"}]
	check(Share.kind_reason(m, "song", false) == Share.SONG_READY, "Share's song kind says the one line while it waits")
	check(Share.kind_reason(m, "skill", false) == Share.SONG_READY, "and so does 'no Hexy linked directly'")
	check(Share.kind_reason(m, "figure", false) == "no figure held", "a kind with its own reason keeps it")
	m.tick = {"together": {"song_pending": null}}
	check(Share.kind_reason(m, "song", false) == "no song held" and Share.kind_reason(m, "skill", false) == "no Hexy linked directly",
		"nothing waiting: the reasons are what they were")
	m.tick = {"together": {"song_pending": null, "phase": "idle"}}
	check(Share._door_reason(m, "song", false) == "", "Share's song door opens with no Hexy linked (the song waits)")

	# linked: B links, the room's clock is ready: the waiting song is offered to B
	phones[0].mesh.links[b_id] = true
	phones[1].mesh.links[String(phones[0].mesh.id)] = true
	for ph: Dictionary in phones:
		ph.mesh.who = [String(phones[0].mesh.id), b_id]
	a.tick(2000)  # the clock is not ready yet: it still waits
	check(a.pending_song == "Over_the_Horizon.mp3", "with no room clock yet it still waits")
	for ph: Dictionary in phones:
		ph.mesh.clock = {"ready": true, "instant_ms": 200000}
	a._pending_try_ms = -1000000000
	a.tick(200000)
	air.flush()
	var cur: Dictionary = a.session.current(200000)
	check(String(cur.get("kind", "")) == "song" and (cur.get("args", {}) as Dictionary).get("track") == hash,
		"the next Hexy linked: the waiting song is offered, its track the picked file (%s)" % str(cur.get("args")))
	check(a.pending_song == "", "nothing waits after it went")
	var tb: Dictionary = phones[1].hold.tick(200000)
	check(String(tb.get("phase", "")) == "offered" and String(tb.get("kind", "")) == "song", "B sees the song offered (%s)" % str(tb.get("phase")))

	# no link: Share's door path (pick_song_pending), the pick arrives: it waits the same way
	var b = phones[1].hold
	phones[1].mesh.links.clear()
	var opened: Dictionary = b.pick_song_pending()
	check(bool(opened.get("ok", false)) or String(opened.get("reason", "")) != "", "the door with no Hexy linked opens the picker (%s)" % str(opened))
	b._pick_pending = true
	b._song_picked({"name": "Over_the_Horizon.mp3"})
	check(b.pending_song == "Over_the_Horizon.mp3" and b._pick_pending == false, "a song picked with no link waits")
	for ph: Dictionary in phones:
		ph.hold.close()
	quit(1 if failed else 0)
