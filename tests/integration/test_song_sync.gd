extends SceneTree
## OWN TEST (gd6, build 776: "no synchronization"; the late joiner said at=0, the room clock's
## bound was about 1.6 s, err_ms=unknown, "no speaker lag measured"). THE SONG'S SYNC, AS
## ix64-hexy DID IT (scripts/net/chirp_sync.gd rave / KIND_RAVE, scripts/voice/rave_deck.gd,
## scripts/net/chirp_clock.gd rate_ppm, scripts/net/chirp_cal.gd):
##   late join   two rings; the joiner gets the file after the cue and joins at the song's place
##               on the room clock: its start is the room start (not 0), and what both speakers
##               play at one room instant agrees within ix64-hexy's tolerance (3 ms,
##               chirp_sync.gd rave_offset_ms), the pair's speaker correction applied
##   clock first a song on a clock wider than 50 ms waits for this act's pair round before the
##               cue, and cues when the round is over (or after SONG_AIR_WAIT_MS)
##   loop        a pair round's own train gives this phone's own loop (ask -> heard) and keeps it
##               in chirp_cal.cfg, as chirp_cal.gd did
##   drift       two readings a minute apart give the drift in ppm (chirp_clock.gd rate_ppm);
##               under a minute, none

const Together = preload("res://scripts/integration/together.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

## ix64-hexy chirp_sync.gd rave_offset_ms: "3 ms, which is the whole tolerance this build claims".
const TOLERANCE_MS: float = 3.0

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_late_join()
	_clock_first()
	_loop_and_drift()
	quit(1 if failed else 0)


func _late_join() -> void:
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("song_sync")
	var lags: Array = [100000000, 250000000]
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new()
		mesh.key = Keys.key(i + 4)
		mesh.air = air
		mesh.offset = 37 if i == 0 else -83
		mesh.now = 100000 + mesh.offset
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		DirAccess.make_dir_recursive_absolute(host.dir)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		hold.player = Pair.Player.new()
		hold.fallback_ms = 600000
		hold.cue_wait_ms = 600000
		hold.song_lead_ms = 300
		var lag: int = lags[i]
		hold.lag_ns = func() -> Variant: return lag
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
	var f := FileAccess.open(String(a.host.dir).path_join("song.wav"), FileAccess.WRITE)
	f.store_buffer(_wav())
	f.close()
	a.hold._picked_name = "song.wav"
	check(bool(a.hold.start("song", {"peer": b.mesh.id}).ok), "the starter starts the song with the linked Hexy")
	air.flush(64)
	_step(phones, air, 100000)
	check(bool(b.hold.join(a.mesh.id).ok), "the other phone joins")
	# (build 778) the cue now waits for every phone's song_ready; a late join is the phone
	# whose ready the starter already holds (a stand-in) while its file still comes: given here
	a.hold._song_ready[b.mesh.id] = true
	# the pieces cross slowly (4 a step): the cue (300 ms lead) comes before the file
	var t: int = 100100
	while (b.hold.deck == null or a.hold.deck == null) and t < 160000:
		_step(phones, air, t, 4)
		t += 100
	check(a.hold._song_at != null and b.hold._song_at == a.hold._song_at, "both hold the starter's room start")
	var start: int = int(a.hold._song_at) if a.hold._song_at != null else 0
	check(b.hold.deck != null and t > start, "the joiner got the file after the start: it joins late (at %d, start %d)" % [t, start])
	check(b.hold.deck != null and int(b.hold.deck.boundary_at()) == int(a.hold.deck.boundary_at()) and int(b.hold.deck.boundary_at()) >= start,
		"the joiner's start is the room's start, not 0 (%s vs %s)" % [str(b.hold.deck.boundary_at() if b.hold.deck != null else null), str(a.hold.deck.boundary_at())])
	# one room instant, both phones: what each speaker plays there (deck position minus its own loop)
	var worst: float = 0.0
	for k in range(20):
		var room: float = float(t + k * 250)
		var pa: float = float(a.hold.deck.position(room)) - float(lags[0]) / 1000000.0
		var pb: float = float(b.hold.deck.position(room)) - float(lags[1]) / 1000000.0
		worst = maxf(worst, absf(pa - pb))
	check(worst <= TOLERANCE_MS, "what the two speakers play at one room instant agrees within %.0f ms (worst %.2f ms)" % [TOLERANCE_MS, worst])
	for phone: Dictionary in phones:
		phone.hold.close()


## A stand-in ring clock that states a bound, and a planned pair round for the act.
func _clock_first() -> void:
	var air = Pair.Air.new()
	var mesh = Pair.Wire.new()
	mesh.key = Keys.key(6)
	mesh.air = air
	var host = Pair.Host.new()
	host.dir = Keys.isolate("song_sync_air").path_join("songs")
	var hold = Together.new(mesh, Keys.isolate("song_sync_air").path_join("p.json"), host)
	hold.tick(100000)
	var cur: Dictionary = {"act": "act-0123456789abcdef", "by": hold.session.my_id()}
	hold._air = {"round": "act-0123456789ab-123", "plan": {"round": "act-0123456789ab-123"}, "peer": "x", "state": "listening"}
	check(hold._song_clock_wait(cur, 1000), "a song waits for its pair round before the cue")
	check(hold._song_clock_wait(cur, 1000 + Together.SONG_AIR_WAIT_MS - 1), "and keeps waiting while the round runs")
	check(not hold._song_clock_wait(cur, 1000 + Together.SONG_AIR_WAIT_MS), "at most SONG_AIR_WAIT_MS, then it cues best effort")
	hold._air["state"] = "done"
	var cur2: Dictionary = {"act": "act-fedcba9876543210", "by": hold.session.my_id()}
	check(not hold._song_clock_wait(cur2, 1000), "a round that is over holds nothing")
	hold.close()


func _loop_and_drift() -> void:
	var mesh = Pair.Wire.new()
	mesh.key = Keys.key(7)
	var host = Pair.Host.new()
	host.dir = Keys.isolate("song_sync_loop").path_join("songs")
	var hold = Together.new(mesh, Keys.isolate("song_sync_loop").path_join("p.json"), host)
	var had: bool = FileAccess.file_exists(Together.LAG_FILE)
	var keep: PackedByteArray = FileAccess.get_file_as_bytes(Together.LAG_FILE) if had else PackedByteArray()
	hold._take_loop_lag({"ask_ms": 4100.0, "self_at_ms": 4287.5, "self_ns": [1, 2, 3]})
	check(hold._own_lag() == 187500000, "the own train gives this phone's loop: ask 4100 -> heard 4287.5 = 187.5 ms (%s)" % str(hold._own_lag()))
	check(hold._lag_door() == 187500000, "and it is kept in chirp_cal.cfg (section chirp, self_lag_ns)")
	hold._take_loop_lag({"ask_ms": 4100.0, "self_at_ms": 4900.0, "self_ns": [1, 2, 3]})
	check(hold._own_lag() == 187500000, "a loop past 500 ms is refused, the kept one stays")
	if had:
		var f := FileAccess.open(Together.LAG_FILE, FileAccess.WRITE)
		f.store_buffer(keep)
		f.close()
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Together.LAG_FILE))
	var short: Dictionary = Together.drift_of([{"offset_ms": 10.0, "at_ms": 0.0}, {"offset_ms": 10.5, "at_ms": 30000.0}])
	check(not bool(short.ok), "readings 30 s apart give no drift (%s)" % String(short.why))
	# 20 ppm: 1.2 ms more per minute
	var pts: Array = [{"offset_ms": 10.0, "at_ms": 0.0}, {"offset_ms": 10.6, "at_ms": 30000.0}, {"offset_ms": 11.2, "at_ms": 60000.0}]
	var r: Dictionary = Together.drift_of(pts)
	check(bool(r.ok) and absf(float(r.ppm) - 20.0) < 0.01, "readings a minute apart give the drift: %.2f ppm" % float(r.ppm))
	var wild: Dictionary = Together.drift_of([{"offset_ms": 0.0, "at_ms": 0.0}, {"offset_ms": 30.0, "at_ms": 60000.0}])
	check(not bool(wild.ok), "a slope past 200 ppm is not a crystal (%s)" % String(wild.why))
	hold.close()


func _step(phones: Array, air, t: int, limit: int = 64) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t + int(phone.mesh.offset)
		phone.hold.tick(int(phone.mesh.now))
	air.flush(limit)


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
