extends SceneTree
const Model = preload("res://scripts/integration/screen_model.gd")
const Live = preload("res://scripts/integration/model/live.gd")
const Face = preload("res://ui/faces/face_live.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SIZES: Array = [[232.0, 1.0], [180.0, 0.874], [300.0, 1.0]]
var failed := false
var audited := 0
var bad: Array = []

func _initialize() -> void:
	_console_numbers()
	for sz in SIZES:
		_run(float(sz[0]), float(sz[1]))
	check(bad.is_empty() and audited >= 30, "all marks and hits stay in the disc; every case audited (%d, %s)" % [audited, str(bad.slice(0, 3))])
	quit(1 if failed else 0)

func _console_numbers() -> void:
	for k in [0, 1, 6, 7, 18, 19, 36]:
		var want: Dictionary = {0: 0, 1: 1, 6: 1, 7: 2, 18: 2, 19: 3, 36: 3}
		check(Frame.honeycomb_shell(k) == want[k], "console honeycomb shell %d" % k)
	check(Frame.honeycomb_capacity(232.0, 1.0) == 17 and Frame.honeycomb_capacity(180.0, 1.0) == 5, "console 02 capacity 17 and 5 at drawing scale")
	for d in [232.0, 180.0]:
		var u: float = 1.0 if d == 232.0 else 0.874
		var inner: float = d / 2.0
		var r: float = inner - 36.0
		var needs: float = 124.0 if d == 232.0 else 98.0
		var eight: float = 168.0 if d == 232.0 else 142.0
		check(needs - 2.0 - r - Vector2(10.0, 23.0).length() * u >= 16.9 - 0.1 and eight - 13.0 - r - Vector2(10.0, 23.0).length() * u >= 49.9 - 0.1, "console 02 clearance %.0f" % d)

func _model(extra: Dictionary) -> Object:
	var m = Model.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge(extra, true)
	m.update(tk, 1000)
	m.turn_until_ms = 0
	m.go(2, 1000)
	m.turn_until_ms = 0
	m.face_tap({"do": "close_source"}, 1001)
	return m

func _face(m: Object, d: float, u: float) -> Variant:
	var f = Face.new()
	root.add_child(f)
	f.size = Vector2(d, d)
	f.call("show_view", m.face_view(2), u)
	_audit(f)
	return f

func _audit(f: Variant) -> void:
	audited += 1
	for it: Dictionary in f.items:
		var h: Variant = it["hex"]
		for p: Vector2 in h.points():
			if p.distance_to(f.size / 2.0) > f.size.x / 2.0 + 0.02:
				bad.append("mark %s" % str(p))
	for hit: Dictionary in f.hits:
		var id: String = String(hit["action"].get("do", ""))
		if not Live.TAPS.has(id) and not id in ["say", "allow", "download"]:
			bad.append("tap " + id)
		if hit["rect"].get_center().distance_to(f.size / 2.0) > f.size.x / 2.0:
			bad.append("hit " + id)

func _tap(m: Object, f: Variant, action: String, at: int = 0) -> bool:
	for h: Dictionary in f.hits:
		var a: Dictionary = h["action"]
		if String(a.get("do", "")) == action and (not a.has("i") or int(a["i"]) == at):
			var found: Dictionary = f.call("hit_at", h["rect"].get_center())
			if found != a:
				return false
			m.face_tap(found, 2000 + audited)
			f.call("show_view", m.face_view(2), f.u)
			_audit(f)
			return true
	return false

func _run(d: float, u: float) -> void:
	var m = _model({})
	var f = _face(m, d, u)
	check(f.items.size() == 7, "fresh six sources and centre %.0f" % d)
	var angle: Array = [210, 150, 90, 30, 330, 270]
	for i in range(6):
		var h: Variant = f.items[i]["hex"]
		var a: float = deg_to_rad(float(angle[i]))
		var want: Vector2 = Vector2(d, d) / 2.0 + Vector2(sin(a), -cos(a)) * (d / 2.0 - 36.0)
		check(h.centre.distance_to(want) < 0.02 and h.mode == Hex.Mode.DASHED, "source angle and absent mark %d at %.0f" % [i, d])
	check(_tap(m, f, "source", 2), "open Body through its hit %.0f" % d)
	check(f.items.size() == 2 and f.items[1]["mode"] == Hex.Mode.DASHED, "empty honeycomb %.0f" % d)
	check(_tap(m, f, "say") and String(m.chat_line(3000)["text"]).contains("new add-on"), "empty cell chat %.0f" % d)
	check(_tap(m, f, "close_source"), "close through centre %.0f" % d)
	f.free()

	var readings: Array = [null, null, {"value": 0.6, "source": "body"}, null, null, null]
	m = _model({"human_signals": readings})
	f = _face(m, d, u)
	check(f.items[2]["mode"] == Hex.Mode.OUTLINED and absf(float(f.items[2]["level"]) - 0.6) < 0.001, "level 60 without add-on %.0f" % d)
	f.free()

	m = _model({"permissions": {"sight": "no reader", "sound": "denied", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"}})
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	f = _face(m, d, u)
	check(_tap(m, f, "source", 1), "missing permission source hit %.0f" % d)
	var asks := 0
	for call in fb.calls:
		if call[0] == "allow_all": asks += 1
	check(asks == 1 and int(m.face_view(2)["open_source"]) == -1, "one shared Allow all requester %.0f" % d)
	f.free()

	for row in [{"on": true, "missing": [], "why": null}, {"on": false, "missing": [], "why": "switched off"}, {"on": false, "missing": ["loader"], "why": "refused by the loader"}]:
		var a: Dictionary = {"id": "hexy_sight", "source": "sight", "doors": ["eye"], "version": "1", "on": row["on"], "missing": row["missing"], "why": row["why"]}
		m = _model({"addons": [a]})
		f = _face(m, d, u)
		check(_tap(m, f, "source", 0), "open installed source %.0f" % d)
		var mode: int = Hex.Mode.FILLED if row["on"] else (Hex.Mode.DASHED if not row["missing"].is_empty() else Hex.Mode.OUTLINED)
		check(f.items[1]["mode"] == mode and f.items[2]["mode"] == Hex.Mode.DASHED, "add-on state and final cell %.0f" % d)
		var want: Vector2 = Vector2(d, d) / 2.0 + Frame.honeycomb_point(1) * u
		check(f.items[1]["hex"].centre.distance_to(want) < 0.02, "kit cell 1 %.0f" % d)
		check(_tap(m, f, "addon") and String(m.chat_line(3000)["text"]).contains("off" if not row["on"] else "on"), "add-on reads state %.0f" % d)
		f.free()

	var many: Array = []
	for i in range(20):
		many.append({"id": "a" + str(i), "source": "sight", "on": true, "missing": [], "why": null})
	m = _model({"addons": many})
	f = _face(m, d, u)
	check(_tap(m, f, "source", 0), "open long honeycomb %.0f" % d)
	var before: int = f.items.size()
	f.call("pan", Vector2(-10000, 10000))
	_audit(f)
	check(f.offset.x < 0.0 and f.offset.y > 0.0 and f.items.size() > 1 and f.items.size() != before, "bounded two-axis pan %.0f" % d)
	f.free()

	for state in ["idle", "downloading", "failed"]:
		m = _model({"download": {"state": state, "pack": "voice", "got": 50, "total": 100, "reason": "cut" if state == "failed" else null}})
		f = _face(m, d, u)
		check(absf(float(f.items[6]["level"]) - (0.5 if state == "downloading" else -1.0)) < 0.001, "download level %s %.0f" % [state, d])
		f.free()

func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
