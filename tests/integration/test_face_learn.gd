extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 04 LEARN, the fourth face (scripts/integration/model/learn.gd), headless.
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
	_test_states()
	await _test_worker()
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
	var n: int = 4
	_at(m, n)
	s.call("refresh", 2000)
	var f: Control = s.get("cube").get("face")
	var cells: Array = f.get("items").filter(func(it): return it.type == "poly")
	check(cells.size() == 19 and m.face_view(4).line == ScreenModel.NO_RECORD_SENSE,
		"absent 04 (sh1): the 19-cell honeycomb; absent sentence stays in model")
	var acts: Array = f.get("hits").map(func(h): return h.action.do)
	check(acts.count("chip") >= 6 and acts.has("learn_allow"), "absent 04: input cells explain their sense, the centre is Allow all")
	var card: Dictionary = m.card_view()
	check(not card["visible"] and (s.get("model").call("stream_view") as Array).is_empty(),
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
		check(m.logged.has(String(b[2])) and m.state == int(b[0]) and m.tick == before,
			"%02d %s with no backend: '%s', nothing changes" % [int(b[0]), b[1]["do"], b[2]])


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 04: source -> record -> finish -> name -> save.
	_at(m, 4)
	_feed(m, fb, 2000)
	m.learn_need = "rest"
	m.face_tap({"do": "chip", "sense": "body"}, 2000)
	m.face_tap({"do": "rec"}, 2010)
	check(fb.calls[-1] == ["learn_record_start", {"senses": ["body"]}] and String(m.chat_line(2010)["text"]) == "Hexy · recording (body)", "04: choose Body, centre starts without a need")
	_feed(m, fb, 2100)
	m.face_tap({"do": "learn_record_pause"}, 2100)
	check(fb.calls[-1][0] == "learn_record_pause" and String(m.chat_line(2100)["text"]).contains("paused"), "04: centre pauses and cuts a step")
	_feed(m, fb, 2150)
	m.face_tap({"do": "learn_record_resume"}, 2150)
	check(fb.calls[-1][0] == "learn_record_resume", "04: centre resumes a paused recording")
	_feed(m, fb, 2200)
	m.face_tap({"do": "learn_record_finish"}, 2200)
	_feed(m, fb, 2300)
	var card: Dictionary = m.card_view()
	check(card["visible"] and card["kind"] == "name" and card["field"], "04 finished: the card asks the name (no voice needed)")
	check(m.card_field == "Recorded skill", "04: proposed name reaches the existing chat field")
	m.card_field = ""
	check(m.card_accept(2300).get("focus_field", false) and String(m.chat_line(9000)["text"]) == "Hexy · a skill needs a name"
		and m.card_view()["why"] == "a skill needs a name", "04: Save with no name: the backend's reason stays (line + card), the field takes focus")
	m.card_field = "stretch"
	m.card_accept(2400)
	check(fb.calls[-1] == ["learn_record_save", {"name": "stretch"}] and String(m.chat_line(2400)["text"]).contains("saved stretch")
		and m.tick.get("learn") == null and not m.card_view()["visible"], "04: Save -> learn_record_save {name}; the draft closes at once")
	fb.refuse["learn_record_start"] = "no brain pack: ffbrain-flywire-v1 is not on this device"
	_feed(m, fb, 2500)
	m.face_tap({"do": "rec"}, 2500)
	check(String(m.chat_line(2500)["text"]) == "Hexy · no brain pack: ffbrain-flywire-v1 is not on this device", "04: a refused start says the backend's reason")


func _test_states() -> void:
	var m = ScreenModel.new()
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	var tk: Dictionary = fb.tick_fields(0.7)
	tk.grants.sound = true
	tk.permissions.sound = "granted"
	m.update(tk, 0)
	_at(m, 4)
	var v: Dictionary = m.face_view(4)
	check(v.need == null and v.needs.is_empty() and v.needs_label == null, "04: no need picker or saved need reading")
	check(v.phase == "idle" and v.sources[1].mode == "outline" and v.sources[2].mode == "outline"
		and v.sources[0].mode == "dim", "04: granted Sound and Body outline; Sight has no skill reader")
	m.face_tap({"do": "rec"}, 1)
	check(fb.calls.is_empty(), "04: start requires a chosen source")
	m.learn_need = "rest"
	m.face_tap({"do": "chip", "sense": "sound"}, 2)
	check(m.face_view(4).sources[1].mode == "solid", "04: touch selects Sound")
	m.face_tap({"do": "rec"}, 3)
	check(fb.calls[-1] == ["learn_record_start", {"senses": ["sound"]}], "04: only chosen sources sent to recorder")
	tk.learn = {"state": "recording", "elapsed_s": 9.0, "steps": 3, "senses": ["body", "sound"]}
	m.update(tk, 9000)
	check(m.face_view(4).phase == "recording", "04 recording phase")
	tk.learn.state = "finished"
	tk.skills = [{"name": "Recorded skill"}, {"name": "Recorded skill 2"}]
	m.update(tk, 10000)
	check(m.face_view(4).phase == "captured" and m.card_field == "Recorded skill 3", "04 captured and unique proposed name")
	m.saving = "Recorded skill 3"
	check(m.face_view(4).phase == "saving", "04 saving follows the existing worker flag")
	var calls: int = fb.calls.size()
	m.face_tap({"do": "learn_keep"}, 10001)
	m.face_tap({"do": "learn_record_discard"}, 10002)
	check(fb.calls.size() == calls, "04 cannot keep twice or discard during save")
	m.saving = ""
	m.learn_why = "duplicate name"
	check(m.face_view(4).phase == "failed" and m.card_view().why == "duplicate name", "04 failed save keeps draft and reason in chat")
	m.learn_why = ""
	m.face_tap({"do": "learn_keep"}, 10003)
	check(fb.calls[-1] == ["learn_record_save", {"name": "Recorded skill 3"}] and m.face_view(4).phase == "saved",
		"04 keep uses model save and draws saved only after success")


func _test_worker() -> void:
	var m = ScreenModel.new()
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	m.defer_save = true
	m.update({"learn": {"state": "finished", "steps": 1, "senses": ["body"]}}, 0)
	_at(m, 4)
	m.face_view(4)
	var result: Dictionary = m.face_tap({"do": "learn_keep"}, 1)
	check(result.get("run_save", false) and m.face_view(4).phase == "saving", "04 keep launches existing save worker")
	var finished: bool = false
	for frame in range(300):
		await process_frame
		if m.poll_save(frame + 2):
			finished = true
			break
	check(finished and m.face_view(4).phase == "saved" and m.tick.get("learn") == null,
		"04 worker result closes draft and changes saving to saved")
	m.finish_save()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
