extends RefCounted
## 03 LEARN, replay a skill: the view (the empty ring, the skills, the one being
## practised), the taps and the Done / Skip card of the third state. Moved
## whole out of the screen model (wire-s): no state of its own, every function
## takes the host model `m`.

## The records' absent line (extras.ts FACES, interface.honesty.absent).
const NO_RECORDS: String = "nothing taught yet — show me something"

## The tap ids this face answers (the model sends each id to the one file that
## lists it). "ring" is not listed: with a "ring" key it is 05's ring tap and
## goes to connect.gd; without one it is the progress of 03 and the model sends
## it here (face_of_tap).
const TAPS: PackedStringArray = ["skill", "learn_done", "learn_skip", "dot", "match"]
## The card kinds whose accept / dismiss this face answers.
const CARDS: PackedStringArray = ["step"]


## 03 match: nothing taught -> the empty ring + Teach; skills -> the list to
## start one; practising -> skill · step i/n, match, held, Done and Skip.
static func view(m: Object) -> Dictionary:
	var skills: Array = m._list("skills")
	var learn: Variant = m.tick.get("learn")
	if not (learn is Dictionary) and skills.is_empty():
		return {"kind": "match", "absent": true, "line": NO_RECORDS, "button": "Teach", "jump": 4, "why": m.GAPS["memory"]}
	if learn is Dictionary:
		var l: Dictionary = learn
		var steps: int = maxi(1, int(l.get("steps", 1)))
		var mt: Variant = l.get("match")
		return {"kind": "match", "absent": false, "practising": true, "name": String(l.get("skill", "")), "steps": steps,
			"step": clampi(int(l.get("step", 1)), 1, steps), "done": clampi(int(l.get("step", 1)) - 1, 0, steps),
			"match": null if mt == null else clampf(float(mt), 0.0, 1.0), "held_s": float(l.get("held_s", 0.0)),
			"why": l.get("why"), "skills": skills}
	return {"kind": "match", "absent": false, "practising": false, "skills": skills}


## 03 has no card of its own: its state's card (Done / Skip) is the shell's generic one.
static func card(_m: Object) -> Dictionary:
	return {}


## The card's Accept for kind "step": Done. True = the card folds.
static func accept(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("learn_done", {}, "", now_ms)
	return true


## The card's Dismiss for kind "step": Skip. True = the card folds.
static func dismiss(m: Object, c: Dictionary, now_ms: int) -> bool:
	match String(c["kind"]):
		"step":
			return m._do("learn_skip", {}, "", now_ms)
	return true


## One tap of this face's ids; `v` is the view of the current state.
static func tap(m: Object, a: Dictionary, v: Dictionary, now_ms: int) -> Dictionary:
	match String(a.get("do", "")):
		"skill":
			var row: Dictionary = a.get("row", {})
			if row.get("available") == false:
				m.say("%s: — (%s)" % [row.get("name", ""), str(row.get("why", ""))], now_ms)
			else:
				m._do_reason("learn_start", {"skill": String(row.get("name", ""))}, now_ms)
		"learn_done":
			m._do_reason("learn_done", {}, now_ms)
		"learn_skip":
			m._do_reason("learn_skip", {}, now_ms)
		"dot":
			var i: int = int(a["i"])
			var done: int = int(v.get("done", 0))
			m.say("step %d %s" % [i + 1, "done" if i < done else ("now" if i == done else "later")], now_ms)
		"match":
			var why: Variant = v.get("why")
			m.say("match = PAM − PPL1 on the KC code; pass ≥ 0.7 for 2 s" + (" — %s" % str(why) if why != null else ""), now_ms)
		"ring":
			m.say("%s: step %d of %d" % [v.get("name", ""), int(v.get("step", 0)), int(v.get("steps", 0))], now_ms)
	return {}
