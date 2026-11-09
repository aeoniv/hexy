class_name ChirpSync
extends RefCounted
## THE CHIRP CLOCK, WIRED — Phase 18b. The protocol half, and the rave.
##
## `scripts/net/chirp_clock.gd` is the instrument: it turns a window of room
## noise into an arrival sample and folds two arrivals into an offset. It knows
## no mesh, no speaker and no microphone, and its header documents — in prose,
## deliberately unwired — the protocol that would carry those numbers between
## two phones. THIS FILE IS THAT PROTOCOL, built to the shape that header
## specified and to no other:
##
##   1. the local phone broadcasts a CHIRP-ANNOUNCE — `{id, t_emit, precise}` —
##      at ttl=1, private-bodied, BEFORE any sound exists. The field taught this
##      ordering the hard way: announcing after `chirp_sent` meant the hearer's
##      radio hop, broker take, ear park and AudioRecord start all ran AFTER a
##      50 ms sweep that was already over, and every hearer window ever recorded
##      held only room noise — ten honest refusals per round, forever,
##   2. the hearer parks its ear, OPENS ITS WINDOW, and answers CHIRP-READY —
##      `{id}` — so the emitter knows an ear is actually listening,
##   3. on the ready the emitter opens its own window, emits the sweep, and both
##      phones run `locate()`; the hearer answers with a CHIRP-ARRIVAL —
##      `{id, t_arrive, quality}` — ttl=1,
##   4. the emitter folds each reply through `offset_between()` and `observe()`,
##      and `offset_ms(peer)` / `jitter_ms(peer)` become the table,
##   5. THE ROUND THEN RUNS BACK (R2). The landed round shares its clock AND its
##      own self-loopback lag, marked as the forward leg; the hearer arms a round
##      the other way, runs it on the next [tick], and answers with its own two
##      numbers. Only then do both phones hold a SYMMETRIZED clock — the flight
##      time cancels out of it — and the pairwise speaker correction the rave
##      needs. The whole derivation is at [THE PAIR ALGEBRA], with the field
##      measurement that forced it.
##
## PURE, THE SAME WAY THE INSTRUMENT IS. Nothing here opens a microphone, sends
## a datagram or reads a global clock. Every side effect leaves as a SIGNAL —
## `wants_chirp`, `wants_window`, `wants_send`, `wants_pattern`, `said` — and the
## clock is an injected Callable. `scripts/main.gd` is fifty lines of wiring that
## connects those five signals to the seam, the fabric and the mouth; the state
## machine underneath is provable headless against a fake transport, which is
## what `tests/chirp_sync_smoke.gd` does.
##
## NO TIMER LIVES HERE EITHER. A round is advanced by [tick], which is handed
## the time rather than asking for it, so a test can run ten chirps and two
## timeouts in a microsecond and a phone can run the same code off `_process`.
##
## THE FAILURES ARE LOUD AND THEY ARE COUNTED. A chirp whose reply never comes
## inside [REPLY_TIMEOUT_MS] is DROPPED; a chirp whose window (either phone's)
## the correlator refused on quality is REFUSED; a round that ends with fewer
## than [MIN_GOOD] good chirps REFUSES ITSELF and says why out loud. There is no
## road through this file that ends in silence, which is the project's one law.

## THE FIVE WIRE KINDS — three for the handshake, one for the rave, one for the
## measurement's other end (Phase 18e). Each names its own body key, exactly as `ask`/`answer`
## do — the kind and the key are the same word so a body cannot be read under a
## kind it was not written for, and so `PRIVATE_BODY_KEYS` can name them.
const KIND_ANNOUNCE := "chirp"
const KIND_READY := "ready"
const KIND_ARRIVAL := "arrival"
const KIND_RAVE := "rave"
## THE FIFTH KIND, and it exists because a measurement made by two phones was
## being kept by one. The initiator folds both arrival instants and learns the
## pairwise offset; the hearer, which supplied half of every one of those
## instants, learned NOTHING and answered the very next rave with "we have no
## clock together". So a round that lands now TELLS THE PEER what it measured —
## `{id, peer, offset_ms, jitter_ms}`, in the initiator's own sense of the word
## (how far ahead the PEER's clock runs from the initiator's) — and the peer
## stores the negation, which is the same physical fact read from its end.
const KIND_CLOCK := "clock"
## THE SIXTH KIND — R3, and it is the first one on this wire that is not about
## the room's own air. See `scripts/net/clock_graph.gd` for the whole argument;
## the one sentence: a clock share is ADDRESSED (`peer` names who it is about and
## every other phone drops it), so a third phone could never learn that two of
## its neighbours had measured each other, and a room of four stayed a room of
## pairs. This kind is the map — {id, edges} — it is a BROADCAST, it carries only
## two-way-verified edges this phone measured itself, and it rides at
## [ClockGraphScript.GRAPH_TTL] because a map that cannot cross the room it
## describes is not a map. Its body key and sizing live next door.
const KIND_GRAPH: String = ClockGraphScript.KIND_GRAPH  # (port batch 2) one home per wire kind (clock_graph.gd); same value "graph"
## THE FORWARD SHARE ASKS FOR A ROUND BACK; THE ANSWER ASKS FOR NOTHING — R2.
## `leg` is on the wire so a share cannot start an endless ping-pong of rounds:
## only [LEG_FORWARD] arms a reverse leg, and a reverse leg answers [LEG_BACK].
const LEG_FORWARD := 1
const LEG_BACK := 2
## HOW LONG A PHONE HOLDS AN ARMED REVERSE LEG before giving up on it. The leg is
## started by the very next [tick], so this bound only ever expires on a phone
## that was calibrating or self-testing when the share landed — and a leg that
## fires ten seconds late would be a round nobody asked for.
const REVERSE_WAIT_MS := 10000

## ttl=1 FOR ALL THREE, and the reason is the geo heartbeat's reason. A chirp
## settles a question between phones that are in one room, breathing one body of
## air; the arrival time of a sweep is meaningless to a phone that could not have
## heard it, and a rave schedule is an instruction to a speaker in that same
## room. All three are also on `EventEnvelope.PRIVATE_BODY_KEYS`, which is the
## half of the law that holds when somebody forgets the ttl.
const SYNC_TTL := 1

## TEN CHIRPS, 300 ms APART AT MINIMUM. Ten because the estimator keeps nine
## (ChirpClock HISTORY) and a round should be able to fill it; the real cadence
## is set by the handshake — announce, ready, window, arrival — so 300 ms is a
## floor against reverberation tails, not the period a stopwatch would read.
const CHIRPS_PER_ROUND := 10
const CHIRP_PERIOD_MS := 300
## Long enough for the whole handshake — announce hop, a first-chirp ear park
## (300 ms), a ready hop, an 800 ms window at both ends and the arrival hop —
## short enough that a dead peer costs one round twenty seconds and not a minute.
const REPLY_TIMEOUT_MS := 2000
## Below this many good chirps the round REFUSES rather than reporting a median
## of three. Five of ten is the point where a median is a median.
const MIN_GOOD := 5
## THE WINDOW COVERS THE WORST HOP, NOT THE BEST. Both windows open BEFORE the
## sweep now, and the sweep lands after one more radio hop plus an AudioTrack
## start — typically under 200 ms, but a congested mesh has been seen near 500.
## 800 ms holds the sweep with margin at both ends; the old 500 was sized for a
## same-device loopback and had none.
const WINDOW_MS := 800
## HOW LONG A HEARER KEEPS THE DEVICES after the last announce or reply. A round
## is ten handshakes a second or two apart; releasing between them meant ten ear
## parks (up to 300 ms each) and ten chances for the OS to hand the capture back
## to the recognizer mid-round. The lease outlives any one gap and dies with the
## round, and its expiry is the safety release the abort roads cannot reach.
const HEARER_HOLD_MS := 5000

## THE RAVE. Three seconds of lead: long enough that a mesh hop, a Kotlin thread
## and an AudioTrack cold start all fit inside it with room to spare, short
## enough that a person who pressed a button has not stopped believing in it.
const RAVE_LEAD_MS := 3000
## The pattern's own length. Mirrored in Chirp.kt's PATTERN_MS.
const PATTERN_MS := 4000
## HOW LATE A CUE MAY STILL BE, and how far in the future it may claim to be.
## A rave cue converted through a SOUND offset lands within a hop of the lead;
## one converted through a broken offset lands hours away in either direction,
## and the field watched a phone compute "rave missed by 152427518 ms" and say it
## like a number that meant something. Anything outside [0, lead + slack] is not
## a late cue, it is a cue on a clock we do not really share, and it is REFUSED
## as that rather than arithmetic'd into a sad sentence.
const RAVE_SLACK_MS := 2000
## HOW OLD A CLOCK READING MAY BE before a cue converted through it is worth a
## line in the log — R2-drift. At the 10–50 ppm two phones really differ by, a
## minute of staleness is 0.6 to 3 ms of start error, which is the point where a
## downbeat stops being one downbeat. It is NOTED and never spoken, and it never
## refuses the rave: an extrapolated clock a minute old is still far better than
## no rave, and a person who pressed a button gets a party either way. THE CURE
## IS NOT AN AUTOMATIC CHIRP — the microphone would be hearing the music.
const RAVE_STALE_MS := 60000

## A whole sentence went out, and it must be spoken as well as printed. ONE PER
## ROUND, plus the refusals: a round announces itself, and a round answers.
signal said(line: String)
## A DIAGNOSTIC. Logged, put on the panel's round row, and NOT SPOKEN.
##
## THE LAW IS never-SILENT, NOT always-SPOKEN, and the field taught the
## difference: a Galaxy Fold whose speaker never chirped produced ten per-chirp
## refusals, and because every one of them rode `said`, the owner heard ten
## number-strings read aloud — "chirp 3: no chirp in this window (quality 1.27,
## needs 1.80)" — for one fault with one cause. The numbers are exactly right
## for a log and exactly wrong for a mouth. So the two roads are two signals:
## `noted` is the log, `said` is the mouth, and neither is silence.
signal noted(line: String)
## A round ended well. `offset_ms`/`jitter_ms` are the table's, not this round's.
signal round_done(peer: String, offset_ms: float, jitter_ms: float,
	good: int, dropped: int, refused: int)
## Ask the seam for the sweep.
signal wants_chirp()
## Ask the seam for one window of PCM.
signal wants_window(ms: int)
## Hand one envelope body to the fabric, at this ttl.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## Start the rave pattern this many milliseconds from now, on the local clock.
## `track_hash` is the shared track's hash if the rave named one, else "" — the
## deck falls back to the generated beat exactly as it did before R4.
signal wants_pattern(delay_ms: int, track_hash: String)
## PLAY IT THIS SLIGHTLY WRONG — R2-drift. A player's pitch scale, 1.0 for
## "as recorded", emitted IMMEDIATELY BEFORE the `wants_pattern` it belongs
## to so a deck can never start a track at last party's rate. The whole argument
## for the number and its sign is at `ChirpClock.pitch_for_ppm`; this file only
## computes it and hands it over, exactly as it does with the delay, because a
## file that reached for a player node would stop being provable headless.
signal wants_rate(scale: float)
## A CALIBRATION LANDED and it should outlive the app. `scripts/net/chirp_cal.gd`
## owns the file; this file owns no file at all, which is the header's promise.
signal wants_cal_saved(lag_ns: int)

const ChirpClockScript = preload("res://scripts/logic/mesh/chirp_clock.gd")
## THE GRAPH — R3. Pure, like the instrument, and it holds the whole argument for
## path composition, the jitter budget and the staleness bound. This file owns
## the PROTOCOL half of R3 and nothing of its arithmetic.
const ClockGraphScript = preload("res://scripts/logic/mesh/clock_graph.gd")

## Whose id goes on the chirps we mint. Set by the wiring; "" off a fabric.
var fabric_id := ""

var _clock: RefCounted = null
## THE THIRD-PARTY EDGES — R3. Built here, never injected: it is pure arithmetic
## with no clock of its own, and every instant it holds arrived through this file.
var _graph: RefCounted = ClockGraphScript.new()
var _now_ns: Callable = Callable()

