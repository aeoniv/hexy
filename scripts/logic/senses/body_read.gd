extends RefCounted
## (lb1) 02 LIVE = BODY: THE TWO READINGS THE FRONT CAMERA SUPPORTS, IN WORDS.
##
## Owner 2026-10-17: "Hexy watches your face/body pose through the front camera
## and reads your posture and mood as a sense". This file turns what IxBody
## already sends (android_plugin/ixbody, IxBody.kt) into two words and the few
## points the Live face draws. PURE: numbers in, words out; no plugin, no clock.
##
## WHAT THE PLUGIN SENDS, EXHAUSTIVELY (and so all this can read):
##   pose_seen(at_ns, world, norm)   33 body landmarks x (x, y, z, visibility),
##                                   world in metres from the hip midpoint
##                                   (MediaPipe's world frame: y runs DOWN, as
##                                   in the picture), norm in [0, 1] of the frame
##   face_seen(conf, smile, surprise, blink)   the face graph's blendshape head:
##                                   smile = max(mouthSmileLeft, mouthSmileRight),
##                                   surprise = max(browInnerUp, jawOpen),
##                                   blink = max(eyeBlinkLeft, eyeBlinkRight),
##                                   conf = the window's hit rate (frames with a
##                                   face / frames looked at)
##
## POSTURE, from head-shoulder geometry in the WORLD frame (metres, so the
## frame's aspect does not bend it). The shoulder line is the base; the head is
## the ear midpoint (the nose when an ear is hidden). Three numbers:
##   head  the head's height over the shoulder line, in shoulder widths. A
##         person sitting up holds the ears about 0.4-0.5 shoulder widths above
##         the shoulders; a head that drops forward (the slump at a phone) or
##         shoulders that rise to it bring that toward 0.2.
##   side  the head's sideways offset from the shoulder midpoint, in shoulder
##         widths (a head leaned to one side).
##   roll  the shoulder line's angle off level, degrees.
## The word: tilted when side or roll pass their bound; else upright when the
## upright value (head mapped linearly from HEAD_LOW..HEAD_HIGH to 0..1) is at
## least UPRIGHT_AT; else slumped. Every point used must be VISIBLE (the
## plugin's visibility >= MIN_VISIBILITY): a hidden shoulder is a shoulder the
## graph placed by habit. NOT FROM THE RECORDS: the bounds are the port's
## choice from body proportions (owner to confirm on the phones).
##
## MOOD, honestly: the face's EXPRESSION, not a feeling. The blendshapes say
## whether a mouth smiles, brows rise or a jaw drops, and eyes close; they do
## not say whether anyone is happy. The words and their order are the first
## prototype's (D:/GitHub/ix64-hexy scripts/body/body_sense.gd expression_of,
## EXPR_MIN 0.4, BLINK_MIN 0.5): eyes shut first, then the stronger of surprise
## and smile, else neutral.
##
## NOTHING IMAGE-SHAPED LEAVES: summary() is the only thing that goes to a near
## Hexy, two words, one confidence and the instant (mesh/clean.gd checks it).

## Landmark indices of MediaPipe's 33-point body (the plugin's order).
const NOSE: int = 0
const EYE_L: int = 2
const EYE_R: int = 5
const EAR_L: int = 7
const EAR_R: int = 8
const MOUTH_L: int = 9
const MOUTH_R: int = 10
const SHOULDER_L: int = 11
const SHOULDER_R: int = 12
const POSE_POINTS: int = 33
const POSE_FLOATS: int = POSE_POINTS * 4
## A landmark the graph is less sure of than this is not drawn and not read.
const MIN_VISIBILITY: float = 0.5

## The posture words.
const UPRIGHT: String = "upright"
const SLUMPED: String = "slumped"
const TILTED: String = "tilted"
## The word for a part the camera did not see (no pose, no face).
const UNSEEN: String = "unseen"
## The head's height over the shoulders (shoulder widths) mapped to 0..1.
const HEAD_LOW: float = 0.15
const HEAD_HIGH: float = 0.45
## Upright from this upright value up (a head 0.30 shoulder widths high).
const UPRIGHT_AT: float = 0.5
## Tilted past this sideways head offset (shoulder widths) or shoulder roll (degrees).
const SIDE_MAX: float = 0.15
const ROLL_MAX_DEG: float = 12.0

