extends Node
## (port batch 7) THE AGENT: THE MIND WITH HANDS, BEHIND THE CHAT ON EVERY PAGE.
##
## Glue only. The loop, its tools, its notes and the turn machine are ix64-hexy's, copied
## verbatim into scripts/logic/brain/ (agent_loop.gd, tools.gd, notes.gd, turn_machine.gd;
## preload paths only), and the ask sheet is ui/ask_sheet.gd (verbatim). They are wired here
## the way ix64-hexy wires them:
##
##   mind_wiring.gd L221-264   setup_agent        the tools registry built whole, then the loop;
##                                                enabled = the remembered AGENT consent (main.gd
##                                                L560 default ON); request / request_stream;
##                                                the "agent: on= tools= notes= due=" lines
##   mind_wiring.gd L270-327   _agent_request / _agent_request_stream / _on_mind_token /
##                             _on_mind_done      the lane is the port's Mnn (ring.mnn, the
##                                                downloaded pack in user://models), streamed
##   mind_wiring.gd L356-398   _on_agent_sentence / _on_agent_said
##                                                the answer goes into the chat (the port's
##                                                transcript and mouth are the chat line)
##   mind_wiring.gd L408-466   setup_turn         turn machine told by the loop and the eye;
##                                                answer_ready is the push into the chat
##   mind_wiring.gd L473-518   _on_turn_watchdog  abandon + cancel the lane + one honest line
##   mind_wiring.gd L521-551   _on_agent_running / on_workshop_agent
##   sense_wiring.gd L223-236, L349-360, L438-462  the junction, and the lens answers
##                                                (world.answered / faulted) to a parked loop
##   main.gd L690-698, L757-783  the ask sheet's peer ask and _on_mind_answered
##
## THE JUNCTION. The chat's typed line (screen_model.send -> actions._prompt) is offered to
## `agent.ask` first (actions.agent_ask). `request` is set only while the port's voice pack is
## LOADED; with no model it is unset, `ask` refuses with "no mind is wired up" and the line
## falls through to the port's own no-model path unchanged (the original: "a refusal here
## never eats an ask"). A line typed into an open together chat still goes to the other phone.
##
## THE HANDS (tools.gd ctx), each the same call a thumb makes on the port:
##   world     net_shell.world: the WorldSense Teach's chips arm (find) and the LOOK lane's
##   presence  the Hexys near on the direct P2P link (actions' together-chat near rows)
##   minds     the port's P2P chat lane: actions.act("together_chat") to that Hexy, the ask
##             sheet opened on it; the other phone's reply line is the answer
##   ledger    the port's coin wallet (balance; receipts = pay/together entries out/in)
##   notes     notes.gd's own user://notes.json
##   radar, practice: not carried (no band source / no session counter in the port); the tools
##             answer as the original does with that organ absent.
##
## Not carried: the ear (no spoken line reaches the port's chat), stage_voice and the mouth
## (the chat line is the mouth: the turn is told the mouth closed once the line is in), the
## transcript, peer_minds (the far phone's model gate; the port's peer answer is its person),
## the ask sheet's incoming consent and witness slabs (both peer_minds / practice witness).
##
## Proof lines (logcat):
##   hexy proof: agent_model state=<loaded|absent|filling|loading|failed|unpicked> tier=<t> mind=<wired|none>
##   hexy proof: agent_turn_start page=<face> source=<typed|sheet> lane=<fast|tool> chars=<n>
##   hexy proof: agent_tool name=<tool> ok=<ok|pending|denied>
##   hexy proof: agent_reply len=<n> streamed=<bool> steps=<n>
##   hexy proof: agent_turn_ms ms=<n> page=<face>

const AgentLoopScript = preload("res://scripts/logic/brain/agent_loop.gd")
const ToolsScript = preload("res://scripts/logic/brain/tools.gd")
const NotesRef = preload("res://scripts/logic/brain/notes.gd")
const TurnMachineScript = preload("res://scripts/logic/brain/turn_machine.gd")
const AskSheetScript = preload("res://ui/ask_sheet.gd")
const ConsentsScript = preload("res://scripts/logic/senses/consents.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")

const SRC_SHEET := "sheet"
const CONSENT_EVERY_MS := 1000


## `m.presence` for the tools: the linked Hexys near, keyed by their mesh id.
class NearRows:
	extends RefCounted
	var visitors: Dictionary = {}


