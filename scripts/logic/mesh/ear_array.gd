extends RefCounted
## THE EAR ARRAY — where in the room was that, and how sure am I. Phase 18d.
##
## P18a built a shared millisecond out of the room's own air. This file spends
## it. A bang, a clap, a shout happens somewhere in the room; every phone that
## was listening keeps a short slice of what its microphone heard; one phone
## collects those slices, correlates them against each other, and the DIFFERENCE
## in arrival time between two ears is a difference in DISTANCE from the source —
## 343 metres per second, 34 centimetres per millisecond. Enough of those
## differences, from ears whose positions are known, and the source has a
## bearing; enough more, and it has a place on the floor.
##
## THIS IS WHY THE CHIRP CAME FIRST, and the roadmap said so before either file
## existed: sub-millisecond is the sync need, because a millisecond of clock
## error is a third of a metre of answer. There is no separate sync problem to
## solve here — `chirp_clock.gd` already measured the offsets and, just as
## importantly, already measured how much they WOBBLE. That wobble is not
## decoration. It is half of the uncertainty this file reports, and a localizer
## that reports a position without one is a localizer telling a story.
##
## ═══ NOTHING IS REIMPLEMENTED HERE. ════════════════════════════════════════
## The reference sweep, the normalized cross-correlator, the pcm16 conversions,
## `SPEED_OF_SOUND`, `arrival_nanos` and the per-peer offset/jitter table all
## live in `scripts/net/chirp_clock.gd` and are CALLED, never copied. What this
## file adds is exactly three things that were not there:
##   1. a way to correlate two RECORDINGS against each other rather than a
##      recording against a known sweep — the source is a bang, not a chirp, so
##      there is no template except the other phone's ear,
##   2. the geometry: range differences → a bearing, or a position,
##   3. an uncertainty that is DERIVED — from the clock's own measured jitter
##      and from how sharp the correlation peak actually was — and not asserted.
## ═══════════════════════════════════════════════════════════════════════════
##
## PURE, THE WAY THE INSTRUMENT AND THE PROTOCOL BOTH ARE. No socket, no
## microphone, no clock reading, no file. Snippets arrive as arguments, times
## arrive as arguments, the microphone is an injected gate. That is what lets a
## whole four-ear array with a known source be driven headless in
## `tests/ear_smoke.gd` with nobody clapping in any room.
##
## AND IT REFUSES IN WORDS. Four things can make this array unable to answer,
## and each of them says which one it was, in one plain sentence: no clock with
## an ear, too few ears for what was asked, ears too close together to tell
## apart, ears on one straight line. A silent zero would be a position, and a
## position nobody measured is worse than no position at all.

const ChirpClockScript = preload("res://scripts/logic/mesh/chirp_clock_original.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")

# ── the snippet, and what it costs the mesh ──────────────────────────────────
#
# THE BUDGET IS 32 KiB/s AND IT IS THE ROADMAP'S NUMBER, not one chosen after
# the fact to make the arithmetic come out. Here is the whole sum, written so it
# can be checked rather than believed:
#
#     sample rate          48000 samples/s   (ChirpClock.RATE, what Chirp.kt opens)
#     bytes per sample     2                 (PCM16 little-endian, mono)
#     snippet length       120 ms            = 5760 samples = 11520 raw bytes
#     on the wire          base64            11520 → 15360 characters (4/3)
#     events per second    2                 (the cap this file assumes)
#     ────────────────────────────────────────────────────────────────────────
#     15360 × 2 = 30720 bytes/s, against a budget of 32768. 94% of it, spent.
#
# WHY 120 ms AND NOT MORE. The snippet must be long enough to hold the whole
# event on EVERY ear, which means it must cover the spread in arrival times
# across the array plus the event's own length. The spread is the array's
# diameter divided by 343 m/s — a 10 metre room is 29 ms — and the correlation
# search adds its own margin. 120 ms holds a 50 ms bang across a 10 m array with
# room at both ends, and every extra millisecond is 96 bytes off a budget that
# is already 94% spent.
#
# WHY BASE64 AND NOT RAW BYTES. The envelope body is a Dictionary that crosses a
# JSON-shaped wire; a PackedByteArray that survives that trip intact is a
# PackedByteArray that got lucky. `Marshalls` is the cost of not relying on luck,
# and the 4/3 is in the sum above rather than discovered in the field.
const RATE := ChirpClockScript.RATE
const BYTES_PER_SAMPLE := 2
const SNIPPET_MS := 120
const SNIPPET_SAMPLES := RATE * SNIPPET_MS / 1000
const SNIPPET_BYTES := SNIPPET_SAMPLES * BYTES_PER_SAMPLE
## ceil(n/3)*4 — the exact base64 expansion, not the 1.33 that rounds the wrong
## way on a boundary.
const SNIPPET_B64_BYTES := ((SNIPPET_BYTES + 2) / 3) * 4
const EVENTS_PER_S := 2
const WIRE_BUDGET_BYTES_PER_S := 32768
## What one whole framed snippet body may weigh, keys and all. The budget,
## divided by the events it is allowed to carry.
const EVENT_BUDGET_BYTES := WIRE_BUDGET_BYTES_PER_S / EVENTS_PER_S

## Sound, borrowed rather than restated: one constant, one file, one value.
const SPEED_OF_SOUND := ChirpClockScript.SPEED_OF_SOUND

# ── correlating two ears against each other ─────────────────────────────────

