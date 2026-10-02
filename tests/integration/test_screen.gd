extends SceneTree
## OWN TEST (s6 screen): THE SCREEN SHELL (ui/screen.gd over
## scripts/integration/screen_model.gd), headless.
##   fit         every state's screen at 400 x 890 (the phone), 720 x 1280
##               (the project viewport), 720 x 1605 (the A22, 1080 x 2408),
##               906 x 1088 and 1066 x 1280 (Fold4-like inner displays,
##               logical): every Control inside the screen and its
##               own band, no Control smaller than its minimum, every drawn
##               element (dials, corners, hint, each face's items) inside its
##               band / face
##   layout      at every size: bands 88 u / 150 u (u = min(w / 400, h / 890)),
##               400 u wide and centred; the scene the whole rect between
##               them; cube edge = 0.94 x min(scene w, scene h - 24 u) and
##               centred; face fonts = design size (>= 12) x edge / 376;
##               corners 1.0 on the active face, 0.3 elsewhere; the turn's
##               squash is under half width for at most ~50 ms
##   navigate    gestures alone (swipe, double tap, centre, gear, Back) reach
##               all 8 states; keys 1-8 jump; a move during the 0.65 s turn is
##               ignored; a real press/release on the scene swipes
##   absent      with the ring holding nothing: dials dashed "—" with no needle,
##               every face its absent line, no card ("no card", buttons
##               disabled), the chat line the fixed no-voice line
##   real        with a real ring tick: the hexy dial and 07's pair read X and
##               its King Wen name from the tick; H stays absent
##   lines       the chat lines the records give for dial / corner / edge /
##               long press / prompt, and their 4 s return

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const CFG: String = "user://test_screen.cfg"
const RECEIPTS: String = "user://test_screen_receipts.json"
const SIZES: Array[Vector2] = [Vector2(400, 890), Vector2(720, 1280), Vector2(720, 1605), Vector2(906, 1088), Vector2(1066, 1280)]
const CubeViewScript = preload("res://ui/cube_view.gd")
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	ConfigScript.forget()
	ConfigScript.save_path = CFG
	_clean()
	_test_absent()
	_test_fit()
	_test_layout()
	_test_navigation()
	_test_lines()
	_test_real_ring()
	_test_ui_gestures()
	await _test_alive()
	_clean()
	quit(1 if failed else 0)


## The tick of a ring that has nothing: every field the ring reports, absent.
func _nothing() -> Dictionary:
	return {"X": null, "H": null, "d": null, "k": null, "moving": null, "becoming": null, "geodesic": null,
		"name_X": null, "number_X": null, "name_H": null, "number_H": null,
		"needs": [null, null, null, null, null, null], "fed": [null, null, null, null, null, null], "tier": null,
		"human_lines": [null, null, null, null, null, null], "human_signals": [null, null, null, null, null, null],
		"human_theta": 0.5, "line": NO_VOICE, "card": null, "voice_available": false, "voice_why": "no runtime",
		"voice_tier": null, "mesh_available": false, "receipts_count": 0}


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


