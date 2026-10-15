class_name CardPrompt
extends RefCounted

## THE CARD HALF OF QWEN'S PROMPT. Split out of qwen.gd so a headless test can
## exercise it without instantiating Qwen (which needs Mnn's native libs).
## Two jobs: (1) build the "cards: ..." schema line plus a few few-shot
## examples for [method Qwen.ground] to append, and (2) turn whatever the
## model actually said back into a Cards-shaped Dictionary.

const FEWSHOT_PATH: String = "res://scripts/logic/voice/cards_fewshot.json"
const MAX_FEWSHOT: int = 3
## How many examples ride in the live ground(): one, hex-matched, so the whole
## prompt stays inside the on-device budget (tests/test_core_qwen.gd).
const GROUND_FEWSHOT: int = 1

## Preloaded by path, not referenced by global class_name: a SceneTree test
## script loads this file directly, and in that entry-point context the
## engine has not yet registered every project class_name, so a bare "Cards"
## fails to resolve. qwen.gd itself is NOT preloaded here even though it
## preloads nothing of this file's either -- qwen.gd reaches CardPrompt by
## its global class_name, and preloading qwen.gd back from here would make
## the two files load each other, so first_sentences is kept as a tiny
## private copy below instead (see [method Qwen.first_sentences], which this
## mirrors exactly).
const CardsScript := preload("res://scripts/logic/voice/cards.gd")

## Keys stripped from Cards.schema() (and every nested object in it) before
## it is put on the wire: they explain the schema to a human, not to the
## model, and every character here is a character the 0.6B model has to read
## instead of thinking about the moment.
const STRIPPED_KEYS: Array = ["$schema", "$id", "description"]


# --- the schema line ---------------------------------------------------------

## Cards.schema() itself, minus $schema/$id/description, is ~1.9 KB of
## nested JSON Schema (title, allOf/if/then per type) -- a shape built for a
## validator, not for a 0.6B model's context window, and it alone blows the
## ~900-char prompt-growth budget. `compact_schema()` instead renders the
## SAME seven types/chips/refs Cards.schema() encodes -- straight off Cards'
## own CHIPS_BY_TYPE / LINE_REF_REQUIRED_BY_TYPE / HEX_REQUIRED_BY_TYPE
## tables, so the two can never drift apart -- as one flat object a small
## model can actually read: {types, chips, needs_line_ref, needs_hex,
## sentence}. `_strip()` is kept (and still used by tests reading
## Cards.schema() shape) for a caller that wants the full stripped schema.
static func compact_schema() -> Dictionary:
	var needs_line_ref: Array = []
	var needs_hex: Array = []
	for t in CardsScript.CHIPS_BY_TYPE.keys():
		if bool(CardsScript.LINE_REF_REQUIRED_BY_TYPE.get(t, false)):
			needs_line_ref.append(t)
		if bool(CardsScript.HEX_REQUIRED_BY_TYPE.get(t, false)):
			needs_hex.append(t)
	return {
		"types": CardsScript.CHIPS_BY_TYPE.keys(),
		"chips": CardsScript.CHIPS_BY_TYPE,
		"needs_line_ref": needs_line_ref,
		"needs_hex": needs_hex,
		"sentence": "<=120 chars, one clause, end punctuation only",
	}


static func _strip(v: Variant) -> Variant:
	if typeof(v) == TYPE_DICTIONARY:
		var d: Dictionary = v
		var out: Dictionary = {}
		for k in d.keys():
			if STRIPPED_KEYS.has(k):
				continue
			out[k] = _strip(d[k])
		return out
	if typeof(v) == TYPE_ARRAY:
		var a: Array = v
		var out_a: Array = []
		for e in a:
			out_a.append(_strip(e))
		return out_a
	return v


## Cards.schema() with $schema/$id/description stripped, recursively -- kept
## for a caller that wants the full JSON Schema tree rather than the compact
## summary `cards_line()` actually puts on the wire.
static func compact_full_schema() -> Dictionary:
	return _strip(CardsScript.schema())


## "cards: <compact schema JSON>", one line, no trailing separator.
static func cards_line() -> String:
	return "cards: " + JSON.stringify(compact_schema())


# --- few-shot examples --------------------------------------------------------

