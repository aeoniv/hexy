extends SceneTree
## Reflect drawing (gd6 redesign): every case on two phones keeps its marks and targets on the disc:
## the 64 gates, the 12 hours (b205c: the journey's 12 phases, three layer rings), the middle cast cell, words only.
const Face = preload("res://ui/faces/face_reflect.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
const Hour = preload("res://scripts/logic/q6/hour_figure.gd")
const CASES: Array[String] = ["empty", "pair", "peers", "half", "forecast", "scored", "birth", "cast"]
var failed: bool = false


func _initialize() -> void:
	for phone: Vector2 in [Vector2(412, 840), Vector2(360, 740)]:
		for key: String in CASES:
			_case(phone, key)
	quit(1 if failed else 0)


static func fixture(key: String) -> Dictionary:
	if key == "empty":
		return {}
	var tick: Dictionary = {"X": 45, "hour": Hour.reading_of_seconds(10 * 3600), "heading": 45.0,
		"seats": {"human": {"seat": 6, "present": true, "margin": 0.8}, "hexy": {"seat": 5, "present": true, "margin": 0.8}}}
	if key == "pair":
		return tick
	if key == "peers":
		# (hx1) Three linked signed adverts; one current figure absent.
		tick["peers"] = [{"id": "a", "linked": true, "hexagram": 9},
			{"id": "b", "linked": true, "hexagram": null}, {"id": "c", "linked": true, "hexagram": 40}]
		return tick
	var lived: Array = []
	for f: Variant in [1, 3, 7, 15, 31, 63, null, null, null, null, null, null]:
		var lines: Array = []
		for i in range(6):
			lines.append(null if f == null else ((int(f) >> i) & 1) == 1)
		lived.append(null if f == null else {"figure": f, "lines": lines})
	tick["periods"] = {"day": 100, "present": 5, "lived": lived}
	if key in ["forecast", "scored", "birth", "cast"]:
		var predictions: Array = []
		for f: int in [62, 60, 56, 48, 32, 0, 1, 3, 7, 15, 31, 63]:
			var tendency: Dictionary = Reflect.tendency(f, 7)
			predictions.append({"figure": f, "open": Reflect.Graph.popcount(f), "lean": tendency.lean})
		tick["forecast"] = {"day": 101, "periods": predictions}
	if key == "scored":
		tick["forecast_score"] = {"lines_right": 5.0, "of": 6, "n": 3}
	if key == "birth":
		tick["birth"] = {"figure": 17, "design": {"figure": 42}}
		tick["dial_figures"] = {"me": 17, "world": 63, "hexy": 45}
	if key == "cast":
		tick["cast"] = {"from": 45, "figure": 22, "moving": 59}
	return tick


func _case(phone: Vector2, key: String) -> void:
	var m = Model.new()
	m.update(fixture(key), 3450)
	m.go(7, 0)
	var f: Control = Face.new()
	root.add_child(f)
	var side: float = phone.x - 32.0
	f.size = Vector2(side, side)
	f.show_view(m.face_view(7), side / 388.0)
	var acts: Array = f.hits.map(func(h): return String(h.action.get("do", "")))
	# (b205c, mock v7) the journey wheel: the 12 hours are the 12 phases (two hours each), three layer rings
	check(acts.count("rf_gate") == 0 and acts.count("rf7_phase") == 12 and acts.count("rf_line") == 1 and acts.count("rf7_layer") == 3,
		"%s %s: (b176) no gate wheel (the Sun and Moon carry it), 12 phases, three layers, one middle cell" % [key, str(phone)])
	var inside: bool = f.hits.all(func(h): return (h.rect as Rect2).get_center().distance_to(f.size / 2.0) <= side / 2.0)
	check(inside, "%s %s: every target sits on the disc" % [key, str(phone)])
	# (mock v7, 2026-12-07) the step's name and phase lines under the centre number are its readings
	var v7d: Dictionary = (m.face_view(7) as Dictionary).get("v7", {})
	var step_lines: Array = [String(v7d.get("step_name", "")), String(v7d.get("step_phase", ""))]
	var words: bool = f.items.filter(func(it): return it["type"] == "text").all(func(it): return not String(it["text"]).contains(" ") or step_lines.has(String(it["text"])))
	check(f.items.any(func(it): return it["type"] == "text" and String(it["text"]) == String(v7d.get("step_name", "-"))) or String(v7d.get("step_name", "")) == "",
		"%s %s: the step's name under the centre (%s)" % [key, str(phone), String(v7d.get("step_name", ""))])
	check(words, "%s %s: marks are single words or numbers" % [key, str(phone)])
	f.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