## THE MICROPHONE IS NOT OURS UNTIL WE ASK — Phase 18c, and the field measured
## why. The Fold 4's self test recorded 24000 samples at rms 0.0017 while the
## workshop's VOICE row said the ear was armed: Android hands capture to the
## recognition service and gives every other AudioRecord client SILENCED frames.
## Every window this file opens — a round's, a hearer's, a self test's — now
## goes through a gate first, and the gate parks the ear.
##
## INJECTED, LIKE THE CLOCK, so this file stays as pure as its header promises:
## `mic_take` returns `{ok, why}` and `mic_free` gives the devices back. An
## INVALID Callable ALLOWS — a test rig and a desktop have no devices to
## arbitrate, and a protocol that refused to run without a broker would be
## untestable. A gate that refuses is spoken, never swallowed.
var mic_take: Callable = Callable()
var mic_free: Callable = Callable()
## IS THE MOUTH SPEAKING RIGHT NOW? INJECTED, like the clock and the gate, and
## an INVALID Callable means "quiet" so a test rig and a desktop behave.
##
## THE FIELD FAULT THIS EXISTS FOR, AND IT IS THE ONE THAT MADE TEN ROUNDS DEAF.
## The loopback self test passed on the same handset at quality 5.29 — the
## speaker sounded, the microphone heard it, the correlator found it. The ROUND,
## on the same phone, minutes later, scored 1.03 on all ten windows. The one
## thing the round does that the self test does not is TALK: the round opened by
## speaking its own announcement, and a spoken hex mesh id takes many seconds to
## read, so text-to-speech owned the output stream while every sweep of the round
## was asked for. On a phone with no UNPROCESSED source — which is what
## `no_unprocessed_source` says, and both handsets said it — capture falls back to
## VOICE_RECOGNITION, whose echo canceller exists precisely to remove what this
## phone's own speaker is playing. The sweep was emitted into a duck and subtracted
## out of the capture, and the round dutifully reported the room.
##
## So a chirp waits for the mouth. This is a HOLD, not a refusal: the round's
## next chirp is deferred while a sentence is in the air, and the deferral is
## noted once per round rather than once per tick.
var mouth_busy: Callable = Callable()
## Said once per round when the mouth first pushes a chirp back.
var _waited_for_mouth := false
## IS THE MUSIC PLAYING OR CUED RIGHT NOW? INJECTED exactly the way [mouth_busy]
## is, and an INVALID Callable means "quiet" so a test rig and a desktop behave.
##
## THE FIELD FAULT, AND IT IS THE MOUTH'S FAULT WEARING A DIFFERENT HAT. A rave
## was cued in the middle of a two-way exchange and the reverse leg ran straight
## into four minutes of music: ten chirps, ten refusals — "no chirp in this
## window, quality 1.1" — because the correlator was asked to find a 50 ms sweep
## under a song playing out of the same grille. The second pair point was never
## booked, so the drift (which needs two completed exchanges 60 s apart) was
## never established at all. The law is therefore symmetric and it has two
## halves, one per direction:
##
##   * NO ROUND, LEG, SELF TEST OR CALIBRATION MAY START while the deck is armed
##     or playing. A round refuses out loud; an armed reverse leg WAITS, noted
##     once, and runs when the music stops if it is still inside
##     [REVERSE_WAIT_MS].
##   * A LOCAL RAVE ASKED DURING ONE OF THOSE ROADS IS REFUSED, not queued — see
##     [rave]. AN INCOMING CUE IS NOT: it carries a hard schedule that cannot be
##     moved, so the local road is thrown away instead — see [_yield_to_rave].
var deck_busy: Callable = Callable()
## Noted once while an armed leg back waits for the music to finish.
var _waited_for_deck := false

## How many roads here are holding the pair. A hearer answering somebody else's
## round while our own runs is two, and a single flag would release on the first
## of the two to finish — which is a microphone taken back mid-window.
var _mic_holds := 0

# ── the round we are running (initiator) ─────────────────────────────────────
var _peer := ""
var _active := false
var _seq := 0
var _sent := 0
var _good := 0
var _dropped := 0
var _refused := 0
var _await := false
## Announced, but the peer's ear is not yet confirmed open: no window, no sound.
var _ready_wait := false
var _cur_id := ""
var _cur_deadline_ns := 0
var _next_at_ns := 0
## Our own arrival for the chirp in flight, 0 when the window has not landed.
var _local_ns := 0
## The peer's, and the quality it came with. 0 / -1 when nothing has replied.
var _peer_ns := 0
var _peer_q := -1.0
## Set when either side's window was refused on quality, so the fold counts it
## once as REFUSED rather than waiting out the clock and counting it DROPPED.
var _spoiled := false
## THIS ROUND'S OFFSETS, HELD BACK UNTIL THE ROUND HAS EARNED THEM.
##
## `observe()` used to be called the instant a chirp folded, which meant a round
## that refused itself at the end — four good chirps, or one, or none of the
## acoustically-good five the law demands — had ALREADY written its handful of
## observations into the table, permanently. The spoken verdict said "refused"
## and the panel, the rave and every later round then read a clock built out of
## exactly the samples the verdict had just disowned. A round now stages its
## folds here and COMMITS THEM IN ONE MOVE, or not at all: below [MIN_GOOD] the
## table is untouched and the phone still knows it has no clock.
var _staged: Array[float] = []

# ── the round somebody else is running (hearer) ──────────────────────────────
## Announced ids we owe an arrival for, oldest first. Chirps are strictly
## sequential and 300 ms apart, so the oldest unanswered announce is the one a
## freshly-located window belongs to — no clock comparison required, which is
## the point, since the clocks are the thing in dispute.
var _pending: Array[String] = []
var _hearing := false
var _heard_from := ""
## When the hearer's device lease runs out, on the injected clock. Refreshed by
## every announce and every reply; checked by [tick] whether a round runs or not.
var _hear_lease_ns := 0

## THE SELF TEST IS IN FLIGHT: one window was asked for, on our own behalf, and
## the next one through [on_window] belongs to it and to no round.
var _self_test := false

# ── the speaker's own lag (R1) ───────────────────────────────────────────────

## THIS HANDSET'S OUTPUT+INPUT PIPELINE LATENCY, in nanoseconds, or 0 for a phone
## that has never been calibrated. Set by [calibrate], and set by the wiring at
## boot from `scripts/net/chirp_cal.gd`'s stored value.
##
## THE WHOLE ARGUMENT for what it is and why each phone subtracts ITS OWN lives at
## `ChirpClock.CAL_CHIRPS`, beside the arithmetic. The one sentence: the chirp
## clock times when sound ARRIVES, the rave needs to control when sound LEAVES,
## and the difference is a number that is different on every handset. Zero is a
## working phone, not a broken one — the correction is then a subtraction of
## nothing and the rave behaves exactly as it did before R1.
var self_lag_ns := 0
## A calibration is in flight, and the next windows belong to it.
var _cal := false
## When we asked the speaker for the sweep now in the air, on the injected clock.
var _cal_cmd_ns := 0
## Chirps still to fire in this calibration, and the lags that passed.
var _cal_left := 0
var _cal_lags: Array[float] = []
var _cal_refused := 0

# ── THE PAIR ALGEBRA (R2) ────────────────────────────────────────────────────
#
# WHAT R1 GOT WRONG, AND IT WAS NOT THE ARITHMETIC. R1 had every phone subtract
# its OWN whole self-loop from its OWN rave schedule. Work it through and that is
# right — but ONLY IF EVERY PHONE IN THE ROOM IS CALIBRATED. It is a PAIR
# correction written as two halves, and neither half knew whether the other one
# existed. In the field one handset carried 203 ms and the other 246 ms, and any
# moment where one of them was applying its half alone put the room a whole
# pipeline apart — hundreds of milliseconds, in the direction that reads as
# "worse than before". A correction whose failure mode is the size of the whole
# quantity it corrects must not be applied blind. So it is made pairwise, both
# loops go on the wire, and a missing one is a REFUSAL to correct rather than a
# half-correction.
#
# THE NOTATION. Every phone X has a clock reading T + C_X at true instant T, an
# OUTPUT lag Out_X (asked-to-play → sound leaves the grille) and an INPUT lag
# In_X (sound at the grille → the sample the correlator lands on). Its
# self-loopback calibration measures the WHOLE loop and nothing finer:
#
#     Loop_X = Out_X + In_X                                    [calibrate()]
#
# and `f` is the flight time between the two handsets, a metre being 2.9 ms.
#
# ONE ROUND, ONE DIRECTION. A emits; BOTH phones record the SAME emission, so the
# emission instant cancels and `Out_A` NEVER ENTERS — that is `ChirpClock`'s
# whole argument, and it is why this file's raw measurement is not what a
# request/response protocol would produce. A's own window is its own loopback
# (distance ~0), B's is one flight away:
#
#     A_arrival = t_emit + In_A + C_A
#     B_arrival = t_emit + f + In_B + C_B
#
# and `offset_between(local, peer) = peer − local`, so what A's round measures is
#
#     raw(A→B) = D + f + (In_B − In_A),      D := C_B − C_A                 (1)
#
# i.e. THE TRUE OFFSET PLUS THE FLIGHT PLUS THE INPUT-LAG DIFFERENCE. Run the
# round the other way and B measures, in B's own sense,
#
#     raw(B→A) = −D + f + (In_A − In_B)                                     (2)
#
# THE SHARE IS NEGATED ON RECEIPT (the convention at [rave_local_start_ns]), so
# once both legs have run, EACH PHONE HOLDS TWO NUMBERS IN ITS OWN SENSE: what it
# measured (`mine`) and minus what the peer measured (`theirs`). For A:
#
#     mine   = raw(A→B)  = D + f + (In_B − In_A)
#     theirs = −raw(B→A) = D − f + (In_B − In_A)
#
#     THE SYMMETRIZED CLOCK:  sym = (mine + theirs)/2 = D + (In_B − In_A)    (3)
#
# THE FLIGHT CANCELS OUTRIGHT. It is a SUM here and not a difference precisely
# because the receipt already negated one of them; (3) is the same
# "(raw(A→B) − raw(B→A))/2" written after that negation, and getting that sign
# backwards would double the offset instead of halving the error, which is why
# `_the_two_way_round` asserts the exact predicted number and not a bound.
#
# WHAT THE RAVE ACTUALLY NEEDS, and it is not the clock. Two phones agree to make
# a sound at one mesh instant; A commands its speaker at S_A on A's clock and B at
# S_B on B's, and the ROOM hears them coincide when
#
#     S_A − C_A + Out_A = S_B − C_B + Out_B
#     ⇒  S_B = S_A + D + (Out_A − Out_B)                                    (4)
#
# A follower converts the cue with its own table: local = t_start − offset(sender),
# and offset(sender) at B is −sym, so B's uncorrected schedule is
#
#     S_B(naive) = S_A + D + (In_B − In_A)                                  (5)
#
# Subtract (5) from (4) and the correction B still owes is
#
#     (Out_A − Out_B) − (In_B − In_A)
#         = (Out_A + In_A) − (Out_B + In_B)
#         = Loop_A − Loop_B                                                 (6)
#
# WHICH IS A DIFFERENCE OF EXACTLY THE TWO NUMBERS `calibrate()` ALREADY
# MEASURES. Out and In never have to be separated — the one thing a single phone
# cannot do acoustically is the one thing this does not need. So:
#
#   * THE CUE SENDER SCHEDULES PLAINLY. Its own loop is already inside (6) on the
#     far end, and shifting itself as well would count it twice.
#   * EACH FOLLOWER ADDS (Loop_sender − Loop_self) MILLISECONDS to its delay.
#   * IF EITHER LOOP IS UNKNOWN the correction is SKIPPED and noted. The clock is
#     still the symmetrized one, which is strictly better than R1's; what is
#     refused is the half-correction that made the field worse.
#
# The field's own numbers, as the suite runs them: Fold Loop 203, A22 Loop 246.
# Fold cues, A22 follows, and the A22 shifts by 203 − 246 = −43 ms — it starts 43
# ms EARLY, and the two grilles move together.

