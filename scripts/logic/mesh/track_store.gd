class_name TrackStore
extends RefCounted
## WHERE A TRAVELLED SONG LANDS — R4, the disk half and nothing else.
##
## `scripts/net/track_pool.gd` carries the whole protocol and opens no file: that
## is its header's promise and the reason its suite can drive a six-megabyte
## transfer with a dictionary for a disk. So the `FileAccess` this feature needs
## lives here, alone, exactly the way `chirp_cal.gd` holds the one `ConfigFile`
## the chirp clock needs. Four calls: does it exist, put it down, pick it up,
## turn it into something the deck can play.
##
## THE FILENAME IS THE HASH, and that is not tidiness. The pool verifies the
## SHA-256 of reassembled bytes before it calls [save], so a file in this
## directory whose name is its own hash is a file whose provenance is checkable
## by anyone at any time with no index, no database and no trust in the phone
## that sent it. It also makes the directory self-deduplicating: the same song
## arriving from three phones is one file.
##
## `user://tracks/`, because `res://` is read-only on a packed build and the
## whole point of this feature is a track that was never in the build.

## Preloaded rather than named: the two files ship together and a `class_name`
## is only in scope once the editor has scanned it, which a fresh checkout run
## headless has not.
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")

const DIR := "user://tracks/"


var _dir := DIR
var _note := ""
## THE BAKED-IN SEED — hash -> {"path", "name", "ext"}. A track this phone holds
## WITHOUT holding a file for: the one in the build.
##
## THE FIELD FAULT. [ share track ] said "I have no song to hand around" on a
## fresh phone, and it was telling the truth about the only place it looked:
## `user://tracks/` is empty until somebody else hands this phone a song, and the
## 6.5 MB that shipped inside the APK was never in the pool at all. So a room of
## fresh phones could never start a transfer — everybody was waiting to be given
## the file everybody already had.
##
## AND IT IS NOT COPIED INTO `user://`. Six megabytes duplicated at boot to
## restate a fact the build already contains is six megabytes of nothing; the
## entry is a POINTER, and [find], [load_bytes] and [stream_for] fall back to it.
var _baked := {}


func _init(dir_path: String = DIR) -> void:
	_dir = dir_path


func dir() -> String:
	return _dir


func last_note() -> String:
	return _note


## The path a hash WOULD live at, given an extension. No disk touched.
func path_for(hash: String, ext: String) -> String:
	return "%s%s.%s" % [_dir, hash, ext]


## The path a hash DOES live at, or "" — the extension is whatever it arrived
## with, so this is a small scan rather than a guess.
func find(hash: String) -> String:
	for ext: String in TrackPoolScript.PLAYABLE:
		var p := path_for(hash, ext)
		if FileAccess.file_exists(p):
			return p
	return ""


func has(hash: String) -> bool:
	return find(hash) != "" or _baked.has(hash)


# ── the track that came with the build ───────────────────────────────────────

## THE BYTES OF A `res://` TRACK, AND THE IMPORT PIPELINE IS THE WHOLE PROBLEM.
##
## WHAT WAS CHECKED, AND IT DECIDED THIS FUNCTION'S ORDER.
## `assets/audio/eight_steps_of_qi.mp3.import` says `importer="mp3"`, so the
## editor converts the file into `res://.godot/imported/....mp3str` and the
## exporter packs THAT. `export_presets.cfg` has an empty `include_filter`, so
## the raw `.mp3` is NOT in the .pck: `FileAccess.get_file_as_bytes` on the
## `res://assets/...` path works on a loose checkout and returns NOTHING in an
## export build — which is precisely the environment the field fault was
## reported from.
##
## THE ROBUST ROAD IS THE IMPORTED RESOURCE ITSELF. Godot's mp3 importer does
## not transcode: `AudioStreamMP3.data` IS the original file's bytes, verbatim,
## which is why the hash it produces is the same hash a loose checkout's
## `FileAccess` would produce. So the resource is asked first and the raw file is
## the fallback, not the other way round.
static func res_bytes(path: String) -> PackedByteArray:
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		# ASKED BY PROPERTY, NOT BY CLASS. `AudioStreamMP3` and `AudioStreamWAV`
		# both carry the file's own buffer under `data`, and a build whose importer
		# hands back the other one must not fall through to a `FileAccess` that
		# returns nothing inside a .pck. Anything without the property answers null
		# and costs one branch.
		if res != null:
			var d: Variant = res.get("data")
			if d is PackedByteArray and not (d as PackedByteArray).is_empty():
				return d as PackedByteArray
	return FileAccess.get_file_as_bytes(path)


