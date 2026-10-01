class_name WatcherEvaluate
extends RefCounted

## Session-separated split + replay metrics (watcher-contracts.md v2,
## "Skill" invariants). Pure: no Time.*, no engine access.


## {train_skill, heldout} or {error}. `heldout_sessions`: Array[String].
static func split_by_session(skill: Dictionary, heldout_sessions: Array) -> Dictionary:
	var err: String = check_sessions(skill, heldout_sessions)
	if err != "":
		return {"error": err}

	var examples: Array = skill.get("examples", [])
	var ids: Array = skill.get("example_ids", [])
	var labels: Array = skill.get("example_labels", [])
	var sessions: Array = skill.get("example_session_ids", [])

	var train: Dictionary = (skill as Dictionary).duplicate(true)
	var held: Dictionary = (skill as Dictionary).duplicate(true)
	for key in ["examples", "example_ids", "example_labels", "example_session_ids"]:
		train[key] = []
		held[key] = []

	for i in examples.size():
		var bucket: Dictionary = held if heldout_sessions.has(sessions[i]) else train
		(bucket["examples"] as Array).append(examples[i])
		(bucket["example_ids"] as Array).append(ids[i])
		(bucket["example_labels"] as Array).append(labels[i])
		(bucket["example_session_ids"] as Array).append(sessions[i])

	# Normalization must reflect only what the trained model actually sees:
	# recompute norm_mean/norm_std from the retained training examples, never
	# copy the parent skill's stats (those may include held-out sessions).
	var dim: int = int(skill.get("feature_dim", -1))
	var stats: Dictionary = _norm_stats(train["examples"] as Array, dim)
	train["norm_mean"] = stats["mean"]
	train["norm_std"] = stats["std"]

	return {"train_skill": train, "heldout": held}


## Per-dimension mean/std over `examples` (each a JSON number array of length
## `dim`). `std < 1e-6` clamps to 1.0 (watcher-contracts.md v2, "Feature and
## detector specification" #1). Returns {"mean": Array, "std": Array}.
static func _norm_stats(examples: Array, dim: int) -> Dictionary:
	var mean: Array = []
	var std: Array = []
	mean.resize(maxi(dim, 0))
	std.resize(maxi(dim, 0))
	mean.fill(0.0)
	std.fill(1.0)
	if dim <= 0 or examples.is_empty():
		return {"mean": mean, "std": std}

	var sums: Array = []
	sums.resize(dim)
	sums.fill(0.0)
	var n: int = 0
	for ex in examples:
		var floats: Variant = WatcherContracts.floats_from_json(ex, dim)
		if typeof(floats) == TYPE_STRING:
			continue
		var f: PackedFloat32Array = floats
		for d in dim:
			sums[d] = float(sums[d]) + float(f[d])
		n += 1
	if n == 0:
		return {"mean": mean, "std": std}
	for d in dim:
		mean[d] = float(sums[d]) / float(n)

	var sq_sums: Array = []
	sq_sums.resize(dim)
	sq_sums.fill(0.0)
	for ex in examples:
		var floats2: Variant = WatcherContracts.floats_from_json(ex, dim)
		if typeof(floats2) == TYPE_STRING:
			continue
		var f2: PackedFloat32Array = floats2
		for d in dim:
			var diff: float = float(f2[d]) - float(mean[d])
			sq_sums[d] = float(sq_sums[d]) + diff * diff
	for d in dim:
		var variance: float = float(sq_sums[d]) / float(n)
		var sd: float = sqrt(variance)
		std[d] = 1.0 if sd < 1e-6 else sd
	return {"mean": mean, "std": std}


## "" when the split is usable, else a reason (`insufficient_sessions`, ...).
static func check_sessions(skill: Dictionary, heldout_sessions: Array) -> String:
	var labels: Array = skill.get("example_labels", [])
	var sessions: Array = skill.get("example_session_ids", [])
	if labels.is_empty() or labels.size() != sessions.size():
		return "insufficient_sessions"

	var by_label_sessions: Dictionary = {}
	for i in labels.size():
		var label: String = String(labels[i])
		var s: String = String(sessions[i])
		if not by_label_sessions.has(label):
			by_label_sessions[label] = {}
		(by_label_sessions[label] as Dictionary)[s] = true

	for label in ["running", "finished"]:
		var distinct: int = (by_label_sessions.get(label, {}) as Dictionary).size()
		if distinct < 2:
			return "insufficient_sessions"

	# Both sides of the split must retain adequate label coverage: a split
	# that empties one side of "running"/"finished" examples produces a
	# skill (or an evaluation) with nothing to train or nothing to score.
	var held_labels: Dictionary = {}
	var train_labels: Dictionary = {}
	for i in labels.size():
		if heldout_sessions.has(sessions[i]):
			held_labels[String(labels[i])] = true
		else:
			train_labels[String(labels[i])] = true
	for label in ["running", "finished"]:
		if not held_labels.has(label) or not train_labels.has(label):
			return "insufficient_sessions"
	return ""


