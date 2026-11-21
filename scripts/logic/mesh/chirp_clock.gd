class_name ChirpClock
extends RefCounted
## THE CHIRP CLOCK — a shared millisecond, built out of air. Phase 18a.
##
## Two phones on a mesh have two crystals and no common now. Every swarm
## workload that means "at the same moment" — speakers in phase, mocap frames
## that line up, TDOA, synced shutters — needs one number first: how far apart
## the two clocks are. This file is the instrument that measures it, using the
## only channel both phones already share and that travels at a speed they both
## know: the room's air.
##
## ONE PHONE EMITS a known 50 ms sweep. EVERY phone — the emitter included —
## records a window and stamps its FIRST FRAME on its own monotonic clock.
## Correlating the window against the same sweep, generated from arithmetic,
## gives the arrival sample; first-frame time plus arrival sample is the arrival
## instant. Two arrival instants of the SAME chirp on two clocks differ by the
## clock offset plus the difference in flight time, and flight time is
## geometry — so with the geometry known (or equal), the difference IS the
## offset.
##
## PURE. NO PLUGIN CALLS LIVE HERE. Samples come in as a PackedByteArray and
## times come in as integers; the clock is injected. That is what lets the whole
## DSP be proven headless in `tests/chirp_smoke.gd` with a synthetic noisy
## window and no microphone in the room. The microphone and the speaker are
## `Chirp.kt` behind `scripts/voice/chirp_sense.gd`.
##
## THE PROTOCOL, DOCUMENTED HERE AND NOT YET WIRED. The intended shape is:
##
##   1. one phone calls `chirp_sense.emit_chirp()` and, on `chirp_sent`,
##      broadcasts a CHIRP-ANNOUNCE event over the mesh — `{id, t_emit,
##      precise}` — at ttl=1, private-bodied like a geo heartbeat, since it
##      settles a question between the phones in one room and nobody else's,
##   2. every phone (emitter included) was already recording a window; each runs
##      `locate()` on it, and replies with a CHIRP-ARRIVAL event —
##      `{id, t_arrive, quality}` — again ttl=1,
##   3. the emitter folds each reply through `offset_between()` and
##      `observe()`, and `offset_ms(peer)` / `jitter_ms(peer)` are the table.
##
## THIS PHASE LANDS THE INSTRUMENT ONLY: the Kotlin capture, the DSP, and the
## estimator. NOTHING here is called from `main.gd` and no event kind has been
## added to `event_envelope.gd`. Wiring those two events into the mesh is the
## NEXT step, and it is deliberately separate — a protocol built on a
## correlator nobody has measured is a protocol that fails in a field with no
## way to tell which half lied.
##
## THE REFERENCE CONTRACT. [reference] must produce, sample for sample, what
## `android_plugin/ixvoice/.../Chirp.kt`'s `reference()` produces, because one
## is the waveform in the air and the other is the template it is matched
## against. Both are generated, never shipped as a file, so they cannot drift
## into a stale asset; they are pinned to each other by [REF_ENERGY],
## [REF_PROBES] and [REF_MID_INDEX], asserted in `tests/chirp_smoke.gd`. Change
## one language, and the test tells you about the other.

# ── the reference sweep ──────────────────────────────────────────────────────

## 48 kHz mono. The rate Chirp.kt opens the microphone at, and the only rate
## these constants are true for.
const RATE := 48000
const F0 := 18000.0  # (b176) near-ultrasonic, above music
const F1 := 20000.0
const DURATION_MS := 50
## 2400 samples. Long enough for the correlation peak to stand out of a room,
## short enough that a phone can hold it in a hand without it being a tone.
const REF_SAMPLES := RATE * DURATION_MS / 1000

## THE PARITY CHECKSUMS, mirrored in Chirp.kt's `Contract` doc and asserted in
## `tests/chirp_smoke.gd`. If Kotlin and GDScript ever stop agreeing on the
## waveform, the phone is transmitting one thing and matching another and every
## offset it reports is fiction — so the agreement is pinned by numbers, not by
## a comment asking two files to be nice to each other.
##
## Total energy, sum of s(n)^2 over all 2400 samples. This one is the strong
## check: it is a whole-array integral, so no single sample can be wrong
## without moving it.
const REF_ENERGY := 449.8125
## Three probes spread across the sweep. They land near 0.5 by coincidence of
## the Hann envelope against the sweep's phase, not by design — the point is
## that all three must land there, from the same arithmetic, in both languages.
const REF_PROBES := {600: 0.353784887, 1201: -0.608715809, 1800: 0.352858901}
## A STRUCTURAL FACT, not a measurement: by the midpoint the sweep has completed
## exactly 462.5 cycles (18000*0.025 + 0.5*40000*0.025^2 = 450 + 12.5), whole half cycles, so
## s(1200) is exactly zero. It is the cheapest possible proof that the phase
## polynomial — the part easiest to get subtly wrong in a second language — is
## identical on both sides.
const REF_MID_INDEX := 1200
## Tolerance for the parity assertions: these are float32 on both sides of a
## sin() computed in double, so they agree to about six digits and no further.
const REF_TOLERANCE := 1e-5

# ── correlation ──────────────────────────────────────────────────────────────

