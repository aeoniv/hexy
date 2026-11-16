extends Node
## THE TURN MACHINE — Phase 10a. The explicit dialog FSM that owns one turn.
##
## WHY THIS FILE EXISTS, in the owner's words after living with fix11: "answers
## arrive only when the NEXT request pokes the loop; FIND works once and never
## again." Both are the same bug wearing two coats. Until now the turn was not a
## thing — it was an emergent property of six flags spread across main.gd, the
## ear, the eye and the loop, and nothing in the app could answer the question
## "what is Hexy doing right now?" without reading all six and guessing. A state
## nobody names is a state nobody can exit.
##
## FOUR STATES AND ONE PARALLEL LANE.
##
##   idle ──ear opened──▶ listening ──final heard──▶ thinking ──answer──▶ speaking
##    ▲                       │                          │                    │
##    └───listen ended────────┘                          │                    │
##    └────────────────────────abandon / watchdog────────┘                    │
##    └───────────────────────────mouth closed────────────────────────────────┘
##
## `finding` is NOT a fifth state. A find is a camera loop that runs for MINUTES
## while the person goes on talking, so it is a parallel lane with its own
## terminal events — armed, and then stopped / switched off / faulted / out of
## battery, every one of which comes back through `on_find_changed`. Since Phase
## 11 it has no budget at all; see [FIND_MS].
##
## SIX LAWS, AND FIVE OF THEM ARE STRUCTURAL.
##
## 1. EVERY TRANSITION IS AN EVENT. There is no `if` in this file that reads
##    another node's flags; the only way the state changes is that somebody
##    calls one of the `on_*` doors with something that just happened. That is
##    what makes the whole machine testable with no ear, no eye and no model.
##
## 2. NO STATE WITHOUT AN EXIT. Every non-idle state carries a budget (below),
##    `tick()` is the watchdog, and a state that outstays its budget is FORCED
##    to idle with `fsm: watchdog` printed. `idle` is the one state with no
##    budget, because idle is the exit.
##
## 3. PUSH, NEVER PARK (the phase's whole point). `on_answer` emits
##    `answer_ready` on its own next line — synchronously, in the same call, in
##    the same tick the answer exists. Nothing in this file stores an answer.
##    There is no field to store one in, and the smoke test asserts the signal
##    landed before `on_answer` returned. A parked answer is not fixed here, it
##    is made unrepresentable.
##
## 4. THE FIND LANE REARMS. `on_find_changed(false, ...)` is a terminal event
##    whatever caused it, and it always leaves the lane clean: no target, no
##    clock, no flag. A second FIND therefore starts from exactly the state the
##    first one started from. `find_ends` counts them, and the smoke test runs
##    two finds back to back and reads the counter.
##
## 5. THE MACHINE COMMANDS NOTHING. It emits; main.gd acts. No microphone, no
##    lens, no loudspeaker and no model is reachable from this file — there is
##    not one node reference in it. So the FSM can never be the thing that
##    opened a mic, which is the law VoiceSense has held since Phase 7 and which
##    a turn-owner is exactly the kind of file that would quietly break.
##
## 6. VISIBLE CONTROLS ONLY (owner, 2026-08-23). This adds no gesture and no
##    surface. It changes WHEN the existing buttons' effects land, never what
##    they are.

## The state changed. `from` and `to` are the constants below. The stage rim,
## the bar chrome and the workshop all read this and nothing else.
signal state_changed(from: String, to: String)
## AN ANSWER EXISTS, RIGHT NOW. Law 3. main.gd's handler puts it on the stage
## line and into the mouth; there is no other subscriber and no queue behind it.
signal answer_ready(text: String)
## The ear is live and this is what it has heard so far. Partials only.
signal listening_live(text: String)
## PHASE 10c — A SENTENCE EXISTS AND THE ANSWER DOES NOT YET. Law 3 for a mouth
## that speaks while the mind is still talking: emitted the instant a sentence
## is complete, synchronously, exactly as `answer_ready` is. main.gd's handler
## is the mouth's queue and there is no other subscriber.
signal sentence_ready(text: String)
## A budget was blown and the machine was forced home. `state` is where it was
## stuck. main.gd uses it to take down whatever was still standing.
signal watchdog(state: String)
## A TURN WAS TAKEN AWAY BEFORE IT ANSWERED. Not a budget — a NEWER EVENT: a
## thumb on TALK while the mind was still thinking. The machine has to move to
## `listening` (the newest intent wins, and it always has), but the ask that was
## in flight is now an ask that will never be answered, and until this signal
## existed it ended in nothing at all: no answer, no timeout, no word. Field log
## from the Fold, 2026-08-30 — `thinking` at 16:35:36, a second press at
## 16:35:46, and not one sentence in between or after. main.gd handles it with
## exactly the cleanup a watchdog gets, because it IS the same wreckage.
signal dropped(state: String)
## The find lane opened or closed. `why` is the terminal word on a close.
signal finding_changed(on: bool, target: String, why: String)


