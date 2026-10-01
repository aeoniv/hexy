class_name WatcherSourceCommon
extends RefCounted

## Shared, pure Observation assembly for the v3 sensor source adapters
## (scripts/core/watcher/sources/*_source.gd). No Time.*, no OS.*, no
## Engine.*, no Input.*, no FileAccess, no Consents. references. Every
## timestamp arrives as an argument (injected clock); every raw sample
## arrives as a plain Dictionary the caller collected from the engine seam.

## Builds a `watcher/observation/3` Dictionary. `features` must already be
## the finished, pre-transformed array (zeros are fine when `missing`).
static func make_observation(p: Dictionary) -> Dictionary:
	return {
		"version": WatcherContractsV3.V_OBS,
		"id": p["id"],
		"session_id": p["session_id"],
		"capability_id": p["capability_id"],
		"source": p["source"],
		"provenance": p["provenance"],
		"clock_domain": p["clock_domain"],
		"source_elapsed_ns": p.get("source_elapsed_ns", null),
		"ts_mono": p["ts_mono"],
		"receive_ts_mono": p.get("receive_ts_mono", p["ts_mono"]),
		"ts_wall": p.get("ts_wall", null),
		"feature_schema": p["feature_schema"],
		"features": p["features"],
		"sample_count": p["sample_count"],
		"last_sample_age_s": p.get("last_sample_age_s", null),
		"quality": p["quality"],
		"accuracy": p.get("accuracy", null),
		"missing": p["missing"],
		"status_reason": p.get("status_reason", ""),
	}


## Consent + gating: whether this bare (non-fixture) source may be sampled
## at all right now. Fixtures are never gated (1.5: "fixtures: nothing").
static func consent_ok(source: String, consent_granted: bool) -> bool:
	if WatcherContractsV3.is_fixture_source(source):
		return true
	var base := WatcherContractsV3.base_source(source)
	var key: String = WatcherContractsV3.CONSENT_GATE.get(base, "")
	if key == "":
		return true
	return consent_granted


static func zeros(dim: int) -> Array:
	var out: Array = []
	out.resize(dim)
	out.fill(0.0)
	return out


## When a whole window has no usable sample: a status_reason of "sentinel"
## if raw samples arrived but were all sentinel/absent-default values,
## "no_sample_yet" if nothing arrived at all this window, or the reason
## the caller already knows (e.g. "consent_revoked").
static func missing_reason(raw_count: int, forced_reason: String = "") -> String:
	if forced_reason != "":
		return forced_reason
	if raw_count <= 0:
		return "no_sample_yet"
	return "sentinel"
