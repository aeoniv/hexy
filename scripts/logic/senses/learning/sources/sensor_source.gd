class_name SensorSource
extends RefCounted

## N9 §1 — one interface for every sensor.
##
## A source owns a ring of raw callbacks for exactly one sensor and knows how
## to hand that ring to its adapter. It never normalizes, never substitutes a
## default, and never invents a sample: an empty ring produces a *rejected*
## part with the adapter's own reason, never a zero-filled one.
##
## Every source is drivable headless through `set_provider(Callable)`: the
## provider stands in for the live feed (Input.*, Time.*, SensorCapture) so a
## test never touches the device.

const NS_PER_S := 1_000_000_000.0

## §1 availability reasons.
const REASON_OK := "ok"
const REASON_NO_PROVIDER := "no_provider"
const REASON_PLUGIN_UNAVAILABLE := "plugin_unavailable"
const REASON_PLUGIN_BUSY := "plugin_busy"
const REASON_CONSENT_MISSING := "consent_missing"
const REASON_PERMISSION_DENIED := "permission_denied"
const REASON_NOT_ON_DEVICE := "not_on_device"

var _provider: Callable = Callable()
var _deps: Dictionary = {}
var _ring: Array = []
var _last_stamp_s: float = -INF
var _running := false
var _level := 0.0
var _activity := 0.0
var _level_prev := NAN

## Change-to-activity gain and the peak-hold decay per poll: light, magnetic,
## tilt, battery report a LEVEL (how bright, how tilted) that is nonzero while
## nothing happens, so the onset/rest gate must watch how fast that level
## moves, not where it sits.
const ACTIVITY_GAIN := 6.0
const ACTIVITY_DECAY := 0.92


# ------------------------------------------------------------------ identity
func id() -> String:
	return ""


func label() -> String:
	return ""


func glyph() -> String:
	return "?"


func channel_count() -> int:
	return 1


func family() -> String:
	return "continuous"


func needs_plugin_session() -> bool:
	return false


func consent_key() -> String:
	return ""


# ----------------------------------------------------------------- test seam
func set_provider(provider: Callable) -> void:
	_provider = provider


func has_provider() -> bool:
	return _provider.is_valid()


## The rig hands over shared dependencies: `sensor_capture` (may be null) and
## a `consent` Callable(String) -> bool.
func bind(deps: Dictionary) -> void:
	_deps = deps.duplicate()


func sensor_capture() -> Object:
	var value: Variant = _deps.get("sensor_capture", null)
	return value if value is Object else null


func consent_granted() -> bool:
	var key := consent_key()
	if key.is_empty():
		return true
	var resolver: Variant = _deps.get("consent", null)
	if resolver is Callable and (resolver as Callable).is_valid():
		return bool((resolver as Callable).call(key))
	# No resolver bound: there is nobody to ask, so nothing is being claimed
	# as denied. The rig always binds one on the device.
	return true


# -------------------------------------------------------------- availability
func availability() -> Dictionary:
	return _available()


func _available() -> Dictionary:
	if not has_provider():
		return _unavailable(REASON_NO_PROVIDER)
	if not consent_granted():
		return _unavailable(REASON_CONSENT_MISSING)
	return {"ok": true, "reason": REASON_OK}


func _unavailable(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason}


# ------------------------------------------------------------------ lifecycle
## ARM IS SELECTION, START IS RECORDING. A source whose live feed needs
## warming up (the mic's native capture) opens it here, the moment its chip is
## selected, and closes it in `disarm()`. Everything else ignores both.
func arm() -> void:
	_on_arm()


func disarm() -> void:
	_on_disarm()


func _on_arm() -> void:
	pass


func _on_disarm() -> void:
	pass


## What the studio's `details` toggle shows for this source: the honest
## availability reason and the last raw sample, never a prettied one.
func diagnostic() -> Dictionary:
	var state := availability()
	return {
		"id": id(),
		"ok": bool(state.get("ok", false)),
		"reason": String(state.get("reason", "")),
		"samples": _ring.size(),
		"last": last_sample(),
	}


