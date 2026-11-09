extends RefCounted
## THE FINDER'S PURE HALF — Phase 11. Vocabulary, tracking and guidance, with no
## camera, no plugin, no clock and no node in sight.
##
## WHY THIS FILE EXISTS AT ALL. Phase 11 took FIND off the VLM road: a 2B
## vision-language model asked "locate the bottle" is seconds per frame, wrong
## about half the time, and the answer arrives about a room the person has
## already walked out of. EfficientDet-Lite0 is four megabytes, runs at twenty
## frames a second on the A22, and knows exactly EIGHTY THINGS. That last clause
## is the whole design problem of this phase, and it is a HONESTY problem rather
## than an accuracy one: a detector that cannot find keys must SAY it cannot find
## keys, in one sentence, immediately — not arm a camera loop and search a room
## for three minutes for a class it does not possess.
##
## So the vocabulary lives here, beside the guidance, as plain static functions:
##
##   resolve()      the heard word -> a COCO class, through the synonym table
##   honest_line()  what is said when it resolves to nothing
##   iou()/track()  the tracker, so a box that flickers is still one thing
##   guidance()     a box -> one word a person can act on
##
## Everything in this file is a pure function of its arguments. The live half —
## arming, the plugin, the battery guard, the rate limiter — is in
## `scripts/brain/world_sense.gd`, and every rule below is asserted headless in
## `tests/find_smoke.gd` with no detector anywhere.

## THE EIGHTY. COCO 2017's class list in the order EfficientDet-Lite0's own
## labelmap uses it, which is the order MediaPipe reports category names in.
## It is written out in full rather than loaded from the .tflite's metadata for
## one reason: the honest sentence and the synonym table have to be checkable on
## a desktop with no model file, and a vocabulary the tests cannot read is a
## vocabulary the tests cannot hold us to.
const COCO := [
	"person", "bicycle", "car", "motorcycle", "airplane", "bus", "train",
	"truck", "boat", "traffic light", "fire hydrant", "stop sign",
	"parking meter", "bench", "bird", "cat", "dog", "horse", "sheep", "cow",
	"elephant", "bear", "zebra", "giraffe", "backpack", "umbrella", "handbag",
	"tie", "suitcase", "frisbee", "skis", "snowboard", "sports ball", "kite",
	"baseball bat", "baseball glove", "skateboard", "surfboard",
	"tennis racket", "bottle", "wine glass", "cup", "fork", "knife", "spoon",
	"bowl", "banana", "apple", "sandwich", "orange", "broccoli", "carrot",
	"hot dog", "pizza", "donut", "cake", "chair", "couch", "potted plant",
	"bed", "dining table", "toilet", "tv", "laptop", "mouse", "remote",
	"keyboard", "cell phone", "microwave", "oven", "toaster", "sink",
	"refrigerator", "book", "clock", "vase", "scissors", "teddy bear",
	"hair drier", "toothbrush",
]

