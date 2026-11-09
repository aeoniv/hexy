class_name ChirpSense
extends RefCounted
## THE CHIRP CLOCK, seam half — Phase 18a.
##
## One thin lane between `scripts/net/chirp_clock.gd` (which knows the DSP and
## nothing about a phone) and the IxVoice singleton (which knows the microphone
## and nothing about correlation). It carries exactly three things across:
## a request to emit the sweep, a request to record a window, and the answers.
##
## WHY IxVoice AND NOT A NEW PLUGIN. ixvoice already owns the ear and the mouth,
## already holds RECORD_AUDIO, and already has the pause discipline this needs.
## `android_plugin/ixvoice/.../Chirp.kt` carries the full argument.
##
## RAW AUDIO DOES CROSS THIS BOUNDARY, AND THAT IS NEW. voice_sense.gd's third
## law is that no sample ever crosses from the plugin — and it holds there,
## because an ASR lane has no reason to carry one. THIS lane's whole purpose is
## a sample: a correlation cannot be run on a string. So the honesty moves one
## step in rather than disappearing:
##   * the PCM stops HERE and at chirp_clock.gd. Neither writes a file, neither
##     touches the network, and the only thing either produces is an integer
##     sample index,
##   * `window()` hands out the buffer to the one caller that correlates it and
##     the seam drops its own reference on the next window,
##   * NOTHING that leaves this lane for the mesh is audio. The protocol
##     documented in chirp_clock.gd's header sends two integers and a quality
##     ratio, and that is all it will ever send.
## A 500 ms recording of a room is real audio and this file says so plainly
## rather than pretending a chirp lane is a string lane.
##
## OFF ANDROID THERE IS NO MICROPHONE, so every road here REFUSES LOUDLY —
## `faulted` and false, never a quiet true — and records the intent, exactly as
## pulse_sense.gd does, so a desktop run can still see the whole lane work.
##
## NO UI, NO PROTOCOL. This file knows nothing about a screen and nothing about
## the mesh; wiring the announce/arrival events is the next phase's job.

## A window of PCM16 arrived, with the monotonic time of its FIRST FRAME.
## `precise` is false when the audio HAL would not give a real timestamp and the
## plugin fell back to a nanoTime guess — a caller that ignores this flag is
## reporting a millisecond it does not have.
signal window_captured(pcm: PackedByteArray, t0_nanos: int, precise: bool)
## The sweep left the speaker at this monotonic instant.
signal chirp_sent(t_emit_nanos: int, precise: bool)
## THE RAVE (Phase 18b) started: the instant the pattern's first audible sample
## actually left the speaker, as the playback head reports it. `precise` is
## false when the head would not answer and this is the schedule's own claim
## rather than a measurement.
signal pattern_played(t_start_nanos: int, precise: bool)
## Something refused, or something degraded. The plugin's own words, or this
## seam's for a desktop. Never silent.
signal faulted(why: String)

## THE HANDSHAKE IS NO LONGER SPELLED HERE. `scripts/seam.gd` is still what
## runs it; the adapter below is what calls it, with the NEEDS on the next line.
const SINGLETON := "IxVoice"
## THE SAME ONE DOOR voice_sense.gd opens. Refactor R5.
const VoiceAdapterScript = preload("res://scripts/logic/senses/adapters/voice_adapter.gd")
## THE AAR THIS SCRIPT WAS WRITTEN AGAINST. Compared with the plugin's own
## `plugin_version()` at attach; see `scripts/seam.gd` for why a mismatch is
## worth a loud line and a degrade rather than a shrug.
const NEEDS := "ixvoice/2"

## Mirrored from Chirp.kt so a test and a panel can read them with no APK.
const RATE := 48000
const DURATION_MS := 50
const MIN_WINDOW_MS := 100
const MAX_WINDOW_MS := 3000

## The honest sentence for a desktop, where there is no plugin at all.
const NO_PLUGIN := "there is no microphone off a phone"

