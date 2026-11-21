extends SceneTree
## (fx1, g546) THE CHAT PRINTS A VOICE LINE ONLY WHEN IT IS WELL FORMED. The Fold 4 showed the model's
## echo of its own prompt: "(hex) end with one key: show_again umbaly, the system is asking for
## clarification or repetition." Source: the key list sat in every prompt, mb line or not. Here:
##   source   ground() carries the key clause only with an [mb ...] line
##   guard    the exact string and other real leak shapes are refused; real lines pass (every
##            judgement of the 64 figures, the fixed unreadable lines, plain sentences)
##   wiring   actions._voice_say keeps a refused line in voice_silent and never in its said list

const Guard = preload("res://scripts/logic/voice/line_guard.gd")
const Qwen = preload("res://scripts/logic/voice/qwen.gd")
const Ring = preload("res://scripts/integration/ring.gd")
const Isolate = preload("res://tests/integration/support/isolate.gd")
var failed: bool = false

const LEAKS: Array = [
	"(hex) end with one key: show_again umbaly, the system is asking for clarification or repetition.",
	"end with one key: show_again",
	"show_contrast",
	"Sure! I am a language model and cannot do that.",
	"(system) You are Hexy. Answer in one short sentence, plain ASCII.",
	"(assistant) The moon is up.",
	"Hexy: the moon is up.",
	"The prompt says to answer in one sentence.",
	"The system is asking me to repeat.",
	"Try hold_still now.",
	"{\"act\": \"none\"}",
	"[mb step 2] name_skill",
	"```python print(1)```",
	"<|im_start|>assistant",
	"a Hexy near: 0 and 0",
	"another Hexy near: 0",
	"Fold: 12 and 40",
	"0",
	"3, 4",
	"Q6",
	"q6.",
	"H12",
	"ab",
	"x9",
	"I am feeling something, but I don't have a feeling here.",
	"I don't have feelings.",
	"I cannot feel anything.",
	"As an AI I am calm.",
	"The moment is represented by the field with a closed link and a reference to the line.",
	"This is a reference to the line.",
	"The moment is represented as a line with the given parameters.",
	"It is represented as a hexagram.",
	"Use the given value.",
	"Two parameters changed.",
	"I am feeling something...",
	# (gd6, build 738) a line that says nothing it read
	"I feel like I'm feeling something... maybe a little nervous or something... but I can't really tell exactly what.",
	"I am feeling something... but I don't know exactly what it is.",
	"I am feeling...",
	# (gd6, build 172) said on every page
	"I feel something... maybe I should state it directly.",
	"I feel something, maybe I should say it.",
	"I am feeling something…",
	"I am feeling",
	"I am",
	"",
	"   ",
]
const GOOD: Array = [
	"The moon is up and I am calm.",
	"I feel a little hungry. Maybe we can walk?",
	"Quiet room, steady light.",
	"Good morning! Shall we stretch?",
	"It's warm today - nice.",
	"Hexy hears you.",
	"Hexy · no voice yet — download the pack",
	"Hoje está calmo.",
	"A Hexy near. We can talk.",
	"Fold",
	"a Hexy near",
	"Fold 4",
	"I am here.",
	"Fold: you are Calm, they are Quiet",
]


func _initialize() -> void:
	var ground: String = Qwen.new().ground({"number": 1}, {"number": 2}, "m", "h")
	check(not ground.contains("show_again") and ground.contains("Answer in one short sentence"), "no [mb line: the prompt carries no key names")
	var with_mb: String = Qwen.new().ground({"number": 1}, {"number": 2}, "m", "h", {}, "", "[mb step 1 of 2]")
	check(with_mb.contains("show_again"), "with an [mb line: the key clause is there")
	for l: String in LEAKS:
		check(not Guard.well_formed(l), "refused: %s" % l)
	for l: String in GOOD:
		check(Guard.well_formed(l), "passes: %s" % l)
	var bad: Array = []
	for b in range(64):
		if not Guard.well_formed(Judgements.for_bits(b)):
			bad.append([b, Judgements.for_bits(b)])
	check(bad.is_empty(), "every judgement of the 64 figures passes %s" % str(bad.slice(0, 2)))
	for lang in ReadingWords.SAY_UNREADABLE:
		check(Guard.well_formed(String(ReadingWords.SAY_UNREADABLE[lang])), "the fixed unreadable line passes (%s)" % str(lang))
	# the pair cast (g547): a link with no name, a 0 name, a minted name, no figure, figures 0 and 0
	var Connect: GDScript = load("res://scripts/integration/model/connect.gd")
	var cases: Array = [["", 0, 0], ["0", 0, 0], ["hexy-ab12", 5, 9], ["Fold", null, 3], [" ", 63, 63], ["Fold", 0, 0]]
	for c: Array in cases:
		var w: String = Connect.meeting_words(String(c[0]), c[1], c[2])
		check(Guard.well_formed(w) and not w.contains("0 and") and not w.begins_with("0"), "pair line is words, not numbers: %s" % w)
	check(Connect.meeting_words("", 0, 0).begins_with("a Hexy near"), "a link with no name reads 'a Hexy near'")
	check(Connect.meeting_words("0", 0, 0).begins_with("a Hexy near"), "a 0 name reads 'a Hexy near'")
	check(Qwen.first_sentences("I am feeling something... calm and ready.", 1) == "I am feeling something... calm and ready.", "an ellipsis is not the end of the sentence")
	check(Qwen.first_sentences("I am calm today. More.", 1) == "I am calm today.", "a full stop still ends it")
	var iso: Array = Isolate.paths("lg")
	var ring = Ring.new("user://t_lg_receipts.json")
	var a: Object = ring.actions
	a.call("_voice_say", LEAKS[0], "answer")
	a.call("_voice_say", GOOD[0], "answer")
	check(a.get("voice_silent").size() == 1 and String(a.get("voice_silent")[0]["text"]) == LEAKS[0], "a refused line is kept in memory")
	check(a.get("_voice_said").size() == 1 and String(a.get("_voice_said")[0]["text"]) == GOOD[0], "only the well formed line is said")
	ring.close()
	Isolate.clean(iso)
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