## The mood (expression) words.
const SMILE: String = "smile"
const SURPRISE: String = "surprise"
const EYES_SHUT: String = "eyes_shut"
const NEUTRAL: String = "neutral"
const EXPR_MIN: float = 0.4
const BLINK_MIN: float = 0.5

const POSTURES: PackedStringArray = [UPRIGHT, SLUMPED, TILTED, UNSEEN]
const MOODS: PackedStringArray = [SMILE, SURPRISE, EYES_SHUT, NEUTRAL, UNSEEN]

## The points the Live face draws, by name, and the lines between them.
const DRAWN: Dictionary = {"nose": NOSE, "eye_l": EYE_L, "eye_r": EYE_R, "ear_l": EAR_L, "ear_r": EAR_R,
	"mouth_l": MOUTH_L, "mouth_r": MOUTH_R, "shoulder_l": SHOULDER_L, "shoulder_r": SHOULDER_R}
const BONES: Array = [["shoulder_l", "shoulder_r"], ["ear_l", "eye_l"], ["eye_l", "eye_r"], ["eye_r", "ear_r"],
	["mouth_l", "mouth_r"]]


## One landmark (x, y) of the flat array, or null when it is not there or not seen.
static func point(world: PackedFloat32Array, i: int) -> Variant:
	if world.size() != POSE_FLOATS or i < 0 or i >= POSE_POINTS:
		return null
	if world[i * 4 + 3] < MIN_VISIBILITY:
		return null
	var p := Vector2(world[i * 4], world[i * 4 + 1])
	return p if p.is_finite() else null


## The head point: the ear midpoint, else the nose; null when neither is seen.
static func _head(world: PackedFloat32Array) -> Variant:
	var el: Variant = point(world, EAR_L)
	var er: Variant = point(world, EAR_R)
	if el != null and er != null:
		return ((el as Vector2) + (er as Vector2)) * 0.5
	return point(world, NOSE)


## The posture of one world pose: {} when the frame does not say; else
## {word, upright (0..1), head, side, roll (degrees), conf (mean visibility)}.
static func posture(world: PackedFloat32Array) -> Dictionary:
	var sl: Variant = point(world, SHOULDER_L)
	var sr: Variant = point(world, SHOULDER_R)
	var hd: Variant = _head(world)
	if sl == null or sr == null or hd == null:
		return {}
	var span: Vector2 = (sl as Vector2) - (sr as Vector2)
	var width: float = span.length()
	if width < 0.01:
		return {}
	var mid: Vector2 = ((sl as Vector2) + (sr as Vector2)) * 0.5
	# y runs DOWN: a head above the shoulders has a smaller y.
	var head: float = (mid.y - (hd as Vector2).y) / width
	var side: float = absf((hd as Vector2).x - mid.x) / width
	var roll: float = rad_to_deg(absf(atan2(span.y, absf(span.x))))
	var upright: float = clampf((head - HEAD_LOW) / (HEAD_HIGH - HEAD_LOW), 0.0, 1.0)
	var word: String = SLUMPED
	if side > SIDE_MAX or roll > ROLL_MAX_DEG:
		word = TILTED
	elif upright >= UPRIGHT_AT:
		word = UPRIGHT
	var vis: float = 0.0
	var n: int = 0
	for i in [SHOULDER_L, SHOULDER_R, EAR_L, EAR_R, NOSE]:
		if point(world, int(i)) != null:
			vis += world[int(i) * 4 + 3]
			n += 1
	return {"word": word, "upright": upright, "head": head, "side": side, "roll": roll,
		"conf": clampf(vis / float(maxi(1, n)), 0.0, 1.0)}


## The face's expression word for the plugin's four scalars (all 0..1).
static func mood(smile: float, surprise: float, blink: float) -> String:
	if blink >= BLINK_MIN:
		return EYES_SHUT
	if surprise >= EXPR_MIN and surprise >= smile:
		return SURPRISE
	if smile >= EXPR_MIN:
		return SMILE
	return NEUTRAL


