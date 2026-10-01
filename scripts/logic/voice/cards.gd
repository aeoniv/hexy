class_name Cards
extends RefCounted

## THE CARD MENU. The creature's voice is not free text: it is one of seven
## card TYPES, each with a fixed set of chips (buttons) that go with it. A
## card is {type, sentence, chips, line_ref, hex}, and nothing reaches the
## glass that `validate()` has not first blessed -- a card that fails any
## one rule comes back as {}, never half-fixed.
##
## This shape is the ChatGPT wire contract verbatim (see
## docs/plans/ping-chatgpt-cards.md, "## Reply"): it is what qwen is
## actually prompted with, so cards.gd must match it exactly, not a
## convenient local variant.
##
## SEVEN TYPES, ONE ENUM OF CHIPS EACH:
##   line      -- a plain remark, no buttons                    chips: []
##   ask-name  -- the creature wants to be called something     chips: [name, later]
##   door      -- something wants to open (an addon, a plugin)  chips: [open door, install]
##   peer      -- another creature is near                      chips: [share clock, ignore]
##   forecast  -- a reading of where the day is going            chips: []
##   startle   -- something sudden happened                      chips: []
##   ask-duet  -- a local pairing request                        chips: [accept, decline]
##
## line_ref (1..6, which strut/line) and hex (1..64, current hexagram) are
## `null` when not applicable. `line` and `door` are the only types that
## carry both (they point back at the exact strut and cast that produced
## the card); `forecast` carries only `hex`; everything else carries
## neither. ask-duet is the exception: its line_ref is a session ID string.
##
## door/peer/forecast are UNSOLICITED -- the creature brings them up on its
## own, nobody asked -- and so they are rate-limited to at most one per hour
## by [method allow_unsolicited] / [CardStream.push]. line/ask-name/startle
## are answers to something already happening (a thought, a name prompt, a
## jolt) and are never gated.
##
## PACING NOTE: `scripts/core/iching/pacing.gd` (class Pacing) exposes no
## request-rate gate of its own -- it paces WHICH LINE OF THE HEXAGRAM turns,
## not how often the creature volunteers a card. So this file carries its own
## minimal 1/hour gate ([UnsolicitedGate]) rather than reaching into Pacing
## for something that is not there.

const TYPE_LINE: String = "line"
const TYPE_ASK_NAME: String = "ask-name"
const TYPE_DOOR: String = "door"
const TYPE_PEER: String = "peer"
const TYPE_FORECAST: String = "forecast"
const TYPE_STARTLE: String = "startle"
## Local pairing request; line_ref is its exact session ID, never a hexagram line.
const TYPE_ASK_DUET: String = "ask-duet"

const MAX_SENTENCE_LEN: int = 120
const DOORS: Array = ["eye", "ear", "mouth", "place", "lens", "tarsi", "antenna", "pulse", "shutter", "speaker", "wire"]

## THE FIXED CHIP ENUM, ONE ARRAY PER TYPE. A card's `chips` must equal this
## set exactly (same members, IN THIS ORDER -- the schema's `const` clauses
## are order-sensitive -- no extras, no duplicates, no omissions) -- the
## chip list is not something a card author chooses per instance, it is the
## type's own fixed shape.
const CHIPS_BY_TYPE: Dictionary = {
	TYPE_LINE: [],
	TYPE_ASK_NAME: ["name", "later"],
	TYPE_DOOR: ["open door", "install"],
	TYPE_PEER: ["share clock", "ignore"],
	TYPE_FORECAST: [],
	TYPE_STARTLE: [],
	TYPE_ASK_DUET: ["accept", "decline"],
}

## Presentation only: the fixed chip value still goes to card_actions with its card_id.
const CHIP_LABELS_BY_TYPE: Dictionary = {
	TYPE_ASK_NAME: {"name": "name it", "later": "decide later"},
	TYPE_DOOR: {"open door": "open door", "install": "install add-on"},
	TYPE_PEER: {"share clock": "share clock", "ignore": "ignore"},
	TYPE_ASK_DUET: {"accept": "accept", "decline": "decline"},
}


