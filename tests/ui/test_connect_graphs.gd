extends SceneTree
## OWN TEST (gd6 connect, owner 2026-11-17: Connect = GRAPHS). Headless:
##   triangle  you / friend / hour as Hamming distances on Q6 from synthetic figures; a missing
##             figure leaves its node hollow and its edges null (dashed), no number invented
##   goal      set only when a source exists: GPS (both fixes far enough apart), else the ear
##             array; none with neither, and none from a peer's compass
##   ear       a bearing from synthetic chirp arrival times (three ears place the source; two
##             ears only at endfire; one ear refuses)
##   dials     no dials drawn on Connect (face view and the face's items); the band holds none
##   chips     Connect offers only the chips of a link (no learn, cast, settings)
##   proof     the connect_ proof lines carry heading, bump, goal, peers and the triangle

const Connect = preload("res://scripts/integration/model/connect.gd")
const Goal = preload("res://scripts/logic/mesh/goal_bearing.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")
const Drive = preload("res://scripts/creature/drive.gd")
const Kit = preload("res://ui/kit.gd")
const SPEED: float = 343.0

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	_triangle()
	_ear()
	_goal()
	_view_and_face()
	quit(1 if failed else 0)


func _triangle() -> void:
	# you 0b000111, friend 0b000000, hour 0b111111: 3, 6 and 3 lines apart
	var t: Dictionary = Connect.triangle_of(7, 0, 63)
	check(t.you_friend == 3 and t.you_hour == 3 and t.friend_hour == 6, "triangle from synthetic figures: 3 / 3 / 6 lines apart")
	var same: Dictionary = Connect.triangle_of(21, 21, 42)
	check(same.you_friend == 0 and same.you_hour == 6 and same.friend_hour == 6, "one figure is 0 apart; its complement 6")
	var miss: Dictionary = Connect.triangle_of(7, null, 63)
	check(miss.friend == null and miss.you_friend == null and miss.friend_hour == null and miss.you_hour == 3,
		"no friend figure: its node hollow (null), its edges null, the you-hour edge still read")
	var agreed: Dictionary = Connect.triangle_of(7, null, null, 2)
	check(agreed.you_friend == 2 and agreed.hour == null and agreed.you_hour == null,
		"the match's agreed distance is the you-friend edge without the friend's figure; no hour, no hour edges")
	var bad: Dictionary = Connect.triangle_of(64, -1, "x", 9)
	check(bad.you == null and bad.friend == null and bad.hour == null and bad.you_friend == null, "out-of-range values are no figures and no number")
	# the triangle inequality holds on Q6 for every edge drawn
	var ok: bool = true
	for a in [0, 7, 21, 42, 63]:
		for b in [1, 5, 33]:
			for c in [0, 12, 63]:
				var tt: Dictionary = Connect.triangle_of(a, b, c)
				ok = ok and int(tt.you_friend) <= int(tt.you_hour) + int(tt.friend_hour)
	check(ok, "the three edges are a metric triangle (Hamming geodesics on Q6)")


func _arrivals(ears: Dictionary, src: Vector2) -> Dictionary:
	var arr: Dictionary = {}
	var sig: Dictionary = {}
	for id: String in ears:
		arr[id] = ((ears[id] as Vector2).distance_to(src)) / SPEED
		sig[id] = 0.00001
	return {"arrivals": arr, "sigmas": sig}


func _ear() -> void:
	# three ears out of line, the source north-east of me (x east, y north)
	var ears: Dictionary = {"me": Vector2.ZERO, "b": Vector2(2.0, 0.0), "c": Vector2(0.0, 2.0)}
	var t: Dictionary = _arrivals(ears, Vector2(5.0, 5.0))
	var b: Variant = Goal.ear_bearing({"self": "me", "ears": ears, "arrivals": t.arrivals, "sigmas": t.sigmas})
	check(b != null and absf(wrapf(float(b) - 45.0, -180.0, 180.0)) < 2.0, "three ears place a chirp north-east: bearing 45 (%s)" % str(b))
	# four ears: least squares, one place wherever the source is
	var four: Dictionary = {"me": Vector2.ZERO, "b": Vector2(2.0, 0.0), "c": Vector2(0.0, 2.0), "d": Vector2(2.0, 2.0)}
	var t2: Dictionary = _arrivals(four, Vector2(-3.0, -6.0))
	var b2: Variant = Goal.ear_bearing({"self": "me", "ears": four, "arrivals": t2.arrivals, "sigmas": t2.sigmas})
	var want: float = fposmod(rad_to_deg(atan2(-3.0, -6.0)), 360.0)
	check(b2 != null and absf(wrapf(float(b2) - want, -180.0, 180.0)) < 2.0, "a chirp south-south-west: bearing %.0f (%s)" % [want, str(b2)])
	# two ears: endfire is one direction, broadside is two mirrored ones (refused)
	var pair: Dictionary = {"me": Vector2.ZERO, "b": Vector2(1.0, 0.0)}
	var te: Dictionary = _arrivals(pair, Vector2(10.0, 0.0))
	var be: Variant = Goal.ear_bearing({"self": "me", "ears": pair, "arrivals": te.arrivals, "sigmas": te.sigmas})
	check(be != null and absf(wrapf(float(be) - 90.0, -180.0, 180.0)) < 3.0, "two ears at endfire: the source east, bearing 90 (%s)" % str(be))
	var tb: Dictionary = _arrivals(pair, Vector2(0.5, 10.0))
	check(Goal.ear_bearing({"self": "me", "ears": pair, "arrivals": tb.arrivals, "sigmas": tb.sigmas}) == null,
		"two ears broadside: two mirrored bearings, no direction")
	# one ear (the meeting chirp on two phones today): refused
	check(Goal.ear_bearing({"self": "me", "ears": {"me": Vector2.ZERO}, "arrivals": {"me": 0.01}, "sigmas": {"me": 0.0}}) == null,
		"one ear: no bearing")
	check(Goal.ear_bearing(null) == null and Goal.ear_bearing({}) == null, "no ear data: no bearing")


