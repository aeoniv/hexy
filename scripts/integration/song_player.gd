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


func _ensure() -> bool:
	if _node != null and is_instance_valid(_node):
		return true
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	_node = AudioStreamPlayer.new()
	_node.bus = BUS
	tree.root.add_child(_node)
	return true
