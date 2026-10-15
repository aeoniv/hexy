extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 03 TEACH, the third face (scripts/integration/model/teach.gd), headless.
##   absent    with the ring holding nothing: nothing taught yet and the jump to
##             Learn, no card (row kept), the frame text in the chat line
##   actions   the jump to 04
##   backend   the skills, a skill tap -> teach_practice_start, the practising view, Done
##             refused with the backend's why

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
	_test_honeycomb_model()
	_test_auto_match()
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
	var n: int = 3
	_at(m, n)
	s.call("refresh", 2000)
	var f: Control = s.get("cube").get("face")
	var cells: Array = f.get("items").filter(func(it): return it.type == "poly")
	check(cells.size() == 19 and m.face_view(3).line == ScreenModel.NO_RECORDS
		and f.hit_at(f.size / 2.0).get("do") == "teach_empty", "absent 03 (sh1): the 19-cell honeycomb, the centre goes to Learn; words remain in model")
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
	_at(m, 3)
	m.face_tap({"do": "jump", "n": 4}, 6000)
	check(m.state == 4, "03 Learn (data-jump) -> 04")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 03: skills -> start -> Done refused with why.
	_at(m, 3)
	_feed(m, fb, 3000)
	var v3: Dictionary = m.face_view(3)
	check(not v3["absent"] and not v3["practising"] and (v3["skills"] as Array).size() == 1, "03: the skills list")
	m.face_tap({"do": "skill", "row": (v3["skills"] as Array)[0]}, 3000)
	check(fb.calls[-1] == ["teach_practice_start", {"skill": "wave"}], "03: a skill tap -> teach_practice_start {skill}")
	_feed(m, fb, 3100)
	v3 = m.face_view(3)
	check(v3["practising"] and v3["step"] == 1 and v3["steps"] == 2 and v3["match"] == null, "03 practising: step 1/2, match '—'")
	m.face_tap({"do": "teach_practice_done"}, 3200)
	check(String(m.chat_line(3200)["text"]).contains("not yet: no live match"), "03: Done before it passed says the backend's why")


func _test_honeycomb_model() -> void:
	var m = ScreenModel.new()
	var tk: Dictionary = Fakes.nothing()
	tk["skills"] = [{"name": "Blocked", "senses": ["sound"], "available": true}]
	tk["grants"] = {"sound": false}
	tk["peers"] = [{"id": "near", "name": "Nearby", "linked": true, "skills": ["Offered"]}]
	m.update(tk, 1000)
	_at(m, 3)
	var v: Dictionary = m.face_view(3)
	check(v.cells.size() == 2 and v.cells[0].mode == "dim" and v.cells[0].allow,
		"03: denied microphone is absent with Allow all")
	check(v.cells[1].mode == "outline" and v.cells[1].offer and not v.cells[1].has("senses"),
		"03: peer names stay separate; no invented offer senses")
	m.face_tap({"do": "skill", "row": v.cells[0]}, 1100)
	check(String(m.chat_line(1100).text).contains("sound is not allowed") and m.get_meta("teach_pick", "") == "",
		"03: blocked tap says why and does not move selection")
	var fb := Fakes.FakeBackend.new()
	m.ring = fb
	m.face_tap({"do": "skill", "row": v.cells[1]}, 1200)
	check(fb.calls[-1] == ["skill_request", {"peer": "near", "name": "Offered"}], "03: offer asks through exchange")
	m.face_tap({"do": "teach_centre"}, 1300)
	check(fb.calls[-1][0] == "skill_confirm", "03: centre confirms through exchange, never fabricates a saved skill")
	tk.peers[0].linked = false
	tk.skills[0].senses = ["sight"]
	m.update(tk, 1400)
	v = m.face_view(3)
	check(v.cells[1].mode == "dim" and v.cells[0].allow, "03: unlinked offer dims; missing camera grant also offers Allow all")
	check(ScreenModel.Teach.skill_word("Demo skill 1") == "Demo", "skillWord: first word, eight characters")
	var inputs: Array = [-0.2, 0.0, 0.4, 0.7, 1.0, 1.4, NAN]
	var expected: Array = [0, 0, 40, 70, 100, 100, 0]
	for i in range(inputs.size()):
		check(ScreenModel.Teach.match_fill(inputs[i]) == expected[i], "matchFill %s -> %d" % [inputs[i], expected[i]])
	var steps: Array = [1, 2, 6, 7, 8]
	var edges: Array = [0, 1, 5, 0, 1]
	var done: Array = [0, 1, 6, 7, 8]
	var lit: Array = [0, 1, 6, 1, 2]
	for i in range(steps.size()):
		check(ScreenModel.Teach.edge_for_step(steps[i]) == edges[i]
			and ScreenModel.Teach.edge_for_step(steps[i] + 6) == edges[i]
			and ScreenModel.Teach.lit_edge_count(done[i]) == lit[i], "six-edge circuit %d" % steps[i])


func _test_auto_match() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	var tk: Dictionary = fb.tick_fields(0.7)
	tk.teach = {"skill": "wave", "step": 2, "steps": 8, "match": 0.72, "held_s": 1.99}
	m.update(tk, 2000)
	m.face_view(3)
	check(fb.calls.is_empty(), "03: below two seconds never completes a step")
	tk.teach.held_s = 2.0
	m.update(tk, 2100)
	var v: Dictionary = m.face_view(3)
	m.face_view(3)
	check(fb.calls == [["teach_practice_done", {}]] and v.glow and v.lit_edges == 1 and v.match == 0.72,
		"03: matcher held result advances automatically once, 72 percent fill, glow, one edge")
	_at(m, 5)
	tk.teach.step = 3
	m.update(tk, 2200)
	check(m.state == 5 and fb.calls == [["teach_practice_done", {}], ["teach_practice_done", {}]], "03: next step advances on a tick while another face is shown")
	tk.teach.match = NAN
	m.update(tk, 2300)
	check(m.face_view(3).match == null and fb.calls.size() == 2, "03: invalid match remains absent and never advances")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
