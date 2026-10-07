extends "res://ui/pattern_comb.gd"
## 03 Learn (sh1): the pattern honeycomb of ui/pattern_comb.gd with its arrows
## inward (inputs -> pattern -> door). The centre is the skill in hand; a tap on
## it practises it (opened frame: stations pick inputs / record / practise /
## match >= 0.7 held 2 s / door bound / done). A door cell picks the next held
## skill that opens that door; with none it says the match rule.
const Learn = preload("res://scripts/integration/model/learn.gd")
const Comb = preload("res://scripts/integration/model/comb.gd")


func _init() -> void:
	super()
	inward = true


func opened(v: Dictionary) -> bool:
	return bool(v.get("practising", false))


func centre_action(v: Dictionary) -> Dictionary:
	var chosen: Dictionary = v.get("chosen", {})
	if chosen.get("allow", false):
		return {"do": "learn_allow"}
	if (v.get("cells", []) as Array).is_empty():
		return {"do": "learn_empty"}
	if opened(v) or chosen.is_empty() or chosen.get("offer", false):
		return {"do": "learn_centre"}
	return {"do": "skill", "row": chosen}


func door_action(v: Dictionary, i: int) -> Dictionary:
	var door: String = Comb.DOORS[i]
	var cells: Array = v.get("cells", [])
	var chosen: Dictionary = v.get("chosen", {})
	var start: int = cells.find(chosen)
	for k in range(1, cells.size() + 1):
		var row: Dictionary = cells[(start + k) % cells.size()]
		if not row.get("offer", false) and Comb.door_of(row.get("senses", [])) == door:
			return {"do": "skill", "row": row}
	return {"do": "match"}


func input_action(_v: Dictionary, _i: int) -> Dictionary:
	return {"do": "match"}


func station_action(_v: Dictionary, i: int) -> Dictionary:
	return {"do": "dot", "i": i}


func station(v: Dictionary) -> int:
	if (v.get("chosen", {}) as Dictionary).is_empty():
		return 0
	var n: int = 2 if int(v.get("steps", 0)) > 0 else 1
	if bool(v.get("practising", false)):
		n = 3
	var m: Variant = v.get("match")
	if m != null and float(m) >= 0.7:
		n = 4
	if bool(v.get("glow", false)):
		n = 5
	if int(v.get("steps", 0)) > 0 and int(v.get("done", 0)) >= int(v.get("steps", 0)):
		n = 6
	return n