## HOW MUCH OF THE OTHER EAR'S SNIPPET IS USED AS THE TEMPLATE. Half, taken from
## the middle. The template must be a piece the other ear could plausibly ALSO
## contain at some shift, so it cannot be the whole snippet (there would be no
## room left to slide) and it cannot be an edge (the shift would run off the
## end). The middle half leaves a quarter-snippet of search in each direction:
## 1440 samples, which is 30 ms, which is 10 metres of range difference — the
## whole diameter of any room these phones are standing in.
const TEMPLATE_NUM := 1
const TEMPLATE_DEN := 2

## THE GUARD FOR THE RUNNER-UP, in full-rate samples, and it is the chirp
## clock's own 240 for the chirp clock's own reason: an arrival is not a spike on
## a flat floor, it has shoulders a few hundred microseconds wide that belong to
## the SAME arrival, and a runner-up looked for inside them would be the peak's
## own skirt. 240 samples is 5 ms — ten times the shoulder, well short of a
## second reflection.
const GUARD_SAMPLES := ChirpClockScript.GUARD_SAMPLES

## THE PEAK MUST BEAT THE ROOM BY THIS MUCH before a pair is allowed to claim a
## time difference. Looser than the chirp clock's 1.8 on purpose: that threshold
## defends a KNOWN waveform against noise, and can afford to, whereas here both
## sides of the correlation are recordings of an unknown bang and each carries
## its own room. 1.4 is above the ~1.1 two independent noise windows score
## against each other and below what any real shared event manages.
const PAIR_QUALITY_MIN := 1.4

# ── the geometry, and the three ways it can be a lie ────────────────────────

## TWO EARS CLOSER THAN THIS ARE ONE EAR. Sound crosses 30 cm in 0.87 ms, and
## 0.87 ms is the same size as the clock offset's own jitter across a chirp
## round — so the entire measurement between such a pair is inside its own error
## bar. This is not a numerical guard, it is a physical one: the pair has no
## information in it, and the honest thing is to say which two ears and how far.
const MIN_BASELINE_M := 0.30

## HOW FAR OFF A STRAIGHT LINE THE ARRAY MUST BEND before a POSITION is more
## than a guess. Three ears in a row can time a source perfectly and still not
## know which SIDE of the line it stands on — the equations have two solutions
## mirrored across the line and no measurement here can separate them. Worse,
## near-collinear is not a clean failure but a soft one: the mirror pair get
## close together and the answer wanders between them. 0.30 m of perpendicular
## spread is the same physical floor as [MIN_BASELINE_M], applied to the array's
## thickness rather than to a pair's separation.
const MIN_APERTURE_M := 0.30

## THE SENSITIVITY PROBE, in units of the pair's own sigma. The position
## uncertainty is measured by re-solving with each range difference nudged and
## seeing how far the answer moves — a numerical linearization of the covariance,
## honest for any geometry including the awkward ones, at the cost of one extra
## tiny solve per ear. One sigma is the nudge, so the displacement it produces IS
## that measurement's contribution, with no scaling to argue about.
const PROBE_SIGMAS := 1.0

# ── the wire ────────────────────────────────────────────────────────────────
#
# THE SAME GRAMMAR AS `chirp_sync.gd`, ADDITIVELY, and deliberately no other.
# Every kind names its own body key with the same word, so a body cannot be read
# under a kind it was not written for; every reader is `<kind>_of` and returns {}
# for junk; every writer is `make_<kind>`. Two kinds are enough:

## AN ACOUSTIC EVENT HAPPENED AND I KEPT A SLICE OF IT. `{id, at_ns}` — the
## collector's id for this event and the instant it noticed, on its own clock.
## It asks every ear in earshot for its snippet, and asks for nothing else.
const KIND_EVENT := "earevent"
## ONE EAR'S ANSWER: `{id, ear, t0, pcm}` — the event it belongs to, whose ear it
## is, the monotonic instant of that snippet's FIRST FRAME on that ear's own
## clock, and the samples. `t0` is the whole reason the snippet is worth
## carrying: samples with no first-frame stamp are a sound with no time, and this
## file would rather have neither.
const KIND_SNIPPET := "earsnip"

## ttl=1, FOR THE CHIRP'S REASON. A phone that could not have heard the bang has
## nothing to contribute to where the bang was, and a snippet is 15 kB — the one
## kind on this mesh where a careless ttl would be measured in kilobytes per hop.
const EAR_TTL := 1

## A whole sentence, for the mouth.
signal said(line: String)
## A diagnostic, for the log and the panel. NEVER the mouth — see the same split
## in `chirp_sync.gd`: a per-pair correlation number read aloud is the field
## fault where one cause was spoken ten times.
signal noted(line: String)
## Ask the seam for one snippet's worth of PCM.
signal wants_window(ms: int)
## Hand one envelope body to the fabric, at this ttl.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## A source was placed. `what` is "position" or "bearing".
signal located(event_id: String, what: String, answer: Dictionary)

## THE MICROPHONE IS BROKERED AND THERE IS NO OTHER DOOR — the law
## `scripts/broker.gd` exists for, and the one `chirp_sync.gd` learned in the
## field. Injected as two Callables so this file stays provable headless; wired
## by [broker_gate] and by nothing else, so the only reachable implementation
## takes `Broker.MIC` as `Broker.HOLDER_EAR` and gives it back. An INVALID
## Callable ALLOWS, because a desktop test rig has no devices to arbitrate — and
## a refusal is spoken, never swallowed.
var mic_take: Callable = Callable()
var mic_free: Callable = Callable()