const IDLE := "idle"
const LISTENING := "listening"
const THINKING := "thinking"
const SPEAKING := "speaking"

const STATES := [IDLE, LISTENING, THINKING, SPEAKING]

## THE BUDGETS, and each one is a real number from a real device rather than a
## round guess.
##
## LISTENING: VoiceSense's own ear watchdog is MAX_LISTEN_MS = 15 s, so this sits
## a breath above it — if the ear closes properly this never fires, and if the
## recognizer dies without a callback this is the net under the net.
const LISTEN_MS := 18000
## THINKING: a 0.6B turn is a second or two, four tool steps with a look in the
## middle is the long road, and a look alone is a camera bind plus a VL turn. The
## A22's worst honest ask measured about twelve seconds; this is more than twice
## that, because a watchdog that fires on a slow answer eats the answer.
const THINK_MS := 30000
## SPEAKING: Android's TextToSpeech reports done; this is for the engine that
## dies mid-sentence and never reports anything. Two hundred spoken words could
## not fill it and no answer this app produces is over forty.
const SPEAK_MS := 20000
## FINDING: THERE IS NO BUDGET, AND THE ZERO IS THE PHASE.
##
## It was 75 s — WorldSense's own sixty-second find budget plus a grace, so the
## lane's watchdog could only ever fire for a find that had lost its owner.
## Phase 11 took the sixty seconds out of the eye: a person walking a room
## looking for a bottle takes MINUTES, and both clocks were the same mistake at
## two levels. So this is 0, which is this file's spelling of "no clock runs
## here" — the same spelling `budget_of(IDLE)` has always used — and `tick()`
## reads it rather than the constant, so the lane's watchdog is off by
## arithmetic rather than by a deleted branch.
##
## WHAT STILL ENDS A FIND, all of it visible and none of it a timer: the
## [ stop find ] chip, the VISION switch, a detector fault, and the battery
## guard. A find that loses its owner now ends with the tree it belonged to.
const FIND_MS := 0

## What is said on the stage when the watchdog takes a turn down. It is an
## apology-free sentence on purpose: the person asked something and did not get
## it, and dressing that up is worse than saying it.
const WATCHDOG_LINE := "i lost my train of thought"

## How many transitions are kept for the panel. Two whole turns' worth, and it
## dies with the app.
const LOG_CAP := 24


var _state := IDLE
var _since_ms := 0
var _now_ms := 0
## The parallel lane. Three fields, and `on_find_changed(false)` clears all of
## them together — law 4 is that pair of lines and nothing else.
var _finding := false
var _find_target := ""
var _find_since_ms := 0

## Counters. On the instrument panel, because a machine that is right most of
## the time is a machine nobody can debug from a phone.
## THE SENTENCE THE MOUTH IS ON, and the one a watchdog took away.
##
## Law 3 says nothing in this file STORES an answer, and neither of these does:
## an answer is a thing that must be delivered, and both of these are delivered
## before they are written. What they hold is a RECEIPT — proof that this exact
## text has already had its turn — and a receipt is the one thing the machine
## needed and did not have. See `on_answer` for the A22 recording.
var _said := ""
var _burned := ""
var _repeats := 0

var _turns := 0
var _answers := 0
var _watchdogs := 0
var _find_starts := 0
var _find_ends := 0
## [{at, from, to, ev}] newest last.
var _log: Array = []


# -- the pure half ------------------------------------------------------------
# What a state costs and what it is called, as plain values, so the whole budget
# table is pinned in tests/fsm_smoke.gd with no scene tree.


## The budget for a state, in milliseconds. `idle` answers 0, which is this
## file's spelling of "no clock runs here" — law 2's one exception, stated as a
## number rather than as an absence.
static func budget_of(state: String) -> int:
	match state:
		LISTENING: return LISTEN_MS
		THINKING: return THINK_MS
		SPEAKING: return SPEAK_MS
		_: return 0


