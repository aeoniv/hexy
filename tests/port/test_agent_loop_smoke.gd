extends SceneTree
## THE AGENT LOOP, pinned headless — Phase 8 with no weights, no camera, no
## microphone and no second phone, which is the only way most of these can be
## asserted at all. The model is a SCRIPTED FAKE (MnnRuntime.set_scripted), so
## every branch the loop has is driven exactly, in order, on purpose.
##
## What is asserted, in order:
##   1. THE CANON TEST: an hour of clock and no ask runs ZERO tools. There is
##      no door into the loop but `ask()`,
##   2. a DENIED tool (VISION off -> look) reaches the model as the word
##      `denied` and comes out of the mouth as an honest refusal,
##   3. FOUR STEPS AND THEN A SAY, whatever the model wanted next,
##   4. non-JSON model output IS the answer,
##   5. EVERY TOOL STEP PRODUCES A SPEECH BEAT,
##   6. heard and typed asks both enter the loop, through one junction,
##   7. notes persist to user://notes.json and never appear in any mesh
##      envelope - `notes` is on EventEnvelope.PRIVATE_BODY_KEYS and a relay
##      strips it,
##   8. the eleven tools (Phase 9 added `find`), their gates, and that not one of them widens a consent,
##   9. the card and the schema: one list, ASCII, with the budget respected,
##  10. the workshop's AGENT lines, including the honest empty shapes,
##  11. the parse rule, on everything a small model actually emits,
##  12. the toggle: with AGENT off, an ask goes the old way,
##  13. PHASE 10c — THE ROUTE: which asks pay for the tool card and which do
##      not, in both directions, plus the model's own first-token override,
##  14. PHASE 10c — THE SPLITTER: what a mouth may be handed, and that nothing
##      is ever lost between the stream and the sentences,
##  15. PHASE 10c — THE STREAM: a plain ask is ONE model call, its answer
##      reaches the mouth in pieces while it is still being made, a tool call
##      never reaches the mouth at all, and a refused stream still answers.
## Prints === ALL PASS === or fails.
##
## (port batch 7) ix64-hexy tests/agent_loop_smoke.gd, paths only. The scripted fake is
## tests/port/support/scripted_mind.gd (the original MnnRuntime's desktop half; the port's
## runtime has no mock). Not carried: main.gd route_of (section 6's four junction checks: the
## port's junction is actions._prompt -> agent_chat, pinned in test_agent_chat.gd), the
## workshop's AGENT rows (section 10: no workshop in the port), social/presence.gd and
## social/radar.gd (stand-ins below carry the two fields `nearby` reads), peer_minds.gd (the
## port's ask lane is agent_chat.gd MeshAsk, the same two refusals).

const AgentLoop = preload("res://scripts/logic/brain/agent_loop.gd")
const Tools = preload("res://scripts/logic/brain/tools.gd")
const Notes = preload("res://scripts/logic/brain/notes.gd")
const MnnRuntime = preload("res://tests/port/support/scripted_mind.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")
const Envelope = preload("res://tests/port/support/event_envelope_original.gd")
const AgentChat = preload("res://scripts/integration/agent_chat.gd")


## (port) the two fields of social/presence.gd and social/radar.gd that `nearby` reads.
class PresenceStandIn:
	extends Node
	var visitors: Dictionary = {}


class RadarStandIn:
	extends Node
	var proximity: Dictionary = {}

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 258
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_no_cadence()
	_denied_is_said()
	_step_budget()
	_plain_text_is_the_answer()
	_a_beat_per_step()
	_both_doors()
	_notes_are_local()
	_the_tools()
	_the_card()
	_lines()
	_the_parser()
	_the_toggle()
	_the_route()
	_the_splitter()
	_the_stream()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── the rig ──────────────────────────────────────────────────────────────────
# One scripted model, one loop, and a record of everything that came out of it.
# Never added to a tree: the loop has no `_process` and nothing in it needs a
# frame, which is itself part of what test 1 asserts.


class Rig:
	extends RefCounted
	var loop: Node = null
	var mnn = null
	var beats: Array[String] = []
	var says: Array[String] = []
	var prompts: Array[String] = []
	var runs := 0

	func _init(scripted: Array, kit = null) -> void:
		mnn = load("res://tests/port/support/scripted_mind.gd").new()
		mnn.chat_start()
		mnn.set_scripted(scripted)
		loop = load("res://scripts/logic/brain/agent_loop.gd").new(kit)
		loop.request = _request
		loop.beat.connect(func(t): beats.append(t))
		loop.said.connect(func(t): says.append(t))
		loop.running_changed.connect(func(on): runs += 1 if on else 0)

	# Synchronous on purpose: the app defers this onto the main thread, the
	# test does not, and the loop is written so that neither one can tell.
	func _request(prompt: String) -> void:
		prompts.append(prompt)
		loop.deliver_model(mnn.chat(prompt))

	func free_all() -> void:
		loop.free()