## WHICH EAR IS THIS PHONE. Its own snippets need no clock correction because it
## IS the clock every other ear is corrected onto; "" means the collector is not
## itself an ear, which is legal and simply means every arrival gets corrected.
var self_ear := ""

## Whose id goes on the events we mint.
var fabric_id := ""

var _clock: RefCounted = null
## ear id -> Vector2 position in metres, in whatever room frame the caller uses.
## This file never invents one: an ear with no position cannot be part of a
## solve, and is refused by name rather than dropped.
var _ears: Dictionary = {}
## event id -> {ear -> {t0: int, pcm: PackedFloat32Array}}
var _snips: Dictionary = {}
var _last_line := ""
var _last_note := ""


func _init(clock: RefCounted = null) -> void:
	_clock = clock if clock != null else ChirpClockScript.new()


func clock() -> RefCounted:
	return _clock


## THE ONLY DOOR ONTO THE MICROPHONE. Returns the two Callables [mic_take] and
## [mic_free] want, bound to the broker as `Broker.HOLDER_EAR` on `Broker.MIC` —
## which is the holder the priority table already ranks and the resource the
## exclusion table already pairs against the loudspeaker. Static, and the only
## place in this file that names the broker at all, so there is no second road
## onto the device to forget to close.
static func broker_gate(broker: Node, mode: String = "") -> Dictionary:
	return {
		"take": func() -> Dictionary:
			var ok: bool = broker.take(BrokerScript.MIC, BrokerScript.HOLDER_EAR,
				mode, BrokerScript.CLAIM_DUTY, "ear array")
			return {"ok": ok, "why": "" if ok else "the microphone is busy"},
		"free": func() -> void:
			broker.release(BrokerScript.MIC, BrokerScript.HOLDER_EAR),
	}


## TAKE THE DEVICES AND OPEN ONE SNIPPET'S WINDOW, or refuse aloud. True when
## the ear is actually open, and the caller adds nothing to a false.
func open_ear() -> bool:
	if mic_take.is_valid():
		var answer: Variant = mic_take.call()
		var ok := false
		var why := ""
		if answer is Dictionary:
			ok = bool((answer as Dictionary).get("ok", false))
			why = String((answer as Dictionary).get("why", ""))
		else:
			ok = bool(answer)
		if not ok:
			return _refuse("I can't listen for that: %s"
				% [why if why != "" else "the microphone is busy"])
	wants_window.emit(SNIPPET_MS)
	return true


## GIVE THE DEVICES BACK. Called on every road out of a snippet — the kept one
## and the refused one — because a microphone released on only one of two roads
## is a microphone that is sometimes never released.
func close_ear() -> void:
	if mic_free.is_valid():
		mic_free.call()


# ── the wire shapes, pure ───────────────────────────────────────────────────

static func make_event(id: String, at_ns: int) -> Dictionary:
	return {KIND_EVENT: {"id": id, "at": at_ns}}


static func event_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_EVENT, ["id", "at"])


## ONE FRAMED SNIPPET. `pcm` is PCM16 little-endian exactly as the microphone
## carried it and exactly as `ChirpClock.to_pcm16` writes it; it is base64'd here
## and nowhere else, so the 4/3 in the budget block above has one place to be
## wrong in.
static func make_snippet(id: String, ear: String, t0_ns: int,
		pcm: PackedByteArray) -> Dictionary:
	return {KIND_SNIPPET: {"id": id, "ear": ear, "t0": t0_ns,
		"pcm": Marshalls.raw_to_base64(pcm)}}


static func snippet_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_SNIPPET, ["id", "ear", "t0", "pcm"])


## THE SAMPLES BACK OUT. An empty array for a body that was not a snippet or
## whose base64 did not decode — junk reads as absence, the way it does
## everywhere else on this wire.
static func snippet_pcm(snip: Dictionary) -> PackedByteArray:
	var s := String(snip.get("pcm", ""))
	if s == "":
		return PackedByteArray()
	return Marshalls.base64_to_raw(s)


## WHAT ONE BODY WEIGHS ON THE WIRE, in bytes, keys included. Measured rather
## than estimated: the budget block above is arithmetic and this is the scale it
## is checked against, in `tests/ear_smoke.gd`.
static func wire_bytes(body: Dictionary) -> int:
	return var_to_bytes(body).size()


static func _sub(body: Variant, key: String, fields: Array) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(key, null)
	if not (d is Dictionary):
		return {}
	for f: String in fields:
		if not (d as Dictionary).has(f):
			return {}
	if String((d as Dictionary).get("id", "")) == "":
		return {}
	return d as Dictionary


# ── the array ───────────────────────────────────────────────────────────────

## WHERE AN EAR IS, in metres, in the caller's own room frame. This file has no
## opinion about which way north is; it only ever computes DIFFERENCES of
## distances, so any consistent frame works and the answer comes back in it.
func add_ear(id: String, pos: Vector2) -> void:
	_ears[id] = pos


func forget_ear(id: String) -> void:
	_ears.erase(id)
	for ev: String in _snips.keys():
		(_snips[ev] as Dictionary).erase(id)


func ears() -> Array:
	return _ears.keys()


func ear_pos(id: String) -> Vector2:
	return _ears.get(id, Vector2.ZERO)