static func chip_label(type: String, chip: String) -> String:
	var labels: Dictionary = CHIP_LABELS_BY_TYPE.get(type, {})
	return String(labels.get(chip, chip))

## Whether a type's card carries a `line_ref` (1..6) and/or a `hex`
## (1..64), per the schema's per-type allOf clauses. A type not carrying a
## field must have that field be `null`; a type carrying it must have an
## integer in range.
const LINE_REF_REQUIRED_BY_TYPE: Dictionary = {
	TYPE_LINE: true,
	TYPE_ASK_NAME: false,
	TYPE_DOOR: true,
	TYPE_PEER: false,
	TYPE_FORECAST: false,
	TYPE_STARTLE: false,
	TYPE_ASK_DUET: false,
}

const HEX_REQUIRED_BY_TYPE: Dictionary = {
	TYPE_LINE: true,
	TYPE_ASK_NAME: false,
	TYPE_DOOR: true,
	TYPE_PEER: false,
	TYPE_FORECAST: true,
	TYPE_STARTLE: false,
	TYPE_ASK_DUET: false,
}

## Cards the creature brings up on its own, rather than in answer to
## something. Rate-limited; see [UnsolicitedGate].
const UNSOLICITED_TYPES: Array = [TYPE_DOOR, TYPE_PEER, TYPE_FORECAST, TYPE_ASK_DUET]

const HOUR_MS: int = 3600000


# --- validation --------------------------------------------------------------

## Returns a CLEAN card (only the five known fields, in canonical shape) when
## `d` obeys every rule, else {}. Never throws, never partially accepts.
static func validate(d: Dictionary) -> Dictionary:
	if typeof(d) != TYPE_DICTIONARY:
		return {}

	if not d.has("type"):
		return {}
	var t: String = String(d.get("type", ""))
	if not CHIPS_BY_TYPE.has(t):
		return {}

	if not d.has("sentence"):
		return {}
	var sentence_v: Variant = d.get("sentence", null)
	if typeof(sentence_v) != TYPE_STRING:
		return {}
	var sentence: String = String(sentence_v)
	if sentence.length() < 1 or sentence.length() > MAX_SENTENCE_LEN:
		return {}
	if not _is_one_sentence(sentence):
		return {}

	var chips_r: Variant = validate_chips(t, d.get("chips", null))
	if typeof(chips_r) != TYPE_ARRAY:
		return {}
	var chips: Array = chips_r

	if not d.has("line_ref"):
		return {}
	var line_ref: Variant = d.get("line_ref", null)
	if t == TYPE_ASK_DUET:
		if not line_ref is String or String(line_ref).is_empty():
			return {}
	else:
		if not _ref_is_valid(line_ref, LINE_REF_REQUIRED_BY_TYPE[t], 1, 6):
			return {}
		if line_ref != null:
			line_ref = int(line_ref)

	if not d.has("hex"):
		return {}
	if not _ref_is_valid(d.get("hex", null), HEX_REQUIRED_BY_TYPE[t], 1, 64):
		return {}
	var hex: Variant = d.get("hex", null)
	if hex != null:
		hex = int(hex)

	var clean: Dictionary = {
		"type": t,
		"sentence": sentence,
		"chips": chips,
		"line_ref": line_ref,
		"hex": hex,
	}
	# Local routing fields are added after qwen's strict five-field wire.
	if d.has("card_id"):
		if not d["card_id"] is String or String(d["card_id"]).is_empty():
			return {}
		clean["card_id"] = String(d["card_id"])
	if d.has("door"):
		if t != TYPE_DOOR or not d["door"] is String or not DOORS.has(String(d["door"])):
			return {}
		clean["door"] = String(d["door"])
	if d.has("peer"):
		if t != TYPE_PEER or not d["peer"] is String or String(d["peer"]).is_empty():
			return {}
		clean["peer"] = String(d["peer"])
	if d.has("origin"):
		if not (d["origin"] in ["composer", "context"]):
			return {}
		clean["origin"] = d["origin"]
	return clean


