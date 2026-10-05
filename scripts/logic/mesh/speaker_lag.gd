class_name SpeakerLag
extends RefCounted
## Native measurement is handed in, in nanoseconds (including fractions).
## ix64-hexy/scripts/net/chirp_cal.gd:22-31,96-97: inclusive 0..500 ms.
## Absence is null here, not the source's persisted zero sentinel.
const MAX_LAG_NS := 500000000
var _self_lag: Variant = null

func _init(lag_ns: Variant = null) -> void:
	_self_lag = lag_ns if valid(lag_ns) else null

func self_lag() -> Variant:
	return _self_lag

static func valid(value: Variant) -> bool:
	# Type comes first: never convert, compare or subtract a string/container.
	if not (value is int or value is float):
		return false
	return is_finite(float(value)) and value >= 0 and value <= MAX_LAG_NS

## chirp_sync.gd:412-421: sender minus self, 203-246 = -43 ms.
func correction_for(starter_lag_ns: Variant) -> Dictionary:
	if not valid(starter_lag_ns) or _self_lag == null:
		return {"corrected": false, "reason": "unknown lag corrects nothing", "ns": null}
	return {"corrected": true, "reason": "", "ns": starter_lag_ns - _self_lag}