## ONE EAR'S SNIPPET, KEPT. `t0_ns` is that snippet's FIRST FRAME on that ear's
## OWN monotonic clock — the same base every arrival stamp in this build is on,
## per the convention written down at `chirp_sync.rave_local_start_ns`. Returns
## how many ears have now answered for this event.
func offer(event_id: String, ear: String, t0_ns: int,
		pcm: PackedByteArray) -> int:
	return offer_samples(event_id, ear, t0_ns, ChirpClockScript.from_pcm16(pcm))


## The same, on floats already in hand: the test road, and the guts of [offer].
func offer_samples(event_id: String, ear: String, t0_ns: int,
		window: PackedFloat32Array) -> int:
	var table: Dictionary = _snips.get(event_id, {})
	table[ear] = {"t0": t0_ns, "pcm": window}
	_snips[event_id] = table
	return table.size()


func offered(event_id: String) -> int:
	return (_snips.get(event_id, {}) as Dictionary).size()


func forget_event(event_id: String) -> void:
	_snips.erase(event_id)


# ── one pair, correlated ────────────────────────────────────────────────────

## HOW MUCH LATER DID EAR `a` HEAR IT THAN EAR `b`, in seconds, on ONE CLOCK.
##
## Returns `{ok, dt_s, range_m, peak, sharpness, sigma_s, why}`.
##
## THE CORRELATION IS THE CHIRP CLOCK'S OWN, called and not copied. Its
## `_correlate` normalizes by the window's rolling energy, so a loud ear and a
## quiet one score the same and the peak is a SHAPE match — which is exactly what
## is wanted when the "reference" is another phone's recording of the same bang
## through a different grille at a different distance. The template is the middle
## half of `b`'s snippet (see [TEMPLATE_NUM]); it is slid over the whole of `a`'s.
##
## THE ARITHMETIC, SPELLED OUT, because a sign here is a source on the wrong side
## of the room. If the template starts at index `q` in b and the correlator finds
## it at index `p` in a, then those two indices are the SAME physical wavefront
## seen twice, so `arrival_nanos(t0_a, p)` and `arrival_nanos(t0_b, q)` are that
## one instant read off two clocks. Their difference is therefore
##
##     dt_raw = (clock_a − clock_b) + (d_a − d_b)/c
##
## and the first term is precisely what P18a measured. Subtracting each ear's
## offset leaves the geometry alone, and `range_m = c·dt` is (d_a − d_b): how
## much FURTHER from the source ear `a` stands.
##
## REFUSES, IN WORDS, when an ear has no clock — because a snippet whose stamp
## has never been tied to this phone's clock is a sound with a plausible time on
## it, and a plausible time is 34 cm of confident error per millisecond.
func pair_tdoa(event_id: String, a: String, b: String) -> Dictionary:
	var out := {"ok": false, "dt_s": 0.0, "range_m": 0.0, "peak": 0.0,
		"sharpness": 0.0, "sigma_s": 0.0, "why": ""}
	var table: Dictionary = _snips.get(event_id, {})
	if not table.has(a) or not table.has(b):
		out["why"] = ("I have no snippet from ear %s for that event."
			% [a if not table.has(a) else b])
		return out
	var off_a := _offset_ns(a)
	if not bool(off_a["ok"]):
		out["why"] = String(off_a["why"])
		return out
	var off_b := _offset_ns(b)
	if not bool(off_b["ok"]):
		out["why"] = String(off_b["why"])
		return out

	var sig: PackedFloat32Array = (table[a] as Dictionary)["pcm"]
	var win_b: PackedFloat32Array = (table[b] as Dictionary)["pcm"]
	var m := (win_b.size() * TEMPLATE_NUM) / TEMPLATE_DEN
	var q := (win_b.size() - m) / 2
	if m <= 0 or sig.size() < m:
		out["why"] = "those two snippets are too short to line up against each other."
		return out
	var ref := win_b.slice(q, q + m)
	var found: Dictionary = _clock._correlate(sig, ref, 0, sig.size() - m, true)
	var p := int(found["index"])
	if p < 0:
		out["why"] = "the two ears heard nothing in common."
		return out
	var peak := float(found["peak"])
	var runner := _runner_up(found["curve"], p)
	# A RUNNER-UP OF ZERO IS EARNED HERE ONLY IF THERE WAS A PEAK AT ALL — the
	# silence law's lesson from `chirp_clock.gd`, which watched two windows of
	# digital zeros declare a perfect arrival at sample zero and then report the
	# difference of two BOOT CLOCKS as an acoustic measurement.
	var sharp := 0.0 if peak <= 1e-9 else (999.0 if runner <= 1e-9 else peak / runner)
	out["peak"] = peak
	out["sharpness"] = sharp
	if sharp < PAIR_QUALITY_MIN:
		out["why"] = ("ears %s and %s share no clear sound (sharpness %.2f, "
			+ "needs %.2f).") % [a, b, sharp, PAIR_QUALITY_MIN]
		return out

	var arr_a := ChirpClockScript.arrival_nanos(int((table[a] as Dictionary)["t0"]), p)
	var arr_b := ChirpClockScript.arrival_nanos(int((table[b] as Dictionary)["t0"]), q)
	var dt_ns := float(arr_a - int(off_a["ns"])) - float(arr_b - int(off_b["ns"]))
	out["dt_s"] = dt_ns / 1_000_000_000.0
	out["range_m"] = float(out["dt_s"]) * SPEED_OF_SOUND
	out["sigma_s"] = _pair_sigma_s(a, b, sharp)
	out["ok"] = true
	return out


