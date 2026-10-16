class_name Qwen
extends Node

## The language layer: the figure, the two sentences, and one short answer.
##
## Qwen owns the prompt. It reads the figure from HexyStore, dresses it with
## KingWen.describe, hands a short grounded prompt to Mnn, and writes whatever
## comes back into store.answer. It is the only part of core that touches Mnn.
##
## PORT CUTS (s2 voice). Voice may load only voice, q6 and brain:
##   - the store (HexyStore, journal) is DUCK TYPED: bind() takes any Object
##     with the store's surface (head_bits/body_bits/primary, head/body/
##     hexagram/machine/human/last_flip, set_answer, hexagram_changed,
##     get_character). The shell binds the real HexyStore, as the frozen app did.
##   - Clock.now_ms() (scripts/core/clock.gd, senses) was the engine's ticks;
##     (B1) it is the one clock again, scripts/logic/senses/clock.gd
##     and nothing else; it is called directly. Same numbers.
##   - HexyConfig.peek() (scripts/core/config.gd) is HANDED IN as `config`
##     (any Object with get_value(key)). Null -- the default, and every run
##     until the config is ported -- is the frozen config's DEFAULTS built in
##     (scripts/core/config.gd: qwen.max_tokens 80, qwen.one_line_only true,
##     qwen.max_sentences 1): one sentence on the glass. (The frozen code with
##     no HexyConfig at all cut nothing; only tests ran that way, the app
##     always had the config.) A handed-in config overrides all three.
##   - With no model pack Mnn answers Voice.NO_VOICE; that line is stored and
##     published like any answer, and reply_to_card() turns it into NO card.

signal thought_started(question: String)
signal answer_ready(text: String)

## ask() returns this request's own completion signal. A rejected ask completes
## with an empty string on the next idle frame, never on another ask's answer.
class AskResult extends RefCounted:
	signal done(text: String)

const SYSTEM_LINE: String = "You are Hexy. Answer in one short sentence, plain ASCII. Speak as yourself about how you feel; never describe the lines you are given."
## (fx1, g546) The key clause is in the prompt ONLY when an [mb ...] line is: the small model, shown
## the key names with no [mb line to act on, echoed them back as its answer ("(hex) end with one key:
## show_again umbaly, the system is asking for ..."), and the chat printed it.
const MB_CLAUSE: String = " End with one key from: none, show_again, show_contrast, hold_still, name_skill."
## (lv1) The thought question asked for "this moment", and the small model answered by describing its
## own input ("The moment is represented by the field with a closed link and a reference to the
## line.") from the [me: ...] line's words (lines, linked, senses). It now asks how Hexy feels, which
## has no input to describe; the [me ...] line stays as context only.
const THOUGHT_QUESTION: String = "How do you feel right now?"
const COOLDOWN_MS: int = 3000
const MAX_TOKENS: int = 80
const MAX_NEIGHBOURS: int = 4

## The bound store (HexyStore in the shell), duck typed -- see PORT CUTS.
var _store = null
var _mnn: Mnn = null
var _names: Dictionary = {}
var _last_thought_ms: int = -COOLDOWN_MS * 2
var _thoughts: int = 0
var _busy: bool = false
var _active_result: AskResult = null
var _rejected_results: Array[AskResult] = []
var _last_ask_accepted: bool = false
## A change that arrived inside the cooldown and has not been spoken for yet.
var _owed: bool = false
## The figure the last thought was actually about, as bits | moving << 6.
var _spoken_key: int = -1
## The stream as it arrives, concatenated RAW. Tokens carry their own spacing,
## so gluing them with anything of our own would double it or lose it.
var _stream: String = ""
## When the current ask() started, for the ms= field of the hexy.qwen trace.
var _ask_started_ms: int = 0
## Whether the generate() just started was live, read right after the call --
## mnn clears its own `_live` before `done` fires, so `_on_done` is too late
## to ask; this is the only honest place to catch it.
var _ask_was_live: bool = false
var _ask_figure_bits: int = 0
var _ask_figure_key: int = -1
var _ask_is_thought: bool = false
## The lesson whose mb line the prompt carries, when one is attached. Duck
## typed and optional: with no lesson the prompt is exactly the pre-N8 one.
var _skill_lesson: Object = null

