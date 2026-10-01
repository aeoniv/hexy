class_name WatcherFixtureSource
extends RefCounted

## Loads a fixture JSON (tests/fixtures/watcher/session_*.json) into
## Observation records plus labelled truth. Adapter: the only place besides
## store.gd this reads FileAccess. `source == "mic_fixture"`, capability
## `not_applicable` -- a fixture never claims live microphone permission.

const FIXTURE_VERSION := "watcher/fixture/1"


## {session_id, observations, truth, capability, now_offsets} or {error}.
static func load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "not_found"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"error": "unreadable"}
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"error": "bad_json"}
	var d: Dictionary = parsed
	if String(d.get("version", "")) != FIXTURE_VERSION:
		return {"error": "version_mismatch"}
	if not d.has("session_id") or not d.has("windows"):
		return {"error": "missing_field"}

	var session_id: String = String(d["session_id"])
	var source: String = String(d.get("source", "mic_fixture"))
	var schema: String = String(d.get("feature_schema", ""))
	var dim: int = int(d.get("feature_dim", -1))

	var observations: Array = []
	var idx: int = 0
	for w in (d["windows"] as Array):
		var win: Dictionary = w
		var floats: Variant = WatcherContracts.floats_from_json(win.get("f", []), dim)
		if typeof(floats) == TYPE_STRING:
			# A bad window is still returned as an Observation record so
			# WatcherContracts.validate can reject it the same way a store
			# load would; the raw (possibly invalid) value is kept as-is.
			floats = win.get("f", [])
		var obs: Dictionary = WatcherContracts.observation(
			"%s-w%d" % [session_id, idx], session_id, source,
			float(win.get("t", 0.0)), schema,
			floats if floats is PackedFloat32Array else PackedFloat32Array(),
			float(win.get("q", 1.0)), bool(win.get("missing", false)))
		if not (floats is PackedFloat32Array):
			obs["features"] = win.get("f", [])  # keep the bad value for validate() to reject
		observations.append(obs)
		idx += 1

	var capability: Dictionary = {
		"version": WatcherContracts.V_CAP,
		"source": source,
		"available": true,
		"permission": "not_applicable",
		"voice_consent": null,
		"supported_rate_hz": float(d.get("supported_rate_hz", 0.0)),
		"checked_ts_mono": 0.0,
		"session_id": session_id,
	}

	return {
		"session_id": session_id,
		"observations": observations,
		"truth": d.get("truth", {}),
		"capability": capability,
		"now_offsets": d.get("now_offsets", {}),
		"feature_schema": schema,
		"feature_dim": dim,
		"hop_s": float(d.get("hop_s", 1.0)),
	}
