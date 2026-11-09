class_name LiveStream
extends RefCounted
## THE ROOM HEARS WHAT THIS PHONE HEARS, NOW — R5, the protocol half and nothing
## else.
##
## R4 (`scripts/net/track_pool.gd`) taught the mesh to move a SONG: a six-megabyte
## file, pulled in 768-byte pieces, verified against its hash and only then
## played. That is the right shape for a thing that already exists in full. It is
## the wrong shape for a thing that is being made right now — a microphone, a
## synth, a phone playing something no other phone has a file of. A pull cannot
## fetch a sound that has not happened yet, a retry cannot recover a moment that
## has passed, and a hash cannot name a stream that has no end.
##
## So this is the other half of the same wire, and every one of its rules is the
## inverse of R4's:
##
##   * IT IS A PUSH. The sender chops what it is playing into frames and puts them
##     on the air. Nobody asks; there is nothing to ask for.
##   * IT IS NOT RELIABLE, ON PURPOSE. A frame that does not arrive is not
##     re-sent. By the time a re-ask crossed the room its moment would be gone,
##     and the datagram would be stealing air from the frames that still have a
##     future. A GAP IS PLAYED AS SILENCE AND COUNTED, which is the honest thing
##     a live wire can do.
##   * IT IS SCHEDULED, NOT STREAMED. Every frame carries the instant it is meant
##     to SOUND, on the sender's own clock. That is only a usable number because
##     Phase 18b/R2 spent itself earning it: `scripts/net/chirp_sync.gd` gives
##     this room a shared clock good to a fraction of a millisecond, measured
##     acoustically, drift-corrected and speaker-lag corrected. A live stream is
##     the first thing in this build that SPENDS that clock rather than making it.
##
## ── PURE, THE SAME WAY THE PROTOCOLS AROUND IT ARE ──────────────────────────
##
## Nothing here opens a microphone, touches a speaker, reads a file or asks the
## OS what time it is. The clock is an injected Callable, the transport is the
## `wants_send` signal, and the playback device is the `wants_play` signal — a
## deck adapter (`scripts/voice/live_deck.gd`) is what turns that signal into an
## a generator push, and the seam is what turns `wants_send` into a
## datagram. `tests/live_stream_smoke.gd` runs two of these against each other in
## one process with a fake wire, a fake clock and deliberate loss, which is the
## only way "the gap became silence" is an assertion rather than a hope.
##
## ── THE FRAME IS 8 ms, AND THAT NUMBER IS THE DATAGRAM'S, NOT THE EAR'S ─────
##
## The same 1472-byte wall R4 documents at length stands here, and bytes still do
## not survive JSON, so PCM still rides as base64 at a 4/3 tax. Work it forwards:
##
##     48000 Hz, 16-bit, mono  =  96 bytes per millisecond
##     8 ms                    =  384 samples  =  768 raw bytes
##     768 raw                 -> 1024 base64 characters   (exact, no padding)
##     + envelope + body keys                 ~  230
##     ------------------------------------------------------------------
##                                            ~ 1254 bytes  <  1472
##
## THE FRAME IS THEREFORE EXACTLY THE SIZE OF R4's CHUNK, and for exactly R4's
## reason. 10 ms would have been the tidier number and it does not fit: 960 raw is
## 1280 base64, which puts the datagram near 1510 and fragments every single
## frame — and a fragmented frame on a crowded room's radio is a frame that is
## lost if ANY of its fragments is, which on a wire with no retries means it is
## simply gone. 8 ms divides 48000 exactly (384 samples), so no frame is ever a
## fraction of a sample, and it is 125 frames a second, which a phone's radio
## carries.
##
## RAW PCM FIRST, AND IT IS A CHOICE RATHER THAN AN OVERSIGHT. 96 KB/s on a LAN is
## nothing, raw bytes cannot be corrupted into a plausible-sounding lie by a lost
## frame, and a codec would put a decoder's state — the one thing a lossy wire
## destroys — between the wire and the ear. [make_frame] and [frame_of] are the
## only two functions that know the payload is PCM, so a future codec changes
## those two and the byte budget above, and nothing else in this file.
##
## ── THE JITTER BUFFER, AND WHY IT IS 300 ms ─────────────────────────────────
##
## A receiver that played each frame the instant it arrived would play the radio's
## jitter instead of the sender's sound. So a frame is BOOKED on arrival and
## handed out later: at the instant it names, converted onto this phone's clock,
## plus [BUFFER_MS] of deliberate lateness. That delay is the whole budget for a
## radio hop, a relay's hesitation and a burst of five frames arriving at once,
## and it is spent once at the start rather than per frame — the stream stays 300
## ms behind the sender forever, it does not drift further behind.
##
## 300 ms is chosen against the field's own numbers rather than a textbook's. The
## mesh's observed hop is well under 200 ms with occasional congestion near 500;
## 300 covers the ordinary case with room and lets the unusual one become a
## counted gap instead of a stall. It is a CONSTANT WITH A NAME because it is the
## one number a person would want to turn: a room that wants tighter sync and
## accepts more gaps lowers it, and a room that wants no gaps at all raises it.
##
## ── DRIFT, AND THE SIMPLEST HONEST THING ────────────────────────────────────
##
## Two phones' audio clocks differ by 10–50 ppm — the rave measures it and bends
## its pitch to match (`ChirpSync.pitch_scale`). A live stream CANNOT do that: it
## has no track to bend, only a queue that is filling at one phone's rate and
## draining at another's. At 50 ppm the queue creeps by 3 ms a minute, which is
## invisible for a minute and a stall or a runaway after twenty.
##
## So the correction is made where the error actually shows: THE BUFFER'S OWN
## DEPTH. Every drain measures how far ahead of the play head the booked frames
## reach. If that depth has run more than [SLIP_MS] over [BUFFER_MS] the sender is
## outrunning us and ONE FRAME IS DROPPED; if it has run more than [SLIP_MS]
## under, we are outrunning the sender and THE PLAY HEAD IS HELD BACK one frame —
## nothing is played twice, the whole schedule simply sits 8 ms further behind.
## Eight milliseconds at most once per [SLIP_EVERY_MS] is 800 ppm of authority
## against the 50 ppm two phones differ by: enough to always win, rare enough
## never to be heard, and arithmetic on integers rather than a resampler nobody
## could test headless. It is COUNTED
## ([slips]) so a stream that is correcting constantly is visible as a fault
## rather than felt as a texture.
##
## ── WHAT IS SPOKEN, AND IT IS ALMOST NOTHING ────────────────────────────────
##
## The law of this codebase is ONE SPOKEN VERDICT PER OPERATION, and a live stream
## is an operation that lasts minutes and consists of tens of thousands of
## datagrams. So: the START says one sentence, the STOP says one sentence with the
## loss in it, and EVERYTHING ELSE IS `noted`. A stream losing frames does not
## narrate them; if the loss crosses [LOSS_SPEAK_PCT] the stop's sentence says so
## in words rather than the running stream interrupting itself to complain.

