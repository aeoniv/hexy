extends SceneTree
## (b197, b196 A22: "this phone cannot play 01-Title Screen (2).mp3", a file that decodes)
## The own-song scan was cached by the file's signature while its bytes in _held had been
## cleared (a received song, the tune): Share's song then played nothing. The scan now holds
## its cache only while its bytes are held, and the solo song plays after such a clear.
const Together = preload("res://scripts/integration/together.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Linked = preload("res://tests/integration/test_song_linked.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const ActSession = preload("res://scripts/logic/mesh/act_session.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var dir: String = Keys.isolate("song_held")
	var mesh = Pair.Wire.new()
	mesh.key = Keys.key(2)
	mesh.air = Pair.Air.new()
	mesh.now = 100000
	var host = Pair.Host.new()
	host.dir = dir.path_join("songs")
	DirAccess.make_dir_recursive_absolute(host.dir)
	var f := FileAccess.open(host.dir.path_join("01-Title Screen (2).wav"), FileAccess.WRITE)
	f.store_buffer(Linked.new()._wav())
	f.close()
	var hold = Together.new(mesh, dir.path_join("p.allies.json"), host)
	hold.player = Pair.Player.new()
	hold.tick(mesh.now)
	var seam: Dictionary = hold.song_seam()
	check(bool(seam.get("ready", false)), "the own song is ready (%s)" % str(seam))
	hold._held.clear()
	var again: Dictionary = hold.song_seam()
	check(bool(again.get("ready", false)) and hold._held.get(String(again.get("track", ""))) is Dictionary,
		"after its bytes were cleared, the scan holds them again")
	var out: Dictionary = hold.solo(ActSession.KIND_SONG)
	check(bool(out.get("ok", false)), "the solo song plays (%s)" % str(out.get("reason", "")))
	# (b200, b199 A22: song_stop why=act_over 0.4 s after the solo start) the ticks that follow
	# do not stop a solo song: no act is running, and none should
	for i in range(5):
		mesh.now += 100
		hold.tick(mesh.now)
	check(hold.player.on and hold.player.stops == 0, "the solo song still plays after five ticks (stops=%d)" % hold.player.stops)
	# (b203, b202 A22: "song · not played: hush" after a song both phones played: the player's
	# early stop was resumed 32 ms before the end and the span restarted from there, 0 s)
	var sp: Dictionary = Together.span_resume({"played_ms": 0.0, "from": 1000.0}, 8621.0)
	check(is_equal_approx(float(sp.played_ms), 7621.0) and is_equal_approx(float(sp.from), 8621.0),
		"a resumed song keeps the 7.6 s already played (%s)" % str(sp))
	quit(1 if failed else 0)
