extends SceneTree
## OWN TEST (s6 screen): THE SCREEN (ui/screen.gd over
## scripts/integration/screen_model.gd), headless, against the owner's
## prototype (apps/hive/src/views/playground/design/engine.ts, extras.ts,
## interface.css).
##   projection  the CSS 3D math: at each of the 6 face positions the four
##               corners of the active face sit at the face square (scale 1)
##               in the places the prototype draws them, the far four at
##               1400 / (1400 + edge); the face quads; backface culling
##   edge        cube edge = 0.94 x min(w, h - 24 u), capped at w - 30 u
##   navigate    the prototype's gestures and ADJ table reach all 8 states;
##               a turn is a rotation that ends exactly on the target face's
##               ROT; a move during the turn is ignored
##   core        the built 3D brain: 12 tips, 6 struts, 24 cords,
##               equal rest edges, each tip on 4 cords + 1 strut
##   absent      with the ring holding nothing: dials dashed '—' (each face's
##               absent drawing and words, its taps and its backend checks are
##               tests/integration/test_face_<key>.gd's, moved by wire-s)
##   actions     every prototype tap target has a handler (in the model or in a
##               face file under scripts/integration/model/); act() with no
##               ring says not built; with a backend the prompt calls act()
##   fit         nothing outside the viewport at 400 x 890, 1080 x 2408
##               (720 x 1605) and Fold-like 906 x 1088, in all 8 states
##   real        a real ring tick: the hexy dial reads X (07's pair and 01's pack
##               line on a real tick are test_face_reflect's and test_face_hexy's)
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

## Where the prototype draws the active face's corners (read off its
## rendering of interface.json): position -> [TL, TR, BL, BR] bits.
const PROTO_CORNERS: Dictionary = {
	0: ["101", "100", "111", "110"],
	1: ["111", "110", "011", "010"],
	2: ["101", "111", "001", "011"],
	3: ["100", "101", "000", "001"],
	4: ["110", "100", "010", "000"],
	5: ["011", "010", "001", "000"],
}


var failed: bool = false


func _initialize() -> void:
	ConfigScript.forget()
	ConfigScript.save_path = CFG
	_clean()
	_test_projection()
	_test_edge_rule()
	_test_navigation()
	_test_turn()
	_test_core()
	_test_absent()
	_test_actions()
	_test_fit()
	_test_gestures()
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


func _test_projection() -> void:
	var h: float = 188.0
	var c: Vector2 = Vector2(200, 300)
	var p: float = 1400.0
	var far_scale: float = p / (p + 2.0 * h)
	for pos in range(6):
		var rot: Vector2 = ScreenModel.ROT[pos]
		var near: Dictionary = {}
		var ok_far: bool = true
		for xyz in ScreenModel.corner_order():
			var pr: Vector3 = CubeView.project_unit(xyz, rot, h, c, p)
			if ScreenModel.on_face(pos, xyz):
				near[ScreenModel.node_at(xyz)] = pr
			else:
				ok_far = ok_far and absf(pr.z - far_scale) < 1e-4
		var want: Array = PROTO_CORNERS[pos]
		var spots: Array[Vector2] = [c + Vector2(-h, -h), c + Vector2(h, -h), c + Vector2(-h, h), c + Vector2(h, h)]
		var ok_near: bool = near.size() == 4
		for i in range(4):
			var pr2: Variant = near.get(want[i])
			ok_near = ok_near and pr2 != null and Vector2((pr2 as Vector3).x, (pr2 as Vector3).y).distance_to(spots[i]) < 1e-3 \
				and absf((pr2 as Vector3).z - 1.0) < 1e-5
		check(ok_near, "projection: at %s (%s) the active face's corners TL TR BL BR = %s at the face square, scale 1"
			% [ScreenModel.POSITIONS[pos], ScreenModel.POS_KEY[pos], str(want)])
		check(ok_far, "projection: at %s the far four corners at scale 1400 / (1400 + edge) = %.4f" % [ScreenModel.POSITIONS[pos], far_scale])
		var quad_ok: bool = true
		for f in range(6):
			var front: bool = CubeView.facing(f, rot, h, p)
			quad_ok = quad_ok and front == (f == pos)
		check(quad_ok, "projection: at rest on %s only that face faces the viewer (backface hidden)" % ScreenModel.POSITIONS[pos])
	# The face transform: interface.css .top = rotateX(90deg) translateZ(half) puts the top face up.
	var top_c: Vector3 = CubeView.face_point(0, Vector2.ZERO)
	check(top_c.distance_to(Vector3(0, -1, 0)) < 1e-5 and CubeView.face_point(2, Vector2.ZERO).distance_to(Vector3(-1, 0, 0)) < 1e-5,
		"projection: .top sits at y -half, .left at x -half (interface.css:40-45)")
	# Mid-turn front -> left: two faces face the viewer.
	var mid: Vector2 = Vector2(0, 45)
	check(CubeView.facing(1, mid, h, p) and CubeView.facing(2, mid, h, p) and not CubeView.facing(4, mid, h, p),
		"projection: half way front -> left both front and left face the viewer, right does not")


