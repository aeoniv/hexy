class_name SpeakerLag
extends RefCounted

## Port of D:/GitHub/ix64-hexy/scripts/net/chirp_cal.gd lines 22 to 31
## and scripts/net/chirp_sync.gd lines 336 to 346 and 412 to 421.

const MAX_LAG_MS := 500

var _self_lag: Variant = null

func _init(lag_ms: Variant = null) -> void:
	if typeof(lag_ms) == TYPE_INT or typeof(lag_ms) == TYPE_FLOAT:
		if lag_ms >= 0 and lag_ms <= MAX_LAG_MS:
			_self_lag = int(lag_ms)

func self_lag() -> Variant:
	return _self_lag

## A follower adds the starter's lag minus its own to its start.
## If either lag is unknown, nothing is corrected and the answer says so.
func correction_for(starter_lag: Variant) -> Dictionary:
	if typeof(_self_lag) == TYPE_NIL:
		return {"corrected": false, "reason": "unknown lag corrects nothing", "ms": 0}
	if typeof(starter_lag) == TYPE_NIL:
		return {"corrected": false, "reason": "unknown lag corrects nothing", "ms": 0}
	
	var starter_int := int(starter_lag)
	if starter_int < 0 or starter_int > MAX_LAG_MS:
		return {"corrected": false, "reason": "unknown lag corrects nothing", "ms": 0}
	
	var shift := starter_int - int(_self_lag)
	return {"corrected": true, "reason": "", "ms": shift}