## THE OFFSET FOR ONE EAR, in nanoseconds, as a number to SUBTRACT from that
## ear's own stamps to land them on this phone's clock. Zero for [self_ear] — we
## are the clock — and a REFUSAL for anybody the chirp round has never measured.
func _offset_ns(ear: String) -> Dictionary:
	if ear == self_ear:
		return {"ok": true, "ns": 0, "why": ""}
	var ms: float = _clock.offset_ms(ear)
	if is_nan(ms):
		return {"ok": false, "ns": 0,
			"why": ("I have no clock with ear %s, so its snippet has no time "
				+ "I can trust.") % ear}
	return {"ok": true, "ns": int(round(ms * 1_000_000.0)), "why": ""}


## ═══ THE UNCERTAINTY, AND EVERY TERM IN IT IS MEASURED. ═════════════════════
##
## Two things move a pair's time difference, and neither is a guess:
##
##   THE CLOCK. `ChirpClock.jitter_ms(peer)` is the median absolute deviation of
##   the offsets a sync round actually folded — how much the answer WOBBLED
##   across ten chirps, in this room, tonight. Each ear contributes its own, and
##   they add in quadrature because two rounds' wobbles are independent. An ear
##   that is this phone contributes nothing: it has no offset to be wrong about.
##
##   THE PEAK. A correlation peak that beats the room by a factor `s` is one that
##   could be misplaced by roughly 1/(s−1) samples: a razor peak (s large) lands
##   inside a sample, a peak barely above the room (s → 1) could be anywhere. The
##   sample itself is 1/48000 s = 20.8 µs, which is 7.1 mm of range — so this
##   term is small whenever the sound was clear, and honestly enormous when it
##   was not. It is floored at a tenth of a sample, because no correlation of two
##   quantized recordings is better than that, and capped at the template's own
##   quarter-snippet search, because beyond that the peak is not a peak.
##
## They add in quadrature and the result is a SIGMA IN SECONDS. Multiply by 343
## and it is a sigma in metres of range difference, which is what the geometry
## below is perturbed by. Nothing in this chain is a constant somebody liked.
## ═══════════════════════════════════════════════════════════════════════════
func _pair_sigma_s(a: String, b: String, sharpness: float) -> float:
	var jit := 0.0
	for ear: String in [a, b]:
		if ear == self_ear:
			continue
		var j: float = _clock.jitter_ms(ear)
		if not is_nan(j):
			jit += (j / 1000.0) * (j / 1000.0)
	var sample_s := 1.0 / float(RATE)
	var samples := 1.0 / maxf(sharpness - 1.0, 1.0 / 10.0)
	samples = minf(samples, float(SNIPPET_SAMPLES) / 4.0)
	var corr := samples * sample_s
	return sqrt(jit + corr * corr)


## THE BEST CORRELATION THAT IS NOT THIS ARRIVAL, off the curve already paid
## for, outside [GUARD_SAMPLES] of the winner so the arrival's own shoulders
## cannot be mistaken for competition. The chirp clock's `_runner_up` guards a
## DECIMATED curve and divides its guard by four; this curve is full rate, so the
## same five milliseconds is the undivided constant.
func _runner_up(curve: PackedFloat32Array, centre: int) -> float:
	var best := 0.0
	for i in curve.size():
		if absi(i - centre) <= GUARD_SAMPLES:
			continue
		if curve[i] > best:
			best = curve[i]
	return best


# ── the solve ───────────────────────────────────────────────────────────────

## WHERE WAS IT. The whole road: every ear that answered this event is
## correlated against the reference ear, the range differences are corrected by
## P18a's clock offsets, and the geometry is solved for as much as the geometry
## can carry — a position with three or more ears out of one line, a bearing with
## two, and a refusal with a name on it otherwise.
##
## Returns the shape [solve_arrivals] returns, and emits [located] on success.
func solve(event_id: String) -> Dictionary:
	var table: Dictionary = _snips.get(event_id, {})
	var ids: Array = []
	for ear: String in table.keys():
		if _ears.has(ear):
			ids.append(ear)
	ids.sort()
	if ids.size() < 2:
		return _refused_answer("I have only %d ear with a known place for that "
			% ids.size() + "sound - one ear cannot tell direction at all.")
	# THE REFERENCE EAR IS THIS PHONE WHEN THIS PHONE IS ONE, because its own
	# stamps need no correction and every pair through it then carries one clock
	# error instead of two.
	var ref: String = self_ear if ids.has(self_ear) else String(ids[0])
	var arr: Dictionary = {ref: 0.0}
	var sig: Dictionary = {ref: 0.0}
	for ear: String in ids:
		if ear == ref:
			continue
		var pair := pair_tdoa(event_id, ear, ref)
		if not bool(pair["ok"]):
			return _refused_answer(String(pair["why"]))
		arr[ear] = float(pair["dt_s"])
		sig[ear] = float(pair["sigma_s"])
	var answer := solve_arrivals(arr, sig)
	if bool(answer["ok"]):
		located.emit(event_id, String(answer["what"]), answer)
		_note("%s: %s" % [event_id, String(answer["line"])])
	else:
		_refuse(String(answer["why"]))
	return answer