## `m.peer_minds` for ask_peer: the port's P2P chat lane to one Hexy near.
class MeshAsk:
	extends RefCounted
	var actions: Object = null
	## (peer id, question) -> the glue opens the sheet on it.
	var on_sent: Callable = Callable()

	func models_of(cap: Variant) -> PackedStringArray:
		return PackedStringArray([String(cap)]) if cap is String and String(cap) != "" else PackedStringArray()

	func ask(fid: String, _model: String, q: String) -> String:
		if actions == null:
			return ""
		var opened: Dictionary = actions.act("together_chat", {"peer": fid})
		if not bool(opened.get("ok", false)) or String(actions.get("_tc_peer")) != fid:
			return ""
		var sent: Dictionary = actions.act("together_chat", {"text": q})
		if not bool(sent.get("ok", false)):
			return ""
		if on_sent.is_valid():
			on_sent.call(fid, q)
		return fid


## `m.ledger` for balance / ledger_recent: the port's coin wallet (a Tangle).
class Coins:
	extends RefCounted
	var actions: Object = null

	func _wallet() -> Object:
		return actions.get("wallet") if actions != null else null

	func balance() -> int:
		var w: Object = _wallet()
		return int(w.balance(w.me)) if w != null and String(w.fault()) == "" else 0

	func _count(field: String) -> int:
		var w: Object = _wallet()
		if w == null:
			return 0
		var n := 0
		for id: String in w.order():
			var e: Dictionary = w.get_entry(id)
			if String(e.get("kind", "")) in ["pay", "together"] and String(e.get(field, "")) == String(w.me):
				n += 1
		return n

	func receipts_out() -> int:
		return _count("by")

	func receipts_in() -> int:
		return _count("to")

	func last_line() -> String:
		var w: Object = _wallet()
		if w == null or w.order().is_empty():
			return ""
		var e: Dictionary = w.get_entry(String(w.order().back()))
		return "%s %s" % [String(e.get("kind", "")), String(e.get("act", ""))]


var ring_of: Callable = Callable()
var model_of: Callable = Callable()

## mind_wiring's members, by the names the original code below uses.
var agent: Node = null
var turn: Node = null
var sheet: CanvasLayer = null
var near := NearRows.new()
var minds := MeshAsk.new()
var coins := Coins.new()
var _actions: Object = null
var _world: Node = null
var _mnn: Object = null
var _streaming := false
var _gen := 0
## A prompt the lane refused while another generation held it; asked again once it is free.
var _parked_prompt := ""
var _model_line := ""
var _consent_ms := -1
var _turn_t0 := -1
var _page := ""
var _src := AgentLoopScript.SRC_TYPED
var _asking := ""
var _tc_seen := 0


func _ready() -> void:
	# mind_wiring setup_agent: BUILT FULLY BEFORE IT IS ADDED.
	var kit := ToolsScript.new({
		"presence": near,
		"minds": minds,
		"ledger": coins,
	})
	agent = AgentLoopScript.new(kit)
	agent.name = "AgentLoop"
	agent.enabled = ConsentsScript.resolve(ConsentsScript.AGENT, true)
	agent.beat.connect(_on_agent_beat)
	agent.token.connect(_on_agent_token)
	agent.sentence.connect(_on_agent_sentence)
	agent.said.connect(_on_agent_said)
	agent.running_changed.connect(_on_agent_running)
	agent.trace_changed.connect(_on_trace)
	add_child(agent)
	var due: Array = agent.notes().due()
	print("agent: on=", agent.enabled, " tools=", ToolsScript.NAMES.size(),
		" notes=", agent.notes().count(), " due=", due.size())
	for n: Dictionary in due:
		print("agent: note due - ", NotesRef.line_of(n))
	_setup_turn()
	# visitor_stage L130-133: the sheet, its peer ask; sense_wiring L237 / bar_wiring L125:
	# its look and find fields.
	sheet = AskSheetScript.new()
	sheet.name = "AskSheet"
	sheet.sent.connect(_on_sheet_sent)
	sheet.looked.connect(_on_look_asked)
	sheet.found.connect(_on_find_asked)
	add_child(sheet)
	minds.on_sent = _on_mind_sent