## WHAT THE PEER MEASURED AND WHAT THE PEER IS, per peer id:
##   `theirs`  float  the peer's own one-way round, ALREADY NEGATED into our
##                    sense, or absent when the peer has not run its leg,
##   `mine`    float  our own one-way round against it, or absent,
##   `loop_ms` float  the peer's self-loopback lag, absent until it says.
## Kept OUT of `ChirpClock`'s median table on purpose: that table answers "what
## have I measured", and these are the pair's books.
var _pair: Dictionary = {}
## A share asked us for a round back: whose, and by when it stops being worth
## running. Started by [tick] and never from inside [on_event], so an incoming
## event can arm a round but can never begin one under another road's feet.
var _reverse_due := ""
var _reverse_at_ns := 0
## THIS ROUND IS THE ANSWER TO SOMEBODY'S SHARE. Its verdict is NOTED, not
## spoken — the spoken line is the pair's, once both legs are in hand.
var _reverse_leg := false

## PEERS WHOSE DRIFT HAS ALREADY BEEN SPOKEN ONCE — R2-drift. A rate is
## established once per peer and announced once; every later refinement of it is
## NOTED. See the `noted` signal's header for the law this obeys: a number that
## changes by a tenth of a ppm every round is a log line, not a sentence.
var _rate_said: Dictionary = {}

var _last_line := ""
## The last DIAGNOSTIC, which is a different thing from the last sentence.
var _last_note := ""


## `now_ns` is a Callable returning monotonic nanoseconds ON THE SAME CLOCK THE
## WINDOWS ARE STAMPED IN — see the convention at [rave_local_start_ns], which is
## the one place it is written down. `clock` is a ChirpClock. Both injected,
## neither reached for.
func _init(clock: RefCounted = null, now_ns: Callable = Callable()) -> void:
	_clock = clock if clock != null else ChirpClockScript.new()
	_now_ns = now_ns


func clock() -> RefCounted:
	return _clock


func graph() -> RefCounted:
	return _graph


func _now() -> int:
	return Clock.ns(_now_ns)


# ── the wire shapes, pure ────────────────────────────────────────────────────

static func make_announce(id: String, t_emit_ns: int, precise: bool) -> Dictionary:
	return {KIND_ANNOUNCE: {"id": id, "t_emit": t_emit_ns, "precise": precise}}


## THE READY. One id, nothing else: it means "my ear is open for this chirp".
static func make_ready(id: String) -> Dictionary:
	return {KIND_READY: {"id": id}}


static func make_arrival(id: String, t_arrive_ns: int, quality: float) -> Dictionary:
	return {KIND_ARRIVAL: {"id": id, "t_arrive": t_arrive_ns, "quality": quality}}


## `track` is the SHA-256 hash of the track the sender would have the room play
## instead of the generated beat — R4, the seam `scripts/net/track_pool.gd`
## fills. "" (the default) means "no shared track, play the beat", exactly the
## behaviour every rave had before this field existed.
static func make_rave(id: String, t_start_ns: int, pattern_ms: int,
		track_hash: String = "") -> Dictionary:
	return {KIND_RAVE: {"id": id, "t_start": t_start_ns, "pattern_ms": pattern_ms,
		"track": track_hash}}


## THE CLOCK SHARE. `peer` is who the offset is ABOUT — the phone whose clock the
## sender measured — and it is on the wire so a third phone in the room cannot
## mistake somebody else's pairwise number for its own.
## `loop_ms` is the sender's own self-loopback lag (0 = never calibrated) and
## `leg` says whether a round back is being asked for. Both default so that the
## four-argument call every older road makes still produces a whole body.
static func make_clock(id: String, peer: String, offset_ms_value: float,
		jitter_ms_value: float, loop_ms_value: float = 0.0,
		leg: int = LEG_FORWARD) -> Dictionary:
	return {KIND_CLOCK: {"id": id, "peer": peer, "offset_ms": offset_ms_value,
		"jitter_ms": jitter_ms_value, "loop_ms": loop_ms_value, "leg": leg}}


## THE MAP — R3. Both halves live in `clock_graph.gd`, beside the sizing block
## that decided the row shape; these two are here so every wire kind can be
## reached from the one file that sends it.
static func make_graph(id: String, edges: Array) -> Dictionary:
	return ClockGraphScript.make_graph(id, edges)


static func graph_of(body: Variant) -> Dictionary:
	return ClockGraphScript.graph_of(body)


## Junk reads as absence, the way every optional field on this wire does.
static func _sub(body: Variant, key: String, fields: Array) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(key, null)
	if not (d is Dictionary):
		return {}
	for f: String in fields:
		if not (d as Dictionary).has(f):
			return {}
	if not (String((d as Dictionary).get("id", "")) != ""):
		return {}
	return d as Dictionary


static func announce_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_ANNOUNCE, ["id", "t_emit", "precise"])


static func ready_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_READY, ["id"])


static func arrival_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_ARRIVAL, ["id", "t_arrive", "quality"])


static func rave_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_RAVE, ["id", "t_start", "pattern_ms"])


static func clock_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_CLOCK, ["id", "peer", "offset_ms", "jitter_ms"])


## ═══ THE CONVENTION. WRITTEN ONCE, HERE, AND EVERY USE OBEYS IT. ═══════════
##
## THE SIGN. For a peer P, `ChirpClock.offset_ms(P)` is
##
##     offset(P) = P's clock − our clock,   in milliseconds
##
## i.e. POSITIVE MEANS P'S CLOCK READS AHEAD OF OURS. It comes from
## `offset_between(local_arrival, peer_arrival) = peer − local`, and there are
## exactly three consumers, all of which follow from that one line:
##   * [rave_local_start_ns] SUBTRACTS it — an instant P names is that much
##     earlier here,
##   * [KIND_CLOCK] is sent in the INITIATOR's sense and NEGATED on receipt,
##     because offset(A) from B is minus offset(B) from A,
##   * the panel prints it as "+x ms" meaning "their clock is x ms ahead".
##
## THE BASE, AND IT IS THE HALF THE FIELD CAUGHT US ON. Both `t_start_ns` and
## [_now] must be on THE SAME MONOTONIC CLOCK THE ARRIVAL STAMPS ARE ON — the
## audio HAL's, which on Android is `System.nanoTime()`, counting from BOOT.
## Godot's own engine-start tick counter IS NOT THAT CLOCK. Two
## phones once measured 152,434,355.8 ms apart at 0.3 ms jitter — a true,
## acoustic, ten-sweep number — and then a three-second cue landed 151,971,710 ms
## in the past, because the offset was folded out of nanoTime and the cue was
## stamped in ticks, so each phone's own uptime-at-launch (42 hours on one, 7.7
## minutes on the other) leaked into the subtraction. A SIGN ERROR SHOWS UP AS A
## DOUBLED OFFSET; A BASE ERROR SHOWS UP AS NOTHING AT ALL until a party fails.
## The injected `now_ns` is therefore `chirp_sense.now_nanos()` and not Godot's
## own, and `tests/chirp_sync_smoke.gd` gives its two fake phones two separate
## bases so that mixing them again cannot pass.
## ═══════════════════════════════════════════════════════════════════════════
##
## THE RAVE'S ONE PIECE OF ARITHMETIC, and it is one line so it can be pinned.
## `t_start_ns` is an instant on the EMITTER'S clock; `offset_ms` is what
## `ChirpClock.offset_ms(emitter)` says here — how far AHEAD the emitter's clock
## runs from ours, per the convention above. Subtracting it lands the same
## instant on our own clock.
static func rave_local_start_ns(t_start_ns: int, offset_ms_value: float) -> int:
	return t_start_ns - int(round(offset_ms_value * 1_000_000.0))


# ── the microphone, before any window ────────────────────────────────────────

## TAKE THE DEVICES OR REFUSE ALOUD. `what` names the road that wanted them, so
## the sentence a person hears says which thing did not happen. Returns false
## having already spoken; a caller adds nothing.
func _mic_grab(what: String) -> bool:
	if _mic_holds > 0:
		_mic_holds += 1
		return true
	if not mic_take.is_valid():
		_mic_holds = 1
		return true
	var answer: Variant = mic_take.call()
	var ok := false
	var why := ""
	if answer is Dictionary:
		ok = bool((answer as Dictionary).get("ok", false))
		why = String((answer as Dictionary).get("why", ""))
	else:
		ok = bool(answer)
	if not ok:
		return _refuse("%s: %s" % [what, why if why != "" else "the microphone is busy"])
	_mic_holds = 1
	return true


## GIVE THEM BACK. Called on EVERY road out of a window — the good one, the
## refused one and the aborted one — because a microphone released on only two
## of three roads is a microphone that is sometimes never released.
func _mic_drop() -> void:
	if _mic_holds <= 0:
		return
	_mic_holds -= 1
	if _mic_holds == 0 and mic_free.is_valid():
		mic_free.call()


## Do we hold the devices right now? On the panel and in the suite.
func holding_mic() -> bool:
	return _mic_holds > 0


# ── a round ──────────────────────────────────────────────────────────────────

## START A SYNC ROUND against one peer. Refuses out loud with no peer, and
## refuses out loud if a round is already running rather than interleaving two
## sets of chirps nobody could tell apart.
func sync_round(peer: String) -> bool:
	if peer == "":
		return _refuse("no peer to set a clock with")
	if _active:
		return _refuse("still syncing with %s" % _peer)
	# THE THREE PEERLESS ROADS AND THE ROUND ARE ALL ONE MICROPHONE. A round
	# started over a calibration would take the calibration's windows.
	if _cal:
		return _refuse("still timing my own speaker - the clock can wait")
	# AND THE MUSIC IS ONE MICROPHONE WITH THEM. See [deck_busy]: a round run
	# under the deck is ten sweeps looked for underneath a song, and the field
	# watched all ten of them refuse in a row.
	if _deck_busy():
		return _refuse("the music is playing - the clock can wait")
	# THE ROLES ARE EXCLUSIVE, AND THE LEASE IS RETIRED BEFORE THE ROUND, NOT
	# DURING IT — Phase 18d, and the field's "B can never answer A afterwards".
	# The hearer's lease outlives the round it served by up to HEARER_HOLD_MS, so
	# a phone that has just answered somebody else's ten chirps is still holding
	# the devices when a thumb asks it to run its own. The old code let
	# `_mic_grab` short-circuit on that stale hold: the round then ran WITHOUT
	# ever parking the ear (the park happens inside the gate's take, which was
	# never reached), and the lease could expire mid-round and give the pair back
	# under the round's feet. Retiring first costs one park and buys a round that
	# starts from the same state whether or not this phone was just a hearer.
	_retire_hearing("the hearer's lease is retired - my own round starts")
	# THE DEVICES BEFORE THE ROUND, not before the first window: ten windows
	# with the ear re-arming between them is ten chances for the OS to hand the
	# capture back to the recognizer, and the round would measure zeros again.
	if not _mic_grab("I can't set the clock with %s" % peer):
		return false
	_peer = peer
	_active = true
	_sent = 0
	_good = 0
	_dropped = 0
	_refused = 0
	_await = false
	_staged.clear()
	_waited_for_mouth = false
	# A ROUND IS A PLAIN ROUND UNTIL [tick] SAYS OTHERWISE. Set here so a stale
	# flag from an aborted leg cannot make the next thumb-pressed round silent.
	_reverse_leg = false
	# EVERY PER-CHIRP FIELD, NOT MERELY `_await`. A round that ended on a road
	# that skipped `_finish_chirp` — the dead-speaker abort — left `_ready_wait`
	# true and `_cur_id` set, and the next round's first READY was then matched
	# against a chirp id from the last one and dropped on the floor. Rounds are
	# idempotent from here down or they are not idempotent at all.
	_clear_chirp()
	_next_at_ns = _now()
	# NOTED, NOT SPOKEN — Phase 18e, and it is the acoustic half of the fix as
	# much as the speech-discipline half. ONE SPOKEN VERDICT PER ROUND is the law,
	# and this sentence was the second one; worse, it was spoken INTO the round it
	# announced. See [mouth_busy]: a mesh id read aloud is many seconds of this
	# phone's own speaker, and every sweep emitted underneath it was ducked and
	# echo-cancelled back out of the capture. The round still announces itself —
	# on the panel, in the log and in the transcript — it simply does not do it
	# through the speaker it is about to measure with.
	_note("setting the clock with %s - ten chirps" % peer)
	return true