## One sentence per operation: a stream starts, a stream ends. Nothing else.
signal said(line: String)
## Everything that is working rather than news — bookings, gaps, slips, refusals
## of a frame from a stream nobody announced.
signal noted(line: String)
## Put this on the fabric, at this ttl. Same shape `ChirpSync` and `TrackPool`
## use, so the seam wires it with the same one line.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## PLAY THESE BYTES NOW. `pcm` is [FRAME_BYTES] of signed 16-bit little-endian
## mono at [RATE_HZ] — or that many zero bytes when `silent` is true, which is
## what a gap sounds like. `seq` is the sender's own frame number, so a deck can
## log a discontinuity. THIS IS THE ONLY WAY AUDIO LEAVES THIS FILE: no player,
## no generator, no device.
signal wants_play(pcm: PackedByteArray, seq: int, silent: bool)
## A stream we are listening to began, and its first frame is booked.
signal stream_began(src: String, id: String)
## ...and ended, either by the sender's [KIND_STOP] or by [STREAM_IDLE_MS] of
## nothing at all. `frames` played, `gaps` filled with silence.
signal stream_ended(src: String, id: String, frames: int, gaps: int)

# ── the wire ─────────────────────────────────────────────────────────────────

## "I am about to fill the air." Carries the format so a receiver never has to
## guess it from a frame, and the sender's buffer depth so a room can be told
## what lateness it agreed to. Small, and it RELAYS one hop: an announcement is
## an advertisement, exactly as `track_offer` and `cap` are, and a phone two hops
## out that hears it can at least say the room is streaming.
const KIND_START := "live_start"
## One frame of sound. ttl 1, and on `EventEnvelope.PRIVATE_BODY_KEYS`: a frame
## is a moment of a room's air, it is meaningless to a phone that will receive it
## after its instant has passed, and a relayed frame is the same kilobyte
## crossing a crowded room twice — the blunt argument R4's chunk uses, here
## multiplied by a hundred and twenty five a second.
const KIND_FRAME := "live_frame"
## "That is all." Same relay reasoning as the start: an ending is news.
const KIND_STOP := "live_stop"

