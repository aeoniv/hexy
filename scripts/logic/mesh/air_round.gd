extends RefCounted
## THE PAIR ROUND'S PLAN AND ITS STAMPS (lane ck1; owner 2026-10-17, "Yes,
## chirp": at the start of a rhythm or a song both phones play a short quiet
## chirp and listen to each other, so the pair clock agrees within a few ms).
##
## PURE: no radio, no microphone, no clock read. The integration (together.gd)
## asks [method plan] once both joins of a two-phone rhythm or song are held,
## starts the native round (IxVoice chirp_round, Chirp.kt round) when the room
## instant reaches the plan's "at", turns its answer into microsecond stamps
## with [method stamps], and hands them to the room clock (room_clock.gd
## air_heard). The offset is the room clock's (chirp_clock.gd air_round).
##
## THE SAME PLAN ON BOTH PHONES, FROM SIGNED FACTS ONLY. "at" is the later of
## the two joins' own signed instants ("t", act_session.gd joined_at) plus
## LEAD_MS; the round id is the act's id with that instant. Both phones hold the
## same two messages, so both compute the same numbers, with no message of its
## own: nothing new has to cross the radio before the sound does.
##
## THE WINDOW COVERS THE RADIO'S DISAGREEMENT. The two phones start their
## windows at "at" on their own reading of the room clock, and those readings
## differ by up to the clock's stated bound (room_clock.gd status
## error_bound_ms: the two room instants differ by at most the offset's bound
## plus the residual gap). The smaller id plays its rising train FIRST_MS into
## the window, the other its falling train SECOND_MS in; with d the other
## phone's start minus this one's, |d| <= SKEW_MS, each train lands inside the
## other's window and the two never overlap in either:
##   FIRST_MS  = MARGIN_MS + SKEW_MS                (first train at FIRST - d >= MARGIN)
##   SECOND_MS = FIRST_MS + TRAIN_MS + SKEW_MS + SPACE_MS   (SECOND + d >= FIRST + TRAIN + SPACE)
##   WINDOW_MS = SECOND_MS + TRAIN_MS + SKEW_MS + MARGIN_MS (SECOND + d + TRAIN + MARGIN <= WINDOW)
## MARGIN_MS is what a microphone takes to deliver its first frame (r11c: 103 and
## 136 ms) and, at the end, the speaker's output delay (158 and 202 ms).
## (ck4) SKEW_MS IS THE BOUND EVERY ACT RUNS UNDER, not a guess of the radio.
## ck1 planned for 1000 ms; on r11c the radio stated 1380 (A22) and 1293 (Fold),
## so the plan no longer promised that the first train lands inside the second
## phone's window, nor the second inside the first's. The trains did land (the
## sound itself says the windows opened within about 40 ms: the A22's train
## sat at 4201 ms in its own window and 4239 ms in the Fold's), and the round
## failed on its search instead (Chirp.kt, ChirpMatch.findOther), but a bound
## is what the plan must cover. Both phones must place the trains alike
## without a message, and each phone states its own bound (1380 against 1293),
## so the plan takes the one number both hold: ActSession.MAX_CLOCK_ERR_MS
## (2500), past which together.gd reads the room clock as not ready and no act
## starts, joins or buzzes. The earlier rule (2 SKEW_MS between the trains)
## was stricter than the geometry needs; one SKEW_MS keeps them apart in both
## windows, so the 2500 ms plan fits 10 s (the plugin now takes 12 s).
## SPACE_MS (ck4, 800) is the gap between the two trains at the worst skew, so
## the other train starts at least TRAIN_MS + SPACE_MS (1250) from the own one
## in either window: past ChirpMatch.GUARD_AFTER_MS (1100, mirrored as
## OWN_GUARD_AFTER_MS), the guard the other train's search keeps after the own
## train (its echo and its room's tail, r11c), with 150 ms left for the two
## speakers' output delays to differ (r11c: 158 against 202 ms); before the own
## train the guard is 500.
## A phone that starts late (its tick came after "at") shifts its own window
## by that much; start_now refuses when its bound plus that delay is past
## SKEW_MS, saying both numbers.