## true when `v` obeys the field's requiredness: `null` when `required` is
## false, or an int in [lo, hi] when `required` is true (a float that is an
## exact integer is accepted too).
static func _ref_is_valid(v: Variant, required: bool, lo: int, hi: int) -> bool:
	if not required:
		return v == null
	if not _is_int_like(v):
		return false
	var i: int = int(v)
	return i >= lo and i <= hi


## The chips for `t`, when `chips_v` is exactly the fixed enum for that type
## (same members, in the fixed order -- the schema's `const` clauses fix the
## order too, no extras, no dupes, no misses) -- else null (a Variant, not
## an Array, so a legitimately empty chip list can never be mistaken for a
## rejection; check `typeof(result) == TYPE_ARRAY` before trusting it).
static func validate_chips(t: String, chips_v: Variant) -> Variant:
	if not CHIPS_BY_TYPE.has(t):
		return null
	var allowed: Array = CHIPS_BY_TYPE[t]
	if typeof(chips_v) != TYPE_ARRAY:
		# Omitted (null) chips default to "the empty set was meant", which
		# only a type whose own fixed enum is itself empty can satisfy.
		if allowed.is_empty() and chips_v == null:
			return []
		return null
	var got: Array = chips_v
	if got.size() != allowed.size():
		return null
	for i in range(got.size()):
		if typeof(got[i]) != TYPE_STRING:
			return null
		if String(got[i]) != allowed[i]:
			return null
	# Canonical order: the fixed table's own order, which the caller already
	# matched exactly.
	return allowed.duplicate()


static func _is_int_like(v: Variant) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) == TYPE_FLOAT:
		return is_equal_approx(float(v), roundf(float(v)))
	return false


## ONE SENTENCE, per the schema's pattern `^[^.!?]*(?:[.!?])?$`: no . ! or ?
## anywhere except optionally as the very last character.
static func _is_one_sentence(text: String) -> bool:
	for i in range(text.length()):
		var c: String = text[i]
		if c == "." or c == "!" or c == "?":
			if i != text.length() - 1:
				return false
	return true


# --- from_json ----------------------------------------------------------------

## Qwen answers in prose sometimes: "Sure! ```json {...} ``` hope that helps".
## `from_json` scans every fence body and then the whole text for balanced
## {...} blocks (string-aware), and returns the FIRST one that validates. An
## unterminated trailing block (the stream hit max tokens) is closed and
## tried too. Before validate each candidate is repaired with `repair()`
## (sentence cut to one sentence <=120 chars; missing chips/line_ref/hex
## filled from `ctx`). Nothing valid -> {} and `last_reject` says why.
static var last_reject: String = ""

static func from_json(s: String, ctx: Dictionary = {}) -> Dictionary:
	last_reject = ""
	if typeof(s) != TYPE_STRING:
		last_reject = "not_string"
		return {}
	var bodies: Array[String] = _fence_bodies(s)
	bodies.append(s)
	var saw_json: bool = false
	for body in bodies:
		for block in json_blocks(body):
			var parsed: Variant = JSON.parse_string(block)
			if typeof(parsed) != TYPE_DICTIONARY:
				continue
			saw_json = true
			var card: Dictionary = validate(repair(parsed, ctx))
			if not card.is_empty():
				return card
			last_reject = "invalid " + String((parsed as Dictionary).get("type", "?"))
	if not saw_json:
		last_reject = "no_json"
	print("hexy.cards reject=", last_reject)
	return {}