## HexyConfig, handed in by the shell (scripts/integration/hand_ins.gd) once
## the config is ported. Null: the frozen config defaults below.
static var config: Object = null

## The frozen HexyConfig defaults (scripts/core/config.gd, cb18a61), used when
## no config is handed in. qwen.max_tokens' default is MAX_TOKENS (80).
const DEFAULT_ONE_LINE_ONLY: bool = true
const DEFAULT_MAX_SENTENCES: int = 1

## D1: the last chip-action receipts ({type, chip, state, reason}), newest
## last, at most MAX_RECEIPTS; rendered by receipts_line() into ground().
var _receipts: Array = []
const MAX_RECEIPTS: int = 2
const MAX_RECEIPTS_CHARS: int = 60


func bind(store: Object, mnn: Mnn) -> void:
	_store = store
	_mnn = mnn
	if _mnn != null and not _mnn.done.is_connected(_on_done):
		_mnn.done.connect(_on_done)
	if _mnn != null and not _mnn.token.is_connected(_on_token):
		_mnn.token.connect(_on_token)
	if _mnn != null and not _mnn.generation_cancelled.is_connected(_on_generation_cancelled):
		_mnn.generation_cancelled.connect(_on_generation_cancelled)
	if _mnn != null and _mnn.has_signal("generation_idle") 			and not _mnn.is_connected("generation_idle", _on_generation_idle):
		_mnn.connect("generation_idle", _on_generation_idle)
	if _store != null and not _store.hexagram_changed.is_connected(_on_hexagram_changed):
		_store.hexagram_changed.connect(_on_hexagram_changed)


## Attach (or detach, with null) the skill lesson the prompt reads one bounded
## state line from. Qwen never calls teach, score or a knob on it.
func bind_skill_lesson(lesson: Object) -> void:
	_skill_lesson = lesson


## Busy while our own ask runs AND while a cancelled native stream still
## holds the lane: an ask now would only be refused ("Could not send").
func busy() -> bool:
	return _busy or (_mnn != null and _mnn.has_method("busy") and bool(_mnn.busy()))


func last_ask_accepted() -> bool:
	return _last_ask_accepted


func thoughts_fired() -> int:
	return _thoughts


# --- naming -----------------------------------------------------------------

## Short label for a figure; cached, since KingWen walks a table each time.
func label(bits: int) -> String:
	var b: int = bits & 63
	if not _names.has(b):
		_names[b] = KingWen.name(b)
	return String(_names[b])


# --- the prompt -------------------------------------------------------------