## After the later join's own instant: a join crosses Nearby in 0.5 to 2 s.
const LEAD_MS: int = 3000
## ActSession.MAX_CLOCK_ERR_MS (SLACK_MS / 2): tests/mesh/test_air_clock.gd
## holds the two equal.
const SKEW_MS: int = 2500
const MARGIN_MS: int = 400
## (b196) Four 100 ms sweeps 200 ms apart (Chirp.kt ChirpMatch.TRAIN, TRAIN_GAP_MS).
const TRAIN: int = 4
const SWEEP_MS: int = 100
const TRAIN_GAP_MS: int = 200
const TRAIN_MS: int = (TRAIN - 1) * TRAIN_GAP_MS + SWEEP_MS
const SPACE_MS: int = 800
## Mirrors ChirpMatch.GUARD_AFTER_MS (Chirp.kt side): the other train is not
## looked for until this long after the own train's first sweep.
const OWN_GUARD_AFTER_MS: int = 1100
## (b186, b185 duo: "bound 2033 + late 931 > 2500 ms" three times, the round skipped) a slow
## phone's tick starts its window late; the trains stand LATE_MS later so a start up to
## LATE_MS late still hears the other's first train (the window stays inside 12 s).
const LATE_MS: int = 1500
const FIRST_MS: int = MARGIN_MS + SKEW_MS + LATE_MS
const SECOND_MS: int = FIRST_MS + TRAIN_MS + SKEW_MS + SPACE_MS
const WINDOW_MS: int = SECOND_MS + TRAIN_MS + SKEW_MS + MARGIN_MS
## Chirp.kt ROUND_MAX_MS: the longest window the plugin records.
const PLUGIN_WINDOW_MAX_MS: int = 12000
## How long after its window the native answer may take (two correlations on
## the slowest phone, with room to spare); past it the round failed.
const ANSWER_MS: int = 8000
## How long the peer's stamps and its step may take to come back over the
## radio: two beacon periods plus two slow flights, twice.
const PEER_MS: int = 16000


## The plan for this phone, or {} while it cannot be made: `act` the act's id,
## `joined` id -> its join's signed room instant (act_session joined_at), `me`
## and `peer` the pair. {round, at, window_ms, emit_ms, up, peer}.
static func plan(act: String, joined: Dictionary, me: String, peer: String) -> Dictionary:
	if act == "" or me == "" or peer == "" or me == peer:
		return {}
	if not (joined.has(me) and joined.has(peer)):
		return {}
	var at: int = maxi(int(joined[me]), int(joined[peer])) + LEAD_MS
	var leader: bool = me < peer
	return {"round": "%s-%d" % [act.substr(0, 16), at], "at": at, "window_ms": WINDOW_MS,
		"emit_ms": FIRST_MS if leader else SECOND_MS, "up": leader, "peer": peer}


## What to start now, `room_now` being this phone's room instant at the call
## and `bound_ms` the room clock's stated bound then (error_bound_ms; null when
## the clock states none): {ok, window_ms, emit_ms, why}. A start whose bound
## plus its lateness is past SKEW_MS cannot promise that either train lands in
## the other window, and says so, the numbers first (a proof line keeps 120
## characters).
static func start_now(p: Dictionary, room_now: float, bound_ms: Variant = null) -> Dictionary:
	var late: int = maxi(0, int(roundf(room_now - float(p.at))))
	var bound: int = int(ceilf(float(bound_ms))) if (bound_ms is int or bound_ms is float) and is_finite(float(bound_ms)) else 0
	if bound > SKEW_MS or late + bound > SKEW_MS + LATE_MS:
		return {"ok": false, "window_ms": 0, "emit_ms": 0,
			"why": "bound %d + late %d > %d ms: the two windows may miss each other's chirp" % [bound, late, SKEW_MS + LATE_MS]}
	return {"ok": true, "window_ms": int(p.window_ms) - late, "emit_ms": int(p.emit_ms) - late, "why": ""}


## The pin from the native's nanosecond clock to this phone's Clock, read as
## [local before, native now, local after] (us, ns, us): {gap_ns, read_ms}.
## read_ms is half the bracket: how far the gap may be off.
static func pin(before_us: int, native_ns: int, after_us: int) -> Dictionary:
	var mid_ns: int = (before_us + after_us) * 500
	return {"gap_ns": native_ns - mid_ns, "read_ms": maxf(0.0, float(after_us - before_us) / 2000.0)}


## The native answer (Chirp.kt round's JSON, parsed) as stamps on this phone's
## Clock base: {ok, self_us: [3], other_us: [3], why}. Every refusal is the
## native's own reason or one of these, in plain words.
static func stamps(answer: Dictionary, gap_ns: int) -> Dictionary:
	var out: Dictionary = {"ok": false, "self_us": [], "other_us": [], "why": ""}
	if not bool(answer.get("ok", false)):
		var why: String = String(answer.get("why", ""))
		out["why"] = why if why != "" else "the microphone gave no answer"
		return out
	for key: String in ["self_ns", "other_ns"]:
		var a: Variant = answer.get(key)
		if not a is Array or (a as Array).size() != TRAIN:
			out["why"] = "the microphone answer is malformed"
			return out
		var us: Array = []
		for v: Variant in a:
			if not ((v is int or v is float) and is_finite(float(v))):
				out["why"] = "the microphone answer is malformed"
				return out
			var t: float = (float(v) - float(gap_ns)) / 1000.0
			if t < 0.0:
				out["why"] = "a microphone stamp is on another clock"
				return out
			us.append(t)
		out["self_us" if key == "self_ns" else "other_us"] = us
	out["ok"] = true
	return out
