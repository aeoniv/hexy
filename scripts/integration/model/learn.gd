extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")
## 04 Learn: source choices, start/stop, capture, and the existing name card.
## Moved whole out of the screen model (wire-s): no state of its own, every
## function takes the host model `m`. The Save worker (learn_record_save, saving_now,
## finish_save, poll_save) and the answers to the name card's Save / Discard
## stay in the model with their state.

const NO_RECORD_SENSE: String = "nothing to record — no add-on granted"

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["need", "rec", Spine.ACT_LEARN_RECORD_PAUSE, Spine.ACT_LEARN_RECORD_RESUME, Spine.ACT_LEARN_RECORD_FINISH, Spine.ACT_LEARN_RECORD_DISCARD, "mark", "chip", "trace", "learn_keep", "learn_allow", "learn_offer"]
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
			m.card_field = proposed_name(m._list("skills"))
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
	return {"kind": "record", "comb": comb, "held": offered(m), "near": near_names(m),
		 "absent": t.is_empty() and not m.human_here(), "state": st,
		"phase": phase, "recording": st == "recording", "need": null,
		"needs": [], "elapsed": t.get("elapsed_s"),
		"steps": int(t.get("steps", 0)), "senses": senses, "off": m.rec_off.duplicate(),
		"sources": sources, "line": NO_RECORD_SENSE, "button": "Allow all", "why": m.GAPS["recorder"],
		"needs_label": null, "hint": _record_hint(m, st, senses),
		"allow": m._dict("grants").get("sound") != true,
		"pulse": int(m._now_ms / 1000) % 6}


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
## THE GUIDE: one plain line that always says the next physical action, and the
## chips valid now. {face, phase, text, chips: [{label, taps: [{do, ...}]}]}; a
## chip runs its taps in order through face_tap (the same roads as the centre and
## the cells: nothing new decides). The chat draws it under the honeycomb as
## Hexy's last line (screen_model chat_view); while the name card is open the
## card is this line and its Save / Discard are the chips.
## phase  allow (no sense can record) · idle · recording · paused · captured ·
##        saving · saved · failed
static func guide(m: Object) -> Dictionary:
	var v: Dictionary = view(m)
	var st: String = String(v.get("state", ""))
	var phase: String = String(v.get("phase", "idle"))
	var chosen: Array = m.get_meta("learn_sources", [])
	var senses: Array = v.get("senses", []) if not (v.get("senses", []) as Array).is_empty() else chosen
	var secs: float = float(v.get("elapsed")) if (v.get("elapsed") is float or v.get("elapsed") is int) else 0.0
	var parts: int = int(v.get("steps", 0))
	var keep: Array = [{"label": "save", "taps": [{"do": "learn_keep"}]}]
	var discard: Array = [{"label": "discard", "taps": [{"do": Spine.ACT_LEARN_RECORD_DISCARD}]}]
	var out: Dictionary = {"face": "learn", "phase": phase, "text": "", "chips": []}
	if st == "recording":
		out.phase = "recording"
		out.text = "Recording %s %s · pause cuts a part" % [what_of(senses), clock(secs)]
		out.chips = [{"label": "pause", "taps": [{"do": Spine.ACT_LEARN_RECORD_PAUSE}]},
			{"label": "finish", "taps": [{"do": Spine.ACT_LEARN_RECORD_FINISH}]}]
	elif st == "paused":
		out.phase = "paused"
		out.text = "Paused at %s · %d %s · resume or finish" % [clock(secs), parts, "part" if parts == 1 else "parts"]
		out.chips = [{"label": "resume", "taps": [{"do": Spine.ACT_LEARN_RECORD_RESUME}]},
			{"label": "finish", "taps": [{"do": Spine.ACT_LEARN_RECORD_FINISH}]}] + discard
	elif phase == "saving":
		out.text = "Saving %s · Hexy is learning it" % String(m.saving)
	elif st == "finished" and phase == "failed":
		out.text = "Not saved: %s" % String(m.learn_why)
		out.chips = keep + discard
	elif st == "finished":
		out.phase = "captured"
		var name: String = String(m.card_field).strip_edges()
		out.text = "%s: %d %s, %d s · type a name, then save" % [name if name != "" else "Unnamed", parts, "part" if parts == 1 else "parts", roundi(secs)]
		out.chips = keep + discard
	else:
		# No draft open: what a record tap would record, or why it cannot.
		var sources: Array = v.get("sources", [])
		var can: Array = sources.filter(func(s): return bool(s.available)).map(func(s): return String(s.key))
		var picked: Array = chosen.filter(func(k): return can.has(k))
		var record: Array = [{"do": "rec"}]
		if picked.is_empty() and not can.is_empty():
			picked = ["body"] if can.has("body") else [can[0]]
			record = [{"do": "chip", "sense": picked[0]}, {"do": "rec"}]
		if can.is_empty():
			out.phase = "allow"
			var denied: bool = m._dict("permissions").get("body") == "denied"
			out.text = "Hexy cannot feel the phone move yet · tap allow%s" % (" (Android's settings: motion is denied)" if denied else "")
			out.chips = [{"label": "allow", "taps": [{"do": "learn_allow"}]}]
			return out
		var noun: String = what_of(picked)
		if phase == "saved" and String(m.get_meta("learn_learned", "")) != "":
			out.text = "%s is saved · record another %s, or practise it on Teach" % [String(m.get_meta("learn_learned", "")), noun]
		elif phase == "failed":
			out.text = "Recording did not start · tap record to try again"
		else:
			out.phase = "idle"
			out.text = ("Move the phone. Tap record to teach Hexy a movement." if noun == "movement"
				else "Make a sound. Tap record to teach Hexy a sound.")
		out.chips = [{"label": "record", "taps": record}]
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
	if m._dict("learn").get("state") == "finished" and not m.folded.get(4, false):
		view(m)
		return {"visible": true, "kind": "name", "text": "%s: %d steps" % [m.card_field, int(m._dict("learn").get("steps", 0))],
			"accept": "Save", "dismiss": "Discard", "field": true, "why": (m.SAVING % m.saving) if m.saving != "" else m.learn_why}
	return {}


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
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
			var near: Array = near_names(m)
			for r in offered(m):
				if r.door == door:
					m.say("%s: %s" % [r.name, ("offered to " + ", ".join(near)) if not near.is_empty() else "no Hexy near"], now_ms)
					return {}
			m.say("recording: pause cuts a step", now_ms)
		"trace":
			m.say("recording: pause cuts a step", now_ms)
	return {}
