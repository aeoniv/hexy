extends SceneTree
## OWN TEST (gd6 connect redo, owner 2026-11-17: no triangle; compatibility "requires sun and
## moon"; one click, Hexy says it in the chat). Headless:
##   moon      Meeus, Astronomical Algorithms 2nd ed., example 47.a: 1992 April 12 0h TD
##             (JD 2448724.5), apparent longitude 133.167 deg; ours within 0.05 deg
##   figure    a birth figure holds the Moon at birth and at the design moment
##   rule      match.gd reads Sun, Earth, Moon x (birth, design) and gives seven relations
##   wire      match_wish sends the Moon when held, keeps the seven names; an older figure without
##             the Moon still matches (Moon rows empty, hollow)
##   view      the seven rows, their tones and the connect_compat proof line
##   rows      ui/connect_rows.gd: seven cells and the one handle, each a one-click hit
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
			"rows": ["Companionship", "Adventurous", "Karmic", "Romantic", "Passionate", "", "dissonance"]}}},
		"goal": {"id": "bbbbbbbbbb", "deg": 45.0, "src": "gps", "m": 3.0, "steer": 0.1},
		"together": {"phase": "idle", "roster": [], "ranges": {"bbbbbbbbbb": {"m": 2.5, "err_m": 0.2}}}}, true)
	var m = ScreenModel.new()
	m.update(tk, 5000)
	m.state = 5
	var v: Dictionary = m.face_view(5)
	var lines: PackedStringArray = Connect.proof_lines(v)
	var want: String = "connect_compat rows=sun_birth:harmonic,earth_birth:neutral,moon_birth:challenging,sun_design:harmonic,earth_design:neutral,moon_design:?,profile:challenging friend=bbbbbbbb together=short_rhythm"
	check(lines.size() == 3 and lines[2] == want, "proof: %s" % lines[2] if lines.size() > 2 else "no proof")
	# the rows overlay: 7 cells + the handle, each a hit; the moon_design cell hollow
	var rv = RowsScript.new()
	rv.size = Vector2(400, 700)
	rv.band_top = 420.0
	rv.show_view(v, 1.0)
	var does: Array = rv.hits.map(func(h): return String(h.action.get("do", "")))
	check(does.count("compat_row") == 7 and does.count("together_rule") == 1, "seven row cells and one handle, each one click")
	check(rv.items.all(func(it): return not it.has("pts") or (it.pts as PackedVector2Array).size() == 0 or (it.pts as PackedVector2Array)[0].y > 420.0),
		"every row is under the disc")
	check(rv.items.filter(func(it): return String(it.type) == "text").is_empty(), "no words in the rows")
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
	for act: Dictionary in [{"do": "compat_row", "k": 2}, {"do": "metric_ring", "m": 3}, {"do": "heading"}, {"do": "goal"}, {"do": "compat_row", "k": 5}]:
		Connect.tap(m, act, v, 6000)
		said.append(String(m.get("_line")))
	print("said: ", said)
	check(said[0].contains("Moon at birth: Karmic, challenging") and said[1].contains("3 m ring: 1 Hexy") and said[2].contains("90")
		and said[3].contains("45") and said[4].contains("Moon at design: no match yet"), "each click says its line in the chat")
	Connect.tap(m, {"do": "together_rule"}, v, 6000)
	check(String(m.get("_line")).contains("short rhythm"), "the handle says the activity and starts it")
	# (gd6 fix) no figure: seven hollow rows and the handle still drawn; acts under the radar
	var rv2 = RowsScript.new()
	rv2.size = Vector2(400, 700)
	rv2.band_top = 420.0
	rv2.show_view({"shell": {"acts": [{"act": "chat", "lit": true}, {"act": "match", "lit": false}, {"act": "leave", "lit": true}]}}, 1.0)
	var d2: Array = rv2.hits.map(func(h): return String(h.action.get("do", "")))
	check(d2.count("compat_row") == 7 and d2.count("together_rule") == 1 and d2.count("peer_act") == 3, "no figure: hollow rows, the handle and the three acts under the radar (%s)" % str(d2))
	var ar: Array = rv2.hits.filter(func(h): return String(h.action.get("do", "")) == "peer_act").map(func(h): return h.rect)
	var cr: Array = rv2.hits.filter(func(h): return String(h.action.get("do", "")) == "compat_row").map(func(h): return h.rect)
	check(ar.all(func(a): return cr.all(func(c): return not (a as Rect2).intersects(c as Rect2))) and ar.all(func(a): return (a as Rect2).position.y >= 420.0),
		"the acts row overlaps no compat row and sits under the disc")
	rv2.free()
	var face2 = FaceScript.new()
	face2.size = Vector2(400, 400)
	var vs: Dictionary = v.duplicate()
	vs["shell"] = {"id": "bbbbbbbbbb", "acts": [{"act": "chat", "lit": true}]}
	face2.show_view(vs, 1.0)
	check(face2.hits.all(func(h): return String(h.action.get("do", "")) != "peer_act"), "nothing is drawn over the dot")
	face2.free()
	# birth missing: Hexy asks in the chat (once on Connect, and on a hollow row)
	var tk2: Dictionary = Fakes.nothing()
	tk2["birth"] = null
	var m2 = ScreenModel.new()
	m2.update(tk2, 5000)
	m2.state = 5
	Connect.tap(m2, {"do": "compat_row", "k": 0}, {}, 6000)
	check(m2.birth_ask.active(), "a hollow row with my birth missing: Hexy asks for it (%s)" % String(m2.get("_line")))
	quit(1 if failed else 0)
