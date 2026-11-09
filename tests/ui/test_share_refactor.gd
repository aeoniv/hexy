extends SceneTree
## OWN TEST (share refactor, owner 2026-11-09: center = "Other phones as named dots",
## controls = "Start / Stop", feedback = "Progress bar"). 06 SHARE, headless:
##   dots       each Hexy linked directly is a dot named under it (hexy-xxxx); no board ring and no
##              unnamed dot on Share; the chosen dot is filled, the others hollow; a tap chooses
##   choose     one rule for the four doors: no Hexy touched -> the first linked is chosen
##   start/stop each act one button: start, stop while it runs; stop sends the act's end
##   bars       each act's bar reads the tick's own values (song transfer then play, rhythm beat
##              N of M, shot countdown, pay step)

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const FaceScript = preload("res://ui/faces/face_share.gd")
const Kit = preload("res://ui/kit.gd")

var failed: bool = false


## (port batch 2) the original lanes' shell, as Share reaches it (ring.mesh.net_shell).
class FakeShell:
	extends RefCounted
	var pressed: Array = []

	func press(handle: String) -> void:
		pressed.append(handle)


class FakeMesh:
	extends RefCounted
	var net_shell: FakeShell = FakeShell.new()


class Rec:
	extends RefCounted
	var calls: Array = []
	var mesh: FakeMesh = FakeMesh.new()

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": true, "reason": ""}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _peer(id: String) -> Dictionary:
	return {"id": id, "name": "hexy-" + id, "ring": "here", "band": "here", "bearing": null, "wedge": 0, "hexagram": null, "d": null,
		"linked": true, "hops": 1, "direct": true, "via": "", "skills": [], "near_s": 12.0}


func _model(together: Variant, rec: Object) -> Object:
	var m = ScreenModel.new()
	m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge({"peers": [_peer("b998aa"), _peer("65d8bb")], "records": [{"name": "wave"}], "events": [],
		"wallet": {"balance": 3, "entries": [], "holds": {"skills": 1, "coins": 3, "history_hours": 0}}, "exchange": null,
		"X": 5, "together": together,
		"together_seams": {"song": {"ready": true}, "shot": {"ready": true}},
		# (port batch 2) the original lanes' readings (net_shell.view())
		"net": {"song": {"current": "eight_steps_of_qi.mp3", "peer": "b998aa", "deck_busy": false, "offset_ms": 12.5},
			"shot": {"state": "joined", "armed": false, "recording": false, "haul": {}},
			"look": {"available": false, "looking": false, "consented": true, "note": ""},
			"live": {"sending": false}, "takes": [{"path": "user://hexcam/t1.mp4", "name": "t1", "t": 1}]}}, true)
	m.update(tk, 0)
	m.state = 6
	m.turn_steps = []
	m.turn_until_ms = 0
	return m


