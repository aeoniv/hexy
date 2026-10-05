extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 04 TEACH, the fourth face (scripts/integration/model/teach.gd), headless.
##   absent    with the ring holding nothing: nothing to record and Allow all as
##             its one tap, no card (row kept), the frame text in the chat line
##   actions   Allow all with no backend says its reason and changes nothing
##   backend   pick the need, record, pause, finish, name, save; a refused start
##             says the backend's reason

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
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
	var want: Array = [ScreenModel.NO_RECORD_SENSE, "Allow all"]
	var n: int = 4
	_at(m, n)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
	var texts: String = " ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	var ok: bool = true
	for w in want:
		ok = ok and texts.replace(" ", "").contains(String(w).replace(" ", ""))
	check(ok, "absent %02d draws %s (%s)" % [n, str(want), texts.left(90)])
	if n == 4:
		# 04's empty drawing is a later step's: its tap stays Allow all, as before B3.
		var acts: Array = (f.get("hits") as Array).map(func(h): return h["action"])
		check(acts == [{"do": "allow"}], "absent 04: its one tap is Allow all (%s)" % str(acts))
	var card: Dictionary = m.card_view()
	check(not card["visible"] and not (s.get("chat").get("accept_button") as Button).visible,
		"absent %02d: no model, no card -- the row stays reserved" % n)
	var line: String = m.chat_line(2000)["text"]
	check(line == (NO_VOICE if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
		"absent %02d: the chat line is the frame text (%s)" % [n, line])
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	# No backend: the button says its reason and changes nothing.
	var buttons: Array = [[4, {"do": "allow"}, "not built: allow_all"]]
	for b in buttons:
		_at(m, int(b[0]))
		var before: Dictionary = m.tick.duplicate(true)
		m.face_tap(b[1], 5000)
		check(String(m.chat_line(5000)["text"]).ends_with(String(b[2])) and m.state == int(b[0]) and m.tick == before,
			"%02d %s with no backend: '%s', nothing changes" % [int(b[0]), b[1]["do"], b[2]])


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 04: need -> record -> pause -> finish -> name -> save.
	_at(m, 4)
	_feed(m, fb, 2000)
	m.face_tap({"do": "need", "need": "rest"}, 2000)
	m.face_tap({"do": "rec"}, 2010)
	check(fb.calls[-1] == ["teach_start", {"need": "rest"}] and String(m.chat_line(2010)["text"]) == "Hexy · recording (body)", "04: pick rest, the dot starts recording")
	_feed(m, fb, 2100)
	m.face_tap({"do": "rec"}, 2100)
	check(fb.calls[-1][0] == "teach_pause" and String(m.chat_line(2100)["text"]).ends_with("paused: step 1 cut"), "04: the dot again pauses (cuts a step)")
	_feed(m, fb, 2200)
	m.face_tap({"do": "teach_finish"}, 2200)
	_feed(m, fb, 2300)
	var card: Dictionary = m.card_view()
	check(card["visible"] and card["kind"] == "name" and card["field"], "04 finished: the card asks the name (no voice needed)")
	check(m.card_accept(2300).get("focus_field", false) and String(m.chat_line(9000)["text"]) == "Hexy · a skill needs a name"
		and m.card_view()["why"] == "a skill needs a name", "04: Save with no name: the backend's reason stays (line + card), the field takes focus")
	m.card_field = "stretch"
	m.card_accept(2400)
	check(fb.calls[-1] == ["teach_save", {"name": "stretch"}] and String(m.chat_line(2400)["text"]).contains("saved stretch")
		and m.tick.get("teach") == null and not m.card_view()["visible"], "04: Save -> teach_save {name}; the draft closes at once")
	fb.refuse["teach_start"] = "no brain pack: ffbrain-flywire-v1 is not on this device"
	_feed(m, fb, 2500)
	m.face_tap({"do": "rec"}, 2500)
	check(String(m.chat_line(2500)["text"]) == "Hexy · no brain pack: ffbrain-flywire-v1 is not on this device", "04: a refused start says the backend's reason")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
