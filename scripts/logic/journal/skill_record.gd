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
	return ""