func _test_absent() -> void:
	for tick in [{}, _nothing()]:
		var m = ScreenModel.new()
		m.update(tick, 1000)
		var tag: String = "empty tick" if (tick as Dictionary).is_empty() else "all-absent tick"
		var dials: Array = m.dials_view()
		check(dials.all(func(d): return d["absent"] and d["label"] == "—" and d["needle"] == null and (d["segments"] as Array).is_empty()),
			"%s: the three dials are absent: dashed, '—', no needle" % tag)
		var c: Dictionary = m.card_view()
		check(not c["available"] and c["text"] == "no card", "%s: no card without a model" % tag)
		check(m.chat_line(1000)["text"] == NO_VOICE, "%s: the chat line is the fixed no-voice line" % tag)
		var v1: Dictionary = m.face_view(1)
		check(v1["absent"] and v1["dashed"] and v1["line"] == ScreenModel.NO_BRAIN
			and (v1["struts"] as Array).all(func(s): return s["value"] == null and not s["lit"]),
			"%s: 01 struts dashed, no value, 'no brain yet — download the pack'" % tag)
		check(String(v1["caption"]).begins_with("phase —"), "%s: 01 draws no phase without receipts (%s)" % [tag, v1["caption"]])
		var v2: Dictionary = m.face_view(2)
		check(v2["absent"] and (v2["tiles"] as Array).all(func(t): return t["reading"] == null) and String(v2["why"]) != "",
			"%s: 02 tiles carry no reading; the line says why" % tag)
		var v3: Dictionary = m.face_view(3)
		check(v3["absent"] and v3["line"] == ScreenModel.NO_RECORDS and int(v3["jump"]) == 4,
			"%s: 03 'nothing taught yet — show me something' with a jump to Teach" % tag)
		check(m.face_view(4)["absent"] and not m.face_view(4)["recording"], "%s: 04 records nothing" % tag)
		var v5: Dictionary = m.face_view(5)
		check(v5["absent"] and v5["peers"] == null and v5["heading"] == null and v5["line"] == ScreenModel.NO_PEERS,
			"%s: 05 rings only, 'no Hexy near', no heading" % tag)
		var v6: Dictionary = m.face_view(6)
		check(v6["records"] == null and v6["peers"] == null and v6["peers_line"] == ScreenModel.NO_PEERS
			and int(v6["jump"]) == 4, "%s: 06 no records, no peers" % tag)
		var v7: Dictionary = m.face_view(7)
		check(v7["absent"] and v7["X"] == null and v7["H"] == null and (v7["neighbours"] as Array).is_empty(),
			"%s: 07 no pair, no neighbours" % tag)
		check(m.cube_view()["hexy_corner"] == null, "%s: Hexy's corner ring is absent" % tag)
		# The absent line's one action: 03 -> Teach.
		m.go(3, 1000)
		m.tap_absent(5000)
		check(m.state == 4, "%s: tapping 03's absent line jumps to 04 Teach" % tag)
		# Drawn: every state's screen builds headless with the absent tick.
		var s: Control = _screen(m, SIZES[0])
		var built: int = 0
		for n in range(1, 9):
			m.go(n, 10000 + n * 1000)
			s.call("refresh", 20000 + n * 1000)
			var face: Control = s.get("cube").get("face")
			if face != null and face.name == "Face%02d" % n and not (face.get("items") as Array).is_empty():
				built += 1
		check(built == 8, "%s: all 8 faces instantiate and draw headless (%d/8)" % [tag, built])
		var chat: Control = s.get("chat")
		check((chat.get("accept_button") as Button).disabled and (chat.get("dismiss_button") as Button).disabled
			and (chat.get("card_text") as Label).text == "no card", "%s: the card row is drawn reserved, buttons disabled" % tag)
		s.free()


func _test_fit() -> void:
	var ring = Ring.new(RECEIPTS)
	var real: Dictionary = ring.tick(5_000_000)
	for tick: Dictionary in [_nothing(), real]:
		for sz in SIZES:
			var m = ScreenModel.new()
			m.config = ring.config
			m.update(tick, 1000)
			var s: Control = _screen(m, sz)
			var bad: PackedStringArray = PackedStringArray()
			for n in range(1, 9):
				m.go(n, 10000 * n)
				s.call("refresh", 10000 * n + 5000)
				bad.append_array(_misfits(s, n))
				if n == 8:
					for g in range(ScreenModel.OUT_GROUPS.size()):
						m.out_group = ScreenModel.OUT_GROUPS[g]
						s.call("refresh", 10000 * n + 5000)
						bad.append_array(_misfits(s, n, ScreenModel.OUT_GROUPS[g]))
					m.out_group = ""
			check(bad.is_empty(), "%s at %dx%d: every control and drawn element fits %s" % [
				"real tick" if tick.has("sixteen_ran") else "absent tick", int(sz.x), int(sz.y), str(bad.slice(0, 6))])
			s.free()
	ring.close()