## WHAT A PERSON SAYS, AND WHAT THE MODEL CALLS IT. Every entry here is a word
## somebody actually says out loud to a phone; the value is always a member of
## [COCO] and the smoke test asserts exactly that, so this table can never
## quietly promise a class the detector does not have.
##
## It is NOT a spelling corrector and it is not a thesaurus. "keys", "wallet",
## "glasses" and "remote control for the fan" are all things people lose and
## none of them are in here, because putting them in would mean pointing a
## search at the nearest-looking class and letting somebody believe their keys
## were found. That is the exact lie [honest_line] exists to refuse.
const SYNONYMS := {
	"mug": "cup", "coffee": "cup", "coffee cup": "cup", "teacup": "cup",
	"glass": "wine glass", "wineglass": "wine glass", "goblet": "wine glass",
	"phone": "cell phone", "cellphone": "cell phone", "mobile": "cell phone",
	"smartphone": "cell phone", "iphone": "cell phone", "telephone": "cell phone",
	"water bottle": "bottle", "flask": "bottle", "thermos": "bottle",
	"tv": "tv", "television": "tv", "telly": "tv", "monitor": "tv",
	"screen": "tv", "computer": "laptop", "notebook": "laptop",
	"macbook": "laptop", "pc": "laptop",
	"remote control": "remote", "controller": "remote", "clicker": "remote",
	"sofa": "couch", "settee": "couch", "armchair": "chair", "seat": "chair",
	"stool": "chair", "table": "dining table", "desk": "dining table",
	"plant": "potted plant", "flower": "potted plant", "pot plant": "potted plant",
	"fridge": "refrigerator", "freezer": "refrigerator",
	"kitty": "cat", "kitten": "cat", "puppy": "dog", "doggy": "dog",
	"bag": "handbag", "purse": "handbag", "rucksack": "backpack",
	"knapsack": "backpack", "luggage": "suitcase", "case": "suitcase",
	"ball": "sports ball", "football": "sports ball", "soccer ball": "sports ball",
	"basketball": "sports ball", "cycle": "bicycle", "bike": "bicycle",
	"motorbike": "motorcycle", "scooter": "motorcycle",
	"automobile": "car", "van": "truck", "lorry": "truck",
	"plane": "airplane", "aeroplane": "airplane", "jet": "airplane",
	"kid": "person", "man": "person", "woman": "person", "somebody": "person",
	"someone": "person", "people": "person", "face": "person",
	"pc mouse": "mouse", "keys": "", "wallet": "", "glasses": "",
	"cushion": "", "pillow": "", "sock": "", "shoe": "", "hat": "",
	"charger": "", "cable": "", "pen": "", "pencil": "", "wallet purse": "",
	"watch": "clock", "wristwatch": "clock", "alarm clock": "clock",
	"laptop computer": "laptop", "cup of tea": "cup", "cuppa": "cup",
	"loo": "toilet", "toilet bowl": "toilet", "basin": "sink", "tap": "sink",
	"telly remote": "remote", "book": "book", "novel": "book",
	"magazine": "book", "teddy": "teddy bear", "bear toy": "teddy bear",
	"toothpaste": "toothbrush", "hairdryer": "hair drier",
	"hair dryer": "hair drier", "blender": "", "kettle": "",
}

## PHASE 12 M2 — THE CHIPS. What a person is offered without being asked to
## think, and it is a CURATED SET rather than the eighty.
##
## Owner, after the Fold: the ear transcribed nothing in twenty minutes, so
## FIND had no working road at all. The road is now a thumb: tap `bottle` and the
## search arms. Eighty chips is a wall nobody reads — these are sixteen things
## that are actually lost in actual rooms, ordered by how often somebody stands
## up looking for them, and `[ more ]` opens the rest ON THE SAME SCREEN. The
## expansion is inline because hiding the other sixty-four behind a navigation
## button would be the nesting this whole revision exists to undo.
##
## EVERY ENTRY IS A REAL COCO CLASS, asserted, so a chip cannot promise a search
## the detector could never run.
const COMMON := [
	"cell phone", "keyboard", "mouse", "remote", "laptop", "book",
	"bottle", "cup", "scissors", "backpack", "chair", "person",
	"bowl", "clock", "tv", "dog",
]

## The three plurals are stripped rather than enumerated: a person says "find my
## bottles" as often as "find my bottle", and eighty classes times four endings
## is a table nobody would keep true.
const PLURAL_ENDINGS := ["ies", "es", "s"]

## HOW SURE IS SURE ENOUGH. EfficientDet-Lite0's default (0.5) at arm's length
## in a lit room calls a doorframe a person; 0.4 is where the field build sits so
## that a partly-occluded bottle on a table still counts. It is deliberately
## LOWER than ixbody's face floor: a false reticle costs a second of somebody's
## attention, and a missed bottle costs the whole feature.
const MIN_SCORE := 0.4

## THE TRACKER'S ONE NUMBER. Two boxes of the same class overlapping by this much
## are the same thing that moved, and anything less is a different thing. 0.25 is
## generous on purpose — a phone in a hand moves a box a long way between two
## detections, and losing the track means the reticle jumps and the guidance
## restarts, which reads as the app losing the object it is looking straight at.
const TRACK_IOU := 0.25

## How long a track survives with no detection confirming it. Three or four
## frames at twenty fps: long enough to ride out a blur or a hand passing in
## front, short enough that a bottle carried out of the room stops being found.
const TRACK_HOLD_MS := 400