## Candidate {...} blocks of `body`, in order: every balanced top-level block
## (braces inside JSON strings ignored), then -- when the text ends inside an
## open block -- that block closed off (open string quoted, braces/brackets
## shut). Returns substrings; parsing is the caller's.
static func json_blocks(body: String) -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	var stack: Array[String] = ([] as Array[String])
	var start: int = -1
	var in_str: bool = false
	var esc: bool = false
	for i in range(body.length()):
		var c: String = body[i]
		if in_str:
			if esc:
				esc = false
			elif c == "\\":
				esc = true
			elif c == "\"":
				in_str = false
			continue
		if start == -1:
			if c == "{":
				start = i
				stack = (["}"] as Array[String])
			continue
		if c == "\"":
			in_str = true
		elif c == "{":
			stack.append("}")
		elif c == "[":
			stack.append("]")
		elif c == "}" or c == "]":
			if stack.is_empty() or stack[-1] != c:
				start = -1  # mismatched: drop this block, rescan onward
				stack.clear()
				continue
			stack.pop_back()
			if stack.is_empty():
				out.append(body.substr(start, i - start + 1))
				start = -1
	if start != -1:
		var tail: String = body.substr(start).strip_edges()
		if in_str:
			tail += "\""
		elif tail.ends_with(","):
			tail = tail.substr(0, tail.length() - 1)
		stack.reverse()
		out.append(tail + "".join(stack))
	return out


## Pre-validate repair, never touching the wire shape: `sentence` cut to its
## first sentence and MAX_SENTENCE_LEN; `chips` null/missing -> the type's
## fixed enum; `line_ref`/`hex` missing (or null where the type requires
## one) -> ctx["line_ref"]/ctx["hex"] when in range, else null.
static func repair(d: Dictionary, ctx: Dictionary = {}) -> Dictionary:
	var r: Dictionary = d.duplicate()
	var t: String = String(r.get("type", ""))
	if r.get("sentence", null) is String:
		var sent: String = _first_sentence(String(r["sentence"]))
		if sent.length() > MAX_SENTENCE_LEN:
			sent = sent.substr(0, MAX_SENTENCE_LEN).strip_edges()
		r["sentence"] = sent
	if not CHIPS_BY_TYPE.has(t):
		return r
	if r.get("chips", null) == null:
		r["chips"] = (CHIPS_BY_TYPE[t] as Array).duplicate()
	if t == TYPE_ASK_DUET:
		return r
	for pair in [["line_ref", LINE_REF_REQUIRED_BY_TYPE, 6], ["hex", HEX_REQUIRED_BY_TYPE, 64]]:
		var key: String = pair[0]
		var need: bool = bool((pair[1] as Dictionary)[t])
		if not need:
			if not r.has(key):
				r[key] = null
			continue
		if r.get(key, null) == null:
			var v: int = int(ctx.get(key, 0))
			r[key] = v if v >= 1 and v <= int(pair[2]) else null
	return r


## First sentence through its terminator run; whole text when none.
static func _first_sentence(text: String) -> String:
	var src: String = text.strip_edges()
	var i: int = 0
	while i < src.length():
		if src[i] in [".", "!", "?"]:
			while i + 1 < src.length() and src[i + 1] in [".", "!", "?"]:
				i += 1
			return src.substr(0, i + 1).strip_edges()
		i += 1
	return src


## Every ``` fence body in `s`, in order (language tag line skipped).
static func _fence_bodies(s: String) -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	var from: int = 0
	while true:
		var open_idx: int = s.find("```", from)
		if open_idx == -1:
			break
		var body: String = _strip_fence(s.substr(open_idx))
		out.append(body)
		var close_idx: int = s.find("```", open_idx + 3)
		if close_idx == -1:
			break
		from = close_idx + 3
	return out


## Strips one ```json ... ``` or ``` ... ``` fence, if the text has one;
## otherwise returns the text unchanged. Only the FIRST fence is honoured.
static func _strip_fence(s: String) -> String:
	var open_idx: int = s.find("```")
	if open_idx == -1:
		return s
	var after_open: int = open_idx + 3
	# Skip an optional language tag ("json") up to the next newline.
	var newline_idx: int = s.find("\n", after_open)
	var lang: String = s.substr(after_open, (newline_idx - after_open)) if newline_idx != -1 else ""
	var content_start: int = (newline_idx + 1) if (newline_idx != -1 and lang.strip_edges().length() <= 16 and not lang.contains("{")) else after_open
	var close_idx: int = s.find("```", content_start)
	if close_idx == -1:
		return s.substr(content_start)
	return s.substr(content_start, close_idx - content_start)


