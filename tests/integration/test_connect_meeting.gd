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
const OrigRadar = preload("res://scripts/integration/radar/radar.gd")
const CalciumRadar = preload("res://scripts/integration/radar/fly_calcium_radar_original.gd")
const Face = preload("res://ui/faces/face_connect.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Presence = preload("res://scripts/logic/mesh/presence.gd")
var failed: bool = false


static func peer(band: String, extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": "fold", "name": "Fold", "hops": 1, "band": band, "direct": true, "linked": true, "wedge": -1}
	p.merge(extra, true)
	return p


func _tick(m: Object, peers: Array, at: int, extra: Dictionary = {}) -> void:
	var tk: Dictionary = Fakes.nothing()
	# Each supplied band stands for an advert heard on this model's clock.
	for p: Dictionary in peers:
		var age: int = Presence.HERE_MS + 1 if p.band == "near" else (Presence.NEAR_MS + 1 if p.band == "away" else 0)
		p["last_seen_ms"] = at - age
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
	# 3: the meeting cannot open another face's honeycomb.
	var m3 = Model.new()
	var fb := Fakes.FakeBackend.new()
	m3.ring = fb
	_tick(m3, [peer("here")], 1000)
	check(not m3.face_view(5).meeting.has("doors"), "meeting holds no Live doors")
	for door in ["chat", "audio", "vision"]:
		m3.face_tap({"do": "meet_door", "door": door, "id": "fold"}, 2000)
	check(fb.calls.is_empty() and m3.state == 1, "retired meeting doors do nothing")
	# 4: placement and glyph.
	# (port batch 1) the geometry is ix64-hexy's own radar (scripts/social/radar.gd plot_all): a
	# peer whose fix and ours are placeable sits at its real bearing; without fixes it waits on
	# its proximity class's "direction unknown" ring (hops 1 room, else far).
	var mine_fix: Dictionary = {"lat": 52.5200, "lon": 13.4050, "acc": 12.0}
	var shown: Array[Dictionary] = Connect.marks([peer("here", {"geo": {"lat": 52.5200, "lon": 13.4198, "acc": 12.0}}), peer("here", {"id": "a22", "hops": 2})])
	var geo: Dictionary = Connect.radar_geometry(shown, mine_fix, 0.0)
	var gb: Dictionary = geo["marks"]["fold"]
	var gr: Dictionary = geo["marks"]["a22"]
	check(gb["by"] == "bearing" and absf(float(gb["angle"]) - 90.0) < 1.0,
		"a peer 1 km east is placed at its bearing, 90 (%s)" % str(gb))
	check(gr["by"] == "ring" and is_equal_approx(float(gr["frac"]), maxf(OrigRadar.unknown_radius(OrigRadar.CLS_FAR, Connect.RADAR_R_PX), OrigRadar.min_peer_radius()) / Connect.RADAR_R_PX),
		"no fix, two hops: on the far ring")
	var want_rings: Array = []
	for d in OrigRadar.RING_M:
		want_rings.append(OrigRadar.log_radius(d, Connect.RADAR_R_PX) / Connect.RADAR_R_PX)
	check(geo["rings"] == want_rings, "the rings are the original's (10 m / 100 m / 1 km)")
	var m4 = Model.new()
	_tick(m4, [peer("here", {"linked": false, "bearing": 90.0})], 1000, {"peer_histories": {"count": 1, "peers": [{"hexy": "fold", "t": 1, "figure": 5}]}})
	var f = Face.new()
	root.add_child(f)
	f.size = Vector2(360, 360)
	f.show_view(m4.face_view(5), 1.0)
	var R: float = 180.0
	var p: Vector2 = f.blip_at(m4.face_view(5), m4.face_view(5)["marks"][0])
	# (gd6 connect, owner 2026-11-17) no measured bearing: the blip keeps its slot on the unknown ring
	var mt: Dictionary = m4.face_view(5)["metric"]["marks"]["fold"]
	var ma: float = deg_to_rad(float(mt["angle"]) - 90.0)
	var exp: Vector2 = Vector2(180, 180) + Vector2(cos(ma), sin(ma)) * R * float(m4.face_view(5)["metric"]["unknown_frac"])
	check(String(mt["by"]) == "slot" and p.distance_to(exp) < 0.5, "an unmeasured blip sits at its slot on the unknown ring (%s vs %s)" % [p, exp])
	# (874d81c, owner 2026-11-17) one mark per Hexy: no figure glyph beside it
	var dots: Array = f.items.filter(func(it): return it.type == "circle" and it.c.distance_to(p) > 5.0 and it.c.distance_to(p) < 20.0)
	check(dots.is_empty(), "one mark per Hexy: no six-dot glyph beside the blip")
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
	check(clear and f5.items.all(func(it): return it.type != "text" or String(it.text) in ["1 m", "3 m", "10 m"]), "meeting adds no words or doors (only the rings' 1 / 3 / 10 m)")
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
