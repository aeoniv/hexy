extends RefCounted
const LearnBoard = preload("res://scripts/integration/model/learn_board.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")
const Sense = preload("res://scripts/integration/model/sense.gd")
const Teach = preload("res://scripts/integration/model/teach.gd")
const LearnSlots = preload("res://scripts/integration/model/learn_slots.gd")
## 04 Learn: source choices, start/stop, capture, and the existing name card.
## Moved whole out of the screen model (wire-s): no state of its own, every
## function takes the host model `m`. The Save worker (learn_record_save, saving_now,
## finish_save, poll_save) and the answers to the name card's Save / Discard
## stay in the model with their state.

const NO_RECORD_SENSE: String = "nothing to record — no add-on granted"

## The tap ids this face answers (the model sends each id to the one file that lists it).
## (gd2) and the sense card's (sense.gd), on 03 and 04 alike: "sense" opens a cell's card, the others are its handles.
const TAPS: PackedStringArray = ["need", "rec", Spine.ACT_LEARN_RECORD_PAUSE, Spine.ACT_LEARN_RECORD_RESUME, Spine.ACT_LEARN_RECORD_FINISH, Spine.ACT_LEARN_RECORD_DISCARD, "mark", "chip", "trace", "learn_keep", "learn_allow", "learn_offer",
	"sense", "sense_close", "sense_section", "sense_allow",
	# (gd5) the card's rule builder: Do it now, the WHEN name, the THEN action, a rule's switch, forget, practise
	"rule_try", "rule_name", "rule_then", "rule_toggle", "rule_forget", "rule_practise", "rule_page",
	# (gd6, build 736: the WHO chips logged "guide learn social" and did nothing: not routed) the social card
	"social_who", "social_hand", "social_where", "social_when", "social_save",
	# (gd6, owner-approved redesign) the six skill slots (learn_slots.gd)
	"learn_slot", "learn_run", "learn_stop", "learn_card", "learn_page", "learn_remote",
	# (b204) the board of the 64 sign poses (learn_board.gd)
	"learn_board"]
## The card kinds whose accept / dismiss this face answers (none: Save and Discard
## run the model's Save worker).
const CARDS: PackedStringArray = []


## 04: choose sources, start, stop, and name the captured recording in chat.
static func view(m: Object) -> Dictionary:
	var t: Dictionary = m._dict("learn")
	var st: String = String(t.get("state", ""))
	var sources: Array[Dictionary] = []
	var chosen: Array = m.get_meta("learn_sources", [])
	var senses: Array = t.get("senses", []) if t.get("senses") is Array else []
	for key in Spine.SENSE_KEYS:
		var available: bool = can_record(m, key)
		var selected: bool = senses.has(key) if not t.is_empty() else chosen.has(key)
		sources.append({"key": key, "name": String(key).capitalize(), "available": available,
			"mode": "dim" if not available else ("solid" if selected else "outline")})
	var phase: String = "idle"
	if st in ["recording", "paused"]:
		phase = "recording"
	elif st == "finished":
		phase = "failed" if m.learn_why != "" else "captured"
	elif m.get_meta("learn_saving", false):
		phase = "saved"
	if m.saving != "":
		phase = "saving"
		m.set_meta("learn_saving", true)
	elif m.learn_why != "":
		phase = "failed"
		m.set_meta("learn_saving", false)
	elif m.get_meta("learn_failed", false):
		phase = "failed"
	if st == "finished" and not m.get_meta("learn_proposed", false):
		if m.card_field.strip_edges() == "":
			# (gd2) a caught skill is named after its sense: "Motion 1"
			m.card_field = Sense.proposed(m._list("skills"), String(t.get("input", ""))) if bool(t.get("auto", false)) else proposed_name(m._list("skills"))
		m.set_meta("learn_proposed", true)
	var draft_senses: Array = senses if not senses.is_empty() else chosen
	# (sh1) The pattern honeycomb: the draft at the centre, the door its senses open, the inputs.
	# count = the habit's day count: the held habit's run of days (habits view), 3 = a habit;
	# a draft has no habit yet, so it counts 0 (steps are not days)
	var days: int = 0
	var hl: Variant = m._dict("habits").get("lines")
	var hk: Variant = t.get("line")
	if hl is Dictionary and (hk is int or hk is float):
		var row: Variant = (hl as Dictionary).get(int(hk), (hl as Dictionary).get(str(int(hk))))
		if row is Dictionary and (row.get("run") is int or row.get("run") is float):
			days = mini(3, int(row["run"]))
	var comb: Dictionary = Comb.build(m, {"name": String(m.card_field), "lines": [], "match": null,
		"count": days, "reward": false}, Comb.door_of(draft_senses))
	for c: Dictionary in comb["inputs"]:
		c["chosen"] = draft_senses.has(String(c["sense"])) and String(c["sense"]) != ""
		if bool(t.get("auto", false)):
			# (gd2) a caught draft belongs to its one cell, not to every cell of its sense
			c["chosen"] = String(c["name"]) == String(t.get("input", ""))
	Sense.dress(m, comb)
	# (gd5) 04's own comb: the senses only, each its number; arrows only for the rules on
	comb["learn"] = Sense.learn_comb(m)
	return {"kind": "record", "comb": comb, "held": offered(m), "near": near_names(m),
		 "absent": t.is_empty() and not m.human_here(), "state": st,
		"phase": phase, "recording": st == "recording", "need": null,
		"needs": [], "elapsed": t.get("elapsed_s"),
		"steps": int(t.get("steps", 0)), "senses": senses, "off": m.rec_off.duplicate(),
		"sources": sources, "line": NO_RECORD_SENSE, "button": "Allow all", "why": m.GAPS["recorder"],
		"needs_label": null, "hint": _record_hint(m, st, senses),
		"allow": m._dict("grants").get("sound") != true,
		"pulse": int(m._now_ms / 1000) % 6, "auto": bool(t.get("auto", false)),
		"card_input": String(m.get_meta("sense_last", "motion")),
		"slots": LearnSlots.slots(m), "active": LearnSlots.active(m), "focus": LearnSlots.focus(m), "remote": LearnSlots.remote_view(m), "board": LearnBoard.view(m),
		"page": LearnSlots.page(m), "centre": _centre_action(st, phase, bool(t.get("auto", false)))}


