extends RefCounted
## THE TEST DOUBLES OF THE SCREEN MODEL (moved out of test_screen.gd so every
## per-face test file shares one copy). Not a test: the runner collects only
## tests/**/test_*.gd. Use it as
##   const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
##   Fakes.FakeBackend.new()   Fakes.FakeRing.new()   Fakes.nothing()

const NO_VOICE: String = "Hexy · no voice yet — download the pack"


## A test-only backend: the tick fields ring.gd / actions.gd emit, in their
## shapes, and an act() that moves a little state the way actions.gd does.
class FakeBackend:
	extends RefCounted
	var calls: Array = []
	var refuse: Dictionary = {}
	var learn: Variant = null
	var teach: Variant = null
	var mesh_on: bool = false

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		if refuse.has(id):
			return {"ok": false, "reason": String(refuse[id])}
		match id:
			"allow_all":
				# (b6w) the grant comes, and the mesh starts by itself and links.
				mesh_on = true
				return {"ok": true, "reason": "asked the OS for the microphone; the answer comes from its dialog", "asked": ["sound"], "pending": ["sound"]}
			"learn_record_start":
				if bool(args.get("auto", false)):
					# (gd2) practice.gd's auto draft, as learn_state shows it
					learn = {"state": "recording", "need": null, "elapsed_s": 0.0, "senses": (args.get("senses", ["body"]) as Array).duplicate(), "steps": 0,
						"auto": true, "input": String(args.get("input", "")), "gate": "waiting", "level": 0.0, "examples": [], "needed": 3, "waiting_s": 0.0}
					if bool(args.get("explicit", false)):
						# (gd5) the card's rule builder: tries armed by learn_try
						learn.merge({"explicit": true, "armed": false, "armed_s": 0.0, "tries": []}, true)
						return {"ok": true, "reason": "show %s: press Do it now, then do it" % String(args.get("input", ""))}
					return {"ok": true, "reason": "catching %s: do it 3 times" % String(args.get("input", ""))}
				learn = {"state": "recording", "need": String(args.get("need", "")), "elapsed_s": 0.0, "senses": ["body"], "steps": 1}
				return {"ok": true, "reason": "recording (body)"}
			"learn_record_discard":
				learn = null  # (gd2) the draft goes (its words as before: the golden's)
				return {"ok": true, "reason": "ok: " + id}
			"learn_record_pause":
				if learn == null:
					return {"ok": false, "reason": "not recording"}
				learn["state"] = "paused"
				return {"ok": true, "reason": "paused: step 1 cut"}
			"learn_record_resume":
				if learn == null or String(learn.get("state", "")) != "paused":
					return {"ok": false, "reason": "not paused"}
				learn["state"] = "recording"
				return {"ok": true, "reason": "recording step 2"}
			"learn_record_finish":
				if learn == null:
					return {"ok": false, "reason": "nothing is being recorded"}
				learn["state"] = "finished"
				return {"ok": true, "reason": "1 steps recorded · what is this called?"}
			"learn_record_save":
				if String(args.get("name", "")).strip_edges() == "":
					return {"ok": false, "reason": "a skill needs a name"}
				learn = null
				return {"ok": true, "reason": "saved %s: 1 steps (body)" % String(args.get("name", ""))}
			"learn_try":
				if learn == null or not bool(learn.get("explicit", false)):
					return {"ok": false, "reason": "nothing is being shown: open a sense first"}
				if bool(learn.armed):
					return {"ok": false, "reason": "the try is open: do it now"}
				learn["armed"] = true
				learn["armed_s"] = 6.0
				return {"ok": true, "reason": "do it now", "n": (learn["tries"] as Array).size() + 1}
			"teach_practice_start":
				teach = {"skill": String(args.get("skill", "")), "step": 1, "steps": 2, "match": null, "held_s": 0.0, "why": "not enough rows yet (3 of 16)"}
				return {"ok": true, "reason": "step 1 of 2: %s" % String(args.get("skill", ""))}
			"teach_practice_done":
				return {"ok": false, "reason": "not yet: no live match (not enough rows yet (3 of 16))"}
			"link_request":
				return {"ok": false, "reason": "not linked yet: hexy-b2 near 4 s of 10", "linked": false}
		return {"ok": true, "reason": "ok: " + id}

	## (gd2) One example caught by an auto draft (practice.gd _auto_row); the third
	## closes the catching (actions.gd _auto_learn_step's finish).
	func catch_example(len_ms: int) -> void:
		if learn == null or not bool(learn.get("auto", false)):
			return
		var ex: Array = learn["examples"]
		ex.append({"n": ex.size() + 1, "len_ms": len_ms, "trace": [0.0, 0.2, 0.6, 0.9, 0.5, 0.1, 0.0]})
		learn["steps"] = ex.size()
		if ex.size() >= int(learn["needed"]):
			learn["gate"] = "full"
			learn["state"] = "finished"

	## (gd5) The armed try ends (practice.gd _try_end): ok = one more example (the third
	## closes the catching), else its why.
	func end_try(ok: bool, before: float, after: float, unit: String, why: String = "") -> void:
		if learn == null or not bool(learn.get("explicit", false)):
			return
		var tries: Array = learn["tries"]
		tries.append({"n": tries.size() + 1, "ok": ok, "why": why, "before": before, "after": after, "unit": unit, "sense": "body", "input": String(learn.input)})
		learn["armed"] = false
		learn["armed_s"] = 0.0
		if ok:
			catch_example(1200)

	func tick_fields(body: float) -> Dictionary:
		var skill: Dictionary = {"id": "skill-1", "name": "wave", "need": null, "line": null, "steps": 2, "senses": ["body"], "at_ms": 0, "available": true, "why": null}
		return {
			"human_signals": [null, null, {"value": body, "source": "live_body", "at_ms": 0}, null, null, {"value": 0.0, "source": "prompt", "at_ms": 0}],
			"human_why": ["no camera reader in this build (motion in view is not read)", "the microphone is not allowed yet (Allow all)", null,
				"no location source: the ixloc plugin is not in this build", "unknown: not granted, and no Allow all tap on record (Allow all is on 01)", null],
			"frame": {"place": null, "time": {"t_ms": 0}, "body": {"moving": body >= 0.5, "level": body, "source": "live_body"}},
			"grants": {"sight": null, "place": null, "sound": false, "body": true, "people": false, "prompt": true},
			"permissions": {"sight": "no reader", "sound": "unknown", "body": "built in", "place": "no reader", "people": "unknown", "prompt": "built in"},
			"allow_all": {"due": true, "text": "Let Hexy sense: motion, compass, coarse place",
				"line2": "the microphone is used only during a sound skill or a shared act", "accept": "Allow all"},
			"sensed": [], "learn": learn, "teach": teach, "skills": [skill], "records": [skill.duplicate()],
			"packs": {"voice": "absent: the native voice plugin (ixmnn) is not in this build", "brain": "absent: no ffbrain-flywire-v1 on this device; no download in this build"},
			"peers": [{"id": "fab-b2", "name": "hexy-b2", "ring": "room", "bearing": null, "hexagram": 9, "d": 2, "linked": true, "near_s": 12.0}] if mesh_on else null,
			"events": [{"id": "t-1", "dir": "in", "item": "stretch", "peer": "fab-b2", "peer_name": "hexy-b2", "state": "offered"}] if mesh_on else [],
			"mesh": {"state": "on" if mesh_on else "absent", "why": null if mesh_on else "unknown: not granted, and no Allow all tap on record (Allow all is on 01)", "allow": not mesh_on},
			"receipts_count": 2,
		}


