extends SceneTree
const Model = preload("res://scripts/integration/screen_model.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Face = preload("res://ui/faces/face_teach.gd")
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
	check(fit, label + ": circle bound, only hexagons and readings, one-word labels")
	check(taps, label + ": all hits are owned tap ids")

func _initialize() -> void:
	for screen in [Vector2(412, 840), Vector2(360, 740)]:
		var f = Face.new()
		root.add_child(f)
		f.size = Vector2.ONE * (232.0 if screen.x == 412 else 180.0)
		var unit: float = minf(screen.x / 400.0, screen.y / 890.0)
		for phase in ["idle", "recording", "captured", "saving", "saved", "failed"]:
			var m = Model.new()
			var tk: Dictionary = {"grants": {"body": true, "sound": true}, "permissions": {"sound": "granted"}}
			if phase in ["recording", "captured", "saving", "failed"]:
				tk.teach = {"state": "recording" if phase == "recording" else "finished", "elapsed_s": 9.0,
					"steps": 3, "senses": ["body", "sound"]}
			m.update(tk, 9000)
			if phase == "saving":
				m.saving = "Recorded skill"
			if phase == "saved":
				m.set_meta("teach_saving", true)
			if phase == "failed":
				m.teach_why = "save failed"
			f.show_view(m.face_view(4), unit)
			var hexes: Array = f.items.filter(func(it): return it.type == "hex")
			check(hexes.size() == (8 if phase in ["captured", "saving", "failed"] else 7),
				"04 %s at %d: six sources and centre or review pair" % [phase, screen.x])
			for i in range(6):
				check(absf(hexes[i].handle.centre.distance_to(f.size / 2.0) - Geometry.honeycomb_pitch() * f.cell_unit()) < 0.01,
					"04 source %d shares the kit pitch" % i)
			if phase in ["captured", "saving", "failed"]:
				check(hexes[6].handle.word == "" and hexes[7].handle.word == "", "04 review pair carries no glyph")
				var clear: bool = true
				for i in range(6):
					for j in [6, 7]:
						clear = clear and Geometry2D.intersect_polygons(hexes[i].handle.points(), hexes[j].handle.points()).is_empty()
				check(clear, "04 review pair does not overlap sources")
			else:
				check(hexes[-1].handle.centre.distance_to(f.size / 2.0) <= 0.5, "04 centre within half a pixel")
			if phase == "recording":
				check(hexes[-1].handle.run_edge == 3 and f.items.filter(func(it): return it.type == "flare").size() == 3,
					"04 elapsed 9: running edge 3 and three flares")
			if phase == "saving":
				check(not f.hits.any(func(h): return h.action.do in ["teach_keep", "teach_discard"]), "04 saving has no active review hits")
			bounds(f, "04 %s at %d" % [phase, screen.x])
		var m = Model.new()
		m.update({}, 0)
		f.show_view(m.face_view(4), unit)
		check(f.items.filter(func(it): return it.type == "hex" and it.handle.mode == Hex.Mode.DIM).size() == 6,
			"04 fresh: all six sources dim")
		bounds(f, "04 fresh at %d" % screen.x)
		f.free()
	quit(1 if failed else 0)
