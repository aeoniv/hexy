extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (s7 actions, slice 4) LEARN AND TEACH: the two practice loops over the
## skill facade (skills.gd), on the ring's clock. Brain only: the live rows
## are handed in by the shell (senses), the saved records go out to the
## shell (journal). interface.json states[n=4] (Learn) and states[n=3]
## (Teach); sequences.mmd 04 Learn, 03 Teach; design review C12.
##
## A ROW is the live senses' {t_ms, motion: [6] | null, sound: float | null}.
## A skill's senses are "body" (the six motion channels) and/or "sound" (the
## mic level), in that order -- the channels the row vector carries.
##
## LEARN (a draft until the person says yes):
##   start(need, senses)  recording; refused for an unknown need, no sense
##                        live, no brain pack, or a draft already open
##   pause / resume       "pauses cut steps": a pause closes the step
##   finish               stops recording; refused when no step was recorded
##   save(name)           Skill.record -> the record for the journal; refused
##                        with no name, a step too short, a step that formed
##                        no code; the draft stays (retry or discard) on any
##                        refusal (C12: a failed save stays unsaved)
##   discard              the draft is dropped, nothing kept
## A sense that missed a row while recording is dropped from the skill; if
## none is left on every row the save is refused.
##
## TEACH (practice a saved skill, step by step):
##   start(record)        refused when the brain does not hold it or a sense
##                        it needs is not live
##   each tick            the last T rows, fresh and contiguous, carrying the
##                        skill's senses -> Skill.match = s; s >= 0.7 starts or
##                        continues the hold; anything else (lower s, a stale
##                        or broken window, a missing sense) RESETS it
##   done                 passes the step only while the hold has lasted
##                        >= 2 s on a fresh score; else refused with the
##                        match and the hold so far ("not yet, match 0.4")
##   skip                 next step, no credit
## The last step passed with no step skipped is a COMPLETION: {skill, name,
## senses, steps, match, held_s, completion_id} for the shell to commit and
## feed reward. A skill names no line. A skipped step means no completion.

const SkillsScript = preload("res://scripts/logic/brain/skills.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")

## A window is fresh when its last row is this recent, and contiguous when
## no two rows are further apart than this.
const FRESH_MS: int = 500
const MAX_ROW_GAP_MS: int = 250
## The most rows one recording keeps (5 min at 16 Hz).
const MAX_ROWS: int = 4800

var skills = SkillsScript.new()

var _draft: Dictionary = {}
var _teach: Dictionary = {}


# -- helpers --------------------------------------------------------------------

static func need_line(need: String) -> int:
	var line: int = CharacterScript.NEED_NAMES.find(need) + 1
	# Recorded skill tags survive D26; completing any skill now feeds reward.
	if line == 0:
		line = Spine.LINE_LABELS.find(need) + 1
	return line


## The senses this row carries, in channel order.
static func row_senses(row: Dictionary) -> Array:
	var out: Array = []
	if row.get("motion") is Array and (row.get("motion") as Array).size() == 6:
		out.append("body")
	if row.get("sound") != null:
		out.append("sound")
	return out


static func channels_of(senses: Array) -> int:
	return (6 if senses.has("body") else 0) + (1 if senses.has("sound") else 0)


## The row as the skill's channel vector, or an empty array when a sense is missing.
static func vector_of(row: Dictionary, senses: Array) -> PackedFloat32Array:
	var v: PackedFloat32Array = PackedFloat32Array()
	if senses.has("body"):
		if not (row.get("motion") is Array) or (row.get("motion") as Array).size() != 6:
			return PackedFloat32Array()
		for x in row["motion"]:
			v.append(float(x))
	if senses.has("sound"):
		if row.get("sound") == null:
			return PackedFloat32Array()
		v.append(float(row["sound"]))
	return v


# -- learn ----------------------------------------------------------------------

func learn_record_start(need: String, live_senses: Array, wanted: Array, now_ms: int) -> Dictionary:
	if not _draft.is_empty():
		return {"ok": false, "reason": "a recording is already open: finish, save or discard it first"}
	if need != "" and need_line(need) <= 0:
		return {"ok": false, "reason": "no such need '%s' (body, food, breath, rest, focus, connection)" % need}
	var senses: Array = []
	for s in ["body", "sound"]:
		if live_senses.has(s) and (wanted.is_empty() or wanted.has(s)):
			senses.append(s)
	if senses.is_empty():
		return {"ok": false, "reason": "nothing to record: no sense is reading now (Allow all)"}
	var av: Dictionary = skills.available()
	if not bool(av.ok):
		return {"ok": false, "reason": String(av.reason)}
	_draft = {"state": "recording", "need": (need if need != "" else null), "line": maxi(0, need_line(need)), "senses": senses,
		"rows": [], "steps": [], "seg_from": 0, "elapsed_ms": 0, "seg_ms": now_ms}
	return {"ok": true, "reason": "recording (%s)" % ", ".join(PackedStringArray(senses))}