# --- schema -------------------------------------------------------------------

## The card's JSON schema, VERBATIM as ChatGPT drafted it in
## docs/plans/ping-chatgpt-cards.md ("## Reply", "1. Strict JSON Schema") --
## this is the schema qwen is actually prompted with, embedded here as a
## JSON string and parsed so the two never drift apart.
const _SCHEMA_JSON: String = """
{
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://ix64.local/hexy/qwen-card.schema.json",
  "title": "Hexy qwen card",
  "type": "object",
  "additionalProperties": false,
  "required": ["type", "sentence", "chips", "line_ref", "hex"],
  "properties": {
    "type": {
      "type": "string",
      "enum": ["line", "ask-name", "door", "peer", "forecast", "startle", "ask-duet"]
    },
    "sentence": {
      "type": "string",
      "minLength": 1,
      "maxLength": 120,
      "pattern": "^[^.!?]*(?:[.!?])?$",
      "description": "One sentence; a terminal punctuation mark is optional."
    },
    "chips": {
      "type": "array",
      "uniqueItems": true,
      "items": {
        "type": "string",
        "enum": ["name", "later", "open door", "install", "share clock", "ignore", "accept", "decline"]
      }
    },
    "line_ref": {
      "anyOf": [
        {"type": "null"},
        {"type": "string", "minLength": 1},
        {"type": "integer", "minimum": 1, "maximum": 6}
      ]
    },
    "hex": {
      "anyOf": [
        {"type": "null"},
        {"type": "integer", "minimum": 1, "maximum": 64}
      ]
    }
  },
  "allOf": [
    {
      "if": {"properties": {"type": {"const": "ask-duet"}}},
      "then": {
        "properties": {
          "chips": {"const": ["accept", "decline"]},
          "line_ref": {"type": "string", "minLength": 1},
          "hex": {"type": "null"}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "line"}}},
      "then": {
        "properties": {
          "chips": {"const": []},
          "line_ref": {"type": "integer", "minimum": 1, "maximum": 6},
          "hex": {"type": "integer", "minimum": 1, "maximum": 64}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "ask-name"}}},
      "then": {
        "properties": {
          "chips": {"const": ["name", "later"]},
          "line_ref": {"type": "null"},
          "hex": {"type": "null"}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "door"}}},
      "then": {
        "properties": {
          "chips": {"const": ["open door", "install"]},
          "line_ref": {"type": "integer", "minimum": 1, "maximum": 6},
          "hex": {"type": "integer", "minimum": 1, "maximum": 64}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "peer"}}},
      "then": {
        "properties": {
          "chips": {"const": ["share clock", "ignore"]},
          "line_ref": {"type": "null"},
          "hex": {"type": "null"}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "forecast"}}},
      "then": {
        "properties": {
          "chips": {"const": []},
          "line_ref": {"type": "null"},
          "hex": {"type": "integer", "minimum": 1, "maximum": 64}
        }
      }
    },
    {
      "if": {"properties": {"type": {"const": "startle"}}},
      "then": {
        "properties": {
          "chips": {"const": []},
          "line_ref": {"type": "null"},
          "hex": {"type": "null"}
        }
      }
    }
  ]
}
"""

## Parses `_SCHEMA_JSON` fresh each call (cheap, tiny document) so the
## returned Dictionary is always a plain, mutable copy with no shared state
## between callers.
static func schema() -> Dictionary:
	var parsed: Variant = JSON.parse_string(_SCHEMA_JSON)
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


# --- unsolicited pacing --------------------------------------------------------

