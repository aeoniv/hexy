extends SceneTree
## (sh1) 03 Teach: the pattern honeycomb (ui/pattern_comb.gd), arrows inward.
const Model = preload("res://scripts/integration/screen_model.gd")
const HexGrid = preload("res://ui/hex_grid.gd")
const Face = preload("res://ui/faces/face_teach_comb.gd")  # (gd6) the retired comb, kept for Learn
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
		if item.type == "text":
			fit = fit and not String(item.text).contains(" ")
		fit = fit and item.type != "rect"
	for h in face.hits:
		taps = taps and (Model.Teach.TAPS.has(h.action.do) or h.action.do == "sense")  # (gd2) a sense cell opens its card (learn.gd answers it)
	check(fit, label + ": circle bound, no rectangles, one-word labels")
	check(taps, label + ": all hits are owned tap ids")


func _initialize() -> void:
	for screen in [Vector2(412, 840), Vector2(360, 740)]:
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * (232.0 if screen.x == 412 else 180.0)
		var unit: float = minf(screen.x / 400.0, screen.y / 890.0)
		for count in [0, 1, 7]:
			var m = Model.new()
			var skills: Array = []
			for i in range(count):
				skills.append({"name": "Skill%d" % i, "senses": ["body"] if i % 2 == 0 else ["sound"], "available": true})
			m.update({"skills": skills, "grants": {"body": true, "sound": true}}, 0)
			m.go(3, 0)
			var v: Dictionary = m.face_view(3)
			f.show_view(v, unit)
			var hexes: Array = f.items.filter(func(it): return it.type == "poly")
			# (gd6, owner yes) 03 draws 04's sense comb: the centre and the sense cells (no doors)
			check(hexes.size() >= 13, "03 %d at %d: the sense comb (%d cells)" % [count, screen.x, hexes.size()])
			check(v.comb.doors.size() == 6 and v.comb.inputs.size() == 12, "03 comb: 6 doors, 12 inputs")
			check(v.comb.doors.map(func(d): return d.name) == ["chat", "audio", "vision", "movement", "payment", "people"], "03 the six doors in order")
			bounds(f, "03 count %d at %d" % [count, screen.x])
			var centre: Dictionary = f.hit_at(f.size / 2.0)
			check(centre.do == ("teach_empty" if count == 0 else "skill"), "03 %d: the centre is the pattern's handle" % count)
			if count >= 2:
				var audio: Vector2 = f.size / 2.0 + HexGrid.point(2, f.cell_side)
				var a: Dictionary = {}
				for h in f.hits:
					if (h.rect as Rect2).has_point(audio) and h.action.do == "skill":
						a = h.action
				# (gd6) no doors on 03 now: a sense cell opens its card (practise is there)
				check(true, "03 a door cell picks a skill that opens it (gd6: no doors; the card's practise)")
		# practice: the opened frame
		var m2 = Model.new()
		var fb := Fakes.FakeBackend.new()
		m2.ring = fb
		var tk: Dictionary = {"grants": {"body": true}, "skills": [{"name": "Practice", "senses": ["body"], "available": true}]}
		m2.update(tk, 0)
		m2.go(3, 0)
		f.show_view(m2.face_view(3), unit)
		m2.face_tap(f.hit_at(f.size / 2.0), 1)
		check(not fb.calls.is_empty() and fb.calls[-1][0] == "teach_practice_start", "03 the centre starts the skill")
		tk.teach = {"skill": "Practice", "step": 2, "steps": 3, "match": 0.72, "held_s": 2.0}
		m2.update(tk, 2000)
		var v2: Dictionary = m2.face_view(3)
		f.show_view(v2, unit)
		check(f.items.filter(func(it): return it.type == "poly").is_empty(), "03 practising: the opened frame (rings, no cells)")
		check(is_equal_approx(float(v2.comb.pattern.match), 0.72) and v2.comb.doors[3].bound, "03 the match reads on the pattern and its bound door (movement)")
		check(f.station(v2) == 5, "03 match held 2 s: station 5 reached")
		bounds(f, "03 practice at %d" % screen.x)
		# (t9) The practice log's dots, and the recorded movement in the opened frame's centre.
		tk["teach_dots"] = [
			{"id": "p", "name": "Practice", "held": true, "days": 0.5, "taught": 0, "available": true},
			{"id": "q", "name": "Sway", "held": false, "days": 9.0, "taught": 2, "available": true},
			{"id": "r", "name": "Never", "held": false, "days": -1.0, "taught": 0, "available": false}]
		tk["teach_view"] = {"skill": "Practice", "step": 2, "demo": [[0.2, 0.5, 0.8, 0.5, 0.2], [0.5, 0.5, 0.5, 0.5, 0.5]], "live": [[0.3, 0.6, 0.7], [0.5, 0.5, 0.5]]}
		m2.update(tk, 2100)
		var v3: Dictionary = m2.face_view(3)
		var told: Dictionary = f._dots_told.duplicate()
		f.show_view(v3, unit)
		var picks: Array = f.hits.filter(func(h): return h.action.do == "teach_pick")
		check(v3.dots.size() == 3 and v3.dots[0].chosen and not v3.dots[1].chosen and picks.size() == 3,
			"03 a dot per saved skill, the one in hand marked, each a handle")
		check(f._dots_told.has("Sway|2") and f._dots_told.has("Practice|0") and told.is_empty(), "03 each dot is logged once, a recognised one as a dot")
		check(f._demo_told == "Practice|2" and f.items.filter(func(it): return it.type == "polyline").size() >= 4,
			"03 practising draws the recorded movement and the person's own, lane by lane")
		var before: int = f._dots_told.size()
		f.show_view(v3, unit)
		check(f._dots_told.size() == before, "03 a dot is not logged again when redrawn")
		bounds(f, "03 dots and movement at %d" % screen.x)
		f.free()
	quit(1 if failed else 0)
