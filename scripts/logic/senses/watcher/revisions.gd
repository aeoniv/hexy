class_name WatcherRevisions
extends RefCounted

## Corrections -> candidate skill revision; activate/rollback decision
## (watcher-contracts.md v2, "Skill" invariants: "A revision is activated
## only after held-out replay evaluation; the previous revision is retained
## for rollback"). Pure: no Time.*, no engine access.


## Builds a candidate revision of `skill` from a correction Event.
## `windows`: Array of {"id","features","session_id"} observation-shaped
## dicts the correction refers to (used to add/adjust an example).
static func propose(skill: Dictionary, correction_ev: Dictionary, windows: Array) -> Dictionary:
	var candidate: Dictionary = (skill as Dictionary).duplicate(true)
	candidate["revision"] = int(skill.get("revision", 1)) + 1
	candidate["parent_revision"] = int(skill.get("revision", 1))

	var label: String = String(correction_ev.get("correction_label", ""))
	var new_label := ""
	match label:
		"only_pause":
			new_label = "pause"
		"wrong_sound":
			# Never added as a training example -- the corrected windows are
			# discarded, not relabelled to a wrong class. This proposes no
			# skill revision at all (see the empty-label early return below);
			# it does not remove any existing example from the skill. The
			# contract does not specify example-removal semantics for
			# wrong_sound (see docs/plans/claude-watcher-result.md,
			# "Contract questions").
			new_label = ""
		"correct":
			new_label = "finished"
		_:
			new_label = ""

	if new_label == "":
		return candidate

	for w in windows:
		var win: Dictionary = w
		(candidate["examples"] as Array).append(win.get("features", []))
		(candidate["example_ids"] as Array).append(String(win.get("id", "")))
		(candidate["example_labels"] as Array).append(new_label)
		(candidate["example_session_ids"] as Array).append(String(win.get("session_id", "")))
	return candidate


## Accept the candidate only if held-out replay is not worse than the active
## revision's: no more false alerts, no more missed finishes. Fails closed
## (returns false) whenever the evidence itself is missing or malformed --
## it never defaults a hole in the evidence to zero.
static func accept(candidate: Dictionary, active: Dictionary, replay_new: Dictionary, replay_old: Dictionary) -> bool:
	if WatcherContracts.validate("skill", candidate) != "":
		return false
	if WatcherContracts.validate("skill", active) != "":
		return false

	if replay_new.is_empty() or replay_old.is_empty():
		return false

	var new_sessions: Dictionary = {}
	for k in replay_new.keys():
		new_sessions[String(k)] = true
	var old_sessions: Dictionary = {}
	for k in replay_old.keys():
		old_sessions[String(k)] = true
	if new_sessions.size() != old_sessions.size():
		return false
	for s in new_sessions.keys():
		if not old_sessions.has(s):
			return false

	# No session may be both a held-out replay session and a training
	# session of either skill -- otherwise "held-out" evidence is really
	# training performance in disguise.
	var candidate_train: Dictionary = {}
	for s in (candidate.get("example_session_ids", []) as Array):
		candidate_train[String(s)] = true
	var active_train: Dictionary = {}
	for s in (active.get("example_session_ids", []) as Array):
		active_train[String(s)] = true
	for s in new_sessions.keys():
		if candidate_train.has(s) or active_train.has(s):
			return false

	var new_false: int = 0
	var new_missed: int = 0
	for session_id in replay_new:
		var r: Dictionary = replay_new[session_id]
		if not _metrics_complete(r):
			return false
		new_false += int(r.get("false_alerts", 0))
		new_missed += int(r.get("missed_count", 0))
	var old_false: int = 0
	var old_missed: int = 0
	for session_id in replay_old:
		var r2: Dictionary = replay_old[session_id]
		if not _metrics_complete(r2):
			return false
		old_false += int(r2.get("false_alerts", 0))
		old_missed += int(r2.get("missed_count", 0))
	return new_false <= old_false and new_missed <= old_missed


## A replay metrics dict must carry `false_alerts` (finite number) and
## `missed_count` (finite number) to count as evidence. Missing or
## non-finite fields fail the whole acceptance closed.
static func _metrics_complete(r: Dictionary) -> bool:
	if not r.has("false_alerts") or not r.has("missed_count"):
		return false
	var fa: Variant = r["false_alerts"]
	if typeof(fa) != TYPE_INT and typeof(fa) != TYPE_FLOAT:
		return false
	if is_nan(float(fa)) or is_inf(float(fa)):
		return false
	var mc: Variant = r["missed_count"]
	if typeof(mc) != TYPE_INT and typeof(mc) != TYPE_FLOAT:
		return false
	if is_nan(float(mc)) or is_inf(float(mc)):
		return false
	return true
