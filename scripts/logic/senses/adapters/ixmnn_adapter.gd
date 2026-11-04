extends RefCounted
## (rk1) THE PHONE'S LIGHT AND BATTERY, through ixmnn's own doors (no new door:
## ixmnn/10 already answers both, IxMnn.kt get_ambient_lux_sample and
## get_battery_level_sample).
##
## LUX, on screen: the light sensor IxMnn registers (onMainResume /
## ensureSensors), {value, startup_default}; absent before its first event and
## on a phone with no light sensor (the value then stays -1, startup_default).
## LUX, off screen and in the catch-up replay: the keep service's own row,
## sensors.lux {value, age_ms} (HexyKeepService registers the light sensor
## beside the motion four). The light sensor reports on change only, so the
## latest value stands while the service holds it: no age limit.
## BATTERY: Android's sticky ACTION_BATTERY_CHANGED (no permission), polled at
## most once each BATTERY_EVERY_MS: {pct, charging}; {} off Android, before the
## first read, or when the phone answers no level.
##
## Logic layer (senses loads only itself and floor): the singleton is read
## here, version-checked once by the senses' own handshake (plugin_adapter.gd
## check, REQUIRES as the keep adapter), or the node a test hands in.

const PluginAdapter = preload("res://scripts/logic/senses/adapters/plugin_adapter.gd")
const REQUIRES := "ixmnn/12"
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")

const BATTERY_EVERY_MS: int = 60_000

var _override: Object = null
var _use_override: bool = false
var _battery: Dictionary = {}
var _battery_ms: int = -1
var _asked: bool = false
var _real: Object = null


## `node`: a test's stand-in (with `use_override`), else the real singleton.
func _init(node: Object = null, use_override: bool = false) -> void:
	_override = node
	_use_override = use_override


func node() -> Object:
	if _use_override:
		return _override
	if not _asked:
		_asked = true
		if Engine.has_singleton("IxMnn"):
			var n: Object = Engine.get_singleton("IxMnn")
			if PluginAdapter.check(n, REQUIRES, "mnn"):
				_real = n
	return _real


static func _parse(raw: Variant) -> Dictionary:
	var v: Variant = JSON.parse_string(raw) if raw is String else raw
	return v if v is Dictionary else {}


static func _num(v: Variant) -> Variant:
	return float(v) if (v is int or v is float) and is_finite(float(v)) else null


## Lux now, or null (see the header).
func lux() -> Variant:
	if MotionSeam.off_screen or MotionSeam.replayed is Dictionary:
		var s: Variant = MotionSeam.native_samples().get("lux")
		var v: Variant = _num((s as Dictionary).get("value")) if s is Dictionary else null
		return v if v != null and float(v) >= 0.0 else null
	# node() hands the singleton only after the version preflight said ixmnn/12,
	# which owns this door; never probed with has_method (false on a plugin).
	var n: Object = node()
	if n == null:
		return null
	var d: Dictionary = _parse(n.call("get_ambient_lux_sample"))
	if d.is_empty() or bool(d.get("startup_default", true)):
		return null
	var v2: Variant = _num(d.get("value"))
	return v2 if v2 != null and float(v2) >= 0.0 else null


## (sf5) THE PHONE'S OWN STEPS since the last call (IxMnn.kt step_events,
## Android's step detector, on screen only): {present, permission, registered,
## steps: [age_ms, oldest first], dropped}; {} off screen, with no plugin, or an
## unreadable answer. Each step's instant is the caller's now minus its age.
func step_events() -> Dictionary:
	if MotionSeam.off_screen or MotionSeam.replayed is Dictionary:
		return {}
	var n: Object = node()
	if n == null:
		return {}
	return _parse(n.call("step_events"))


## (gd4) THE PROXIMITY SENSOR now: {cm, max_cm, near} or {} (no plugin, no sensor,
## no event yet, off screen). IxMnn registers it beside the light sensor; most are
## binary and read their max_range for far, less for near (ixmnn/11 adds max_range
## to the sample; an older answer without it reads near under NEAR_CM).
const NEAR_CM: float = 3.0
func proximity() -> Dictionary:
	if MotionSeam.off_screen or MotionSeam.replayed is Dictionary:
		return {}
	var n: Object = node()
	if n == null:
		return {}
	var d: Dictionary = _parse(n.call("get_proximity_sample"))
	if d.is_empty() or bool(d.get("startup_default", true)):
		return {}
	var cm: Variant = _num(d.get("value"))
	if cm == null or float(cm) < 0.0:
		return {}
	var top: Variant = _num(d.get("max_range"))
	# (gd6, A22 stk33562: 0/5 cm with max_range 5) near is under half the sensor's range
	var near: bool = float(cm) < float(top) * 0.5 if top != null and float(top) > 0.0 else float(cm) < NEAR_CM
	var out: Dictionary = {"cm": float(cm), "max_cm": float(top) if top != null else null, "near": near}
	# (gd6, build 759, ixmnn/12) the sensor's event count and last event time, when said:
	# what tells a sensor that moved from one that only holds its old value
	for k: String in ["events", "source_elapsed_ns"]:
		if d.get(k) != null:
			out["events" if k == "events" else "at_ns"] = d.get(k)
	return out


## (gd4) THE BAROMETER now, hPa, or null (no plugin, no pressure sensor, no event
## yet, off screen). ixmnn/11 get_pressure_sample.
func pressure() -> Variant:
	if MotionSeam.off_screen or MotionSeam.replayed is Dictionary:
		return null
	var n: Object = node()
	if n == null:
		return null
	var d: Dictionary = _parse(n.call("get_pressure_sample"))
	if d.is_empty() or bool(d.get("startup_default", true)):
		return null
	var v: Variant = _num(d.get("value"))
	return v if v != null and float(v) > 0.0 else null


## (gd4) The Android sensor types this phone lists (IxMnn get_sensor_inventory_json,
## read once: it registers nothing), or [] with no plugin.
var _types: Array = []
var _types_read: bool = false
func sensor_types() -> Array:
	if _types_read:
		return _types.duplicate()
	var n: Object = node()
	if n == null:
		return []
	_types_read = true
	var raw: Variant = n.call("get_sensor_inventory_json")
	var v: Variant = JSON.parse_string(raw) if raw is String else raw
	if v is Array:
		for e in v:
			if e is Dictionary and (e as Dictionary).get("type") != null:
				var t: int = int((e as Dictionary)["type"])
				if not _types.has(t):
					_types.append(t)
	return _types.duplicate()


## {pct, charging} as of the last poll (at most one each BATTERY_EVERY_MS of
## `now_ms`, the one clock), or {}.
func battery(now_ms: int) -> Dictionary:
	if _battery_ms >= 0 and now_ms - _battery_ms < BATTERY_EVERY_MS and now_ms >= _battery_ms:
		return _battery.duplicate()
	var n: Object = node()
	if n == null:
		return _battery.duplicate()
	_battery_ms = now_ms
	var d: Dictionary = _parse(n.call("get_battery_level_sample"))
	var pct: Variant = _num(d.get("value"))
	if d.is_empty() or bool(d.get("startup_default", true)) or pct == null or float(pct) < 0.0:
		_battery = {}
	else:
		_battery = {"pct": clampf(float(pct), 0.0, 100.0), "charging": bool(d.get("plugged", false))}
	return _battery.duplicate()
