class_name WatcherContracts
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## Watcher contracts v2 (docs/plans/watcher-contracts.md). Pure data shapes
## and validators only: no Time.*, no OS.*, no Engine.*, no Input.*, no
## FileAccess, no Consents. references anywhere in this file.

const V_CAP := "watcher/capability/2"
const V_OBS := "watcher/observation/2"
const V_EVENT := "watcher/event/2"
const V_RECEIPT := "watcher/receipt/2"
const V_SKILL := "watcher/skill/2"

const OBS_SOURCES := ["mic", "mic_fixture"]
const EVENT_KINDS := ["finish_detected", "correction"]
const EVENT_STATES := ["candidate", "finished", "rejected", "expired", "recorded"]
const CORRECTION_LABELS := ["correct", "only_pause", "wrong_sound"]
const RECEIPT_DOORS := [Spine.OUT_SPEAKER, Spine.OUT_HAPTIC, Spine.OUT_SCREEN, Spine.OUT_RADIO]
const RECEIPT_PROVENANCE := ["live", "fixture"]
const RECEIPT_STATUS := ["requested", "executed", "failed", "cancelled"]
const EXAMPLE_LABELS := ["running", "finished", "pause"]


## ---------------------------------------------------------------- Observation
static func observation(id: String, session_id: String, source: String,
		ts_mono: float, schema: String, features: PackedFloat32Array,
		quality: float, missing: bool, ts_wall = null) -> Dictionary:
	return {
		"version": V_OBS,
		"id": id,
		"session_id": session_id,
		"source": source,
		"ts_mono": ts_mono,
		"ts_wall": ts_wall,
		"feature_schema": schema,
		"features": floats_to_json(features),
		"quality": quality,
		"missing": missing,
	}


## -------------------------------------------------------------------- floats
## JSON Array -> PackedFloat32Array, or a reason String on failure.
static func floats_from_json(v: Variant, dim: int) -> Variant:
	if typeof(v) != TYPE_ARRAY:
		return "bad_type"
	var a: Array = v
	if dim >= 0 and a.size() != dim:
		return "wrong_dim"
	if not is_finite_array(a):
		return "nonfinite"
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i in a.size():
		out[i] = float(a[i])
	return out


static func floats_to_json(a: PackedFloat32Array) -> Array:
	var out: Array = []
	for x in a:
		out.append(x)
	return out


static func is_finite_array(a: Array) -> bool:
	for x in a:
		if typeof(x) != TYPE_INT and typeof(x) != TYPE_FLOAT:
			return false
		var f := float(x)
		if is_nan(f) or is_inf(f):
			return false
	return true


## ------------------------------------------------------------------ validate
## kind in {"capability","observation","event","receipt","skill"}.
## Returns "" when the record is valid, else a reason string.
static func validate(kind: String, rec: Dictionary, feature_dim: int = -1,
		schema: String = "") -> String:
	match kind:
		"capability":
			return _validate_capability(rec)
		"observation":
			return _validate_observation(rec, feature_dim, schema)
		"event":
			return _validate_event(rec)
		"receipt":
			return _validate_receipt(rec)
		"skill":
			return _validate_skill(rec)
		_:
			return "bad_type"


