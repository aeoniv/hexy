extends SceneTree
## Real PCM WAV bytes in an isolated song directory. The picker stand-in
## answers the native signals; the pool transfers the listed file whole.

const Songs = preload("res://scripts/logic/journal/song_store.gd")
const Pool = preload("res://scripts/logic/mesh/piece_pool.gd")
const Player = preload("res://scripts/integration/song_player.gd")
const Scratch = preload("res://tests/support/scratch.gd")

var checks: int = 0
var failures: int = 0
var arrived: Array = []
var reasons: Array = []


class Picker extends RefCounted:
	signal audio_picked(path: String, name: String, size_bytes: int)
	signal audio_pick_failed(reason: String)
	var calls: int = 0
	func pick_audio() -> void:
		calls += 1


func _initialize() -> void:
	var dir: String = Scratch.make("sp1_songs")
	check(dir != "", "temporary song directory exists outside the real profile")
	if dir == "":
		quit(1)
		return
	var songs := Songs.new(dir)
	songs.track_arrived.connect(func(row: Dictionary) -> void: arrived.append(row))
	songs.audio_pick_failed.connect(func(reason: String) -> void: reasons.append(reason))
	check(songs.list_tracks().is_empty(), "empty directory lists no invented tracks")
	var bytes: PackedByteArray = _wav()
	_put(dir.path_join("tone.wav"), bytes)
	_put(dir.path_join("ignore.m4a"), bytes)
	_put(dir.path_join("empty.mp3"), PackedByteArray())
	_put(dir.path_join(".audio.part"), bytes)
	var big := FileAccess.open(dir.path_join("large.wav"), FileAccess.WRITE)
	big.seek(Songs.MAX_BYTES)
	big.store_8(0)
	big.close()
	var rows: Array[Dictionary] = songs.list_tracks()
	check(rows.size() == 1 and rows[0].name == "tone.wav" and rows[0].size_bytes == bytes.size(),
		"listing returns name and byte size, excludes empty, oversized and unsupported files")
	check(songs.read_track("tone.wav") == bytes, "store reads the listed file unchanged")
	var stream: AudioStream = songs.load_track("tone.wav")
	check(stream is AudioStreamWAV and is_equal_approx(stream.get_length(), 0.1), "real WAV loads with its 0.1 second duration")
	var player := Player.new()
	check(player.load_track("tone.wav", bytes) and is_equal_approx(player.length_ms("tone.wav", bytes), 100.0),
		"song player decodes the same real WAV received as bytes")
	player.close()
	for name: String in ["ignore.m4a", "empty.mp3", "large.wav", "missing.wav", "../tone.wav", "x/tone.wav"]:
		check(songs.read_track(name).is_empty() and songs.last_error != "", "read refuses " + name)
	check(Songs.refusal("tone.MP3", Songs.MAX_BYTES) == "" and Songs.accepts("tone.OGG"), "20 MB boundary and supported uppercase extensions")
	check(Songs.refusal("tone.wav", Songs.MAX_BYTES + 1) == "song is over 20 MB", "over 20 MB refused")
	check(Songs.stream_of("bad.flac", bytes) == null and Songs.stream_of("empty.wav", PackedByteArray()) == null,
		"decoder refuses unsupported and empty audio")
	_put(dir.path_join("broken.wav"), "not a WAV".to_utf8_buffer())
	check(songs.load_track("broken.wav") == null and songs.last_error.contains("cannot play"), "invalid audio is refused by the runtime decoder")
	_test_pool(songs, bytes)
	Songs.native = null
	check(not songs.pick_audio() and reasons.back().contains("unavailable"), "PC explicitly says the phone picker is unavailable")
	var picker := Picker.new()
	Songs.native = picker
	check(songs.pick_audio() and picker.calls == 1, "explicit pick reaches the plugin once")
	check(not songs.pick_audio() and picker.calls == 1, "a repeated request does not open a second picker")
	picker.audio_picked.emit(dir.path_join("tone.wav"), "tone.wav", bytes.size())
	check(arrived.size() == 1 and arrived[0].duration == stream.get_length(), "copied track emits its metadata and real duration")
	check(picker.get_signal_connection_list("audio_picked").is_empty(), "completed pick disconnects the native signal")
	songs.pick_audio()
	picker.audio_pick_failed.emit("audio pick cancelled")
	check(reasons.back() == "audio pick cancelled" and arrived.size() == 1, "cancellation is said without a new track")
	songs.pick_audio()
	picker.audio_pick_failed.emit("song is over 20 MB")
	check(reasons.back() == "song is over 20 MB", "native size refusal is forwarded")
	songs.pick_audio()
	picker.audio_picked.emit(dir.path_join("tone.wav"), "tone.wav", 1)
	check(reasons.back().contains("invalid size") and arrived.size() == 1, "mismatched copy size is refused")
	songs.pick_audio()
	picker.audio_picked.emit(dir.path_join("elsewhere/tone.wav"), "tone.wav", bytes.size())
	check(reasons.back().contains("outside") and arrived.size() == 1, "picker cannot announce a file outside the owned directory")
	songs.pick_audio()
	picker.audio_picked.emit(dir.path_join("broken.wav"), "broken.wav", 9)
	check(reasons.back().contains("cannot play") and arrived.size() == 1 and not FileAccess.file_exists(dir.path_join("broken.wav")),
		"unplayable picked audio is refused and removed from the song list")
	songs.close()
	Songs.native = null
	check(Scratch.remove(dir), "temporary audio files removed")
	print("TOTAL song_store: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)


func _test_pool(songs: Songs, bytes: PackedByteArray) -> void:
	var sender := Pool.new()
	var receiver := Pool.new()
	var offer: Dictionary = sender.offer_track(songs, "tone.wav", ["b"], 0)
	check(offer.ok and offer.send.size() == 1 and offer.send[0].msg.track_offer["size"] == bytes.size(),
		"pool offers the listed song with its exact size")
	var want: Dictionary = receiver.on_event("a", offer.send[0].msg, ["a"], 1)
	var completed: Dictionary = {}
	while not want.send.is_empty():
		var chunks: Dictionary = sender.on_event("b", want.send[0].msg, ["b"], 2)
		want = {"send": []}
		for row: Dictionary in chunks.send:
			var result: Dictionary = receiver.on_event("a", row.msg, ["a"], 3)
			if result.has("completed"):
				completed = result.completed
			if not result.send.is_empty():
				want = result
	check(completed.get("bytes") == bytes and receiver.ready(offer.hash), "listed WAV arrives whole with matching hash")
	check(Player.stream_of(completed.name, completed.bytes) is AudioStreamWAV, "received WAV loads through the shared decoder")
	check(not sender.offer_track(songs, "large.wav", ["b"], 0).ok, "pool cannot offer an oversized local file")
	var oversized: Dictionary = receiver.on_event("a", Pool.make_offer("a".repeat(64), "big.wav", Songs.MAX_BYTES + 1), ["a"], 4)
	check(not oversized.ok and not receiver.status("a".repeat(64)).receiving, "oversized remote offer starts no transfer")


func _wav() -> PackedByteArray:
	var bytes: PackedByteArray = "RIFF".to_ascii_buffer()
	bytes.resize(44 + 1600)
	bytes.encode_u32(4, bytes.size() - 8)
	for pair: Array in [[8, "WAVE"], [12, "fmt "], [36, "data"]]:
		var word: PackedByteArray = String(pair[1]).to_ascii_buffer()
		for i in 4:
			bytes[int(pair[0]) + i] = word[i]
	bytes.encode_u32(16, 16)
	bytes.encode_u16(20, 1)
	bytes.encode_u16(22, 1)
	bytes.encode_u32(24, 8000)
	bytes.encode_u32(28, 16000)
	bytes.encode_u16(32, 2)
	bytes.encode_u16(34, 16)
	bytes.encode_u32(40, 1600)
	for i in 800:
		bytes.encode_s16(44 + i * 2, int(2000.0 * sin(TAU * 440.0 * i / 8000.0)))
	return bytes


func _put(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(bytes)
	file.close()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS: " if ok else "FAIL: ") + label)