func _goal() -> void:
	var mine: Dictionary = {"lat": 10.0, "lon": 20.0, "acc": 5.0}
	var north: Dictionary = {"lat": 10.001, "lon": 20.0, "acc": 5.0}
	var touching: Dictionary = {"lat": 10.00001, "lon": 20.0, "acc": 5.0}
	var peer: Dictionary = {"id": "bbbbbbbbbb", "direct": true, "linked": true, "geo": north, "facing": {"deg": 200.0, "accuracy_level": 3}}
	var g: Dictionary = Goal.goal({"geo": mine, "peers": [peer]})
	check(g.src == "gps" and absf(float(g.deg)) < 1.0 and float(g.m) > 100.0, "outdoors: two fixes 111 m apart give the goal north from GPS (%s)" % str(g))
	var close: Dictionary = peer.duplicate()
	close["geo"] = touching
	var g2: Dictionary = Goal.goal({"geo": mine, "peers": [close]})
	check(g2.deg == null and g2.src == "none" and g2.id == "bbbbbbbbbb", "fixes inside each other's accuracy: no goal (the peer's compass is not a direction)")
	var nogeo: Dictionary = peer.duplicate()
	nogeo["geo"] = null
	check(Goal.goal({"geo": null, "peers": [nogeo], "together": {"ranges": {"bbbbbbbbbb": {"m": 2.0}}}}).deg == null,
		"indoors with a chirp distance but no ear placed: no goal")
	var ears: Dictionary = {"me": Vector2.ZERO, "x": Vector2(2.0, 0.0), "y": Vector2(0.0, 2.0), "z": Vector2(2.0, 2.0)}
	var t: Dictionary = _arrivals(ears, Vector2(0.0, -4.0))
	var g3: Dictionary = Goal.goal({"peers": [nogeo], "together": {"ears": {"bbbbbbbbbb": {"self": "me", "ears": ears, "arrivals": t.arrivals, "sigmas": t.sigmas}}}})
	check(g3.src == "ear" and absf(wrapf(float(g3.deg) - 180.0, -180.0, 180.0)) < 2.0, "indoors: the ear array places the friend's chirp south (%s)" % str(g3))
	var unlinked: Dictionary = peer.duplicate()
	unlinked["linked"] = false
	check(Goal.goal({"geo": mine, "peers": [unlinked]}).id == "" and Goal.goal({}).deg == null, "no linked Hexy: no friend, no goal")
	# the creature leans only by a measured goal's steering
	check(Drive.near_lean({"goal": {"id": "b", "deg": null, "src": "none"}}).is_empty() and Drive.near_lean({}).is_empty(),
		"no goal: the creature does not lean")
	var lean: Dictionary = Drive.near_lean({"goal": {"id": "b", "deg": 90.0, "src": "gps", "m": 1.0, "err_deg": 30.0, "steer": 0.5}})
	check(absf(float(lean.bearing) - 30.0) < 1e-6 and absf(float(lean.scale) - 0.5) < 1e-6, "a goal: the creature turns by the brain's steering error, more when closer")


func _model(extra: Dictionary) -> Object:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge(extra, true)
	m.update(tk, 5000)
	m.state = 5
	return m


