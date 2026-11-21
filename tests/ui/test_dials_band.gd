extends SceneTree
const Kit = preload("res://ui/kit.gd")
const Ico = preload("res://ui/ico_glyph.gd")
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
	_touch()
	_states()
	_no_text()
	_lines()
	_rings()
	_no_scrub()
	_cost()
	_menu()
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


func _touch() -> void:
	var m = _model(_tick(0.9), 0)
	m.dials_view()  # the screen reads the dials on every tick
	m.update(_tick(0.3), 20_000)
	m.tap_dial(2, 20_100)
	check(m.dial_shown_now(20_200) == 2 and m.dial_values(2) == ["0.6", "0.2", "0.3", "—", "0.4", "0.0"],
		"touch: a dial shows its six values")
	var said_line: String = String(m.chat_line(20_100)["text"])
	check(said_line.begins_with("Hexy · no figure yet · lowest ") and said_line.count(" · ") == 2 and not said_line.contains("
"),
		"hm1 touch: one sentence, the figure's name and the lowest reading (%s)" % said_line)
	var b: Control = Band.new()
	b.size = Vector2(412, 72)
	var said: Array = []
	b.on_gesture = func(kind: String, arg: Variant) -> void: said.append([kind, arg])
	b.show_view(m.dials_view(), 1.0, false, 2, m.dial_values(2))
	b.press(b.centre(2), 0)
	b.release(0)
	b.press(b.centre(0), 0)
	b.release(0)
	b.press(b.centre(1) if b.target_at(b.centre(1)) != 0 else Vector2(-100, -100), 0)
	b.release(0)
	check(said == [["dial", 2], ["dial", 0]], "hm1 touch: You and Hexy tap as the model's dials 0 and 2; no World dial (%s)" % str(said))
	check(b.arc_at(b.centre(2) + Vector2(0, -20)) == -1, "hm1 touch: no station is a target")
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
	# (b179) the one word on the band is the menu's page title, beside the menu cube
	check(not src.contains("draw_string(") and src.count("text_centre(") == 1 and src.contains("text_centre(self, Vector2(right - tw / 2.0, y), t,") and not src.contains("text_mid"), "hm1: no word or number drawn on the dials (b179: the menu title only)")
	for gone in ["TICK_MAJOR", "POINTER", "_diamond", "needle_deg", "PROGRESS", "_mark(", "wheel", "STATION_RIM"]:
		check(not src.contains(gone), "hm1: %s is gone from the dials" % gone)
	var b = Band.new()
	b.size = Vector2(412, 72)
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, false)
	check(b.labels_drawn() == 0, "hm1: no line under a dial")
	check(is_equal_approx(b.ring_px(), 56.0) and b.centre(0).y + b.radius() <= 72.0 - 6.0 + 0.01, "hm1: 56 dp dials inside the 72 px band")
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


## (sh1) The retired 64-tick dial: rim, 64 ticks (every 8th gold), the figure at the hub as the
## vector equilibrium glyph (yang long gold, yin short blue, the moving line the yellow strut).
func _rings() -> void:
	var m = _model(_figures(), 0)
	var dv: Array = m.dials_view()
	var b: Control = Band.new()
	b.size = Vector2(412, 72)
	b.show_view(dv, 1.0, false)
	var plan: Array = b.dial_plan(0)
	var ticks: Array = plan.filter(func(o): return o.kind == "tick")
	check(ticks.size() == 64 and ticks.filter(func(o): return o.color == Kit.GOLD).size() == 8, "dial: 64 ticks, every 8th gold")
	var lines: Array = plan.filter(func(o): return o.kind == "line")
	check(lines.size() == 6 and lines.all(func(o): return o.yang and o.color == Ico.GOLD), "dial: X = 63 is six long gold struts at the hub")
	check(plan.filter(func(o): return o.kind == "cord").size() == 24, "dial: the glyph's 24 cords")
	var t: Dictionary = _figures()
	t["X"] = 0
	t["k"] = 2
	var m2 = _model(t, 0)
	b.show_view(m2.dials_view(), 1.0, false)
	var yin: Array = b.dial_plan(0).filter(func(o): return o.kind == "line")
	var mv: Array = yin.filter(func(o): return o.moving)
	var still: Array = yin.filter(func(o): return not o.moving)
	check(yin.size() == 6 and mv.size() == 1 and mv[0].line == 1 and mv[0].color == Ico.MOVING, "dial: the moving line is the yellow strut")
	check(still.all(func(o): return o.color == Ico.BLUE) and still[0].a.distance_to(still[0].b) < lines[0].a.distance_to(lines[0].b), "dial: yin short and blue")
	var k: float = b.k()
	var reads: Array = b.dial_plan(2).filter(func(o): return o.kind == "reading")
	var segs: Array = m2.dials_view()[2]["segments"]
	var held: int = segs.filter(func(v): return v != null).size()
	check(reads.size() == held and reads.all(func(o): return is_equal_approx(o.r, 30.5 * k) and is_equal_approx(o.w, 3.0 * k)),
		"readings: one 3 dp band on 29..32, only where a reading exists (%d of 6)" % held)
	var none = _model(Fakes.nothing(), 0)
	b.show_view(none.dials_view(), 1.0, false)
	check(b.dial_plan(0).filter(func(o): return o.kind in ["line", "cord", "reading"]).is_empty(), "absent: the rim and ticks only, no figure")
	b.free()