func _test_layout() -> void:
	var design_fonts: Dictionary = {}
	for sz in SIZES:
		var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
		var m = ScreenModel.new()
		m.update(_nothing(), 1000)
		var s: Control = _screen(m, sz)
		var u: float = minf(sz.x / 400.0, sz.y / 890.0)
		var dials: Control = s.get("dials")
		var chat: Control = s.get("chat")
		var cube: Control = s.get("cube")
		var bw: float = minf(sz.x, 400.0 * u)
		check(absf(float(s.get("u")) - u) < 0.001
			and absf(dials.size.y - 88.0 * u) < 0.5 and absf(chat.size.y - 150.0 * u) < 0.5
			and absf(dials.size.x - bw) < 0.5 and absf(chat.size.x - bw) < 0.5
			and absf(dials.position.x + bw / 2.0 - sz.x / 2.0) < 0.5 and absf(chat.position.x + bw / 2.0 - sz.x / 2.0) < 0.5
			and dials.position.y == 0.0 and absf(chat.position.y + chat.size.y - sz.y) < 0.5,
			"%s: dials 88 u on top, chat 150 u at the bottom, both 400 u wide and centred (u %.3f)" % [tag, u])
		var scene: Rect2 = Rect2(cube.position, cube.size)
		check(absf(scene.position.x) < 0.5 and absf(scene.size.x - sz.x) < 0.5
			and absf(scene.position.y - dials.size.y) < 0.5 and absf(scene.end.y - chat.position.y) < 0.5,
			"%s: the scene is the whole rect between the bands, full width, no column cap %s" % [tag, scene])
		var outer: Rect2 = cube.get("outer")
		var avail_h: float = scene.size.y - 24.0 * u
		var want: float = 0.94 * minf(scene.size.x, avail_h)
		check(absf(outer.size.x - want) <= 1.0 and absf(outer.size.y - want) <= 1.0,
			"%s: cube edge %.1f = 0.94 x min(scene w %.0f, scene h - 24 u %.0f) = %.1f" % [tag, outer.size.x, scene.size.x, avail_h, want])
		var oc: Vector2 = outer.get_center()
		check(absf(oc.x - scene.size.x / 2.0) <= 1.0 and absf(oc.y - avail_h / 2.0) <= 1.0,
			"%s: the cube is centred in the scene (above the 24 u hint row)" % tag)
		var k: float = float(cube.get("k"))
		check(absf(k - outer.size.x / 376.0) < 0.001, "%s: the cube unit is edge / 376 (%.3f)" % [tag, k])
		var vp: Rect2 = Rect2(Vector2.ZERO, sz).grow(0.5)
		var outside: Array = []
		for band in [dials, cube, chat]:
			if not vp.encloses(Rect2(band.position, band.size)):
				outside.append(band.name)
			for c in _controls(band):
				if not vp.encloses(Rect2(band.position + c.position, c.size * c.scale)):
					outside.append(c.name)
		check(outside.is_empty(), "%s: no control outside the viewport %s" % [tag, str(outside)])
		for n in range(1, 9):
			m.go(n, 10000 * n)
			s.call("refresh", 10000 * n + 5000)
			var sizes: Array = (cube.get("face").get("items") as Array).filter(func(it): return it["type"] == "text" and not it.get("fitted", false)).map(func(it): return int(it["size"]))
			var fitted: Array = (cube.get("face").get("items") as Array).filter(func(it): return it.get("fitted", false))
			check(fitted.all(func(it): return int(it["size"]) >= int(round(10.0 * k))),
				"%s %02d: a word shrunk to fit its tile stays >= 10 px x edge / 376" % [tag, n])
			if sizes.is_empty():
				continue
			var lo: int = sizes.min()
			var hi: int = sizes.max()
			if sz == SIZES[0]:
				design_fonts[n] = [lo, hi]
			check(lo >= int(round(12.0 * k)) and lo >= 12,
				"%s %02d: face text never under 12 px x edge / 376 (min %d, k %.2f)" % [tag, n, lo, k])
			if design_fonts.has(n):
				var d: Array = design_fonts[n]
				check(absf(lo - d[0] * k) <= 0.5 * k + 0.5 and absf(hi - d[1] * k) <= 0.5 * k + 0.5,
					"%s %02d: face fonts scale with the edge (%d..%d = %d..%d x %.2f)" % [tag, n, lo, hi, d[0], d[1], k])
		m.go(2, 200000)
		s.call("refresh", 205000)
		var corners: Array = (cube.get("view") as Dictionary)["corners"]
		check(corners.all(func(c): return CubeViewScript.corner_alpha(c) == (1.0 if int(c["slot"]) < 4 else 0.3)),
			"%s 02: the 4 corners of the active (front) face at 1.0, the other 4 at 0.3" % tag)
		m.go(1, 300000)
		s.call("refresh", 305000)
		corners = (cube.get("view") as Dictionary)["corners"]
		check(corners.all(func(c): return CubeViewScript.corner_alpha(c) == 0.3), "%s 01: no active face, all 8 corners at 0.3" % tag)
		s.free()
	var flat_ms: int = 0
	for t_ms in range(0, 650):
		if CubeViewScript.squash_at(t_ms / 650.0) < 0.5:
			flat_ms += 1
	check(flat_ms <= 60 and CubeViewScript.squash_at(0.0) == 1.0 and CubeViewScript.squash_at(1.0) == 1.0,
		"the 0.65 s turn: the face is under half width for %d ms only, whole at rest" % flat_ms)


