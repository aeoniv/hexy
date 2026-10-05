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
const CreatureBall = preload("res://scripts/creature/creature_ball_3d.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const CFG: String = "user://test_screen.cfg"
const RECEIPTS: String = "user://test_screen_receipts.json"
const CONSENTS: String = "user://test_screen_consents.json"
const SIZES: Array[Vector2] = [Vector2(400, 890), Vector2(720, 1605), Vector2(906, 1088)]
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
	_test_dials()
	_test_actions()
	_test_fit()
	_test_gestures()
	_test_chat()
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
	var want: Dictionary = {"left": 6, "right": 4, "down": 2, "up": 7}
	var got: Dictionary = {}
	for d in want:
		var mm = ScreenModel.new()
		mm.update(Fakes.nothing(), 0)
		_at(mm, 3)
		mm.swipe((pushes[d] as Vector2).x, (pushes[d] as Vector2).y, 1000, 1.0)
		got[d] = mm.state
	check(got == want, "swipe from 03: pushed left -> 06, right -> 04, down -> 02, up -> 07 (%s) [25]" % str(got))
	# From 04 four swipes the same way: four distinct faces, never Share first, and back (no fixed flips).
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 4)
	var seen: Array = [m.state]
	for i in range(4):
		m.turn_until_ms = 0
		m.swipe(100, 0, 2000 + i * 1000, 1.0)
		seen.append(m.state)
	var distinct: Dictionary = {}
	for k in range(4):
		distinct[seen[k]] = true
	check(distinct.size() == 4 and seen[1] != 6 and seen[4] == 4, "from 04 four swipes one way visit four faces, never Share first, and come back to 04 (%s) [25]" % str(seen))
	_at(m, 3)
	check(not m.swipe(30, 0, 70000, 1.0) and m.state == 3, "a 30 px drag is not a move (movePx 40)")
	m.turn_until_ms = 0
	m.wheel(1, 71000)
	check(m.state == 7, "the wheel down pushes up: from 03 the face below, 07 (%02d)" % m.state)
	# Every state by fingers: pushes, the tap outside the face, the gear, the pinch.
	var mf = ScreenModel.new()
	mf.update(Fakes.nothing(), 0)
	var reached: Dictionary = {mf.state: true}
	var t: int = 80000
	for g in ["right", "right", "right", "right", "down", "up", "up", "outside", "pinch_out", "pinch_in", "gear", "gear"]:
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
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	m.swipe(100, 0, 1000, 1.0)
	var at0: Dictionary = m.turn_view(1000)
	var mid: Dictionary = m.turn_view(1000 + 190)
	check(m.state == 4 and at0["dir"] == "right" and at0["out"] == 3 and at0["inc"] == 4 and float(at0["frac"]) == 0.0,
		"turn: 03 -> 04 is one quarter turn pushed right, from 03 going out to 04 coming in (%s)" % str(at0))
	check(float(mid["frac"]) > 0.5 and float(mid["frac"]) < 1.0, "half way through the 380 ms the quarter is %.2f done (eased)" % float(mid["frac"]))
	check(m.turn_view(1000 + 380).is_empty() and m.orient == ScreenModel.Frame.quarter_of("right") and m.pos == 2,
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
	var length: float = brain.struts[0].basis.y.length()
	var equal: bool = true
	var attached: bool = true
	for member: MeshInstance3D in members:
		var rod_length: float = member.basis.y.length()
		equal = equal and is_equal_approx(rod_length, length)
		for sign_y: float in [-0.5, 0.5]:
			var endpoint: Vector3 = member.transform * Vector3(0, sign_y, 0)
			var found: int = -1
			for i in range(tips.size()):
				if tips[i].position.distance_to(endpoint) < 0.00001:
					found = i
			attached = attached and found >= 0
			if found >= 0:
				degree[found] += 1
	check(equal and attached and degree.all(func(d: int) -> bool: return d == 5), "built tensegrity: equal members and five attached edges per tip")
	brain.free()


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var dials: Array = m.dials_view()
	check(dials.all(func(d): return d["absent"] and d["label"] == "—" and d["needle"] == null), "absent: three dials dashed, '—', no needle")


func _test_dials() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	_feed(m, fb, 0)
	var s: Control = _screen(m, SIZES[0])
	var dials: Control = s.get("dials")
	dials.call("press", dials.call("centre", 0), 0)
	dials.call("release", 0)
	var t: int = Time.get_ticks_msec()
	check(int(m.dial_shown_now(t)) == 0 and int(dials.get("holding")) == 0 and (dials.get("vals") as Array).size() == 6
		and String((dials.get("vals") as Array)[2]) == "0.7", "dials: a tap shows the six values on the segments (the body line reads 0.7) [F1]")
	check(int(m.dial_shown_now(t + 4100)) == -1, "dials: and they go after 4 s")
	s.call("animate", t + 4100)
	check(int(dials.get("holding")) == -1, "dials: the band follows: no values after 4 s")
	var src: String = FileAccess.get_file_as_string("res://ui/dials_band.gd")
	check(not src.contains("⚙") and not src.contains("LONG_MS") and not src.contains("hold_dial") and not src.contains("note"),
		"dials: no glyph on the handle, no hold, no note under a dial")
	var h: RefCounted = dials.call("handle")
	check(int(h.get("mode")) == 0 and (h.get("size") as Vector2) == Vector2(40, 40) and (h.call("points") as PackedVector2Array).size() == 6,
		"dials: the in / out handle is the one hexagon handle, 40 x 40 [F4]")
	var rects: Array = dials.call("element_rects")
	check(rects.size() == 7, "dials: three rings, three labels and the handle are all it draws (%d)" % rects.size())
	s.free()
	var md = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk["dial_figures"] = {"me": null, "world": 5, "hexy": 12, "dials": {
		"human": {"distance": null, "lines": [], "mask": null},
		"world": {"distance": null, "lines": [], "mask": null},
		"hexy": {"distance": 3, "lines": [0, 3, 2], "mask": 9}}}
	tk["moving"] = 1
	md.update(tk, 0)
	var dv: Array = md.dials_view()
	check(dv[0]["absent"] and dv[1]["absent"] and not dv[2]["absent"] and int(dv[2]["needle"]) == 3
		and dv[2]["segments"] == [true, false, false, true, false, false] and String(dv[2]["marks"][0]) == "×",
		"dials: from dial_figures, no birth figure leaves human and world absent; hexy lit by the lines Hexy and the hour differ in, needle 3")
	md.tap_dial(0, 100)
	check(md.chat_line(100)["text"] == "Hexy · Human: — (no birth figure given)", "dials: the absent pair says why")
	md.tap_dial(2, 200)
	check(md.chat_line(200)["text"] == "Hexy · Hexy: Hexy · the hour, 3 lines apart" and md.dial_values(2) == ["≠", "=", "=", "≠", "=", "="],
		"dials: a pair's tap says its distance and shows which lines differ")


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	check(m.act("download", {"pack": "brain"}) == {"ok": false, "reason": "not built: download"}, "act() with no ring: {ok false, 'not built: <id>'}")
	# Every prototype tap id has a handler: in the model or in a face file under model/.
	var ids: Array = ["download", "allow", "jump", "raise", "strut", "anchor", "tile", "bar", "install", "dot", "match", "ring", "rec",
		"mark", "chip", "trace", "heading", "me", "peer", "pick", "to", "arrow", "state", "incoming", "goto", "scroll", "hline", "tri", "kw", "nbr", "say"]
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
	check(fr.calls[-1] == ["prompt", {"text": "hello"}] and m.chat_line(11400)["text"] == "Hexy · heard: hello", "send -> act('prompt'), line 'heard'")
	m.ring = null


## Every element inside the viewport, in all 8 states, at every size.
func _test_fit() -> void:
	for sz in SIZES:
		var m = ScreenModel.new()
		m.update(Fakes.nothing(), 0)
		var s: Control = _screen(m, sz)
		var bad: PackedStringArray = PackedStringArray()
		var vpr: Rect2 = Rect2(Vector2.ZERO, sz).grow(0.5)
		for n in range(1, 9):
			_at(m, n)
			s.call("refresh", 1000)
			var dials: Control = s.get("dials")
			for r in dials.call("element_rects"):
				if not vpr.encloses(Rect2((r as Rect2).position + dials.position, (r as Rect2).size)):
					bad.append("%02d dial %s" % [n, str(r)])
			var cube: Control = s.get("cube")
			var scene: Rect2 = Rect2(cube.position, cube.size).grow(0.5)
			for r in cube.call("element_rects"):
				if not scene.encloses(Rect2((r as Rect2).position + cube.position, (r as Rect2).size)):
					bad.append("%02d scene %s" % [n, str(r)])
			var f: Control = cube.get("core_face") if n == 1 else (cube.get("face") if n <= 7 else null)
			if f != null and n == 1:
				var fr: Rect2 = Rect2(Vector2.ZERO, f.size).grow(0.5)
				for it in f.get("items"):
					if not fr.encloses(it["rect"]):
						bad.append("%02d face %s %s" % [n, it["type"], str(it.get("text", ""))])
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
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	var s: Control = _screen(m, SIZES[0])
	s.call("refresh", 1000)
	var cube: Control = s.get("cube")
	var ctr: Vector2 = cube.get("centre")
	var inner: float = float(cube.get("inner"))
	var p: Vector2 = ctr + Vector2(0, inner + 20.0)
	cube.call("press", p, 1000)
	cube.call("release", p + Vector2(0, -80), 1100)
	check(m.state == 7, "a real press / release on the scene: swipe up from 03 (side) -> bottom 07 (%02d)" % m.state)
	_at(m, 2)
	s.call("refresh", 2000)
	var seat_at: Vector2 = ctr + Vector2(0, -float((cube.get("ring") as Dictionary)["r"]) * float(s.get("u")))
	cube.call("press", seat_at, 3000)
	cube.call("release", seat_at, 3050)
	check(String(m.chat_line(3050)["text"]).begins_with("Hexy · " + String(ScreenModel.NODES["111"]["tap"])),
		"a tap on the top seat (Heaven, the senses) says its part's line (%s)" % m.chat_line(3050)["text"])
	# Between the face's disc and the needs ring, half way between two seats: on nothing.
	var needs_px: float = float((cube.get("ring") as Dictionary)["needs"]) * float(s.get("u"))
	var off: Vector2 = ctr + Vector2.from_angle(deg_to_rad(22.5 - 90.0)) * (inner + needs_px) / 2.0
	cube.call("press", off, 4000)
	cube.call("release", off, 4020)
	check(m.state == 1, "a tap outside the face's disc, on no seat or link, goes to 01 (%02d)" % m.state)
	m.turn_until_ms = 0
	var dials: Control = s.get("dials")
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
	check(String(m.chat_line(Time.get_ticks_msec())["text"]) == "Hexy · heard: hi — not built: prompt" and prompt.text == "",
		"send: 'heard: hi' and the backend's absence; the field empties")
	s.free()


func _test_chat() -> void:
	var fb := Fakes.FakeBackend.new()
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		var m = ScreenModel.new()
		_feed(m, fb, 0)
		var s: Control = _screen(m, sz)
		var chat: Control = s.get("chat")
		var uu: float = float(s.get("u"))
		var line: Rect2 = chat.call("line_rect")
		var card: Rect2 = chat.call("card_rect")
		var prompt: Rect2 = chat.call("prompt_rect")
		var stream: Rect2 = chat.call("stream_rect")
		check(absf(chat.size.y - 176.0 * uu) < 0.5 and absf(prompt.size.y - 44.0 * uu) < 0.5 and absf(prompt.end.y - (176.0 - 10.0) * uu) < 0.5
			and line.end.y <= stream.position.y and stream.end.y <= prompt.position.y and stream.encloses(card)
			and absf(card.get_center().y - stream.get_center().y) < 0.5,
			"chat at %s: 176 high, the line, the stream's row with the card centred in it, the prompt 44 at the bottom" % str(sz))
		var c: Dictionary = m.card_view()
		var acc: Button = chat.get("accept_button")
		check(String(c["kind"]) == "permission" and acc.visible and not (chat.get("dismiss_button") as Button).visible
			and acc.size.y == 40.0 * uu and acc.size.x >= 76.0 * uu and card.encloses(Rect2(acc.position, acc.size)),
			"chat at %s: Allow all is the one card of a fresh start, its one hexagon button 76 x 40 inside it [F16]" % str(sz))
		s.free()
	var code: String = FileAccess.get_file_as_string("res://ui/chat_band.gd")
	check(not code.contains("round_rect(self, Rect2(accept_button") and not code.contains("round_rect(self, Rect2(dismiss_button") and code.contains("HexHandle"),
		"chat: the card's buttons are drawn as the hexagon handle, never a rounded box")


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	var hd: Dictionary = m.dials_view()[0]
	check(hd["absent"] and hd["note"] == "2/6 lines sensed", "human dial: absent, its note '2/6 lines sensed' kept for the chat (not drawn)")
	m.tap_dial(0, 1300)
	check(String(m.chat_line(1300)["text"]).begins_with("Hexy · Human: — (2/6 lines sensed; sight: no camera reader"), "human dial tap says why H is absent")
	# A level bar narrower than it is tall still triangulates (A22 logcat: "triangulation failed").
	var KitScript: GDScript = load("res://ui/kit.gd")
	var bar: PackedVector2Array = KitScript.call("round_points", Rect2(0, 0, 3.0, 10.0), 10.0)
	check(not Geometry2D.triangulate_polygon(bar).is_empty(), "kit: a 3 x 10 rounded bar triangulates")
	# Backend (actions.gd): after Allow all, while the OS dialog is open, the
	# sound line does not claim a denial the person has not given.
	Consents.set_path(CONSENTS)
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
	Consents.set_path("")


func _test_real_ring() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	check(m.frame_text().contains(String(out.ask.text)), "the real screen names the same lowest line as the tick")
	var hexy: Dictionary = m.dials_view()[2]
	check(not hexy["absent"] and (hexy["segments"] as Array).size() == 6, "real tick: the hexy dial reads X")
	check(hexy["note"] == ScreenModel.UNFED, "real tick at launch: the hexy dial is marked 'unfed since launch'")
	m.tap_dial(2, 200)
	check(String(m.chat_line(200)["text"]).ends_with("— unfed since launch"), "real tick: the hexy dial tap says unfed since launch")
	check(m.dials_view()[0]["absent"] and m.dials_view()[1]["absent"], "real tick: no add-on signal, human and world absent")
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