## One live row while recording; ignored otherwise.
func learn_row(row: Dictionary) -> void:
	if _draft.is_empty() or String(_draft["state"]) != "recording":
		return
	var rows: Array = _draft["rows"]
	if rows.size() < MAX_ROWS:
		rows.append(row)


func _close_step(now_ms: int) -> void:
	var rows: Array = _draft["rows"]
	var from: int = int(_draft["seg_from"])
	if rows.size() > from:
		(_draft["steps"] as Array).append([from, rows.size()])
	_draft["seg_from"] = rows.size()
	_draft["elapsed_ms"] = int(_draft["elapsed_ms"]) + maxi(0, now_ms - int(_draft["seg_ms"]))


func learn_record_pause(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) != "recording":
		return {"ok": false, "reason": "not recording"}
	_close_step(now_ms)
	_draft["state"] = "paused"
	return {"ok": true, "reason": "paused: step %d cut" % (_draft["steps"] as Array).size()}


func learn_record_resume(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) != "paused":
		return {"ok": false, "reason": "not paused"}
	_draft["state"] = "recording"
	_draft["seg_ms"] = now_ms
	return {"ok": true, "reason": "recording step %d" % ((_draft["steps"] as Array).size() + 1)}


func learn_record_finish(now_ms: int) -> Dictionary:
	if _draft.is_empty() or String(_draft["state"]) == "finished":
		return {"ok": false, "reason": "nothing is being recorded"}
	if String(_draft["state"]) == "recording":
		_close_step(now_ms)
	_draft["state"] = "finished"
	if (_draft["steps"] as Array).is_empty():
		return {"ok": false, "reason": "nothing recorded: no sense row arrived while recording", "state": "finished"}
	return {"ok": true, "reason": "%d steps recorded · what is this called?" % (_draft["steps"] as Array).size()}


## {ok, reason, record?}. record is what the journal keeps.
func learn_record_save(name: String, id: String, wall_ms: int) -> Dictionary:
	if _draft.is_empty():
		return {"ok": false, "reason": "nothing recorded to save"}
	if String(_draft["state"]) != "finished":
		return {"ok": false, "reason": "finish the recording first"}
	if name.strip_edges() == "":
		return {"ok": false, "reason": "a skill needs a name"}
	var rows: Array = _draft["rows"]
	var senses: Array = []
	for s in _draft["senses"]:
		var everywhere: bool = not rows.is_empty()
		for r in rows:
			if not row_senses(r as Dictionary).has(s):
				everywhere = false
				break
		if everywhere:
			senses.append(s)
	if senses.is_empty():
		return {"ok": false, "reason": "no sense read on every row of the recording: nothing to keep"}
	var channels: int = channels_of(senses)
	var steps: Array = []
	var seconds: Array = []
	for seg in _draft["steps"]:
		var vecs: Array = []
		for i in range(int(seg[0]), int(seg[1])):
			vecs.append(vector_of(rows[i] as Dictionary, senses))
		steps.append(vecs)
		seconds.append(float(vecs.size()) / SkillsScript.RATE_HZ)
	if steps.is_empty():
		return {"ok": false, "reason": "nothing recorded to save"}
	var need_tag: String = "" if _draft["need"] == null else String(_draft["need"])
	var taught: Dictionary = skills.record(id, steps, channels, need_tag)
	if not bool(taught.ok):
		return {"ok": false, "reason": String(taught.reason)}
	if need_tag == "":
		# No need was named: the saved columns carry no need key at all (absence, not "").
		for col in taught.columns:
			(col as Dictionary).erase("need")
	var rec: Dictionary = {
		"id": id, "name": name.strip_edges(),
		"senses": senses, "channels": channels, "samples": SkillsScript.SAMPLES, "steps": steps.size(),
		"step_seconds": seconds, "at_ms": wall_ms, "columns": taught.columns,
	}
	return {"ok": true, "reason": "saved %s: %d steps (%s)" % [rec.name, steps.size(), ", ".join(PackedStringArray(senses))],
		"record": rec, "draft_samples": rows.size()}


## The journal kept the record: the draft is done.
func learn_saved() -> void:
	_draft = {}


## The journal could not keep it: the brain forgets the columns, the draft stays.
func learn_unsaved(rec: Dictionary) -> void:
	skills.forget(String(rec.get("id", "")), int(rec.get("steps", 0)), int(rec.get("channels", 0)))


