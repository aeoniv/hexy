extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
## (gd6) 04 LEARN = SIX SKILL SLOTS around Hexy (60 deg apart), one per sense the phone can
## teach Hexy; the eight other sense cells of the old honeycomb sit on the outer ring and still
## open their cards. (build 151, owner: "impossible to teach anything, not enough information
## ... you removed functional buttons") only the inside dashboard went: a slot click opens its
## sense card again (Do it now, THEN, rules on/off, forget, practise, social), and the face
## shows THE FOCUS: the live reading (trace + value), the target, the step (ready -> now with
## its countdown -> caught / missed) and the round dots; Hexy says each step in one line, and
## the next round arms by itself (NEXT_MS) so nothing has to be guessed.
## STRICTLY ONE PIPE (meta learn_active); nothing runs before a tap; the centre / focus is a red
## stop while one runs; leaving Learn stops it.
## Proof: learn_switch · learn_slot · learn_step · learn_run · learn_pipes (learn_pipes.gd).

const IDS: PackedStringArray = ["motion", "light", "mic", "tilt", "baro", "loc"]
## The other sense cells the old honeycomb had (each still opens its card).
const EXTRA: PackedStringArray = ["near", "steps", "body", "peer", "clock", "camera", "sight", "words"]
const SAYS: Dictionary = {
	"motion": "Show me a move of the phone and I answer it.",
	"light": "Cover the top of the phone and I answer it.",
	"mic": "Make a sound and I start a rhythm.",
	"tilt": "Tilt the phone and hold it, and I answer it.",
	"baro": "Go up or down a floor and I answer it.",
	"loc": "Go somewhere and stay, and I answer there.",
}
## What the person does now, per slot.
const DO_NOW: Dictionary = {"motion": "move the phone", "light": "cover the top of the phone", "mic": "clap or make the sound",
	"tilt": "tilt the phone and hold it", "baro": "go up or down a floor", "loc": "go somewhere and stay"}
## The sense a try is judged on and its unit (practice.gd MIN_STEP).
const JUDGED: Dictionary = {"motion": ["body", "m/s²"], "light": ["light", "lx"], "mic": ["sound", "%"], "tilt": ["tilt", "°"],
	"baro": ["baro", "hPa"], "loc": ["loc", "m"]}
const ROUNDS: int = 3
## After a try ends the next round arms by itself after this pause.
const NEXT_MS: int = 2500


static func active(m: Object) -> String:
	return String(m.get_meta("learn_active", ""))


static func sensors(m: Object) -> String:
	var a: String = active(m)
	if a == "":
		return "none"
	if Sense.HELD.has(a):
		return ",".join(PackedStringArray(Sense.HELD[a]))
	return String(Sense.LEARNS.get(a, a))


static func _tries(m: Object, id: String) -> Array:
	var d: Dictionary = Sense.draft_of(m, id)
	return d.get("tries", []) if d.get("tries") is Array else []


static func slot(m: Object, id: String) -> Dictionary:
	var rows: Array = Sense.skills_of(m, id)
	var caught: int = _tries(m, id).filter(func(t): return t is Dictionary and bool(t.get("ok", false))).size()
	var best: float = 0.0
	for r in rows:
		best = maxf(best, 0.35 + 0.65 * float(int(r.well)) / float(Sense.WELL_SEGMENTS))
	var st: String = "empty"
	if active(m) == id:
		st = "teaching"
	elif not rows.is_empty():
		st = "learned"
	return {"id": id, "state": st, "round": mini(ROUNDS, caught + 1) if st == "teaching" else 0, "caught": mini(ROUNDS, caught),
		"level": best if not rows.is_empty() else 0.0, "skills": rows.size(), "ready": Sense.can_record_input(m, id),
		"open": String(m.get_meta("learn_slot_open", "")) == id}


static func slots(m: Object) -> Array:
	var out: Array = []
	for id in IDS:
		out.append(slot(m, id))
	return out


## THE RADIO SWITCH: the old pipe's draft is stopped first, then the new one is marked.
static func switch_to(m: Object, to: String, now_ms: int, drop: bool = true) -> void:
	var was: String = active(m)
	if was == to:
		return
	m.set_meta("learn_auto_arm", false)
	if drop and was != "" and not Sense.draft_of(m, was).is_empty():
		Sense._stop_catching(m, now_ms)
	m.set_meta("learn_active", to)
	m.set_meta("learn_active_n", Sense.skills_of(m, to).size() if to != "" else 0)
	m.set_meta("learn_tries_seen", 0)
	m.set_meta("learn_next_ms", -1)
	ProofScript.raw("learn_switch from=%s to=%s" % [was if was != "" else "none", to if to != "" else "none"])


