extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const PracticeScript = preload("res://scripts/logic/brain/practice.gd")
const SenseGlyphWords = preload("res://ui/sense_glyph.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const GestureSkill = preload("res://scripts/integration/gesture_skill.gd")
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

## (build 152) two pages of six on the same six cells; the chat's "more" chip turns the page.
## (gd6, owner: "why tilt if this is motion???") ONE MOTION SENSE: moving, shaking and tilting are
## the one accelerometer / gyro (sense.gd CARD_OF tilt -> motion, input_of moves saved tilt skills
## onto motion); steps' card was already motion's (CARD_OF), so its own slot went too. The freed
## slot is BODY: the gesture remote's map (remote_map.gd), not a sense card.
const PAGES: Array = [["motion", "light", "mic", "body", "baro", "loc"], ["near", "peer", "clock", "camera", "words"]]
const IDS: PackedStringArray = ["motion", "light", "mic", "body", "baro", "loc", "near", "peer", "clock", "camera", "words"]
const BODY: String = "body"
## The other sense cells the old honeycomb had (each still opens its card).
const EXTRA: PackedStringArray = ["near", "steps", "body", "peer", "clock", "camera", "sight", "words"]
const SAYS: Dictionary = {
	"motion": "Move or shake the phone and I answer it.",
	"light": "Cover the top of the phone and I answer it.",
	"mic": "Make a sound and I start a rhythm.",
	"baro": "Go up or down a floor and I answer it.",
	"loc": "Go somewhere and stay, and I answer there.",
	"near": "Cover the phone's top sensor and I answer it.",
	"peer": "When we meet a Hexy, I do what you pick.",
	"clock": "At the time you pick, I do what you pick.",
	"camera": "The camera is read on Teach and Live, not here.",
	"words": "Words are read from the chat, not here.",
}
## What the person does now, per slot.
const DO_NOW: Dictionary = {"near": "cover the top of the phone", "steps": "walk", "motion": "move or shake the phone", "light": "cover the top of the phone", "mic": "clap or make the sound",
	"baro": "go up or down a floor", "loc": "go somewhere and stay"}
## The sense a try is judged on and its unit (practice.gd MIN_STEP).
const JUDGED: Dictionary = {"motion": ["body", "m/s²"], "light": ["light", "lx"], "mic": ["sound", "%"],
	"baro": ["baro", "hPa"], "loc": ["loc", "m"]}
const ROUNDS: int = 3
## After a try ends the next round arms by itself after this pause.
const NEXT_MS: int = 2500


static func card_of(id: String) -> String:
	return String(Sense.CARD_OF.get(id, id))


static func page(m: Object) -> int:
	return int(m.get_meta("learn_page", 0))


static func turn_page(m: Object) -> void:
	m.set_meta("learn_page", (page(m) + 1) % PAGES.size())
	m.set_meta("learn_slot_open", "")
	ProofScript.raw("learn_page %d ids=%s" % [page(m), ",".join(PackedStringArray(PAGES[page(m)]))])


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
	if id == BODY:
		var on_n: int = 0
		var mp: Dictionary = RemoteMap.current()
		for g: String in RemoteMap.ids():
			on_n += 1 if bool((mp[g] as Dictionary).get("on", false)) else 0
		return {"id": id, "state": "learned" if on_n > 0 else "empty", "round": 0, "caught": 0, "level": float(on_n) / float(RemoteMap.ids().size()),
			"skills": on_n, "ready": true, "open": String(m.get_meta("learn_slot_open", "")) == id}
	var cid: String = card_of(id)
	var rows: Array = Sense.skills_of(m, cid)
	var caught: int = _tries(m, cid).filter(func(t): return t is Dictionary and bool(t.get("ok", false))).size()
	var best: float = 0.0
	for r in rows:
		best = maxf(best, 0.35 + 0.65 * float(int(r.well)) / float(Sense.WELL_SEGMENTS))
	var st: String = "empty"
	if active(m) == cid and active(m) != "":
		st = "teaching"
	elif not rows.is_empty():
		st = "learned"
	return {"id": id, "state": st, "round": mini(ROUNDS, caught + 1) if st == "teaching" else 0, "caught": mini(ROUNDS, caught),
		"level": best if not rows.is_empty() else 0.0, "skills": rows.size(), "ready": Sense.can_record_input(m, cid) or Sense.SOCIAL_INPUTS.has(cid),
		"open": String(m.get_meta("learn_slot_open", "")) == id}


static func slots(m: Object) -> Array:
	var out: Array = []
	for id in PAGES[page(m)]:
		out.append(slot(m, String(id)))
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
	if active(m) != "" and active(m) != card_of(id):
		switch_to(m, "", now_ms)
	if id == BODY:
		# (gd6) the gesture remote's map: no sense card, the gestures on the face
		if not Sense.card(m).is_empty():
			m.set_meta("sense_card", {})
		m.set_meta("learn_slot_open", id)
		m.set_meta("learn_gesture", "")
		# (b204, owner) Body opens the board of the 64 sign poses; the gestures are a chip away
		m.set_meta("learn_body_view", "board")
		ProofScript.raw("learn_slot id=body state=%s" % String(slot(m, id).state))
		return
	m.set_meta("learn_slot_open", id)
	if String(Sense.card(m).get("cell", "")) != id:
		Sense.open(m, id, now_ms)
		fold(m, true)
	ProofScript.raw("learn_slot id=%s state=%s" % [id, String(slot(m, id).state)])


## The slot's card folded (the focus on the face) or open (every handle of the card).
static func fold(m: Object, folded: bool) -> void:
	var c: Dictionary = Sense.card(m)
	if c.is_empty():
		return
	c["hidden"] = folded
	c["full"] = not folded  # (build 152) on Learn the card is a full-face view with a back hex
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
		if card_of(String(m.get_meta("learn_slot_open", ""))) != input:
			m.set_meta("learn_slot_open", String(Sense.card(m).get("cell", input)))
		switch_to(m, input, now_ms)


## A chip / the focus: teach (do it now) / practise / forget, for real.
static func run(m: Object, id: String, how: String, now_ms: int) -> Dictionary:
	if not IDS.has(id) or id == BODY:
		return {}
	ProofScript.raw("learn_run id=%s how=%s" % [id, how])
	match how:
		"rules":
			var cid0: String = card_of(id)
			if String(Sense.card(m).get("input", "")) != cid0:
				Sense.open(m, id, now_ms)
			m.set_meta("learn_slot_open", id)
			fold(m, false)
			return {}
		"teach":
			if Sense.SOCIAL_INPUTS.has(card_of(id)):
				return run(m, id, "rules", now_ms)  # who / where / when are picked on the card
			if not Sense.learns(card_of(id)):
				m.say(String(SAYS.get(id, "This one cannot learn yet.")), now_ms)
				return {}
			if not Sense.can_record_input(m, card_of(id)):
				var why: String = Sense.held_why(m, card_of(id)) if Sense.HELD.has(card_of(id)) else "allow it first (rules, then allow)"
				m.say("%s: %s" % [id.capitalize(), why if why != "" else "this phone cannot read it"], now_ms)
				return {}
			if String(Sense.card(m).get("input", "")) != card_of(id):
				Sense.open(m, id, now_ms)
				fold(m, true)
			m.set_meta("learn_slot_open", id)
			switch_to(m, card_of(id), now_ms)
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
			var rows: Array = Sense.skills_of(m, card_of(id))
			if rows.is_empty():
				m.say("Nothing learned on %s yet: teach me first." % id, now_ms)
				return {}
			switch_to(m, "", now_ms)
			return {"practise": String(rows[0].name)}
		"forget":
			if active(m) == card_of(id):
				switch_to(m, "", now_ms)
			var n: int = 0
			for r in Sense.skills_of(m, card_of(id)):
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


## THE FOCUS of the selected slot, drawn in the centre area: {id, card, value, trace, target,
## phase ready|armed|caught|missed|full|saving|allow|cannot|refused|social, left_s, marks,
## caught, rounds, why, text, running}.
static func focus(m: Object) -> Dictionary:
	var id: String = String(m.get_meta("learn_slot_open", ""))
	if not IDS.has(id) or id == BODY or int(m.state) != 4:
		return {}
	var cid: String = card_of(id)
	var c: Dictionary = Sense.view(m) if String(Sense.card(m).get("input", "")) == cid else {}
	var sh: Dictionary = c.get("show", {}) if c.get("show") is Dictionary else {}
	var tries: Array = _tries(m, cid)
	var marks: Array = []
	var ok_n: int = 0
	for t in tries:
		if t is Dictionary:
			ok_n += 1 if bool(t.get("ok", false)) else 0
			marks.append("ok" if bool(t.get("ok", false)) else "miss")
	var phase: String = String(sh.get("phase", "ready"))
	if phase == "ready" and not tries.is_empty() and active(m) == cid:
		phase = "caught" if bool((tries[-1] as Dictionary).get("ok", false)) else "missed"
	var why: String = String((tries[-1] as Dictionary).get("why", "")) if not tries.is_empty() else ""
	var val: String = Sense.cell_value(m, id)
	return {"id": id, "card": cid, "value": val if val != "" else String(c.get("value", "")), "trace": Sense.trace(m, cid, 32),
		"target": target_words(cid), "phase": phase, "left_s": float(sh.get("armed_s", 0.0)), "span_s": float(PracticeScript.TRY_MS) / 1000.0, "marks": marks.slice(maxi(0, marks.size() - 6)),
		"caught": mini(ok_n, ROUNDS), "rounds": ROUNDS, "why": "no change seen" if why == "no_change" else why,
		"text": String(sh.get("text", "")), "running": active(m) == cid and active(m) != ""}


## THE CHAT LINE on Learn (while the card is not open full): one short sentence of what to do
## now and the chips valid now. Nothing selected: "Tap a sense", the "more" chip.
static func guide(m: Object) -> Dictionary:
	if int(m.state) != 4:
		return {}
	var c: Dictionary = Sense.card(m)
	if (not c.is_empty() and not bool(c.get("hidden", false))) or (not m._dict("learn").is_empty() and not bool(m._dict("learn").get("auto", false))):
		return {}  # the card open full, or a recording of the old way: the card's own guide (learn.gd)
	var more: Dictionary = {"label": "more" if page(m) == 0 else "back", "taps": [{"do": "learn_page"}]}
	var id: String = String(m.get_meta("learn_slot_open", ""))
	if id == "" or not IDS.has(id):
		var learned: String = String(m.get_meta("learn_learned", ""))
		if c.is_empty() and m.saving == "" and learned != "" and m.get_meta("learn_saving", false):
			return {"face": "learn", "phase": "saved", "text": "%s is saved · it is on" % learned, "chips": [more]}
		if c.is_empty() and m.saving == "":
			return {"face": "learn", "phase": "idle", "text": "Tap a sense: show Hexy a change, pick what it does" if page(m) == 0 else "Six more senses: tap one, or back", "chips": [more]}
		return {}
	if id == BODY:
		return body_guide(m)
	var s: Dictionary = slot(m, id)
	var f: Dictionary = focus(m)
	var doing: String = String(DO_NOW.get(id, "show me"))
	var left: int = ROUNDS - int(f.get("caught", 0))
	var text: String = String(SAYS.get(id, "")) + (" Tap teach." if Sense.learns(card_of(id)) or Sense.SOCIAL_INPUTS.has(card_of(id)) else "")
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
			text = "%s: %s" % [SenseGlyphWords.word(id).capitalize(), String(f.text)]
		_:
			if String(s.state) == "learned":
				text = "%s I know %d. Teach another, practise, or forget." % [String(SAYS.get(id, "")), int(s.skills)]
	var chips: Array = [{"label": "teach", "taps": [{"do": "learn_run", "id": id, "how": "teach"}]},
		{"label": "rules", "taps": [{"do": "learn_run", "id": id, "how": "rules"}]}]
	if int(s.skills) > 0:
		chips.append({"label": "practise", "taps": [{"do": "learn_run", "id": id, "how": "practise"}]})
		chips.append({"label": "forget", "taps": [{"do": "learn_run", "id": id, "how": "forget"}]})
	if active(m) != "":
		chips.append({"label": "stop", "taps": [{"do": "learn_stop"}]})
	chips.append(more)
	return {"face": "learn", "phase": "slot_" + String(f.get("phase", s.state)), "text": text, "chips": chips}


# ── (gd6) BODY: the gesture remote's map ──────────────────────────────────────

## The gestures drawn on the face while Body is open: {gestures [{id, word, on, action, target}], pick}.
static func remote_view(m: Object) -> Dictionary:
	if int(m.state) != 4 or String(m.get_meta("learn_slot_open", "")) != BODY 			or String(m.get_meta("learn_body_view", "board")) == "board":
		return {}
	var mp: Dictionary = RemoteMap.current()
	var out: Array = []
	for g: String in RemoteMap.ids():
		var e: Dictionary = mp[g]
		out.append({"id": g, "word": String(RemoteMap.WORDS[g]), "on": bool(e.on), "action": String(e.action), "target": String(e.target)})
	# (gd6 gesture_learn) the person's own gestures, then the "+ new" cell
	var cs: Dictionary = RemoteMap.customs()
	for g: String in cs:
		var e2: Dictionary = cs[g]
		out.append({"id": g, "word": String(e2.name), "on": bool(e2.on), "action": String(e2.action), "target": String(e2.target), "own": true})
	out.append({"id": NEW_GESTURE, "word": "+ new", "on": true, "action": "", "target": RemoteMap.ME})
	out.append({"id": NEW_POSE, "word": "+ pose", "on": true, "action": "", "target": RemoteMap.ME})
	var gs: RefCounted = GestureSkill.of(m)
	return {"gestures": out, "pick": String(m.get_meta("learn_gesture", "")),
		"learn": {"phase": String(gs.phase), "marks": (gs.marks as Array).slice(maxi(0, gs.marks.size() - 6)), "caught": (gs.examples as Array).size(), "rounds": GestureSkill.ROUNDS}}


## (gd6 gesture_learn) the "+ new" cell's id and the name / action chips' taps.
const NEW_GESTURE: String = "new"
## (b176) the "+ pose" cell: a custom body pose (the whole skeleton held), same three rounds
const NEW_POSE: String = "new_pose"


## A tap on the Body view: a gesture picked, a setting changed (Hexy says it in one line), or back.
static func remote_tap(m: Object, a: Dictionary, now_ms: int) -> void:
	var g: String = String(a.get("id", ""))
	var gs: RefCounted = GestureSkill.of(m)
	match String(a.get("set", "")):
		"":
			if g == NEW_GESTURE:
				m.set_meta("learn_gesture", "")
				var r: Dictionary = gs.begin(now_ms)
				m.say("Show your gesture now: three times, I count you in." if bool(r.ok) else "I cannot learn a gesture: %s" % String(r.reason), now_ms)
				ProofScript.raw("learn_gesture id=new ok=%s" % str(bool(r.ok)).to_lower())
			elif g == NEW_POSE:
				m.set_meta("learn_gesture", "")
				var rp: Dictionary = gs.begin(now_ms, "pose")
				m.say("Hold your pose: three times, I count you in. Step back so I see your body." if bool(rp.ok) else "I cannot learn a pose: %s" % String(rp.reason), now_ms)
				ProofScript.raw("learn_gesture id=new_pose ok=%s" % str(bool(rp.ok)).to_lower())
			elif RemoteMap.ids().has(g) or RemoteMap.is_custom(g):
				m.set_meta("learn_gesture", g)
				ProofScript.raw("learn_gesture id=%s" % g)
		"back":
			if gs.learning():
				gs.cancel()
				m.say("Stopped.", now_ms)
			elif String(m.get_meta("learn_gesture", "")) != "":
				m.set_meta("learn_gesture", "")
			else:
				# (b204) the gestures' back returns to the board of the sign poses
				m.set_meta("learn_body_view", "board")
		"gname":
			gs.set_name(String(a.get("v", "")))
		"gaction":
			var r2: Dictionary = gs.save(String(a.get("v", "")))
			m.say(String(r2.line), now_ms)
			if bool(r2.ok):
				m.set_meta("learn_gesture", String(r2.id))
		"forget":
			var said: String = RemoteMap.word(g)
			if RemoteMap.remove_custom(g):
				gs.skills.forget(GestureSkill.skill_of(g), 1, GestureSkill.C)
				gs._restored.erase(g)
				m.set_meta("learn_gesture", "")
				m.say("Forgot %s." % said, now_ms)
		_:
			var r: Dictionary = RemoteMap.change(g, String(a.set), a.get("v"))
			m.say(String(r.line), now_ms)
			ProofScript.raw("learn_remote id=%s set=%s v=%s ok=%s" % [g, String(a.set), str(a.get("v")), str(bool(r.ok)).to_lower()])


## (gd6 gesture_learn) the rounds of a new gesture in the chat: the step, the dots, the chips.
static func gesture_guide(m: Object, back: Dictionary) -> Dictionary:
	var gs: RefCounted = GestureSkill.of(m)
	var now: int = int(m._now_ms)
	var dots: String = ""
	for i in range(GestureSkill.ROUNDS):
		dots += "●" if i < (gs.examples as Array).size() else "○"
	var text: String = ""
	var chips: Array = []
	match String(gs.phase):
		"armed":
			text = ("Hold your pose now · %d s %s" if String(gs.mode) == "pose" else "Show your gesture now · %d s %s") % [ceili(gs.left_s(now)), dots]
		"now":
			text = "Now · %d s %s" % [ceili(gs.left_s(now)), dots]
		"caught":
			text = "Got it %s" % dots
		"missed":
			text = "Missed: %s. Again in a moment %s" % [String(gs.why), dots]
		"name":
			text = "Learned it. Name it:"
			var names: Array = Array(GestureSkill.POSE_NAME_CHIPS if String(gs.mode) == "pose" else GestureSkill.NAME_CHIPS)
			if String(gs.mode) == "pose" and int(gs.pose_sign) >= 0:
				names.push_front("sign %d" % (int(gs.pose_sign) + 1))  # Havata's name for the same pose
			for n: String in names:
				chips.append({"label": n, "taps": [{"do": "learn_remote", "set": "gname", "v": n}]})
		"action":
			text = "What does %s do?" % String(gs.pending_name)
			for act: String in RemoteMap.ACTIONS_ME:
				chips.append({"label": act, "taps": [{"do": "learn_remote", "set": "gaction", "v": act}]})
	chips.append(back)
	return {"face": "learn", "phase": "gesture_" + String(gs.phase), "text": text, "chips": chips}


static func body_guide(m: Object) -> Dictionary:
	if String(m.get_meta("learn_body_view", "board")) == "board":
		return (load("res://scripts/integration/model/learn_board.gd") as GDScript).guide(m)
	var back: Dictionary = {"label": "back", "taps": [{"do": "learn_remote", "set": "back"}]}
	if GestureSkill.of(m).learning():
		return gesture_guide(m, back)
	var g: String = String(m.get_meta("learn_gesture", ""))
	if g == "":
		return {"face": "learn", "phase": "body", "text": "Tap a gesture: pick what it does, or + new to teach your own", "chips": [back]}
	var own: bool = RemoteMap.is_custom(g)
	var e: Dictionary = RemoteMap.customs()[g] if own else RemoteMap.current()[g]
	var chips: Array = []
	for act: String in RemoteMap.actions_for(String(e.target)):
		chips.append({"label": act, "taps": [{"do": "learn_remote", "id": g, "set": "action", "v": act}]})
	chips.append({"label": "turn off" if bool(e.on) else "turn on", "taps": [{"do": "learn_remote", "id": g, "set": "on", "v": not bool(e.on)}]})
	var fr: bool = String(e.target) == RemoteMap.FRIEND
	chips.append({"label": "this phone" if fr else "friend's phone",
		"taps": [{"do": "learn_remote", "id": g, "set": "target", "v": RemoteMap.ME if fr else RemoteMap.FRIEND}]})
	if own:
		chips.append({"label": "forget", "taps": [{"do": "learn_remote", "id": g, "set": "forget"}]})
	chips.append(back)
	return {"face": "learn", "phase": "body_gesture", "text": RemoteMap.line_of(g, e), "chips": chips}
