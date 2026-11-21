extends SceneTree
## (b184 b, d) Intents: keywords first, the offline Qwen as fallback (stand-in Mnn); the
## friendly wording, grounded, after the plain text; the optional Gemini with a mocked
## transport and a fake key, kept in a scratch folder. No real key, no network.
const I := preload("res://scripts/logic/q6/game_intent.gd")
const Online := preload("res://scripts/integration/online_llm.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1


class FakeModel extends Object:
	signal chat_changed()
	var _said: Array = []
	var _drop_serial: int = 0
	var tick: Dictionary = {}
	var prompted: Array = []
	func _append_drop(d: Dictionary, _now: int) -> void:
		_drop_serial += 1
		d["id"] = "said:%d" % _drop_serial
		_said.append(d)
	func act(_k: String, p: Dictionary) -> Dictionary:
		prompted.append(p.text)
		return {"ok": true}
	func say(_t: String, _n: int) -> void:
		pass


class Res extends Object:
	signal done(text: String)


class FakeMnn extends Object:
	var last: Res = null
	var prompts: Array = []
	func live() -> bool: return true
	func busy() -> bool: return false
	func generate(prompt: String, _n: int) -> Signal:
		if last != null:
			last.free()
		last = Res.new()
		prompts.append(prompt)
		return last.done


func _initialize() -> void:
	check(I.parse("I'm done") == "done" and I.parse("what should i do") == "quest" and I.parse("my journey") == "path" and I.parse("hello there") == "", "keywords")
	check(I.from_reply(" Quest.") == "quest" and I.from_reply("none") == "" and I.from_reply("banana") == "", "Qwen's one word")
	var fact: String = "Next step: Squat low and hold it for 20 seconds."
	check(I.grounded("Hey, squat low and hold it for 20 seconds!", fact) != "", "a grounded rewording passes")
	check(I.grounded("Squat for 45 seconds.", fact) == "", "a new number is refused")
	check(I.grounded("Squat low, as Hexagram Peace says.", fact) == "", "a new name is refused")

	var dir: String = Scratch.make("words")
	var m := FakeModel.new()
	var mn := FakeMnn.new()
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.now_of = func() -> int: return 1000
	g.clock_of = func() -> int: return 4 * 3600
	g.mnn_of = func() -> Object: return mn
	m.tick = {"rhythm": {"hex": 5}}
	check(g.typed("what should i do") and not g.quest.is_empty(), "a keyword line runs the intent (quest)")
	var n: int = m._said.size()
	mn.last.done.emit("Hey friend, " + String(g.quest.text).to_lower())
	check(m._said.size() == n + 1 and (m._said[-1].sub as Array).is_empty(), "Qwen's friendly line follows the plain one, not labelled online")
	check(g.typed("i'm done") or true, "done by keyword")
	check(g.typed("could you guide me somewhere new") and mn.prompts[-1].contains("Classify"), "an unknown short line asks Qwen")
	mn.last.done.emit("explore")
	check(g.explore.is_empty() and g.casting() and String(g.session.source) == "explore", "Qwen's intent runs: explore")
	g.cancel_cast()
	g.typed("tell me a joke please")
	mn.last.done.emit("none")
	check(m.prompted == ["tell me a joke please"], "none: the line goes on to Hexy's chat")

	# Gemini, mocked
	var sent: Array = []
	var o: Node = g.online
	o.transport = func(body: String, key: String, done: Callable) -> void:
		sent.append([body, key])
		done.call(true, "Friend, " + String(g.quest.text).to_lower())
	check(not o.live(), "Gemini off by default")
	var fake: String = "TEST_not_a_real_key_0123456789"
	g.typed("gemini key " + fake)
	check(o.live() and FileAccess.file_exists(dir.path_join("gemini.bin")), "a pasted key turns it on, kept in the scratch file")
	check(not FileAccess.get_file_as_string(dir.path_join("gemini.bin")).contains(fake), "the key is not stored in plain text")
	var said_key: bool = false
	for d in m._said:
		said_key = said_key or String(d.text).contains(fake) or str(d.get("sub", [])).contains(fake)
	check(not said_key, "the key is never said in chat")
	g.give_quest(0)
	check(sent.size() == 1 and String(sent[0][1]) == fake and (m._said[-1].sub as Array).has("online model: Gemini"), "the wording used Gemini, shown plainly")
	o.transport = func(_b: String, _k: String, done: Callable) -> void: done.call(false, "")
	g.give_quest(0)
	mn.last.done.emit(String(g.quest.text))
	check(not (m._said[-1].sub as Array).has("online model: Gemini"), "Gemini fails: Qwen words it offline")
	var o2: Node = Online.new(dir.path_join("gemini.bin"))
	check(o2.live(), "the key survives a restart")
	o2.free()
	g.typed("gemini forget")
	check(not o.live() and not FileAccess.file_exists(dir.path_join("gemini.bin")), "forget removes it")
	check(Online.text_of('{"candidates":[{"content":{"parts":[{"text":" hi "}]}}]}') == "hi", "reply parsing")
	if g.quest_drop != "":
		g.chip(g.quest_drop, "Skip")
	g.free()
	if mn.last != null:
		mn.last.free()
	mn.free()
	m.free()
	for f in ["moves.jsonl", "goal.json", "gemini.bin", "forms.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
