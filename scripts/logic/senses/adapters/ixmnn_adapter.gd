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
const REQUIRES := "ixmnn/10"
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
	# node() hands the singleton only after the version preflight said ixmnn/10,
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
