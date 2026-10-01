class_name DuetSoundGate
extends RefCounted
## Caller-driven gate: refresh each binding tick and immediately before a cue.
## All times use the same local monotonic millisecond clock.
## Provenance is a trusted acquisition flag, not proof derived from arithmetic.

signal changed(open: bool)

const MAX_AGE_MS := 120_000
const WINDOW_MS := 60_000
const TOL_MS := 2

var _clock: ChirpClock
var _now: Callable
var _measurement: Dictionary = {}
var _open := false
var _why := "No clock or output measurement."


func _init(clock: ChirpClock = null, now_source: Callable = Callable()) -> void:
	_clock = clock
	_now = now_source


func set_measurement(measurement: Dictionary) -> void:
	_measurement = measurement.duplicate(true)
	refresh()


func open() -> bool:
	refresh()
	return _open


func why() -> String:
	refresh()
	return _why


func refresh() -> void:
	# PORT CUT (s3 mesh): the fallback was Clock.now_ms() (scripts/core/clock.gd,
	# not mesh), which is exactly Time.get_ticks_msec().
	var now := int(_now.call()) if _now.is_valid() else Time.get_ticks_msec()
	var reason := _closed_reason(now)
	var next_open := reason.is_empty()
	_why = "Recent real clock samples and measured output timing are ready." if next_open else reason
	if next_open != _open:
		_open = next_open
		changed.emit(_open)


func _closed_reason(now: int) -> String:
	if _clock == null:
		return "No ChirpClock is attached."
	if now < 0:
		return "The local monotonic clock is invalid."
	for key in ["latency_ms", "skew_ms", "measured_at_ms"]:
		if not _measurement.has(key) or not _finite_number(_measurement[key]):
			return "Measured output latency, skew and timestamp are required."
	if float(_measurement["latency_ms"]) < 0.0:
		return "Measured output latency cannot be negative."
	var measured_at := float(_measurement["measured_at_ms"])
	if measured_at < 0.0 or measured_at > float(now):
		return "Output measurement is outside the local clock timeline."
	if float(now) - measured_at > MAX_AGE_MS:
		return "Output measurement is older than 120 seconds."
	if not _clock.stable(60.0, 2.0):
		return "Clock offsets are not stable within 2 ms over 60 seconds."
	var points := _clock.observations()
	var newest := int(points.back()["at_ms"])
	var previous := newest + 1
	var low := int(points.back()["ms"])
	var high := low
	# Include the boundary anchor, so sparse recent points cannot borrow an
	# old synthetic baseline to claim a full minute of real observations.
	for i in range(points.size() - 1, -1, -1):
		var point: Dictionary = points[i]
		var at := int(point["at_ms"])
		if at < 0 or at > now or at >= previous:
			return "Clock observations must be ordered on the local timeline."
		if now - at > MAX_AGE_MS:
			return "Supporting clock observations are older than 120 seconds."
		if not bool(point.get("real_source", false)):
			return "Clock observations lack real-source provenance."
		low = mini(low, int(point["ms"]))
		high = maxi(high, int(point["ms"]))
		if high - low > TOL_MS:
			return "The real clock window exceeds 2 ms of offset spread."
		previous = at
		if newest - at >= WINDOW_MS:
			return ""
	return "Real clock observations do not span 60 seconds."


static func _finite_number(value: Variant) -> bool:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return false
	return not is_nan(float(value)) and not is_inf(float(value))
