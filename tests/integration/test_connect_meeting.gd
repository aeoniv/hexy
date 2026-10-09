extends SceneTree
## (cl2) CONNECT, BUILD 2, headless:
##   2  the meeting holds while the other phone stays near (its mark on the radar: heard
##      within the mesh's beacon window, Presence.NEAR_MS), not on a 20 s timer; a touch
##      closes it until the Hexy leaves the window and comes back
##   3  a tapped door starts its act: chat opens the chat together with that Hexy; a door
##      with its add-on on opens that add-on's sheet (02's source); a dim door says nothing
##   4  each blip sits at its bearing from the original radar when one exists, else on its
##      ring by hops; its glyph is the 6-dot ring (no star); the doors sit outside the creature
##   5  the meeting writes no line of its own; no Reflect reading follows the person to Connect
const Model = preload("res://scripts/integration/screen_model.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const OrigRadar = preload("res://scripts/integration/radar/fly_calcium_radar_original.gd")
const Face = preload("res://ui/faces/face_connect.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


static func peer(band: String, extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": "fold", "name": "Fold", "hops": 1, "band": band, "direct": true, "linked": true, "wedge": -1}
	p.merge(extra, true)
	return p


func _tick(m: Object, peers: Array, at: int, extra: Dictionary = {}) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk["peers"] = peers
	tk["mesh"] = {"state": "on"}
	tk.merge(extra, true)
	m.update(tk, at)


func _initialize() -> void:
	# 2: the meeting holds while near.
	var m = Model.new()
	_tick(m, [peer("here")], 1000)
	check(m.face_view(5).get("meeting") is Dictionary, "a Hexy near: the meeting")
	for t in [21000, 60000, 300000]:
		_tick(m, [peer("near" if t == 60000 else "here")], t)
		check(m.face_view(5).get("meeting") is Dictionary, "still near at %d s: the meeting holds" % (t / 1000))
	_tick(m, [peer("away")], 310000)
	check(not (m.face_view(5).get("meeting") is Dictionary), "out of the beacon window: the meeting ends")
	_tick(m, [peer("here")], 320000)
	check(m.face_view(5).get("meeting") is Dictionary, "back in range: they meet again")
	m.face_tap({"do": "peer", "id": "fold", "name": "Fold"}, 321000)
	m.face_tap({"do": "peer_close"}, 322000)
	_tick(m, [peer("here")], 330000)
	check(not (m.face_view(5).get("meeting") is Dictionary), "a touch closes it while the Hexy stays near")
	# (cl2, gate) the meeting is logged: one line when it starts, one when it ends.
	var ml = Model.new()
	_tick(ml, [peer("here")], 1000)
	ml.face_view(5)
	check(String(ml.get_meta("meeting_logged", "")) == "fold", "the meeting's start is logged (hexy meeting: fold)")
	check(ml.stream_view().any(func(d): return String(d.get("text", "")).begins_with("Fold")) or ml.logged.any(func(t): return String(t).begins_with("Fold")), "(cl2) the meeting's pair cast is said in the chat (named for the peer)")
	_tick(ml, [peer("away")], 60000)
	ml.face_view(5)
	check(String(ml.get_meta("meeting_logged", "x")) == "", "its end is logged (hexy meeting end)")
	# 3: the doors.
	var m3 = Model.new()
	var fb := Fakes.FakeBackend.new()
	m3.ring = fb
	_tick(m3, [peer("here")], 1000, {"voice_available": true, "addons": [{"id": "ear", "source": "sound", "on": true}]})
	var doors: Array = m3.face_view(5)["meeting"]["doors"]
	check(doors.size() == 6 and bool(doors[0]["lit"]) and bool(doors[1]["lit"]) and not bool(doors[2]["lit"]), "chat and audio lit, vision dim")
	m3.face_tap({"do": "meet_door", "door": "chat", "id": "fold"}, 2000)
	var chat_call: Array = fb.calls.filter(func(c): return c[0] == "together_chat")
	check(chat_call.size() == 1 and String(chat_call[0][1].get("peer", "")) == "fold", "chat: the chat together with that Hexy is asked for")
	var calls_before: int = fb.calls.size()
	var line_before: String = String(m3.chat_line(2500)["text"])
	m3.face_tap({"do": "meet_door", "door": "vision", "id": "fold"}, 3000)
	check(fb.calls.size() == calls_before and String(m3.chat_line(3000)["text"]) == line_before and m3.state == 1, "a dim door says nothing and stays")
	m3.face_tap({"do": "meet_door", "door": "audio", "id": "fold"}, 4000)
	m3.turn_until_ms = 0
	check(m3.state == 2 and int(m3.face_view(2)["open_source"]) == Array(Model.SENSE_KEYS).find("sound"), "audio: its add-on's sheet opens on Live")
	# 4: placement and glyph.
	var shown: Array[Dictionary] = Connect.marks([peer("here", {"bearing": 90.0}), peer("here", {"id": "a22", "hops": 2})])
	var geo: Dictionary = Connect.radar_geometry(shown)
	var gb: Dictionary = geo["marks"]["fold"]
	var gr: Dictionary = geo["marks"]["a22"]
	check(gb["by"] == "bearing" and is_equal_approx(float(gb["angle"]), 90.0) and is_equal_approx(float(gb["frac"]), OrigRadar.ring_frac("room")),
		"a bearing of 90 places the blip at 90 on the room ring (%s)" % str(gb))
	check(gr["by"] == "ring" and is_equal_approx(float(gr["frac"]), OrigRadar.ring_frac("far")), "no bearing, two hops: on the far ring")
	check(geo["rings"] == [OrigRadar.ring_frac("touch"), OrigRadar.ring_frac("room"), OrigRadar.ring_frac("far")], "the rings are the original's")
	var m4 = Model.new()
	_tick(m4, [peer("here", {"linked": false, "bearing": 90.0})], 1000, {"peer_histories": {"count": 1, "peers": [{"hexy": "fold", "t": 1, "figure": 5}]}})
	var f = Face.new()
	root.add_child(f)
	f.size = Vector2(360, 360)
	f.show_view(m4.face_view(5), 1.0)
	var R: float = 180.0
	var p: Vector2 = f.blip_at(m4.face_view(5), m4.face_view(5)["marks"][0])
	var exp: Vector2 = Vector2(180, 180) + Vector2(1, 0) * R * 0.9 * OrigRadar.ring_frac("room")
	check(p.distance_to(exp) < 0.5, "the blip is drawn at its bearing (%s vs %s)" % [p, exp])
	var g: Vector2 = p + Vector2((Face.MARK_UNITS + 7.0) * 360.0 / 200.0, 0.0)
	var dots: Array = f.items.filter(func(it): return it.type == "circle" and it.c.distance_to(g) < 9.0 and it.c.distance_to(g) > 5.0)
	var filled: int = dots.filter(func(it): return it.filled).size()
	check(dots.size() == 6 and filled == 2, "its glyph is six dots, the yang lines filled (figure 5: 2)")
	check(f.items.all(func(it): return it.type != "line" or it.a.distance_to(p) > 20.0), "no star: no strut lines at the blip")
	f.free()
	var m5 = Model.new()
	_tick(m5, [peer("here")], 1000)
	var f5 = Face.new()
	root.add_child(f5)
	f5.size = Vector2(360, 360)
	f5.show_view(m5.face_view(5), 1.0)
	var clear: bool = true
	for h: Dictionary in f5.hits:
		if String(h.action.get("do", "")) == "meet_door":
			var r: Rect2 = h.rect
			clear = clear and r.get_center().distance_to(Vector2(180, 180)) - r.size.x / 2.0 >= 0.35 * R - 0.5
	check(clear and f5.items.all(func(it): return it.type != "text"), "the six doors sit outside the creature's 0.35 disc, no words on them")
	f5.free()
	# 5: no line of the meeting's own, no Reflect reading on Connect.
	var m6 = Model.new()
	_tick(m6, [peer("here")], 1000)
	m6.face_view(5)
	check(m6.stream_view().all(func(d): return not String(d.get("text", "")).contains("is here")), "the meeting writes no line of its own")
	m6.go(7, 2000)
	m6.turn_until_ms = 0
	m6.say("Figure 0 becomes figure 8.\n1 lines change.", 2100)
	m6.go(1, 3000)
	m6.turn_until_ms = 0
	check(m6.stream_view().all(func(d): return not String(d.get("text", "")).contains("becomes figure")), "Reflect's reading does not follow to Connect")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