func _no_scrub() -> void:
	var m = _model(_figures(), 0)
	var b: Control = Band.new()
	b.size = Vector2(412, 72)
	var said: Array = []
	b.on_gesture = func(kind: String, arg: Variant) -> void: said.append([kind, arg])
	b.show_view(m.dials_view(), 1.0, false)
	var c: Vector2 = b.centre(2)
	b.press(c + Vector2(0, -20), 0)
	for k in range(1, 6):
		b.drag(c + Vector2.from_angle(deg_to_rad(-90.0 + 10.0 * k)) * 20.0)
	b.release(0, c + Vector2.from_angle(deg_to_rad(-40.0)) * 20.0)
	check(not said.any(func(s): return s[0] == "dial_scrub"), "hm1: a drag on a dial hands nothing (no scrub)")
	b.free()


func _cost() -> void:
	var m = _model(_tick(0.9), 0)
	var b: Control = Band.new()
	b.size = Vector2(412, 72)
	b.show_view(m.dials_view(), 1.0, false)
	var before: int = b.draw_asks
	b.show_view(m.dials_view(), 1.0, false)
	check(b.draw_asks == before, "cost: an unchanged view queues no draw")
	check(not b.is_processing(), "cost: the band runs nothing per frame")
	b.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## (b179) THE MENU CUBE: the title is the page's, the touch box >= 44 px and holds the title,
## a tap on it does what the hexagon did ("gear"), the rotation is the one given.
func _menu() -> void:
	var b = Band.new()
	b.size = Vector2(412, 72)
	b.show_view(_model(_tick(0.3), 1000).dials_view(), 1.0, false)
	var names: Dictionary = {2: "Live", 3: "Teach", 4: "Learn", 5: "Connect", 6: "Share", 7: "Reflect"}
	for f: int in names:
		# at rest the main cube is upright, the face in front dressed on its front side
		b.show_menu(Basis.IDENTITY, {5: f, 3: 3, 4: 4, 6: 6, 2: 2, 7: 7}, f)
		check(b.menu_title() == names[f], "b179: the menu title on %d is %s (%s)" % [f, names[f], b.menu_title()])
		var mp: Dictionary = b.menu_cube_plan()
		check(int(mp.side) == 5 and bool(mp.facing), "b179: the lit side carries face %d and faces the viewer" % f)
	var r: Rect2 = b.menu_rect()
	check(r.size.y >= 44.0 and r.size.x >= 44.0, "b179: the menu's tap target >= 44 px (%s)" % str(r.size))
	check(r.end.x <= b.size.x + 0.01 and r.position.y >= 0.0, "b179: the menu inside the band, clear of the edges (%s)" % str(r))
	check(r.has_point(b.gear_centre()) and r.has_point(Vector2(r.position.x + 4.0, b.gear_centre().y)), "b179: the cube and its title are one target")
	var got: Array = []
	b.on_gesture = func(k: String, a: Variant) -> void: got.append([k, a])
	var at: Vector2 = Vector2(r.position.x + 6.0, b.gear_centre().y)
	b.press(at, 0)
	b.release(10, at)
	check(got == [["gear", 3]], "b179: a tap on the title does what the hexagon did (%s)" % str(got))
	var q: Basis = Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, 0.2)
	b.show_menu(q, {5: 4, 3: 3, 4: 5, 6: 6, 2: 2, 7: 7}, 4)
	check(b.menu_basis.is_equal_approx(q) and int(b.menu_cube_plan().side) == 5, "b179: the menu cube takes the main cube's rotation and its skin")
	check((b.menu_cube_plan().edges as Array).size() == 12, "b179: a cube: twelve edges")
	b.free()
