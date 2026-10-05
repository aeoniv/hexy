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
const CreatureBall = preload("res://scripts/creature/creature_ball_3d.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const CFG: String = "user://test_screen.cfg"
const RECEIPTS: String = "user://test_screen_receipts.json"
const CONSENTS: String = "user://test_screen_consents.json"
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


## A test-only backend: the tick fields ring.gd / actions.gd emit, in their
## shapes, and an act() that moves a little state the way actions.gd does.
class FakeBackend:
	extends RefCounted
	var calls: Array = []
	var refuse: Dictionary = {}
	var teach: Variant = null
	var learn: Variant = null
	var mesh_on: bool = false

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if refuse.has(id):
			return {"ok": false, "reason": String(refuse[id])}
		match id:
			"allow_all":
				# (b6w) the grant comes, and the mesh starts by itself and links.
				mesh_on = true
				return {"ok": true, "reason": "asked the OS for the microphone; the answer comes from its dialog", "asked": ["sound"], "pending": ["sound"]}
			"teach_start":
				teach = {"state": "recording", "need": String(args.get("need", "")), "elapsed_s": 0.0, "senses": ["body"], "steps": 1}
				return {"ok": true, "reason": "recording (body)"}
			"teach_pause":
				teach["state"] = "paused"
				return {"ok": true, "reason": "paused: step 1 cut"}
			"teach_finish":
				teach["state"] = "finished"
				return {"ok": true, "reason": "1 steps recorded · what is this called?"}
			"teach_save":
				if String(args.get("name", "")).strip_edges() == "":
					return {"ok": false, "reason": "a skill needs a name"}
				teach = null
				return {"ok": true, "reason": "saved %s: 1 steps (body)" % String(args.get("name", ""))}
			"learn_start":
				learn = {"skill": String(args.get("skill", "")), "step": 1, "steps": 2, "match": null, "held_s": 0.0, "why": "not enough rows yet (3 of 16)"}
				return {"ok": true, "reason": "step 1 of 2: %s" % String(args.get("skill", ""))}
			"learn_done":
				return {"ok": false, "reason": "not yet: no live match (not enough rows yet (3 of 16))"}
			"link_request":
				return {"ok": false, "reason": "not linked yet: hexy-b2 near 4 s of 10", "linked": false}
		return {"ok": true, "reason": "ok: " + id}

	func tick_fields(body: float) -> Dictionary:
		var skill: Dictionary = {"id": "skill-1", "name": "wave", "need": "body", "line": 1, "steps": 2, "senses": ["body"], "at_ms": 0, "available": true, "why": null}
		return {
			"human_signals": [null, null, {"value": body, "source": "live_body", "at_ms": 0}, null, null, {"value": 0.0, "source": "prompt", "at_ms": 0}],
			"human_why": ["no camera reader in this build (motion in view is not read)", "the microphone is not allowed yet (Allow all)", null,
				"no location source: the ixloc plugin is not in this build", "unknown: not granted, and no Allow all tap on record (Allow all is on 01)", null],
			"frame": {"place": null, "time": {"t_ms": 0}, "body": {"moving": body >= 0.5, "level": body, "source": "live_body"}},
			"grants": {"sight": null, "place": null, "sound": false, "body": true, "people": false, "prompt": true},
			"permissions": {"sight": "no reader", "sound": "unknown", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"},
			"allow_all": {"due": true, "text": "Let Hexy sense: motion, compass, coarse place",
				"line2": "the microphone is used only during a sound skill or a shared act", "accept": "Allow all"},
			"sensed": [], "teach": teach, "learn": learn, "skills": [skill], "records": [skill.duplicate()],
			"packs": {"voice": "absent: the native voice plugin (ixmnn) is not in this build", "brain": "absent: no ffbrain-flywire-v1 on this device; no download in this build"},
			"peers": [{"id": "fab-b2", "name": "hexy-b2", "ring": "room", "bearing": null, "hexagram": 9, "d": 2, "linked": true, "near_s": 12.0}] if mesh_on else null,
			"events": [{"id": "t-1", "dir": "in", "item": "stretch", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "offered"}] if mesh_on else [],
			"mesh": {"state": "on" if mesh_on else "absent", "why": null if mesh_on else "unknown: not granted, and no Allow all tap on record (Allow all is on 01)", "allow": not mesh_on},
			"receipts_count": 2,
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
	_test_backend()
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
	m.update(_nothing(), 1000)
	var s: Control = _screen(m, SIZES[0])
	var dials: Array = m.dials_view()
	check(dials.all(func(d): return d["absent"] and d["label"] == "—" and d["needle"] == null), "absent: three dials dashed, '—', no needle")
	var want: Dictionary = {
		1: [ScreenModel.NO_BRAIN, "Download pack"], 2: [ScreenModel.NO_SENSE_READING], 3: ["nothing taught yet", "Teach"],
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
		if n == 4:
			# 04's empty drawing is a later step's: its tap stays Allow all, as before B3.
			var acts: Array = (f.get("hits") as Array).map(func(h): return h["action"])
			check(acts == [{"do": "allow"}], "absent 04: its one tap is Allow all (%s)" % str(acts))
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
	check(String(m.chat_line(9000)["text"]).begins_with("Hexy · camera: no reading · feeds"), "02 tile with nothing on the tick: 'no reading' (%s)" % m.chat_line(9000)["text"])
	m.face_tap({"do": "bar", "i": 1}, 9100)
	check(m.chat_line(9100)["text"] == "Hexy · sound: — (no reading)", "02 bar with nothing on the tick")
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
	m.face_tap({"do": "nbr", "need": "calm", "line": 4}, 9600)
	check(m.chat_line(9600)["text"] == "Hexy · calm: — (no brain pack)", "07 neighbour with no hexy: no brain pack")
	m.face_tap({"do": "hline", "who": "H", "i": 0}, 9700)
	check(m.chat_line(9700)["text"] == "Hexy · line 1: — (no hexagram yet)", "07 a dashed line says — and why")
	check(ScreenModel.hline_words({"bits": null, "moving": 63}, 0) == "" and ScreenModel.hline_words(null, 0) == ""
		and ScreenModel.hline_words({"bits": 5, "moving": null}, 2) == "yang" and ScreenModel.hline_words({"bits": 5, "moving": 4}, 2) == "yang, changing"
		and ScreenModel.hline_words({"bits": 5, "moving": 0}, 1) == "yin",
		"07 a figure with absent bits has no line words (never figure zero: every line yin); absent moving is not changing")
	_at(m, 1)
	m.face_tap({"do": "strut", "i": 3}, 9800)
	check(m.chat_line(9800)["text"] == "Hexy · calm: — (no brain pack)", "01 strut tap: '{need}: — (no brain pack)'")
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


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = _nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_backend() -> void:
	var fb := FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 02 (B3): no Allow all here (it lives on 01); each tile's foot is its state.
	_at(m, 2)
	var v2: Dictionary = m.face_view(2)
	var tiles: Array = v2["tiles"]
	check(String(v2["button"]) == "" and (v2["not_granted"] as PackedStringArray).has("sound") and not bool(v2["absent"]),
		"02: body live and the mic unknown (no Allow all tap on record) -> no Allow all on 02")
	check(tiles[2]["status"] == "live" and tiles[2]["hint"] == "0.7" and tiles[1]["hint"] == "unknown" and tiles[0]["hint"] == "no reader in this build"
		and tiles[4]["hint"] == "unknown" and not tiles.any(func(t): return t["hint"] == "+ install"),
		"02 tiles: body 0.7, sound 'unknown', sight 'no reader in this build', people 'unknown' (b6w: no Connect); no '+ install' where it is not the reason")
	var n_calls: int = fb.calls.size()
	m.face_tap({"do": "tile", "i": 1}, 1000)
	check(fb.calls.size() == n_calls and String(m.chat_line(1000)["text"]) == "Hexy · sound: unknown · Allow all is on 01",
		"02: tapping the mic tile with no Allow all tap on record asks nothing and says Allow all is on 01 (%s)" % m.chat_line(1000)["text"])
	m.face_tap({"do": "tile", "i": 0}, 1100)
	check(String(m.chat_line(1100)["text"]) == "Hexy · camera: no reader in this build · feeds no line · only during a shared shot",
		"02: a tile with no reader says so, and when it would read (%s)" % m.chat_line(1100)["text"])
	var s: Control = _screen(m, SIZES[0])
	# Model-level calls below: Save runs at once (the deferred, screen-driven
	# Save is tests/integration/test_teach_save.gd's).
	m.defer_save = false
	s.call("refresh", 1200)
	var texts: String = " ".join(PackedStringArray((s.get("cube").get("face").get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	check(not texts.contains("Allow all") and texts.contains("0.7") and not texts.contains("+ install"), "02 drawn: no Allow all, the body reading, no '+ install'")
	var hd: Dictionary = m.dials_view()[0]
	check(hd["absent"] and hd["note"] == "2/6 lines sensed", "human dial: absent with '2/6 lines sensed' under it")
	m.tap_dial(0, 1300)
	check(String(m.chat_line(1300)["text"]).begins_with("Hexy · Human: — (2/6 lines sensed; sight: no camera reader"), "human dial tap says why H is absent")
	# 04: need -> record -> pause -> finish -> name -> save.
	_at(m, 4)
	_feed(m, fb, 2000)
	m.face_tap({"do": "need", "need": "rest"}, 2000)
	m.face_tap({"do": "rec"}, 2010)
	check(fb.calls[-1] == ["teach_start", {"need": "rest"}] and String(m.chat_line(2010)["text"]) == "Hexy · recording (body)", "04: pick rest, the dot starts recording")
	_feed(m, fb, 2100)
	m.face_tap({"do": "rec"}, 2100)
	check(fb.calls[-1][0] == "teach_pause" and String(m.chat_line(2100)["text"]).ends_with("paused: step 1 cut"), "04: the dot again pauses (cuts a step)")
	_feed(m, fb, 2200)
	m.face_tap({"do": "teach_finish"}, 2200)
	_feed(m, fb, 2300)
	var card: Dictionary = m.card_view()
	check(card["visible"] and card["kind"] == "name" and card["field"], "04 finished: the card asks the name (no voice needed)")
	check(m.card_accept(2300).get("focus_field", false) and String(m.chat_line(9000)["text"]) == "Hexy · a skill needs a name"
		and m.card_view()["why"] == "a skill needs a name", "04: Save with no name: the backend's reason stays (line + card), the field takes focus")
	m.card_field = "stretch"
	m.card_accept(2400)
	check(fb.calls[-1] == ["teach_save", {"name": "stretch"}] and String(m.chat_line(2400)["text"]).contains("saved stretch")
		and m.tick.get("teach") == null and not m.card_view()["visible"], "04: Save -> teach_save {name}; the draft closes at once")
	fb.refuse["teach_start"] = "no brain pack: ffbrain-flywire-v1 is not on this device"
	_feed(m, fb, 2500)
	m.face_tap({"do": "rec"}, 2500)
	check(String(m.chat_line(2500)["text"]) == "Hexy · no brain pack: ffbrain-flywire-v1 is not on this device", "04: a refused start says the backend's reason")
	# 03: skills -> start -> Done refused with why.
	_at(m, 3)
	_feed(m, fb, 3000)
	var v3: Dictionary = m.face_view(3)
	check(not v3["absent"] and not v3["practising"] and (v3["skills"] as Array).size() == 1, "03: the skills list")
	m.face_tap({"do": "skill", "row": (v3["skills"] as Array)[0]}, 3000)
	check(fb.calls[-1] == ["learn_start", {"skill": "wave"}], "03: a skill tap -> learn_start {skill}")
	_feed(m, fb, 3100)
	v3 = m.face_view(3)
	check(v3["practising"] and v3["step"] == 1 and v3["steps"] == 2 and v3["match"] == null, "03 practising: step 1/2, match '—'")
	m.face_tap({"do": "learn_done"}, 3200)
	check(String(m.chat_line(3200)["text"]).contains("not yet: no live match"), "03: Done before it passed says the backend's why")
	# 05 (b6w): no tap opens the mesh. Absent for a permission: its state as a
	# reading, why, and the one handle, the same Allow all; granted, the peer.
	_at(m, 5)
	_feed(m, fb, 4000)
	var v5: Dictionary = m.face_view(5)
	check(not v5["mesh_on"] and v5["mesh_state"] == "absent" and v5["mesh_why"] == "unknown: not granted, and no Allow all tap on record (Allow all is on 01)"
		and v5["allow"] and v5["button"] == "Allow all",
		"05: the mesh absent for a permission: the state, why, and the one handle Allow all (%s)" % v5["mesh_why"])
	var n_before: int = fb.calls.size()
	m.face_tap({"do": "allow"}, 4000)
	_feed(m, fb, 4100)
	v5 = m.face_view(5)
	check(fb.calls.size() == n_before + 1 and fb.calls[-1][0] == "allow_all" and v5["mesh_on"] and (v5["peers"] as Array).size() == 1
		and v5["button"] == "", "05: the handle is the same Allow all request; granted, the peer appears and the handle goes")
	var src5: String = FileAccess.get_file_as_string("res://scripts/integration/screen_model.gd") + FileAccess.get_file_as_string("res://ui/faces/face_connect.gd")
	check(not src5.contains("mesh_start"), "05 and 08: no act opens the mesh (mesh_start is gone)")
	m.face_tap({"do": "peer", "name": "hexy-b2"}, 4200)
	check(fb.calls[-1] == ["link_request", {"peer": "fab-b2"}] and String(m.chat_line(4200)["text"]).contains("near 4 s of 10"), "05: a peer tap -> its link state")
	# 06: pick the peer, send; an incoming offer -> Keep.
	_at(m, 6)
	_feed(m, fb, 5000)
	m.face_tap({"do": "to", "name": "hexy-b2", "linked": true}, 5000)
	m.face_tap({"do": "send"}, 5100)
	check(fb.calls[-1] == ["share_send", {"record": "wave", "peer": "fab-b2"}], "06: send -> share_send {record, peer id}")
	card = m.card_view()
	check(card["visible"] and card["kind"] == "keep", "06: an offer that came in raises Keep / Refuse")
	m.card_accept(5200)
	check(fb.calls[-1] == ["share_keep", {"event": "t-1"}], "06: Keep -> share_keep {event}")
	# 07: a swipe at the first / last section leaves the face.
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": -1}, 6000)
	check(m.state == 2, "07: a swipe down at the first section leaves 07 (to Live)")
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": 1}, 7000)
	check(m.state == 7 and m.section == 1, "07: a swipe up scrolls to the next section")
	m.turn_until_ms = 0
	m.face_tap({"do": "scroll", "by": 1}, 7100)
	check(m.state == 2, "07: a swipe up at the last section leaves (%02d)" % m.state)
	# 08: no title over the dials; the pack's state.
	_at(m, 8)
	check(m.title() == "", "08: no state title over the dials")
	m.tap_fold("Brain")
	var brain_rows: Array = (m.face_view(8)["groups"] as Array).filter(func(g): return g["title"] == "Brain")[0]["items"]
	check(String(brain_rows[1]["sub"]).contains("ffbrain-flywire-v1"), "08 Brain: the pack's state and reason from packs")
	# 01: notes.
	_at(m, 1)
	_feed(m, fb, 8000)
	check((m.face_view(1)["notes"] as PackedStringArray).has("receipts 2"), "01: the receipts so far")
	s.free()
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