## What does not fit in screen s showing state n.
func _misfits(s: Control, n: int, tag: String = "") -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var screen_rect: Rect2 = Rect2(Vector2.ZERO, s.size).grow(0.5)
	var where: String = "%02d%s" % [n, (" " + tag) if tag != "" else ""]
	for band_name in ["dials", "cube", "chat"]:
		var band: Control = s.get(band_name)
		var band_rect: Rect2 = Rect2(band.position, band.size)
		if not screen_rect.encloses(band_rect):
			out.append("%s %s band %s" % [where, band_name, band_rect])
		for c in _controls(band):
			var r: Rect2 = Rect2(c.position, c.size * c.scale)
			if c.get_parent() != band:
				continue
			if not Rect2(Vector2.ZERO, band.size).grow(0.5).encloses(r):
				out.append("%s %s/%s %s" % [where, band_name, c.name, r])
			var mn: Vector2 = c.get_combined_minimum_size()
			if mn.x > c.size.x + 0.5 or mn.y > c.size.y + 0.5:
				out.append("%s %s/%s min %s > %s" % [where, band_name, c.name, mn, c.size])
	var dials: Control = s.get("dials")
	for r: Rect2 in dials.call("element_rects"):
		if not Rect2(Vector2.ZERO, dials.size).grow(0.5).encloses(r):
			out.append("%s dial element %s" % [where, r])
	var cube: Control = s.get("cube")
	var cube_rect: Rect2 = Rect2(Vector2.ZERO, cube.size).grow(0.5)
	var slots: Array = cube.get("slots")
	for q: Dictionary in (cube.get("view") as Dictionary)["corners"]:
		var i: int = int(q["slot"])
		# The person's corner carries the blue ring, 3 k outside the disc.
		var rr: float = float(cube.call("corner_radius", i)) + (4.0 * float(cube.get("k")) if bool(q["user"]) else 0.5)
		if not cube_rect.encloses(Rect2(slots[i] - Vector2(rr, rr), Vector2(rr, rr) * 2.0)):
			out.append("%s corner %d" % [where, i])
	for word: Dictionary in cube.call("cube_words"):
		if not cube_rect.encloses(word["rect"]):
			out.append("%s cube word '%s' %s" % [where, word["text"], word["rect"]])
	if cube_rect.intersects(cube.call("hint_rect")) and not (cube.call("cube_words") as Array).all(
			func(wd): return not (wd["rect"] as Rect2).intersects(cube.call("hint_rect"))):
		out.append("%s a cube word overlaps the hint" % where)
	if not cube_rect.encloses(cube.call("hint_rect")):
		out.append("%s hint" % where)
	var face: Control = cube.get("face")
	var face_rect: Rect2 = Rect2(Vector2.ZERO, face.size).grow(0.5)
	if not cube_rect.encloses(Rect2(face.position, face.size)):
		out.append("%s face rect" % where)
	for it: Dictionary in face.get("items"):
		if not face_rect.encloses(it["rect"]):
			out.append("%s face item %s %s" % [where, it["type"], it.get("text", "")])
	return out


