extends SceneTree
## OWN TEST (cr2, build-order B12b): Hexy acts from the chat.
##   - the reply road (CardPrompt): an act named in the possible set is kept,
##     one outside the set or none is dropped; the act part never reaches the
##     words; reply_to_card carries the act; the prompt's acts part;
##   - with a model (a stand-in node handed to mnn.use_stand_in, never the
##     app): a typed line is asked with the acts possible now; an answer
##     naming one in the set draws that chip on the answer's own bubble, and
##     the chip calls the act; out of the set, or none: no chip on it;
##   - without a model: the hexagram speech proposes the lowest line's act
##     (D30), drawn on the screen and tapped through act();
##   - the acts cast and leave are chips only when their conditions hold.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const CardPromptScript = preload("res://scripts/logic/voice/card_prompt.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const RECEIPTS: String = "user://test_ra_receipts.json"
const GIB: int = 1073741824


class StandIn extends Node:
	signal token(t: String)
	signal done(text: String)
	var prompts: Array[String] = []

	func start(prompt: String, _max_tokens: int = 80) -> void:
		prompts.append(prompt)

	func cancel() -> void:
		pass

	func answer(text: String) -> void:
		if text != "":
			token.emit(text)
		done.emit(text)


var failed: bool = false
var _iso: Array = []


func _initialize() -> void:
	_iso = Isolate.paths("ra")
	ScreenModel.GREETED_PATH = "user://test_ra_greeted.json"
	_run.call_deferred()


func _run() -> void:
	_road()
	await _with_model()
	await _without_model()
	_conditions()
	for f in [RECEIPTS, RECEIPTS + ".bak", ScreenModel.GREETED_PATH]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	Isolate.clean(_iso)
	quit(1 if failed else 0)


func _road() -> void:
	var possible: Array = ["map_close", "teach_practice_start:wave", "download:voice"]
	check(CardPromptScript.reply_act("Rest a while. act: map_close", possible) == "map_close", "an act in the set is kept")
	check(CardPromptScript.reply_act("Rest a while.\nact: map_close.", possible) == "map_close", "on its own line, with a stop")
	check(CardPromptScript.reply_act("Practise. act: teach_practice_start", possible) == "teach_practice_start:wave", "the act part of one key names it")
	check(CardPromptScript.reply_act("Go. act: cast", possible) == "", "an act out of the set is dropped")
	check(CardPromptScript.reply_act("Go. act: none", possible) == "", "none is none")
	check(CardPromptScript.reply_act("Go on.", possible) == "", "no act part: none")
	check(CardPromptScript.reply_act("Go. act: map_close", []) == "", "nothing possible: none")
	check(CardPromptScript.reply_act("My contact: map_close", possible) == "", "a word ending in act is not the act part")
	check(CardPromptScript.strip_act("Rest a while. act: map_close") == "Rest a while.", "the words lose the act part")
	check(CardPromptScript.strip_act("Let's act: now and rest.") == "Let's act: now and rest.", "(fix) a mid-sentence act: keeps the sentence whole")
	check(CardPromptScript.strip_act("Let's act: now") == "Let's act: now" and CardPromptScript.reply_act("Let's act: map_close", possible) == "", "(fix) Let's act: now names no act in the set")
	check(CardPromptScript.reply_act("Let's act: now. act: map_close", possible) == "map_close" and CardPromptScript.strip_act("Let's act: now. act: map_close") == "Let's act: now.", "(fix) only the last act: counts")
	var line: String = CardPromptScript.acts_line(possible)
	check(line.contains("map_close") and not line.contains("[") and not line.contains("{"), "the prompt's acts part names the set, no bracket")
	check(CardPromptScript.acts_line([]) == "", "no act possible: no acts part")
	var card: Dictionary = CardPromptScript.reply_to_card("Rest a while. act: map_close", 7, 1, possible)
	check(String(card.get("act", "")) == "map_close" and String(card.get("sentence", "")) == "Rest a while.", "reply_to_card carries the act: %s" % str(card))
	card = CardPromptScript.reply_to_card("Rest a while. act: cast", 7, 1, possible)
	check(not card.has("act"), "reply_to_card drops an act out of the set")
	check(CardPromptScript.line_act("reward", possible) == "teach_practice_start:wave", "reward's act: learn the skill")
	check(CardPromptScript.line_act("calm", possible) == "", "calm: no tap does it")


func _bubble(m, now: int, text: String) -> Dictionary:
	var found: Dictionary = {}
	for b in m.chat_view(now).bubbles:
		if String(b.text) == text:
			found = b
	return found