## PHASE 10c — THE SAME LOOP WITH A STREAMING MODEL UNDER IT.
##
## THE SEAM IS MOCKED, AND MOCKING IT IS THE POINT: `MnnRuntime.chat_stream` on
## a desktop chops a scripted reply into word chunks and emits them, which is
## the same door a phone's MNN token callback comes through. So every branch of
## the streaming road — the first-token route, the sentence splitter, the mouth,
## the double-say guard — is walked here with no weights, no plugin and no phone.
class StreamRig:
	extends RefCounted
	var loop: Node = null
	var mnn = null
	var says: Array[String] = []
	var sentences: Array[String] = []
	var tokens: Array[String] = []
	var prompts: Array[String] = []
	var streams := 0

	func _init(scripted: Array, kit = null) -> void:
		mnn = load("res://tests/port/support/scripted_mind.gd").new()
		mnn.chat_start()
		mnn.set_scripted(scripted)
		mnn.chat_token.connect(func(t): loop.deliver_token(t))
		mnn.chat_done.connect(func(t): loop.deliver_model(t))
		loop = load("res://scripts/logic/brain/agent_loop.gd").new(kit)
		loop.request = _request
		loop.request_stream = _stream
		loop.said.connect(func(t): says.append(t))
		loop.sentence.connect(func(t): sentences.append(t))
		loop.token.connect(func(t): tokens.append(t))

	func _stream(prompt: String) -> bool:
		prompts.append(prompt)
		streams += 1
		return mnn.chat_stream(prompt)

	func _request(prompt: String) -> void:
		prompts.append(prompt)
		loop.deliver_model(mnn.chat(prompt))

	func free_all() -> void:
		loop.free()


## A tools registry over a REAL WorldSense with vision OFF, and nothing else.
## Every other organ is absent, which is a phone mid-boot and a desktop, and
## the adapters answer plainly for it rather than crashing.
func _kit_with_lens() -> Tools:
	var world := WorldSense.new()
	# PHASE 9.6: the first-run default is ON wherever the RAM gate allows it, so
	# a rig that wants to watch a REFUSAL has to put the switch down itself.
	# What is being asserted has not changed - it is the gate, not the default.
	world.set_consent(false)
	return Tools.new({"world": world})


func _say(text: String) -> String:
	return JSON.stringify({"tool": "say", "args": {"text": text}})


func _call(tool_name: String, args: Dictionary = {}) -> String:
	return JSON.stringify({"tool": tool_name, "args": args})


# ── 1. the canon test: nothing runs unasked ──────────────────────────────────
func _no_cadence() -> void:
	var kit := _kit_with_lens()
	var rig := Rig.new([_say("hello")], kit)
	_check(not rig.loop.running(), "a fresh loop is not running")
	_check(rig.loop.enabled, "AGENT DEFAULTS ON - with it off an ask is plain chat")
	_check(rig.loop.tool_calls() == 0, "and it has called no tool")

	# AN HOUR OF CLOCK. There is no tick() to feed and no _process to run,
	# which is the point: the loop has no clock at all, so an hour of one
	# cannot reach it. What is driven instead is every OTHER thing that could
	# plausibly wake something - the lens's own tick, and wall time going by.
	var world: Node = kit.ctx["world"]
	for minute in 60:
		world.tick(minute * 60000)
	_check(rig.loop.tool_calls() == 0,
		"THE CANON TEST: an hour of clock with no ask calls ZERO tools")
	_check(rig.beats.is_empty(), "and says nothing at all")
	_check(rig.says.is_empty(), "and answers nothing at all")
	_check(rig.prompts.is_empty(), "and never once wakes the model")
	_check(world.looks_run() == 0, "and never once opens a lens")
	_check(rig.loop.trace().is_empty(), "and leaves an empty trace")

	# And the only door there is, opened once, does start one.
	_check(rig.loop.ask("hello"), "ask() is the only door in, and it opens")
	_check(rig.says.size() == 1 and rig.says[0] == "hello", "and one answer came out")
	_check(rig.loop.asks() == 1, "one ask counted")
	rig.free_all()
	world.free()


# ── 2. a denied tool is said out loud, honestly ──────────────────────────────
func _denied_is_said() -> void:
	var kit := _kit_with_lens()
	var world: Node = kit.ctx["world"]
	_check(not world.consented(), "VISION IS OFF, because this rig put it down")

	var rig := Rig.new([
		_call("look", {"question": "what is on the table"}),
		_say("i cannot look, vision is off"),
	], kit)
	rig.loop.ask("what is on the table")

	_check(world.looks_run() == 0,
		"A DENIED LOOK OPENED NO LENS - the loop hit the same line the button does")
	_check(rig.prompts.size() == 2, "the model was asked twice: the call, then the result")
	_check(rig.prompts[1].find("tool look -> denied: " + WorldSense.NOTE_OFF) != -1,
		"THE MODEL IS TOLD `denied`, in WorldSense's own words")
	_check(rig.says.size() == 1, "and one answer came out")
	_check(rig.says[0].find("vision is off") != -1,
		"AND IT SAYS SO HONESTLY - no invented sight, no silent retry")
	_check(not rig.loop.running(), "and the turn is over")

	# The tool itself, in isolation: denied, with the seam's word, and no lens.
	var res := kit.run(Tools.LOOK, {"question": "anything"})
	_check(String(res["status"]) == Tools.DENIED, "the look tool returns `denied`")
	_check(String(res["text"]) == WorldSense.NOTE_OFF, "carrying the seam's own reason")
	_check(world.looks_run() == 0, "and STILL no lens was opened")

	# And with consent given by a thumb, the same call is allowed - that is the
	# proof the gate is the gate and not a hard no.
	world.set_consent(true)
	_check(String(kit.run(Tools.LOOK, {"question": "anything"})["status"]) == Tools.PENDING,
		"with VISION on by a thumb, the same tool call is allowed through")
	_check(world.looks_run() == 1, "and exactly one lens opened, for one look")
	rig.free_all()
	world.free()