## Everything the model needs about this moment, in about 120 tokens.
##
## TWO FIGURES, NAMED SEPARATELY. The head is the oracle the person threw; the
## body is the one their senses are walking. A prompt that folded them into one
## figure would be describing a moment nobody is in.
## `skill_line` is `SkillLesson.qwen_state_line()`: mb's own one-line state plus
## the referee's half, appended straight after the organism line. It is READ
## ONLY -- nothing the model writes about it is ever recognition evidence, and
## the request it may name is bounded by `TeachingSupport.MENU_REQUEST_KINDS`.
func ground(head_desc: Dictionary, body_desc: Dictionary, machine_sentence: String,
		human_sentence: String, last_flip: Dictionary = {}, state_line: String = "",
		skill_line: String = "", knows_line: String = "", needs_line: String = "",
		doors_line: String = "", receipts_line: String = "") -> String:
	var parts: Array[String] = ([] as Array[String])
	parts.append(SYSTEM_LINE + (MB_CLAUSE if state_line.contains("[mb") or skill_line.contains("[mb") else ""))
	if state_line != "":
		parts.append(state_line)
	if skill_line != "":
		parts.append(skill_line)
	# N10 step 6: one more read-only line, straight after the mb line, naming
	# what this creature has had CONFIRMED that it can do and how often each
	# was taught -- "[knows: wave 6/1]". Omitted entirely while it is empty, so
	# a creature nobody has named anything for claims nothing.
	if knows_line != "":
		parts.append(knows_line)
	# N15 step 2 (docs/HEXY.md "Needs" / "Cards"): two more READ-ONLY lines,
	# straight after knows. `doors_line` is what this creature can sense right
	# now -- "[doors: eye+ ear- lens-]" (+ open, - closed; HEXY.md Cards bullet)
	# -- and `needs_line` is what it wants -- "[needs: motion fading · dawn
	# unknown]", at most three, highest first. Both are meter readings written
	# elsewhere (scripts/core/needs.gd); qwen never edits them and may only
	# suggest an activity THROUGH one of the seven cards, from these lines: never
	# a goal list, never a plugin name, never a door the phone cannot hold.
	# Either line is omitted entirely while empty.
	if doors_line != "":
		parts.append(doors_line)
	if needs_line != "":
		parts.append(needs_line)
	# D1: what the creature's last chip actions actually did -- "[did:
	# door/open=ok · door/install=rejected no_installer]" -- so it never claims
	# a door opened that did not. Omitted while empty.
	if receipts_line != "":
		parts.append(receipts_line)
	# N-cards step: the bounded card menu itself, plus a few teaching examples,
	# so the model answers in the shape docs/HEXY.md "Cards" promises rather
	# than free text. Split into scripts/core/qwen/card_prompt.gd so a headless
	# test can exercise the prompt-building and reply-parsing halves without
	# instantiating Qwen (which needs Mnn's native libs).
	parts.append(CardPrompt.cards_line())
	# With a needs line present the one example is need-matched first (a
	# fewshot tagged with a need named in the line), else hex-matched as before.
	var want: Array = CardPrompt.needs_from_line(needs_line)
	if receipts_line.contains("=rejected"):
		want.push_front("receipt_rejected")
	var fewshot: String = CardPrompt.fewshot_line_for(int(head_desc.get("number", 0)),
		want, CardPrompt.GROUND_FEWSHOT)
	if fewshot != "":
		parts.append(fewshot)
	parts.append("head " + _figure_line(head_desc))
	parts.append("body " + _figure_line(body_desc))
	parts.append("machine: " + machine_sentence)
	parts.append("human: " + human_sentence)
	parts.append("last line: " + _flip_line(last_flip))
	return "; ".join(parts)


## One figure, in one clause.
static func _figure_line(desc: Dictionary) -> String:
	return "figure %d %s (%s), lower trigram %s, upper %s, becomes %d %s" % [
		int(desc.get("number", 1)),
		String(desc.get("name", "")),
		String(desc.get("pinyin", "")),
		String(desc.get("lower", "")),
		String(desc.get("upper", "")),
		int(desc.get("transformed_number", 1)),
		String(desc.get("transformed_name", "")),
	]


## The line that turned last, in the fire's own words when it has any.
static func _flip_line(last_flip: Dictionary) -> String:
	var reason: String = String(last_flip.get("reason", ""))
	if last_flip.is_empty() or (reason == "" and int(last_flip.get("when", 0)) <= 0):
		return "no line has turned yet"
	if reason != "":
		return reason
	var line: int = clampi(int(last_flip.get("line", 0)), 0, 5)
	var word: String = "turned to yang" if bool(last_flip.get("to_yang", false)) else "turned to yin"
	return "line %d (%s) %s" % [line + 1, Pacing.LINE_NAMES[line], word]


## One short number: no leading zero, no trailing zeros ("0.82" -> ".82",
## "0.00" -> "0"). Keeps the state line short enough for a 0.6B model.
static func _short_num(v: float) -> String:
	var s: String = "%.2f" % v
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	if s.begins_with("0."):
		s = s.substr(1)
	return s


## One live organism-state line, built from Character.get_fly_state(). Duck
## typed and disposable: no anatomy, no lecture, just the numbers that are
## true right now. rest is GABA (the dFB sleep drive), read as a rest signal
## rather than named after the neuron that carries it.
static func organism_line(fs: Dictionary, posture: String = "") -> String:
	var da: String = _short_num(float(fs.get("dopamine", 0.0)))
	var oa: String = _short_num(float(fs.get("octopamine", 0.0)))
	var rest: String = _short_num(float(fs.get("gaba", 0.0)))
	var heading: String = String(fs.get("dominant_trigram", ""))
	var phase: String = String(fs.get("phase", ""))
	var startle: String = _short_num(float(fs.get("startle", 0.0)))
	var segs: Array[String] = ([] as Array[String])
	segs.append("state DA %s OA %s rest %s" % [da, oa, rest])
	segs.append("heading %s" % heading)
	segs.append("phase %s" % phase)
	segs.append("startle %s" % startle)
	if posture != "":
		segs.append("posture %s" % posture)
	return "[" + " | ".join(segs) + "]"


