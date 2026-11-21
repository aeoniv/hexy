class_name IxVoiceAdapter
extends PluginAdapter

## N11 STEP 2 — THE ONE DOOR TO `IxVoice`: the ear, the mouth, the pulse and
## the chirp microphone, behind one allow-list.
##
## SIGNAL SINK, NOT A POLLING CLIENT (the `ixbody_adapter.gd` rule). `ixvoice/4`
## pushes words as `heard`, finishes a line with `spoke_done`, hands back a raw
## PCM window as `chirp_window`; the only synchronous questions are about its
## own state. `senses.poll_ixvoice` used to ask a `last_utterance()` that the
## Kotlin never had — this file replaces that poll with the real signal.
##
## THE REAL SURFACE, EXHAUSTIVELY (`android_plugin/ixvoice/.../IxVoice.kt`,
## `PLUGIN_VERSION = "ixvoice/4"`), and [METHODS]/[SIGNALS] ARE the contract:
##
##   methods  plugin_version, available, has_mic_permission,
##            offline_asr_available, state, asr_fallback, start_listen,
##            stop_listen, ear_park, ear_parked, ear_resume, speak(text),
##            stop_speak, is_listening, is_speaking, pulse_available,
##            pulse_has_amplitude, pulse_hexagram(lines), pulse_line(line, open),
##            pulse_tick(ms, amplitude, times), pulse_stop,
##            chirp_record_window(ms), chirp_emit, chirp_play_pattern(delay_ms),
##            chirp_now_nanos, chirp_stop, chirp_round(window_ms, emit_at_ms,
##            up), road
##   signals  heard_partial(text), heard(text), listen_ended(why), spoke_done,
##            voice_error(why), tts_changed(ready), pulse_done,
##            pulse_degraded(why), chirp_window(pcm, t0_ns, precise),
##            chirp_sent(t_ns, precise), chirp_pattern(t_ns, precise),
##            chirp_fault(why), chirp_round_done(json)
##
## WHERE EACH SIGNAL GOES:
##
##   heard          -> `hexy_hearing`: the bound words sink, which in this app is
##                     `Senses.sample_voice(t_ns, text)` (antenna/words), and
##                     the [words] signal for anything else that listens.
##   heard_partial  -> [partial] only. A half sentence never reaches the topic.
##   spoke_done     -> [spoke_done]. `hexy_speech` has no sink of its own here
##                     yet — the mouth IS [say]: one line in, `speak()` out.
##   chirp_window   -> [chirp_window], for `ChirpClock.observe` above this seam.
##   chirp_sent     -> [chirp_sent]. Same.
##   chirp_round_done -> [round_done], the JSON parsed to a Dictionary (ck1: the
##                     pair round; together.gd hands it to air_round.gd).
##   pulse_done     -> nothing; `ping()` is fire and forget.
##   voice_error / chirp_fault / pulse_degraded -> [fault], remembered in
##                     [last_fault].
##
## GATES, IN THE MIC'S ORDER: plugin_unavailable -> consent_missing ->
## permission_denied. The first shut one is the one named.
##
## (port pv1) WHAT THE PORT'S LAYERS CHANGED, AND NOTHING ELSE:
##   - THE POINTER IS HANDED IN. The shell runs the version handshake and sets
##     [native] (scripts/integration/hand_ins.gd, `IxVoiceAdapter.native`), as
##     it hands MeshPeer its IxMesh; this file never asks the engine for the
##     singleton. A stand-in passed to `new()` still wins, for a test.
##   - GRANT CHECKED, NEVER ASKED (B3, the one requester): the original's
##     request_permission is gone; the shell's Allow all
##     (scripts/integration/actions.gd) is the only code that asks Android.
##   - THE ONE CLOCK: a word's arrival is stamped with Clock.now_ns()
##     (scripts/logic/senses/clock.gd), where the original read the engine's
##     ticks itself.
##   - NOTHING OPENS THE EAR BY ITSELF: [arm], [say], [ping], [chirp_record]
##     and [chirp_emit] run only when a caller calls them; in this build none
##     does (a later wiring slice names who).

const SINGLETON := "IxVoice"
const REQUIRES := "ixvoice/4"
const TAG := "hexy_senses.voice"
const REAL := "android-speech"
const MOCK := "none"

const CONSENT_VOICE := "voice"
## Checked by the plugin (has_mic_permission), never asked here.
const PERMISSION := "android.permission.RECORD_AUDIO"

const REASON_OK := "ok"
const REASON_PLUGIN := "plugin_unavailable"
const REASON_CONSENT := "consent_missing"
const REASON_PERMISSION := "permission_denied"

## The default `ping()`: one 40 ms tick at full amplitude, once.
const PING_MS := 40
const PING_AMPLITUDE := 255
const PING_TIMES := 1

const LOG_KEY := "hexy.voice"