## Announcements relay one hop. Frames never do.
const CONTROL_TTL := 2
const FRAME_TTL := 1

# ── the format, and the budget it was chosen by ──────────────────────────────

## What a datagram must stay under: WiFi's UDP payload before IP fragmentation.
## The same wall `TrackPool.MAX_WIRE_BYTES` names, restated rather than imported
## so this file can be read on its own.
const MAX_WIRE_BYTES := 1472
const RATE_HZ := 48000
const CHANNELS := 1
const BYTES_PER_SAMPLE := 2
## See the header: 8 ms is the largest frame whose base64 fits one datagram, and
## it divides [RATE_HZ] exactly.
const FRAME_MS := 8
## 48000 * 8 / 1000 = 384 samples, 768 bytes. A multiple of 3, so the base64 has
## no padding waste — the same property R4's chunk was sized for.
const FRAME_SAMPLES := RATE_HZ * FRAME_MS / 1000
const FRAME_BYTES := FRAME_SAMPLES * CHANNELS * BYTES_PER_SAMPLE
## Everything in an envelope that is not the frame's own base64, measured
## generously. Asserted against a REAL JSON datagram in the suite.
const WIRE_OVERHEAD := 320

# ── the receiver's budget ────────────────────────────────────────────────────

## HOW FAR BEHIND THE SENDER WE DELIBERATELY PLAY. The whole jitter budget, spent
## once. See the header for why it is 300 and what turning it costs.
const BUFFER_MS := 300
## How far the buffer's depth may wander from [BUFFER_MS] before one frame is
## dropped or one silent frame is inserted to pull it back. See the drift section.
const SLIP_MS := 40
## ...and how often at most. One 8 ms frame per ten seconds is 800 ppm of
## authority — sixteen times the 50 ppm two phones actually differ by, so the
## correction can always win — while being 8 ms of adjustment every ten seconds,
## which is not audible as a stutter. The suite pins both halves of that claim.
const SLIP_EVERY_MS := 10000
## A frame that arrives after its own play instant has already passed is LATE and
## is thrown away rather than played out of order — its moment is gone and
## playing it now would be a click. Counted, never spoken.
## A frame more than this far in the FUTURE is not late, it is a frame from a
## clock we do not really share, and it is refused as that. The same shape (and
## the same argument) as `ChirpSync.RAVE_SLACK_MS`.
const FUTURE_SLACK_MS := 5000
## A stream with nothing on it for this long has ended, whether or not a
## [KIND_STOP] ever arrived — a phone that walks out of the room sends no
## goodbye.
const STREAM_IDLE_MS := 3000
## Above this much loss the stop's ONE sentence says so in words. Below it, the
## number is `noted` and the sentence is the plain one.
const LOSS_SPEAK_PCT := 5

## Whose id goes on the frames we mint. Set by the wiring; "" off a fabric.
var fabric_id := ""

## MONOTONIC NANOSECONDS, ON THE SAME CLOCK THE CHIRP ARRIVALS ARE STAMPED IN.
## The convention is written down once, at `ChirpSync.rave_local_start_ns`, and
## this file obeys it without restating it: `chirp_sense.now_nanos()` on a phone,
## a dictionary on a test bench, and NEVER Godot's own engine-start ticks.
var _now_ns: Callable = Callable()
## HOW FAR AHEAD OF OUR CLOCK A SENDER'S CLOCK RUNS, in milliseconds, given the
## sender's fabric id. Injected — this is `ChirpSync.rave_offset_ms` on a phone,
## which folds in the symmetrized pair clock, the drift extrapolation and the
## speaker-lag shift. An INVALID Callable means ZERO, i.e. "assume one clock",
## which is exactly what a single-phone test bench and a loopback want.
var offset_ms_for: Callable = Callable()