## Each tick / frame: off Learn nothing runs; a try ended -> its step, then the next round
## arms by itself; a slot whose rounds saved a skill is done.
static func step(m: Object, now_ms: int) -> void:
	var a: String = active(m)
	if a == "":
		return
	if int(m.state) != 4:
		switch_to(m, "", now_ms)
		m.set_meta("learn_slot_open", "")
		return
	if Sense.skills_of(m, a).size() > int(m.get_meta("learn_active_n", 0)) and m.saving == "":
		switch_to(m, "", now_ms, false)
		ProofScript.raw("learn_slot id=%s state=learned" % a)
		return
	var d: Dictionary = Sense.draft_of(m, a)
	if d.is_empty():
		return
	var tries: Array = _tries(m, a)
	if tries.size() > int(m.get_meta("learn_tries_seen", 0)):
		m.set_meta("learn_tries_seen", tries.size())
		var ok_n: int = tries.filter(func(t): return t is Dictionary and bool(t.get("ok", false))).size()
		ProofScript.raw("learn_step id=%s try=%d %s caught=%d" % [a, tries.size(), "caught" if bool((tries[-1] as Dictionary).get("ok", false)) else "missed", ok_n])
		if ok_n < ROUNDS and bool(m.get_meta("learn_auto_arm", false)):
			m.set_meta("learn_next_ms", now_ms + NEXT_MS)
	var next: int = int(m.get_meta("learn_next_ms", -1))
	var armed: bool = d.get("armed") == true or float(d.get("armed_s", 0.0)) > 0.0
	if next >= 0 and now_ms >= next and not armed and m.saving == "":
		m.set_meta("learn_next_ms", -1)
		var r: Dictionary = Sense.try_now(m, now_ms)
		ProofScript.raw("learn_step id=%s try=%d armed=%s" % [a, tries.size() + 1, str(bool(r.get("ok", false)))])


## One click on a slot: it opens (its card with every handle, its focus on the face, its line
## and chips in the chat). Nothing starts.
static func tap_slot(m: Object, id: String, now_ms: int = 0) -> void:
	if not IDS.has(id):
		return
	if active(m) != "" and active(m) != id:
		switch_to(m, "", now_ms)
	m.set_meta("learn_slot_open", id)
	if String(Sense.card(m).get("input", "")) != id:
		Sense.open(m, id, now_ms)
		fold(m, true)
	ProofScript.raw("learn_slot id=%s state=%s" % [id, String(slot(m, id).state)])


## The slot's card folded (the focus on the face) or open (every handle of the card).
static func fold(m: Object, folded: bool) -> void:
	var c: Dictionary = Sense.card(m)
	if c.is_empty():
		return
	c["hidden"] = folded
	m.set_meta("sense_card", c)
	ProofScript.raw("learn_card %s input=%s" % ["folded" if folded else "open", String(c.get("input", ""))])


static func stop(m: Object, now_ms: int) -> void:
	var a: String = active(m)
	switch_to(m, "", now_ms)
	m.say("Stopped." if a != "" else "Nothing is running.", now_ms)


## The card's Do it now on 04: that card's slot becomes the one pipe.
static func before_try(m: Object, now_ms: int) -> void:
	var input: String = String(Sense.card(m).get("input", ""))
	if int(m.state) == 4 and IDS.has(input):
		m.set_meta("learn_slot_open", input)
		switch_to(m, input, now_ms)


## A chip / the focus: teach (do it now) / practise / forget, for real.
static func run(m: Object, id: String, how: String, now_ms: int) -> Dictionary:
	if not IDS.has(id):
		return {}
	ProofScript.raw("learn_run id=%s how=%s" % [id, how])
	match how:
		"teach":
			if not Sense.can_record_input(m, id):
				var why: String = Sense.held_why(m, id) if Sense.HELD.has(id) else "allow it first (allow on the card)"
				m.say("%s: %s" % [id.capitalize(), why if why != "" else "this phone cannot read it"], now_ms)
				return {}
			if String(Sense.card(m).get("input", "")) != id:
				Sense.open(m, id, now_ms)
				fold(m, true)
			m.set_meta("learn_slot_open", id)
			switch_to(m, id, now_ms)
			m.set_meta("learn_auto_arm", true)
			var r: Dictionary = Sense.try_now(m, now_ms)
			if not bool(r.get("ok", false)):
				var why2: String = String(r.get("reason", "")) if String(r.get("reason", "")) != "" else String(m.get_meta("sense_start_why", ""))
				m.say("%s: %s" % [id.capitalize(), why2 if why2 != "" else "not now"], now_ms)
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
				if bool(m.act(Spine.ACT_SKILL_FORGET, {"name": String(r.name)}).get("ok", false)):
					n += 1
			m.say("Forgot %d %s skill%s." % [n, id, "" if n == 1 else "s"], now_ms)
			ProofScript.raw("learn_slot id=%s forgot=%d" % [id, n])
	return {}


