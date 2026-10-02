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
##   core        the tensegrity: 12 vertices (3 golden rectangles), 6 struts,
##               24 cords all of length ICO, each vertex on 4 cords + 1 strut
##   absent      with the ring holding nothing: every face's absent drawing
##               and words, dials dashed '—', no card (row kept), the chat
##               line the prototype's frame text
##   actions     every prototype tap target has a handler; a button with no
##               backend says its reason and changes nothing; with a backend
##               act() is called with the seam's ids and args
##   fit         nothing outside the viewport at 400 x 890, 1080 x 2408
##               (720 x 1605) and Fold-like 906 x 1088, in all 8 states
##   real        a real ring tick: the hexy dial and 07's pair read X
##   alive       the app scene ticking in all 8 states makes no HTTPRequest

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const CubeView = preload("res://ui/cube_view.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const CFG: String = "user://test_screen.cfg"
const RECEIPTS: String = "user://test_screen_receipts.json"
const SIZES: Array[Vector2] = [Vector2(400, 890), Vector2(720, 1605), Vector2(906, 1088)]
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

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


class FakeRing:
	extends RefCounted
	var calls: Array = []
	var ok: bool = true

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": ok, "reason": "" if ok else "busy: " + id}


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
	_test_real_ring()
	await _test_alive()
	_clean()
	quit(1 if failed else 0)


## The tick of a ring that has nothing: every field absent.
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
		m.update(_nothing(), 0)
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
	m.update(_nothing(), 0)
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
	m.update(_nothing(), 0)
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
	var v: Array[Vector3] = CubeView.ico_verts()
	check(v.size() == 12 and CubeView.STRUT_PAIRS.size() == 6 and CubeView.CORDS.size() == 24, "tensegrity: 12 nodes, 6 struts, 24 cords")
	var lens_ok: bool = true
	var deg: Array[int] = []
	deg.resize(12)
	for c in CubeView.CORDS:
		lens_ok = lens_ok and absf(v[int(c[0])].distance_to(v[int(c[1])]) - CubeView.ICO) < 1e-3
		deg[int(c[0])] += 1
		deg[int(c[1])] += 1
	var strut_ok: bool = true
	for s in CubeView.STRUT_PAIRS:
		strut_ok = strut_ok and absf(v[int(s[0])].distance_to(v[int(s[1])]) - CubeView.ICO) < 1e-3
		deg[int(s[0])] += 10
		deg[int(s[1])] += 10
	check(lens_ok and deg.all(func(d: int) -> bool: return d == 14), "tensegrity: every cord = ICO 110; each node on 4 cords and 1 strut")
	var rects: int = 0
	for axis in range(3):
		var zero: int = 0
		for p in v:
			if absf(p[axis]) < 1e-6:
				zero += 1
		if zero == 4:
			rects += 1
	check(rects == 3 and strut_ok, "tensegrity: 3 golden rectangles (4 vertices on each axis plane), struts their short sides")


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(_nothing(), 1000)
	var s: Control = _screen(m, SIZES[0])
	var dials: Array = m.dials_view()
	check(dials.all(func(d): return d["absent"] and d["label"] == "—" and d["needle"] == null), "absent: three dials dashed, '—', no needle")
	var want: Dictionary = {
		1: [ScreenModel.NO_BRAIN, "Download pack"], 2: ["no add-on granted", "Allow all"], 3: ["nothing taught yet", "Teach"],
		4: [ScreenModel.NO_RECORD_SENSE, "Allow all"], 5: ["no Hexy near"], 6: [ScreenModel.NO_SEND, "Connect"], 7: ["PAIR", "—"],
	}
	for n in range(1, 8):
		_at(m, n)
		s.call("refresh", 2000)
		var cube: Control = s.get("cube")
		var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
		var texts: String = " ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
		var ok: bool = true
		for w in want[n]:
			ok = ok and texts.replace(" ", "").contains(String(w).replace(" ", ""))
		check(ok, "absent %02d draws %s (%s)" % [n, str(want[n]), texts.left(90)])
		var card: Dictionary = m.card_view()
		check(not card["visible"] and not (s.get("chat").get("accept_button") as Button).visible,
			"absent %02d: no model, no card -- the row stays reserved" % n)
		var line: String = m.chat_line(2000)["text"]
		check(line == (NO_VOICE if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
			"absent %02d: the chat line is the frame text (%s)" % [n, line])
	_at(m, 7)
	var v7: Dictionary = m.face_view(7)
	check(v7["H"] == null and v7["X"] == null and (v7["neighbours"] as Array).all(func(nb): return not nb.has("bits")),
		"absent 07: both figures and the six neighbours dashed")
	_at(m, 8)
	s.call("refresh", 3000)
	check(String(m.face_view(8)["align"]) == "d —" and (s.get("out") as Control).visible and not bool(s.get("cube").call("element_rects").size()),
		"absent 08: 'd —', the panel up, the cube hidden")
	_at(m, 1)
	s.call("refresh", 4000)
	var tens: Dictionary = s.get("cube").get("core_view")
	check((tens["struts"] as Array).all(func(st): return st["absent"]), "absent 01: the struts dashed (no brain pack)")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(_nothing(), 0)
	# No backend: each button says its reason and changes nothing.
	var buttons: Array = [[1, {"do": "download", "pack": "brain"}, "not built: download"], [2, {"do": "allow"}, "not built: allow_all"],
		[4, {"do": "allow"}, "not built: allow_all"]]
	for b in buttons:
		_at(m, int(b[0]))
		var before: Dictionary = m.tick.duplicate(true)
		m.face_tap(b[1], 5000)
		check(String(m.chat_line(5000)["text"]).ends_with(String(b[2])) and m.state == int(b[0]) and m.tick == before,
			"%02d %s with no backend: '%s', nothing changes" % [int(b[0]), b[1]["do"], b[2]])
	check(m.act("download", {"pack": "brain"}) == {"ok": false, "reason": "not built: download"}, "act() with no ring: {ok false, 'not built: <id>'}")
	_at(m, 3)
	m.face_tap({"do": "jump", "n": 4}, 6000)
	check(m.state == 4, "03 Teach (data-jump) -> 04")
	_at(m, 6)
	m.face_tap({"do": "jump", "n": 5}, 7000)
	check(m.state == 5, "06 Connect (data-jump) -> 05")
	_at(m, 2)
	m.face_tap({"do": "install", "i": 0}, 8000)
	check(m.state == 6 and String(m.chat_line(8000)["text"]).contains("no Hexy near to give an add-on"), "02 + install -> 06, says why")
	_at(m, 2)
	check(m.face_tap({"do": "tile", "i": 5}, 9000).get("focus_prompt", false), "02 Prompt tile focuses the prompt")
	m.face_tap({"do": "tile", "i": 0}, 9000)
	check(m.chat_line(9000)["text"] == "Hexy · sight: — (no add-on granted)", "02 tile with no grant: '— (no add-on granted)'")
	m.face_tap({"do": "bar", "i": 1}, 9100)
	check(m.chat_line(9100)["text"] == "Hexy · sound: — (no add-on granted)", "02 bar with no grant")
	_at(m, 5)
	m.face_tap({"do": "ring", "ring": "room", "v": 0.56}, 9200)
	check(m.chat_line(9200)["text"] == "Hexy · ring room = 0.56", "05 ring tap")
	m.face_tap({"do": "me"}, 9300)
	check(m.chat_line(9300)["text"] == "Hexy · you; frame heading-up", "05 centre tap")
	_at(m, 7)
	m.face_tap({"do": "goto", "sec": "board"}, 9400)
	check(m.chat_line(9400)["text"] == "Hexy · board: — (journal empty)", "07 rail dot of an undrawn section: journal empty")
	m.face_tap({"do": "scroll", "by": 1}, 9500)
	check(m.section == 1 and String(m.face_view(7)["drawn"][m.section]) == "neighbours", "07 a vertical swipe scrolls to neighbours")
	m.face_tap({"do": "nbr", "need": "rest", "line": 4}, 9600)
	check(m.chat_line(9600)["text"] == "Hexy · rest: — (no brain pack)", "07 neighbour with no hexy: no brain pack")
	m.face_tap({"do": "hline", "who": "H", "i": 0}, 9700)
	check(m.chat_line(9700)["text"] == "Hexy · line 1: —", "07 a dashed line says —")
	_at(m, 1)
	m.face_tap({"do": "strut", "i": 3}, 9800)
	check(m.chat_line(9800)["text"] == "Hexy · rest: — (no brain pack)", "01 strut tap: '{need}: — (no brain pack)'")
	m.raise_card(9900)
	check(m.chat_line(9900)["text"] == NO_VOICE, "raise with no model: the no-voice line")
	var under: int = m.pos + 2
	m.face_tap({"do": "anchor"}, 9950)
	check(m.state == under, "01 an anchor tap leaves the core to the current face (engine.ts toggleCore)")
	# Every prototype tap id has a handler.
	var ids: Array = ["download", "allow", "jump", "raise", "strut", "anchor", "tile", "bar", "install", "dot", "match", "ring", "rec",
		"mark", "chip", "trace", "heading", "me", "peer", "pick", "to", "arrow", "state", "incoming", "goto", "scroll", "hline", "tri", "kw", "nbr", "say"]
	var src: String = FileAccess.get_file_as_string("res://scripts/integration/screen_model.gd")
	var missing: PackedStringArray = PackedStringArray()
	for id in ids:
		if not src.contains("\"%s\":" % id) and not src.contains("\"%s\", " % id):
			missing.append(id)
	check(missing.is_empty(), "every prototype tap id has a handler in face_tap %s" % str(missing))
	# 08: settings through setting_set, a value shown only when accepted.
	_at(m, 1)
	_at(m, 8)
	m.tap_fold("Connect")
	check(m.set_setting("discoverable on the mesh", true, 10000) == false and m.setting("discoverable on the mesh") == null
		and String(m.chat_line(10000)["text"]).ends_with("not built: setting_set"), "08 a switch with no backend: reason, value stays unknown")
	m.out_act({"do": "download", "pack": "voice"}, 10100)
	check(String(m.chat_line(10100)["text"]).ends_with("not built: download"), "08 Download with no backend says why")
	m.out_act({"do": "export"}, 10200)
	check(m.chat_line(10200)["text"] == "Hexy · nothing to export — no records", "08 export with no records")
	m.tap_dial(0, 10300)
	check(m.out_open == "Screen" and m.dial_who == "user", "08 a dial tap opens its thresholds (Screen · Dials)")
	m.close_config(10400)
	check(m.state == 1, "08 ✕ closes back to where it came from (01)")
	# With a backend.
	var fr := FakeRing.new()
	m.ring = fr
	_at(m, 1)
	m.face_tap({"do": "download", "pack": "brain"}, 11000)
	check(fr.calls.size() == 1 and fr.calls[0] == ["download", {"pack": "brain"}] and String(m.chat_line(11000)["text"]).contains("downloading"),
		"with a backend: Download pack -> act('download', {pack: brain})")
	_at(m, 2)
	m.face_tap({"do": "allow"}, 11100)
	check(fr.calls[-1] == ["allow_all", {}], "with a backend: Allow all -> act('allow_all')")
	fr.ok = false
	_at(m, 8)
	check(not m.set_setting("reduce motion", true, 11200) and String(m.chat_line(11200)["text"]).ends_with("busy: setting_set"),
		"a refused action says the backend's reason")
	fr.ok = true
	check(m.set_setting("reduce motion", true, 11300) and m.setting("reduce motion") == true and fr.calls[-1] == ["setting_set", {"key": "reduce motion", "value": true}],
		"an accepted setting is shown")
	m.send("hello", 11400)
	check(fr.calls[-1] == ["prompt", {"text": "hello"}] and m.chat_line(11400)["text"] == "Hexy · heard: hello", "send -> act('prompt'), line 'heard'")
	m.ring = null


## Every element inside the viewport, in all 8 states, at every size.
func _test_fit() -> void:
	for sz in SIZES:
		var m = ScreenModel.new()
		m.update(_nothing(), 0)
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
	m.update(_nothing(), 0)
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


func _test_real_ring() -> void:
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var hexy: Dictionary = m.dials_view()[2]
	check(not hexy["absent"] and (hexy["segments"] as Array).size() == 6, "real tick: the hexy dial reads X")
	check(hexy["note"] == ScreenModel.UNFED, "real tick at launch: the hexy dial is marked 'unfed since launch'")
	m.tap_dial(2, 200)
	check(String(m.chat_line(200)["text"]).ends_with("— unfed since launch"), "real tick: the hexy dial tap says unfed since launch")
	check(m.dials_view()[0]["absent"] and m.dials_view()[1]["absent"], "real tick: no add-on signal, human and world absent")
	var v7: Dictionary = m.face_view(7)
	check(v7["X"] != null and v7["X"]["name"] == out.name_X and int(v7["X"]["number"]) == int(out.number_X),
		"07 pair: X's King Wen number and name are the ring's (#%s %s)" % [str(out.number_X), str(out.name_X)])
	check(v7["H"] == null and (v7["neighbours"] as Array).all(func(nb): return nb.has("bits") and (int(nb["bits"]) ^ int(out.X)) == 1 << (int(nb["line"]) - 1)),
		"07: H absent; six neighbours of X, each one line flipped")
	var v1: Dictionary = m.face_view(1)
	check(bool(v1["absent"]) == (out.tier != "real"), "01: dashed with 'no brain yet' exactly while the brain tier is not real (%s)" % str(out.tier))
	var r: Dictionary = m.act("download", {"pack": "brain"})
	check(not r["ok"] and String(r["reason"]) != "", "real ring: an action it does not have answers with a reason (%s)" % r["reason"])
	m.ring = null
	ring.close()


## With the tree alive -- the app scene itself (hexy_view, its ring, its
## screen) ticking in all 8 states -- no HTTPRequest exists.
func _test_alive() -> void:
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
