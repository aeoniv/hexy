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

const LearnPath = preload("res://tests/support/learn_path.gd")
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
	_test_typed_then()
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
	# (gd6, owner: "remove the rectangle inside dashboard; six skill slots only") 04 = six slots + Hexy
	var acts: Array = f.get("hits").map(func(h): return h.action.do)
	# (b205b, mock v7) 04 opens on the capture: no menu inside the disc, the "+" cell on the ring
	m.ring_refresh()
	check(acts.count("learn_slot") == 0 and LearnPath.ring_ids(m) == ["+"] and m.face_view(4).line == ScreenModel.NO_RECORD_SENSE,
		"absent 04 (b205b): the capture, no slots inside, + on the ring; absent sentence stays in model (%s %s)" % [str(acts), str(LearnPath.ring_ids(m))])
	var card: Dictionary = m.card_view()
	# (2ee5860) Hexy asks the birth in the chat on opening (state 1 or 5): that one line is not a card.
	var rest: Array = (s.get("model").call("stream_view") as Array).filter(func(d): return not str(d).contains("When were you born?"))
	check(not card["visible"] and rest.is_empty(), "absent %02d: no model, no card -- the row stays reserved, but for the birth ask (%s)" % [n, str(rest)])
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


## (gd2) No record button: the line is one sentence matching the sense card, with no
## chip. (gd5) Nothing is caught by itself: Do it now arms each try; the line says the
## next physical action, why a try was not caught, and what is left (an action).
func _test_guide() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 4)
	_feed(m, fb, 2000)
	var g: Dictionary = m.guide_view()
	# (b205b, mock v7) idle: one line, no chip; "+" on the ring starts a capture
	check(g.phase == "capture" and g.text == "Tap + and show me something new." and _labels(g).is_empty(),
		"guide idle: '%s' %s" % [g.text, str(_labels(g))])
	var c: Dictionary = _chat(m, 2000)
	check(not c.guide.is_empty() and c.guide.guide == "learn line capture" and (c.guide.chips as Array).is_empty(),
		"guide idle: Hexy's last bubble is the line, no chip %s" % str((c.bubbles as Array).map(func(b): return [b.get("id",""), String(b.get("text","")).left(30)])))
	check(not c.labels.has("learn"), "guide on 04: the chat's own 'learn' offer is not a second record chip %s" % str(c.labels))
	LearnPath.open_card(m, "motion", 2010)
	check(not fb.calls.any(func(x): return x[0] == "learn_record_start"), "+, sense, motion, rules opens its card; nothing starts by itself")
	g = m.guide_view()
	check(g.phase == "ready" and g.text == "Press Do it now, then the movement" and _labels(g).is_empty(), "guide ready: '%s' %s" % [g.text, str(_labels(g))])
	m.face_tap({"do": "rule_try"}, 2050)
	check(fb.calls.slice(-2) == [["learn_record_start", {"senses": ["body"], "auto": true, "input": "motion", "explicit": true}], ["learn_try", {}]], "Do it now: the draft (explicit) and one try %s" % str(fb.calls.slice(-2)))
	_feed(m, fb, 2100)
	g = m.guide_view()
	check(g.phase == "armed" and g.text == "The movement now · 6 s", "guide armed: '%s'" % g.text)
	fb.end_try(true, 0.1, 9.0, "m/s2")
	_feed(m, fb, 3000)
	check(m.guide_view().text == "Good · 1 of 3 · press Do it now again", "guide after one try: '%s'" % m.guide_view().text)
	m.face_tap({"do": "rule_try"}, 3050)
	fb.end_try(false, 0.1, 0.2, "m/s2", "no change seen")
	_feed(m, fb, 3500)
	check(m.guide_view().text == "Not caught: no change seen · press Do it now again", "guide after a try not caught: '%s'" % m.guide_view().text)
	check(fb.calls.filter(func(x): return x[0] == "learn_record_start").size() == 1, "the draft starts once, not per try")
	# (build 761) THEN is picked from the start: the card shows hi, a tap picks rhythm; the
	# third try saves with it (here refused, so the name is kept as failed until renamed)
	check(String(m.sense_card_view().then) == "hi" and not bool(m.sense_card_view().then_next), "THEN starts picked (hi): no 'pick what it does' step")
	fb.refuse["learn_record_save"] = "wave 2 is already a skill"
	m.face_tap({"do": "rule_then", "key": "rhythm"}, 3900)
	for k in range(2):
		m.face_tap({"do": "rule_try"}, 4000 + k)
		fb.end_try(true, 0.1, 9.0, "m/s2")
	_feed(m, fb, 5000)
	c = _chat(m, 5000)
	check(not c.bubbles.any(func(b): return (b.chips as Array).any(func(x): return String(x.label) == "Save")), "no chat name card for the rule builder")
	var calls: int = fb.calls.size()
	m.chip_pressed("guide|nothing", 5050)
	check(fb.calls.size() == calls and m.logged.has("nothing: not now"), "a chip not in the guide now does nothing (its 'not now' on the log road)")
	# A refused Save: the backend's reason on the line; the name kept as failed until renamed
	_feed(m, fb, 5150)
	g = m.guide_view()
	check(g.phase == "failed" and g.text == "Not saved: wave 2 is already a skill · tap the name to rename it", "guide failed: '%s'" % g.text)
	var saves: int = fb.calls.filter(func(x): return x[0] == "learn_record_save").size()
	_feed(m, fb, 5200)
	check(fb.calls.filter(func(x): return x[0] == "learn_record_save").size() == saves, "a refused name is not tried again each tick")
	fb.refuse.erase("learn_record_save")
	m.face_tap({"do": "rule_name"}, 5300)
	check(not bool(m.card_view().get("visible", false)), "(gd5) the WHEN pill raises no name card")
	m.send("shake", 5310)
	check(fb.calls.filter(func(x): return x[0] in ["learn_record_save", "skill_bind"]).slice(-2) == [["learn_record_save", {"name": "shake"}], ["skill_bind", {"name": "shake", "then": "rhythm"}]]
		and String(m.chat_line(5310)["text"]) == "Hexy · I learned shake.", "renamed: saved and bound; Hexy says 'I learned shake.' (%s)" % String(m.chat_line(5310)["text"]))
	m.face_tap({"do": "sense_close"}, 5600)
	m.face_tap({"do": "learn_stop"}, 5605)
	check(m.sense_card_view().is_empty() and m.guide_view().phase != "ready", "tap outside: the card closes, the card's line is gone (%s)" % String(m.guide_view().phase))
	# A sense that cannot learn yet says so, plainly.
	# (gd4) the camera cell is read as the pose (the body cell): it says why
	calls = fb.calls.size()
	# (b205b) the camera is Learn's mirror now: "Which sense?" does not offer it
	m.face_tap({"do": "ring_cell", "id": "+"}, 5700)
	m.face_tap({"do": "practice_ask", "v": "sense"}, 5700)
	var sh: Dictionary = {}
	check(not _labels(m.guide_view()).has("camera") and fb.calls.size() == calls, "camera: not a sense to teach (the mirror), nothing started")
	# (gd4) the light cell learns once its reader reads; with no reader in the tick it says so
	LearnPath.open_card(m, "light", 5760)
	g = m.guide_view()
	sh = m.sense_card_view().show
	m.face_tap({"do": "rule_try"}, 5770)
	check(String(sh.text) == "no reader for light yet" and not fb.calls.slice(calls).any(func(x): return x[0] == "learn_record_start"),
		"light with no reader: '%s' / '%s', nothing started" % [g.text, sh.text])
	m.face_tap({"do": "sense_close"}, 5800)
	# A recording started the old way (from the chat) keeps its pause / finish chips.
	fb.act("learn_record_start", {"senses": ["body"]})
	fb.learn["elapsed_s"] = 4.2
	_feed(m, fb, 6200)
	g = m.guide_view()
	check(g.phase == "recording" and g.text == "Recording movement 0:04 · pause cuts a part" and _labels(g) == ["pause", "finish"],
		"guide recording (the old way): '%s' %s" % [g.text, str(_labels(g))])
	m.chip_pressed("guide|pause", 6300)
	check(fb.calls[-1][0] == "learn_record_pause", "chip pause -> learn_record_pause")