## Does this state have a way out that is not the watchdog? Every one of them
## does, and the smoke test walks this list rather than trusting the sentence.
static func exits_of(state: String) -> Array:
	match state:
		IDLE: return ["heard", "ear_open", "thinking_on"]
		LISTENING: return ["final", "listen_ended", "abandon", "watchdog"]
		# PHASE 10c added `first_token`, and it is the exit that matters most:
		# thinking now ends when the FIRST WORD exists, not when the last one
		# does. Everything after that is a mouth that is already moving.
		THINKING: return ["answer", "first_token", "abandon", "watchdog"]
		SPEAKING: return ["mouth_closed", "abandon", "watchdog"]
		_: return []


static func is_state(s: String) -> bool:
	return STATES.has(s)


# -- what the panel reads -----------------------------------------------------


func state() -> String:
	return _state


func busy() -> bool:
	return _state != IDLE


func finding() -> bool:
	return _finding


func find_target() -> String:
	return _find_target


func turns() -> int:
	return _turns


func answers() -> int:
	return _answers


func watchdogs() -> int:
	return _watchdogs


## The text a watchdog took off the mouth, or "" if the last turn ended well.
## On the workshop panel and read by tests/fsm_smoke.gd.
func burned() -> String:
	return _burned


## How many times a repeat of a burned sentence has been refused at the door.
func repeats_refused() -> int:
	return _repeats


func find_starts() -> int:
	return _find_starts


func find_ends() -> int:
	return _find_ends


func age_ms(now_ms: int) -> int:
	return maxi(0, now_ms - _since_ms)


func log_lines() -> Array:
	var out := []
	for e: Dictionary in _log:
		out.append("%s -> %s  (%s)" % [e["from"], e["to"], e["ev"]])
	return out


## One line for the beacon and the workshop header.
func line() -> String:
	var s := "fsm: " + _state
	if _finding:
		s += " + finding " + _find_target
	return s


# -- the doors ----------------------------------------------------------------
# Law 1: these are the only ways the state changes. Each is named for the thing
# that HAPPENED, never for the state it wants — a door called `start_thinking`
# would be a caller deciding, and then the machine would be a formality.