## Loads cards_fewshot.json, or [] when it is missing/unreadable/not an array.
static func load_fewshot() -> Array:
	if not FileAccess.file_exists(FEWSHOT_PATH):
		return []
	var f: FileAccess = FileAccess.open(FEWSHOT_PATH, FileAccess.READ)
	if f == null:
		return []
	var text: String = f.get_as_text()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_ARRAY:
		return []
	return parsed


## Up to `n` examples from `examples`, each stringified compactly. When
## `hex` is > 0, examples whose own "hex" field equals it are moved first
## (a trivial relevance pick -- the figure on the glass right now is the most
## relevant teaching case); ties and the rest keep their original order.
## Falls back to the first `n` examples when `hex` is 0/absent or nothing
## matches.
static func pick_fewshot(examples: Array, hex: int = 0, n: int = MAX_FEWSHOT) -> Array:
	if examples.is_empty() or n <= 0:
		return []
	if hex <= 0:
		return examples.slice(0, mini(n, examples.size()))
	var matched: Array = []
	var rest: Array = []
	for e in examples:
		var hex_v: Variant = (e as Dictionary).get("hex", null) if typeof(e) == TYPE_DICTIONARY else null
		if (typeof(hex_v) == TYPE_INT or typeof(hex_v) == TYPE_FLOAT) and int(hex_v) == hex:
			matched.append(e)
		else:
			rest.append(e)
	var ordered: Array = matched + rest
	return ordered.slice(0, mini(n, ordered.size()))


## "examples: <json>; <json>; <json>" for up to 3 picked examples, or "" when
## there are none to show (a missing/empty fewshot file, most often).
static func fewshot_line(hex: int = 0, n: int = MAX_FEWSHOT) -> String:
	return _join_examples(pick_fewshot(load_fewshot(), hex, n))


## Need names out of a "[needs: motion fading · dawn unknown]" ground line
## (N15 §2), normalised to the fewshot tag spelling: lower case, spaces to
## underscores -> ["motion_fading", "dawn_unknown"]; a "<door> closed" label
## (Needs._need_label) maps back to its "door_closed:<door>" tag. "" -> [].
## Parsing the line rather than threading a parallel Array through ground()
## keeps the line the single source of truth for what the model was told.
static func needs_from_line(needs_line: String) -> Array:
	var out: Array = []
	var s: String = needs_line.strip_edges()
	var colon: int = s.find(":")
	if colon < 0:
		return out
	s = s.substr(colon + 1).trim_suffix("]")
	for raw in s.split("·"):
		var name: String = raw.strip_edges().to_lower()
		if name == "":
			continue
		if name.ends_with(" closed"):
			out.append("door_closed:" + name.trim_suffix(" closed").replace(" ", "_"))
		else:
			out.append(name.replace(" ", "_"))
	return out


## Like [method pick_fewshot], but examples whose "needs" tag intersects
## `needs` come first (hex-matched ones among them ahead of the rest), so a
## needs line in the ground always gets a teaching case for that need. With
## no intersection it is exactly the hex-matched pick.
static func pick_fewshot_for(examples: Array, hex: int, needs: Array, n: int = MAX_FEWSHOT) -> Array:
	if examples.is_empty() or n <= 0:
		return []
	if needs.is_empty():
		return pick_fewshot(examples, hex, n)
	var tagged: Array = []
	var rest: Array = []
	for e in examples:
		var hit: bool = false
		if typeof(e) == TYPE_DICTIONARY:
			var tags: Variant = (e as Dictionary).get("needs", null)
			if typeof(tags) == TYPE_ARRAY:
				for t in (tags as Array):
					if needs.has(String(t)):
						hit = true
						break
		if hit:
			tagged.append(e)
		else:
			rest.append(e)
	if tagged.is_empty():
		return pick_fewshot(examples, hex, n)
	var ordered: Array = pick_fewshot(tagged, hex, tagged.size()) + rest
	return ordered.slice(0, mini(n, ordered.size()))


## `fewshot_line` with a need preference (see [method pick_fewshot_for]).
static func fewshot_line_for(hex_number: int, needs: Array, count: int = MAX_FEWSHOT) -> String:
	return _join_examples(pick_fewshot_for(load_fewshot(), hex_number, needs, count))


## Stringify picked examples, minus the "needs" tag: the tag is ours for
## picking, not a card field, and the model must not learn to emit it.
static func _join_examples(picked: Array) -> String:
	if picked.is_empty():
		return ""
	var parts: Array[String] = ([] as Array[String])
	for e in picked:
		if typeof(e) == TYPE_DICTIONARY and (e as Dictionary).has("needs"):
			var d: Dictionary = (e as Dictionary).duplicate()
			d.erase("needs")
			parts.append(JSON.stringify(d))
		else:
			parts.append(JSON.stringify(e))
	return "examples: " + "; ".join(parts)