## THE TWO-STAGE DESIGN, AND WHY IT IS NOT OPTIONAL.
##
## A naive full-rate correlation of the 2400-sample reference against a 500 ms
## window (24000 samples) is 21600 lags x 2400 multiplies = about 52 MILLION
## multiply-accumulates, in GDScript, per chirp. That is seconds of a frozen
## frame — not a thing that can run while a person holds a phone.
##
## So it runs twice. COARSE: both the window and the reference are decimated 4x
## to 12 kHz by averaging groups of four (the averaging is the anti-alias
## filter — a bare stride would fold the sweep's own 6 kHz top back down onto
## its 2 kHz bottom and corrupt the very peak we are hunting). That is 5400
## lags x 600 = about 3.2 million MACs, ~16x cheaper. FINE: the coarse peak is
## multiplied back by 4 and the FULL-RATE correlation is run over only
## +/-[REFINE_RADIUS] samples around it — 129 lags x 2400 = about 310 thousand
## MACs. Total ~3.5M against ~52M: FIFTEEN TIMES less work.
##
## THE PRECISION ARGUMENT. The number that is returned is the FULL-RATE peak,
## always — the decimated pass is a search, never a measurement, and its answer
## is thrown away the moment it has pointed at a neighbourhood. Its only
## requirement is that it be right to within [REFINE_RADIUS] samples, and a
## decimated peak is accurate to about +/-1 decimated sample (4 full-rate) even
## at poor SNR, so the 64-sample window is a 16x margin over the error it is
## covering. If the true peak somehow fell outside it, the refined peak would
## land on the edge of the search — which is why [locate] rejects an answer
## pinned to its own boundary.
const DECIMATION := 4
const REFINE_RADIUS := 64

## THE GUARD, in full-rate samples. A chirp's autocorrelation is not a spike on
## a flat floor: it has shoulders a few hundred microseconds wide that belong to
## the SAME arrival. The runner-up used for the quality ratio must be looked for
## OUTSIDE those shoulders, or every good detection would score ~1.0 against its
## own skirt and be refused. 240 samples is 5 ms — ten times the shoulder and
## still far short of a second reflection worth confusing it with.
const GUARD_SAMPLES := 240

## THE REFUSAL THRESHOLD. The normalized peak must be this many times the best
## thing outside the guard. On pure noise the peak and the runner-up are drawn
## from the same distribution and the ratio sits near 1.1; a real arrival at
## 0 dB SNR scores well above 2. 1.8 sits in the gap, closer to the noise floor
## than to the signal, so it refuses noise without refusing a hard-won arrival.
## A REFUSAL IS NEVER SILENT: [locate] returns `ok=false` AND a `why`, and the
## caller is the one that says it out loud.
const QUALITY_MIN := 1.8

## THE SILENCE LAW, and it is the most expensive lesson this instrument has
## taught. A window of DIGITAL SILENCE — which is exactly what Android hands an
## AudioRecord whose capture the recognition service owns — correlates to zero at
## every lag. The peak is zero, the runner-up is zero, and the ratio of two zeros
## used to be answered `999.0` by the guard below, so the correlator declared a
## PERFECT arrival at sample zero. Sample zero is the window's first frame, which
## is stamped by the radio handshake and not by any sound at all: two phones then
## folded their two window-start instants and reported the difference of their
## BOOT CLOCKS — 152,434,328.5 ms in the field — with a jitter of 0.1 ms, because
## a radio handshake really is that repeatable. Every number in that verdict was
## precise and none of them had heard anything.
##
## So a window must carry ENERGY before it may carry an arrival, and the peak
## must be a real match rather than the best of nothing:
##   * [SILENCE_RMS] is the floor a window must clear to be looked at at all. The
##     Fold's silenced buffer read 0.0017 and a genuinely quiet room reads about
##     0.002-0.01, so the floor sits an order of magnitude under a real room and
##     still above the OS's zeros. It is a fraction of full scale.
##   * [PEAK_MIN] is the normalized correlation the winner must reach. A sweep at
##     0 dB SNR scores 0.4 and up; noise scores 0.02. 0.05 refuses nothing real.
##   * a runner-up of zero is no longer a licence. If the curve has no
##     competition it is because the curve has no signal, and the answer is a
##     refusal with a reason, not a quality of 999.
const SILENCE_RMS := 0.0004
const PEAK_MIN := 0.05

## Sound, in metres per second, at about 20 C. The one physical constant here.
## A 1 metre error in path difference is 2.9 ms of clock error, which is THREE
## TIMES the accuracy this whole build is for — so [offset_between] takes the
## path difference explicitly and the caller is forced to think about it.
const SPEED_OF_SOUND := 343.0

## How many chirps the rolling estimate keeps per peer. Odd, so the median is a
## real observation rather than an average of two.
const HISTORY := 9

