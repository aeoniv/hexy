class_name SkillWindow
extends RefCounted

const _SkillContracts := preload("res://scripts/logic/brain/learning/skill_contracts.gd")

## Builder + reader for the one universal tensor record, `hexy/skill-window/1`
## (universal skill contract §2). Every adapter produces exactly this; every
## scorer consumes exactly this.
##
## Layout is `CT1`: `values[c * samples + t]`, dtype `float32_le`, shape
## `[C, T, 1]`. `feature_manifest_hash` is SHA-256 of the canonical JSON of
## `{channels, samples, layout, dtype, selection.policy}` via
## `LearningContracts.snapshot_hash` — the only hash function on this path.
##
## No `hexy/learning-evidence/1` hash is ever recomputed or mutated here.

const VERSION := _SkillContracts.V_SKILL_WINDOW
const POLICY_MAX_ACTIVITY := "max_activity_v1"
const POLICY_LEGACY := "legacy_latest_span"


static func _values_of(raw: Variant) -> PackedFloat32Array:
	if raw is PackedFloat32Array:
		return raw
	var out := PackedFloat32Array()
	if typeof(raw) != TYPE_ARRAY:
		return out
	for value in raw as Array:
		out.append(float(value))
	return out


## Default `selection` block for an adapter that had exactly one candidate.
static func selection(policy: String, observed_start_ns: int, observed_end_ns: int,
		selected_start_ns: int, candidate_count: int = 1,
		activity_score: float = 0.0) -> Dictionary:
	return {"policy": policy, "observed_start_ns": maxi(0, observed_start_ns),
		"observed_end_ns": maxi(0, observed_end_ns),
		"selected_start_ns": maxi(0, selected_start_ns),
		"candidate_count": maxi(0, candidate_count), "activity_score": activity_score}


## `max_activity_v1` activity of a raw `[C,T]` window: per-channel MAD of the
## channel divided by that channel's own MAD scale (+1e-6), averaged with
## equal channel weight. Label-independent and training-free by construction.
static func activity_score(values: PackedFloat32Array, channels: int, samples: int) -> float:
	if channels <= 0 or samples <= 0 or values.size() != channels * samples:
		return 0.0
	var total := 0.0
	for c in channels:
		var row: Array = []
		for t in samples:
			row.append(float(values[c * samples + t]))
		var scale := _mad(row) + 1e-6
		var scaled: Array = []
		for v in row:
			scaled.append(float(v) / scale)
		total += _mad(scaled)
	return total / float(channels)


static func _median(sorted_input: Array) -> float:
	if sorted_input.is_empty():
		return 0.0
	var values := sorted_input.duplicate()
	values.sort()
	var count := values.size()
	if count % 2 == 1:
		return float(values[count / 2])
	return 0.5 * (float(values[count / 2 - 1]) + float(values[count / 2]))


