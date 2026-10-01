class_name HexyRobustStateV1
extends RefCounted

## `robust_state_v1` — the `kind = state` scorer of the universal skill
## contract (§3). A `state` skill is order-free: it answers "what level /
## context am I in", not "what shape did the signal trace". So the window is
## reduced per channel to robust order statistics (median, MAD) and compared
## against the stored exemplar statistics.
##
## Distance (§3 `state` row), per label:
##   d = (1/C) * sum_c |median(x)_c - median(exemplars)_c| / (MAD(exemplars)_c + eps)
## i.e. L1 over channels of the robust-standardised median offset. Dividing
## by C keeps the scale comparable across skills with different channel
## counts; it is a monotone rescaling and does not change any ordering.
##
## Reject rule (§3): `reject_distance = margin x max_loo`, where `max_loo` is
## the largest leave-one-out distance of an exemplar to the rest of its own
## label. Thresholds come from exemplars only — never from logged test
## observations (§4).
##
## Acceptance policy is **fixed and must never be changed**:
##   confidence >= ACCEPT_CONFIDENCE (0.8) and margin >= ACCEPT_MARGIN (0.2).
## The scorer only reports `confidence` and `margin`; `accepts()` applies the
## policy. When two labels are too close to separate, the verdict is the
## explicit `ambiguous` (with the competing labels named) so the UI can show
## the creature's confusion rather than a recognition (§4 "confusion is shown
## as visible hesitation, never as a recognition").
##
## Windows are plain `hexy/skill-window/1` dictionaries (§2):
##   {channels: Array, samples: int, tensor: PackedFloat32Array (C*T),
##    layout: "CT", status: "valid"|"rejected", status_reason: String, ...}

const ENGINE := "robust_state_v1"
const KIND := "state"

## Fixed acceptance policy — do not change.
const ACCEPT_CONFIDENCE := 0.8
const ACCEPT_MARGIN := 0.2

const EPS := 1e-6
const DEFAULT_MARGIN_FACTOR := 1.5 ## the `margin` of `reject = margin x max_loo`.
const MIN_MAD := 1e-3 ## floor so a perfectly constant exemplar set is not infinitely sharp.

const VERDICT_RECOGNIZED := "recognized"
const VERDICT_AMBIGUOUS := "ambiguous"
const VERDICT_UNSURE := "unsure"
const VERDICT_REJECTED := "rejected"
const VERDICT_ERROR := "error"


# --- robust statistics ------------------------------------------------------

static func median(values: Array) -> float:
	var n := values.size()
	if n == 0:
		return 0.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var mid := n / 2
	if n % 2 == 1:
		return float(sorted[mid])
	return 0.5 * (float(sorted[mid - 1]) + float(sorted[mid]))


