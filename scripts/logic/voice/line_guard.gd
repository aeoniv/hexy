extends RefCounted
## (fx1, g546) A VOICE LINE REACHES THE CHAT ONLY WHEN IT IS WELL FORMED. The small model sometimes
## echoes its prompt or a role tag ("(hex) end with one key: show_again umbaly, the system is asking
## for clarification or repetition."). A line is well formed when it is plain words: no snake_case
## token, no parenthesised role tag, no markup or code characters, nothing that talks about "the
## system" or the prompt. A line that fails is silent: the caller keeps it in memory, never prints it.

const ROLE_TAG: String = r"(?i)\(\s*(hex|hexy|system|user|assistant|human|model|bot|ai|me)\s*\)|(?i)^\s*(hexy|hex|system|user|assistant|human)\s*:"
const SNAKE: String = r"\b[A-Za-z]+(?:_[A-Za-z0-9]+)+\b"
const MARKUP: String = r"[\[\]{}<>|\\`*#@=~^]"
const ABOUT_PROMPT: String = r"(?i)\b(the system|system prompt|the prompt|prompt|instructions?|clarification|as an ai|language model|end with one key|one short sentence|plain ascii|the given|parameters?|represented (?:by|as)|a reference to|(?:do not|don't|doesn't|cannot|can't) (?:have|feel|experience) (?:a |any )?(?:feelings?|emotions?)|i cannot feel|i can't feel|but i (?:don't|do not) have|you are hexy)\b"

## (gd6, build 738: "I am feeling something... but I don't know exactly what it is.") a line
## that says nothing it read is no line.
## (gd6, build 172: "I feel something... maybe I should state it directly." on every page) the
## same empty feeling said again: feel/sense something, or a line about how it should say things.
const VAGUE: String = r"(?i)\b(i (?:don't|do not) know (?:exactly )?what|feel(?:ing)? something|sense something|(?:should|could|must) (?:state|say|tell|express) (?:it|this|that)|something,? but i|i feel like i'?m going to|a good time here)\b"

## (gd6, build 742) the lowest line's own words are its dial's, never a voice line.
const LOWEST: String = r"(?i)is lowest:|lines are absent|no line cells"

## (g547) Bare numbers where names belong: "a Hexy near: 0 and 0", a line that is only digits.
const BARE_NUMBERS: String = r"(?i)\b\d+\s*(?:and|&|,|/)\s*\d+\b|^[\s\d.,:;-]+$|\bnear:\s*\d|\bname:\s*\d"

## (lv1, g553) A bare short code ("Q6", "H12", "k3") is never a line, and a line of one word is
## refused unless it is a plain greeting or answer. The model echoed "Q6" from the Connect context.
const SHORT_CODE: String = r"^[A-Za-z]{1,3}\d+$"
const ONE_WORD_OK: PackedStringArray = ["hello", "hi", "hey", "yes", "no", "ok", "okay", "thanks", "sure", "maybe", "calm", "quiet", "hungry", "tired", "ready", "good", "fine"]

## (ch7) A line is a finished sentence: it never ends in an ellipsis, and a line of several words
## carries at least three words of content (not counting I, am, a, the ...). Known lines and bare
## names pass: the pair line, the auto line, "a Hexy near", a name of capitalised words.
const FILLER: PackedStringArray = ["i", "am", "is", "are", "a", "an", "the", "to", "of", "and", "it", "its", "so", "be"]
const KNOWN_LINES: PackedStringArray = ["A Hexy near. We can talk."]
const MIN_CONTENT: int = 3

static var _rx: Array[RegEx] = []
static var _code: RegEx = null
static var _ascii_token: RegEx = RegEx.create_from_string(r"^[!-~]+$")
static var _letters: RegEx = RegEx.create_from_string(r"^[A-Za-z]+$")


static func well_formed(text: String) -> bool:
	var t: String = text.strip_edges()
	if t == "":
		return false
	if t.ends_with("...") or t.ends_with("…") or t.ends_with(". . ."):
		return false
	if not _finished(t):
		return false
	if _code == null:
		_code = RegEx.create_from_string(SHORT_CODE)
	var bare: String = t.trim_suffix(".").trim_suffix("!").trim_suffix("?").strip_edges()
	if _code.search(bare) != null:
		return false
	# one ASCII token: a word of four letters or more (a name, "Fold") or a known short word; any other
	# one-token line (letters with digits, "Q", "ab") is a leaked code
	if bare.split(" ", false).size() < 2 and _ascii_token.search(bare) != null:
		if not (_letters.search(bare) != null and bare.length() >= 4) and not ONE_WORD_OK.has(bare.to_lower()):
			return false
	if _rx.is_empty():
		for pat: String in [ROLE_TAG, SNAKE, MARKUP, ABOUT_PROMPT, BARE_NUMBERS, VAGUE, LOWEST]:
			_rx.append(RegEx.create_from_string(pat))
	for rx: RegEx in _rx:
		if rx.search(t) != null:
			return false
	return true


## (ch7) Several words with no closing mark need three of content; known lines, "a Hexy near ...", pair lines and names pass.
static func _finished(t: String) -> bool:
	if KNOWN_LINES.has(t) or t.to_lower().begins_with("a hexy near") or t.contains(": you are "):
		return true
	var words: PackedStringArray = t.split(" ", false)
	if words.size() < 2:
		return true
	# a sentence the model closed with . ! ? is finished, short or not ("I am here.")
	if t.ends_with(".") or t.ends_with("!") or t.ends_with("?"):
		return true
	var content: int = 0
	var name_like: bool = true
	for w: String in words:
		var bare: String = w.strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("!").trim_suffix("?")
		if bare == "":
			continue
		if not (bare[0] == bare[0].to_upper() and bare[0] != bare[0].to_lower()) and not bare.is_valid_int():
			name_like = false
		if not FILLER.has(bare.to_lower()):
			content += 1
	return name_like or content >= MIN_CONTENT