## ── THE ONLY METHODS THAT EXIST ── name -> arity the Kotlin declares.
const METHODS := {
	"plugin_version": 0,
	"available": 0,
	"has_mic_permission": 0,
	"offline_asr_available": 0,
	"state": 0,
	"asr_fallback": 0,
	"start_listen": 0,
	"stop_listen": 0,
	"ear_park": 0,
	"ear_parked": 0,
	"ear_resume": 0,
	"speak": 1,
	"stop_speak": 0,
	"is_listening": 0,
	"is_speaking": 0,
	"pulse_available": 0,
	"pulse_has_amplitude": 0,
	"pulse_hexagram": 1,
	"pulse_line": 2,
	"pulse_tick": 3,
	"pulse_stop": 0,
	"chirp_record_window": 1,
	"chirp_emit": 0,
	"chirp_play_pattern": 1,
	"chirp_now_nanos": 0,
	"chirp_stop": 0,
	"chirp_round": 3,
	"road": 0,
}

const SIGNALS := ["heard_partial", "heard", "listen_ended", "spoke_done",
	"voice_error", "tts_changed", "pulse_done", "pulse_degraded",
	"chirp_window", "chirp_sent", "chirp_pattern", "chirp_fault", "chirp_round_done"]

## ── what this seam emits upward ──────────────────────────────────────────────
signal words(text: String, t_ns: int)
signal partial(text: String)
signal spoke_done()
signal chirp_window(pcm: PackedByteArray, t0_ns: int, precise: bool)
signal chirp_sent(t_ns: int, precise: bool)
signal fault(why: String)
## (ck1) One pair round's answer (Chirp.kt round): {ok, why, self_ns, other_ns, ...}.
signal round_done(answer: Dictionary)

## THE HAND-IN: the IxVoice singleton the shell handshook
## (HandIns.ixvoice()), or null (desktop, headless, a phone without the
## plugin or with a stale one).
static var native: Object = null

var _override: Object = null
var _consent: Callable = Callable()
## `func(t_ns: int, text: String) -> bool` — `Senses.sample_voice` in this app.
var _words_sink: Callable = Callable()
var _armed := false
var _connected: Object = null

var last_words := ""
var last_words_at_ns := 0
var last_fault := ""
var tts_ready := false
var sig_prints: Dictionary = {}


func _init(override: Object = null) -> void:
	super._init(REQUIRES, TAG, REAL, MOCK)
	_override = override


## `consent` is `func(key) -> bool`; `words_sink` is where `heard` lands.
func bind_deps(consent: Callable, words_sink: Callable = Callable()) -> void:
	_consent = consent
	_words_sink = words_sink


# ── the three PluginAdapter asks ─────────────────────────────────────────────

func singleton_name() -> String:
	return SINGLETON


func present() -> bool:
	if _override != null:
		return true
	return native != null


func fetch() -> Object:
	if _override != null:
		return _override
	return native


func plugin() -> Object:
	if node() != null:
		return node()
	return attach()


# ── the one door ─────────────────────────────────────────────────────────────

