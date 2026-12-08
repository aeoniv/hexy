extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 07 REFLECT, the seventh face (scripts/integration/model/reflect.gd), headless.
##   absent    with the ring holding nothing: both figures and the six
##             neighbours dashed, no card (row kept), the frame text in the chat
##             line
##   actions   the rail's dots, a vertical swipe scrolls, a neighbour with no
##             hexy, a dashed line says why, a figure with absent bits has no
##             line words
##   backend   a swipe at the first / last section leaves the face
##   real      a real ring tick: the pair reads X, the neighbours are X with one
##             line flipped

const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Distances = preload("res://scripts/logic/q6/dials.gd")
const Hour = preload("res://scripts/logic/q6/hour_figure.gd")
const Graph = preload("res://scripts/logic/q6/graph.gd")

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const RECEIPTS: String = "user://test_face_reflect_receipts.json"
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_clean()
	_test_absent()
	_test_actions()
	_test_backend()
	_test_real_ring()
	_test_plate_model()
	_test_update_clock()
	_clean()
	quit(1 if failed else 0)


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


## Put the model at state n with no turn running.
func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	var n: int = 7
	_at(m, n)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
	var texts: String = " ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	# (mock v7, 2026-12-07) the step's two lines under the centre number are its readings, not sentences
	var v7r: Dictionary = (m.face_view(7) as Dictionary).get("v7", {})
	var step_lines: Array = [String(v7r.get("step_name", "")), String(v7r.get("step_phase", ""))]
	check(not (f.get("items") as Array).any(func(it): return it["type"] == "text" and String(it["text"]).contains(" ") and not step_lines.has(String(it["text"]))), "absent 07: no sentences on the plate (words and numbers only; the step's name and phase lines)")
	check(not (s.get("model").call("stream_view") as Array).any(func(d): return String(d.id).begins_with("card:")),
		"absent %02d: no model, no card -- the row stays reserved" % n)
	var line: String = m.chat_line(2000)["text"]
	check(line == (NO_VOICE if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
		"absent %02d: the chat line is the frame text (%s)" % [n, line])
	_at(m, 7)
	var v7: Dictionary = m.face_view(7)
	check(v7["H"] == null and v7["X"] == null and (v7["neighbours"] as Array).all(func(nb): return not nb.has("bits")),
		"absent 07: both figures and the six neighbours dashed")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 7)
	m.face_tap({"do": "goto", "sec": "board"}, 9400)
	check(m.chat_line(9400)["text"] == "Hexy · board: — (journal empty)", "07 rail dot of an undrawn section: journal empty")
	m.face_tap({"do": "scroll", "by": 1}, 9500)
	check(m.section == 1 and String(m.face_view(7)["drawn"][m.section]) == "neighbours", "07 a vertical swipe scrolls to neighbours")
	m.face_tap({"do": "nbr", "need": "calm", "line": 4}, 9600)
	check(m.chat_line(9600)["text"] == "Hexy · calm: — (no brain pack)", "07 neighbour with no hexy: no brain pack")
	m.face_tap({"do": "hline", "who": "H", "i": 0}, 9700)
	check(m.chat_line(9700)["text"] == "Hexy · line 1: — (no hexagram yet)", "07 a dashed line says — and why")
	check(ScreenModel.hline_words({"bits": null, "moving": 63}, 0) == "" and ScreenModel.hline_words(null, 0) == ""
		and ScreenModel.hline_words({"bits": 5, "moving": null}, 2) == "yang" and ScreenModel.hline_words({"bits": 5, "moving": 4}, 2) == "yang, changing"
		and ScreenModel.hline_words({"bits": 5, "moving": 0}, 1) == "yin",
		"07 a figure with absent bits has no line words (never figure zero: every line yin); absent moving is not changing")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 07: a swipe at the first / last section leaves the face.
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": -1}, 6000)
	check(m.state == 2, "07: a swipe down at the first section leaves 07 (to Live)")
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": 1}, 7000)
	check(m.state == 7 and m.section == 1, "07: a swipe up scrolls to the next section")
	m.turn_until_ms = 0
	m.face_tap({"do": "scroll", "by": 1}, 7100)
	check(m.state == 2, "07: a swipe up at the last section leaves (%02d)" % m.state)