## (build 151, restored) the centre's old roads: a caught set keeps (save), a draft recorded the
## old way pauses / resumes, a failed one is discarded; otherwise the centre is the stop.
static func _centre_action(st: String, phase: String, auto: bool) -> Dictionary:
	if phase == "captured":
		return {"do": "learn_keep"}
	if phase == "failed" and st == "finished":
		return {"do": "learn_record_discard"}
	if phase == "recording" and not auto:
		return {"do": "learn_record_pause"} if st == "recording" else {"do": "learn_record_resume"}
	return {"do": "learn_stop"}


## (gd2) What sharing a saved skill says (the mesh already advertises it at its save).
static func offer_line(m: Object, name: String) -> String:
	var near: Array = near_names(m)
	return "%s: %s" % [name, ("offered to " + ", ".join(near)) if not near.is_empty() else "no Hexy near"]


## The Hexys linked directly now: the ones that can take a skill from me.
static func near_names(m: Object) -> Array:
	var out: Array = []
	for p in m._list("peers"):
		if p is Dictionary and p.get("linked") == true and p.get("direct", true) != false:
			out.append(String(p.get("name", p.get("id", ""))))
	return out


## My saved skills (the mesh already advertises these names; a learner pulls one).
static func offered(m: Object) -> Array:
	var out: Array = []
	for r in m._list("skills"):
		if r is Dictionary and r.get("available", true) != false:
			out.append({"name": String(r.get("name", "")), "door": Comb.door_of(r.get("senses", []))})
	return out


static func can_record(m: Object, sense: String) -> bool:
	if sense not in ["body", "sound"] or m.rec_off.has(sense):
		return false
	if m._dict("permissions").get(sense) in ["denied", "no reader"]:
		return false
	return m._dict("grants").get(sense) == true


static func proposed_name(skills: Array) -> String:
	var names: Array = skills.map(func(s): return String(s.get("name", "")))
	var name: String = "Recorded skill"
	var n: int = 2
	while names.has(name):
		name = "Recorded skill %d" % n
		n += 1
	return name