func _with_model() -> void:
	ActionsScript.voice_ram = func() -> int: return 8 * GIB
	ActionsScript.voice_disk = func(_t: String) -> Dictionary: return {"state": "full"}
	ActionsScript.voice_loader = func(_t: String) -> bool: return true
	# (ix1) Not the first launch: since bd1 a fresh install's greeting asks the
	# birth, and typed lines answer it, not the model. Greeted already here.
	var g: FileAccess = FileAccess.open(ScreenModel.GREETED_PATH, FileAccess.WRITE)
	g.store_string("{\"greeted\": true}")
	g.close()
	var ring = Ring.new(RECEIPTS)
	var stand := StandIn.new()
	ring.mnn.use_stand_in(stand)
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask at open has its own test (test_connect_compat)
	m.ring = ring
	# (gd6 connect) Connect offers only its links' chips; the acts of the other faces are offered off Connect
	m.go(3, 0)
	m.turn_until_ms = 0
	var t0: int = 70_000_000
	var out: Dictionary = ring.tick(t0)
	m.update(out, t0)
	stand.answer("A thought.")  # the first beat's thought
	out = ring.tick(t0 + 10)
	m.update(out, t0 + 10)
	m.chat_view(t0 + 10)
	var keys: Array = m.chips_now().map(func(c): return String(c.key))
	check(keys.has("map_close"), "a tick held: leave is possible (%s)" % str(keys))
	# In the set.
	m.send("what now", t0 + 20)
	var p: String = stand.prompts.back()
	check(p.contains("acts now: ") and p.contains("map_close") and p.ends_with("question: what now"), "a typed line is asked with the acts possible now")
	stand.answer("Rest a while. act: map_close")
	out = ring.tick(t0 + 30)
	m.update(out, t0 + 30)
	var b: Dictionary = _bubble(m, t0 + 30, "Rest a while.")
	check(not b.is_empty(), "the answer is said without its act part")
	var chips: Array = (b.get("chips", []) as Array).filter(func(c): return String(c.label) == "leave" and c.live)
	check(chips.size() == 1, "the proposed act is a chip on the answer's bubble (%s)" % str(b))
	# (fix) A thought finishing after the answer, before the next tick, keeps the chip.
	var q = ring.qwen
	q._busy = false
	q.ask(Qwen.THOUGHT_QUESTION, true)
	stand.answer("A quiet thought.")
	check(q.proposed_act("Rest a while.") == "map_close", "(fix) a thought finishing after an answer keeps its proposal")
	check(m.chat_view(t0 + 30).bubbles.all(func(x): return not String(x.text).contains("act:")), "no act part in any bubble")
	if FileAccess.file_exists(ActionsScript.leave_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ActionsScript.leave_path))
	if chips.size() == 1:
		m.chip_pressed(String(chips[0].id), t0 + 40)
	check(FileAccess.file_exists(ActionsScript.leave_path), "the chip calls the act (leave saved)")
	# Out of the set, and none: no chip on the answer.
	for reply in ["Look around. act: cast", "Be still. act: none", "Wait here."]:
		m.send("and now", t0 + 50)
		stand.answer(reply)
		out = ring.tick(t0 + 60)
		m.update(out, t0 + 60)
		var said: String = reply.split(" act:")[0]
		b = _bubble(m, t0 + 60, said)
		check(not b.is_empty() and (b.get("chips", []) as Array).is_empty(), "%s: said, no chip on it (%s)" % [reply, str(b)])
	await process_frame
	ring.close()
	ActionsScript.voice_ram = Callable()
	ActionsScript.voice_disk = Callable()
	ActionsScript.voice_loader = Callable()