## Declared tolerance for matching a detection to a timestamped truth event
## (seconds). A detection and a truth finish match only within this window.
const DEFAULT_MATCH_TOLERANCE_S: float = 2.0


## Per-session replay of `sessions` (fixture-shaped: {session_id, windows,
## truth}) against `skill`. Deterministic: same inputs -> same metrics.
## `truth` may declare multiple cycles via `finish_ats` (Array of float
## timestamps); a single `finish_at` is treated as `finish_ats: [finish_at]`
## for backward compatibility. Truth timestamps outside the observation
## interval (before the first window or after the last) are censored: they
## are neither an expected finish nor able to cause a "missed" count.
static func replay(skill: Dictionary, sessions: Array, tolerance_s: float = DEFAULT_MATCH_TOLERANCE_S) -> Dictionary:
	var per_session: Dictionary = {}
	for sess in sessions:
		var s: Dictionary = sess
		var session_id: String = String(s.get("session_id", ""))
		var machine := WatcherMachine.new(skill, session_id, String(s.get("source", "mic_fixture")))
		var windows: Array = s.get("windows", [])
		var truth: Dictionary = s.get("truth", {})

		var obs_min = null
		var obs_max = null
		for w0 in windows:
			var t0: float = float((w0 as Dictionary).get("t", 0.0))
			if obs_min == null or t0 < float(obs_min):
				obs_min = t0
			if obs_max == null or t0 > float(obs_max):
				obs_max = t0

		var raw_truth: Array = []
		if truth.has("finish_ats") and typeof(truth["finish_ats"]) == TYPE_ARRAY:
			raw_truth = truth["finish_ats"]
		elif truth.get("finish_at", null) != null:
			raw_truth = [truth["finish_at"]]

		var expected: Array = []       # truth times within the observation interval
		var censored_count: int = 0
		for t in raw_truth:
			var tf: float = float(t)
			if obs_min == null or tf < float(obs_min) or tf > float(obs_max) + tolerance_s:
				censored_count += 1
			else:
				expected.append(tf)

		var detections: Array = []
		var unknown_count: int = 0
		var i: int = 0
		for w in windows:
			var win: Dictionary = w
			var raw_f: Variant = win.get("f", [])
			var floats: Variant = WatcherContracts.floats_from_json(raw_f, int(s.get("feature_dim", -1)))
			var feats: PackedFloat32Array
			if typeof(floats) == TYPE_STRING:
				# floats_from_json can return a reason String instead of a
				# PackedFloat32Array (bad type, wrong dim, nonfinite); guard
				# against silently handing that String on as "features" and
				# count it instead of letting it poison scoring downstream.
				unknown_count += 1
				feats = PackedFloat32Array()
			else:
				feats = floats
			var obs: Dictionary = WatcherContracts.observation(
				"%s-w%d" % [session_id, i], session_id, String(s.get("source", "mic_fixture")),
				float(win.get("t", 0.0)), String(s.get("feature_schema", "")),
				feats, float(win.get("q", 1.0)), bool(win.get("missing", false)))
			if typeof(floats) == TYPE_STRING:
				obs["features"] = raw_f  # keep the bad raw value for validate() to reject
			var now_mono: float = float(win.get("t", 0.0))
			for outcome in machine.step(obs, now_mono):
				var o: Dictionary = outcome
				if String(o.get("type", "")) == "event":
					var ev: Dictionary = o.get("event", {})
					if String(ev.get("state", "")) == "finished":
						detections.append(now_mono)
			i += 1

		# Greedy nearest-neighbor matching within tolerance: each detection
		# may match at most one truth event and vice versa.
		var truth_used: Array = []
		truth_used.resize(expected.size())
		truth_used.fill(false)
		var matched_latencies: Array = []
		var false_alerts: int = 0
		for d in detections:
			var best_idx: int = -1
			var best_dist: float = INF
			for j in expected.size():
				if truth_used[j]:
					continue
				var dt: float = float(d) - float(expected[j])
				if dt >= 0.0 and dt <= tolerance_s and dt < best_dist:
					best_dist = dt
					best_idx = j
			if best_idx >= 0:
				truth_used[best_idx] = true
				matched_latencies.append(float(d) - float(expected[best_idx]))
			else:
				false_alerts += 1

		var missed_count: int = 0
		for used in truth_used:
			if not used:
				missed_count += 1
		var missed: bool = missed_count > 0

		var detected_finish = detections[0] if not detections.is_empty() else null
		var expected_finish = expected[0] if not expected.is_empty() else null
		var latency = matched_latencies[0] if not matched_latencies.is_empty() else null

		per_session[session_id] = {
			"expected_finish": expected_finish,
			"detected_finish": detected_finish,
			"detections": detections.duplicate(),
			"expected": expected.duplicate(),
			"matched_count": matched_latencies.size(),
			"false_alerts": false_alerts,
			"missed_count": missed_count,
			"censored_count": censored_count,
			"unknown_count": unknown_count,
			"latency": latency,
			"latencies": matched_latencies.duplicate(),
			"missed": missed,
		}
	return per_session