const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")

## HOW LONG THE EAR GETS TO LET GO, and it is bounded because a teardown that
## hangs must not become a window that never opens. `SpeechRecognizer.destroy()`
## is posted to the Android UI thread — a different thread from the one this
## poll runs on, so the wait really does end — and 300 ms is an order of
## magnitude more than the destroy has ever taken and a fifth of the time a
## person will wait for a button. Past it the round REFUSES ALOUD.
const PARK_WAIT_MS := 300
const PARK_POLL_MS := 10

## The three refusals, in the words a person hears them in.
const MIC_BUSY := "something else has the microphone"
const SPEAKER_BUSY := "something else has the speaker"
const PARK_SLOW := "my ear would not let go of the microphone in %d ms"

var _android: Object = null
var _door := VoiceAdapterScript.new(NEEDS, "chirp", "android", "stub")
## THE STUB'S LOG: ["emit", "record:500", "stop"]. A test asserts against it.
var _intents: Array[String] = []
var _emits := 0
var _patterns := 0
var _windows := 0
var _last_t0 := 0
var _last_precise := false
var _last_pcm: PackedByteArray = PackedByteArray()
var _fault := ""
## The length of the window last asked for, so a returning stamp can be checked
## against the clock it should be on. See [base_agrees].
var _last_want_ms := MAX_WINDOW_MS


func _init() -> void:
	attach()


## Finds the plugin, if there is one, and connects its three signals.
## Idempotent, and it opens no microphone: nothing records until asked.
func attach() -> void:
	if _android != null:
		return
	# has_singleton, get_singleton and THE VERSION HANDSHAKE, all in the adapter.
	# Null back is no plugin or a stale one; the stub answers for both.
	_android = _door.attach("chirp: source=stub (no %s)" % SINGLETON)
	if _android == null:
		return
	# has_signal, never has_method — a JNISingleton answers false to has_method
	# for every @UsedByGodot method it owns. Same note as voice_sense.gd.
	for sig: String in ["chirp_window", "chirp_sent", "chirp_pattern",
				"chirp_fault"]:
		if _android.has_signal(sig):
			_android.connect(sig, Callable(self, "_on_" + sig))
		else:
			print("chirp: ixvoice has no ", sig, " — the lane stays on the stub")
	print("chirp: source=ixvoice")


func available() -> bool:
	return _android != null


# ── the one clock (Phase 18f) ────────────────────────────────────────────────
## EVERY TIME IN THE CHIRP LANE IS ON THE PLUGIN'S CLOCK, AND THIS IS IT.
##
## THE FIELD BUG, AND IT IS THE ONLY BUG THIS SECTION EXISTS FOR. Two phones
## measured their pairwise offset perfectly — 152,434,355.8 ms apart, jitter
## 0.3 ms, a real acoustic number off ten real sweeps — and then could not throw
## a party. The cue landed 151,971,710 ms in the past and was refused, correctly,
## as a clock that could not be shared.
##
## The offsets were folded out of WINDOW timestamps, which are `System.nanoTime()`
## in Chirp.kt: CLOCK_MONOTONIC, counting from BOOT. The rave's `t_start` and the
## receiver's `now` were `Time.get_ticks_usec() * 1000`: the same CLOCK_MONOTONIC
## minus the instant the ENGINE started. Two bases, one subtraction, and the
## residual is each phone's own uptime-at-launch — 42 hours on the A22, 7.7
## minutes on the Fold, and the difference between those two is exactly the
## 151,974,710 ms the cue was out by. Every number was measured and none of them
## were on the same clock.
##
## SO THERE IS ONE BASE AND THIS SEAM OWNS IT. Whoever schedules against a
## chirp-measured offset — `ChirpSync`, `RaveDeck` — reads its now from HERE.
##
## READ ONCE, NOT PER FRAME. Both clocks are the same CLOCK_MONOTONIC, so their
## difference is a CONSTANT: one JNI hop at first use pins it, and every later
## call is arithmetic on Godot's own ticks. A per-frame JNI call would pay for a
## number that cannot change.
var _base_ns := 0
var _based := false


