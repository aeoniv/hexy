extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
## (gd6, owner-approved Learn redesign: "remove the rectangle inside dashboard; six skill slots
## only") 04 LEARN = SIX SKILL SLOTS evenly around Hexy (60 deg apart), one per sense the phone
## can teach Hexy. No menus, no card, no rectangles: each slot draws its own state
##   empty     a faint dashed hexagon and the sense's glyph
##   teaching  gold, the round k of 3 as three dots (filled = caught)
##   learned   solid, its level arc (the best score of the sense's skills)
## One click on a slot: Hexy says in ONE short sentence what it does for the person (the
## guide line in the chat) with one-tap chips: teach (arms one try of the round, for real:
## sense.gd try_now on a hidden card), practise (Teach's practice road), forget (skill_forget).
## STRICTLY ONE PIPE: the active slot (meta learn_active) is the only sense read; nothing
## runs before a tap; the centre is a red stop while one runs; leaving Learn stops it.
## Proof: learn_switch from=.. to=.. · learn_slot id=.. state=.. · learn_pipes (learn_pipes.gd).

## The six slots, clockwise from the top (body pose stays on Live).
const IDS: PackedStringArray = ["motion", "light", "mic", "tilt", "baro", "loc"]
## What each slot does for the person, one sentence.
const SAYS: Dictionary = {
	"motion": "Show me a move of the phone and I answer it.",
	"light": "Cover the top of the phone and I answer it.",
	"mic": "Make a sound and I start a rhythm.",
	"tilt": "Tilt the phone and hold it, and I answer it.",
	"baro": "Go up or down a floor and I answer it.",
	"loc": "Go somewhere and stay, and I answer there.",
}
const ROUNDS: int = 3


static func active(m: Object) -> String:
	return String(m.get_meta("learn_active", ""))


## The sensors the active slot reads ("none" when nothing runs).
static func sensors(m: Object) -> String:
	var a: String = active(m)
	if a == "":
		return "none"
	if Sense.HELD.has(a):
		return ",".join(PackedStringArray(Sense.HELD[a]))
	return String(Sense.LEARNS.get(a, a))


## One slot: {id, state empty|teaching|learned, round 0..3, caught 0..3, level 0..1, skills, ready}.
static func slot(m: Object, id: String) -> Dictionary:
	var rows: Array = Sense.skills_of(m, id)
	var d: Dictionary = Sense.draft_of(m, id)
	var caught: int = 0
	for t in d.get("tries", []) if d.get("tries") is Array else []:
		if t is Dictionary and bool((t as Dictionary).get("ok", false)):
			caught += 1
	var best: float = 0.0
	for r in rows:
		best = maxf(best, 0.35 + 0.65 * float(int(r.well)) / float(Sense.WELL_SEGMENTS))
	var st: String = "empty"
	if active(m) == id:
		st = "teaching"
	elif not rows.is_empty():
		st = "learned"
	return {"id": id, "state": st, "round": mini(ROUNDS, caught + 1) if st == "teaching" else 0, "caught": mini(ROUNDS, caught),
		"level": best if not rows.is_empty() else 0.0, "skills": rows.size(), "ready": Sense.can_record_input(m, id)}


static func slots(m: Object) -> Array:
	var out: Array = []
	for id in IDS:
		out.append(slot(m, id))
	return out


## THE RADIO SWITCH: the old pipe is stopped first (its hidden card closed, its draft dropped
## or kept by sense.gd's own rules), then the new one is marked.
static func switch_to(m: Object, to: String, now_ms: int) -> void:
	var was: String = active(m)
	if was == to:
		return
	if was != "":
		Sense.close(m, now_ms)
	m.set_meta("learn_active", to)
	m.set_meta("learn_active_n", Sense.skills_of(m, to).size() if to != "" else 0)
	ProofScript.raw("learn_switch from=%s to=%s" % [was if was != "" else "none", to if to != "" else "none"])


