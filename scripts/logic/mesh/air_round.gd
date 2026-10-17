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
## windows at "at" on their own reading of the room clock, which the radio
## leaves up to SKEW_MS apart (rc3: the measured gap stays well under it; the
## bound it reports is a worst case). The smaller id plays its rising train
## FIRST_MS into the window, the other its falling train SECOND_MS in; each
## train lands inside the other's window wherever in +/-SKEW_MS the other
## started, and the two trains never overlap:
##   FIRST_MS  = MARGIN_MS + SKEW_MS
##   SECOND_MS = FIRST_MS + TRAIN_MS + 2 SKEW_MS + SPACE_MS
##   WINDOW_MS = SECOND_MS + TRAIN_MS + SKEW_MS + MARGIN_MS
## MARGIN_MS is what a microphone takes to deliver its first frame.

## After the later join's own instant: a join crosses Nearby in 0.5 to 2 s.
const LEAD_MS: int = 3000
const SKEW_MS: int = 1000
const MARGIN_MS: int = 400
## Three 50 ms sweeps 200 ms apart (Chirp.kt ChirpMatch.TRAIN, TRAIN_GAP_MS).
const TRAIN: int = 3
const SWEEP_MS: int = 50
const TRAIN_GAP_MS: int = 200
const TRAIN_MS: int = (TRAIN - 1) * TRAIN_GAP_MS + SWEEP_MS
const SPACE_MS: int = 200
const FIRST_MS: int = MARGIN_MS + SKEW_MS
const SECOND_MS: int = FIRST_MS + TRAIN_MS + 2 * SKEW_MS + SPACE_MS
const WINDOW_MS: int = SECOND_MS + TRAIN_MS + SKEW_MS + MARGIN_MS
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


## What to start now, `room_now` being this phone's room instant at the call:
## {ok, window_ms, emit_ms, why}. A start later than SKEW_MS past "at" cannot
## promise to hear the other train, and says so.
static func start_now(p: Dictionary, room_now: float) -> Dictionary:
	var late: int = maxi(0, int(roundf(room_now - float(p.at))))
	if late > SKEW_MS:
		return {"ok": false, "window_ms": 0, "emit_ms": 0,
			"why": "this phone reached the chirp %d ms late" % late}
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