## EVERY FIELD THAT BELONGS TO ONE CHIRP, back to its between-chirps value. Named
## and called from all four roads a chirp can end on, because a reset written out
## four times is a reset that is three quarters right.
func _clear_chirp() -> void:
	_await = false
	_ready_wait = false
	_cur_id = ""
	_local_ns = 0
	_peer_ns = 0
	_peer_q = -1.0
	_spoiled = false


## GIVE UP THE HEARER ROLE, WHOLE. The lease, the owed replies and the device
## hold go together — a lease dropped without its `_pending` leaves this phone
## owing arrivals it has no ear for, and a `_pending` cleared without the hold
## leaks a microphone. Idempotent: calling it on a phone that was never hearing
## does nothing and says nothing.
func _retire_hearing(why: String) -> void:
	_pending.clear()
	_hear_lease_ns = 0
	if not _hearing:
		return
	_hearing = false
	_mic_drop()
	_note(why)


func running() -> bool:
	return _active


func round_peer() -> String:
	return _peer


## THE HEARTBEAT. Hand it the monotonic nanosecond and it advances the round:
## fires the next chirp when its period has passed, and gives up on a chirp
## whose reply never came. It ALSO retires the hearer's device lease — that
## check runs whether a round is running or not, because a hearer whose emitter
## died mid-round is holding a microphone no road out will ever release.
func tick(now_ns: int) -> void:
	if _hearing and now_ns >= _hear_lease_ns:
		_retire_hearing("the hearer's lease ran out - the ear goes back")
	# THE LEG BACK STARTS HERE AND NOWHERE ELSE (R2). A share that arrived while
	# this phone was calibrating, self-testing or running its own round ARMS the
	# leg; the moment those are over, the very next tick runs it. Starting it from
	# inside `on_event` would begin a round underneath whatever road was already
	# holding the microphone, which is the exact class of fault the lease and the
	# role guards exist for.
	if _reverse_due != "":
		if now_ns >= _reverse_at_ns:
			var stale := _reverse_due
			_reverse_due = ""
			_note("%s's clock share went stale before I could answer it" % stale)
		# THE MUSIC HOLDS THE LEG BACK, IT DOES NOT KILL IT — see [deck_busy], and
		# this is the exact fault the field logged: a leg back that started under a
		# rave refused ten chirps in a row and the pair's second point was never
		# booked. The leg keeps its own staleness bound, so a song longer than
		# [REVERSE_WAIT_MS] retires it through the branch above rather than running
		# a round nobody would hear.
		elif _deck_busy():
			if not _waited_for_deck:
				_waited_for_deck = true
				_note("holding the leg back while the music plays")
		elif not (_active or _cal or _self_test):
			var who := _reverse_due
			_reverse_due = ""
			_waited_for_deck = false
			if sync_round(who):
				_reverse_leg = true
				_note("answering %s's clock share with a round the other way" % who)
	if not _active:
		return
	if _await:
		if now_ns >= _cur_deadline_ns:
			_dropped += 1
			_finish_chirp(now_ns)
		return
	if _sent >= CHIRPS_PER_ROUND:
		_finish_round()
		return
	if now_ns >= _next_at_ns:
		# THE MOUTH GOES FIRST, AND THE CHIRP WAITS FOR IT. See [mouth_busy]: a
		# sweep emitted under this phone's own text-to-speech is a sweep the echo
		# canceller removes from the capture, and the round measures the room it
		# was talking over. The wait is bounded by nothing here on purpose — the
		# chirp's own reply timeout is what ends a chirp, and a mouth that never
		# stops is a fault the voice lane says out loud in its own words.
		if _mouth_speaking():
			if not _waited_for_mouth:
				_waited_for_mouth = true
				_note("holding the chirps while I finish speaking")
			_next_at_ns = now_ns + CHIRP_PERIOD_MS * 1_000_000
			return
		_begin_chirp(now_ns)


func _mouth_speaking() -> bool:
	return mouth_busy.is_valid() and bool(mouth_busy.call())


## IS THE DECK ARMED OR PLAYING? An unwired callable is a quiet deck.
func _deck_busy() -> bool:
	return deck_busy.is_valid() and bool(deck_busy.call())


func _begin_chirp(now_ns: int) -> void:
	_cur_id = "%s:k%d" % [fabric_id, _seq]
	_seq += 1
	_sent += 1
	_await = true
	_ready_wait = true
	_local_ns = 0
	_peer_ns = 0
	_peer_q = -1.0
	_spoiled = false
	_cur_deadline_ns = now_ns + REPLY_TIMEOUT_MS * 1_000_000
	_next_at_ns = now_ns + CHIRP_PERIOD_MS * 1_000_000
	# THE ANNOUNCE GOES OUT BEFORE ANY SOUND EXISTS, and nothing else happens
	# until the peer's READY comes back. The field measured the old order's
	# corpse twice: announcing after `chirp_sent` gave the hearer a radio hop, a
	# broker take, a 300 ms ear park and an AudioRecord start to spend AFTER a
	# 50 ms sweep that was already over — so every hearer window ever recorded
	# held only room noise, and every round refused itself with perfect numbers.
	wants_send.emit(KIND_ANNOUNCE, make_announce(_cur_id, now_ns, false),
		SYNC_TTL)


## THE PEER'S EAR IS OPEN. Now, and only now, our own window opens and the
## speaker moves — the ordering the whole handshake exists to guarantee.
func _on_peer_ready() -> void:
	_ready_wait = false
	# OUR OWN WINDOW IS STILL ASKED FOR FIRST. The microphone must already be
	# running when the speaker moves, or the emitter measures its own sweep from
	# a window that started after it — an error in the direction that looks like
	# a perfectly plausible offset.
	wants_window.emit(WINDOW_MS)
	wants_chirp.emit()


## The speaker answered: the sweep really left. The announce is long gone — it
## had to precede the sound, see [_begin_chirp] — and the fold needs only the
## two ARRIVAL instants, so nothing rides the wire here. The seam stays wired
## to this so a fault on the same road still reaches [on_emit_failed].
func on_chirp_sent(_t_emit_ns: int, _precise: bool) -> void:
	pass


## THE SPEAKER NEVER MOVED, and the round must learn it from the seam.
##
## THE FIELD FAULT THIS EXISTS FOR. A Galaxy Fold's AudioTrack came back
## uninitialised ten times; the emitter made no sound at all, and because
## nothing told the round, the round ran ten deaf windows, refused every one of
## them on quality, and ended two seconds later with a verdict about ROOM NOISE.
## Every number in that verdict was true and every one of them pointed at the
## wrong thing. A chirp that was announced but never sounded is a LIE on the
## wire, so the round ends at the first one, with one sentence naming the
## speaker — not the room.
func on_emit_failed(why: String) -> void:
	if not _active:
		_note("the speaker refused a chirp (%s)" % why)
		return
	_active = false
	_clear_chirp()
	# THE ABORT ROAD GIVES THE DEVICES BACK TOO. This is the exit that used to
	# be easiest to forget: nothing here reaches `_finish_round`.
	_mic_drop()
	_note("emit failed: %s" % why)
	_say("my speaker won't chirp - the clock with %s is off" % _peer)


## WHICH SEAM FAULTS MEAN THE SWEEP NEVER LEFT. A degradation is not a death:
## `no_unprocessed_source` and `no_audio_timestamp` both mean the chirp SOUNDED
## and the measurement is merely coarser, and a round that aborted on those
## would refuse itself on every honest phone that lacks a HAL timestamp. Only
## the emit road's own failures end a round.
static func is_emit_fault(why: String) -> bool:
	# `audiotrack_played_nothing` is the third Fold 4 lesson: a track that built,
	# took its buffer and reported a state, and whose PLAYBACK HEAD never moved a
	# frame. Construction is not sound, and a round that trusted the construction
	# spent ten chirps producing a verdict about the room. It is fatal.
	for dead: String in ["audiotrack_uninitialised", "audiotrack_played_nothing",
			"emit_failed", "write_short"]:
		if why.begins_with(dead):
			return true
	return false


## ONE WINDOW OF PCM CAME BACK. Whichever role we are in, it gets correlated
## exactly once and the answer is used exactly once: as our own arrival if we
## are the phone running the round, as a reply if somebody else is.
func on_window(pcm: PackedByteArray, t0_nanos: int, _precise: bool) -> void:
	var found: Dictionary = _clock.locate(pcm)
	var ok := bool(found.get("ok", false))
	var idx := int(found.get("index", -1))
	var q := float(found.get("quality", 0.0))
	var arrive := ChirpClockScript.arrival_nanos(t0_nanos, idx) if ok else 0
	# THE SELF TEST OWNS THIS WINDOW BEFORE ANY ROUND DOES. It is guarded against
	# ever running while a round runs, so the branch cannot steal a chirp's
	# window — it is first only so the flag is a decision and not a race.
	if _self_test:
		_self_verdict(pcm, ok, idx, q, String(found.get("why", "")))
		return
	# AND THE CALIBRATION OWNS ITS OWN FIVE, for the same reason: it is guarded
	# against ever running beside a round or a self test, so this branch is a
	# decision rather than a race.
	if _cal:
		_cal_window(t0_nanos, ok, idx, q, String(found.get("why", "")))
		return
	if _active and _await:
		if ok:
			_local_ns = arrive
		else:
			_spoiled = true
			# NOTED, NEVER SPOKEN. See the `noted` signal's header: this is the
			# line the field heard ten times in a row, for one fault.
			_note("chirp %d: %s" % [_sent, String(found.get("why", "no arrival"))])
		_try_fold()
		return
	_hear_window(arrive, q)


## THE HEARER'S HALF. Answer the oldest announce we still owe, well or badly —
## a refusal reported as `t_arrive=0` is counted by the emitter as REFUSED,
## where silence would have been counted as DROPPED, and the two are different
## faults with different fixes.
func _hear_window(arrive_ns: int, quality: float) -> void:
	if _pending.is_empty():
		return
	var id: String = _pending.pop_front()
	wants_send.emit(KIND_ARRIVAL, make_arrival(id, arrive_ns, quality), SYNC_TTL)
	_hear_lease_ns = _now() + HEARER_HOLD_MS * 1_000_000
	if not _pending.is_empty():
		# Still owed: keep the ear open for the next one.
		wants_window.emit(WINDOW_MS)
	# NOTHING OWED IS NOT NOTHING COMING. The round is ten announces a second or
	# two apart; the devices stay held under the lease so the next chirp does
	# not pay for another ear park — [tick] releases them when the lease dies.


## FOLD, WHEN BOTH HALVES ARE IN HAND. Either half being refused ends the chirp
## as refused; both being good folds one observation through the estimator.
func _try_fold() -> void:
	if _spoiled:
		_refused += 1
		_finish_chirp(_now())
		return
	if _local_ns == 0 or _peer_q < 0.0:
		return
	if _peer_ns == 0 or _peer_q < ChirpClockScript.QUALITY_MIN:
		_refused += 1
		_finish_chirp(_now())
		return
	# THE EQUIDISTANT ASSUMPTION, and it is stated rather than assumed silently.
	# `offset_between` takes the path difference explicitly and we pass none,
	# which asserts the two phones are the same distance from the speaker. On a
	# desk that is true to about three centimetres, and three centimetres is
	# 0.09 ms of flight — a tenth of the millisecond this whole build claims,
	# and a fortieth of the ten milliseconds the rave needs. Across a room it
	# would NOT be true, and the honest answer there is metre-grade: one metre
	# of unmodelled geometry is 2.9 ms. The spoken line below is a desk claim.
	var off: float = ChirpClockScript.offset_between(_local_ns, _peer_ns)
	# STAGED, NOT OBSERVED. See [_staged]: nothing reaches the table until the
	# round has five acoustically-good chirps to stand on.
	_staged.append(off)
	_good += 1
	_finish_chirp(_now())