# ── sending ──────────────────────────────────────────────────────────────────

var _sending := false
var _stream_id := ""
## The instant frame 0 is meant to sound, on OUR clock. Every later frame's
## instant is this plus `seq * FRAME_MS`, so a stream's schedule is exact
## arithmetic and never an accumulation of `now()` readings.
var _epoch_ns := 0
var _seq := 0
## Bytes handed to [push] that did not fill a whole frame, kept for the next one.
var _tail := PackedByteArray()
var _sent_frames := 0

# ── receiving ────────────────────────────────────────────────────────────────

## Per source fabric id: the one stream we are following from that phone.
##   id        String            the sender's stream id,
##   booked    Dictionary        seq -> PackedByteArray, not yet played,
##   next      int               the seq the play head wants next,
##   epoch_ns  int               frame 0's LOCAL play instant, buffer included,
##   last_ns   int               when anything from this stream last arrived,
##   frames    int  gaps int  late int  slips int,
##   slip_ns   int               when the last drift correction was made,
##   began     bool              whether `stream_began` has fired.
var _streams := {}

var _last_line := ""
var _last_note := ""


## `now_ns` is a Callable returning monotonic nanoseconds. Injected, never
## reached for — see [_now_ns].
func _init(now_ns: Callable = Callable()) -> void:
	_now_ns = now_ns


func _now() -> int:
	return Clock.ns(_now_ns)


## What the clock table says about `src`, or zero when nothing is wired. Zero is
## a working answer, not a broken one: two roads that share a clock (a loopback,
## a bench) need no correction at all.
func _offset_ms(src: String) -> float:
	if not offset_ms_for.is_valid():
		return 0.0
	var v: Variant = offset_ms_for.call(src)
	return float(v) if (v is float or v is int) else 0.0


# ── the wire shapes, pure ────────────────────────────────────────────────────

## THE ANNOUNCEMENT. `buffer_ms` is what the SENDER believes the room will play
## at; a receiver uses its own [BUFFER_MS] and merely notes a disagreement, because
## the lateness is the receiver's own money to spend.
static func make_start(id: String, rate: int, channels: int, frame_ms: int,
		buffer_ms: int) -> Dictionary:
	return {KIND_START: {"id": id, "rate": rate, "channels": channels,
		"frame_ms": frame_ms, "buffer_ms": buffer_ms}}


## ONE FRAME. `t_play` is the instant it should SOUND, in monotonic nanoseconds
## on the SENDER'S clock — see the convention at `ChirpSync.rave_local_start_ns`,
## which this number obeys and which [local_play_ns] converts by.
static func make_frame(id: String, seq: int, t_play_ns: int,
		pcm: PackedByteArray) -> Dictionary:
	return {KIND_FRAME: {"id": id, "seq": seq, "t_play": t_play_ns,
		"pcm": Marshalls.raw_to_base64(pcm)}}


static func make_stop(id: String, frames: int) -> Dictionary:
	return {KIND_STOP: {"id": id, "frames": frames}}


## Junk reads as absence, the way it does on every wire in this directory.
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


static func start_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_START, ["id", "rate", "channels", "frame_ms", "buffer_ms"])


static func frame_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_FRAME, ["id", "seq", "t_play", "pcm"])


static func stop_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_STOP, ["id", "frames"])


## A generous, honest estimate of what a frame carrying this many raw bytes costs
## on the wire. Pinned against a REAL JSON envelope in the suite, exactly as
## `TrackPool.wire_bytes_for` is.
static func wire_bytes_for(raw_bytes: int) -> int:
	return int(ceil(float(raw_bytes) / 3.0)) * 4 + WIRE_OVERHEAD


## FRAME_BYTES of nothing. What a gap sounds like, and what a drift correction
## inserts. Sixteen-bit silence is zero, so this is honest for the format above
## and would have to change with it.
static func silence() -> PackedByteArray:
	var z := PackedByteArray()
	z.resize(FRAME_BYTES)
	z.fill(0)
	return z


## THE ONE PIECE OF ARITHMETIC ON THE RECEIVING SIDE, and it is one line so it can
## be pinned. `t_play_ns` is on the sender's clock; `offset` is how far AHEAD that
## clock runs from ours; `buffer_ms` is the lateness we deliberately add. The
## subtraction is `ChirpSync.rave_local_start_ns`'s, and it must stay that way —
## a sign error here is a stream that plays a second early or never at all.
static func local_play_ns(t_play_ns: int, offset_ms_value: float,
		buffer_ms: int = BUFFER_MS) -> int:
	return (t_play_ns - int(round(offset_ms_value * 1_000_000.0))
		+ buffer_ms * 1_000_000)


