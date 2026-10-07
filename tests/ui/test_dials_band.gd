extends SceneTree
## THE DIALS BAND as readings (dl1, ui/dials_band.gd with screen_model.dials_view):
##   arcs      each arc lit in proportion to its reading (0 to the full arc),
##             dashed when the phone does not hold it; a dial with none absent
##   needle    on the live arc (the reading that changed most), else the lowest
##   tween     a new live arc turns the needle over 0.3 s, never a jump
##   touch     a dial shows its six values and says its live reading in the
##             chat; an arc while they show names its reading
##   all       the dials stay in every state; 07 keeps its figure distances
##   no text   no number or word drawn on a ring but the touched values
##   (vs1) line     under each dial its figure's "#n Name" (Human X, World the
##                  hour's figure, Hexy the present period's lived figure)
##   (vs1) scrub    a drag turns the wheel: Human and Hexy back over today's
##                  periods, World ahead over the forecast; the line follows,
##                  release snaps it home and taps nothing
##   (vs1) stations six readings on stations 5 6 7 1 2 3, the live one at 0
##   (vs1) cost     a tick that changes nothing does not redraw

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
	_lines()
	_scrub()
	_stations()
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
	check(not body.contains("\"—\"") and not body.contains("str(n)") and not body.contains("marks") and body.count("text_") == 2,
		"no text: nothing written on a ring but the touched values, and the one line under it (vs1)")
	check(not src.contains("draw_string("), "ui1: no draw_string call in the dials band")
	var b = Band.new()
	b.size = Vector2(412, 88)
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, false)
	check(b.line_now(0) == "" and b.line_now(2) == "" and b.line_now(1) == ScreenModel.figure_line(7),
		"vs1: a dial whose figure is not held has no line; World reads the hour's figure (%s)" % b.line_now(1))
	var lr: Rect2 = b.label_rect(1)
	check(lr.size.x > 0.0 and lr.end.y <= 88.0 and lr.position.y > b.centre(1).y + b.ring_px() / 2.0,
		"vs1: the line sits under its dial inside the 88 px band (%s)" % lr)
	check(is_equal_approx(b.gear_centre().y, b.centre(0).y), "ui1: the gear on the dials' centre line")
	check(int(b.handle().get("mode")) != 0, "ui1: the gear dim (its rim) while 08 is closed")
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, true)
	check(int(b.handle().get("mode")) == 0, "ui1: the gear lit (filled) while 08 is open")
	b.free()


## A tick with the three figures and both roads.
func _figures() -> Dictionary:
	var t: Dictionary = _tick(0.9)
	t["X"] = 63
	t["periods"] = {"present": 2, "lived": [{"figure": 1}, {"figure": 2}, {"figure": 3}, null, null, null, null, null, null, null, null, null]}
	t["forecast"] = {"periods": [{"figure": 10}, {"figure": 11}, null, {"figure": 13}]}
	return t


func _lines() -> void:
	var dv: Array = _model(_figures(), 0).dials_view()
	check(dv[0]["line"] == ScreenModel.figure_line(63) and dv[1]["line"] == ScreenModel.figure_line(7) and dv[2]["line"] == ScreenModel.figure_line(3),
		"lines: Human the lines' figure, World the hour's, Hexy the present period's (%s | %s | %s)" % [dv[0].line, dv[1].line, dv[2].line])
	check(ScreenModel.figure_line(63) == "#1 The Creative" or ScreenModel.figure_line(63).begins_with("#1 "), "lines: #n and the King Wen name (%s)" % ScreenModel.figure_line(63))
	check(dv[0]["road_bits"].slice(0, 4) == [1, 2, 3, null] and dv[1]["road_bits"].slice(0, 4) == [10, 11, null, 13] and dv[0]["now"] == 2 and dv[1]["way"] == "ahead",
		"lines: the roads (today's lived periods back from the present; the forecast ahead)")
	var m7 = _model(_figures(), 0)
	m7.state = 7
	check(m7.dials_view()[1]["line"] == ScreenModel.figure_line(7), "lines: 07's dials carry the same lines")


## Turn dial i's wheel by `deg` (clockwise positive) from its rim, in 10-degree moves.
func _turn(b: Control, i: int, deg: float) -> void:
	var c: Vector2 = b.centre(i)
	var r: float = b.ring_px() * 0.45
	b.press(c + Vector2.from_angle(deg_to_rad(-90.0)) * r, 0)
	var n: int = int(absf(deg) / 10.0)
	for k in range(1, n + 1):
		b.drag(c + Vector2.from_angle(deg_to_rad(-90.0 + signf(deg) * 10.0 * k)) * r)


func _scrub() -> void:
	var m = _model(_figures(), 0)
	var b: Control = Band.new()
	b.size = Vector2(412, 88)
	var said: Array = []
	b.on_gesture = func(kind: String, arg: Variant) -> void: said.append([kind, arg])
	b.show_view(m.dials_view(), 1.0, false)
	_turn(b, 0, -60.0)
	check(b.road_index(0) == 0 and b.line_now(0) == ScreenModel.figure_line(1), "scrub: Human turned back two periods reads the first period (%s)" % b.line_now(0))
	b.release(0, b.centre(0))
	check(not said.any(func(s): return s[0] == "dial"), "scrub: the release taps nothing")
	b.advance(1.0)
	check(b.wheel[0] == 0.0 and b.line_now(0) == ScreenModel.figure_line(63), "scrub: let go, the wheel snaps home and the line is the dial's again")
	_turn(b, 1, 60.0)
	check(b.line_now(1) == ScreenModel.figure_line(11), "scrub: World turned ahead two periods reads the forecast's second (%s)" % b.line_now(1))
	_turn(b, 1, 30.0)
	b.release(0)
	said.clear()
	_turn(b, 2, -30.0)
	var last: Dictionary = said[-1][1] if not said.is_empty() else {}
	check(said.size() > 0 and said[-1][0] == "dial_scrub" and int(last.get("dial", -1)) == 2 and last.get("bits") == 2 and bool(last.get("on")),
		"scrub: Hexy hands the shell the period's figure to pose the creature (%s)" % str(last))
	b.release(0)
	check(said[-1][0] == "dial_scrub" and said[-1][1]["bits"] == null and not bool(said[-1][1]["on"]), "scrub: the release lets the creature go")
	b.free()


func _stations() -> void:
	check([0, 1, 2, 3, 4, 5].map(func(s): return int(round(Band.arc_mid(s)))) == [135, 180, 225, 315, 0, 45],
		"stations: the six readings on stations 5 6 7 1 2 3 (the needle's targets)")
	var m = _model(_tick(0.9), 0)
	var b: Control = Band.new()
	b.size = Vector2(412, 88)
	b.show_view(m.dials_view(), 1.0, false)
	var before: int = b.draw_asks
	b.show_view(m.dials_view(), 1.0, false)
	check(b.draw_asks == before, "cost: an unchanged view queues no draw")
	var asks: int = 0
	for i in range(60):
		if b.pulse_step(1.0 / 60.0, true):
			asks += 1
	check(asks <= 4 and asks >= 3, "vs2: the halo pulse redraws at most 4 times a second (%d)" % asks)
	check(not b.pulse_step(1.0, false), "vs2: hidden, the halo asks for no draw")
	b.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