func _finish_chirp(now_ns: int) -> void:
	_clear_chirp()
	if _sent >= CHIRPS_PER_ROUND:
		_finish_round()
	elif now_ns > _next_at_ns:
		_next_at_ns = now_ns


## THE SPOKEN RESULT — "clock to otto: +12.3 ms, jitter 0.4" — and it is SPOKEN,
## never printed only. It reports the TABLE's median and deviation, not this
## round's alone, because the table is what the rave will schedule against.
##
## IT IS A DESK CLAIM. Every observation behind it was folded with a path
## difference of zero, i.e. with both phones the same distance from the speaker;
## at desk distance the skew is about 0.1 ms per 3 cm, comfortably inside the
## tolerance the rave needs. Two phones across a room would need the geometry.
func _finish_round() -> void:
	_active = false
	# THE ROLE THIS ROUND WAS PLAYING, TAKEN ONCE. Every road below leaves the
	# phone able to start a plain round next, whichever way this one ended.
	var reverse := _reverse_leg
	_reverse_leg = false
	# THE ROUND ENDS ON THE SAME STATE IT STARTED FROM, on both roads out. The
	# field's "works once" was partly here: a round left `_ready_wait`, `_cur_id`
	# and a half-folded `_peer_ns` behind it, and the next round inherited them.
	_clear_chirp()
	# BOTH ROADS OUT OF THIS FUNCTION are below, and the release is above both of
	# them on purpose: the refusing one is the one a person sees most often, and
	# it is the one that must not leave the microphone in the chirp's hands.
	_mic_drop()
	if _good < MIN_GOOD:
		# AND NOTHING IS KEPT. The staged folds die with the round that made
		# them: a refused round leaves this phone exactly as clockless as it was
		# before, which is the only state its own sentence is true in.
		var thrown := _staged.size()
		_staged.clear()
		_note("%d staged offsets thrown away with the round" % thrown)
		_say(("clock to %s refused: only %d good chirps of %d - %d dropped, "
			+ "%d refused") % [_peer, _good, CHIRPS_PER_ROUND, _dropped, _refused])
		return
	# THE ONE COMMIT, and it happens after the verdict has been decided and never
	# before it.
	for v: float in _staged:
		_clock.observe(_peer, v)
	_staged.clear()
	var off: float = _clock.offset_ms(_peer)
	var jit: float = _clock.jitter_ms(_peer)
	# THE MEASUREMENT WAS MADE BY TWO PHONES AND IT IS KEPT BY BOTH. See
	# [KIND_CLOCK]: the peer supplied half of every arrival instant behind this
	# number and had no way to learn it, so it is sent back in the initiator's
	# own sense and negated at the far end.
	#
	# AND IT CARRIES THIS PHONE'S OWN LOOP — see [THE PAIR ALGEBRA]. The rave
	# correction is a DIFFERENCE of two calibrations, so a phone that keeps its own
	# to itself has made the pair uncorrectable and cannot be told so.
	var leg := LEG_BACK if reverse else LEG_FORWARD
	wants_send.emit(KIND_CLOCK, make_clock("%s:c%d" % [fabric_id, _seq],
		_peer, off, jit, float(self_lag_ns) / 1_000_000.0, leg), SYNC_TTL)
	_seq += 1
	_pair_of(_peer)["mine"] = off
	round_done.emit(_peer, off, jit, _good, _dropped, _refused)
	# THE REVERSE LEG IS THE WORKING, NOT THE ANSWER. It was nobody's thumb: it
	# was asked for on the wire, and speaking its verdict would put two sentences
	# in the air for one measurement — into a microphone the pair is about to use.
	if reverse:
		_note("clock to %s (the leg back): %+.1f ms, jitter %.1f" % [_peer, off, jit])
		if two_way(_peer):
			_pair_verdict(_peer)
		else:
			# The share that armed this leg is gone, or was never about us. The
			# leg still measured a real clock, so it is still said out loud.
			_say("clock to %s: %+.1f ms, jitter %.1f" % [_peer, off, jit])
		return
	_say("clock to %s: %+.1f ms, jitter %.1f" % [_peer, off, jit])


# ── the loopback self test ───────────────────────────────────────────────────

## ONE PHONE, NO PEER, NO MESH: does this handset hear its own sweep?
##
## THE FAULT THIS EXISTS FOR IS A DIAGNOSIS, NOT A BUG. Every failure a sync
## round can report is a statement about TWO phones — the peer never answered,
## the peer refused its window, the round found four good chirps of ten. None of
## them can say which handset is deaf, and in the field that is exactly the
## question: the Fold and the A22 disagreed and there was no way to ask either
## one alone. This asks it. The speaker chirps and the SAME phone's microphone
## records the window, so a pass proves the whole loop — AudioTrack, the room,
## AudioRecord, the correlator — with nobody else in the building.
##
## IT SPEAKS EXACTLY ONE LINE, and the line carries three numbers: where the
## sweep landed in the window, how well it correlated, and THE WINDOW'S RMS.
## The rms is the half that makes a refusal diagnostic instead of merely sad —
## `no chirp in this window` with rms 0.0001 is a microphone that never opened,
## and the same sentence with rms 0.29 is a room (or a speaker) too loud to
## correlate through, and those are different repairs. The rms goes out on
## `noted` as well, because a log wants it whether the sweep was found or not.
func self_test() -> bool:
	if _active:
		return _refuse("still setting the clock with %s - the chirp test can wait"
			% _peer)
	if _self_test:
		return _refuse("already listening for my own chirp")
	if _cal:
		return _refuse("still timing my own speaker - the chirp test can wait")
	# THE MUSIC TOO — see [deck_busy]. A self test under the deck reports a deaf
	# handset, which is a diagnosis about the room and not about the phone.
	if _deck_busy():
		return _refuse("the music is playing - the chirp test can wait")
	# THE SAME RETIREMENT `sync_round` MAKES, for the same reason: a phone that
	# just answered somebody's round still holds the pair under its lease, and a
	# self test that short-circuited on that hold would measure a window nobody
	# had parked the ear for and report the handset deaf.
	_retire_hearing("the hearer's lease is retired - the chirp test starts")
	# THE ROAD THAT MEASURED THE FAULT MEASURES ITSELF THE SAME WAY. An rms of
	# 0.0017 is the OS's silenced buffer, and a test that could report it without
	# first having asked for the microphone would keep reporting it forever.
	if not _mic_grab("I can't run the chirp test"):
		return false
	_self_test = true
	# NOT SPOKEN. The verdict is the one sentence; an announcement here would
	# make two, and the whole value of this road is that it answers in one line.
	_note("chirp test: asking for %d ms of my own room" % WINDOW_MS)
	# THE EAR FIRST, THE MOUTH SECOND — the same ordering, for the same reason,
	# that `_begin_chirp` uses: a window opened after the sweep left cannot
	# contain it, and the phone would report itself deaf while working perfectly.
	wants_window.emit(WINDOW_MS)
	wants_chirp.emit()
	return true


## True while a self test is waiting for its window.
func self_testing() -> bool:
	return _self_test


## THE VERDICT, and the flag is cleared before it is spoken so that exactly one
## line leaves per self test even if the seam hands us two windows.
func _self_verdict(pcm: PackedByteArray, ok: bool, idx: int, q: float,
		why: String) -> void:
	_self_test = false
	# BOTH VERDICTS BELOW END THE TEST, so the release is above both of them —
	# the same shape, for the same reason, as `_finish_round`'s.
	_mic_drop()
	var level: float = ChirpClockScript.rms(pcm)
	_note("chirp test: window rms %.4f over %d samples" % [level, pcm.size() / 2])
	if ok:
		var at_ms := float(idx) * 1000.0 / float(ChirpClockScript.RATE)
		_say(("chirp test passed: I heard my own sweep %.1f ms into the window, "
			+ "quality %.2f, room %.4f") % [at_ms, q, level])
		return
	var reason := why if why != "" else "no arrival"
	_say("chirp test failed: %s - room %.4f" % [reason, level])


# ── the speaker's own lag, measured (R1) ─────────────────────────────────────

## HOW LATE IS THIS PHONE'S OWN SPEAKER? Five sweeps, played and heard by the
## same handset, and one spoken number at the end of them.
##
## IT IS THE SELF TEST'S ROAD, WALKED FIVE TIMES AND TIMED. Exactly the same
## device holds — the broker's pair, the parked ear, the mouth gate — because it
## needs exactly the same thing: the microphone and the speaker at once, on one
## phone, with nobody else in the room. The self test asks WHETHER the loop works;
## this asks HOW LONG the loop takes, which is the question the rave needs
## answered and the sync round can never ask.
##
## ONE SPOKEN VERDICT, and the per-chirp numbers are NOTED. See the `noted`
## signal's header: five correlation refusals read aloud for one dead speaker is
## the exact fault that signal was split out to end.
func calibrate() -> bool:
	if _active:
		return _refuse("still setting the clock with %s - the calibration can wait"
			% _peer)
	if _self_test:
		return _refuse("still listening for my own chirp")
	if _cal:
		return _refuse("already timing my own speaker")
	# THE MUSIC TOO — see [deck_busy]. A speaker lag measured through a song is a
	# number about the song.
	if _deck_busy():
		return _refuse("the music is playing - the calibration can wait")
	_retire_hearing("the hearer's lease is retired - the calibration starts")
	if not _mic_grab("I can't time my own speaker"):
		return false
	_cal = true
	_cal_left = ChirpClockScript.CAL_CHIRPS
	_cal_lags.clear()
	_cal_refused = 0
	_note("timing my own speaker: %d sweeps at myself" % ChirpClockScript.CAL_CHIRPS)
	_cal_chirp()
	return true


## True while a calibration is waiting for a window.
func calibrating() -> bool:
	return _cal


## ONE MEASUREMENT: open the ear, stamp the instant, move the speaker. THE ORDER
## IS THE SELF TEST'S ORDER AND FOR THE SAME REASON — a window opened after the
## sweep left cannot contain it.
##
## THE STAMP IS TAKEN BETWEEN THEM, and that is the definition of "commanded".
## `wants_chirp` is the instruction to play; everything after it — the JNI hop,
## the AudioTrack buffer, the mixer, the HAL, the amplifier — is the latency we
## are here to measure, so the clock must be read before any of it happens.
func _cal_chirp() -> void:
	_cal_left -= 1
	wants_window.emit(WINDOW_MS)
	_cal_cmd_ns = _now()
	wants_chirp.emit()


## A CALIBRATION WINDOW CAME BACK. Fold it, then either fire the next sweep or
## speak the one verdict.
func _cal_window(t0_nanos: int, ok: bool, idx: int, q: float, why: String) -> void:
	var n := ChirpClockScript.CAL_CHIRPS - _cal_left
	if ok:
		var lag: int = ChirpClockScript.loopback_latency_ns(_cal_cmd_ns,
			ChirpClockScript.arrival_nanos(t0_nanos, idx))
		# A NEGATIVE LAG IS NOT A FAST PHONE. Sound cannot arrive before it was
		# asked for; a negative answer means the window stamp and [_now] are not
		# on one clock, which is the silent fault `ChirpSense.base_agrees` exists
		# for. It is refused as a measurement rather than dragged into a median.
		if lag < 0:
			_cal_refused += 1
			_note("sweep %d: heard %.1f ms BEFORE I asked for it - not one clock"
				% [n, float(lag) / 1_000_000.0])
		else:
			_cal_lags.append(float(lag))
			_note("sweep %d: speaker lag %.1f ms, quality %.2f"
				% [n, float(lag) / 1_000_000.0, q])
	else:
		_cal_refused += 1
		_note("sweep %d: %s" % [n, why if why != "" else "no arrival"])
	if _cal_left > 0:
		_cal_chirp()
		return
	_cal_verdict()


