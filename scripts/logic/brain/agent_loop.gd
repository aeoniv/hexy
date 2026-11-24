extends Node
## THE MIND GETS HANDS. Phase 8: the local chat lane stops being a chat box and
## becomes a small tool-calling loop over the organs this app already has.
##
## THE LOOP, IN FIVE LINES. A person asks (typed into the sheet, or held down
## and spoken - the two enter here through the same door). The card, the tool
## schema and the conversation tail go to the chat lane. What comes back is
## either one line of JSON naming a tool, or it is words. Words are the answer
## and the loop ends. A tool runs, its result is appended to the tail, and the
## loop goes round - at most MAX_STEPS times, and then `say` is forced.
##
## FIVE LAWS, AND FOUR OF THEM ARE STRUCTURAL.
##
## 1. NO TOOL RUNS UNASKED. There is exactly one way into this loop - `ask()` -
##    and there is no timer, no `_process`, no cadence and no watcher in this
##    file. Nothing a peer sends reaches it; nothing a clock does reaches it.
##    An hour of wall time with no ask runs zero tools, and the smoke test runs
##    that hour to prove it. This is the same bargain WorldSense and VoiceSense
##    already make, and it is stricter here for a plainer reason: a mind with
##    hands that could start itself is not an assistant, it is a process.
## 2. TOOLS NEVER WIDEN CONSENT. Enforced in scripts/brain/tools.gd, where
##    every adapter is the SAME call a thumb makes. This file's part of it is
##    that a `denied` is put into the tail verbatim and the model must answer
##    with it - there is no branch here that retries a refused tool, and no
##    branch that hides one.
## 3. EVERY STEP IS VISIBLE. One `beat` per tool step, said on the stage, and
##    the whole trace kept for the workshop's AGENT section. A silent step is a
##    bug in this file.
## 4. NOTHING IS PERSISTED BUT NOTES. The tail dies with the ask. The trace
##    dies with the app. `notes.json` is the one file, and it never crosses the
##    mesh (see EventEnvelope.PRIVATE_BODY_KEYS).
## 5. THE MODEL IS INJECTED, ALWAYS. This file never touches MnnRuntime: it is
##    given a `request` Callable that eventually calls `deliver_model()`. On a
##    phone that Callable is a WorkerThreadPool task around a Qwen turn; in the
##    tests it is a scripted fake (MnnRuntime.set_scripted). One code path, and
##    the whole loop runs headless with no weights anywhere near it.
##
## 6. NO MACHINERY REACHES A PERSON (Phase 9.6). `_finish` is the single exit
##    from this loop and `plain_answer` stands in it: a reply that is a tool
##    blob, a fenced block or a stray brace is replaced by one plain sentence
##    before `said` is ever emitted, so no `{`...`}` can reach the stage line or
##    the loudspeaker by any road. Pure and static, and pinned in the smoke test.
##
## WHY THE ASYNC SHAPE. A Qwen turn is seconds and a look is a camera bind; a
## loop that blocked on either would freeze the frame the room is drawn on. So
## every wait in here is a park: the loop stores what it is waiting for, returns
## to the engine, and is woken by `deliver_model()` or `deliver_tool()`. There
## is not one blocking wait in this file.

const Tools = preload("res://scripts/logic/brain/tools.gd")
const Notes = preload("res://scripts/logic/brain/notes.gd")

## One line for the room, per step. The stage says it; nothing else does.
signal beat(text: String)
## The answer. main.gd shows it and speaks it, exactly as it does a look answer.
signal said(text: String)
## The trace grew. The workshop redraws off this and off nothing else.
signal trace_changed()
## The loop started or finished a whole ask. Drives the thinking rim.
signal running_changed(on: bool)
## PHASE 10c. A CHUNK OF THE ANSWER, as the model makes it. The stage shows the
## words as they form; nothing speaks this — see `sentence` for the mouth.
signal token(text: String)
## A COMPLETE SENTENCE, ready to be said out loud while the next one generates.
## Emitted in order, exactly once each, and the last one comes out of `_finish`.
signal sentence(text: String)

## FOUR TOOL STEPS, AND THEN A SAY. The ROADMAP's number, and the reason is the
## model rather than the budget: a 0.6B model that has not answered in four
## steps is looping, not thinking, and a fifth step is four seconds of a person
## watching a rim pulse for nothing.
const MAX_STEPS := 4
## Turns of tail handed back to the model. A whole ask is at most one ask line
## and four tool lines, so this holds the lot and nothing older - a tail that
## carried the LAST ask into this one is how a small model answers the wrong
## question with total confidence.
const TAIL_MAX := 12
## Trace lines kept for the panel. Two whole asks' worth.
const TRACE_CAP := 24

## Where an ask came from. Recorded on the trace because "it heard that" and
## "they typed that" are different sentences when something goes wrong.
const SRC_TYPED := "typed"
const SRC_HEARD := "heard"

