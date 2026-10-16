extends "res://ui/pattern_comb.gd"
## 04 Learn (sh1): the same honeycomb as 03 with every arrow flipped (door ->
## pattern -> inputs; equivariant under the flip). The centre is the draft:
## a tap records (or keeps a finished one); an input cell picks the sense it
## records from (motion / tilt / body -> body, mic -> sound; the others say they
## have no skill reader yet). While recording or reviewing it is the opened
## frame: stations ask through a door / do it / inputs confirm / day counted /
## habit at 3 / body grows.


func _init() -> void:
	super()
	inward = false


func opened(v: Dictionary) -> bool:
	return String(v.get("phase", "idle")) in ["recording", "captured", "saving"] or String(v.get("state", "")) in ["paused", "finished"]


func centre_action(v: Dictionary) -> Dictionary:
	var phase: String = String(v.get("phase", "idle"))
	if phase == "saving":
		return {}
	if phase == "captured":
		return {"do": "learn_keep"}
	if phase == "failed" and String(v.get("state", "")) == "finished":
		return {"do": "learn_record_discard"}
	if phase == "idle" and v.get("allow", false) and not (v.get("sources", []) as Array).any(func(s): return s.available):
		return {"do": "learn_allow"}
	if phase == "recording":
		return {"do": "learn_record_pause"} if String(v.get("state", "")) == "recording" else {"do": "learn_record_resume"}
	return {"do": "rec"}


func door_action(v: Dictionary, i: int) -> Dictionary:
	if (v.get("held", []) as Array).any(func(r): return r.door == PORTS[i]):
		return {"do": "learn_offer", "i": i}
	return {"do": "trace"}


func input_action(v: Dictionary, i: int) -> Dictionary:
	var sense: String = String(v["comb"]["inputs"][i].get("sense", ""))
	return {"do": "chip", "sense": sense} if sense != "" else {"do": "trace"}


func station_action(v: Dictionary, i: int) -> Dictionary:
	if i == 5 and String(v.get("state", "")) in ["recording", "paused"]:
		return {"do": "learn_record_finish"}
	return {"do": "mark", "k": i + 1}


func station(v: Dictionary) -> int:
	var phase: String = String(v.get("phase", "idle"))
	var n: int = 1
	if phase == "recording":
		n = 2
	if int(v.get("steps", 0)) > 0:
		n = 3
	if phase in ["captured", "saving"]:
		n = 4
	if phase == "saved":
		n = 5
	return n