func _controls(n: Node) -> Array[Control]:
	var out: Array[Control] = []
	for c in n.get_children():
		if c is Control:
			out.append(c)
	return out


func _test_navigation() -> void:
	var m = ScreenModel.new()
	m.update(_nothing(), 0)
	check(m.state == 1 and m.user_corner() == "111", "the app starts in 01, the person's corner on the live face")
	# Gestures alone, breadth first from 01.
	var seen: Dictionary = {}
	var frontier: Array = [[1, [1, 1, 1]]]
	var t: int = 0
	while not frontier.is_empty():
		var node: Array = frontier.pop_front()
		var key: String = "%d:%s" % [node[0], str(node[1])]
		if seen.has(key):
			continue
		seen[key] = true
		for g in ["up", "right", "double", "centre", "gear", "back"]:
			m.state = int(node[0])
			m.bits.assign(node[1] as Array)
			m.came_from = 1
			t += 1000
			match g:
				"up":
					m.swipe(0, -60, t)
				"right":
					m.swipe(60, 0, t)
				"double":
					m.double_tap(t)
				"centre":
					m.centre_tap(t)
				"gear":
					m.gear(t)
				"back":
					if m.state == 8:
						m.back(t)
			frontier.append([m.state, m.bits.duplicate()])
	var states: Dictionary = {}
	for k in seen:
		states[int(String(k).split(":")[0])] = true
	check(states.size() == 8, "swipe / double tap / centre / gear / Back reach all 8 states (%s)" % str(states.keys()))
	m = ScreenModel.new()
	var faces_ok: bool = true
	for n in range(1, 9):
		m.key(n, n * 1000)
		faces_ok = faces_ok and m.state == n
		if m.is_face():
			var f: Array = ScreenModel.FACES[m.state_key()]
			faces_ok = faces_ok and m.bits[int(f[0])] == int(f[1])
	check(faces_ok, "keys 1-8 jump to that state; on a face the person's corner is on it")
	m = ScreenModel.new()
	m.swipe(0, -60, 1000)
	check(m.state == 7 and m.bits[ScreenModel.TIME] == 0, "01 swipe up/down flips time: 1 -> 7 Reflect")
	check(not m.swipe(60, 0, 1300) and m.state == 7, "a move during the 0.65 s turn is ignored")
	check(not m.swipe(30, 0, 5000) and m.state == 7, "a drag under 40 px is not a swipe")
	m.swipe(60, 0, 5000)
	check(m.state == 6, "swipe left/right flips giving: Teach ⇄ Share (7 -> 6)")
	m.double_tap(6000)
	check(m.state == 5, "double tap flips reach: Learn ⇄ Connect (-> 5)")
	m.centre_tap(7000)
	check(m.state == 1, "centre tap goes to 01")
	m.gear(8000)
	m.back(9000)
	check(m.state == 1, "08 Back returns to the state the person came from")
	m.go(2, 10000)
	var on_live: Array = m.cube_view()["edges"].filter(func(e): return e["active"])
	check(on_live.size() == 4, "the active face has 4 bright edges")
	var e: Dictionary = on_live.filter(func(x): return int(ScreenModel.EDGES[int(x["n"]) - 1]["flips"]) == ScreenModel.REACH)[0]
	m.swipe_edge(int(e["n"]), 11000)
	check(m.state == 3 or m.state == 5, "an edge swiped along on 02 moves along its axis (reach) -> %d" % m.state)
	var actives: int = m.cube_view()["corners"].filter(func(c): return c["active"]).size()
	check(actives == 4, "4 corners on the active face at 1.0")
	m.go(1, 20000)
	check(m.cube_view()["corners"].all(func(c): return not c["active"]), "01: no active face, all 8 corners at 0.3")