## What is said when four steps went by and nothing was answered. Honest rather
## than apologetic: the person asked a question and did not get one.
const FORCED_NOTHING := "i could not work that out"
## What is said when the model returned nothing at all.
const EMPTY_REPLY := "i have nothing to say to that"
## PHASE 9.6, AND IT IS A LAW NOW (law 6 below). What is said when the thing the
## model produced was machinery rather than an answer - a tool blob, a fence, a
## half-typed JSON line. The person asked a question in English and gets English
## back or gets nothing; they never get punctuation from the inside of the loop.
const FAULT_PLAIN := "something went wrong in my head"
## The same, for the one fault a person can actually do something about: the
## model tried to use its eyes and the eyes said no.
const FAULT_BLIND := "i can't see anything here yet"
## What the loop says when it is asked something while it is still busy. One
## turn at a time, exactly like the MNN chat session it sits on.
const NOTE_BUSY := "already thinking"
const NOTE_OFF := "agent is off"
const NOTE_NO_MODEL := "no mind is wired up"
const NOTE_NONE := ""

## -- PHASE 10a: THE ROLLING WINDOW ------------------------------------------
## Owner, after living with fix11: "TALK answers are superficial and always the
## same." They were, and the reason was not the model. `_tail` is cleared at the
## end of every ask by design (a tail that carried the LAST ask into this one is
## how a small model answers the wrong question) — so EVERY ask arrived at the
## model as the first sentence anybody had ever said to it. Ask "what is my
## name" after telling it, and it has no way to know; ask anything at all and
## the highest-probability continuation of a lone question to a fresh assistant
## is a greeting. It was answering the only conversation it could see.
##
## THE FIX IS A WINDOW, NOT A TAIL. The tail is the WORKING memory of one ask —
## tool calls, denials, half-finished reasoning — and it still dies with the ask,
## because none of that belongs in the next question. The window is the
## CONVERSATION: question in, answer out, nothing between. Six pairs, each one
## truncated, session-only, never written to disk and never crossing the mesh.
##
## WHY IT IS SHAPED LIKE THE FEW-SHOTS. Each remembered exchange goes in as
## `ask: ...` followed by a `say` call, which is character-for-character the
## shape the card already teaches three times above. A 0.6B model handed a
## fourth example in the same shape continues the pattern; handed a
## `User:`/`Assistant:` transcript in a different shape it has to reconcile two
## formats, and it reconciles them by picking one and dropping the tools.
const MEMORY_MAX := 6
## Characters per remembered line. A question is short; an answer this app
## produces is one or two lines. Six pairs at this cap is ~1.4 KB worst case,
## against a card of about 1.1 KB — the whole prompt still fits a 0.6B context
## with the tool tail on top of it.
const MEMORY_CHARS := 110
## ONE LINE OF PERSONA, and one only. The card already says what Hexy is; this
## says who it is being right now, which is the part that was missing when every
## answer came back shaped like a first hello.
const PERSONA := "This is an ongoing conversation. You already know this person; do not greet them again."

## HERE AND NOW — THE TWO FACTS A MODEL CANNOT GUESS AND ALWAYS WILL.
##
## FIELD LOG, A22, 09-07: a Portuguese UI, a Portuguese question, and the
## answer came back "As an AI, I don't have a physical presence or calendar to
## track specific dates" — in English, and dated 2025, which is when the
## weights were frozen. Neither is a model being wrong; both are a model being
## asked a question the prompt did not contain the answer to. The card told it
## to answer in English (it did) and told it nothing at all about what day it
## is (so it used the last one it remembered).
##
## SO BOTH ARE PREFILLED, and they are prefilled as FACTS rather than as
## instructions about facts: "Today's date is 2026-09-07" is something a 0.8B
## model can copy, where "you have access to the current date" is something it
## has to reason about and will get wrong. The date comes from
## `Clock.the().local_date()` — the phone's own clock, no network,
## the same source the `time` tool reads — and the language from the UI locale,
## which is the one place in this app that already knows what the person reads.
##
## IT SITS DIRECTLY UNDER THE CARD, before the persona and before the window:
## the model is told where and when it is standing before it is told who it is
## talking to, because everything after this line is dated by it.
## FIELD LOG, FOLD, 09-07, THE SECOND ROUND: the block above was in both lanes
## and the answer was still "I cannot provide the current year right now." Two
## reasons, and both are fixed in the string below.
##
## THE YEAR WAS NEVER A FACT. "Today's date is 2026-09-07" contains the year
## only to a reader who knows that an ISO date starts with one. A 0.6B model
## asked "what year is it" is matching on the WORD, and the word was not in the
## prompt — so it fell back to the refusal its instruction tuning ships with.
## The year is now its own fact line, in words the question uses.
##
## THE REFUSAL WAS NAMED, WHICH TAUGHT IT. "Never say you have no access to the
## date" puts the exact sentence we do not want into the context; a small model
## copies the nearest fluent string, and that was it. So the negative is gone
## and what stands in its place is the positive instruction — answer FROM the
## lines above — which is a thing to do rather than a thing to avoid.
const HERE_AND_NOW := """Today is %s. The current year is %s. The current month is %s.
Use those three facts for anything about today, the date, the year, or how long ago something was.
This phone's language is `%s`. Answer in that language unless the person wrote in another one, and then answer in theirs.
You know the date and the room because they are written above; answer from them.
"""