## THE RATE LIMIT ON THE MOUTH, and it is the difference between guidance and
## nagging. Twenty detections a second is twenty spoken words a second; one
## second between spoken lines is roughly the pace a person can act on. It is a
## FLOOR on the interval and never a schedule — a find that has nothing new to
## say says nothing at all.
const GUIDE_MS := 1000

## The thirds the horizontal guidance is cut into, and the area band that counts
## as "close enough". Area rather than width, for the reason the Phase 9 phrase
## used it: a tall thin thing near the lens is wide in area and narrow in x.
const SIDE_BAND := 1.0 / 3.0
const NEAR_AREA := 0.10
## Inside this band of the centre AND at least [NEAR_AREA] of the frame, the
## search is over: there is nothing left to steer.
const GOT_IT_BAND := 0.18

## THE BATTERY GUARD, and it is the only clock-shaped thing left in the find
## lane. Phase 11 removed the sixty-second budget — a find runs for minutes, and
## a person walking a room with a phone held up is exactly the use this feature
## has — so the one automatic end left is the honest one: a continuous camera
## plus a continuous detector will flatten a phone, and stopping at 15% with a
## sentence that says why is better than the phone dying in somebody's hand.
## `-1` (battery unknown — every desktop, every rig) never trips it: refusing on
## silence would turn "we could not tell" into "no", which is the same mistake
## the RAM gate had to unlearn.
const BATTERY_FLOOR := 15
const BATTERY_LINE := "i stopped looking - the battery is under %d percent"

## What is said when the heard word is not one of the eighty. ONE sentence, and
## it names things it really can find, because "i cannot do that" with no
## alternative is the answer that makes a person put the phone down.
const UNKNOWN_LINE := "i cannot find %s - my eyes know %d everyday things, like %s"
## How many nearest classes the honest sentence offers.
const SUGGESTIONS := 3
## What is offered when the word resembles nothing at all: the three commonest
## things in a room, rather than three arbitrary members of a list.
const FALLBACK_SUGGESTIONS := ["bottle", "cup", "chair"]


# -- vocabulary ---------------------------------------------------------------


## THE HEARD WORD, AS A CLASS THE DETECTOR ACTUALLY HAS. "" when there is none,
## and "" is the answer that produces [honest_line] rather than a search.
##
## Four steps, cheapest first: the word itself, the synonym table, the word with
## its plural taken off, and that through the table again. Nothing here guesses:
## a word that is not in one of those four places resolves to nothing, and an
## entry in [SYNONYMS] whose value is "" is a word deliberately KNOWN to be
## unfindable ("keys", "wallet") — spelled out so that the commonest asks this
## app will ever hear get the honest sentence by name rather than by accident.
static func resolve(word: String) -> String:
	var w := _norm(word)
	if w.is_empty():
		return ""
	if COCO.has(w):
		return w
	if SYNONYMS.has(w):
		return String(SYNONYMS[w])
	# EVERY SINGULAR THE ENDINGS ALLOW, not the first one. "bottles" ends in both
	# "es" and "s", and only ONE of the two stems is a class — taking the longest
	# match and stopping (which is what a naive loop does) resolves it to
	# "bottl" and answers that a bottle cannot be found.
	for cand: String in singulars(w):
		if COCO.has(cand):
			return cand
		if SYNONYMS.has(cand):
			return String(SYNONYMS[cand])
	return ""


## Can this word be found at all? The one question `find()` asks before it arms
## anything.
static func known(word: String) -> bool:
	return resolve(word) != ""


## THE NEAREST THINGS IT CAN ACTUALLY FIND, for a word it cannot. Ranked by a
## shared-substring score rather than an edit distance, because the near misses
## this app really gets are containments ("water bottle holder" -> bottle,
## "computer mouse" -> mouse) rather than typos: nobody mistypes into a
## microphone.
static func nearest(word: String, how_many: int = SUGGESTIONS) -> Array:
	var w := _norm(word)
	var scored: Array = []
	for c: String in COCO:
		var s := _closeness(w, c)
		if s > 0.0:
			scored.append({"name": c, "score": s})
	scored.sort_custom(func(a, b): return float(a["score"]) > float(b["score"]))
	var out: Array = []
	for e: Dictionary in scored:
		if out.size() >= how_many:
			break
		out.append(String(e["name"]))
	for c: String in FALLBACK_SUGGESTIONS:
		if out.size() >= how_many:
			break
		if not out.has(c):
			out.append(c)
	return out


