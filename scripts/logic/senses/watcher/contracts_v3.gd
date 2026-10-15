class_name WatcherContractsV3
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")

## Watcher contracts v3 (docs/plans/live-learning-contracts.md, FROZEN).
## Pure data shapes and validators only: no Time.*, no OS.*, no Engine.*, no
## Input.*, no FileAccess, no Consents. references anywhere in this file.
##
## This is the Claude-track v3 surface. It does NOT read or migrate v2
## records: `WatcherContracts` (contracts.gd) stays the separate, read-only
## legacy v2 reader. There is no v2 -> v3 converter (frozen doc 0.1 #1).

const V_CAP := "watcher/capability/3"
const V_OBS := "watcher/observation/3"
const V_EVENT := "watcher/event/3"
const V_RECEIPT := "watcher/receipt/3"
const V_SKILL := "watcher/skill/3"
const V_RECORDING := "watcher/recording/3"
const V_CONSENT := "watcher/consent/3"
const DETECTOR_VERSION := "watcher/detector/nearest_example/3"

## -------------------------------------------------------------------- enums

const LIVE_SOURCES := ["mic", "light", "proximity", "battery", "motion", "magnetic"]
const FIXTURE_SOURCES := [
	"mic_fixture", "light_fixture", "proximity_fixture",
	"battery_fixture", "motion_fixture", "magnetic_fixture",
]
const ALL_SOURCES := LIVE_SOURCES + FIXTURE_SOURCES

const PROVENANCE := ["live", "recording_heldout", "fixture"]
const CLOCK_DOMAINS := ["elapsed_realtime", "godot_poll", "replay"]
const REPORTING_MODES := ["continuous", "on_change", "one_shot", "poll"]
const PERMISSION_STATES := ["granted", "denied", "undetermined", "not_applicable"]
const CONSENT_KEYS := ["voice", "body", ""]
const CAP_STATES := [
	"available", "permission_denied", "consent_revoked",
	"temporarily_unavailable", "physically_absent", "unsupported",
]
const STATUS_REASONS := [
	"", "no_sample_yet", "sentinel", "unverified_zero", "permission_denied",
	"consent_revoked", "sensor_absent", "os_throttled", "stale_sample", "adapter_error",
	"os_silenced", "mic_preempted",
]
const TASK_TYPES := ["completion"]
const EXAMPLE_LABELS := ["running", "finished", "pause", "negative"]
const EVENT_STATES := ["candidate", "finished", "rejected", "expired", "recorded"]
const EVENT_REASONS := [
	"", "resumed", "pause", "negative", "expired", "disarmed",
	"consent_revoked", "unable_to_observe", "hold_satisfied",
]
const EVENT_KINDS := ["finish_detected", "correction"]
const CORRECTION_LABELS := ["correct", "only_pause", "wrong_sound"]
const RECEIPT_DOORS := [Spine.OUT_SPEAKER, Spine.OUT_HAPTIC, Spine.OUT_SCREEN, Spine.OUT_RADIO]
const RECEIPT_PROVENANCE := ["live", "fixture"]
const RECEIPT_STATUS := ["requested", "executed", "failed", "cancelled"]
const DELIVERY_LEVELS := ["physical_actuation", "software_submitted", "none"]
const RECORDING_PURPOSE := ["heldout_eval"]
const DELETION_REASONS := ["", "user", "expired", "consent_revoked"]
const CONSENT_RECORD_KEYS := ["voice", "vision", "body", "agent"]

## -------------------------------------------------------- feature schemas
## schema -> {source, dim, max_obs_age_s, max_gap_s}
const FEATURE_SCHEMAS := {
	"watcher/features/band_energy/1": {"source": "mic", "dim": 4, "max_obs_age_s": 5.0, "max_gap_s": 2.0},
	"watcher/features/light/1": {"source": "light", "dim": 3, "max_obs_age_s": 10.0, "max_gap_s": 10.0},
	"watcher/features/proximity/1": {"source": "proximity", "dim": 2, "max_obs_age_s": 30.0, "max_gap_s": 30.0},
	"watcher/features/battery/1": {"source": "battery", "dim": 3, "max_obs_age_s": 120.0, "max_gap_s": 120.0},
	"watcher/features/motion/1": {"source": "motion", "dim": 5, "max_obs_age_s": 5.0, "max_gap_s": 2.0},
	"watcher/features/magnetic/1": {"source": "magnetic", "dim": 4, "max_obs_age_s": 5.0, "max_gap_s": 2.0},
}

