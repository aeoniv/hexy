class_name MicSource
extends "res://scripts/logic/senses/learning/sources/sensor_source.gd"

## Microphone band energies -> `HexyMicBandAdapter`, 4 channels. It never
## touches audio: the only thing it ingests is the 4-value band-energy feature
## vector.
##
## ON THE PHONE the vector comes from `scripts/core/learning/mic_band_feed.gd`,
## which drives the app's existing native `audio_capture_start` /
## `audio_observation` path; the feed is ARMED when the chip is selected so the
## bands are already flowing when START is pressed. With no feed and no
## provider the source says `no_provider` and refuses selection.
##
## Provider seam: `func() -> Array` of 4 floats.

const _MicBandAdapter := preload("res://scripts/logic/senses/learning/adapters/mic_band_adapter.gd")

const CONSENT_VOICE := "voice"

const FLOOR_ALPHA := 0.02
const MIC_GAIN := 4.0

var _adapter = null
var _open_result: Dictionary = {}
var _feed: Object = null
var _floor := NAN
var _mic_activity := 0.0


func id() -> String:
	return "mic"


func label() -> String:
	return "Mic"


func glyph() -> String:
	return "◕"


func channel_count() -> int:
	return 4


func family() -> String:
	return "continuous"


func consent_key() -> String:
	return CONSENT_VOICE


## The Android RECORD_AUDIO permission, resolved by the rig; headless the
## provider stands in for the whole capture path.
## The live band feed (see `mic_band_feed.gd`). Setting it also makes it this
## source's provider, so `bands()` is the only path a sample can take.
func set_feed(feed: Object) -> void:
	_feed = feed
	if feed != null and feed.has_method("bands"):
		set_provider(Callable(feed, "bands"))


func feed() -> Object:
	return _feed


## Asks Android for RECORD_AUDIO, once, when the person turns voice consent
## on in the studio. The chip stays `permission_denied` until they answer.
func request_permission() -> bool:
	if _feed != null and _feed.has_method("request_permission"):
		return bool(_feed.call("request_permission"))
	return false


func _on_arm() -> void:
	if _feed != null and _feed.has_method("arm"):
		_feed.call("arm")


func _on_disarm() -> void:
	if _feed != null and _feed.has_method("disarm"):
		_feed.call("disarm")


func record_permission() -> bool:
	var resolver: Variant = _deps.get("record_permission", null)
	if resolver is Callable and (resolver as Callable).is_valid():
		return bool((resolver as Callable).call())
	if _feed != null and _feed.has_method("has_permission"):
		return bool(_feed.call("has_permission"))
	return has_provider()


func _available() -> Dictionary:
	if not has_provider():
		return _unavailable(REASON_NO_PROVIDER)
	if _feed != null and _feed.has_method("why_unavailable"):
		# The feed knows the plugin, the door and the permission; it is the
		# only thing entitled to say the mic is ready.
		var why := String(_feed.call("why_unavailable"))
		if why != "":
			return _unavailable(why)
	if not consent_granted():
		return _unavailable(REASON_CONSENT_MISSING)
	if not record_permission():
		return _unavailable(REASON_PERMISSION_DENIED)
	return {"ok": true, "reason": REASON_OK}


## THE MIC RESTS AT THE ROOM, NOT AT ZERO. `_level` is the band total, and a
## quiet room still totals well above the 0.06 rest gate, so a take never ended
## on its own. Activity is the level ABOVE a slow noise floor, so the room
## itself reads as rest and only a sound on top of it opens a gesture.
func _track_activity() -> void:
	var now := level()
	if is_nan(_floor):
		_floor = now
	else:
		_floor += (now - _floor) * FLOOR_ALPHA
	var over := clampf((now - _floor) * MIC_GAIN, 0.0, 1.0)
	_mic_activity = clampf(maxf(over, _mic_activity * ACTIVITY_DECAY), 0.0, 1.0)


func activity() -> float:
	return _mic_activity


func _on_start(_elapsed_s: float) -> void:
	_floor = NAN
	_mic_activity = 0.0
	_adapter = _MicBandAdapter.new()
	_open_result = _adapter.open(consent_granted(), record_permission())


func _on_stop() -> void:
	if _adapter != null:
		_adapter.reset()
	_adapter = null


func open_result() -> Dictionary:
	return _open_result.duplicate()


func diagnostic() -> Dictionary:
	var out := super.diagnostic()
	if _feed != null:
		out["armed"] = bool(_feed.call("is_armed")) if _feed.has_method("is_armed") else false
		out["observations"] = int(_feed.call("observations")) if _feed.has_method("observations") else 0
		out["last"] = {"bands": _feed.call("bands") if _feed.has_method("bands") else []}
	return out


func _on_poll(elapsed_s: float) -> void:
	if _adapter == null or not has_provider():
		return
	if not _accept_stamp(elapsed_s):
		return
	var reading: Variant = _provider.call()
	if typeof(reading) not in [TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY]:
		return
	var bands: Array = Array(reading)
	if bands.size() != _MicBandAdapter.CHANNELS_C:
		return
	var result: Dictionary = _adapter.ingest_bands(elapsed_s, bands)
	if not bool(result.get("ok", false)):
		return
	_ring.append({"t": elapsed_s})
	var total := 0.0
	for value in bands:
		total += absf(float(value))
	_level = clampf(total / float(_MicBandAdapter.CHANNELS_C), 0.0, 1.0)


## The adapter owns the ring; `trim` on the mic only trims the bookkeeping
## copy, so the sliding window keeps whatever the adapter still holds.
func part(rate_hz: float, samples: int) -> Dictionary:
	if _adapter == null:
		return rejected("no_sample_yet", rate_hz, samples, _MicBandAdapter.channels())
	var ts_mono := _last_time()
	if not is_finite(ts_mono):
		return rejected("no_sample_yet", rate_hz, samples, _MicBandAdapter.channels())
	return _adapter.window(samples, rate_hz, ts_mono, consent_granted(), record_permission())
