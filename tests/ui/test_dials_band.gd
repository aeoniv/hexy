extends SceneTree
## THE DIALS BAND as readings (dl1, ui/dials_band.gd with screen_model.dials_view):
##   arcs      each arc lit in proportion to its reading (0 to the full arc),
##             dashed when the phone does not hold it; a dial with none absent
##   needle    on the live arc (the reading that changed most), else the lowest
##   tween     a new live arc turns the needle over 0.3 s, never a jump
##   touch     a dial shows its six values and says its live reading in the
##             chat; an arc while they show names its reading
##   all       the dials stay in every state; 07 keeps its figure distances
##   no text   no number, mark or word drawn on a ring

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Band = preload("res://ui/dials_band.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

var failed: bool = false


func _initialize() -> void:
	_arcs()
	_needle()
	_tween()
	_touch()
	_states()
	_no_text()
	quit(1 if failed else 0)


func _tick(calm: float) -> Dictionary:
	var t: Dictionary = Fakes.nothing()
	t["levels"] = [0.2, 0.3, 0.6, calm, 0.4, 0.0]
	t["growth"] = {"phase": 2}
	t["hour"] = {"bits": 7}
	t["steps"] = {"cadence": 60.0, "last": null}
	return t


func _model(t: Dictionary, now: int) -> Object:
	var m = ScreenModel.new()
	m.settings["teaching"] = ["seat", "dial"]
	m.update(t, now)
	return m


func _arcs() -> void:
	var m = _model(_tick(0.9), 0)
	var dv: Array = m.dials_view()
	var hexy: Array = dv[2]["segments"]
	check(not dv[2]["absent"] and absf(float(hexy[0]) - 0.6) < 0.001 and absf(float(hexy[4]) - 0.4) < 0.001 and float(hexy[5]) == 0.0,
		"arcs: hexy arcs are its arousal, growth and company in proportion %s" % str(hexy))
	var human: Array = dv[0]["segments"]
	check(not dv[0]["absent"] and absf(float(human[1]) - 0.5) < 0.001 and human[0] == null and human[3] == null and human[5] == null,
		"arcs: the human dial reads its cadence; steps, sleep and light absent (dashed)")
	var none: Array = _model(Fakes.nothing(), 0).dials_view()
	check(none.all(func(d): return d["absent"] and d["needle"] == null and (d["segments"] as Array).all(func(v): return v == null)),
		"arcs: an empty tick: three dials absent, every arc dashed, no needle")


func _needle() -> void:
	var m = _model(_tick(0.9), 0)
	check(m.dials_view()[2]["needle"] == 5, "needle: nothing moves, it rests at the lowest (company 0)")
	m.update(_tick(0.3), 20_000)
	check(m.dials_view()[2]["needle"] == 2, "needle: calm fell, the needle is on calm (the live reading)")


func _tween() -> void:
	var m = _model(_tick(0.9), 0)
	var b: Control = Band.new()
	b.size = Vector2(412, 120)
	b.show_view(m.dials_view(), 1.0, false)
	check(is_equal_approx(float(b.needle_deg(2)), Band.arc_mid(5)), "tween: the first needle stands on its arc")
	m.update(_tick(0.3), 20_000)
	b.show_view(m.dials_view(), 1.0, false)
	var start: float = float(b.needle_deg(2))
	b.advance(0.15)
	var mid: float = float(b.needle_deg(2))
	b.advance(0.2)
	var end: float = float(b.needle_deg(2))
	check(is_equal_approx(start, Band.arc_mid(5)) and absf(angle_difference(deg_to_rad(mid), deg_to_rad(Band.arc_mid(5)))) > 0.01
		and absf(angle_difference(deg_to_rad(mid), deg_to_rad(Band.arc_mid(2)))) > 0.01
		and absf(angle_difference(deg_to_rad(end), deg_to_rad(Band.arc_mid(2)))) < 0.0001,
		"tween: the needle turns from company to calm over 0.3 s (%.1f, %.1f, %.1f)" % [start, mid, end])
	b.free()


func _touch() -> void:
	var m = _model(_tick(0.9), 0)
	m.dials_view()  # the screen reads the dials on every tick
	m.update(_tick(0.3), 20_000)
	m.tap_dial(2, 20_100)
	check(m.dial_shown_now(20_200) == 2 and m.dial_values(2) == ["0.6", "0.2", "0.3", "—", "0.4", "0.0"],
		"touch: a dial shows its six values")
	check(String(m.chat_line(20_100)["text"]).ends_with("Hexy: calm 30 percent"), "touch: the chat says the subject and the live reading (%s)" % m.chat_line(20_100)["text"])
	m.tap_dial(ScreenModel.ARC_TAP + 2 * 6 + 4, 20_300)
	check(String(m.chat_line(20_300)["text"]).ends_with("Hexy · growth phase 2 of 5"), "touch: an arc while open names its reading")
	m.tap_dial(ScreenModel.ARC_TAP + 0 * 6 + 3, 20_400)
	check(String(m.chat_line(20_400)["text"]).ends_with("Hexy · growth phase 2 of 5"), "touch: an arc of a closed dial says nothing")
	var b: Control = Band.new()
	b.size = Vector2(412, 120)
	var said: Array = []
	b.on_gesture = func(kind: String, arg: Variant) -> void: said.append([kind, arg])
	b.show_view(m.dials_view(), 1.0, false, 2, m.dial_values(2))
	var c: Vector2 = b.centre(2)
	b.press(c + Vector2.from_angle(deg_to_rad(Band.arc_mid(4))) * 17.0 * b.k(), 0)
	b.release(0)
	b.press(b.centre(0), 0)
	b.release(0)
	check(said == [["dial", Band.ARC_TAP + 2 * 6 + 4], ["dial", 0]], "touch: the band hands an arc of the open dial, and a dial %s" % str(said))
	for uu: float in [1.0, 0.874]:
		b.show_view(m.dials_view(), uu, false, 2, m.dial_values(2))
		var dir: Vector2 = Vector2.from_angle(deg_to_rad(Band.arc_mid(0)))
		check(b.arc_reach() >= 48.0 * uu and b.arc_at(b.centre(2) + dir * 47.0 * uu) == 0 and b.arc_at(b.centre(2) + dir * 2.0 * uu) == -1 and b.arc_at(b.centre(2) + dir * 16.0 * uu) == 0
			and b.arc_at(b.centre(2) + dir * (b.arc_reach() + 1.0)) == -1,
			"touch: an arc's hit area is its sector from the dial's middle (ui1: the middle closes) to %.0f px (>= 48 dp at u %.3f)" % [b.arc_reach(), uu])
	b.free()


func _states() -> void:
	for st in range(1, 9):
		var m = _model(_tick(0.9), 0)
		m.state = st
		var dv: Array = m.dials_view()
		check(dv.size() == 3, "states: three dials in state %d" % st)
	var m7 = _model({"X": 0, "hour": {"bits": 63}, "dial_figures": {"me": 0, "hexy": 63, "world": 7}}, 0)
	m7.state = 7
	check(m7.dials_view().map(func(d): return d.count) == [6, 3, 3], "states: 07 keeps its figure distances")


func _no_text() -> void:
	var src: String = FileAccess.get_file_as_string("res://ui/dials_band.gd")
	var body: String = src.substr(src.find("func _draw"))
	check(not body.contains("\"—\"") and not body.contains("str(n)") and not body.contains("marks") and body.count("text_") == 1,
		"no text: nothing written on a ring but the touched values")
	# (ui1) No word under a dial: no draw_string in the band, labels_drawn() 0 after a draw.
	check(not src.contains("draw_string("), "ui1: no draw_string call in the dials band")
	var b = Band.new()
	b.size = Vector2(412, 88)
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, false)
	check(b.labels_drawn() == 0, "ui1: no label drawn under the dials")
	check(is_equal_approx(b.gear_centre().y, b.centre(0).y), "ui1: the gear on the dials' centre line")
	check(int(b.handle().get("mode")) != 0, "ui1: the gear dim (its rim) while 08 is closed")
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, true)
	check(int(b.handle().get("mode")) == 0, "ui1: the gear lit (filled) while 08 is open")
	b.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