## THE EAR OPENED OR CLOSED. Open means listening is live whatever we were doing
## — a thumb on TALK supersedes a turn, exactly as VoiceSense's `hold_begin`
## already supersedes a promised ear.
func on_ear(open: bool, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if open:
		# THE TURN THAT WILL NEVER ANSWER, SAID OUT LOUD. Emitted BEFORE the
		# state moves, exactly as law 3 emits an answer before it moves: there
		# is no instruction in which this machine has thrown a turn away and
		# nobody has been told.
		if _state == THINKING or _state == SPEAKING:
			dropped.emit(_state)
		_clear_burn()
		_go(LISTENING, "ear_open", now)
		return
	# A CLOSE IS ONLY OURS IF WE WERE THE ONES LISTENING. The ear closes on the
	# way into thinking too (the recognizer finalises, then reports the close),
	# and treating that as a road home would cancel the turn the final just
	# started. This is the ordering bug the phase was called in to kill, so it
	# is one explicit guard rather than a comment.
	if _state == LISTENING:
		_go(IDLE, "listen_ended", now)


## A PARTIAL. Law of this phase, item 5: a partial is proof the ear is live, so
## it holds the state open and refreshes the budget, and it is SHOWN. It never
## starts a turn — half a sentence is not a question.
##
## THE GUARD IS THE DOCSTRING, MADE TRUE. "Never starts a turn" used to be
## aspiration rather than code: a partial arriving from `IDLE` fell into the
## `else` — no, into the `if`, because `_state != LISTENING` is also true from
## `THINKING` and `SPEAKING` — and jumped the machine straight to `listening`
## out from under a turn already in flight, which is exactly a turn a partial
## started. A trailing partial from the recognizer, delivered a beat after its
## own final already moved the machine on, is the field case this guards.
func on_partial(text: String, now_ms: int = -1) -> void:
	if _state != LISTENING and _state != IDLE:
		return
	var now := _stamp(now_ms)
	if _state != LISTENING:
		_go(LISTENING, "partial", now)
	else:
		_since_ms = now
	if text != "":
		listening_live.emit(text)


## THE FINAL TEXT. Phase 10a item 5: this fires `thinking` on its own line
## rather than waiting for the ear-close timeout, because the recognizer already
## knows the person stopped talking and the app used to sit on that knowledge
## for the length of a watchdog.
func on_heard(_text: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	_turns += 1
	_clear_burn()
	_go(THINKING, "final", now)


## The ear ended with the plugin's own word and nothing was heard. A `no_match`,
## a `no_speech`, a missing pack: all of them are roads home.
func on_listen_ended(_reason: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if _state == LISTENING:
		_go(IDLE, "listen_ended", now)


## THE LOOP IS RUNNING, OR HAS STOPPED. A typed ask never touches an ear, so
## this is how a typed turn enters `thinking`. The `false` edge is deliberately
## NOT a road home: the loop stops running one line before it emits its answer,
## and going idle here would be the machine leaving before the answer arrived.
func on_thinking(on: bool, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if on:
		if _state != THINKING:
			_turns += 1
			_clear_burn()
			_go(THINKING, "thinking_on", now)
		else:
			_since_ms = now


## PHASE 10c — A TOKEN ARRIVED. THE FIRST ONE ENDS THINKING.
##
## `thinking` used to last as long as generation did, which on a 0.6B model
## producing forty tokens was twenty seconds of a state whose only outward sign
## was a pulsing rim. The first token is proof there is an answer coming AND the
## beginning of it, so the machine moves to `speaking` there and every token
## after it REFRESHES the budget — a mouth that is still receiving words is not
## a stuck machine, which is the same bargain `on_partial` makes for the ear.
##
## It never STARTS a turn: a token with no thinking behind it is a stream nobody
## asked for, and this machine's answer to that is to ignore it.
func on_token(_text: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if _state == THINKING:
		_go(SPEAKING, "first_token", now)
		return
	if _state == SPEAKING:
		_since_ms = now


## A SENTENCE IS COMPLETE. Law 3's shape exactly: emitted before any state is
## written, so there is no instruction in which this machine holds a sentence
## nobody has been told about. It also counts as a token, because it is one.
func on_sentence(text: String, now_ms: int = -1) -> void:
	if text == "":
		return
	var now := _stamp(now_ms)
	if _is_burned(text, "sentence", now):
		return
	_said = text
	sentence_ready.emit(text)
	on_token(text, now)


## THE STREAM IS OVER AND THE MOUTH ALREADY HAS THE WHOLE OF IT. The answer is
## counted and the machine stays in `speaking` until the mouth reports closed —
## `answer_ready` is deliberately NOT emitted, because emitting it would ask the
## loudspeaker for a line it is in the middle of saying.
func on_answer_streamed(text: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if text == "":
		return
	if _is_burned(text, "streamed", now):
		return
	_answers += 1
	_said = text
	_note("answer", "streamed", now)
	on_token(text, now)


## THE ANSWER EXISTS. LAW 3, AND IT IS THESE FOUR LINES. Emitted before any
## state is written, synchronously, so there is no window — not one instruction
## — in which this machine holds an answer nobody has been told about.
func on_answer(text: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if text == "":
		_go(IDLE, "empty_answer", now)
		return
	if _is_burned(text, "answer", now):
		return
	_answers += 1
	_said = text
	answer_ready.emit(text)
	_go(SPEAKING, "answer", now)


## A SENTENCE THAT A WATCHDOG ALREADY KILLED IS NOT AN ANSWER, IT IS AN ECHO.
##
## FIELD LOG, A22, 09-07 18:09: `speaking` blew its 20 s budget, the machine
## went home, and the same Portuguese sentence walked straight back through
## this door and into `speaking` again — three times, twenty seconds apart,
## forever. The mouth's own watchdog (voice_sense.SPEAK_MIN_MS) is the fix for
## WHY the utterance never ended; this is the fix for the LOOP, and the two are
## deliberately separate. A mouth that cannot say a sentence today will not say
## it in twenty seconds either, and a machine that keeps handing it back is a
## machine with no memory of its own failures.
##
## IT REFUSES EXACTLY ONE SENTENCE, AND ONLY UNTIL THE NEXT TURN. `_burned` is
## set by the watchdog and cleared by every door that starts a genuinely new
## turn (`on_ear`, `on_heard`, `on_thinking`, `abandon`), so a person who asks
## the same question again gets it answered — what they cannot get is the
## machine re-speaking, unasked, an answer that already failed to be said.
func _is_burned(text: String, ev: String, now: int) -> bool:
	if _burned == "" or text != _burned:
		return false
	_repeats += 1
	print("fsm: refused a repeat of the sentence the watchdog took (", ev, ")")
	_note("burned", ev, now)
	if _state != IDLE:
		_go(IDLE, "burned:" + ev, now)
	return true


## THE MOUTH OPENED OR CLOSED. A close is the end of the turn — and it is the
## ONLY ordinary road home from `speaking`, which is why a TTS engine that never
## reports done has SPEAK_MS behind it.
func on_speaking(on: bool, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if on:
		_go(SPEAKING, "mouth_open", now)
		return
	if _state == SPEAKING:
		_go(IDLE, "mouth_closed", now)


## THE FIND LANE. Every terminal road — found it, out of time, the stop chip,
## vision switched off, a lens fault — arrives here as `armed == false`, and law
## 4 is that this clears the lane whatever the word was.
func on_find_changed(armed: bool, target: String, why: String = "", now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if armed:
		if not _finding:
			_find_starts += 1
		_finding = true
		_find_target = target
		_find_since_ms = now
		_note("find", "armed", now)
		finding_changed.emit(true, target, "")
		return
	if not _finding:
		return
	var t := _find_target if _find_target != "" else target
	_finding = false
	_find_target = ""
	_find_since_ms = 0
	_find_ends += 1
	_note("find", "ended:" + why, now)
	finding_changed.emit(false, t, why)


## ABANDON. The one door a caller may push for a reason that is not an event in
## the world — the tree is going down, the person left the screen, a fault took
## the organ the turn was waiting on.
func abandon(why: String, now_ms: int = -1) -> void:
	var now := _stamp(now_ms)
	if _finding:
		on_find_changed(false, "", why if why != "" else "abandoned", now)
	_clear_burn()
	if _state != IDLE:
		_go(IDLE, "abandon:" + why, now)


# -- the watchdog -------------------------------------------------------------


## LAW 2, IN ONE FUNCTION. Called from main.gd's `_process` and from a test with
## its own clock. It can only ever move the machine TOWARDS idle — there is no
## branch below that enters a state — which is the same bargain WorldSense.tick
## and VoiceSense.tick already make with their organs.
func tick(now_ms: int) -> void:
	_now_ms = now_ms
	# INTENTIONALLY INERT WHILE FIND_MS IS 0 (see the constant's own note above:
	# "no clock runs here"). `FIND_MS > 0` is dead by arithmetic rather than by
	# a deleted branch on purpose — the day a find lane gets a budget again this
	# line needs no surgery, only a number.
	if _finding and FIND_MS > 0 and now_ms - _find_since_ms > FIND_MS:
		print("fsm: watchdog — finding ", _find_target, " outstayed ", FIND_MS, " ms")
		_watchdogs += 1
		var t := _find_target
		on_find_changed(false, t, "watchdog", now_ms)
		watchdog.emit("finding")
	var b := budget_of(_state)
	if b <= 0:
		return
	if now_ms - _since_ms <= b:
		return
	var stuck := _state
	print("fsm: watchdog — ", stuck, " outstayed ", b, " ms")
	_watchdogs += 1
	# THE RECEIPT IS WRITTEN HERE. A budget blown in `speaking` means a mouth
	# that never finished this sentence; anything that hands the same string
	# back is an echo, not an answer, and `_is_burned` turns it away at the
	# door. Only `speaking` burns: a `thinking` or `listening` timeout has no
	# sentence behind it, and `_said` there belongs to the turn BEFORE this one.
	if stuck == SPEAKING:
		_burned = _said
	_go(IDLE, "watchdog", now_ms)
	watchdog.emit(stuck)


# -- the plumbing -------------------------------------------------------------


## A NEW TURN FORGETS THE LAST ONE'S FAILURE. Called from every door that
## begins one, so the refusal above can only ever eat the echo that follows a
## watchdog and never a real answer to a question asked afterwards.
func _clear_burn() -> void:
	_burned = ""
	_said = ""


func _stamp(now_ms: int) -> int:
	if now_ms >= 0:
		_now_ms = now_ms
		return now_ms
	if _now_ms > 0:
		return _now_ms
	return Time.get_ticks_msec()


func _go(to: String, ev: String, now_ms: int) -> void:
	var from := _state
	_since_ms = now_ms
	if from == to:
		return
	_state = to
	_note(from, to + "|" + ev, now_ms)
	print("fsm: ", from, " -> ", to, " (", ev, ")")
	state_changed.emit(from, to)


func _note(from: String, to: String, at: int) -> void:
	var ev := ""
	var dest := to
	var bar := to.find("|")
	if bar != -1:
		dest = to.substr(0, bar)
		ev = to.substr(bar + 1)
	_log.append({"at": at, "from": from, "to": dest, "ev": ev})
	while _log.size() > LOG_CAP:
		_log.pop_front()
