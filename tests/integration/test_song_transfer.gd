extends SceneTree
## OWN TEST (gd6, build 780: 768 B pieces, 8 in flight, carried 6 KB a round trip: a 1.3 MB song
## took over 3 minutes; the chirp ran under the transfer and failed on both phones). TWO RINGS,
## A 1.3 MB SONG ON A LINK THAT TAKES 1 s PER MESSAGE:
##   pieces   15 KB pieces, at most 16 asked at once, the next window only once the current one
##            has emptied, the re-ask timer from the last piece received: on a link slower than
##            RETRY_MS per window but delivering, no piece crosses twice
##   order    the song's chirp round is planned only once the joiner holds the song (transfer,
##            then chirp, then cue), never during the transfer

const Together = preload("res://scripts/integration/together.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/piece_pool.gd")


## A room clock whose bound is the radio's (1.6 s): a song asks for the chirp round.
class WideWire:
	extends "res://tests/integration/test_song_pair.gd".Wire

	func room_time() -> Dictionary:
		var st: Dictionary = super.room_time()
		st["error_bound_ms"] = 1600.0
		return st


var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("song_transfer")
	var phones: Array = []
	for i in range(2):
		var mesh := WideWire.new()
		mesh.key = Keys.key(i + 2)
		mesh.air = air
		mesh.now = 100000
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		hold.player = Pair.Player.new()
		hold.fallback_ms = 60000000
		hold.cue_wait_ms = 60000000
		hold.song_lead_ms = 1000
		hold.lag_ns = func() -> Variant: return null
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	for phone: Dictionary in phones:
		var other: Dictionary = b if phone == a else a
		phone.mesh.who = [a.mesh.id, b.mesh.id]
		phone.mesh.peers[other.mesh.id] = true
	var wav: PackedByteArray = _wav(1300000)
	var f := FileAccess.open(String(a.host.dir).path_join("third.wav"), FileAccess.WRITE)
	f.store_buffer(wav)
	f.close()
	a.hold._picked_name = "third.wav"
	check(bool(a.hold.start("song", {"peer": b.mesh.id}).ok), "the starter offers a 1.3 MB song")
	air.flush(64)
	_step(phones, air, 100000, 64)
	check(bool(b.hold.join(a.mesh.id).ok), "the other phone joins")
	var track: String = String(a.hold.song_seam().get("track", ""))
	var piece: int = int(a.hold.pool.chunk_bytes)
	var count: int = TrackPoolScript.chunk_count_for(wav.size(), piece)
	check(piece == 15360 and int(a.hold.pool.window) == 16, "15 KB pieces, 16 in flight (build 776)")
	var t: int = 101000
	var chirp_during: bool = false
	var widest: int = 0
	while not b.hold.pool.ready(track) and t < 1000000:
		_step(phones, air, t, 1)  # one message a second: a window takes 16 s, past RETRY_MS
		if not b.hold.pool.ready(track):
			chirp_during = chirp_during or not a.hold._air.is_empty() or not b.hold._air.is_empty()
			widest = maxi(widest, (b.hold.pool.status(track).get("asked", []) as Array).size())
		t += 1000
	check(b.hold.pool.ready(track), "the joiner holds the whole song (%d pieces)" % count)
	var sent: int = air.sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk").size()
	check(sent == count, "no piece crossed twice at 1 s a message (%d sent for %d pieces)" % [sent, count])
	check(widest <= 16, "at most 16 pieces asked at once (%d)" % widest)
	check(not chirp_during, "no chirp round during the transfer")
	var end_t: int = t + 30000
	while (a.hold._air.is_empty() or a.hold._song_at == null) and t < end_t:
		_step(phones, air, t, 64)
		t += 100
	check(not a.hold._air.is_empty() and not b.hold._air.is_empty()
		and String(a.hold._air.get("round", "")) == String(b.hold._air.get("round", "")),
		"after the receipt both phones plan the same chirp round (%s)" % String(a.hold._air.get("round", "")))
	var plan_at: int = int((a.hold._air.get("plan", {}) as Dictionary).get("at", 0))
	var held_at: int = int(b.hold._song_held_t.get(b.mesh.id, 0))
	check(held_at > 0 and plan_at == held_at + 3000, "planned from the instant the joiner held the song (+3 s)")
	check(a.hold._song_at != null and int(a.hold._song_at) > held_at, "then the cue (%s after %d)" % [str(a.hold._song_at), held_at])
	for phone: Dictionary in phones:
		phone.hold.close()
	quit(1 if failed else 0)


func _step(phones: Array, air, t: int, limit: int) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t
		phone.hold.tick(t)
	air.flush(limit)


func _wav(size: int) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(size)
	for row: Dictionary in [{"at": 0, "text": "RIFF"}, {"at": 8, "text": "WAVE"},
		{"at": 12, "text": "fmt "}, {"at": 36, "text": "data"}]:
		var mark: PackedByteArray = String(row.text).to_ascii_buffer()
		for i in range(mark.size()):
			data[int(row.at) + i] = mark[i]
	data.encode_u32(4, size - 8)
	data.encode_u32(16, 16)
	data.encode_u16(20, 1)
	data.encode_u16(22, 1)
	data.encode_u32(24, 8000)
	data.encode_u32(28, 8000)
	data.encode_u16(32, 1)
	data.encode_u16(34, 8)
	data.encode_u32(40, size - 44)
	for i in range(44, size):
		data[i] = 128
	return data