## THE MINIMAL 1/HOUR GATE. Pacing (scripts/core/iching/pacing.gd) has no
## request-rate concept to call into -- it gates which LINE turns, not how
## often the creature speaks up unprompted -- so this is a small standalone
## gate, scoped to one instance (usually the one living inside a CardStream)
## rather than a global static, so tests never leak state between cases.
class UnsolicitedGate:
	extends RefCounted

	var _last_allowed_ms: int = -HOUR_MS * 2

	## true and records `now_ms` when at least an hour has passed since the
	## last allowed unsolicited card; false (and no record) otherwise.
	func allow(now_ms: int) -> bool:
		if now_ms - _last_allowed_ms < HOUR_MS:
			return false
		_last_allowed_ms = now_ms
		return true

	func reset() -> void:
		_last_allowed_ms = -HOUR_MS * 2


# --- the stream ----------------------------------------------------------------

## UP TO THREE CARDS, oldest sliding out. `card_tapped` is the whole contract
## for what happens when a person taps a chip: the glass emits it with the
## card's own type/line_ref/hex and the chip that was tapped, and nothing
## else about the card needs to survive the tap.
class CardStream:
	extends RefCounted

	const CAPACITY: int = 3

	signal card_tapped(type: String, chip: String, line_ref: Variant, hex: Variant)
	signal card_action(card: Dictionary, chip: String)

	var cards: Array[Dictionary] = []
	var receipts: Array[Dictionary] = []
	var gate: UnsolicitedGate = UnsolicitedGate.new()
	var _next_id: int = 0

	## Both collections share three slots. Protect live naming and duet requests.
	func _can_make_room() -> bool:
		if not receipts.is_empty():
			return true
		for card in cards:
			var t: String = String(card.get("type", ""))
			if t != TYPE_ASK_NAME and t != TYPE_ASK_DUET:
				return true
		return false

	func _make_room() -> bool:
		if size() < CAPACITY:
			return true
		if not receipts.is_empty():
			receipts.pop_front()
			return true
		for i in range(cards.size()):
			var t: String = String(cards[i].get("type", ""))
			if t != TYPE_ASK_NAME and t != TYPE_ASK_DUET:
				cards.remove_at(i)
				return true
		return false

	## Mint an id only after the push succeeds; mutate caller then store a copy.
	func push(card: Dictionary, now_ms: int = 0) -> bool:
		if card.is_empty() or (size() >= CAPACITY and not _can_make_room()):
			return false
		var t: String = String(card.get("type", ""))
		if UNSOLICITED_TYPES.has(t) and not (String(card.get("origin", "")) in ["composer", "context"]) and not gate.allow(now_ms):
			return false
		if not _make_room():
			return false
		_next_id += 1
		card["card_id"] = "%d:%d" % [int(Time.get_unix_time_from_system() * 1000.0), _next_id]
		cards.append(card.duplicate(true))
		return true

	func push_receipt(receipt: Dictionary) -> bool:
		if receipt.is_empty():
			return false
		if size() >= CAPACITY and receipts.is_empty():
			return false
		if not _make_room():
			return false
		receipts.append(receipt.duplicate(true))
		return true

	func card_by_id(id: String) -> Dictionary:
		if id.is_empty():
			return {}
		for card in cards:
			if String(card.get("card_id", "")) == id:
				return card.duplicate(true)
		return {}

	func pop_card(card: Dictionary) -> Dictionary:
		var id: String = String(card.get("card_id", ""))
		if id.is_empty():
			return {}
		for i in range(cards.size()):
			if String(cards[i].get("card_id", "")) == id:
				return cards.pop_at(i)
		return {}

	## Legacy API; new UI paths pop by id to avoid same-chip collisions.
	func pop_by_chip(chip: String) -> Dictionary:
		for i in range(cards.size()):
			var c: Dictionary = cards[i]
			var chips: Array = c.get("chips", [])
			if chips.has(chip):
				cards.remove_at(i)
				return c
		return {}

	func tap(card: Dictionary, chip: String) -> void:
		card_action.emit(card.duplicate(true), chip)
		card_tapped.emit(String(card.get("type", "")), chip,
			card.get("line_ref", null), card.get("hex", null))

	func size() -> int:
		return cards.size() + receipts.size()

	func clear() -> void:
		cards.clear()
		receipts.clear()
