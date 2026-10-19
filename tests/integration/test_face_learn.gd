extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 04 LEARN, the fourth face (scripts/integration/model/learn.gd), headless.
##   absent    with the ring holding nothing: nothing to record and Allow all as
##             its one tap, no card (row kept), the frame text in the chat line
##   actions   Allow all with no backend says its reason and changes nothing
##   backend   pick the need, record, pause, finish, name, save; a refused start
##             says the backend's reason
##   guide     (gd1) the one line under the comb per phase (idle, recording, paused,
##             captured, saved, failed, allow), the chips valid in each, each chip
##             routed to the existing act; the name card is the line while open;
##             a save says "I learned <name>."

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const HitTable = preload("res://ui/hit_table.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	_test_states()
	_test_guide()
	_test_guide_allow()
	_test_guide_screen()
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
	check(fb.calls[-1] == ["learn_record_save", {"name": "stretch"}] and String(m.chat_line(2400)["text"]) == "Hexy · I learned stretch."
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


func _labels(g: Dictionary) -> Array:
	return (g.get("chips", []) as Array).map(func(c): return String(c.label))


## Every chip label in the chat now, and the guide bubble (the last one) or {}.
func _chat(m: Object, t: int) -> Dictionary:
	var bubbles: Array = m.chat_view(t).bubbles
	var labels: Array = []
	for b in bubbles:
		for c in b.chips:
			labels.append(String(c.label).to_lower())
	var last: Dictionary = bubbles[-1] if not bubbles.is_empty() else {}
	return {"labels": labels, "guide": last if String(last.get("id", "")).begins_with("guide:") else {}, "bubbles": bubbles}


func _test_guide() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 4)
	_feed(m, fb, 2000)
	var g: Dictionary = m.guide_view()
	check(g.phase == "idle" and g.text == "Move the phone. Tap record to teach Hexy a movement." and _labels(g) == ["record"],
		"guide idle: '%s' %s" % [g.text, str(_labels(g))])
	var c: Dictionary = _chat(m, 2000)
	check(not c.guide.is_empty() and c.guide.guide == "learn line idle" and (c.guide.chips as Array).map(func(x): return x.id) == ["guide|record"],
		"guide idle: Hexy's last bubble is the line, its chip guide|record")
	check(not c.labels.has("learn"), "guide on 04: the chat's own 'learn' offer is not a second record chip %s" % str(c.labels))
	m.chip_pressed("guide|record", 2010)
	check(fb.calls[-1] == ["learn_record_start", {"senses": ["body"]}], "chip record with no sense chosen picks body and starts (chip -> rec)")
	fb.learn["elapsed_s"] = 4.2
	_feed(m, fb, 6200)
	g = m.guide_view()
	check(g.phase == "recording" and g.text == "Recording movement 0:04 · pause cuts a part" and _labels(g) == ["pause", "finish"],
		"guide recording: '%s' %s" % [g.text, str(_labels(g))])
	c = _chat(m, 6200)
	check(c.labels.count("finish") == 1 and c.guide.guide == "learn line recording", "guide recording: one finish chip in the chat %s" % str(c.labels))
	m.chip_pressed("guide|pause", 6300)
	check(fb.calls[-1][0] == "learn_record_pause", "chip pause -> learn_record_pause")
	_feed(m, fb, 6400)
	g = m.guide_view()
	check(g.phase == "paused" and g.text == "Paused at 0:04 · 1 part · resume or finish" and _labels(g) == ["resume", "finish", "discard"],
		"guide paused: '%s' %s" % [g.text, str(_labels(g))])
	m.chip_pressed("guide|resume", 6500)
	check(fb.calls[-1][0] == "learn_record_resume", "chip resume -> learn_record_resume")
	_feed(m, fb, 6600)
	m.chip_pressed("guide|finish", 6700)
	check(fb.calls[-1][0] == "learn_record_finish", "chip finish -> learn_record_finish")
	_feed(m, fb, 6800)
	g = m.guide_view()
	check(g.phase == "captured" and g.text == "Recorded skill: 1 part, 4 s · type a name, then save" and _labels(g) == ["save", "discard"],
		"guide captured: '%s' %s" % [g.text, str(_labels(g))])
	c = _chat(m, 6800)
	var card: Array = c.bubbles.filter(func(b): return (b.chips as Array).any(func(x): return String(x.label) == "Save"))
	check(c.guide.is_empty() and card.size() == 1 and String(card[0].text) == g.text and c.labels.count("save") == 1,
		"guide captured: the name card is the line (its Save / Discard the chips), no second line")
	var calls: int = fb.calls.size()
	m.chip_pressed("guide|nothing", 6850)
	check(fb.calls.size() == calls and m.logged.has("nothing: not now"), "a chip not in the guide now does nothing (its 'not now' on the log road)")
	m.chip_pressed("guide|save", 6900)
	check(fb.calls[-1] == ["learn_record_save", {"name": "Recorded skill"}] and String(m.chat_line(6900)["text"]) == "Hexy · I learned Recorded skill.",
		"chip save -> learn_record_save; Hexy says 'I learned Recorded skill.'")
	_feed(m, fb, 7000)
	g = m.guide_view()
	check(g.phase == "saved" and g.text == "Recorded skill is saved · record another movement, or practise it on Teach" and _labels(g) == ["record"],
		"guide saved: '%s' %s" % [g.text, str(_labels(g))])
	# A refused Save: the backend's reason on the line, save again or discard.
	m.chip_pressed("guide|record", 7100)
	_feed(m, fb, 7200)
	m.chip_pressed("guide|finish", 7300)
	_feed(m, fb, 7400)
	fb.refuse["learn_record_save"] = "no brain pack: ffbrain-flywire-v1 is not on this device"
	m.chip_pressed("guide|save", 7500)
	g = m.guide_view()
	check(g.phase == "failed" and g.text == "Not saved: no brain pack: ffbrain-flywire-v1 is not on this device" and _labels(g) == ["save", "discard"],
		"guide failed: '%s' %s" % [g.text, str(_labels(g))])
	m.chip_pressed("guide|discard", 7600)
	check(fb.calls[-1][0] == "learn_record_discard", "chip discard -> learn_record_discard")


func _test_guide_allow() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.tick_fields(0.7), true)
	tk.grants.body = false
	m.update(tk, 0)
	_at(m, 4)
	var g: Dictionary = m.guide_view()
	check(g.phase == "allow" and g.text == "Hexy cannot feel the phone move yet · tap allow" and _labels(g) == ["allow"],
		"guide allow: '%s' %s" % [g.text, str(_labels(g))])
	m.chip_pressed("guide|allow", 10)
	check(fb.calls[-1][0] == "allow_all", "chip allow -> learn_allow -> allow_all")
	check(m.guide_view(5).is_empty() and m.guide_view(4).face == "learn", "the guide is 03 / 04's only")


## On the screen: the guide's chips are chat chips (chip_<label> on "any" in the hit
## table) and the proof handles of phone/proofs/learn.json stay (chip_body, rec, then
## learn_record_pause / learn_record_finish while recording).
func _test_guide_screen() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 4)
	var s: Control = _screen(m, SIZE)
	s.call("refresh", 1000)
	var handles: Array = HitTable.collect(s, "learn").map(func(e): return "%s %s" % [e.face, e.handle])
	check(handles.has("any chip_record") and handles.has("learn chip_body") and handles.has("learn rec"),
		"screen idle: any chip_record (the guide), learn chip_body and learn rec (the proof's) %s" % str(handles.filter(func(h): return h.contains("chip") or h.contains("rec"))))
	m.chip_pressed("guide|record", 1100)
	_feed(m, fb, 1200)
	s.call("refresh", 1200)
	handles = HitTable.collect(s, "learn").map(func(e): return "%s %s" % [e.face, e.handle])
	check(handles.has("any chip_pause") and handles.has("any chip_finish") and handles.has("learn learn_record_pause") and handles.has("learn learn_record_finish"),
		"screen recording: any chip_pause / chip_finish, and the centre / station handles stay")
	s.free()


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
