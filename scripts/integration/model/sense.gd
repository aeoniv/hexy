extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")
const Trigger = preload("res://scripts/integration/model/trigger.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
## (gd2, owner: "record what? learn and teach what? what about the other skills?")
## THE SENSE CARD'S READINGS, one builder for 03 Teach and 04 Learn (not a face, no
## TAPS: learn.gd answers the card's taps). A tap on a sense cell of the honeycomb
## opens that sense as a card over the comb; a tap outside it closes it:
## (gd5, owner on build 687: "very difficult to grasp what it needs to do ... the controls
## over simplified") THE CARD IS ONE WHEN -> THEN RULE BUILDER, top to bottom:
##   header   the sense's name, its live number in its unit (big), status, trace
##   1 WHEN   the change's name (Hexy's "cover", "wave"; a tap names it in the chat's
##            field) and the tries accepted of 3 as dots
##   2 SHOW IT  [Do it now]: one try armed for practice.gd TRY_MS; each try ends with
##            its numbers "362 → 40 lx" and a check, or its why ("no change seen").
##            Nothing is caught without the press.
##   3 THEN   the actions (quiet rhythm shot song cast hi): one picked
##   rule     "cover → go quiet": 3 tries + an action save it (learn_record_save under
##            the WHEN name, then skill_bind): the rule is on
##   rules    this sense's rules, each on / off (skill_toggle) and forget (skill_forget);
##            on Teach, practise and the streak "day k/3" under them
## Learn and Teach open the same card.
## The CELL is the card's summary (cell()): a live trace inside the hexagon, its six
## edges six skill slots (lit = a known skill, brightness = how well known; partly
## drawn = a skill being caught, a third per example; dark = free), dashed = no reader.
## Everything is read from the tick and the model; nothing is made up: a reading the
## tick does not hold is left out.

## The cells that can learn in this build, and the sense they record (learn.gd can_record).
const LEARNS: Dictionary = {"motion": Spine.SENSE_BODY, "mic": Spine.SENSE_SOUND}
## (gd4, owner: "everything") THE HELD SENSES' CELLS, each with the senses it records
## (practice.gd LEVEL: a gesture or a state, the kind picked from the signal). The
## light cell carries its natural partner, the proximity sensor ("covered" = near AND
## dark: two senses, one skill); a partner the phone lacks is left out at the start
## (practice keeps only the senses on the rows). The reader each cell's card reads.
const HELD: Dictionary = {"light": ["light", "near"], "tilt": ["tilt"], "baro": ["baro"], "loc": ["loc"],
	"peer": ["peer"], "body": ["pose"]}
const READER: Dictionary = {"motion": "motion", "mic": "mic", "light": "light", "tilt": "tilt", "baro": "baro",
	"loc": "loc", "peer": "peer", "body": "pose", "clock": "clock"}
## What to do to show Hexy an example, per held cell.
const HINT: Dictionary = {"light": "cover the top of the phone", "tilt": "tilt the phone and hold it",
	"baro": "go up or down a floor", "loc": "go somewhere and stay", "peer": "bring a Hexy near", "body": "hold a pose for the camera"}
## (gd6, build 761: "everything has to be selected, with a standard (print what is doing)")
## Every row of the card starts picked. THEN's default per sense (a tap changes it, never
## to nothing): no card can save a skill that triggers nothing.
const DEFAULT_THEN: Dictionary = {"light": Trigger.HI, "motion": Trigger.HI, "mic": Spine.DOOR_RHYTHM,
	"tilt": Trigger.HI, "baro": Trigger.HI, "body": Spine.DOOR_SHOT, "steps": Spine.DOOR_RHYTHM,
	"peer": Trigger.HI, "loc": Trigger.HI, "clock": Spine.DOOR_SONG}
## WHEN in plain words: what Hexy watches for on each card ("When you <words>, ...").
## (build 763, the owner's layout) "1 When I <words>": first person, short.
const WHEN_WORDS: Dictionary = {"light": "cover the top", "motion": "move the phone",
	"mic": "make the sound", "tilt": "tilt and hold", "baro": "go up or down a floor",
	"body": "hold the pose"}
## THEN in plain words ("..., Hexy <words>.").
const THEN_WORDS: Dictionary = {Spine.DOOR_RHYTHM: "starts a rhythm", Spine.DOOR_SHOT: "takes a group shot",
	Spine.DOOR_SONG: "plays a song", Trigger.HI: "says hi", Spine.DOOR_PAY: "offers a trade"}
## A try's why in plain words on the card.
const WHY_WORDS: Dictionary = {"no_change": "no change seen, try again", "no change seen": "no change seen, try again"}


## THEN as picked on the card, else the sense's default: never "".
static func then_of(m: Object, input: String) -> String:
	var t: String = String(card(m).get("then", ""))
	return t if Trigger.ORDER.has(t) else String(DEFAULT_THEN.get(input, Trigger.HI))


## (build 763) The card's numbered steps: 1 the condition, 2 Hexy's act (social: with
## whom, then the act), 3 show me 3 times; a card that cannot learn: its why.
static func steps_of(input: String) -> Array:
	if SOCIAL_INPUTS.has(input):
		return ["1", "2", "3"]
	if not learns(input):
		return ["why"]
	return ["1", "2", "3"]


## The saved skills of the card's sense, one per distinct condition and act: [{line, name,
## on, can, coach, habit}] (the name is the handle's, never shown).
static func saved_of(rows: Array, input: String) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for r in rows:
		var key: String = "%s|%s" % [String(r.get("kind", "")), String(r.get("then", ""))]
		if seen.has(key):
			continue
		seen[key] = true
		var shared: bool = Trigger.ORDER.has(String(r.then))
		out.append({"line": skill_line(input, String(r.then)), "name": String(r.name), "on": bool(r.get("on", true)) and shared,
			"can": String(r.get("watch", "")) == "" and shared, "coach": String(r.get("coach", "")), "habit": bool(r.get("habit", false))})
	return out


## The card's rows, top to bottom (the log's rows=): when, then, the sense's own rows, tries.
static func card_rows(input: String) -> Array:
	if SOCIAL_INPUTS.has(input):
		return (["when"] if input == "clock" else (["where"] if input == "loc" else [])) + ["who", "then"]
	if not learns(input):
		return ["why"]
	return ["when", "then", "tries"]


## The whole skill in plain words from the picks now: "When you cover the top of the phone,
## Hexy says hi to the Hexy near." A card that cannot learn says why instead.
static func card_line(m: Object, input: String) -> String:
	var does: String = String(THEN_WORDS.get(then_of(m, input), then_of(m, input)))
	if SOCIAL_INPUTS.has(input):
		return "When I %s %s, Hexy %s." % [social_when_words(m, input), social_who_words(m, input), does]
	if not learns(input):
		return String(CANNOT.get(input, "this sense cannot learn yet")).left(1).to_upper() + String(CANNOT.get(input, "this sense cannot learn yet")).substr(1) + "."
	return "When I %s, Hexy %s." % [condition_of(input), does]


## The condition in words: "cover the top".
static func condition_of(input: String) -> String:
	return String(WHEN_WORDS.get(input, HINT.get(input, "show the change")))


## A saved skill's sentence: "When I cover the top, Hexy says hi."
static func skill_line(input: String, then: String) -> String:
	if not Trigger.ORDER.has(then):
		return "When I %s, Hexy does nothing yet." % condition_of(input)
	return "When I %s, Hexy %s." % [condition_of(input), String(THEN_WORDS.get(then, then))]


## A social card's step 1: "am here", "am out at 10:04", "meet".
static func social_when_words(m: Object, input: String, long: bool = false) -> String:
	if long and input in ["loc", "clock"]:
		# the step's words carry the circle or the window: "am here · 50 m", "am at 10:04 ±15 min"
		var reading: String = String(social_view(m, input).get("reading", ""))
		return ("am " + reading) if input == "loc" else ("am at " + reading)
	match input:
		"loc":
			return "am here"
		"clock":
			var lt: Dictionary = Clock.the().local_time()
			return "am at %02d:%02d" % [int(lt.hour), int(lt.minute)]
	return "meet"


## A social card's step 2: "with any Hexy", "with Ana".
static func social_who_words(m: Object, input: String = "") -> String:
	var d: Dictionary = social_draft(m)
	var who: Dictionary = d.get("who", {}) if d.get("who") is Dictionary and not (d.get("who", {}) as Dictionary).is_empty() else ANY_WHO
	var w: String = who_words(who)
	if w == "":
		w = "any Hexy"
	return w if input == "peer" else "with " + w


## Why a cell with no skill reader cannot learn.
const CANNOT: Dictionary = {"camera": "the camera is read as your pose: the body cell",
	"words": "words are typed, not sensed", "sight": "an add-on sense: its add-on learns",
	"clock": "a time is set, not shown: a time skill comes later"}
## A skill without an input of its own shows on the cell of its first sense.
const SENSE_INPUT: Dictionary = {Spine.SENSE_BODY: "motion", Spine.SENSE_SOUND: "mic", Spine.SENSE_SIGHT: "camera",
	Spine.SENSE_PLACE: "loc", Spine.SENSE_PEOPLE: "peer", Spine.SENSE_PROMPT: "words"}
## The six edges of a cell: six skill slots.
const SLOTS: int = 6
## The how-well bar: segments, filled by the practices completed.
const WELL_SEGMENTS: int = 5
## Samples of a cell's live trace kept (one per tick).
const TRACE_N: int = 48
## After this long with nothing caught, NEW SKILL says nothing moved (the original's WAIT_MAX_S).
const WAIT_SAY_S: float = 6.0
const STATUS_LIVE: String = "live"
const STATUS_OFF: String = "off"
const STATUS_NONE: String = "no sensor"
const STATUS_ALLOW: String = "allow"
const SECTIONS: PackedStringArray = ["skills", "new", "teach"]


# --- the card's state (on the host model's meta) --------------------------------------------

## {face, input, section, pick, when, then} or {} when no card is open. when = the rule's
## name typed ("" = Hexy's proposal), then = the action picked ("" = none yet).
static func card(m: Object) -> Dictionary:
	var c: Variant = m.get_meta("sense_card", {})
	return c if c is Dictionary else {}


static func is_open(m: Object) -> bool:
	return not card(m).is_empty()


## (gd5) The card a cell opens: near is read on the light card (one skill of both), the
## steps on the motion card (their reader's cell).
## (gd6, owner: "why tilt if this is motion???") tilt is the motion sense too.
const CARD_OF: Dictionary = {"near": "light", "steps": "motion", "tilt": "motion"}


## Opens `input`'s card on the face shown. (gd5) Nothing starts by itself: the person
## presses Do it now.
static func open(m: Object, input: String, now_ms: int) -> void:
	var cell: String = input  # (build 763) the card is titled after the cell tapped
	input = String(CARD_OF.get(input, input))
	if not Comb.INPUTS.has(input):
		return
	m.set_meta("sense_card", {"face": int(m.state), "input": input, "cell": cell, "section": "new" if int(m.state) == 4 else "teach", "pick": 0,
		"when": "", "then": ""})
	# (build 750: the clock card's skill carried the loc card's place) a card's draft is its own
	m.set_meta("social_draft", {})
	if input == "loc":
		# (gd6, build 750) the loc card is where precise place is asked, once, and held
		m.set_meta("place_precise", m.act(Spine.ACT_PLACE_PRECISE, {"on": true}))
	m.set_meta("sense_start_why", "")
	m.set_meta("sense_last", input)
	m.set_meta("rule_naming", false)
	step(m, now_ms)


## Closes the card: a draft of the card (still catching, or caught and not saved) is
## dropped; a save on its way keeps it.
## A try is open on the card's draft, or the draft is catching (a touch must not close it).
static func catching(m: Object) -> bool:
	var t: Dictionary = m._dict("learn")
	if t.is_empty():
		return false
	if t.get("armed") == true or float(t.get("armed_s", 0.0)) > 0.0:
		return true
	return bool(m.get_meta("sense_catching", false)) and String(t.get("state", "")) == "recording"


static func close(m: Object, now_ms: int) -> void:
	if String(card(m).get("input", "")) == "loc":
		m.act(Spine.ACT_PLACE_PRECISE, {"on": false})
	m.set_meta("rule_naming", false)
	_stop_catching(m, now_ms)
	m.set_meta("sense_card", {})


static func set_section(m: Object, section: String, now_ms: int) -> void:
	var c: Dictionary = card(m)
	if c.is_empty() or not SECTIONS.has(section):
		return
	c["section"] = section
	m.set_meta("sense_card", c)
	step(m, now_ms)


## Drops the card's draft: an auto draft catching, or an explicit one caught and not
## saved. A save on its way keeps it.
static func _stop_catching(m: Object, now_ms: int = 0) -> void:
	var t: Dictionary = m._dict("learn")
	var st: String = String(t.get("state", ""))
	var mine: bool = bool(t.get("auto", false)) and (st == "recording" or (st == "finished" and bool(t.get("explicit", false))))
	if mine and st == "finished" and m.saving == "" and m.get_meta("rule_pending", {}).is_empty():
		# (gd6, build 732: three tries caught, the card closed, nothing saved and nothing
		# advertised) the tries are in: the skill is saved under its WHEN name, what it
		# does can be picked later; never dropped
		var input: String = String(t.get("input", ""))
		m.card_field = when_name(m, input)
		ProofScript.raw("learn_autosave input=%s name=%s why=closed with the tries in" % [input, String(m.card_field)])
		m.learn_record_save(now_ms)
		m.set_meta("sense_catching", false)
		return
	if (mine or bool(m.get_meta("sense_catching", false))) and m.saving == "" and m.get_meta("rule_pending", {}).is_empty():
		var tries: Array = t.get("tries", []) if t.get("tries") is Array else []
		if not tries.is_empty():
			var ok_n: int = tries.filter(func(x: Variant) -> bool: return x is Dictionary and bool((x as Dictionary).get("ok", false))).size()
			var why: String = "%d of %d tries caught" % [ok_n, int(t.get("needed", 3))]
			ProofScript.raw("learn_fail why=%s input=%s" % [why, String(t.get("input", ""))])
			m.say("Not saved: %s" % why, now_ms)
		var r: Dictionary = m.act(Spine.ACT_LEARN_RECORD_DISCARD, {})
		if bool(r.get("ok", false)):
			m._draft_closed()
			m.log_line("catching stopped: " + String(t.get("input", "")))
	m.set_meta("sense_catching", false)


## Each tick and after a tap: a card left on another face closes; (gd5) a rule whose
## three tries are in and whose THEN is picked is saved (learn_record_save under its
## WHEN name) and, once saved, bound and on (skill_bind): "hexy proof: rule_save <name>
## sense=<s> action=<a>".
static func step(m: Object, now_ms: int) -> void:
	var c: Dictionary = card(m)
	_bind_pending(m, now_ms)
	if c.is_empty():
		return
	if int(c.get("face", 0)) != int(m.state):
		close(m, now_ms)
		return
	var input: String = String(c.get("input", ""))
	var d: Dictionary = draft_of(m, input)
	if d.is_empty() or String(d.get("state", "")) != "finished" or not bool(d.get("explicit", false)):
		return
	if m.saving != "" or not (m.get_meta("rule_pending", {}) as Dictionary).is_empty():
		return
	var name: String = when_name(m, input)
	if name == String(m.get_meta("rule_failed_name", "")):
		return  # refused under this name: a new name (or a new action) tries again
	m.card_field = name
	m.set_meta("rule_pending", {"name": name, "then": then_of(m, input), "input": input})
	m.set_meta("learn_proposed", true)
	m.learn_record_save(now_ms)
	_bind_pending(m, now_ms)


## A save on its way: once it landed, its rule is bound; refused, the name is kept as
## failed (the card says why) until the person names it anew.
static func _bind_pending(m: Object, now_ms: int) -> void:
	var p: Dictionary = m.get_meta("rule_pending", {})
	if p.is_empty() or m.saving != "":
		return
	var name: String = String(p.name)
	var saved: bool = String(m.get_meta("learn_learned", "")) == name or m._list("skills").any(func(r): return r is Dictionary and String(r.get("name", "")) == name)
	m.set_meta("rule_pending", {})
	if not saved:
		m.set_meta("rule_failed_name", name)
		return
	m.set_meta("rule_failed_name", "")
	var r: Dictionary = m.act(Spine.ACT_SKILL_BIND, {"name": name, "then": String(p.then)})
	if not bool(r.get("ok", false)):
		m.say(String(r.get("reason", "")), now_ms)
	ProofScript.raw("rule_save %s sense=%s action=%s" % [name, String(p.input), String(p.then)])
	var c: Dictionary = card(m)
	if not c.is_empty():
		c["when"] = ""
		c["then"] = ""
		m.set_meta("sense_card", c)
	m.set_meta("learn_saving", false)


## (gd5) DO IT NOW: one try armed (learn_try) on the card's draft, which the first press
## starts (learn_record_start {auto, explicit}: nothing is caught without a press).
static func try_now(m: Object, now_ms: int) -> Dictionary:
	var c: Dictionary = card(m)
	if c.is_empty() or m.saving != "":
		return {}
	var input: String = String(c.input)
	if not learns(input) or not can_record_input(m, input):
		return {}
	var t: Dictionary = m._dict("learn")
	var just: bool = now_ms - int(m.get_meta("sense_started_ms", -100000)) < START_FRESH_MS and bool(m.get_meta("sense_catching", false))
	if t.is_empty() and not just:
		var senses: Array = (HELD[input] as Array).duplicate() if HELD.has(input) else [String(LEARNS[input])]
		m.set_meta("learn_saving", false)
		m.set_meta("learn_proposed", false)
		m.set_meta("learn_failed", false)
		m.set_meta("rule_failed_name", "")
		m.folded.erase(4)
		m.learn_why = ""
		var r: Dictionary = m.act(Spine.ACT_LEARN_RECORD_START, {"senses": senses, "auto": true, "input": input, "explicit": true})
		if not bool(r.get("ok", false)):
			m.set_meta("sense_start_why", String(r.get("reason", "")) if String(r.get("reason", "")) != "" else "not built: learn_record_start")
			return r
		m.set_meta("sense_start_why", "")
		m.set_meta("sense_catching", true)
		m.set_meta("sense_started_ms", now_ms)
	elif not t.is_empty() and draft_of(m, input).is_empty():
		m.set_meta("sense_start_why", "a recording is open: finish it first")
		return {}
	var armed: Dictionary = m.act(Spine.ACT_LEARN_TRY, {})
	if not bool(armed.get("ok", false)):
		m.say(String(armed.get("reason", "")), now_ms)
	return armed


## A draft started this long ago may not be on the tick yet (the ring ticks once a second).
const START_FRESH_MS: int = 2000


## The WHEN name: the one typed, else Hexy's for the sense and the kind caught
## ("cover" for a held light, "wave" for a movement), the first not taken.
const WHEN: Dictionary = {"light": ["cover", "flash"], "motion": ["wave", "wave"], "mic": ["clap", "clap"], "tilt": ["tilt", "tip"],
	"baro": ["floor", "stairs"], "loc": ["arrive", "pass"], "peer": ["meet", "pass by"], "body": ["pose", "move"]}
## (build 763: the owner saw "cover 4") A name Hexy made ("cover", "cover 3") is shown as
## its condition word alone; a name the person typed is shown as typed.
static func shown_name(input: String, name: String) -> String:
	for base in WHEN.get(input, [input, input]):
		var b: String = String(base)
		if name == b or (name.begins_with(b + " ") and name.substr(b.length() + 1).is_valid_int()):
			return b
	return name


static func when_name(m: Object, input: String) -> String:
	var typed: String = String(card(m).get("when", "")).strip_edges()
	if typed != "":
		return typed
	var d: Dictionary = draft_of(m, input)
	var pair: Array = WHEN.get(input, [input, input])
	var base: String = String(pair[0]) if d.get("kind") != "gesture" or not HELD.has(input) else String(pair[1])
	var names: Array = m._list("skills").map(func(s): return String(s.get("name", "")).to_lower() if s is Dictionary else "")
	var name: String = base
	var n: int = 2
	while names.has(name.to_lower()):
		name = "%s %d" % [base, n]
		n += 1
	return name


## (gd5) Naming the rule: the chat's field takes the word (learn.gd card "name"), Name keeps it.
static func naming(m: Object) -> bool:
	return bool(m.get_meta("rule_naming", false)) and is_open(m)


## (gd5, A22 build 690: the owner typed "quiet" into "Name this change", thinking it picked
## the action) a tap on the WHEN pill only focuses the chat's entry: no bubble, no card.
## The next line typed while the card is open is the name (typed()).
static func name_start(m: Object) -> Dictionary:
	var c: Dictionary = card(m)
	if c.is_empty():
		return {}
	m.set_meta("rule_naming", true)
	return {"focus_field": true}


## (gd5) A line the person typed while the card is open: an action word while the tries
## are in (quiet rhythm shot song cast hi, or "go quiet") picks THEN; else, while naming,
## the WHEN name. true when the card took it (it is not sent to Hexy).
static func typed(m: Object, text: String, now_ms: int) -> bool:
	var c: Dictionary = card(m)
	if c.is_empty():
		return false
	var word: String = text.strip_edges().to_lower().trim_prefix("go ").trim_prefix("start ").trim_prefix("play ").trim_prefix("say ")
	if word == "sing":
		word = Spine.DOOR_SONG
	var d: Dictionary = draft_of(m, String(c.input))
	var full: bool = not d.is_empty() and String(d.get("state", "")) == "finished" and bool(d.get("explicit", false))
	if ACTIONS.has(word) and (full or not naming(m)):
		m.set_meta("rule_naming", false)
		c["then"] = word
		m.set_meta("sense_card", c)
		step(m, now_ms)
		return true
	if naming(m):
		name_done(m, text)
		step(m, now_ms)
		return true
	return false


static func name_done(m: Object, text: String) -> void:
	var c: Dictionary = card(m)
	m.set_meta("rule_naming", false)
	if c.is_empty():
		return
	if text.strip_edges() != "":
		c["when"] = text.strip_edges()
		m.set_meta("rule_failed_name", "")
	m.set_meta("sense_card", c)
	m.card_field = ""


## (gd5) The rules list's next rows (the card shows the ones that fit).
static func next_page(m: Object) -> void:
	var c: Dictionary = card(m)
	if c.is_empty():
		return
	c["page"] = int(c.get("page", 0)) + 1
	m.set_meta("sense_card", c)


## (gd5) THEN: the action picked (a second tap on it unpicks it).
static func pick_then(m: Object, key: String, now_ms: int = 0) -> void:
	var c: Dictionary = card(m)
	if c.is_empty() or not Trigger.ORDER.has(key):
		return
	c["then"] = key  # (build 761) a tap picks; there is no unpicked THEN
	m.set_meta("sense_card", c)
	if SOCIAL_INPUTS.has(String(c.get("input", ""))) and String(c.then) != "":
		# (gd6, build 736) the THEN tapped with a WHO picked: saved at once ("<who> → <act> · L1")
		# (build 744) no WHO picked: any Hexy near
		social_tap(m, {"do": "social_save"}, now_ms)
		return
	# (gd5) an action that needs another phone, picked with none near: said once, on the tap
	if String(c.then) != "" and Trigger.NEEDS_PEER.has(key) and not Trigger.peer_near(m):
		m.say("%s needs a Hexy near: no Hexy near now" % key, now_ms)


static func learns(input: String) -> bool:
	return (LEARNS.has(input) or HELD.has(input)) and not SOCIAL_INPUTS.has(input)


# --- (gd6, owner GO 2026-10-29) the social skill builder: WHO + WHERE / WHEN + hand -> THEN ------
## The cells that build a social skill (a pick or a "save now", no tries): peer = WHO,
## loc = WHERE (here, a 50 m circle), clock = WHEN (this minute +/-15).
const SOCIAL_INPUTS: PackedStringArray = ["peer", "loc", "clock"]


## The draft {who, where, when, hand, then} on the model ({} for none).
static func social_draft(m: Object) -> Dictionary:
	var d: Variant = m.get_meta("social_draft", {})
	return d if d is Dictionary else {}


static func _put_draft(m: Object, d: Dictionary) -> void:
	m.set_meta("social_draft", d)


## (build 744) No WHO picked: any Hexy near.
const ANY_WHO: Dictionary = {"kind": "any", "ids": [], "names": []}
const ANY_WHO_WORDS: String = "any Hexy"


## A WHO as words: the names, "any Hexy"; with a place, "here" ("here" alone for any Hexy
## here: whoever is near at this place), with a time "now".
static func who_words(who: Variant, where: bool = false, when: bool = false) -> String:
	var w: String = ""
	if who is Dictionary and not (who as Dictionary).is_empty():
		w = "any Hexy" if String((who as Dictionary).get("kind", "")) == "any" else ", ".join((who as Dictionary).get("names", []))
	var at: PackedStringArray = PackedStringArray()
	if where:
		at.append("here")
	if when:
		at.append("now")
	if not at.is_empty():
		return (" ".join(at) if w == "any Hexy" or w == "" else w + " " + " ".join(at))
	return w


## What the draft holds, as a reading: "who: Ana · here 50 m · 09:30 · then song".
static func social_reading(m: Object) -> String:
	var d: Dictionary = social_draft(m)
	var parts: PackedStringArray = PackedStringArray()
	var who: Dictionary = d.get("who", {}) if d.get("who") is Dictionary else {}
	if who.is_empty():
		parts.append("who: pick a Hexy near" if Trigger.peer_near(m) else "who: no Hexy near")
	else:
		parts.append("who: " + (", ".join(who.get("names", [])) if String(who.kind) != "any" else "any Hexy"))
	if bool(d.get("where", false)):
		parts.append("here 50 m")
	if bool(d.get("when", false)):
		var lt: Dictionary = Clock.the().local_time()
		parts.append("%02d:%02d ±15" % [int(lt.hour), int(lt.minute)])
	if String(d.get("hand", "")) != "":
		parts.append("with " + String(d.hand))
	parts.append("then " + then_of(m, String(card(m).get("input", ""))))
	return " · ".join(parts)


## (build 748) The social card's rows: {label ("WHEN" | "WHERE" | ""), reading ("10:04 ±15
## min", "here · 50 m", "" on the peer card), chips (WHO)}.
static func social_view(m: Object, input: String) -> Dictionary:
	var out: Dictionary = {"label": "", "reading": "", "chips": card_chips(m)}
	if input == "clock":
		var lt: Dictionary = Clock.the().local_time()
		out.label = "WHEN"
		out.reading = "%02d:%02d ±15 min" % [int(lt.hour), int(lt.minute)]
	elif input == "loc":
		out.label = "WHERE"
		# a save with no fix yet says "no location yet"; (build 750) without the precise grant the
		# circle is the fix's own accuracy, said in one plain line
		var pp: Dictionary = m.get_meta("place_precise", {}) if m.get_meta("place_precise", {}) is Dictionary else {}
		var acc: Variant = pp.get("acc_m")
		var r: int = int(maxf(50.0, float(acc) if (acc is int or acc is float) else 0.0))
		out.reading = "here · %d m" % r if bool(pp.get("precise", true)) else "here · %d m · precise place not allowed" % r
	return out


## The card's chips: [{label, action, lit}] (the WHO picked, the place or the time set, lit).
static func card_chips(m: Object) -> Array:
	var d: Dictionary = social_draft(m)
	var who: Dictionary = d.get("who", {}) if d.get("who") is Dictionary else {}
	var out: Array = []
	for ch: Dictionary in social_chips(m):
		var a: Dictionary = (ch.taps as Array)[0]
		var lit: bool = false
		match String(a.get("do", "")):
			"social_who":
				lit = not who.is_empty() and String(who.get("kind", "")) == String(a.get("kind", "")) and (who.get("ids", []) as Array) == (a.get("ids", []) as Array)
			"social_hand":
				lit = String(d.get("hand", "")) != ""
			"social_where":
				lit = true  # (build 746) the loc card's place is always its condition
			"social_when":
				lit = true
		if String(a.get("do", "")) in ["social_save", "social_where", "social_when"]:
			continue  # (build 736 / 748) a WHO and a THEN save by themselves; the place and the time are the card's own
		out.append({"label": String(ch.label), "action": a, "lit": lit})
	return out


## The chips of the builder: who (each Hexy near, the group, any), here, now, the newest
## hand skill.
static func social_chips(m: Object) -> Array:
	var c: Dictionary = card(m)
	var input: String = String(c.get("input", ""))
	var d: Dictionary = social_draft(m)
	var chips: Array = []
	# (gd6, build 744: the loc card had no WHO, "save here" + shot saved nothing) every social
	# card carries the WHO chips; none picked: any Hexy near
	if SOCIAL_INPUTS.has(input):
		var ids: Array = []
		var names: Array = []
		for p in m._list("peers"):
			if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
				ids.append(String(p.get("id", "")))
				names.append(String(p.get("name", String(p.get("id", "")).left(8))))
		for i in ids.size():
			chips.append({"label": String(names[i]), "taps": [{"do": "social_who", "kind": "peer", "ids": [ids[i]], "names": [names[i]]}]})
		if ids.size() >= 2:
			chips.append({"label": "group of %d" % ids.size(), "taps": [{"do": "social_who", "kind": "group", "ids": ids, "names": names}]})
		chips.append({"label": "any Hexy", "taps": [{"do": "social_who", "kind": "any", "ids": [], "names": []}]})
		var hand: String = ""
		for r in (m._list("skills") if input == "peer" else []):
			if r is Dictionary and String((r as Dictionary).get("kind", "gesture")) == "gesture" and LEARNS.has(input_of(r)) or (r is Dictionary and ["light", "near", "tilt"].has(input_of(r))):
				hand = String((r as Dictionary).get("name", ""))
		if hand != "":
			chips.append({"label": ("without " if String(d.get("hand", "")) == hand else "with ") + hand, "taps": [{"do": "social_hand", "name": hand}]})
	if input == "loc":
		chips.append({"label": "save here", "taps": [{"do": "social_where"}]})
	elif input == "clock":
		chips.append({"label": "save now", "taps": [{"do": "social_when"}]})
	if not (d.get("who", {}) as Dictionary).is_empty() and Trigger.ORDER.has(String(c.get("then", ""))):
		chips.append({"label": "save", "taps": [{"do": "social_save"}]})
	return chips


## A builder tap: {do: social_who | social_hand | social_where | social_when | social_save}.
static func social_tap(m: Object, a: Dictionary, now_ms: int) -> Dictionary:
	var d: Dictionary = social_draft(m)
	match String(a.get("do", "")):
		"social_who":
			d["who"] = {"kind": String(a.get("kind", "")), "ids": (a.get("ids", []) as Array).duplicate(), "names": (a.get("names", []) as Array).duplicate()}
			_put_draft(m, d)
			# (build 736) a WHO and a THEN picked: saved at once
			if Trigger.ORDER.has(then_of(m, String(card(m).get("input", "")))):
				return social_tap(m, {"do": "social_save"}, now_ms)
			return {}
		"social_hand":
			d["hand"] = "" if String(d.get("hand", "")) == String(a.get("name", "")) else String(a.get("name", ""))
		"social_where":
			d["where"] = not bool(d.get("where", false))
		"social_when":
			d["when"] = not bool(d.get("when", false))
		"social_save":
			var then: String = then_of(m, String(card(m).get("input", "")))
			if (d.get("who", {}) as Dictionary).is_empty():
				d["who"] = ANY_WHO.duplicate(true)
			# (gd6, build 746: the clock card saved when=-, the loc card a copy with no place) the
			# card's own sense is its condition: the loc card saves here, the clock card now
			var input: String = String(card(m).get("input", ""))
			if input == "loc":
				d["where"] = true
			elif input == "clock":
				d["when"] = true
			# one skill per open card: a second WHO or THEN updates the one it saved
			var args: Dictionary = {"who": d.get("who", {}), "then": then, "where": bool(d.get("where", false)),
				"when": bool(d.get("when", false)), "hand": String(d.get("hand", ""))}
			if String(card(m).get("social_name", "")) != "":
				args["name"] = String(card(m).social_name)
			var r: Dictionary = m.act(Spine.ACT_SOCIAL_SAVE, args)
			if bool(r.get("ok", false)):
				var who_s: String = who_words(d.get("who", {}), bool(d.get("where", false)), bool(d.get("when", false)))
				# the draft stays (the card's WHO, place, time) so a next tap updates this skill
				var c: Dictionary = card(m)
				c["social_name"] = String(r.get("name", ""))  # (build 750) renamed with its THEN
				m.set_meta("sense_card", c)
				_put_draft(m, d)
				m.set_meta("social_saved", "%s → %s · L%d" % [who_s, then, int(r.get("level", 1))])
				m.say("%s → %s · L%d" % [who_s, then, int(r.get("level", 1))], now_ms, false, false, true)
			else:
				# (build 744: a refused save said nothing) the why, short, as a reading
				print("hexy proof: skill_save_fail why=%s" % String(r.get("reason", "")))
				m.say(String(r.get("reason", "not saved")), now_ms)
			return r
	_put_draft(m, d)
	return {}


## The reader of `input`'s cell now ({} none): the tick's readers (actions.gd readers_view).
static func reader(m: Object, input: String) -> Dictionary:
	var r: Variant = m._dict("readers").get(String(READER.get(input, "")))
	return r if r is Dictionary else {}


## (gd4) Whether `input`'s cell can catch now: motion and mic by their grant (gd2); a
## held cell by its reader present and reading (place: a coarse fix now; peer: the
## mesh on; body: the camera on in Live).
static func can_record_input(m: Object, input: String) -> bool:
	if LEARNS.has(input):
		return _can_record(m, String(LEARNS[input]))
	if not HELD.has(input):
		return false
	var r: Dictionary = reader(m, input)
	return bool(r.get("ok", false)) and bool(r.get("live", false))


## Why a held cell cannot catch now ("" = it can).
static func held_why(m: Object, input: String) -> String:
	var r: Dictionary = reader(m, input)
	if r.is_empty():
		return "no reader for %s yet" % input
	if not bool(r.get("ok", false)):
		return String(r.get("why", ""))
	if not bool(r.get("live", false)):
		match input:
			"loc": return "no coarse fix now (allow place, then wait for a fix)"
			"peer": return "Hexys near are read once the mesh is on (Allow all)"
			"body": return "your pose is read while the camera is on in Live"
		return "no %s reading yet" % input
	return ""


## learn.gd can_record, without loading learn.gd.
static func _can_record(m: Object, sense: String) -> bool:
	if sense not in [Spine.SENSE_BODY, Spine.SENSE_SOUND] or m.rec_off.has(sense):
		return false
	if m._dict("permissions").get(sense) in ["denied", "no reader"]:
		return false
	return m._dict("grants").get(sense) == true


# --- the live traces -----------------------------------------------------------------------------

## One sample per input per tick into the model's sense_traces: the level 0..1, 0
## for an input that only says it reports, null for no reading (a gap in the line).
static func note_tick(m: Object) -> void:
	# (gd4) each time Learn comes up, every reader says what it reads (the boot lines
	# again, now with a reading): "hexy proof: reader <sense> ok=<bool> unit=<u> why=<..>"
	var was: int = int(m.get_meta("sense_face_was", 0))
	if int(m.state) == 4 and was != 4:
		for n in m._dict("readers"):
			var rd: Variant = m._dict("readers")[n]
			if rd is Dictionary and String((rd as Dictionary).get("line", "")) != "":
				ProofScript.raw(String(rd.line))
	m.set_meta("sense_face_was", int(m.state))
	var traces: Dictionary = m.sense_traces
	for name in learn_names():
		var c: Dictionary = _learn_reading(m, String(name))
		var v: Variant = c.get("level")
		if v == null and String(c.get("state", "")) == "on":
			v = 0.0
		var row: Array = traces.get(name, [])
		row.append(v)
		if row.size() > TRACE_N:
			row = row.slice(row.size() - TRACE_N)
		traces[name] = row


static func trace(m: Object, input: String, n: int = TRACE_N) -> Array:
	var row: Array = (m.sense_traces as Dictionary).get(input, [])
	return row.slice(maxi(0, row.size() - n))


# --- readings -------------------------------------------------------------------------------------

## live / off / no sensor / allow, for one input.
static func status(m: Object, input: String) -> String:
	var c: Dictionary = Comb.input_cell(m, input)
	if String(c.get("state", "")) == "none":
		return STATUS_NONE
	if HELD.has(input):
		var r: Dictionary = reader(m, input)
		if not r.is_empty():
			return STATUS_NONE if not bool(r.get("ok", false)) else (STATUS_LIVE if bool(r.get("live", false)) else STATUS_OFF)
	var sense: String = String(Comb.INPUT_SENSE.get(input, ""))
	if sense in [Spine.SENSE_BODY, Spine.SENSE_SOUND, Spine.SENSE_SIGHT] and (m._dict("grants").get(sense) != true or m._dict("permissions").get(sense) == "denied"):
		return STATUS_ALLOW
	return STATUS_LIVE if String(c.get("state", "")) == "on" else STATUS_OFF


## The value now in its unit ("" without a reading in a unit).
static func value_text(m: Object, input: String) -> String:
	var t: Dictionary = m.tick
	var now: Dictionary = m._dict("sense_now")
	# (gd4) the readers' own value in its unit (the light cell with its partner)
	var rd: Dictionary = reader(m, input)
	if input == "light" and String(rd.get("text", "")) != "":
		return String(rd.text)  # (gd5) near is the header's second reading (value2)
	if input in ["tilt", "baro", "loc", "peer", "body", "clock"] and String(rd.get("text", "")) != "":
		return String(rd.text)
	match input:
		"motion":
			if now.get("accel_ms2") is float:
				var st: Variant = m._dict("readers").get("steps")
				var stt: String = String((st as Dictionary).get("text", "")) if st is Dictionary else ""
				return ("%.1f m/s²" % float(now["accel_ms2"])) + (" · " + stt if stt != "" else "")
		"mic":
			if now.get("sound") is float:
				return "%d %%" % roundi(float(now["sound"]) * 100.0)
		"light":
			if t.get("lux") is float or t.get("lux") is int:
				return "%d lx" % roundi(float(t["lux"]))
		"tilt":
			var g: Variant = t.get("gravity")
			if g is Vector3 and (g as Vector3).length() > 0.0:
				return "%d°" % roundi(rad_to_deg((g as Vector3).angle_to(Vector3(0.0, -1.0, 0.0))))
	var c: Dictionary = Comb.input_cell(m, input)
	if c.get("level") != null:
		return "%d %%" % roundi(float(c["level"]) * 100.0)
	return ""


## The input a skill row shows on: its own (a skill caught on a cell), else its first sense's cell.
static func input_of(row: Dictionary) -> String:
	if String(row.get("input", "")) != "":
		# (gd6) saved tilt skills live on the one motion sense now
		return "motion" if String(row["input"]) == "tilt" else String(row["input"])
	for s in row.get("senses", []):
		var i: String = String(SENSE_INPUT.get(String(s).to_lower(), ""))
		if i != "":
			return i
	return ""


## The peer's said name for a skill's origin ("" = mine).
static func from_name(m: Object, from_id: String) -> String:
	if from_id == "":
		return ""
	for p in m._list("peers"):
		if p is Dictionary and String(p.get("id", "")) == from_id and String(p.get("name", "")) != "":
			return String(p["name"])
	return from_id.substr(0, 8)


## The saved skills of `input`: [{name, from, examples, done, well, available, why,
## then, seen, confirmed, score, watch}] (gd3: well = the last score x 5, rounded;
## watch = why Hexy cannot watch for it, "" when it can).
static func skills_of(m: Object, input: String) -> Array:
	var done: Dictionary = {}
	for d in m._list("teach_dots"):
		if d is Dictionary:
			done[String(d.get("name", ""))] = int(d.get("done", 0))
	var out: Array = []
	for r in m._list("skills"):
		if not (r is Dictionary) or input_of(r) != input:
			continue
		var name: String = String(r.get("name", ""))
		var n: int = int(done.get(name, 0))
		var score: Variant = r.get("score") if (r.get("score") is float or r.get("score") is int) else null
		out.append({"name": name, "from": from_name(m, String(r.get("from_id", ""))), "examples": int(r.get("examples", 0)),
			"done": n, "well": roundi(clampf(float(score), 0.0, 1.0) * float(WELL_SEGMENTS)) if score != null else 0,
			"available": r.get("available", true) != false, "why": String(r.get("why", "")) if r.get("why") != null else "",
			"then": String(r.get("then", "")), "then_words": String(Trigger.ASK_WORDS.get(String(r.get("then", "")), "")), "seen": int(r.get("seen", 0)), "confirmed": int(r.get("confirmed", 0)),
			"score": score, "watch": String(r.get("watch", "")) if r.get("watch") != null else "",
			"kind": String(r.get("kind", "gesture")), "held": r.get("held") == true, "on": r.get("on", true) != false, "senses": (r.get("senses", []) as Array).duplicate(),
			# (gd6 B) the daily coach: "day k/3" or "habit" (actions.gd _coach_row)
			"coach": coach_words(r), "habit": coach_habit(r),
			"coach_today": r.get("coach") is Dictionary and bool((r.get("coach") as Dictionary).get("today", false))})
	return out


## (gd6 B) A skill row's coach line: "day k/3" or "habit" ("" when the row has none).
static func coach_words(r: Dictionary) -> String:
	var c: Variant = r.get("coach")
	return String((c as Dictionary).get("words", "")) if c is Dictionary else ""


static func coach_habit(r: Dictionary) -> bool:
	var c: Variant = r.get("coach")
	return c is Dictionary and bool((c as Dictionary).get("habit", false))


## The draft caught on `input` now ({} none): the learn state of an auto draft of this input.
static func draft_of(m: Object, input: String) -> Dictionary:
	var t: Dictionary = m._dict("learn")
	if bool(t.get("auto", false)) and String(t.get("input", "")) == input:
		return t
	return {}


## THE CELL'S SUMMARY: {skills, slots [SLOTS x {kind known|caught|free, level 0..1}],
## reader, trace, skill_match}. A known skill's level is how well known (0.35 .. 1 by
## its last score); the slot after them, while this input catches, is the share
## caught. (gd3, gd2 check D5) skill_match: the best last score of this input's skills
## (the fly's, when Hexy saw one), null without one: the cell's match gauge.
static func cell(m: Object, input: String) -> Dictionary:
	var rows: Array = skills_of(m, input)
	var slots: Array = []
	for k in range(SLOTS):
		if k < rows.size():
			slots.append({"kind": "known", "level": 0.35 + 0.65 * float(int(rows[k].well)) / float(WELL_SEGMENTS), "habit": bool(rows[k].habit)})
		else:
			slots.append({"kind": "free", "level": 0.0})
	var d: Dictionary = draft_of(m, input)
	if not d.is_empty() and rows.size() < SLOTS:
		var needed: int = maxi(1, int(d.get("needed", 3)))
		slots[rows.size()] = {"kind": "caught", "level": clampf(float((d.get("examples", []) as Array).size()) / float(needed), 0.0, 1.0)}
	var c: Dictionary = Comb.input_cell(m, input)
	var best: Variant = null
	for r in rows:
		if r.score != null and (best == null or float(r.score) > float(best)):
			best = float(r.score)
	return {"skills": rows.size(), "slots": slots, "reader": String(c.get("state", "")) != "none", "trace": trace(m, input, 16),
		"skill_match": best}


## Each input cell of a honeycomb dressed with its summary (03 and 04's views).
static func dress(m: Object, comb: Dictionary) -> void:
	for c: Dictionary in comb.get("inputs", []):
		var s: Dictionary = cell(m, String(c.get("name", "")))
		c["slots"] = s.slots
		c["skills"] = s.skills
		c["reader"] = s.reader
		c["trace"] = s.trace
		c["skill_match"] = s.skill_match
	var open: Dictionary = card(m)
	comb["card"] = String(open.get("input", ""))




# --- (gd5) the Learn comb: the senses only, each its number ---------------------------------
## owner on build 687: "very difficult to grasp what it needs to do". On 04 the comb holds
## only what Hexy reads: ring 1 the six read most (near its own cell, beside light),
## ring 2 the others (the doors, which are not senses, are not on 04). Each cell: its
## live number in its unit, its trace, its six edges six rule slots (lit = a rule on).
const LEARN_RING1: PackedStringArray = ["motion", "light", "near", "mic", "tilt", "steps"]
## Ring 2's twelve places hold eight senses (null = an empty place): a half turn maps
## the filled places onto the filled places.
const LEARN_RING2: Array = ["baro", "loc", null, "body", "peer", null, "clock", "camera", null, "sight", "words", null]
## The cell a skill's sense stands on (the rule arrows).
const SENSE_CELL: Dictionary = {"body": "motion", "sound": "mic", "light": "light", "near": "near", "tilt": "tilt", "baro": "baro",
	"steps": "steps", "loc": "loc", "pose": "body", "peer": "peer"}
## The cells whose reader is not a comb input of the other faces.
const OWN_READER: Dictionary = {"near": "near", "steps": "steps"}


## Every sense cell of the Learn comb.
static func learn_names() -> Array:
	var out: Array = []  # a fresh array: Array(<const>) is folded into one shared constant
	out.append_array(LEARN_RING1)
	for n in LEARN_RING2:
		if n != null:
			out.append(String(n))
	return out


## One cell's reading: {name, state on|off|none, level}.
static func _learn_reading(m: Object, name: String) -> Dictionary:
	var rn: String = String(OWN_READER.get(name, READER.get(name, "") if HELD.has(name) else ""))
	var r: Variant = m._dict("readers").get(rn) if rn != "" else null
	if not OWN_READER.has(name) and not (r is Dictionary):
		return Comb.input_cell(m, name)  # the cells the readers do not stand for (motion, mic, camera ...)
	if not (r is Dictionary) or not bool((r as Dictionary).get("ok", false)):
		return {"name": name, "state": "none", "level": null}
	var lv: Variant = (r as Dictionary).get("level")
	return {"name": name, "state": "on" if bool((r as Dictionary).get("live", false)) else "off", "level": clampf(float(lv), 0.0, 1.0) if lv != null else null}


## A cell's number in its unit ("" without one): the reader's short reading, the
## motion's acceleration, the sound's level.
static func cell_value(m: Object, name: String) -> String:
	var now: Dictionary = m._dict("sense_now")
	match name:
		"motion":
			return ("%.1f m/s²" % float(now["accel_ms2"])) if now.get("accel_ms2") is float else ""
		"mic":
			return ("%d %%" % roundi(float(now["sound"]) * 100.0)) if now.get("sound") is float else ""
	var rn: String = String(OWN_READER.get(name, READER.get(name, "")))
	var r: Variant = m._dict("readers").get(rn) if rn != "" else null
	if r is Dictionary:
		return String((r as Dictionary).get("short", (r as Dictionary).get("text", "")))
	return ""


## The rules of a cell: the skills of its card that read its sense.
static func _cell_rules(m: Object, name: String) -> Array:
	var card_input: String = String(CARD_OF.get(name, name))
	var out: Array = []
	for r in skills_of(m, card_input):
		var raw: Dictionary = _skill_raw(m, String(r.name))
		var cells: Array = rule_cells(raw)
		if name == card_input or cells.has(name):
			out.append(r)
	return out


static func _skill_raw(m: Object, name: String) -> Dictionary:
	for r in m._list("skills"):
		if r is Dictionary and String(r.get("name", "")) == name:
			return r
	return {}


## The cells a skill reads (its senses' cells; its own input when none maps).
static func rule_cells(rec: Dictionary) -> Array:
	var out: Array = []
	for s in rec.get("senses", []):
		var c: String = String(SENSE_CELL.get(String(s), ""))
		if c != "" and not out.has(c):
			out.append(c)
	if out.is_empty() and input_of(rec) != "":
		out.append(input_of(rec))
	return out


## Whether a skill row is a rule on: bound to an action and switched on.
static func rule_on(r: Dictionary) -> bool:
	return Trigger.ORDER.has(String(r.get("then", ""))) and r.get("on", true) != false


static func learn_cell(m: Object, name: String) -> Dictionary:
	var c: Dictionary = _learn_reading(m, name)
	var rows: Array = _cell_rules(m, name)
	var slots: Array = []
	var active: bool = false
	for k in range(SLOTS):
		if k < rows.size():
			var on: bool = rule_on(rows[k])
			active = active or on
			# (gd6 B) a rule that became a habit: its edge solid and brighter
			slots.append({"kind": "known", "level": 1.0 if on else 0.3, "on": on, "habit": bool(rows[k].get("habit", false))})
		else:
			slots.append({"kind": "free", "level": 0.0})
	# (gd6, owner GO 2026-10-29) the social skills on the cells they read (peer: WHO, loc:
	# WHERE, clock: WHEN), each edge its level: dim L1, half L2, full L3
	var used: int = mini(rows.size(), SLOTS)
	for sr in m._list("social"):
		if used >= SLOTS:
			break
		if sr is Dictionary and ((sr as Dictionary).get("cells", []) as Array).has(name):
			slots[used] = {"kind": "known", "level": float((sr as Dictionary).get("edge", 0.34)), "on": true, "habit": int((sr as Dictionary).get("level", 1)) >= 3}
			active = true
			used += 1
	var d: Dictionary = draft_of(m, String(CARD_OF.get(name, name)))
	if not d.is_empty() and used < SLOTS and (name == String(CARD_OF.get(name, name)) or (d.get("senses", []) as Array).has(name)):
		var ok_n: int = (d.get("tries", []) as Array).filter(func(t): return t is Dictionary and bool(t.get("ok", false))).size()
		slots[used] = {"kind": "caught", "level": clampf(float(ok_n) / float(maxi(1, int(d.get("needed", 3)))), 0.0, 1.0)}
	var st: String = String(c.get("state", "off"))
	return {"name": name, "state": st, "level": c.get("level"), "value": cell_value(m, name) if st == "on" else "",
		"trace": trace(m, name, 16), "slots": slots, "skills": rows.size(), "reader": st != "none", "active": active,
		"card": String(CARD_OF.get(name, name)), "chosen": false}


## THE LEARN COMB: {ring1 [6 cells], ring2 [12: a cell or {}], rules [[cell names] per rule on], card}.
static func learn_comb(m: Object) -> Dictionary:
	var r1: Array = []
	for n in LEARN_RING1:
		r1.append(learn_cell(m, n))
	var r2: Array = []
	for n in LEARN_RING2:
		r2.append(learn_cell(m, String(n)) if n != null else {})
	var rules: Array = []
	for r in m._list("skills"):
		if r is Dictionary and rule_on(r) and String(r.get("watch", "")) == "":
			rules.append(rule_cells(r))
	return {"ring1": r1, "ring2": r2, "rules": rules, "card": String(card(m).get("input", ""))}


# --- the card ----------------------------------------------------------------------------------

## (gd5) THE ACTIONS a rule can do, in the card's order (trigger.gd ORDER, quiet first).
## (gd6, owner GO 2026-10-29) shared acts only (trigger.gd ORDER).
const ACTIONS: Array[String] = [Spine.DOOR_RHYTHM, Spine.DOOR_SHOT, Spine.DOOR_SONG, Trigger.HI, Spine.DOOR_PAY]
## A unit as the card writes it (practice.gd SHOWN_UNIT is ASCII for the proof lines).
const UNIT_WORDS: Dictionary = {"m/s2": "m/s²", "pct": "%", "deg": "°", "lx": "lx", "hPa": "hPa", "steps/min": "steps/min",
	"upright": "upright", "peers": "peers", "near": ""}


## The card's view ({} when none is open on the face shown): one WHEN -> THEN rule
## builder (gd5). {face, input, title, status, value, trace, when, tries_needed, dots,
## show {phase, text, armed_s}, tries [{n, ok, words, why}], actions [{key, label,
## picked}], then, rule {when, then_words, ready}, rules [{name, then_words, on, can,
## why, kind, seen, confirmed, from}], skills (the rows, Teach's guide), pick, teach
## ("" or "day k/3").
static func view(m: Object) -> Dictionary:
	var c: Dictionary = card(m)
	if c.is_empty() or int(c.get("face", 0)) != int(m.state):
		return {}
	var input: String = String(c.get("input", ""))
	var rows: Array = skills_of(m, input)
	var pick: int = clampi(int(c.get("pick", 0)), 0, maxi(0, rows.size() - 1))
	var st: String = status(m, input)
	var d: Dictionary = draft_of(m, input)
	var tries: Array = []
	var ok_n: int = 0
	for tr in d.get("tries", []):
		if tr is Dictionary:
			var t: Dictionary = tr
			if bool(t.get("ok", false)):
				ok_n += 1
			tries.append({"n": int(t.get("n", 0)), "ok": bool(t.get("ok", false)), "why": "no change seen" if String(t.get("why", "")) == "no_change" else String(t.get("why", "")),
				"why_long": String(WHY_WORDS.get(String(t.get("why", "")), String(t.get("why", "")))),
				"words": try_words(t)})
	if ok_n == 0 and not d.is_empty() and d.get("tries") == null:
		ok_n = (d.get("examples", []) as Array).size()  # a draft caught the old way: its examples
	var needed: int = int(d.get("needed", 3)) if not d.is_empty() else 3
	var dots: Array = []
	for k in range(needed):
		dots.append(k < ok_n)
	if SOCIAL_INPUTS.has(input):
		dots = []  # (build 736) who, where and when are picked, never tried
	var then_raw: String = String(c.get("then", ""))
	var then: String = then_of(m, input)
	var actions: Array = []
	for a in ACTIONS:
		actions.append({"key": a, "label": a, "picked": a == then})
	var name: String = when_name(m, input)
	var rules: Array = []
	for r in rows:
		var shared: bool = String(r.then) == "" or Trigger.ORDER.has(String(r.then))
		var no_who: bool = String(r.then) != "" and shared
		rules.append({"name": String(r.name), "label": shown_name(input, String(r.name)), "then": String(r.then), "then_words": String(r.then_words), "on": bool(r.get("on", true)) and String(r.then) != "" and shared,
			"can": String(r.watch) == "" and shared, "why": String(r.watch) if String(r.watch) != "" else (Trigger.NEEDS_SHARED if not shared else (Trigger.NEEDS_WHO if no_who else "")), "kind": String(r.kind), "held": bool(r.held),
			"seen": int(r.seen), "confirmed": int(r.confirmed), "from": String(r.from), "coach": String(r.coach), "habit": bool(r.habit)})
	# the rules on first (the ones that do something now), then the others
	rules = rules.filter(func(r): return bool(r.on)) + rules.filter(func(r): return not bool(r.on))
	# (gd6 B) Teach coaches each rule into a habit: one line under each rule, "day k/3" or
	# "habit" (the rule's own streak); the old single streak (line 1's habit) is gone
	var streak: String = "coach" if int(m.state) == 3 else ""
	# (build 763: near tapped, the card said LIGHT) titled after the cell tapped, its reading
	# first; the card's own sense's reading second
	var cell: String = String(c.get("cell", input))
	var v_main: String = value_text(m, input)
	var v_two: String = ("near " + cell_value(m, "near")) if input == "light" and cell_value(m, "near") != "" else ""
	if cell != input and cell_value(m, cell) != "":
		v_main = cell_value(m, cell)
		v_two = value_text(m, input)
	if input == "light" and m.tick.get("near_silent") == true:
		v_two = "cover is read from light here"
	return {"face": int(c.get("face", 0)), "input": input, "cell": cell, "title": cell.to_upper(), "status": st,
		# (gd6, build 759) near silent on this phone: one plain line, the light is the cover
		"value": v_main, "value2": v_two,
		"trace": trace(m, input), "focus": String(c.get("section", "new")),
		"when": shown_name(input, name), "naming": naming(m), "needed": needed, "dots": dots, "accepted": ok_n,
		"show": show_view(m, input, st, d, ok_n, needed), "tries": tries,
		"actions": actions, "then": then,
		"rule": _rule_view(m, input, name, then, ok_n, needed, then_raw, tries),
		"rows": card_rows(input), "line": card_line(m, input),
		# (build 763, the owner's layout) the numbered steps, their words, the saved skills
		"steps": steps_of(input), "condition": condition_of(input) if not SOCIAL_INPUTS.has(input) else social_when_words(m, input, true),
		"who": social_who_words(m, input) if SOCIAL_INPUTS.has(input) else "", "does": String(THEN_WORDS.get(then, then)),
		"saved": saved_of(rows, input),
		"rules": rules, "page": int(c.get("page", 0)), "skills": rows,
		"social": social_view(m, input) if SOCIAL_INPUTS.has(input) else null,
		# (gd5) the next step after the tries: THEN, marked on the card
		"then_next": false, "pick": pick, "slots": SLOTS, "near": _near(m), "teach": streak,
		"saved_why": String(m.learn_why) if not d.is_empty() and String(d.get("state", "")) == "finished" else "",
		# (build 152) on Learn the card opens as a full-face view with a back hex top-left
		"full": bool(c.get("full", false))}


static func _rule_view(m: Object, input: String, name: String, then: String, ok_n: int, needed: int, then_raw: String = "", tries: Array = []) -> Dictionary:
	var r: Dictionary = {"when": name, "then": then, "then_words": String(Trigger.ASK_WORDS.get(then, "")), "ready": ok_n >= needed and then != "",
		"saving": m.saving != "" and not (m.get_meta("rule_pending", {}) as Dictionary).is_empty()}
	# (build 761) the last try refused: its why, plainly ("no change seen, try again")
	if not tries.is_empty() and not bool((tries[tries.size() - 1] as Dictionary).get("ok", false)) and ok_n < needed:
		r["last_why"] = String((tries[tries.size() - 1] as Dictionary).get("why_long", (tries[tries.size() - 1] as Dictionary).get("why", "")))
	if SOCIAL_INPUTS.has(input):
		var dd: Dictionary = social_draft(m)
		var who: String = who_words(dd.get("who", ANY_WHO) if not (dd.get("who", {}) as Dictionary).is_empty() else ANY_WHO, bool(dd.get("where", false)), bool(dd.get("when", false)))
		var saved: String = String(m.get_meta("social_saved", ""))
		if saved != "" and (String(card(m).get("social_name", "")) != "" or (dd.is_empty() and then_raw == "")):
			r["social_words"] = saved
			r["social_left"] = ""
		else:
			r["social_words"] = "%s → %s" % [who if who != "" else ANY_WHO_WORDS, then]
			r["social_left"] = "tap THEN or WHO to save"
	return r


static func _near(m: Object) -> Array:
	var out: Array = []
	for p in m._list("peers"):
		if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
			out.append(String(p.get("name", p.get("id", ""))))
	return out


## A try's numbers: "362 → 40 lx" (near: "far → near"); "" without a number.
static func try_words(t: Dictionary) -> String:
	var unit: String = String(t.get("unit", ""))
	var b: Variant = t.get("before")
	var a: Variant = t.get("after")
	if unit == "near":
		var w: Callable = func(x): return "near" if x != null and float(x) >= 0.5 else "far"
		return "%s → %s" % [w.call(b), w.call(a)] if b != null and a != null else ""
	if b == null and a == null:
		return ""
	# (gd6 fix) a gesture try: its peak and how long it lasted
	if t.get("dur_ms") != null and a != null:
		return "peak %s %s · %.1f s" % [_num(a), String(UNIT_WORDS.get(unit, unit)), float(t.dur_ms) / 1000.0]
	return "%s → %s %s" % [_num(b), _num(a), String(UNIT_WORDS.get(unit, unit))]


static func _num(v: Variant) -> String:
	if not (v is float or v is int):
		return "-"
	return ("%d" % roundi(float(v))) if absf(float(v)) >= 20.0 else ("%.1f" % float(v))


## SHOW IT: {phase, text, armed_s}.
## phase  cannot · allow · refused · ready · armed · full · saving
static func show_view(m: Object, input: String, st: String, d: Dictionary, ok_n: int, needed: int) -> Dictionary:
	var out: Dictionary = {"phase": "cannot", "text": String(CANNOT.get(input, "this sense cannot learn yet")), "armed_s": 0.0}
	if SOCIAL_INPUTS.has(input):
		# (gd6, owner GO 2026-10-29) who, where and when are picked or saved now, never tried;
		# (build 736) the chips are the card's own handles
		out.phase = "social"
		out.text = social_reading(m)
		out["chips"] = card_chips(m)
		return out
	if not learns(input):
		return out
	if HELD.has(input):
		var why: String = held_why(m, input)
		if why != "":
			out.phase = "cannot" if st == STATUS_NONE else "refused"
			out.text = why
			return out
	else:
		var sense: String = String(LEARNS.get(input, ""))
		if st == STATUS_ALLOW or not _can_record(m, sense):
			out.phase = "allow"
			out.text = "allow %s first" % ("motion" if sense == Spine.SENSE_BODY else "sound")
			if m._dict("permissions").get(sense) == "denied":
				out.text += " (Android's settings: denied)"
			return out
	var what: String = "the movement" if input == "motion" else ("the sound" if input == "mic" else String(HINT.get(input, "the change")))
	var why2: String = String(m.get_meta("sense_start_why", ""))
	if d.is_empty() and why2 != "":
		out.phase = "refused"
		out.text = why2
		return out
	if d.is_empty() and not m._dict("learn").is_empty():
		out.phase = "refused"
		out.text = "a recording is open: finish it first"
		return out
	if m.saving != "":
		out.phase = "saving"
		out.text = "saving %s" % String(m.saving)
		return out
	if ok_n >= needed:
		out.phase = "full"
		out.text = "%d tries in" % needed
		return out
	if bool(d.get("armed", false)):
		out.phase = "armed"
		out.armed_s = float(d.get("armed_s", 0.0))
		out.text = "%s now" % what
		return out
	out.phase = "ready"
	out.text = "press, then %s" % what
	return out


## TEACH: {} without habits data; else {skill, run, days, habit, step, steps, match}.
static func teach_view(m: Object, _input: String, rows: Array, pick: int) -> Dictionary:
	var lines: Variant = m._dict("habits").get("lines")
	if not (lines is Dictionary):
		return {}
	var row: Variant = (lines as Dictionary).get(1, (lines as Dictionary).get("1"))
	if not (row is Dictionary) or not (row.get("run") is int or row.get("run") is float):
		return {}
	var days: Variant = m.settings.get("k")
	var k: int = int(days) if (days is int or days is float) and int(days) >= 1 else 3
	var out: Dictionary = {"skill": String(rows[pick].name) if pick < rows.size() else "", "run": int(row.run), "days": k,
		"habit": bool(row.get("habit", false)), "step": 0, "steps": 0, "match": null}
	var p: Dictionary = m._dict("teach")
	for r in rows:
		if String(r.name) == String(p.get("skill", "")) and String(r.name) != "":
			out.skill = String(r.name)
			out.step = int(p.get("step", 0))
			out.steps = int(p.get("steps", 0))
			out.match = p.get("match")
	return out


## The proposed name of a caught skill: "<Input> <n>", the first n not taken.
static func proposed(skills: Array, input: String) -> String:
	var names: Array = skills.map(func(s): return String(s.get("name", "")).to_lower())
	var n: int = 1
	while names.has(("%s %d" % [input.capitalize(), n]).to_lower()):
		n += 1
	return "%s %d" % [input.capitalize(), n]