## Follow the ring (actions, mnn) and the shell's WorldSense; bound again when either changes.
func bind(p_ring: Object, p_world: Node) -> void:
	var a: Object = p_ring.get("actions") if p_ring != null else null
	if a != _actions:
		if _actions != null and is_instance_valid(_actions) and _actions.chat_changed.is_connected(_on_chat_changed):
			_actions.chat_changed.disconnect(_on_chat_changed)
		_actions = a
		minds.actions = a
		coins.actions = a
		if a != null:
			a.agent_ask = _agent_ask
			a.chat_changed.connect(_on_chat_changed)
	var mn: Object = p_ring.get("mnn") if p_ring != null else null
	if mn != _mnn:
		if _mnn != null and is_instance_valid(_mnn) and _mnn.token.is_connected(_on_mind_token):
			_mnn.token.disconnect(_on_mind_token)
		_mnn = mn
		if mn != null:
			mn.token.connect(_on_mind_token)
	if p_world != _world:
		if _world != null and is_instance_valid(_world):
			for pair: Array in [[_world.answered, _on_look_answered], [_world.faulted, _on_world_faulted],
					[_world.find_changed, _on_find_changed]]:
				if (pair[0] as Signal).is_connected(pair[1]):
					(pair[0] as Signal).disconnect(pair[1])
		_world = p_world
		if agent != null:  # (a view not in the tree has not run _ready: no agent yet)
			agent.tools.ctx["world"] = p_world
		if p_world != null:
			p_world.answered.connect(_on_look_answered)
			p_world.faulted.connect(_on_world_faulted)
			p_world.find_changed.connect(_on_find_changed)


func _process(_delta: float) -> void:
	var now := Clock.now_ms()
	turn.tick(now)
	_follow_model()
	_follow_near()
	if _consent_ms < 0 or now - _consent_ms >= CONSENT_EVERY_MS:
		_consent_ms = now
		var on: bool = ConsentsScript.resolve(ConsentsScript.AGENT, true)
		if on != agent.enabled:
			on_workshop_agent(on)
	if _parked_prompt != "" and _mnn != null and not bool(_mnn.busy()):
		var p := _parked_prompt
		_parked_prompt = ""
		_ask_lane(p)


# ── the model: the port's voice pack ─────────────────────────────────────────

## `request` is wired only while the pack is loaded (actions' voice state); the proof line
## says the state whenever it changes.
func _follow_model() -> void:
	var state := "absent"
	var tier := "-"
	if _actions != null:
		state = String(_actions.get("_voice_state"))
		if state == "":
			state = "unpicked"
		var t: Variant = _actions.get("_voice_tier")
		tier = String(t) if t is String else "-"
	var loaded: bool = state == "loaded" and _mnn != null
	if loaded and not agent.request.is_valid():
		agent.request = _agent_request
		agent.request_stream = _agent_request_stream
	elif not loaded and agent.request.is_valid():
		agent.request = Callable()
		agent.request_stream = Callable()
	var line := "agent_model state=%s tier=%s mind=%s" % [state, tier, "wired" if loaded else "none"]
	if line != _model_line:
		_model_line = line
		ProofScript.raw(line)


## mind_wiring _agent_request: the whole answer through the same lane (the port's lane always
## streams; the loop is told the answer by _on_mind_done either way).
func _agent_request(prompt: String) -> void:
	if not _ask_lane(prompt):
		agent.deliver_model.call_deferred("")


## mind_wiring _agent_request_stream: whether the lane took the ask.
func _agent_request_stream(prompt: String) -> bool:
	return _ask_lane(prompt)


func _ask_lane(prompt: String) -> bool:
	if _mnn == null:
		return false
	if bool(_mnn.busy()):
		# A thought of Hexy's holds the lane: the step waits for it rather than being dropped.
		_parked_prompt = prompt
		return true
	_gen += 1
	var g := _gen
	var max_tokens: int = 80
	var r: Object = ring_of.call() if ring_of.is_valid() else null
	if r != null and r.get("qwen") != null and r.qwen.has_method("max_tokens"):
		max_tokens = int(r.qwen.max_tokens())
	_streaming = true
	var done: Signal = _mnn.generate(prompt, max_tokens)
	if not bool(_mnn.last_generate_accepted()):
		_streaming = false
		_parked_prompt = prompt
		return true
	done.connect(func(text: String): _on_mind_done(g, text), CONNECT_ONE_SHOT)
	return true