## Monotonic nanoseconds ON THE SAME CLOCK THE WINDOWS ARE STAMPED IN. Off a
## phone — no plugin, one clock — it is Godot's own, which is the honest answer
## there rather than a fiction with a plugin's name on it.
func now_nanos() -> int:
	if not _based:
		_based = true
		_base_ns = _measure_base()
	return Time.get_ticks_usec() * 1000 + _base_ns


## THE CONSTANT, MEASURED. Zero means "no plugin, or a plugin too old to answer",
## and zero is exactly right for both: Godot's ticks are then the only clock in
## the building and the lane is self-consistent on them.
##
## A JNISingleton answers `has_method` FALSE for every method it owns (the same
## note `attach` carries about signals), so the road is not "ask whether it is
## there" but "ask, and refuse an answer that cannot be true". `nanoTime` on a
## running Android device is uptime since boot: it is strictly positive and never
## less than the engine's own ticks, because the engine started after the boot.
func _measure_base() -> int:
	if _android == null:
		return 0
	var ticks := Time.get_ticks_usec() * 1000
	var nanos := int(_android.call("chirp_now_nanos"))
	if nanos < ticks:
		_refuse("the plugin will not say what clock it stamps on"
			+ " - the chirp lane falls back to Godot's own", "")
		return 0
	print("chirp: audio clock is %d ms ahead of the engine's" % ((nanos - ticks) / 1_000_000))
	return nanos - ticks


## HOW FAR A WINDOW'S OWN STAMP MAY SIT FROM [now_nanos], in milliseconds, before
## the two are not the same clock at all. A window that has just closed is one
## window long in the past plus a signal hop; five seconds of slack past that is
## generous for a stalled frame and still four orders of magnitude under the
## 152,434,355 ms the field's two bases were apart. PURE, so a test can ask it.
const BASE_SLACK_MS := 5000


static func base_agrees(t0_nanos: int, now_nanos_value: int, window_ms: int) -> bool:
	var behind := (now_nanos_value - t0_nanos) / 1_000_000
	return behind >= -BASE_SLACK_MS and behind <= window_ms + BASE_SLACK_MS


func backend_name() -> String:
	return "android" if available() else "stub"


## THE SWEEP, OUT LOUD. Answers on `chirp_sent`. Returns whether the speaker was
## actually asked; false is never quiet.
func emit_chirp() -> bool:
	if _android == null:
		return _refuse(NO_PLUGIN, "emit")
	_emits += 1
	_android.call("chirp_emit")
	return true


## ONE WINDOW of PCM16 at 48 kHz mono. Answers on `window_captured`. `ms` is
## clamped on both sides of the boundary — here so a desktop test sees the same
## bounds, and again in Chirp.kt so a caller that skips this seam cannot hold
## the microphone open for a minute.
func record_window(ms: int) -> bool:
	var want := clampi(ms, MIN_WINDOW_MS, MAX_WINDOW_MS)
	if want != ms:
		print("chirp: window clamped to ", want, " ms")
	_last_want_ms = want
	if _android == null:
		return _refuse(NO_PLUGIN, "record:%d" % want)
	_android.call("chirp_record_window", want)
	return true


## THE RAVE, Phase 18b. Play the generated four-second beat pattern so its first
## audible beat leaves this speaker `delay_ms` from now on the monotonic clock.
## The pattern is GENERATED on both phones from the same arithmetic, exactly as
## the sweep is - no file crosses the mesh and there is nothing to go stale.
## Answers on `pattern_played`. Refuses loudly off a phone, like every road here.
func play_pattern(delay_ms: int) -> bool:
	var want := maxi(0, delay_ms)
	if _android == null:
		return _refuse(NO_PLUGIN, "pattern:%d" % want)
	_patterns += 1
	_android.call("chirp_play_pattern", want)
	return true