func _test_edge_rule() -> void:
	check(is_equal_approx(CubeView.cube_edge(400, 652, 1.0), 370.0), "edge: 400 x 652 scene -> 0.94 x 400 = 376 capped at 400 - 30 = 370")
	check(is_equal_approx(CubeView.cube_edge(906, 500, 1.0), 0.94 * (500 - 24)), "edge: a wide scene -> 0.94 x (h - 24)")
	for sz in SIZES:
		var m = ScreenModel.new()
		m.update(Fakes.nothing(), 0)
		_at(m, 3)
		var s: Control = _screen(m, sz)
		var cube: Control = s.get("cube")
		var uu: float = float(s.get("u"))
		var want: float = minf(0.94 * minf(cube.size.x, cube.size.y - 24.0 * uu), cube.size.x - 30.0 * uu)
		var ctr: Vector2 = cube.get("centre")
		check(is_equal_approx(float(cube.get("edge")), want) and ctr.distance_to(cube.size / 2.0) < 0.01,
			"edge at %s: %.1f, centred in the scene" % [str(sz), want])
		s.free()


func _test_navigation() -> void:
	# ADJ: each position's four swipe neighbours are its four adjacent faces.
	var adj_ok: bool = true
	for p in range(6):
		var seen: Dictionary = {}
		for q in ScreenModel.ADJ[p]:
			adj_ok = adj_ok and int(q) != p and ScreenModel.NORMAL[int(q)].dot(ScreenModel.NORMAL[p]) == 0.0
			seen[int(q)] = true
		adj_ok = adj_ok and seen.size() == 4
	check(adj_ok, "ADJ (engine.ts:28-35): four distinct adjacent faces per position")
	check(ScreenModel.edge_pairs().size() == 12, "12 edges from ADJ (engine.ts:248-251)")
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	var reached: Dictionary = {m.state: true}
	var t: int = 1000
	var steps: Array = [["swipe", Vector2(100, 0), 4], ["swipe", Vector2(100, 0), 6], ["swipe", Vector2(0, 100), 2],
		["swipe", Vector2(0, -100), 7], ["double", null, 3], ["double", null, 5], ["gear", null, 8], ["gear", null, 5],
		["centre", null, 1]]
	var ok: bool = m.state == 1
	for st in steps:
		t += 1000
		match String(st[0]):
			"swipe":
				m.swipe((st[1] as Vector2).x, (st[1] as Vector2).y, t, 1.0)
			"double":
				m.double_tap(t)
			"gear":
				m.gear(t)
			"centre":
				m.centre_tap(t)
		reached[m.state] = true
		ok = ok and m.state == int(st[2])
		if not ok:
			print("  at %s expected %d got %d" % [str(st), int(st[2]), m.state])
	check(ok and reached.size() == 8, "gestures reach all 8: 01 >> 04 >> 06 v 02 ^ 07 ×2 03 ×2 05 gear 08 gear 05 centre 01")
	# Live <-> Reflect, Teach <-> Share, Learn <-> Connect flips.
	_at(m, 2)
	m.swipe(0, 100, 50000, 1.0)
	var a: int = m.state
	m.turn_until_ms = 0
	m.swipe(80, 0, 60000, 1.0)
	var b: int = m.state
	check(a == 7 and b == ScreenModel.ADJ[5][0] + 2, "time from 02 -> 07; giving from 07 (bottom) -> ADJ[bottom][0] = left (%02d)" % b)
	_at(m, 3)
	check(not m.swipe(39, 0, 70000, 1.0) and m.state == 3, "a 39 px drag is not a move (screen.cube.hit 40 px)")
	for n in range(1, 9):
		m.turn_until_ms = 0
		m.key(n, 80000 + n * 1000)
		check(m.state == n, "key %d jumps to %02d" % [n, n])