## THE GEOMETRY HALF, PURE AND REACHABLE ON ITS OWN. `arrivals` is ear id →
## arrival time in seconds ON ONE COMMON CLOCK (any common origin; only
## differences are used), `sigmas` is ear id → that arrival's standard error in
## seconds. Nothing here reads a snippet, a clock or a correlator, which is what
## lets a source a hundred metres away be tested without a hundred metres of PCM.
##
## Returns, always:
##   ok        bool     whether the answer may be used
##   what      String   "position", "bearing", or "" for a refusal
##   pos       Vector2  the source, when `what` is "position"
##   alt       Vector2  the mirror solution, when three ears leave two
##   bearing   float    degrees from +x, when `what` is "bearing"
##   mirror    float    the OTHER bearing two ears cannot separate, degrees
##   sigma_m   float    one standard deviation of `pos`, in metres
##   sigma_deg float    one standard deviation of `bearing`, in degrees
##   ears      int      how many went in
##   line      String   a sentence a person can read
##   why       String   empty when ok, the refusal otherwise
func solve_arrivals(arrivals: Dictionary, sigmas: Dictionary) -> Dictionary:
	var ids: Array = []
	for ear: String in arrivals.keys():
		if _ears.has(ear):
			ids.append(ear)
	ids.sort()
	var n := ids.size()
	if n < 2:
		return _no("one ear cannot tell direction at all - I need a second ear.")

	# ── the two refusals about the ARRAY, before any arithmetic about the SOUND
	var close := _too_close(ids)
	if close != "":
		return _no(close)
	if n == 2:
		return _bearing(ids, arrivals, sigmas)
	var aperture := _aperture(ids)
	if aperture < MIN_APERTURE_M:
		return _no(("the ears sit within %.2f m of one straight line, so a "
			+ "position would be a guess mirrored across it - move an ear at "
			+ "least %.2f m off the line.") % [aperture, MIN_APERTURE_M])
	return _position(ids, arrivals, sigmas)


## ANY TWO EARS TOO CLOSE TOGETHER TO BE TWO EARS. Named with both ids and the
## actual distance, because "move them apart" without a number is advice and
## with one it is an instruction.
func _too_close(ids: Array) -> String:
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var a: String = ids[i]
			var b: String = ids[j]
			var d := (ear_pos(a) - ear_pos(b)).length()
			if d < MIN_BASELINE_M:
				return ("ears %s and %s are %.2f m apart, closer than %.2f m - "
					+ "their two snippets are one snippet.") % [a, b, d,
					MIN_BASELINE_M]
	return ""


## HOW THICK THE ARRAY IS. The two ears furthest apart make the line; the answer
## is the largest perpendicular distance any other ear stands from it. Zero for a
## row of ears on a shelf, which is exactly the arrangement that must be refused.
func _aperture(ids: Array) -> float:
	var best := -1.0
	var p0 := Vector2.ZERO
	var p1 := Vector2.ZERO
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			var d := (ear_pos(ids[i]) - ear_pos(ids[j])).length()
			if d > best:
				best = d
				p0 = ear_pos(ids[i])
				p1 = ear_pos(ids[j])
	if best <= 0.0:
		return 0.0
	var axis := (p1 - p0) / best
	var spread := 0.0
	for id: String in ids:
		var v := ear_pos(id) - p0
		spread = maxf(spread, absf(v.x * axis.y - v.y * axis.x))
	return spread


## ═══ TWO EARS: A BEARING, AND HALF OF ONE AT THAT. ══════════════════════════
##
## Far from the pair, the two rays to the source are parallel, so a source in
## unit direction `u` is further from ear i than from ear j by exactly the
## baseline's projection onto `u`:
##
##     d_i − d_j = (p_j − p_i)·u
##
## which fixes ONE component of `u` — the one along the baseline — and says
## nothing whatsoever about the other. In the plane that leaves TWO directions,
## mirrored across the baseline, and no pair of ears anywhere can separate them.
## Both are returned. A caller with a third ear should be calling [_position]; a
## caller without one should be printing both numbers, not picking.
##
## THE FAR-FIELD ASSUMPTION IS THE COST OF THE SECOND EAR MISSING, and it is
## stated rather than hidden: a source at range R from a baseline B carries a
## curvature error of order B/R radians, so a 3 m pair reading a source 15 m away
## is a few degrees out no matter how good the clock is.
##
## THE UNCERTAINTY FOLLOWS BY ONE DERIVATIVE. cos θ = r/B, so
## dθ = dr / (B·|sin θ|): the error blows up at ENDFIRE, where the source is
## along the baseline and a whole range of angles produce the same delay. That is
## a true fact about two microphones and it is reported rather than smoothed.
func _bearing(ids: Array, arrivals: Dictionary, sigmas: Dictionary) -> Dictionary:
	var a: String = ids[0]
	var b: String = ids[1]
	var pa := ear_pos(a)
	var pb := ear_pos(b)
	var base := (pb - pa).length()
	var r := (float(arrivals[a]) - float(arrivals[b])) * SPEED_OF_SOUND
	if absf(r) > base:
		return _no(("ears %s and %s heard that %.2f m apart but they stand only "
			+ "%.2f m apart - that is not one sound in this room.")
			% [a, b, absf(r), base])
	var axis := (pb - pa) / base
	var cos_t := r / base
	var sin_t := sqrt(maxf(1.0 - cos_t * cos_t, 0.0))
	# u = cosθ along the baseline, ±sinθ across it. Two answers, both returned.
	var u1 := axis * cos_t + Vector2(-axis.y, axis.x) * sin_t
	var u2 := axis * cos_t - Vector2(-axis.y, axis.x) * sin_t
	var sr := SPEED_OF_SOUND * sqrt(_sq(float(sigmas.get(a, 0.0)))
		+ _sq(float(sigmas.get(b, 0.0))))
	var sigma_deg := 180.0 if sin_t <= 1e-6 else rad_to_deg(sr / (base * sin_t))
	sigma_deg = minf(sigma_deg, 180.0)
	var deg1 := rad_to_deg(atan2(u1.y, u1.x))
	var deg2 := rad_to_deg(atan2(u2.y, u2.x))
	return {"ok": true, "what": "bearing", "pos": Vector2.ZERO,
		"alt": Vector2.ZERO, "bearing": deg1, "mirror": deg2,
		"sigma_m": 0.0, "sigma_deg": sigma_deg, "ears": 2,
		"line": ("that came from %.0f degrees, or %.0f mirrored - two ears "
			+ "cannot tell those apart (+/- %.0f)") % [deg1, deg2, sigma_deg],
		"why": ""}