# ── the device law (Phase 18c) ───────────────────────────────────────────────
# THE FAULT THIS EXISTS FOR IS MEASURED, NOT GUESSED. The Fold 4's loopback self
# test: `window rms 0.0017 over 24000 samples`. The microphone was OPEN and
# delivering near-silence while the speaker's playback head demonstrably moved —
# and the workshop's VOICE row said `ear armed · microphone is ON` at the same
# moment. Android 10+ hands capture to the speech-recognition service and gives
# every other AudioRecord client SILENCED frames, which is a buffer of zeros with
# no error on it. The correlator did its job on a window of nothing and reported,
# accurately, that there was no chirp in it.
#
# So the chirp joins the law the rest of this app already lives under
# (`scripts/broker.gd`): the microphone and the speaker are TAKEN before a window
# opens and RELEASED on every road out, and the recognizer is PARKED — destroyed,
# not merely stopped, because Samsung keeps the audio session across a stop —
# before the AudioRecord is asked for a single frame.
#
# A NULL BROKER ALLOWS, exactly as voice_sense.gd's half does: a desktop and a
# test rig run without one and must still be able to drive the whole lane.

## Wired by main.gd, once, at setup. Null everywhere else.
var broker: Object = null
## The screen these holds belong to (broker law 3). Set on every mode change.
var broker_mode := ""
## Do we have the pair right now? A re-take is a no-op, like the broker's own.
var _own := false
var _parks := 0
var _park_fails := 0


## TAKE THE MICROPHONE AND THE SPEAKER, AND PARK THE EAR. Returns
## `{ok, why}` — never a bare bool, because a refusal that cannot say which of
## the three ways it failed is the silence this project outlaws.
func take_devices() -> Dictionary:
	if _own:
		return {"ok": true, "why": ""}
	if broker != null:
		if not bool(broker.call("take", BrokerScript.MIC,
				BrokerScript.HOLDER_CHIRP, broker_mode)):
			return _no_devices(MIC_BUSY)
		# BOTH, and the broker's exclusion rule lets one holder have the pair:
		# a sweep that is emitted and recorded is one measurement, not two lanes
		# fighting. Losing the second releases the first — a half hold is how a
		# leak starts.
		if not bool(broker.call("take", BrokerScript.SPEAKER,
				BrokerScript.HOLDER_CHIRP, broker_mode)):
			broker.call("release", BrokerScript.MIC, BrokerScript.HOLDER_CHIRP)
			return _no_devices(SPEAKER_BUSY)
	if not _park_ear():
		free_devices()
		return _no_devices(PARK_SLOW % PARK_WAIT_MS)
	_own = true
	return {"ok": true, "why": ""}


## GIVE THEM BACK AND LET THE EAR RE-ARM. Idempotent, and safe on a road that
## never took anything: a release by a non-holder is the broker's own no-op.
func free_devices() -> void:
	_own = false
	if _android != null:
		_android.call("ear_resume")
	else:
		_intents.append("unpark")
	if broker == null:
		return
	broker.call("release", BrokerScript.MIC, BrokerScript.HOLDER_CHIRP)
	broker.call("release", BrokerScript.SPEAKER, BrokerScript.HOLDER_CHIRP)


func owns_devices() -> bool:
	return _own


func parks() -> int:
	return _parks


func park_fails() -> int:
	return _park_fails


## THE BOUNDED WAIT. `ear_park()` posts the cancel-and-destroy to the Android UI
## thread and `ear_parked()` answers a volatile flag the UI thread sets when the
## recognizer object is gone; this polls it for at most [PARK_WAIT_MS] and then
## gives up LOUDLY. Off a phone there is no recognizer to park and the intent is
## recorded instead, exactly as every other road here does.
func _park_ear() -> bool:
	if _android == null:
		_intents.append("park")
		return true
	_parks += 1
	_android.call("ear_park")
	var waited := 0
	while waited < PARK_WAIT_MS:
		if bool(_android.call("ear_parked")):
			return true
		OS.delay_msec(PARK_POLL_MS)
		waited += PARK_POLL_MS
	_park_fails += 1
	return false