# ── sending ──────────────────────────────────────────────────────────────────

## BEGIN. Announces the format to the room and starts the frame clock. Refuses
## out loud rather than quietly restarting a stream that is already running —
## two epochs under one id would be two schedules a receiver could not tell apart.
func start(id: String = "") -> bool:
	if _sending:
		return _refuse("already streaming to the room")
	_stream_id = id if id != "" else "%s:l%d" % [fabric_id, _now()]
	_sending = true
	_seq = 0
	_sent_frames = 0
	_tail = PackedByteArray()
	# THE STAMP IS THE MOMENT THE AUDIO IS OF, NOT THE MOMENT IT SHOULD PLAY, and
	# the lateness is spent EXACTLY ONCE, by the receiver, in [local_play_ns]. The
	# first cut of this file had the sender add a buffer too and the receiver add
	# another on top of it, which is not a bug that sounds like anything — it is a
	# room that is six hundred milliseconds behind instead of three hundred, and
	# nothing in it disagrees with anything else. Two additions of one budget is
	# the sort of fault only an assertion finds, so `tests/live_stream_smoke.gd`
	# pins the first frame to fire at exactly one [BUFFER_MS].
	_epoch_ns = _now()
	wants_send.emit(KIND_START,
		make_start(_stream_id, RATE_HZ, CHANNELS, FRAME_MS, BUFFER_MS),
		CONTROL_TTL)
	_say("streaming live to the room")
	return true


## HAND OVER AUDIO. Any number of bytes; whole frames go out and the remainder is
## kept for the next call, so a caller may push whatever its capture handed it
## without ever thinking about frame boundaries. Returns how many frames left.
##
## THE SCHEDULE IS ARITHMETIC, NOT A STOPWATCH. Frame `n` is stamped
## `epoch + n * FRAME_MS` whatever the wall clock says at the moment it is
## pushed — a capture that hesitates and then hands over five frames at once
## still describes five consecutive eight-millisecond instants, which is what the
## receiver's buffer is there to absorb.
func push(pcm: PackedByteArray) -> int:
	if not _sending:
		_note("audio pushed with no stream running - dropped")
		return 0
	if not _tail.is_empty():
		var joined := _tail.duplicate()
		joined.append_array(pcm)
		pcm = joined
		_tail = PackedByteArray()
	var out := 0
	var at := 0
	while at + FRAME_BYTES <= pcm.size():
		var frame := pcm.slice(at, at + FRAME_BYTES)
		wants_send.emit(KIND_FRAME,
			make_frame(_stream_id, _seq, frame_play_ns(_seq), frame), FRAME_TTL)
		_seq += 1
		_sent_frames += 1
		out += 1
		at += FRAME_BYTES
	if at < pcm.size():
		_tail = pcm.slice(at, pcm.size())
	return out


## When frame `seq` of the stream we are sending should sound, on our clock.
func frame_play_ns(seq: int) -> int:
	return _epoch_ns + seq * FRAME_MS * 1_000_000


## END, and say so once. The partial frame in [_tail] is deliberately NOT flushed:
## a short frame would be a frame of the wrong length on a wire whose whole budget
## was computed from one length, and eight milliseconds is not worth the exception.
func stop() -> bool:
	if not _sending:
		return _refuse("no live stream to stop")
	_sending = false
	wants_send.emit(KIND_STOP, make_stop(_stream_id, _sent_frames), CONTROL_TTL)
	var secs := float(_sent_frames * FRAME_MS) / 1000.0
	_say("live stream ended - %.1f seconds out to the room" % secs)
	_note("sent %d frames as %s, %d bytes left unsent"
		% [_sent_frames, _stream_id, _tail.size()])
	_stream_id = ""
	_tail = PackedByteArray()
	return true


func sending() -> bool:
	return _sending


func stream_id() -> String:
	return _stream_id


func sent_frames() -> int:
	return _sent_frames


# ── receiving ────────────────────────────────────────────────────────────────