## The last RAW ring entry, exactly as the sensor handed it over, or `{}`.
func last_sample() -> Dictionary:
	if _ring.is_empty():
		return {}
	var entry: Variant = _ring[_ring.size() - 1]
	return (entry as Dictionary).duplicate() if typeof(entry) == TYPE_DICTIONARY else {}


func start(elapsed_s: float) -> void:
	_ring.clear()
	_activity = 0.0
	_level_prev = NAN
	_last_stamp_s = -INF
	_running = true
	_on_start(elapsed_s)


func stop() -> void:
	_running = false
	_on_stop()


func is_running() -> bool:
	return _running


func poll(elapsed_s: float) -> void:
	if not _running:
		return
	_on_poll(elapsed_s)
	_track_activity()


func _track_activity() -> void:
	var now := level()
	var step := 0.0 if is_nan(_level_prev) else absf(now - _level_prev) * ACTIVITY_GAIN
	_level_prev = now
	_activity = clampf(maxf(step, _activity * ACTIVITY_DECAY), 0.0, 1.0)


## How much this source is CHANGING right now (0..1), for the onset/rest gate.
## Level sensors derive it from the level's rate of change; a source whose
## level is already an envelope of change (motion) overrides this.
func activity() -> float:
	return _activity


## Drop ring samples older than `before_s` (the sliding WATCH ring).
func trim(before_s: float) -> void:
	var kept: Array = []
	for entry in _ring:
		if _sample_time(entry) >= before_s:
			kept.append(entry)
	_ring = kept


func ring_size() -> int:
	return _ring.size()


func level() -> float:
	return clampf(_level, 0.0, 1.0)


## Pure: hands a copy of the ring to the adapter. Never mutates state.
func part(_rate_hz: float, _samples: int) -> Dictionary:
	return rejected("adapter_missing", _rate_hz, _samples)


# ------------------------------------------------------------------- helpers
func _on_start(_elapsed_s: float) -> void:
	pass


func _on_stop() -> void:
	pass


func _on_poll(_elapsed_s: float) -> void:
	pass


## Subclasses whose ring entries are not stamped with `sensor_timestamp_ns`
## override this.
func _sample_time(entry: Variant) -> float:
	if typeof(entry) != TYPE_DICTIONARY:
		return 0.0
	var row: Dictionary = entry
	if row.has("t"):
		return float(row["t"])
	if row.has("sensor_timestamp_ns"):
		return float(String(row["sensor_timestamp_ns"]).to_int()) / NS_PER_S
	return 0.0


## Strictly monotonic stamps; a duplicate or backwards stamp is skipped, never
## nudged forward.
func _accept_stamp(elapsed_s: float) -> bool:
	if not is_finite(elapsed_s) or elapsed_s <= _last_stamp_s:
		return false
	_last_stamp_s = elapsed_s
	return true


static func stamp_ns(elapsed_s: float) -> String:
	return str(int(round(elapsed_s * 1e9)))


## Last ring stamp, or NAN when the ring is empty.
func _last_time() -> float:
	if _ring.is_empty():
		return NAN
	return _sample_time(_ring[_ring.size() - 1])


## Grid start for the adapters that take an explicit `start_s`: the grid ends
## at the last observed sample, so it never extrapolates forward.
func _grid_start(rate_hz: float, samples: int) -> float:
	var last := _last_time()
	if not is_finite(last) or rate_hz <= 0.0 or samples <= 0:
		return NAN
	return last - float(samples - 1) / rate_hz


## A part the rig can refuse on, in the raw adapter shape `SkillWindow.concat`
## understands.
static func rejected(reason: String, rate_hz: float, samples: int,
		channels: Array = []) -> Dictionary:
	return {
		"version": "hexy/skill-window/1",
		"channels": channels,
		"samples": maxi(samples, 0),
		"rate_hz": rate_hz,
		"layout": "CT",
		"dtype": "float32",
		"tensor": PackedFloat32Array(),
		"status": "rejected",
		"status_reason": reason,
	}


## The battery/proximity adapters report a good window as `valid`; `concat`
## only accepts `ok`. Renaming the status is the whole translation — no value
## is touched.
static func normalize_status(window: Dictionary) -> Dictionary:
	if String(window.get("status", "")) == "valid":
		window["status"] = "ok"
	return window