## D1: replace the recent receipts wholesale (last MAX_RECEIPTS kept).
func set_recent_receipts(receipts: Array) -> void:
	_receipts = receipts.slice(maxi(0, receipts.size() - MAX_RECEIPTS))


## D1: append one receipt (app.gd `_on_card_action`), keeping the last two.
func note_receipt(receipt: Dictionary) -> void:
	_receipts.append(receipt)
	set_recent_receipts(_receipts)


## "[did: door/open=ok · door/install=rejected no_installer]", or "" when
## there are none. Chip is its first word; accepted/requested read "ok".
## Oldest entries drop first until the line fits MAX_RECEIPTS_CHARS.
static func receipts_line(receipts: Array) -> String:
	var segs: Array[String] = ([] as Array[String])
	for r in receipts:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = r
		var chip: String = String(d.get("chip", "")).strip_edges().split(" ")[0]
		var state: String = String(d.get("state", ""))
		var seg: String = String(d.get("type", "?")) + ("/" + chip if chip != "" else "") + "="
		if state == "rejected":
			seg += "rejected"
			var why: String = String(d.get("reason", ""))
			if why != "":
				seg += " " + why
		else:
			seg += "ok" if state in ["accepted", "requested", "done", "ok"] else state
		segs.append(seg)
	while not segs.is_empty():
		var line: String = "[did: " + " · ".join(segs) + "]"
		if line.length() <= MAX_RECEIPTS_CHARS or segs.size() == 1:
			return line.substr(0, MAX_RECEIPTS_CHARS - 1) + "]" if line.length() > MAX_RECEIPTS_CHARS else line
		segs.remove_at(0)
	return ""


## The prompt for the two figures currently in the store, plus a question.
## (cr2) `acts`: the acts a person can call now, asked of a typed line only.
func prompt_now(question: String, acts: Array = []) -> String:
	var head_desc: Dictionary = KingWen.describe(0, 0)
	var body_desc: Dictionary = KingWen.describe(0, 0)
	var m: String = ""
	var h: String = ""
	var flip: Dictionary = {}
	var state_line: String = ""
	var skill_line: String = ""
	if _store != null:
		head_desc = KingWen.describe(
			_store.head_bits(), int(_store.head.get("moving", 0)))
		body_desc = KingWen.describe(
			_store.body_bits(), int(_store.body.get("moving", 0)))
		m = String(_store.machine.get("sentence", ""))
		h = String(_store.human.get("sentence", ""))
		flip = _store.last_flip
		var ch: Variant = _store.get_character() if _store.has_method("get_character") else null
		if ch != null and ch.has_method("get_fly_state"):
			state_line = organism_line(ch.get_fly_state())
	var knows: String = ""
	if _skill_lesson != null and _skill_lesson.has_method("qwen_state_line"):
		skill_line = String(_skill_lesson.qwen_state_line())
	if _skill_lesson != null and _skill_lesson.has_method("knows_line"):
		knows = String(_skill_lesson.knows_line())
	var body: String = ground(head_desc, body_desc, m, h, flip, state_line, skill_line, knows,
		"", "", receipts_line(_receipts))
	var now_line: String = moment_line(_moment)
	if now_line != "":
		body += "; " + now_line
	var acts_part: String = CardPrompt.acts_line(acts)
	if acts_part != "":
		body += "; " + acts_part
	return body + "; question: " + question


# --- (cr2, B12b) the acts possible now, and the one a reply proposes ----------

## The chat's chip keys now (screen_model.gd hands them in each tick).
var _acts: Array = []
## The acts the current ask was asked with (a thought is asked with none).
var _ask_acts: Array = []
## The last answer as said and the act it proposed ("" none): {text, act}.
var _reply: Dictionary = {}


func set_acts(keys: Array) -> void:
	_acts = keys.duplicate()


