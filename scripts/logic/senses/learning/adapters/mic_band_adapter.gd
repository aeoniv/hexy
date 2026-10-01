class_name HexyMicBandAdapter
extends RefCounted

## P10 of `hexy/skill-contract/1` (docs/plans/hexy-universal-skill-contract.md §8).
##
## The `continuous` adapter for the microphone, four channels of NORMALIZED LOG
## ENERGY, `mic.band0..3`, over the fixed bands
##
##   band0   0 -  500 Hz
##   band1 500 - 1500 Hz
##   band2 1500 - 4000 Hz
##   band3 4000 - 8000 Hz
##
## IT NEVER TOUCHES AUDIO. The only thing it consumes is the band-energy
## feature vector the existing local path already produces: the
## `watcher/features/band_energy/1` observation emitted by the native
## `audio_observation` signal and handled in
## `scripts/core/watcher/live_session.gd` (`_on_audio_observation`), dim 4,
## `max_gap_s = 2.0` per `WatcherContractsV3.FEATURE_SCHEMAS`. Raw PCM is never
## requested, never held, never persisted, and `ingest_observation` REFUSES any
## record that carries a PCM-shaped payload at all -- an adapter that quietly
## dropped an unexpected audio buffer would still have accepted it into memory.
##
## §1 `continuous` rules, implemented literally:
##  - linear interpolation onto the fixed `rate_hz` grid;
##  - extrapolation forbidden: a grid point outside the observed interval voids
##    the window (`no_sample_yet`);
##  - a gap between consecutive observations greater than `max_gap_s` voids the
##    window (`stale_sample`);
##  - no substituted default, no zero fill, no other sensor.
##
## CONSENT is checked at window OPEN and again at window CLOSE (§1 adapter
## obligations): `VOICE` consent AND the Android `RECORD_AUDIO` permission. A
## revocation of either between open and close voids the window
## (`consent_revoked` / `permission_denied`) -- the already-collected features
## are dropped, not salvaged.
##
## Pure: no Time.*, no OS.*, no Consents. read of its own. The caller passes
## the two booleans it resolved from `Consents.resolve(Consents.VOICE, false)`
## and the plugin's `has_mic_permission()`.

const VERSION := "hexy/skill-window/1"
const CHANNEL_MANIFEST_VERSION := "hexy/channel-manifest/1"
const LAYOUT := "CT"
const DTYPE := "float32"

const SENSOR_INPUT_ID := "microphone"
const FAMILY := "continuous"
const CHANNELS_C := 4
const UNIT := "normalized_log_energy"
const FEATURE_SCHEMA := "watcher/features/band_energy/1"

## Band edges in Hz, fixed by the local feature path this adapter consumes.
const BAND_EDGES_HZ := [[0.0, 500.0], [500.0, 1500.0], [1500.0, 4000.0], [4000.0, 8000.0]]
const CHANNEL_IDS := ["mic.band0", "mic.band1", "mic.band2", "mic.band3"]

## Matches `watcher/features/band_energy/1` in the frozen v3 schema table.
const DEFAULT_MAX_GAP_S := 2.0

## Keys that would mean somebody handed this adapter audio instead of features.
const PCM_KEYS := ["pcm", "raw_pcm", "audio", "audio_pcm", "samples_pcm",
	"waveform", "frames", "buffer", "audio_buffer"]

const STATUS_OK := "ok"
const STATUS_VOID := "void"
const REASON_NONE := ""
const REASON_NO_SAMPLE_YET := "no_sample_yet"
const REASON_STALE := "stale_sample"
const REASON_CONSENT_REVOKED := "consent_revoked"
const REASON_PERMISSION_DENIED := "permission_denied"
const REASON_ADAPTER_ERROR := "adapter_error"

const REFUSE_RAW_PCM := "raw_pcm_refused"

var _samples: Array = []
var _open := false
var _open_consent := false
var _open_permission := false
var _last_t := -INF
var _rejected_raw_pcm := 0


