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
