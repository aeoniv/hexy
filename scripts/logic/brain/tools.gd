extends RefCounted
## THE HANDS. Phase 8: the registry the local mind is given, and one thin
## adapter per organ this app already has.
##
## NO NEW ORGANS. Every tool below is a handful of lines over a seam that
## already existed and that a thumb could already reach: `look` is the same
## `WorldSense.look` the workshop's look button calls, `ask_peer` is the same
## `PeerMinds.ask` the ask sheet's send button calls, `balance` reads the
## ledger the workshop already prints. That is deliberate and it is the whole
## safety argument of this phase:
##
## A TOOL NEVER WIDENS CONSENT. A tool call hits exactly the gates a thumb
## would, in exactly the same order, because it is the same call. `look` with
## VISION off is refused by WorldSense on its first line, the same line that
## refuses the workshop button; `ask_peer` still crosses the far phone's
## consent gate and still costs ji. Nothing here has a bypass, an override or a
## "the model asked nicely" branch, and there is no method in this file that
## reaches past a seam into the thing behind it.
##
## DENIED IS AN ANSWER. A refused tool returns `denied` with the seam's own
## word for why, and AgentLoop hands that word to the model, which must then
## say it out loud. A model that quietly retried, or that answered as if it had
## looked, would be the one failure mode this phase cannot have.
##
## PENDING IS AN ANSWER TOO. Two tools cannot answer in the frame they are
## called - a look is a camera bind plus an inference, an ask is another phone.
## They return `pending`, the loop parks, and `AgentLoop.deliver_tool()` is
## called when the real answer lands. There is no blocking wait anywhere here.

const Notes = preload("res://scripts/logic/brain/notes.gd")

## Every tool name, and the order they are printed to the model in.
const SAY := "say"
const LOOK := "look"
## PHASE 9. `look` asks a question about the frame in front of the lens once;
## `find` keeps asking the same grounded question until the thing is in the
## frame or the person stops it. Two tools rather than an argument on one,
## because they are two different promises about the camera and the model has
## to be able to tell them apart in a card that is four lines long.
const FIND := "find"
const NEARBY := "nearby"
const ASK_PEER := "ask_peer"
const BALANCE := "balance"
const LEDGER_RECENT := "ledger_recent"
const PRACTICE_RECENT := "practice_recent"
const REMEMBER := "remember"
const RECALL := "recall"
const TIME := "time"

const NAMES := [SAY, LOOK, FIND, NEARBY, ASK_PEER, BALANCE, LEDGER_RECENT,
	PRACTICE_RECENT, REMEMBER, RECALL, TIME]

## THE SCHEMA THE MODEL IS SHOWN, and it is the schema this file dispatches on:
## one list, so a tool that is advertised is a tool that runs and a tool that
## runs is a tool that was advertised. Compact on purpose - the chat lane is a
## 0.6B model and the card has a budget.
const SCHEMA := [
	{"tool": SAY, "args": {"text": "str"}},
	{"tool": LOOK, "args": {"question": "str"}},
	{"tool": FIND, "args": {"target": "str"}},
	{"tool": NEARBY, "args": {}},
	{"tool": ASK_PEER, "args": {"name": "str", "question": "str"}},
	{"tool": BALANCE, "args": {}},
	{"tool": LEDGER_RECENT, "args": {"n": "int"}},
	{"tool": PRACTICE_RECENT, "args": {}},
	{"tool": REMEMBER, "args": {"text": "str", "when": "str"}},
	{"tool": RECALL, "args": {"query": "str"}},
	{"tool": TIME, "args": {}},
]

## Result kinds. `ok` carries words, `denied` carries the seam's refusal,
## `pending` means the answer arrives later through the loop.
const OK := "ok"
const DENIED := "denied"
const PENDING := "pending"
const UNKNOWN := "unknown"