func _view_and_face() -> void:
	var friend: Dictionary = {"id": "bbbbbbbbbb", "name": "", "band": "here", "hops": 1, "wedge": -1, "direct": true, "linked": true,
		"last_seen_ms": 5000, "hexagram": 6, "geo": null, "facing": {}}
	var m = _model({"mesh": {"state": "on"}, "peers": [friend], "nodes": [{"id": "aaaaaaaaaa", "me": true}], "X": 7,
		"radar": [0.05, 0.1, 0.8, 0.3, 0.05, 0.01, 0.01, 0.02], "radar_facing": {"deg": 90.0, "accuracy_level": 3},
		"dial_figures": {"me": 7, "world": 63, "hexy": 7},
		"match": {"bbbbbbbbbb": {"result": {"sun_figure_distance": 2, "sun_line_distance": 1}}},
		"goal": {"id": "bbbbbbbbbb", "deg": 180.0, "src": "gps", "m": 3.0, "steer": -0.7, "err_deg": 90.0},
		"together": {"phase": "idle", "roster": [], "ranges": {"bbbbbbbbbb": {"m": 3.0, "err_m": 0.2}}}})
	var v: Dictionary = m.face_view(5)
	check(not v.has("dials") and v.get("sweep") == null and not v.has("needle"), "Connect's view holds no dials and no sweep")
	check(v.bump_cell == 2 and absf(float(v.bump[2]) - 1.0) < 1e-6, "the rim's bump is the brain's compass cells: brightest cell 2")
	check(v.goal.deg == 180.0 and v.goal.src == "gps", "the goal is the ring's measured one")
	check(v.triangle.you_friend == 2 and v.triangle.you_hour == 3 and v.triangle.friend_hour == null and v.triangle.friend == null,
		"triangle: you-friend from the match (2), you-hour 3, friend-hour unknown")
	# 7 ^ 6 = 1: the lowest changing line is line 0, teach_movement (a reading: no one-tap start)
	check(v.together_rule.line == 0 and v.together_rule.activity == "teach_movement" and v.together_rule.start == "",
		"do together: the lowest changing line of a XOR b (line 1, a reading)")
	var lines: PackedStringArray = Connect.proof_lines(v)
	check(lines.size() == 3 and lines[0] == "connect_radar heading=90 bump=2 goal=180 goal_src=gps steer=-0.70"
		and lines[1] == "connect_peers peers=bbbbbbbb:3.0:?" and lines[2] == "connect_triangle you-friend=2 you-hour=3 friend-hour=? together=teach_movement",
		"proof lines: %s" % " | ".join(lines))
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.show_view(v, 1.0)
	var texts: Array = face.items.filter(func(it): return String(it.type) == "text").map(func(it): return String(it.text))
	check(texts.all(func(t): return t.is_valid_int() or t.ends_with(" m")), "only numbers on Connect: %s" % str(texts))
	check(face.items.filter(func(it): return String(it.type) == "line" and absf(float(it.get("dash", 0.0))) > 0.0).size() == 1,
		"one dashed edge (friend-hour): the friend's figure is not shared, the match's number is")
	var gold: Array = face.items.filter(func(it): return String(it.type) == "poly" and it.fill == Kit.GOLD)
	var c: Vector2 = face.size / 2.0
	check(gold.size() == 1 and (gold[0].pts as PackedVector2Array)[0].x > c.x + 100.0,
		"the goal on the rim: south (180) with my compass east (90) sits on the screen's right")
	check(face.hits.all(func(h): return String(h.action.get("do", "")) != "together_rule"), "a reading-only activity is no handle")
	face.free()
	# the short rhythm starts by its one tap
	var m2 = _model({"mesh": {"state": "on"}, "peers": [friend.merged({"hexagram": 3}, true)], "nodes": [{"id": "aaaaaaaaaa", "me": true}], "X": 7})
	var v2: Dictionary = m2.face_view(5)
	check(v2.together_rule.activity == "short_rhythm" and v2.together_rule.start == "rhythm", "7 ^ 3 = 4: line 3, the short rhythm, startable")
	var f2 = FaceScript.new()
	f2.size = Vector2(400, 400)
	f2.show_view(v2, 1.0)
	check(f2.hits.any(func(h): return String(h.action.get("do", "")) == "together_rule"), "the startable activity is one handle")
	check(v2.goal.deg == null and v2.goal.src == "none", "no goal in the tick: none, nothing pretends")
	check(f2.items.filter(func(it): return String(it.type) == "poly" and it.fill == Kit.GOLD).is_empty(), "no goal: no arrow")
	f2.free()
	# chips: Connect offers no learn / cast / settings
	var m3 = _model({"permissions": {"camera": "denied"}, "X": 5})
	var keys: Array = []
	for b: Dictionary in m3.chat_view(5000).bubbles:
		for ch: Dictionary in b.chips:
			keys.append(String(ch.id))
	check(not keys.any(func(k): return k.contains("open_settings") or k.contains("cast") or k.contains("learn")), "Connect offers no settings / cast / learn chips: %s" % str(keys))
	check(m3.chips_now().any(func(c): return String(c.key) == "open_settings"), "the settings act still exists: it waits for another face")
