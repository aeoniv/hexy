extends SceneTree
## THE TURN MACHINE, PINNED HEADLESS — Phase 10a's Done-when, line by line.
##
## Everything here runs with no microphone, no camera, no weights and no second
## phone, because every door in `turn_machine.gd` is an EVENT and every clock in
## it is a parameter. That is the whole reason the FSM was pulled out of main.gd
## into a file of its own: the turn used to be six flags spread across four
## nodes, and six flags across four nodes cannot be walked.
##
## What is asserted, in the ROADMAP's order:
##   1. EVERY STATE HAS AN EXIT, and every listed exit is really taken,
##   2. EVERY TRANSITION IS WALKED — the whole graph, both the ordinary road
##      and every terminal one,
##   3. THE WATCHDOG FIRES, in all four lanes, and lands on `idle`,
##   4. A PARKED ANSWER IS IMPOSSIBLE: `answer_ready` is proven to have landed
##      BEFORE `on_answer` returned, which is what "push, never park" means,
##   5. FIND RUNS TWICE IN A ROW, in the machine and in WorldSense itself,
##   6. THE PROMPT CONTAINS THE PRIOR EXCHANGE, which is why TALK answers stop
##      being greeting-shaped,
##   7. partials keep `listening` alive and never start a turn,
##   8. the machine commands nothing — the file has no node reference in it.
## Prints === ALL PASS === or fails.

