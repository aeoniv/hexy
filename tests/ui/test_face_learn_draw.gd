extends SceneTree
const Model = preload("res://scripts/integration/screen_model.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Face = preload("res://ui/faces/face_learn.gd")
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
		taps = taps and Model.Learn.TAPS.has(h.action.do)
	check(fit, label + ": circle bound, only hexagons and readings, one-word labels")
	check(taps, label + ": all hits are owned tap ids")

func _initialize() -> void:
	for screen in [Vector2(412, 840), Vector2(360, 740)]:
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * (232.0 if screen.x == 412 else 180.0)
		var unit: float = minf(screen.x / 400.0, screen.y / 890.0)
		for count in [0, 1, 7, 40]:
			var m = Model.new()
			var skills: Array = []
			for i in range(count):
				skills.append({"name": "Skill%d" % i, "senses": ["body"], "available": true})
			m.update({"skills": skills, "grants": {"body": true}}, 0)
			m.go(3, 0)
			f.show_view(m.face_view(3), unit)
			var centre: Array = f.items.filter(func(it): return it.type == "hex" and it.handle.size == Hex.CENTRE)
			check(centre.size() == 1 and centre[0].handle.centre.distance_to(f.size / 2.0) <= 0.5,
				"03 %d at %d: skill in hand within half a pixel" % [count, screen.x])
			check(m.face_view(3).cells.size() == count, "03 keeps all %d skill cells" % count)
			bounds(f, "03 count %d at %d" % [count, screen.x])
			if count >= 7:
				check(f.hits.filter(func(h): return h.action.do == "skill").size() == 6,
					"03 first shell: six full-strength skill handles fit; second shell stays outside")
			if count == 40:
				var reached: bool = true
				for k in range(1, 41):
					var target: Vector2 = (Geometry.honeycomb_point(1) - Geometry.honeycomb_point(k)) * f.cell_unit()
					f.pan({"origin": f.size / 2.0 + Vector2(60, 0) * f.cell_unit(), "step": target - f.pan_offset})
					var skill_hits: Array = f.hits.filter(func(h): return h.action.get("row", {}).get("name") == "Skill%d" % (k - 1))
					reached = reached and not skill_hits.is_empty()
					if not skill_hits.is_empty():
						m.face_tap(f.hit_at(skill_hits[0].rect.get_center()), k)
						reached = reached and m.get_meta("learn_pick", "") == "|Skill%d" % (k - 1)
				check(reached, "03 forty: every cell can pan into the disc")
				f.pan({"origin": f.size / 2.0 + Vector2(60, 0) * f.cell_unit(), "step": -f.pan_offset})
		for mode in ["offered", "blocked", "practice"]:
			var m = Model.new()
			var tk: Dictionary = {"grants": {"sound": false, "body": true}}
			if mode == "offered":
				tk.peers = [{"id": "p", "linked": true, "skills": ["Offered"]}]
			else:
				tk.skills = [{"name": "Practice", "senses": ["sound"] if mode == "blocked" else ["body"], "available": true}]
			var fb := Fakes.FakeBackend.new()
			if mode == "practice":
				m.ring = fb
			m.update(tk, 0)
			m.go(3, 0)
			f.show_view(m.face_view(3), unit)
			if mode == "practice":
				var skill_hits: Array = f.hits.filter(func(h): return h.action.do == "skill")
				check(not skill_hits.is_empty(), "03 practice: held skill has a hit")
				if not skill_hits.is_empty():
					m.face_tap(f.hit_at(skill_hits[0].rect.get_center()), 1)
				check(not fb.calls.is_empty() and fb.calls[-1][0] == "learn_start", "03 practice: hit starts the skill")
				tk.learn = {"skill": "Practice", "step": 2, "steps": 3, "match": 0.72, "held_s": 2.0}
				m.update(tk, 2000)
				f.show_view(m.face_view(3), unit)
			var centre: Array = f.items.filter(func(it): return it.type == "hex" and it.handle.size == Hex.CENTRE)
			check(centre[0].handle.centre.distance_to(f.size / 2.0) <= 0.5, "03 %s at %d centred" % [mode, screen.x])
			if mode == "practice":
				check(is_equal_approx(centre[0].handle.level, 0.72) and centre[0].handle.lit_edges == [0]
					and centre[0].handle.glow.a > 0.0, "03 match is fill, glow and edge")
			bounds(f, "03 %s at %d" % [mode, screen.x])
		check(f.pan({"origin": f.size / 2.0 + Vector2(60, 0) * f.cell_unit(), "step": Vector2.ZERO}), "03 honeycomb owns its drag")
		f.free()
	var nearest: float = INF
	for a in range(41):
		for b in range(a + 1, 41):
			nearest = minf(nearest, Geometry.honeycomb_point(a).distance_to(Geometry.honeycomb_point(b)))
	check(nearest > 60.0 and absf(nearest - 64.0859) < 0.01, "41 points: minimum pitch 64.09 > 60")
	check(Geometry.honeycomb_point(1).distance_to(Vector2(55.5, 32.043)) < 0.01
		and Geometry.honeycomb_point(7).distance_to(Vector2(111, 64.086)) < 0.01,
		"console cell 1 and cell 7 positions")
	quit(1 if failed else 0)
