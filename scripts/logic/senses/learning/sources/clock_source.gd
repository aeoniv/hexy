class_name ClockSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Wall-clock phase -> `ContextAdapter.build_clock_window`, 1 channel, one
## value held across the window. Live feed: the one clock's `Clock.the().local_time()`.
## Provider seam: `func() -> float` seconds of day.

const _ContextAdapter := preload("res://scripts/logic/senses/learning/adapters/context_adapter.gd")

const SECONDS_PER_DAY := 86400.0

var _seconds_of_day := 0.0


func id() -> String:
	return "clock"


func label() -> String:
	return "Clock"


func glyph() -> String:
	return "◷"


func channel_count() -> int:
	return 1


func family() -> String:
	return "on_change"


func _available() -> Dictionary:
	return {"ok": true, "reason": REASON_OK}


func _on_poll(elapsed_s: float) -> void:
	if not _accept_stamp(elapsed_s):
		return
	_seconds_of_day = _read_seconds_of_day()
	_level = clampf(_ContextAdapter.clock_phase(_seconds_of_day), 0.0, 1.0)


func _read_seconds_of_day() -> float:
	if has_provider():
		var reading: Variant = _provider.call()
		if typeof(reading) in [TYPE_FLOAT, TYPE_INT]:
			return float(reading)
		return _seconds_of_day
	var now := Clock.the().local_time()
	return float(int(now.get("hour", 0)) * 3600 + int(now.get("minute", 0)) * 60
		+ int(now.get("second", 0)))


## The clock always reads; it does not depend on the ring.
func part(rate_hz: float, samples: int) -> Dictionary:
	var seconds := _seconds_of_day if _running else _read_seconds_of_day()
	return _ContextAdapter.build_clock_window(seconds, {"rate_hz": rate_hz, "samples": samples})