## Consent gate per bare (non-fixture) source: "" means no consent key.
const CONSENT_GATE := {
	"mic": "voice", "light": "body", "proximity": "body",
	"battery": "", "motion": "body", "magnetic": "body",
}


static func base_source(source: String) -> String:
	return String(source).trim_suffix("_fixture")


static func is_fixture_source(source: String) -> bool:
	return FIXTURE_SOURCES.has(source)


## --------------------------------------------------------------- float array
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


## ------------------------------------------------------------------ helpers
static func _has_str(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and typeof(rec[key]) == TYPE_STRING


static func _has_num(rec: Dictionary, key: String) -> bool:
	if not rec.has(key) or (typeof(rec[key]) != TYPE_INT and typeof(rec[key]) != TYPE_FLOAT):
		return false
	var value := float(rec[key])
	return not is_nan(value) and not is_inf(value)


static func _has_bool(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and typeof(rec[key]) == TYPE_BOOL


## Safe integer range for JSON-parsed float values (IEEE-754 double precision limit).
const JSON_SAFE_INT_MAX: float = 9007199254740992.0  # 2^53
const JSON_SAFE_INT_MIN: float = -9007199254740992.0  # -2^53

## True when v is an int, or a float that is finite, has no fractional part,
## and falls within the safe integer range representable exactly as a double.
## JSON.parse()/parse_string() always yields TYPE_FLOAT for whole numbers, so
## this is required to accept JSON-parsed integer fields (e.g. sample_count,
## source_elapsed_ns) without loosening acceptance of true non-integers (1.5,
## NaN, inf, strings).
static func _is_int_like(v: Variant) -> bool:
	if typeof(v) == TYPE_INT:
		return true
	if typeof(v) != TYPE_FLOAT:
		return false
	var f: float = v
	if is_nan(f) or is_inf(f):
		return false
	if f < JSON_SAFE_INT_MIN or f > JSON_SAFE_INT_MAX:
		return false
	return floor(f) == f


static func _has_int_or_null(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and (rec[key] == null or _is_int_like(rec[key]))


static func _has_num_or_null(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and (rec[key] == null or _has_num(rec, key))


static func _has_str_or_null(rec: Dictionary, key: String) -> bool:
	return rec.has(key) and (rec[key] == null or typeof(rec[key]) == TYPE_STRING)


## ------------------------------------------------------------------ validate
## kind in {"capability","observation","event","receipt","skill","recording","consent"}.
static func validate(kind: String, rec: Dictionary, feature_dim: int = -1, schema: String = "") -> String:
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
		"recording":
			return _validate_recording(rec)
		"consent":
			return _validate_consent(rec)
		_:
			return "bad_type"


static func _validate_capability(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_CAP:
		return "version_mismatch"
	for k in ["id", "session_id", "source", "device_serial", "placement",
			"hardware_name", "hardware_vendor", "reporting_mode", "clock_domain",
			"feature_schema", "permission", "consent_key", "state", "unavailable_reason"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not ALL_SOURCES.has(rec["source"]):
		return "bad_enum"
	if not REPORTING_MODES.has(rec["reporting_mode"]):
		return "bad_enum"
	if not CLOCK_DOMAINS.has(rec["clock_domain"]):
		return "bad_enum"
	if not PERMISSION_STATES.has(rec["permission"]):
		return "bad_enum"
	if not CONSENT_KEYS.has(rec["consent_key"]):
		return "bad_enum"
	if not CAP_STATES.has(rec["state"]):
		return "bad_enum"
	if not _has_int_or_null(rec, "android_sensor_type"):
		return "bad_type"
	if not _has_num_or_null(rec, "clock_anchor_mono"):
		return "bad_type"
	if not _has_int_or_null(rec, "clock_anchor_elapsed_ns"):
		return "bad_type"
	if String(rec["clock_domain"]) == "elapsed_realtime":
		if rec.get("clock_anchor_mono", null) == null or rec.get("clock_anchor_elapsed_ns", null) == null:
			return "missing_field"
	if not _has_num(rec, "feature_dim") or not _has_num(rec, "hop_s"):
		return "missing_field"
	if not _is_int_like(rec["feature_dim"]) or int(rec["feature_dim"]) <= 0 or float(rec["hop_s"]) <= 0.0:
		return "bad_type"
	if not _has_num_or_null(rec, "max_range"):
		return "bad_type"
	if not _has_num_or_null(rec, "sample_rate_hz"):
		return "bad_type"
	if not _has_int_or_null(rec, "channels"):
		return "bad_type"
	if not rec.has("consent_granted") or not (rec["consent_granted"] == null or typeof(rec["consent_granted"]) == TYPE_BOOL):
		return "bad_type"
	if not _has_num(rec, "checked_ts_mono"):
		return "missing_field"
	# feature_dim/feature_schema must match the schema table (defect 6).
	if FEATURE_SCHEMAS.has(String(rec["feature_schema"])):
		var cap_sch: Dictionary = FEATURE_SCHEMAS[String(rec["feature_schema"])]
		if int(cap_sch["dim"]) != int(rec["feature_dim"]):
			return "wrong_dim"
		if String(cap_sch["source"]) != base_source(rec["source"]):
			return "schema_mismatch"
	# Source / provenance-adjacent fixture rule (1.3): fixtures never claim permission.
	if is_fixture_source(rec["source"]):
		if String(rec["permission"]) != "not_applicable" or rec.get("consent_granted", null) != null:
			return "bad_enum"
		if String(rec["consent_key"]) != "":
			return "bad_enum"
		if String(rec["device_serial"]) != "fixture":
			return "bad_enum"
		if String(rec["state"]) == "physically_absent":
			return "bad_enum"
	# Consent gate agreement (1.5), bare sources only.
	var base: String = base_source(rec["source"])
	if not is_fixture_source(rec["source"]) and CONSENT_GATE.has(base):
		if String(rec["consent_key"]) != String(CONSENT_GATE[base]):
			return "bad_enum"
	# available requires permission ok and consent satisfied when a key exists.
	if String(rec["state"]) == "available":
		var perm_ok: bool = ["granted", "not_applicable"].has(rec["permission"])
		var consent_ok: bool = (is_fixture_source(rec["source"])
			or String(rec["consent_key"]) == "" or rec.get("consent_granted", null) == true)
		if not perm_ok or not consent_ok:
			return "bad_enum"
		if String(rec["unavailable_reason"]) != "":
			return "bad_enum"
	else:
		if String(rec["unavailable_reason"]) == "":
			return "bad_enum"
	return ""


static func _validate_observation(rec: Dictionary, feature_dim: int, schema: String) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_OBS:
		return "version_mismatch"
	for k in ["id", "session_id", "capability_id", "source", "provenance",
			"clock_domain", "feature_schema", "status_reason"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not ALL_SOURCES.has(rec["source"]):
		return "bad_enum"
	if not PROVENANCE.has(rec["provenance"]):
		return "bad_enum"
	if not CLOCK_DOMAINS.has(rec["clock_domain"]):
		return "bad_enum"
	if not STATUS_REASONS.has(rec["status_reason"]):
		return "bad_enum"
	# Source / provenance agreement (1.3).
	if is_fixture_source(rec["source"]) and String(rec["provenance"]) != "fixture":
		return "bad_enum"
	if not is_fixture_source(rec["source"]) and String(rec["provenance"]) == "fixture":
		return "bad_enum"
	if not _has_int_or_null(rec, "source_elapsed_ns"):
		return "bad_type"
	if String(rec["clock_domain"]) != "elapsed_realtime" and rec.get("source_elapsed_ns", null) != null:
		return "bad_type"
	if not _has_num(rec, "ts_mono") or not _has_num(rec, "receive_ts_mono"):
		return "missing_field"
	if not _has_num_or_null(rec, "ts_wall"):
		return "bad_type"
	if schema != "" and String(rec["feature_schema"]) != schema:
		return "schema_mismatch"
	if not FEATURE_SCHEMAS.has(String(rec["feature_schema"])):
		return "bad_enum"
	# Source / schema agreement (defect 4): the schema's declared source must
	# match this observation's (bare) source.
	if String(FEATURE_SCHEMAS[String(rec["feature_schema"])]["source"]) != base_source(rec["source"]):
		return "schema_mismatch"
	if not rec.has("features"):
		return "missing_field"
	var dim := feature_dim
	if dim < 0:
		dim = int(FEATURE_SCHEMAS[String(rec["feature_schema"])]["dim"])
	var floats: Variant = floats_from_json(rec["features"], dim)
	if typeof(floats) == TYPE_STRING:
		return String(floats)
	if not _has_num(rec, "sample_count"):
		return "missing_field"
	if not _is_int_like(rec["sample_count"]) or int(rec["sample_count"]) < 0:
		return "bad_type"
	if not _has_num_or_null(rec, "last_sample_age_s"):
		return "bad_type"
	if rec.get("last_sample_age_s", null) != null and float(rec["last_sample_age_s"]) < 0.0:
		return "bad_type"
	if not rec.has("quality"):
		return "missing_field"
	if not _has_num(rec, "quality"):
		return "bad_type"
	var q: float = float(rec["quality"])
	if q < 0.0 or q > 1.0:
		return "bad_type"
	if not _has_int_or_null(rec, "accuracy"):
		return "bad_type"
	if rec.get("accuracy", null) != null:
		var acc: int = int(rec["accuracy"])
		if acc < 0 or acc > 3:
			return "bad_type"
	if not _has_bool(rec, "missing"):
		return "missing_field"
	if bool(rec["missing"]) and String(rec["status_reason"]) == "":
		return "missing_field"
	if not bool(rec["missing"]) and String(rec["status_reason"]) != "":
		return "bad_enum"
	# missing implies quality==0 (defect 4).
	if bool(rec["missing"]) and q != 0.0:
		return "bad_type"
	# elapsed_realtime requires a non-null source_elapsed_ns (defect 4).
	if String(rec["clock_domain"]) == "elapsed_realtime" and rec.get("source_elapsed_ns", null) == null:
		return "missing_field"
	# receive_ts_mono >= ts_mono, except replay (defect 4).
	if String(rec["clock_domain"]) != "replay" and float(rec["receive_ts_mono"]) < float(rec["ts_mono"]):
		return "bad_type"
	# magnetic quality cap when accuracy is low (2.2 note).
	if base_source(rec["source"]) == "magnetic" and rec.get("accuracy", null) != null and int(rec["accuracy"]) <= 1:
		if q > 0.3:
			return "bad_type"
	return ""


static func _validate_skill(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_SKILL:
		return "version_mismatch"
	for k in ["id", "name", "task_type", "source", "feature_schema", "detector_version"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not TASK_TYPES.has(rec["task_type"]):
		return "bad_enum"
	if not ALL_SOURCES.has(rec["source"]):
		return "bad_enum"
	if String(rec["detector_version"]) != DETECTOR_VERSION:
		return "version_mismatch"
	if not _has_num(rec, "revision") or not _has_num(rec, "feature_dim"):
		return "missing_field"
	if not _is_int_like(rec["revision"]) or int(rec["revision"]) <= 0 or not _is_int_like(rec["feature_dim"]):
		return "bad_type"
	var dim := int(rec["feature_dim"])
	if dim <= 0:
		return "bad_type"
	if FEATURE_SCHEMAS.has(String(rec["feature_schema"])):
		if int(FEATURE_SCHEMAS[String(rec["feature_schema"])]["dim"]) != dim:
			return "wrong_dim"
		# Source / schema agreement (defect 5).
		if String(FEATURE_SCHEMAS[String(rec["feature_schema"])]["source"]) != base_source(rec["source"]):
			return "schema_mismatch"
	if not _has_int_or_null(rec, "parent_revision"):
		return "bad_type"
	for k in ["norm_mean", "norm_std"]:
		if not rec.has(k):
			return "missing_field"
		var f: Variant = floats_from_json(rec[k], dim)
		if typeof(f) == TYPE_STRING:
			return String(f)
	if not rec.has("labels") or typeof(rec["labels"]) != TYPE_ARRAY:
		return "missing_field"
	for lbl in (rec["labels"] as Array):
		if not EXAMPLE_LABELS.has(lbl):
			return "bad_enum"
	for k in ["threshold", "reject_distance", "margin", "min_quality", "min_run_s",
			"min_finish_s", "max_run_gap_s", "candidate_ttl_s", "dedupe_rearm_s",
			"max_obs_age_s", "max_gap_s"]:
		if not _has_num(rec, k):
			return "missing_field"
	if float(rec["threshold"]) < 0.0 or float(rec["threshold"]) > 1.0 \
			or float(rec["reject_distance"]) <= 0.0 or float(rec["margin"]) < 0.0 \
			or float(rec["min_quality"]) < 0.0 or float(rec["min_quality"]) > 1.0 \
			or float(rec["min_run_s"]) < 0.0 or float(rec["min_finish_s"]) < 0.0 \
			or float(rec["max_run_gap_s"]) <= 0.0 or float(rec["candidate_ttl_s"]) <= 0.0 \
			or float(rec["dedupe_rearm_s"]) < 0.0:
		return "bad_type"
	if float(rec["max_obs_age_s"]) <= 0.0 or float(rec["max_gap_s"]) <= 0.0:
		return "bad_type"
	if FEATURE_SCHEMAS.has(String(rec["feature_schema"])):
		var sch: Dictionary = FEATURE_SCHEMAS[String(rec["feature_schema"])]
		if float(rec["max_obs_age_s"]) > float(sch["max_obs_age_s"]) or float(rec["max_gap_s"]) > float(sch["max_gap_s"]):
			return "bad_type"
	if not rec.has("examples") or typeof(rec["examples"]) != TYPE_ARRAY:
		return "missing_field"
	if not rec.has("heldout_session_ids") or typeof(rec["heldout_session_ids"]) != TYPE_ARRAY:
		return "missing_field"
	var example_sessions: Dictionary = {}
	var any_fixture := false
	for ex_v in (rec["examples"] as Array):
		if typeof(ex_v) != TYPE_DICTIONARY:
			return "bad_type"
		var ex: Dictionary = ex_v
		for k in ["id", "session_id", "label", "provenance"]:
			if not _has_str(ex, k):
				return "missing_field"
		if not EXAMPLE_LABELS.has(ex["label"]):
			return "bad_enum"
		if not PROVENANCE.has(ex["provenance"]):
			return "bad_enum"
		if String(ex["provenance"]) == "recording_heldout":
			return "bad_enum"
		if String(ex["provenance"]) == "fixture":
			any_fixture = true
		if not _has_num(ex, "quality"):
			return "missing_field"
		if float(ex["quality"]) < 0.0 or float(ex["quality"]) > 1.0 or String(ex["session_id"]).is_empty():
			return "bad_type"
		if not ex.has("features"):
			return "missing_field"
		var ef: Variant = floats_from_json(ex["features"], dim)
		if typeof(ef) == TYPE_STRING:
			return String(ef)
		example_sessions[String(ex["session_id"])] = true
	for hs in (rec["heldout_session_ids"] as Array):
		if typeof(hs) != TYPE_STRING:
			return "bad_type"
		if example_sessions.has(String(hs)):
			return "bad_type"
	if not _has_bool(rec, "live_eligible"):
		return "missing_field"
	if (any_fixture or is_fixture_source(rec["source"])) and bool(rec["live_eligible"]):
		return "bad_enum"
	if not _has_bool(rec, "is_active"):
		return "missing_field"
	if not rec.has("evaluation") or not (rec["evaluation"] == null or typeof(rec["evaluation"]) == TYPE_DICTIONARY):
		return "bad_type"
	if not rec.has("device_calibration") or typeof(rec["device_calibration"]) != TYPE_DICTIONARY:
		return "missing_field"
	if not _has_num(rec, "created_ts_wall"):
		return "missing_field"
	return ""


static func _validate_event(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_EVENT:
		return "version_mismatch"
	for k in ["id", "skill_id", "detector_version", "source", "session_id", "kind", "state"]:
		if not _has_str(rec, k):
			return "missing_field"
	if String(rec["detector_version"]) != DETECTOR_VERSION:
		return "version_mismatch"
	if not ALL_SOURCES.has(rec["source"]):
		return "bad_enum"
	if not EVENT_KINDS.has(rec["kind"]):
		return "bad_enum"
	if not EVENT_STATES.has(rec["state"]):
		return "bad_enum"
	if not _has_num(rec, "skill_revision") or not _has_num(rec, "score"):
		return "missing_field"
	if not _has_num(rec, "created_ts_mono") or not _has_num(rec, "expiry_ts_mono") or not _has_num(rec, "state_ts_mono"):
		return "missing_field"
	if not _has_str(rec, "reason") or not EVENT_REASONS.has(rec["reason"]):
		return "bad_enum"
	if not rec.has("observation_ids") or typeof(rec["observation_ids"]) != TYPE_ARRAY:
		return "missing_field"
	if String(rec["kind"]) == "finish_detected" and (rec["observation_ids"] as Array).is_empty():
		return "missing_field"
	if not _has_str_or_null(rec, "supersedes_id"):
		return "bad_type"
	if not rec.has("correction_label") or not (rec["correction_label"] == null or CORRECTION_LABELS.has(rec["correction_label"])):
		return "bad_enum"
	if String(rec["kind"]) == "correction" and rec["supersedes_id"] == null:
		return "missing_field"
	return ""


static func _validate_receipt(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_RECEIPT:
		return "version_mismatch"
	for k in ["id", "event_id", "action_id", "door", "provenance", "session_id", "status", "delivery_level"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not RECEIPT_DOORS.has(rec["door"]):
		return "bad_enum"
	if not RECEIPT_PROVENANCE.has(rec["provenance"]):
		return "bad_enum"
	if not RECEIPT_STATUS.has(rec["status"]):
		return "bad_enum"
	if not DELIVERY_LEVELS.has(rec["delivery_level"]):
		return "bad_enum"
	if String(rec["status"]) != "executed" and String(rec["delivery_level"]) != "none":
		return "bad_enum"
	if String(rec["status"]) == "executed" and String(rec["delivery_level"]) == "none":
		return "bad_enum"
	if not _has_num(rec, "requested_ts_mono"):
		return "missing_field"
	if not rec.has("executed_ts_mono") or not (rec["executed_ts_mono"] == null or _has_num(rec, "executed_ts_mono")):
		return "bad_type"
	if String(rec["status"]) != "executed" and rec["executed_ts_mono"] != null:
		return "bad_type"
	if String(rec["status"]) == "executed" and rec["executed_ts_mono"] == null:
		return "missing_field"
	if not _has_str(rec, "reason"):
		return "missing_field"
	if ["failed", "cancelled"].has(rec["status"]) and String(rec["reason"]) == "":
		return "missing_field"
	return ""


static func _validate_recording(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_RECORDING:
		return "version_mismatch"
	for k in ["id", "session_id", "source", "provenance", "purpose", "storage_path",
			"encryption_cipher", "key_alias", "deletion_reason"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not LIVE_SOURCES.has(rec["source"]):
		return "bad_enum"
	if String(rec["provenance"]) != "recording_heldout":
		return "bad_enum"
	if not RECORDING_PURPOSE.has(rec["purpose"]):
		return "bad_enum"
	if not _has_str_or_null(rec, "skill_id"):
		return "bad_type"
	if not _has_num_or_null(rec, "sample_rate_hz"):
		return "bad_type"
	if not _has_int_or_null(rec, "channels"):
		return "bad_type"
	if not _has_num(rec, "duration_s") or not _has_num(rec, "file_size_bytes"):
		return "missing_field"
	if float(rec["duration_s"]) <= 0.0 or not _is_int_like(rec["file_size_bytes"]) or int(rec["file_size_bytes"]) <= 0:
		return "bad_type"
	if not _has_num(rec, "created_ts_wall") or not _has_num(rec, "expiry_ts_wall"):
		return "missing_field"
	if not _has_bool(rec, "is_deleted"):
		return "missing_field"
	if not _has_num_or_null(rec, "deletion_ts_wall"):
		return "bad_type"
	if not DELETION_REASONS.has(rec["deletion_reason"]):
		return "bad_enum"
	if bool(rec["is_deleted"]) and rec.get("deletion_ts_wall", null) == null:
		return "missing_field"
	if not bool(rec["is_deleted"]) and String(rec["deletion_reason"]) != "":
		return "bad_enum"
	return ""


static func _validate_consent(rec: Dictionary) -> String:
	if not _has_str(rec, "version") or rec["version"] != V_CONSENT:
		return "version_mismatch"
	for k in ["session_id", "key", "android_permission_state"]:
		if not _has_str(rec, k):
			return "missing_field"
	if not CONSENT_RECORD_KEYS.has(rec["key"]):
		return "bad_enum"
	if not PERMISSION_STATES.has(rec["android_permission_state"]):
		return "bad_enum"
	if not _has_bool(rec, "granted") or not _has_bool(rec, "requires_foreground_indicator"):
		return "missing_field"
	if not _has_num(rec, "snapshot_ts_mono"):
		return "missing_field"
	if not _has_str_or_null(rec, "android_permission"):
		return "bad_type"
	return ""


## Sticky live_eligible rule (defect 5 / 1.3): once a parent revision is
## fixture-derived (live_eligible == false), every child revision derived
## from it must also carry live_eligible == false. Returns true when the
## child's live_eligible is consistent with the parent's.
static func skill_revision_live_eligible_ok(parent_live_eligible: bool, child_live_eligible: bool) -> bool:
	if not parent_live_eligible and child_live_eligible:
		return false
	return true