## (gd5, A22 build 690: the owner typed "quiet" when the tries were in) an action word typed
## while the card is full is the THEN pick: saved and bound, not sent to Hexy, no name.
func _test_typed_then() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 4)
	LearnPath.open_card(m, "motion", 10)
	# (build 761) THEN is always picked (hi by default): "rhythm" typed before the last try
	for k in range(3):
		if k == 2:
			m.send("rhythm", 150)
		m.face_tap({"do": "rule_try"}, 20 + k)
		fb.end_try(true, 0.1, 9.0, "m/s2")
		_feed(m, fb, 100 + k)
	var saves: Array = fb.calls.filter(func(c): return c[0] in ["learn_record_save", "skill_bind", "prompt"])
	check(saves == [["learn_record_save", {"name": "wave 2"}], ["skill_bind", {"name": "wave 2", "then": "rhythm"}]],
		"typed 'rhythm' while catching: THEN rhythm, saved as wave 2 and bound, not sent to Hexy %s" % str(saves))


func _test_guide_allow() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.tick_fields(0.7), true)
	tk.grants.body = false
	m.update(tk, 0)
	_at(m, 4)
	LearnPath.open_card(m, "motion", 5)
	var g: Dictionary = m.guide_view()
	var v: Dictionary = m.sense_card_view()
	check(g.phase == "allow" and g.text == "Hexy cannot feel motion yet · tap allow on the card" and _labels(g).is_empty() and v.status == "allow" and String(v.show.phase) == "allow",
		"guide allow: '%s' %s, card %s" % [g.text, str(_labels(g)), str(v.get("status"))])
	check(not fb.calls.any(func(x): return x[0] == "learn_record_start"), "nothing is caught before motion is allowed")
	m.face_tap({"do": "sense_allow"}, 10)
	check(fb.calls[-1][0] == "allow_all", "the card's allow -> allow_all")
	check(m.guide_view(5).is_empty() and m.guide_view(4).face == "learn", "the guide is 03 / 04's only")


