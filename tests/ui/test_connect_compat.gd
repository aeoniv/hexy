extends SceneTree
## OWN TEST (gd6 connect redo, owner 2026-11-17: no triangle; compatibility "requires sun and
## moon"; one click, Hexy says it in the chat). Headless:
##   moon      Meeus, Astronomical Algorithms 2nd ed., example 47.a: 1992 April 12 0h TD
##             (JD 2448724.5), apparent longitude 133.167 deg; ours within 0.05 deg
##   figure    a birth figure holds the Moon at birth and at the design moment
##   rule      match.gd reads Sun, Earth, Moon x (birth, design) and gives seven relations
##   wire      match_wish sends the Moon when held, keeps the seven names; an older figure without
##             the Moon still matches (Moon rows empty, hollow)
##   view      (owner redo) the cross of incarnation (4 gates) and the two Moons, proof line
##   rows      ui/connect_rows.gd: four gates outside the circle, two Moons + their mark, the handle
##   explain   a click on a row, a ring, the heading ring, the goal, the handle: one chat line

const Moon = preload("res://scripts/logic/q6/moon.gd")
const BF = preload("res://scripts/logic/q6/birth_figure.gd")
const BM = preload("res://scripts/logic/q6/match.gd")
const MW = preload("res://scripts/logic/mesh/match_wish.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const RowsScript = preload("res://ui/connect_rows.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var lon: float = Moon.longitude(2448724.5)
	check(absf(lon - 133.167) < 0.05, "Meeus example 47.a: Moon at JD 2448724.5 = 133.167 deg (ours %.4f)" % lon)
	var a: Dictionary = BF.of_utc(591667200)  # 1988-10-01 00:00 UTC
	var b: Dictionary = BF.of_utc(723081600)  # 1992-12-01 00:00 UTC
	check(a.personality.moon is Dictionary and a.design.moon is Dictionary and int(a.personality.moon.line) >= 1
		and absf(float(a.personality.moon.longitude) - Moon.longitude(float(a.birth_jd))) < 1e-6,
		"a birth figure holds the Moon at birth and at design")
	var r: Dictionary = BM.compare(a, b)
	var rows: Array = r.rows
	var exp_moon: String = BM.line_relation(int(a.personality.moon.line), int(b.personality.moon.line))
	check(rows.size() == 7 and String(rows[2]) == exp_moon and String(rows[0]) == r.lines_compatibility["Personality Life's Work"].compatibility
		and String(rows[6]) == r.profile_compatibility, "the rule gives seven relations, Moon at birth = %s" % exp_moon)
	check(BM.tone("Companionship") == "harmonic" and BM.tone("Adventurous") == "neutral" and BM.tone("Karmic") == "challenging"
		and BM.tone("") == "", "tones: harmonic / neutral / challenging, none for a missing row")
	# the wire: need_of with and without the Moon
	var na: Dictionary = MW.need_of(a)
	check(na.personality.has("moon") and na.design.has("moon") and not na.personality.moon.has("longitude"), "the Moon goes over the match (king wen and line only)")
	var old: Dictionary = a.duplicate(true)
	(old.personality as Dictionary).erase("moon")
	(old.design as Dictionary).erase("moon")
	var no: Dictionary = MW.need_of(old)
	check(not no.is_empty() and not no.personality.has("moon"), "an older figure without the Moon is still whole")
	var r_old: Dictionary = BM.compare(no, MW.need_of(b))
	check(String(r_old.rows[2]) == "" and String(r_old.rows[5]) == "" and String(r_old.rows[0]) != "", "no Moon on one side: the Moon rows are empty")
	var kept: Dictionary = MW._kept_of(BM.compare(na, MW.need_of(b)))
	check(kept.rows is Array and (kept.rows as Array).size() == 7 and kept.size() == 3, "match_wish keeps the seven names beside the two numbers")
	# the view and the proof
	var tk: Dictionary = Fakes.nothing()
	tk.merge({"mesh": {"state": "on"}, "nodes": [{"id": "aaaaaaaaaa", "me": true}],
		"peers": [{"id": "bbbbbbbbbb", "name": "", "band": "here", "hops": 1, "wedge": -1, "direct": true, "linked": true, "last_seen_ms": 5000, "hexagram": 3, "geo": null, "facing": {}}],
		"X": 7, "radar_facing": {"deg": 90.0, "accuracy_level": 3},
		"match": {"bbbbbbbbbb": {"result": {"sun_figure_distance": 2, "sun_line_distance": 1,
			"rows": ["Companionship", "Adventurous", "Karmic", "Romantic", "Passionate", "", "dissonance"], "their_moon": [1, 6]}}},
		"birth": {"cross": {"p_sun": {"bits": 7, "king_wen": 11, "line": 2}, "p_earth": {"bits": 56, "king_wen": 12, "line": 2},
			"d_sun": {"bits": 3, "king_wen": 19, "line": 5}, "d_earth": {"bits": 60, "king_wen": 33, "line": 5}, "moon": {"bits": 0, "king_wen": 2, "line": 1}}, "given": {"date": "1985-03-14"}},
		"goal": {"id": "bbbbbbbbbb", "deg": 45.0, "src": "gps", "m": 3.0, "steer": 0.1},
		"together": {"phase": "idle", "roster": [], "ranges": {"bbbbbbbbbb": {"m": 2.5, "err_m": 0.2}}}}, true)
	var m = ScreenModel.new()
	m.update(tk, 5000)
	m.state = 5
	var v: Dictionary = m.face_view(5)
	var lines: PackedStringArray = Connect.proof_lines(v)
	var want: String = "connect_compat cross=p_sun:11.2,p_earth:12.2,d_sun:19.5,d_earth:33.5 moon=2.1/1.6 rel=Karmic tone=challenging friend=bbbbbbbb together=short_rhythm"
	check(lines.size() == 3 and lines[2] == want, "proof: %s" % lines[2] if lines.size() > 2 else "no proof")
	var rv = RowsScript.new()
	rv.size = Vector2(400, 900)
	rv.disc_c = Vector2(200, 300)
	rv.disc_r = 184.0
	rv.show_view(v, 1.0)
	var does: Array = rv.hits.map(func(h): return String(h.action.get("do", "")))
	check(does.count("gate") == 4 and does.count("moon") == 3 and does.count("together_rule") == 0 and not does.has("compat_row"),
		"four gates, two Moons and their mark, one handle; no compat rows (%s)" % str(does))
	var gates: Array = rv.hits.filter(func(h): return String(h.action.get("do", "")) == "gate")
	check(gates.all(func(h): return (h.rect as Rect2).get_center().distance_to(Vector2(200, 300)) > 184.0), "every gate sits outside the circle")
	var tops: Dictionary = {}
	for h in gates:
		tops[String(h.action.k)] = (h.rect as Rect2).get_center()
	check(gates.all(func(h): return (h.rect as Rect2).position.y > 484.0 and (h.rect as Rect2).end.y <= 900.0 * 0.82), "the cross is below the radar, above the chat")
	check(tops.p_sun.y < tops.p_earth.y and is_equal_approx(tops.p_sun.x, tops.p_earth.x) and tops.d_sun.x < tops.d_earth.x
		and is_equal_approx(tops.d_sun.y, tops.d_earth.y) and is_equal_approx(tops.d_sun.y, (tops.p_sun.y + tops.p_earth.y) / 2.0), "a cross: Sun top, Earth bottom, design Sun left, design Earth right")
	check(gates.all(func(h): return minf((h.rect as Rect2).size.x, (h.rect as Rect2).size.y) >= 60.0), "the gates are big: they fill the lower area")
	var cc: Vector2 = rv.cross_c()
	var bars: Array = rv.items.filter(func(it): return String(it.type) == "line" and Rect2(rv.gate_at(Vector2(1, 0)) - Vector2(40, 40), Vector2(80, 80)).has_point(it.a) and Rect2(rv.gate_at(Vector2(1, 0)) - Vector2(40, 40), Vector2(80, 80)).has_point(it.b))
	check(not bars.is_empty() and bars.all(func(it): return is_equal_approx(float(it.a.y), float(it.b.y))), "clock hands: the right gate's lines run along its ray (horizontal)")
	var dl: Array = rv.items.filter(func(it): return String(it.type) == "text" and String(it.get("text", "")) == "1985-03-14")
	check(dl.size() == 1 and absf((dl[0].rect as Rect2).get_center().x - cc.x) < 1.0 and absf((dl[0].rect as Rect2).get_center().y - cc.y) < 12.0, "the birth date centred in the cross")
	var moons: Array = rv.hits.filter(func(h): return String(h.action.get("do", "")) == "moon")
	check(moons.all(func(h): return (h.rect as Rect2).end.y < 116.0), "the Moons are at the top, above the radar")
	check(moons.filter(func(h): return String(h.action.k) != "link").all(func(h): return (h.rect as Rect2).size.x >= 60.0), "the Moons are big")
	check(rv.items.any(func(it): return String(it.type) == "line" and it.color == Color("#f59e0b") and float(it.get("dash", 0.0)) == 0.0), "the Moons' mark is amber: Karmic is challenging")
	check(rv.items.any(func(it): return String(it.type) == "circle" and absf(float(it.r) - rv.cross_w() * rv.RING) < 0.5 and (it.c as Vector2).distance_to(rv.cross_c()) < 0.5),
		"the cross is a clock: a ring through the four gates")
	var gd: Array = [rv.gate_at(Vector2(0, -1)), rv.gate_at(Vector2(1, 0)), rv.gate_at(Vector2(0, 1)), rv.gate_at(Vector2(-1, 0))]
	check(gd.all(func(g): return absf(g.distance_to(rv.cross_c()) - rv.cross_w() * rv.RING) < 0.5), "the gates sit on the ring at 12, 3, 6, 9")
	rv.free()
	# the radar: no triangle, the rim and the ring numbers and the goal are one-click marks
	var face = FaceScript.new()
	face.size = Vector2(400, 400)
	face.show_view(v, 1.0)
	var fd: Array = face.hits.map(func(h): return String(h.action.get("do", "")))
	check(fd.has("heading") and fd.has("goal") and fd.has("peer") and fd.count("metric_ring") == 3, "radar marks: heading ring, goal, friend dot, 1/3/10 m (%s)" % str(fd))
	face.free()
	# explain: one click, one chat line (and the proof)
	var said: Array = []
	for act: Dictionary in [{"do": "moon", "k": "link"}, {"do": "metric_ring", "m": 3}, {"do": "heading"}, {"do": "goal"}, {"do": "gate", "k": "p_sun"}]:
		Connect.tap(m, act, v, 6000)
		said.append(String(m.get("_line")))
	print("said: ", said)
	check(said[0].contains("Design Moons: Karmic (challenging), 5 lines apart") and said[1].contains("3 m ring: 1 Hexy") and said[2].contains("90")
		and said[3].contains("45") and said[4].contains("Personality Sun: gate 11, line 2"), "each click says its line in the chat")
	# no figure: hollow gates and Moons still drawn; no act row under the radar, no overlap
	var rv2 = RowsScript.new()
	rv2.size = Vector2(400, 700)
	rv2.disc_c = Vector2(200, 300)
	rv2.disc_r = 184.0
	rv2.show_view({"shell": {"acts": [{"act": "chat", "lit": true}, {"act": "match", "lit": false}, {"act": "leave", "lit": true}]}}, 1.0)
	var d2: Array = rv2.hits.map(func(h): return String(h.action.get("do", "")))
	check(d2.count("gate") == 4 and d2.count("moon") == 3 and d2.count("together_rule") == 0 and d2.count("peer_act") == 0, "no figure: hollow marks, no handle, no act row (%s)" % str(d2))
	var rects: Array = rv2.hits.map(func(h): return h.rect)
	var overlap: bool = false
	for i in range(rects.size()):
		for j in range(i + 1, rects.size()):
			overlap = overlap or (rects[i] as Rect2).intersects(rects[j] as Rect2)
	check(not overlap, "no two marks overlap")
	rv2.free()
	var face2 = FaceScript.new()
	face2.size = Vector2(400, 400)
	var vs: Dictionary = v.duplicate()
	vs["shell"] = {"id": "bbbbbbbbbb", "acts": [{"act": "chat", "lit": true}]}
	face2.show_view(vs, 1.0)
	check(face2.hits.all(func(h): return String(h.action.get("do", "")) != "peer_act"), "nothing is drawn over the dot")
	face2.free()
	# a neighbour tapped on the radar: Hexy's line carries chat / match / leave chips, one tap each
	Connect.tap(m, {"do": "peer", "id": "bbbbbbbbbb"}, v, 6100)
	var chips: Array = []
	for bb: Dictionary in m.chat_view().get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			if String(c.id).begins_with("peer|"):
				chips.append(String(c.label))
	check(chips == ["chat", "match", "together", "leave"], "the peer's chips in the chat (%s)" % str(chips))
	m.chip_pressed("peer|together", 6150)
	var tchips: Array = []
	for bb: Dictionary in m.chat_view().get("bubbles", []):
		for c: Dictionary in bb.get("chips", []):
			if String(c.id).begins_with("together|"):
				tchips.append(String(c.label))
	check(tchips.size() == 3 and tchips[0] == "rhythm" and tchips.has("song") and tchips.has("shot"), "together: Hexy asks, the choices as chips, the suggested first (%s)" % str(tchips))
	check(m.tick.get("together") is Dictionary, "nothing started before the person picks")
	m.chip_pressed("peer|leave", 6200)
	check(Connect.selected(m) == "", "the leave chip closes the touched Hexy in one tap")
	# the friend's Moon heard in its hello renders before any match
	var tk4: Dictionary = tk.duplicate(true)
	tk4["match"] = {}
	(tk4["peers"][0] as Dictionary)["moon"] = [5, 3]
	var m4 = ScreenModel.new()
	m4.update(tk4, 5000)
	m4.state = 5
	var mp4: Dictionary = Connect.moon_pair(m4)
	check(mp4.theirs is Dictionary and int(mp4.theirs.king_wen) == 5 and int(mp4.theirs.line) == 3, "the friend's Moon from its hello (%s)" % str(mp4.theirs))
	# birth missing: Hexy asks in the chat (once on Connect, and on a hollow row)
	var tk2: Dictionary = Fakes.nothing()
	tk2["birth"] = null
	var m2 = ScreenModel.new()
	m2.update(tk2, 5000)
	m2.state = 5
	Connect.tap(m2, {"do": "moon", "k": "mine"}, {}, 6000)
	check(m2.birth_ask.active(), "my missing Moon clicked: Hexy asks the birth (%s)" % String(m2.get("_line")))
	# an ask already open (the first-run hello) is said again, not swallowed
	var m3 = ScreenModel.new()
	m3.update(tk2, 5000)
	m3.birth_ask.start()
	m3.state = 5
	m3.set("_line", "")
	check(Connect.ask_birth(m3, 6000, "connect_open") and String(m3.get("_line")).contains("1985-03-14"), "an open ask is said again on Connect")
	# one line holds date, hour and city
	m3.birth_answer("1985-03-14 07:30 Lisbon", 7000)
	check(m3.birth_ask.step != "date" and m3.birth_ask.step != "hour", "one line '1985-03-14 07:30 Lisbon' passes date and hour (step %s)" % m3.birth_ask.step)
	m3.birth_ask.start()
	m3.birth_answer("14/03/1985 7:30 Sao Paulo", 7100)
	check(m3.birth_ask.step != "date" and m3.birth_ask.step != "hour", "one line '14/03/1985 7:30 Sao Paulo' passes date and hour (step %s)" % m3.birth_ask.step)
	quit(1 if failed else 0)
