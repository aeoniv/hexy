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

## (g547) Bare numbers where names belong: "a Hexy near: 0 and 0", a line that is only digits.
const BARE_NUMBERS: String = r"(?i)\b\d+\s*(?:and|&|,|/)\s*\d+\b|^[\s\d.,:;-]+$|\bnear:\s*\d|\bname:\s*\d"

## (lv1, g553) A bare short code ("Q6", "H12", "k3") is never a line, and a line of one word is
## refused unless it is a plain greeting or answer. The model echoed "Q6" from the Connect context.
const SHORT_CODE: String = r"^[A-Za-z]{1,3}\d+$"
const ONE_WORD_OK: PackedStringArray = ["hello", "hi", "hey", "yes", "no", "ok", "okay", "thanks", "sure", "maybe", "calm", "quiet", "hungry", "tired", "ready", "good", "fine"]

static var _rx: Array[RegEx] = []
static var _code: RegEx = null
static var _ascii_token: RegEx = RegEx.create_from_string(r"^[!-~]+$")
static var _letters: RegEx = RegEx.create_from_string(r"^[A-Za-z]+$")


static func well_formed(text: String) -> bool:
	var t: String = text.strip_edges()
	if t == "":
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
		for pat: String in [ROLE_TAG, SNAKE, MARKUP, ABOUT_PROMPT, BARE_NUMBERS]:
			_rx.append(RegEx.create_from_string(pat))
	for rx: RegEx in _rx:
		if rx.search(t) != null:
			return false
	return true
