class_name LightSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Ambient light (type 5) -> `LightAdapter.build_window`, 1 channel
## (`light.log_lux`). `on_change`: zero-order hold onto the rig grid.
## Provider seam: `func() -> float` lux (`-1` is the v3 sentinel and is never
## a sample).

const _LightAdapter := preload("res://scripts/logic/senses/learning/adapters/light_adapter.gd")

const LEVEL_SCALE := 5.0

var _seq := 0
var _last_lux := -1.0


func id() -> String:
	return "light"


func label() -> String:
	return "Light"


func glyph() -> String:
	return "☀"


func channel_count() -> int:
	return 1


func family() -> String:
	return "on_change"


## A phone with no ambient-light sensor answers `-1` forever. Asking once is
## a pure read, so the chip can say `not_on_device` instead of showing a
## meter that will never move.
func _available() -> Dictionary:
	var base := super._available()
	if not bool(base.get("ok", false)):
		return base
	var reading: Variant = _provider.call()
	if typeof(reading) in [TYPE_FLOAT, TYPE_INT]:
		_last_lux = float(reading)
		if _last_lux < 0.0:
			return _unavailable(REASON_NOT_ON_DEVICE)
	return base


func _on_poll(elapsed_s: float) -> void:
	if not has_provider():
		return
	if not _accept_stamp(elapsed_s):
		return
	var reading: Variant = _provider.call()
	if typeof(reading) not in [TYPE_FLOAT, TYPE_INT]:
		return
	var lux := float(reading)
	_last_lux = lux
	if lux < 0.0:
		# The v3 `-1` sentinel: this phone handed back no lux. It is never a
		# sample, so the window voids honestly instead of reading as darkness.
		return
	_ring.append({"t": elapsed_s, "lux": lux})
	_level = clampf(_LightAdapter.transform(lux) / LEVEL_SCALE, 0.0, 1.0)


func last_lux() -> float:
	return _last_lux


func diagnostic() -> Dictionary:
	var out := super.diagnostic()
	out["last_lux"] = _last_lux
	return out


func part(rate_hz: float, samples: int) -> Dictionary:
	var start_s := _grid_start(rate_hz, samples)
	if not is_finite(start_s):
		return rejected("no_sample_yet", rate_hz, samples, [_LightAdapter.channel_manifest(false)])
	_seq += 1
	var suffix := "light-%04d" % _seq
	var built: Dictionary = _LightAdapter.build_window({
		"window_id": "window-" + suffix,
		"session_id": "session-" + suffix,
		"trial_id": "trial-" + suffix,
		"recording_group_id": "group-" + suffix,
		"samples": _ring.duplicate(),
		"start_s": start_s,
		"rate_hz": rate_hz,
		"sample_count": samples,
		"provenance": "live",
		"tensor_ref": "user://skills/parts/%s.f32" % suffix,
	})
	if not bool(built.get("ok", false)):
		return rejected(String(built.get("status_reason",
			String((built.get("error", {}) as Dictionary).get("code", "rejected")))),
			rate_hz, samples, [_LightAdapter.channel_manifest(false)])
	return built