func _initialize() -> void:
	var idle: Dictionary = {"phase": "idle", "kind": null, "lines": []}
	var rec := Rec.new()
	var m = _model(idle, rec)
	var v: Dictionary = m.face_view(6)
	check(String(v.selected_peer) == "b998aa", "no Hexy touched: the first linked is chosen (%s)" % String(v.selected_peer))
	var doors: Dictionary = {}
	for d: Dictionary in v.activity_doors:
		doors[String(d.name)] = String(d.why)
	check(doors.get("rhythm") == "" and doors.get("song") == "" and doors.get("shot") == "", "the doors light with the chosen Hexy %s" % str(doors))
	# (port batch 2) the honeycomb's six cells: pay, rhythm, song, shot, look, live
	check(doors.keys() == ["pay", "rhythm", "song", "shot", "look", "live"] and doors.get("look") == "" and doors.get("live") == "",
		"six cells: pay, rhythm, song, shot, look, live %s" % str(doors.keys()))
	# the face: named dots, chosen filled
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.u = 1.0
	face.view = v
	face.build(v)
	var names: Array = []
	var filled: int = 0
	var hollow: int = 0
	for it: Dictionary in face.items:
		if String(it.get("type", "")) == "text" and String(it.get("text", "")).begins_with("hexy-"):
			names.append(String(it.get("text", "")))
		if String(it.get("type", "")) == "circle" and absf(float(it.get("r", 0.0)) - 5.0 * face._uu()) < 0.01:
			if bool(it.get("filled", false)):
				filled += 1
			else:
				hollow += 1
	check(names.has("hexy-b998") and names.has("hexy-65d8"), "each Hexy is a dot named under it %s" % str(names))
	check(filled == 1 and hollow == 1, "the chosen dot is filled, the other hollow (%d, %d)" % [filled, hollow])
	var tick_marks: int = face.items.filter(func(it: Dictionary) -> bool: return String(it.get("type", "")) == "line" and Color(it.get("color", Color.BLACK)) == Kit.GOLD).size()
	check(tick_marks < 8, "no board ring on Share (gold ticks %d)" % tick_marks)
	# a tap chooses the other
	m.face_tap({"do": "to", "id": "65d8bb", "name": "hexy-65d8bb", "linked": true}, 10)
	check(String(m.face_view(6).selected_peer) == "65d8bb", "a tap on a dot chooses it")
	# (port batch 2) the song cell opens the original bar's song controls; a handle presses the
	# original seam (share / sync / beat / calibrate) through the shell, never the port's act
	m.face_tap({"do": "activity_door", "act": "song"}, 20)
	var vs: Dictionary = m.face_view(6)
	var hs: Array = (vs.net_handles as Array).map(func(h: Array) -> String: return String(h[0]))
	check(String(vs.net_ring) == "song" and hs == ["song_share", "song_sync", "song_beat", "song_calibrate", "song_pause", "song_resume"],
		"song: the cell opens share, sync, beat, calibrate, pause, resume %s" % str(hs))
	check(rec.calls.filter(func(c: Array) -> bool: return String(c[0]) == "act_start").is_empty(), "song: the port's act_start is not called")
	for h: String in ["song_share", "song_sync", "song_beat"]:
		m.face_tap({"do": "net_press", "handle": h}, 21)
	check(rec.mesh.net_shell.pressed == ["song_share", "song_sync", "song_beat"], "song: each handle presses its original seam %s" % str(rec.mesh.net_shell.pressed))
	m.face_tap({"do": "activity_door", "act": "shot"}, 22)
	var hs2: Array = (m.face_view(6).net_handles as Array).map(func(h: Array) -> String: return String(h[0]))
	check(hs2 == ["shot_join", "shot_arm", "shot_cut", "gallery"], "shot: the cell opens join, arm, cut, gallery %s" % str(hs2))
	m.face_tap({"do": "gallery"}, 23)
	check(bool(m.face_view(6).gallery_open) and (m.face_view(6).gallery as Array).size() == 1, "shot: the gallery opens with the takes on this phone")
	m.face_tap({"do": "activity_door", "act": "look"}, 24)
	m.face_tap({"do": "activity_door", "act": "live"}, 25)
	check(rec.mesh.net_shell.pressed.slice(-2) == ["look", "live"], "look and live: one tap each, to the original seam %s" % str(rec.mesh.net_shell.pressed))
	# running rhythm: stop, and the bar reads beat N of M
	var running: Dictionary = {"phase": "running", "kind": "rhythm", "by": "me", "count": null, "lines": [],
		"at": 100000, "end_at": 140000, "room_now": 110500, "period_ms": 1000, "t0": 97000}
	var rec2 := Rec.new()
	var m2 = _model(running, rec2)
	var acts: Dictionary = {}
	for a: Dictionary in m2.face_view(6).acts:
		acts[String(a.name)] = a
	check(bool(acts.rhythm.running) and String(acts.rhythm.words) == "beat 11 of 40" and absf(float(acts.rhythm.frac) - 11.0 / 40.0) < 1e-6,
		"rhythm: start reads stop, the bar reads beat 11 of 40 (%s)" % str(acts.rhythm))
	m2.face_tap({"do": "activity_door", "act": "rhythm"}, 30)
	check(rec2.calls.any(func(c: Array) -> bool: return String(c[0]) == "act_stop"), "stop sends the act's end %s" % str(rec2.calls))
	# shot countdown, song transfer then play
	var shot: Dictionary = {"phase": "counting", "kind": "shot", "by": "me", "count": 2, "lines": [], "at": 100000, "end_at": 102500,
		"room_now": 98500, "t0": 95000}
	var a3: Dictionary = {}
	for a: Dictionary in _model(shot, Rec.new()).face_view(6).acts:
		a3[String(a.name)] = a
	# (port batch 2) the shot cell reads the original rig (cam_session.state), not the retired port shot
	check(String(a3.shot.words) == "joined" and a3.shot.frac == null, "shot: the bar reads the rig's own state (%s)" % str(a3.shot))
	var song: Dictionary = {"phase": "counting", "kind": "song", "by": "me", "count": 5, "lines": [], "song_step": "sending song 40%",
		"song_sent": 0.4, "song_progress": 0.0, "song_play": null}
	var a4: Dictionary = {}
	for a: Dictionary in _model(song, Rec.new()).face_view(6).acts:
		a4[String(a.name)] = a
	# (port batch 2) the song cell reads the original chirp clock's offset to the aimed peer
	check(String(a4.song.words) == "clock +12.5 ms" and a4.song.frac == null, "song: the bar reads the chirp clock (%s)" % str(a4.song))
	song["song_play"] = 0.25
	song["song_step"] = "playing"
	song["phase"] = "running"
	var a5: Dictionary = {}
	for a: Dictionary in _model(song, Rec.new()).face_view(6).acts:
		a5[String(a.name)] = a
	check(not bool(a5.song.running), "song: running only while the rave deck is busy (%s)" % str(a5.song))
	face.free()
	quit(1 if failed else 0)
