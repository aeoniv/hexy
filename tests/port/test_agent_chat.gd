extends SceneTree
## (port batch 7) THE AGENT BEHIND THE CHAT (scripts/integration/agent_chat.gd). Pins:
##   1. no model loaded: the loop has no mind wired, `agent_ask` refuses and the chat line
##      falls through to the port's own no-model path (agent_model state=absent mind=none);
##   2. the model loaded: a typed line enters the loop, a tool step runs, and the answer
##      lands in the chat once (agent_turn_start page=, agent_tool, agent_reply, agent_turn_ms);
##   3. look with VISION off is denied by WorldSense's own gate and said plainly;
##   4. balance reads the port's wallet; nearby the Hexys near on the direct link;
##   5. ask_peer goes out on the P2P chat lane (together_chat), opens the ask sheet, and the
##      other phone's line is the answer;
##   6. a thought holding the lane parks the step until the lane is free;
##   7. the wiring, by grep: actions._prompt's junction and hexy_view mounts agent_chat.
const AgentChat = preload("res://scripts/integration/agent_chat.gd")
const Tools = preload("res://scripts/logic/brain/tools.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const Consents = preload("res://scripts/logic/senses/consents.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")

const CONSENTS := "user://agent_chat_test_consents.json"

var failed: bool = false
var _checks: int = 0
var _failed_labels: Array = []


class Result extends RefCounted:
	signal done(text: String)


## The port's Mnn, as the glue uses it: generate -> a request's done, token, busy, cancel.
class FakeMnn extends RefCounted:
	signal token(t: String)
	var scripted: Array = []
	var prompts: Array = []
	var held: bool = false
	var _accepted: bool = false
	func busy() -> bool:
		return held
	func last_generate_accepted() -> bool:
		return _accepted
	func cancel() -> void:
		pass
	func generate(prompt: String, _max_tokens: int = 80) -> Signal:
		var r := Result.new()
		_accepted = not held
		if not _accepted:
			return r.done
		prompts.append(prompt)
		var reply: String = String(scripted.pop_front()) if not scripted.is_empty() else ""
		_finish.call_deferred(r, reply)
		return r.done
	func _finish(r: Result, reply: String) -> void:
		for w: String in reply.split(" "):
			token.emit(w + " ")
		r.done.emit(reply)


class FakeWallet extends RefCounted:
	var me: String = "me"
	var rows: Dictionary = {"a": {"kind": "mint", "by": "me", "to": "", "act": "walk"},
		"b": {"kind": "pay", "by": "me", "to": "p1", "act": "wave"}}
	func fault() -> String:
		return ""
	func balance(_who: String) -> int:
		return 7
	func order() -> Array:
		return ["a", "b"]
	func get_entry(id: String) -> Dictionary:
		return rows[id]


class FakeActions extends RefCounted:
	signal chat_changed(lines: Array)
	var _voice_state: String = "absent"
	var _voice_tier: Variant = "floor"
	var _tc_near: Array = []
	var _tc_peer: String = ""
	var wallet = FakeWallet.new()
	var agent_ask: Callable = Callable()
	var answering: bool = false
	var answers: Array = []
	var acts: Array = []
	var n: int = 0
	func agent_answering(on: bool) -> void:
		answering = on
	func agent_answer(text: String) -> void:
		answers.append(text)
	func act(id: String, args: Dictionary = {}) -> Dictionary:
		acts.append([id, args])
		if id == "together_chat":
			if args.has("peer"):
				_tc_peer = String(args["peer"])
			elif args.has("text"):
				n += 1
				chat_changed.emit([{"n": n, "side": "me", "text": String(args["text"])}])
		return {"ok": true, "reason": ""}


class FakeRing extends RefCounted:
	var actions = FakeActions.new()
	var mnn = FakeMnn.new()
	var qwen = null
	func clock_ms() -> int:
		return 0


class FakeModel extends RefCounted:
	var state: int = 3
	var lines: Array = []
	func say(text: String, _ms: int) -> void:
		lines.append(text)


func check(ok: bool, label: String) -> void:
	_checks += 1
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
		_failed_labels.append(label)


func _initialize() -> void:
	_run.call_deferred()


func _proof(prefix: String) -> String:
	for i in range(ProofScript.tail.size() - 1, -1, -1):
		var l: String = ProofScript.tail[i]
		if l.begins_with(ProofScript.PREFIX + prefix):
			return l
	return ""


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _call(tool_name: String, args: Dictionary = {}) -> String:
	return JSON.stringify({"tool": tool_name, "args": args})


func _say(text: String) -> String:
	return JSON.stringify({"tool": "say", "args": {"text": text}})


func _run() -> void:
	Consents.store = load("res://scripts/logic/journal/safe_write.gd")
	Consents.use_path(CONSENTS)
	Consents.clear()
	var ring := FakeRing.new()
	var model := FakeModel.new()
	var world: Node = WorldSense.new()
	root.add_child(world)
	world.set_consent(false)
	var g: Node = AgentChat.new()
	g.ring_of = func() -> Object: return ring
	g.model_of = func() -> Object: return model
	root.add_child(g)
	g.bind(ring, world)
	await _frames(2)
	var a: FakeActions = ring.actions

	# 1. no model
	check(a.agent_ask.is_valid(), "the chat's junction is handed the loop (actions.agent_ask)")
	check(_proof("agent_model").contains("state=absent") and _proof("agent_model").contains("mind=none"),
		"no pack: " + _proof("agent_model"))
	check(not bool(a.agent_ask.call("hello")), "NO MODEL: the loop refuses, the line falls through to the port's own path")
	check(g.agent.note() == "no mind is wired up", "...in the original's words: " + g.agent.note())
	check(a.answers.is_empty(), "...and the loop said nothing of its own (no fake reply)")

	# 2. loaded: a typed line, a tool step, one answer in the chat
	a._voice_state = "loaded"
	await _frames(2)
	check(_proof("agent_model").contains("state=loaded") and _proof("agent_model").contains("mind=wired"), "loaded: " + _proof("agent_model"))
	ring.mnn.scripted = [_call("time"), _say("it is late.")]
	check(bool(a.agent_ask.call("what time is it")), "a typed line enters the loop")
	check(a.answering, "...and the chat shows Hexy answering")
	check(_proof("agent_turn_start").contains("page=teach") and _proof("agent_turn_start").contains("source=typed"),
		"agent_turn_start: " + _proof("agent_turn_start"))
	await _frames(6)
	check(_proof("agent_tool").contains("name=time ok=ok"), "agent_tool: " + _proof("agent_tool"))
	check(a.answers == ["it is late."], "THE ANSWER LANDS IN THE CHAT ONCE: " + str(a.answers))
	check(not a.answering, "...and the answering mark falls")
	check(_proof("agent_reply").contains("len=11"), "agent_reply: " + _proof("agent_reply"))
	check(_proof("agent_turn_ms").begins_with(ProofScript.PREFIX + "agent_turn_ms ms="), "agent_turn_ms: " + _proof("agent_turn_ms"))
	check(model.lines.has(Tools.BEAT_TIME), "the beat was said on the screen line: " + str(model.lines))
	check(g.turn.state() == "idle", "the turn machine is home: " + g.turn.state())

	# 3. look, VISION off
	ring.mnn.scripted = [_call("look", {"question": "what is here"}), _say("i cannot look, vision is off.")]
	a.answers.clear()
	a.agent_ask.call("look at this")
	await _frames(6)
	check(_proof("agent_tool").contains("name=look ok=denied"), "WorldSense's gate refuses the look: " + _proof("agent_tool"))
	check(ring.mnn.prompts.back().contains("tool look -> denied:"), "...and the model is told `denied`")
	check(a.answers.size() == 1, "and the refusal is said: " + str(a.answers))

	# 4. balance, nearby
	a._tc_near = [{"id": "p1", "name": "otto", "direct": true}]
	ring.mnn.scripted = [_call("balance"), _call("nearby"), _say("you have 7 ji, otto is here.")]
	a.answers.clear()
	a.agent_ask.call("how much ji do i have and who is here")
	await _frames(10)
	check(ring.mnn.prompts.any(func(p): return String(p).contains("tool balance -> ji balance 7")), "balance reads the port's wallet")
	check(ring.mnn.prompts.any(func(p): return String(p).contains("tool nearby -> 1 nearby: otto (room)")), "nearby reads the Hexys near on the direct link")
	check(g.coins.receipts_out() == 1 and g.coins.receipts_in() == 0 and g.coins.last_line() == "pay wave",
		"receipts are the wallet's pay entries out / in")
	check(a.answers.size() == 1, "one answer: " + str(a.answers))

	# 5. ask_peer
	ring.mnn.scripted = [_call("ask_peer", {"name": "otto", "question": "are you coming"}), _say("otto says yes.")]
	a.answers.clear()
	a.agent_ask.call("ask otto if he is coming")
	await _frames(4)
	check(a.acts.any(func(x): return x[0] == "together_chat" and (x[1] as Dictionary).get("peer") == "p1"), "ask_peer opens the P2P chat with otto")
	check(a.acts.any(func(x): return x[0] == "together_chat" and (x[1] as Dictionary).get("text") == "are you coming"), "...and sends the question on it")
	check(g.sheet.ask_open() and g.sheet.ask_peer() == "p1", "the ask sheet is open on otto, waiting")
	check(g.agent.pending_tool() == Tools.ASK_PEER, "the loop is parked on the peer")
	a.n += 1
	a.chat_changed.emit([{"n": a.n, "side": "them", "text": "yes, five minutes", "who": "otto"}])
	await _frames(4)
	check(ring.mnn.prompts.back().contains("tool ask_peer -> yes, five minutes"), "the other phone's line is the answer")
	check(a.answers == ["otto says yes."], "and the loop says it in the chat: " + str(a.answers))
	g.sheet.close_ask()

	# 6. a thought holds the lane
	ring.mnn.held = true
	ring.mnn.scripted = [_say("hello again.")]
	a.answers.clear()
	a.agent_ask.call("hello")
	await _frames(3)
	check(a.answers.is_empty() and g.agent.running(), "a held lane parks the step, the ask is not dropped")
	ring.mnn.held = false
	await _frames(4)
	check(a.answers == ["hello again."], "and it is asked once the lane is free: " + str(a.answers))

	# 1b. agent off: refused, conversation forgotten
	Consents.remember(Consents.AGENT, false)
	g._consent_ms = -1
	await _frames(2)
	check(not g.agent.enabled and g.agent.memory().is_empty(), "AGENT off: the loop is off and the window forgotten")
	check(not bool(a.agent_ask.call("hello")), "...and a line falls through")

	# 7. the wiring
	var acts_src := FileAccess.get_file_as_string("res://scripts/integration/actions.gd")
	check(acts_src.contains("if agent_ask.is_valid() and not _voice_awaiting and bool(agent_ask.call(t)):"),
		"actions._prompt offers the line to the loop first")
	var view := FileAccess.get_file_as_string("res://scripts/integration/hexy_view.gd")
	check(view.contains("res://scripts/integration/agent_chat.gd") and view.contains("_attach_agent_chat()"),
		"hexy_view mounts the agent")
	g.queue_free()
	world.queue_free()
	Consents.clear()
	Consents.use_path("")
	Consents.store = null
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://notes.json"))
	for l in _failed_labels:
		print("FAILED CHECK: ", l)
	print("checks: %d" % _checks)
	print("=== ALL PASS ===" if not failed else "=== FAILED ===")
	quit(1 if failed else 0)
