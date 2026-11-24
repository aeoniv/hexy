extends SceneTree
## OWN TEST (gd6, build 774: the song was picked while a Hexy was linked, yet took the waiting
## path: "song ready, it plays when a Hexy links" was said, the file was copied as "(3) (2).mp3",
## and the Fold logged no track line). TWO RINGS, THE LINKED PATH:
##   door     Share's song door with a Hexy linked (none selected) takes the normal song flow
##            with that Hexy: nothing waits, the waiting line is never said
##   picker   the starter plays the file it picked
##   joiner   the joiner receives the track's bytes (all its pieces) and plays them, not the tune
##   copy     the same file picked again is the file already there, never a "(2)" copy

const Together = preload("res://scripts/integration/together.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const SongStore = preload("res://scripts/logic/journal/song_store.gd")
const Pair = preload("res://tests/integration/test_song_pair.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")


## The ring's song acts as actions.gd answers them (its act_start song branch).
class Ring:
	extends RefCounted
	var together = null
	var mesh = null

	func act(id: String, args: Dictionary) -> Dictionary:
		match id:
			"act_start":
				var act_args: Dictionary = args.get("args", {})
				var peer: String = String(act_args.get("peer", ""))
				if bool(act_args.get("held", false)):
					return together.start("song", {"peer": peer})
				if bool(act_args.get("pending", false)) and (peer == "" or not mesh.is_linked(peer)):
					return together.pick_song_pending()
				return together.pick_song(peer)
			"act_join": return together.join(String(args.get("by", "")))
		return {"ok": false, "reason": "unknown act"}


var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var path: String = "user://proof_song.wav"
	var wav: PackedByteArray = _wav()
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(wav)
	f.close()
	var air = Pair.Air.new()
	var dir: String = Keys.isolate("song_linked")
	var phones: Array = []
	for i in range(2):
		var mesh = Pair.Wire.new()
		mesh.key = Keys.key(i + 2)
		mesh.air = air
		mesh.now = 100000
		var host = Pair.Host.new()
		host.dir = dir.path_join("songs_%d" % i)
		var hold = Together.new(mesh, dir.path_join("p%d.allies.json" % i), host)
		var player = Pair.Player.new()
		hold.player = player
		hold.fallback_ms = 600000
		hold.cue_wait_ms = 600000
		hold.song_lead_ms = 4500
		hold.lag_ns = func() -> Variant: return 100000000
		var ring := Ring.new()
		ring.together = hold
		ring.mesh = mesh
		var model = ScreenModel.new()
		model.ring = ring
		model.state = 6
		hold.tick(mesh.now)
		mesh.id = hold.session.my_id()
		air.by_id[mesh.id] = mesh
		phones.append({"mesh": mesh, "host": host, "hold": hold, "player": player, "model": model})
	var a: Dictionary = phones[0]
	var b: Dictionary = phones[1]
	# (b200, b199 Fold: the received song never played) the joiner holds songs of its own too:
	# its own scan must not take the received track away
	DirAccess.make_dir_recursive_absolute(String(b.host.dir))
	var own_b: PackedByteArray = _wav()
	own_b[100] = 7
	var fb := FileAccess.open(String(b.host.dir).path_join("its_own.wav"), FileAccess.WRITE)
	fb.store_buffer(own_b)
	fb.close()
	for phone: Dictionary in phones:
		var other: Dictionary = b if phone == a else a
		phone.mesh.who = [a.mesh.id, b.mesh.id]
		phone.mesh.peers[other.mesh.id] = true
		_update_model(phone, other)
	# the door with the Fold linked and not selected: the normal flow, with the Fold
	# (share refactor) no Hexy touched: the first linked is chosen for the acts
	check(String(a.model.face_view(6).get("selected_peer", "")) == String(b.mesh.id), "no Hexy touched: the linked one is chosen")
	# (b200, b199 A22: the chat's song chip played solo with the Fold linked) the song chip
	# carries the linked Hexy and this phone's own song, no picker
	var chip: Array = a.model.chips_now().filter(func(c: Dictionary) -> bool: return String(c.key) == "act_start:song")
	check(chip.size() == 1 and String((chip[0].args as Dictionary).get("args", {}).get("peer", "")) == String(b.mesh.id)
		and bool((chip[0].args as Dictionary).get("args", {}).get("held", false)), "the song chip names the linked Hexy %s" % str(chip))
	a.model.act("act_start", chip[0].args if chip.size() == 1 else {"kind": "song", "args": {"peer": String(b.mesh.id), "held": true}})
	var cur: Dictionary = a.hold.session.current(100000)
	check(String(cur.get("kind", "")) == "song", "the song starts at once with the linked Hexy")
	check(a.hold.pending_song == "", "nothing waits: a Hexy is linked")
	air.flush()
	b.hold.tick(100000)
	_update_model(b, a)
	b.model.face_tap({"do": "join_offer"}, 100000)
	air.flush()
	var t: int = 100100
	var track: String = String(a.hold.song_seam().get("track", ""))
	while (a.hold._song_at == null or b.hold._song_at == null or not b.hold.pool.ready(track)) and t < 160000:
		_step(phones, air, t)
		t += 100
	check(b.hold.pool.ready(track), "the joiner holds the whole track (its bytes arrived)")
	b.hold.song_seam()
	b.hold.song_seam()
	check(b.hold._held.get(track) is Dictionary and b.hold.pool.ready(track),
		"the joiner's own song scan keeps the received track (b199 Fold played nothing)")
	check(air.sent.filter(func(row: Dictionary) -> bool: return row.msg.m == "track_chunk" and row.to == b.mesh.id).size()
		>= Together.TrackPoolScript.chunk_count_for(wav.size(), int(a.hold.pool.chunk_bytes)), "every piece went to the joiner")
	check(b.hold._song_ready.has(b.mesh.id) and not b.hold._song_fallback, "the joiner plays the file, not Hexy's tune")
	var at: int = int(a.hold._song_at) if a.hold._song_at != null else t
	_step(phones, air, at - 150)
	_step(phones, air, at)
	_step(phones, air, at + 100)
	check(a.player.playing() and a.player.starts.size() >= 1, "the picker plays its own file")
	check(b.player.playing() and b.player.starts.size() >= 1, "the joiner plays the received bytes")
	var sent_name: String = String(a.hold.song_seam().get("name", ""))
	check(sent_name != "" and String(b.hold._held.get(track, {}).get("name", "")) == sent_name,
		"the joiner plays the sent song by its name (%s, %s)" % [sent_name, String(b.hold._held.get(track, {}).get("name", ""))])
	# (b203, b202 A22: "song · not played: hush" after a song both phones played) the player
	# stops early (another sound, the track's own end a frame before the deck's), the deck
	# resumes it, and the result still counts the seconds played
	var end_at: int = int(a.hold.deck.end_at()) if a.hold.deck != null else at + 500
	var tt: int = at + 200
	while tt < end_at - 40:
		_step(phones, air, tt)
		tt += 50
	a.player.on = false
	while tt < at + 20000 and not a.hold._lines.any(func(l: Dictionary) -> bool: return String(l.text).begins_with("song · ")):
		_step(phones, air, tt)
		tt += 20
	var res_lines: Array = a.hold._lines.filter(func(l: Dictionary) -> bool: return String(l.text).begins_with("song · ")).map(func(l: Dictionary) -> String: return String(l.text))
	check(not res_lines.is_empty() and not String(res_lines[0]).contains("not played"),
		"the song's result counts the seconds played across a resume %s" % str(res_lines))
	for phone: Dictionary in phones:
		_update_model(phone, b if phone == a else a)
		var lines: Array = phone.hold._lines.map(func(l: Dictionary) -> String: return String(l.text))
		var said: Array = phone.model._said.map(func(r: Dictionary) -> String: return String(r.get("text", "")))
		check(not lines.has(Together.SONG_READY) and not said.any(func(s: String) -> bool: return s.contains("song ready")),
			"no waiting line on either phone")
	# the same file picked again: no "(2)" copy
	var store := SongStore.new(String(a.host.dir))
	var again: Dictionary = store.import_path(path, "proof_song.wav")
	var names: PackedStringArray = DirAccess.get_files_at(String(a.host.dir))
	check(String(again.get("name", "")) == "proof_song.wav" and not Array(names).any(func(n: String) -> bool: return n.contains("(2)")),
		"the same song picked again is the file already there %s" % str(names))
	for phone: Dictionary in phones:
		phone.hold.close()
	DirAccess.remove_absolute(path)
	quit(1 if failed else 0)


func _step(phones: Array, air, t: int) -> void:
	for phone: Dictionary in phones:
		phone.mesh.now = t
	air.flush(64)
	for phone: Dictionary in phones:
		phone.hold.tick(t)
	air.flush(64)


func _update_model(phone: Dictionary, other: Dictionary) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"mesh": {"state": "on", "why": null, "allow": false},
		"peers": [{"id": other.mesh.id, "name": "Fold", "band": "here", "wedge": null, "hops": 1,
			"direct": true, "linked": true, "via": "", "skills": []}],
		"room_time": phone.mesh.room_time(), "together": phone.hold.tick(int(phone.mesh.now)),
		"together_seams": phone.hold.seams()}, true)
	phone.model.update(tk, int(phone.mesh.now))


## A short real WAV (0.5 s of a tone, 8 kHz, 8-bit).
func _wav() -> PackedByteArray:
	var data := PackedByteArray()
	for i in range(4000):
		data.append(128 + int(60.0 * sin(TAU * 440.0 * float(i) / 8000.0)))
	var out := PackedByteArray()
	out.append_array("RIFF".to_ascii_buffer())
	out.append_array(_le(36 + data.size(), 4))
	out.append_array("WAVEfmt ".to_ascii_buffer())
	out.append_array(_le(16, 4) + _le(1, 2) + _le(1, 2) + _le(8000, 4) + _le(8000, 4) + _le(1, 2) + _le(8, 2))
	out.append_array("data".to_ascii_buffer())
	out.append_array(_le(data.size(), 4))
	out.append_array(data)
	return out


static func _le(v: int, n: int) -> PackedByteArray:
	var b := PackedByteArray()
	for i in range(n):
		b.append((v >> (8 * i)) & 0xFF)
	return b