## Median absolute deviation about the median.
static func mad(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var med := median(values)
	var deviations: Array = []
	for value in values:
		deviations.append(absf(float(value) - med))
	return median(deviations)


# --- window reduction -------------------------------------------------------

static func channel_count(window: Dictionary) -> int:
	return (window.get("channels", []) as Array).size()


## Per-channel {median, mad} of one window's `[C,T]` tensor.
## Returns {"ok": bool, "median": Array[float], "mad": Array[float], "error": String}.
static func summarize_window(window: Dictionary) -> Dictionary:
	if String(window.get("status", "")) != "valid":
		return {"ok": false, "error": String(window.get("status_reason", "rejected_window")),
			"median": [], "mad": []}
	var channels := channel_count(window)
	var samples := int(window.get("samples", 0))
	var tensor: PackedFloat32Array = window.get("tensor", PackedFloat32Array())
	if channels <= 0 or samples <= 0 or tensor.size() != channels * samples:
		return {"ok": false, "error": "malformed_window", "median": [], "mad": []}
	if String(window.get("layout", "CT")) != "CT":
		return {"ok": false, "error": "unsupported_layout", "median": [], "mad": []}

	var medians: Array = []
	var mads: Array = []
	for c in channels:
		var column: Array = []
		var base := c * samples
		for t in samples:
			column.append(float(tensor[base + t]))
		medians.append(median(column))
		mads.append(mad(column))
	return {"ok": true, "median": medians, "mad": mads, "error": ""}


static func _distance(observed_median: Array, ref_median: Array, ref_scale: Array) -> float:
	var channels := observed_median.size()
	if channels == 0:
		return INF
	var total := 0.0
	for c in channels:
		var scale: float = maxf(float(ref_scale[c]), MIN_MAD) + EPS
		total += absf(float(observed_median[c]) - float(ref_median[c])) / scale
	return total / float(channels)


static func _per_channel_contributions(observed_median: Array, ref_median: Array,
		ref_scale: Array) -> Array:
	var out: Array = []
	var channels := observed_median.size()
	for c in channels:
		var scale: float = maxf(float(ref_scale[c]), MIN_MAD) + EPS
		out.append(absf(float(observed_median[c]) - float(ref_median[c])) / (scale * float(channels)))
	return out


# --- fit --------------------------------------------------------------------

## Fit a state model.
## `exemplars_by_label`: {label: Array[skill_window]} — at least one window each.
## `options`: {"margin_factor": float}.
## Returns {"ok": bool, "error": String, "engine", "kind", "channels": int,
##          "labels": {label: {median, mad, reject_distance, max_loo,
##                             n_exemplars, channel_ids}}}.
static func fit(exemplars_by_label: Dictionary, options: Dictionary = {}) -> Dictionary:
	var margin_factor: float = float(options.get("margin_factor", DEFAULT_MARGIN_FACTOR))
	if exemplars_by_label.is_empty():
		return {"ok": false, "error": "no_exemplars", "engine": ENGINE, "kind": KIND}

	var channels := -1
	var channel_ids: Array = []
	var labels: Dictionary = {}

	for label_key in exemplars_by_label.keys():
		var label := String(label_key)
		var windows: Array = exemplars_by_label[label_key]
		if windows.is_empty():
			return {"ok": false, "error": "empty_label:%s" % label, "engine": ENGINE, "kind": KIND}

		var summaries: Array = []
		for window_value in windows:
			if typeof(window_value) != TYPE_DICTIONARY:
				return {"ok": false, "error": "malformed_exemplar", "engine": ENGINE, "kind": KIND}
			var window: Dictionary = window_value
			var summary := summarize_window(window)
			if not bool(summary["ok"]):
				return {"ok": false, "error": "exemplar_%s" % String(summary["error"]),
					"engine": ENGINE, "kind": KIND}
			var window_channels := channel_count(window)
			if channels < 0:
				channels = window_channels
				for entry in window.get("channels", []) as Array:
					channel_ids.append(String((entry as Dictionary).get("channel_id", "")))
			elif window_channels != channels:
				return {"ok": false, "error": "channel_count_mismatch", "engine": ENGINE, "kind": KIND}
			summaries.append(summary["median"])

		# Per-channel centre and spread across this label's exemplars.
		var centre: Array = []
		var spread: Array = []
		for c in channels:
			var column: Array = []
			for summary_medians in summaries:
				column.append(float((summary_medians as Array)[c]))
			centre.append(median(column))
			spread.append(mad(column))

		# Leave-one-out: each exemplar against the centre of the others.
		var max_loo := 0.0
		var loo_distances: Array = []
		var n := summaries.size()
		for i in n:
			var rest_centre: Array = []
			var rest_spread: Array = []
			for c in channels:
				var column: Array = []
				for j in n:
					if j != i:
						column.append(float((summaries[j] as Array)[c]))
				if column.is_empty():
					# Single exemplar: fall back to the label's own statistics.
					rest_centre.append(float(centre[c]))
					rest_spread.append(float(spread[c]))
				else:
					rest_centre.append(median(column))
					rest_spread.append(mad(column))
			var d := _distance(summaries[i], rest_centre, rest_spread)
			loo_distances.append(d)
			max_loo = maxf(max_loo, d)

		# A single exemplar (or a perfectly repeatable set) has max_loo = 0;
		# the reject distance must still admit the exemplar itself, so it is
		# floored at the margin factor in robust-MAD units.
		var reject_distance: float = margin_factor * maxf(max_loo, 1.0)

		labels[label] = {
			"median": centre,
			"mad": spread,
			"max_loo": max_loo,
			"loo_distances": loo_distances,
			"reject_distance": reject_distance,
			"n_exemplars": n,
		}

	return {
		"ok": true, "error": "", "engine": ENGINE, "kind": KIND,
		"channels": channels, "channel_ids": channel_ids,
		"margin_factor": margin_factor, "labels": labels,
	}


# --- score ------------------------------------------------------------------

static func _error(reason: String) -> Dictionary:
	return {
		"ok": false, "engine": ENGINE, "kind": KIND, "verdict": VERDICT_ERROR,
		"error": reason, "label": "", "distance": INF, "confidence": 0.0,
		"margin": 0.0, "accepted": false, "ambiguous_labels": [],
		"distances": {}, "contributions": [],
	}


## Score one window against a fitted model.
## Returns a result whose `confidence` and `margin` feed the fixed acceptance
## policy in `accepts()`, plus `verdict` in
## {recognized, ambiguous, unsure, rejected, error}.
static func score(model: Dictionary, window: Dictionary) -> Dictionary:
	if not bool(model.get("ok", false)):
		return _error("model_not_fitted")
	var summary := summarize_window(window)
	if not bool(summary["ok"]):
		return _error(String(summary["error"]))
	if channel_count(window) != int(model.get("channels", -1)):
		return _error("channel_count_mismatch")

	var labels: Dictionary = model.get("labels", {})
	var observed: Array = summary["median"]

	var distances: Dictionary = {}
	var best_label := ""
	var best_d := INF
	var second_d := INF
	for label_key in labels.keys():
		var entry: Dictionary = labels[label_key]
		var d := _distance(observed, entry["median"], entry["mad"])
		distances[String(label_key)] = d
		if d < best_d:
			second_d = best_d
			best_d = d
			best_label = String(label_key)
		elif d < second_d:
			second_d = d

	if best_label == "":
		return _error("no_labels")

	var best_entry: Dictionary = labels[best_label]
	var reject_distance: float = float(best_entry["reject_distance"])
	var contributions := _per_channel_contributions(observed, best_entry["median"], best_entry["mad"])

	# Ratio of the observed distance to the label's reject distance. r = 0 is
	# a perfect match, r = 1 sits exactly on the reject boundary.
	var ratio: float = best_d / maxf(reject_distance, EPS)
	var confidence: float = clampf(1.0 - 0.5 * ratio, 0.0, 1.0)

	# With a single label there is no rival, so the margin is measured against
	# the reject boundary instead of a second label.
	var rival: float = second_d if is_finite(second_d) else reject_distance
	var margin: float = clampf((rival - best_d) / maxf(rival + best_d, EPS), 0.0, 1.0)

	var ambiguous_labels: Array = []
	if is_finite(second_d):
		for label_key in distances.keys():
			var d: float = float(distances[label_key])
			# §4: two skills whose D differ by < 10% are a confusion.
			if d <= best_d * 1.1 + EPS:
				ambiguous_labels.append(String(label_key))

	# Order matters: a tie between two labels is a *confusion*, and the UI must
	# show that hesitation even when both candidates also sit outside their
	# reject distance. Only an unambiguous miss is a plain rejection.
	var verdict := VERDICT_UNSURE
	if ambiguous_labels.size() > 1:
		verdict = VERDICT_AMBIGUOUS
	elif best_d > reject_distance:
		verdict = VERDICT_REJECTED
	elif margin < ACCEPT_MARGIN:
		verdict = VERDICT_AMBIGUOUS
	elif confidence >= ACCEPT_CONFIDENCE:
		verdict = VERDICT_RECOGNIZED

	var result := {
		"ok": true, "engine": ENGINE, "kind": KIND, "error": "",
		"label": best_label, "distance": best_d, "reject_distance": reject_distance,
		"second_distance": second_d, "distances": distances,
		"confidence": confidence, "margin": margin, "verdict": verdict,
		"ambiguous_labels": ambiguous_labels if ambiguous_labels.size() > 1 else [],
		"contributions": contributions, "channel_ids": model.get("channel_ids", []),
	}
	result["accepted"] = accepts(result)
	return result


## The fixed acceptance policy. Never change these bounds.
static func accepts(result: Dictionary) -> bool:
	if not bool(result.get("ok", false)):
		return false
	if String(result.get("verdict", "")) != VERDICT_RECOGNIZED:
		return false
	return float(result.get("confidence", 0.0)) >= ACCEPT_CONFIDENCE \
			and float(result.get("margin", 0.0)) >= ACCEPT_MARGIN