# ── the drift (R2-drift) ─────────────────────────────────────────────────────
#
# A PAIRWISE OFFSET IS A PHOTOGRAPH OF A MOVING THING. Two phone crystals are
# specified to about ±20 ppm and are seen to differ by 10–50 ppm in a pocket, and
# a difference of 20 ppm is 1.2 MILLISECONDS PER MINUTE. The rave start is now
# tight to under a millisecond — and four minutes later the same two speakers are
# five milliseconds apart, which at 120 bpm is an audible flam that nobody
# scheduled. The offset table above answers "how far apart are the clocks"; it has
# no opinion whatsoever about "and how fast is that changing", and the whole
# second half of the problem lives in the missing slope.
#
# SO A SECOND, SLOWER HISTORY. Every time a two-way round LANDS — both legs, the
# flight cancelled, the number `chirp_sync.gd` calls the symmetrized clock — the
# pair books one point here: (offset in ms, the instant it was measured). A
# least-squares line through those points has a slope in milliseconds per second,
# and a millisecond per second is a thousand parts per million. That slope is the
# RATE DIFFERENCE between the two crystals, and it is the number that turns one
# aligned downbeat into an aligned song.
#
# WHY THE BASELINE MUST BE LONG, DERIVED RATHER THAN GUESSED. Each point carries
# the round's own jitter — the field's rounds run about 0.2 ms. Two points a span
# S apart give a slope whose error is roughly jitter·√2 / S ms per second, i.e.
#
#     ppm error ≈ 1000 · 0.2·√2 / S = 283 / S      (S in seconds)
#
# A five-second baseline therefore reports ±57 ppm of pure noise — larger than the
# drift it is trying to measure, and applied as a pitch correction it would make
# the song worse than leaving it alone. Demanding the error stay under ~5 ppm (a
# quarter of a typical crystal difference, and 0.3 ms over a four-minute track)
# gives S ≥ 283/5 ≈ 57 seconds, so the floor is ONE MINUTE and a shorter span is
# REFUSED with a reason rather than answered with noise.

## How many (offset, instant) points a peer's rate history keeps. Eight rounds
## is well over an hour of a party at the cadence a thumb produces them, and the
## slope wants the RECENT crystal, not the one from before the phone warmed up.
const RATE_HISTORY := 8
## Below two points there is no line at all, only a dot.
const RATE_MIN_POINTS := 2
## THE BASELINE FLOOR, in seconds. Derived in the block above from the field's
## own 0.2 ms round jitter and a 5 ppm error budget: 283/5 ≈ 57, rounded up.
const RATE_MIN_SPAN_S := 60.0
## THE SANITY CLAMP, in ppm. Consumer crystals are ±20 ppm parts; ±50 is a hot
## phone in a pocket. Anything past 200 ppm is not a crystal, it is a bad fit —
## one point stamped on the wrong clock base, or a round that folded a reflection —
## and the honest response to bad data is to correct by NOTHING and say so, never
## to bend a song by a number nobody believes.
const RATE_MAX_PPM := 200.0
## The typical round jitter the span floor was derived from, kept as a number so
## the suite can re-derive the threshold rather than trust the comment.
const RATE_JITTER_MS := 0.2

# ── the speaker's own lag (R1) ───────────────────────────────────────────────

## WHAT THIS CLOCK MEASURES IS ARRIVAL AT THE MICROPHONE, AND THAT IS NOT WHEN
## THE SPEAKER MOVED. Between "play this now" and the first sample leaving the
## grille sits an AudioTrack buffer, a mixer, a HAL and an amplifier; between the
## grille and a located sample sits an AudioRecord buffer and its own HAL. Call
## the sum L_self. It is TENS OF MILLISECONDS and it is DIFFERENT ON EVERY
## HANDSET — the two phones this was built for differ by more than the whole
## accuracy the chirp clock claims.
##
## So two phones can share a perfect millisecond and still not clap together: A
## and B schedule the rave at the same MESH instant, and then A's speaker sounds
## L_A later and B's L_B later, and the room hears them L_A − L_B apart.
##
## THE MEASUREMENT COSTS NOTHING EXTRA, because the phone can be both ends of it.
## Play the sweep and record the same phone's own microphone: the time of flight
## across a few centimetres of plastic is under 0.1 ms, which is a tenth of what
## is being measured, so to first order
##
##     L_self = (located arrival instant) − (commanded playback instant)
##
## and that is [loopback_latency_ns], one subtraction, pinned in the suite.
##
## WHY EACH PHONE SUBTRACTING ITS OWN L_self IS THE RIGHT CORRECTION, and why it
## does not matter that L_self also contains the INPUT half. What the room cares
## about is the DIFFERENCE between two emission instants, and if every phone
## starts its schedule L_self early then A emits at (t − L_A + L_A_out) and B at
## (t − L_B + L_B_out), so the residual is (L_A_in − L_B_in): the input halves,
## not the output ones. Input latency is the smaller and far less variable half
## of the pipeline, so subtracting the whole loop turns a tens-of-milliseconds
## disagreement into a few, with ONE measurement and no way to separate the two
## halves acoustically on a single phone. A better instrument would need a second
## phone; this one needs a quiet second.
##
## AND THE SECOND PHONE IS WHAT R2 ADDED — read the paragraph above as the
## MEASUREMENT's argument and `chirp_sync.gd`'s [THE PAIR ALGEBRA] as the
## CORRECTION's, because the field showed the two are not the same argument. Every
## line above still holds: this is L_self, it is the whole loop, and no single
## handset can split it. What does NOT hold is applying it one phone at a time.
## Each phone subtracting its own is a PAIR correction written as two halves that
## cannot see each other, and a room where only one half is applied is a room a
## whole pipeline out of phase — 203 ms and 246 ms, on the two handsets this was
## built for. So the loops are exchanged on the wire and the follower shifts by
## `Loop_sender − Loop_self`, which is that same "input halves" residual and the
## output difference folded into one number nobody has to separate. A pair that
## cannot know both loops now corrects by NOTHING, out loud, rather than by half.
##
## FIVE MEASUREMENTS, MEDIAN OF WHAT PASSED. Same reasoning as [offset_ms]: one
## reflection or one late buffer throws a mean forever and a median not at all.
const CAL_CHIRPS := 5
## BELOW THIS MANY GOOD ONES THERE IS NO ANSWER, only three numbers and a hope. A
## median of two is an average of two, and a calibration that is wrong is worse
## than none — it moves every rave on this phone by a number nobody measured.
const CAL_MIN_GOOD := 3


