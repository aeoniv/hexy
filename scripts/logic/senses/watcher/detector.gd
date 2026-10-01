class_name WatcherDetector
extends RefCounted

## Per-window usability and classification (watcher-contracts.md v2,
## "Feature and detector specification"). Pure: no Time.*, no engine access;
## every clock value is injected.

const VERSION := "watcher/detector/nearest_example/2"


## "" when usable, else one of stale/future/missing/low_quality/
## out_of_order/invalid:<reason>.
static func usable(obs: Dictionary, skill: Dictionary, now_mono: float,
		session_id: String, last_ts) -> String:
	var reason := WatcherContracts.validate("observation", obs,
		int(skill.get("feature_dim", -1)), String(skill.get("feature_schema", "")))
	if reason != "":
		return "invalid:%s" % reason
	if String(obs.get("session_id", "")) != session_id:
		return "invalid:session_mismatch"
	# Future/stale/out-of-order are checked before the missing-window check:
	# a missing window can still carry a bogus ts_mono (e.g. a gap-filled
	# placeholder), and that must not poison the out-of-order guard by being
	# accepted as "missing" before its timestamp is judged.
	var ts_mono: float = float(obs.get("ts_mono", 0.0))
	var max_obs_age_s: float = float(skill.get("max_obs_age_s", 5.0))
	if ts_mono > now_mono:
		return "future"
	if now_mono - ts_mono > max_obs_age_s:
		return "stale"
	if last_ts != null and ts_mono <= float(last_ts):
		return "out_of_order"
	if bool(obs.get("missing", false)):
		return "missing"
	if float(obs.get("quality", 0.0)) < float(skill.get("min_quality", 0.0)):
		return "low_quality"
	return ""


## {"verdict": String, "label": String, "d_min": float, "d_second": float, "score": float}
## verdict in {running, finished, pause, unknown}.
static func classify(features: PackedFloat32Array, skill: Dictionary) -> Dictionary:
	var dim: int = int(skill.get("feature_dim", -1))
	# Guard the incoming features the same way WatcherDetectorV3.classify does:
	# round-trip through floats_from_json so NaN/Inf values and a
	# feature_dim mismatch are rejected instead of silently propagating.
	var parsed_x: Variant = WatcherContracts.floats_from_json(
		WatcherContracts.floats_to_json(features), dim)
	if typeof(parsed_x) == TYPE_STRING:
		return {"verdict": "unknown", "label": "", "d_min": INF, "d_second": INF, "score": 0.0}

	var mean: Variant = WatcherContracts.floats_from_json(skill.get("norm_mean", []), -1)
	var std: Variant = WatcherContracts.floats_from_json(skill.get("norm_std", []), -1)
	var mean_a: PackedFloat32Array = mean if typeof(mean) != TYPE_STRING else PackedFloat32Array()
	var std_a: PackedFloat32Array = std if typeof(std) != TYPE_STRING else PackedFloat32Array()
	var x: PackedFloat32Array = WatcherFeatures.normalize(parsed_x, mean_a, std_a)

	var examples: Array = skill.get("examples", [])
	var labels: Array = skill.get("example_labels", [])
	if examples.size() != labels.size():
		return {"verdict": "unknown", "label": "", "d_min": INF, "d_second": INF, "score": 0.0}
	var by_label := {}
	for i in examples.size():
		var ef: Variant = WatcherContracts.floats_from_json(examples[i], dim)
		if typeof(ef) == TYPE_STRING:
			continue
		var ex: PackedFloat32Array = WatcherFeatures.normalize(ef, mean_a, std_a)
		if ex.size() != x.size():
			continue
		var d: float = WatcherFeatures.distance(x, ex)
		var label: String = String(labels[i])
		if not by_label.has(label) or d < float(by_label[label]):
			by_label[label] = d

	if by_label.is_empty():
		return {"verdict": "unknown", "label": "", "d_min": INF, "d_second": INF, "score": 0.0}

	var sorted_labels: Array = by_label.keys()
	sorted_labels.sort_custom(func(a, b): return float(by_label[a]) < float(by_label[b]))
	var nearest: String = sorted_labels[0]
	var d_min: float = float(by_label[nearest])
	var d_second: float = float(by_label[sorted_labels[1]]) if sorted_labels.size() > 1 else INF
	var s: float = WatcherFeatures.score(d_min)

	var verdict := nearest
	if d_min > float(skill.get("reject_distance", INF)) or s < float(skill.get("threshold", 0.0)):
		verdict = "unknown"
	elif sorted_labels.size() > 1 and nearest != sorted_labels[1] and \
			(d_second - d_min) < float(skill.get("margin", 0.0)):
		verdict = "unknown"

	return {"verdict": verdict, "label": nearest, "d_min": d_min, "d_second": d_second, "score": s}