func learn_record_discard() -> Dictionary:
	if _draft.is_empty():
		return {"ok": false, "reason": "nothing to discard"}
	_draft = {}
	return {"ok": true, "reason": "discarded"}


## {state, need, elapsed_s, senses, steps} or null when no draft is open.
func learn_state(now_ms: int) -> Variant:
	if _draft.is_empty():
		return null
	var elapsed: int = int(_draft["elapsed_ms"])
	if String(_draft["state"]) == "recording":
		elapsed += maxi(0, now_ms - int(_draft["seg_ms"]))
	var steps: int = (_draft["steps"] as Array).size()
	if String(_draft["state"]) == "recording":
		steps += 1
	return {"state": String(_draft["state"]), "need": _draft["need"], "elapsed_s": float(elapsed) / 1000.0,
		"senses": (_draft["senses"] as Array).duplicate(), "steps": steps}


# -- teach ----------------------------------------------------------------------

func teach_practice_start(rec: Dictionary, live_senses: Array, now_ms: int, wall_ms: int) -> Dictionary:
	if rec.is_empty():
		return {"ok": false, "reason": "no such skill"}
	if not _teach.is_empty():
		return {"ok": false, "reason": "already practising %s: done or skip its steps first" % String(_teach["name"])}
	var senses: Array = rec.get("senses", []) as Array
	for s in senses:
		if not live_senses.has(s):
			return {"ok": false, "reason": "%s needs %s, and %s is not reading now" % [String(rec.name), String(s), String(s)]}
	var channels: int = int(rec.get("channels", 0))
	var held: Dictionary = skills.holds(String(rec.id), int(rec.get("steps", 0)), channels)
	if not bool(held.ok):
		return {"ok": false, "reason": String(held.reason)}
	_teach = {"id": String(rec.id), "name": String(rec.name),
		"senses": senses.duplicate(), "channels": channels, "steps": int(rec.steps), "step": 0,
		"s": null, "scored_ms": -1, "hold_from": -1, "credited": [], "skipped": [], "why": "no window yet",
		"wall_from": wall_ms, "from_ms": now_ms}
	return {"ok": true, "reason": "step 1 of %d: %s" % [int(rec.steps), String(rec.name)]}


## The last T rows of `rows` as a window for the skill's senses, or a reason.
func window_of(rows: Array, senses: Array, now_ms: int) -> Dictionary:
	var n: int = SkillsScript.SAMPLES
	if rows.size() < n:
		return {"why": "not enough rows yet (%d of %d)" % [rows.size(), n]}
	var tail: Array = rows.slice(rows.size() - n)
	if now_ms - int((tail[n - 1] as Dictionary)["t_ms"]) > FRESH_MS:
		return {"why": "the window is stale"}
	var vecs: Array = []
	var prev: int = -1
	for r in tail:
		var t: int = int((r as Dictionary)["t_ms"])
		if prev >= 0 and t - prev > MAX_ROW_GAP_MS:
			return {"why": "the window has a gap"}
		prev = t
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.is_empty():
			return {"why": "a sense dropped out of the window"}
		vecs.append(v)
	return {"window": SkillsScript.window_at(vecs, 0, channels_of(senses)),
		"from_t": int((tail[0] as Dictionary)["t_ms"]), "to_t": int((tail[n - 1] as Dictionary)["t_ms"])}


## One tick of practice over the live rows.
func teach_tick(rows: Array, now_ms: int) -> void:
	if _teach.is_empty():
		return
	var w: Dictionary = window_of(rows, _teach["senses"] as Array, now_ms)
	if not w.has("window"):
		_teach["s"] = null
		_teach["hold_from"] = -1
		_teach["why"] = String(w["why"])
		return
	var m: Dictionary = skills.match_step(String(_teach["id"]), int(_teach["step"]), w["window"], int(_teach["channels"]))
	if not bool(m.ok):
		_teach["s"] = null
		_teach["hold_from"] = -1
		_teach["why"] = String(m.reason)
		return
	var s: float = float(m.s)
	var prev_end: int = int(_teach["scored_ms"])
	_teach["s"] = s
	_teach["scored_ms"] = int(w["to_t"])
	_teach["why"] = ""
	# THE HOLD IS MEASURED IN ROWS: it runs from the last row of the first
	# passing window to the last row of this one, and continues only when this
	# window reaches back over the previous one's end (one contiguous run of
	# rows, every window of it passing); otherwise it starts again here.
	if s >= SkillsScript.PASS_S:
		if int(_teach["hold_from"]) < 0 or prev_end < 0 or int(w["from_t"]) > prev_end:
			_teach["hold_from"] = int(w["to_t"])
	else:
		_teach["hold_from"] = -1


