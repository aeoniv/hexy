extends Node

## N9 — THE MIC'S REAL BAND FEED, and the only thing in the studio that is
## allowed to open the microphone.
##
## It owns no audio. It starts the app's EXISTING native capture
## (`IxMnn.audio_capture_start`, the same call `scripts/core/watcher/
## live_session.gd` makes) and keeps nothing but the latest
## `watcher/features/band_energy/1` feature vector: four floats, already
## band energies, never PCM. `MicSource` pulls that vector through
## `bands()` and hands it to `HexyMicBandAdapter`.
##
## THREE GATES, ALL HONEST. Voice consent, the Android RECORD_AUDIO
## permission and the broker's one mic door. `why_unavailable()` names the
## first one that is shut, in the same vocabulary the chips already speak
## (`plugin_unavailable`, `consent_missing`, `permission_denied`,
## `plugin_busy`); nothing is opened while any of them is shut.
##
## ARMED, NOT RECORDED. The feed is armed the moment the mic chip is
## SELECTED, not when START is pressed, because a native capture takes a
## moment to come up and a window whose first second has no observation is a
## voided window. It is disarmed when the chip is dropped or the studio
## closes.

const AnchorScript := preload("res://scripts/logic/senses/watcher/session_anchor.gd")

## HAND-IN (senses may load only itself; the frozen file preloaded
## scripts/seam.gd): the voice's Seam, set by scripts/integration/hand_ins.gd.
## Read in _init (Seam.ixmnn(), as frozen), so wired before construction. None:
## no plugin -- why_unavailable() says plugin_unavailable, the desktop answer.
static var seam: Script = null
## Broker.MIC / Broker.HOLDER_EAR, as literals (the frozen file preloaded
## core/broker.gd, mesh; senses may not load it). The broker itself is handed
## to bind_deps() per instance, as before.
const BROKER_MIC := "mic"
const BROKER_HOLDER_EAR := "ear"

const BAND_COUNT := 4
const CONSENT_VOICE := "voice"

const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"
const REASON_BUSY := "plugin_busy"

var _plugin: Object = null
var _broker: Object = null
var _consent: Callable = Callable()
var _armed := false
var _held_door := false
var _bands: Array = []
var _observations := 0
var _last_error := ""
var _session_id := ""
var _anchor_override = null


func _init(plugin_override: Object = null) -> void:
	_plugin = plugin_override if plugin_override != null 		else (seam.ixmnn() if seam != null else null)


## The app hands the broker (may be null) and a `func(key) -> bool` consent
## resolver. Both are optional: without them the feed only checks the plugin.
func bind_deps(broker: Object, consent: Callable) -> void:
	_broker = broker
	_consent = consent


func plugin() -> Object:
	return _plugin


func _voice_consent() -> bool:
	if _consent.is_valid():
		return bool(_consent.call(CONSENT_VOICE))
	return true


## Android's JNISingleton answers `has_method` false for every method it owns
## (see plugin_surface.gd), and the audio calls are not in that file's narrow
## table, so the singleton is called directly and only a script stand-in is
## reflected on.
func _can_call(method: String) -> bool:
	if _plugin == null:
		return false
	if Engine.has_singleton("IxMnn") and _plugin == Engine.get_singleton("IxMnn"):
		return true
	return _plugin.has_method(method)


func has_permission() -> bool:
	if not _can_call("has_mic_permission"):
		return false
	return bool(_plugin.call("has_mic_permission"))


## "" when the mic can really be opened here and now; otherwise the reason a
## chip should show instead of pretending.
func why_unavailable() -> String:
	if _plugin == null:
		return REASON_PLUGIN
	if not _plugin.has_signal("audio_observation") or not _can_call("audio_capture_start"):
		return REASON_PLUGIN
	if not _voice_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	if not _armed and _broker != null and _broker.has_method("holder_of") \
			and String(_broker.call("holder_of", BROKER_MIC)) != "":
		return REASON_BUSY
	return ""