func _test_lines() -> void:
	var m = ScreenModel.new()
	var tick: Dictionary = _nothing()
	tick["X"] = 31
	tick["number_X"] = 43
	tick["name_X"] = "Parting"
	tick["needs"] = [0.6, 0.6, 0.6, 0.6, 0.6, 0.0]
	tick["moving"] = 31
	tick["k"] = 1
	tick["fed"] = [true, true, true, true, true, true]
	m.update(tick, 0)
	m.tap_dial(2, 1000)
	check(m.chat_line(1000)["text"] == "Hexy · Hexy: hexagram 43", "hexy dial tap: 'Hexy: hexagram 43' (%s)" % m.chat_line(1000)["text"])
	m.tap_dial(1, 1000)
	check(String(m.chat_line(1000)["text"]).begins_with("Hexy · World: absent"), "world dial tap with no H: absent, with why")
	check(m.chat_line(5100)["text"] == NO_VOICE, "after 4 s the line returns to the voice line")
	m.hold_dial(2, 6000)
	check(String(m.chat_line(6000)["text"]).contains("connection 0.00/0.5"), "hexy dial hold: the six needs vs θ")
	var hexy: Dictionary = m.dials_view()[2]
	check(not hexy["absent"] and int(hexy["needle"]) == 5 and hexy["label"] == "5" and hexy["marks"][0] == "×",
		"hexy dial: 5 lit, needle 5, × on a changing yang line")
	m.go(2, 10000)
	m.tap_corner("111", 20000)
	check(String(m.chat_line(20000)["text"]).ends_with(" — you are here"), "the person's corner: '— you are here'")
	m.tap_corner("000", 20000)
	check(String(m.chat_line(20000)["text"]).contains(" — on reflect · connect · share"), "a dim corner: '— on' its three faces")
	m.tap_edge(5, 20000)
	check(m.chat_line(20000)["text"] == "Hexy · " + String(ScreenModel.EDGES[4]["between"]), "an edge on the active face: its between")
	m.tap_edge(1, 20000)
	check(String(m.chat_line(20000)["text"]).ends_with(" — on learn · teach"), "a faint edge: between + '— on' its two faces")
	m.hold_corner("111", 21000)
	var bright: int = m.cube_view()["edges"].filter(func(e): return e["bright"]).size()
	check(bright == 3, "a held corner lights its 3 edges")
	m.release_corner()
	m.long_press(22000)
	check(String(m.chat_line(99000)["text"]).contains("Add-ons: each one is the sense"), "long press: the state's how, until the next tap")
	check(not m.send("   ", 99000), "send is refused while the prompt is empty")
	m.send("hello", 99000)
	check(m.chat_line(99000)["text"] == "Hexy · heard: hello", "send: 'Hexy · heard: {text}'")
	m.go(1, 100000)
	m.tap_strut(5, 101000)
	check(String(m.chat_line(101000)["text"]).begins_with("Hexy · connection: 0.00 (fruitless / pC1)"), "strut tap: need, value, chemistry")
	var partly: Dictionary = tick.duplicate()
	partly["fed"] = [true, false, true, true, true, true]
	m.update(partly, 0)
	check(m.dials_view()[2]["note"] == "unfed: food", "some needs fed: the dial names the unfed ones")
	m.hold_dial(2, 102000)
	check(String(m.chat_line(102000)["text"]).contains("food 0.60/0.5 (unfed)"), "the hold marks each unfed need")
	m.update(tick, 0)
	# Voice: NO_VOICE only while the voice is not available.
	var avail: Dictionary = tick.duplicate()
	avail["voice_available"] = true
	avail["line"] = null
	m.update(avail, 0)
	check(m.chat_line(200000)["text"] == "", "voice available with no line: no line is drawn, not the no-voice line")
	m.update(tick, 0)
	check(m.chat_line(200000)["text"] == NO_VOICE, "voice not available: the fixed no-voice line")
	# 08: every dial tap opens the Dials group, the world dial too.
	m.go(8, 300000)
	m.tap_dial(1, 301000)
	check(m.out_group == "Dials", "08: a world dial tap opens the Dials thresholds")
	# A jump during the turn is ignored, like a move.
	m.go(3, 400000)
	check(not m.go(5, 400300) and not m.key(1, 400300) and m.state == 3, "keys / jumps during the 0.65 s turn are ignored")
	m.gear(400400)
	m.centre_tap(400500)
	check(m.state == 3, "gear and centre during the turn are ignored")
	m.tap_chat_line(102000)
	check(m.chat_line(102000)["full"] and not m.chat_line(106100)["full"], "a chat line tap shows it whole for 4 s")