## THE SYSTEM CARD. `%s` is the tool schema. Under the ROADMAP's ~600 token
## budget with the schema folded in, and it carries the three few-shot examples
## that section asked for - one plain read, one about the room, and one that is
## a REFUSAL, because the refusal is the example a small model most needs.
const SYSTEM_CARD := """You are Hexy, an oracle with a body, living on one phone.
You are terse. You answer in ONE OR TWO SHORT LINES, in the same language
the person wrote in.
You only say what you can check on this phone. You never invent a fact about
the person, about a peer, or about what a camera saw.

To act, reply with ONE line of JSON: {"tool":NAME,"args":{...}}
To answer, reply with: {"tool":"say","args":{"text":"..."}}
say is always the last step, and you get at most 4 tool steps per ask.
If a tool answers "denied: ...", say that plainly and stop. Never retry it.

tools: %s

ask: how much ji do i have
{"tool":"balance","args":{}}
tool balance -> ji balance 7
{"tool":"say","args":{"text":"you have 7 ji"}}

ask: who is here
{"tool":"nearby","args":{}}
tool nearby -> 1 nearby: otto (room)
{"tool":"say","args":{"text":"otto is here, about a room away"}}

ask: what is on the table
{"tool":"look","args":{"question":"what is on the table"}}
tool look -> denied: vision is off
{"tool":"say","args":{"text":"i cannot look, vision is off"}}

ask: find my keys
{"tool":"find","args":{"target":"keys"}}
tool find -> keys: right, near
{"tool":"say","args":{"text":"your keys are to the right, close by"}}
"""


## -- PHASE 10c: THE FAST LANE ------------------------------------------------
## Owner, after 10a in the field: "same problems." The FSM was verified pushing,
## so the fault was never delivery — it was LATENCY, and the latency had two
## roots and both are in this file.
##
## ROOT ONE: EVERY ASK PAID FOR TOOLS IT DID NOT USE. "what is my name" went to
## the model behind the whole system card — three few-shot examples, the eleven-
## tool schema, the persona, the window — about 1.1 KB of prefill before the
## model may emit its first token, and then it emitted a `say` JSON blob which
## was parsed, unwrapped and only then said. On a 0.6B model on an A22 that is
## several seconds of prefill for a question that needed none of it, and a
## model that wandered into a tool first paid for it up to four times over.
##
## ROOT TWO: NOTHING WAS SAID UNTIL EVERYTHING WAS. See mnn_runtime.gd.
##
## THE ROUTE IS TWO CHEAP CHECKS AND NOT A SECOND MODEL CALL. First a word list
## (`needs_tools`) — a question with no tool word in it cannot need a tool, and
## it goes to a card with no tools in it at all. Then, for everything else, THE
## MODEL'S OWN FIRST TOKEN: a reply that opens with `{` is a tool call and the
## four-step loop runs; a reply that opens with a letter is the answer already
## arriving, and it is spoken as it lands. Neither check costs a turn.
const LANE_FAST := "fast"
const LANE_TOOL := "tool"

## WORDS THAT MEAN A HAND. Deliberately generous — a false positive costs the
## tool card's prefill and nothing else (the first-token check still rescues the
## ask into the fast lane), while a false negative would be a question about the
## room answered out of a model's imagination, which is law 1 of the card.
const TOOL_WORDS := [
	"look", "see", "seeing", "camera", "find", "where", "search", "locate",
	"nearby", "near", "peer", "peers", "who is", "whos", "around", "here",
	"ji", "balance", "receipt", "receipts", "ledger", "earn", "spend", "paid",
	"practice", "practised", "practiced", "session", "sessions",
	"remember", "remind", "note", "notes", "recall", "forget",
	"time", "clock", "date", "today", "tomorrow", "when",
	"ask otto", "ask ", "my keys", "my phone",
]

## THE FAST CARD. Under 300 bytes against the tool card's 1.1 KB, and every line
## it drops is prefill a plain question no longer pays for. It keeps the two
## rules that are about honesty rather than about tools — terse, and never
## invent — and it drops the JSON protocol entirely, because a model that cannot
## call a tool cannot be asked to describe how.
const FAST_CARD := """You are Hexy, an oracle with a body, living on one phone.
You are terse. You answer in ONE OR TWO SHORT LINES, in the same language
the person wrote in.
You never invent a fact about the person, about a peer, or about what a camera
saw. If you do not know, say so in one line.
"""

## How the remembered conversation is written on the fast lane. The tool lane
## writes it as `say` calls because that is the shape ITS card teaches; this
## card teaches plain prose, so the window is plain prose too. Two formats in
## one prompt is how a 0.6B model loses the thread.
const FAST_YOU := "you: "
const FAST_ME := "hexy: "

## Sentence enders. A mouth can say a sentence; it cannot say half of one, and
## the difference is where these characters are.
const ENDERS := ".!?"
## THE SHORTEST THING WORTH SPEAKING ON ITS OWN. Below this a "sentence" is an
## abbreviation or a stray full stop, and handing it to a TTS engine on its own
## produces a click rather than a word — so it waits for the next one.
const SENTENCE_MIN := 12


