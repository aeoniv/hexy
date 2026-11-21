extends RefCounted
## WHAT THE USER MEANS, AS A GAME INTENT (b184 b). Pure. A deterministic keyword parser first;
## the offline Qwen only as the fallback, asked to answer with ONE word of INTENTS. Qwen also
## words a reading or a quest in one short friendly line, grounded: the line may not add a
## number or a name that the grounded text does not hold.

const INTENTS: Array[String] = ["cast", "quest", "explore", "goal", "path", "meridian", "today", "done", "skip"]
## Keyword -> intent (whole-word match after lowercasing; first match wins).
const KEYWORDS: Array = [
	["done", ["done", "finished", "i did it", "did it", "completed"]],
	["skip", ["skip", "skip it", "not now", "pass"]],
	["path", ["path", "journal", "my path", "my journey", "history", "where have i been"]],
	["today", ["today", "my day", "how was my day"]],
	["meridian", ["meridian", "meridians", "organ clock", "which meridian"]],
	["explore", ["explore", "where should i go", "take me somewhere", "adventure"]],
	["goal", ["goal", "my goal", "best self", "who do i want to be"]],
	["quest", ["quest", "next step", "what next", "what should i do", "give me a task"]],
	["cast", ["cast", "toss", "cast the coins", "throw the coins", "oracle", "i ching"]],
]
const MAX_FALLBACK_WORDS: int = 8
const WORD_MAX_CHARS: int = 160


static func _norm(t: String) -> String:
	var s: String = t.to_lower().strip_edges()
	for ch in [".", "!", ",", ";"]:
		s = s.replace(ch, " ")
	return " ".join(s.split(" ", false))


## The intent the keywords name, "" none.
static func parse(text: String) -> String:
	var s: String = " " + _norm(text) + " "
	for row in KEYWORDS:
		for k in row[1]:
			if s.contains(" " + String(k) + " "):
				return String(row[0])
	return ""


## Worth asking Qwen? Short lines only (a long one is a conversation, not a command).
static func fallback_ok(text: String) -> bool:
	var n: int = _norm(text).split(" ", false).size()
	return n >= 1 and n <= MAX_FALLBACK_WORDS


static func classify_prompt(text: String) -> String:
	return ("<|im_start|>system\nClassify the user's line for a game. Answer with exactly one word from: %s, none.<|im_end|>\n" +
		"<|im_start|>user\n%s<|im_end|>\n<|im_start|>assistant\n") % [", ".join(INTENTS), text.replace("<|", "")]


## Qwen's reply -> an intent, "" for none or anything else.
static func from_reply(reply: String) -> String:
	var w: String = _norm(reply.replace("<think>", " ").replace("</think>", " "))
	for t in w.split(" ", false):
		if INTENTS.has(t):
			return t
		if t == "none":
			return ""
	return ""


static func word_prompt(fact: String) -> String:
	return ("<|im_start|>system\nRewrite the text as one short, warm sentence for a friend. Keep every fact. Add no new facts, numbers or names.<|im_end|>\n" +
		"<|im_start|>user\n%s<|im_end|>\n<|im_start|>assistant\n") % fact.replace("<|", "")


## The friendly line if it is grounded in `fact`, else "". Grounded: short, every number in it
## is in the fact, every capitalised word after the first is in the fact.
static func grounded(reply: String, fact: String) -> String:
	var r: String = reply.replace("<think>", "").replace("</think>", "").strip_edges()
	var nl: int = r.find("\n")
	if nl > 0:
		r = r.left(nl).strip_edges()
	r = r.trim_prefix("\"").trim_suffix("\"")
	if r == "" or r.length() > WORD_MAX_CHARS or r.contains("<|"):
		return ""
	var fl: String = fact.to_lower()
	var words: PackedStringArray = r.split(" ", false)
	for i in words.size():
		var w: String = words[i].strip_edges().trim_suffix(".").trim_suffix(",").trim_suffix("!").trim_suffix(":").trim_suffix("?")
		if w == "":
			continue
		var digits: bool = false
		for ch in w:
			digits = digits or (ch >= "0" and ch <= "9")
		if digits and not fl.contains(w.to_lower()):
			return ""
		if i > 0 and w[0] >= "A" and w[0] <= "Z" and w != "I" and not fl.contains(w.to_lower()):
			return ""
	return r
