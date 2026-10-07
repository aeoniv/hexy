extends SceneTree
## OWN TEST (face-f): THE SCENE HOST (ui/cube_view.gd inside ui/screen.gd),
## headless, against the console's ring.test.ts / interface.test.ts numbers.
##   sizes      at 412 x 840 and 360 x 740 the face's disc is 232 / 180 across,
##              the creature 108 / 82 in radius; at a wide screen the same
##              phone scaled; the rings inside the scene, clear of the dials
##              and the chat band, each inside the next (no overlap) [2, 3, 5]
##   faces      01..06 handed the disc, 07 a square min(388, w - 24), 08 the
##              whole scene; 01..06 drawn through a disc: nothing beyond
##              radius size / 2
##   frame      the rings drawn on 01..06 (eight seats, twelve links, six needs,
##              twelve hours), none on 07 and 08; no text in the frame
##   turn       at rest a face's corners sit at its square (scale 1); a turn's
##              incoming face, placed upright on its side, lands exactly at
##              the front at the end; half way both faces face the viewer and
##              the incoming is upright; four quarters one way come back
##   creature   the stage's square is the one inscribed in the creature circle
##              (every projected tip inside radius `creature`); a tip of the
##              icosahedron projects inside it [29]
##   touch      a seat says its part, a link its between, outside the disc goes
##              to 01, inside the disc raises the card, a link on 01 nothing [26]
##   moving     (cb1) a side swipe turns the six faces' ring; IN from the top, OUT from the bottom;
##              nothing else returns to 01; two fingers
##              pinching out on 01 open 08 and pinching in on 08 return to 01,
##              once per gesture; the wheel pushes once per 700 ms [18, 19, 25, 27]
##   seams      a drag that starts inside a face with pan() is that face's (the
##              cube does not turn); a face model's static tick(m, now) is called
##              once per model tick

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const CubeView = preload("res://ui/cube_view.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const FrameRings = preload("res://ui/frame_rings.gd")
const Stage = preload("res://scripts/creature/stage.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false
var phone: Vector2 = Vector2(412, 840)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_sizes()
	for sz in [Vector2(412, 840), Vector2(360, 740)]:
		phone = sz
		_test_faces()
		_test_frame()
		_test_turn()
		await _test_creature()
		_test_touch()
		_test_moving()
		_test_seams()
		_test_live_seam()
		_test_reflect_join()
		_test_out_join()
		_test_teaching_join()
		_test_all_marks()
	quit(1 if failed else 0)


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _model() -> Object:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	return m


func _test_sizes() -> void:
	var want: Dictionary = {Vector2(412, 840): [232.0, 108.0], Vector2(360, 740): [180.0, 82.0]}
	for sz in want:
		var m = _model()
		var s: Control = _screen(m, sz)
		var cube: Control = s.get("cube")
		var uu: float = float(s.get("u"))
		check(uu == 1.0 and absf(float(cube.get("inner")) * 2.0 - float(want[sz][0])) < 1e-6 and absf(float(cube.call("px", "creature")) - float(want[sz][1])) < 1e-6,
			"sizes at %s: the disc %.0f across, the creature %.0f in radius [2]" % [str(sz), float(want[sz][0]), float(want[sz][1])])
		_clear(s, cube, sz)
		s.free()
	var wide: Vector2 = Vector2(906, 1088)
	var mw = _model()
	var sw: Control = _screen(mw, wide)
	var cw: Control = sw.get("cube")
	var uw: float = float(sw.get("u"))
	# (ly1) the scene takes the full width: the disc is ring_layout's of the whole scene, larger than the 412 column's.
	var want_w: Dictionary = preload("res://ui/frame_geometry.gd").ring_layout(wide.x / uw - 2.0, float(cw.get("size").y) / uw - 2.0)
	check(absf(float(cw.get("inner")) * 2.0 - float(want_w["size"]) * uw) < 0.5 and float(cw.get("inner")) * 2.0 > 232.0 * uw,
		"sizes at a wide 906 x 1088: the full-width scene's disc, larger than the 412 phone's scaled by u %.3f (%.1f)" % [uw, float(cw.get("inner")) * 2.0])
	_clear(sw, cw, wide)
	sw.free()


## The rings inside the scene, clear of the bands, each inside the next.
func _clear(s: Control, cube: Control, sz: Vector2) -> void:
	var L: Dictionary = cube.get("ring")
	var uu: float = float(s.get("u"))
	var c: Vector2 = cube.position + Vector2(cube.get("centre"))
	var outer: float = (float(L["hours"]) + 1.5) * uu
	var dials: Control = s.get("dials")
	var chat: Control = s.get("chat")
	var top_ok: bool = c.y - outer >= dials.position.y + dials.size.y - 0.5
	var bottom_ok: bool = c.y + outer <= chat.position.y + 0.5
	var sides_ok: bool = c.x - outer >= 0.0 and c.x + outer <= sz.x
	var nested: bool = float(L["needs"]) + 2.0 < float(L["depth"]) - 5.0 and float(L["r"]) + Geo.NODE_DRAWN < float(L["hours"]) - 1.5 \
		and float(L["inner"]) < float(L["needs"]) - 2.0 and float(L["creature"]) < float(L["needs"]) - 2.0
	check(top_ok and bottom_ok and sides_ok and nested, "sizes at %s: the hours ring inside the scene, clear of the dials and the chat band; disc < needs < chords < seats < hours" % str(sz))


func _test_faces() -> void:
	var m = _model()
	var s: Control = _screen(m, phone)
	var cube: Control = s.get("cube")
	var ok: bool = true
	for n in range(2, 7):
		_at(m, n)
		s.call("refresh", 1000)
		var f: Control = cube.get("face")
		ok = ok and f != null and absf(f.size.x - (phone.x - 180.0)) < 1e-6 and absf(f.size.y - (phone.x - 180.0)) < 1e-6
	check(ok, "faces 02..06 are handed the disc's square, 232 x 232")
	_at(m, 7)
	s.call("refresh", 1000)
	check(absf((cube.get("face") as Control).size.x - minf(388.0, phone.x - 24.0)) < 1e-6 and (cube.get("content") as Rect2).size.x == minf(388.0, phone.x - 24.0), "07 is handed a square of side min(388, w - 24) = 388")
	var s2: Control = _screen(m, Vector2(360, 740))
	s2.call("refresh", 1000)
	check(absf(((s2.get("cube") as Control).get("face") as Control).size.x - 336.0) < 1e-6, "07 at 360 wide: min(388, 360 - 24) = 336")
	s2.free()
	_at(m, 8)
	s.call("refresh", 1000)
	var out: Control = s.get("out")
	var dials: Control = s.get("dials")
	var chat: Control = s.get("chat")
	check(out.visible and absf(out.position.y - (dials.position.y + dials.size.y)) < 0.5 and absf(out.position.y + out.size.y - chat.position.y) < 0.5
		and absf(out.size.x - phone.x) < 0.5, "08 is handed the whole scene: the column between the dials and the chat band")
	var far: float = 0.0
	for cell in CubeView.cells(232.0, true):
		for p in (cell[0] as PackedVector2Array):
			far = maxf(far, p.length())
	check(far <= 116.0 + 1e-3, "01..06 are drawn through a disc: no point of the mesh beyond radius size / 2 (%.3f)" % far)
	var sq: float = 0.0
	for cell in CubeView.cells(388.0, false):
		for p in (cell[0] as PackedVector2Array):
			sq = maxf(sq, maxf(absf(p.x), absf(p.y)))
	check(absf(sq - 194.0) < 1e-3 and CubeView.masked(7) == false and CubeView.masked(3), "07 is drawn whole, unmasked; 03 masked")
	s.free()


func _test_frame() -> void:
	var m = _model()
	var s: Control = _screen(m, phone)
	var cube: Control = s.get("cube")
	var counts: Dictionary = {}
	var texts: int = 0
	var placed: bool = true
	for n in range(1, 9):
		_at(m, n)
		s.call("refresh", 1000)
		var ops: Array = FrameRings.plan(cube.get("frame"))
		var centre: Vector2 = cube.get("centre")
		var layout: Dictionary = cube.get("ring")
		for op in ops:
			if op.ring == "seats" and op.has("seat"):
				placed = placed and (op.c + centre).distance_to(centre + Geo.seat_point(op.seat, layout.r)) < 0.01
				if op.tag == "plain":
					placed = placed and n == 1 and is_equal_approx(op.r, 12.125)
			if op.ring in ["needs", "hours"] and op.has("pts"):
				for point in op.pts:
					placed = placed and absf((point + centre).distance_to(centre) - float(layout[op.ring])) < 0.01
			if op.ring == "links":
				var expected: PackedVector2Array = Geo.edge_points(Geo.seat_links()[op.link], layout)
				placed = placed and op.pts.size() == expected.size()
				for i in range(expected.size()):
					placed = placed and (op.pts[i] + centre).distance_to(centre + expected[i]) < 0.01

		var seats: Dictionary = {}
		var links: Dictionary = {}
		var hours: int = 0
		var tracks: int = 0
		for op in ops:
			if String(op.get("ring", "")) == "seats" and op.has("seat"):
				seats[int(op["seat"])] = true
			if String(op.get("ring", "")) == "links":
				links[int(op["link"])] = true
			if String(op.get("ring", "")) == "hours" and String(op["op"]) == "line":
				hours += 1
			if String(op.get("ring", "")) == "needs" and String(op.get("tag", "")) == "track":
				tracks += 1
			if op.has("text"):
				texts += 1
		counts[n] = [seats.size(), links.size(), tracks, hours]
	var ok: bool = true
	for n in range(1, 7):
		ok = ok and counts[n] == [8, 12, 6, 12]
	check(ok and placed, "frame positions, states and counts on 01..06: eight seats, twelve links, six needs, twelve hours (%s)" % str(counts))
	check(counts[7] == [0, 0, 0, 0] and counts[8] == [0, 0, 0, 0], "frame off on 07 and 08 (%s / %s)" % [str(counts[7]), str(counts[8])])
	check(texts == 0, "no word, no icon in the frame's drawing")
	s.free()


func _test_turn() -> void:
	var h: float = (phone.x - 180.0) / 2.0
	var c: Vector2 = Vector2(phone.x / 2.0, (phone.y - 266.0) / 2.0)
	var P: float = 1400.0
	var I: Array = Array(ScreenModel.I3)
	var corners: Array[Vector2] = [Vector2(-h, -h), Vector2(h, -h), Vector2(h, h), Vector2(-h, h)]
	var rest_ok: bool = true
	for q in corners:
		var pr: Vector3 = CubeView.project(q, [], I, h, c, P)
		rest_ok = rest_ok and Vector2(pr.x, pr.y).distance_to(c + q) < 1e-4 and absf(pr.z - 1.0) < 1e-6
	check(rest_ok, "turn: at rest a face's corners sit at its square, scale 1")
	var end_ok: bool = true
	var mid_ok: bool = true
	for d in ["left", "right", "up", "down"]:
		var place: Array = ScreenModel.place_incoming(d)
		var full: Array = Array(ScreenModel.turn_basis(d, 1.0))
		for q in corners:
			var pr2: Vector3 = CubeView.project(q, place, full, h, c, P)
			end_ok = end_ok and Vector2(pr2.x, pr2.y).distance_to(c + q) < 1e-3
		var half: Array = Array(ScreenModel.turn_basis(d, 0.5))
		var top: Vector3 = CubeView.project(Vector2(0, -h * 0.5), place, half, h, c, P)
		var bottom: Vector3 = CubeView.project(Vector2(0, h * 0.5), place, half, h, c, P)
		var lft: Vector3 = CubeView.project(Vector2(-h * 0.5, 0), place, half, h, c, P)
		var rgt: Vector3 = CubeView.project(Vector2(h * 0.5, 0), place, half, h, c, P)
		mid_ok = mid_ok and CubeView.facing([], half, h, P) and CubeView.facing(place, half, h, P) \
			and top.y < bottom.y and lft.x < rgt.x
		check(not CubeView.facing(place, I, h, P), "turn %s: before the turn the incoming face is on its side, not drawn" % d)
	check(end_ok, "turn: the incoming face, placed upright on its side, lands exactly on the front square at the end")
	check(mid_ok, "turn: half way both faces face the viewer and the incoming one is upright (its top above its bottom, its left left)")
	var back: Array = ScreenModel.I3
	for _i in range(4):
		back = ScreenModel.Frame.mul(ScreenModel.Frame.quarter_of("up"), back)
	check(back == Array(ScreenModel.I3), "turn: four quarters one way come back")


func _test_creature() -> void:
	var m = _model()
	var s: Control = _screen(m, phone)
	var cube: Control = s.get("cube")
	var stage = Stage.new()
	cube.call("set_creature_stage", stage)
	_at(m, 1)
	s.call("refresh", 1000)
	await process_frame
	var sq: Rect2 = cube.call("creature_square")
	var cr: float = float(cube.call("px", "creature"))
	check(absf(sq.size.x - sqrt(2.0) * cr) < 1e-3 and sq.get_center().distance_to(cube.get("centre")) < 1e-3,
		"creature: the stage's square is the one inscribed in the circle of radius creature (%.0f)" % cr)
	var far: float = 0.0
	var k: Vector2 = cube.size / Vector2(stage.size)
	for tip: MeshInstance3D in stage.creature.body.brain.tips:
		var p: Vector2 = stage.camera.unproject_position(tip.global_position) * k
		far = maxf(far, p.distance_to(cube.get("centre")))
	check(far <= cr + 0.5, "creature: every projected tip lies within the creature radius (%.1f <= %.0f) [29]" % [far, cr])
	check(float((cube.get("ring") as Dictionary)["needs"]) - 2.0 - float((cube.get("ring") as Dictionary)["creature"]) == 14.0,
		"creature: the gap to the need ring is 14 [3]")
	# (vs2) The Hexy dial's scrub reaches the stage through the screen; the release lets go.
	s.call("gesture", "dial_scrub", {"dial": 2, "bits": 5, "turn": 0.5, "on": true})
	var held: Variant = stage.scrub_bits
	s.call("gesture", "dial_scrub", {"dial": 2, "bits": null, "turn": 0.0, "on": false})
	check(held == 5 and stage.scrub_bits == null and stage.orbit_to == 0.0, "vs2: the Hexy scrub poses the creature and the release lets it go")
	s.call("gesture", "dial_scrub", {"dial": 0, "bits": 7, "turn": 0.5, "on": true})
	check(stage.scrub_bits == null, "vs2: a Human scrub leaves the creature")
	# (vs2) On 01 the tracks and unlit links stand at the retired faint weight; the seats keep their taps.
	var faint: bool = true
	for op in FrameRings.plan(cube.get("frame")):
		if (op.ring in ["needs", "hours"] and op.tag == "track") or (op.ring == "links" and op.op == "line" and op.width <= FrameRings.FAINT_W * float(cube.get("u")) + 0.001):
			faint = faint and op.color.a <= FrameRings.FAINT_A + 0.001 and is_equal_approx(op.width, FrameRings.FAINT_W * float(cube.get("u")))
	check(faint and cube.call("seat_at", cube.get("centre") + Geo.seat_point(7, float((cube.get("ring") as Dictionary).r)) * float(cube.get("u"))) == 7,
		"vs2: 01's rings at the retired faint weight (1 px, alpha <= 0.18); a seat still takes its tap")
	# A touch on a strut says its line in the chat (a phone's size: the stage's tips
	# take 14 of its px, so a strut is found where no tip is).
	var s2: Control = _screen(m, phone)
	var cube2: Control = s2.get("cube")
	var stage2 = Stage.new()
	cube2.call("set_creature_stage", stage2)
	s2.call("refresh", 1500)
	await process_frame
	var brain = stage2.creature.body.brain
	brain.set_lines([true, true, true, true, true, true])
	await process_frame
	var k2: Vector2 = cube2.size / Vector2(stage2.size)
	var mid: Vector2 = Vector2.INF
	var hit: Dictionary = {}
	for i in range(brain.struts.size()):
		var rod: MeshInstance3D = brain.struts[i]
		if not rod.visible or not hit.is_empty():
			continue
		var a: Vector2 = stage2.camera.unproject_position(rod.to_global(Vector3(0, -0.5, 0))) * k2
		var b: Vector2 = stage2.camera.unproject_position(rod.to_global(Vector3(0, 0.5, 0))) * k2
		for j in range(1, 20):
			var q: Vector2 = a.lerp(b, float(j) / 20.0)
			var h: Dictionary = cube2.call("face_action_at", q)
			if String(h.get("do", "")) == "strut" and hit.is_empty():
				mid = q
				hit = h
	cube2.call("press", mid, 0)
	cube2.call("release", mid, 0)
	var line: String = m.chat_line(Time.get_ticks_msec())["text"]
	check(String(hit.get("do", "")) == "strut" and line.begins_with("Hexy · %s: " % String(ScreenModel.STRUTS[int(hit.get("i", 0))]["need"])),
		"01: a touch on a strut says its line in the chat (%s at %s)" % [line, str(mid)])
	# A linked Hexy near is a blip at the rim: through the cube a tap on it is the jump to 05, and a strut or tip still wins where it lies.
	var tk: Dictionary = Fakes.nothing()
	var peers: Array = []
	for w in range(8):
		peers.append({"id": "p%d" % w, "name": "P", "band": "here", "wedge": w, "hops": 1, "direct": true, "linked": true})
	tk["peers"] = peers
	m.update(tk, 1600)
	s2.call("refresh", 1700)
	await process_frame
	var jumps: int = 0
	var blocked: int = 0
	var core: Control = cube2.get("core_face")
	for it: Dictionary in core.get("items"):
		var q: Vector2 = core.position + (it["c"] as Vector2)
		var cat: Dictionary = cube2.call("core_at", q)
		var act: Dictionary = cube2.call("face_action_at", q)
		if cat.is_empty():
			jumps += 1 if act == {"do": "jump", "n": 5} else 0
		else:
			blocked += 1
			check(act == (cat if String(cat.get("do", "")) == "strut" else {}), "01: where a strut or tip lies under a blip it keeps the tap")
	var on_hours: bool = true
	for it: Dictionary in core.get("items"):
		# (vs1) The blips sit on the BODY rim: the disc's edge, RIM_PX inside it.
		on_hours = on_hours and absf((it["c"] as Vector2).distance_to(core.size / 2.0) - (core.call("side") / 2.0 - 12.0 * float(core.get("u")))) < 0.01
	check(on_hours and jumps + blocked == 8 and jumps == 8, "(ix2, vs1) the blips sit on the disc's rim and a tap there is jump 05 through the cube")
	check(jumps + blocked == 8 and jumps >= 1, "01: a tap on a blip through the cube is jump 05 (%d of 8; %d under the creature)" % [jumps, blocked])
	s2.free()
	check(((cube.get("core_face") as Control).get("items") as Array).is_empty(), "01: no word, no button on the face [31]")
	s.free()


func _test_touch() -> void:
	var m = _model()
	var s: Control = _screen(m, phone)
	var cube: Control = s.get("cube")
	var c: Vector2 = cube.get("centre")
	var L: Dictionary = cube.get("ring")
	_at(m, 3)
	s.call("refresh", 1000)
	var links: Array = Geo.seat_links()
	var li: int = -1
	var lp: Vector2 = Vector2.ZERO
	for i in range(links.size()):
		if String(links[i]["kind"]) == "chord":
			var pts: PackedVector2Array = Geo.edge_points(links[i], L)
			lp = c + pts[pts.size() / 2]
			li = i
			break
	cube.call("press", lp, 0)
	cube.call("release", lp, 0)
	var line: String = m.chat_line(Time.get_ticks_msec())["text"]
	check(li >= 0 and int(cube.call("link_at", lp)) == -1 and not line.contains("⟷"), "(cb1) touch: on a face the large links give way to the face ring's hairlines, no link handle (%s)" % line)
	var top: Vector2 = c + Geo.seat_point(7, Geo.face_ring_radius(float(cube.get("inner")) / float(s.get("u")))) * float(s.get("u"))
	cube.call("press", top, 0)
	cube.call("release", top, 0)
	check(int(cube.call("seat_at", top)) == 7 and String(m.chat_line(Time.get_ticks_msec())["text"]).begins_with("Hexy · " + String(ScreenModel.NODES["111"]["name"])), "(cb1) touch: a dot of the face ring is its seat and says its part")
	# A point of the disc where the face has no target (the face's own drawing is another lane's).
	var inside: Vector2 = c
	for k in range(200):
		var q: Vector2 = c + Geo.polar(10.0 + float(k % 10) * 10.0, float(k / 10) * 18.0 + 9.0)
		if (cube.call("face_action_at", q) as Dictionary).is_empty():
			inside = q
			break
	cube.call("press", inside, 0)
	cube.call("release", inside, 0)
	check(m.state == 3, "touch: inside the face's disc, on nothing of the face, the card is raised and the face stays (%02d)" % m.state)
	var out: Vector2 = c + Geo.polar((float(cube.get("inner")) + float(L["needs"])) / 2.0, 22.5)
	cube.call("press", out, 0)
	cube.call("release", out, 0)
	check(m.state == 3, "(cb1) touch: outside the disc, on no seat, nothing: only OUT returns to 01")
	_at(m, 1)
	s.call("refresh", 2000)
	var before: String = m.chat_line(Time.get_ticks_msec())["text"]
	cube.call("press", lp, 0)
	cube.call("release", lp, 0)
	check(int(cube.call("link_at", lp)) == -1 and m.state == 1 and m.chat_line(Time.get_ticks_msec())["text"] == before, "touch: on 01 a link answers nothing and 01 stays [F8]")
	var seat: Vector2 = c + Geo.seat_point(4, float(L["r"]))
	cube.call("press", seat, 0)
	cube.call("release", seat, 0)
	check(m.logged.any(func(l): return String(l).begins_with("you · ")) and not String(m.chat_line(Time.get_ticks_msec())["text"]).contains("you · "), "(bg2) touch: a seat on 01 logs both sides of its pair, no bubble [F7]")
	s.free()


func _touch(cube: Control, i: int, at: Vector2, down: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = i
	e.position = at
	e.pressed = down
	cube.call("_feed", e)


func _swipe(cube: Control, at: Vector2, d: Vector2) -> void:
	cube.call("press", at, 0)
	cube.call("move", at + d * 0.3)
	cube.call("move", at + d)
	cube.call("release", at + d, 0)


func _slide(cube: Control, i: int, at: Vector2) -> void:
	var e: InputEventScreenDrag = InputEventScreenDrag.new()
	e.index = i
	e.position = at
	cube.call("_feed", e)


func _test_moving() -> void:
	var m = _model()
	var s: Control = _screen(m, phone)
	var cube: Control = s.get("cube")
	_at(m, 3)
	s.call("refresh", 1000)
	var c: Vector2 = cube.get("centre")
	var p: Vector2 = c + Vector2(0, float(cube.get("inner")) + 25.0)
	# (cb1) The six faces' ring: Live 02, Connect 05, Learn 03, Teach 04, Share 06, Reflect 07.
	var sz: Vector2 = cube.size
	cube.call("press", p, 0)
	cube.call("move", p + Vector2(-9, 0))
	cube.call("release", p + Vector2(-30, 0), 0)
	check(m.state == 3, "(cb1) moving: a short drag on 03 turns nothing (%02d)" % m.state)
	_swipe(cube, p, Vector2(-80, 0))
	check(m.state == 4, "(cb1) moving: a swipe left on 03 Learn turns to the ring's next, 04 Teach (%02d)" % m.state)
	check(not (cube.call("turn_now") as Dictionary).is_empty(), "(cb1) moving: the turn is drawn")
	m.turn_until_ms = 0
	s.call("refresh", 1100)
	_swipe(cube, p, Vector2(80, 0))
	check(m.state == 3, "(cb1) moving: a swipe right on 04 turns back to 03 (%02d)" % m.state)
	m.turn_until_ms = 0
	s.call("refresh", 1150)
	_swipe(cube, p, Vector2(0, -80))
	check(m.state == 3, "(cb1) moving: a swipe up in the middle of the scene goes nowhere (%02d)" % m.state)
	_swipe(cube, p, Vector2(0, 80))
	check(m.state == 3, "(cb1) moving: a swipe down on a face goes nowhere (%02d)" % m.state)
	var bottom: Vector2 = Vector2(c.x, sz.y - 4.0)
	_swipe(cube, bottom, Vector2(0, -80))
	check(m.state == 1, "(cb1) OUT: a swipe up from the bottom 15%% of the scene returns to 01 (%02d)" % m.state)
	m.turn_until_ms = 0
	s.call("refresh", 1500)
	_swipe(cube, p, Vector2(0, 80))
	check(m.state == 1, "(cb1) moving: on 01 a swipe down in the middle goes nowhere (%02d)" % m.state)
	_swipe(cube, Vector2(c.x, 4.0), Vector2(0, 80))
	check(m.state == 3, "(cb1) IN: a swipe down from the top 15%% on 01 opens the last face used, 03 (%02d)" % m.state)
	m.turn_until_ms = 0
	m.go(1, 1550)
	m.turn_until_ms = 0
	s.call("refresh", 1550)
	_swipe(cube, p, Vector2(-80, 0))
	check(m.state == 7, "(cb1) moving: on 01 a swipe left turns in to the ring's last face, 07 (%02d)" % m.state)
	m.turn_until_ms = 0
	m.go(1, 1560)
	m.turn_until_ms = 0
	s.call("refresh", 1560)
	_swipe(cube, p, Vector2(80, 0))
	check(m.state == 2, "(cb1) moving: on 01 a swipe right turns in to the ring's first face, 02 (%02d)" % m.state)
	m.turn_until_ms = 0
	m.go(8, 1600)
	s.call("refresh", 1600)
	m.turn_until_ms = 0
	_swipe(cube, p, Vector2(0, 80))
	_swipe(cube, Vector2(c.x, sz.y - 4.0), Vector2(0, -80))
	_swipe(cube, p, Vector2(-80, 0))
	check(m.state == 8, "(cb1) moving: no swipe moves 08 (%02d)" % m.state)
	var fresh = _model()
	var s2: Control = _screen(fresh, phone)
	var cube2: Control = s2.get("cube")
	_swipe(cube2, Vector2(float(cube2.get("centre").x), 4.0), Vector2(0, 80))
	check(fresh.state == 5, "(cb1) IN on a first run opens 05 Connect (%02d)" % fresh.state)
	s2.free()
	m.turn_until_ms = 0
	m.go(1, 0)
	s.call("refresh", 2000)
	_touch(cube, 0, c + Vector2(-100, 0), true)
	_touch(cube, 1, c + Vector2(100, 0), true)
	_slide(cube, 1, c + Vector2(60, 0))
	_slide(cube, 1, c + Vector2(20, 0))
	check(m.state == 8, "moving: two fingers pinching out on 01 open 08 [19, 27]")
	_touch(cube, 1, c + Vector2(20, 0), false)
	_touch(cube, 0, c + Vector2(-100, 0), false)
	s.call("refresh", 3000)
	_touch(cube, 0, c + Vector2(-40, 0), true)
	_touch(cube, 1, c + Vector2(40, 0), true)
	_slide(cube, 1, c + Vector2(80, 0))
	_slide(cube, 1, c + Vector2(140, 0))
	_slide(cube, 1, c + Vector2(200, 0))
	check(m.state == 1, "moving: pinching in on 08 returns to 01, once (%02d) [19]" % m.state)
	_touch(cube, 1, c + Vector2(200, 0), false)
	_touch(cube, 0, c + Vector2(-40, 0), false)
	_at(m, 3)
	s.call("refresh", 4000)
	cube.call("wheel", true)
	m.turn_until_ms = 0
	cube.call("wheel", true)
	check(m.state == 7, "moving: the wheel down pushes up once, the next step held off 700 ms (%02d)" % m.state)
	s.free()


## Real face scripts, through the scene host's mouse press/move/release route.
func _test_seams() -> void:
	for n in [3, 4]:
		var m = _model()
		var fb := Fakes.FakeBackend.new()
		m.ring = fb
		var tk: Dictionary = fb.tick_fields(0.7)
		m.update(tk, 0)
		_at(m, n)
		var s: Control = _screen(m, phone)
		var cube: Control = s.get("cube")
		var f: Control = cube.get("face")
		var c: Vector2 = cube.get("centre")
		var origin: Vector2 = c + Geo.honeycomb_point(1) * f.cell_unit()
		cube.call("press", origin, 0)
		cube.call("move", origin + Vector2(20, 0))
		cube.call("move", origin + Vector2(50, 0))
		cube.call("release", origin + Vector2(70, 0), 0)
		# (sh1) the pattern honeycomb is fixed (19 cells, ring 2 on the disc's edge): it takes no drag, the cube turns
		check(not f.has_method("pan") or not f.call("pan", {"origin": origin, "step": Vector2(70, 0)}), "%02d (sh1) the fixed honeycomb takes no drag at %s" % [n, phone])
		_at(m, n)
		s.call("refresh", 1000)
		cube.call("press", c, 0)
		cube.call("move", c + Vector2(-20, 0))
		cube.call("release", c + Vector2(-70, 0), 0)
		var nxt: int = 4 if n == 3 else 6
		check(m.state == nxt, "(cb1) %02d centre outside the honeycomb: a swipe left turns the cube to the ring's next face %02d at %s" % [n, m.state, phone])
		# No cells: the same annular start must fall through to a cube turn.
		_at(m, n)
		s.call("refresh", 2000)
		f = cube.get("face")
		f.call("show_view", {"cells": [], "sources": []}, 1.0)
		cube.call("press", origin, 0)
		cube.call("move", origin + Vector2(-20, 0))
		cube.call("release", origin + Vector2(-70, 0), 0)
		check(m.state == nxt, "(cb1) %02d empty honeycomb: the drag falls through to the cube's turn (%02d) at %s" % [n, m.state, phone])
		s.free()


func check(ok: bool, label: String) -> void:
	if label == "":
		return
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true

func _test_live_seam() -> void:
	var m = _model()
	var addons: Array = []
	for i in range(20):
		addons.append({"id": "addon%d" % i, "source": "sight", "on": true})
	m.update({"addons": addons}, 0)
	_at(m, 2)
	m.face_tap({"do": "source", "i": 0}, 1)
	var s = _screen(m, phone)
	var cube = s.cube
	var f = cube.face
	var c: Vector2 = cube.centre
	var limit: float = (Geo.honeycomb_pitch() * 3 + 24) - f.size.x / 2
	cube.press(c)
	cube.move(c + Vector2(20, 0))
	cube.move(c + Vector2(500, 0))
	cube.release(c + Vector2(1000, 0))
	check(m.state == 2 and f.offset.distance_to(Vector2(limit, 0)) < 0.001 and cube.turn_now().is_empty(), "02 hosted drag reaches actual positive clamp without turning %s" % phone)
	cube.press(c)
	cube.move(c - Vector2(20, 0))
	cube.release(c - Vector2(1000, 0))
	check(m.state == 2 and f.offset.distance_to(Vector2(-limit, 0)) < 0.001, "02 hosted drag reaches negative clamp %s" % phone)
	var outside: Vector2 = c + Vector2(0, cube.inner + 25)
	cube.press(outside)
	cube.move(outside + Vector2(20, 0))
	cube.release(outside + Vector2(70, 0))
	check(m.state == 7, "(cb1) 02 outside opened honeycomb: a swipe right turns to the ring's one before, 07 %s" % phone)
	_at(m, 2)
	m.update({"addons": []}, 2000)
	s.refresh(2000)
	cube.press(c)
	cube.move(c + Vector2(20, 0))
	cube.release(c + Vector2(70, 0))
	check(m.state == 7, "(cb1) 02 empty opened honeycomb: the swipe right turns to 07 %s" % phone)
	_at(m, 2)
	m.update({"addons": [{"id": "eye", "source": "sight", "on": true}]}, 2500)
	s.refresh(2500)
	cube.press(c)
	cube.move(c + Vector2(20, 0))
	cube.release(c + Vector2(70, 0))
	check(m.state == 7 and f.offset == Vector2.ZERO, "(cb1) 02 fitting honeycomb has no pan extent: the swipe turns to 07 %s" % phone)
	_at(m, 2)
	m.face_tap({"do": "close_source"}, 3000)
	s.refresh(3000)
	cube.press(c)
	cube.move(c + Vector2(20, 0))
	cube.release(c + Vector2(70, 0))
	check(m.state == 7, "(cb1) 02 closed honeycomb: a swipe right turns to 07 %s" % phone)
	s.free()

func _test_reflect_join() -> void:
	var m = _model()
	_at(m, 7)
	m.update({"X": 1, "dial_figures": {"me": 0, "world": 7, "hexy": 63}}, 0)
	var s = _screen(m, phone)
	var cube = s.cube
	var square: Rect2 = cube.face_square(7)
	check(square.size == Vector2.ONE * minf(388, phone.x - 24) and not cube.masked(7) and FrameRings.plan(cube.frame).is_empty(), "07 actual host square unmasked and rings draw nothing %s" % phone)
	var scene_bounds: Rect2 = Rect2(Vector2.ZERO, cube.size)
	var ring: Dictionary = cube.face.items.filter(func(it): return it.mark == "ring" and it.index == 151)[0]
	var placed: Rect2 = Rect2(square.position + ring.c - Vector2.ONE * ring.r, Vector2.ONE * ring.r * 2)
	check(scene_bounds.encloses(square) and square.encloses(placed) and cube.position.y + square.position.y >= s.dials.position.y + s.dials.size.y and cube.position.y + square.end.y <= s.chat.position.y, "07 plate outer ring and square clear dials and chat %s" % phone)
	# (vs1) The band's rows carry the line and the road on top of Reflect's own keys.
	var same_rows: bool = true
	var rows: Array = m.face_view(7).reflect_dials
	for i in range(3):
		for key: String in rows[i]:
			same_rows = same_rows and s.dials.dials[i].get(key) == rows[i][key]
	check(same_rows, "07 band reads three Reflect rows %s" % phone)
	var positions: Array = []
	for i in range(3):
		positions.append(s.dials.centre(i))
		s.dials.press(s.dials.centre(i))
		s.dials.release()
		check(m.face_view(7).dial == i and m.stream_view().any(func(d): return d.text.contains("lines differ")), "07 dial %d routes rf_dial through band %s" % [i, phone])
	m.update({"X": 2}, 1000)
	var moves: Array = cube.face.items.filter(func(it): return it.mark == "move")
	check(moves.size() == 1 and moves[0].color.a == 1, "07 update signal rebuilds the shown move %s" % phone)
	m.update({"X": 2}, 61000)
	check(cube.face.items.all(func(it): return it.mark != "move"), "07 expiry tick redraw removes faded move %s" % phone)
	_at(m, 2)
	s.refresh(62000)
	check([s.dials.centre(0), s.dials.centre(1), s.dials.centre(2)] == positions and s.dials.dials == m.dials_view(), "other faces retain dial placement and band rows %s" % phone)
	s.free()


func _out_point(s: Control, index: int) -> Vector2:
	return s.out.position - s.cube.position + s.out.hits[index].rect.get_center()


func _test_out_join() -> void:
	var m = _model()
	_at(m, 8)
	var s = _screen(m, phone)
	var cube = s.cube
	check(s.out.size == Vector2(phone.x, phone.y - 352) and s.out.position.y == 176 and FrameRings.plan(cube.frame).is_empty() and cube._creature_alpha() == 0, "08 whole scene, no rings or creature %s" % phone)
	check(s.dials.dials.size() == 3, "08 keeps three dials %s" % phone)
	var p: Vector2 = _out_point(s, 7)
	cube.press(p)
	cube.release(p)
	check(m.out_open == "Dials", "08 group hexagon reached through scene host %s" % phone)
	p = _out_point(s, 0)
	cube.press(p)
	cube.release(p)
	check(m.out_open == "", "08 opened group's back move through scene host %s" % phone)
	var origins: Array = [Vector2(4, 100), cube.size - Vector2(4, 4)]
	for hit: Dictionary in s.out.hits:
		origins.append(s.out.position - cube.position + hit.rect.get_center())
	var still: bool = true
	for at: Vector2 in origins:
		for followed in [false, true]:
			cube.press(at)
			if followed: cube.move(at + Vector2(20, 0))
			cube.release(at + Vector2(70, 0))
			still = still and m.state == 8 and m.out_open == "" and cube._follow.is_empty()
	check(still, "08 drags and release-only flicks anywhere leave the map still %s" % phone)
	p = _out_point(s, 0)
	cube.press(p)
	cube.release(p)
	check(m.state == 1, "08 centre hexagon returns to 01 through host %s" % phone)
	_at(m, 8)
	s.refresh(0)
	p = _out_point(s, 7)
	_touch(cube, 0, p - Vector2(20, 0), true)
	_touch(cube, 1, p + Vector2(20, 0), true)
	_slide(cube, 1, p + Vector2(100, 0))
	_touch(cube, 1, p + Vector2(100, 0), false)
	_touch(cube, 0, p - Vector2(20, 0), false)
	check(m.state == 1, "08 pinch over a group hexagon returns to 01 %s" % phone)
	s.free()


func _test_teaching_join() -> void:
	var m = _model()
	m.settings["teaching"] = ["pinch", "swipe"]
	var s = _screen(m, phone)
	for state in range(1, 9):
		_at(m, state)
		s.refresh(0)
		if state <= 6:
			var ops: Array = FrameRings.plan(s.cube.frame).filter(func(op): return op.tag == "teach")
			check(ops.size() == 2 and ops[0].seat == Geo.SEAT_ORDER[0] and ops[0].color == Color(ScreenScript.Kit.HEX_GLOW, 0.55) and ops[1].color == ScreenScript.Kit.HEX_LIT, "state %d first seat has exact fixed teaching glow/rim %s" % [state, phone])
		elif state == 7:
			var marks: Array = s.cube.face.items.filter(func(it): return it.get("mark") in ["teach_glow", "teach_rim"])
			check(marks.size() == 2 and marks[0].index == Geo.SEAT_ORDER[0] and marks[0].color == Color(ScreenScript.Kit.HEX_GLOW, 0.55) and marks[1].color == ScreenScript.Kit.HEX_LIT, "07 plate first seat carries teaching %s" % phone)
	_at(m, 7)
	s.refresh(0)
	var seat: Vector2 = s.cube.content.position + s.cube.face.centre + Geo.place_cell(66 * s.cube.face.scale_plate, 0, 8)
	s.cube.press(seat)
	s.cube.release(seat)
	check(m.frame_view(0).teach == "dial", "07 plate seat touch ends seat teaching through host %s" % phone)
	for state in range(1, 9):
		_at(m, state)
		s.refresh(0)
		var plan: Array = s.dials.teaching_plan()
		check(plan.size() == 2 and plan[0].c == s.dials.centre(0) and plan[0].color == Color(ScreenScript.Kit.HEX_GLOW, 0.55) and plan[1].color == ScreenScript.Kit.HEX_LIT, "state %d first dial fixed teaching glow/rim %s" % [state, phone])
	s.dials.press(s.dials.centre(0))
	s.dials.release()
	check(s.dials.teaching_plan().is_empty(), "dial touch ends the teaching glow %s" % phone)
	s.free()


## Inspect the actual drawing items, not the host's summary of their square.
func _mark_points(it: Dictionary) -> PackedVector2Array:
	var out: PackedVector2Array = []
	if it.type == "hex":
		var handle: RefCounted = it.get("hex", it.get("handle"))
		out.append_array(handle.points())
		for op: Dictionary in handle.plan():
			if op.op == "count": out.append_array(_rect_points(op.rect))
		for reading: Dictionary in it.get("readings", []):
			out.append_array(_rect_points(reading.rect))
	elif it.type in ["circle", "arc", "flare"]:
		var start: float = float(it.get("a0", 0.0))
		var end: float = float(it.get("a1", TAU))
		for i in range(65):
			out.append(it.c + Vector2.from_angle(lerpf(start, end, i / 64.0)) * (float(it.r) + float(it.get("width", 0)) / 2))
	elif it.type in ["poly", "polyline"]:
		out.append_array(it.pts)
	elif it.type == "line":
		out.append(it.a)
		out.append(it.b)
	else:
		out.append_array(_rect_points(it.rect))
	return out


func _rect_points(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


func _test_all_marks() -> void:
	var m = _model()
	var backend = Fakes.FakeBackend.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge(backend.tick_fields(0.7), true)
	tk["X"] = 7
	tk["cast"] = {"from": 1, "figure": 2, "made": 0}
	tk["heading"] = 45.0
	m.update(tk, 0)
	var s = _screen(m, phone)
	for state in range(1, 9):
		_at(m, state)
		s.refresh(0)
		var face: Control = s.out if state == 8 else (s.cube.core_face if state == 1 else s.cube.face)
		var placed: Vector2 = s.out.position if state == 8 else s.cube.position + s.cube.content.position
		var band: Rect2 = Rect2(Vector2(0, s.dials.size.y), Vector2(phone.x, s.chat.position.y - s.dials.size.y))
		var errors: Array = []
		for it: Dictionary in face.items:
			for p: Vector2 in _mark_points(it):
				if not band.grow(0.5).has_point(placed + p): errors.append([it.type, "band", p])
				if state <= 6 and p.distance_to(face.size / 2) > face.size.x / 2 + 0.5: errors.append([it.type, "disc", p])
				if state == 7 and not Rect2(Vector2.ZERO, face.size).grow(0.5).has_point(p): errors.append([it.type, "plate", p])
		check(errors.is_empty(), "state %d all %d drawn items inside their band and disc/plate %s: %s" % [state, face.items.size(), phone, errors.slice(0, 3)])
	s.free()
