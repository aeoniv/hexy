extends RefCounted
## QUESTS: ONE CONCRETE NEXT STEP FROM A HEXAGRAM (step 2 of the game, owner GO 2026-11-21).
## Pure: the hexagram, the rhythm's six levels and whether a peer is near are handed in.
##
## The lenses read the rhythm's six lines (rhythm_lines.gd: 1 body, 2 light, 3 sound, 4 place,
## 5 people, 6 rest). With no rhythm levels the hexagram's own lines stand in (yang 1, yin 0).
##   body    line 1                 -> a pose or a short movement   (check: motion / steps / pose)
##   rest    line 6                 -> a rest or a breath           (check: the phone held still)
##   place   lines 2 and 4          -> a place to go                (check: steps along a bearing)
##   person  line 5, a peer near    -> a person to meet             (check: the peer on the radar)
## The weakest lens wins; ties go body, rest, place, person. The step itself is chosen by the
## hexagram: the lower trigram for the body and the rest, the upper trigram for the place.

const Explore := preload("res://scripts/logic/q6/explore.gd")

const BODY: String = "body"
const REST: String = "rest"
const PLACE: String = "place"
const PERSON: String = "person"
const ORDER: Array[String] = [BODY, REST, PLACE, PERSON]

## Per lower trigram (code: bit 0 = bottom line; 0 Kun .. 7 Qian): a pose or movement.
const MOVES: Array[String] = [
	"Squat low and hold it for 20 seconds.",          # Kun, earth
	"Do 10 quick knee lifts.",                         # Zhen, thunder
	"Roll your spine down and up slowly, 5 times.",    # Kan, water
	"Shake out your arms and hands for 20 seconds.",   # Dui, lake
	"Stand on one leg for 20 seconds, then the other.",# Gen, mountain
	"Open your arms wide and lift your chest, 5 times.",# Li, fire
	"Sway side to side like a tree, 10 times.",        # Xun, wind
	"Reach both arms up high and stretch, 5 times.",   # Qian, heaven
]
## Per lower trigram: a rest or a breath.
const RESTS: Array[String] = [
	"Lie down or sit back and rest for 1 minute.",
	"Take 5 sharp breaths in, one long breath out.",
	"Breathe in 4, hold 4, out 4, hold 4, for 1 minute.",
	"Breathe out slowly through a smile, 6 times.",
	"Sit still and breathe slowly for 1 minute.",
	"Close your eyes and breathe into your chest, 6 times.",
	"Breathe in through the nose, out like wind, 6 times.",
	"Stand tall and take 6 deep, full breaths.",
]
## Seconds the phone must be held still for a rest to count.
const REST_STILL_S: int = 30
## Seconds of movement felt for a body step to count.
const MOVE_S: int = 8


## Lens scores (0..1, low = weak) from six levels (line 1 first) and a peer near.
static func lens_scores(levels: Array, peer_near: bool) -> Dictionary:
	var l: Array = []
	for i in range(6):
		l.append(clampf(float(levels[i]), 0.0, 1.0) if i < levels.size() and levels[i] != null else 0.0)
	var s: Dictionary = {BODY: l[0], REST: l[5], PLACE: (l[1] + l[3]) * 0.5}
	if peer_near:
		s[PERSON] = l[4]
	return s


## The hexagram's own lines as levels (yang 1.0, yin 0.0).
static func levels_of_bits(bits: int) -> Array:
	var out: Array = []
	for i in range(6):
		out.append(1.0 if (bits >> i) & 1 == 1 else 0.0)
	return out


static func weakest(scores: Dictionary) -> String:
	var best: String = ""
	for k in ORDER:
		if scores.has(k) and (best == "" or float(scores[k]) < float(scores[best])):
			best = k
	return best


## THE QUEST: {lens, text, check, hex, ...}. `levels` the rhythm's (empty: the figure's own),
## `peer` the nearest peer {id, name} or {}.
static func pick(bits: int, levels: Array = [], peer: Dictionary = {}) -> Dictionary:
	bits &= 63
	var lv: Array = levels if levels.size() >= 6 else levels_of_bits(bits)
	var lens: String = weakest(lens_scores(lv, not peer.is_empty()))
	var lo: int = bits & 7
	var q: Dictionary = {"lens": lens, "hex": bits}
	match lens:
		BODY:
			q["text"] = MOVES[lo]
			q["check"] = "motion"
			q["need_s"] = MOVE_S
		REST:
			q["text"] = RESTS[lo]
			q["check"] = "still"
			q["need_s"] = REST_STILL_S
		PLACE:
			var g: Dictionary = Explore.goal(bits, 1)
			q["text"] = "Walk %d m %s (%d deg), then look around." % [int(g.metres), String(g.dir), int(g.deg)]
			q["check"] = "walk"
			q["deg"] = g.deg
			q["metres"] = g.metres
			q["steps"] = Explore.steps_for(float(g.metres))
		PERSON:
			q["text"] = "%s is near. Go and say hello." % String(peer.get("name", "A Hexy"))
			q["check"] = "near"
			q["peer"] = String(peer.get("id", ""))
	return q


## Is the quest done, by its sense? `s` the sensed so far since the quest began:
## {moving_s, still_s, steps, on_course_frac, peer_near}.
static func checked(q: Dictionary, s: Dictionary) -> bool:
	match String(q.get("check", "")):
		"motion":
			return float(s.get("moving_s", 0.0)) >= float(q.get("need_s", MOVE_S))
		"still":
			return float(s.get("still_s", 0.0)) >= float(q.get("need_s", REST_STILL_S))
		"walk":
			return Explore.arrived(int(q.get("steps", 0)), int(s.get("steps", 0)), float(s.get("on_course_frac", 0.0)))
		"near":
			return bool(s.get("peer_near", false))
	return false


## (steps 4 and 9) A body level to tend, line 0 (feet) .. 5 (head): the meridian hour's or the
## goal's next line. The line names the lens (feet and hips: the body; knees and chest: a place to
## walk to; arms: a person, when one is near, else the body; head: a rest) and, for the body, a
## move for that level.
const LENS_OF_LINE: Array[String] = [BODY, PLACE, BODY, PLACE, PERSON, REST]
const AREA_MOVES: Array[String] = [
	"Rise onto your toes and down, slowly, 10 times.",
	"Bend and straighten your knees softly, 10 times.",
	"Circle your hips slowly, 5 times each way.",
	"Open your chest: arms back, breathe in, 5 times.",
	"Circle your arms and shoulders, 10 times.",
	"Roll your neck gently, 3 times each way.",
]


static func pick_line(bits: int, line: int, peer: Dictionary = {}) -> Dictionary:
	if line < 0 or line > 5:
		return pick(bits, [], peer)
	var lens: String = LENS_OF_LINE[line]
	if lens == PERSON and peer.is_empty():
		lens = BODY
	var lv: Array = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
	match lens:
		BODY: lv[0] = 0.0
		REST: lv[5] = 0.0
		PLACE:
			lv[1] = 0.0
			lv[3] = 0.0
		PERSON: lv[4] = 0.0
	var q: Dictionary = pick(bits, lv, peer)
	q["line"] = line
	q["to"] = (bits ^ (1 << line)) & 63
	if lens == BODY:
		q["text"] = AREA_MOVES[line]
	return q
