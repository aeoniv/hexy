extends SceneTree
## (sh1, gd5) 04 Learn's honeycomb. (gd5, owner on build 687: "19 overlapping cells with
## ~30 arrows mixing senses with concepts ... no numbers") 04 holds only the senses Hexy
## reads: the centre, ring 1 (motion light near mic tilt steps), eight of ring 2's
## places (baro loc body peer clock camera sight words); no door. Each cell its name,
## its number in its unit, its trace, its six edges six rule slots; dashed = no reader.
## Arrows only for the rules on: the centre to each cell the rule reads (outward on 04);
## none otherwise. 03 Teach keeps its 19 cells and 24 arrows.
const Model = preload("res://scripts/integration/screen_model.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Face = preload("res://ui/faces/face_learn_comb.gd")  # (gd6) the retired Learn comb, kept
const TeachFace = preload("res://ui/faces/face_teach_comb.gd")  # (gd6) the retired comb, kept for Learn
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Style = preload("res://ui/style.gd")
const Screen = preload("res://ui/screen.gd")
const DOORS: Array = ["chat", "audio", "vision", "movement", "payment", "people"]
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


func _tick(fb: Object, skills: Array) -> Dictionary:
	var tk: Dictionary = fb.tick_fields(0.7)
	tk["sense_now"] = {"accel_ms2": 1.8, "gyro_rad_s": 0.2, "sound": null}
	if not skills.is_empty():
		tk["skills"] = skills
	return tk


func _arrows(f: Control) -> Array:
	return f.items.filter(func(it): return it.type == "line" and it.color == f.RIM)


func _heads(f: Control) -> Array:
	return f.items.filter(func(it): return it.type == "polyline" and it.color == f.RIM and (it.pts as PackedVector2Array).size() == 3)


## (gd5, owner: "0 steps/…" was cut) every one of the 14 cells, each with a long reading:
## its name and its number drawn whole, inside its hexagon's width at that height.
func _fit_all(f: Control, m: Object, fb: Object, width: int) -> void:
	var tk: Dictionary = _tick(fb, [])
	var rd: Callable = func(t: String) -> Dictionary: return {"ok": true, "live": true, "text": t, "short": t, "level": 0.5}
	tk["readers"] = {"light": rd.call("12000 lx"), "near": rd.call("10 cm"), "tilt": rd.call("178°"), "steps": rd.call("120/min"),
		"baro": rd.call("1013.2 hPa"), "loc": rd.call("12500 m"), "pose": rd.call("100 %"), "peer": rd.call("12 near"), "clock": rd.call("23:59")}
	tk["sense_now"] = {"accel_ms2": 19.6, "gyro_rad_s": 0.2, "sound": 1.0}
	m.update(tk, 500)
	f.show_view(m.face_view(4), 1.0 if f.u <= 0.0 else f.u)
	var texts: Array = f.items.filter(func(it): return it.type == "text")
	var cut: Array = texts.filter(func(it): return String(it.text).ends_with("…")).map(func(it): return String(it.text))
	check(cut.is_empty() and texts.size() >= 23, "04 at %d: all 14 cells, name and number whole (%d texts, cut %s)" % [width, texts.size(), str(cut)])
	var s: float = f.cell_side
	var c0: Vector2 = f.size / 2.0
	var out: Array = []
	for c in HexGrid.cells(2, s):
		if int(c.ring) == 0:
			continue
		var at: Vector2 = c0 + Vector2(c.at)
		for it in texts:
			var r: Rect2 = it.rect
			if absf(r.get_center().x - at.x) < s * 0.5 and absf(r.get_center().y - at.y) < s * 0.8:
				var half: float = s - absf(r.get_center().y - at.y) / sqrt(3.0)
				if r.size.x > 2.0 * half + 1.0:
					out.append(String(it.text))
	check(out.is_empty(), "04 at %d: every word inside its hexagon's width %s" % [width, str(out)])


func cycle(f: Control, unit: float, width: int) -> void:
	var fb := Fakes.FakeBackend.new()
	var m = Model.new()
	m.ring = fb
	m.update(_tick(fb, []), 0)
	m.turn_until_ms = 0
	m.go(4, 0)
	m.turn_until_ms = 0
	f.show_view(m.face_view(4), unit)
	check(f.items.filter(func(it): return it.type == "poly").size() == 15, "04 idle at %d: 15 cells, the centre and the 14 senses" % width)
	bounds(f, "04 idle at %d" % width)
	var words: Array = f.items.filter(func(it): return it.type == "text").map(func(it): return String(it.text))
	check(not words.any(func(w): return DOORS.has(w)), "04 at %d: no door on Learn (only senses) %s" % [width, str(words)])
	check(words.has("near") and words.has("steps") and words.has("motion") and words.has("camera") and words.has("1.8 m/s²") and not words.any(func(w): return String(w).ends_with("…")), "04 at %d: near and steps their own cells; motion shows its number %s" % [width, str(words)])
	check(_arrows(f).is_empty() and _heads(f).is_empty(), "04 at %d: no rule on, no arrow" % width)
	_fit_all(f, m, fb, width)
	var cells: Array = f.hits.filter(func(h): return h.action.do == "sense")
	var names: Dictionary = {}
	for h in cells:
		names[String(h.action.sense)] = true
	check(names.size() == 14 and cells.size() == 15, "04 each of the fourteen sense cells opens its card, the centre the last one used (%d, %d)" % [names.size(), cells.size()])
	var motion: Array = cells.filter(func(h): return h.action.get("sense") == "motion")
	if not motion.is_empty():
		m.face_tap(motion[0].action, 1)
	check(String(Sense.card(m).get("input", "")) == "motion" and not fb.calls.any(func(c): return c[0] == "learn_record_start"), "04 the motion card opens; nothing starts by itself")
	check(not f.hits.any(func(h): return h.action.do in ["rec", "chip"]), "04 no record button and no sense chip")
	m.face_tap({"do": "rule_try"}, 2)
	m.update(_tick(fb, []), 9000)
	f.show_view(m.face_view(4), unit)
	check(f.items.any(func(it): return it.type == "poly" and it.stroke == f.GOLD), "04 the open card's cell has a gold rim")
	fb.end_try(true, 0.1, 9.0, "m/s2")
	m.update(_tick(fb, []), 9001)
	f.show_view(m.face_view(4), unit)
	var caught: Array = ((m.face_view(4).comb.learn.ring1 as Array).filter(func(c): return c.name == "motion")[0].slots as Array).filter(func(sl): return sl.kind == "caught")
	check(caught.size() == 1 and absf(float(caught[0].level) - 1.0 / 3.0) < 0.01, "04 one try accepted: a third of the motion cell's next edge")
	check(f.items.any(func(it): return it.type == "line" and it.color == f.GOLD and it.width == Style.STRUT * unit), "04 the caught third is drawn gold on its edge")
	m.face_tap({"do": "sense_close"}, 9002)
	# a rule on: its arrows only, outward from the centre
	var wave: Dictionary = {"id": "s-1", "name": "wave", "steps": 1, "senses": ["body"], "available": true, "examples": 3, "input": "motion",
		"then": "rhythm", "on": true, "watch": ""}
	m.update(_tick(fb, [wave]), 9100)
	f.show_view(m.face_view(4), unit)
	var c0: Vector2 = f.size / 2.0
	var out1: bool = _heads(f).size() == 1 and _arrows(f).size() == 1
	for a in _arrows(f):
		out1 = out1 and (a.b as Vector2).distance_to(c0) > (a.a as Vector2).distance_to(c0)
	check(out1, "04 at %d: one rule on (wave): one arrow, centre -> motion, outward (%d)" % [width, _arrows(f).size()])
	var lit: bool = f.items.any(func(it): return it.type == "line" and it.width == Style.STRUT * unit and it.color == Color(Style.BRIGHT, 1.0))
	check(lit, "04 the rule's edge lit on the motion cell")
	var cover: Dictionary = {"id": "s-2", "name": "cover", "steps": 1, "senses": ["light", "near"], "available": true, "examples": 3, "input": "light",
		"then": "song", "on": true, "watch": ""}
	m.update(_tick(fb, [wave, cover]), 9200)
	f.show_view(m.face_view(4), unit)
	check(_arrows(f).size() == 3 and _heads(f).size() == 3, "04 a light rule: centre -> light, centre -> near (+ wave) = 3 (%d)" % _arrows(f).size())
	cover["on"] = false
	m.update(_tick(fb, [wave, cover]), 9300)
	f.show_view(m.face_view(4), unit)
	check(_arrows(f).size() == 1, "04 a rule off draws no arrow (%d)" % _arrows(f).size())


func _initialize() -> void:
	# the A22 portrait and the Fold cover, laid out as the app lays them out (the disc and its unit)
	for screen in [Vector2(1080, 2408), Vector2(904, 2316)]:
		var L: Dictionary = Screen.layout_rects(screen, Rect2(), 1.0, false, false, 0.0)
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * 2.0 * Style.disc_radius((L.scene as Rect2).size, float(L.u))
		var unit: float = float(L.u)
		await cycle(f, unit, int(screen.x))
		# 03 Teach keeps its own honeycomb: 19 cells, every arrow inward, unchanged
		var m = Model.new()
		m.update({"grants": {"body": true}}, 0)
		var l = TeachFace.new()
		root.add_child(l)
		l.size = f.size
		l.show_view(m.face_view(3), unit)
		# (gd6, owner yes) 03 draws 04's comb too: the senses, no door, no arrow without a rule on
		check(_arrows(l).size() == 0 and _heads(l).size() == 0, "03 is 04's comb: no arrow without a rule on")
		l.free()
		f.free()
	quit(1 if failed else 0)