## ONE LOOPBACK MEASUREMENT, in nanoseconds. `commanded_ns` is when this phone
## asked its own speaker to sound; `arrival_ns` is [arrival_nanos] of where the
## correlator found the sweep in this phone's own capture. Negative is
## impossible physically and is returned as-is rather than clamped, so a caller
## that has mixed two clock bases sees it instead of a plausible zero.
static func loopback_latency_ns(commanded_ns: int, arrival_ns: int) -> int:
	return arrival_ns - commanded_ns


## THE VERDICT OVER A WHOLE CALIBRATION. Returns `{ok, lag_ns, n, why}`; `ok` is
## false with fewer than [CAL_MIN_GOOD] passing measurements and `why` says so,
## because a refusal in this project is never a silent zero.
static func calibration_of(lags_ns: Array) -> Dictionary:
	var n := lags_ns.size()
	if n < CAL_MIN_GOOD:
		return {"ok": false, "lag_ns": 0, "n": n,
			"why": ("only %d of %d chirps came back - I need %d to be sure"
				% [n, CAL_CHIRPS, CAL_MIN_GOOD])}
	return {"ok": true, "lag_ns": int(round(_median(lags_ns))), "n": n, "why": ""}

var _ref: PackedFloat32Array = PackedFloat32Array()
## peer id -> Array[float] of offsets in ms, oldest first, capped at HISTORY.
var _history: Dictionary = {}
## peer id -> Array[Dictionary{ms: float, at_ns: int}], oldest first, capped at
## [RATE_HISTORY]. SEPARATE FROM `_history` ON PURPOSE: that one holds every
## single-chirp fold of one round and is read through a median, and a median has
## no time axis at all. This one holds one point PER LANDED TWO-WAY ROUND, each
## already symmetrized, each stamped — which is the only shape a slope can be
## taken from.
var _rates: Dictionary = {}
## The injected clock, in milliseconds. Nothing here reads Time directly.
var _now_ms: Callable = Callable()


func _init(now_ms: Callable = Callable()) -> void:
	_now_ms = now_ms


## THE SWEEP, generated. NAMED `sweep`, NOT `reference`: RefCounted already has
## a `reference()` of its own that returns a bool, and a subclass that shadows
## it would hand a correlator `true` instead of a waveform — silently, in a
## dynamically-typed call. The Kotlin side keeps the name `reference()` because
## nothing there collides.
## Cached after the first call — it is 2400 floats and it
## never changes, and a correlator that rebuilds it per window is doing the
## transcendental work of a whole chirp for nothing.
func sweep() -> PackedFloat32Array:
	if _ref.size() == REF_SAMPLES:
		return _ref
	# Unqualified, NOT `ChirpClock.build_reference()`: a headless `-s` run has
	# no registered global class table, so the class_name is not an identifier
	# this file can use to reach its own static — and the whole DSP silently
	# fails to compile if it tries. Learned the hard way; do not "tidy" it.
	_ref = build_reference()
	return _ref


## The generator itself, static so a test can call it with no instance and so
## the arithmetic sits in exactly one place. Mirrors Chirp.kt line for line:
##   phi(n) = 2*PI*(F0*t + 0.5*K*t*t),  t = n/RATE, K = (F1-F0)/DURATION_S
##   w(n)   = 0.5*(1 - cos(2*PI*n/(N-1)))            (Hann)
##   s(n)   = w(n) * sin(phi(n))
static func build_reference() -> PackedFloat32Array:
	var n := REF_SAMPLES
	var out := PackedFloat32Array()
	out.resize(n)
	var dur_s := float(DURATION_MS) / 1000.0
	var k := (F1 - F0) / dur_s
	for i in n:
		var t := float(i) / float(RATE)
		var phase := TAU * (F0 * t + 0.5 * k * t * t)
		var w := 0.5 * (1.0 - cos(TAU * float(i) / float(n - 1)))
		out[i] = float(w * sin(phase))
	return out