static func _has_str(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and typeof(rec[key]) == TYPE_STRING


static func _has_num(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and (typeof(rec[key]) == TYPE_INT or typeof(rec[key]) == TYPE_FLOAT)


static func _has_bool(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and typeof(rec[key]) == TYPE_BOOL


static func _validate_capability(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_CAP:
		return "version_mismatch"
	for k in ["source", "permission", "session_id"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not _has_bool(rec, "available"):
		return "missing_field"
	if not OBS_SOURCES.has(rec["source"]):
		return "bad_enum"
	if not ["granted", "denied", "undetermined", "not_applicable"].has(rec["permission"]):
		return "bad_enum"
	if not _has_num(rec, "supported_rate_hz") or not _has_num(rec, "checked_ts_mono"):
		return "missing_field"
	if not rec.has("voice_consent") or not (rec["voice_consent"] == null or typeof(rec["voice_consent"]) == TYPE_BOOL):
		return "bad_type"
	if String(rec["source"]) == "mic_fixture":
		if rec["permission"] != "not_applicable" or rec.get("voice_consent", null) != null:
			return "bad_enum"
	if String(rec["source"]) == "mic" and bool(rec.get("available", false)):
		if String(rec["permission"]) != "granted" or rec.get("voice_consent", null) != true:
			return "bad_enum"
	return ""


static func _validate_observation(rec: Dictionary, feature_dim: int, schema: String) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_OBS:
		return "version_mismatch"
	for k in ["id", "session_id", "source", "feature_schema"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not OBS_SOURCES.has(rec["source"]):
		return "bad_enum"
	if not _has_num(rec, "ts_mono"):
		return "missing_field"
	if not _has_bool(rec, "missing"):
		return "missing_field"
	# Quality is 0..1; a missing quality field validates as quality 0 (default).
	if rec.has("quality"):
		if not _has_num(rec, "quality"):
			return "bad_type"
		var q: float = float(rec["quality"])
		if q < 0.0 or q > 1.0:
			return "bad_type"
	if not rec.has("ts_wall") or not (rec["ts_wall"] == null or _has_num(rec, "ts_wall")):
		return "bad_type"
	if schema != "" and String(rec["feature_schema"]) != schema:
		return "schema_mismatch"
	if not rec.has("features"):
		return "missing_field"
	var floats: Variant = floats_from_json(rec["features"], feature_dim)
	if typeof(floats) == TYPE_STRING:
		return String(floats)
	return ""


static func _validate_event(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_EVENT:
		return "version_mismatch"
	for k in ["id", "skill_id", "detector_version", "source", "session_id", "kind", "state"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not EVENT_KINDS.has(rec["kind"]):
		return "bad_enum"
	if not EVENT_STATES.has(rec["state"]):
		return "bad_enum"
	if not _has_num(rec, "skill_revision") or not _has_num(rec, "score"):
		return "missing_field"
	if not _has_num(rec, "created_ts_mono") or not _has_num(rec, "expiry_ts_mono"):
		return "missing_field"
	if not _has_num(rec, "state_ts_mono"):
		return "missing_field"
	if not rec.has("reason") or typeof(rec["reason"]) != TYPE_STRING:
		return "missing_field"
	if not rec.has("observation_ids") or typeof(rec["observation_ids"]) != TYPE_ARRAY:
		return "missing_field"
	if String(rec["kind"]) == "finish_detected" and (rec["observation_ids"] as Array).is_empty():
		return "missing_field"
	if not rec.has("supersedes_id") or not (rec["supersedes_id"] == null or typeof(rec["supersedes_id"]) == TYPE_STRING):
		return "bad_type"
	if not rec.has("correction_label") or not (rec["correction_label"] == null or CORRECTION_LABELS.has(rec["correction_label"])):
		return "bad_enum"
	if String(rec["kind"]) == "correction" and rec["supersedes_id"] == null:
		return "missing_field"
	return ""


static func _validate_receipt(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_RECEIPT:
		return "version_mismatch"
	for k in ["id", "event_id", "action_id", "door", "provenance", "session_id", "status"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not RECEIPT_DOORS.has(rec["door"]):
		return "bad_enum"
	if not RECEIPT_PROVENANCE.has(rec["provenance"]):
		return "bad_enum"
	if not RECEIPT_STATUS.has(rec["status"]):
		return "bad_enum"
	if not _has_num(rec, "requested_ts_mono"):
		return "missing_field"
	if not rec.has("executed_ts_mono") or not (rec["executed_ts_mono"] == null or _has_num(rec, "executed_ts_mono")):
		return "bad_type"
	if String(rec["status"]) != "executed" and rec["executed_ts_mono"] != null:
		return "bad_type"
	if String(rec["status"]) == "executed" and rec["executed_ts_mono"] == null:
		return "missing_field"
	if not rec.has("reason") or typeof(rec["reason"]) != TYPE_STRING:
		return "missing_field"
	if ["failed", "cancelled"].has(rec["status"]) and String(rec["reason"]) == "":
		return "missing_field"
	return ""


static func _validate_skill(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_SKILL:
		return "version_mismatch"
	for k in ["id", "name", "feature_schema"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not _has_num(rec, "revision") or not _has_num(rec, "feature_dim"):
		return "missing_field"
	var dim := int(rec["feature_dim"])
	if dim <= 0:
		return "bad_type"
	if not rec.has("parent_revision") or not (rec["parent_revision"] == null or _has_num(rec, "parent_revision")):
		return "bad_type"
	for k in ["norm_mean", "norm_std"]:
		if not rec.has(k):
			return "missing_field"
		var f: Variant = floats_from_json(rec[k], dim)
		if typeof(f) == TYPE_STRING:
			return String(f)
	for k in ["threshold", "reject_distance", "margin", "min_quality", "min_run_s",
			"min_finish_s", "max_run_gap_s", "candidate_ttl_s", "dedupe_rearm_s"]:
		if not _has_num(rec, k):
			return "missing_field"
	var max_obs_age_s: float = float(rec.get("max_obs_age_s", 5.0))
	var max_gap_s: float = float(rec.get("max_gap_s", 2.0))
	if max_obs_age_s <= 0.0 or max_gap_s <= 0.0:
		return "bad_type"
	for k in ["examples", "example_ids", "example_labels", "example_session_ids"]:
		if not rec.has(k) or typeof(rec[k]) != TYPE_ARRAY:
			return "missing_field"
	var examples: Array = rec["examples"]
	var ids: Array = rec["example_ids"]
	var labels: Array = rec["example_labels"]
	var sessions: Array = rec["example_session_ids"]
	if ids.size() != examples.size() or labels.size() != examples.size() or sessions.size() != examples.size():
		return "wrong_dim"
	for i in examples.size():
		var ef: Variant = floats_from_json(examples[i], dim)
		if typeof(ef) == TYPE_STRING:
			return String(ef)
		if not EXAMPLE_LABELS.has(labels[i]):
			return "bad_enum"
		if typeof(ids[i]) != TYPE_STRING or typeof(sessions[i]) != TYPE_STRING:
			return "bad_type"
	return ""
