extends SceneTree
## OWN TEST (ch1, build-order B12a; ch2 the bubbles): the chat answers as Hexy, through the
## ring and the screen model. No model runs here: a stand-in node (this file,
## never the app) is handed to mnn.use_stand_in, as tests/voice/ do; the
## memory, the disk and the load go through actions.gd's voice seams.
##   - the gate's pick, full on disk at the first tick, is loaded once; a
##     failed load, no pick, an absent pack, a filling pack, a pack not yet
##     loaded: a state with its reason, Hexy's hexagram speech, no ask;
##   - `fetched` loads the pick;
##   - a typed line is asked once with the grounding; the answer is one drop
##     by Hexy, clipped; chat.answering rises and falls;
##   - a second line while answering is refused and kept; a cancel ends it
##     with no drop;
##   - a JSON, a fenced JSON and an empty answer: the hexagram speech;
##   - a thought at the first tick (ThoughtDrive), never over an answer, and
##     the stream's hour gate holds the second one.

const Ring = preload("res://scripts/integration/ring.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
const RECEIPTS: String = "user://test_cv_receipts.json"
const GIB: int = 1073741824


class StandIn extends Node:
	signal token(t: String)
	signal done(text: String)
	var prompts: Array[String] = []
	var running: bool = false

	func start(prompt: String, _max_tokens: int = 80) -> void:
		prompts.append(prompt)
		running = true

	func cancel() -> void:
		running = false

	func answer(text: String) -> void:
		running = false
		if text != "":
			token.emit(text)
		done.emit(text)


class FakeFetch extends Node:
	signal fetched(tier: String, ok: bool, reason: String)
	var tier: String = ""
	var filling: bool = true

	func status() -> Dictionary:
		return {"state": ModelFetch.STATE_FILLING if filling else ModelFetch.STATE_FULL, "tier": tier, "had": 1, "total": 2}

	func is_busy() -> bool:
		return filling

	func cancel() -> void:
		filling = false


var failed: bool = false
var _iso: Array = []
var _loads: Array = []
var _disk: String = "full"
var _load_ok: bool = true
var _ram: int = 8 * GIB
var _greeted_path: String = ""


func _initialize() -> void:
	_iso = Isolate.paths("cv")
	_greeted_path = ScreenModel.GREETED_PATH
	ScreenModel.GREETED_PATH = "user://test_cv_greeted.json"
	_iso.append(ScreenModel.GREETED_PATH)
	ActionsScript.voice_ram = func() -> int: return _ram
	ActionsScript.voice_disk = func(_t: String) -> Dictionary: return {"state": _disk}
	ActionsScript.voice_loader = func(t: String) -> bool:
		_loads.append(t)
		return _load_ok
	_run.call_deferred()


func _run() -> void:
	await _no_model()
	await _live()
	ActionsScript.voice_ram = Callable()
	ActionsScript.voice_disk = Callable()
	ActionsScript.voice_loader = Callable()
	for f in [RECEIPTS, RECEIPTS + ".bak"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	Isolate.clean(_iso)
	ScreenModel.GREETED_PATH = _greeted_path
	quit(1 if failed else 0)


func _build() -> Array:
	# Each case starts fresh; no greeting file left by another test controls routing.
	if FileAccess.file_exists(ScreenModel.GREETED_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ScreenModel.GREETED_PATH))
	var ring = Ring.new(RECEIPTS)
	var stand := StandIn.new()
	ring.mnn.use_stand_in(stand)
	Qwen.language = "pt"
	var m = ScreenModel.new()
	m.ring = ring
	return [ring, stand, m]


## A state with no model: speech on the screen, nothing asked.
func _speaks(ring, stand: StandIn, m, now: int, state: String, label: String) -> void:
	if m.birth_ask.active():
		m.chip_pressed(ScreenModel.BIRTH_LATER_CHIP, now - 1)
	m.close_chat(now - 1)
	var before: int = m.stream_view(now).size()
	m.send("are you there", now)
	var drops: Array = m.stream_view(now)
	var lines: Array = drops.filter(func(d): return String(d.kind) == "line")
	var last: Dictionary = lines.back() if not lines.is_empty() else {}
	check(stand.prompts.is_empty(), "%s: nothing is asked" % label)
	check(drops.size() >= before + 2 and String(last.get("kind", "")) == "line" and String(last.text) != ""
		and not String(last.text).contains("heard") and not String(last.text).contains("are you there"),
		"%s: Hexy's hexagram speech, one drop after the person's: %s" % [label, str(last.get("text"))])
	var md: Dictionary = (ring.tick(now + 10).chat as Dictionary).model
	check(String(md.state) == state and (state == "loaded") == (md.why == null), "%s: chat.model %s" % [label, str(md)])
	check(m.answering() == false, "%s: not answering" % label)


func _no_model() -> void:
	var t0: int = 50_000_000
	# Full but not loaded: before the first tick nothing is loaded yet.
	var b: Array = _build()
	_speaks(b[0], b[1], b[2], t0 - 100, "loaded", "full, not loaded yet")
	check(_loads.size() == 1, "the tick after it loads the pick once")
	b[0].close()
	# No pick (memory unknown): nothing is loaded.
	_loads.clear()
	_ram = -1
	b = _build()
	b[2].update(b[0].tick(t0), t0)
	_speaks(b[0], b[1], b[2], t0 + 100, "unpicked", "no pick")
	check(_loads.is_empty(), "no pick loads nothing")
	check(String(b[0].tick(t0 + 200).packs.voice).begins_with("unpicked"), "packs.voice says the state")
	b[0].close()
	# Absent on disk.
	_ram = 8 * GIB
	_disk = "absent"
	b = _build()
	b[2].update(b[0].tick(t0), t0)
	_speaks(b[0], b[1], b[2], t0 + 100, "absent", "absent")
	# Filling: the fetch is on the pick; then fetched loads it.
	var tier: String = String(ModelStore.pick_for_ram(_ram)["tier"])
	var ff := FakeFetch.new()
	ff.tier = tier
	b[0].pack_fetch.fetch = ff
	b[0].pack_fetch._pack = "voice"
	_speaks(b[0], b[1], b[2], t0 + 1000, "filling", "filling")
	check(_loads.is_empty(), "absent and filling load nothing")
	_disk = "full"
	ff.filling = false
	ff.fetched.emit(tier, true, "")
	check(_loads == [tier], "fetched loads the gate's pick: %s" % str(_loads))
	var out: Dictionary = b[0].tick(t0 + 2000)
	check(String(out.chat.model.state) == "loaded" and out.chat.model.why == null and String(out.chat.model.tier) == tier,
		"loaded, its tier: %s" % str(out.chat.model))
	b[2].update(out, t0 + 2000)
	var cell: Dictionary = OutModel._qwen_cell(b[2])
	check(String(cell.status) == "on" and String(cell.line).begins_with("Qwen: loaded"), "08's qwen cell reads loaded: %s" % str(cell))
	b[0].pack_fetch.fetch = null
	b[0].close()
	ff.free()
	# A failed load: a state with its reason.
	_loads.clear()
	_load_ok = false
	b = _build()
	b[2].update(b[0].tick(t0), t0)
	_speaks(b[0], b[1], b[2], t0 + 100, "failed", "failed load")
	check(_loads.size() == 1, "a failed load is tried once, not every tick")
	b[0].close()
	_load_ok = true
	_loads.clear()


func _live() -> void:
	var t0: int = 60_000_000
	var b: Array = _build()
	var ring = b[0]
	var stand: StandIn = b[1]
	var m = b[2]
	var out: Dictionary = ring.tick(t0)
	m.update(out, t0)
	check(_loads.size() == 1 and String(out.chat.model.state) == "loaded", "a full pack at start: the pick loaded once")
	# The thought at the first tick (the drive's first beat).
	check(stand.prompts.size() == 1 and stand.prompts[0].ends_with("question: " + Qwen.THOUGHT_QUESTION),
		"Hexy thinks by itself at the first beat")
	check(out.chat.answering == false, "a thought is not answering a typed line")
	# A fresh install asks birth first. Until 'later', input belongs to that
	# question, not Qwen; this used to make 'asked once' depend on the profile.
	preload("res://tests/support/first_wave.gd").wave(m)  # (b205 A4) first contact: the first wave asks the birth
	check(m.birth_ask.active(), "fresh profile (after the wave) asks birth before voice chat")
	m.send("not a date", t0 + 1)
	check(stand.prompts.size() == 1 and String(_last_line(m, t0 + 1).get("text", "")) == ScreenModel.BirthAsk.AGAIN_DATE,
		"birth input is kept out of Qwen")
	m.chip_pressed(ScreenModel.BIRTH_LATER_CHIP, t0 + 2)
	m.close_chat(t0 + 2)
	check(not m.birth_ask.active() and ScreenModel.greeted(), "later returns the field to voice chat and keeps the greeting")
	# A typed line while the thought runs: refused, kept.
	m.send("hello", t0 + 10)
	check(stand.prompts.size() == 1, "a typed line does not cut the thought (the original refuses it)")
	var drops: Array = m.stream_view(t0 + 10)
	check(drops.any(func(d): return String(d.kind) == "me" and String(d.text) == "hello"), "the person's line stays in the stream")
	stand.answer("The light is low today.")
	out = ring.tick(t0 + 20)
	m.update(out, t0 + 20)
	var readings: Array = m.stream_view(t0 + 20).filter(func(d): return String(d.kind) == "reading")
	check(readings.size() == 1 and String(readings[0].text) == "The light is low today.", "the thought is one reading drop")
	# A typed line, live: asked once with the grounding.
	m.send("how are you", t0 + 30)
	check(stand.prompts.size() == 2, "asked once")
	if stand.prompts.size() != 2:
		ring.close()
		return
	var p: String = stand.prompts[1]
	check(p.ends_with("question: how are you") and p.contains("[me: ") and p.contains("answer in pt"), "grounded, in the phone's language")
	if out.get("X") is int:
		check(p.contains("lines ") and p.contains("figure %d" % int(out.number_X)), "Hexy's six lines and figure")
	else:
		check(not p.contains("[me: lines"), "no figure held: no lines in the prompt")
	check(p.contains("person figure") == (out.get("number_H") != null), "the person's figure only when held")
	check(p.strip_edges() != "", "the prompt is not empty")
	check(not p.contains("name "), "no name kept: the prompt names none")
	out = ring.tick(t0 + 40)
	m.update(out, t0 + 40)
	check(out.chat.answering == true and m.answering() and m.chat_line(t0 + 40).get("answering") == true, "answering rises")
	# (ch2) the chat is its own state after a typed line; Hexy's mark while it answers.
	check(not m.chat_open and m.chat_view(t0 + 40).typing == true, "(bg2) a typed line keeps the sheet at rest; Hexy types while it answers")
	m.send("and now?", t0 + 50)
	check(stand.prompts.size() == 2, "a second line while answering is not asked")
	check(ring.act("prompt", {"text": "x"}).get("kept") == "x", "the act says answering and keeps the line")
	stand.answer("I am here. The rest is long.")
	out = ring.tick(t0 + 60)
	m.update(out, t0 + 60)
	var last: Dictionary = _last_line(m, t0 + 60)
	check(last.has("id") and String(last.id) != "" and not String(last.id).begins_with("card:"), "the answer has an id and it is not a card")
	check(String(last.kind) == "line" and String(last.text) == "I am here." and not String(last.id).begins_with("card:"),
		"the answer is one drop by Hexy, clipped, not a card: %s" % str(last))
	check(out.chat.answering == false and m.chat_line(t0 + 60).get("answering") == null, "answering falls")
	# (ch2) the answer and the person's lines are bubbles: Hexy's and the person's, no key, no id.
	var cv: Dictionary = m.chat_view(t0 + 60)
	var bubbles: Array = cv.bubbles
	check(cv.typing == false and bubbles.any(func(b): return b.side == "hexy" and b.text == "I am here.")
		and bubbles.any(func(b): return b.side == "me" and b.text == "how are you"), "(ch2) the answer is Hexy's bubble, the line the person's")
	check(bubbles.all(func(b): return not String(b.text).contains("said:") and not String(b.text).contains("card:") and not String(b.text).begins_with("Hexy · ")),
		"(ch2) no raw key, no id, no prefix in a bubble")
	# JSON, fenced JSON, empty: the speech.
	var speech: String = ""
	for reply in ['{"type": "line"}', "```json\n[1, 2]\n```", ""]:
		m.send("tell me", t0 + 70)
		stand.answer(reply)
		out = ring.tick(t0 + 80)
		m.update(out, t0 + 80)
		last = _last_line(m, t0 + 80)
		check(String(last.kind) == "line" and not String(last.text).contains("{") and not String(last.text).contains("[1")
			and String(last.text) != "", "reply %s: not shown, the speech instead (%s)" % [reply.c_escape(), str(last.text)])
		if speech == "":
			speech = String(last.text)
		check(String(last.text) == speech, "the same speech each time")
	# A cancel: the mark goes, no drop.
	m.send("one more", t0 + 90)
	var n: int = m.stream_view(t0 + 90).size()
	ring.mnn.cancel()
	await process_frame
	await process_frame
	out = ring.tick(t0 + 100)
	m.update(out, t0 + 100)
	check(out.chat.answering == false, "a cancel ends answering")
	check(m.stream_view(t0 + 100).size() == n, "a cancel says nothing")
	# The second thought: 20 min on, asked; the stream's hour gate holds it.
	out = ring.tick(t0 + 21 * 60 * 1000)
	check(stand.prompts.back().ends_with(Qwen.THOUGHT_QUESTION), "the drive thinks again after its 20 min gap")
	stand.answer("A second thought.")
	out = ring.tick(t0 + 21 * 60 * 1000 + 10)
	m.update(out, t0 + 21 * 60 * 1000 + 10)
	readings = m.stream_view(t0 + 21 * 60 * 1000 + 10).filter(func(d): return String(d.kind) == "reading")
	check(readings.size() == 1, "the hour gate holds Hexy's own second reading")
	# More shapes of JSON, never reaching a drop: truncated, after words,
	# in a fence, a list. (After the hour gate check: they fill the stream.)
	var tb: int = t0 + 22 * 60 * 1000
	var k: int = 0
	for reply in ['{"type": "li', 'Here it is: {"a": 1}', "Sure:\n```\nhello\n```","[1, 2, 3]", "see [1"]:
		k += 1
		m.send("again %d" % k, tb + k * 10)
		stand.answer(reply)
		out = ring.tick(tb + k * 10 + 5)
		m.update(out, tb + k * 10 + 5)
		last = _last_line(m, tb + k * 10 + 5)
		check(String(last.text) == speech and String(last.text) != "", "reply %s: not shown, the speech instead (%s)" % [reply.c_escape(), str(last.text)])
	# A model that never says done: the mark holds until 60 s, then falls on
	# the tick, the speech said once.
	m.send("silent", tb + 200)
	out = ring.tick(tb + 210)
	var nl: int = m.stream_view(tb + 210).filter(func(d): return String(d.kind) == "line").size()
	var before_id: String = String(_last_line(m, tb + 210).get("id", ""))
	out = ring.tick(tb + 200 + 59_000)
	check(out.chat.answering == true, "before 60 s the mark holds")
	out = ring.tick(tb + 200 + 61_000)
	m.update(out, tb + 200 + 61_000)
	check(out.chat.answering == false, "past 60 s the mark falls on the tick")
	var nl2: int = m.stream_view(tb + 200 + 61_000).filter(func(d): return String(d.kind) == "line").size()
	# (b205) the stream keeps its last lines only: once full, a new line is a new last id, not a longer list
	var after: Array = m.stream_view(tb + 200 + 61_000).filter(func(d): return String(d.kind) == "line" 		and String(d.get("id", "")).begins_with("said:") and int(String(d.id).split(":")[1]) > int(before_id.split(":")[-1]))
	var one_more: bool = after.size() == 1
	check(one_more and String(_last_line(m, tb + 200 + 61_000).text) == speech, "the speech is said once")
	out = ring.tick(tb + 200 + 70_000)
	m.update(out, tb + 200 + 70_000)
	check(m.stream_view(tb + 200 + 70_000).filter(func(d): return String(d.kind) == "line").size() == nl2, "and not again")
	await process_frame
	await process_frame
	ring.close()


## The last line drop (the Allow all card may stand after it).
func _last_line(m, now: int) -> Dictionary:
	var lines: Array = m.stream_view(now).filter(func(d): return String(d.kind) == "line")
	return lines.back() if not lines.is_empty() else {}


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