func _test_real_ring() -> void:
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.update(out, 0)
	var hexy: Dictionary = m.dials_view()[2]
	check(not hexy["absent"] and (hexy["segments"] as Array).size() == 6, "real tick: the hexy dial reads X")
	check(out.fed == [false, false, false, false, false, false] and hexy["note"] == ScreenModel.UNFED,
		"real tick at launch: the hexy dial is marked 'unfed since launch' (the seed fills, not a reading)")
	m.hold_dial(2, 100)
	check(String(m.chat_line(100)["text"]).contains("— unfed since launch"), "real tick: the hexy dial hold says unfed since launch")
	m.tap_dial(2, 200)
	check(String(m.chat_line(200)["text"]).ends_with("— unfed since launch"), "real tick: the hexy dial tap says unfed since launch")
	var lit: int = 0
	for i in range(6):
		if (int(out.X) >> i) & 1 == 1:
			lit += 1
	check(int(hexy["needle"]) == lit, "real tick: hexy needle = lines of X (%d)" % lit)
	check(m.dials_view()[0]["absent"] and m.dials_view()[1]["absent"], "real tick: no add-on signal, human and world absent")
	var v7: Dictionary = m.face_view(7)
	check(v7["X"] != null and v7["X"]["name"] == out.name_X and int(v7["X"]["number"]) == int(out.number_X),
		"07 pair: X's King Wen number and name are the ring's (#%s %s)" % [str(out.number_X), str(out.name_X)])
	check(v7["H"] == null and (v7["neighbours"] as Array).size() == 6, "07: H absent; six neighbours of X")
	var nb_ok: bool = true
	for nb in v7["neighbours"]:
		nb_ok = nb_ok and (int(nb["bits"]) ^ int(out.X)) == 1 << (int(nb["line"]) - 1)
	check(nb_ok, "07: each neighbour is X with one line flipped")
	check(v7["unfed_note"] == ScreenModel.UNFED, "07: the pair and neighbours of a launch X are marked unfed since launch")
	var v1: Dictionary = m.face_view(1)
	check((v1["struts"] as Array).all(func(st): return st["unfed"]) and v1["unfed_note"] == ScreenModel.UNFED,
		"01 at launch: every strut is marked unfed (grey, 'needs unfed since launch'), not drawn as a reading")
	m.go(1, 1000)
	var sh: Control = _screen(m, SIZES[0])
	sh.call("refresh", 2000)
	var texts: Array = (sh.get("cube").get("face").get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return it["text"])
	check(texts.has("needs unfed since launch"), "01 draws 'needs unfed since launch'")
	sh.free()
	check(v1["dashed"] == (out.tier != "real"), "01: struts dashed exactly while the brain tier is not real (%s)" % str(out.tier))
	m.out_group = "Language model"
	var rows: Array = m.face_view(8)["rows"]
	check(rows[0]["value"] == ("loaded" if out.voice_available else "unavailable") and rows[2]["disabled"] == true,
		"08 language model: availability from the ring; Download disabled (no fetcher)")
	m.out_group = "Senses"
	var period: Array = m.face_view(8)["rows"].filter(func(r): return r["label"] == "period_ms")
	check(period.size() == 1 and period[0]["value"] == str(ring.config.get_value("senses.period_ms")),
		"08 senses: the config drawer's real value")
	m.out_group = "Connect"
	check(m.face_view(8)["rows"][0]["value"] == "unavailable", "08 connect: the mesh is 'unavailable' while the ring says so")
	var mt: Dictionary = out.duplicate()
	mt["mesh_available"] = true
	m.update(mt, 0)
	check(m.face_view(8)["rows"][0]["value"] == "available, not started", "08 connect: available is not started")
	ring.close()