func _held_s(now_ms: int) -> float:
	if _teach.is_empty() or int(_teach["hold_from"]) < 0:
		return 0.0
	return float(int(_teach["scored_ms"]) - int(_teach["hold_from"])) / 1000.0


func teach_practice_done(now_ms: int) -> Dictionary:
	if _teach.is_empty():
		return {"ok": false, "reason": "not practising"}
	var fresh: bool = int(_teach["scored_ms"]) >= 0 and now_ms - int(_teach["scored_ms"]) <= 1500 + FRESH_MS
	var held: float = _held_s(now_ms)
	if _teach["s"] == null or not fresh:
		return {"ok": false, "reason": "not yet: no live match (%s)" % String(_teach["why"])}
	if held < SkillsScript.PASS_HOLD_S:
		return {"ok": false, "reason": "not yet, match %.1f, held %.1f s of %.0f" % [float(_teach["s"]), held, SkillsScript.PASS_HOLD_S],
			"match": float(_teach["s"]), "held_s": held}
	(_teach["credited"] as Array).append(int(_teach["step"]))
	return _next(now_ms, "%s: %d of %d" % [String(_teach["name"]), int(_teach["step"]) + 1, int(_teach["steps"])],
		float(_teach["s"]), held)


func teach_practice_skip(now_ms: int) -> Dictionary:
	if _teach.is_empty():
		return {"ok": false, "reason": "not practising"}
	(_teach["skipped"] as Array).append(int(_teach["step"]))
	return _next(now_ms, "skipped step %d of %d: no credit" % [int(_teach["step"]) + 1, int(_teach["steps"])], -1.0, 0.0)


func _next(now_ms: int, reason: String, s: float, held: float) -> Dictionary:
	_teach["step"] = int(_teach["step"]) + 1
	_teach["hold_from"] = -1
	_teach["s"] = null
	_teach["scored_ms"] = -1
	if int(_teach["step"]) < int(_teach["steps"]):
		return {"ok": true, "reason": reason}
	var done: Dictionary = _teach
	_teach = {}
	if not (done["skipped"] as Array).is_empty():
		return {"ok": true, "reason": reason + " · finished without credit (%d skipped)" % (done["skipped"] as Array).size(),
			"finished": true}
	return {"ok": true, "reason": reason, "finished": true, "completion": {
		"skill": String(done["id"]), "name": String(done["name"]),
		"senses": done["senses"], "steps": int(done["steps"]),
		"match": s, "held_s": held, "from_ms": int(done["from_ms"]), "to_ms": now_ms,
		"completion_id": "teach:%s:%d" % [String(done["id"]), int(done["wall_from"])]}}


## Saved completion ids from the old Learn name still identify the same practice.
static func completion_aliases(id: String) -> PackedStringArray:
	if id.begins_with("teach:"):
		return PackedStringArray([id, "learn:" + id.substr(6)])
	if id.begins_with("learn:"):
		return PackedStringArray([id, "teach:" + id.substr(6)])
	return PackedStringArray([id])


## (t9) Where practice stands: {id, step (0-based), channels, senses}, or {} when not practising.
func teach_at() -> Dictionary:
	if _teach.is_empty():
		return {}
	return {"id": String(_teach["id"]), "step": int(_teach["step"]), "channels": int(_teach["channels"]),
		"senses": (_teach["senses"] as Array).duplicate()}


## The last SAMPLES rows of `rows` as one lane per channel of `senses`, each value
## placed on a demo's lanes (mid and span from SkillsScript.demo_of), 0.5 the mid.
## Fewer rows than that give shorter lanes; a row missing a sense ends the lane there.
static func lanes_of(rows: Array, senses: Array, mid: Array, span: Array) -> Array:
	var lanes: Array = []
	for c in range(mid.size()):
		lanes.append([])
	var tail: Array = rows.slice(maxi(0, rows.size() - SkillsScript.SAMPLES))
	for r in tail:
		var v: PackedFloat32Array = vector_of(r as Dictionary, senses)
		if v.size() != mid.size():
			continue
		for c in range(mid.size()):
			(lanes[c] as Array).append(0.5 + (float(v[c]) - float(mid[c])) / float(span[c]))
	return lanes


## {skill, step, steps, match, held_s, why} or null when not practising.
func teach_state(now_ms: int) -> Variant:
	if _teach.is_empty():
		return null
	return {"skill": String(_teach["name"]), "step": int(_teach["step"]) + 1, "steps": int(_teach["steps"]),
		"match": _teach["s"], "held_s": _held_s(now_ms), "why": String(_teach["why"]) if _teach["s"] == null else null}