func _test_turn() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	m.swipe(100, 0, 1000, 1.0)
	var target: Vector2 = ScreenModel.ROT[2]
	var mid: Vector2 = m.orientation(1000 + 325)
	check(m.state == 4 and m.orientation(1000).is_equal_approx(ScreenModel.ROT[1]), "turn starts at the old face's ROT (front 0, 0)")
	check(mid.y > 0.0 and mid.y < target.y and mid.x == 0.0, "half way the cube is between: rotateY %.1f of %.0f" % [mid.y, target.y])
	check(m.orientation(1000 + 650) == target and m.orientation(5000) == target, "the turn ends exactly on the target face's ROT (0, 90)")
	check(absf(ScreenModel.cubic_bezier(0.5, 0.2, 0.75, 0.25, 1.0) - 0.9295) < 0.002, "easing cubic-bezier(0.2, 0.75, 0.25, 1)")
	check(not m.swipe(100, 0, 1300, 1.0) and m.state == 4, "a move during the 0.65 s turn is ignored")
	check(not m.go(2, 1400) and m.state == 4, "a key during the turn is ignored")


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
			for r in cube.call("element_rects"):
				if not vpr.encloses(Rect2((r as Rect2).position + cube.position, (r as Rect2).size)):
					bad.append("%02d cube %s" % [n, str(r)])
			var f: Control = cube.get("core_face") if n == 1 else (cube.get("face") if n <= 7 else null)
			if f != null:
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
			var title: Control = s.get("title_label")
			if not vpr.encloses(Rect2(title.position, title.size)):
				bad.append("%02d title" % n)
		check(bad.is_empty(), "fit at %s: nothing outside the viewport in all 8 states %s" % [str(sz), str(bad.slice(0, 4))])
		s.free()


func _test_gestures() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 3)
	var s: Control = _screen(m, SIZES[0])
	s.call("refresh", 1000)
	var cube: Control = s.get("cube")
	var c: Vector2 = cube.get("centre") + Vector2(150, 150)
	cube.call("press", c, 1000)
	cube.call("release", c + Vector2(0, -80), 1100)
	check(m.state == 7, "a real press / release on the scene: swipe up from 03 (side) -> bottom 07 (%02d)" % m.state)
	_at(m, 2)
	s.call("refresh", 2000)
	var corners: Array = cube.call("corners_now")
	var tl: Dictionary = corners.filter(func(cc): return cc["bits"] == "101")[0]
	cube.call("press", tl["at"], 3000)
	cube.call("poll_hold", 3700)
	check(m.held_corner == "101" and (m.cube_view(3700)["edges"] as Array).filter(func(e): return e["held"]).size() == 3,
		"holding a corner 600 ms: its three edges bright")
	cube.call("release", tl["at"], 3800)
	check(m.held_corner == "", "release restores")
	cube.call("press", tl["at"], 4000)
	cube.call("release", tl["at"], 4050)
	check(String(m.chat_line(4050)["text"]) == "Hexy · " + String(ScreenModel.NODES["101"]["tap"]), "a corner tap says its tap line")
	var dim: Dictionary = (m.cube_view(4100)["corners"] as Array).filter(func(cc): return not cc["on_face"])[0]
	m.tap_corner(String(dim["bits"]), 4100)
	check(String(m.chat_line(4100)["text"]).contains(" — on "), "a dim corner adds ' — on {its faces}'")
	var p: Vector2 = cube.get("content").position + Vector2(10, 10)
	cube.call("press", p, 5000)
	cube.call("release", p, 5020)
	cube.call("press", p, 5150)
	cube.call("release", p, 5170)
	check(m.state == 3, "a double tap on 02's face flips reach (engine.ts flipReach: to Learn unless on Learn) -> 03 (%02d)" % m.state)
	m.turn_until_ms = 0
	var dials: Control = s.get("dials")
	dials.call("press", dials.call("gear_centre"), 9000)
	dials.call("release", 9050)
	check(m.state == 8, "the gear opens 08")
	dials.call("press", dials.call("gear_centre"), 9100)
	dials.call("release", 9150)
	check(m.state != 8, "the gear again closes it")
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
	check(hd["absent"] and hd["note"] == "2/6 lines sensed", "human dial: absent with '2/6 lines sensed' under it")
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
