extends SceneTree
## (sh1) 04 Learn: the Teach honeycomb with every arrow flipped.
const Model = preload("res://scripts/integration/screen_model.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Face = preload("res://ui/faces/face_learn.gd")
const TeachFace = preload("res://ui/faces/face_teach.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


## How far from `c` an item's drawing reaches (its geometry, not its bounding box).
func reach(item: Dictionary, c: Vector2) -> float:
	match String(item.type):
		"poly", "polyline":
			var far: float = 0.0
			for p: Vector2 in item.pts:
				far = maxf(far, p.distance_to(c))
			return far
		"circle", "arc":
			return item.c.distance_to(c) + item.r
		"line":
			return maxf(item.a.distance_to(c), item.b.distance_to(c))
	var r: Rect2 = item.rect
	var f: float = 0.0
	for p in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
		f = maxf(f, p.distance_to(c))
	return f


func bounds(face: Control, label: String) -> void:
	var fit: bool = true
	var taps: bool = true
	for item in face.items:
		fit = fit and reach(item, face.size / 2.0) <= face.size.x / 2.0 + 1.5
		fit = fit and item.type != "rect"
	for h in face.hits:
		taps = taps and Model.Learn.TAPS.has(h.action.do)
	check(fit, label + ": circle bound, no rectangles")
	check(taps, label + ": all hits are owned tap ids")


func hit(f: Control, id: String, m: Object, now: int) -> Dictionary:
	var matches: Array = f.hits.filter(func(h): return h.action.do == id)
	check(not matches.is_empty(), "04 reachable " + id)
	return m.face_tap(matches[0].action, now) if not matches.is_empty() else {}


func cycle(f: Control, unit: float, width: int, refuse: bool) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.defer_save = true
	m.update(fb.tick_fields(0.7), 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	f.show_view(m.face_view(4), unit)
	check(f.items.filter(func(it): return it.type == "poly").size() == 19, "04 idle at %d: 19 honeycomb cells" % width)
	bounds(f, "04 idle at %d" % width)
	var chip: Array = f.hits.filter(func(h): return h.action.get("sense") == "body")
	check(not chip.is_empty(), "04 an input cell records from body")
	if not chip.is_empty():
		m.face_tap(chip[0].action, 1)
	f.show_view(m.face_view(4), unit)
	# (gd1) the chosen sense is solid: its cell filled gold, the others outline
	var solid: Array = f.items.filter(func(it): return it.type == "poly" and it.fill == f.CHOSEN_FILL)
	check(solid.size() == 3, "04 the chosen sense's input cells are solid (motion, tilt, body: %d)" % solid.size())
	hit(f, "rec", m, 2)
	check(fb.calls[-1] == ["learn_record_start", {"senses": ["body"]}], "04 start sends only the chosen sense")
	fb.learn["elapsed_s"] = 4.2
	m.update(fb.tick_fields(0.7), 9000)
	f.show_view(m.face_view(4), unit)
	var c0: Vector2 = f.size / 2.0
	var secs: Array = f.items.filter(func(it): return it.type == "text" and String(it.text) == "0:04" and (it.rect as Rect2).get_center().distance_to(c0) < f.size.x * 0.15)
	var ring: Array = f.items.filter(func(it): return it.type == "arc" and it.c == c0 and it.color == f.GOLD and absf(float(it.a1) - float(it.a0) - TAU * 0.42) < 0.01)
	check(secs.size() == 1 and ring.size() == 1, "04 recording: the centre shows the elapsed 0:04 and a gold ring 0.42 round (%d, %d)" % [secs.size(), ring.size()])
	check(f.items.any(func(it): return it.type == "circle" and it.filled and it.color == f.CHOSEN_FILL), "04 recording: the chosen input is solid in the opened frame")
	check(m.face_view(4).phase == "recording" and f.items.filter(func(it): return it.type == "poly").is_empty(), "04 recording: the opened frame")
	bounds(f, "04 recording at %d" % width)
	hit(f, "learn_record_pause", m, 9001)
	m.update(fb.tick_fields(0.7), 9002)
	check(String(m.face_view(4).get("state", "")) == "paused", "04 centre pauses recording")
	f.show_view(m.face_view(4), unit)
	hit(f, "learn_record_resume", m, 9003)
	m.update(fb.tick_fields(0.7), 9004)
	f.show_view(m.face_view(4), unit)
	hit(f, "learn_record_finish", m, 9005)
	m.update(fb.tick_fields(0.7), 9006)
	f.show_view(m.face_view(4), unit)
	check(m.face_view(4).phase == "captured" and m.card_field == "Recorded skill", "04 captured proposes a name")
	if refuse:
		fb.refuse["learn_record_save"] = "save failed"
	var result: Dictionary = hit(f, "learn_keep", m, 9007)
	check(result.get("run_save", false), "04 the centre keeps the draft")
	var completed: bool = false
	for frame in range(300):
		await process_frame
		if m.poll_save(9004 + frame):
			completed = true
			break
	check(completed and fb.calls[-1][0] == "learn_record_save", "04 the save completes through the fake backend")
	f.show_view(m.face_view(4), unit)
	if refuse:
		hit(f, "learn_record_discard", m, 9400)
		check(m.face_view(4).phase == "idle", "04 Discard closes the failed draft")
	m.finish_save()


func _initialize() -> void:
	for screen in [Vector2(412, 840), Vector2(360, 740)]:
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * (232.0 if screen.x == 412 else 180.0)
		var unit: float = minf(screen.x / 400.0, screen.y / 890.0)
		await cycle(f, unit, int(screen.x), false)
		await cycle(f, unit, int(screen.x), true)
		# equivariant under the flip: same cells as 03, every arrow reversed
		var m = Model.new()
		m.update({"grants": {"body": true}}, 0)
		var l = TeachFace.new()
		root.add_child(l)
		l.size = f.size
		l.show_view(m.face_view(3), unit)
		f.show_view(m.face_view(4), unit)
		var heads: Callable = func(face): return face.items.filter(func(it): return it.type == "circle" and it.filled and it.color == face.RIM_DIM).map(func(it): return it.c)
		var lp: Array = l.items.filter(func(it): return it.type == "poly").map(func(it): return it.pts[0])
		var tp: Array = f.items.filter(func(it): return it.type == "poly").map(func(it): return it.pts[0])
		check(lp == tp, "04 the same 19 cells as 03")
		var arrows_l: Array = l.items.filter(func(it): return it.type == "line" and it.color == l.RIM)
		var arrows_t: Array = f.items.filter(func(it): return it.type == "line" and it.color == f.RIM)
		var flipped: bool = arrows_l.size() == arrows_t.size() and arrows_l.size() == 24
		for i in range(mini(arrows_l.size(), arrows_t.size())):
			var ml: Vector2 = (arrows_l[i].a + arrows_l[i].b) / 2.0
			var mt: Vector2 = (arrows_t[i].a + arrows_t[i].b) / 2.0
			flipped = flipped and ml.is_equal_approx(mt) and (arrows_l[i].b - arrows_l[i].a).is_equal_approx(arrows_t[i].a - arrows_t[i].b)
		check(flipped, "04 every arrow of 03 reversed (equivariant under the flip)")
		var heads_t: Array = f.items.filter(func(it): return it.type == "polyline" and it.color == f.RIM and (it.pts as PackedVector2Array).size() == 3)
		check(heads_t.size() == 24, "(cl2) every arrow wears a chevron head: the way it runs is seen (%d)" % heads_t.size())
		check(heads.call(l).size() == heads.call(f).size(), "04 one head per arrow, as 03")
		l.free()
		f.free()
	quit(1 if failed else 0)