## What the room says while a step runs. ONE BEAT PER STEP is a Phase 8 law:
## a mind with hands that moved them silently would be the least trustworthy
## thing this app has ever shipped. Lower case and terse, like every other
## stage line.
const BEAT_LOOK := "looking..."
## A FIND'S BEAT IS ONCE PER ARMING since Phase 11 — twenty detections a second
## is not something a stage line can carry, and what carries a running find to
## the person is the reticle and the rate-limited spoken guidance instead. A
## loop that said "looking for keys..." once and then re-opened the camera
## fourteen more times in silence would be the least honest thing in this app.
const BEAT_FIND := "looking for %s..."
const BEAT_NEARBY := "checking who is here"
const BEAT_ASK := "asking %s..."
const BEAT_BALANCE := "checking ji"
const BEAT_LEDGER := "checking receipts"
const BEAT_PRACTICE := "checking practice"
const BEAT_REMEMBER := "noting that down"
const BEAT_RECALL := "checking my notes"
const BEAT_TIME := "checking the clock"
## `say` is the answer itself, and the answer is already a beat. A second beat
## announcing that Hexy is about to speak would be the room narrating itself.
const BEAT_SAY := ""

## The one thing a tool may not do: run without a name anybody advertised.
const NOTE_UNKNOWN := "no such tool"


## Named `is_known` rather than `is_tool`: `Script.is_tool()` is a real engine
## method (it reports whether a script carries @tool) and a static of ours with
## that name is shadowed by it on every `Tools.is_tool(x)` call site - silently,
## and with a zero-argument signature, so the call fails at runtime inside a
## parser whose whole job is not to fail.
static func is_known(tool_name: String) -> bool:
	return NAMES.has(tool_name)


## The compact JSON the system card carries. One line, ASCII, no whitespace a
## tokenizer would have to pay for.
static func schema_json() -> String:
	return JSON.stringify(SCHEMA)


## WHAT THE MODEL SAID, READ AS DEFENSIVELY AS POSSIBLE. Returns {} for
## anything that is not a call to a tool that exists - and {} is not an error
## here, it is the signal to SAY the line instead, which is Phase 8's parse
## rule in one word.
##
## Tolerated, because a small model does all of them: a fenced block, prose
## before the brace, prose after the closing brace, and a missing `args`.
static func parse_call(out: String) -> Dictionary:
	var s := out.strip_edges()
	if s.is_empty():
		return {}
	# Fences first: the body of the fence is the candidate, not the fence.
	if s.begins_with("```"):
		var nl := s.find("\n")
		if nl == -1:
			return {}
		s = s.substr(nl + 1)
		var close := s.find("```")
		if close != -1:
			s = s.substr(0, close)
		s = s.strip_edges()
	var open_brace := s.find("{")
	if open_brace == -1:
		return {}
	var close_brace := s.rfind("}")
	if close_brace <= open_brace:
		return {}
	var body := s.substr(open_brace, close_brace - open_brace + 1)
	var raw: Variant = JSON.parse_string(body)
	if not (raw is Dictionary):
		return {}
	var d := raw as Dictionary
	# `is String` rather than a cast: a model that emitted a NUMBER under this
	# key is not naming a tool, and String(123) is not a constructor GDScript
	# has anyway - the cast would be a crash inside a defensive parser.
	if not (d.get("tool") is String):
		return {}
	var picked := String(d["tool"]).strip_edges().to_lower()
	if not is_known(picked):
		return {}
	var args: Variant = d.get("args", {})
	return {"tool": picked, "args": args if args is Dictionary else {}}


## The one line the room says while this step runs. "" means the step is the
## answer itself and the answer is its own beat.
static func beat_for(tool_name: String, args: Dictionary) -> String:
	match tool_name:
		LOOK: return BEAT_LOOK
		FIND: return BEAT_FIND % Notes.clean(String(args.get("target", "it")), 24)
		NEARBY: return BEAT_NEARBY
		ASK_PEER: return BEAT_ASK % Notes.clean(String(args.get("name", "them")), 24)
		BALANCE: return BEAT_BALANCE
		LEDGER_RECENT: return BEAT_LEDGER
		PRACTICE_RECENT: return BEAT_PRACTICE
		REMEMBER: return BEAT_REMEMBER
		RECALL: return BEAT_RECALL
		TIME: return BEAT_TIME
		_: return BEAT_SAY


static func result(status: String, text: String) -> Dictionary:
	return {"status": status, "text": Notes.clean(text, 400)}


