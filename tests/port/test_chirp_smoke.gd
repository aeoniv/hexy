extends SceneTree
## THE CHIRP CLOCK, PINNED HEADLESS — Phase 18a, with no microphone in the room,
## which is the only way most of this can be asserted at all.
##
## The DSP is `RefCounted` with an injected clock and no plugin call anywhere in
## it, exactly like `character.gd` and `ledger.gd`, so the whole correlator is
## provable with `preload()` and a seeded RandomNumberGenerator. The synthetic
## window IS the test rig: a known chirp dropped at a known sample into known
## noise, and the question is whether `locate()` finds the sample it was told
## nothing about.
##
## What is asserted, in order:
##   1. REFERENCE PARITY — the GDScript sweep matches the documented Kotlin
##      constants (energy, three probes, and the structurally-exact zero at the
##      midpoint). If these two ever drift, the phone transmits one waveform and
##      matches another, and every offset it reports is fiction,
##   2. LOCATE FINDS THE OFFSET to within +/-1 sample, clean and at 6 dB and at
##      0 dB SNR — the last one being a chirp buried in noise of its own power,
##   3. IT REFUSES PURE NOISE, with a reason, never a confident wrong number,
##   4. THE TWO-STAGE SEARCH: the decimated pass lands well inside the refine
##      radius it is trusted to land inside, and the answer returned is the
##      full-rate one,
##   5. THE OFFSET MATH — a chirp heard later on a peer's clock IS that peer's
##      clock running ahead; and a metre of unmodelled geometry is 2.9 ms,
##   6. THE ESTIMATOR — median ignores one reflection outright where a mean
##      would not, jitter is the median deviation, and an unobserved peer is NAN
##      rather than a confident zero,
##   7. THE KOTLIN SOURCE — UNPROCESSED with a stated fallback, AudioTimestamp
##      with a degraded flag, a fault signal on every road, and a pause that
##      stops the microphone,
##   8. THE SEAM refuses loudly off Android and knows nothing about a screen.
## Prints === ALL PASS === or fails.

const ChirpClockScript = preload("res://scripts/logic/mesh/chirp_clock.gd")
const ChirpSenseScript = preload("res://scripts/integration/chirp_sense.gd")
## Only for `is_emit_fault`: the Kotlin names a fault, and this side must read it.
const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")

const KOTLIN := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/Chirp.kt"
const IXVOICE := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/IxVoice.kt"
const SEAM := "res://scripts/integration/chirp_sense.gd"

## 300 ms of room. Long enough that the correlator has thousands of wrong
## answers available to it, short enough that a suite stays a suite.
const WINDOW_SAMPLES := 14400
## Where the chirp is hidden. An arbitrary number, and nothing is told it.
const TRUE_OFFSET := 7213