## THE ONE SENTENCE. The flag and the devices go first so that every road below
## leaves the phone in the state it started from.
func _cal_verdict() -> void:
	_cal = false
	_mic_drop()
	var v: Dictionary = ChirpClockScript.calibration_of(_cal_lags)
	if not bool(v["ok"]):
		_note("%d sweeps refused of %d - nothing stored"
			% [_cal_refused, ChirpClockScript.CAL_CHIRPS])
		_say("I couldn't time my own speaker: %s" % String(v["why"]))
		return
	var lag: int = int(v["lag_ns"])
	self_lag_ns = lag
	# THE FILE IS SOMEBODY ELSE'S JOB. See the header: nothing here opens one.
	wants_cal_saved.emit(lag)
	_note("speaker lag %d ns from %d good sweeps of %d"
		% [lag, int(v["n"]), ChirpClockScript.CAL_CHIRPS])
	_say("speaker lag %.0f ms - the rave starts that much early"
		% (float(lag) / 1_000_000.0))


## THIS PHONE'S OWN LOOP, IN THE UNIT A SCHEDULE AND A WIRE BODY ARE IN. It is
## no longer a correction on its own — see [THE PAIR ALGEBRA] — it is one of the
## two terms of one, and it is rounded in exactly one place so that the number
## this phone sends and the number it subtracts cannot differ by a rounding.
func _lag_ms() -> int:
	return int(round(float(self_lag_ns) / 1_000_000.0))


# ── the pair's books (R2) ────────────────────────────────────────────────────

func _pair_of(peer: String) -> Dictionary:
	if not _pair.has(peer):
		_pair[peer] = {}
	return _pair[peer] as Dictionary


## Have both legs run? Only then is there a symmetrized clock to speak of.
func two_way(peer: String) -> bool:
	var p := _pair_of(peer)
	return p.has("mine") and p.has("theirs")


## THE OFFSET EVERY RAVE ROAD READS, and it is (3) when both legs have run:
## `(mine + theirs)/2`, with the flight cancelled. With one leg it falls back to
## the table, which is exactly the pre-R2 number — better is optional, honest is
## not.
func pair_offset_ms(peer: String) -> float:
	var p := _pair_of(peer)
	if p.has("mine") and p.has("theirs"):
		return (float(p["mine"]) + float(p["theirs"])) / 2.0
	return _clock.offset_ms(peer)


## THE FOLLOWER'S CORRECTION, (6), IN THE UNIT A SCHEDULE IS IN: how many
## milliseconds to ADD to a delay converted from `sender`'s cue, so that this
## phone's grille moves at the same instant as the sender's.
##
## ZERO IS THE HONEST ANSWER WHEN EITHER LOOP IS MISSING, and it is the whole
## point of R2: a half-applied pair correction is the size of a whole pipeline.
## `why` says which half was missing so the road can note it.
func pair_shift_ms(sender: String) -> Dictionary:
	var p := _pair_of(sender)
	if self_lag_ns <= 0:
		return {"ms": 0, "ok": false,
			"why": "I have never timed my own speaker"}
	# THE PAIR'S BOOK FIRST, THE GRAPH SECOND — R3. A phone reached through two
	# hops has never handed us a clock share, so its loop was never booked here;
	# it arrived instead alongside the edge that made it reachable at all. The
	# order matters and it is the order it is: a loop a peer told US directly is
	# first-hand, and a gossiped one is a third phone's report of it.
	var their_loop := float(p.get("loop_ms", 0.0))
	if their_loop <= 0.0:
		their_loop = _graph.loop_ms(sender)
	if their_loop <= 0.0:
		return {"ms": 0, "ok": false,
			"why": "%s has never timed its own speaker" % sender}
	var shift := int(round(their_loop)) - _lag_ms()
	return {"ms": shift, "ok": true, "why": ""}


# ── THE MAP, AND WHEN IT TRAVELS (R3) ────────────────────────────────────────

## WHAT THIS PHONE ADVERTISES: every peer it holds a COMPLETED TWO-WAY clock
## with, as an edge in this phone's own sense — `offset(me→peer)`, which is the
## convention at [rave_local_start_ns] with `me` on the left. Nothing else
## travels: see `clock_graph.gd` on why a one-legged round is not an edge and why
## a learned edge is never re-gossiped.
##
## CAPPED AT `ClockGraphScript.MAX_EDGES`, freshest first, because the datagram
## budget is a hard number and a truncated map is still a map. The sizing that
## chose the cap is next door, and the suite measures a real full advert against
## it rather than trusting the arithmetic.
func graph_edges() -> Array:
	var now := _now()
	var rows: Array = []
	for peer: String in _clock.peers():
		if not two_way(peer):
			continue
		var off := pair_offset_ms(peer)
		if is_nan(off):
			continue
		var age := clock_age_ms(peer, now)
		rows.append({"peer": peer, "off": off, "jit": _clock.jitter_ms(peer),
			"age": maxi(0, age), "loop": float(_pair_of(peer).get("loop_ms", 0.0))})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["age"]) < int(b["age"]))
	var out: Array = []
	for r: Dictionary in rows:
		if out.size() >= ClockGraphScript.MAX_EDGES:
			break
		out.append(ClockGraphScript.pack_edge(fabric_id, String(r["peer"]),
			float(r["off"]), float(r["jit"]), int(r["age"]),
			float(self_lag_ns) / 1_000_000.0, float(r["loop"])))
	return out


## SAY THE MAP OUT LOUD ON THE RADIO — never through the mouth. An advert with no
## edges on it is not sent at all: a phone that has measured nothing has nothing
## to say, and an empty datagram every time somebody walks into the room is a
## cost with no payload. Returns whether anything left.
##
## WHEN IT GOES: whenever an edge CHANGES (a pair completing, at [_pair_verdict])
## and whenever a NEW PHONE APPEARS ([peer_seen], wired to the mesh's own peer
## arrival in `main.gd`). Both are events, not a cadence — a timer here would put
## a datagram in the air on a mesh where nothing had happened, forever.
func share_graph() -> bool:
	if fabric_id == "":
		return false
	var edges := graph_edges()
	if edges.is_empty():
		return false
	wants_send.emit(KIND_GRAPH, make_graph("%s:g%d" % [fabric_id, _seq], edges),
		ClockGraphScript.GRAPH_TTL)
	_seq += 1
	_note("telling the room about %d clock%s I hold"
		% [edges.size(), "" if edges.size() == 1 else "s"])
	return true


## A PHONE JUST ARRIVED. It has none of our edges and we may have none of its, so
## the map goes out once — and that is the whole of the "re-advertise on a new
## peer" rule. It is NOT a round: a newcomer that wants its own nine chirps still
## presses for them.
func peer_seen(_peer: String) -> void:
	share_graph()


## A PHONE LEFT AND ITS EDGES GO WITH IT. Same ruling `ChirpClock.forget` gets:
## an id that will never answer again cannot be updated, compared, or composed
## THROUGH — and a road through a phone that is not in the room is the one class
## of wrong answer this whole file exists to refuse.
func forget_peer(peer: String) -> void:
	_clock.forget(peer)
	_graph.forget(peer)
	_pair.erase(peer)


# ── the drift (R2-drift) ────────────────────────────────────────────────────
#
# THE OFFSET WAS THE ANSWER TO A QUESTION NOBODY FINISHED ASKING. Two-way rounds
# land the pair inside a millisecond at the downbeat, and the field heard exactly
# that. What it also heard, three minutes later, was a flam — because two crystals
# 10–50 ppm apart walk 0.6 to 3 ms apart every single minute, and a rave is four
# minutes long. The start was never the problem after R2; the SLOPE was.
#
# EVERY LANDED PAIR IS ONE POINT ON THAT SLOPE, and it costs nothing extra: a
# round already produces a symmetrized offset and the clock already knows what
# time it is, so booking (offset, instant) into `ChirpClock`'s rate table is one
# line at the one junction where both legs are in hand. Two rounds a minute apart
# and the drift is known; the whole estimator, its refusals and the derivation of
# its baseline floor live at `ChirpClock.RATE_MIN_SPAN_S`.
#
# AND THE DRIFT IS SPENT TWICE, on the two halves of the same fault:
#   * THE START — [rave_offset_ms] carries the measured offset forward to NOW at
#     the known slope, so a cue converted through a five-minute-old round lands
#     where a fresh one would have,
#   * THE SONG — [pitch_scale] bends the follower's playback by the same ppm, so
#     the two tracks stop sliding apart at all. The sign argument is at
#     `ChirpClock.pitch_for_ppm` and it is the one thing here worth reading twice.
#
# NOTHING NEW GOES ON THE WIRE AND NO BUTTON IS ADDED. The points come from the
# rounds a thumb already presses, and the rate simply exists once two of them are
# a minute apart.

## The rate table's verdict for this peer: `{ok, ppm, span_s, n, why}`, straight
## through from `ChirpClock`. Positive ppm means the PEER's clock is gaining.
func rate_ppm(peer: String) -> Dictionary:
	return _clock.rate_ppm(peer)


## THE PITCH A FOLLOWER SHOULD PLAY AT to hold this sender's tempo. 1.0 when no
## rate is known, when the fit is past `ChirpClock.RATE_MAX_PPM`, and always on
## the phone that sent the cue.
func pitch_scale(sender: String) -> float:
	var r: Dictionary = rate_ppm(sender)
	if not bool(r["ok"]):
		return 1.0
	return ChirpClockScript.pitch_for_ppm(float(r["ppm"]))


## THE OFFSET A CUE IS ACTUALLY CONVERTED THROUGH, at the instant `now_ns`.
##
## `pair_offset_ms` answers what the clocks were when they were last measured.
## THAT IS NOT THE SAME QUESTION as what they are now, and the difference is the
## drift times the wait: 30 ppm over the 100 seconds between a sync round and a
## thumb is 3 ms, which is the whole tolerance this build claims. So when a rate
## is known the measured offset is carried forward along it —
## `offset(t) = offset_measured + ppm·(t − t_measured)` — and when it is not, the
## plain offset is used exactly as before. NAN stays NAN: no clock is no clock,
## and a slope through nothing is still nothing.
func rave_offset_ms(sender: String, now_ns: int) -> float:
	var base := pair_offset_ms(sender)
	if is_nan(base):
		return base
	var r: Dictionary = rate_ppm(sender)
	if not bool(r["ok"]):
		return base
	var ppm := float(r["ppm"])
	if absf(ppm) > ChirpClockScript.RATE_MAX_PPM:
		return base
	var last: Dictionary = _clock.last_offset(sender)
	if not bool(last["ok"]):
		return base
	return ChirpClockScript.offset_at_ms(base, ppm, now_ns - int(last["at_ns"]))


## HOW LONG AGO THIS PEER'S CLOCK WAS LAST ACTUALLY MEASURED, in milliseconds, or
## -1 for a peer that has never landed a two-way round.
func clock_age_ms(peer: String, now_ns: int) -> int:
	var last: Dictionary = _clock.last_offset(peer)
	if not bool(last["ok"]):
		return -1
	return maxi(0, (now_ns - int(last["at_ns"])) / 1_000_000)


