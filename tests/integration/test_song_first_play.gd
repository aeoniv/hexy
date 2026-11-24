extends SceneTree
## (b198, A22: "this phone cannot play ..." on the first song tap of a session) the real
## player's first play_from answered false while its node was still being added.
const SongPlayer = preload("res://scripts/integration/song_player.gd")
const Linked = preload("res://tests/integration/test_song_linked.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var p = SongPlayer.new()
	check(p.load_track("01-Title Screen (2).wav", Linked.new()._wav()), "the track loads")
	check(p.play_from(0.0), "the first play of the session plays")
	p.stop()
	quit(1 if failed else 0)