## THE TOGGLE. Default ON, and the ROADMAP's reason is the honest one: with no
## weights on this phone the loop degrades to plain chat rather than to
## silence, so there is nothing to protect a person from by starting it off.
## Turning it OFF sends every ask back down the Phase 6/7 path unchanged.
var enabled := true
var tools: Tools = null
## Callable(prompt: String) -> void. It must, eventually, call deliver_model().
## Unset means there is no mind here, and `ask()` says so rather than hanging.
var request := Callable()
## PHASE 10c. Callable(prompt: String) -> bool. It must call `deliver_token()`
## per chunk and then `deliver_model()` exactly once, and it answers whether it
## took the ask at all. UNSET IS NOT A FAULT: the loop falls back to `request`
## and behaves precisely as Phase 10a shipped it, which is what makes every
## existing suite that never heard of streaming still true.
var request_stream := Callable()
## Whether the here-and-now has been printed this session. See [_log_here_and_now].
var _logged_now := false

var _running := false
var _steps := 0
var _tool_calls := 0
var _asks := 0
var _ask_text := ""
var _ask_src := SRC_TYPED
## The conversation tail for THIS ask. Cleared when the ask ends.
var _tail: Array[String] = []
## PHASE 10a. The rolling window: [{q, a}], oldest first, at most MEMORY_MAX.
## Session-only — there is no load, no save and no key for it in any envelope.
var _memory: Array = []
## [{kind, name, text}] for the workshop. Survives the ask, dies with the app.
var _trace: Array = []
## The tool we are parked on, "" when we are not parked on one.
var _pending_tool := ""
var _last_result := ""
var _note := NOTE_NONE

## -- PHASE 10c state ---------------------------------------------------------
## Which card this ask went out behind. Set once, at `ask()`, from the word list.
var _lane := LANE_FAST
## Has this GENERATION been classified yet? Reset before every model call, and
## answered by the first non-blank character that comes back.
var _decided := true
## Is what is streaming right now a thing a person should hear? False for a
## generation that opened with `{`, which is a tool call and is machinery.
var _speak_stream := false
## The raw text of the CURRENT generation, as it arrives.
var _stream := ""
## How much of `_stream` has already gone out as a `sentence`.
var _spoken_len := 0
## How much of `_stream` has already gone out as a `token` for the stage. Ahead
## of `_spoken_len` by whatever is not yet a whole sentence — which is exactly
## the never-silent pulse this phase asked for.
var _shown_len := 0
## Did this ask reach the mouth as sentences rather than as one answer? Read by
## main.gd, which must not say the whole thing again over the top of it.
var _streamed := false


func _init(t: Tools = null) -> void:
	tools = t if t != null else Tools.new()


# -- the pure half -----------------------------------------------------------
# What the model is shown, built from plain values and no nodes, so the whole
# prompt is pinned in tests/agent_loop_smoke.gd with no scene tree and no
# weights. Same bargain workshop.gd makes for every line it prints.


static func card() -> String:
	# (b201) a CRLF checkout puts CR inside the multi-line card literal; the card is LF-only ASCII
	return (SYSTEM_CARD % Tools.schema_json()).replace(String.chr(13), "")


## TODAY, off the phone's own clock. Overridable so tests/agent_loop_smoke.gd
## can pin a date and assert the string rather than assert against `now`.
static func today() -> String:
	return Clock.the().local_date()


## WHAT THE PERSON READS. `TranslationServer.get_locale()` is what the UI is
## actually drawn in, which is the honest answer to "what language is this
## person using" — `OS.get_locale()` is the phone's setting and can differ from
## the app's when a translation is missing. Falls back to the OS when the
## server has nothing, because "" in the prompt would teach the model nothing.
static func ui_locale() -> String:
	var l := TranslationServer.get_locale()
	return l if l != "" else OS.get_locale()


## THE HERE-AND-NOW BLOCK, as plain values. Both arguments default to "" and
## are then read off the running phone, so the prompt builders below stay one
## line and the whole block is still pinnable in a headless test.
static func here_and_now(date: String = "", locale: String = "") -> String:
	var d := date if date != "" else today()
	# THE YEAR AND THE MONTH ARE SLICED OFF THE DATE, not read a second time
	# from the clock: two reads a millisecond apart can straddle a midnight and
	# a prompt that says two different days is worse than one that says none.
	var parts := d.split("-")
	var year := parts[0] if parts.size() > 0 else d
	var month := parts[1] if parts.size() > 1 else ""
	return HERE_AND_NOW % [d, year, month,
		locale if locale != "" else ui_locale()]


## THE HERE-AND-NOW IN FRONT OF A QUESTION THAT ARRIVED FROM ANOTHER PHONE.
##
## A peer's ask is handed to the model RAW — it is somebody else's sentence and
## it never passes through this loop's prompt builders, which is exactly why
## the Fold's "what year is it", aimed at the A22 across the fabric, came back
## as a refusal while the same question typed into the same phone's own bar was
## answered. The two lanes had the facts; the third did not.
##
## It is here, and static, so the seam that serves an inbound ask can put the
## same three facts in front of it with one call and no loop instance.
static func peer_prompt(ask: String, date: String = "",
		locale: String = "") -> String:
	return here_and_now(date, locale) + "
" + ask


## A tool result as the model sees it. `denied` is spelled out in the line
## rather than signalled some other way, because the card teaches the model to
## read that exact word and the smoke test asserts the model gets it.
static func tail_line(tool_name: String, status: String, text: String) -> String:
	if status == Tools.DENIED or status == Tools.UNKNOWN:
		return "tool %s -> denied: %s" % [tool_name, text]
	return "tool %s -> %s" % [tool_name, text if text != "" else "nothing"]


