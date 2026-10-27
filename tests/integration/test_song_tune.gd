extends SceneTree
## OWN TEST (gd6, owner on build 704: "song and shot didn't work"):
##   tune     Hexy's tune is a real WAV the engine decodes (about 16 s); written once into
##            the songs folder; with no song file the song seam is ready with it
##   length   a song act holds the room only for its track (+2 s), at most 60 s
##   readers  a pose reading with no upright is drawn, not a script error (Fold: float(null))
const Together = preload("res://scripts/integration/together.gd")
const Readers = preload("res://scripts/logic/senses/readers.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var wav: PackedByteArray = Together.tune_wav()
	var st: AudioStreamWAV = AudioStreamWAV.load_from_buffer(wav)
	check(st != null and absf(st.get_length() - 16.0) < 0.5, "Hexy's tune decodes: %.1f s, %d bytes" % [st.get_length() if st != null else -1.0, wav.size()])
	var dir: String = "user://t_song_tune"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(Together.TUNE_NAME)))
	check(Together.ensure_tune(dir) and FileAccess.file_exists(dir.path_join(Together.TUNE_NAME)), "the tune is written into the songs folder")
	check(Together.ensure_tune(dir), "and found again (not rewritten)")
	check(Together.SONG_MAX_MS == 60000, "a song holds the room 60 s at most")
	check(Readers.text_of("pose", {"upright": null, "face": true}) == "unseen · face", "a pose with no upright: '%s'" % Readers.text_of("pose", {"upright": null, "face": true}))
	check(Readers.text_of("pose", {"upright": 0.8, "face": false}) == "upright 0.8 · no face", "a pose with its upright: '%s'" % Readers.text_of("pose", {"upright": 0.8, "face": false}))
	# (gd6; ix64-hexy's baked rave track) every build holds Eight Steps of Qi: the same
	# 6846433 bytes the owner picked, so an offer of it moves no bytes
	var b: Dictionary = Together.read_baked()
	check(not b.is_empty() and (b["bytes"] as PackedByteArray).size() == 6846433, "the baked song ships in the build (6846433 bytes)")
	var mp3 := AudioStreamMP3.new()
	if not b.is_empty():
		mp3.data = b["bytes"]
	check(mp3.get_length() > 60.0, "the baked song decodes as MP3 (%.0f s)" % mp3.get_length())
	var pool = Together.TrackPoolScript.new()
	pool.hold(String(b.get("hash", "")), Together.BAKED_NAME)
	var offer: Dictionary = pool.on_event("host", Together.TrackPoolScript.make_offer(String(b.get("hash", "")), Together.BAKED_NAME, 6846433), ["host", "me"], 1000)
	check(String(offer.get("reason", "")) == "already held or receiving" and (offer.get("send", []) as Array).is_empty(),
		"an offer of the baked song asks for no piece")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(Together.TUNE_NAME)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(dir))
	quit(1 if failed else 0)