static func _mad(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var centre := _median(values)
	var deviations: Array = []
	for v in values:
		deviations.append(absf(float(v) - centre))
	return _median(deviations)


## Writes a `[C,T]` window as app-private `float32_le` bytes in `CT1` order.
static func write_tensor(path: String, values: PackedFloat32Array) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	for value in values:
		file.store_float(float(value))
	file.close()
	return true


static func read_tensor(path: String, expected_length: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return out
	while not file.eof_reached() and out.size() < expected_length:
		out.append(file.get_float())
	file.close()
	if out.size() != expected_length:
		return PackedFloat32Array()
	return out


## Builds a validated `hexy/skill-window/1`. Returns
## `{"ok": true, "window": {...}, "values": PackedFloat32Array}` or
## `{"ok": false, "error": {"code": ...}}`. The caller supplies raw
## pre-transformed values only — normalization is the skill's, never the
## adapter's or this builder's.
static func build(config: Dictionary) -> Dictionary:
	var channels_value: Variant = config.get("channels", null)
	if typeof(channels_value) != TYPE_ARRAY or (channels_value as Array).is_empty():
		return _err("missing_channels")
	var channels: Array = []
	for entry in channels_value as Array:
		if typeof(entry) != TYPE_DICTIONARY:
			return _err("channel_not_object")
		channels.append((entry as Dictionary).duplicate(true))
	var channel_count := channels.size()

	var values := _values_of(config.get("values", null))
	if values.is_empty() or values.size() % channel_count != 0:
		return _err("invalid_values_length")
	for value in values:
		if not is_finite(float(value)):
			return _err("non_finite_value")
	var samples := values.size() / channel_count

	var rate_hz := float(config.get("rate_hz", 0.0))
	if not is_finite(rate_hz) or rate_hz <= 0.0:
		return _err("invalid_rate_hz")

	var selection_value: Variant = config.get("selection", null)
	var selection_block: Dictionary = selection_value if typeof(selection_value) == TYPE_DICTIONARY \
		else selection(POLICY_MAX_ACTIVITY, 0, 0, 0, 1,
			activity_score(values, channel_count, samples))

	var provenance := String(config.get("provenance", "live"))
	var unit_fixture := bool(config.get("unit_fixture", provenance == "fixture"))

	var tensor_ref := String(config.get("tensor_ref", ""))
	if tensor_ref.is_empty():
		var directory := String(config.get("tensor_dir", ""))
		if directory.is_empty():
			return _err("missing_tensor_ref")
		tensor_ref = directory.path_join("%s.f32" % String(config.get("window_id", "window")))
		if not write_tensor(tensor_ref, values):
			return _err("tensor_write_failed")

	var quality_value: Variant = config.get("capture_quality", null)
	var quality: Dictionary = quality_value if typeof(quality_value) == TYPE_DICTIONARY \
		else {"status": "valid", "score": 1.0, "flags": []}

	var window := {
		"version": VERSION,
		"window_id": String(config.get("window_id", "")),
		"session_id": String(config.get("session_id", "")),
		"trial_id": String(config.get("trial_id", "")),
		"recording_group_id": String(config.get("recording_group_id", "")),
		"tensor_ref": tensor_ref,
		"layout": _SkillContracts.LAYOUT,
		"dtype": _SkillContracts.DTYPE,
		"channels": channels,
		"samples": samples,
		"rate_hz": rate_hz,
		"span_s": float(samples) / rate_hz,
		"selection": selection_block,
		"provenance": provenance,
		"capture_quality": quality,
		"unit_fixture": unit_fixture,
	}
	if config.has("derived_from_schema_id"):
		window["derived_from_schema_id"] = String(config["derived_from_schema_id"])
	window["feature_manifest_hash"] = _SkillContracts.feature_manifest_hash(window)

	var error := _SkillContracts.validate_window(window)
	if error != "":
		return _err(error)
	return {"ok": true, "window": window, "values": values}


## The window contract a skill pins: shape + rate + ordered channel ids.
static func window_contract(window: Dictionary) -> Dictionary:
	var ids: Array = []
	for entry in window.get("channels", []) as Array:
		ids.append(String((entry as Dictionary).get("channel_id", "")))
	return {"C": (window.get("channels", []) as Array).size(),
		"T": int(window.get("samples", 0)), "rate_hz": float(window.get("rate_hz", 0.0)),
		"channels": ids}


static func _err(code: String) -> Dictionary:
	return {"ok": false, "error": {"code": code}}


## P11: stacks several adapter outputs into one `[C,T]` window on one grid.
## Each part is an adapter result of the raw shape (`channels`, `samples`,
## `rate_hz`, `tensor`, `status`) or a `build()` result (`window`, `values`).
## Refuses when any part is not ok, or when `T` / `rate_hz` differ: a mixed
## window is never padded, resampled or truncated here (contract §1a: one
## grid rate). Returns `{"ok", "channels", "values", "samples", "rate_hz"}`
## ready for `build()`.
static func concat(parts: Array) -> Dictionary:
	if parts.is_empty():
		return _err("no_parts")
	var channels: Array = []
	var values := PackedFloat32Array()
	var samples := 0
	var rate_hz := 0.0
	for index in parts.size():
		var part_value: Variant = parts[index]
		if typeof(part_value) != TYPE_DICTIONARY:
			return _err("part_not_object")
		var part: Dictionary = part_value
		var part_channels: Array = []
		var part_values := PackedFloat32Array()
		var part_samples := 0
		var part_rate := 0.0
		if part.has("window"):
			if not bool(part.get("ok", false)):
				var error: Dictionary = part.get("error", {})
				return _err("part_%d_%s" % [index, String(error.get("code", "rejected"))])
			var window: Dictionary = part["window"]
			part_channels = window.get("channels", []) as Array
			part_values = _values_of(part.get("values", null))
			part_samples = int(window.get("samples", 0))
			part_rate = float(window.get("rate_hz", 0.0))
		else:
			if String(part.get("status", "")) != "ok":
				return _err("part_%d_%s" % [index, String(part.get("status_reason", "rejected"))])
			part_channels = part.get("channels", []) as Array
			part_values = _values_of(part.get("tensor", null))
			part_samples = int(part.get("samples", 0))
			part_rate = float(part.get("rate_hz", 0.0))
		if part_channels.is_empty() or part_samples <= 0 				or part_values.size() != part_channels.size() * part_samples:
			return _err("part_%d_shape" % index)
		if index == 0:
			samples = part_samples
			rate_hz = part_rate
		elif part_samples != samples:
			return _err("samples_mismatch")
		elif absf(part_rate - rate_hz) > 1e-6:
			return _err("rate_mismatch")
		for entry in part_channels:
			channels.append((entry as Dictionary).duplicate(true))
		values.append_array(part_values)
	return {"ok": true, "channels": channels, "values": values, "samples": samples,
		"rate_hz": rate_hz}
