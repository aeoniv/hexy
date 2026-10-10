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

static var _rx: Array[RegEx] = []


static func well_formed(text: String) -> bool:
	var t: String = text.strip_edges()
	if t == "":
		return false
	if _rx.is_empty():
		for pat: String in [ROLE_TAG, SNAKE, MARKUP, ABOUT_PROMPT, BARE_NUMBERS]:
			_rx.append(RegEx.create_from_string(pat))
	for rx: RegEx in _rx:
		if rx.search(t) != null:
			return false
	return true