## -------------------------------------------------------------------- open
## The OPEN half of the consent check. Both must be true or nothing is
## collected at all.
func open(voice_consent: bool, record_audio_permission: bool) -> Dictionary:
	_samples.clear()
	_last_t = -INF
	_rejected_raw_pcm = 0
	_open_consent = voice_consent
	_open_permission = record_audio_permission
	_open = voice_consent and record_audio_permission
	if not voice_consent:
		return {"ok": false, "reason": REASON_CONSENT_REVOKED}
	if not record_audio_permission:
		return {"ok": false, "reason": REASON_PERMISSION_DENIED}
	return {"ok": true, "reason": REASON_NONE}


func is_open() -> bool:
	return _open


func rejected_raw_pcm() -> int:
	return _rejected_raw_pcm


func sample_count() -> int:
	return _samples.size()


func reset() -> void:
	_samples.clear()
	_last_t = -INF
	_open = false
	_rejected_raw_pcm = 0


## ---------------------------------------------------------------- ingestion
## Consumes ONE `watcher/features/band_energy/1` observation from the existing
## local band-energy path. Returns `{ok, reason}`.
func ingest_observation(obs: Dictionary) -> Dictionary:
	if obs == null or obs.is_empty():
		return {"ok": false, "reason": REASON_ADAPTER_ERROR}
	for key in PCM_KEYS:
		if obs.has(key):
			# Loud refusal. Raw PCM is not a channel encoding in `/1` (§1
			# "gated", §7 non-goals) and must never reach memory or disk.
			_rejected_raw_pcm += 1
			return {"ok": false, "reason": REFUSE_RAW_PCM}
	if not _open:
		return {"ok": false, "reason": REASON_CONSENT_REVOKED if not _open_consent \
			else REASON_PERMISSION_DENIED}
	if String(obs.get("feature_schema", "")) != FEATURE_SCHEMA:
		return {"ok": false, "reason": REASON_ADAPTER_ERROR}
	if bool(obs.get("missing", false)):
		return {"ok": false, "reason": String(obs.get("status_reason", REASON_NO_SAMPLE_YET))}
	var features_value: Variant = obs.get("features", null)
	if typeof(features_value) not in [TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY]:
		return {"ok": false, "reason": REASON_ADAPTER_ERROR}
	var features: Array = Array(features_value)
	if features.size() != CHANNELS_C:
		return {"ok": false, "reason": REASON_ADAPTER_ERROR}
	var vector := PackedFloat32Array()
	vector.resize(CHANNELS_C)
	for c in CHANNELS_C:
		var v := float(features[c])
		if not is_finite(v):
			return {"ok": false, "reason": REASON_ADAPTER_ERROR}
		vector[c] = v
	var t := float(obs.get("ts_mono", NAN))
	if not is_finite(t) or t <= _last_t:
		return {"ok": false, "reason": REASON_ADAPTER_ERROR}
	_last_t = t
	_samples.append({"t": t, "f": vector})
	return {"ok": true, "reason": REASON_NONE}


## Convenience for tests and fixture replay: a bare (t, 4-vector) pair, still
## never audio.
func ingest_bands(t: float, bands: Array) -> Dictionary:
	return ingest_observation({
		"feature_schema": FEATURE_SCHEMA, "features": bands,
		"ts_mono": t, "missing": false,
	})