## The Android permission ask, on its own, so the studio can make it the
## moment voice consent is switched on. True when it is already granted.
func request_permission() -> bool:
	if has_permission():
		return true
	OS.request_permission("RECORD_AUDIO")
	return false


func is_armed() -> bool:
	return _armed


func observations() -> int:
	return _observations


func last_error() -> String:
	return _last_error


## The latest band-energy vector, or `[]` when nothing has arrived yet.
func bands() -> Array:
	return _bands.duplicate()


## Opens the native capture. Returns true only when the request was accepted;
## availability is still proven by the first observation, never by this.
func arm() -> bool:
	if _armed:
		return true
	if _plugin != null and not has_permission() and _voice_consent():
		# Same ask the watcher makes; the chip stays `permission_denied` until
		# the person answers it.
		OS.request_permission("RECORD_AUDIO")
	var why := why_unavailable()
	if why != "":
		_last_error = why
		return false
	if _broker != null and _broker.has_method("take"):
		_held_door = bool(_broker.call("take", BROKER_MIC, BROKER_HOLDER_EAR, "studio"))
		if not _held_door:
			_last_error = REASON_BUSY
			return false
	var anchor = _anchor_override if _anchor_override != null 		else AnchorScript.capture(float(Time.get_ticks_usec()) / 1e6)
	if anchor == null or not anchor.has_anchor():
		_release_door()
		_last_error = "clock_anchor_unavailable"
		return false
	_session_id = "studio-mic-%d" % Time.get_ticks_msec()
	if not _plugin.is_connected("audio_observation", _on_audio_observation):
		_plugin.connect("audio_observation", _on_audio_observation)
	if not bool(_plugin.call("audio_capture_start", _session_id,
			anchor.anchor_mono, anchor.anchor_elapsed_ns)):
		_plugin.disconnect("audio_observation", _on_audio_observation)
		_release_door()
		_last_error = "capture_refused"
		return false
	_armed = true
	_last_error = ""
	_bands.clear()
	_observations = 0
	print("hexy.mic feed armed session=%s" % _session_id)
	return true


func disarm() -> void:
	if _plugin != null and _plugin.has_signal("audio_observation") \
			and _plugin.is_connected("audio_observation", _on_audio_observation):
		_plugin.disconnect("audio_observation", _on_audio_observation)
	if _armed and _can_call("audio_capture_stop"):
		_plugin.call("audio_capture_stop")
	_release_door()
	_armed = false
	_bands.clear()
	print("hexy.mic feed disarmed obs=%d" % _observations)


func _release_door() -> void:
	if _held_door and _broker != null and _broker.has_method("release"):
		_broker.call("release", BROKER_MIC, BROKER_HOLDER_EAR)
	_held_door = false


## ONE observation of `watcher/features/band_energy/1`, kept as four floats
## and nothing else. Anything that is not that shape is dropped, loudly in
## the counter and silently on the glass.
func _on_audio_observation(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var obs: Dictionary = parsed
	if String(obs.get("session_id", _session_id)) != _session_id:
		return
	if bool(obs.get("missing", false)):
		return
	var features_value: Variant = obs.get("features", null)
	if typeof(features_value) not in [TYPE_ARRAY, TYPE_PACKED_FLOAT32_ARRAY]:
		return
	var features: Array = Array(features_value)
	if features.size() != BAND_COUNT:
		return
	var out: Array = []
	for value in features:
		var f := float(value)
		if not is_finite(f):
			return
		out.append(f)
	_bands = out
	_observations += 1


## Test seam: a fixed clock anchor pair, so a headless test never asks the
## plugin for one.
func set_anchor_for_test(anchor_mono: float, anchor_elapsed_ns: int) -> void:
	_anchor_override = AnchorScript.from_values(anchor_mono, anchor_elapsed_ns)


## Test seam: drive the feed with one observation without a plugin.
func ingest_for_test(features: Array) -> void:
	_on_audio_observation(JSON.stringify({
		"session_id": _session_id, "features": features, "missing": false,
		"feature_schema": "watcher/features/band_energy/1"}))