## ONE EVENT OFF THE FABRIC. Returns a log line, or "" for the silences that are
## deliberate. Same shape `TrackPool.on_event` has, so the seam matches on kind
## and hands it straight over.
func on_event(src: String, kind: String, body: Dictionary) -> String:
	match kind:
		KIND_START:
			return _on_start(src, start_of(body))
		KIND_FRAME:
			return _on_frame(src, frame_of(body))
		KIND_STOP:
			return _on_stop(src, stop_of(body))
	return ""


func _on_start(src: String, s: Dictionary) -> String:
	if s.is_empty():
		return ""
	# OUR OWN ANNOUNCEMENT, COME BACK THROUGH A RELAY. A phone that booked its own
	# frames would play everything twice.
	if src == fabric_id:
		return ""
	var rate := int(s["rate"])
	var frame_ms := int(s["frame_ms"])
	if rate != RATE_HZ or int(s["channels"]) != CHANNELS or frame_ms != FRAME_MS:
		# REFUSED, NOT GUESSED AT. A stream in a format this build cannot play is
		# a fault to name, not a thing to resample blind.
		return _refuse_note(("%s streams %d Hz / %d ch / %d ms and I can only play "
			+ "%d / %d / %d") % [_short(src), rate, int(s["channels"]), frame_ms,
			RATE_HZ, CHANNELS, FRAME_MS])
	var id := String(s["id"])
	# The epoch is not known until a frame arrives — the announcement carries no
	# instant, deliberately, because the frames each carry their own and a start
	# that was lost must not be the thing a whole stream depends on.
	_streams[src] = _fresh(id)
	if int(s["buffer_ms"]) != BUFFER_MS:
		_note("%s asked for %d ms of buffer; I keep %d"
			% [_short(src), int(s["buffer_ms"]), BUFFER_MS])
	_note("%s began a live stream (%s)" % [_short(src), id])
	return "live: %s began %s" % [src, id]


func _fresh(id: String) -> Dictionary:
	return {"id": id, "booked": {}, "next": -1, "epoch_ns": 0, "last_ns": _now(),
		"frames": 0, "gaps": 0, "late": 0, "slips": 0, "slip_ns": 0, "began": false}


## A FRAME. Booked against its own instant, never played from here — [drain] is
## the only road to the speaker, so ordering is decided by the clock rather than
## by the order the radio happened to deliver.
##
## A FRAME MAY ARRIVE WITH NO ANNOUNCEMENT AND IT IS STILL PLAYED. The start is
## one small datagram on a lossy wire; a receiver that refused a whole stream
## because it missed one would go silent for the most ordinary loss there is.
## The frame carries the id, the format is this build's only format, and the
## epoch is derived from the frame itself.
func _on_frame(src: String, f: Dictionary) -> String:
	if f.is_empty():
		return ""
	if src == fabric_id:
		return ""
	var id := String(f["id"])
	var st: Dictionary = _streams.get(src, {})
	if st.is_empty() or String(st["id"]) != id:
		st = _fresh(id)
		_streams[src] = st
		_note("%s: frames arrived for %s with no announcement - following anyway"
			% [_short(src), id])
	var now := _now()
	st["last_ns"] = now
	var seq := int(f["seq"])
	var pcm := Marshalls.base64_to_raw(String(f["pcm"]))
	if pcm.size() != FRAME_BYTES:
		st["late"] = int(st["late"]) + 1
		return _refuse_note("%s: a frame of %d bytes is not a frame (%d expected)"
			% [_short(src), pcm.size(), FRAME_BYTES])
	var play_ns := local_play_ns(int(f["t_play"]), _offset_ms(src))
	# A FRAME FROM A CLOCK WE DO NOT SHARE. See [FUTURE_SLACK_MS] and the identical
	# argument at `ChirpSync.RAVE_SLACK_MS`: an instant hours away is not a late
	# frame, it is a broken offset, and arithmetic'ing it into a schedule would
	# stall the stream forever rather than say so.
	if play_ns > now + (FUTURE_SLACK_MS + BUFFER_MS) * 1_000_000:
		st["late"] = int(st["late"]) + 1
		return _refuse_note("%s: frame %d claims to sound %.1f s from now - "
			% [_short(src), seq, float(play_ns - now) / 1e9]
			+ "that is not a clock we share")
	# THE EPOCH IS TAKEN FROM THE FIRST FRAME WE SEE, whichever one that is, and
	# every later frame's place is arithmetic off it. Deriving each frame's
	# deadline from its own `t_play` instead would let a single mistimed datagram
	# reorder the play head.
	if int(st["next"]) < 0:
		st["epoch_ns"] = play_ns - seq * FRAME_MS * 1_000_000
		st["next"] = seq
		if not bool(st["began"]):
			st["began"] = true
			stream_began.emit(src, id)
	if seq < int(st["next"]):
		# BEFORE THE HEAD HAS MOVED, "EARLIER" IS NOT "LATE". The epoch is taken
		# from whichever frame arrives first, and a radio that hesitates and then
		# delivers a burst BACKWARDS makes that the highest-numbered one — the whole
		# burst behind it would then be discarded as history that never played. So
		# while nothing has been handed to a speaker, the head simply moves back to
		# the earliest frame in hand. (The epoch is unaffected: it is derived as
		# `play_ns - seq * FRAME_MS` and every frame from one sender agrees on it.)
		if int(st["frames"]) + int(st["gaps"]) == 0:
			st["next"] = seq
		else:
			# ITS MOMENT HAS PASSED. Playing it now would put eight milliseconds of
			# the past into the present, which is a click. Counted, never spoken.
			st["late"] = int(st["late"]) + 1
			return ""
	(st["booked"] as Dictionary)[seq] = pcm
	return ""