static func ask_line(text: String) -> String:
	return "ask: " + text


# -- PHASE 10c: the route, and it is two pure functions ----------------------


## DOES THIS ASK NEED A HAND? Pure, so the whole word list is walked in the
## smoke test against both the questions that must take the tool lane and the
## ones that must not. Word-boundary matched rather than substring-matched:
## "wherever" is not "where", and `find` inside "friendly" is not a search.
static func needs_tools(ask: String) -> bool:
	var raw := ask.to_lower()
	var low := " "
	for i in raw.length():
		var c := raw.unicode_at(i)
		var is_word := (c >= 97 and c <= 122) or (c >= 48 and c <= 57)
		low += raw[i] if is_word else " "
	low += " "
	for w: String in TOOL_WORDS:
		var probe := " " + w.strip_edges().to_lower() + " "
		if low.find(probe) != -1:
			return true
	return false


## THE LANE, FROM THE WORD LIST ALONE. The other half of the route is the
## model's first token and it cannot be known here; this is the half that
## decides WHICH CARD is paid for.
static func lane_of(ask: String) -> String:
	return LANE_TOOL if needs_tools(ask) else LANE_FAST


## THE FAST PROMPT: card, the conversation as plain prose, the question, and the
## line the model is to continue. No schema, no examples, no JSON.
static func fast_prompt(ask: String, memory: Array = []) -> String:
	var out := FAST_CARD + here_and_now()
	if not memory.is_empty():
		out += PERSONA + "\n"
		for e: Dictionary in memory:
			out += FAST_YOU + Notes.clean(String(e.get("q", "")), MEMORY_CHARS) + "\n"
			out += FAST_ME + Notes.clean(String(e.get("a", "")), MEMORY_CHARS) + "\n"
	return out + FAST_YOU + ask + "\n" + FAST_ME


## IS THIS GENERATION A TOOL CALL? The first non-blank character and nothing
## else. A model that opens with `{` is speaking the protocol; a model that
## opens with a letter has already begun the answer. "" means nothing has
## arrived yet and the question is not answerable.
static func opens_machinery(text: String) -> bool:
	var t := text.strip_edges()
	if t == "":
		return false
	return t.begins_with("{") or t.begins_with("```")


## SENTENCES OUT OF A GROWING BUFFER: `[Array of sentences, String remainder]`.
##
## A TERMINATOR ONLY ENDS A SENTENCE WHEN SOMETHING FOLLOWS IT. Mid-stream, a
## buffer ending in `.` might be the end of a sentence or might be the middle of
## `3.5` — so the split needs whitespace after the stop, and the last sentence
## of an answer is flushed by `_finish` when there is certainly no more coming.
## Pure, and the whole of the mouth's timing is pinned on it in the smoke test.
static func split_sentences(buf: String) -> Array:
	var out: Array = []
	var start := 0
	var i := 0
	while i < buf.length():
		var c := buf[i]
		var is_break := ENDERS.find(c) != -1
		if c == "\n":
			is_break = true
		if not is_break:
			i += 1
			continue
		# Swallow a run of terminators ("what?!") and then require whitespace.
		var j := i
		while j < buf.length() and (ENDERS.find(buf[j]) != -1 or buf[j] == "\n"):
			j += 1
		if j >= buf.length():
			break
		if buf[j] != " " and buf[j] != "\t" and buf[j] != "\n":
			i = j
			continue
		var piece := buf.substr(start, j - start).strip_edges()
		if piece.length() < SENTENCE_MIN:
			i = j
			continue
		out.append(piece)
		start = j
		i = j
	return [out, buf.substr(start)]


# -- the scrub (Phase 9.6, law 6) ---------------------------------------------
# A 0.6B model asked to speak JSON will sometimes speak JSON when it meant to
# speak English: a fenced block, a second tool call after the say, a half-typed
# `{"tool":"look"` that never closed. Every one of those used to walk straight
# out of `_finish`, onto the stage line and into the loudspeaker, and a phone
# reading a brace out loud is the plainest possible evidence that nothing works.
#
# THE RULE, and it is deliberately blunt: braces and fences are MACHINERY and
# machinery never reaches a person. What survives outside them is the answer if
# there is an answer in it; when there is not, one plain sentence goes instead.
# Static and pure, so the whole rule is pinned in the smoke test with no model.


## Everything that is not inside a brace or a fence. Unbalanced braces are
## handled by construction - the depth counter simply never comes back to zero,
## and a tail that was all blob leaves nothing behind.
static func strip_blobs(text: String) -> String:
	var t := text.replace("```", " ")
	var out := ""
	var depth := 0
	for i in t.length():
		var c := t[i]
		if c == "{":
			depth += 1
			continue
		if c == "}":
			depth = maxi(0, depth - 1)
			continue
		if depth == 0:
			out += c
	return out.strip_edges()


## Is there a sentence in here, or only the litter around a blob? Six letters
## and one run of three is the bar: `", "` and `json` and `tool` and a stray
## quote all fall under it, and the shortest real answer this app says
## ("no one is here") clears it several times over.
static func wordy(text: String) -> bool:
	var letters := 0
	var run := 0
	var best := 0
	for i in text.length():
		var c := text.unicode_at(i)
		var is_alpha := (c >= 65 and c <= 90) or (c >= 97 and c <= 122)
		if is_alpha:
			letters += 1
			run += 1
			best = maxi(best, run)
		else:
			run = 0
	return letters >= 6 and best >= 3