## BOTH LEGS ARE IN HAND: say the pair's number, once, on this phone. Spoken
## because it is the answer to the thing a thumb asked for; the per-leg rounds
## are the working, and the working is noted.
func _pair_verdict(peer: String) -> void:
	var p := _pair_of(peer)
	var sym := pair_offset_ms(peer)
	# THE DRIFT'S ONE POINT, BOOKED AT THE ONE JUNCTION WHERE THE NUMBER IS REAL.
	# This function is reached from exactly the two roads a pair can complete on —
	# the leg back landing here, and the leg back's share landing at [on_event] —
	# so a point is booked once per completed exchange on both phones, and never
	# for a half-measured pair whose flight has not cancelled yet.
	_clock.track_offset(peer, sym, _now())
	var half := (float(p["mine"]) - float(p["theirs"])) / 2.0
	_note(("%s: both legs — mine %+.1f, theirs %+.1f, flight %.1f ms")
		% [peer, float(p["mine"]), float(p["theirs"]), half])
	var shift: Dictionary = pair_shift_ms(peer)
	if bool(shift["ok"]):
		_note("%s: speaker lags differ by %d ms - the rave is corrected for it"
			% [peer, int(shift["ms"])])
	else:
		_note("%s: no speaker correction - %s" % [peer, String(shift["why"])])
	_say("clock with %s: %+.1f ms both ways" % [peer, sym])
	_rate_verdict(peer)
	# THE EDGE JUST CHANGED, SO THE MAP GOES OUT — R3. This is the one junction
	# where a two-way edge comes into existence or gets a fresher number, and it is
	# reached on BOTH phones of the pair, so one completed exchange puts one advert
	# in the air from each end. Nothing is spoken: the pair's own sentence, one line
	# up, is this operation's single verdict.
	#
	# AND OUR OWN EDGE GOES INTO OUR OWN GRAPH FIRST. The graph is what a road is
	# searched over, and a phone whose direct clocks were missing from it could
	# reach nobody THROUGH the peers it had actually chirped with — the road out of
	# this phone would have no first step. It is the same number `pair_offset_ms`
	# answers, filed where the search can walk it.
	_graph.learn(fabric_id, peer, sym, _clock.jitter_ms(peer), _now(),
		float(self_lag_ns) / 1_000_000.0, float(p.get("loop_ms", 0.0)))
	share_graph()


## THE DRIFT, SAID ONCE PER PEER AND NOTED FOREVER AFTER. A refusal — one point,
## or a baseline too short to mean anything — is a NOTE and not a sentence: it is
## the ordinary state of a pair that has synced once, and speaking it would tell
## a person about a fault that is merely the passage of time.
func _rate_verdict(peer: String) -> void:
	var r: Dictionary = rate_ppm(peer)
	if not bool(r["ok"]):
		_note("%s: no drift yet - %s" % [peer, String(r["why"])])
		return
	var ppm := float(r["ppm"])
	_note("%s: drift %+.1f ppm over %.0f s from %d readings, pitch %.6f"
		% [peer, ppm, float(r["span_s"]), int(r["n"]), pitch_scale(peer)])
	if absf(ppm) > ChirpClockScript.RATE_MAX_PPM:
		# NOT SPOKEN EITHER. A 900 ppm "crystal" is a bad fit, and the honest thing
		# to do about bad data is to ignore it in the log rather than to alarm
		# somebody holding a phone about a number that is not real.
		_note("%s: %+.0f ppm is not a crystal - I'll play the song straight"
			% [peer, ppm])
		return
	if bool(_rate_said.get(peer, false)):
		return
	_rate_said[peer] = true
	_say("our clocks drift %.0f parts per million - I will bend the song to match"
		% absf(ppm))


# ── the rave ─────────────────────────────────────────────────────────────────

## THE CLOCK'S FIRST PARTY TRICK. Pick an instant three seconds out on OUR
## clock, tell the peer about it in our own numbers, and both phones convert it
## into their own local start. No file crosses the mesh: the pattern is
## generated from arithmetic on both phones, exactly as the reference sweep is,
## so there is nothing to move and nothing to go stale.
## IT IS A BROADCAST, NOT A DANCE FOR TWO — Phase 18e, in the owner's words: the
## rave has to behave as a MESH SPEAKER SYSTEM. One phone picks one instant on
## its own clock and says it once, at ttl=1, to the room; every phone that holds
## a clock with the speaker converts that instant into its own and joins in
## phase, and one that does not says so once and joins nothing. Nothing about
## this is pairwise: the cue names no recipient, and N phones cost exactly the
## same one event as two do.
## AND IT IS REFUSED, NOT QUEUED, WHILE A MEASUREMENT RUNS. The field's log is
## the argument: a rave cued into a live two-way exchange put four minutes of
## music over the reverse leg's ten sweeps, every one of them refused at quality
## ~1.1, and the pair's second point — the one the drift fit needs — was never
## booked. Something had to give, and for a LOCAL ask the honest thing to give is
## the rave: `sync_round`, `self_test` and `calibrate` already refuse each other
## in exactly this shape, a thumb gets exactly one sentence per press, and a party
## deferred by up to twenty seconds of chirping is a party nobody pressed for. An
## INCOMING cue is the other case entirely — its schedule is already ticking on
## another phone's clock and cannot be moved — and it is handled by throwing the
## local road away instead, at [_yield_to_rave].
func rave(track_hash: String = "") -> bool:
	if _active:
		return _refuse("still setting the clock with %s - the rave can wait" % _peer)
	if _reverse_due != "":
		return _refuse("still owed %s a clock round - the rave can wait" % _reverse_due)
	if _cal:
		return _refuse("still timing my own speaker - the rave can wait")
	if _self_test:
		return _refuse("still listening for my own chirp - the rave can wait")
	var now := _now()
	var t_start := now + RAVE_LEAD_MS * 1_000_000
	var id := "%s:r%d" % [fabric_id, _seq]
	_seq += 1
	wants_send.emit(KIND_RAVE, make_rave(id, t_start, PATTERN_MS, track_hash), SYNC_TTL)
	# THE CUE SENDER SCHEDULES PLAINLY, AND R2 IS THE REASON. See [THE PAIR
	# ALGEBRA], equation (6): what the room cares about is the DIFFERENCE of two
	# pipelines, the followers carry the whole of it as `Loop_sender − Loop_self`,
	# and a sender that also shifted itself would have that difference counted
	# twice. `t_start` stays the uncorrected mesh instant it always was.
	#
	# AND IT PLAYS AT 1.0 — R2-drift, and it is the same argument one line down.
	# The sender is the REFERENCE every follower bends its pitch toward; a
	# reference that also bent would be the correction counted twice, in the one
	# direction where nobody could hear which of them was wrong.
	wants_rate.emit(1.0)
	wants_pattern.emit(RAVE_LEAD_MS, track_hash)
	# THE INITIATOR NEEDS NO CLOCK WITH ANYBODY — the instant is on its own — but
	# the sentence says how much of the room can actually follow it, because a
	# rave nobody else can join is a fact worth hearing once.
	var n: int = _clock.peers().size()
	_say("rave in three seconds - %d phone%s can follow"
		% [n, "" if n == 1 else "s"])
	return true


## THROW AWAY WHATEVER THIS PHONE WAS MEASURING, because a rave is about to
## start and it was not this phone's idea. See [deck_busy] for the fault.
##
## A LOCAL ASK YIELDS THE RAVE; AN INCOMING CUE YIELDS THE ROUND, and the
## asymmetry is not a preference, it is arithmetic. A local rave can simply
## happen twenty seconds later and be the same party. An incoming cue names an
## instant three seconds out ON ANOTHER PHONE'S CLOCK: there is no version of it
## that happens later, only a version where this phone sits out. So the round
## dies — retired whole, staged offsets discarded, microphone handed back — and
## every line of it is NOTED, never spoken, because the rave's own sentence is
## the one verdict this operation gets.
func _yield_to_rave(src: String) -> void:
	if _reverse_due != "":
		var owed := _reverse_due
		_reverse_due = ""
		_waited_for_deck = false
		_note("%s's rave outranks the leg back I owed %s - thrown away" % [src, owed])
	if _active:
		_active = false
		_reverse_leg = false
		_clear_chirp()
		var thrown := _staged.size()
		_staged.clear()
		_mic_drop()
		_note(("%s's rave outranks the round with %s - thrown away with %d staged "
			+ "offsets") % [src, _peer, thrown])
	if _cal:
		_cal = false
		_cal_lags.clear()
		_cal_left = 0
		_mic_drop()
		_note("%s's rave outranks my own speaker timing - thrown away" % src)
	if _self_test:
		_self_test = false
		_mic_drop()
		_note("%s's rave outranks the chirp test - thrown away" % src)
	# AND THE EAR GOES BACK TOO. A hearer lease held into the music is a
	# microphone open on a song for no measurement anybody will ever read.
	_retire_hearing("%s's rave outranks the ear - the hearer's lease is retired" % src)


# ── the mesh's other end ─────────────────────────────────────────────────────