## (port batch 7) ix64-hexy tests/fsm_smoke.gd, paths only; the scripted fake is
## tests/port/support/scripted_mind.gd (the port's runtime has no mock).
const Turn = preload("res://scripts/logic/brain/turn_machine.gd")
const AgentLoop = preload("res://scripts/logic/brain/agent_loop.gd")
const Tools = preload("res://scripts/logic/brain/tools.gd")
const MnnRuntime = preload("res://tests/port/support/scripted_mind.gd")
const WorldSense = preload("res://scripts/logic/brain/world_sense.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 170
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_the_table()
	_the_whole_graph()
	_no_state_without_an_exit()
	_the_watchdog()
	_never_parked()
	_find_rearms()
	_find_rearms_in_the_eye()
	_partials_keep_it_alive()
	_the_window()
	_commands_nothing()
	_the_fast_mouth()
	_no_turn_dies_quiet()
	_the_watchdog_does_not_requeue()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr(_fails, " FAILED")
	quit(0 if _fails == 0 else 1)


# -- 1. the table -------------------------------------------------------------


func _the_table() -> void:
	print("--- budgets ---")
	_check(Turn.STATES.size() == 4, "four states and no fifth")
	_check(Turn.budget_of(Turn.IDLE) == 0,
		"IDLE HAS NO BUDGET — idle is the exit, so no clock runs there")
	for s: String in [Turn.LISTENING, Turn.THINKING, Turn.SPEAKING]:
		_check(Turn.budget_of(s) > 0, s + " carries a budget")
	# The listening budget must outlast VoiceSense's own ear watchdog, or the
	# FSM would cancel a turn the ear was about to finish properly.
	const VOICE_MAX_LISTEN := 15000
	_check(Turn.LISTEN_MS > VOICE_MAX_LISTEN,
		"the listening budget sits ABOVE VoiceSense's own 15 s ear watchdog")
	# PHASE 11 — THE FIND LANE HAS NO BUDGET, and the zero is the assertion.
	# Finding is open-ended: minutes, not a minute, ended by the visible chip and
	# by nothing on a clock. `budget_of(IDLE)` has spelled "no clock runs here"
	# as 0 since Phase 10a, and this is the same spelling in the same file.
	_check(Turn.FIND_MS == 0,
		"THE FIND LANE HAS NO BUDGET — finding runs for minutes")
	_check(Turn.budget_of("nonsense") == 0, "an unknown state has no clock")


# -- 2. every transition ------------------------------------------------------


class Watcher:
	var seen: Array = []
	var answers: Array = []
	var lives: Array = []
	var dogs: Array = []
	var finds: Array = []
	## PHASE 10c. Sentences the mouth was handed while the mind was still going.
	var sentences: Array = []

	func attach(m: Node) -> void:
		m.sentence_ready.connect(func(t: String): sentences.append(t))
		m.state_changed.connect(func(f: String, t: String): seen.append(f + ">" + t))
		m.answer_ready.connect(func(t: String): answers.append(t))
		m.listening_live.connect(func(t: String): lives.append(t))
		m.watchdog.connect(func(s: String): dogs.append(s))
		m.finding_changed.connect(func(on: bool, t: String, w: String):
			finds.append(("+" if on else "-") + t + ":" + w))

	func took(edge: String) -> bool:
		return seen.has(edge)


func _make() -> Array:
	var m: Node = Turn.new()
	var w := Watcher.new()
	w.attach(m)
	return [m, w]


func _the_whole_graph() -> void:
	print("--- the whole graph ---")
	# THE ORDINARY ROAD, spoken end to end: a thumb on TALK, a partial, a final,
	# an answer, a mouth that closes.
	var rig := _make()
	var m: Node = rig[0]
	var w: Watcher = rig[1]
	_check(m.state() == Turn.IDLE, "a fresh machine is idle")
	m.on_ear(true, 1000)
	_check(m.state() == Turn.LISTENING, "idle -> listening on an open ear")
	m.on_partial("where are my", 1200)
	_check(m.state() == Turn.LISTENING, "a partial holds listening")
	m.on_heard("where are my keys", 1400)
	_check(m.state() == Turn.THINKING,
		"THE FINAL FIRES THINKING AT ONCE — no waiting for the ear to close")
	# The recognizer reports the close AFTER the final. It must not cancel the
	# turn the final just started; this is the ordering bug the phase named.
	m.on_ear(false, 1450)
	m.on_listen_ended("ok", 1460)
	_check(m.state() == Turn.THINKING,
		"and the ear closing a moment later does NOT cancel it")
	m.on_answer("on the shelf", 1900)
	_check(m.state() == Turn.SPEAKING, "thinking -> speaking on an answer")
	m.on_speaking(true, 1910)
	_check(m.state() == Turn.SPEAKING, "the mouth opening keeps it there")
	m.on_speaking(false, 3000)
	_check(m.state() == Turn.IDLE, "speaking -> idle when the mouth closes")
	_check(w.took("idle>listening") and w.took("listening>thinking")
		and w.took("thinking>speaking") and w.took("speaking>idle"),
		"THE WHOLE ORDINARY ROAD WAS WALKED, edge by edge")
	_check(m.turns() == 1 and m.answers() == 1, "one turn, one answer")

	# THE HEARD-NOTHING ROAD. `no_match`, `no_speech`, a missing pack.
	var r2 := _make()
	var m2: Node = r2[0]
	var w2: Watcher = r2[1]
	m2.on_ear(true, 0)
	m2.on_listen_ended("no_match", 500)
	_check(m2.state() == Turn.IDLE and w2.took("listening>idle"),
		"listening -> idle when the ear ends with nothing heard")
	# And the same road by the other door: the ear simply closes.
	m2.on_ear(true, 600)
	m2.on_ear(false, 700)
	_check(m2.state() == Turn.IDLE, "and again when the ear just closes")

	# THE TYPED ROAD. No ear at all: the loop starts running and that is the
	# turn beginning.
	var r3 := _make()
	var m3: Node = r3[0]
	var w3: Watcher = r3[1]
	m3.on_thinking(true, 0)
	_check(m3.state() == Turn.THINKING and w3.took("idle>thinking"),
		"A TYPED ASK ENTERS THINKING DIRECTLY — idle -> thinking, no ear")
	m3.on_thinking(false, 100)
	_check(m3.state() == Turn.THINKING,
		"and the loop STOPPING is not a road home: the answer comes after it")
	m3.on_answer("seven ji", 200)
	m3.on_speaking(false, 300)
	_check(m3.state() == Turn.IDLE, "the typed turn ends at the mouth, like any other")

	# THE EMPTY ANSWER. A road home rather than a state with nothing in it.
	var r4 := _make()
	var m4: Node = r4[0]
	var w4: Watcher = r4[1]
	m4.on_thinking(true, 0)
	m4.on_answer("", 10)
	_check(m4.state() == Turn.IDLE and w4.answers.is_empty(),
		"an EMPTY answer goes home and is never pushed at a person")

	# ABANDON, from every non-idle state.
	for from: String in [Turn.LISTENING, Turn.THINKING, Turn.SPEAKING]:
		var r5 := _make()
		var m5: Node = r5[0]
		match from:
			Turn.LISTENING: m5.on_ear(true, 0)
			Turn.THINKING: m5.on_thinking(true, 0)
			Turn.SPEAKING: m5.on_speaking(true, 0)
		_check(m5.state() == from, "abandon rig sits in " + from)
		m5.abandon("tree", 50)
		_check(m5.state() == Turn.IDLE, "abandon takes " + from + " home")
		m5.free()

	# A THUMB ON TALK SUPERSEDES A TURN, from anywhere.
	var r6 := _make()
	var m6: Node = r6[0]
	var w6: Watcher = r6[1]
	m6.on_thinking(true, 0)
	m6.on_ear(true, 10)
	_check(m6.state() == Turn.LISTENING and w6.took("thinking>listening"),
		"A THUMB ON TALK SUPERSEDES THINKING — there is one microphone")
	m6.on_answer("late", 20)
	m6.on_speaking(false, 30)
	m6.on_ear(true, 40)
	_check(m6.state() == Turn.LISTENING, "and it supersedes speaking too")

	m.free()
	m2.free()
	m3.free()
	m4.free()
	m6.free()


# -- 3. no state without an exit ---------------------------------------------


func _no_state_without_an_exit() -> void:
	print("--- no state without an exit ---")
	for s: String in Turn.STATES:
		_check(not Turn.exits_of(s).is_empty(), s + " declares at least one exit")
	# THE DECLARATION IS NOT THE PROOF. Every non-idle state is put into, and
	# then taken out of, by EVERY road it claims to have — including the
	# watchdog, which is asserted for real below.
	for s: String in [Turn.LISTENING, Turn.THINKING, Turn.SPEAKING]:
		for road: String in Turn.exits_of(s):
			var rig := _make()
			var m: Node = rig[0]
			match s:
				Turn.LISTENING: m.on_ear(true, 0)
				Turn.THINKING: m.on_thinking(true, 0)
				Turn.SPEAKING: m.on_speaking(true, 0)
			match road:
				"final": m.on_heard("something", 10)
				"listen_ended": m.on_listen_ended("no_match", 10)
				"answer": m.on_answer("a line", 10)
				# PHASE 10c: thinking's new exit. The FIRST token of a streamed
				# answer ends it — the whole point of the phase, walked here by
				# the same generic road as every other exit.
				"first_token": m.on_token("the", 10)
				"mouth_closed": m.on_speaking(false, 10)
				"abandon": m.abandon("test", 10)
				"watchdog": m.tick(10 + Turn.budget_of(s) + 1)
			_check(m.state() != s,
				"%s really leaves by `%s`" % [s, road])
			m.free()


# -- 4. the watchdog ----------------------------------------------------------


func _the_watchdog() -> void:
	print("--- the watchdog ---")
	for s: String in [Turn.LISTENING, Turn.THINKING, Turn.SPEAKING]:
		var rig := _make()
		var m: Node = rig[0]
		var w: Watcher = rig[1]
		match s:
			Turn.LISTENING: m.on_ear(true, 0)
			Turn.THINKING: m.on_thinking(true, 0)
			Turn.SPEAKING: m.on_speaking(true, 0)
		var b: int = Turn.budget_of(s)
		m.tick(b)
		_check(m.state() == s, s + " is left alone AT its budget")
		m.tick(b + 1)
		_check(m.state() == Turn.IDLE, "and FORCED HOME one millisecond past it")
		_check(w.dogs == [s], "the watchdog named the state it was stuck in: " + s)
		_check(m.watchdogs() == 1, "and counted it once")
		# It fires ONCE. A machine that is already home has nothing to force.
		m.tick(b + 100000)
		_check(m.watchdogs() == 1, "and never again while it is idle")
		m.free()
	# THE PARALLEL LANE HAS ITS OWN.
	var rig2 := _make()
	var m2: Node = rig2[0]
	var w2: Watcher = rig2[1]
	m2.on_find_changed(true, "bottle", "", 0)
	m2.tick(600000)
	_check(m2.finding(), "TEN MINUTES OF CLOCK LEAVES A FIND RUNNING")
	m2.tick(3600000)
	_check(m2.finding() and w2.dogs.is_empty(),
		"AND SO DOES AN HOUR — no watchdog can end a find any more")
	_check(m2.find_ends() == 0, "nothing ended it, so nothing was counted")
	# The visible road out still works, and it is the only one.
	m2.on_find_changed(false, "bottle", "stopped", 3600001)
	_check(not m2.finding() and m2.find_ends() == 1,
		"the stop chip is what ends a find, and it counts once")
	m2.free()
	# AN IDLE MACHINE IS NEVER TOUCHED, however long the clock runs. One hour.
	var rig3 := _make()
	var m3: Node = rig3[0]
	var w3: Watcher = rig3[1]
	for i in 3600:
		m3.tick(i * 1000)
	_check(m3.state() == Turn.IDLE and w3.dogs.is_empty() and w3.seen.is_empty(),
		"AN HOUR OF CLOCK AGAINST AN IDLE MACHINE DOES NOTHING AT ALL")
	m3.free()


# -- 5. a parked answer is impossible ----------------------------------------


func _never_parked() -> void:
	print("--- push, never park ---")
	var rig := _make()
	var m: Node = rig[0]
	var w: Watcher = rig[1]
	m.on_thinking(true, 0)
	# THE ASSERTION IS THE ORDERING. The list is read on the line AFTER the
	# call, so if `answer_ready` were emitted from a timer, a deferred call, a
	# tick or the next user interaction, this would be empty. It is the whole
	# phase in three lines.
	_check(w.answers.is_empty(), "nothing is delivered before there is an answer")
	m.on_answer("the keys are on the shelf", 100)
	_check(w.answers == ["the keys are on the shelf"],
		"THE ANSWER LANDED BEFORE on_answer RETURNED — same call, same tick")
	_check(m.state() == Turn.SPEAKING, "and only then did the state move")
	# NO CLOCK IS NEEDED TO DELIVER ONE, which is the thing that was broken in
	# the field: an answer used to wait for the next poke. Not one tick has been
	# called on this machine and the answer is already out.
	var rig2 := _make()
	var m2: Node = rig2[0]
	var w2: Watcher = rig2[1]
	m2.on_answer("unprompted", 0)
	_check(w2.answers.size() == 1,
		"an answer arriving out of nowhere is delivered with NO tick, NO poke")
	# There is nowhere to park one either: no field of this machine holds an
	# answer after it has been pushed.
	m2.on_speaking(false, 10)
	_check(m2.state() == Turn.IDLE and m2.answers() == 1,
		"and the machine keeps a COUNT of answers, never an answer")
	m.free()
	m2.free()


# -- 6. FIND runs twice in a row ----------------------------------------------


func _find_rearms() -> void:
	print("--- find rearms (the machine) ---")
	var rig := _make()
	var m: Node = rig[0]
	var w: Watcher = rig[1]
	# TERMINAL ROAD ONE: found it.
	m.on_find_changed(true, "keys", "", 0)
	_check(m.finding() and m.find_target() == "keys", "the first find is armed")
	m.on_find_changed(false, "keys", "found it", 5000)
	_check(not m.finding() and m.find_target() == "",
		"and `found it` leaves the lane completely clean")
	# TERMINAL ROAD TWO: the same button again, immediately.
	m.on_find_changed(true, "wallet", "", 5100)
	_check(m.finding() and m.find_target() == "wallet",
		"A SECOND FIND ARMS AT ONCE, with its own target")
	m.on_find_changed(false, "wallet", "out of time", 65100)
	_check(not m.finding(), "and it ends on its own clock")
	# TERMINAL ROAD THREE: the [stop find] chip. Same door, same event.
	m.on_find_changed(true, "cup", "", 70000)
	m.on_find_changed(false, "cup", "stopped from the bar", 70500)
	_check(not m.finding(), "the STOP CHIP is the same terminal event")
	# TERMINAL ROAD FOUR: consent went off underneath it.
	m.on_find_changed(true, "cup", "", 71000)
	m.on_find_changed(false, "cup", "vision went off", 71500)
	_check(not m.finding(), "so is CONSENT GOING OFF")
	_check(m.find_starts() == 4 and m.find_ends() == 4,
		"FOUR FINDS STARTED, FOUR FINDS ENDED — no state was left behind")
	_check(w.finds.size() == 8, "and every one of the eight edges was announced")
	# A FIND IS NOT A STATE. It runs beside a whole conversation.
	m.on_find_changed(true, "keys", "", 80000)
	m.on_ear(true, 80100)
	m.on_heard("what about now", 80200)
	m.on_answer("still looking", 80300)
	_check(m.finding() and m.state() == Turn.SPEAKING,
		"A FIND SURVIVES A WHOLE TURN BESIDE IT — it is a lane, not a state")
	m.free()


func _find_rearms_in_the_eye() -> void:
	print("--- find rearms (WorldSense) ---")
	# THE FIELD BUG, REPRODUCED AND FIXED. Not the machine's copy of the state —
	# the eye's own, which is where "FIND works exactly once" actually lived.
	# PHASE 11 KEPT THIS SECTION AND CHANGED ITS WORDS. The bug was "FIND works
	# exactly once"; the cause was a busy LENS, and there is no lens in a find any
	# more. What survives is the law it produced — a second find ends the first
	# with its own terminal event before arming — and it is worth more now than
	# it was, because a detector that was left running under a rearm would be a
	# camera nobody could account for.
	var eye: Node = WorldSense.new()
	eye.set_consent(true)
	var edges: Array = []
	eye.find_changed.connect(func(on: bool, t: String):
		edges.append(("+" if on else "-") + t))
	_check(eye.find("bottle", 0), "the eye arms a first find")
	_check(eye.find_armed() and eye.find_target() == "bottle", "and it is really armed")
	_check(not eye.lens_open(),
		"AND NO LOOK LENS OPENS FOR IT — a find is a detector, not a picture")
	_check(eye.find("cup", 100),
		"A SECOND FIND ARMS IMMEDIATELY — the old code disarmed here")
	_check(eye.find_armed() and eye.find_target() == "cup",
		"and the second find is the one that is armed")
	_check(edges == ["+bottle", "-bottle", "+cup"],
		"the old find ENDED with its own terminal event before the new one began")
	# NO BUDGET. Ten minutes of clock and it is still looking, which is the whole
	# of Phase 11 in three lines.
	eye.tick(200)
	_check(eye.find_armed(), "a tick does not kill the find")
	eye.tick(600000)
	_check(eye.find_armed(), "AND TEN MINUTES OF CLOCK DOES NOT EITHER")
	eye.disarm("test over")
	_check(not eye.find_armed(), "disarm is still the one door out")
	# AND AGAIN, FROM COLD. Third find, after a full disarm — this is the
	# owner's actual complaint, three times over.
	_check(eye.find("chair", 900000), "A THIRD FIND, FROM COLD, STILL ARMS")
	eye.disarm("done")
	eye.free()


# -- 7. partials --------------------------------------------------------------


func _partials_keep_it_alive() -> void:
	print("--- partials ---")
	var rig := _make()
	var m: Node = rig[0]
	var w: Watcher = rig[1]
	m.on_ear(true, 0)
	# A PERSON TALKING FOR LONGER THAN THE BUDGET IS NOT A STUCK MACHINE. Each
	# partial is proof the ear is live, so each one refreshes the clock.
	var t := 0
	for i in 10:
		t += Turn.LISTEN_MS - 1000
		m.on_partial("word %d" % i, t)
		m.tick(t)
	_check(m.state() == Turn.LISTENING,
		"TEN PARTIALS PAST THE BUDGET AND IT IS STILL LISTENING — partials are alive")
	_check(w.lives.size() == 10, "and every one of them was SHOWN")
	_check(w.answers.is_empty() and m.turns() == 0,
		"a partial never starts a turn — half a sentence is not a question")
	# SILENCE AFTER THE LAST PARTIAL STILL ENDS IT.
	m.tick(t + Turn.LISTEN_MS + 1)
	_check(m.state() == Turn.IDLE, "and the silence after the last one still ends it")
	# A partial that arrives with the ear shut is still the ear being live.
	var rig2 := _make()
	var m2: Node = rig2[0]
	m2.on_partial("hello", 0)
	_check(m2.state() == Turn.LISTENING,
		"a partial out of idle means the ear is live, whatever we thought")
	m.free()
	m2.free()


# -- 8. the prompt carries the conversation ----------------------------------


class Rig:
	var loop: Node
	var mind
	var prompts: Array = []
	var says: Array = []

	func _init(script_lines: Array) -> void:
		mind = MnnRuntime.new()
		# A CHAT SESSION FIRST, exactly as main.gd opens one: `chat()` answers
		# "" until it has been started, and a rig that skipped this would prove
		# nothing but that an unstarted mind says nothing.
		mind.chat_start()
		mind.set_scripted(script_lines)
		loop = AgentLoop.new(Tools.new())
		loop.request = func(p: String) -> void:
			prompts.append(p)
			loop.deliver_model(mind.chat(p))
		loop.said.connect(func(t: String): says.append(t))

	func free_all() -> void:
		loop.free()


func _say(text: String) -> String:
	return '{"tool":"say","args":{"text":"%s"}}' % text


func _the_window() -> void:
	print("--- the rolling window ---")
	var r := Rig.new([
		_say("hello"),
		_say("your name is vinicius"),
		_say("i said vinicius"),
	])
	r.loop.ask("hello there")
	_check(r.prompts[0].find(AgentLoop.PERSONA) == -1,
		"THE FIRST ASK OF A SESSION CARRIES NO WINDOW — a greeting is right once")
	r.loop.ask("my name is vinicius")
	# PHASE 10c: these are plain asks, so they go out behind the FAST card and
	# the window is written as prose (`you:` / `hexy:`) rather than as `say`
	# calls. The rule the window exists for is unchanged and is what is asserted:
	# the second ask carries the first question. The tool card's own shape is
	# asserted below, on an ask that really does take the tool lane.
	_check(r.loop.lane() == AgentLoop.LANE_FAST, "a plain ask takes the fast lane")
	_check(r.prompts[1].find("hello there") != -1,
		"THE SECOND ASK CARRIES THE FIRST QUESTION")
	_check(r.prompts[1].find("hello") != -1, "and the first answer with it")
	_check(r.prompts[1].find(AgentLoop.PERSONA) != -1,
		"and one line of persona: this is a conversation already in progress")
	r.loop.ask("what did i just say")
	_check(r.prompts[2].find("my name is vinicius") != -1,
		"THE THIRD ASK STILL CARRIES THE SECOND — this is what stops the greeting loop")
	_check(r.says.size() == 3, "and all three were answered")
	_check(r.loop.memory().size() == 3, "three exchanges remembered")
	r.free_all()

	# THE WINDOW ROLLS, and it rolls at the stated number rather than growing
	# until a 0.6B context gives out mid-sentence.
	var many: Array = []
	for i in 12:
		many.append(_say("answer %d" % i))
	var r2 := Rig.new(many)
	for i in 12:
		r2.loop.ask("question %d" % i)
	_check(r2.loop.memory().size() == AgentLoop.MEMORY_MAX,
		"THE WINDOW ROLLS AT MEMORY_MAX (%d) and never grows past it" % AgentLoop.MEMORY_MAX)
	var last: String = r2.prompts[11]
	_check(last.find("question 10") != -1, "the newest exchange is in the prompt")
	_check(last.find("question 0") == -1,
		"and the oldest has rolled out — a tail that never forgot would not fit")
	r2.free_all()

	# TRUNCATION. A person who dictates a paragraph does not blow the context.
	var long_q := "keys ".repeat(200)
	var pair := AgentLoop.memory_pair(long_q, "a short answer")
	_check(pair.size() == 2, "an exchange is two lines: the ask, and the say")
	for line: String in pair:
		_check(line.length() <= AgentLoop.MEMORY_CHARS + 40,
			"and each is truncated to fit the small model: " + str(line.length()))
	# The remembered say is shaped exactly like the card's own few-shots, which
	# is the whole reason a 0.6B model reads it as more of the same pattern.
	_check(pair[1].begins_with('{"tool":"say"'),
		"THE REMEMBERED ANSWER WEARS THE CARD'S OWN SHAPE, not a chat transcript's")
	# A quote inside an answer must not break the JSON the model is reading.
	var quoted := AgentLoop.memory_pair("q", 'he said "no"')
	_check(quoted[1].find('"no"') == -1 and quoted[1].find("'no'") != -1,
		"and a quote inside an answer cannot break the line it sits in")
	# Nothing survives a deliberate forget.
	var r3 := Rig.new([_say("one"), _say("two")])
	r3.loop.ask("first")
	r3.loop.forget_conversation()
	r3.loop.ask("second")
	_check(r3.prompts[1].find("first") == -1,
		"and a forgotten conversation is really gone")
	r3.free_all()

	# PHASE 10c — THE TOOL LANE STILL WRITES THE WINDOW IN THE CARD'S SHAPE.
	# `how much ji do i have` has a tool word in it, so it goes out behind the
	# tool card, and the remembered exchange there must be `ask:` + a `say` call
	# — two formats in one prompt is how a 0.6B model loses the tools.
	var r5 := Rig.new([_say("you have 7 ji"), _say("still 7")])
	r5.loop.ask("how much ji do i have")
	_check(r5.loop.lane() == AgentLoop.LANE_TOOL, "a ji question takes the tool lane")
	r5.loop.ask("and my balance now")
	_check(r5.prompts[1].find("ask: how much ji do i have") != -1,
		"THE TOOL LANE'S WINDOW WEARS THE CARD'S OWN SHAPE")
	r5.free_all()

	# THE TAIL IS STILL THE TAIL. The window is the conversation; the working
	# memory of one ask still dies with that ask, because carrying a tool result
	# into the next question is how a small model answers the wrong one.
	var r4 := Rig.new([
		'{"tool":"balance","args":{}}', _say("you have 7 ji"), _say("about what"),
	])
	r4.loop.ask("how much ji")
	r4.loop.ask("and now")
	var second: String = String(r4.prompts.back())
	# The card's own few-shot says `tool balance -> ji balance 7`, so the marker
	# has to be the thing THIS tool actually answered, not the tool's name.
	_check(second.find("no ji ledger on this device") == -1,
		"THE TOOL TAIL STILL DIES WITH ITS ASK — only the exchange is remembered")
	_check(second.find("you have 7 ji") != -1,
		"but what the person was TOLD survives, which is the part they remember")
	r4.free_all()


# -- 9. the machine commands nothing -----------------------------------------


func _commands_nothing() -> void:
	print("--- law 5 ---")
	var src := FileAccess.get_file_as_string("res://scripts/logic/brain/turn_machine.gd")
	_check(src != "", "the source is readable")
	# THE STRUCTURAL VERSION OF "IT OPENS NOTHING": there is no organ in this
	# file to open anything with. Same shape as the canon no-cadence tests.
	for forbidden: String in ["get_node", "$", "IxVoice", "IxMnn", "add_child",
			"Timer", "call_deferred", "OS.", "start_listen", "look("]:
		_check(src.find(forbidden) == -1,
			"turn_machine.gd contains no `%s` — it emits, it never commands" % forbidden)
	_check(src.find("func _process") == -1,
		"AND IT HAS NO CLOCK OF ITS OWN — the room lends it one, like every other sense")


# -- PHASE 10c: the fast mouth ------------------------------------------------
# THINKING NOW ENDS AT THE FIRST WORD, not at the last one, and the words are
# the pulse that proves the machine is alive while it works.
func _the_fast_mouth() -> void:
	print("--- the fast mouth ---")
	var rig := _make()
	var m: Node = rig[0]
	var w: Watcher = rig[1]
	m.on_thinking(true, 0)
	_check(m.state() == Turn.THINKING, "a typed ask is thinking")
	m.on_token("your ", 100)
	_check(m.state() == Turn.SPEAKING,
		"THE FIRST TOKEN ENDS THINKING - the mouth is moving at 100 ms, not at 20 s")
	_check(w.took("thinking>speaking"), "and the edge is named `first_token`")
	# EVERY TOKEN AFTER IT IS A PULSE. A stream that is still arriving is not a
	# stuck machine, which is the same bargain `on_partial` makes for the ear.
	for i in 40:
		m.on_token("word ", 200 + i * 1000)
		m.tick(200 + i * 1000)
	_check(m.state() == Turn.SPEAKING,
		"FORTY SECONDS OF STREAMING IS NOT A WATCHDOG - the tokens refresh the budget")
	_check(m.watchdogs() == 0, "and nothing was forced home")
	# And the moment they stop, the ordinary budget applies again.
	m.tick(200 + 39 * 1000 + Turn.SPEAK_MS + 1)
	_check(m.state() == Turn.IDLE, "but a stream that DIES is caught by the budget")
	m.free()

	# THE SENTENCE IS PUSHED, NEVER PARKED. Law 3's shape exactly: the signal is
	# out before `on_sentence` returns, asserted on the line after the call.
	var rig2 := _make()
	var m2: Node = rig2[0]
	var w2: Watcher = rig2[1]
	m2.on_thinking(true, 0)
	m2.on_sentence("your keys are on the table.", 100)
	_check(w2.sentences == ["your keys are on the table."],
		"A SENTENCE REACHES THE MOUTH BEFORE on_sentence RETURNS")
	_check(m2.state() == Turn.SPEAKING, "and it moves the machine too")
	m2.on_sentence("i saw them there.", 200)
	_check(w2.sentences.size() == 2, "the second one lands behind the first")
	_check(w2.answers.is_empty(),
		"and NOT ONE of them went out as a whole answer - the mouth is never asked twice")
	# THE STREAM ENDS. The answer is counted, the mouth is NOT asked again, and
	# the machine stays speaking until the loudspeaker reports closed.
	m2.on_answer_streamed("your keys are on the table. i saw them there.", 300)
	_check(m2.answers() == 1, "the finished answer is counted exactly once")
	_check(w2.answers.is_empty(),
		"and `answer_ready` NEVER FIRED - asking the mouth for a line it is already saying")
	_check(m2.state() == Turn.SPEAKING, "the machine is still speaking")
	m2.on_speaking(false, 400)
	_check(m2.state() == Turn.IDLE, "and the mouth closing is what ends the turn")
	m2.free()

	# A TOKEN WITH NO TURN BEHIND IT DOES NOTHING. A stream nobody asked for is
	# not a reason for this machine to start speaking.
	var rig3 := _make()
	var m3: Node = rig3[0]
	var w3: Watcher = rig3[1]
	m3.on_token("hello", 0)
	m3.on_sentence("hello there friend.", 10)
	_check(m3.state() == Turn.IDLE, "an idle machine is not started by a token")
	_check(w3.seen.is_empty(), "and takes no edge at all")
	_check(w3.sentences.size() == 1,
		"though the sentence is still handed on - dropping it would eat words")
	m3.free()

	# AN EMPTY EVERYTHING IS STILL NOTHING.
	var rig4 := _make()
	var m4: Node = rig4[0]
	var w4: Watcher = rig4[1]
	m4.on_thinking(true, 0)
	m4.on_sentence("", 10)
	m4.on_answer_streamed("", 10)
	_check(w4.sentences.is_empty() and m4.answers() == 0,
		"an empty sentence and an empty streamed answer are both nothing")
	_check(m4.state() == Turn.THINKING, "and the machine did not move")
	m4.free()


# -- 9. no turn dies quiet (the Fold, 2026-08-30) ------------------------------
## A THUMB ON TALK WHILE THE MIND IS STILL THINKING. The newest intent wins and
## always has — the machine must move to `listening` — but the ask in flight is
## now an ask that will never be answered, and it used to end in NOTHING: no
## answer, no timeout, no fault, no line on the record. `dropped` is what makes
## the wreckage visible, and main.gd hands it the same cleanup a blown budget
## gets.
func _no_turn_dies_quiet() -> void:
	var m: Node = Turn.new()
	var lost := []
	m.dropped.connect(func(st: String): lost.append(st))

	m.on_ear(true, 0)
	m.on_heard("hello there", 100)
	_check(m.state() == Turn.THINKING, "the mind has the ask")
	m.on_ear(true, 9000)
	_check(m.state() == Turn.LISTENING, "a newer thumb still wins")
	_check(lost == [Turn.THINKING],
		"AND THE THROWN-AWAY THINK IS ANNOUNCED - it used to be silence")

	# A turn that was SPEAKING is cut off by a thumb too, and that is also news.
	m.on_heard("again", 9100)
	m.on_answer("here you go", 9200)
	_check(m.state() == Turn.SPEAKING, "an answer is in the air")
	m.on_ear(true, 9300)
	_check(lost == [Turn.THINKING, Turn.SPEAKING],
		"...and an interrupted answer is announced as well")

	# AND AN ORDINARY TURN NEVER LOOKS LIKE A LOST ONE.
	var n: Node = Turn.new()
	var quiet := []
	n.dropped.connect(func(st: String): quiet.append(st))
	n.on_ear(true, 0)
	n.on_heard("what time is it", 10)
	n.on_answer("half past four", 20)
	n.on_speaking(false, 30)
	_check(n.state() == Turn.IDLE, "the ordinary road still ends at home")
	_check(quiet.is_empty(), "...and nothing was dropped on it")
	# A first press from idle is not a drop either.
	n.on_ear(true, 40)
	_check(quiet.is_empty(), "nor is a press from idle")

	# THE THINK BUDGET IS REAL AND IT IS THE NET UNDER ALL OF IT.
	var k: Node = Turn.new()
	var barked := []
	k.watchdog.connect(func(st: String): barked.append(st))
	k.on_ear(true, 0)
	k.on_heard("a question nobody answers", 10)
	k.tick(10 + Turn.THINK_MS)
	_check(k.state() == Turn.THINKING, "a mind inside its budget is left alone")
	k.tick(11 + Turn.THINK_MS + Turn.THINK_MS)
	_check(barked == [Turn.THINKING], "A MIND THAT STREAMED NOTHING IS BARKED AT")
	_check(k.state() == Turn.IDLE, "...and the machine is home")
	_check(Turn.WATCHDOG_LINE != "", "with a sentence for main.gd to say")

	m.free()
	n.free()
	k.free()


## BUG 1, THE LOOP ITSELF — A WATCHDOG MUST NOT REQUEUE THE SAME TEXT.
##
## A22, 09-07 18:09: `speaking` blew its budget, went home, and the identical
## Portuguese sentence walked back in and blew it again, three times over. The
## sentence is the same one every time and that is the only signal there was
## anything wrong, so it is the signal the machine now reads.
func _the_watchdog_does_not_requeue() -> void:
	var t := Turn.new()
	var line := "a comida a linha que se moveu nada foi notado"
	var spoke: Array = []
	t.answer_ready.connect(func(x: String): spoke.append(x))

	# One answer, one mouth that never reports done, one blown budget.
	t.on_answer(line, 1000)
	_check(t.state() == Turn.SPEAKING, "an answer opens the mouth")
	_check(spoke.size() == 1, "the answer went out once")
	t.tick(1000 + Turn.SPEAK_MS + 1)
	_check(t.state() == Turn.IDLE, "the speaking watchdog goes home")
	_check(t.burned() == line, "the watchdog kept the receipt for the sentence")

	# THE WHOLE POINT. The same text again is refused at the door: no signal,
	# no state change, no second twenty seconds.
	t.on_answer(line, 30000)
	_check(spoke.size() == 1, "the identical text was NOT emitted a second time")
	_check(t.state() == Turn.IDLE, "a burned repeat does not re-enter speaking")
	_check(t.repeats_refused() == 1, "the refusal is counted")

	# And a third time, because the field log had three.
	t.on_answer(line, 60000)
	_check(spoke.size() == 1, "still once after a third attempt")
	_check(t.watchdogs() == 1, "no second watchdog was ever armed")

	# A DIFFERENT ANSWER IS NOT AN ECHO and must go straight through.
	t.on_answer("something else entirely", 61000)
	_check(spoke.size() == 2, "a different sentence still reaches the mouth")
	_check(t.state() == Turn.SPEAKING, "and still opens the mouth")

	# A REAL NEW TURN CLEARS THE RECEIPT. The person asking the same question
	# again must get the same answer — what they must not get is the machine
	# saying it to itself.
	var u := Turn.new()
	var said: Array = []
	u.answer_ready.connect(func(x: String): said.append(x))
	u.on_answer(line, 1000)
	u.tick(1000 + Turn.SPEAK_MS + 1)
	_check(u.burned() == line, "burned again")
	u.on_heard("pergunta de novo", 40000)
	_check(u.burned() == "", "a heard question forgets the last failure")
	u.on_answer(line, 41000)
	_check(said.size() == 2, "the same answer to a NEW ask is spoken")

	# The streamed road is the same road.
	var v := Turn.new()
	var sent: Array = []
	v.sentence_ready.connect(func(x: String): sent.append(x))
	v.on_thinking(true, 1000)
	v.on_sentence(line, 1100)
	_check(sent.size() == 1, "a sentence goes out once")
	v.tick(1100 + Turn.SPEAK_MS + 1)
	_check(v.burned() == line, "a streamed sentence burns too")
	v.on_sentence(line, 40000)
	_check(sent.size() == 1, "the identical sentence is not re-queued")

	# A THINKING watchdog burns NOTHING: there was no sentence behind it, and
	# burning the previous turn's answer would eat the next real one.
	var w := Turn.new()
	w.on_thinking(true, 1000)
	w.tick(1000 + Turn.THINK_MS + 1)
	_check(w.burned() == "", "a thinking timeout burns no sentence")