## 04: what the recorder takes in, in plain words -- the draft's own senses,
## else the ones reading now (the backend records the live body / sound rows).
static func _record_hint(m: Object, st: String, senses: Array) -> String:
	var src: Array = senses
	if st == "":
		src = []
		if m._signal_value(m.human_signals()[2]) != null:
			src.append("body")
		if m._signal_value(m.human_signals()[1]) != null:
			src.append("sound")
	var words: PackedStringArray = PackedStringArray()
	for s in src:
		words.append({"body": "movement", "sound": "sound"}.get(String(s), String(s)))
	if words.is_empty():
		return "records movement or sound — none is reading now"
	return "%s %s · pause cuts a step" % ["recording" if st == "recording" else "records", " and ".join(words)]


## (gd1, owner: "learn what? click where? nothing is clear and has any feedback")
## THE GUIDE: one plain line that says the next physical action. {face, phase, text,
## chips: [{label, taps: [{do, ...}]}]}; a chip runs its taps in order through
## face_tap. The chat draws it under the honeycomb as Hexy's last line
## (screen_model chat_view); while the name card is open the card is this line and
## its Save / Discard are the chips.
## (gd2) The sense card holds the handles: the line is one sentence matching the
## card, with no chip (a recording started the old way, from the chat, keeps its
## pause / finish chips: nothing else could end it).
## phase  idle · allow · cannot · refused · catching · captured · saving · saved ·
##        failed · recording · paused (the old way)
static func guide(m: Object) -> Dictionary:
	var g: Dictionary = LearnSlots.guide(m)
	if not g.is_empty():
		return g
	var v: Dictionary = view(m)
	var t: Dictionary = m._dict("learn")
	var st: String = String(v.get("state", ""))
	var phase: String = String(v.get("phase", "idle"))
	var secs: float = float(v.get("elapsed")) if (v.get("elapsed") is float or v.get("elapsed") is int) else 0.0
	var parts: int = int(v.get("steps", 0))
	var keep: Array = [{"label": "save", "taps": [{"do": "learn_keep"}]}]
	var discard: Array = [{"label": "discard", "taps": [{"do": Spine.ACT_LEARN_RECORD_DISCARD}]}]
	var out: Dictionary = {"face": "learn", "phase": phase, "text": "", "chips": []}
	var auto: bool = bool(t.get("auto", false))
	if st == "recording" and not auto:
		out.text = "Recording %s %s · pause cuts a part" % [what_of(v.get("senses", [])), clock(secs)]
		out.chips = [{"label": "pause", "taps": [{"do": Spine.ACT_LEARN_RECORD_PAUSE}]},
			{"label": "finish", "taps": [{"do": Spine.ACT_LEARN_RECORD_FINISH}]}]
		return out
	if st == "paused":
		out.phase = "paused"
		out.text = "Paused at %s · %d %s · resume or finish" % [clock(secs), parts, "part" if parts == 1 else "parts"]
		out.chips = [{"label": "resume", "taps": [{"do": Spine.ACT_LEARN_RECORD_RESUME}]},
			{"label": "finish", "taps": [{"do": Spine.ACT_LEARN_RECORD_FINISH}]}] + discard
		return out
	if phase == "saving":
		out.text = "Saving %s · Hexy is learning it" % String(m.saving)
		return out
	var explicit: bool = bool(t.get("explicit", false))
	if st == "finished" and phase == "failed" and not explicit:
		out.text = "Not saved: %s" % String(m.learn_why)
		out.chips = keep + discard
		return out
	if st == "finished" and not explicit:
		out.phase = "captured"
		var name: String = String(m.card_field).strip_edges()
		out.text = ("%s? · name it, or type another name" % name) if auto else "%s: %d %s, %d s · type a name, then save" % [name if name != "" else "Unnamed", parts, "part" if parts == 1 else "parts", roundi(secs)]
		out.chips = keep + discard
		return out
	var c: Dictionary = Sense.view(m)
	var learned: String = String(m.get_meta("learn_learned", ""))
	if c.is_empty():
		out.phase = "saved" if phase == "saved" and learned != "" else "idle"
		out.text = ("%s is saved · it is on" % learned) if out.phase == "saved" else "Tap a sense: show Hexy a change, pick what it does"
		return out
	var input: String = String(c.input)
	var sh: Dictionary = c.show
	var rule: Dictionary = c.rule
	out.phase = String(sh.phase)
	if String(sh.phase) == "social":
		# (gd6, build 736) the card holds the handles; the chat only the reading
		out.text = String(sh.text)
		return out
	match String(sh.phase):
		"cannot":
			# (gd4) the reason this cell cannot learn (the phone lacks it, or it is not a sense)
			out.text = "%s: %s" % [input.capitalize(), String(sh.text)]
		"allow":
			out.text = "Hexy cannot feel %s yet · tap allow on the card" % input
		"refused":
			out.text = "Cannot catch %s: %s" % [input, String(sh.text)]
		"saving":
			out.text = "Saving %s · Hexy is learning it" % String(m.saving)
		"armed":
			var said: String = String(sh.text)
			out.text = "%s%s · %d s" % [said.left(1).to_upper(), said.substr(1), ceili(float(sh.armed_s))]
		"full":
			if String(c.saved_why) != "":
				out.phase = "failed"
				out.text = "Not saved: %s · tap the name to rename it" % String(c.saved_why)
			else:
				out.text = "%s → %s" % [String(c.when), String(rule.then_words)]
		_:
			var ok_n: int = int(c.accepted)
			var last: Dictionary = (c.tries as Array)[-1] if not (c.tries as Array).is_empty() else {}
			if not last.is_empty() and not bool(last.ok):
				out.text = "Not caught: %s · press Do it now again" % String(last.why)
			elif ok_n == 0:
				out.text = "Press Do it now, then %s" % String(sh.text).trim_prefix("press, then ")
			else:
				out.text = "Good · %d of %d · press Do it now again" % [ok_n, int(c.needed)]
	return out