# --- reply parsing -------------------------------------------------------------

## The model's reply, turned into a Cards Dictionary. When the text carries a
## valid card (fenced or bare JSON, per [method Cards.from_json]), that card
## wins. Otherwise, when a hexagram/line context is available (`hex` in
## 1..64 and `line_ref` in 1..6), the plain sentence is wrapped as a `line`
## card so a model that just talked still lands something on the glass.
## With no such context, a non-card reply is {} -- never half-fixed.
## (cr2, B12b) `possible`: the acts a person can call now (the chat's chip
## keys). A reply naming one of them ("act: <id>") carries it as "act"; one
## outside the set, or none, carries no "act" (dropped, never a second road).
static func reply_to_card(text: String, hex: int = 0, line_ref: int = 0, possible: Array = []) -> Dictionary:
	var card: Dictionary = _reply_card(strip_act(text), hex, line_ref)
	var act: String = reply_act(text, possible)
	if not card.is_empty() and act != "":
		card["act"] = act
	return card


static func _reply_card(text: String, hex: int, line_ref: int) -> Dictionary:
	var card: Dictionary = CardsScript.from_json(text, {"hex": hex, "line_ref": line_ref})
	if not card.is_empty():
		return card
	if hex < 1 or hex > 64 or line_ref < 1 or line_ref > 6:
		return {}
	var sentence: String = speech_of(text)
	if sentence == "":
		return {}
	# A wrapped sentence must still obey the `line` type's own rules (one
	# sentence, <=120 chars): oversized or multi-sentence text is cut down to
	# its first sentence (a private mirror of Qwen.first_sentences, kept here
	# to dodge a load cycle with qwen.gd -- see the preload note above)
	# rather than rejected outright, since this IS the fallback path for text
	# that never tried to be a card in the first place.
	sentence = _first_sentence(sentence)
	if sentence.length() > CardsScript.MAX_SENTENCE_LEN:
		sentence = sentence.substr(0, CardsScript.MAX_SENTENCE_LEN)
	return CardsScript.validate({
		"type": CardsScript.TYPE_LINE,
		"sentence": sentence,
		"chips": [],
		"line_ref": line_ref,
		"hex": hex,
	})


