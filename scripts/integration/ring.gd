extends RefCounted
## One tick through the six techs: senses -> brain -> q6 -> voice -> mesh -> journal.

const Senses = preload("res://scripts/logic/senses/senses.gd")
const Brain = preload("res://scripts/logic/brain/brain.gd")
const Q6 = preload("res://scripts/logic/q6/q6.gd")
const Voice = preload("res://scripts/logic/voice/voice.gd")
const MeshLogic = preload("res://scripts/logic/mesh/mesh.gd")
const Journal = preload("res://scripts/logic/journal/journal.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")

## The six techs. Built in _init, AFTER the hand-ins are wired: a field
## initializer runs before _init, and a tech that reads a hand-in when it is
## built (Senses reads debounce_script in its own _init) would otherwise be
## built unwired on the first Ring of the process.
var senses = null
var brain = null
var q6 = null
var voice = null
var mesh = null
var journal = null

func _init() -> void:
	HandIns.wire()
	senses = Senses.new()
	brain = Brain.new()
	q6 = Q6.new()
	voice = Voice.new()
	mesh = MeshLogic.new()
	journal = Journal.new()

func tick(now_ms: int) -> Dictionary:
	var sample: Dictionary = senses.sample(now_ms)
	var state: Dictionary = brain.step(sample)
	var judgement: Dictionary = q6.judge(sample.human, state.X)
	var spoken: Dictionary = voice.speak(judgement)
	var sharing: Dictionary = mesh.share(judgement)
	var receipt: Dictionary = journal.remember(sample, judgement, spoken, sharing)
	return {"time_ms": now_ms, "X": judgement.X, "H": judgement.H, "d": judgement.d,
		"line": spoken.line, "receipt": receipt}