## On the screen: every sense cell is a handle (sense_<name>), no record handle; the
## open card's handles replace the cells (sense_section_*, sense_name / sense_discard
## once caught) and a point outside it closes it (sense_close).
func _test_guide_screen() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	_at(m, 4)
	_feed(m, fb, 900)
	var s: Control = _screen(m, SIZE)
	s.call("refresh", 1000)
	var handles: Array = HitTable.collect(s, "learn").map(func(e): return "%s %s" % [e.face, e.handle])
	# (b205b, mock v7) the ring's "+" is the handle; no slot or record handle inside the disc
	var cells: Array = handles.filter(func(h): return h.begins_with("learn learn_slot"))
	check(cells.is_empty() and handles.has("learn ring_+") and not handles.has("learn rec") and not handles.has("learn chip_body"),
		"screen idle: the ring's + is the handle, no slot, no record %s" % str(handles))
	LearnPath.open_card(m, "motion", 1100)
	_feed(m, fb, 1200)
	s.call("refresh", 1200)
	handles = HitTable.collect(s, "learn").map(func(e): return "%s %s" % [e.face, e.handle])
	check(handles.has("learn rule_try") and not handles.has("learn rule_name") and handles.has("learn rule_then_rhythm") and not handles.has("learn sense_mic"),
		"screen card: the card's handles, the cells under it none %s" % str(handles.filter(func(h): return h.begins_with("learn"))))
	m.face_tap({"do": "rule_try"}, 1250)
	_feed(m, fb, 1300)
	s.call("refresh", 1300)
	handles = HitTable.collect(s, "learn").map(func(e): return "%s %s" % [e.face, e.handle])
	check(not handles.has("learn rule_try") and handles.has("learn rule_then_rhythm"), "screen armed: no second Do it now while the try is open %s" % str(handles.filter(func(h): return h.begins_with("learn"))))
	var card: Control = s.cube.get("sense_card")
	var pr: Rect2 = card.get("panel")
	var size_ok: bool = pr.size.x <= s.size.x and pr.position.y >= 0.0 and pr.end.y <= s.cube.size.y
	check(size_ok and card.visible, "screen card: the panel fits the scene %s in %s" % [str(pr), str(s.cube.size)])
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