func _call(method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not METHODS.has(method):
		push_error("ixvoice: refused an unknown method '%s' — ixvoice/4 has no such door" % method)
		return fallback
	if args.size() != int(METHODS[method]):
		push_error("ixvoice: '%s' takes %d argument(s), got %d"
			% [method, int(METHODS[method]), args.size()])
		return fallback
	var got: Object = plugin()
	if got == null:
		return fallback
	if _override != null and not got.has_method(method):
		return fallback
	var out: Variant = got.callv(method, args)
	return fallback if out == null else out


func _plugin_version() -> String:
	return String(_call("plugin_version", [], ""))


func _sig_once(kind: String, detail: String = "") -> void:
	if sig_prints.has(kind):
		return
	sig_prints[kind] = 1
	print(LOG_KEY, " sig ", kind, "" if detail == "" else " " + detail)


# ── gates ────────────────────────────────────────────────────────────────────

func voice_consent() -> bool:
	if _consent.is_valid():
		return bool(_consent.call(CONSENT_VOICE))
	return true


func has_permission() -> bool:
	return bool(_call("has_mic_permission", [], false))


func why_unavailable() -> String:
	if plugin() == null:
		return REASON_PLUGIN
	if not voice_consent():
		return REASON_CONSENT
	if not has_permission():
		return REASON_PERMISSION
	return ""


func availability() -> Dictionary:
	var why := why_unavailable()
	if why == "":
		return {"ok": true, "reason": REASON_OK}
	return {"ok": false, "reason": why}


# ── the ear (hexy_hearing) ───────────────────────────────────────────────────

## Open the ear. Signals connect first, so the first word is never missed.
func arm() -> bool:
	if _armed:
		return true
	var why := why_unavailable()
	if why != "":
		print(LOG_KEY, " arm ok=false version=", _plugin_version(), " (", why, ")")
		return false
	_connect_signals()
	_call("start_listen", [])
	_armed = true
	print(LOG_KEY, " arm ok=true version=", _plugin_version(), " calls=start_listen")
	return true


func disarm() -> void:
	if not _armed:
		return
	_call("stop_listen", [])
	_disconnect_signals()
	_armed = false
	print(LOG_KEY, " disarm ok=true calls=stop_listen")


func is_armed() -> bool:
	return _armed


func is_listening() -> bool:
	return bool(_call("is_listening", [], false))


# ── the mouth (hexy_speech) ──────────────────────────────────────────────────

## Qwen's one line. Refused (false) behind a shut gate; an empty line is not
## spoken. Signals are connected so `spoke_done` comes back even unarmed.
func say(line: String) -> bool:
	var text := line.strip_edges()
	if text == "" or why_unavailable() != "":
		return false
	_connect_signals()
	_call("speak", [text])
	return true


func hush() -> void:
	_call("stop_speak", [])


func is_speaking() -> bool:
	return bool(_call("is_speaking", [], false))


# ── the pulse (hexy_pulse) ───────────────────────────────────────────────────

## One haptic tick. Consent-gated like the rest; no permission is needed for a
## vibration, so only the first two gates apply.
func ping(ms: int = PING_MS, amplitude: int = PING_AMPLITUDE, times: int = PING_TIMES) -> bool:
	if plugin() == null or not voice_consent():
		return false
	_call("pulse_tick", [maxi(1, ms), clampi(amplitude, 1, 255), maxi(1, times)])
	return true


# ── the chirp microphone (clock) ─────────────────────────────────────────────

## Record one window of `ms`; it comes back as [chirp_window].
func chirp_record(ms: int) -> bool:
	if why_unavailable() != "":
		return false
	_connect_signals()
	_call("chirp_record_window", [maxi(1, ms)])
	return true


## Emit the 50 ms sweep; the speaker's instant comes back as [chirp_sent].
func chirp_emit() -> bool:
	if why_unavailable() != "":
		return false
	_connect_signals()
	_call("chirp_emit", [])
	return true


func chirp_now_ns() -> int:
	return int(_call("chirp_now_nanos", [], 0))


## (ck1) One pair round: record `window_ms`, play this phone's train `emit_ms`
## into it (rising when `up`), answer once as [round_done]. false, nothing
## started, behind a shut gate (why_unavailable says which).
func chirp_pair_round(window_ms: int, emit_ms: int, up: bool) -> bool:
	if why_unavailable() != "":
		return false
	_connect_signals()
	_call("chirp_round", [maxi(1, window_ms), maxi(0, emit_ms), up])
	return true


# ── wiring ───────────────────────────────────────────────────────────────────

func _connect_signals() -> void:
	var got: Object = plugin()
	if got == null or got == _connected:
		return
	_disconnect_signals()
	for sig: String in SIGNALS:
		if not got.has_signal(sig):
			print("voice: ixvoice has no ", sig, " — the reading stays partial")
			continue
		var to := Callable(self, "_on_" + sig)
		if not got.is_connected(sig, to):
			got.connect(sig, to)
	_connected = got


func _disconnect_signals() -> void:
	if _connected == null:
		return
	if is_instance_valid(_connected):
		for sig: String in SIGNALS:
			if not _connected.has_signal(sig):
				continue
			var to := Callable(self, "_on_" + sig)
			if _connected.is_connected(sig, to):
				_connected.disconnect(sig, to)
	_connected = null


static func _now_ns() -> int:
	return Clock.now_ns()


# ── handlers: pure writes and emits, never a call back into the plugin ───────

func _on_heard_partial(text: String) -> void:
	_sig_once("heard_partial")
	partial.emit(text)


func _on_heard(text: String) -> void:
	_sig_once("heard")
	var t := text.strip_edges()
	if t == "":
		return
	last_words = t
	last_words_at_ns = _now_ns()
	# THE GATE IS RE-CHECKED AT ARRIVAL: consent switched off mid-sentence
	# means the sentence never lands.
	if not voice_consent():
		return
	if _words_sink.is_valid():
		_words_sink.call(last_words_at_ns, t)
	words.emit(t, last_words_at_ns)


func _on_listen_ended(why: String) -> void:
	_sig_once("listen_ended", why)


func _on_spoke_done() -> void:
	_sig_once("spoke_done")
	spoke_done.emit()


func _on_voice_error(why: String) -> void:
	last_fault = why
	_sig_once("voice_error", why)
	fault.emit(why)


func _on_tts_changed(ready: bool) -> void:
	_sig_once("tts_changed", str(ready))
	tts_ready = ready


func _on_pulse_done() -> void:
	_sig_once("pulse_done")


func _on_pulse_degraded(why: String) -> void:
	_sig_once("pulse_degraded", why)


func _on_chirp_window(pcm: PackedByteArray, t0_ns: int, precise: bool) -> void:
	_sig_once("chirp_window")
	chirp_window.emit(pcm, t0_ns, precise)


func _on_chirp_sent(t_ns: int, precise: bool) -> void:
	_sig_once("chirp_sent")
	chirp_sent.emit(t_ns, precise)


func _on_chirp_pattern(_t_ns: int, _precise: bool) -> void:
	_sig_once("chirp_pattern")


func _on_chirp_round_done(json: String) -> void:
	_sig_once("chirp_round_done")
	var parsed: Variant = JSON.parse_string(json)
	round_done.emit(parsed if parsed is Dictionary else {"ok": false, "why": "the microphone answer did not parse"})


func _on_chirp_fault(why: String) -> void:
	last_fault = why
	_sig_once("chirp_fault", why)
	fault.emit(why)