func _on_mind_token(text: String) -> void:
	if _streaming and agent != null:
		agent.deliver_token(text)


func _on_mind_done(g: int, text: String) -> void:
	if g != _gen:
		return
	_streaming = false
	if agent != null:
		agent.deliver_model(text)


# ── the loop's signals (mind_wiring L331-398) ────────────────────────────────

## ONE BEAT PER STEP: the room says what the hand is doing, on the screen line.
func _on_agent_beat(text: String) -> void:
	var m: Object = model_of.call() if model_of.is_valid() else null
	var r: Object = ring_of.call() if ring_of.is_valid() else null
	if m != null and r != null:
		m.say(text, r.clock_ms())


func _on_agent_token(text: String) -> void:
	if turn != null:
		turn.on_token(text)


func _on_agent_sentence(text: String) -> void:
	if turn != null:
		turn.on_sentence(text)


## The answer: once, whole, into the chat (the port's transcript and mouth are the chat line).
func _on_agent_said(text: String) -> void:
	ProofScript.raw("agent_reply len=%d streamed=%s steps=%d" % [text.length(), str(agent.streamed()), agent.steps()])
	if agent.streamed():
		_push_answer(text)
		turn.on_answer_streamed(text)
		turn.on_speaking(false)
	else:
		turn.on_answer(text)
	if sheet.look_open():
		sheet.show_look_answer(text)
	if _turn_t0 >= 0:
		ProofScript.raw("agent_turn_ms ms=%d page=%s" % [Clock.now_ms() - _turn_t0, _page])
		_turn_t0 = -1


func _on_agent_running(on: bool) -> void:
	if _actions != null:
		_actions.agent_answering(on)
	if on:
		_turn_t0 = Clock.now_ms()
		ProofScript.raw("agent_turn_start page=%s source=%s lane=%s chars=%d" % [_page, _src, agent.lane(), agent.last_ask().length()])


## A tool step on the trace: its name and how it answered.
func _on_trace() -> void:
	var t: Array = agent.trace()
	if t.is_empty():
		return
	var e: Dictionary = t.back()
	if String(e.get("kind", "")) != "tool":
		return
	var text := String(e.get("text", ""))
	var ok := "ok"
	if text == "pending":
		ok = "pending"
	elif text.begins_with("denied: "):
		ok = "denied"
	ProofScript.raw("agent_tool name=%s ok=%s" % [String(e.get("name", "")), ok])


## The push (turn.answer_ready, mind_wiring L413 m._speak): a line by Hexy in the chat, and
## the mouth that said it is closed.
func _push_answer(text: String) -> void:
	if _actions != null:
		_actions.agent_answer(text)


func _speak_line(text: String) -> void:
	_push_answer(text)
	# Deferred: answer_ready is emitted before the machine has gone to `speaking`.
	turn.on_speaking.call_deferred(false)


# ── the junction (sense_wiring L349-360) ─────────────────────────────────────

func _agent_ask(text: String) -> bool:
	return _ask(text, AgentLoopScript.SRC_TYPED)


func _ask(text: String, source: String) -> bool:
	_page = _page_now()
	_src = source
	if agent != null and agent.enabled and agent.ask(text, source):
		print("agent: ask (", source, ") ", text)
		return true
	return false


func _page_now() -> String:
	var m: Object = model_of.call() if model_of.is_valid() else null
	if m == null:
		return "-"
	var n: int = int(m.get("state"))
	for s: Dictionary in Spine.STATES:
		if int(s.get("n", 0)) == n:
			return String(s.get("key", "-"))
	return "-"


## The sheet's look field: the loop first, else the lens itself (sense_wiring _on_look_asked).
func _on_look_asked(question: String) -> void:
	if _ask(question, AgentLoopScript.SRC_TYPED):
		sheet.look_waiting()
		return
	if _world == null:
		sheet.show_look_answer("there is no lens on this device")
		return
	if not _world.look(question):
		sheet.show_look_answer(String(_world.note()))
		return
	sheet.look_waiting()


## The sheet's find field: straight to the seam (sense_wiring _on_find_asked).
func _on_find_asked(target: String) -> void:
	if _world == null or target.strip_edges() == "":
		return
	if not _world.find(target):
		print("vision: find refused - ", _world.note())


