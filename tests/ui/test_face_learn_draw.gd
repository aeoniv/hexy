extends SceneTree
## (sh1) 04 Learn: the Teach honeycomb with every arrow flipped.
const Model = preload("res://scripts/integration/screen_model.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Face = preload("res://ui/faces/face_learn.gd")
const TeachFace = preload("res://ui/faces/face_teach.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Style = preload("res://ui/style.gd")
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
	# (gd2) every sense cell opens its card: the twelve inputs (and the centre, the last used)
	var cells: Array = f.hits.filter(func(h): return h.action.do == "sense")
	var names: Dictionary = {}
	for h in cells:
		names[String(h.action.sense)] = true
	check(names.size() == 12, "04 each of the twelve sense cells opens its card (%d)" % names.size())
	var motion: Array = cells.filter(func(h): return h.action.get("sense") == "motion")
	if not motion.is_empty():
		m.face_tap(motion[0].action, 1)
	check(String(Sense.card(m).get("input", "")) == "motion" and String(Sense.card(m).get("section", "")) == "new", "04 the motion card opens on NEW SKILL")
	check(fb.calls[-1] == ["learn_record_start", {"senses": ["body"], "auto": true, "input": "motion"}], "04 NEW SKILL starts catching motion by itself (no record button)")
	check(not f.hits.any(func(h): return h.action.do in ["rec", "chip"]), "04 no record button and no sense chip")
	m.update(fb.tick_fields(0.7), 9000)
	f.show_view(m.face_view(4), unit)
	var caught: Callable = func(): return ((m.face_view(4).comb.inputs as Array).filter(func(c): return c.name == "motion")[0].slots as Array).filter(func(sl): return sl.kind == "caught")
	var known: Array = ((m.face_view(4).comb.inputs as Array).filter(func(c): return c.name == "motion")[0].slots as Array).filter(func(sl): return sl.kind == "known")
	check(known.size() == 1 and caught.call().size() == 1 and is_zero_approx(float(caught.call()[0].level)), "04 the motion cell: one known skill (wave), its next slot the skill being caught, 0 of 3")
	check(String(m.guide_view(4).text).begins_with("Do the movement once") and (m.guide_view(4).chips as Array).is_empty(), "04 the guide says the one next action, no chip")
	check(f.items.any(func(it): return it.type == "poly" and it.stroke == f.GOLD), "04 the open card's cell has a gold rim")
	fb.catch_example(1500)
	m.update(fb.tick_fields(0.7), 9001)
	f.show_view(m.face_view(4), unit)
	check(absf(float(caught.call()[0].level) - 1.0 / 3.0) < 0.01, "04 one example caught: a third of the slot drawn")
	check(String(m.guide_view(4).text) == "Good · do it twice more", "04 after one example: do it twice more")
	check(f.items.any(func(it): return it.type == "line" and it.color == f.GOLD and it.width == Style.STRUT * unit), "04 the caught third is drawn gold on its edge")
	fb.catch_example(1200)
	m.update(fb.tick_fields(0.7), 9002)
	check(String(m.guide_view(4).text) == "Good · do it once more", "04 after two: do it once more")
	fb.catch_example(1300)
	m.update(fb.tick_fields(0.7), 9006)
	f.show_view(m.face_view(4), unit)
	check(m.face_view(4).phase == "captured" and m.card_field == "Motion 1", "04 three examples caught: Hexy proposes a name (Motion 1)")
	var nv: Dictionary = m.sense_card_view().new
	check(String(nv.phase) == "captured" and int(nv.caught) == 3 and (nv.traces as Array).size() == 3, "04 NEW SKILL holds the three caught examples, drawn")
	if refuse:
		fb.refuse["learn_record_save"] = "save failed"
	var result: Dictionary = m.face_tap({"do": "sense_name"}, 9007)
	check(result.get("run_save", false), "04 name it keeps the caught set (the save worker)")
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
