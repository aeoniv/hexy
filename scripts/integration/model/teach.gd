extends RefCounted
## 04 TEACH, record a way to restore a line: the view (pick the need, record,
## pause cuts a step, finish), the taps and the name card of the fourth state.
## Moved whole out of the screen model (wire-s): no state of its own, every
## function takes the host model `m`. The Save worker (teach_save, saving_now,
## finish_save, poll_save) and the answers to the name card's Save / Discard
## stay in the model with their state.

const NO_RECORD_SENSE: String = "nothing to record — no add-on granted"
## The stored skill tag label.
const TEACH_NEEDS_LABEL: String = "skill tag:"

## The tap ids this face answers (the model sends each id to the one file that lists it).
const TAPS: PackedStringArray = ["need", "rec", "teach_finish", "teach_discard", "mark", "chip", "trace"]
## The card kinds whose accept / dismiss this face answers (none: Save and Discard
## run the model's Save worker).
const CARDS: PackedStringArray = []


## 04 record: pick the need, record, pause cuts a step, finish, name.
static func view(m: Object) -> Dictionary:
	var teach: Variant = m.tick.get("teach")
	var t: Dictionary = teach if teach is Dictionary else {}
	var st: String = String(t.get("state", ""))
	if t.is_empty() and not m.human_here():
		return {"kind": "record", "absent": true, "line": NO_RECORD_SENSE, "button": "Allow all", "why": m.GAPS["recorder"]}
	var need: String = String(t.get("need", m.teach_need))
	var senses: Array = t.get("senses", []) if t.get("senses") is Array else []
	return {"kind": "record", "absent": false, "state": st, "recording": st == "recording", "need": need,
		"needs": m.STRUTS.map(func(s): return String(s["need"])), "elapsed": t.get("elapsed_s"),
		"steps": int(t.get("steps", 0)), "senses": senses, "off": m.rec_off.duplicate(),
		"needs_label": TEACH_NEEDS_LABEL, "hint": _record_hint(m, st, senses)}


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


## A finished recording asks its name; a refused Save keeps the backend's
## reason on the card, next to Save. {} = none.
static func card(m: Object) -> Dictionary:
	if m._dict("teach").get("state") == "finished":
		return {"visible": true, "kind": "name", "text": "%d steps recorded · what is this called?" % int(m._dict("teach").get("steps", 0)),
			"accept": "Save", "dismiss": "Discard", "field": true, "why": (m.SAVING % m.saving) if m.saving != "" else m.teach_why}
	return {}


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"need":
			m.teach_need = String(a["need"])
			m.say("this skill will restore %s" % m.teach_need, now_ms)
		"rec":
			var st: String = String(v.get("state", ""))
			if st == "recording":
				m._do_reason("teach_pause", {}, now_ms)
			elif st == "paused":
				m._do_reason("teach_resume", {}, now_ms)
			elif st == "":
				m._do_reason("teach_start", {"need": String(v.get("need", m.teach_need))}, now_ms)
			else:
				m.say("finished: name it in the card, or discard", now_ms)
		"teach_finish":
			m._do_reason("teach_finish", {}, now_ms)
		"teach_discard":
			if bool(m._do_reason("teach_discard", {}, now_ms)["ok"]):
				m._draft_closed()
				m.card_field = ""
				m.teach_why = ""
		"mark":
			m.say("step %d" % int(a["k"]), now_ms)
		"chip":
			var sense: String = String(a["sense"])
			var at: int = m.rec_off.find(sense)
			if at >= 0:
				m.rec_off.remove_at(at)
			else:
				m.rec_off.append(sense)
			m.say("%s %s for this record" % [sense, "on" if at >= 0 else "off"], now_ms)
		"trace":
			m.say("recording: pause cuts a step", now_ms)
	return {}
