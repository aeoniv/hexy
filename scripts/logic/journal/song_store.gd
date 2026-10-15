extends RefCounted
## THE PHONE'S SONG FILES (core). One directory owner for Share's player and
## mesh. Runtime loaders read MP3, Ogg Vorbis and WAV without editor imports.
## The shell hands in IxCap; construction never opens the document picker.
## A caller may supply a scratch directory for tests. Listing reads metadata
## only; duration is known once a caller loads the stream.

const DIR: String = "user://songs/"
const MAX_BYTES: int = 20 * 1024 * 1024
const REQUIRES: String = "ixcap/4"
static var native: Object = null

signal track_arrived(track: Dictionary)
signal audio_pick_failed(reason: String)

var directory: String
var last_error: String = ""
var _picker: Object = null


func _init(dir: String = DIR) -> void:
	directory = dir


static func accepts(name: String) -> bool:
	return name.is_valid_filename() and name.get_extension().to_lower() in ["mp3", "ogg", "wav"]


static func refusal(name: String, size: int) -> String:
	if not accepts(name):
		return "choose an MP3, Ogg Vorbis or WAV file"
	if size <= 0:
		return "song file is empty"
	if size > MAX_BYTES:
		return "song is over 20 MB"
	return ""


func list_tracks() -> Array[Dictionary]:
	var tracks: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(directory):
		return tracks
	var names: PackedStringArray = DirAccess.get_files_at(directory)
	names.sort()
	for name: String in names:
		var row: Dictionary = _metadata(name)
		if not row.is_empty():
			tracks.append(row)
	return tracks


func _metadata(name: String) -> Dictionary:
	if not accepts(name):
		return {}
	var path: String = directory.path_join(name)
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var size: int = file.get_length()
	file.close()
	if refusal(name, size) != "":
		return {}
	return {"name": name, "size_bytes": size, "path": path,
		"modified": FileAccess.get_modified_time(path)}


func read_track(name: String) -> PackedByteArray:
	last_error = ""
	if not accepts(name):
		last_error = refusal(name, 0)
		return PackedByteArray()
	var file := FileAccess.open(directory.path_join(name), FileAccess.READ)
	if file == null:
		last_error = "cannot read the song file"
		return PackedByteArray()
	last_error = refusal(name, file.get_length())
	var bytes := PackedByteArray()
	if last_error == "":
		bytes = file.get_buffer(mini(file.get_length(), MAX_BYTES + 1))
		last_error = refusal(name, bytes.size())
	file.close()
	return bytes if last_error == "" else PackedByteArray()


func load_track(name: String) -> AudioStream:
	var bytes: PackedByteArray = read_track(name)
	if bytes.is_empty():
		return null
	var stream: AudioStream
	match name.get_extension().to_lower():
		"ogg": stream = AudioStreamOggVorbis.load_from_file(directory.path_join(name))
		"wav": stream = AudioStreamWAV.load_from_file(directory.path_join(name))
		_: stream = stream_of(name, bytes)
	if stream == null or stream.get_length() <= 0.0:
		last_error = "this phone cannot play " + name
		return null
	return stream


## Received tracks use the same decoder before they reach the player.
static func stream_of(name: String, bytes: PackedByteArray) -> AudioStream:
	if refusal(name, bytes.size()) != "":
		return null
	var stream: AudioStream
	match name.get_extension().to_lower():
		"mp3": stream = AudioStreamMP3.load_from_buffer(bytes)
		"ogg": stream = AudioStreamOggVorbis.load_from_buffer(bytes)
		"wav": stream = AudioStreamWAV.load_from_buffer(bytes)
	return stream if stream != null and stream.get_length() > 0.0 else null


## Explicit failure off Android; no substitute song or permission request.
func pick_audio() -> bool:
	if _picker != null:
		last_error = "audio picker already open"
		audio_pick_failed.emit(last_error)
		return false
	if native == null:
		_failed("phone music picker is unavailable on this device")
		return false
	_picker = native
	_picker.connect("audio_picked", _picked)
	_picker.connect("audio_pick_failed", _failed)
	_picker.call("pick_audio")
	return true


func _picked(path: String, name: String, size_bytes: int) -> void:
	close()
	var expected: String = ProjectSettings.globalize_path(directory.path_join(name)).simplify_path()
	if not accepts(name) or path.replace("\\", "/").simplify_path() != expected.replace("\\", "/"):
		_failed("picked audio is outside the songs folder")
		return
	var row: Dictionary = _metadata(name)
	if row.is_empty() or int(row.get("size_bytes", 0)) != size_bytes:
		_failed("picked audio has an invalid size")
		return
	var stream: AudioStream = load_track(name)
	if stream == null:
		# A copied document with an unsupported codec must not block the next song.
		DirAccess.remove_absolute(directory.path_join(name))
		_failed(last_error)
		return
	row["duration"] = stream.get_length()
	last_error = ""
	print("song_picked name=%s size_bytes=%d" % [name, size_bytes])
	track_arrived.emit(row)


func _failed(reason: String) -> void:
	close()
	last_error = reason
	print("audio_pick_failed: " + reason)
	audio_pick_failed.emit(reason)


func close() -> void:
	if _picker == null:
		return
	if _picker.is_connected("audio_picked", _picked):
		_picker.disconnect("audio_picked", _picked)
	if _picker.is_connected("audio_pick_failed", _failed):
		_picker.disconnect("audio_pick_failed", _failed)
	_picker = null