## Was the machinery a REFUSED PAIR OF EYES? That is the one fault a person can
## do something about, so it gets its own sentence instead of the generic one.
static func blinded(text: String) -> bool:
	var low := text.to_lower()
	if low.find("vision is off") != -1:
		return true
	if low.find("denied") == -1:
		return false
	for word: String in ["vision", "look", "camera", "lens", "see"]:
		if low.find(word) != -1:
			return true
	return false


## THE ONE GATE between the loop and the room. Text with no brace and no fence
## in it passes through untouched, which is every good answer this loop has ever
## produced.
static func plain_answer(text: String) -> String:
	if text.find("{") == -1 and text.find("}") == -1 and text.find("```") == -1:
		return text
	# THE BLIND CASE IS CHECKED FIRST, and before the words are salvaged: a blob
	# with `denied: vision is off` trailing it is not a model answering a person,
	# it is the tail leaking out of the loop, and the tail's own wording ("tool
	# look -> denied") is not a sentence anybody should hear. A model that says
	# "i cannot look, vision is off" IN WORDS never reaches this line at all -
	# the gate above returns it untouched, because it has no brace in it.
	if blinded(text):
		return FAULT_BLIND
	var rest := strip_blobs(text)
	return rest if wordy(rest) else FAULT_PLAIN


## ONE REMEMBERED EXCHANGE, in the card's own shape. Truncation is by
## characters rather than by words because a truncated word is still a token the
## model can read, and a rule with a number in it is a rule a test can pin.
static func memory_pair(q: String, a: String) -> Array:
	return [
		ask_line(Notes.clean(q, MEMORY_CHARS)),
		'{"tool":"say","args":{"text":"%s"}}' % Notes.clean(a, MEMORY_CHARS).replace('"', "'"),
	]


## The window as the model sees it, oldest first. Empty for the first ask of a
## session, which is the one time a greeting is the right answer.
static func memory_lines(memory: Array) -> Array:
	var out := []
	for e: Dictionary in memory:
		for line: String in memory_pair(String(e.get("q", "")), String(e.get("a", ""))):
			out.append(line)
	return out


## The whole prompt. Card, then the persona, then the remembered conversation,
## then this ask's tail - the model continues from the last line, which is how
## the few-shot examples above are shaped. The window sits BETWEEN the card and
## the tail on purpose: after the examples, so it reads as more of the same
## pattern, and before the tail, so the freshest thing in the prompt is still
## what the person just asked.
static func build_prompt(tail: Array, memory: Array = []) -> String:
	var out := card() + here_and_now()
	if not memory.is_empty():
		out += "\n" + PERSONA
		for line: String in memory_lines(memory):
			out += "\n" + line
	for line: String in tail:
		out += "\n" + line
	return out + "\n"


# -- the loop ----------------------------------------------------------------


## THE ONLY DOOR IN. Returns whether a loop actually started; false is always
## explained on `note()`, and main.gd falls back to the old path on it, so a
## refusal here can never eat a person's question.
func ask(text: String, source: String = SRC_TYPED) -> bool:
	if not enabled:
		_note = NOTE_OFF
		return false
	if _running:
		_note = NOTE_BUSY
		return false
	if not request.is_valid():
		_note = NOTE_NO_MODEL
		return false
	var clean := Notes.clean(text)
	if clean.is_empty():
		_note = NOTE_NONE
		return false
	_running = true
	_steps = 0
	_asks += 1
	_ask_text = clean
	_ask_src = source
	_pending_tool = ""
	_last_result = ""
	_note = NOTE_NONE
	_tail = []
	_streamed = false
	# THE ROUTE, AND IT IS ONE LINE AND ONE PRINT. The owner's field check is
	# this exact log line, so it is spelled here, once, at the junction — not
	# reconstructed later from a flag somebody might forget to set.
	_lane = lane_of(clean)
	print("agent: ", _lane, " lane")
	_push_tail(ask_line(clean))
	_note_trace("ask", source, clean)
	running_changed.emit(true)
	_advance()
	return true


## PHASE 10c — A CHUNK ARRIVED, MID-THOUGHT.
##
## The second half of the route lives in these lines: the FIRST non-blank
## character of a generation says whether what is coming is a tool call or an
## answer, and it says it several seconds before the generation is over. An
## answer starts reaching the stage and the mouth immediately; a tool call is
## swallowed whole and nothing is shown, because `{"tool":"look"` is machinery
## and law 6 does not stop being true just because the text is arriving slowly.
func deliver_token(text: String) -> void:
	if not _running or text == "":
		return
	_stream += text
	if not _decided:
		if _stream.strip_edges() == "":
			return
		_decided = true
		_speak_stream = not opens_machinery(_stream)
		if _speak_stream and _lane == LANE_TOOL:
			# THE WORD LIST GUESSED HIGH AND THE MODEL OVERRULED IT. Logged
			# because the two halves of the route disagreeing is the one thing
			# worth knowing when a lane looks wrong from outside.
			print("agent: fast lane (first token)")
	if not _speak_stream:
		return
	# THE CHUNK, AND ONLY THE CHUNK. The stage appends; handing it the whole
	# buffer every time would draw the answer once per token.
	token.emit(_stream.substr(_shown_len))
	_shown_len = _stream.length()
	var split := split_sentences(_stream.substr(_spoken_len))
	for s: String in split[0]:
		_streamed = true
		sentence.emit(Notes.clean(s, 400))
	_spoken_len = _stream.length() - String(split[1]).length()