## sense_wiring _agent_on_lens / _on_look_answered: a look or find the loop asked for is the loop's.
func _agent_on_lens() -> bool:
	var p: String = agent.pending_tool()
	return p == ToolsScript.LOOK or p == ToolsScript.FIND


func _on_look_answered(_question: String, text: String) -> void:
	if _agent_on_lens():
		agent.deliver_tool(text)
		return
	if sheet.look_open():
		sheet.show_look_answer(text)


func _on_world_faulted(why: String) -> void:
	if _agent_on_lens():
		agent.deliver_tool_denied(String(why))


# ── the peer ask (main.gd L690-698, L757-783) ────────────────────────────────

## The loop's ask_peer went out on the chat lane: the sheet shows it, waiting.
func _on_mind_sent(fid: String, q: String) -> void:
	_asking = fid
	var name := "a Hexy near"
	var row: Dictionary = near.visitors.get(fid, {})
	if String(row.get("name", "")) != "":
		name = String(row["name"])
	sheet.open_ask(fid, name)
	sheet._ask_field.text = q
	sheet._ask_field.release_focus()
	sheet.waiting()


## The person asked in the sheet themself.
func _on_sheet_sent(peer_id: String, prompt: String) -> void:
	if minds.ask(peer_id, "", prompt) == "":
		sheet.show_answer("not sent", "")


## The other phone's line in the chat running is the answer (main.gd _on_mind_answered).
func _on_chat_changed(lines: Array) -> void:
	for l: Variant in lines:
		if not (l is Dictionary) or int((l as Dictionary).get("n", 0)) <= _tc_seen:
			continue
		_tc_seen = int(l["n"])
		if String(l.get("side", "")) != "them" or _asking == "":
			continue
		var text := String(l.get("text", ""))
		if agent.pending_tool() == ToolsScript.ASK_PEER:
			agent.deliver_tool(text)
		if sheet.ask_open() and sheet.ask_peer() == _asking:
			sheet.show_answer("ok", text)
		_asking = ""


## The Hexys near, as the tools read them: name, and "chat" — the lane each one answers on.
func _follow_near() -> void:
	if _actions == null:
		return
	var rows: Variant = _actions.get("_tc_near")
	var v := {}
	if rows is Array:
		for p: Variant in rows:
			if p is Dictionary and String((p as Dictionary).get("id", "")) != "":
				var nm := String((p as Dictionary).get("name", ""))
				v[String(p["id"])] = {"name": nm if nm != "" and not nm.begins_with("hexy-") else "a Hexy near", "cap": "chat"}
	near.visitors = v


# ── the turn machine (mind_wiring L408-518) ──────────────────────────────────

func _setup_turn() -> void:
	turn = TurnMachineScript.new()
	turn.name = "TurnMachine"
	turn.answer_ready.connect(_speak_line)
	agent.running_changed.connect(func(on: bool): turn.on_thinking(on))
	turn.watchdog.connect(_on_turn_watchdog)
	turn.dropped.connect(_on_turn_watchdog)
	add_child(turn)
	print("fsm: ", TurnMachineScript.IDLE, " budgets listen=",
		TurnMachineScript.LISTEN_MS, " think=", TurnMachineScript.THINK_MS,
		" speak=", TurnMachineScript.SPEAK_MS, " find=", TurnMachineScript.FIND_MS)


func _on_find_changed(armed: bool, target: String) -> void:
	turn.on_find_changed(armed, target, "" if armed or _world == null else String(_world.note()))


func _on_turn_watchdog(state: String) -> void:
	print("fsm: watchdog cleanup from ", state)
	match state:
		TurnMachineScript.THINKING:
			if agent.running():
				# The abandon's own line reaches the chat through _on_agent_said, streamed or not.
				agent.abandon(TurnMachineScript.WATCHDOG_LINE)
				_parked_prompt = ""
				if _streaming and _mnn != null:
					_streaming = false
					_gen += 1
					_mnn.cancel()
			else:
				_speak_line(TurnMachineScript.WATCHDOG_LINE)
		"finding":
			if _world != null:
				_world.disarm("watchdog")


## mind_wiring on_workshop_agent: off forgets the conversation and takes the turn home.
func on_workshop_agent(on: bool) -> void:
	agent.enabled = on
	if not on:
		agent.forget_conversation()
		turn.abandon("agent off")
	print("agent: ", "on" if on else "off")
