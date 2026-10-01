class_name SkillContracts
extends RefCounted

## Constants and validators for `hexy/skill-window/1` and its
## `hexy/channel-manifest/1` entries (universal skill contract, P1).
##
## Additive only: nothing here reads, writes or re-hashes `watcher/*/3` or
## `hexy/learning-*` records. `LearningContracts` stays the owner of
## `safe_id` and `snapshot_hash`; this file only reuses them.

const V_SKILL_WINDOW := "hexy/skill-window/1"
const V_CHANNEL_MANIFEST := "hexy/channel-manifest/1"
const V_SKILL := "hexy/skill/1"
const V_OBSERVATION_LOG := "hexy/observation-log/1"

const LAYOUT := "CT1"
const DTYPE := "float32_le"

const FAMILIES := ["continuous", "on_change", "event"]
const NORM_HINTS := ["zscore", "robust_zscore", "none", "unit_vector"]
const INVARIANCES := ["time_warp", "amplitude", "offset", "gravity_aligned", "circular_sincos"]
const PROVENANCE := ["live", "recording_heldout", "fixture"]
const SELECTION_POLICIES := ["max_activity_v1", "legacy_latest_span"]
const QUALITY_STATUS := ["valid", "degraded", "invalid"]
const SKILL_KINDS := ["gesture", "state", "completion"]
const VERDICTS := ["recognized", "unsure", "no"]

## §1 on_change status reasons (v3 §1.4 enum, reused verbatim).
const REASON_NO_SAMPLE_YET := "no_sample_yet"
const REASON_STALE_SAMPLE := "stale_sample"
const REASON_SENTINEL := "sentinel"

## §9 accepted defaults D2/D3/D4.
const DEFAULT_MAX_EXEMPLARS := 12
const DEFAULT_HALF_LIFE_DAYS := 30.0
const ROLLING_PLAY_N := 20
const ROLLING_PLAY_MODE := "rolling_play"
const SEALED_TEST_MODE := "sealed_test"
const CONSENT_KEY := "body"

## §3/§4 reject geometry (gesture kind).
const DEFAULT_MARGIN := 1.5
const CONFUSION_FRACTION := 0.25

const SPAN_EPSILON := 1e-6


static func _num(value: Variant) -> bool:
	return typeof(value) in [TYPE_FLOAT, TYPE_INT] and is_finite(float(value))


static func _positive(value: Variant) -> bool:
	return _num(value) and float(value) > 0.0


static func _int_at_least(value: Variant, minimum: int) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value)) \
		and float(value) == floor(float(value)) and int(value) >= minimum


## Returns "" when the manifest entry is valid, otherwise a stable error code.
static func validate_channel(entry: Variant) -> String:
	if typeof(entry) != TYPE_DICTIONARY:
		return "channel_not_object"
	var channel: Dictionary = entry
	for key in ["channel_id", "sensor_input_id", "family", "axis", "unit", "norm_hint"]:
		if typeof(channel.get(key, null)) != TYPE_STRING:
			return "channel_missing_%s" % key
	if String(channel["channel_id"]).is_empty() or String(channel["sensor_input_id"]).is_empty():
		return "channel_empty_id"
	if not FAMILIES.has(String(channel["family"])):
		return "channel_family_unsupported"
	if not ["", "x", "y", "z", "mag"].has(String(channel["axis"])):
		return "channel_axis_invalid"
	if not NORM_HINTS.has(String(channel["norm_hint"])):
		return "channel_norm_hint_invalid"
	var android_type: Variant = channel.get("android_sensor_type", null)
	if android_type != null and not _int_at_least(android_type, 1):
		return "channel_sensor_type_invalid"
	if not _num(channel.get("native_rate_hz", null)) or float(channel["native_rate_hz"]) < 0.0:
		return "channel_native_rate_invalid"
	var invariance: Variant = channel.get("invariance", null)
	if typeof(invariance) != TYPE_ARRAY:
		return "channel_invariance_invalid"
	for item in invariance as Array:
		if typeof(item) != TYPE_STRING or not INVARIANCES.has(String(item)):
			return "channel_invariance_unknown"
	if typeof(channel.get("age_channel", null)) != TYPE_BOOL:
		return "channel_age_flag_invalid"
	return ""


## Canonical payload the `feature_manifest_hash` is taken over (§2).
static func hash_payload(window: Dictionary) -> Dictionary:
	var channels: Array = []
	for entry in window.get("channels", []) as Array:
		channels.append((entry as Dictionary).duplicate(true))
	## `rate_hz` IS A FACT ABOUT ONE CAPTURE, NOT ABOUT THE SET -- the same
	## principle that already keeps the adapters' measured `native_rate_hz` out
	## of the shared manifest (see `sensor_rig.gd`). With motion-gated windows
	## (N9 section 8) the grid rate is 64 / gesture-span, so a slow and a fast
	## take of ONE gesture differ only in rate; hashing it would make the second
	## exemplar unteachable. The set is the channels and the shape.
	return {
		"channels": channels,
		"samples": int(window.get("samples", 0)),
		"layout": String(window.get("layout", LAYOUT)),
		"dtype": String(window.get("dtype", DTYPE)),
		"selection.policy": String((window.get("selection", {}) as Dictionary).get("policy", "")),
	}


static func feature_manifest_hash(window: Dictionary) -> String:
	return LearningContracts.snapshot_hash(hash_payload(window))