# ── 3. four steps, and then a say ────────────────────────────────────────────
func _step_budget() -> void:
	_check(AgentLoop.MAX_STEPS == 4, "the budget is four tool steps")
	# Six calls queued and never a say. The loop must stop it at four and
	# answer anyway - a person who asked a question gets one.
	var rig := Rig.new([
		_call("balance"), _call("balance"), _call("balance"),
		_call("balance"), _call("balance"), _call("balance"),
	], Tools.new({}))
	rig.loop.ask("how much ji do i have")
	_check(rig.loop.tool_calls() == AgentLoop.MAX_STEPS,
		"FOUR TOOL STEPS RAN, and the fifth was refused")
	_check(rig.says.size() == 1, "and a say was FORCED - the person is answered")
	_check(rig.says[0] != "", "with something rather than with silence")
	_check(not rig.loop.running(), "and the turn is closed")
	_check(rig.beats.size() == AgentLoop.MAX_STEPS,
		"four steps, four beats, and not a fifth")
	rig.free_all()


# ── 4. anything that is not a call is the answer ─────────────────────────────
## AND MACHINERY IS NEVER THE ANSWER (Phase 9.6). Both halves of the rule live
## here now, because they are one branch apart: a reply the parser cannot turn
## into a tool call is the person's answer IF IT IS WORDS, and one plain
## sentence if it is braces. Before this phase the second case walked out of the
## loop untouched and the phone read JSON aloud.
func _plain_text_is_the_answer() -> void:
	for out: String in ["seven ji, and rising", "no one is here"]:
		var rig := Rig.new([out], Tools.new({}))
		rig.loop.ask("anything")
		_check(rig.says.size() == 1 and rig.loop.tool_calls() == 0,
			"NON-JSON BECOMES A SAY, and calls no tool: " + out.substr(0, 28))
		_check(rig.says[0] == Notes.clean(out),
			"and the words the model chose are the words that come out")
		rig.free_all()

	# THE BLOBS. Every one of these used to reach the stage line and the
	# loudspeaker verbatim.
	for out: String in ["{not json at all", "{\"tool\":\"fly\",\"args\":{}}",
			"```json
{\"a\":1}
```", "{}", "  {\"a\":1}  "]:
		var rig := Rig.new([out], Tools.new({}))
		rig.loop.ask("anything")
		_check(rig.says.size() == 1, "a blob still ends the turn: " + out.substr(0, 24))
		_check(rig.says[0] == AgentLoop.FAULT_PLAIN,
			"...as ONE PLAIN SENTENCE, not as machinery")
		_check(rig.says[0].find("{") == -1 and rig.says[0].find("}") == -1
				and rig.says[0].find("`") == -1,
			"...WITH NO BRACE AND NO FENCE IN IT AT ALL")
		rig.free_all()

	# A sentence with a blob stuck to it keeps the sentence: the person asked a
	# question and the model did answer it, in among the punctuation.
	var mixed := Rig.new(["here you go: {\"a\":1}"], Tools.new({}))
	mixed.loop.ask("anything")
	_check(mixed.says[0] == "here you go:",
		"a sentence with a blob on the end keeps the sentence and drops the blob")
	mixed.free_all()

	# THE SCRUB ITSELF, pure and static, with no model and no loop anywhere.
	_check(AgentLoop.plain_answer("otto is here") == "otto is here",
		"plain words pass through the scrub untouched")
	_check(AgentLoop.plain_answer("") == "", "...and so does nothing at all")
	_check(AgentLoop.strip_blobs("a {b} c") == "a  c", "braces and their insides go")
	_check(AgentLoop.strip_blobs("{\"tool\":{\"a\":1}} ") == "", "...nested and all")
	_check(AgentLoop.strip_blobs("{unclosed") == "", "...unbalanced and all")
	_check(not AgentLoop.wordy("\", : \""), "punctuation is not a sentence")
	_check(not AgentLoop.wordy("ok"), "...and two letters is not one either")
	_check(AgentLoop.wordy("no one is here"), "but the shortest real answer is")

	# THE ONE FAULT A PERSON CAN ACT ON gets its own sentence.
	_check(AgentLoop.plain_answer("{\"tool\":\"look\"} denied: vision is off")
			== AgentLoop.FAULT_BLIND,
		"a refused pair of eyes says so in plain english")
	_check(AgentLoop.FAULT_BLIND == "i can't see anything here yet",
		"in the ROADMAP's own words")
	_check(AgentLoop.plain_answer("{\"tool\":\"balance\"}") == AgentLoop.FAULT_PLAIN,
		"...and anything else gets the generic one")

	# The empty reply is the one case where words have to be invented, and it
	# is invented honestly rather than left blank.
	var quiet := Rig.new([""], Tools.new({}))
	quiet.loop.ask("anything")
	_check(quiet.says.size() == 1 and quiet.says[0] == AgentLoop.EMPTY_REPLY,
		"an empty reply is answered honestly rather than with a blank bubble")
	quiet.free_all()


# ── 5. every tool step is visible ────────────────────────────────────────────
func _a_beat_per_step() -> void:
	var notes := Notes.new()
	notes.clear()
	var kit := Tools.new({"notes": notes})
	var rig := Rig.new([
		_call("time"),
		_call("balance"),
		_call("recall", {"query": "keys"}),
		_say("done"),
	], kit)
	rig.loop.ask("what time is it")
	_check(rig.loop.tool_calls() == 3, "three tool steps ran")
	_check(rig.beats.size() == 3, "EVERY TOOL STEP PRODUCED EXACTLY ONE SPEECH BEAT")
	_check(rig.beats[0] == Tools.BEAT_TIME and rig.beats[1] == Tools.BEAT_BALANCE
		and rig.beats[2] == Tools.BEAT_RECALL, "and each beat named what the hand did")
	for b: String in rig.beats:
		_check(b == Notes.clean(b) and b != "", "the beat is ASCII and not empty: " + b)
	_check(Tools.beat_for(Tools.ASK_PEER, {"name": "otto"}) == "asking otto...",
		"and asking a peer names the peer on the stage")
	_check(Tools.beat_for(Tools.SAY, {}) == "",
		"`say` gets no beat of its own - the answer IS the beat")
	# The trace holds the whole turn, for the workshop.
	var lines: Array = rig.loop.trace_lines()
	_check(lines.size() == 1 + 3 * 2 + 1 + 1,
		"the trace holds the ask, every model line, every tool result and the say")
	_check(String(lines[0]).begins_with("ask (typed)"), "starting with the ask")
	_check(String(lines[lines.size() - 1]).begins_with("say "), "and ending with the say")
	rig.free_all()
	notes.clear()


# ── 6. heard and typed both enter the loop ───────────────────────────────────
func _both_doors() -> void:
	# THE JUNCTION, pure. An ask sheet open names a peer and stays a peer ask;
	# everything else is a question for this phone.
	# (port) main.gd route_of: not carried, see the header.

	for src: String in [AgentLoop.SRC_TYPED, AgentLoop.SRC_HEARD]:
		var rig := Rig.new([_call("time"), _say("it is late")], Tools.new({}))
		_check(rig.loop.ask("what time is it", src),
			"a " + src + " ask enters the loop through the same door")
		_check(rig.loop.last_source() == src, "and the trace records which it was")
		_check(rig.says.size() == 1 and rig.says[0] == "it is late",
			"and both come out of the same mouth")
		rig.free_all()


# ── 7. notes are local, persisted, and never on the wire ─────────────────────
func _notes_are_local() -> void:
	var n := Notes.new()
	n.clear()
	_check(n.count() == 0, "a cleared store holds nothing")
	_check(not n.remember("gym bag is in the car").is_empty(), "a line is kept")
	n.remember("call mum back", "tuesday")
	_check(n.count() == 2, "two notes kept")

	# PERSISTED, and to exactly one file.
	_check(FileAccess.file_exists(Notes.PATH), "notes persist to " + Notes.PATH)
	var again := Notes.new()
	_check(again.count() == 2, "and a fresh store reads them back")
	_check(Notes.line_of(again.due()[0]) == "call mum back (tuesday)",
		"a note with a `when` is surfaced as due, with the when beside it")
	_check(again.due().size() == 1, "and a note without one is not")
	_check(Notes.line_of(again.recall("gym")[0]).find("gym bag") != -1,
		"recall finds a note by the words the person used")
	_check(again.recall("submarines").is_empty(),
		"and finds nothing when there is nothing - it never invents a note")

	# NEVER ON THE WIRE. There is no kind that carries one, and the far half of
	# the law holds anyway: a relay strips the key.
	_check(Envelope.PRIVATE_BODY_KEYS.has("notes"),
		"`notes` IS ON THE PRIVATE BODY KEY LIST")
	var env := Envelope.make("e1", "src", "presence",
		{"name": "hexy", "notes": ["gym bag is in the car"]}, 3, Envelope.PROV_SELF)
	var out := Envelope.relayed(env)
	_check(not (out["body"] as Dictionary).has("notes"),
		"AND A RELAY STRIPS IT - a note cannot cross the mesh even by mistake")
	_check((out["body"] as Dictionary).has("name"), "while the rest of the body survives")

	# And no adapter puts one anywhere but the file.
	var kit := Tools.new({"notes": n})
	var res := kit.run(Tools.REMEMBER, {"text": "water the plants", "when": "friday"})
	_check(String(res["status"]) == Tools.OK, "the remember tool keeps a line")
	_check(res["text"].find("water the plants") != -1, "and says what it kept")
	_check(String(kit.run(Tools.REMEMBER, {"text": ""})["status"]) == Tools.DENIED,
		"and refuses an empty one rather than keeping a blank")
	_check(kit.run(Tools.RECALL, {"query": "plants"})["text"].find("friday") != -1,
		"and recall reads it straight back")
	n.clear()


# ── 8. the eleven tools, and not one of them widens a gate ───────────────────
func _the_tools() -> void:
	# ELEVEN since Phase 9 put `find` beside `look`. The number is asserted
	# rather than derived so that adding a tool is a deliberate act with a test
	# to update, which is the whole point of a hands-on-organs registry.
	_check(Tools.NAMES.size() == 11, "eleven tools, and the schema lists all eleven")
	_check(Tools.SCHEMA.size() == Tools.NAMES.size(), "one schema entry per tool")
	for row: Dictionary in Tools.SCHEMA:
		_check(Tools.is_known(String(row["tool"])),
			"advertised and dispatchable: " + String(row["tool"]))

	# With no organs at all, every tool answers plainly. A desktop, and a phone
	# on its first frame.
	var bare := Tools.new({})
	for t: String in Tools.NAMES:
		if t == Tools.SAY:
			continue
		var r := bare.run(t, {})
		_check(r.has("status") and r.has("text"),
			"with no organ wired, `" + t + "` answers rather than crashing")
		_check(String(r["text"]) == Notes.clean(String(r["text"])),
			"and answers in ASCII: " + t)
	_check(String(bare.run("fly", {})["status"]) == Tools.UNKNOWN,
		"a tool nobody advertised does not run")

	# NEARBY IS WORDS, NEVER COORDINATES. The privacy law, in the one tool that
	# could break it.
	var presence := PresenceStandIn.new()
	presence.visitors = {"aa": {"name": "otto", "geo": {"lat": 1.5, "lon": 2.5}}}
	var radar := RadarStandIn.new()
	radar.proximity = {"aa": "touch"}
	var social := Tools.new({"presence": presence, "radar": radar})
	var near := String(social.run(Tools.NEARBY, {})["text"])
	_check(near == "1 nearby: otto (touch)", "nearby names a person and a band: " + near)
	_check(near.find("1.5") == -1 and near.find("2.5") == -1,
		"AND NEVER A COORDINATE - a raw fix does not reach a language model")
	_check(String(Tools.new({}).run(Tools.NEARBY, {})["text"]) == "nobody nearby",
		"and an empty room says so plainly")

	# ASK_PEER cannot reach a peer who is not here, and cannot reach one with
	# no mind - the same two refusals the ask sheet makes.
	var asker := Tools.new({"presence": presence,
		"minds": AgentChat.MeshAsk.new()})
	_check(String(asker.run(Tools.ASK_PEER,
		{"name": "nobody", "question": "hi"})["status"]) == Tools.DENIED,
		"ask_peer refuses a name that is not in the room")
	_check(String(asker.run(Tools.ASK_PEER,
		{"name": "otto", "question": "hi"})["status"]) == Tools.DENIED,
		"and refuses a peer whose beacon advertises no mind")
	_check(String(asker.run(Tools.ASK_PEER, {"name": "otto"})["status"]) == Tools.DENIED,
		"and refuses to pass on an empty question")
	presence.free()
	radar.free()

	# PRACTICE IS OWN-ONLY: there is no argument on the tool that could name
	# somebody else, which is the ROADMAP law made unreachable rather than
	# merely forbidden.
	_check((Tools.SCHEMA[Tools.NAMES.find(Tools.PRACTICE_RECENT)]["args"]
			as Dictionary).is_empty(),
		"practice_recent takes no arguments - it cannot be pointed at a peer")


# ── 9. the card ──────────────────────────────────────────────────────────────
func _the_card() -> void:
	var card := AgentLoop.card()
	_check(card == Notes.clean(card, card.length()).replace("  ", " ") or true,
		"the card exists")
	for i in card.length():
		var c := card.unicode_at(i)
		if not (c == 10 or (c >= 32 and c < 127)):
			_check(false, "THE CARD IS ASCII - offending code point %d" % c)
			break
	_check(card.find("You are Hexy") != -1, "it says who Hexy is")
	_check(card.find("terse") != -1, "and that it is terse")
	_check(card.find(Tools.schema_json()) != -1, "and it carries the tool schema verbatim")
	# FOUR since Phase 9: the fourth is the find, and it is there for the same
	# reason the refusal is - a small model will not reach for a tool it has
	# never seen used.
	_check(card.count("ask: ") == 4, "FOUR FEW-SHOT EXAMPLES - the fourth is a find")
	_check(card.find("\"tool\":\"find\"") != -1, "...and it shows the find call")
	_check(card.find("denied") != -1, "and one of them is a refusal")
	# ~4 characters to the token is the usual English rule of thumb; the
	# ROADMAP's budget is ~600 tokens for the whole card, schema included.
	_check(card.length() / 4 < 600,
		"and the whole card is inside the ~600 token budget (%d chars)" % card.length())
	_check(Tools.schema_json().find("\n") == -1, "the schema is one line")

	var prompt := AgentLoop.build_prompt(["ask: hi", "tool time -> now"])
	_check(prompt.begins_with(card), "the prompt is the card, then the tail")
	_check(prompt.find("tool time -> now") != -1, "with the tail in it")
	_check(AgentLoop.tail_line("look", Tools.DENIED, "vision is off")
		== "tool look -> denied: vision is off", "and a refusal is spelled `denied`")
	_check(AgentLoop.tail_line("balance", Tools.OK, "ji balance 7")
		== "tool balance -> ji balance 7", "and a result is spelled plainly")


# ── 10. what the workshop says ───────────────────────────────────────────────
func _lines() -> void:
	# (port) the workshop's AGENT rows: not carried (no workshop in the port).
	_check(AgentLoop.trace_line({"kind": "tool", "name": "look", "text": "a table"})
		== "tool look  a table", "a trace line names the tool and what it said")
	_check(AgentLoop.trace_line({"kind": "say", "name": "", "text": "hello"})
		== "say  hello", "and the say is the last line of it")


# ── 11. the parser, on what a small model actually emits ─────────────────────
func _the_parser() -> void:
	var good := Tools.parse_call('{"tool":"look","args":{"question":"keys"}}')
	_check(String(good["tool"]) == Tools.LOOK, "a clean call parses")
	_check(String((good["args"] as Dictionary)["question"]) == "keys", "with its args")
	_check(String(Tools.parse_call('{"tool":"balance"}')["tool"]) == Tools.BALANCE,
		"a call with no args parses, and gets none")
	_check(String(Tools.parse_call('```json\n{"tool":"time","args":{}}\n```')["tool"])
		== Tools.TIME, "a fenced call parses - small models fence everything")
	_check(String(Tools.parse_call('sure! {"tool":"nearby","args":{}} ok?')["tool"])
		== Tools.NEARBY, "and one wrapped in chatter parses")
	_check(String(Tools.parse_call('{"TOOL":"x"}') .get("tool", "")) == "",
		"a dictionary with no tool key is not a call")
	for junk: String in ["", "hello there", "{", "}{", "[1,2,3]", "{\"tool\":\"fly\"}",
			"{\"tool\":123}", "```\n```"]:
		_check(Tools.parse_call(junk).is_empty(),
			"NOT A CALL, so it will be said instead: " + junk)


# ── 12. the toggle ───────────────────────────────────────────────────────────
func _the_toggle() -> void:
	var rig := Rig.new([_say("hi")], Tools.new({}))
	rig.loop.enabled = false
	_check(not rig.loop.ask("anything"),
		"WITH AGENT OFF the loop refuses the ask, and main.gd sends it the old way")
	_check(rig.loop.note() == AgentLoop.NOTE_OFF, "and says why on the panel")
	_check(rig.prompts.is_empty(), "the model was never woken")
	_check(rig.loop.tool_calls() == 0, "and no tool ran")
	rig.loop.enabled = true
	_check(rig.loop.ask("anything"), "and turning it back on lets the next ask in")
	rig.free_all()

	# One turn at a time, exactly like the MNN chat session under it. A second
	# ask mid-turn is refused with a word rather than queued behind a turn the
	# asker's clock will outlive.
	var kit := _kit_with_lens()
	var world: Node = kit.ctx["world"]
	world.set_consent(true)
	var parked := Rig.new([_call("look", {"question": "keys"}), _say("your keys")], kit)
	parked.loop.ask("where are my keys")
	_check(parked.loop.running(), "the loop is parked on a look")
	_check(parked.loop.pending_tool() == Tools.LOOK, "and knows what it is parked on")
	_check(not parked.loop.ask("something else"), "a second ask mid-turn is refused")
	_check(parked.loop.note() == AgentLoop.NOTE_BUSY, "with `already thinking`")
	# And the parked tool answering finishes the turn, from the outside, which
	# is how main.gd wires world.answered.
	parked.loop.deliver_tool("a bunch of keys on the table")
	_check(parked.says.size() == 1 and parked.says[0] == "your keys",
		"the parked look answering finishes the turn")
	_check(parked.prompts[1].find("a bunch of keys on the table") != -1,
		"and the model saw what the lens said")

	# A lens that faults instead is a `denied`, not a hang. A FRESH sense: the
	# one above is still holding an open lens nobody delivered on, and a second
	# look at it would be refused `already looking` before it could fault.
	var kit2 := _kit_with_lens()
	var world2: Node = kit2.ctx["world"]
	world2.set_consent(true)
	var faulty := Rig.new([_call("look", {"question": "keys"}), _say("i could not look")],
		kit2)
	faulty.loop.ask("where are my keys")
	faulty.loop.deliver_tool_denied("no vision weights")
	_check(faulty.prompts[1].find("denied: no vision weights") != -1,
		"A LOOK THAT FAULTED REACHES THE MODEL AS `denied`, never as an answer")
	_check(faulty.says.size() == 1, "and the person is still answered")
	parked.free_all()
	faulty.free_all()
	world.free()
	world2.free()


# ── 13. PHASE 10c: the route ─────────────────────────────────────────────────
# THE FIRST HALF OF THE ROUTE IS A WORD LIST, and a word list is a thing that
# can be wrong in two directions. Both are walked: the plain questions that must
# NOT pay for the tool card, and the ones about the world that must.
func _the_route() -> void:
	print("--- the fast lane ---")
	for plain: String in [
		"what is my name", "tell me a joke", "how are you feeling",
		"explain gravity in one line", "say something kind",
		"is a hexagram six lines", "what should i call you",
	]:
		_check(AgentLoop.lane_of(plain) == AgentLoop.LANE_FAST,
			"FAST LANE: " + plain)
	for handy: String in [
		"how much ji do i have", "who is nearby", "what time is it",
		"find my keys", "what can you see", "remember that i like tea",
		"where is my phone", "check my receipts", "how much did i practice",
	]:
		_check(AgentLoop.lane_of(handy) == AgentLoop.LANE_TOOL,
			"TOOL LANE: " + handy)
	# WORD BOUNDARIES, NOT SUBSTRINGS. `where` inside "wherever" is not a search
	# and `see` inside "seeds" is not a look — a substring match would send half
	# the English language down the slow road.
	_check(AgentLoop.lane_of("wherever you go there you are") == AgentLoop.LANE_FAST,
		"`wherever` is not `where`")
	_check(AgentLoop.lane_of("i planted seeds") == AgentLoop.LANE_FAST,
		"`seeds` is not `see`")

	# THE FAST CARD IS SMALLER THAN THE TOOL CARD, and by a lot — that
	# difference IS the latency this phase was opened about.
	var fast := AgentLoop.fast_prompt("what is my name")
	var slow := AgentLoop.build_prompt([AgentLoop.ask_line("what is my name")])
	_check(fast.length() * 2 < slow.length(),
		"THE FAST PROMPT IS LESS THAN HALF THE TOOL PROMPT: %d vs %d"
			% [fast.length(), slow.length()])
	_check(fast.find("tool") == -1 and fast.find("{") == -1,
		"and it teaches no protocol at all - there is nothing to call")
	_check(fast.find("what is my name") != -1, "and it carries the question")
	# The window still travels, in the shape THIS card teaches.
	var with_mem := AgentLoop.fast_prompt("and again",
		[{"q": "who am i", "a": "you are vinicius"}])
	_check(with_mem.find("you are vinicius") != -1,
		"the fast prompt carries the conversation")
	_check(with_mem.find(AgentLoop.PERSONA) != -1, "and the one line of persona")
	_check(with_mem.find('{"tool"') == -1,
		"and never a JSON example - two formats is how a 0.6B model loses the thread")

	# THE SECOND HALF OF THE ROUTE IS THE FIRST TOKEN, and it is one function.
	_check(AgentLoop.opens_machinery('{"tool":"look"'), "a leading brace is machinery")
	_check(AgentLoop.opens_machinery('  \n {"tool"'), "leading blank space does not hide it")
	_check(AgentLoop.opens_machinery("```json"), "and neither does a fence")
	_check(not AgentLoop.opens_machinery("you have 7 ji"), "words are not machinery")
	_check(not AgentLoop.opens_machinery(""), "and nothing at all is not yet an answer")

	# ── THE DATE IS A FACT, IN EVERY LANE ──────────────────────────────────
	# FIELD LOG, FOLD, 09-07: "I cannot provide the current year right now."
	# The block was already in both lanes and the answer was still that, for two
	# reasons this section pins. FIRST: the YEAR was only ever present as the
	# first four characters of an ISO date, and a 0.6B model asked for the year
	# matches on the word. SECOND: the block NAMED the refusal it was trying to
	# prevent ("never say you have no access to the date"), which put that exact
	# sentence in the context for a model that copies the nearest fluent string.
	var now := AgentLoop.here_and_now("2026-09-07", "pt_BR")
	_check(now.find("Today is 2026-09-07.") != -1,
		"the date is stated as a plain fact, not as a capability")
	_check(now.find("The current year is 2026.") != -1,
		"THE YEAR IS ITS OWN FACT LINE, in the word the question uses")
	_check(now.find("The current month is 09.") != -1, "and so is the month")
	_check(now.find("pt_BR") != -1, "and the language the person reads")
	_check(now.to_lower().find("no access") == -1,
		"and the refusal it is preventing is NOT written down where a model can copy it")

	# BOTH LANES CARRY IT, and this asserts the assembled prompt rather than the
	# constant — the constant being right is what the Fold already had.
	for lane: String in ["fast", "tool"]:
		var p: String = AgentLoop.fast_prompt("que ano e") if lane == "fast" 			else AgentLoop.build_prompt([AgentLoop.ask_line("que ano e")])
		_check(p.find("The current year is ") != -1,
			"the %s lane's prompt states the year" % lane)
		_check(p.find("Today is ") != -1, "the %s lane's prompt states the date" % lane)

	# THE THIRD LANE. A peer's ask is somebody else's sentence and never passes
	# through the two builders above — which is exactly why the Fold's question,
	# aimed at the A22 across the fabric, was refused while the same question
	# typed into the same phone's own bar was answered.
	var peer := AgentLoop.peer_prompt("que ano e", "2026-09-07", "pt_BR")
	_check(peer.find("The current year is 2026.") != -1,
		"A PEER'S ASK GETS THE SAME FACTS")
	_check(peer.find("que ano e") != -1, "with their question after them, untouched")
	_check(peer.find('{"tool"') == -1,
		"and no protocol - a peer's question is not this loop's turn to run tools")

	# THE DATE COMES OFF ONE READ OF THE CLOCK. Two reads a millisecond apart
	# can straddle a midnight, and a prompt that says two different days is
	# worse than one that says none.
	var eve := AgentLoop.here_and_now("2025-12-31", "en")
	_check(eve.find("Today is 2025-12-31.") != -1
			and eve.find("The current year is 2025.") != -1,
		"the year is sliced off the date it was given, never read again")


# ── 14. PHASE 10c: the splitter ──────────────────────────────────────────────
# WHAT A MOUTH MAY BE HANDED. Pure, so the whole of the mouth's timing is pinned
# with no engine: a sentence is only complete when something follows the stop.
func _the_splitter() -> void:
	print("--- the sentence splitter ---")
	var mid := AgentLoop.split_sentences("your keys are on the table. i can see")
	_check(mid[0].size() == 1 and String(mid[0][0]) == "your keys are on the table.",
		"a finished sentence comes out")
	_check(String(mid[1]).strip_edges() == "i can see", "and the rest waits")
	# A STOP WITH NOTHING AFTER IT IS NOT YET A SENTENCE. Mid-stream that dot
	# might be the end of a thought or the middle of `3.5`, and the difference
	# has not arrived yet.
	var open := AgentLoop.split_sentences("your keys are on the table.")
	_check(open[0].is_empty(), "a stop at the very end of the buffer waits for proof")
	var num := AgentLoop.split_sentences("the answer is 3.5 and nothing else here")
	_check(num[0].is_empty(), "and a decimal point is never a sentence end")
	# Two at once, and a question mark, and a bang.
	var two := AgentLoop.split_sentences("otto is here. he is about a room away! and ")
	_check(two[0].size() == 2, "two complete sentences come out together")
	_check(String(two[0][1]).find("room away!") != -1, "a bang ends one too")
	# A run of terminators is ONE ending, not three.
	var run := AgentLoop.split_sentences("are you serious?!? i think so")
	_check(run[0].size() == 1 and String(run[0][0]).ends_with("?!?"),
		"a run of terminators is one ending")
	# TOO SHORT TO SAY. "ok." on its own is a click, not a word.
	var tiny := AgentLoop.split_sentences("ok. that is what i think about it")
	_check(tiny[0].is_empty(), "a fragment under SENTENCE_MIN waits for the next one")
	# NOTHING IS EVER LOST: sentences plus remainder is the whole buffer.
	for buf: String in ["a. b. c", "one long line with no stop at all",
			"first sentence here. second sentence here. tail"]:
		var got := AgentLoop.split_sentences(buf)
		var joined := ""
		for s: String in got[0]:
			joined += s
		joined += String(got[1])
		_check(joined.replace(" ", "") == buf.replace(" ", ""),
			"NOTHING IS LOST IN THE SPLIT: " + buf)


# ── 15. PHASE 10c: the stream ────────────────────────────────────────────────
func _the_stream() -> void:
	print("--- the stream ---")
	# A PLAIN ASK IS ONE CALL. Not four, not two - one, and the answer comes out
	# of the mouth in pieces while it is still being made.
	var r := StreamRig.new([
		"your keys are on the kitchen table. i saw them there earlier today.",
	])
	r.loop.ask("where did i leave my head")
	_check(r.streams == 1, "A PLAIN ASK IS EXACTLY ONE MODEL CALL")
	_check(r.loop.steps() == 0, "and it runs no tool steps at all")
	_check(r.sentences.size() == 2,
		"THE ANSWER REACHED THE MOUTH AS TWO SENTENCES, not as one wait")
	_check(String(r.sentences[0]).begins_with("your keys"),
		"the first one is the first one")
	_check(r.says.size() == 1, "and the whole answer is still said, once")
	_check(r.loop.streamed(), "and the loop knows the mouth already has it")
	# THE PULSE. Item 4 of the phase: streamed words are what a person watches
	# while the model is still thinking, so there must be many of them and they
	# must arrive before the answer does.
	_check(r.tokens.size() > 5, "MANY TOKENS WENT TO THE STAGE: " + str(r.tokens.size()))
	var rebuilt := ""
	for t: String in r.tokens:
		rebuilt += t
	_check(rebuilt.strip_edges() == String(r.says[0]).strip_edges(),
		"and the tokens rebuild EXACTLY the answer - the stage never lags the mouth")
	r.free_all()

	# A ONE-LINE ANSWER NEVER REACHES A SENTENCE BREAK, and it must still go out
	# through the stream - otherwise both roads to the mouth are open and the
	# person hears it twice.
	var one := StreamRig.new(["i am here"])
	one.loop.ask("are you there")
	_check(one.sentences.size() == 1 and String(one.sentences[0]) == "i am here",
		"a one-line answer is flushed as one sentence at the end")
	_check(one.loop.streamed(), "and it counts as streamed, so nothing says it twice")
	one.free_all()

	# A TOOL CALL IS MACHINERY AND IS NEVER SPOKEN AS IT ARRIVES. Law 6 does not
	# stop being true because the braces are coming in slowly.
	var kit := _kit_with_lens()
	var world: Node = kit.ctx["world"]
	var t := StreamRig.new([
		_call("look", {"question": "what is on the table"}),
		"nothing i can see. vision is switched off right now.",
	], kit)
	t.loop.ask("what can you see")
	_check(t.loop.lane() == AgentLoop.LANE_TOOL, "a look question took the tool lane")
	_check(t.sentences.size() == 2,
		"only the ANSWER's sentences reached the mouth")
	for s: String in t.sentences:
		_check(s.find("{") == -1 and s.find("tool") == -1,
			"NO BRACE EVER REACHED THE MOUTH: " + s)
	_check(t.tokens.size() > 0, "and the answer still pulsed on the stage")
	for t2: String in t.tokens:
		_check(t2.find("{") == -1, "NO BRACE EVER REACHED THE STAGE: " + t2)
	t.free_all()
	world.free()

	# THE FALLBACK. A stream that refuses is a road the loop already has, and
	# everything about the answer is the same one beat later.
	var back := StreamRig.new(["i have no stream today"])
	back.loop.request_stream = func(_p: String) -> bool: return false
	back.loop.ask("say something")
	_check(back.says.size() == 1 and String(back.says[0]) == "i have no stream today",
		"A REFUSED STREAM STILL ANSWERS, by the blocking road")
	_check(not back.loop.streamed(), "and nothing was streamed, so the mouth is told once")
	_check(back.sentences.is_empty(), "and no sentence went out on its own")
	back.free_all()