## PCM16, little-endian, the way the speaker and the microphone carry it. Used
## by the tests to build a synthetic window, and by nothing on the hot path.
static func to_pcm16(samples: PackedFloat32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(samples.size() * 2)
	for i in samples.size():
		# 32767, not 32768: symmetric, and -1.0 cannot wrap. Same as Chirp.kt.
		var v := int(round(clampf(samples[i], -1.0, 1.0) * 32767.0))
		out.encode_s16(i * 2, v)
	return out


## HOW LOUD WAS THIS WINDOW, as one number in 0..1 — the root mean square of the
## PCM16 samples divided by 32768.0.
##
## IT EXISTS TO TELL TWO FAILURES APART, and they are the two the field keeps
## producing. [locate] refusing a window says only "there was no sweep in here",
## which is the same sentence for a room so quiet the microphone never opened
## (rms about 0.000, and the fault is the MICROPHONE) and for a room so loud the
## correlator drowned (rms near 0.3, and the fault is the ROOM or a speaker
## screaming into its own ear). One scalar separates them, it costs one pass over
## the window, and without it a diagnosis is a guess with a decimal point on it.
##
## 32768.0 AND NOT 32767.0 here, unlike [from_pcm16]: this is a level, not a
## waveform, and the negative rail is -32768, so dividing by the full magnitude
## is the number that cannot exceed 1.0. The difference is one part in 32767 and
## nothing reads it that finely — but the bound is worth having exactly.
static func rms(pcm: PackedByteArray) -> float:
	var n := pcm.size() / 2
	if n == 0:
		return 0.0
	var sum := 0.0
	for i in n:
		var v := float(pcm.decode_s16(i * 2)) / 32768.0
		sum += v * v
	return sqrt(sum / float(n))


## THE SAME NUMBER, ON SAMPLES ALREADY IN HAND. [locate_samples] needs the level
## of a float window before it will spend a correlation on it, and converting it
## back to PCM16 to ask [rms] would be a whole allocation to answer a scalar.
static func level_of(x: PackedFloat32Array) -> float:
	var n := x.size()
	if n == 0:
		return 0.0
	var sum := 0.0
	for i in n:
		sum += float(x[i]) * float(x[i])
	return sqrt(sum / float(n))


## Little-endian PCM16 back to floats in -1..1.
static func from_pcm16(pcm: PackedByteArray) -> PackedFloat32Array:
	var n := pcm.size() / 2
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		out[i] = float(pcm.decode_s16(i * 2)) / 32767.0
	return out


# ── finding the chirp ────────────────────────────────────────────────────────

## WHERE IN THIS WINDOW DID THE SWEEP ARRIVE?
##
## Returns, always:
##   ok       bool    whether the answer may be used at all
##   index    int     arrival, in samples from the window's FIRST FRAME
##   peak     float   the normalized correlation there, 0..1
##   quality  float   peak divided by the best correlation outside the guard
##   coarse   int     the decimated pass's own answer, full-rate — diagnostics
##   why      String  empty when ok, the refusal otherwise
##
## `index` is the offset of the reference's FIRST sample. The Hann window makes
## that sample zero, but it is still the right anchor: both phones measure the
## same edge of the same waveform, so a common bias cancels in the difference
## and only a DIFFERING bias would matter.
func locate(pcm16: PackedByteArray) -> Dictionary:
	var window := from_pcm16(pcm16)
	return locate_samples(window)


## The same, on floats already in hand. The test path, and the guts of [locate].
func locate_samples(window: PackedFloat32Array) -> Dictionary:
	var out := {"ok": false, "index": -1, "peak": 0.0, "quality": 0.0,
		"coarse": -1, "why": "", "rms": 0.0}
	var ref := sweep()
	if window.size() < ref.size() + GUARD_SAMPLES:
		out["why"] = "window shorter than the chirp it should contain"
		return out

	# THE SILENCE LAW, FIRST, BEFORE ANY ARITHMETIC IS SPENT ON NOTHING. See
	# [SILENCE_RMS]: a silenced buffer is not a quiet room, and the only honest
	# thing to say about it is that the microphone never delivered anything.
	var level := level_of(window)
	out["rms"] = level
	if level < SILENCE_RMS:
		out["why"] = ("the window is silent (rms %.4f, needs %.4f) - "
			+ "the microphone delivered nothing") % [level, SILENCE_RMS]
		return out

	# ── stage one: coarse, at RATE/DECIMATION ───────────────────────────────
	var dw := _decimate(window)
	var dr := _decimate(ref)
	var coarse := _correlate(dw, dr, 0, dw.size() - dr.size(), true)
	if coarse["index"] < 0:
		out["why"] = "no correlation peak at all"
		return out
	var centre: int = int(coarse["index"]) * DECIMATION
	out["coarse"] = centre

	# ── stage two: fine, at full rate, in a small neighbourhood ─────────────
	var lo := maxi(0, centre - REFINE_RADIUS)
	var hi := mini(window.size() - ref.size(), centre + REFINE_RADIUS)
	if hi < lo:
		out["why"] = "the coarse peak sits past the end of the window"
		return out
	var fine := _correlate(window, ref, lo, hi)
	var idx: int = int(fine["index"])
	if idx < 0:
		out["why"] = "no correlation peak at full rate"
		return out
	# PINNED TO ITS OWN EDGE means the true peak is probably outside the
	# neighbourhood the coarse pass pointed at — an answer we do not trust
	# rather than one we quietly return. Only checked where an edge exists.
	if (idx == lo and lo > 0) or (idx == hi and hi < window.size() - ref.size()):
		out["why"] = "the refined peak is pinned to the edge of its search"
		return out
	out["index"] = idx
	out["peak"] = float(fine["peak"])

	# ── the quality ratio, read off the coarse curve we already paid for ────
	# BOTH NUMBERS COME FROM THE SAME PASS, deliberately. Comparing a full-rate
	# peak against a decimated runner-up would flatter every detection: the box
	# average that decimates also averages noise down, so the two live on
	# different floors and their ratio would measure the decimation as much as
	# the arrival. The coarse curve is already computed, so this costs nothing.
	# A WINNER THAT IS NOT A MATCH IS NOT A WINNER. The normalized peak is a
	# shape agreement in 0..1; noise agrees with a sweep at about 0.02 and a real
	# arrival at 0.4 and up, so anything under [PEAK_MIN] is the best of nothing
	# and must not be handed a quality ratio to flatter it with.
	if float(fine["peak"]) < PEAK_MIN:
		out["why"] = ("no chirp in this window (peak %.3f, needs %.2f)"
			% [float(fine["peak"]), PEAK_MIN])
		return out

	var runner := _runner_up(coarse["curve"], idx / DECIMATION)
	# A RUNNER-UP OF ZERO USED TO BE A LICENCE, AND IT IS THE DOOR THE FIELD'S
	# 152,434,328 ms "clock" WALKED THROUGH. A window of digital silence
	# correlates to zero at every lag, so peak and runner-up were both zero and
	# `999.0` was handed to a window that contained no sound whatsoever — a
	# perfect arrival at sample zero, which is the window's own first frame, and
	# two phones then folded their two RADIO-SET window starts and called the
	# difference of their boot clocks an acoustic measurement.
	#
	# IT IS STILL 999 WHEN IT IS EARNED, and it is earned here because the two
	# gates above have already run: the window carried energy, and the winning
	# lag is a real shape match. A noiseless recording of a real sweep genuinely
	# has no competition, and refusing it would refuse the best window there is.
	var q := 999.0 if runner <= 1e-9 else float(coarse["peak"]) / runner
	out["quality"] = q
	if q < QUALITY_MIN:
		out["why"] = ("no chirp in this window (quality %.2f, needs %.2f)"
			% [q, QUALITY_MIN])
		return out
	out["ok"] = true
	return out


## Arrival as a monotonic nanosecond instant: the window's first-frame stamp
## plus the arrival sample. The one place samples become time.
static func arrival_nanos(t0_nanos: int, index: int) -> int:
	return t0_nanos + (index * 1_000_000_000) / RATE


# ── the offset table ─────────────────────────────────────────────────────────

## HOW FAR AHEAD IS THE PEER'S CLOCK, in milliseconds, from ONE chirp.
##
## Both phones heard the SAME emission, so the emission time cancels and never
## enters the arithmetic — which is the whole reason this works without the
## emitter's clock being trusted:
##
##   peer_arrival - local_arrival = offset + (d_peer - d_local)/c
##
## `path_delta_m` is (d_peer - d_local), the peer's distance from the speaker
## minus ours, in metres. IT IS AN EXPLICIT ARGUMENT AND IT DEFAULTS TO ZERO
## BECAUSE THE HONEST DEFAULT IS "the phones are the same distance away". A
## metre of unmodelled geometry is 2.9 ms of error — three times the accuracy
## claimed here — so a caller that does not know the geometry must either
## arrange for it to be equal or state that its answer is metre-grade.
static func offset_between(local_arrival_ns: int, peer_arrival_ns: int,
		path_delta_m: float = 0.0) -> float:
	var raw_ms := float(peer_arrival_ns - local_arrival_ns) / 1_000_000.0
	var flight_ms := (path_delta_m / SPEED_OF_SOUND) * 1000.0
	return raw_ms - flight_ms


## Fold one measurement into a peer's rolling table. Oldest falls off at
## [HISTORY]. Returns the number of observations now held.
func observe(peer: String, offset_ms_value: float) -> int:
	var h: Array = _history.get(peer, [])
	h.append(offset_ms_value)
	while h.size() > HISTORY:
		h.pop_front()
	_history[peer] = h
	return h.size()


## THE PEER'S OFFSET: the MEDIAN of what has been seen, not the mean. A single
## reflection mistaken for the direct path throws one observation by tens of
## milliseconds and would drag a mean with it forever; a median ignores it
## outright as long as most arrivals were direct, which in a room they are.
## NAN when nothing has been observed — never a confident zero.
func offset_ms(peer: String) -> float:
	var h: Array = _history.get(peer, [])
	if h.is_empty():
		return NAN
	return _median(h)


## HOW MUCH THE ANSWER MOVES: the median absolute deviation from the median.
## Same reasoning as above — a standard deviation would be dominated by the one
## reflection the median already ignored, and would report the estimate as bad
## precisely when it is good. 0.0 for a single observation, which is honest:
## one chirp has no spread, and the caller can see the count.
func jitter_ms(peer: String) -> float:
	var h: Array = _history.get(peer, [])
	if h.size() < 2:
		return 0.0
	var m := _median(h)
	var dev: Array = []
	for v: float in h:
		dev.append(absf(v - m))
	return _median(dev)


func observations(peer: String) -> int:
	return (_history.get(peer, []) as Array).size()


# ── the drift table (R2-drift) ───────────────────────────────────────────────

## BOOK ONE LANDED OFFSET AGAINST THE CLOCK IT WAS MEASURED ON. `offset_ms_value`
## must be the SYMMETRIZED pairwise number — `chirp_sync.pair_offset_ms()` — and
## `at_ns` the monotonic instant the round landed, on the same base every other
## time in this build is on. Returns the number of points now held.
##
## ONE POINT PER ROUND, NOT ONE PER CHIRP. Ten chirps 300 ms apart span three
## seconds, and a slope taken across three seconds is the jitter with a decimal
## point on it — see the derivation at [RATE_MIN_SPAN_S].
func track_offset(peer: String, offset_ms_value: float, at_ns: int) -> int:
	if is_nan(offset_ms_value):
		return rate_points(peer)
	var h: Array = _rates.get(peer, [])
	h.append({"ms": offset_ms_value, "at_ns": at_ns})
	while h.size() > RATE_HISTORY:
		h.pop_front()
	_rates[peer] = h
	return h.size()


func rate_points(peer: String) -> int:
	return (_rates.get(peer, []) as Array).size()


## THE MOST RECENT BOOKED POINT: `{ok, ms, at_ns}`. `ok` is false when the peer
## has never landed a two-way round, and then there is nothing to extrapolate
## from — never a confident zero.
func last_offset(peer: String) -> Dictionary:
	var h: Array = _rates.get(peer, [])
	if h.is_empty():
		return {"ok": false, "ms": NAN, "at_ns": 0}
	var p: Dictionary = h[h.size() - 1]
	return {"ok": true, "ms": float(p["ms"]), "at_ns": int(p["at_ns"])}


## HOW FAST THE PEER'S CLOCK RUNS RELATIVE TO OURS, in parts per million.
##
## THE SIGN FOLLOWS THE OFFSET'S SIGN AND NOTHING ELSE. `offset(P) = P's clock −
## our clock` (the convention lives at `chirp_sync.rave_local_start_ns`), so
##
##     ppm = 1e6 · d(offset)/dt        with offset and t in the same unit
##
## and POSITIVE PPM MEANS THE PEER'S CLOCK IS GAINING ON OURS — its second is
## shorter than ours, it counts more of them, the gap widens. The fit is done in
## milliseconds against seconds, where the slope is ms/s, and 1 ms/s is exactly
## 1000 ppm.
##
## Returns `{ok, ppm, span_s, n, why}`, and a refusal always carries its `why` —
## the two ways to fail are "one dot is not a line" and "that baseline is shorter
## than the noise", and they are different repairs (wait, versus run another
## round in a minute).
func rate_ppm(peer: String) -> Dictionary:
	var h: Array = _rates.get(peer, [])
	var n := h.size()
	var out := {"ok": false, "ppm": 0.0, "span_s": 0.0, "n": n, "why": ""}
	if n < RATE_MIN_POINTS:
		out["why"] = ("only %d clock reading%s - a slope needs %d"
			% [n, "" if n == 1 else "s", RATE_MIN_POINTS])
		return out
	var t0: int = int((h[0] as Dictionary)["at_ns"])
	var span_s := float(int((h[n - 1] as Dictionary)["at_ns"]) - t0) / 1_000_000_000.0
	out["span_s"] = span_s
	if span_s < RATE_MIN_SPAN_S:
		# THE NUMBER THE REFUSAL CARRIES IS THE ERROR IT WOULD HAVE MADE, not the
		# span — a person can act on "that would be ±57 ppm of nothing".
		var noise := 0.0 if span_s <= 0.0 else 1000.0 * RATE_JITTER_MS * sqrt(2.0) / span_s
		out["why"] = ("only %.0f seconds between readings - a slope from that is "
			+ "worth ±%.0f ppm of noise, and I need %.0f seconds") \
			% [span_s, noise, RATE_MIN_SPAN_S]
		return out
	# ORDINARY LEAST SQUARES, written out. Times are taken relative to the first
	# point so the sums stay small: a boot-clock nanosecond squared overflows the
	# mantissa of a double long before it overflows anything else, and the answer
	# would quietly lose its last digits.
	var sx := 0.0
	var sy := 0.0
	var sxx := 0.0
	var sxy := 0.0
	for p: Dictionary in h:
		var x := float(int(p["at_ns"]) - t0) / 1_000_000_000.0
		var y := float(p["ms"])
		sx += x
		sy += y
		sxx += x * x
		sxy += x * y
	var denom := float(n) * sxx - sx * sx
	if absf(denom) <= 1e-12:
		out["why"] = "every reading landed at the same instant - no baseline at all"
		return out
	var slope_ms_per_s := (float(n) * sxy - sx * sy) / denom
	out["ppm"] = slope_ms_per_s * 1000.0
	out["ok"] = true
	return out


## THE OFFSET, CARRIED FORWARD. `offset_ms_value` was true at the instant it was
## measured; `dt_ns` is how long ago that was, and `ppm` how fast the gap grows.
## One line, so it can be pinned: 30 ppm for 100 seconds moves the offset 3 ms.
static func offset_at_ms(offset_ms_value: float, ppm: float, dt_ns: int) -> float:
	var dt_s := float(dt_ns) / 1_000_000_000.0
	return offset_ms_value + ppm * dt_s / 1000.0


## HOW FAST THE FOLLOWER MUST PLAY THE TRACK, as an AudioStreamPlayer pitch
## scale, given the peer (the CUE SENDER) drifting at `ppm` against us.
##
## ═══ THE SIGN, DERIVED. GET IT BACKWARDS AND THE DRIFT DOUBLES. ═════════════
## A phone's audio clock and its monotonic clock come off the same crystal, so a
## phone whose clock is slow renders the track slow by the same fraction. Let the
## sender's crystal run at (1 + e_s) true seconds' worth per second and ours at
## (1 + e_f). By the definition above, ppm = 1e6·(e_s − e_f): the sender's clock
## gains on ours exactly as fast as its crystal is faster.
##
## In T seconds of real time the sender's speaker has played T·(1 + e_s) of the
## song. Ours, at pitch p, plays T·(1 + e_f)·p. Setting them equal:
##
##     p = (1 + e_s)/(1 + e_f) ≈ 1 + e_s − e_f = 1 + ppm·1e-6
##
## SO IT IS A PLUS. Read it physically, which is the check that catches the typo:
## a follower whose own clock runs FAST relative to the sender is a follower whose
## crystal is faster, so ppm = 1e6·(e_s − e_f) is NEGATIVE — and a fast crystal
## plays the song too fast and runs ahead, so it must be SLOWED. p = 1 + (a
## negative) < 1. Slowed. The physics and the arithmetic agree, and they would
## have disagreed under a minus sign.
##
## THE SENDER ITSELF ALWAYS PLAYS 1.0, for the same reason it schedules plainly:
## it is the reference every follower is bending toward, and a reference that
## also moved would be counted twice.
## ═══════════════════════════════════════════════════════════════════════════
##
## OUT OF RANGE IS 1.0, NOT A CLAMPED EDGE. Past [RATE_MAX_PPM] the number is not
## a crystal and a 200 ppm pitch bend applied to bad data is a fifth of a
## millisecond per second of NEW error; playing straight is the smaller mistake.
static func pitch_for_ppm(ppm: float) -> float:
	if is_nan(ppm) or absf(ppm) > RATE_MAX_PPM:
		return 1.0
	return 1.0 + ppm * 1e-6


func peers() -> Array:
	return _history.keys()


## BOTH TABLES GO TOGETHER. A peer forgotten from the offset table but kept in
## the rate table would hand the next rave a slope built out of a clock nobody
## still holds.
func forget(peer: String) -> void:
	_history.erase(peer)
	_rates.erase(peer)


## Everything a panel would print. `now` comes from the injected clock, or -1
## when none was injected — this file never reads a global clock.
func state() -> Dictionary:
	var table := {}
	for p: String in _history.keys():
		var r: Dictionary = rate_ppm(p)
		table[p] = {"offset_ms": offset_ms(p), "jitter_ms": jitter_ms(p),
			"n": observations(p), "rate_n": rate_points(p),
			"ppm": (float(r["ppm"]) if bool(r["ok"]) else NAN)}
	return {"now_ms": (_now_ms.call() if _now_ms.is_valid() else -1),
		"ref_samples": REF_SAMPLES, "peers": table}


# ── inside ───────────────────────────────────────────────────────────────────

## Decimate by [DECIMATION] with a box average. THE AVERAGE IS THE FILTER: a
## bare stride would alias the sweep's 6 kHz top down across its own band and
## destroy the peak the coarse pass exists to find.
func _decimate(x: PackedFloat32Array) -> PackedFloat32Array:
	var n := x.size() / DECIMATION
	var out := PackedFloat32Array()
	out.resize(n)
	for i in n:
		var b := i * DECIMATION
		var s := 0.0
		for j in DECIMATION:
			# (b176) sign-alternated: (-1)^n folds the 18-20 kHz sweep to 4-6 kHz and the
			# room's low band to 18-24 kHz, which the box average removes
			s += x[b + j] if j % 2 == 0 else -x[b + j]
		out[i] = float(s / DECIMATION)
	return out


## Normalized cross-correlation of `sig` against `ref` over lags [lo, hi]
## inclusive. Normalized so a loud window and a quiet one score the same — the
## peak is a SHAPE match, not an energy match, which is what lets one threshold
## hold from a hand's breadth to across a room.
##
## The window energy is a ROLLING sum, so the whole pass is one multiply and two
## adds per lag-sample rather than two multiplies: the naive form recomputes the
## same 2400 squares at every one of thousands of lags.
## `keep_curve` also returns every normalized value, which the quality ratio
## reads instead of paying for a second sweep of the same window.
func _correlate(sig: PackedFloat32Array, ref: PackedFloat32Array,
		lo: int, hi: int, keep_curve: bool = false) -> Dictionary:
	var m := ref.size()
	var last := mini(hi, sig.size() - m)
	var curve := PackedFloat32Array()
	if last < lo or m == 0:
		return {"index": -1, "peak": 0.0, "curve": curve}
	var ref_energy := 0.0
	for i in m:
		ref_energy += ref[i] * ref[i]
	var ref_norm := sqrt(ref_energy)
	if ref_norm <= 0.0:
		return {"index": -1, "peak": 0.0, "curve": curve}

	if keep_curve:
		curve.resize(last - lo + 1)
	var energy := 0.0
	for i in range(lo, lo + m):
		energy += sig[i] * sig[i]

	var best := -1.0
	var best_i := -1
	var lag := lo
	while lag <= last:
		var dot := 0.0
		for i in m:
			dot += sig[lag + i] * ref[i]
		var denom := sqrt(energy) * ref_norm
		var c := 0.0 if denom <= 1e-12 else absf(dot) / denom
		if keep_curve:
			curve[lag - lo] = float(c)
		if c > best:
			best = c
			best_i = lag
		# Roll the energy window one sample forward.
		energy -= sig[lag] * sig[lag]
		if lag + m < sig.size():
			energy += sig[lag + m] * sig[lag + m]
		lag += 1
	return {"index": best_i, "peak": maxf(best, 0.0), "curve": curve}


## THE BEST CORRELATION THAT IS NOT THIS ARRIVAL. Read straight off the coarse
## curve, outside +/-[GUARD_SAMPLES] of the peak, so the arrival's own shoulders
## cannot be mistaken for competition.
func _runner_up(curve: PackedFloat32Array, centre: int) -> float:
	var guard := GUARD_SAMPLES / DECIMATION
	var best := 0.0
	for i in curve.size():
		if absi(i - centre) <= guard:
			continue
		if curve[i] > best:
			best = curve[i]
	return best


static func _median(values: Array) -> float:
	var s := values.duplicate()
	s.sort()
	var n := s.size()
	if n == 0:
		return NAN
	if n % 2 == 1:
		return float(s[n / 2])
	return (float(s[n / 2 - 1]) + float(s[n / 2])) / 2.0