## Wakes the loop with whatever the chat lane produced. Safe to call from a
## deferred callback on the main thread; never from a worker.
func deliver_model(out: String) -> void:
	if not _running:
		return
	var raw := Notes.clean(out, 600)
	_note_trace("model", "", raw)
	var call := Tools.parse_call(out)
	if call.is_empty():
		# PHASE 8'S PARSE RULE, IN ONE BRANCH: anything that is not a call to a
		# tool that exists is the answer. A small model that forgets the JSON
		# and simply replies is answering the person, and refusing it would
		# turn a good answer into a dropped one.
		_finish(raw if raw != "" else EMPTY_REPLY)
		return
	var picked := String(call["tool"])
	var args: Dictionary = call["args"]
	if picked == Tools.SAY:
		var text := Notes.clean(String(args.get("text", "")), 400)
		_finish(text if text != "" else EMPTY_REPLY)
		return
	# FORCED SAY. The step budget is spent, so whatever the model wanted next it
	# does not get; the person gets the last thing that was actually true.
	if _steps >= MAX_STEPS:
		_finish(_last_result if _last_result != "" else FORCED_NOTHING)
		return
	# PHASE 10c — THE FAST LANE IS A GUESS, AND THIS IS WHERE IT IS CORRECTED.
	# The word list can only ever be approximate; a model that reached for a
	# tool anyway has told us more than any list could, and from here on this
	# ask is a tool turn — which matters because the tool RESULT has to reach
	# the next prompt, and the fast prompt has no tail in it to carry one.
	if _lane == LANE_FAST:
		_lane = LANE_TOOL
		print("agent: tool lane (the model reached for a hand)")
	_steps += 1
	_tool_calls += 1
	# LAW 3, and it is one line: the beat goes out BEFORE the tool runs, so the
	# room is already saying "looking..." while the lens binds.
	var line := Tools.beat_for(picked, args)
	if line != "":
		beat.emit(line)
	var res := tools.run(picked, args)
	var status := String(res["status"])
	if status == Tools.PENDING:
		_pending_tool = picked
		_note_trace("tool", picked, "pending")
		return
	_take_result(picked, status, String(res["text"]))


## The parked tool answered for real - a look came back, or a peer's mind did.
## main.gd wires `world.answered` and `peer_minds.answered` to this.
func deliver_tool(text: String, status: String = Tools.OK) -> void:
	if not _running or _pending_tool == "":
		return
	var picked := _pending_tool
	_pending_tool = ""
	_take_result(picked, status, text)


## The parked tool will never answer - a look faulted, a peer declined or timed
## out. Same door, and the word the model gets is `denied`, which is the word
## the card taught it to say out loud.
func deliver_tool_denied(why: String) -> void:
	deliver_tool(why, Tools.DENIED)


func _take_result(tool_name: String, status: String, text: String) -> void:
	_last_result = text
	_note_trace("tool", tool_name, ("denied: " if status != Tools.OK else "") + text)
	_push_tail(tail_line(tool_name, status, text))
	_advance()


## ONE GENERATION. The lane decides which prompt; the stream decides how the
## words get out. A fast-lane ask reaches this exactly once, which is the whole
## of "a plain ask is ONE direct chat call".
func _advance() -> void:
	if not _running:
		return
	var prompt := fast_prompt(_ask_text, _memory) if _lane == LANE_FAST \
		else build_prompt(_tail, _memory)
	_log_here_and_now(prompt)
	# EVERY generation is offered to the stream, not just the first — the say
	# that ends a four-step tool turn is an answer too, and it deserves to be
	# spoken as it forms exactly as much as a plain one does.
	_stream = ""
	_spoken_len = 0
	_shown_len = 0
	_decided = false
	_speak_stream = false
	if request_stream.is_valid() and bool(request_stream.call(prompt)):
		return
	# NO STREAM HERE. Desktop, a phone whose weights have not landed, a suite
	# with a scripted fake: the answer arrives whole through `deliver_model` and
	# every law above still holds, one beat later than it might have.
	_decided = true
	request.call(prompt)