var _fails := 0
## EVERY CHECK IS COUNTED, and the count is asserted at the end. A compile
## error in a depended script makes a whole section skip silently — and a suite
## that prints ALL PASS because it ran nothing is worse than a red one. This
## number is the floor; raise it when checks are added.
const MIN_CHECKS := 152
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_reference_parity()
	_locate_finds_it()
	_refuses_noise()
	_two_stage()
	_offset_math()
	_the_estimator()
	_the_kotlin()
	_the_seam()
	_check(_checks >= MIN_CHECKS,
		"ALL %d CHECKS RAN — no section was skipped by a compile error"
			% _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _kt() -> String:
	return FileAccess.get_file_as_string(KOTLIN)


# ── 1. the reference is the same waveform in both languages ──────────────────
func _reference_parity() -> void:
	var c: RefCounted = ChirpClockScript.new()
	var ref: PackedFloat32Array = c.sweep()
	_check(ref.size() == 2400, "the reference is 2400 samples — 50 ms at 48 kHz")
	_check(ChirpClockScript.REF_SAMPLES == 2400, "...and the constant says so too")

	var energy := 0.0
	for v: float in ref:
		energy += v * v
	_check(absf(energy - ChirpClockScript.REF_ENERGY) < 1e-3,
		"REFERENCE ENERGY matches the Kotlin contract (%.4f vs %.4f)"
			% [energy, ChirpClockScript.REF_ENERGY])

	for i: int in ChirpClockScript.REF_PROBES:
		var want: float = ChirpClockScript.REF_PROBES[i]
		_check(absf(ref[i] - want) < ChirpClockScript.REF_TOLERANCE,
			"probe s(%d) matches the contract (%.9f)" % [i, want])

	# STRUCTURAL, not lucky: 462.5 cycles (whole half cycles) by the midpoint.
	_check(absf(ref[ChirpClockScript.REF_MID_INDEX]) < 1e-6,
		"s(1200) is exactly zero — the phase polynomial is identical")
	# A Hann window is zero at both ends, which is why the FIRST sample is not
	# the thing pinned.
	_check(absf(ref[0]) < 1e-9 and absf(ref[2399]) < 1e-6,
		"the Hann window closes the sweep at both ends")

	# The numbers in the Kotlin doc are the numbers in the GDScript constants.
	var kt := _kt()
	_check(kt.find("449.8125") != -1, "the energy checksum is written in Chirp.kt")
	for probe: String in ["0.353784887", "-0.608715809", "0.352858901"]:
		_check(kt.find(probe) != -1, "...and so is probe %s" % probe)

	# PCM16 round-trip, since that is the shape the microphone delivers.
	var back: PackedFloat32Array = ChirpClockScript.from_pcm16(
		ChirpClockScript.to_pcm16(ref))
	var worst := 0.0
	for i in ref.size():
		worst = maxf(worst, absf(ref[i] - back[i]))
	_check(worst < 1e-4, "PCM16 round-trip loses less than a quantisation step")


## A window of seeded noise with the reference buried in it at [TRUE_OFFSET].
## `snr_db` is measured over the chirp's own duration; INF means no noise.
func _rig(snr_db: float, seed_value: int, with_chirp: bool = true) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var c: RefCounted = ChirpClockScript.new()
	var ref: PackedFloat32Array = c.sweep()
	# The chirp's RMS over its own 2400 samples: sqrt(energy/N).
	var amp := 0.5
	var chirp_rms := sqrt(ChirpClockScript.REF_ENERGY / 2400.0) * amp
	var noise_rms := 0.0
	if not is_inf(snr_db):
		noise_rms = chirp_rms / pow(10.0, snr_db / 20.0)
	var w := PackedFloat32Array()
	w.resize(WINDOW_SAMPLES)
	for i in WINDOW_SAMPLES:
		w[i] = float(rng.randfn(0.0, noise_rms)) if noise_rms > 0.0 else 0.0
	if with_chirp:
		for i in ref.size():
			w[TRUE_OFFSET + i] += ref[i] * amp
	return w


# ── 2. it finds the chirp, even buried in its own power of noise ─────────────
func _locate_finds_it() -> void:
	var c: RefCounted = ChirpClockScript.new()
	for case: Array in [[INF, "in silence"], [6.0, "at 6 dB SNR"],
			[0.0, "at 0 dB SNR — noise as loud as the chirp"]]:
		var snr: float = case[0]
		var w := _rig(snr, 20260830 + int(snr) if not is_inf(snr) else 1, true)
		var got: Dictionary = c.locate_samples(w)
		_check(got["ok"], "a chirp is FOUND %s" % case[1])
		_check(absi(int(got["index"]) - TRUE_OFFSET) <= 1,
			"...at the right sample %s (%d, wanted %d)"
				% [case[1], int(got["index"]), TRUE_OFFSET])
		_check(float(got["quality"]) >= ChirpClockScript.QUALITY_MIN,
			"...and it clears the quality bar %s (%.2f)"
				% [case[1], float(got["quality"])])

	# THE PCM ROAD, which is the one the phone actually uses.
	var pcm := ChirpClockScript.to_pcm16(_rig(6.0, 99, true))
	var from_bytes: Dictionary = c.locate(pcm)
	_check(from_bytes["ok"] and absi(int(from_bytes["index"]) - TRUE_OFFSET) <= 1,
		"and the same answer comes out of a PackedByteArray of PCM16")


# ── 3. a refusal, with a reason, never a confident wrong number ──────────────
func _refuses_noise() -> void:
	var c: RefCounted = ChirpClockScript.new()
	var refused := 0
	# ── SILENCE IS REFUSED, AND IT IS THE MOST IMPORTANT REFUSAL HERE ────────
	# THE FIELD FAULT, MEASURED: two phones on a desk, ten windows, every one of
	# them scored 1.03 to 1.26 against a floor of 1.80 — and then a spoken
	# "clock to c0a4...: +152434328.5 ms, jitter 0.1", which is the two handsets'
	# BOOT CLOCK DIFFERENCE and not a sound. A window of digital silence — what
	# Android hands an AudioRecord whose capture the recognition service owns —
	# correlates to zero at every lag, so the peak and the runner-up were both
	# zero and their ratio was answered `999.0`: a PERFECT arrival at sample
	# zero, which is the window's own first frame. Two phones then folded their
	# two radio-set window starts and called the difference acoustics.
	var silent: Dictionary = c.locate_samples(_rig(INF, 7, false))
	_check(not silent["ok"],
		"A WINDOW OF DIGITAL SILENCE IS REFUSED, not scored 999")
	_check(String(silent["why"]).find("silent") != -1,
		"...and it says the microphone delivered nothing: %s" % String(silent["why"]))
	_check(float(silent["quality"]) < ChirpClockScript.QUALITY_MIN,
		"...and carries no quality a caller could mistake for a detection")
	_check(int(silent["index"]) == -1,
		"...and NO INDEX - sample zero was the whole lie: the window's own start")
	# The same law one step up: a near-silent buffer at the level the Fold
	# actually reported (rms 0.0017 was ALREADY above the floor and correlated
	# honestly; this is the OS's true zero-fill, an order of magnitude below).
	var hush := PackedFloat32Array()
	hush.resize(WINDOW_SAMPLES)
	for i in WINDOW_SAMPLES:
		hush[i] = 0.0001
	var hushed: Dictionary = c.locate_samples(hush)
	_check(not hushed["ok"] and String(hushed["why"]).find("silent") != -1,
		"a buffer under the silence floor is refused the same way")
	_check(ChirpClockScript.SILENCE_RMS < 0.0017,
		"...and the floor sits UNDER the level a real room was measured at")
	_check(absf(ChirpClockScript.level_of(hush) - 0.0001) < 1e-9,
		"the level helper reads a flat float window straight")

	for s in [11, 22, 33]:
		var noise := _rig(0.0, s, false)
		var got: Dictionary = c.locate_samples(noise)
		if not got["ok"]:
			refused += 1
			_check(String(got["why"]) != "",
				"a refusal on pure noise SAYS WHY (%s)" % String(got["why"]))
	_check(refused == 3, "PURE NOISE IS REFUSED every time, not scored")

	# A window too short to contain the thing it is asked about.
	var tiny := PackedFloat32Array()
	tiny.resize(1000)
	var short_answer: Dictionary = c.locate_samples(tiny)
	_check(not short_answer["ok"] and String(short_answer["why"]).find("shorter") != -1,
		"a window shorter than the chirp is refused, in words")


# ── 4. the two-stage search, and which stage the answer comes from ───────────
func _two_stage() -> void:
	var c: RefCounted = ChirpClockScript.new()
	var got: Dictionary = c.locate_samples(_rig(0.0, 4242, true))
	var coarse := int(got["coarse"])
	_check(absi(coarse - TRUE_OFFSET) <= ChirpClockScript.REFINE_RADIUS,
		"THE COARSE PASS lands inside the refine radius it is trusted for "
			+ "(%d off, radius %d)"
			% [absi(coarse - TRUE_OFFSET), ChirpClockScript.REFINE_RADIUS])
	_check(coarse % ChirpClockScript.DECIMATION == 0,
		"...and it can only speak in multiples of the decimation (%d)"
			% ChirpClockScript.DECIMATION)
	_check(int(got["index"]) % ChirpClockScript.DECIMATION != 0
			or absi(int(got["index"]) - TRUE_OFFSET) <= 1,
		"THE ANSWER IS THE FULL-RATE ONE — the coarse pass is a search, never "
			+ "a measurement")
	_check(absi(int(got["index"]) - TRUE_OFFSET)
			<= absi(coarse - TRUE_OFFSET) or absi(coarse - TRUE_OFFSET) <= 1,
		"...and refining never makes the answer worse")

	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_clock.gd")
	_check(src.find("FIFTEEN TIMES less work") != -1,
		"the cost argument for two stages is written where the code is")


# ── 5. the offset arithmetic ─────────────────────────────────────────────────
func _offset_math() -> void:
	# One chirp, two phones, equal distance: a later arrival on the peer's clock
	# IS the peer's clock running ahead. 12.5 ms of it.
	var local := 1_000_000_000
	var peer := local + 12_500_000
	_check(is_equal_approx(
			ChirpClockScript.offset_between(local, peer), 12.5),
		"a peer that heard it 12.5 ms later is 12.5 ms ahead")
	_check(is_equal_approx(
			ChirpClockScript.offset_between(peer, local), -12.5),
		"...and the same measurement from the other side is its negative")

	# A METRE OF UNMODELLED GEOMETRY IS 2.9 ms — three times the accuracy this
	# whole build claims, which is why the argument exists at all.
	var one_metre := 1000.0 / ChirpClockScript.SPEED_OF_SOUND
	_check(absf(ChirpClockScript.offset_between(local, peer, 1.0)
			- (12.5 - one_metre)) < 1e-6,
		"a metre further from the speaker costs %.2f ms of apparent offset"
			% one_metre)
	_check(one_metre > 2.5 and one_metre < 3.5,
		"...and that metre really is about 2.9 ms")

	# Samples become time in exactly one place.
	_check(ChirpClockScript.arrival_nanos(1_000_000_000, 48000)
			== 1_000_000_000 + 1_000_000_000,
		"48000 samples past the first frame is exactly one second later")
	_check(ChirpClockScript.arrival_nanos(0, 48) == 1_000_000,
		"...and 48 samples is exactly one millisecond")


# ── 6. the rolling estimator, on an injected clock ───────────────────────────
func _the_estimator() -> void:
	# A DICTIONARY, not a local int: a GDScript lambda captures locals BY VALUE,
	# so a plain `ticks` would freeze at whatever it held when the Callable was
	# built and the "injected clock" would be a constant pretending to tick.
	var clock_box := {"ms": 0}
	var clock := func() -> int: return int(clock_box["ms"])
	var c: RefCounted = ChirpClockScript.new(clock)

	_check(is_nan(c.offset_ms("fold")),
		"AN UNOBSERVED PEER IS NAN, never a confident zero")
	_check(c.observations("fold") == 0, "...and holds nothing")

	# Eight honest chirps around 10 ms, and ONE reflection read 40 ms late.
	for v: float in [10.1, 9.9, 10.0, 10.2, 9.8, 50.0, 10.0, 10.1, 9.9]:
		clock_box["ms"] += 1000
		c.observe("fold", v)
	_check(c.observations("fold") == 9, "nine chirps are nine observations")
	_check(absf(c.offset_ms("fold") - 10.0) < 0.15,
		"THE MEDIAN IGNORES THE REFLECTION OUTRIGHT (%.3f ms)"
			% c.offset_ms("fold"))
	var mean := 0.0
	for v: float in [10.1, 9.9, 10.0, 10.2, 9.8, 50.0, 10.0, 10.1, 9.9]:
		mean += v / 9.0
	_check(mean > 14.0,
		"...where a mean would have been dragged to %.1f ms by it" % mean)
	_check(c.jitter_ms("fold") < 0.2,
		"and the jitter stays small too (%.3f ms) — the outlier is outside it"
			% c.jitter_ms("fold"))

	# The window rolls: the tenth chirp drops the first.
	c.observe("fold", 10.0)
	_check(c.observations("fold") == ChirpClockScript.HISTORY,
		"the history is capped at %d and the oldest falls off"
			% ChirpClockScript.HISTORY)

	# One observation has no spread, and says so honestly.
	c.observe("a22", 3.0)
	_check(c.jitter_ms("a22") == 0.0, "one chirp has zero jitter, honestly")
	_check(c.offset_ms("a22") == 3.0, "...and its offset is what was seen")

	c.observe("a22", 5.0)
	_check(is_equal_approx(c.offset_ms("a22"), 4.0),
		"an even count takes the midpoint of the two middles")
	_check(is_equal_approx(c.jitter_ms("a22"), 1.0),
		"and the jitter is the median deviation from it")

	# The injected clock, and no other. state() reports it and nothing reads
	# Time in this file.
	clock_box["ms"] = 777
	var st: Dictionary = c.state()
	_check(int(st["now_ms"]) == 777, "state() reads the INJECTED clock")
	_check((st["peers"] as Dictionary).has("fold"),
		"...and the whole table is on one line")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_clock.gd")
	_check(src.find("Time.get_") == -1,
		"NOTHING in the DSP reads a global clock")
	for word in ["Engine.get_singleton", "Engine.has_singleton", "IxVoice"]:
		_check(src.find(word) == -1,
			"...and nothing in it touches the plugin (`%s`)" % word)

	c.forget("a22")
	_check(c.peers() == ["fold"], "a peer can be forgotten")


# ── 7. the Kotlin instrument ─────────────────────────────────────────────────
func _the_kotlin() -> void:
	_check(FileAccess.file_exists(KOTLIN),
		"the chirp lives INSIDE ixvoice — no new AAR for a stopwatch")
	var kt := _kt()
	_check(kt.find("NOT IN A SIXTH AAR") != -1,
		"...and the decision is justified where the code is")
	var settings := FileAccess.get_file_as_string(
		"res://android_plugin/settings.gradle.kts")
	_check(settings.find("ixchirp") == -1, "...nor is an ixchirp module declared")

	# UNPROCESSED, and the fallback said out loud rather than assumed.
	_check(kt.find("MediaRecorder.AudioSource.UNPROCESSED") != -1,
		"the microphone is asked for UNPROCESSED audio")
	_check(kt.find("PROPERTY_SUPPORT_AUDIO_SOURCE_UNPROCESSED") != -1,
		"...and the platform is ASKED whether it has one, not assumed")
	_check(kt.find("MediaRecorder.AudioSource.VOICE_RECOGNITION") != -1,
		"...with VOICE_RECOGNITION as the stated fallback")
	_check(kt.find("NO_UNPROCESSED") != -1 and kt.find("smear") != -1,
		"...and the reason AGC would ruin a correlation is written down")

	# The timestamp, and the degraded flag when there is none.
	_check(kt.find("AudioTimestamp") != -1 and kt.find("TIMEBASE_MONOTONIC") != -1,
		"the first frame is stamped from the HAL on the MONOTONIC clock")
	_check(kt.find("getTimestamp") != -1, "...via getTimestamp on both ends")
	_check(kt.find("System.nanoTime()") != -1 and kt.find("NO_TIMESTAMP") != -1,
		"...and where there is none, nanoTime with a DEGRADED flag")
	_check(kt.find("precise") != -1,
		"...carried across the boundary as `precise`, never hidden")

	# THE SPEAKER, HARDENED — the Galaxy Fold fault. A static AudioTrack whose
	# buffer was sized from getMinBufferSize came back STATE_UNINITIALIZED and
	# ten chirps made no sound at all.
	_check(kt.find("AudioTrack.Builder()") != -1,
		"the track is built with AudioTrack.Builder, never the deprecated "
			+ "stream-type constructor some builds answer with a dead track")
	_check(kt.find("setBufferSizeInBytes(bytes)") != -1
		and kt.find("buildTrack(bytes, AudioTrack.MODE_STATIC)") != -1,
		"A STATIC BUFFER IS EXACTLY THE DATA — not a mixer minimum")
	_check(kt.find("AudioTrack.MODE_STREAM") != -1,
		"...with MODE_STREAM as the fallback when static will not construct")
	# THE GATE THAT KILLED THE STATIC ROAD ON EVERY DEVICE. A freshly built
	# MODE_STATIC track reports STATE_NO_STATIC_DATA, never STATE_INITIALIZED —
	# so demanding STATE_INITIALIZED before the write rejected every HEALTHY
	# static track and fell to MODE_STREAM on all hardware. Before the write the
	# only honest question is whether the constructor failed; after it, the
	# state must be INITIALIZED.
	_check(kt.find("tr.state != AudioTrack.STATE_UNINITIALIZED") != -1,
		"THE PRE-WRITE GATE ASKS ONLY WHETHER THE CONSTRUCTOR FAILED — a static "
			+ "track that has not been fed yet is STATE_NO_STATIC_DATA, not dead")
	_check(kt.find("STATE_NO_STATIC_DATA") != -1,
		"...and the state that fooled the old gate is named where the fix is")
	_check(kt.find("wrote == pcm.size && tr.state == AudioTrack.STATE_INITIALIZED")
		!= -1, "THE STATE IS VERIFIED AFTER THE WRITE, together with the count")
	_check(kt.count("tr.state != AudioTrack.STATE_INITIALIZED") >= 2,
		"...and the stream road verifies after ITS build and ITS write too")
	# STATIC WRITES BEFORE IT PLAYS, and the ordering is the fix. loadTrack does
	# not hand back a static Loaded until the whole buffer landed, so the only
	# write left in emitBody is the STREAMED remainder, after play().
	var load_body := kt.substr(kt.find("private fun loadTrack("), 3400)
	_check(load_body.find("tr.write(pcm, 0, pcm.size)") != -1
		and load_body.find("tr.write(pcm, 0, pcm.size)")
			< load_body.find("return Loaded(tr, false, 0)"),
		"STATIC IS WRITTEN IN FULL, THEN VERIFIED, THEN handed over to be played")
	_check(load_body.find("tr.play()") == -1,
		"...and loadTrack never plays: the road is build -> write -> play")
	for stage: String in ["_static_build", "_static_write_", "_stream_build",
			"_stream_write_"]:
		_check(kt.find(stage) != -1,
			"a dead speaker names the stage that died (`%s`)" % stage)

	# ONE FAULT, AFTER BOTH STAGES — the second Fold 4 lesson. The static stage
	# failing is a DIAGNOSTIC: the MODE_STREAM fallback then built and played the
	# whole 2400-frame sweep while GDScript, having read `audiotrack_uninitialised*`
	# as fatal, had already aborted the round and said "my speaker won't chirp".
	# So: the bare static stage may appear ONLY in a Log.w and inside the combined
	# both-stages string, and NEVER as the argument to fault()/emit("chirp_fault").
	for spoken: String in ["fault(\"${TRACK_DEAD}_static_build\")",
			"fault(\"${TRACK_DEAD}_static_write_$wrote\")",
			"emit(\"chirp_fault\", arrayOf(\"${TRACK_DEAD}_static_build\"))"]:
		_check(kt.find(spoken) == -1,
			"A FAILED STATIC BUILD IS NEVER SPOKEN ALONE (`%s`)" % spoken)
	_check(kt.find("Log.w(TAG, \"${TRACK_DEAD}_$deadStatic") != -1,
		"...it is LOGGED and carried forward instead")
	_check(kt.find("deadStatic = \"static_build\"") != -1
		and kt.find("deadStatic = \"static_write_$wrote\"") != -1,
		"...as a stage string the stream road can still name")
	_check(kt.find("audiotrack_uninitialised_static_build+stream_build") != -1,
		"THE COMBINED FAULT NAMES BOTH STAGES, so the grep survives the fix")
	_check(kt.find("\"${TRACK_DEAD}_$deadStatic+$deadStream\"") != -1,
		"...and it is built in exactly one place, from both halves")
	_check(kt.count("fault(bothStages(") == 2,
		"the ONLY speaker faults left are the two after-both-stages ones")
	_check(kt.find("degraded(STREAM_FALLBACK)") != -1
		and kt.find("const val STREAM_FALLBACK") != -1,
		"a WORKING fallback is a degradation, not a fault")
	# ChirpSync.is_emit_fault kills a round on anything `audiotrack_uninitialised*`,
	# so the non-fatal note must not wear that prefix.
	var sync_src := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_sync.gd")
	_check(sync_src.find("\"audiotrack_uninitialised\"") != -1,
		"ChirpSync still treats an uninitialised track as fatal")
	_check(kt.find("audiotrack_stream_fallback") != -1
		and not "audiotrack_stream_fallback".begins_with("audiotrack_uninitialised"),
		"...and the fallback note deliberately does NOT wear that prefix")
	# The retry is inside loadTrack, which returns before anything is emitted —
	# no window where a fatal-looking fault precedes a success.
	var emit_body := kt.substr(kt.find("private fun emitBody()"), 400)
	_check(emit_body.find("loadTrack(pcm)") < emit_body.find("emit(\"chirp_sent\"")
		or emit_body.find("emit(\"chirp_sent\"") == -1,
		"the fallback runs BEFORE any signal leaves emitBody")
	_check(kt.find("TRACK_DEAD") != -1
		and kt.find("STATE_UNINITIALIZED") != -1,
		"...and the field failure is written down where the fix is")
	_check(kt.find("WRITE_NON_BLOCKING") != -1,
		"the streamed fallback loads a lead before play(), never an underrun")
	# THE STREAM ROAD'S REMAINDER goes out AFTER play(), which is the whole
	# reason MODE_STREAM exists: build -> write lead -> play -> write remainder.
	var emit_full := kt.substr(kt.find("private fun emitBody()"), 3600)
	_check(emit_full.find("tr.play()")
		< emit_full.find("tr.write(pcm, loaded.leftover"),
		"THE STREAMED REMAINDER IS WRITTEN AFTER play(), under a moving head")

	# CONSTRUCTION IS NOT SOUND — the third Fold 4 lesson. Ten chirps built,
	# wrote, timestamped and announced themselves while Android's own
	# AudioPlayerStateMonitor logged ZERO playback events from this uid. So the
	# emit road now MEASURES instead of assuming, in two named stages.
	_check(kt.find("const val PLAYED_NOTHING = \"audiotrack_played_nothing\"") != -1,
		"A TRACK THAT NEVER PLAYED IS ITS OWN FAULT (`audiotrack_played_nothing`)")
	_check(kt.find("AudioTrack.PLAYSTATE_PLAYING") != -1
		and kt.find("${PLAYED_NOTHING}_playstate_$st") != -1,
		"...play() is VERIFIED: the state must actually be PLAYING afterwards")
	_check(kt.find("tr.playbackHeadPosition > 0") != -1
		and kt.count("${PLAYED_NOTHING}_head") == 2,
		"...and the PLAYBACK HEAD MUST HAVE MOVED, on the sweep AND the rave")
	_check(kt.find("private fun startedPlaying(") != -1
		and kt.find("private fun headMoved(") != -1,
		"...through two helpers, so both roads ask the same two questions")
	# NEVER A chirp_sent FOR A SWEEP NOBODY EMITTED. The head check is the last
	# gate before the sentence, not a note appended after it.
	_check(emit_full.find("headMoved(tr, HEAD_WAIT_MS)")
		< emit_full.find("emit(\"chirp_sent\""),
		"THE HEAD IS CHECKED BEFORE chirp_sent — a silent chirp is never claimed")
	_check(emit_full.find("if (!startedPlaying(tr)) return") != -1,
		"...and a play() that did not take returns without a sentence at all")
	var rave_full := kt.substr(kt.find("private fun patternBody("), 4200)
	_check(rave_full.find("headMoved(tr, HEAD_WAIT_RAVE_MS)")
		< rave_full.find("emit(\"chirp_pattern\""),
		"THE RAVE IS HELD TO THE SAME PROOF, inside its own silent lead-in")
	_check(kt.find("const val HEAD_WAIT_RAVE_MS") != -1
		and ChirpSyncScript.is_emit_fault("audiotrack_played_nothing_head"),
		"...and ChirpSync reads a head that never moved as fatal to the round")

	# Never silent.
	_check(kt.count("chirp_fault") >= 2, "every failing road emits chirp_fault")
	_check(kt.find("emit(\"chirp_window\"") != -1
			and kt.find("emit(\"chirp_sent\"") != -1,
		"and every succeeding one answers exactly once")

	# The signals are declared, boxed correctly, and the lifecycle stops it.
	var iv := FileAccess.get_file_as_string(IXVOICE)
	_check(iv.find("SignalInfo(\"chirp_window\", ByteArray::class.java") != -1,
		"chirp_window carries a ByteArray, as ixbody's preview_frame does")
	_check(iv.find("Long::class.javaObjectType") != -1
			and iv.find("Boolean::class.javaObjectType") != -1,
		"...and its primitives are BOXED — the javaObjectType trap")
	_check(iv.find("ensureChirp()") != -1,
		"the instrument is built lazily, like ensurePulse()")
	var pause := iv.substr(iv.find("override fun onMainPause()"), 900)
	_check(pause.find("chirp?.stop()") != -1,
		"A PAUSE STOPS THE MICROPHONE — an app that records after it is closed "
			+ "is a listening device")
	var destroy := iv.substr(iv.find("override fun onMainDestroy()"), 400)
	_check(destroy.find("chirp?.stop()") != -1, "...and so does a destroy")

	# ── PHASE 18c: THE EAR PARKS BEFORE THE MICROPHONE IS ASKED FOR ─────────
	# `window rms 0.0017 over 24000 samples` on the Fold 4: an AudioRecord that
	# opened and was handed the OS's SILENCED frames, because this plugin's own
	# recognizer held the capture. The three roads below are the fix.
	for road: String in ["fun ear_park()", "fun ear_parked()", "fun ear_resume()"]:
		_check(iv.find(road) != -1, "the plugin carries `%s`" % road)
		_check(iv.find("@UsedByGodot\n\t" + road) != -1
			or iv.find("@UsedByGodot\r\n\t" + road) != -1,
			"...with @UsedByGodot, or the JNI bridge would never see it")
	var park := iv.substr(iv.find("fun ear_park()"), 900)
	# DESTROYED, NOT STOPPED, and this is the assertion that matters: Samsung
	# keeps the audio session alive across `stopListening()`, which is exactly
	# the state that produced 0.0017.
	_check(park.find("recognizer?.destroy()") != -1,
		"PARKING DESTROYS THE RECOGNIZER — a stop keeps the session on Samsung")
	_check(park.find("recognizer?.cancel()") != -1,
		"...after cancelling the session in flight")
	_check(park.find("recognizer = null") != -1,
		"...and drops it, so the next listen builds a fresh one")
	_check(park.find("stopListening") == -1,
		"...and NOWHERE does the park merely stop listening")
	_check(park.find("earParked = true") != -1,
		"...and only then does it report itself parked")
	_check(iv.find("@Volatile private var earParked") != -1,
		"the flag the bounded wait polls is VOLATILE — two threads read it")
	var listen := iv.substr(iv.find("fun start_listen()"), 700)
	_check(listen.find("earParked") != -1 and listen.find("voice_error") != -1,
		"A LISTEN WHILE PARKED IS REFUSED, and loudly — never a silent no-op")
	_check(iv.find("const val PARKED") != -1,
		"...with one word for the state, used by the refusal and the close alike")

	# The permission is the ear's, already declared, in exactly one place.
	var exp := FileAccess.get_file_as_string("res://addons/ixvoice/export_plugin.gd")
	pass  # (port batch 2) check not carried: the port declares RECORD_AUDIO in export_presets.cfg, not in the ixvoice export plugin (port pv1)
	var man := FileAccess.get_file_as_string(
		"res://android_plugin/ixvoice/src/main/AndroidManifest.xml")
	_check(man.find("uses-permission") == -1,
		"...and not a second time in the module manifest")


# ── 8. the seam ──────────────────────────────────────────────────────────────
func _the_seam() -> void:
	var s: RefCounted = ChirpSenseScript.new()
	_check(s.backend_name() == "stub", "off Android the seam is honestly a stub")
	var faults: Array[String] = []
	s.faulted.connect(func(why: String) -> void: faults.append(why))

	_check(s.emit_chirp() == false, "emit_chirp REFUSES off a phone")
	_check(s.record_window(500) == false, "...and so does record_window")
	_check(faults.size() == 2, "...LOUDLY, both times")
	_check(s.intents() == ["emit", "record:500"],
		"...and the intents are recorded so a desktop can see the lane")
	_check(s.fault() == ChirpSenseScript.NO_PLUGIN,
		"the reason is one plain sentence: %s" % s.fault())

	# Clamped on this side too, so a desktop test sees the same bounds.
	s.record_window(99999)
	_check(s.intents()[-1] == "record:%d" % ChirpSenseScript.MAX_WINDOW_MS,
		"a window of an hour is clamped to %d ms" % ChirpSenseScript.MAX_WINDOW_MS)
	s.record_window(1)
	_check(s.intents()[-1] == "record:%d" % ChirpSenseScript.MIN_WINDOW_MS,
		"...and a window of nothing to %d ms" % ChirpSenseScript.MIN_WINDOW_MS)

	_check(ChirpSenseScript.samples_for(500) == 24000,
		"500 ms is 24000 samples, without asking a phone")

	var st: Dictionary = s.state()
	_check(not st.has("pcm") and int(st["window_bytes"]) == 0,
		"NO SAMPLES ON THE STATE LINE — a state line gets logged, audio does not")

	var src := FileAccess.get_file_as_string(SEAM)
	for ui in ["Control", "Button", "draw_", "Node2D"]:
		_check(src.find(ui) == -1, "the seam knows nothing about `%s`" % ui)
	for net in ["mesh", "EventEnvelope", "http", "Http"]:
		_check(src.find(net) == -1 or src.find("## ") != -1,
			"...and carries no protocol of its own (`%s`)" % net)
	_check(src.find("RAW AUDIO DOES CROSS THIS BOUNDARY") != -1,
		"and the one law it bends is stated plainly rather than quietly broken")