func _on_stop(src: String, s: Dictionary) -> String:
	if s.is_empty() or src == fabric_id:
		return ""
	var st: Dictionary = _streams.get(src, {})
	if st.is_empty() or String(st["id"]) != String(s["id"]):
		return ""
	# THE BOOKED FRAMES STILL PLAY. A stop names the end of the SENDING, and a
	# buffer's worth of sound is still owed to the room; the stream retires when
	# the buffer has drained or gone idle.
	st["stopping"] = true
	_note("%s stopped sending after %d frames" % [_short(src), int(s["frames"])])
	return ""


## THE PLAY HEAD. Hand it the monotonic nanosecond and it emits every frame whose
## instant has come, in sequence order, filling gaps with silence. Returns how
## many frames were emitted, silence included.
##
## IT IS DRIVEN, NOT SELF-TIMED, exactly as `ChirpSync.tick` is: a test can play
## ten seconds of stream in a microsecond, and a phone runs the same code off
## `_process`. The deck adapter is what calls this at whatever rate its generator
## buffer wants filling.
func drain(now_ns: int) -> int:
	var played := 0
	for src: String in _streams.keys():
		played += _drain_one(src, _streams[src], now_ns)
	# Retirement is separate from draining so a stream cannot be erased out from
	# under the loop above.
	for src: String in _streams.keys():
		var st: Dictionary = _streams[src]
		var idle := now_ns - int(st["last_ns"]) > STREAM_IDLE_MS * 1_000_000
		var done := bool(st.get("stopping", false)) and (st["booked"] as Dictionary).is_empty()
		if int(st["next"]) >= 0 and (idle or done):
			_retire(src, st, "the sender went quiet" if idle else "the sender said so")
	return played


func _drain_one(src: String, st: Dictionary, now_ns: int) -> int:
	if int(st["next"]) < 0:
		return 0
	var booked: Dictionary = st["booked"]
	var played := 0
	while true:
		var seq := int(st["next"])
		var due := int(st["epoch_ns"]) + seq * FRAME_MS * 1_000_000
		if now_ns < due:
			break
		if booked.has(seq):
			wants_play.emit(booked[seq] as PackedByteArray, seq, false)
			booked.erase(seq)
			st["frames"] = int(st["frames"]) + 1
		else:
			# NO RETRANSMIT, EVER. Its moment is here and it is not; silence is the
			# only honest thing a live wire can put in the hole, and the hole is
			# counted so the stop's sentence can be true about it.
			# A stream that has been told to stop does not manufacture silence past
			# the end of what it was given.
			if bool(st.get("stopping", false)) and booked.is_empty():
				break
			wants_play.emit(silence(), seq, true)
			st["gaps"] = int(st["gaps"]) + 1
		st["next"] = seq + 1
		played += 1
	_correct_drift(src, st, now_ns)
	return played