## ═══ THREE OR MORE EARS: A PLACE ON THE FLOOR. ══════════════════════════════
##
## Put the reference ear at the origin. For every other ear i, with
## r_i := d_i − d_0 (measured: the range difference, c times the TDOA):
##
##     d_i² = |s − p_i|² = |s|² − 2 p_i·s + |p_i|²      and      d_0 = |s|
##     (d_0 + r_i)² = d_0² − 2 p_i·s + |p_i|²
##  ⇒  2 p_i·s + 2 r_i d_0 = |p_i|² − r_i²                                  (★)
##
## which is LINEAR in the three unknowns (s_x, s_y, d_0). That is the whole
## trick, and it is why this file solves a hyperbola problem with a matrix.
##
## WITH FOUR OR MORE EARS there are three or more copies of (★) and the answer is
## least squares — the ordinary 3×3 normal equations, written out.
##
## WITH EXACTLY THREE there are two equations and three unknowns, and the missing
## one is supplied by the definition itself: solve the 2×2 for s as an affine
## function of d_0, s = g + d_0·h, substitute into d_0² = |s|², and get a
## quadratic in d_0. Both roots are geometrically real; the ones with d_0 ≤ 0 or
## any d_i ≤ 0 are sources behind their own arrival and are thrown out. If BOTH
## survive, three ears genuinely cannot choose, and both come back — `pos` and
## `alt` — rather than one of them coming back alone and confident.
func _position(ids: Array, arrivals: Dictionary, sigmas: Dictionary) -> Dictionary:
	var ref: String = self_ear if ids.has(self_ear) else String(ids[0])
	var origin := ear_pos(ref)
	var pts: Array = []
	var rs: Array = []
	var srs: Array = []
	for id: String in ids:
		if id == ref:
			continue
		pts.append(ear_pos(id) - origin)
		rs.append((float(arrivals[id]) - float(arrivals[ref])) * SPEED_OF_SOUND)
		srs.append(SPEED_OF_SOUND * sqrt(_sq(float(sigmas.get(id, 0.0)))
			+ _sq(float(sigmas.get(ref, 0.0)))))

	var got := _place(pts, rs)
	if not bool(got["ok"]):
		return _no(String(got["why"]))

	# THE UNCERTAINTY, MEASURED BY NUDGING. Each range difference is pushed by
	# one of its own sigmas, the whole solve is run again, and the distance the
	# answer moved IS that measurement's contribution. Root-sum-square over the
	# ears and the result is a metre figure derived — through the correlator's
	# sharpness and the chirp round's jitter — from things that were actually
	# measured in the room. No GDOP table, no fudge factor, no constant.
	var var_m := 0.0
	for i in rs.size():
		var bumped: Array = rs.duplicate()
		bumped[i] = float(rs[i]) + PROBE_SIGMAS * float(srs[i])
		var probe := _place(pts, bumped)
		if bool(probe["ok"]):
			var_m += _sq((probe["pos"] as Vector2).distance_to(got["pos"]))
	var sigma_m := sqrt(var_m) / PROBE_SIGMAS

	var pos: Vector2 = (got["pos"] as Vector2) + origin
	var alt: Vector2 = (got["alt"] as Vector2) + origin if bool(got["two"]) \
		else Vector2.ZERO
	var line := ("that came from %.2f, %.2f (+/- %.2f m), on %d ears"
		% [pos.x, pos.y, sigma_m, ids.size()])
	if bool(got["two"]):
		line += " - or from %.2f, %.2f, and three ears cannot choose" % [alt.x, alt.y]
	return {"ok": true, "what": "position", "pos": pos, "alt": alt,
		"bearing": rad_to_deg(atan2(pos.y - origin.y, pos.x - origin.x)),
		"mirror": 0.0, "sigma_m": sigma_m, "sigma_deg": 0.0, "ears": ids.size(),
		"line": line, "why": ""}


