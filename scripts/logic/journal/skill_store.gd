extends RefCounted
## (s7 actions, slice 4) THE SKILL RECORDS, on disk. One JSON array (SafeWrite:
## tmp + verify + rename, .bak kept) of the skills a person taught and saved
## -- "a named record in memory" (interface states[n=4].output). Each row:
##   {id, name, senses: [...], channels, samples, steps,
##    step_seconds: [...], at_ms (wall clock), columns: [the brain's step
##    columns, FlySkillMemory.export_skill records]}
## (gd3) and, additive, this phone's own `trigger` {then, seen, yes, no, score}: what
## the skill triggers when the watcher sees it (actions.gd); a record without it
## triggers nothing. It is never shared (skill_exchange drops it).
## Nothing is kept without the person's yes (states[n=4].unique): a row is
## written only by add(), which the shell calls on learn_record_save. add() reports
## a write that did not reach the disk and keeps nothing (design review C12:
## a failed save stays unsaved).

const SafeWriteScript := preload("res://scripts/logic/journal/safe_write.gd")
const DEFAULT_PATH := "user://skills.json"

var path: String = DEFAULT_PATH
var records: Array = []


func _init(p: String = DEFAULT_PATH) -> void:
	path = p


func load_records() -> bool:
	records = []
	if not FileAccess.file_exists(path) and not FileAccess.file_exists(path + ".bak"):
		return true
	var got: Dictionary = SafeWriteScript.read_json(path)
	if not bool(got.get("ok", false)) or not (got.get("value") is Array):
		return false
	var legacy: bool = false
	for r in got["value"]:
		if r is Dictionary and String((r as Dictionary).get("id", "")) != "":
			legacy = legacy or (r as Dictionary).has("need") or (r as Dictionary).has("line")
			records.append(_without_tags(r as Dictionary))
	if legacy and not SafeWriteScript.write_json(path, records):
		return false
	return true


## {ok, reason}. A name already taken is refused (a skill is found by name).
func add(rec: Dictionary) -> Dictionary:
	var name: String = String(rec.get("name", "")).strip_edges()
	if name == "":
		return {"ok": false, "reason": "a skill needs a name"}
	if not by_name(name).is_empty():
		return {"ok": false, "reason": "'%s' is already a skill" % name}
	records.append(_without_tags(rec))
	if not SafeWriteScript.write_json(path, records):
		records.pop_back()
		return {"ok": false, "reason": "the skill could not be written: unsaved"}
	return {"ok": true, "reason": "saved"}


## (gd3) Fields of one record changed in place (the watcher's trigger, an answered
## window's column): kept only when the write reaches the disk, else the record
## stays as it was. The name is not one of them (a skill is found by name). -> bool.
func update(id: String, fields: Dictionary) -> bool:
	if fields.has("name") or fields.has("id"):
		return false
	for i in range(records.size()):
		if String((records[i] as Dictionary).get("id", "")) == id:
			var was: Dictionary = (records[i] as Dictionary).duplicate(true)
			for k in fields:
				(records[i] as Dictionary)[k] = fields[k]
			if SafeWriteScript.write_json(path, records):
				return true
			records[i] = was
			return false
	return false


func remove(id: String) -> bool:
	for i in range(records.size()):
		if String((records[i] as Dictionary).get("id", "")) == id:
			var gone: Variant = records[i]
			records.remove_at(i)
			if SafeWriteScript.write_json(path, records):
				return true
			records.insert(i, gone)
			return false
	return false


func by_name(name: String) -> Dictionary:
	var want: String = name.strip_edges().to_lower()
	for r in records:
		if String((r as Dictionary).get("name", "")).to_lower() == want:
			return r as Dictionary
	return {}


func by_id(id: String) -> Dictionary:
	for r in records:
		if String((r as Dictionary).get("id", "")) == id:
			return r as Dictionary
	return {}


static func _without_tags(rec: Dictionary) -> Dictionary:
	var row: Dictionary = rec.duplicate(true)
	row.erase("need")
	row.erase("line")
	return row