## The guide's word for what a recording takes in.
static func what_of(senses: Array) -> String:
	return "movement" if senses.has("body") or senses.is_empty() else "sound"


## Seconds as m:ss.
static func clock(secs: float) -> String:
	var s: int = maxi(0, int(floor(secs)))
	return "%d:%02d" % [s / 60, s % 60]


## A finished recording asks its name; a refused Save keeps the backend's
## reason on the card, next to Save. {} = none.
static func card(m: Object) -> Dictionary:
	if bool(m._dict("learn").get("explicit", false)):
		return {}  # (gd5) the rule builder saves by itself: no name card
	if m._dict("learn").get("state") == "finished" and not m.folded.get(4, false):
		view(m)
		var t: Dictionary = m._dict("learn")
		var said: String = ("%s: %d examples" if bool(t.get("auto", false)) else "%s: %d steps") % [m.card_field, int(t.get("steps", 0))]
		return {"visible": true, "kind": "name", "text": said,
			"accept": "Save", "dismiss": "Discard", "field": true, "why": (m.SAVING % m.saving) if m.saving != "" else m.learn_why}
	return {}


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"learn_slot":
			LearnSlots.tap_slot(m, String(a.get("id", "")), now_ms)
		"learn_stop":
			LearnSlots.stop(m, now_ms)
		"learn_card":
			LearnSlots.fold(m, false)
		"learn_page":
			LearnSlots.turn_page(m)
		"learn_remote":
			LearnSlots.remote_tap(m, a, now_ms)
		"learn_board":
			LearnBoard.tap(m, a, now_ms)
		"learn_run":
			var r: Dictionary = LearnSlots.run(m, String(a.get("id", "")), String(a.get("how", "")), now_ms)
			if r.has("practise"):
				return tap(m, {"do": "rule_practise", "name": String(r.practise)}, v, now_ms)
			return r
		"need":
			pass
		"rec":
			if m.saving != "":
				return {}
			var st: String = String(v.get("state", ""))
			if st in ["recording", "paused"]:
				m._do_reason("learn_record_finish", {}, now_ms)
			elif st == "":
				var senses: Array = []
				for key in m.get_meta("learn_sources", []):
					if can_record(m, key):
						senses.append(key)
				if senses.is_empty():
					m.say("choose Sound or Body after allowing the sense", now_ms)
					return {}
				m.set_meta("learn_saving", false)
				m.set_meta("learn_proposed", false)
				m.folded.erase(4)
				var result: Dictionary = m._do_reason("learn_record_start", {"senses": senses}, now_ms)
				m.set_meta("learn_failed", not bool(result.ok))
		"learn_record_finish":
			m._do_reason("learn_record_finish", {}, now_ms)
		"learn_record_pause":
			m._do_reason("learn_record_pause", {}, now_ms)
		"learn_record_resume":
			m._do_reason("learn_record_resume", {}, now_ms)
		"learn_keep":
			if m._dict("learn").get("state") == "finished" and m.saving == "":
				var result: Dictionary = m.learn_record_save(now_ms)
				m.set_meta("learn_saving", bool(result.get("saved", false)) or m.saving != "")
				return result
		"learn_allow":
			m._do_reason("allow_all", {}, now_ms)
		"learn_record_discard":
			if m.saving != "":
				return {}
			m.set_meta("learn_saving", false)
			m.set_meta("learn_proposed", false)
			m.set_meta("learn_failed", false)
			if bool(m._do_reason("learn_record_discard", {}, now_ms)["ok"]):
				m._draft_closed()
				m.card_field = ""
				m.learn_why = ""
		"mark":
			m.say("step %d" % int(a["k"]), now_ms)
		"chip":
			var sense: String = String(a["sense"])
			if not can_record(m, sense):
				# (bg1) Allowing is the person's to do; a sense with no skill reader
				# is the build's, said in the log, and the chat says only "not yet".
				if not (sense in ["body", "sound"]):
					print("hexy learn: %s has no reader for skills in this build" % sense)
				m.say(sense + (": not allowed" if sense in ["body", "sound"] else ": not yet"), now_ms)
				return {}
			if not m._dict("learn").is_empty() or m.saving != "":
				return {}
			var chosen: Array = m.get_meta("learn_sources", [])
			if chosen.has(sense):
				chosen.erase(sense)
			else:
				chosen.append(sense)
			m.set_meta("learn_sources", chosen)
		"learn_offer":
			var door: String = String(Comb.PORTS[int(a.get("i", 0))])
			for r in offered(m):
				if r.door == door:
					m.say(offer_line(m, String(r.name)), now_ms)
					return {}
			m.say("recording: pause cuts a step", now_ms)
		# (gd2) the sense card (sense.gd): open, close, its sections and its handles
		"sense":
			Sense.open(m, String(a.get("sense", "")), now_ms)
		"sense_close":
			if bool(a.get("outside", false)) and Sense.catching(m):
				# (gd6, owner GO 2026-10-29: "catching stopped: light" 3 s in) covering the top of
				# the phone touches the screen: a touch outside the card while a try is open
				# does not close it (its close handle still does)
				print("hexy proof: sense_close_ignored why=a try is open")
				return {}
			Sense.close(m, now_ms)
			# (build 151) the card closed: its slot's pipe and focus too
			LearnSlots.switch_to(m, "", now_ms, false)
			m.set_meta("learn_slot_open", "")
		"social_who", "social_hand", "social_where", "social_when", "social_save":
			return Sense.social_tap(m, a, now_ms)
		"sense_section":
			Sense.set_section(m, String(a.get("name", "")), now_ms)
		# (gd5) the rule builder
		"rule_try":
			LearnSlots.before_try(m, now_ms)
			return Sense.try_now(m, now_ms)
		"rule_name":
			return Sense.name_start(m)
		"rule_then":
			Sense.pick_then(m, String(a.get("key", "")), now_ms)
			Sense.step(m, now_ms)
		"rule_page":
			Sense.next_page(m)
		"rule_toggle":
			var r4: Dictionary = m.act(Spine.ACT_SKILL_TOGGLE, {"name": String(a.get("name", "")), "on": bool(a.get("on", true))})
			if not bool(r4.get("ok", false)):
				m.say(String(r4.get("reason", "")), now_ms)
			return r4
		"rule_forget":
			var r5: Dictionary = m.act(Spine.ACT_SKILL_FORGET, {"name": String(a.get("name", ""))})
			m.say(String(r5.get("reason", "")), now_ms)
			return r5
		"rule_practise":
			# practise = Teach's practice of that skill (teach.gd's own "skill" road), on Teach.
			var name: String = String(a.get("name", ""))
			if name == "":
				return {}
			Sense.close(m, now_ms)
			Teach.tap(m, {"do": "skill", "row": {"name": name, "peer": "", "offer": false}}, Teach.view(m), now_ms)
			if int(m.state) != 3:
				m.go(3, now_ms)
		"sense_allow":
			m._do_reason("allow_all", {}, now_ms)
		"trace":
			m.say("recording: pause cuts a step", now_ms)
	return {}
