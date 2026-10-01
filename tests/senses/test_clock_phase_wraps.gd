extends SceneTree

## P12: clock phase is a day fraction in [0,1) that wraps at midnight and is
## held constant across a window. Pure: the caller passes seconds-of-day.

const ContextAdapter := preload("res://scripts/logic/senses/learning/adapters/context_adapter.gd")
const SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")
const SkillWindow := preload("res://scripts/logic/brain/learning/skill_window.gd")

var _failures := 0


func _init() -> void:
	_check(ContextAdapter.clock_phase(0.0) == 0.0, "midnight -> 0")
	_check(absf(ContextAdapter.clock_phase(43200.0) - 0.5) < 1e-9, "noon -> 0.5")
	_check(ContextAdapter.clock_phase(86399.0) < 1.0, "23:59:59 stays below 1")
	_check(ContextAdapter.clock_phase(86400.0) == 0.0, "86400 s wraps to 0")
	_check(absf(ContextAdapter.clock_phase(86400.0 + 3600.0) - ContextAdapter.clock_phase(3600.0)) < 1e-9,
		"one day later is the same phase")
	_check(absf(ContextAdapter.clock_phase(-3600.0) - ContextAdapter.clock_phase(82800.0)) < 1e-9,
		"negative seconds wrap backwards to 23:00")
	_check(is_nan(ContextAdapter.clock_phase(NAN)), "non-finite input yields NaN, never a default")

	var ch := ContextAdapter.clock_channel()
	_check(SkillContracts.validate_channel(ch) == "", "clock channel is a valid channel-manifest/1")
	_check((ch["invariance"] as Array).has("circular_sincos"),
		"clock is declared circular so 23:59 and 00:01 are neighbours")

	var w: Dictionary = ContextAdapter.build_clock_window(6.0 * 3600.0, {"rate_hz": 32.0, "samples": 64})
	_check(String(w["status"]) == "ok", "clock window builds")
	var tensor: PackedFloat32Array = w["tensor"]
	_check(tensor.size() == 64, "clock window is [1,64]")
	var held := true
	for t in 64:
		held = held and absf(tensor[t] - 0.25) < 1e-6
	_check(held, "06:00 is held as 0.25 across the whole window")

	var bad: Dictionary = ContextAdapter.build_clock_window(INF, {"rate_hz": 32.0, "samples": 4})
	_check(String(bad["status"]) == "rejected", "non-finite clock is refused")

	# Joins the shared grid next to a motion-style part.
	var stacked: Dictionary = SkillWindow.concat([w, ContextAdapter.build_clock_window(0.0,
		{"rate_hz": 32.0, "samples": 64})])
	_check(bool(stacked.get("ok", false)) and (stacked["channels"] as Array).size() == 2,
		"clock rows concat on the 32 Hz grid")
	quit(1 if _failures > 0 else 0)


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
