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
## FOUR GATES, ALL HONEST. Voice consent, the Android RECORD_AUDIO
## permission, a sound skill or a shared act holding the microphone (D34,
## build-order step B3: `session`; the plugin's own gate opens a native
## session for that holder alone, IxMnn.mic_session_open, and starts a capture
## only on it), and the broker's one mic door.
## `why_unavailable()` names the first one that is shut, in the same
## vocabulary the chips already speak (`plugin_unavailable`,
## `consent_missing`, `permission_denied`, `closed_outside_session`,
## `plugin_busy`); nothing is opened while any of them is shut.
##
## (B3) THE PERMISSION IS ONLY CHECKED HERE. The one requester is the shell's
## Allow all (scripts/integration/actions.gd); this feed has no request of its
## own (the original asked for RECORD_AUDIO here and on arm()).
##
## ARMED, NOT RECORDED. The feed is armed the moment the mic chip is
## SELECTED, not when START is pressed, because a native capture takes a
## moment to come up and a window whose first second has no observation is a
## voided window. It is disarmed when the chip is dropped or the studio
## closes.
##
## EVERY STAMP ON THE ONE CLOCK (B1, AC-P5h). The anchor pair handed to the
## capture is the one clock's pin of the plugin's elapsed_realtime clock
## (WatcherSessionAnchor.capture -> Clock.pin, its read span measured), and
## every observation's `source_elapsed_ns` is put on the one clock through it
## (Clock.to_base_ns). A stamp the clock refuses -- before the engine started,
## in the future past the pin's read tolerance, older than one window plus the
## slack -- is refused aloud there, counted in [method refused_count], and its
## bands are dropped; an observation with no stamp is refused too.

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
## One observation covers a 0.5 s window (AudioCapture WINDOW_SAMPLES at
## 16 kHz): how far back its stamp may legitimately lie.
const WINDOW_MS := 500
const CONSENT_VOICE := "voice"

const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"
const REASON_BUSY := "plugin_busy"
const REASON_SESSION := "closed_outside_session"
const REASON_SESSION_REFUSED := "session_refused"
## (D34) The holders that may open the microphone: IxMnn's MicGate opens a
## native session only for these, and starts a capture only on it.
const HOLDERS: PackedStringArray = ["sound_skill", "shared_act"]

## (D34) `func() -> String`: the holder holding the microphone now, one of
## HOLDERS ("sound_skill" while a sound skill runs, "shared_act" during a
## shared act), "" while none. Bound by whoever runs one. Unbound or any other
## answer: no session, the mic stays closed.
var session: Callable = Callable()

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
## The clock the session is pinned on (the one clock unless a test hands one).
var _clock: Clock = null
var _anchor = null
var _refused := 0
var _last_stamp_s := -1.0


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
	if not _plugin.has_signal("audio_observation") or not _can_call("audio_capture_start") \
			or not _can_call("mic_session_open") or not _can_call("mic_session_close"):
		return REASON_PLUGIN
	if not _voice_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	if _holder() == "":
		return REASON_SESSION
	if not _armed and _broker != null and _broker.has_method("holder_of") \
			and String(_broker.call("holder_of", BROKER_MIC)) != "":
		return REASON_BUSY
	return ""


## The holder of the microphone now (one of HOLDERS), or "" for none.
func _holder() -> String:
	var got: Variant = session.call() if session.is_valid() else ""
	return String(got) if got is String and HOLDERS.has(String(got)) else ""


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
	var why := why_unavailable()
	if why != "":
		_last_error = why
		return false
	if _broker != null and _broker.has_method("take"):
		_held_door = bool(_broker.call("take", BROKER_MIC, BROKER_HOLDER_EAR, "studio"))
		if not _held_door:
			_last_error = REASON_BUSY
			return false
	var anchor = _anchor_override if _anchor_override != null \
		else AnchorScript.capture(_clock if _clock != null else Clock.the())
	if anchor == null or not anchor.has_anchor():
		_release_door()
		_last_error = "clock_anchor_unavailable"
		if anchor != null:
			print("hexy.mic feed: no clock anchor -- %s" % String(anchor.why))
		return false
	_anchor = anchor
	_session_id = "studio-mic-%d" % Clock.now_ms()
	# (D34) The plugin listens only on a session its holder opened.
	if not bool(_plugin.call("mic_session_open", _session_id, _holder())):
		_release_door()
		_last_error = REASON_SESSION_REFUSED
		return false
	if not _plugin.is_connected("audio_observation", _on_audio_observation):
		_plugin.connect("audio_observation", _on_audio_observation)
	if not bool(_plugin.call("audio_capture_start", _session_id,
			anchor.anchor_mono, anchor.anchor_elapsed_ns)):
		_plugin.disconnect("audio_observation", _on_audio_observation)
		_plugin.call("mic_session_close", _session_id)
		_release_door()
		_last_error = "capture_refused"
		return false
	_armed = true
	_last_error = ""
	_bands.clear()
	_observations = 0
	_refused = 0
	_last_stamp_s = -1.0
	print("hexy.mic feed armed session=%s" % _session_id)
	return true


func disarm() -> void:
	if _plugin != null and _plugin.has_signal("audio_observation") \
			and _plugin.is_connected("audio_observation", _on_audio_observation):
		_plugin.disconnect("audio_observation", _on_audio_observation)
	if _armed and _can_call("audio_capture_stop"):
		_plugin.call("audio_capture_stop")
	if _armed:
		_plugin.call("mic_session_close", _session_id)
	_release_door()
	_armed = false
	_bands.clear()
	_anchor = null
	print("hexy.mic feed disarmed obs=%d refused=%d" % [_observations, _refused])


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
	# The stamp first: an observation whose moment the one clock refuses is
	# not one this session heard.
	var stamp_v: Variant = obs.get("source_elapsed_ns", null)
	if stamp_v == null or _anchor == null:
		_refuse_obs("an observation with no elapsed_realtime stamp" if stamp_v == null
			else "an observation with no session anchor")
		return
	var on: Dictionary = _anchor.to_mono(int(stamp_v), WINDOW_MS)
	if not bool(on.get("ok", false)):
		_refuse_obs(String(on.get("why", "")))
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
	_last_stamp_s = float(on.t_s)


## Observations whose stamp was refused this session (the clock said why).
func refused_count() -> int:
	return _refused


## The last kept observation's stamp, seconds on the one clock's base (-1:
## none yet).
func last_stamp_s() -> float:
	return _last_stamp_s


func _refuse_obs(why: String) -> void:
	_refused += 1
	_last_error = "stamp_refused"
	print("hexy.mic feed: observation refused -- %s" % why)


## Test seam: the session pinned on `clock` from the plugin's clock reading
## `plugin_now_ns`, so a headless test never asks the plugin for one -- the
## same pin and refusals as the live path.
func set_anchor_for_test(plugin_now_ns: int, clock: Clock) -> void:
	_clock = clock
	_anchor_override = AnchorScript.pinned(plugin_now_ns, -1, clock)


## Test seam: drive the feed with one observation, stamped `source_elapsed_ns`
## on the plugin's clock, without a plugin.
func ingest_for_test(features: Array, source_elapsed_ns: int) -> void:
	_on_audio_observation(JSON.stringify({
		"session_id": _session_id, "features": features, "missing": false,
		"source_elapsed_ns": source_elapsed_ns,
		"feature_schema": "watcher/features/band_energy/1"}))
