class_name BatterySource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Battery level -> `HexyBatteryAdapter`, 1 channel, ungated (no consent key).
## Provider seam: `func() -> float` level in 0..1 (`-1` = no reading yet).

const _BatteryAdapter := preload("res://scripts/logic/senses/learning/adapters/battery_adapter.gd")


func id() -> String:
	return "battery"


func label() -> String:
	return "Battery"


func glyph() -> String:
	return "▰"


func channel_count() -> int:
	return 1


func family() -> String:
	return "on_change"


func _on_poll(elapsed_s: float) -> void:
	if not has_provider():
		return
	if not _accept_stamp(elapsed_s):
		return
	var reading: Variant = _provider.call()
	if typeof(reading) not in [TYPE_FLOAT, TYPE_INT]:
		return
	var level_ratio := float(reading)
	if level_ratio < 0.0:
		# The `-1` sentinel: no reading yet. Never becomes a sample.
		return
	_ring.append({"t": elapsed_s, "level_pct": clampf(level_ratio, 0.0, 1.0) * 100.0})
	_level = clampf(level_ratio, 0.0, 1.0)


func part(rate_hz: float, samples: int) -> Dictionary:
	var start_s := _grid_start(rate_hz, samples)
	if not is_finite(start_s):
		return rejected("no_sample_yet", rate_hz, samples, [_BatteryAdapter.channel_manifest()])
	return normalize_status(_BatteryAdapter.build_window(_ring.duplicate(), start_s, samples,
		rate_hz))
