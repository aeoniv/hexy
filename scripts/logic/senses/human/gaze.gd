class_name SenseGaze
extends Sense

## HUMAN 5 -- Fire. A face in front of the glass, and hands on it. The oracle
## inferred gaze from proximity and tilt, which a phone on a passenger seat
## also satisfies; a face is the thing that was always meant, so the face is
## what this asks for. Touch only sharpens it -- someone reading is looking
## without tapping, and that is still gaze.

const FACE_WEIGHT: float = 0.7
const TOUCH_WEIGHT: float = 0.3
const TOUCH_FULL: float = 2.0

## N10 step 7 -- the skill names that are an EYE doing something. Deliberately
## disjoint from SenseGrip's: a recognised "grip" says nothing about whether
## anyone is looking, and a gaze that rose on every skill would be reporting
## the creature's mood, not the face in front of the glass.
const SKILL_WORDS: Array = ["look", "gaze", "watch", "read", "stare"]

var _face: bool = false
var _rate: float = 0.0
var _skill: float = 0.0


func _init() -> void:
	super(Sense.HUMAN, 5, "gaze")
	_needs_consent = true
	_needs = "ixbody"


func _has(t: Dictionary) -> bool:
	return t.has("face_on")


func _read(_now_ms: int, t: Dictionary) -> float:
	_face = Sense.flag(t, "face_on", false)
	_rate = maxf(0.0, Sense.num(t, "touch_rate", 0.0))
	var looking: float = FACE_WEIGHT if _face else 0.0
	var tapping: float = TOUCH_WEIGHT * clampf(_rate / TOUCH_FULL, 0.0, 1.0)
	if not _face:
		tapping *= 0.5
	_skill = Sense.skill_evidence(t, SKILL_WORDS)
	return clampf(looking + tapping + _skill, 0.0, 1.0)


func _high() -> String:
	if _rate > 0.05:
		return "looking at the glass, hands on it"
	return "looking at the glass"


func _low() -> String:
	return "no face on the glass"


func _forget() -> void:
	_face = false
	_rate = 0.0
	_skill = 0.0