# -- the live half -----------------------------------------------------------
# Every organ is OPTIONAL. A tool whose organ is not wired answers plainly
# rather than crashing - a desktop rig, a test and a phone mid-boot are all
# that case, and none of them is a bug.

## {world, presence, radar, minds, ledger, practice, notes}
var ctx := {}


func _init(context: Dictionary = {}) -> void:
	ctx = context


func notes() -> Notes:
	if not (ctx.get("notes") is Notes):
		ctx["notes"] = Notes.new()
	return ctx["notes"]


## RUNS ONE STEP. Never blocks, never retries, never widens a gate.
func run(tool_name: String, args: Dictionary) -> Dictionary:
	match tool_name:
		LOOK: return _look(args)
		FIND: return _find(args)
		NEARBY: return _nearby()
		ASK_PEER: return _ask_peer(args)
		BALANCE: return _balance()
		LEDGER_RECENT: return _ledger_recent(args)
		PRACTICE_RECENT: return _practice_recent()
		REMEMBER: return _remember(args)
		RECALL: return _recall(args)
		TIME: return _time()
		_: return result(UNKNOWN, NOTE_UNKNOWN)


## THE SAME CALL THE WORKSHOP'S LOOK BUTTON MAKES. `WorldSense.look` returns
## false on its first line while VISION is off, and that false is the whole of
## the consent law here: there is no second path into a lens in this file.
func _look(args: Dictionary) -> Dictionary:
	var world: Object = ctx.get("world")
	if world == null:
		return result(DENIED, "there is no lens on this device")
	var q := String(args.get("question", ""))
	if q.strip_edges().is_empty():
		q = "what do you see"
	if not world.call("look", q):
		# The seam's own word, unedited. "vision is off" is what the workshop
		# prints for the same refusal, and the model is about to say it aloud.
		var why := String(world.call("note"))
		return result(DENIED, why if why != "" else "the lens refused")
	return result(PENDING, "")


## THE SAME CALL THE WORKSHOP'S FIND FIELD MAKES, and it starts the same
## detector. The consent gate is WorldSense's first line again — a model cannot
## arm a find on a phone with VISION off — and since Phase 11 the SECOND gate is
## the vocabulary: a model that asks for "keys" is refused with the same honest
## sentence a person is, because a tool that quietly searched for the nearest
## COCO class instead would be a lie told to the mind as well as to the room.
func _find(args: Dictionary) -> Dictionary:
	var world: Object = ctx.get("world")
	if world == null:
		return result(DENIED, "there is no lens on this device")
	var target := Notes.clean(String(args.get("target", "")), 60)
	if target.strip_edges().is_empty():
		return result(DENIED, "there was nothing to look for")
	if not world.call("find", target, -1):
		var why := String(world.call("note"))
		return result(DENIED, why if why != "" else "the lens refused")
	return result(PENDING, "")


## PRESENT PEERS, AS WORDS. Names and a distance BAND, never a coordinate and
## never a metre: the raw fix is a gift between present peers (privacy law,
## docs/ROADMAP.md) and handing one to a language model is exactly the leak
## that law exists to prevent. `touch` / `room` / `far` are the transport's own
## three classes, which is all the radar dial draws from either.
func _nearby() -> Dictionary:
	var presence: Object = ctx.get("presence")
	if presence == null:
		return result(OK, "nobody nearby")
	var visitors: Dictionary = presence.get("visitors")
	if visitors.is_empty():
		return result(OK, "nobody nearby")
	var radar: Object = ctx.get("radar")
	var prox: Dictionary = radar.get("proximity") if radar != null else {}
	var parts := []
	for fid: String in visitors:
		var who := Notes.clean(String((visitors[fid] as Dictionary).get("name", "hexy")), 24)
		var band := String(prox.get(fid, "room"))
		parts.append("%s (%s)" % [who if who != "" else "hexy", band])
	return result(OK, "%d nearby: %s" % [parts.size(), ", ".join(parts)])