## (★) SOLVED, in the reference ear's own frame. `pts` and `rs` exclude the
## reference. Returns `{ok, pos, alt, two, why}`.
func _place(pts: Array, rs: Array) -> Dictionary:
	var out := {"ok": false, "pos": Vector2.ZERO, "alt": Vector2.ZERO,
		"two": false, "why": ""}
	var k := pts.size()
	if k >= 3:
		# LEAST SQUARES ON THE THREE UNKNOWNS. Normal equations, built by hand:
		# there is no linear algebra library here and a 3x3 written out is
		# smaller than the shim that would fetch one.
		var ata := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
		var atb := [0.0, 0.0, 0.0]
		for i in k:
			var p: Vector2 = pts[i]
			var r: float = rs[i]
			var row := [2.0 * p.x, 2.0 * p.y, 2.0 * r]
			var rhs := p.length_squared() - r * r
			for a in 3:
				atb[a] += float(row[a]) * rhs
				for b in 3:
					ata[a][b] += float(row[a]) * float(row[b])
		var sol := _solve3(ata, atb)
		if not bool(sol["ok"]):
			out["why"] = ("the ears are placed so that the equations cancel - "
				+ "that array cannot hold a position.")
			return out
		var x: Array = sol["x"]
		if float(x[2]) <= 0.0:
			out["why"] = "the fit puts the source behind its own arrival."
			return out
		out["pos"] = Vector2(float(x[0]), float(x[1]))
		out["ok"] = true
		return out

	# EXACTLY TWO EQUATIONS: s = g + d0·h, then a quadratic in d0.
	var p1: Vector2 = pts[0]
	var p2: Vector2 = pts[1]
	var det := 4.0 * (p1.x * p2.y - p1.y * p2.x)
	if absf(det) <= 1e-9:
		out["why"] = ("the ears are placed so that the equations cancel - "
			+ "that array cannot hold a position.")
		return out
	var b1 := p1.length_squared() - float(rs[0]) * float(rs[0])
	var b2 := p2.length_squared() - float(rs[1]) * float(rs[1])
	var g := Vector2((b1 * 2.0 * p2.y - b2 * 2.0 * p1.y) / det,
		(2.0 * p1.x * b2 - 2.0 * p2.x * b1) / det)
	var c1 := -2.0 * float(rs[0])
	var c2 := -2.0 * float(rs[1])
	var h := Vector2((c1 * 2.0 * p2.y - c2 * 2.0 * p1.y) / det,
		(2.0 * p1.x * c2 - 2.0 * p2.x * c1) / det)
	var qa := h.length_squared() - 1.0
	var qb := 2.0 * (g.x * h.x + g.y * h.y)
	var qc := g.length_squared()
	var roots: Array = []
	if absf(qa) <= 1e-12:
		if absf(qb) > 1e-12:
			roots.append(-qc / qb)
	else:
		var disc := qb * qb - 4.0 * qa * qc
		if disc < 0.0:
			out["why"] = ("those three delays do not meet anywhere - one of the "
				+ "ears heard a reflection, not the sound.")
			return out
		var sq := sqrt(disc)
		roots.append((-qb + sq) / (2.0 * qa))
		roots.append((-qb - sq) / (2.0 * qa))
	var good: Array = []
	for d0: float in roots:
		if d0 <= 0.0:
			continue
		var ok := true
		for i in 2:
			if d0 + float(rs[i]) <= 0.0:
				ok = false
		if ok:
			good.append(g + h * d0)
	if good.is_empty():
		out["why"] = ("those three delays put the source behind its own arrival "
			+ "- one of the ears heard a reflection, not the sound.")
		return out
	out["pos"] = good[0]
	out["ok"] = true
	if good.size() > 1:
		out["two"] = true
		out["alt"] = good[1]
	return out


## A 3x3 solve by Gaussian elimination with partial pivoting. `{ok, x}`.
static func _solve3(m: Array, rhs: Array) -> Dictionary:
	var a := [[0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0], [0.0, 0.0, 0.0, 0.0]]
	for i in 3:
		for j in 3:
			a[i][j] = float((m[i] as Array)[j])
		a[i][3] = float(rhs[i])
	for col in 3:
		var piv := col
		for row in range(col + 1, 3):
			if absf(float(a[row][col])) > absf(float(a[piv][col])):
				piv = row
		if absf(float(a[piv][col])) <= 1e-12:
			return {"ok": false, "x": [0.0, 0.0, 0.0]}
		var tmp: Array = a[col]
		a[col] = a[piv]
		a[piv] = tmp
		for row in range(col + 1, 3):
			var f := float(a[row][col]) / float(a[col][col])
			for j in range(col, 4):
				a[row][j] = float(a[row][j]) - f * float(a[col][j])
	var x := [0.0, 0.0, 0.0]
	for i in [2, 1, 0]:
		var s := float(a[i][3])
		for j in range(i + 1, 3):
			s -= float(a[i][j]) * float(x[j])
		x[i] = s / float(a[i][i])
	return {"ok": true, "x": x}


static func _sq(v: float) -> float:
	return v * v


func _no(why: String) -> Dictionary:
	return {"ok": false, "what": "", "pos": Vector2.ZERO, "alt": Vector2.ZERO,
		"bearing": 0.0, "mirror": 0.0, "sigma_m": 0.0, "sigma_deg": 0.0,
		"ears": 0, "line": "", "why": why}


func _refused_answer(why: String) -> Dictionary:
	_refuse(why)
	return _no(why)


func _refuse(line: String) -> bool:
	_say(line)
	return false


func _say(line: String) -> void:
	_last_line = line
	said.emit(line)


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


func last_line() -> String:
	return _last_line


func last_note() -> String:
	return _last_note


## Everything a panel would print, and no clock read to build it.
func state() -> Dictionary:
	return {"ears": _ears.size(), "events": _snips.size(),
		"self_ear": self_ear, "snippet_ms": SNIPPET_MS,
		"snippet_bytes": SNIPPET_BYTES, "wire_bytes_per_s":
		SNIPPET_B64_BYTES * EVENTS_PER_S, "budget": WIRE_BUDGET_BYTES_PER_S}