## With the tree alive -- the app scene itself (hexy_view, its ring, its
## screen) ticking, plus a screen of our own -- no HTTPRequest exists.
func _test_alive() -> void:
	var m = ScreenModel.new()
	m.update(_nothing(), 0)
	var live: Control = _screen(m, SIZES[1])
	var app: Node = (load("res://scenes/hexy.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	for n in range(1, 9):
		app.get("model").call("go", n, Time.get_ticks_msec() + n * 1000)
		app.call("step")
	await process_frame
	var http: Array = []
	_find_http(root, http)
	check(app.get("screen") != null and (app.get("screen") as Control).is_inside_tree() and live.is_inside_tree()
		and http.is_empty(), "with the app (all 8 states) and a screen alive and ticking, no HTTPRequest exists %s" % str(http))
	app.queue_free()
	live.queue_free()
	await process_frame


func _test_ui_gestures() -> void:
	var m = ScreenModel.new()
	m.update(_nothing(), 0)
	var s: Control = _screen(m, SIZES[0])
	var cube: Control = s.get("cube")
	var front: Rect2 = cube.get("front")
	var c: Vector2 = front.get_center() + Vector2(30, 30)
	cube.call("press", c, 1000)
	cube.call("release", c + Vector2(0, -80), 1100)
	check(m.state == 7, "a real press/release on the scene: swipe up -> 07 (%d)" % m.state)
	m.turn_until_ms = 0
	var dials: Control = s.get("dials")
	dials.call("press", dials.call("gear_centre"), 5000)
	dials.call("release", 5050)
	check(m.state == 8, "the gear opens 08")
	m.turn_until_ms = 0
	m.go(2, 0)
	m.turn_until_ms = 0
	s.call("refresh", 20000)
	cube.call("press", (cube.get("slots") as Array)[0], 21000)
	cube.call("poll_long", 21700)
	check(m.held_corner == "111", "holding a corner 600 ms holds it")
	cube.call("release", (cube.get("slots") as Array)[0], 21800)
	check(m.held_corner == "", "release restores")
	# Double tap: only the reach flip, the single tap's action never fires.
	var corner: Vector2 = (cube.get("slots") as Array)[0]
	m.say("before", Time.get_ticks_msec())
	cube.call("press", corner, 30000)
	cube.call("release", corner, 30050)
	cube.call("press", corner, 30150)
	cube.call("release", corner, 30200)
	cube.call("poll_tap", 31000)
	check(m.state == 5 and m.chat_line(Time.get_ticks_msec())["text"] == "Hexy · before",
		"a double tap fires only the reach flip (02 -> %02d), no corner line" % m.state)
	m.turn_until_ms = 0
	s.call("refresh")
	corner = (cube.get("slots") as Array)[0]
	cube.call("press", corner, 40000)
	cube.call("release", corner, 40050)
	check(m.chat_line(Time.get_ticks_msec())["text"] == "Hexy · before", "a single tap waits out the double-tap window")
	cube.call("poll_tap", 40400)
	check(String(m.chat_line(Time.get_ticks_msec())["text"]).begins_with("Hexy · Brain:"), "then it acts: the corner's situation (05: Brain top-left)")
	var chat: Control = s.get("chat")
	var prompt: LineEdit = chat.get("prompt")
	check((chat.get("send_button") as Button).disabled, "send disabled while the prompt is empty")
	prompt.text = "hi"
	prompt.text_changed.emit("hi")
	check(not (chat.get("send_button") as Button).disabled, "send enabled once there is text")
	(chat.get("send_button") as Button).pressed.emit()
	check(String(m.chat_line(Time.get_ticks_msec())["text"]) == "Hexy · heard: hi" and prompt.text == "",
		"send: the line says 'heard', the field empties")
	s.free()


func _find_http(n: Node, out: Array) -> void:
	if n is HTTPRequest:
		out.append(n.get_path())
	for c in n.get_children():
		_find_http(c, out)


func _clean() -> void:
	for p in [CFG, RECEIPTS]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
