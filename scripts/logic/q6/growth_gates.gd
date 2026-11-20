extends RefCounted

const PASSED: String = "passed"
const NOT_PASSED: String = "not passed"
const ABSENT: String = "absent"
const CELLS: Array[int] = [1, 3, 5, 7, 11]
const KEYS: Array[String] = ["skills", "tendency_days", "reply_rate", "surprise_falling_weeks"]
const THRESHOLDS: Array[float] = [1.0, 7.0, 0.5, 4.0]

## Port: D:/GitHub/hexy/scripts/creature/hexy_character_3d.gd:917
## growth_from_stats(); cell counts at :84. D79 keeps these sequential gates.
## Inputs are the original aggregate statistics, not elapsed time or habits:
## days = observed tendency days; weeks = consecutive strictly falling completed
## weekly means; reply_rate = tapped / pushed (0 if a held counter has no pushes).
## Omitted/null statistics stay absent. Gate status is independent of prerequisites;
## phase advances only through an unbroken prefix of passed gates.
static func evaluate(stats: Dictionary) -> Dictionary:
	var gates: Dictionary = {}
	var phase: int = 1
	var prefix: bool = true
	for i in KEYS.size():
		var value: Variant = stats.get(KEYS[i])
		var status: String = ABSENT
		if (value is int or value is float) and is_finite(float(value)):
			status = PASSED if float(value) >= THRESHOLDS[i] else NOT_PASSED
		gates[KEYS[i]] = status
		prefix = prefix and status == PASSED
		if prefix:
			phase += 1
	# Original growth_from_evidence(:909) refuses laboratory evidence.
	if bool(stats.get("mock", false)):
		phase = 1
		for key: String in KEYS:
			gates[key] = ABSENT
	return {"phase": phase, "cells": CELLS[phase - 1], "gates": gates}


## (rhythm) Growth BY RHYTHM (owner plan 2026-11-19): the phase rises with a
## steadier rhythm and falls when it breaks. `rhythm_phase` 0..5 is
## RhythmNudge.steadiness's phase; the result's phase is 1 + it (1 = EGG,
## 6 = ELDER; the dragon draws phase - 1, dragon_data's 0..5) and its cells the
## dragon's own body of that phase (one cluster; CUMULATIVE off, build 163). The gates stay reported as evidence.
## Laboratory evidence (mock) still holds the egg.
const RHYTHM_CELLS: Array[int] = [1, 4, 9, 10, 11, 16]

static func with_rhythm(stats: Dictionary, rhythm_phase: int, steady_days: int = 0) -> Dictionary:
	var out: Dictionary = evaluate(stats)
	var p: int = 0 if bool(stats.get("mock", false)) else clampi(rhythm_phase, 0, 5)
	out["gate_phase"] = out["phase"]
	out["phase"] = p + 1
	out["cells"] = RHYTHM_CELLS[p]
	out["steady_days"] = steady_days
	out["by"] = "rhythm"
	return out