## A DEVICE REFUSAL. Recorded, remembered and said, like every other refusal in
## this file — and it rides `faulted`, where `ChirpSync.is_emit_fault` will not
## mistake it for a dead speaker, because it is not one.
func _no_devices(why: String) -> Dictionary:
	_refuse(why, "")
	return {"ok": false, "why": why}


## Microphone and speaker down, now. Always allowed, always quiet about it.
func stop() -> void:
	if _android == null:
		_intents.append("stop")
		return
	_android.call("chirp_stop")


## How many samples a window of `ms` holds. Pure arithmetic, so a caller can
## size a buffer without asking a phone.
static func samples_for(ms: int) -> int:
	return RATE * clampi(ms, MIN_WINDOW_MS, MAX_WINDOW_MS) / 1000


## The last window's bytes, or empty. Handed to the correlator and replaced by
## the next window — this seam is not a recording buffer.
func window() -> PackedByteArray:
	return _last_pcm


func last_t0_nanos() -> int:
	return _last_t0


func last_precise() -> bool:
	return _last_precise


func fault() -> String:
	return _fault


func intents() -> Array[String]:
	return _intents.duplicate()


## Everything a panel would print, in one read-only dictionary. NO SAMPLES: a
## state line is a thing that gets logged, and audio does not go in a log.
func state() -> Dictionary:
	return {
		"backend": backend_name(),
		"emits": _emits,
		"patterns": _patterns,
		"windows": _windows,
		"last_t0_nanos": _last_t0,
		"precise": _last_precise,
		"window_bytes": _last_pcm.size(),
		"devices": _own,
		"parks": _parks,
		"park_fails": _park_fails,
		"fault": _fault,
	}


## THE LOUD REFUSAL. Records what was asked, remembers the reason, says it, and
## returns false. Identical in shape to pulse_sense.gd's, on purpose.
func _refuse(why: String, intent: String) -> bool:
	if intent != "":
		_intents.append(intent)
	_fault = why
	return Refusal.refuse_logged("chirp: ", faulted, why)


func _on_chirp_window(pcm: PackedByteArray, t0_nanos: int, precise: bool) -> void:
	_windows += 1
	_last_pcm = pcm
	_last_t0 = t0_nanos
	_last_precise = precise
	if not precise:
		print("chirp: window ", _windows, " has no HAL timestamp — degraded")
	# THE TWO CLOCKS ARE CHECKED AGAINST EACH OTHER HERE, AT THE ONLY PLACE THAT
	# HOLDS BOTH. A stamp that cannot be an instant on [now_nanos] means the base
	# is wrong, and the field's whole lesson is that a wrong base is SILENT: every
	# offset folded from it is precise, repeatable and useless. It is a fault, not
	# a refusal — the window is still real audio and the round may still measure
	# with it, it is the SCHEDULING that would lie.
	if not base_agrees(t0_nanos, now_nanos(), _last_want_ms):
		_refuse("clock_base_mismatch: a window stamped %d ns came back on a clock"
			% t0_nanos + " reading %d ns - the chirp times are not comparable"
			% now_nanos(), "")
	window_captured.emit(pcm, t0_nanos, precise)


func _on_chirp_sent(t_emit_nanos: int, precise: bool) -> void:
	_last_precise = precise
	chirp_sent.emit(t_emit_nanos, precise)


func _on_chirp_pattern(t_start_nanos: int, precise: bool) -> void:
	if not precise:
		print("chirp: the rave start is a claim, not a measurement")
	pattern_played.emit(t_start_nanos, precise)


func _on_chirp_fault(why: String) -> void:
	_fault = why
	print("chirp: ", why)
	faulted.emit(why)
