class_name Fusion
extends RefCounted

## P3: fusion + reject geometry (universal skill contract §3/§4).
##
## Two independent jobs, both pure/stateless (no exemplar storage lives
## here — that is `skill_memory_policy.gd`):
##
## 1. `reject_line()` lets a `kind = gesture` scorer's reject distance be
##    pulled toward the background (NO exemplars), instead of only ever
##    being `MARGIN * max_loo` over YES exemplars. It never moves the fixed
##    sealed-test acceptance policy (confidence >= 0.8, margin >= 0.2) --
##    that lives in the coordinator/evaluator and is untouched by this file.
##    With zero background it returns exactly the old `MARGIN * max_loo`
##    line, so existing zero-NO behaviour is bit-for-bit unchanged.
## 2. `sensor_weights()` is the §3 late-fusion formula for a multi-sensor
##    skill: each sensor's normalized distance is blended by a separation
##    score, with few-shot shrinkage toward uniform weights and a floor so
##    no sensor is ever fully silenced.

const MIN_EXEMPLARS_FOR_FUSION := 3
const MIN_BACKGROUND_FOR_FUSION := 5
const TAU := 2.0
const SEP_CLAMP := 4.0
const WEIGHT_FLOOR := 0.05


## Shrinkage factor toward the YES-only line as background grows: 0 at
## `n_background = 0` (old behaviour, untouched), approaching 1 as more NO
## evidence accumulates. Mirrors the §3 few-shot lambda shape
## (`1 / (1 + n)`) so a single background sample already nudges the line,
## while many samples let it approach the YES/NO midpoint.
static func background_shrink(n_background: int) -> float:
	if n_background <= 0:
		return 0.0
	return float(n_background) / float(n_background + 2)


## `max_loo`: leave-one-out spread of the YES exemplars (existing rule).
## `nearest_no`: nearest background (NO) distance to the query, or NAN/INF
## when there is no usable background yet. `margin`: the skill's fixed
## `MARGIN` constant (unchanged). Returns the blended reject distance plus
## the diagnostics the panel wants.
static func reject_line(max_loo: float, nearest_no: float, n_background: int,
		margin: float) -> Dictionary:
	var yes_line := margin * max_loo
	if n_background <= 0 or not is_finite(nearest_no):
		return {"reject_distance": yes_line, "yes_line": yes_line, "shrink": 0.0,
			"midpoint": yes_line}
	var midpoint := (max_loo + nearest_no) * 0.5
	var shrink := background_shrink(n_background)
	# Background can only TIGHTEN the line. A query far from every NO must
	# not earn a looser reject than the YES-only geometry (novel != yes).
	var blended := minf(yes_line, yes_line + shrink * (midpoint - yes_line))
	return {"reject_distance": blended, "yes_line": yes_line, "shrink": shrink,
		"midpoint": midpoint}


## §4 D5: fusion stays disabled (uniform weights) below these minimums.
static func fusion_enabled(n_exemplars: int, n_background: int) -> bool:
	return n_exemplars >= MIN_EXEMPLARS_FOR_FUSION and n_background >= MIN_BACKGROUND_FOR_FUSION


## `per_sensor`: `{sensor_id: {"d": float, "bg_median": float, "bg_mad": float,
## "ex_loo_median": float}}`. `n_exemplars`: total exemplar count (drives the
## few-shot lambda). Returns `{sensor_id: weight}`, weights sum to 1.0.
static func sensor_weights(per_sensor: Dictionary, n_exemplars: int,
		n_background: int) -> Dictionary:
	var sensors: Array = per_sensor.keys()
	var count := sensors.size()
	if count == 0:
		return {}
	if count == 1 or not fusion_enabled(n_exemplars, n_background):
		var uniform: Dictionary = {}
		for sensor_id in sensors:
			uniform[sensor_id] = 1.0 / float(count)
		return uniform

	var sep_by_sensor: Dictionary = {}
	var raw_weights: Dictionary = {}
	var raw_sum := 0.0
	for sensor_id in sensors:
		var stats: Dictionary = per_sensor[sensor_id]
		var bg_median := float(stats.get("bg_median", 0.0))
		var ex_median := float(stats.get("ex_loo_median", 0.0))
		var bg_mad := float(stats.get("bg_mad", 0.0))
		var sep := (bg_median - ex_median) / (bg_mad + 1e-6)
		sep = clampf(sep, -SEP_CLAMP, SEP_CLAMP)
		sep_by_sensor[sensor_id] = sep
		var w := exp(sep / TAU)
		raw_weights[sensor_id] = w
		raw_sum += w

	var lam := 1.0 / (1.0 + float(n_exemplars))
	var weights: Dictionary = {}
	var weight_sum := 0.0
	for sensor_id in sensors:
		var w_norm: float = (float(raw_weights[sensor_id]) / raw_sum) if raw_sum > 0.0 \
			else (1.0 / float(count))
		var blended: float = (1.0 - lam) * w_norm + lam / float(count)
		var floored: float = maxf(blended, WEIGHT_FLOOR)
		weights[sensor_id] = floored
		weight_sum += floored

	for sensor_id in sensors:
		weights[sensor_id] = float(weights[sensor_id]) / weight_sum
	return weights


## Weighted sum `D = sum_s w_s * d_s` (§3). `distances` and `weights` share
## keys; a sensor missing from either is skipped.
static func fuse_distance(distances: Dictionary, weights: Dictionary) -> float:
	var total := 0.0
	for sensor_id in distances.keys():
		if not weights.has(sensor_id):
			continue
		total += float(distances[sensor_id]) * float(weights[sensor_id])
	return total
