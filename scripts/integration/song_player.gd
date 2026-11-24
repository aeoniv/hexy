extends RefCounted
## THE SONG'S ONE PLAYER. The core song store owns runtime audio decoding,
## including WAV received in chunks. This shell owns only playback on Master.
## Together asks length_ms, load_track, play_from, stop, playing, set_pitch,
## close; a test may hand in a player with those same methods.

const Songs = preload("res://scripts/logic/journal/song_store.gd")

const BUS: String = "Master"

var _node: AudioStreamPlayer = null
var _stream: AudioStream = null


static func stream_of(name: String, bytes: PackedByteArray) -> AudioStream:
	return Songs.stream_of(name, bytes)


## The track's length in ms; null when this phone cannot play that file.
func length_ms(name: String, bytes: PackedByteArray) -> Variant:
	var s: AudioStream = stream_of(name, bytes)
	if s == null:
		return null
	var len: float = s.get_length() * 1000.0
	return len if len > 0.0 else null


func load_track(name: String, bytes: PackedByteArray) -> bool:
	_stream = stream_of(name, bytes)
	return _stream != null


## Start the loaded track `pos_ms` into it; false with no stream or no tree.
func play_from(pos_ms: float) -> bool:
	if _stream == null or not _ensure():
		return false
	_node.stream = _stream
	_node.play(maxf(0.0, pos_ms) / 1000.0)
	return true


func stop() -> void:
	if _node != null and is_instance_valid(_node):
		_node.stop()


func playing() -> bool:
	return _node != null and is_instance_valid(_node) and _node.playing


## Estimated heard position, after a mix of this play. Godot's playback cursor
## can include MP3 resampler prefill, so this measures the engine's output
## timeline estimate, not a microphone reading of sound at the speaker.
func heard_position_ms(started_us: int) -> Variant:
	if _node == null or not is_instance_valid(_node) or not _node.playing:
		return null
	var latency: float = AudioServer.get_output_latency()
	var since_mix: float = AudioServer.get_time_since_last_mix()
	if not is_finite(since_mix) or since_mix < 0.0:
		return null
	# (gd6, build 776: err_ms=unknown on both phones) a driver that states no output latency
	# is read as 0: the number is then the engine's own position error, not the speaker's
	# (the speaker's part is the measured loop, SpeakerLag)
	if not is_finite(latency) or latency < 0.0:
		latency = 0.0
	## The last mix clock must have reset after play_from returned.
	if float(Clock.the().ticks_us() - started_us) <= since_mix * 1000000.0:
		return null
	var playback_ms: float = _node.get_playback_position() * 1000.0
	if not is_finite(playback_ms) or playback_ms <= 0.0:
		return null
	return playback_ms + since_mix * 1000.0 - latency * 1000.0


## The deck's rate (1.0 plus the bend), applied as the player's pitch.
func set_pitch(rate: float) -> void:
	if _ensure():
		_node.pitch_scale = clampf(rate, 0.5, 2.0)


func close() -> void:
	if _node != null and is_instance_valid(_node):
		_node.stop()
		_node.queue_free()
	_node = null
	_stream = null


## (gd6, build 716: "Parent node is busy setting up children, add_child() failed" at the
## song's first frame) the player is added DEFERRED; until it is in the tree this answers
## false and the deck's next frame plays it.
func _ensure() -> bool:
	if _node != null and is_instance_valid(_node):
		return _node.is_inside_tree()
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	_node = AudioStreamPlayer.new()
	_node.bus = BUS
	# (b198, A22: "this phone cannot play 01-Title Screen (2).mp3" on every first tap, the file
	# decodes) the node was added deferred and this call answered false: the first play of
	# every session failed. Added now; deferred only while the root is busy with its children.
	if tree.root.is_node_ready() and not tree.root.is_blocking_signals():
		tree.root.add_child(_node)
	else:
		tree.root.add_child.call_deferred(_node)
	return _node.is_inside_tree()
