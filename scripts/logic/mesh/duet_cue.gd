class_name DuetCue
extends RefCounted
## A portable reference to one local lesson recognition. No window or weights
## cross the wire. The session issues this after scoring its bound local lesson.

## PORT CUT (s3 mesh): HANDED IN. The frozen file preloaded
## scripts/core/learning/teaching_support.gd for validate_skill_name and typed
## the lesson SkillLesson (scripts/core/learning/skill_lesson.gd) -- brain's
## memory corner, not mesh and not ported. The name rule is handed in by the
## shell (scripts/integration/hand_ins.gd) as any script answering
## `validate_skill_name(raw) -> String` ("" = valid), read at call time; the
## lesson is duck-typed (consent_granted, confirmed_skill_name, exemplar_count,
## revision, last_scored_ms, skill_id). With no rule handed in no name can be
## checked, so no learned cue is minted (from_lesson answers {}) and none is
## accepted (validate answers false); plain string cues are untouched.
static var name_rule: Script = null
const VERSION := "hexy/duet-cue/1"
const MAX_ID_LENGTH := 128
const MAX_EXACT_INTEGER := 9007199254740991.0


static func from_lesson(lesson: Object, score: Dictionary, t_ns: int) -> Dictionary:
	if not is_instance_valid(lesson) or not lesson.consent_granted():
		return {}
	var name: String = String(lesson.confirmed_skill_name())
	if name != name.strip_edges() or _name_error(name) != "" \
			or lesson.exemplar_count() < 1:
		return {}
	if typeof(score.get("ok")) != TYPE_BOOL or not bool(score["ok"]):
		return {}
	if String(score.get("verdict", "")) != "recognized":
		return {}
	if not _positive_integer(score.get("revision", null)):
		return {}
	if int(score["revision"]) != int(lesson.revision()):
		return {}
	var raw_s: Variant = score.get("s", null)
	if not _valid_score(raw_s):
		return {}
	var scored_ms: int = int(lesson.last_scored_ms())
	if scored_ms < 1:
		return {}
	var cue := {
		"v": VERSION,
		"skill_id": lesson.skill_id,
		"name": name,
		"revision": lesson.revision(),
		"consent": true,
		"recognition": {
			"verdict": "recognized",
			"s": float(raw_s),
			"t_ns": t_ns,
			"scored_ms": scored_ms,
		},
	}
	return cue if validate(cue) else {}


static func validate(cue: Dictionary) -> bool:
	if cue.size() != 6 or not cue.has("v") or not cue.has("skill_id") \
			or not cue.has("name") or not cue.has("revision") \
			or not cue.has("consent") or not cue.has("recognition"):
		return false
	if typeof(cue["v"]) != TYPE_STRING or cue["v"] != VERSION:
		return false
	if not _valid_text(cue["skill_id"], MAX_ID_LENGTH):
		return false
	if typeof(cue["name"]) != TYPE_STRING or String(cue["name"]) != String(cue["name"]).strip_edges() \
			or _name_error(cue["name"]) != "":
		return false
	if typeof(cue["consent"]) != TYPE_BOOL or not bool(cue["consent"]):
		return false
	if not _positive_integer(cue["revision"]):
		return false
	if typeof(cue["recognition"]) != TYPE_DICTIONARY:
		return false
	var event: Dictionary = cue["recognition"]
	if event.size() != 4 or not event.has("verdict") or not event.has("s") \
			or not event.has("t_ns") or not event.has("scored_ms"):
		return false
	if typeof(event["verdict"]) != TYPE_STRING or event["verdict"] != "recognized":
		return false
	return _valid_score(event["s"]) and _positive_integer(event["t_ns"]) \
		and _positive_integer(event["scored_ms"])


## The handed-in name rule's verdict, or a refusal when none is handed in.
static func _name_error(raw: Variant) -> String:
	if name_rule == null:
		return "no skill-name rule handed in"
	return String(name_rule.validate_skill_name(raw))


static func _valid_text(value: Variant, maximum: int) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var entry: String = value
	return not entry.is_empty() and entry.length() <= maximum \
		and entry == entry.strip_edges()


static func _positive_integer(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) \
		and number >= 1.0 and number <= MAX_EXACT_INTEGER \
		and number == floor(number)


static func _valid_score(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	var number := float(value)
	return not is_nan(number) and not is_inf(number) \
		and number >= 0.0 and number <= 1.0
