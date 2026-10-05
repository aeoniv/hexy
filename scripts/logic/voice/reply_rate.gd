extends RefCounted
## Cards offered and accepted by the person. A repeat drawing is not an offer.
var pushed: int = 0
var tapped: int = 0
var offered_ids: Dictionary = {}
var answered_ids: Dictionary = {}

func offer_card(id: String, lab: bool = false) -> bool:
	if id == "" or offered_ids.has(id):
		return false
	offered_ids[id] = true
	offered(lab)
	return true

func answer_card(id: String, lab: bool = false) -> bool:
	if id == "" or not offered_ids.has(id) or answered_ids.has(id):
		return false
	answered_ids[id] = true
	answered(lab)
	return true

func offered(lab: bool = false) -> void:
	if not lab:
		pushed += 1

func answered(lab: bool = false) -> void:
	if not lab and tapped < pushed:
		tapped += 1

func reply_rate() -> Variant:
	return null if pushed == 0 else float(tapped) / float(pushed)

func state() -> Dictionary:
	return {"v": 1, "pushed": pushed, "tapped": tapped,
		"offered_ids": offered_ids.keys(), "answered_ids": answered_ids.keys()}

func load_state(saved: Variant) -> bool:
	if not (saved is Dictionary):
		return false
	if saved.get("v") != 1 or not (saved.get("pushed") is int) or not (saved.get("tapped") is int):
		return false
	if int(saved.pushed) < 0 or int(saved.tapped) < 0 or int(saved.tapped) > int(saved.pushed):
		return false
	pushed = int(saved.pushed)
	tapped = int(saved.tapped)
	offered_ids.clear()
	answered_ids.clear()
	for id: Variant in saved.get("offered_ids", []):
		if id is String:
			offered_ids[id] = true
	for id: Variant in saved.get("answered_ids", []):
		if id is String and offered_ids.has(id):
			answered_ids[id] = true
	return true
