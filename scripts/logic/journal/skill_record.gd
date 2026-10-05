extends RefCounted

## The share gate used by the exchange and by the wiring slice on arrival.
## Old need/line tags have no meaning for a saved skill.
static func check(rec: Dictionary) -> String:
	var senses: Variant = rec.get("senses", null)
	if not senses is Array or (senses as Array).is_empty():
		return "no senses"
	var channels: int = 0
	var seen: Dictionary = {}
	for sense: Variant in senses:
		var name: String = String(sense)
		if seen.has(name) or not name in ["body", "sound"]:
			return "unknown or repeated sense '%s'" % name
		seen[name] = true
		channels += 6 if name == "body" else 1
	if int(rec.get("channels", 0)) != channels:
		return "channels do not match senses"
	var steps: int = int(rec.get("steps", 0))
	if steps < 1 or steps > 16:
		return "invalid steps"
	var columns: Variant = rec.get("columns", null)
	if not columns is Array or (columns as Array).size() != steps:
		return "steps and columns disagree"
	for value: Variant in columns:
		if not value is Dictionary:
			return "a column is not a record"
		var column: Dictionary = value
		if not column.get("skill_id") is String or String(column.get("skill_id", "")) == "":
			return "a column has no skill id"
		for field: String in ["seed", "channels", "samples", "kc_count", "yes", "no", "format"]:
			if column.has(field) and not (column[field] is int or column[field] is float):
				return "a column has invalid %s" % field
		for field: String in ["kc_index", "kc_weight", "kc_index_minus", "kc_weight_minus",
				"proto", "proto_scale", "proto_offset"]:
			if column.has(field) and column[field] != null and not _numbers(column[field]):
				return "a column has invalid %s" % field
		if column.has("proto_q") and not column["proto_q"] is String:
			return "a column has invalid proto_q"
	return ""


static func _numbers(value: Variant) -> bool:
	if not value is Array and not value is PackedInt32Array and not value is PackedFloat32Array:
		return false
	for item: Variant in value:
		if not item is int and not item is float:
			return false
	return true