## THE SAME CALL THE ASK SHEET'S SEND BUTTON MAKES, gates and ji unchanged: the
## far phone still rules on it, the ask still costs, and the answer still comes
## back through `peer_minds.answered`. The model names a PERSON, not a fabric
## id - it has never been shown one and it is not going to be.
func _ask_peer(args: Dictionary) -> Dictionary:
	var minds: Object = ctx.get("minds")
	var presence: Object = ctx.get("presence")
	if minds == null or presence == null:
		return result(DENIED, "there is no one to ask")
	var want := Notes.clean(String(args.get("name", "")), 24).to_lower()
	var q := Notes.clean(String(args.get("question", "")))
	if q.is_empty():
		return result(DENIED, "there was no question to pass on")
	var visitors: Dictionary = presence.get("visitors")
	var found := ""
	for fid: String in visitors:
		var who := String((visitors[fid] as Dictionary).get("name", "")).to_lower()
		if who == want or (want != "" and who.find(want) != -1):
			found = fid
			break
	if found == "":
		return result(DENIED, "nobody called %s is here" % [want if want != "" else "that"])
	var models: PackedStringArray = minds.call("models_of",
		(visitors[found] as Dictionary).get("cap", null))
	if models.is_empty():
		return result(DENIED, "%s has no mind to ask" % want)
	var aid := String(minds.call("ask", found, models[0], q))
	if aid == "":
		return result(DENIED, "the question did not go out")
	return result(PENDING, "")


func _balance() -> Dictionary:
	var ledger: Object = ctx.get("ledger")
	if ledger == null:
		return result(OK, "no ji ledger on this device")
	return result(OK, "ji balance %d" % int(ledger.call("balance")))


## THE RECEIPTS, AS THE LEDGER ACTUALLY KEEPS THEM. `n` is accepted and bounded
## because the schema promises it, but see the ROADMAP BUILT note: this ledger
## keeps COUNTS and a last line, not a list, and inventing a list here would be
## the new organ this phase promised not to build.
func _ledger_recent(args: Dictionary) -> Dictionary:
	var ledger: Object = ctx.get("ledger")
	if ledger == null:
		return result(OK, "no ji ledger on this device")
	var n := clampi(int(args.get("n", 3)), 1, 20)
	var last := String(ledger.call("last_line"))
	var line := "%d receipts out, %d in (asked for %d)" % [
		int(ledger.call("receipts_out")), int(ledger.call("receipts_in")), n]
	if last.strip_edges() != "":
		line += "; last: " + last
	return result(OK, line)


## OWN PRACTICE ONLY. There is no argument to this tool and there is not going
## to be one: a mind answers for its owner (ROADMAP law), and a tool that took
## a peer's name here would be the exact thing that law forbids.
func _practice_recent() -> Dictionary:
	var practice: Object = ctx.get("practice")
	if practice == null:
		return result(OK, "no practice recorded")
	var sessions := int(practice.call("sessions"))
	if sessions == 0:
		return result(OK, "no practice recorded")
	var line := "%d sessions, %d minutes" % [sessions, int(practice.call("minutes"))]
	var w := String(practice.call("last_witness_line"))
	if w.strip_edges() != "":
		line += "; " + w
	return result(OK, line)


func _remember(args: Dictionary) -> Dictionary:
	var n := notes().remember(String(args.get("text", "")),
		String(args.get("when", "")))
	if n.is_empty():
		return result(DENIED, "there was nothing to remember")
	return result(OK, "noted: " + Notes.line_of(n))


func _recall(args: Dictionary) -> Dictionary:
	var hits := notes().recall(String(args.get("query", "")))
	if hits.is_empty():
		return result(OK, "nothing noted about that")
	var lines := []
	for h: Dictionary in hits:
		lines.append(Notes.line_of(h))
	return result(OK, "; ".join(lines))


## The wall clock, and nothing else. The sexagenary day the ROADMAP marked
## optional is not here: there is no calendar organ in this repo to be thin
## over, and computing one inside a tool adapter would be the new organ this
## phase promised not to build. See the BUILT note.
func _time() -> Dictionary:
	var c: Clock = Clock.the()
	var t: Dictionary = c.local_date_dict()
	var lt: Dictionary = c.local_time()
	return result(OK, "%04d-%02d-%02d %02d:%02d local" % [
		int(t["year"]), int(t["month"]), int(t["day"]),
		int(lt["hour"]), int(lt["minute"])])
