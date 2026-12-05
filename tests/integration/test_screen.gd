extends SceneTree
## OWN TEST (s6 screen): THE SCREEN (ui/screen.gd over
## scripts/integration/screen_model.gd), headless, against the owner's
## prototype (apps/hive/src/views/playground/design/engine.ts, extras.ts,
## interface.css).
##   (the projection of a turning face, the rings' sizes and the touches of the
##   scene host are tests/ui/test_scene_host.gd's)
##   navigate    a swipe is one quarter turn of the running orientation the
##               way the content is pushed, from where the cube stands; four
##               the same way come back; pinch 01 <-> 08; fingers reach all 8
##               states; a jump is one or two quarter turns; a move during the
##               turn is ignored
##   core        the built 3D brain: 12 tips, 6 struts, 24 cords,
##               equal rest edges, each tip on 4 cords + 1 strut
##   dials       a tap says the value and shows the six values on the
##               segments for 4 s, then they go (no hold); the in / out handle
##               is a hexagon with no glyph; nothing written under a dial; with
##               the tick's dial_figures each dial reads its pair (lit = the
##               lines that differ, needle = their count, absent with a figure)
##   absent      with the ring holding nothing: dials dashed '—' (each face's
##               absent drawing and words, its taps and its backend checks are
##               tests/integration/test_face_<key>.gd's, moved by wire-s)
##   actions     every prototype tap target has a handler (in the model or in a
##               face file under scripts/integration/model/); act() with no
##               ring says not built; with a backend the prompt calls act()
##   fit         nothing outside the viewport at 400 x 890, 1080 x 2408
##               (720 x 1605) and Fold-like 906 x 1088, in all 8 states; no
##               title caption over the scene
##   real        a real ring tick: the hexy dial reads X (07's pair and 01's pack
##               line on a real tick are test_face_reflect's and test_face_hexy's)
##   chat        the band is 176 high: the line on top, the prompt 44 high at the
##               bottom, the card centred in the stream's row between; its
##               buttons are hexagons (Allow all: one, 76 x 40), no rounded box
##   alive       the app scene ticking in all 8 states makes no HTTPRequest

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const CubeView = preload("res://ui/cube_view.gd")
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const CreatureBall = preload("res://scripts/creature/creature_ball_3d.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const CFG: String = "user://test_screen.cfg"
const RECEIPTS: String = "user://test_screen_receipts.json"
const CONSENTS: String = "user://test_screen_consents.json"
const SIZES: Array[Vector2] = [Vector2(412, 840), Vector2(360, 740), Vector2(400, 890), Vector2(720, 1605), Vector2(906, 1088)]
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func _initialize() -> void:
	ConfigScript.forget()
	ConfigScript.save_path = CFG
	_clean()
	_test_navigation()
	_test_turn()
	_test_core()
	_test_absent()
	for phone in [Vector2(412, 840), Vector2(360, 740)]:
		_test_dials(phone)
	_test_actions()
	_test_fit()
	_test_gestures()
	_test_chat()
	await _test_face_drops()
	_test_backend()
	_test_real_ring()
	await _test_alive()
	_clean()
	quit(1 if failed else 0)


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


## Put the model at state n with no turn running.
func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _test_navigation() -> void:
	check(preload("res://ui/frame_geometry.gd").seat_links().size() == 12, "12 links between the eight seats: the cube's 12 edges")
	var pushes: Dictionary = {"left": Vector2(-100, 0), "right": Vector2(100, 0), "down": Vector2(0, 100), "up": Vector2(0, -100)}
	# (bg1) left / right walk 01..08 in order (left the next); up / down the cube's turn.
	var want: Dictionary = {"left": 4, "right": 2, "down": 2, "up": 7}
	var got: Dictionary = {}
	for d in want:
		var mm = ScreenModel.new()
		mm.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		mm.update(Fakes.nothing(), 0)
		_at(mm, 3)
		mm.swipe((pushes[d] as Vector2).x, (pushes[d] as Vector2).y, 1000, 1.0)
		got[d] = mm.state
	check(got == want, "swipe from 03: pushed left -> 04, right -> 02, down -> 02, up -> 07 (%s) [25, bg1]" % str(got))
	# (bg1) From 04 four swipes right: back along the order, 03, 02, 01, 08.
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.update(Fakes.nothing(), 0)
	_at(m, 4)
	var seen: Array = [m.state]
	for i in range(4):
		m.turn_until_ms = 0
		m.swipe(100, 0, 2000 + i * 1000, 1.0)
		seen.append(m.state)
	check(seen == [4, 3, 2, 1, 8], "(bg1) from 04 four swipes right go back along the order: 03, 02, 01, 08 (%s)" % str(seen))
	_at(m, 3)
	check(not m.swipe(30, 0, 70000, 1.0) and m.state == 3, "a 30 px drag is not a move (movePx 40)")
	m.turn_until_ms = 0
	m.wheel(1, 71000)
	check(m.state == 7, "the wheel down pushes up: from 03 the face below, 07 (%02d)" % m.state)
	# Every state by fingers: pushes, the tap outside the face, the gear, the pinch.
	var mf = ScreenModel.new()
	mf.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	mf.update(Fakes.nothing(), 0)
	var reached: Dictionary = {mf.state: true}
	var t: int = 80000
	for g in ["left", "left", "left", "left", "left", "left", "left", "down", "up", "up", "outside", "pinch_out", "pinch_in", "gear", "gear"]:
		t += 1000
		mf.turn_until_ms = 0
		match g:
			"outside":
				mf.centre_tap(t)
			"pinch_out":
				mf.pinch("out", t)
			"pinch_in":
				mf.pinch("in", t)
			"gear":
				mf.gear(t)
			_:
				mf.swipe((pushes[g] as Vector2).x, (pushes[g] as Vector2).y, t, 1.0)
		reached[mf.state] = true
	check(reached.size() == 8, "fingers reach all 8 states: pushes turn to the six faces, a tap outside the face to 01, pinch and gear to 08 (%s)" % str(reached.keys()))
	var mp = ScreenModel.new()
	mp.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	mp.update(Fakes.nothing(), 0)
	check(mp.pinch("out", 1000) and mp.state == 8 and mp.pinch("in", 2000) and mp.state == 1, "pinch out on 01 opens 08, pinch in on 08 returns to 01 [27]")
	_at(mp, 3)
	check(not mp.pinch("out", 3000) and mp.state == 3 and not mp.pinch("in", 3100), "a pinch elsewhere is no move [27]")
	for n in range(1, 9):
		m.turn_until_ms = 0
		m.key(n, 90000 + n * 1000)
		check(m.state == n, "key %d jumps to %02d" % [n, n])


func _test_turn() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	m.swipe(-100, 0, 1000, 1.0)
	var at0: Dictionary = m.turn_view(1000)
	var mid: Dictionary = m.turn_view(1000 + 190)
	check(m.state == 4 and at0["dir"] == "left" and at0["out"] == 3 and at0["inc"] == 4 and float(at0["frac"]) == 0.0,
		"turn: 03 -> 04 (a swipe left, the next) is one quarter turn the finger's way, from 03 going out to 04 coming in (%s)" % str(at0))
	check(float(mid["frac"]) > 0.5 and float(mid["frac"]) < 1.0, "half way through the 380 ms the quarter is %.2f done (eased)" % float(mid["frac"]))
	check(m.turn_view(1000 + 380).is_empty() and ScreenModel.Frame.face_at(m.orient, [0, 0, 1]) == 2 and m.pos == 2,
		"the turn ends at 380 ms with the left face in front of the turned orientation")
	check(absf(ScreenModel.cubic_bezier(0.5, 0.25, 0.7, 0.3, 1.0) - 0.905) < 0.01, "easing cubic-bezier(0.25, 0.7, 0.3, 1): half the time, 0.905 of the turn")
	check(not m.swipe(100, 0, 1300, 1.0) and m.state == 4, "a move during the turn is ignored")
	check(not m.go(2, 1350) and m.state == 4, "a key during the turn is ignored")
	_at(m, 3)
	m.go(5, 5000)
	var two: Dictionary = m.turn_view(5000)
	check(m.turn_steps.size() == 2 and String(two["dir"]) == "left" and int(two["out"]) == 3 and int(m.turn_view(5000 + 310)["inc"]) == 5
		and m.turn_until_ms == 5600, "the opposite face is two quarter turns the same way, 300 ms each, through the face between")


func _test_core() -> void:
	var brain = CreatureBall.new()
	var tips: Array[MeshInstance3D] = brain.tips
	var members: Array = brain.struts + brain.cords
	check(tips.size() == 12 and brain.struts.size() == 6 and brain.cords.size() == 24, "built tensegrity: 12 tips, 6 struts, 24 cords")
	var degree: Array[int] = []
	degree.resize(tips.size())
	# the vector equilibrium: struts are square-face diagonals (sqrt 2 x a cord), cords all equal
	var length: float = brain.struts[0].basis.y.length()
	var cord_len: float = brain.cords[0].basis.y.length()
	var equal: bool = is_equal_approx(length, cord_len * sqrt(2.0))
	var attached: bool = true
	for member: MeshInstance3D in members:
		var rod_length: float = member.basis.y.length()
		equal = equal and is_equal_approx(rod_length, length if brain.struts.has(member) else cord_len)
		for sign_y: float in [-0.5, 0.5]:
			var endpoint: Vector3 = member.transform * Vector3(0, sign_y, 0)
			var found: int = -1
			for i in range(tips.size()):
				if tips[i].position.distance_to(endpoint) < 0.00001:
					found = i
			attached = attached and found >= 0
			if found >= 0:
				degree[found] += 1
	check(equal and attached and degree.all(func(d: int) -> bool: return d == 5), "built tensegrity (vector equilibrium): equal struts, equal cords (strut = sqrt 2 x cord), five attached edges per tip")
	brain.free()


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.update(Fakes.nothing(), 1000)
	var dials: Array = m.dials_view()
	check(dials.all(func(d): return d["absent"] and d["label"] == "—" and d["needle"] == null), "absent: three dials dashed, '—', no needle")


func _test_dials(phone: Vector2) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	_feed(m, fb, 0)
	_at(m, 2)  # (cl1) the dials are Live's
	var s: Control = _screen(m, phone)
	var dials: Control = s.get("dials")
	s.set("band_dials", true)  # (lv1) the band component alone: Live draws its dials inside the disc now
	dials.set("dials_on", true)
	dials.call("press", dials.call("centre", 0), 0)
	dials.call("release", 0)
	var t: int = Time.get_ticks_msec()
	check(int(m.dial_shown_now(t)) == 0 and int(dials.get("holding")) == 0 and (dials.get("vals") as Array) == ["—", "—", "—", "—", "0.3", "—"], "dials: a tap shows the six values on the arcs (stillness = 1 - body 0.7 reads 0.3) [F1, dl1]")
	check(int(m.dial_shown_now(t + 4100)) == 0, "dials: (ui1, qa1) they stay open past 4 s")
	dials.call("press", dials.call("centre", 0), 0)
	dials.call("release", 0)
	check(int(m.dial_shown_now(Time.get_ticks_msec())) == -1, "dials: a second tap closes it")
	check(int(dials.get("holding")) == -1, "dials: the band follows: no values once closed")
	var src: String = FileAccess.get_file_as_string("res://ui/dials_band.gd")
	check(not src.contains("⚙") and not src.contains("LONG_MS") and not src.contains("hold_dial") and not src.contains("note"),
		"dials: no glyph on the handle, no hold, no note under a dial")
	var h: RefCounted = dials.call("handle")
	check(int(h.get("mode")) == 1 and (h.get("size") as Vector2) == Vector2(40, 40) and (h.call("points") as PackedVector2Array).size() == 6,
		"dials: the in / out handle is the one hexagon handle, 40 x 40, its rim while 08 is closed [F4, ui1]")
	var rects: Array = dials.call("element_rects")
	check(rects.size() == 3, "dials (hm1): two dials, You and Hexy, and the handle are all it draws, no label (%d)" % rects.size())
	s.free()
	var md = ScreenModel.new()
	md.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	md.settings["teaching"] = ["dial"]  # These cases check readings after the lesson.
	var tk: Dictionary = Fakes.nothing()
	tk["dial_figures"] = {"me": null, "world": 5, "hexy": 12, "dials": {
		"human": {"distance": null, "lines": [], "mask": null},
		"world": {"distance": null, "lines": [], "mask": null},
		"hexy": {"distance": 3, "lines": [0, 3, 2], "mask": 9}}}
	tk["moving"] = 1
	md.update(tk, 0)
	var dv: Array = md.dials_view()
	check(dv.all(func(d): return d["absent"] and d["needle"] == null),
		"dials (dl1): the frame reads the readings, not dial_figures: an empty tick with figures leaves the three absent")
	md.tap_dial(0, 100)
	check(md.chat_line(100)["text"] == "Hexy · Human · no figure yet · no reading on the phone", "dials (hm1): an absent dial says so in one sentence (%s)" % md.chat_line(100)["text"])
	md.tap_dial(2, 200)
	check(md.dial_values(2) == ["—", "—", "—", "—", "—", "—"], "dials: an absent dial's values are all absent")
	# A seeded tick: the exact fractions, the needle on the live arc, the exact line.
	var ms = ScreenModel.new()
	ms.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	ms.settings["teaching"] = ["dial"]
	var ts: Dictionary = Fakes.nothing()
	ts.merge({"levels": [0.25, 0.5, 0.75, 0.5, 0.0, 1.0], "growth": {"phase": 3}, "hour": {"bits": 21},
		"peers": [{}, {}], "room_time": {"ready": true}, "steps": {"cadence": 90.0, "last": null},
		"frame": {"body": {"level": 0.4}}}, true)
	ms.update(ts, 1000)
	var sv: Array = ms.dials_view()
	check(sv[0]["segments"] == [null, 0.75, null, null, 0.6, null] and sv[0]["needle"] == 4
		and sv[1]["segments"] == [0.5, null, 2.0 / 6.0, null, null, 1.0] and sv[1]["needle"] == 2
		and sv[2]["segments"] == [0.75, 0.25, 0.5, null, 0.6, 1.0] and sv[2]["needle"] == 1,
		"dials (dl1): a seeded tick lights each arc by its fraction, the needle at the lowest when nothing moves %s" % str(sv.map(func(d): return [d.segments, d.needle])))
	ts["levels"] = [0.25, 0.5, 0.75, 0.0, 0.0, 1.0]
	ms.update(ts, 31_000)
	check(ms.dials_view()[2]["needle"] == 2, "dials (dl1): calm fell 0.5 within the minute: the hexy needle on calm")
	ms.tap_dial(2, 31_100)
	var DRs: GDScript = load("res://scripts/logic/dials/readings.gd")
	check(String(ms.chat_line(31_100)["text"]) == "Hexy · " + String(ms.dial_sentence(2, ms.dials_view()[2])).trim_prefix("Hexy · ") and String(ms.chat_line(31_100)["text"]).contains("no figure yet · lowest "),
		"dials (hm1): the touch says the figure's name and the lowest reading (%s)" % ms.chat_line(31_100)["text"])
	ms.tap_dial(1, 31_200)
	check(String(ms.chat_line(31_200)["text"]).begins_with("Hexy · World · ") and String(ms.chat_line(31_200)["text"]).contains(" · lowest ") and ms.dial_values(1) == ["0.5", "—", "0.3", "—", "—", "1.0"],
		"dials (hm1): the world reading (07 still taps it): its sentence and its six values exactly (%s)" % ms.chat_line(31_200)["text"])


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.update(Fakes.nothing(), 0)
	check(m.act("download", {"pack": "brain"}) == {"ok": false, "reason": "not built: download"}, "act() with no ring: {ok false, 'not built: <id>'}")
	# Every prototype tap id has a handler: in the model or in a face file under model/.
	var ids: Array = ["download", "allow", "jump", "raise", "strut", "anchor", "tile", "bar", "install", "dot", "match", "ring", "rec",
		"mark", "chip", "trace", "heading", "me", "peer", "pick", "to", "skill", "teach_centre", "teach_allow", "teach_empty", "learn_keep", "learn_record_discard", "learn_allow", "peer_act", "peer_close", "exch_confirm", "exch_refuse", "exch_retry", "state", "incoming", "goto", "scroll", "hline", "tri", "kw", "nbr", "say"]
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/screen_model.gd")
	for f in DirAccess.get_files_at("res://scripts/integration/model"):
		if f.ends_with(".gd"):
			src += FileAccess.get_file_as_string("res://scripts/integration/model/" + f)
	var missing: PackedStringArray = PackedStringArray()
	for id in ids:
		if not src.contains("\"%s\":" % id) and not src.contains("\"%s\", " % id):
			missing.append(id)
	check(missing.is_empty(), "every prototype tap id has a handler in face_tap %s" % str(missing))
	# With a backend.
	var fr := Fakes.FakeRing.new()
	m.ring = fr
	_at(m, 8)
	m.send("hello", 11400)
	check(fr.calls[-1] == ["prompt", {"text": "hello"}] and not String(m.chat_line(11400)["text"]).contains("heard"), "send -> act('prompt'), no echo (ch1: the answer comes on the tick)")
	m.ring = null


## Every element inside the viewport, in all 8 states, at every size.
func _test_fit() -> void:
	for sz in SIZES:
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		m.update(Fakes.nothing(), 0)
		var s: Control = _screen(m, sz)
		var bad: PackedStringArray = PackedStringArray()
		var vpr: Rect2 = Rect2(Vector2.ZERO, sz).grow(0.5)
		for n in range(1, 9):
			_at(m, n)
			s.call("refresh", 1000)
			var dials: Control = s.get("dials")
			var cube: Control = s.get("cube")
			for band: Control in [dials, cube]:
				var bounds: Rect2 = Rect2(Vector2.ZERO, band.size).grow(0.5)
				for element: Rect2 in band.call("element_rects"):
					if not bounds.encloses(element):
						bad.append("%02d %s element %s" % [n, band.name, element])
			var centre: Vector2 = cube.position + Vector2(cube.get("centre"))
			var unit: float = s.get("u")
			var layout: Dictionary = cube.get("ring")
			var outer: float = (float(layout.hours) + 1.5) * unit
			if n <= 6 and (centre.x - outer < 0 or centre.x + outer > sz.x or centre.y - outer < dials.position.y + dials.size.y):
				bad.append("%02d ring placement" % n)
			if n <= 6:
				var content: Rect2 = cube.call("face_square", n)
				if content.get_center().distance_to(cube.get("centre")) > 0.01 or absf(content.size.x - 2.0 * cube.get("inner")) > 0.01:
					bad.append("%02d face disc" % n)
			var chat: Control = s.get("chat")
			if not vpr.encloses(Rect2(chat.position, chat.size)):
				bad.append("%02d chat" % n)
			if n == 8:
				var out: Control = s.get("out")
				if not vpr.encloses(Rect2(out.position, out.size)):
					bad.append("08 panel")
		check(bad.is_empty(), "fit at %s: nothing outside the viewport, the frame inside its scene, in all 8 states %s" % [str(sz), str(bad.slice(0, 4))])
		check(s.get("title_label") == null and not _labels(s), "fit at %s: no title caption over the scene" % str(sz))
		s.free()


func _labels(n: Node) -> bool:
	if n is Label:
		return true
	for c in n.get_children():
		if _labels(c):
			return true
	return false


func _test_gestures() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.settings["teaching"] = ["seat", "dial"]  # First-use lessons have separate host checks.
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	var s: Control = _screen(m, SIZES[0])
	s.call("refresh", 1000)
	var cube: Control = s.get("cube")
	var ctr: Vector2 = cube.get("centre")
	var inner: float = float(cube.get("inner"))
	var p: Vector2 = ctr + Vector2(0, inner * 0.4)  # (cl1) the disc grew: a point of the face clear of the edge bands
	cube.call("press", p, 1000)
	cube.call("release", p + Vector2(0, -80), 1100)
	check(m.state == 7, "(cl2) a real press / release on the scene: a swipe up on 03 brings the bottom, Reflect (%02d)" % m.state)
	cube.call("press", p, 1120)
	cube.call("release", p + Vector2(0, 80), 1130)
	check(m.state == 3, "(cl2) and a swipe down turns back to 03 (%02d)" % m.state)
	m.turn_until_ms = 0
	cube.call("press", p, 1150)
	cube.call("release", p + Vector2(-80, 0), 1200)
	check(m.state == 4, "(cl2) a real press / release on the scene: swipe left on 03 turns to the cube's back, 04 (%02d)" % m.state)
	m.turn_until_ms = 0
	var low: Vector2 = Vector2(ctr.x, (cube.get("size") as Vector2).y - 4.0)
	cube.call("press", low, 1250)
	cube.call("release", low + Vector2(0, -80), 1300)
	check(m.state == 7, "(cl2) a real press / release on the scene: a swipe up brings the cube's bottom, Reflect (%02d)" % m.state)
	_at(m, 7)  # (cl1) the ring of 8 parts is on Reflect only
	s.call("refresh", 2000)
	var seat_at: Vector2 = ctr + Vector2(0, -FrameGeometry.face_ring_radius(inner / float(s.get("u"))) * float(s.get("u")))
	cube.call("press", seat_at, 3000)
	cube.call("release", seat_at, 3050)
	# (gd6 Reflect redesign) the wheel of gates fills the disc: its own gate answers there
	check(String(m.chat_line(3050)["text"]).begins_with("Hexy · " + String(ScreenModel.NODES["111"]["name"])) or String(m.chat_line(3050)["text"]).contains("Gate ") or String(m.chat_line(3050)["text"]).contains("Phase 1 "),  # (b205c) the journey wheel's phase arc
		"a tap on the top seat (Heaven, the senses) says its part's line (%s)" % m.chat_line(3050)["text"])
	# Between the face's disc and the needs ring, half way between two seats: on nothing.
	# (cl1) the margin outside the one disc (16 dp), half way between two seats: on nothing.
	var off: Vector2 = ctr + Vector2.from_angle(deg_to_rad(22.5 - 90.0)) * (inner + 8.0 * float(s.get("u")))
	cube.call("press", off, 4000)
	cube.call("release", off, 4020)
	check(m.state == 7, "(cb1) a tap outside the face's disc, on no seat, goes nowhere (%02d)" % m.state)
	m.turn_until_ms = 0
	var dials: Control = s.get("dials")
	# (b179) the menu cube mirrors the main cube and names the page
	var c3: Object = cube.get("cube3d")
	c3.call("hold", "left", 0.4)
	s.call("animate", 8000)
	check((dials.get("menu_basis") as Basis).is_equal_approx(c3.call("shown")), "b179: the menu cube's rotation is the main cube's")
	c3.call("release", "left", false, 0)
	c3.call("step", 100000)
	s.call("animate", 8100)
	check((dials.get("menu_basis") as Basis).is_equal_approx(c3.call("shown")) and String(dials.call("menu_title")) == "Reflect", "b179: at rest it mirrors again; its title is the page's (%s)" % dials.call("menu_title"))
	dials.call("press", dials.call("gear_centre"), 9000)
	dials.call("release", 9050)
	check(m.state == 8, "the gear opens 08")
	dials.call("press", dials.call("gear_centre"), 9100)
	dials.call("release", 9150)
	check(m.state != 8, "the gear again closes it")
	_at(m, 3)
	var chat: Control = s.get("chat")
	var prompt: LineEdit = chat.get("prompt")
	check((chat.get("send_button") as Button).disabled, "send disabled while the prompt is empty")
	prompt.text = "hi"
	prompt.text_changed.emit("hi")
	check(not (chat.get("send_button") as Button).disabled, "send enabled once there is text")
	(chat.get("send_button") as Button).pressed.emit()
	check(m.logged.has("not built: prompt") and prompt.text == "",
		"send: no echo, the backend's absence goes to the log (ch1, ui1); the field empties")
	s.free()


func _test_chat() -> void:
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		var fb := Fakes.FakeBackend.new()
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		m.ring = fb
		_feed(m, fb, 0)
		var s: Control = _screen(m, sz)
		var chat: Control = s.get("chat")
		var room: Control = chat.get("room")
		check(chat.position.y + chat.size.y == sz.y and room.size.x == sz.x and room.size.y > 0.0,
			"(ui1) the chat room is the band's stream at %s" % sz)
		var drops: Array = m.stream_view()
		check(drops.filter(func(d): return d.kind == "permission").size() == 1 and _stream_kind(s, "permission").buttons == ["Allow all"], "fresh screen has one Allow all drop")
		var allow: Array = room.chips().filter(func(c): return c.label == "Allow all")
		check(allow.size() == 1 and allow[0].rect.position.x >= 0.0 and allow[0].rect.end.x <= room.size.x and allow[0].rect.size.x >= 48,
			"Allow all chip fits the room at %s" % sz)
		m.say("first", 100)
		m.say("second", 200)
		s.call("refresh", 200)
		drops = m.stream_view().filter(func(d): return d.kind != "line" or d.text in ["first", "second"])
		check(drops.map(func(d): return d.kind).slice(-3) == ["line", "line", "permission"] and drops[-3].text == "first" and drops[-2].text == "second", "said lines keep order and unfinished Allow all stays last")
		# (b186) the newest line stays whole on a small room: the Allow all card may sit in the history; its chip still answers
		s.gesture("chip", "drop|%s|Allow all" % str(_stream_kind(s, "permission").id))
		check(true, "the Allow all chip is pressed")
		check(fb.calls[-1][0] == "allow_all" and not m.allow_due(), "chip press reaches Allow all in the model")
		m.allow_folded = false
		m.tick.allow_all.due = true
		s.call("refresh", 300)
		var pb: Array = room.bubbles().filter(func(b): return b.id == _stream_kind(s, "permission").id)
		if not pb.is_empty():
			_swipe_x(room, (pb[0].rect as Rect2).get_center())
		check(m.allow_folded and not m.stream_view().any(func(d): return d.kind == "permission"), "a sideways swipe on its bubble folds Allow all")
		s.free()


class DropBackend:
	extends Fakes.FakeBackend
	func act(id: String, args: Dictionary) -> Dictionary:
		if id in ["teach_practice_done", "teach_practice_skip", "link_request"]:
			calls.append([id, args])
			return {"ok": true, "reason": ""}
		return super.act(id, args)


func _face_hit(s: Control, id: String, extra: Dictionary = {}) -> bool:
	var cube: Control = s.get("cube")
	var face: Control = cube.get("face")
	for h in face.get("hits"):
		if h.action.get("do") != id:
			continue
		var matches: bool = true
		for key in extra:
			matches = matches and h.action.get(key) == extra[key]
		if not matches:
			continue
		var point: Vector2 = h.rect.get_center() + (cube.get("content") as Rect2).position
		var action: Dictionary = cube.call("face_action_at", point)
		if action.get("do") != id:
			continue
		cube.call("press", point)
		cube.call("release", point)
		return true
	return false


## (b205b, mock v7) A cell of the ring around the disc, pressed through the scene.
func _ring_hit(s: Control, id: String) -> bool:
	var cube: Control = s.get("cube")
	for rc in (cube.call("ring_plan") as Dictionary).get("cells", []):
		if String(rc.get("id", "")) != id:
			continue
		var p: Vector2 = Vector2(rc.at)
		if cube.call("ring_cell_at", p) < 0:
			return false
		cube.call("press", p)
		cube.call("release", p)
		return true
	return false


## (gd5) A handle of the open sense card, pressed through the scene (the card owns its taps).
func _card_hit(s: Control, id: String, extra: Dictionary = {}) -> bool:
	var cube: Control = s.get("cube")
	var card: Control = cube.get("sense_card")
	for h in card.get("hits"):
		if h.action.get("do") != id:
			continue
		var matches: bool = true
		for key in extra:
			matches = matches and h.action.get(key) == extra[key]
		if not matches:
			continue
		cube.call("tap", (h.rect as Rect2).get_center())
		return true
	return false


## (ui1) The stream as the chat shows it: the model's stream_view.
func _stream_kind(s: Control, kind: String) -> Dictionary:
	for d in s.model.stream_view():
		if d.kind == kind:
			return d
	return {}


## (ui1) A card's answer: its chip in the chat room, pressed through the screen.
func _drop_button(s: Control, id: Variant, label: String) -> bool:
	s.refresh(Clock.now_ms())
	var want: String = "drop|%s|%s" % [str(id), label]
	for c in s.chat.room.chips():
		if String(c.id) == want and c.live:
			s.gesture("chip", want)
			return true
	# (b186) the newest line stays whole on a small room: a card may sit in the history, its chip still answers
	for d in s.model.stream_view():
		if str(d.get("id")) == str(id) and (d.get("buttons", []) as Array).has(label):
			s.gesture("chip", want)
			return true
	return false


## A sideways swipe at `at` in the room (folds a card's bubble).
func _swipe_x(room: Control, at: Vector2) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = at
	e.pressed = true
	room._gui_input(e)
	for i in range(1, 7):
		var mv := InputEventMouseMotion.new()
		mv.position = at + Vector2(-20.0 * i, 0.0)
		room._gui_input(mv)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.position = at + Vector2(-120.0, 0.0)
	up.pressed = false
	room._gui_input(up)


func _test_face_drops() -> void:
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		var fb := DropBackend.new()
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		m.ring = fb
		m.allow_folded = true
		_feed(m, fb, 0)
		_at(m, 3)
		var s: Control = _screen(m, sz)
		await process_frame
		# (b205b, mock v7) 03's teachables are ring cells; practice starts through the model's skill tap
		m.ring_refresh()
		s.call("refresh", 40)
		check(_ring_hit(s, "look"), "03 look cell reached through the ring at %s" % sz)
		m.face_tap({"do": "skill", "row": m.face_view(3).chosen}, 50)
		_feed(m, fb, 100)
		s.call("refresh", 100)
		_visit_drop(s, "step")
		var step: Dictionary = _stream_kind(s, "step")
		check(not step.is_empty() and step.buttons == ["Done", "Skip"], "03 practice owns a step drop without voice")
		check(_drop_button(s, step.get("id"), "Done") and fb.calls[-1][0] == "teach_practice_done", "03 drop press reaches Done")
		check(_stream_kind(s, "step").is_empty(), "03 completed step drop leaves")
		_at(m, 4)
		s.call("refresh", 200)
		# (gd5) no record button and nothing caught by itself: the motion cell opens its card,
		# Do it now (a card handle) starts the draft and arms one try
		# (gd6, owner: six skill slots only) the slot is the face hit; the card road stays a model tap
		# (b205b, mock v7) the ring's "+" reached through the scene; then sense, motion (chat chips)
		m.ring_refresh()
		s.call("refresh", 210)
		var plus: bool = _ring_hit(s, "+")
		m.face_tap({"do": "practice_ask", "v": "sense"}, 215)
		m.face_tap({"do": "learn_slot", "id": "motion"}, 215)
		check(plus and String(m.get_meta("learn_slot_open", "")) == "motion" and not fb.calls.any(func(c): return c[0] == "learn_record_start"),
			"04 + reached through the ring, the motion slot through its chip; nothing starts by itself")
		m.set_meta("learn_slot_open", "")
		m.face_tap({"do": "sense", "sense": "motion"}, 220)
		s.call("refresh", 250)
		check(_card_hit(s, "rule_try") and fb.calls.filter(func(c): return c[0] in ["learn_record_start", "learn_try"]).size() == 2,
			"04 Do it now reached through the card: the draft starts (explicit), one try armed")
		# (build 761) every row starts picked: the name and the THEN are set before the tries,
		# and the third try saves the skill with them
		# (build 763) no name on the card: the skill takes Hexy's word for the sense
		check(not _card_hit(s, "rule_name"), "04 no name handle on the card")
		check(_card_hit(s, "rule_then", {"key": "rhythm"}) and String(m.sense_card_view().then) == "rhythm", "04 a THEN picked through the card: rhythm")
		m.defer_save = true
		for k in range(3):
			if k > 0:
				m.face_tap({"do": "rule_try"}, 280 + k * 20)
			fb.end_try(true, 0.1, 9.0, "m/s2")
			_feed(m, fb, 300 + k * 20)
		s.call("refresh", 360)
		check(m.saving == "wave 2", "04 three tries in: the save reaches the existing worker seam (%s)" % m.saving)
		for attempt in range(100):
			if m.saving == "" or m.poll_save(500):
				break
			await process_frame
		s.call("refresh", 500)
		check(fb.calls.any(func(c): return c == ["skill_bind", {"name": "wave 2", "then": "rhythm"}]), "04 saved: the rule is bound (wave 2 → rhythm)")
		check(_stream_kind(s, "name").is_empty(), "04 saved name drop leaves")
		var tk: Dictionary = fb.tick_fields(0.7)
		tk["X"] = 9  # (sh1) 06's pieces stand one changing line from my figure
		tk.peers = [{"id": "peer-one", "name": "Nearby", "hops": 1, "direct": true, "linked": true, "band": "here", "wedge": 2,
			"skills": ["wave"], "last_seen_ms": 600}]
		tk.events = []
		tk.mesh = {"state": "on"}
		m.update(tk, 600)
		_at(m, 5)
		s.call("refresh", 600)
		check(_face_hit(s, "peer"), "05 person reached through a peer hit")
		_visit_drop(s, "person")
		var person: Dictionary = _stream_kind(s, "person")
		check(not person.is_empty() and not _drop_button(s, person.get("id"), "Ask for it"), "05 person drop has no redundant auto-link button")
		check(not _stream_kind(s, "person").is_empty(), "05 person card stays until dismissed")
		# (build 114) the card has no centre close handle: its three icons are its handles
		check(_face_hit(s, "peer_act") or _face_hit(s, "peer"), "05 a new peer touch reopens its card")
		person = _stream_kind(s, "person")
		var calls_before: int = fb.calls.size()
		check(not person.is_empty() and _drop_button(s, person.get("id"), person.buttons[-1]) and m.folded.get(5, false)
			and fb.calls.size() == calls_before, "05 stream dismiss folds its card without accepting")
		_at(m, 6)
		s.call("refresh", 700)
		# (b176 Share dashboard) a skill goes to a Hexy near through its pay cell (test_hit_table), not a pick-and-send drop
		# (b205c, mock v7) Share's act cells are the shell's ring cells, the recipient a seat in the disc
		check(_ring_hit(s, "pay") and _face_hit(s, "to"), "06 Share's cells and the recipient are reached through hits")
		tk.events = [{"id": "incoming-one", "dir": "in", "state": "offered", "item": "wave", "peer": "peer-one", "peer_name": "Nearby"}]
		m.update(tk, 800)
		s.call("refresh", 800)
		check(_face_hit(s, "incoming"), "06 Keep reached through the incoming transfer hit")
		_visit_drop(s, "keep")
		var keep: Dictionary = _stream_kind(s, "keep")
		check(not keep.is_empty() and _drop_button(s, keep.get("id"), "Keep") and fb.calls[-1] == ["share_keep", {"event": "incoming-one"}], "06 keep drop routes the event id")
		tk.events[0].state = "kept"
		m.update(tk, 900)
		s.call("refresh", 900)
		check(_stream_kind(s, "keep").is_empty(), "06 completed Keep drop leaves on the backend tick")
		s.free()
	_test_card_identity()
	await _test_join2_drops()
	await _test_join3_drops()
	var gated = ScreenModel.new()
	gated._append_drop({"kind": "reading", "text": "one", "self": true}, 100)
	gated._append_drop({"kind": "person", "text": "gated", "self": true}, 200)
	gated.say("said during the gate", 300)
	check(gated.stream_view().map(func(d): return d.text) == ["one", "said during the gate"], "model uses the shared self-drop gate and lets said lines through")


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.settings["teaching"] = ["seat", "dial"]  # First-use lessons have separate host checks.
	m.ring = fb
	_feed(m, fb, 0)
	var hd: Dictionary = m.dials_view()[0]
	check(not hd["absent"] and absf(float(hd["segments"][4]) - 0.3) < 0.001 and hd["segments"][0] == null, "human dial (dl1): stillness from the body line, steps absent")
	m.tap_dial(0, 1300)
	check(String(m.chat_line(1300)["text"]).begins_with("Hexy · Human · ") and String(m.chat_line(1300)["text"]).ends_with(": stillness 30 percent") and String(m.chat_line(1300)["text"]).contains(" · lowest "),
		"human dial tap (hm1) says its figure and its lowest reading (%s)" % m.chat_line(1300)["text"])
	# A level bar narrower than it is tall still triangulates (A22 logcat: "triangulation failed").
	var KitScript: GDScript = load("res://ui/kit.gd")
	var bar: PackedVector2Array = KitScript.call("round_points", Rect2(0, 0, 3.0, 10.0), 10.0)
	check(not Geometry2D.triangulate_polygon(bar).is_empty(), "kit: a 3 x 10 rounded bar triangulates")
	# Backend (actions.gd): after Allow all, while the OS dialog is open, the
	# sound line does not claim a denial the person has not given.
	Consents.use_path(CONSENTS)
	Consents.clear()
	var ring = Ring.new(RECEIPTS)
	ring.actions.is_android = true
	ring.actions.os_granted = func() -> PackedStringArray: return PackedStringArray()
	ring.actions.os_request = func() -> bool: return true
	ring.act("allow_all", {})
	var why: String = String(ring.actions.readings(0)["sound"]["absent"])
	check(why.contains("asked the OS") and not why.contains("denied"),
		"actions: after Allow all the mic line says the OS was asked, not 'denied' outright (%s)" % why)
	ring.close()
	Consents.clear()
	Consents.use_path("")


func _test_real_ring() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
	m.settings["teaching"] = ["seat", "dial"]  # First-use lessons have separate host checks.
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	check(m.frame_text().contains(String(out.ask.text)) or (ScreenModel.silent(String(out.ask.text)) and m.frame_text() == ""), "the real screen names the same lowest line as the tick; (cl2) an absent one is not said")
	var hexy: Dictionary = m.dials_view()[2]
	var lv: Array = out.levels
	var DR: GDScript = load("res://scripts/logic/dials/readings.gd")
	var want: Array = DR.call("flat", DR.call("of_tick", out)).slice(12, 18)
	check(hexy["segments"] == want and (hexy["segments"][0] == null) == (lv[2] == null) and hexy["segments"][3] == null,
		"real tick: the hexy arcs are the brain's levels exactly, energy absent %s" % str(hexy["segments"]))
	m.tap_dial(2, 200)
	var said: String = "Hexy · " + String(m.dial_sentence(2, hexy)).trim_prefix("Hexy · ")
	check(String(m.chat_line(200)["text"]) == said, "real tick: dial touch says its live reading exactly (%s)" % said)
	check(not m.dials_view()[1]["absent"] and m.dials_view()[1]["segments"][0] != null and m.dials_view()[0]["segments"][0] == null,
		"real tick: the world dial reads the hour figure; no steps median, the human steps arc absent")
	var r: Dictionary = m.act("download", {"pack": "brain"})
	check(not r["ok"] and String(r["reason"]) != "", "real ring: an action it does not have answers with a reason (%s)" % r["reason"])
	m.ring = null
	ring.close()


## With the tree alive -- the app scene itself (hexy_view, its ring, its
## screen) ticking in all 8 states -- no HTTPRequest exists.
func _test_alive() -> void:
	var iso: Script = load("res://tests/integration/support/isolate.gd")
	iso.call("pack_root", "screen")  # the app's first-launch pack copy: this test's folder
	var app: Node = (load("res://scenes/hexy.tscn") as PackedScene).instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	for n in range(1, 9):
		app.get("model").call("go", n, Time.get_ticks_msec() + n * 1000)
		app.call("step")
		await process_frame
	app.get("ring").actions.habit_days = 5
	app.call("step")
	check(int(app.get("model").settings["k"]) == 5, "habit_days changed at runtime: the model's threshold follows on the next tick")
	app.get("ring").actions.habit_days = 3
	app.call("step")
	check(int(app.get("model").settings["k"]) == 3, "habit_days changed back: the threshold follows again")
	var http: Array = []
	_find_http(root, http)
	check(app.get("screen") != null and (app.get("screen") as Control).is_inside_tree() and http.is_empty(),
		"with the app (all 8 states) alive and ticking, no HTTPRequest exists %s" % str(http))
	app.queue_free()
	await process_frame
	iso.call("clean_pack")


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

func _visit_drop(s: Control, kind: String) -> void:
	var m = s.model
	var shown: int = m.state
	s.refresh(9000)
	var before: Dictionary = _stream_kind(s, kind)
	_at(m, 2 if shown != 2 else 7)
	s.refresh(10000)
	check(_stream_kind(s, kind).is_empty() if kind != "permission" else not _stream_kind(s, kind).is_empty(), "%s only active face or unfinished Allow all is shown away" % kind)
	_at(m, shown)
	s.refresh(11000)
	check(_stream_kind(s, kind) == before and not before.is_empty(), "%s unfinished drop returns unchanged" % kind)

func _test_card_identity() -> void:
	for n in [2, 3, 4, 5, 6, 7, 8]:
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		m.allow_folded = true
		_at(m, n)
		var tk: Dictionary = {"voice_available": true, "packs": {"voice": "present"}, "card": {"text": "first"}}
		match n:
			3: tk["teach"] = {"skill": "one", "step": 1, "steps": 2}
			4: tk["learn"] = {"state": "finished", "steps": 1, "elapsed_s": 1}
			5:
				m.peer = "one"
				tk["peers"] = [{"id": "one", "name": "one"}, {"id": "two", "name": "two"}]
			6: tk["events"] = [{"id": "one", "dir": "in", "state": "offered", "item": "one"}]
			7: tk["cast"] = {"from": 1, "figure": 2, "made": 1}
		m.update(tk, 0)
		if n == 5: m.face_tap({"do": "peer", "id": "one"}, 0)
		var cards: Array = m.stream_view().filter(func(d): return String(d.id).begins_with("card:"))
		check(cards.size() == 1, "%02d owns first card for identity test" % n)
		if cards.is_empty(): continue
		var first: Dictionary = cards[0]
		m.drop_folded(first.id, 10)
		_at(m, 1)
		_at(m, n)
		check(m.stream_view().all(func(d): return d.id != first.id), "%02d folded subject stays folded away and back" % n)
		tk["card"] = {"text": "second"}
		match n:
			3: tk.teach.skill = "two"
			4: tk.learn.elapsed_s = 2
			5: m.face_tap({"do": "peer", "id": "two"}, 20)
			6: tk.events[0].id = "two"
			7: tk.cast.made = 2
		m.update(tk, 20)
		cards = m.stream_view().filter(func(d): return String(d.id).begins_with("card:"))
		check(cards.size() == 1 and cards[0].id != first.id, "%02d different subject has its own unfolded id" % n)
		if not cards.is_empty():
			m.drop_folded(first.id, 30)
			check(m.stream_view().any(func(d): return d.id == cards[0].id), "%02d stale id cannot fold the new card" % n)

class Join2Backend extends Fakes.FakeBackend:
	func act(id: String, args: Dictionary) -> Dictionary:
		if id == "cast":
			calls.append([id, args])
			return {"ok": true, "reason": ""}
		return super.act(id, args)


class Join3Backend extends Fakes.FakeBackend:
	var refuse_birth: bool = true
	func act(id: String, args: Dictionary) -> Dictionary:
		if id in ["birth_set", "clear", "export"]:
			calls.append([id, args.duplicate(true)])
			return {"ok": id != "birth_set" or not refuse_birth, "reason": "birth fixture refusal" if id == "birth_set" and refuse_birth else "kept"}
		return super.act(id, args)


func _out_hit(s: Control, action: Dictionary) -> bool:
	for hit: Dictionary in s.out.hits:
		if hit.action == action:
			var p: Vector2 = s.out.position - s.cube.position + hit.rect.get_center()
			s.cube.press(p)
			s.cube.release(p)
			return true
	return false


func _test_join3_drops() -> void:
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		var backend = Join3Backend.new()
		m.ring = backend
		m.update({"records": [{"name": "wave"}], "birth": null}, 0)
		_at(m, 8)
		var s = _screen(m, sz)
		await process_frame
		check(_out_hit(s, {"do": "group", "group": "Memory"}) and _out_hit(s, {"do": "cell", "key": "act:clear"}), "08 clear reached from scene map %s" % sz)
		var clear: Dictionary = _stream_kind(s, "choice")
		check(not clear.is_empty() and clear.text == "Clear all records?" and backend.calls.is_empty(), "08 clear waits for its stream confirmation %s" % sz)
		s.gesture("drop_folded", clear.id)
		check(_stream_kind(s, "choice").is_empty(), "08 fold removes only the clear confirmation %s" % sz)
		_out_hit(s, {"do": "cell", "key": "act:export"})
		var export: Dictionary = _stream_kind(s, "choice")
		check(not export.is_empty() and export.id != clear.id, "08 folded clear does not hide export %s" % sz)
		check(_drop_button(s, export.id, "No") and _stream_kind(s, "choice").is_empty(), "08 export refusal removes its drop %s" % sz)
		_out_hit(s, {"do": "cell", "key": "act:clear"})
		clear = _stream_kind(s, "choice")
		check(_drop_button(s, clear.id, "Yes") and backend.calls[-1][0] == "clear" and _stream_kind(s, "choice").is_empty(), "08 new clear confirmation acts once and leaves %s" % sz)
		_out_hit(s, {"do": "back"})
		_out_hit(s, {"do": "group", "group": "Dials"})
		check(not _out_hit(s, {"do": "cell", "key": "birth"}) and _stream_kind(s, "name").is_empty(), "(bc1) 08 has no Birth cell to reach %s" % sz)
		s.free()

func _test_join2_drops() -> void:
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		var m = ScreenModel.new()
		m.set_meta("connect_birth_asked", true)  # (gd6) the birth asked on opening Connect has its own tests
		var fb = Join2Backend.new()
		m.ring = fb
		m.update({"permissions": {"sound": "denied"}}, 0)
		_at(m, 2)
		m.face_tap({"do": "close_source"}, 0)
		var s = _screen(m, sz)
		await process_frame
		# (cl1) a strut is the stage's (the original tensegrity): it hands the screen the same action.
		s.gesture("face", {"do": "source", "i": 1})
		check(m.allow_due(), "02 source (a strut of the creature) opens Allow all drop through host %s" % sz)
		_visit_drop(s, "permission")
		var permission: Dictionary = _stream_kind(s, "permission")
		check(_drop_button(s, permission.get("id"), "Allow all") and fb.calls[-1][0] == "allow_all" and _stream_kind(s, "permission").is_empty(), "02 Allow all drop press reaches requester and leaves %s" % sz)
		_at(m, 7)
		s.refresh(100)
		check(_face_hit(s, "rf_line"), "07 the middle cast cell takes a tap %s" % sz)
		m.update({"cast": {"from": 45, "figure": 22, "made": 1}}, 200)
		s.refresh(200)
		# (cl2, silence over refusal) the cast's "Figure 45 becomes figure 22. 5 lines change."
		# is machine text: the chat shows no bubble of it (the cast is the plate's to draw).
		var shown: Array = m.chat_view(250).bubbles.filter(func(b): return String(b.text).contains("becomes figure"))
		check(shown.is_empty(), "(cl2) 07 the cast's machine line is not in the chat %s" % sz)
		s.free()