## The act the answer `text` proposed, in the set it was asked with; "" when
## `text` is not the last answer, or it proposed none.
func proposed_act(text: String) -> String:
	if String(_reply.get("text", "")) == "" or String(_reply.get("text", "")) != text.strip_edges():
		return ""
	return String(_reply.get("act", ""))


# --- the moment, handed in (ch1; intent.md D38, D39) -------------------------

## The phone's language (OS.get_locale_language), handed in by the shell
## (hand_ins.gd); "" when none was: the prompt then names none.
static var language: String = ""
## The moment the ring hands in each tick (actions.gd _voice_moment): keys
## name, lines (X's six bits), number_X/name_X, number_H/name_H, senses (six
## values, null absent), linked (names), language. Missing keys are absent.
var _moment: Dictionary = {}


func set_moment(m: Dictionary) -> void:
	_moment = m.duplicate(true)


## One read-only line: "[me: name Ana | lines 101101 figure 23 Bo | person
## figure 12 Pi | senses 1 0 - 1 - 0 | linked 2: a, b | answer in pt]".
## Each part only when its value is held; "" when nothing is.
static func moment_line(m: Dictionary) -> String:
	var segs: Array[String] = ([] as Array[String])
	if String(m.get("name", "")) != "":
		segs.append("name " + String(m["name"]))
	if m.get("lines") is int:
		var bits: String = ""
		for i in range(6):
			bits += "1" if (int(m["lines"]) >> i) & 1 == 1 else "0"
		var fig: String = "lines " + bits
		if m.get("number_X") != null:
			fig += " figure %d %s" % [int(m["number_X"]), String(m.get("name_X", ""))]
		segs.append(fig.strip_edges())
	if m.get("number_H") != null:
		segs.append(("person figure %d %s" % [int(m["number_H"]), String(m.get("name_H", ""))]).strip_edges())
	if m.get("senses") is Array:
		var vals: Array[String] = ([] as Array[String])
		for v in m["senses"]:
			vals.append("-" if v == null else str(v))
		segs.append("senses " + " ".join(vals))
	if m.get("linked") is Array:
		var names: Array = m["linked"]
		segs.append("linked %d%s" % [names.size(), (": " + ", ".join(names)) if not names.is_empty() else ""])
	if String(m.get("language", "")) != "":
		segs.append("answer in " + String(m["language"]))
	if segs.is_empty():
		return ""
	return "[me: " + " | ".join(segs) + "]"


# --- asking -----------------------------------------------------------------

## Ask one question about this moment. The returned signal belongs only to this
## request; a busy/runtime refusal resolves it with "" on the next idle frame.
func ask(question: String, automatic: bool = false) -> Signal:
	var result := AskResult.new()
	_last_ask_accepted = false
	if _busy or _mnn == null:
		_reject_result(result)
		return result.done
	_busy = true
	_active_result = result
	_stream = ""
	_ask_started_ms = Clock.now_ms()
	_ask_figure_bits = _store.primary() if _store != null else 0
	_ask_figure_key = _figure_key()
	_ask_is_thought = automatic
	_ask_acts = [] if automatic else _acts.duplicate()
	var prompt: String = prompt_now(question, _ask_acts)
	if not _mnn.try_generate(prompt, max_tokens()):
		_busy = false
		_active_result = null
		_stream = ""
		_reject_result(result)
		return result.done
	_last_ask_accepted = true
	if _busy:
		_ask_was_live = _mnn.live()
	return result.done


func _reject_result(result: AskResult) -> void:
	_rejected_results.append(result)
	_finish_rejected.call_deferred(result)


func _finish_rejected(result: AskResult) -> void:
	_rejected_results.erase(result)
	result.done.emit("")


## Ask "What is this moment?" on the store's own beat, at most once per 3 s.
##
## The cooldown thins the stream; it must not swallow its end. A change that
## arrives too soon is not dropped but OWED: one timer is armed for the rest
## of the cooldown, and when it rings the figure is spoken for -- unless the
## store has meanwhile come back to the figure we already answered, in which
## case there is nothing left to say.
func thought() -> bool:
	if busy():
		_owe(0)
		return false
	var now: int = Clock.now_ms()
	if now - _last_thought_ms < COOLDOWN_MS:
		_owe(COOLDOWN_MS - (now - _last_thought_ms))
		return false
	return _speak()


