extends SceneTree
const Model = preload("res://scripts/integration/screen_model.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Face = preload("res://ui/faces/face_teach.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok

func bounds(face: Control, label: String) -> void:
	var fit: bool = true
	var taps: bool = true
	for item in face.items:
		var r: Rect2 = item.rect
		for p in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			fit = fit and p.distance_to(face.size / 2.0) <= face.size.x / 2.0
		if item.type == "hex":
			fit = fit and not item.handle.word.contains(" ")
		else:
			fit = fit and item.type == "flare"
	for h in face.hits:
		taps = taps and Model.Teach.TAPS.has(h.action.do)
	check(fit, label + ": circle bound and one-word hex handles")
	check(taps, label + ": all hits are owned tap ids")

func show(f: Control, m: Object, unit: float, phase: String, width: int) -> void:
	var v: Dictionary = m.face_view(4)
	f.show_view(v, unit)
	check(v.phase == phase, "04 %s at %d: model phase" % [phase, width])
	var hexes: Array = f.items.filter(func(it): return it.type == "hex")
	check(hexes.size() == (8 if phase in ["captured", "saving", "failed"] else 7),
		"04 %s at %d: sources and centre or review pair" % [phase, width])
	for i in range(6):
		check(absf(hexes[i].handle.centre.distance_to(f.size / 2.0) - Geometry.honeycomb_pitch() * f.cell_unit()) < 0.01,
			"04 %s source %d: kit pitch" % [phase, i])
	if phase in ["captured", "saving", "failed"]:
		var clear: bool = hexes[6].handle.word == "" and hexes[7].handle.word == ""
		for i in range(6):
			for j in [6, 7]:
				clear = clear and Geometry2D.intersect_polygons(hexes[i].handle.points(), hexes[j].handle.points()).is_empty()
		check(clear, "04 %s: unlabelled review pair clears sources" % phase)
	else:
		check(hexes[-1].handle.centre.distance_to(f.size / 2.0) <= 0.5, "04 %s: centre within half a pixel" % phase)
	if phase == "saving":
		check(not f.hits.any(func(h): return h.action.do in ["teach_keep", "teach_discard"]), "04 saving: no review hits")
	bounds(f, "04 %s at %d" % [phase, width])

func hit(f: Control, id: String, m: Object, now: int) -> Dictionary:
	var matches: Array = f.hits.filter(func(h): return h.action.do == id)
	check(not matches.is_empty(), "04 reachable " + id)
	return m.face_tap(f.hit_at(matches[0].rect.get_center()), now) if not matches.is_empty() else {}

func cycle(f: Control, unit: float, width: int, refuse: bool) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.defer_save = true
	var tk: Dictionary = fb.tick_fields(0.7)
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	show(f, m, unit, "idle", width)
	var start: Vector2 = f.items[2].handle.centre
	f.pan({"origin": f.size / 2.0 + Vector2(60, 0) * f.cell_unit(), "step": Vector2(8, 0)})
	check(f.items[2].handle.centre.distance_to(start + Vector2(8, 0)) < 0.01
		and f.hit_at(f.items[2].handle.centre).do == "chip", "04 pan moves the source and its hit")
	f.pan({"origin": f.size / 2.0 + Vector2(60, 0) * f.cell_unit(), "step": Vector2(-8, 0)})
	show(f, m, unit, "idle", width)
	var chip: Array = f.hits.filter(func(h): return h.action.get("sense") == "body")
	check(not chip.is_empty(), "04 Body source has a hit")
	if not chip.is_empty():
		m.face_tap(f.hit_at(chip[0].rect.get_center()), 1)
	f.show_view(m.face_view(4), unit)
	hit(f, "rec", m, 2)
	check(fb.calls[-1] == ["teach_start", {"senses": ["body"]}], "04 start sends only source")
	m.update(fb.tick_fields(0.7), 9000)
	show(f, m, unit, "recording", width)
	hit(f, "rec", m, 9001)
	m.update(fb.tick_fields(0.7), 9002)
	show(f, m, unit, "captured", width)
	check(m.card_field == "Recorded skill", "04 captured proposes name in chat field")
	if refuse:
		fb.refuse["teach_save"] = "save failed"
	var result: Dictionary = hit(f, "teach_keep", m, 9003)
	check(result.get("run_save", false), "04 Keep launches model save worker")
	show(f, m, unit, "saving", width)
	var completed: bool = false
	for frame in range(300):
		await process_frame
		if m.poll_save(9004 + frame):
			completed = true
			break
	check(completed and fb.calls[-1][0] == "teach_save", "04 worker completes through fake backend")
	show(f, m, unit, "failed" if refuse else "saved", width)
	if refuse:
		hit(f, "teach_discard", m, 9400)
		check(m.face_view(4).phase == "idle", "04 Discard closes failed draft")
	m.finish_save()

func _initialize() -> void:
	for screen in [Vector2(412, 840), Vector2(360, 740)]:
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * (232.0 if screen.x == 412 else 180.0)
		var unit: float = minf(screen.x / 400.0, screen.y / 890.0)
		await cycle(f, unit, int(screen.x), false)
		await cycle(f, unit, int(screen.x), true)
		var m = Model.new()
		m.update({}, 0)
		f.show_view(m.face_view(4), unit)
		check(f.items.filter(func(it): return it.type == "hex" and it.handle.mode == Hex.Mode.DIM).size() == 6,
			"04 fresh: all six sources dim")
		bounds(f, "04 fresh at %d" % screen.x)
		f.free()
	quit(1 if failed else 0)