## THE ONE HONEST SENTENCE. Said out loud and written into the transcript, once,
## the moment the ask lands — no camera opens, no loop arms, nothing pretends.
static func honest_line(word: String) -> String:
	var w := _norm(word)
	var said := w if not w.is_empty() else "that"
	return UNKNOWN_LINE % [said, COCO.size(), _list(nearest(w))]


static func _list(items: Array) -> String:
	if items.is_empty():
		return "bottles and chairs"
	if items.size() == 1:
		return String(items[0])
	var head: Array = items.slice(0, items.size() - 1)
	return ", ".join(PackedStringArray(head)) + " and " + String(items[-1])


static func _norm(word: String) -> String:
	var t := word.to_lower().replace("\n", " ").replace("\t", " ")
	var out := ""
	for i in t.length():
		var c := t.unicode_at(i)
		# Letters, digits and the space between two words of one class name.
		if (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 32:
			out += char(c)
	while out.find("  ") != -1:
		out = out.replace("  ", " ")
	return out.strip_edges()


## EVERY WORD THIS ONE COULD BE THE PLURAL OF. Ordered longest-ending first, so
## "berries" offers "berry" before "berrie" and "berrie" before "berries".
static func singulars(w: String) -> Array:
	var out: Array = []
	for end: String in PLURAL_ENDINGS:
		if w.length() <= end.length() + 1 or not w.ends_with(end):
			continue
		var stem := w.substr(0, w.length() - end.length())
		out.append(stem + "y" if end == "ies" else stem)
	return out


## 0 for nothing in common, higher for more. Containment either way scores
## highest, then a shared leading run, then shared words.
static func _closeness(a: String, b: String) -> float:
	if a.is_empty() or b.is_empty():
		return 0.0
	if a == b:
		return 100.0
	if a.find(b) != -1 or b.find(a) != -1:
		return 50.0 + float(mini(a.length(), b.length()))
	var score := 0.0
	for word: String in a.split(" ", false):
		if word.length() >= 3 and b.find(word) != -1:
			score += 20.0 + float(word.length())
	var run := 0
	while run < a.length() and run < b.length() and a.unicode_at(run) == b.unicode_at(run):
		run += 1
	if run >= 3:
		score += float(run)
	return score


# -- boxes and the tracker ----------------------------------------------------
# A box is {x, y, w, h} in FRACTIONS OF THE FRAME, plus `label` and `score`. Four
# floats and two scalars: this is the whole of what ever crosses out of the
# detector, and it is the same promise ixbody's four face floats make.


static func make_box(label: String, score: float, x: float, y: float,
		w: float, h: float) -> Dictionary:
	return {
		"label": label, "score": clampf(score, 0.0, 1.0),
		"x": clampf(x, 0.0, 1.0), "y": clampf(y, 0.0, 1.0),
		"w": clampf(w, 0.0, 1.0), "h": clampf(h, 0.0, 1.0),
	}


static func box_center(b: Dictionary) -> Vector2:
	return Vector2(float(b.get("x", 0.0)) + float(b.get("w", 0.0)) * 0.5,
		float(b.get("y", 0.0)) + float(b.get("h", 0.0)) * 0.5)


static func box_area(b: Dictionary) -> float:
	return maxf(0.0, float(b.get("w", 0.0))) * maxf(0.0, float(b.get("h", 0.0)))


## INTERSECTION OVER UNION. The tracker's whole arithmetic, and it is four
## `maxf`/`minf` calls rather than a Kalman filter on purpose: the thing being
## tracked is one object at twenty frames a second over a second or two, and the
## failure a filter would fix (an occlusion lasting a beat) is already covered by
## [TRACK_HOLD_MS].
static func iou(a: Dictionary, b: Dictionary) -> float:
	var ax2 := float(a.get("x", 0.0)) + float(a.get("w", 0.0))
	var ay2 := float(a.get("y", 0.0)) + float(a.get("h", 0.0))
	var bx2 := float(b.get("x", 0.0)) + float(b.get("w", 0.0))
	var by2 := float(b.get("y", 0.0)) + float(b.get("h", 0.0))
	var ix := maxf(0.0, minf(ax2, bx2) - maxf(float(a.get("x", 0.0)), float(b.get("x", 0.0))))
	var iy := maxf(0.0, minf(ay2, by2) - maxf(float(a.get("y", 0.0)), float(b.get("y", 0.0))))
	var inter := ix * iy
	var uni := box_area(a) + box_area(b) - inter
	if uni <= 0.0:
		return 0.0
	return inter / uni


## WHICH OF THESE BOXES IS THE THING WE WERE ALREADY WATCHING. Returns the chosen
## box, or {} when nothing here is it.
##
## Two rules, in order, and the order is the whole of the tracking. With a
## previous box, the best OVERLAP above [TRACK_IOU] wins — so a bottle that moved
## a little stays the same bottle even if a bigger, more confident bottle appears
## on the other side of the frame. With no previous box (the first detection of a
## find, or one taken after the track was dropped), the best SCORE wins.
static func track(prev: Dictionary, boxes: Array, want: String) -> Dictionary:
	var best := {}
	var best_key := -1.0
	for b: Dictionary in boxes:
		if String(b.get("label", "")) != want:
			continue
		if float(b.get("score", 0.0)) < MIN_SCORE:
			continue
		var key := float(b.get("score", 0.0))
		if not prev.is_empty():
			var overlap := iou(prev, b)
			if overlap < TRACK_IOU:
				continue
			key = overlap
		if key > best_key:
			best_key = key
			best = b
	if not best.is_empty() or prev.is_empty():
		return best
	# NOTHING OVERLAPPED THE TRACK. That is a thing that jumped, not a thing that
	# vanished — a fast pan does it every time — so the second pass drops the
	# overlap rule and takes the best of the class instead. The track is
	# re-acquired rather than lost, which is what stops the reticle blinking.
	return track({}, boxes, want)


# -- guidance -----------------------------------------------------------------


const GUIDE_LEFT := "left"
const GUIDE_RIGHT := "right"
const GUIDE_UP := "up"
const GUIDE_DOWN := "down"
const GUIDE_CLOSER := "closer"
const GUIDE_GOT_IT := "got it"
const GUIDE_LOST := "lost it"


## ONE WORD A PERSON CAN ACT ON, from one box.
##
## STRICTLY ORDERED, and the order is the argument. Horizontal first, because a
## thing off the side of the frame cannot be judged for distance at all; then
## vertical, for the same reason at a quarter of the strength (a phone is held
## and tilts more easily than it pans); then distance. "got it" is what is left
## when there is nothing to steer, and it is deliberately the LAST branch: a
## guidance loop that says "got it" while the thing is at the edge of the frame
## is a loop that has stopped being useful and has not stopped talking.
static func guidance(b: Dictionary) -> String:
	if b.is_empty():
		return GUIDE_LOST
	var c := box_center(b)
	if c.x < SIDE_BAND:
		return GUIDE_LEFT
	if c.x >= 1.0 - SIDE_BAND:
		return GUIDE_RIGHT
	if c.y < 0.5 - GOT_IT_BAND * 2.0:
		return GUIDE_UP
	if c.y >= 0.5 + GOT_IT_BAND * 2.0:
		return GUIDE_DOWN
	if box_area(b) < NEAR_AREA:
		return GUIDE_CLOSER
	return GUIDE_GOT_IT


## WHERE IT IS, IN THE WORD THE FOUND LINE USES. Thirds of the frame, exactly as
## the guidance reads them, so "got it - bottle, center" cannot disagree with the
## "left" that was said a second earlier.
static func side_of(b: Dictionary) -> String:
	var c := box_center(b)
	if c.x < SIDE_BAND:
		return "left"
	if c.x >= 1.0 - SIDE_BAND:
		return "right"
	return "center"


## THE WHOLE SPOKEN LINE for one guidance beat. "left", "closer", and — when the
## thing is centred and near — "got it - bottle, center", which is the one line
## in this lane that names what was found.
static func spoken(target: String, b: Dictionary) -> String:
	var g := guidance(b)
	if g == GUIDE_GOT_IT:
		return "%s - %s, %s" % [GUIDE_GOT_IT, _norm(target), side_of(b)]
	if g == GUIDE_LOST:
		return GUIDE_LOST
	return g


## SHOULD THE MOUTH OPEN. The rate limit, as a pure function of two clocks and
## two words, so the whole of it is asserted with no timer.
##
## TWO GATES, AND THE SECOND ONE IS THE INTERESTING ONE: a beat is spoken only
## when [GUIDE_MS] has passed AND the word has changed, or when [GUIDE_MS] has
## passed twice over. A person walking towards a bottle should hear "closer"
## once, not once a second for eight seconds; a person who has stopped moving
## should still hear something eventually, because silence and a dead app are
## the same thing from outside.
static func should_speak(now_ms: int, last_ms: int, phrase: String,
		last_phrase: String) -> bool:
	if phrase.is_empty():
		return false
	if last_ms < 0:
		return true
	var since := now_ms - last_ms
	if since < GUIDE_MS:
		return false
	if phrase != last_phrase:
		return true
	return since >= GUIDE_MS * 2


## IS THE BATTERY LOW ENOUGH TO STOP. Unknown (-1) is never low — see
## [BATTERY_FLOOR].
static func battery_low(percent: int) -> bool:
	return percent >= 0 and percent < BATTERY_FLOOR


static func battery_line() -> String:
	return BATTERY_LINE % BATTERY_FLOOR


# -- the inventory (Phase 11b) ------------------------------------------------
# LOOK IS THIS FUNCTION NOW. One detector pass over a fresh frame becomes one
# spoken sentence — "a bottle and two chairs, left to right" — and the whole of
# it is a pure function of a list of boxes, which is why the sentence a phone
# says can be asserted on a desktop word for word.
#
# WHAT IT REPLACED: a 1.7 GB Qwen2-VL turn that took seconds, answered in
# Chinese unless steered, emitted grounding tokens in the middle of prose, and
# had to be scrubbed by two hundred lines of string surgery before anybody could
# hear it. This says less. It says it in under a second, on any phone, and every
# word of it is something a detector actually saw.

## What is said when the frame held nothing of the eighty. It is not an error and
## it is not an apology: a room can contain nothing this app knows, and the
## honest limit of these eyes is the VOCABULARY, said plainly when it bites.
const NOTHING_LINE := "i don't see anything i know"

## What is said when there is no camera on this device at all — every desktop and
## every test rig. It is the one "I cannot see" sentence left in the app, and
## unlike the pretend-eyes sentences it replaced it is TRUE: there is no lens.
const NO_EYES_LINE := "i cannot see - there is no camera on this device"

## The most kinds of thing one sentence names before it gives up counting. Five
## is already a long sentence to hear; a room with more in it than that is a room
## where "and more" is the honest ending.
const INVENTORY_CAP := 4
const INVENTORY_MORE := "and more"
## The placement clause. Rough on purpose — the boxes are ordered by where they
## are across the frame, so "left to right" is a true statement about the order
## of the words, which is the only placement one sentence can carry without
## becoming a list of coordinates.
const LEFT_TO_RIGHT := ", left to right"

## PLURALS THE `+s` RULE GETS WRONG. Only the COCO names are here, because only
## the COCO names are ever pluralised — this is not an English pluraliser and it
## is not trying to be.
const PLURALS := {
	"person": "people", "mouse": "mice", "knife": "knives", "bus": "buses",
	"sandwich": "sandwiches", "couch": "couches", "scissors": "scissors",
	"skis": "skis", "sports ball": "sports balls", "wine glass": "wine glasses",
	"cell phone": "cell phones", "hot dog": "hot dogs", "teddy bear": "teddy bears",
	"potted plant": "potted plants", "dining table": "dining tables",
	"traffic light": "traffic lights", "fire hydrant": "fire hydrants",
	"stop sign": "stop signs", "parking meter": "parking meters",
	"baseball bat": "baseball bats", "baseball glove": "baseball gloves",
	"tennis racket": "tennis rackets", "hair drier": "hair driers",
	"toothbrush": "toothbrushes", "sink": "sinks", "watch": "watches",
}

## Number words, up to the point where a spoken inventory stops being useful.
## Beyond it the digit is said, because "seventeen chairs" and "17 chairs" are
## the same sentence and one of them is shorter to build.
const COUNT_WORDS := ["no", "a", "two", "three", "four", "five", "six", "seven",
	"eight", "nine", "ten"]


## ONE SENTENCE FOR ONE FRAME. The whole of LOOK.
##
## Boxes below [MIN_SCORE] are dropped — the same floor the tracker uses, so a
## thing solid enough to be guided towards is a thing solid enough to be named.
## What is left is grouped by class, counted, and ORDERED BY WHERE IT IS: the
## leftmost instance of each kind decides where its words go, so the sentence
## reads across the frame the way an eye does.
static func inventory_line(boxes: Array) -> String:
	var groups := inventory_groups(boxes)
	if groups.is_empty():
		return NOTHING_LINE
	var parts: Array = []
	var more := false
	for g: Dictionary in groups:
		if parts.size() >= INVENTORY_CAP:
			more = true
			break
		parts.append(_counted(String(g["label"]), int(g["count"])))
	var line := _join(parts, more)
	# THE PLACEMENT CLAUSE ONLY EARNS ITS PLACE WHEN THERE IS AN ORDER TO
	# DESCRIBE. "a bottle, left to right" is a sentence about one thing that
	# says nothing, and it is the kind of filler that makes a person stop
	# listening to the ones that do say something.
	if parts.size() >= 2:
		line += LEFT_TO_RIGHT
	return line


## The groups behind the sentence: [{label, count, x}] ordered left to right.
## Public because the panel prints the count and the test reads the order.
static func inventory_groups(boxes: Array) -> Array:
	var by_label := {}
	for b: Dictionary in boxes:
		var label := String(b.get("label", ""))
		if label.is_empty() or float(b.get("score", 0.0)) < MIN_SCORE:
			continue
		var x: float = box_center(b).x
		if by_label.has(label):
			var g: Dictionary = by_label[label]
			g["count"] = int(g["count"]) + 1
			g["x"] = minf(float(g["x"]), x)
		else:
			by_label[label] = {"label": label, "count": 1, "x": x}
	var out: Array = []
	for k: Variant in by_label:
		out.append(by_label[k])
	out.sort_custom(func(a, b): return float(a["x"]) < float(b["x"]))
	return out


## "a bottle", "two chairs", "twelve people". The article is `a`/`an` by the
## sound of the first letter, which is wrong for a handful of English words and
## right for every one of the eighty.
static func _counted(label: String, n: int) -> String:
	if n <= 1:
		return _article(label) + " " + label
	var word := str(n) if n >= COUNT_WORDS.size() else String(COUNT_WORDS[n])
	return word + " " + plural_of(label)


static func _article(label: String) -> String:
	return "an" if "aeiou".find(label.substr(0, 1).to_lower()) != -1 else "a"


## The plural of a COCO class name. Irregulars first, then the two rules that
## cover the rest: a name ending in a sibilant takes `es`, everything else `s`.
static func plural_of(label: String) -> String:
	if PLURALS.has(label):
		return String(PLURALS[label])
	for end: String in ["s", "ch", "sh", "x", "z"]:
		if label.ends_with(end):
			return label + "es"
	return label + "s"


## "a bottle and two chairs"; "a bottle, two chairs and a laptop". The Oxford
## comma is deliberately absent: this is read aloud, and a comma before `and` is
## a pause a listener hears as a second sentence starting.
static func _join(parts: Array, more: bool) -> String:
	if parts.is_empty():
		return NOTHING_LINE
	var items: Array = parts.duplicate()
	if more:
		items.append(INVENTORY_MORE)
	if items.size() == 1:
		return String(items[0])
	var head: Array = items.slice(0, items.size() - 1)
	return ", ".join(PackedStringArray(head)) + " and " + String(items[-1])


## THE CHIPS, IN ORDER: the common ones first, then everything else. One list, so
## the grid and its `[ more ]` are the same list cut in two places rather than
## two lists that could disagree about what is findable.
static func chip_order() -> Array:
	var out: Array = COMMON.duplicate()
	for c: String in COCO:
		if not out.has(c):
			out.append(c)
	return out


## How many chips are shown before `[ more ]`. Equal to the curated set, and it
## is a function rather than a second constant so the two can never drift.
static func common_count() -> int:
	return COMMON.size()