func _test_real_ring() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var v7: Dictionary = m.face_view(7)
	check(v7["X"] != null and v7["X"]["name"] == out.name_X and int(v7["X"]["number"]) == int(out.number_X),
		"07 pair: X's King Wen number and name are the ring's (#%s %s)" % [str(out.number_X), str(out.name_X)])
	check((v7["H"] == null if out.get("hour") == null else v7["H"].bits == out.hour.bits) and (v7["neighbours"] as Array).all(func(nb): return nb.has("bits") and (int(nb["bits"]) ^ int(out.X)) == 1 << (int(nb["line"]) - 1)),
		"07: H from hour only; six neighbours of X, each one line flipped")
	m.ring = null
	ring.close()


func _clean() -> void:
	for p in [RECEIPTS]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class CastBackend extends RefCounted:
	var calls: Array = []
	func act(id: String, args: Dictionary = {}) -> Dictionary:
		calls.append([id, args])
		return {"ok": true}


func _test_plate_model() -> void:
	var m = ScreenModel.new()
	_at(m, 7)
	m.update({"H": 63, "seats": {"human": {"seat": 7, "present": true}, "hexy": {"seat": 7, "present": true}}}, 1000)
	var v: Dictionary = m.face_view(7)
	check(v.H == null and v.X == null and v.change.is_empty() and v.markers.is_empty(), "centre ignores H and elections: absent is no figure")
	m.update({"X": 0, "hour": {"bits": 63}, "dial_figures": {"me": 0, "hexy": 63, "world": 7}}, 2000)
	v = m.face_view(7)
	check(v.X.bits == 0 and not v.X.has("moving") and v.H.bits == 63 and v.change.count == 6 and v.change.reached == 63, "centre holds zero, keeps absent moving absent, and Q6 change reaches hour")
	check(v.reflect_dials.map(func(d): return d.count) == [6, 3, 3], "reflectout 6: tick dial figures give distances 6,3,3")
	m.face_tap({"do": "rf_dial", "i": 0}, 2100)
	check(m.face_view(7).dial == 0 and not m.chat_line(2100).text.contains("lines differ"), "(cl2) present dial tap selects its arc; the distance is the arc, no machine line")
	var all_paths: bool = true
	var rotation: bool = true
	var opposite: bool = true
	for a in range(64):
		opposite = opposite and is_equal_approx(fposmod(Reflect.wheel_angle(Graph.flip_all(a)) - Reflect.wheel_angle(a), 360), 180)
		for b in range(64):
			var path: Dictionary = Reflect.change(a, b)
			all_paths = all_paths and path.reached == b and path.index == a * 64 + b and path.path[-1] == b and path.count == Graph.distance(a, b)
			rotation = rotation and is_equal_approx(Reflect.arc_distance(a, b, 73.125), Reflect.arc_distance(a, b))
	check(all_paths, "all 4096 Q6 changes: figure, index, distance, path and reached figure")
	check(rotation and opposite and Reflect.wheel_angle(35) == 0, "reflectout 2,3: actual app wheel, opposite complements, rotation invariant arcs")
	check(Graph.popcount(45) == 4 and Reflect.tendency(null, 3) == null and Reflect.tendency(63, 7) == {"light": 0.8, "lean": 1}
		and Reflect.tendency(0, 1) == {"light": 0.15, "lean": -1} and Reflect.tendency(3, 5).lean == 0, "reflectout 5: open count and tendency")
	m.update({"periods": {"present": 1, "lived": [{"figure": null, "lines": [true, false, null, null, null, null]}, null, {"figure": 63, "lines": [true,true,true,true,true,true]}]}}, 3000)
	v = m.face_view(7)
	check(v.periods[0].lines == [true,false,null,null,null,null] and v.periods[0].figure == null and v.periods[2].figure == null, "partial period lines survive; future period remains absent")
	check(v.forecast.all(func(row): return row.is_empty()) and v.score == null and v.reflect_dials.all(func(d): return d.absent), "absent forecast, score and dials have no defaults")
	for seconds in [3600, 13 * 3600, 23 * 3600]:
		var k: int = Hour.double_hour_of_seconds(seconds)
		m.update({"hour": Hour.reading_of_seconds(seconds), "periods": {"present": k, "lived": []}}, 3100)
		v = m.face_view(7)
		check(v.periods.filter(func(row): return row.present).size() == 1 and v.periods[k].present, "polish 12: one present period at %d seconds" % seconds)
	var backend = CastBackend.new()
	m.ring = backend
	m.face_tap({"do": "rf_cast"}, 4000)
	check(backend.calls == [["cast", {}]] and m.face_view(7).cast_step == 1, "cast handle starts the real act and lights during its run")
	m.update({"cast": {"from": 45, "figure": 22, "moving": 59}, "X": 45, "hour": {"bits": 7}}, 5750)
	v = m.face_view(7)
	check(v.markers.cast == 22 and m.stream_view().any(func(d): return d.kind == "why" and d.text.contains("5 lines change")), "cast uses held record: five changes and existing why card")
	var cast_drop: Dictionary = m.stream_view().filter(func(d): return d.kind == "why")[0]
	m.drop_pressed(cast_drop.id, "Tell", 5800)
	check(not m.stream_view().any(func(d): return d.kind == "why") and m.chat_line(5800).text.contains("becomes figure"), "(cl2) the why card folds on Tell; the requested cast result stays visible")
	m.face_tap({"do": "rf_dial", "i": 0}, 5900)
	check(not m.chat_line(5900).text.contains("absent"), "(cl2) a missing dial pair says nothing")
	m.face_tap({"do": "rf_read", "kind": "cell", "i": 63}, 6000)
	check(m.chat_line(6000).text.contains("No earlier figure"), "(cl2) reflectout 14: a requested reading with nothing earlier says so")
	m.ring = null
	m.update({}, 7000)
	v = m.face_view(7)
	check(v.markers.is_empty() and v.before.is_empty() and v.heading == null and v.cast_step == 0, "polish 10: populated to fresh clears all held marks")
	m.update({"cast": {"from": 45, "figure": 22, "moving": 59}}, 8000)
	m.turn_until_ms = 0
	m.go(2, 9000)
	m.turn_until_ms = 0
	m.go(7, 10000)
	m.turn_until_ms = 0
	check(m.face_view(7).cast_step == 0 and m.face_view(7).markers.cast == 22, "reflectout 13: leaving ends cast animation; held result remains")
	m.ring = null
	m.face_tap({"do": "rf_cast"}, 11000)
	check(m.logged.has("not built: cast"), "(ui1) unavailable cast: its reason to the log without inventing a result")

