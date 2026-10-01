extends SceneTree

## Headless checks for scripts/core/qwen: the prompt, the answer, the cooldown,
## and the 64 fallback lines.

const HexyStoreScript = preload("res://scripts/logic/journal/store.gd")
## PORT (s2 voice). TEST EDITS, no assertion changed:
##   - _build() stands the MockLlm test double in (tests/voice/support/
##     mock_llm.gd): the product Mnn keeps no mock, and _test_ask/_test_cooldown
##     read the mock's echo.
##   - the three HexyConfig setup lines (instance, autosave off,
##     qwen.one_line_only = false) become the same setting on a handed-in
##     test config (tests/voice/support/qwen_config.gd -> Qwen.config):
##     HexyConfig (scripts/core/config.gd) is not ported.
##   - (s2 learning) the one check `Needs.DOOR_ORDER matches Cards.DOORS` is
##     back: Needs is ported (scripts/logic/brain/needs.gd).
const MockLlmScript := preload("res://tests/voice/support/mock_llm.gd")
const QwenConfigScript := preload("res://tests/voice/support/qwen_config.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CORE QWEN (ground + ask + thought + judgements) ---")
	# THESE ARE PLUMBING CHECKS, and the mock's "answer" is the ECHOED PROMPT --
	# many sentences long, with the judgement and the two sentences parted by
	# " | ". `qwen.one_line_only` is on by default and would cut that echo at its
	# first full stop, so it is turned off here: what is under test below is that
	# the whole prompt reaches the store, not how a real answer is trimmed for
	# the glass. The trimming has its own checks in tests/test_config.gd.
	var cfg = QwenConfigScript.new()
	cfg.set_value("qwen.one_line_only", false)
	Qwen.config = cfg
	_test_judgements()
	_test_ground()
	_test_organism_line()
	_test_prompt_now_state()
	_test_receipts()
	_test_card_repair()
	await _test_ask()
	await _test_cooldown()
	if failures == 0:
		print("--- ALL CORE QWEN TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- CORE QWEN TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_judgements() -> void:
	check(Judgements.count() == 64, "64 judgements")
	var all_ok: bool = true
	for i in range(64):
		var line: String = Judgements.LINES[i]
		if line.strip_edges() == "":
			all_ok = false
		for c in line:
			if c.unicode_at(0) > 126 or c.unicode_at(0) < 32:
				all_ok = false
	check(all_ok, "every judgement is non-empty printable ASCII")
	check(Judgements.for_number(1).begins_with("Creative."), "figure 1 is the Creative")
	check(Judgements.for_bits(0) == Judgements.for_number(2), "bits 0 is the Receptive")


func _build() -> Array:
	var store: HexyStore = HexyStoreScript.new()
	var mnn: Mnn = Mnn.new()
	mnn.use_stand_in(MockLlmScript.new())
	var qwen: Qwen = Qwen.new()
	root.add_child(store)
	root.add_child(mnn)
	root.add_child(qwen)
	store.set_head({"bits": 63, "moving": 1})
	store.set_hexagram({"bits": 42, "moving": 2})
	store.set_machine({"trigram": 7, "score": 0.8, "sentence": "the room is still"})
	store.set_human({"trigram": 0, "score": 0.4, "sentence": "the breath is slow"})
	qwen.bind(store, mnn)
	return [store, mnn, qwen]


func _test_ground() -> void:
	var parts: Array = _build()
	var store: HexyStore = parts[0]
	var qwen: Qwen = parts[2]
	var flip: Dictionary = {"line": 2, "to_yang": true,
		"reason": "the breath line opened", "when": 5}
	var text: String = qwen.ground(
		IChing.describe(63, 1), IChing.describe(42, 2),
		"the room is still", "the breath is slow", flip)
	check(text.contains("head figure 1"), "ground names the HEAD figure")
	check(text.contains("body figure"), "ground names the BODY figure")
	check(text.contains(IChing.name_of(63)), "ground names the head by name")
	check(text.contains(IChing.name_of(42)), "ground names the body by name")
	check(text.contains(IChing.pinyin(63)), "ground carries the head pinyin")
	check(text.contains("the room is still"), "ground echoes the machine sentence")
	check(text.contains("the breath is slow"), "ground echoes the human sentence")
	check(text.contains("the breath line opened"), "ground carries the flip reason")
	# 700 before N-cards; the bounded card menu + one hex-matched example ride
	# in ground() now (docs/HEXY.md Cards), budget raised once, not per feature.
	check(text.length() < 1000, "ground stays under 1000 chars, got %d" % text.length())
	var ascii_ok: bool = true
	for c in text:
		if c.unicode_at(0) > 126 or c.unicode_at(0) < 32:
			ascii_ok = false
	check(ascii_ok, "ground is plain ASCII when the flip reason is")

	# No line has turned yet: the prompt says so rather than inventing one.
	var blank: String = qwen.ground(
		IChing.describe(63, 1), IChing.describe(42, 2), "m", "h", {})
	check(blank.contains("no line has turned yet"), "an empty flip says so plainly")

	# A flip with no reason is still named by its habit.
	var bare: String = qwen.ground(
		IChing.describe(63, 1), IChing.describe(42, 2), "m", "h",
		{"line": 4, "to_yang": false, "reason": "", "when": 9})
	check(bare.contains("line 5 (Focus)"), "a reasonless flip is named by its habit")

	# prompt_now reads BOTH figures out of the store.
	store.set_last_flip({"line": 0, "to_yang": true, "reason": "body line lit", "when": 7})
	var now_text: String = qwen.prompt_now("what is this moment?")
	check(now_text.contains(IChing.name_of(63)) and now_text.contains(IChing.name_of(42)),
		"prompt_now carries the head and the body")
	check(now_text.contains("body line lit"), "prompt_now carries the last flip")

	# N15 step 2: the doors and needs lines ride after knows, at their widest
	# (all eleven doors in the compact "eye+ ear-" form of the HEXY.md Cards
	# bullet, three needs). Measured 2026-09-23: the bare ground above is 932,
	# so the 1000 bound cannot hold both lines (needs alone is 51 chars); the
	# bound that governs the whole live prompt is the system-part one below
	# (< 1200, tests/_test_prompt_now_state), and that is what is held here,
	# with the state and knows lines in too.
	var doors: String = "[doors: eye+ ear- mouth- place+ lens- tarsi+ antenna- pulse- shutter- speaker- wire-]"
	var needs: String = "[needs: motion fading · dawn unknown · nobody near]"
	var knows: String = "[knows: wave 6/1]"
	var full: String = qwen.ground(
		IChing.describe(63, 1), IChing.describe(42, 2),
		"the room is still", "the breath is slow", flip,
		"[state DA .82 OA .45 rest .14 | heading Thunder | phase dawn | startle 0]",
		"", knows, needs, doors)
	print("ground with state+knows+doors+needs = %d chars (bare %d, doors %d, needs %d)" % [
		full.length(), text.length(), doors.length(), needs.length()])
	check(full.length() < 1200, "ground with state+knows+doors+needs stays under 1200 chars, got %d" % full.length())
	var i_knows: int = full.find(knows)
	var i_doors: int = full.find(doors)
	var i_needs: int = full.find(needs)
	check(i_knows >= 0 and i_doors > i_knows and i_needs > i_doors,
		"knows, then doors, then needs, in that order")
	check(full.find("examples: ") > i_needs, "the needs line precedes the example")
	check(full.contains("motion_fading") == false and full.contains("it is fading"),
		"a needs-tagged fewshot is picked for motion fading, its tag stripped")
	var plain: String = qwen.ground(
		IChing.describe(63, 1), IChing.describe(42, 2), "m", "h", flip)
	check(not plain.contains("[doors") and not plain.contains("[needs"),
		"empty doors/needs lines are omitted entirely")
	check(CardPrompt.needs_from_line(needs) == ["motion_fading", "dawn_unknown", "nobody_near"],
		"needs_from_line parses three need names")
	check(CardPrompt.needs_from_line("") == [], "needs_from_line of '' is []")
	check(CardPrompt.needs_from_line("[needs: ear closed]") == ["door_closed:ear"],
		"'ear closed' maps back to the door_closed:ear tag")
	check(CardPrompt.is_speech_line("6:15 the light dims."), "clock time 6:15 is speech")
	check(CardPrompt.is_speech_line("noon: the shadow is short."), "'noon: prose' is speech")
	check(CardPrompt.is_speech_line("12:00 noon, still."), "12:00 is speech")
	check(not CardPrompt.is_speech_line("text: the light dims."), "'text:' header is scaffolding")
	check(not CardPrompt.is_speech_line("answer: \"hi\""), "'answer:' header is scaffolding")
	check(not CardPrompt.is_speech_line("mood: 0.4"), "'key: number' is scaffolding")
	check(not CardPrompt.is_speech_line("{\"text\": 1}"), "json braces are scaffolding")
	check(CardPrompt.is_speech_line("note: the air is still."), "'note:' prose is speech")
	check(CardPrompt.is_speech_line("line two moves."), "'line ...' prose is speech")
	check(CardPrompt.speech_of("6:15 the light dims. more.") == "6:15 the light dims.",
		"speech_of keeps a clock-time sentence")
	check(Array(Needs.DOOR_ORDER) == Cards.DOORS, "Needs.DOOR_ORDER matches Cards.DOORS")

	check(qwen.label(63) == IChing.name_of(63), "cached label matches KingWen")
	check(qwen.label(63) == IChing.name_of(63), "cached label is stable on the second call")
	store.queue_free()
	parts[1].queue_free()
	qwen.queue_free()


func _test_ask() -> void:
	var parts: Array = _build()
	var store: HexyStore = parts[0]
	var qwen: Qwen = parts[2]
	var seen: Array[String] = ([] as Array[String])
	store.answer_changed.connect(func(a: String) -> void: seen.append(a))
	qwen.ask("What is this moment?")
	var text: String = await qwen.answer_ready
	check(text.length() > 0, "ask returns text through the mock")
	check(store.answer == text, "store.answer holds the answer")
	check(seen.size() == 1, "answer_changed fired once")
	# A stream is not a heap of words: the spaces have to survive the wire.
	check(text.contains(" "), "the answer has spaces between its words")
	check(not text.contains("  "), "no word was glued twice")
	check(text.contains(" | "), "judgement, machine and human are parted by ' | '")
	check(text.contains("the room is still"), "the machine sentence came back whole")
	check(text.contains("the breath is slow"), "the human sentence came back whole")
	store.queue_free()
	parts[1].queue_free()
	qwen.queue_free()


## A minimal stand-in for Character: only get_fly_state, duck typed like the
## real one. Returns a different dict on each call so the two prompts it
## feeds can be told apart.
class StubCharacter:
	extends RefCounted
	var calls: int = 0

	func get_fly_state() -> Dictionary:
		calls += 1
		if calls == 1:
			return {"dopamine": 0.82, "octopamine": 0.45, "gaba": 0.14,
				"dominant_trigram": "Thunder", "phase": "dawn", "startle": 0.0}
		return {"dopamine": 0.10, "octopamine": 0.20, "gaba": 0.30,
			"dominant_trigram": "Water", "phase": "dusk", "startle": 0.9}


func _test_organism_line() -> void:
	var fs: Dictionary = {"dopamine": 0.82, "octopamine": 0.45, "gaba": 0.14,
		"dominant_trigram": "Thunder", "phase": "dawn", "startle": 0.0}
	var line: String = Qwen.organism_line(fs)
	check(line == "[state DA .82 OA .45 rest .14 | heading Thunder | phase dawn | startle 0]",
		"organism_line matches the fixture exactly, got: %s" % line)
	var with_posture: String = Qwen.organism_line(fs, "flex")
	check(with_posture.ends_with("| posture flex]"),
		"organism_line appends posture only when given")


func _test_prompt_now_state() -> void:
	var parts: Array = _build()
	var store: HexyStore = parts[0]
	var qwen: Qwen = parts[2]
	var stub := StubCharacter.new()
	store.character = stub
	var first: String = qwen.prompt_now("what is this moment?")
	var second: String = qwen.prompt_now("what is this moment?")
	check(first.contains("[state") and second.contains("[state"),
		"prompt_now carries a live state line when get_fly_state exists")
	check(first != second, "two different fly states make two different prompts")
	var system_part: String = first.split("; question:")[0]
	check(system_part.length() < 1200,
		"system part stays under 1200 chars, got %d" % system_part.length())
	check(not first.to_lower().contains("connectome"),
		"the prompt never lectures the model about the connectome")
	store.queue_free()
	parts[1].queue_free()
	qwen.queue_free()


func _test_cooldown() -> void:
	var parts: Array = _build()
	var store: HexyStore = parts[0]
	var qwen: Qwen = parts[2]
	var answers: Array[String] = ([] as Array[String])
	qwen.answer_ready.connect(func(t: String) -> void: answers.append(t))
	var before: int = qwen.thoughts_fired()
	# The head is walked with the body here only so the mock, which reads the
	# FIRST figure in the prompt, is answering about the figure that changed.
	store.set_head({"bits": 5, "moving": 2})
	store.set_hexagram({"bits": 5, "moving": 2})
	store.set_head({"bits": 9, "moving": 4})
	store.set_hexagram({"bits": 9, "moving": 4})
	check(qwen.thoughts_fired() - before == 1, "two changes inside 3 s make one thought at once")
	# The cooldown thins the stream; it must not swallow the end of it.
	await create_timer(3.5).timeout
	check(qwen.thoughts_fired() - before == 2,
		"the held-back change is spoken for once the cooldown passes (got %d)"
			% (qwen.thoughts_fired() - before))
	# The first answer became obsolete while the second figure was pending, so
	# it must not be published with the newer figure's context.
	check(answers.size() == 1, "only the latest figure publishes an answer (got %d)" % answers.size())
	check(not answers.is_empty()
		and answers[answers.size() - 1].begins_with(Judgements.for_bits(9)),
		"the trailing answer is about the LAST figure, not the first")
	store.queue_free()
	parts[1].queue_free()
	qwen.queue_free()


func _test_receipts() -> void:
	var rs: Array = [
		{"type": "door", "chip": "open door", "state": "accepted"},
		{"type": "door", "chip": "install", "state": "rejected", "reason": "no_installer"},
	]
	var line: String = Qwen.receipts_line(rs)
	check(line == "[did: door/open=ok · door/install=rejected no_installer]", "receipts_line compact: " + line)
	check(line.length() <= 60, "receipts_line <= 60 chars")
	check(Qwen.receipts_line([]) == "", "no receipts -> no line")
	var parts: Array = _build()
	var qwen: Qwen = parts[2]
	qwen.note_receipt({"type": "peer", "chip": "share clock", "state": "accepted"})
	for r in rs:
		qwen.note_receipt(r)
	var p: String = qwen.prompt_now("q")
	check(p.contains("door/install=rejected no_installer") and not p.contains("peer/share"),
		"prompt carries only the last two receipts")
	check(p.contains("no installer here"), "a rejection picks the honest-rejection fewshot")
	var flip: Dictionary = {"line": 2, "to_yang": true, "reason": "the breath line opened", "when": 5}
	var full: String = qwen.ground(IChing.describe(63, 1), IChing.describe(42, 2),
		"the room is still", "the breath is slow", flip,
		"[state DA .82 OA .45 rest .14 | heading Thunder | phase dawn | startle 0]", "",
		"[knows: wave 6/1]", "[needs: motion fading · dawn unknown · nobody near]",
		"[doors: eye+ ear- mouth- place+ lens- tarsi+ antenna- pulse- shutter- speaker- wire-]", line)
	# Widest case: 1190 + the <=60-char [did:] line; the rejection fewshot swaps in for the needs one.
	check(full.length() < 1260, "ground with receipts stays under 1260, got %d" % full.length())
	for n in parts:
		n.queue_free()


func _test_card_repair() -> void:
	# D3: missing line_ref/hex/chips filled from context.
	var c: Dictionary = CardPrompt.reply_to_card('{"type":"line","sentence":"the foot settles."}', 7, 1)
	check(c.get("line_ref") == 1 and c.get("hex") == 7 and c.get("chips") == [], "missing refs filled from context")
	c = Cards.from_json('{"type":"door","sentence":"open it?","chips":null,"line_ref":2,"hex":null}', {"hex": 5})
	check(c.get("chips") == ["open door", "install"] and c.get("hex") == 5, "null chips/hex -> type defaults + ctx")
	c = Cards.from_json('{"type":"peer","sentence":"one is near."}')
	check(c.get("line_ref", 0) == null and c.get("hex", 0) == null and c.size() == 5, "peer omitting refs -> nulls, five fields")
	# D4: balanced scan, first valid block wins.
	c = Cards.from_json('bad {"type":"nope"} then {"type":"startle","sentence":"a jolt!","chips":[],"line_ref":null,"hex":null} end {x}')
	check(c.get("type") == "startle", "first VALID block wins over an earlier invalid one")
	c = Cards.from_json('```
not json
```
```json
{"type":"startle","sentence":"hm.","chips":[],"line_ref":null,"hex":null}
```')
	check(c.get("sentence") == "hm.", "second fence is scanned too")
	c = Cards.from_json('{"type":"startle","sentence":"a {brace} inside.","chips":[],"line_ref":null,"hex":null}')
	check(c.get("sentence") == "a {brace} inside.", "braces inside strings ignored")
	c = Cards.from_json('{"type":"startle","sentence":"cut off mid', {})
	check(c.get("sentence") == "cut off mid", "unterminated JSON closed and accepted")
	c = Cards.from_json('{"type":"startle","sentence":"one. two! three?","chips":[],"line_ref":null,"hex":null}')
	check(c.get("sentence") == "one.", "sentence trimmed to the first")
	c = Cards.from_json('{"type":"startle","sentence":"%s","chips":[],"line_ref":null,"hex":null}' % "a".repeat(200))
	check(String(c.get("sentence", "")).length() == 120, "sentence cut to 120 chars")
	c = Cards.from_json("no card here")
	check(c.is_empty() and Cards.last_reject == "no_json", "rejection reason logged")
	check(not Qwen.SYSTEM_LINE.contains("two"), "SYSTEM_LINE asks for one sentence")