## EVERY CHIRP EVENT ARRIVES HERE, and the other phone answers by itself: an
## announce is recorded and replied to, a rave schedule is played. There is no
## approval sheet on this road and that is deliberate — a phone that had to be
## asked permission to hold still for half a second could never be the second
## half of a measurement, and the only thing it gives away is that it heard a
## sound it was told to listen for. Same shape as `peer answers`.
## Returns a short line for the stage, or "" when the event was not ours.
func on_event(src: String, kind: String, body: Dictionary) -> String:
	if src == fabric_id and fabric_id != "":
		return ""
	match kind:
		KIND_ANNOUNCE:
			var a := announce_of(body)
			if a.is_empty():
				return ""
			# ONE ROLE AT A TIME, AND IT IS THE ROLE THIS PHONE CHOSE. Both thumbs
			# pressed at once used to give one phone two rounds through one
			# microphone: its own windows and the peer's arrivals came back on the
			# same `on_window`, `_active and _await` won every race, and the owed
			# hearer replies were answered with the initiator's own numbers. The
			# refusal is NOTED, not spoken — the peer's round drops these chirps and
			# says so once, and one fault gets one sentence.
			if _active:
				_note("%s announced while my own round runs - not listening" % src)
				return "busy with my own round"
			_heard_from = src
			if not _hearing:
				# THE HEARER PARKS ITS EAR TOO, and it must: the emitter's sweep is
				# real, and a hearer whose own recognizer held the capture would
				# answer `no arrival` to a chirp that was in the room — a fault on
				# one handset, reported by the other. The announce is not recorded
				# until the devices are ours: an owed reply we cannot record is a
				# promise the emitter would spend two seconds waiting out.
				if not _mic_grab("I can't listen for %s's chirp" % src):
					return "chirp refused - the microphone is busy"
				_hearing = true
			_hear_lease_ns = _now() + HEARER_HOLD_MS * 1_000_000
			_pending.append(String(a["id"]))
			if _pending.size() == 1:
				wants_window.emit(WINDOW_MS)
			# THE READY GOES BACK ONLY ONCE THE WINDOW IS OPEN — it is the whole
			# reason the emitter is allowed to make a sound at all.
			wants_send.emit(KIND_READY, make_ready(String(a["id"])), SYNC_TTL)
			return "listening for %s's chirp" % src
		KIND_READY:
			var rd := ready_of(body)
			if rd.is_empty() or not (_active and _await and _ready_wait):
				return ""
			if src != _peer or String(rd["id"]) != _cur_id:
				return ""
			_on_peer_ready()
			return ""
		KIND_ARRIVAL:
			var r := arrival_of(body)
			if r.is_empty() or not (_active and _await):
				return ""
			if src != _peer or String(r["id"]) != _cur_id:
				return ""
			_peer_ns = int(r["t_arrive"])
			_peer_q = float(r["quality"])
			_try_fold()
			return ""
		KIND_RAVE:
			var v := rave_of(body)
			if v.is_empty():
				return ""
			# THE SYMMETRIZED CLOCK WHEN BOTH LEGS HAVE RUN, the one-way table
			# otherwise. See [pair_offset_ms]: the difference is the flight time,
			# which the two-way fold cancels and a one-way round cannot.
			# AND THE MEASURED CLOCK IS CARRIED FORWARD TO NOW — R2-drift. See
			# [rave_offset_ms]: two crystals walk apart at 10–50 ppm, so the number
			# a round measured two minutes ago is not the number this cue must be
			# converted through. With no known rate this is the plain symmetrized
			# offset and the road is exactly the pre-drift one.
			var at := _now()
			var off: float = rave_offset_ms(src, at)
			# NO DIRECT CLOCK IS NOT THE END OF THE ROAD ANY MORE — R3. Before
			# refusing, ask the graph whether the offsets compose: a phone that has
			# chirped with the middle handset can follow a cue from the far one, and
			# the field's four-phone room was full of exactly that geometry. The
			# composed number is STATIC — see `clock_graph.gd` on why a gossiped
			# drift is not carried forward — and it is only ever reached when this
			# phone has no measurement of its own, so a direct clock can never lose
			# to a composed one.
			var road: Dictionary = {}
			if is_nan(off):
				road = _graph.via_offset_ms(fabric_id, src, at)
				if not bool(road["ok"]):
					_refuse("%s wants to rave but we have no clock together - %s"
						% [src, String(road["why"])])
					return "rave refused - no clock with %s" % src
				off = float(road["offset_ms"])
			# NOTED, NEVER SPOKEN, AND NEVER A REFUSAL. See [RAVE_STALE_MS]: a clock
			# this old still starts a party, it simply starts it with a wider error
			# bar, and the log is where that belongs. NOTHING HERE CHIRPS TO REFRESH
			# IT — the microphone would be listening to the music.
			var age := clock_age_ms(src, at)
			if age > RAVE_STALE_MS:
				var rr: Dictionary = rate_ppm(src)
				_note("my clock with %s was measured %d s ago - %s" % [src, age / 1000,
					("carried forward at %+.1f ppm" % float(rr["ppm"])) if bool(rr["ok"])
					else "and I have no drift to carry it forward with"])
			var local := rave_local_start_ns(int(v["t_start"]), off)
			var delay_ms := (local - at) / 1_000_000
			# A CUE THAT LANDS NOWHERE NEAR THE LEAD IS NOT A LATE CUE — see
			# [RAVE_SLACK_MS]. The field's phone converted a cue through a clock
			# built out of radio timestamps and announced, in a calm voice, that
			# it had missed the party by 152,427,518 milliseconds. An offset that
			# puts a three-second cue two days away is an offset, not a schedule,
			# and the honest answer names the clock rather than the lateness.
			if delay_ms < -RAVE_SLACK_MS or delay_ms > RAVE_LEAD_MS + RAVE_SLACK_MS:
				_note("rave cue from %s landed %d ms out - the clock is wrong"
					% [src, delay_ms])
				_refuse("my clock with %s is wrong - I can't join the rave" % src)
				return "rave refused - the clock with %s is off by %d ms" \
					% [src, delay_ms]
			if delay_ms < 0:
				_refuse("%s's rave started before the message got here" % src)
				return "rave missed by %d ms" % (-delay_ms)
			# THE PAIR CORRECTION, AND IT IS APPLIED AFTER EVERY CHECK ABOVE. The
			# range test is about the CLOCK — whether a three-second cue landed
			# anywhere near three seconds away — and moving the schedule by a
			# pipeline difference before it would let two honest phones refuse each
			# other. See (6): the shift is `Loop_sender − Loop_self`, it is ADDED,
			# it is zero when either loop is unknown, and the delay never goes
			# below zero.
			var shift: Dictionary = pair_shift_ms(src)
			if not bool(shift["ok"]):
				_note("rave with %s uncorrected - %s" % [src, String(shift["why"])])
			# THE PITCH GOES FIRST AND THE SCHEDULE SECOND, always, so a deck can
			# never begin a track at the rate of the last party. 1.0 when no drift
			# is known, which is the pre-drift behaviour exactly.
			# THE RAVE OUTRANKS THE ROUND, AND ONLY HERE. Every check above has
			# passed, so this phone IS joining; the schedule is somebody else's and
			# cannot be moved, and a round left running would put ten sweeps under the
			# music and refuse all ten. It is killed at the last possible moment, so a
			# cue that was going to be refused anyway costs no measurement.
			_yield_to_rave(src)
			wants_rate.emit(pitch_scale(src))
			wants_pattern.emit(maxi(0, int(delay_ms) + int(shift["ms"])),
				String(v.get("track", "")))
			# THE ROAD IS NOTED, NEVER SPOKEN — R3. "following aye through bee - two
			# hops" is a fact about the mesh's shape, and the mouth's one line for
			# this operation is the ordinary rave verdict below. See the `noted`
			# signal's header: the numbers are exactly right for a log.
			if not road.is_empty() and bool(road.get("ok", false)):
				_note("following %s through %s - %d hops, %.2f ms of composed jitter"
					% [src, ", ".join(_middle_of(road["path"] as Array)),
					int(road["hops"]), float(road["jitter_ms"])])
			_say("rave with %s" % src)
			return "rave with %s in %d ms" % [src, delay_ms]
		KIND_CLOCK:
			# THE OTHER HALF OF A MEASUREMENT THIS PHONE HELPED MAKE. See
			# the convention at [rave_local_start_ns]: the body's `offset_ms` was
			# measured in the SENDER's sense and is ABOUT US, so what we store
			# about the SENDER is its negation — the same fact read from here. It is
			# stored once, as one observation, and it is not a substitute for a
			# round — a phone that wants its own nine chirps still runs them.
			var c := clock_of(body)
			if c.is_empty():
				return ""
			if String(c["peer"]) != fabric_id or fabric_id == "":
				return ""
			var mine := -float(c["offset_ms"])
			# THE PAIR'S BOOKS FIRST, AND THE TABLE ONLY IF IT IS EMPTY (R2). The
			# median table answers "what have I measured with my own microphone";
			# folding the peer's leg into it would make one estimator out of two
			# measurements that differ by twice the flight, and then the
			# symmetrization at [pair_offset_ms] would have nothing left to cancel.
			# A phone that has measured NOTHING still takes it, because a told
			# clock is better than no clock and it is what lets a hearer rave.
			_pair_of(src)["theirs"] = mine
			var loop_ms := float(c.get("loop_ms", 0.0))
			if loop_ms > 0.0:
				_pair_of(src)["loop_ms"] = loop_ms
			if _clock.observations(src) == 0:
				_clock.observe(src, mine)
			_note("%s measured our clocks: %+.1f ms from here, jitter %.1f"
				% [src, mine, float(c["jitter_ms"])])
			# THE LEG BACK. A forward share asks for one; the answer to it asks for
			# nothing, which is what stops two phones chirping at each other all
			# afternoon. It is only ARMED here — [tick] is what starts it.
			if int(c.get("leg", LEG_FORWARD)) == LEG_FORWARD:
				_reverse_due = src
				_reverse_at_ns = _now() + REVERSE_WAIT_MS * 1_000_000
			elif two_way(src):
				_pair_verdict(src)
			return "clock with %s: %+.1f ms" % [src, mine]
		KIND_GRAPH:
			# SOMEBODY ELSE'S EDGES — R3. Every row is a fact about two OTHER phones
			# as often as not, and it is taken as data and nothing else: no round is
			# armed, no clock of ours is touched, and nothing is spoken.
			#
			# THE AGE IS CONVERTED HERE AND ONLY HERE. The wire carries `age_ms` —
			# how long ago the ADVERTISER measured it — precisely because two phones
			# on two boot clocks cannot compare instants, which is the whole problem
			# this build is downstream of. Subtracting it from our own now puts every
			# edge in the room on ONE clock: ours.
			var g := graph_of(body)
			if g.is_empty():
				return ""
			var at2 := _now()
			var took := 0
			for row: Variant in (g["edges"] as Array):
				# A TRUNCATED OR OVERLONG ADVERT IS STILL READ UP TO THE CAP. The
				# budget is ours to enforce on what we SEND; on what arrives it is a
				# bound on the work one datagram may cost us.
				if took >= ClockGraphScript.MAX_EDGES:
					break
				var ed: Dictionary = ClockGraphScript.unpack_edge(row)
				if ed.is_empty():
					continue
				# OUR OWN EDGES ARE NEVER LEARNED FROM HEARSAY. We measured them with
				# our own microphone; the peer's copy is at best the same number one
				# hop older, and at worst its half of a pair we have re-measured since.
				if String(ed["x"]) == fabric_id or String(ed["y"]) == fabric_id:
					continue
				if _graph.learn(String(ed["x"]), String(ed["y"]),
						float(ed["off_ms"]), float(ed["jit_ms"]),
						at2 - int(ed["age_ms"]) * 1_000_000,
						float(ed["loop_x"]), float(ed["loop_y"])):
					took += 1
			if took == 0:
				return ""
			_note("%s's map: %d edge%s I did not have"
				% [src, took, "" if took == 1 else "s"])
			return "map from %s: %d edge%s" % [src, took, "" if took == 1 else "s"]
	return ""


# ── inside ───────────────────────────────────────────────────────────────────

## THE PHONES IN THE MIDDLE OF A ROAD — everyone but the two ends. That is who
## "through" names, and a road with nobody in the middle is a direct edge, which
## never reaches the sentence this feeds.
static func _middle_of(path: Array) -> Array:
	var out: Array = []
	for i in range(1, maxi(1, path.size() - 1)):
		out.append(String(path[i]))
	return out


func _say(line: String) -> void:
	_last_line = line
	Refusal.say_logged("chirpsync: ", said, line)


## THE OTHER ROAD, and it is a road, not a shrug: printed, remembered, and put
## on the panel's round row. It simply does not open the mouth.
func _note(line: String) -> void:
	_last_note = line
	Refusal.note_logged("chirpsync: ", noted, line)


func _refuse(why: String) -> bool:
	_say(why)
	return false


func last_line() -> String:
	return _last_line


func last_note() -> String:
	return _last_note


## Everything a panel would print. No samples, no bodies — a state line gets
## logged, and this one is arithmetic about time.
func state() -> Dictionary:
	var table := {}
	for p: String in _clock.peers():
		table[p] = {"offset_ms": _clock.offset_ms(p),
			"jitter_ms": _clock.jitter_ms(p), "n": _clock.observations(p),
			# THE PAIR'S ROW, beside the table's own. `two_way` is the honest
			# answer to "is this clock the good one or the one-legged one".
			"two_way": two_way(p), "pair_ms": pair_offset_ms(p),
			"shift_ms": int(pair_shift_ms(p)["ms"]),
			# THE DRIFT ROW (R2-drift). NAN ppm means "not enough baseline yet",
			# which is a different thing from zero drift and is printed as such.
			"ppm": (float(rate_ppm(p)["ppm"]) if bool(rate_ppm(p)["ok"]) else NAN),
			"rate_n": _clock.rate_points(p), "pitch": pitch_scale(p)}
	# THE GRAPH, AND WHAT IT CAN ACTUALLY REACH — R3. The edges are the raw fact;
	# `reach` is the answer to the only question anybody asks of them, computed for
	# every node that is not us and not already a direct clock. A panel that showed
	# the edges alone would be showing the working and not the answer.
	var now := _now()
	var reach := {}
	for n: String in _graph.nodes():
		if n == fabric_id or table.has(n):
			continue
		var r: Dictionary = _graph.via_offset_ms(fabric_id, n, now)
		reach[n] = {"ok": bool(r["ok"]), "offset_ms": float(r["offset_ms"]),
			"jitter_ms": float(r["jitter_ms"]), "hops": int(r["hops"]),
			"path": r["path"], "why": String(r["why"])}
	return {
		"running": _active,
		"graph": _graph.state(now),
		"reach": reach,
		"reverse_leg": _reverse_leg,
		"reverse_due": _reverse_due,
		"self_test": _self_test,
		"calibrating": _cal,
		"deck_busy": _deck_busy(),
		"self_lag_ms": float(self_lag_ns) / 1_000_000.0,
		"cal_good": _cal_lags.size(),
		"peer": _peer,
		"sent": _sent,
		"good": _good,
		"dropped": _dropped,
		"refused": _refused,
		"staged": _staged.size(),
		"mic": _mic_holds > 0,
		"ready_wait": _ready_wait,
		"hearing": _hearing,
		"heard_from": _heard_from,
		"owed": _pending.size(),
		"last": _last_line,
		"note": _last_note,
		"peers": table,
	}
