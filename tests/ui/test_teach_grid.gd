extends SceneTree
## (gd6, owner-approved Teach redesign) THE VISION GRID: hex axial coordinates, no two cells
## overlapping, pan and zoom held in bounds; the face lays one click target per cell, and a
## click on a cell is said in the chat (teach_tap) or opens the take full.
const TeachGrid = preload("res://ui/teach_grid.gd")
const Face = preload("res://ui/faces/face_teach.gd")
const Kit = preload("res://ui/kit.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const MockAr = preload("res://tests/logic/lens/mock_ar.gd")
const ArRoom = preload("res://scripts/logic/lens/ar_room.gd")
var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	# axial: ring spiral, 1 + 6 + 12 cells in rings 0..2, each coordinate once
	var seen: Dictionary = {}
	var rings: Array[int] = [0, 0, 0]
	for k in range(19):
		var qr: Vector2i = TeachGrid.axial(k)
		seen[qr] = true
		rings[TeachGrid.ring(qr)] += 1
	check(TeachGrid.axial(0) == Vector2i.ZERO, "cell 0 is the centre")
	check(seen.size() == 19 and rings == [1, 6, 12], "19 distinct axial cells, rings %s" % str(rings))
	# no overlaps: centres at least one pitch (s sqrt 3) apart; neighbours exactly one pitch
	var s: float = 10.0
	var lay: Array[Dictionary] = TeachGrid.layout(37, s)
	var close: int = 0
	var touching: int = 0
	for a in range(lay.size()):
		for b in range(a + 1, lay.size()):
			var d: float = Vector2(lay[a]["at"]).distance_to(Vector2(lay[b]["at"]))
			if d < s * sqrt(3.0) - 0.01:
				close += 1
			if absf(d - s * sqrt(3.0)) < 0.01:
				touching += 1
	check(close == 0, "no two cells overlap (%d too close)" % close)
	check(touching == 90, "edge-to-edge honeycomb (%d shared edges)" % touching)
	check(Vector2(lay[1]["at"]).length() > 0.0 and absf(Vector2(lay[1]["at"]).length() - s * sqrt(3.0)) < 0.01, "ring 1 one pitch from the centre")
	# pan bounds: a small grid at zoom 1 does not pan; zoomed it pans, never past its extent
	check(TeachGrid.pan_limit(7, s, 1.0, 100.0) == 0.0, "7 cells fit the disc: no pan")
	var lim: float = TeachGrid.pan_limit(37, s, 2.25, 100.0)
	check(lim > 0.0 and absf(lim - (TeachGrid.extent(37, s) * 2.25 - 100.0)) < 0.01, "zoomed: pan reach = extent x zoom - radius (%.1f)" % lim)
	check(TeachGrid.clamp_pan(Vector2(1000, 0), 37, s, 2.25, 100.0).length() <= lim + 0.01, "a far pan is held at the reach")
	check(TeachGrid.clamp_pan(Vector2(5, 5), 7, s, 1.0, 100.0) == Vector2.ZERO, "nothing to pan: offset held at zero")
	# zoom bounds
	check(TeachGrid.step_zoom(1.0, "in") == 1.0 and TeachGrid.step_zoom(2.25, "out") == 2.25, "zoom held to its steps")
	check(TeachGrid.step_zoom(1.0, "out") == 1.5, "a pinch out zooms one step")

	# the face: one click target per cell, each a teach_cell of its kind; no rectangles drawn
	var cells: Array = [{"kind": "look", "id": "look", "lens": true, "text": "a cup", "jpeg": PackedByteArray()},
		{"kind": "find", "id": "cup", "label": "cup", "conf": 0.82},
		{"kind": "find", "id": "chair", "label": "chair", "conf": 0.55},
		{"kind": "gallery", "id": "a.jpg", "path": "user://none/a.jpg", "clip": false},
		{"kind": "gallery", "id": "b.mp4", "path": "user://none/b.mp4", "clip": true}]
	var f = Face.new()
	f.size = Vector2(232, 232)
	f.show_view({"grid": cells, "open_take": ""}, 1.0)
	var kinds: Array = f.hits.map(func(h: Dictionary) -> String: return String(h.action.get("kind", "")))
	check(f.hits.size() == 5 and kinds.count("find") == 2 and kinds.count("gallery") == 2 and kinds.has("look"), "one click target per cell %s" % str(kinds))
	check(f.items.filter(func(it: Dictionary) -> bool: return String(it.get("type", "")) == "rect").is_empty(), "no rectangles drawn")
	check(not f.pan({"origin": Vector2(116, 116), "step": Vector2(30, 0), "phase": "move"}), "5 cells fit: a drag turns the cube")
	f.zoom_step("out")
	f.zoom_step("out")
	check(f.zoom == 2.25, "two pinches out: zoom 2.25")
	check(f.pan({"origin": Vector2(116, 116), "step": Vector2(5000, 0), "phase": "move"}), "zoomed: the drag pans the grid")
	check(f.offset.length() <= TeachGrid.pan_limit(5, 116.0 * Face.CELL_FRAC, 2.25, 116.0) + 0.01, "the pan held at its reach (%.1f)" % f.offset.length())
	# (build 144) each skill shows its result in its cell
	var sk: Array = [{"kind": "look", "id": "look"},
		{"kind": "skill", "id": "find", "label": "Find", "target": "cup", "bearing": 20.0, "level": 0.2, "box": {"x": 0.6, "y": 0.3, "w": 0.2, "h": 0.2}},
		{"kind": "skill", "id": "person", "label": "Person", "lit": true, "bearing": -10.0, "near": 0.5},
		{"kind": "skill", "id": "motion", "label": "Motion", "vx": 0.4, "vy": 0.0, "frames": 3},
		{"kind": "skill", "id": "loom", "label": "Loom", "looming": 0.6, "startle": 0.3, "frames": 3}]
	sk[0]["health"] = "pass"
	var f2 = Face.new()
	f2.size = Vector2(232, 232)
	f2.show_view({"grid": sk, "open_take": "", "active": "loom"}, 1.0)
	var texts: Array = f2.items.filter(func(it: Dictionary) -> bool: return it.has("text")).map(func(it: Dictionary) -> String: return String(it.text))
	check(texts.has("Find") and texts.has("Loom"), "each skill cell carries its own word %s" % str(texts))
	var greens: int = f2.items.filter(func(it: Dictionary) -> bool: return it.get("stroke", it.get("color")) == Face.PASS_C).size()
	var reds: int = f2.items.filter(func(it: Dictionary) -> bool: return it.get("stroke", it.get("color")) == Face.FAIL_C).size()
	check(greens == 1, "the centre's rim is green when the camera passed its self-test")
	check(reds >= 3, "loom active: its rings on the picture turn red while the escape drives (%d)" % reds)
	f2.show_view({"grid": sk, "open_take": "", "active": "find"}, 1.0)
	check(texts.has("cup") or f2.items.any(func(it: Dictionary) -> bool: return String(it.get("text", "")) == "cup"), "find active: the target's word on the picture")
	f2.show_view({"grid": sk, "open_take": "", "active": "motion"}, 1.0)
	var arrows: int = f2.items.filter(func(it: Dictionary) -> bool: return String(it.get("type", "")) == "line" and it.get("color") == Kit.GOLD).size()
	check(arrows >= 12, "motion active: a field of flow arrows over the picture (%d)" % arrows)
	f2.free()
	f.show_view({"grid": cells, "open_take": "user://none/a.jpg"}, 1.0)
	check(f.hits.size() == 1 and String(f.hits[0].action.do) == "teach_close", "an open take: one click closes it")
	f.free()

	# the model: a click is said in the chat; a gallery click opens the take; Share has no gallery
	var m = Model.new()
	m.update({"net": {"takes": [{"name": "a.jpg", "path": "user://none/a.jpg"}]}}, 0)
	var v: Dictionary = m.face_view(3)
	var g: Array = v.grid
	check(String(g[0].kind) == "look" and g.filter(func(c: Dictionary) -> bool: return String(c.kind) == "gallery").size() == 1, "the grid: look at the centre, the take a gallery cell")
	m.face_tap({"do": "teach_cell", "kind": "look", "id": "look"}, 10)
	check(String(m.get_meta("teach_grid_said", "")).begins_with("cells=8 look=1 skills=5 find=0 gallery=1"), "teach_grid proof %s" % String(m.get_meta("teach_grid_said", "")))
	m.face_tap({"do": "teach_cell", "kind": "gallery", "id": "a.jpg"}, 20)
	check(String(m.face_view(3).open_take) == "user://none/a.jpg", "a gallery click opens the take")
	m.face_tap({"do": "teach_close"}, 30)
	check(String(m.face_view(3).open_take) == "", "one click closes it")
	check(not m.face_view(6).has("gallery"), "Share shows no gallery")
	# (build 142) vision skills: ring 1 around look, each with a level; a click offers try / teach it
	var ring1: Array = (m.face_view(3).grid as Array).slice(1, 7)
	check(ring1.all(func(c: Dictionary) -> bool: return String(c.kind) in ["skill", "slot"]) and ring1.filter(func(c: Dictionary) -> bool: return String(c.kind) == "skill").size() == 5 and ring1.map(func(c: Dictionary) -> String: return String(c.id)).slice(0, 5) == ["find", "person", "motion", "loom", "room"],
		"ring 1 holds the vision skills %s" % str(ring1.map(func(c: Dictionary) -> String: return String(c.id))))
	check(ring1.all(func(c: Dictionary) -> bool: return c.has("level")), "every skill cell has a level (its arc)")
	var gl: Array = (m.face_view(3).grid as Array)
	check(String(gl[7].kind) == "gallery", "the take sits outside the skill ring")
	m.go(3, 40)
	check(not (m.face_view(3).grid as Array).any(func(c: Dictionary) -> bool: return String(c.id) in ["body", "light", "wave", "cover", "check"]), "no non-camera skills on Teach")
	# (build 148) a click SELECTS the skill (its one pipe runs); a second click deselects it
	m.face_tap({"do": "teach_cell", "kind": "skill", "id": "person"}, 50)
	check(String(m.face_view(3).active) == "person", "a click selects Person")
	var live: Array = (m.face_view(3).grid as Array).filter(func(c: Dictionary) -> bool: return String(c.kind) == "skill" and (c.has("box") or c.has("frames") or c.has("pins")))
	check(live.all(func(c: Dictionary) -> bool: return String(c.id) == "person"), "only the active cell carries live readings")
	m.face_tap({"do": "teach_cell", "kind": "skill", "id": "person"}, 55)
	check(String(m.face_view(3).active) == "", "a second click deselects it")
	# ROOM (ARCore, IxAr through ar_room.gd): unsupported here -> dashed
	var rm: Dictionary = (m.face_view(3).grid as Array).filter(func(c: Dictionary) -> bool: return String(c.id) == "room")[0]
	check(not bool(rm.ready), "room unsupported off a phone: dashed")
	# supported (mock plugin): try pins the centre, the cell counts pins with the nearest's distance,
	# each pin is an outer-ring anchor cell; find says the nearest
	var mk = MockAr.new()
	var room = ArRoom.new(mk)
	m.set_meta("ar_room", room)
	m.set_meta("anchor_feed", room)
	m.remove_meta("teach_room_ok")
	m.face_tap({"do": "teach_cell", "kind": "skill", "id": "room"}, 70)
	var rg: Dictionary = m.guide_view()
	check(String(rg.text).contains("pin spots in this room") and (rg.chips as Array).map(func(c: Dictionary) -> String: return String(c.label)) == ["pin", "find"],
		"room: what it is for, with try / find %s" % str(rg))
	m.guide_pressed("pin", 80)
	check(mk.calls.has("start:room") and mk.list.size() == 1, "try starts AR and pins one anchor %s" % str(mk.calls))
	rm = (m.face_view(3).grid as Array).filter(func(c: Dictionary) -> bool: return String(c.id) == "room")[0]
	check(bool(rm.ready) and int(rm.anchors) == 1 and absf(float(rm.distance) - 1.1) < 0.01 and rm.has("bearing"), "room cell: 1 pin, nearest 1.1 m with a bearing %s" % str(rm))
	check((m.face_view(3).grid as Array).filter(func(c: Dictionary) -> bool: return String(c.kind) == "anchor").size() == 1, "the pin is an anchor cell on the outer ring")
	check(String(m.get_meta("teach_room_said", "")).begins_with("state=running anchors=1"), "teach_room proof %s" % String(m.get_meta("teach_room_said", "")))
	m.face_tap({"do": "teach_skill_run", "id": "room", "how": "find"}, 90)
	var mk2 = MockAr.new()
	mk2.why = "arcore not installed"
	var room2 = ArRoom.new(mk2)
	m.set_meta("ar_room", room2)
	m.remove_meta("teach_room_ok")
	m.face_tap({"do": "teach_cell", "kind": "skill", "id": "room"}, 100)
	check((m.guide_view().chips as Array).map(func(c: Dictionary) -> String: return String(c.label)) == ["install"], "ARCore not installed: the install chip")
	mk.free()
	mk2.free()
	# (build 145) the fly eye on the camera: a pattern sliding right reads rightward optic flow
	var TF = load("res://scripts/integration/teach_find.gd")
	var tf = TF.new()
	var vx_sum: float = 0.0
	for k in range(6):
		var img := Image.create(64, 48, false, Image.FORMAT_RGB8)
		for y in range(48):
			for x in range(64):
				var lum: float = 0.5 + 0.5 * sin(float(x - k * 2) * 0.5)
				img.set_pixel(x, y, Color(lum, lum, lum))
		var e: Dictionary = tf.eye_step(img.save_jpg_to_buffer(0.95), 1000 + k * 100)
		vx_sum += float(e.get("vx", 0.0))
	check(vx_sum > 0.0, "a scene sliding right reads rightward flow in the fly optic lobe (sum vx %.3f)" % vx_sum)
	tf.free()
	# (build 147) the same frame reaches the fly brain's eye
	var FB = load("res://scripts/logic/brain/fly_brain.gd")
	var fb = FB.new()
	var cells16: Array = []
	for k in range(16 * 12):
		cells16.append(float(k % 16) / 16.0)
	var organ: String = fb.route_sense({"kind": "sense", "organ": "compound_eye", "value": 0.5, "meta": {"thumbnail": cells16, "thumb_w": 16, "source": "camera"}})
	check(organ == "compound_eye", "the camera frame routes into the fly brain's compound eye (%s)" % organ)
	_test_pipes()
	quit(1 if failed else 0)


## (build 148) STRICTLY ONE PIPE: the controller (teach_find._pipes) over a mock camera seam.
class MockWorld:
	extends Node
	var armed: bool = false
	var target: String = ""
	var cam: bool = false
	var every: int = 0
	func find_armed() -> bool: return armed
	func find_target() -> String: return target
	func find(t: String) -> bool:
		if cam:
			return false
		armed = true
		target = t
		return true
	func disarm(_why: String = "") -> void:
		armed = false
		target = ""
	func camera_only(on: bool) -> bool:
		if on and armed:
			return false
		cam = on
		return cam
	func camera_only_on() -> bool: return cam
	func looking() -> bool: return false
	func set_detect_every(ms: int) -> void: every = ms


class MockModel:
	extends RefCounted
	var state: int = 3


func _test_pipes() -> void:
	var TM = load("res://scripts/integration/model/teach.gd")
	for a: String in ["", "find", "person", "motion", "loom", "room"]:
		var pp: Dictionary = TM.pipes_for(a)
		var n: int = [pp.detector, pp.eye, pp.ar].filter(func(x: bool) -> bool: return x).size()
		check(n == (0 if a == "" else 1), "pipes for '%s': %d on %s" % [a, n, str(pp)])
	var TF = load("res://scripts/integration/teach_find.gd")
	var tf = TF.new()
	var w := MockWorld.new()
	var mm := MockModel.new()
	tf.world = w
	tf.model_of = func() -> Object: return mm
	tf._pipes(true, 1000)
	check(w.cam and not w.armed, "nothing chosen: the camera alone, no detection")
	mm.set_meta("teach_active", "person")
	tf._pipes(true, 1100)
	check(w.armed and w.target == "person" and not w.cam and w.every == 333, "Person: the detector alone at <= 3 fps")
	mm.set_meta("teach_active", "motion")
	tf._pipes(true, 1200)
	check(not w.armed and w.cam, "Motion: the detector stops, the camera feeds the fly eye")
	mm.set_meta("teach_active", "find")
	mm.set_meta("teach_find_target", "cup")
	tf._pipes(true, 1300)
	check(w.armed and w.target == "cup" and not w.cam, "Find: the detector on the chosen thing")
	tf._pipes(false, 1400)
	check(not w.armed and not w.cam, "leaving Teach stops everything, the camera too")
	w.free()
	tf.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