func _test_update_clock() -> void:
	for shown in [7, 2]:
		var m = ScreenModel.new()
		_at(m, shown)
		var redraws: Array = []
		m.redraw_requested.connect(func(now): redraws.append(now))
		m.update({"X": 1}, 0)
		m.update({"X": 2}, 1000)
		m.update({"X": 3}, 2000)
		var v: Dictionary = m.face_view(7)
		check(v.previous == 2 and v.X.bits == 3 and v.move_age == 0 and redraws.has(2000), "07 consecutive X updates retain predecessor and request redraw while on %d" % shown)
		m.set_meta("reflect_cast_started", 2000)
		m.update({"X": 3}, 3750)
		check(m.face_view(7).cast_step == 6 and m.face_view(7).move_age == 1750 and redraws.has(3750), "07 update advances cast and fade while on %d" % shown)
		m.update({"X": 3}, 4450)
		check(m.face_view(7).cast_step == 8 and redraws.has(4450), "07 update draws final cast steps while on %d" % shown)
		m.update({"X": 3}, 32000)
		check(m.face_view(7).move_opacity == 0.5 and m.face_view(7).cast_step == 0, "07 update half fade and cast settles while on %d" % shown)
		m.update({"X": 3}, 62000)
		check(m.face_view(7).move_opacity == 0, "07 update expires move while on %d" % shown)