## Each tick / frame: off Learn nothing runs; a slot whose rounds saved a skill is done.
static func step(m: Object, now_ms: int) -> void:
	var a: String = active(m)
	if a == "":
		return
	if int(m.state) != 4:
		switch_to(m, "", now_ms)
		m.set_meta("learn_slot_open", "")
		return
	if Sense.skills_of(m, a).size() > int(m.get_meta("learn_active_n", 0)) and m.saving == "":
		switch_to(m, "", now_ms)
		ProofScript.raw("learn_slot id=%s state=learned" % a)


## One click on a slot: its sentence and chips in the chat (guide).
static func tap_slot(m: Object, id: String) -> void:
	if not IDS.has(id):
		return
	m.set_meta("learn_slot_open", id)
	ProofScript.raw("learn_slot id=%s state=%s" % [id, String(slot(m, id).state)])


static func stop(m: Object, now_ms: int) -> void:
	var a: String = active(m)
	switch_to(m, "", now_ms)
	m.say("Stopped." if a != "" else "Nothing is running.", now_ms)


## A chip: teach / practise / forget, for real.
static func run(m: Object, id: String, how: String, now_ms: int) -> Dictionary:
	if not IDS.has(id):
		return {}
	ProofScript.raw("learn_run id=%s how=%s" % [id, how])
	match how:
		"teach":
			if not Sense.can_record_input(m, id):
				m.say("%s: %s" % [id.capitalize(), Sense.held_why(m, id) if Sense.held_why(m, id) != "" else "this phone cannot read it"], now_ms)
				return {}
			switch_to(m, id, now_ms)
			var c: Dictionary = Sense.card(m)
			if c.is_empty() or String(c.get("input", "")) != id:
				Sense.open(m, id, now_ms)
				c = Sense.card(m)
			c["hidden"] = true  # the card's pipe, never its rectangle
			m.set_meta("sense_card", c)
			var r: Dictionary = Sense.try_now(m, now_ms)
			if not bool(r.get("ok", false)):
				var why: String = String(r.get("reason", "")) if String(r.get("reason", "")) != "" else String(m.get_meta("sense_start_why", ""))
				m.say("%s: %s" % [id.capitalize(), why if why != "" else "not now"], now_ms)
				switch_to(m, "", now_ms)
				return r
			ProofScript.raw("learn_slot id=%s state=teaching round=%d" % [id, int(slot(m, id).round)])
			return r
		"practise":
			var rows: Array = Sense.skills_of(m, id)
			if rows.is_empty():
				m.say("Nothing learned on %s yet: teach me first." % id, now_ms)
				return {}
			switch_to(m, "", now_ms)
			return {"practise": String(rows[0].name)}
		"forget":
			if active(m) == id:
				switch_to(m, "", now_ms)
			var n: int = 0
			for r in Sense.skills_of(m, id):
				var out: Dictionary = m.act(Spine.ACT_SKILL_FORGET, {"name": String(r.name)})
				if bool(out.get("ok", false)):
					n += 1
			m.say("Forgot %d %s skill%s." % [n, id, "" if n == 1 else "s"], now_ms)
			ProofScript.raw("learn_slot id=%s state=%s" % [id, String(slot(m, id).state)])
	return {}


## The guide while a slot is open: one sentence, the chips valid now. {} = none open.
static func guide(m: Object) -> Dictionary:
	var id: String = String(m.get_meta("learn_slot_open", ""))
	if id == "" or not IDS.has(id):
		return {}
	var s: Dictionary = slot(m, id)
	var text: String = String(SAYS[id])
	if String(s.state) == "teaching":
		text = "Round %d of %d: %s" % [int(s.round), ROUNDS, String(Sense.HINT.get(id, String(Sense.WHEN_WORDS.get(id, "show me"))))]
	var chips: Array = [{"label": "teach", "taps": [{"do": "learn_run", "id": id, "how": "teach"}]}]
	if int(s.skills) > 0:
		chips.append({"label": "practise", "taps": [{"do": "learn_run", "id": id, "how": "practise"}]})
		chips.append({"label": "forget", "taps": [{"do": "learn_run", "id": id, "how": "forget"}]})
	return {"face": "learn", "phase": "slot_" + String(s.state), "text": text, "chips": chips}