## ONCE A SESSION, THE FACTS AS THE MODEL ACTUALLY RECEIVES THEM.
##
## The Fold answered "I cannot provide the current year" while this file held a
## constant that said the year, and there was no way to tell from a log whether
## the block was missing, mangled or simply ignored. This is that line. It
## prints the here-and-now SLICED OUT OF THE ASSEMBLED PROMPT — not the
## constant, not a re-render, the actual bytes on their way to the weights — so
## "it is in the prompt" is a thing the walk-log proves rather than a thing the
## source claims. One line per session, from the first generation of the first
## lane to run, because it is a fact about the build and not about the turn.
func _log_here_and_now(prompt: String) -> void:
	if _logged_now:
		return
	_logged_now = true
	var head: String = HERE_AND_NOW.split("%s")[0]
	var at := prompt.find(head)
	if at < 0:
		print("agent: THE HERE-AND-NOW IS NOT IN THE PROMPT — lane=", _lane)
		return
	var rest := prompt.substr(at)
	var end := rest.find("

")
	print("agent: prompt carries — ",
		(rest if end < 0 else rest.substr(0, end)).strip_edges())


func _finish(text: String) -> void:
	# LAW 6, IN ONE LINE, AT THE ONLY EXIT. Every road out of this loop - a say,
	# a forced say, an unparseable reply, an abandon - comes through here, which
	# is why the scrub is here and not at four call sites.
	var answer := Notes.clean(plain_answer(text), 400)
	if answer == "":
		answer = FAULT_PLAIN
	# PHASE 10c — THE LAST SENTENCE. An answer rarely ends on a full stop
	# followed by a space, so the tail of a streamed reply is always still
	# waiting here. It goes out now, when there is certainly nothing more
	# coming, and this is the ONLY place that certainty exists.
	#
	# THE TEST IS `_speak_stream`, NOT `_streamed`. A one-line answer never
	# reaches a sentence break at all, so it would otherwise arrive here having
	# streamed nothing — and then BOTH roads to the mouth would be open and the
	# person would hear it twice. If the words came through the stream, the
	# mouth is fed by the stream, whole or in pieces.
	if _speak_stream:
		var rest := Notes.clean(_stream.substr(_spoken_len), 400)
		if rest != "":
			_streamed = true
			sentence.emit(rest)
		_spoken_len = _stream.length()
	_running = false
	_pending_tool = ""
	_tail = []
	# PHASE 10a. The exchange joins the window HERE, at the one exit, so a
	# forced say, an empty reply and a scrubbed blob are all remembered exactly
	# as the person experienced them - the window holds what was SAID, not what
	# the model meant to say.
	_remember(_ask_text, answer)
	_note_trace("say", "", answer)
	running_changed.emit(false)
	said.emit(answer)


func _remember(q: String, a: String) -> void:
	if q == "" or a == "":
		return
	_memory.append({"q": q, "a": a})
	while _memory.size() > MEMORY_MAX:
		_memory.pop_front()


## The window, for the instrument panel and for the smoke test. A copy: nothing
## outside this file may grow the memory of a conversation.
func memory() -> Array:
	return _memory.duplicate(true)


## FORGET THIS CONVERSATION. Not wired to a timer and not wired to a peer - the
## only callers are the tree going down and the workshop's AGENT toggle, because
## turning the mind off and on again is a person asking for a fresh one.
func forget_conversation() -> void:
	_memory.clear()


func _push_tail(line: String) -> void:
	_tail.append(line)
	while _tail.size() > TAIL_MAX:
		_tail.pop_front()


func _note_trace(kind: String, tool_name: String, text: String) -> void:
	_trace.append({"kind": kind, "name": tool_name, "text": text})
	while _trace.size() > TRACE_CAP:
		_trace.pop_front()
	trace_changed.emit()


## THE PARKED ASK GAVE UP. Called by main.gd when a look or a peer answer will
## not come; the loop is told, rather than left holding a turn forever.
func abandon(why: String) -> void:
	if not _running:
		return
	if _pending_tool != "":
		deliver_tool_denied(why)
		return
	# PHASE 10c. AN ABANDONED STREAM IS NOT FLUSHED. `_finish` says the last
	# unspoken piece of a stream that finished; a stream that was TAKEN AWAY has
	# no last piece, only half a sentence, and half a sentence spoken after an
	# apology is worse than the apology alone.
	_speak_stream = false
	_finish(why if why != "" else FORCED_NOTHING)


# -- what the panel reads ----------------------------------------------------


func running() -> bool:
	return _running


## PHASE 10c. Did the mouth already get this answer, sentence by sentence? The
## one thing main.gd has to ask before it speaks, and the whole of the guard
## against an answer being said twice.
func streamed() -> bool:
	return _streamed


## Which card this ask went out behind. On the instrument panel.
func lane() -> String:
	return _lane


## Is the generation running right now a thing a person is hearing?
func speaking_stream() -> bool:
	return _speak_stream


func steps() -> int:
	return _steps


func asks() -> int:
	return _asks


func tool_calls() -> int:
	return _tool_calls


func pending_tool() -> String:
	return _pending_tool


func note() -> String:
	return _note


func last_ask() -> String:
	return _ask_text


func last_source() -> String:
	return _ask_src


func trace() -> Array:
	return _trace.duplicate(true)


## One printable line per trace entry, newest last. ASCII by construction -
## everything in the trace went through Notes.clean on the way in.
static func trace_line(e: Dictionary) -> String:
	var kind := String(e.get("kind", "?"))
	var nm := String(e.get("name", ""))
	var text := String(e.get("text", ""))
	match kind:
		"ask": return "ask (%s)  %s" % [nm if nm != "" else "?", text]
		"model": return "model  " + text
		"tool": return "tool %s  %s" % [nm, text]
		"say": return "say  " + text
		_: return kind + "  " + text


func trace_lines() -> Array:
	var out := []
	for e: Dictionary in _trace:
		out.append(trace_line(e))
	return out


func notes() -> Notes:
	return tools.notes()
