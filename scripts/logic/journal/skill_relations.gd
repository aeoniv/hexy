extends RefCounted

## A counted skill is identified by peer, direction and the original skill id.
## The learner's brain calls recognised() through SkillExchange once it really
## recognises a received skill in practice. Replays never increase a count.
const SafeWrite := preload("res://scripts/logic/journal/safe_write.gd")
## Face names describe the direction; stored receipt keys keep their original bytes.
const LEARN_RECORDED: String = "taught"
const TEACH_PRACTISED: String = "learned"
const DEFAULT_PATH := "user://skill_relations.json"

var path: String
var _seen: Dictionary = {}


func _init(p_path: String = DEFAULT_PATH) -> void:
	path = p_path


func load_records() -> bool:
	var got: Dictionary = SafeWrite.read_json(path)
	if not bool(got.get("ok", false)):
		return not FileAccess.file_exists(path)
	if not got.get("value") is Dictionary:
		return false
	_seen = (got.value as Dictionary).duplicate(true)
	return true


func recognised(peer: String, skill_id: String, direction: String) -> bool:
	if peer == "" or skill_id == "" or not direction in [LEARN_RECORDED, TEACH_PRACTISED]:
		return false
	var key: String = "%s:%s:%s" % [direction, peer, skill_id]
	if _seen.has(key):
		return false
	_seen[key] = true
	if not SafeWrite.write_json(path, _seen):
		_seen.erase(key)
		return false
	return true


func has_recognition(peer: String, skill_id: String, direction: String) -> bool:
	return _seen.has("%s:%s:%s" % [direction, peer, skill_id])


func acknowledged(peer: String, skill_id: String) -> bool:
	return _seen.has("ack:%s:%s" % [peer, skill_id])


func acknowledge(peer: String, skill_id: String) -> bool:
	var key: String = "ack:%s:%s" % [peer, skill_id]
	if _seen.has(key):
		return true
	_seen[key] = true
	if not SafeWrite.write_json(path, _seen):
		_seen.erase(key)
		return false
	return true


## (t9) How many Hexys have recognised my skill `skill_id` in practice: the
## teacher side's receipts ("taught:<peer>:<skill id>"), one per learner.
func learners_of(skill_id: String) -> int:
	var n: int = 0
	if skill_id == "":
		return n
	for key: String in _seen:
		if key.begins_with(LEARN_RECORDED + ":") and key.ends_with(":" + skill_id):
			n += 1
	return n


func counts(peer: String) -> Dictionary:
	var out := {"taught": 0, "learned": 0}
	for key: String in _seen:
		if key.begins_with(LEARN_RECORDED + ":" + peer + ":"):
			out.taught += 1
		elif key.begins_with(TEACH_PRACTISED + ":" + peer + ":"):
			out.learned += 1
	return out