## Returns "" when the window satisfies `hexy/skill-window/1`.
static func validate_window(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY:
		return "window_not_object"
	var window: Dictionary = value
	if String(window.get("version", "")) != V_SKILL_WINDOW:
		return "window_version_mismatch"
	for key in ["window_id", "session_id", "trial_id", "recording_group_id"]:
		if typeof(window.get(key, null)) != TYPE_STRING \
				or not LearningContracts.safe_id(String(window[key])):
			return "window_bad_%s" % key
	if typeof(window.get("tensor_ref", null)) != TYPE_STRING \
			or String(window["tensor_ref"]).is_empty():
		return "window_tensor_ref_missing"
	if String(window.get("layout", "")) != LAYOUT:
		return "window_layout_invalid"
	if String(window.get("dtype", "")) != DTYPE:
		return "window_dtype_invalid"

	var channels_value: Variant = window.get("channels", null)
	if typeof(channels_value) != TYPE_ARRAY or (channels_value as Array).is_empty():
		return "window_channels_missing"
	var seen: Dictionary = {}
	for entry in channels_value as Array:
		var error := validate_channel(entry)
		if error != "":
			return error
		var channel_id := String((entry as Dictionary)["channel_id"])
		if seen.has(channel_id):
			return "window_channel_duplicate"
		seen[channel_id] = true

	if not _int_at_least(window.get("samples", null), 1):
		return "window_samples_invalid"
	if not _positive(window.get("rate_hz", null)):
		return "window_rate_invalid"
	if not _positive(window.get("span_s", null)):
		return "window_span_invalid"
	var expected_span := float(window["samples"]) / float(window["rate_hz"])
	if absf(float(window["span_s"]) - expected_span) > SPAN_EPSILON:
		return "window_span_mismatch"

	var selection: Variant = window.get("selection", null)
	if typeof(selection) != TYPE_DICTIONARY:
		return "window_selection_missing"
	if not SELECTION_POLICIES.has(String((selection as Dictionary).get("policy", ""))):
		return "window_selection_policy_invalid"
	for key in ["observed_start_ns", "observed_end_ns", "selected_start_ns", "candidate_count"]:
		if not _int_at_least((selection as Dictionary).get(key, null), 0):
			return "window_selection_bad_%s" % key
	if not _num((selection as Dictionary).get("activity_score", null)):
		return "window_selection_activity_invalid"

	if not PROVENANCE.has(String(window.get("provenance", ""))):
		return "window_provenance_invalid"
	if not LearningContracts.valid_sha256(String(window.get("feature_manifest_hash", ""))):
		return "window_hash_invalid"
	if feature_manifest_hash(window) != String(window["feature_manifest_hash"]):
		return "window_hash_mismatch"

	var quality: Variant = window.get("capture_quality", null)
	if typeof(quality) != TYPE_DICTIONARY:
		return "window_quality_missing"
	if not QUALITY_STATUS.has(String((quality as Dictionary).get("status", ""))):
		return "window_quality_status_invalid"
	if not _num((quality as Dictionary).get("score", null)):
		return "window_quality_score_invalid"
	if typeof((quality as Dictionary).get("flags", null)) != TYPE_ARRAY:
		return "window_quality_flags_invalid"

	if typeof(window.get("unit_fixture", null)) != TYPE_BOOL:
		return "window_unit_fixture_invalid"
	if String(window["provenance"]) == "fixture" and not bool(window["unit_fixture"]):
		return "window_fixture_not_marked"
	return ""


## Returns "" when the observation-log entry satisfies `hexy/observation-log/1`.
static func validate_observation(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY:
		return "observation_not_object"
	var observation: Dictionary = value
	if String(observation.get("version", "")) != V_OBSERVATION_LOG:
		return "observation_version_mismatch"
	for key in ["observation_id", "skill_id", "window_id"]:
		if typeof(observation.get(key, null)) != TYPE_STRING \
				or not LearningContracts.safe_id(String(observation[key])):
			return "observation_bad_%s" % key
	if not _int_at_least(observation.get("revision", null), 0):
		return "observation_revision_invalid"
	if not _num(observation.get("D", null)):
		return "observation_distance_invalid"
	if not VERDICTS.has(String(observation.get("verdict", ""))):
		return "observation_verdict_invalid"
	if typeof(observation.get("user_label", null)) != TYPE_STRING:
		return "observation_user_label_invalid"
	if typeof(observation.get("absorbed", null)) != TYPE_BOOL:
		return "observation_absorbed_invalid"
	if not _num(observation.get("ts_mono", null)):
		return "observation_ts_invalid"
	return ""


## Wilson score interval for `hits` successes out of `total` trials at 95%.
## Returns `{low, high, point}`; an empty sample yields the full [0,1] band.
static func wilson_interval(hits: int, total: int, z: float = 1.96) -> Dictionary:
	if total <= 0:
		return {"low": 0.0, "high": 1.0, "point": 0.0}
	var n := float(total)
	var p := float(clampi(hits, 0, total)) / n
	var z2 := z * z
	var denominator := 1.0 + z2 / n
	var centre := (p + z2 / (2.0 * n)) / denominator
	var spread := (z / denominator) * sqrt(maxf(p * (1.0 - p) / n + z2 / (4.0 * n * n), 0.0))
	return {"low": clampf(centre - spread, 0.0, 1.0), "high": clampf(centre + spread, 0.0, 1.0),
		"point": p}
