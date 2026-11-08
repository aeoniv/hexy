extends SceneTree
## OWN TEST (gd6, build 778: a 1.6 MB song, "A22 is playing alone": the cue passed while the
## Fold held 33 of 107 pieces, and the transfer slowed from 15 to 6 KB/s). TWO RINGS:
##   wait     the starter does not cue until the joiner holds the whole track; until then
##            neither phone plays, the starter's card says "sending song NN%", the joiner's
##            "getting song NN%"
##   window   at most WANT_WINDOW pieces are asked at once, a window is asked again only when
##            it has emptied (ix64-hexy track_pool.gd:112-121, _on_chunk), so no piece crosses
##            twice on a link that delivers
##   play     then both play the same song from the same room start

const Together = preload("res://scripts/integration/together.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("song_cue_wait")
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new()
		mesh.key = Keys.key(i)
		mesh.air = air
		mesh.now = 100000
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		hold.player = Pair.Player.new()
		hold.fallback_ms = 6000000
		hold.cue_wait_ms = 6000000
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
	var wav: PackedByteArray = _wav(1628979)
	var f := FileAccess.open(String(a.host.dir).path_join("second.wav"), FileAccess.WRITE)
	f.store_buffer(wav)
	f.close()
	a.hold._picked_name = "second.wav"
	check(bool(a.hold.start("song", {"peer": b.mesh.id}).ok), "the starter offers a 1.6 MB song")
	air.flush(64)
	_step(phones, air, 100000, 64)
	check(bool(b.hold.join(a.mesh.id).ok), "the other phone joins")
	var track: String = String(a.hold.song_seam().get("track", ""))
	var count: int = TrackPoolScript.chunk_count_for(wav.size(), int(a.hold.pool.chunk_bytes))
	var t: int = 100100
	var early_cue: bool = false
	var early_play: bool = false
	var said_sending: bool = false
	var said_getting: bool = false
	var widest: int = 0
	while not b.hold.pool.ready(track) and t < 900000:
		_step(phones, air, t, 9)  # a link that carries one window (8 pieces and a want) a step
		if not b.hold.pool.ready(track):
			early_cue = early_cue or a.hold._song_at != null
			early_play = early_play or a.hold.player.playing() or b.hold.player.playing()
			said_sending = said_sending or a.hold.song_state().begins_with("sending song")
			said_getting = said_getting or b.hold.song_state().begins_with("getting song")
			widest = maxi(widest, (b.hold.pool.status(track).get("asked", []) as Array).size())
		t += 100
	check(b.hold.pool.ready(track), "the joiner holds the whole track (%d pieces)" % count)
	check(not early_cue, "the starter did not cue before the joiner held it")
	check(not early_play, "neither phone played before then")
	check(said_sending and said_getting, "the cards said 'sending song' and 'getting song' meanwhile")
	check(widest <= TrackPoolScript.WANT_WINDOW, "at most %d pieces were asked at once (%d)" % [TrackPoolScript.WANT_WINDOW, widest])
	var sent: int = air.sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk").size()
	check(sent == count, "no piece crossed twice (%d sent for %d pieces)" % [sent, count])
	var end_t: int = t + 20000
	while (a.hold._song_at == null or b.hold.deck == null) and t < end_t:
		_step(phones, air, t, 64)
		t += 100
	check(a.hold._song_at != null and b.hold._song_at == a.hold._song_at, "then the starter cues, the same room start on both")
	var at: int = int(a.hold._song_at) if a.hold._song_at != null else t
	_step(phones, air, at, 64)
	_step(phones, air, at + 100, 64)
	check(a.hold.player.playing() and b.hold.player.playing(), "and both play")
	check(not b.hold._song_fallback, "the joiner plays the song, not Hexy's tune")
	for phone: Dictionary in phones:
		phone.hold.close()
	quit(1 if failed else 0)


func _step(phones: Array, air, t: int, limit: int) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t
		phone.hold.tick(t)
	air.flush(limit)


## A real WAV of `size` bytes (8 kHz, 8-bit mono silence).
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