func _speak() -> bool:
	var key := _figure_key()
	ask(THOUGHT_QUESTION, true)
	if not _last_ask_accepted:
		_owe(250)
		return false
	_owed = false
	_last_thought_ms = Clock.now_ms()
	_spoken_key = key
	_thoughts += 1
	thought_started.emit(THOUGHT_QUESTION)
	return true


## What is on the glass right now, as one comparable number.
func _figure_key() -> int:
	if _store == null:
		return -1
	return (_store.primary() & 63) | ((int(_store.hexagram.get("moving", 0)) & 63) << 6)


## Arm the one trailing thought. A debt already owed is not owed twice: the
## timer already running will read the store as it finds it then, which is by
## definition the latest figure.
func _owe(wait_ms: int) -> void:
	if _owed:
		return
	_owed = true
	if is_inside_tree() and get_tree() != null:
		var wait_s: float = maxf(0.01, float(wait_ms) / 1000.0)
		get_tree().create_timer(wait_s).timeout.connect(_settle)
	else:
		_settle.call_deferred()


func _settle() -> void:
	if not _owed:
		return
	if busy():
		return
	_owed = false
	if _figure_key() == _spoken_key:
		return
	var left: int = COOLDOWN_MS - (Clock.now_ms() - _last_thought_ms)
	if left > 0:
		_owe(left)
		return
	_speak()


func _on_hexagram_changed(_h: Dictionary) -> void:
	thought()


## Only our own live ask collects tokens; a late token from a cancelled or
## foreign stream (no _busy / no active request) is ignored.
func _on_token(t: String) -> void:
	if not _busy or _active_result == null:
		return
	_stream += t


## The cancelled lane came free: an owed thought may speak now.
func _on_generation_idle() -> void:
	if _owed and not busy():
		_settle()


func _on_generation_cancelled() -> void:
	if not _busy:
		return
	_busy = false
	var result := _active_result
	_active_result = null
	_stream = ""
	if result != null:
		_reject_result(result)
	if _ask_is_thought:
		_owe(0)
	if _owed:
		_settle.call_deferred()


## The model's reply, as a Cards Dictionary (see CardPrompt.reply_to_card):
## a valid card wins outright; a plain sentence is wrapped as a `line` card
## when the store currently has a figure and a turned line to point it at,
## else {}. Additive -- nothing about `_on_done`'s own plain-text path
## changes; a caller that wants cards on the glass calls this alongside it.
func reply_to_card(text: String) -> Dictionary:
	return _reply_to_card_text(text)


## N15 -- ASK ABOUT A TAPPED CARD, through the one ask() path: the card's own
## sentence is the question, the prompt is the same grounded prompt every
## thought uses, and the answer lands in store.answer / `answer_ready` exactly
## as any other. The caller (app.gd `_on_card_tapped`) turns the answer into a
## card with reply_to_card(text) and pushes it onto the stream. Returns the
## `done` Signal ask() returns; `answer_ready` (never emitted here) when
## there is no card sentence or no Mnn to ask.
func ask_card(card: Dictionary) -> Signal:
	var sentence: String = String(card.get("sentence", "")).strip_edges()
	if sentence == "" or _mnn == null:
		return answer_ready
	return ask("reply to this card: " + sentence)


func _reply_to_card_text(text: String) -> Dictionary:
	## NO MODEL, NO CARD: the fixed no-voice line is a line, never a card.
	if text.strip_edges() == Mnn.NO_VOICE:
		return {}
	var hex: int = 0
	var line_ref: int = 0
	if _store != null:
		var desc: Dictionary = KingWen.describe(
			_store.head_bits(), int(_store.head.get("moving", 0)))
		hex = int(desc.get("number", 0))
		var flip: Dictionary = _store.last_flip
		var reason: String = String(flip.get("reason", ""))
		if not flip.is_empty() and (reason != "" or int(flip.get("when", 0)) > 0):
			line_ref = clampi(int(flip.get("line", 0)), 0, 5) + 1
	return CardPrompt.reply_to_card(text, hex, line_ref, _ask_acts)