func _without_model() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask at open has its own test (test_connect_compat)
	var backend = Fakes.FakeBackend.new()
	m.ring = backend
	# (gd6 connect) Connect offers only its links' chips, and on 03 / 04 the face's own guide holds the acts: Share offers them
	m.go(6, 0)
	m.turn_until_ms = 0
	var s = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(412, 840)
	s.bind(m)
	m.defer_save = false
	await process_frame
	var tk: Dictionary = Fakes.nothing()
	tk.merge(backend.tick_fields(0.2), true)
	tk["receipts_count"] = 3
	tk["chat"] = {"answering": false, "model": {"state": "absent", "tier": null, "why": "no pack"}, "said": []}
	tk["ask"] = {"line": 1, "key": "reward", "act": "practise a skill, or learn a new one", "can_sense": true, "text": "reward is lowest"}
	m.update(tk, 1000)
	m.say("Earlier.", 1000)
	m.open_chat(1000)
	m.chat_view(1000)  # the offers anchor on the earlier line
	tk["chat"] = {"answering": false, "model": {"state": "absent", "tier": null, "why": "no pack"}, "said": [{"n": 1, "kind": "answer", "text": "Figure three."}]}
	m.update(tk, 2000)
	s.refresh(2000)
	var b: Dictionary = _bubble(m, 2000, "Figure three.")
	var labels: Array = (b.get("chips", []) as Array).map(func(c): return String(c.label))
	check(labels.size() == 1 and String(labels[0]).begins_with("teach "), "no model: the speech proposes the lowest line's act (%s)" % str(labels))
	var hit: Array = s.chat.room.chips().filter(func(c): return String(c.label).begins_with("teach "))
	check(not hit.is_empty(), "the proposed chip is drawn")
	if not hit.is_empty():
		var at: Vector2 = hit.back().rect.get_center()
		for down in [true, false]:
			var e := InputEventMouseButton.new()
			e.button_index = MOUSE_BUTTON_LEFT
			e.position = at
			e.pressed = down
			s.chat.room._gui_input(e)
	check(backend.calls.any(func(c): return c[0] == "teach_practice_start"), "the drawn chip calls teach_practice_start through act(): %s" % str(backend.calls))
	# A line no tap serves: nothing proposed on the speech.
	tk["ask"] = {"line": 4, "key": "calm", "act": "rest", "can_sense": true, "text": "calm is lowest"}
	tk["chat"] = {"answering": false, "model": {"state": "absent", "tier": null, "why": "no pack"}, "said": [{"n": 2, "kind": "answer", "text": "Figure four."}]}
	m.update(tk, 3000)
	b = _bubble(m, 3000, "Figure four.")
	check(not b.is_empty() and (b.get("chips", []) as Array).is_empty(), "calm lowest: no chip on the speech (%s)" % str(b))
	s.free()


func _conditions() -> void:
	var m = ScreenModel.new()
	m.set_meta("connect_birth_asked", true)  # (gd6) the birth ask at open has its own test (test_connect_compat)
	m.ring = Fakes.FakeBackend.new()
	var tk: Dictionary = Fakes.nothing()
	m.update(tk, 1000)
	var keys: Array = m.chips_now().map(func(c): return String(c.key))
	check(not keys.has("cast"), "no figure, no motion: no cast")
	tk["X"] = 21
	m.update(tk, 1100)
	check(not m.chips_now().any(func(c): return String(c.key) == "cast"), "a figure, no motion: no cast")
	tk["time_ms"] = 1200
	tk["human_signals"] = [null, null, {"value": 0.3, "source": "imu", "at_ms": 1200 - 5000}, null, null, null]
	m.update(tk, 1200)
	check(not m.chips_now().any(func(c): return String(c.key) == "cast"), "(fix) a 5 s old body signal: no cast")
	tk["human_signals"] = [null, null, {"value": 0.3, "source": "imu", "at_ms": 1200 - 400}, null, null, null]
	m.update(tk, 1200)
	check(m.chips_now().any(func(c): return String(c.key) == "cast" and String(c.act) == "cast"), "a figure and motion: cast")
	# (bg1) The ring's cast_noise (the act's own rows) decides when it is held.
	tk["cast_noise"] = false
	m.update(tk, 1200)
	check(not m.chips_now().any(func(c): return String(c.key) == "cast"), "(bg1) a fresh body line but no motion row for the cast: no cast chip")
	tk["cast_noise"] = true
	m.update(tk, 1200)
	check(m.chips_now().any(func(c): return String(c.key) == "cast"), "(bg1) the cast's rows there: cast chip")
	# (bg1) A cast chip tapped after its rows went: one line, never nothing.
	m._offers = [{"key": "cast", "anchor": "offer", "label": "cast", "gone": true}]
	var fb: Object = m.ring
	fb.refuse["cast"] = "no motion noise: the motion sensor gave no row in the last second"
	tk["cast_noise"] = false
	m.update(tk, 1250)
	m._last_said = ""
	m.chip_pressed("act|cast", 1260)
	check(String(m._last_said).contains("no motion"), "(bg1) a dim cast chip tapped answers with the act's one line (%s)" % m._last_said)
	tk.erase("cast_noise")
	var no_tick: Dictionary = tk.duplicate()
	no_tick.erase("time_ms")
	m.update(no_tick, 1300)
	check(not m.chips_now().any(func(c): return String(c.key) == "map_close"), "no tick held: no leave")
	tk["time_ms"] = 1400
	m.update(tk, 1400)
	check(m.chips_now().any(func(c): return String(c.key) == "map_close"), "a tick held: leave")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