## REGISTER THE BUILD'S OWN TRACK. Returns its hash, or "" when the build has no
## readable one — which is a sentence for the caller, never a crash.
func bake(path: String) -> String:
	var bytes := res_bytes(path)
	if bytes.is_empty():
		# WHICH OF THE TWO ROADS FAILED, because on a packed build they fail for
		# different reasons and the fix is different. `ResourceLoader` missing means
		# the .import remap did not survive the export; the resource loading but
		# handing back no `data` means the importer changed shape under us.
		_note = "nothing readable at %s (resource %s)" % [path,
			"loads but carries no bytes" if ResourceLoader.exists(path)
			else "is not in this build"]
		return ""
	var h := TrackPoolScript.hash_bytes(bytes)
	var name := path.get_file()
	_baked[h] = {"path": path, "name": name, "ext": TrackPoolScript.ext_of(name)}
	# THE COUNT IS THE POINT OF THIS SENTENCE. A boot line that says only "held"
	# cannot tell a field log the difference between the 6.5 MB that shipped and a
	# resource that loaded with an empty buffer, and that difference is precisely
	# what the silent [ share track ] press turned on.
	_note = "the build's own %s is held as %s - %d kilobytes" % [name,
		h.substr(0, 8), bytes.size() / 1024]
	return h


## What the baked entry is called, or "" for a hash that was never baked.
func baked_name(hash: String) -> String:
	if not _baked.has(hash):
		return ""
	return String((_baked[hash] as Dictionary)["name"])


func baked() -> PackedStringArray:
	var out := PackedStringArray()
	for h: String in _baked:
		out.append(h)
	return out


## Every hash on disk, so main.gd can tell the pool what this phone holds before
## a single offer arrives.
func held() -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(_dir)
	if d == null:
		return out
	for f: String in d.get_files():
		var dot := f.rfind(".")
		if dot == 64:
			out.append(f.substr(0, 64))
	return out


## PUT IT DOWN. The pool has already hashed these bytes and compared them to what
## was advertised — this function's whole job is to not lose them. Returns false
## with a note rather than throwing, because a full disk is a sentence, not a
## crash.
func save(hash: String, ext: String, bytes: PackedByteArray) -> bool:
	if not TrackPoolScript.PLAYABLE.has(ext):
		_note = "refusing to store a .%s" % ext
		return false
	if not DirAccess.dir_exists_absolute(_dir):
		if DirAccess.make_dir_recursive_absolute(_dir) != OK:
			_note = "could not make %s" % _dir
			return false
	var p := path_for(hash, ext)
	var f := FileAccess.open(p, FileAccess.WRITE)
	if f == null:
		_note = "could not write %s" % p
		return false
	f.store_buffer(bytes)
	f.close()
	_note = "kept %d kilobytes at %s" % [bytes.size() / 1024, p]
	return true


## PICK IT UP. Empty means "not here", which is not a failure — it is what an
## un-shared track looks like.
func load_bytes(hash: String) -> PackedByteArray:
	var p := find(hash)
	if p == "":
		# THE BUILD'S OWN TRACK IS HELD WITHOUT BEING KEPT — see [_baked]. It has no
		# file in `user://` and it is not missing; it is in the APK.
		if _baked.has(hash):
			return res_bytes(String((_baked[hash] as Dictionary)["path"]))
		_note = "no track under %s" % hash.substr(0, 8)
		return PackedByteArray()
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		_note = "could not read %s" % p
		return PackedByteArray()
	var b := f.get_buffer(f.get_length())
	f.close()
	return b


## THE ONE LINE THE DECK NEEDS. A travelled track is bytes in `user://`, and
## `ResourceLoader` cannot help with those — an mp3 on the user filesystem is not
## an imported resource, it is a file. Each format is built from its buffer
## instead, which is exactly what `AudioStreamMP3.data` and
## `AudioStreamOggVorbis.load_from_buffer` exist for. Null means "play the baked
## one", and `RaveDeck` already knows what to do with a track it does not have.
func stream_for(hash: String) -> AudioStream:
	var p := find(hash)
	if p == "":
		# THE BAKED ONE PLAYS STRAIGHT OFF THE RESOURCE. It is an imported
		# AudioStream already; rebuilding it from its own bytes would be a copy of a
		# copy for no gain.
		if _baked.has(hash):
			# (port batch 2) the port's baked song is raw mp3 bytes (.mp3.bin), not imported.
			var bp := String((_baked[hash] as Dictionary)["path"])
			if not ResourceLoader.exists(bp):
				var mb := AudioStreamMP3.new()
				mb.data = res_bytes(bp)
				return mb if not mb.data.is_empty() else null
			var res: Resource = ResourceLoader.load(
				String((_baked[hash] as Dictionary)["path"]))
			return res as AudioStream if res is AudioStream else null
		_note = "no track under %s to play" % hash.substr(0, 8)
		return null
	var bytes := load_bytes(hash)
	if bytes.is_empty():
		return null
	var ext := p.substr(p.rfind(".") + 1)
	match ext:
		"mp3":
			var m := AudioStreamMP3.new()
			m.data = bytes
			return m
		"ogg":
			return AudioStreamOggVorbis.load_from_buffer(bytes)
		"wav":
			# Godot 4.7 has no buffer loader for wav, and a wav on disk that came
			# off the mesh is not an imported resource either. Honest null with a
			# sentence beats a stream of noise.
			_note = "wav tracks are stored but not playable yet"
			return null
	return null


func state() -> Dictionary:
	return {"dir": _dir, "held": held().size(), "baked": _baked.size(),
		"note": _note}