class FakeRing:
	extends RefCounted
	var calls: Array = []
	var ok: bool = true

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": ok, "reason": "" if ok else "busy: " + id}


## A config drawer double: the rows 08 shows as sliders and switches
## (row(key) -> {} when it has none, get_value(key)).
class FakeConfig:
	extends RefCounted
	var rows: Dictionary = {
		"mesh.link_after_s": {"type": "int", "min": 2.0, "max": 30.0, "step": 1.0},
		"mesh.q6_on_wire": {"type": "bool"},
		"acts.body_hold_s": {"type": "int", "min": 5.0, "max": 120.0, "step": 5.0},
		"reduce motion": {"type": "bool"},
	}
	var values: Dictionary = {"mesh.link_after_s": 10, "mesh.q6_on_wire": true, "acts.body_hold_s": 30, "reduce motion": false}

	func row(key: String) -> Dictionary:
		return rows.get(key, {})

	func get_value(key: String) -> Variant:
		return values.get(key)


## The tick of a ring that has nothing: every field absent.
static func nothing() -> Dictionary:
	return {"X": null, "H": null, "d": null, "k": null, "moving": null, "becoming": null, "geodesic": null,
		"name_X": null, "number_X": null, "name_H": null, "number_H": null,
		"needs": [null, null, null, null, null, null], "fed": [null, null, null, null, null, null], "tier": null,
		"human_lines": [null, null, null, null, null, null], "human_signals": [null, null, null, null, null, null],
		"human_theta": 0.5, "line": NO_VOICE, "card": null, "voice_available": false, "voice_why": "no runtime",
		"voice_tier": null, "mesh_available": false, "receipts_count": 0}