## THE DRIFT CORRECTION, and it is the whole of it. See the header: the error
## shows up as the buffer's DEPTH wandering, so that is what is measured and that
## is what is nudged — one frame at a time, at most once per [SLIP_EVERY_MS].
func _correct_drift(src: String, st: Dictionary, now_ns: int) -> void:
	var booked: Dictionary = st["booked"]
	if booked.is_empty():
		return
	if now_ns - int(st["slip_ns"]) < SLIP_EVERY_MS * 1_000_000:
		return
	# How far ahead of the play head the sender has actually reached, in ms.
	var highest := int(st["next"])
	for k: int in booked.keys():
		highest = maxi(highest, k)
	var depth_ms := (highest - int(st["next"]) + 1) * FRAME_MS
	if depth_ms > BUFFER_MS + SLIP_MS:
		# THE SENDER IS OUTRUNNING US. Throw away the frame at the head — eight
		# milliseconds, once every ten seconds at most.
		booked.erase(int(st["next"]))
		st["next"] = int(st["next"]) + 1
		st["slips"] = int(st["slips"]) + 1
		st["slip_ns"] = now_ns
		_note("%s: buffer ran to %d ms - dropped one frame to catch up"
			% [_short(src), depth_ms])
	elif depth_ms < BUFFER_MS - SLIP_MS:
		# WE ARE OUTRUNNING THE SENDER. Hold the head back by one frame's worth by
		# moving the whole schedule later; nothing is played twice and nothing is
		# lost, the stream simply sits eight milliseconds further behind.
		st["epoch_ns"] = int(st["epoch_ns"]) + FRAME_MS * 1_000_000
		st["slips"] = int(st["slips"]) + 1
		st["slip_ns"] = now_ns
		_note("%s: buffer fell to %d ms - held the play head back one frame"
			% [_short(src), depth_ms])


## THE ONE SENTENCE A LISTENED-TO STREAM EARNS, and it is spoken at the END
## because that is the only moment the loss is a finished number.
func _retire(src: String, st: Dictionary, why: String) -> void:
	var frames := int(st["frames"])
	var gaps := int(st["gaps"])
	var total := frames + gaps
	var pct := 0 if total == 0 else int(round(100.0 * float(gaps) / float(total)))
	_streams.erase(src)
	stream_ended.emit(src, String(st["id"]), frames, gaps)
	_note("%s: %s - %d frames, %d gaps, %d late, %d slips"
		% [_short(src), why, frames, gaps, int(st["late"]), int(st["slips"])])
	if pct >= LOSS_SPEAK_PCT:
		_say("live from %s ended - %d%% of it never arrived" % [_short(src), pct])
	else:
		_say("live from %s ended" % _short(src))


# ── what a panel and a test can ask ──────────────────────────────────────────

func listening_count() -> int:
	return _streams.size()


## The books for one source, or {} for a phone we are not following.
func progress_of(src: String) -> Dictionary:
	var st: Dictionary = _streams.get(src, {})
	if st.is_empty():
		return {}
	return {"id": st["id"], "frames": int(st["frames"]), "gaps": int(st["gaps"]),
		"late": int(st["late"]), "slips": int(st["slips"]),
		"booked": (st["booked"] as Dictionary).size(),
		"next": int(st["next"])}


## Everything the workshop panel's LIVE row needs, in one call.
func state() -> Dictionary:
	var rows := []
	for src: String in _streams.keys():
		var p := progress_of(src)
		p["src"] = src
		rows.append(p)
	return {"sending": _sending, "id": _stream_id, "sent": _sent_frames,
		"listening": _streams.size(), "streams": rows,
		"frame_ms": FRAME_MS, "buffer_ms": BUFFER_MS,
		"line": _last_line, "note": _last_note}


func last_line() -> String:
	return _last_line


func last_note() -> String:
	return _last_note


func _short(id: String) -> String:
	return id.substr(0, 8) if id.length() > 8 else id


func _say(line: String) -> String:
	_last_line = line
	said.emit(line)
	return line


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


## A refusal a PERSON should hear: the operation they asked for did not happen.
func _refuse(line: String) -> bool:
	_say(line)
	return false


## A refusal only the LOG should hear: one datagram out of thousands went in the
## bin, and a mouth that read every one of them aloud would be the exact fault
## `ChirpSync.noted` was split out to cure.
func _refuse_note(line: String) -> String:
	_note(line)
	return line