## ------------------------------------------------------------------- window
## The CLOSE half of the consent check happens here. `samples` grid points at
## `rate_hz` ending at `ts_mono`.
func window(samples: int, rate_hz: float, ts_mono: float,
		voice_consent: bool, record_audio_permission: bool,
		max_gap_s: float = DEFAULT_MAX_GAP_S) -> Dictionary:
	if samples <= 0 or rate_hz <= 0.0 or not is_finite(ts_mono):
		return _void(maxi(samples, 0), rate_hz, REASON_ADAPTER_ERROR, {})
	# Revocation of EITHER gate, at open or at close, voids the window.
	if not _open_consent or not voice_consent:
		var where := "close" if _open_consent else "open"
		var dropped := _samples.size()
		_drop_collected()
		return _void(samples, rate_hz, REASON_CONSENT_REVOKED,
			{"revoked_at": where, "dropped_samples": dropped})
	if not _open_permission or not record_audio_permission:
		var where2 := "close" if _open_permission else "open"
		var dropped2 := _samples.size()
		_drop_collected()
		return _void(samples, rate_hz, REASON_PERMISSION_DENIED,
			{"revoked_at": where2, "dropped_samples": dropped2})
	if _samples.size() < 2:
		return _void(samples, rate_hz, REASON_NO_SAMPLE_YET, {})

	var step := 1.0 / rate_hz
	var start := ts_mono - float(samples - 1) * step
	var first_t := float((_samples[0] as Dictionary)["t"])
	var last_t := float((_samples[_samples.size() - 1] as Dictionary)["t"])
	# Extrapolation is forbidden: the grid must sit inside the observed span.
	if start < first_t or ts_mono > last_t:
		return _void(samples, rate_hz, REASON_NO_SAMPLE_YET,
			{"observed_start": first_t, "observed_end": last_t})

	var max_gap_seen := 0.0
	for i in range(1, _samples.size()):
		var gap := float((_samples[i] as Dictionary)["t"]) \
			- float((_samples[i - 1] as Dictionary)["t"])
		max_gap_seen = maxf(max_gap_seen, gap)
	if max_gap_seen > max_gap_s:
		return _void(samples, rate_hz, REASON_STALE,
			{"max_gap_seen_s": max_gap_seen, "max_gap_s": max_gap_s})

	var tensor := PackedFloat32Array()
	tensor.resize(CHANNELS_C * samples)
	var cursor := 0
	for i in samples:
		var grid_t := start + float(i) * step
		while cursor + 1 < _samples.size() - 1 \
				and float((_samples[cursor + 1] as Dictionary)["t"]) <= grid_t:
			cursor += 1
		var a: Dictionary = _samples[cursor]
		var b: Dictionary = _samples[cursor + 1]
		var ta := float(a["t"])
		var tb := float(b["t"])
		var u := 0.0 if tb <= ta else clampf((grid_t - ta) / (tb - ta), 0.0, 1.0)
		var fa: PackedFloat32Array = a["f"]
		var fb: PackedFloat32Array = b["f"]
		for c in CHANNELS_C:
			tensor[c * samples + i] = fa[c] + (fb[c] - fa[c]) * u

	return {
		"version": VERSION,
		"channels": channels(),
		"samples": samples,
		"rate_hz": rate_hz,
		"span_s": float(samples) / rate_hz,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": tensor,
		"status": STATUS_OK,
		"status_reason": REASON_NONE,
		"family": FAMILY,
		"clock_domain": "elapsed_realtime",
		"sample_count": _samples.size(),
		"max_gap_seen_s": max_gap_seen,
	}


static func channels() -> Array:
	var out: Array = []
	for c in CHANNELS_C:
		out.append({
			"version": CHANNEL_MANIFEST_VERSION,
			"channel_id": CHANNEL_IDS[c],
			"sensor_input_id": SENSOR_INPUT_ID,
			"android_sensor_type": null,
			"family": FAMILY,
			"axis": "",
			"unit": UNIT,
			"band_hz": BAND_EDGES_HZ[c],
			"native_rate_hz": 4.0,
			"norm_hint": "robust_zscore",
			"invariance": ["time_warp", "amplitude"],
			"age_channel": false,
		})
	return out


## A revoked window keeps nothing: the features collected under the consent
## that was withdrawn are dropped, not salvaged into a shorter window.
func _drop_collected() -> void:
	_samples.clear()
	_last_t = -INF
	_open = false


func _void(samples: int, rate_hz: float, reason: String, extra: Dictionary) -> Dictionary:
	var span := 0.0
	if samples > 0 and rate_hz > 0.0:
		span = float(samples) / rate_hz
	var out := {
		"version": VERSION,
		"channels": channels(),
		"samples": samples,
		"rate_hz": rate_hz,
		"span_s": span,
		"layout": LAYOUT,
		"dtype": DTYPE,
		"tensor": PackedFloat32Array(),
		"status": STATUS_VOID,
		"status_reason": reason,
		"family": FAMILY,
		"clock_domain": "elapsed_realtime",
		"sample_count": _samples.size(),
	}
	for key in extra:
		out[key] = extra[key]
	return out