## The least change a try must show, in words.
static func target_words(id: String) -> String:
	if id == "light":
		return "under half the light"
	var j: Array = JUDGED.get(id, ["", ""])
	var stp: Variant = PracticeScript.MIN_STEP.get(String(j[0]))
	return ("change ≥ %s %s" % [str(stp), String(j[1])]) if stp != null else ""


## THE FOCUS of the open slot: {id, value, trace, target, phase ready|armed|caught|missed|
## full|saving|allow|cannot|refused, left_s, marks [ok|miss], caught, rounds, why, text}.
static func focus(m: Object) -> Dictionary:
	var id: String = String(m.get_meta("learn_slot_open", ""))
	if not IDS.has(id) or int(m.state) != 4:
		return {}
	var c: Dictionary = Sense.view(m) if String(Sense.card(m).get("input", "")) == id else {}
	var sh: Dictionary = c.get("show", {}) if c.get("show") is Dictionary else {}
	var tries: Array = _tries(m, id)
	var marks: Array = []
	var ok_n: int = 0
	for t in tries:
		if t is Dictionary:
			ok_n += 1 if bool(t.get("ok", false)) else 0
			marks.append("ok" if bool(t.get("ok", false)) else "miss")
	var phase: String = String(sh.get("phase", "ready"))
	if phase == "ready" and not tries.is_empty() and active(m) == id:
		phase = "caught" if bool((tries[-1] as Dictionary).get("ok", false)) else "missed"
	var why: String = String((tries[-1] as Dictionary).get("why", "")) if not tries.is_empty() else ""
	var val: String = Sense.cell_value(m, id)
	return {"id": id, "value": val if val != "" else String(c.get("value", "")), "trace": Sense.trace(m, id, 32),
		"target": target_words(id), "phase": phase, "left_s": float(sh.get("armed_s", 0.0)), "marks": marks.slice(maxi(0, marks.size() - 6)),
		"caught": mini(ok_n, ROUNDS), "rounds": ROUNDS, "why": "no change seen" if why == "no_change" else why,
		"text": String(sh.get("text", "")), "running": active(m) == id}


## THE STEP LINE while a slot is open: one short sentence of what to do now, the chips valid now.
static func guide(m: Object) -> Dictionary:
	var id: String = String(m.get_meta("learn_slot_open", ""))
	if id == "" or not IDS.has(id) or int(m.state) != 4:
		return {}
	# the card open (unfolded) or a recording of the old way: the card's own guide (learn.gd)
	var c: Dictionary = Sense.card(m)
	if (not c.is_empty() and not bool(c.get("hidden", false))) or (not m._dict("learn").is_empty() and not bool(m._dict("learn").get("auto", false))):
		return {}
	var s: Dictionary = slot(m, id)
	var f: Dictionary = focus(m)
	var doing: String = String(DO_NOW.get(id, "show me"))
	var left: int = ROUNDS - int(f.get("caught", 0))
	var text: String = String(SAYS[id]) + " Tap do it now."
	match String(f.get("phase", "ready")):
		"armed":
			text = "%s%s now · %d s" % [doing.left(1).to_upper(), doing.substr(1), ceili(float(f.left_s))]
		"caught":
			text = ("Got it, %d more." % left) if left > 0 else "Got it."
		"missed":
			text = "Missed: %s. Again in a moment." % (String(f.why) if String(f.why) != "" else "no change seen")
		"full", "saving":
			text = "Learned it. Saving."
		"allow", "cannot", "refused":
			text = "%s: %s" % [id.capitalize(), String(f.text)]
		_:
			if String(s.state) == "learned":
				text = "%s I know %d. Teach another, practise, or forget." % [String(SAYS[id]), int(s.skills)]
	var chips: Array = [{"label": "do it now", "taps": [{"do": "learn_run", "id": id, "how": "teach"}]}]
	if int(s.skills) > 0:
		chips.append({"label": "practise", "taps": [{"do": "learn_run", "id": id, "how": "practise"}]})
		chips.append({"label": "forget", "taps": [{"do": "learn_run", "id": id, "how": "forget"}]})
	chips.append({"label": "rules", "taps": [{"do": "learn_card"}]})
	if active(m) != "":
		chips.append({"label": "stop", "taps": [{"do": "learn_stop"}]})
	return {"face": "learn", "phase": "slot_" + String(f.get("phase", s.state)), "text": text, "chips": chips}