## The drawn points in the shoulder frame: origin the shoulder midpoint, one
## unit the shoulder width, x MIRRORED (the person's left on the left, as in a
## mirror), y down. {name: [x, y]} for the points seen; {} without both shoulders.
static func figure(world: PackedFloat32Array) -> Dictionary:
	var sl: Variant = point(world, SHOULDER_L)
	var sr: Variant = point(world, SHOULDER_R)
	if sl == null or sr == null:
		return {}
	var width: float = ((sl as Vector2) - (sr as Vector2)).length()
	if width < 0.01:
		return {}
	var mid: Vector2 = ((sl as Vector2) + (sr as Vector2)) * 0.5
	var out: Dictionary = {}
	for name: String in DRAWN:
		var p: Variant = point(world, int(DRAWN[name]))
		if p != null:
			var q: Vector2 = ((p as Vector2) - mid) / width
			out[name] = [snappedf(-q.x, 0.001), snappedf(q.y, 0.001)]
	return out


## The lines Live draws for a figure: the BONES between points seen, and the
## neck from the shoulder midpoint to the nose (else to the ears' midpoint).
## [[[x, y], [x, y]], ...] in the figure's frame.
static func lines(fig: Dictionary) -> Array:
	var out: Array = []
	for bone: Array in BONES:
		if fig.get(bone[0]) is Array and fig.get(bone[1]) is Array:
			out.append([fig[bone[0]], fig[bone[1]]])
	var top: Variant = fig.get("nose")
	if not (top is Array) and fig.get("ear_l") is Array and fig.get("ear_r") is Array:
		top = [(float(fig.ear_l[0]) + float(fig.ear_r[0])) / 2.0, (float(fig.ear_l[1]) + float(fig.ear_r[1])) / 2.0]
	if top is Array and fig.get("shoulder_l") is Array and fig.get("shoulder_r") is Array:
		out.append([[(float(fig.shoulder_l[0]) + float(fig.shoulder_r[0])) / 2.0,
			(float(fig.shoulder_l[1]) + float(fig.shoulder_r[1])) / 2.0], top])
	return out


## A schematic figure for a posture WORD (a near Hexy sends words, never points):
## the shoulders, and the head's ear-eye line where that word puts it.
static func figure_of_word(word: String) -> Dictionary:
	var head: Vector2
	match word:
		UPRIGHT:
			head = Vector2(0.0, -(HEAD_LOW + HEAD_HIGH) * 0.5 - 0.1)
		SLUMPED:
			head = Vector2(0.0, -HEAD_LOW - 0.05)
		TILTED:
			head = Vector2(SIDE_MAX + 0.1, -(HEAD_LOW + HEAD_HIGH) * 0.5)
		_:
			return {}
	return {"shoulder_l": [-0.5, 0.0], "shoulder_r": [0.5, 0.0],
		"ear_l": [head.x - 0.2, head.y], "ear_r": [head.x + 0.2, head.y],
		"eye_l": [head.x - 0.09, head.y], "eye_r": [head.x + 0.09, head.y]}


## The one thing shared with a near Hexy: two words, a confidence, the instant.
static func summary(posture_word: String, mood_word: String, conf: float, at_ms: int) -> Dictionary:
	return {"posture": posture_word, "mood": mood_word, "conf": snappedf(clampf(conf, 0.0, 1.0), 0.01), "at_ms": at_ms}


## Whether a heard summary is one summary() could have made.
static func summary_ok(msg: Dictionary) -> bool:
	var conf: Variant = msg.get("conf")
	var at: Variant = msg.get("at_ms")
	return POSTURES.has(String(msg.get("posture", ""))) and MOODS.has(String(msg.get("mood", ""))) \
		and (conf is float or conf is int) and is_finite(float(conf)) and float(conf) >= 0.0 and float(conf) <= 1.0 \
		and (at is float or at is int) and float(at) >= 0.0 \
		and not (String(msg.posture) == UNSEEN and String(msg.mood) == UNSEEN)