## The first sentence of `text` (through its terminator, a run of terminators
## counted as one), kept exactly as [method Qwen.first_sentences] would cut
## it for n=1. Text with no terminator at all comes back whole.
## WHAT OF A RAW ANSWER IS SPEECH. The model's first line, up to its first
## sentence end, when that line is a sentence and not scaffolding: a line
## with a fence, brace, bracket, angle bracket or a short `word:` header
## ("type: line", "State: …") is not speech, and neither is a "```" opener
## -- the next real line is tried instead. "" when nothing speakable is left.
static func speech_of(text: String) -> String:
	for raw_line in text.strip_edges().split("
"):
		var line: String = String(raw_line).strip_edges()
		if line == "" or line.begins_with("```"):
			continue
		if not is_speech_line(line):
			return ""  # scaffolding came first: the answer never tried to speak
		return _first_sentence(line)
	return ""


static func is_speech_line(line: String) -> bool:
	for bad in ["{", "}", "[", "]", "`", "<", ">"]:
		if line.contains(bad):
			return false
	var colon: int = line.find(":")
	if colon > 0 and colon <= 12:
		var head: String = line.substr(0, colon).strip_edges().to_lower()
		if _is_ident(head):
			if head in SCAFFOLD_HEADERS:
				return false
			var rest: String = line.substr(colon + 1).strip_edges()
			if rest == "" or rest.begins_with("\"") or rest.begins_with("'") 					or rest.is_valid_float() or rest in ["true", "false", "null"]:
				return false
	return true


## Keys a model emits as scaffolding ("text: ...", "json: ...") -- never speech.
const SCAFFOLD_HEADERS: Array[String] = [
	"text", "json", "answer", "output", "response", "cards", "type",
	"chips", "speech", "reply", "result", "assistant", "user",
	"system", "label", "title", "example", "examples",
]


## Alphabetic identifier: [a-z_][a-z0-9_]* with at least one letter. "6" / "6:15" fail.
static func _is_ident(s: String) -> bool:
	if s == "":
		return false
	var first: int = s.unicode_at(0)
	if not ((first >= 97 and first <= 122) or first == 95):
		return false
	for i in s.length():
		var c: int = s.unicode_at(i)
		if not ((c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95):
			return false
	return true


static func _first_sentence(text: String) -> String:
	var src: String = text.strip_edges()
	var i: int = 0
	while i < src.length():
		var c: String = src[i]
		if c == "." or c == "!" or c == "?" or c == "。":
			while i + 1 < src.length() and (src[i + 1] == "." or src[i + 1] == "!"
					or src[i + 1] == "?" or src[i + 1] == "。"):
				i += 1
			return src.substr(0, i + 1).strip_edges()
		i += 1
	return src


# --- (cr2, B12b) the act a reply may propose ----------------------------------

## The prompt's acts part: the acts possible now, by id, and how to name one.
## No bracket in the asked form: a reply holding one is not shown (actions.gd
## _voice_json). "" with no act possible: the model is asked for none.
static func acts_line(possible: Array) -> String:
	if possible.is_empty():
		return ""
	var ids: Array[String] = ([] as Array[String])
	for k in possible:
		ids.append(String(k))
	return "acts now: " + ", ".join(ids) + "; after the sentence write act: one of them, or act: none"


## Where the act part of a reply begins, -1 none: only the LAST "act:" (as a
## word, any case), and only when one single token follows it to the end. A
## mid-sentence "act:" ("Let's act: now") is words, never cut: the part
## opens the reply or a line, or follows a sentence's end.
static func _act_at(text: String) -> int:
	var low: String = text.to_lower()
	var i: int = low.rfind("act:")
	if i < 0 or (i > 0 and _is_word_char(low.unicode_at(i - 1))):
		return -1
	var rest: String = text.substr(i + 4).strip_edges()
	if rest == "" or rest.contains(" ") or rest.contains("
") or rest.contains("	"):
		return -1
	# It opens the reply, a line, or follows a finished sentence ("... . act: x").
	var before: String = text.substr(0, i).strip_edges(false, true)
	if before != "" and not before.ends_with("
") and not text.substr(0, i).ends_with("
"):
		var last: String = before.substr(before.length() - 1)
		if not (last in [".", "!", "?", "。"]):
			return -1
	return i


static func _is_word_char(c: int) -> bool:
	return (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95


## The reply without its act part: what is said.
static func strip_act(text: String) -> String:
	var i: int = _act_at(text)
	return text if i < 0 else text.substr(0, i).strip_edges()


## THE ONE ACT A REPLY PROPOSES: the id after "act:", kept only when it is in
## `possible` -- a chip key exactly, or the act part of exactly one key
## ("teach_practice_start" for "teach_practice_start:wave"). "" when none, none named, or not in
## the set: dropped, never another act instead.
static func reply_act(text: String, possible: Array) -> String:
	var i: int = _act_at(text)
	if i < 0 or possible.is_empty():
		return ""
	var rest: String = text.substr(i + 4).strip_edges()
	var id: String = ""
	for j in rest.length():
		var c: String = rest[j]
		if c == " " or c == "
" or c == "	" or c == "," or c == ";":
			break
		id += c
	id = id.strip_edges().trim_suffix(".").trim_suffix("!").trim_suffix("?")
	id = id.trim_prefix("\"").trim_suffix("\"").trim_prefix("'").trim_suffix("'")
	if id == "" or id.to_lower() == "none":
		return ""
	for k in possible:
		if String(k) == id:
			return id
	var hits: Array = possible.filter(func(k): return String(k).split(":")[0] == id)
	return String(hits[0]) if hits.size() == 1 else ""


## WITHOUT A MODEL (intent D30): the ask names the lowest line, so the speech
## proposes that line's act, when one of the possible acts serves it. The
## line's own act words (lines.gd) read: reward "practise a skill, or learn a
## new one"; company "meet a Hexy, or teach one". Seeking, arousal, calm and
## heading are acts of the body or the place, no tap does them: none.
const LINE_ACTS: Dictionary = {
	"reward": ["teach_practice_start", "learn_record_start"],
	"company": ["act_start", "learn_record_start"],
}


static func line_act(line_key: String, possible: Array) -> String:
	for want in LINE_ACTS.get(line_key, []):
		for k in possible:
			if String(k).split(":")[0] == String(want):
				return String(k)
	return ""