func _on_done(text: String) -> void:
	if not _busy:
		return
	_busy = false
	var result := _active_result
	_active_result = null
	var model_chars: int = text.strip_edges().length()
	var out: String = text.strip_edges()
	var fell_back: bool = false
	if out == "":
		out = _stream.strip_edges()
	# (cr2) The reply road: the act part is read against the set asked, then
	# cut off; what is said is the sentence alone.
	var card: Dictionary = _reply_to_card_text(out) if not _ask_is_thought else {}
	var act: String = CardPrompt.reply_act(out, _ask_acts)
	out = CardPrompt.strip_act(out)
	if out == "":
		out = Judgements.for_bits(_ask_figure_bits)
		fell_back = true
		act = ""
	out = clip(out)
	# A thought is no answer: it never overwrites the answer's proposal (a
	# thought finishing before the next tick would drop the answer's chip).
	if not _ask_is_thought:
		_reply = {"text": out.strip_edges(), "act": act, "card": card}
	var obsolete_thought: bool = _ask_is_thought and _figure_key() != _ask_figure_key
	if obsolete_thought:
		_owe(0)
	if _store != null and not obsolete_thought:
		_store.set_answer(out)
	var backend: String = _mnn.backend_name() if _mnn != null else "none"
	var live: bool = _ask_was_live
	var elapsed_ms: int = Clock.now_ms() - _ask_started_ms
	print("hexy.qwen backend=%s live=%s ms=%d chars=%d fallback=%s" % [
		backend, live, elapsed_ms, model_chars, fell_back])
	if not obsolete_thought:
		answer_ready.emit(out)
	if result != null:
		result.done.emit(out)
	if _owed:
		_settle.call_deferred()


# --- the shape of an answer -------------------------------------------------

## THE TOKEN BUDGET, from the drawer when there is one. MAX_TOKENS (the frozen
## config default, 80) is the budget with none handed in.
func max_tokens() -> int:
	# A freed drawer is no drawer (frozen HexyConfig.peek() checked validity).
	var cfg: Object = config if is_instance_valid(config) else null
	if cfg == null:
		return MAX_TOKENS
	return int(cfg.get_value("qwen.max_tokens"))


## CUT THE ANSWER DOWN TO THE GLASS. A model asked for one or two short
## sentences will sometimes give five, and the bubble is one line wide, so the
## answer is trimmed HERE rather than hoped for in the prompt. With no config
## handed in, the frozen defaults hold: one line, one sentence.
func clip(text: String) -> String:
	# A freed drawer is no drawer (frozen HexyConfig.peek() checked validity).
	var cfg: Object = config if is_instance_valid(config) else null
	if cfg == null:
		if not DEFAULT_ONE_LINE_ONLY:
			return text
		return first_sentences(text, DEFAULT_MAX_SENTENCES)
	if not bool(cfg.get_value("qwen.one_line_only")):
		return text
	return first_sentences(text, int(cfg.get_value("qwen.max_sentences")))


## The first `n` sentences of `text`, kept WITH their terminators. A sentence
## ends at . ! ? or the Chinese full stop -- the four marks the model actually
## reaches for -- and a run of them ("?!") ends ONE sentence, not two. Text
## carrying no terminator at all is one sentence and comes back whole, because
## a truncated stream is still the only answer there is.
static func first_sentences(text: String, n: int) -> String:
	if n <= 0:
		return text.strip_edges()
	var src: String = text.strip_edges()
	var count: int = 0
	var i: int = 0
	while i < src.length():
		if _is_terminator(src[i]) and not _is_ellipsis(src, i):
			while i + 1 < src.length() and _is_terminator(src[i + 1]):
				i += 1
			count += 1
			if count >= n:
				return src.substr(0, i + 1).strip_edges()
		i += 1
	return src


## (ch7) "..." is a pause, not an end: "I am feeling something... calm." is one sentence, and a cut
## at the dots left the unfinished "I am feeling something...".
static func _is_ellipsis(src: String, i: int) -> bool:
	if src[i] != ".":
		return src[i] == "…"
	return (i + 1 < src.length() and src[i + 1] == ".") or (i > 0 and src[i - 1] == ".")


static func _is_terminator(c: String) -> bool:
	return c == "." or c == "!" or c == "?" or c == "。"


# --- embedding --------------------------------------------------------------

func embed(text: String) -> PackedFloat32Array:
	return _mnn.embed(text)
