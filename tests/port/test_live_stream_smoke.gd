extends SceneTree
## THE LIVE WIRE, PINNED HEADLESS — R5, with no radio, no speaker and no clock but
## the one this file hands over, which is the only way any of it can be asserted.
##
## `scripts/net/live_stream.gd` is `RefCounted` with an injected clock, a signal
## for a transport and a signal for a speaker, exactly like `chirp_sync.gd` and
## `track_pool.gd`. So the whole feature — announce, chop, stamp, book, drain,
## gap, slip, stop — runs here between two streams in one process, wired through a
## fake mesh that can be told to drop, delay and REORDER datagrams. THE FAKE MESH
## IS THE TEST RIG: a real room loses and shuffles packets, and this one does it
## on a schedule, so "the gap became silence" and "the shuffle came out in order"
## are assertions rather than hopes.
##
## What is asserted, in order:
##   1. THE FRAME BUDGET — a REAL JSON frame datagram fits one WiFi payload, which
##      is the constraint the 8 ms frame length was derived from, and the tidier
##      10 ms provably does NOT,
##   2. THE ARITHMETIC — the frame chopping, the tail that is carried between
##      pushes, the schedule that is arithmetic rather than a stopwatch, and the
##      one-line clock conversion with its sign,
##   3. THE WIRE SHAPES — every message parses, and junk reads as absence,
##   4. A CLEAN STREAM end to end, played out in order, with ONE spoken sentence
##      at each end and nothing spoken in between,
##   5. LOSS — every fourth frame dropped — becomes SILENCE at the right instant,
##      counted, and the stream stays in sequence,
##   6. REORDER AND JITTER — frames delivered backwards inside a burst still play
##      forwards, and a frame that arrives after its moment is counted LATE and
##      never played out of order,
##   7. THE CLOCK IS REALLY USED — a peer 500 ms ahead has its frames played at
##      the same wall instant as a peer with no offset at all,
##   8. DRIFT — a sender running fast, and a sender running slow, are both pulled
##      back to the buffer depth by exactly one frame at a time,
##   9. THE REFUSALS — a foreign format, a frame from a clock we do not share, a
##      short frame, our own frames come back through a relay,
##  10. THE PRIVACY LAW — the frame is on PRIVATE_BODY_KEYS, the announcements are
##      pointedly not, and a relay proves both,
##  11. THE PURITY LAW — no disk, no OS, no audio device anywhere in the module.
## Prints === ALL PASS === or fails.

const LiveScript = preload("res://scripts/logic/mesh/live_stream.gd")
const Envelope = preload("res://scripts/logic/mesh/event_envelope.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 125
var _checks := 0

const MS := 1_000_000


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


# ── the rig ──────────────────────────────────────────────────────────────────

## Two streams on one wire. `drop_every` makes every Nth FRAME vanish, the way a
## crowded room's radio does; `hold` parks frames in a burst and releases them in
## whatever order `reverse` asks for, the way a radio that hesitated does.
class Wire:
	var a: RefCounted = null
	var b: RefCounted = null
	var a_id := "aaaaaaaa"
	var b_id := "bbbbbbbb"
	var drop_every := 0
	var frames_seen := 0
	var dropped := 0
	var hold := false
	var reverse := false
	var _held: Array = []

	func link() -> void:
		a.wants_send.connect(func(k, body, _t): _deliver(a_id, b, k, body))

	func _deliver(src: String, dst: RefCounted, kind: String, body: Dictionary) -> void:
		if kind == LiveScript.KIND_FRAME:
			frames_seen += 1
			if drop_every > 0 and frames_seen % drop_every == 0:
				dropped += 1
				return
			if hold:
				_held.append([src, kind, body])
				return
		dst.on_event(src, kind, body)

	## Let the parked burst through, forwards or backwards.
	func release() -> void:
		var batch := _held
		_held = []
		if reverse:
			batch.reverse()
		for m in batch:
			b.on_event(m[0], m[1], m[2])


## A frame of audio whose every sample says which frame it is, so a played frame
## can be identified without trusting the seq that came with it.
func _tone(mark: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(LiveScript.FRAME_BYTES)
	for i in LiveScript.FRAME_SAMPLES:
		b.encode_s16(i * 2, (mark * 7 + i) % 30000)
	return b


func _run(n: int) -> PackedByteArray:
	var out := PackedByteArray()
	for i in n:
		out.append_array(_tone(i))
	return out


func _initialize() -> void:
	_the_budget()
	_the_arithmetic()
	_the_shapes()
	_a_clean_stream()
	_a_lossy_stream()
	_reorder_and_lateness()
	_the_shared_clock()
	_drift()
	_the_refusals()
	_the_privacy_law()
	_the_purity_law()

	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


# ── 1. the budget ────────────────────────────────────────────────────────────

func _the_budget() -> void:
	print("\n-- one frame, one datagram --")
	var L := LiveScript
	_check(L.FRAME_SAMPLES == 384 and L.FRAME_BYTES == 768,
		"8 ms of 48 kHz 16-bit mono is %d samples / %d bytes"
			% [L.FRAME_SAMPLES, L.FRAME_BYTES])
	_check(L.RATE_HZ * L.FRAME_MS % 1000 == 0,
		"the frame is a whole number of samples - no fraction of one is ever sent")
	_check(L.FRAME_BYTES % 3 == 0,
		"the frame is a multiple of 3, so its base64 has no padding waste")
	_check(L.wire_bytes_for(L.FRAME_BYTES) < L.MAX_WIRE_BYTES,
		"a %d-byte frame is ~%d bytes on the wire, under WiFi's %d"
			% [L.FRAME_BYTES, L.wire_bytes_for(L.FRAME_BYTES), L.MAX_WIRE_BYTES])
	_check(L.wire_bytes_for(960) > L.MAX_WIRE_BYTES,
		"...and the tidier 10 ms frame (960 raw) would NOT have fit, which is why "
		+ "the frame is 8 ms")

	# The estimate is not a guess: build a real frame, JSON it, compare.
	var env := Envelope.make("abcdef01:9", "0123456789abcdef", L.KIND_FRAME,
		L.make_frame("0123456789abcdef:l99999999999", 65535, 1234567890123456789,
			_tone(3)), 1, Envelope.PROV_SELF, [], null, "")
	var wire := JSON.stringify({"k": "ev", "id": "89abcdef", "seq": 12345,
		"data": env}).length()
	_check(wire < L.MAX_WIRE_BYTES,
		"a REAL frame datagram is %d bytes, under %d" % [wire, L.MAX_WIRE_BYTES])
	_check(wire <= L.wire_bytes_for(L.FRAME_BYTES),
		"...and the estimate %d is honest about it" % L.wire_bytes_for(L.FRAME_BYTES))

	var start_env := Envelope.make("abcdef01:1", "0123456789abcdef", L.KIND_START,
		L.make_start("0123456789abcdef:l99999999999", L.RATE_HZ, L.CHANNELS,
			L.FRAME_MS, L.BUFFER_MS), 2, Envelope.PROV_SELF, [], null, "")
	_check(JSON.stringify(start_env).length() < 400,
		"the announcement is %d bytes - small enough to relay freely"
			% JSON.stringify(start_env).length())
	var rate_bps := L.RATE_HZ * L.CHANNELS * L.BYTES_PER_SAMPLE
	_check(rate_bps == 96000, "the stream is %d raw bytes a second" % rate_bps)
	_check(1000 / L.FRAME_MS == 125, "which is 125 datagrams a second, not more")


# ── 2. the arithmetic ────────────────────────────────────────────────────────

func _the_arithmetic() -> void:
	print("\n-- chopping, stamping and converting --")
	var L := LiveScript
	var clock := {"ns": 5_000_000_000}
	var s: RefCounted = LiveScript.new(func(): return clock["ns"])
	s.fabric_id = "aaaaaaaa"
	var sent: Array = []
	s.wants_send.connect(func(k, body, t): sent.append([k, body, t]))

	_check(s.push(_tone(0)) == 0 and s.sent_frames() == 0,
		"audio pushed with no stream running goes nowhere")
	_check(s.start("sid"), "a stream starts")
	_check(s.sending() and s.stream_id() == "sid", "...and says it is running")
	_check(sent.size() == 1 and sent[0][0] == L.KIND_START,
		"the announcement went out first")
	_check(int(sent[0][2]) == L.CONTROL_TTL, "...at ttl %d, so it relays" % L.CONTROL_TTL)
	_check(not s.start("again"), "a second start is REFUSED, not silently restarted")

	# THE STAMP IS THE MOMENT THE AUDIO IS OF. The buffer is the RECEIVER's money
	# and it is spent exactly once - a sender that spent it too would put the room
	# six hundred milliseconds behind with nothing disagreeing about it.
	_check(s.frame_play_ns(0) == clock["ns"],
		"frame 0 names NOW, not one buffer from now - the lateness is spent once")
	_check(s.frame_play_ns(10) - s.frame_play_ns(9) == L.FRAME_MS * MS,
		"...and each later frame exactly %d ms after the last" % L.FRAME_MS)

	# THE SCHEDULE IS ARITHMETIC, NOT A STOPWATCH: move the clock a long way and
	# the stamps do not move with it.
	var n0 := sent.size()
	s.push(_run(3))
	_check(s.sent_frames() == 3, "three frames of audio is three frames on the wire")
	_check(sent.size() == n0 + 3, "...and three datagrams")
	_check(int(sent[n0][2]) == L.FRAME_TTL, "a frame leaves at ttl 1 - it never relays")
	clock["ns"] += 9_000 * MS
	s.push(_run(1))
	var f3: Dictionary = L.frame_of(sent[n0 + 3][1])
	_check(int(f3["t_play"]) == s.frame_play_ns(3),
		"a frame pushed nine seconds late still names ITS OWN instant, not now's")
	_check(int(f3["seq"]) == 3, "and its sequence is unbroken")

	# The tail: a push that is not a whole number of frames keeps the remainder.
	var before: int = s.sent_frames()
	var whole := _tone(9)
	var half_a := whole.slice(0, L.FRAME_BYTES / 2)
	var half_b := whole.slice(L.FRAME_BYTES / 2, L.FRAME_BYTES)
	_check(s.push(half_a) == 0, "half a frame sends nothing")
	_check(s.sent_frames() == before, "...and is not counted")
	_check(s.push(half_b) == 1, "the other half completes it")
	var last: Dictionary = L.frame_of(sent[sent.size() - 1][1])
	_check(Marshalls.base64_to_raw(String(last["pcm"])) == _tone(9),
		"AND THE TWO HALVES ARE THE FRAME, byte for byte")

	_check(s.stop(), "a stream stops")
	_check(sent[sent.size() - 1][0] == L.KIND_STOP, "the goodbye went out")
	_check(not s.sending() and not s.stop(),
		"...and a second stop is refused, not sent twice")

	# THE ONE CONVERSION, and its sign. A peer 100 ms AHEAD names an instant that
	# is 100 ms EARLIER here — the convention at ChirpSync.rave_local_start_ns.
	_check(L.local_play_ns(1_000_000_000, 0.0, 0) == 1_000_000_000,
		"no offset, no buffer: the instant is itself")
	_check(L.local_play_ns(1_000_000_000, 100.0, 0) == 900_000_000,
		"a peer 100 ms AHEAD names an instant 100 ms EARLIER on our clock")
	_check(L.local_play_ns(1_000_000_000, -100.0, 0) == 1_100_000_000,
		"...and a peer 100 ms behind, one 100 ms later")
	_check(L.local_play_ns(0, 0.0) == L.BUFFER_MS * MS,
		"and the buffer is added on top, once")
	_check(L.silence().size() == L.FRAME_BYTES,
		"a gap is a whole frame of silence, not a shorter one")
	var quiet := true
	for i in L.FRAME_SAMPLES:
		if L.silence().decode_s16(i * 2) != 0:
			quiet = false
	_check(quiet, "...and every sample of it is zero")


# ── 3. the wire shapes ───────────────────────────────────────────────────────

func _the_shapes() -> void:
	print("\n-- the wire shapes --")
	var L := LiveScript
	var st := L.start_of(L.make_start("s1", 48000, 1, 8, 300))
	_check(not st.is_empty() and int(st["rate"]) == 48000,
		"an announcement parses and carries its format")
	var f := L.frame_of(L.make_frame("s1", 7, 123, _tone(1)))
	_check(not f.is_empty() and int(f["seq"]) == 7, "a frame parses")
	_check(Marshalls.base64_to_raw(String(f["pcm"])) == _tone(1),
		"...and its bytes survive base64 unchanged")
	var sp := L.stop_of(L.make_stop("s1", 42))
	_check(not sp.is_empty() and int(sp["frames"]) == 42, "a goodbye parses")
	_check(L.frame_of({}).is_empty() and L.frame_of("nonsense").is_empty(),
		"junk reads as absence, the way it does on every wire here")
	_check(L.frame_of({L.KIND_FRAME: {"id": "", "seq": 1, "t_play": 1, "pcm": ""}}).is_empty(),
		"...and so does a frame with no stream id")
	_check(L.frame_of(L.make_start("s1", 48000, 1, 8, 300)).is_empty(),
		"an announcement is not a frame")
	_check(L.start_of(L.make_frame("s1", 0, 0, _tone(0))).is_empty(),
		"...and a frame is not an announcement")


# ── 4. a clean stream ────────────────────────────────────────────────────────

class Heard:
	var seqs: Array[int] = []
	var pcm: Array = []
	var silents := 0

	func on(b: PackedByteArray, seq: int, silent: bool) -> void:
		seqs.append(seq)
		pcm.append(b)
		if silent:
			silents += 1


func _pair(clock: Dictionary) -> Array:
	var now := func(): return clock["ns"]
	var s: RefCounted = LiveScript.new(now)
	var r: RefCounted = LiveScript.new(now)
	s.fabric_id = "aaaaaaaa"
	r.fabric_id = "bbbbbbbb"
	var w := Wire.new()
	w.a = s
	w.b = r
	w.link()
	return [s, r, w]


func _a_clean_stream() -> void:
	print("\n-- a clean stream, end to end --")
	var L := LiveScript
	var clock := {"ns": 1_000_000_000}
	var rig := _pair(clock)
	var sender: RefCounted = rig[0]
	var recv: RefCounted = rig[1]

	var said: Array[String] = []
	var notes: Array[String] = []
	recv.said.connect(func(l: String): said.append(l))
	recv.noted.connect(func(l: String): notes.append(l))
	var heard := Heard.new()
	recv.wants_play.connect(heard.on)
	var began := {"n": 0}
	var ended: Array = []
	recv.stream_began.connect(func(_s, _i): began["n"] += 1)
	recv.stream_ended.connect(func(s, i, f, g): ended.append([s, i, f, g]))

	sender.start("live1")
	_check(recv.listening_count() == 1, "the announcement is heard and followed")
	_check(said.is_empty(), "and NOTHING is spoken on the receiver for an announcement")

	sender.push(_run(50))
	var p: Dictionary = recv.progress_of("aaaaaaaa")
	_check(int(p["booked"]) == 50, "fifty frames are BOOKED, none played yet")
	_check(began["n"] == 1, "the stream began once")
	_check(heard.seqs.is_empty(), "the play head has not moved - nothing is due")

	# Nothing is due until the buffer has been spent.
	recv.drain(clock["ns"] + (L.BUFFER_MS - 1) * MS)
	_check(heard.seqs.is_empty(),
		"one millisecond before the buffer is up, still nothing")
	recv.drain(clock["ns"] + L.BUFFER_MS * MS)
	_check(heard.seqs.size() == 1 and heard.seqs[0] == 0,
		"AT the buffer's instant, exactly frame 0 plays")

	# Walk the play head forward frame by frame.
	for i in range(1, 50):
		recv.drain(clock["ns"] + (L.BUFFER_MS + i * L.FRAME_MS) * MS)
	_check(heard.seqs.size() == 50, "all fifty frames played")
	var in_order := true
	var right_bytes := true
	for i in 50:
		if heard.seqs[i] != i:
			in_order = false
		if heard.pcm[i] != _tone(i):
			right_bytes = false
	_check(in_order, "...in order, 0 through 49")
	_check(right_bytes, "AND EACH ONE IS THE AUDIO THAT WENT IN, byte for byte")
	_check(heard.silents == 0, "no silence was invented - nothing was lost")
	_check(int(recv.progress_of("aaaaaaaa")["gaps"]) == 0, "...and no gap was counted")
	_check(said.is_empty(), "STILL nothing spoken - a running stream does not narrate")

	# The goodbye, and then the retirement.
	clock["ns"] += (L.BUFFER_MS + 50 * L.FRAME_MS) * MS
	sender.stop()
	recv.drain(clock["ns"])
	_check(ended.size() == 1, "the stream retired when its buffer ran out")
	_check(int(ended[0][2]) == 50 and int(ended[0][3]) == 0,
		"fifty frames, no gaps")
	_check(recv.listening_count() == 0, "and nothing is left in the books")
	_check(said.size() == 1, "ONE spoken sentence for the whole stream")
	_check(said[0].find("ended") != -1 and said[0].find("%") == -1,
		"and it is the plain ending, with no loss in it: %s" % said[0])
	var senders_said: Array[String] = []
	sender.said.connect(func(l: String): senders_said.append(l))
	sender.start("live2")
	sender.stop()
	_check(senders_said.size() == 2,
		"the SENDER says exactly two things in a stream's life: hello and goodbye")
	_check(senders_said[0].find("streaming live") != -1,
		"the first is the start: %s" % senders_said[0])


# ── 5. loss becomes silence ──────────────────────────────────────────────────

func _a_lossy_stream() -> void:
	print("\n-- every fourth frame lost, and the hole is silence --")
	var L := LiveScript
	var clock := {"ns": 2_000_000_000}
	var rig := _pair(clock)
	var sender: RefCounted = rig[0]
	var recv: RefCounted = rig[1]
	var wire: Wire = rig[2]
	wire.drop_every = 4

	var said: Array[String] = []
	recv.said.connect(func(l: String): said.append(l))
	var heard := Heard.new()
	recv.wants_play.connect(heard.on)

	sender.start("lossy")
	sender.push(_run(40))
	_check(wire.dropped == 10, "%d frames never made it off the wire" % wire.dropped)

	for i in 40:
		recv.drain(clock["ns"] + (L.BUFFER_MS + i * L.FRAME_MS) * MS)
	_check(heard.seqs.size() == 40, "FORTY FRAMES STILL PLAYED - the head never stalled")
	var seq_ok := true
	for i in 40:
		if heard.seqs[i] != i:
			seq_ok = false
	_check(seq_ok, "...in unbroken sequence, gaps included")
	_check(heard.silents == 10, "%d of them were silence" % heard.silents)
	var holes_right := true
	for i in 40:
		# The wire drops frames 3, 7, 11... (every 4th delivery, 1-indexed).
		var lost := (i + 1) % 4 == 0
		if lost and heard.pcm[i] != L.silence():
			holes_right = false
		if not lost and heard.pcm[i] != _tone(i):
			holes_right = false
	_check(holes_right, "AND THE SILENCE IS EXACTLY WHERE THE LOSS WAS - not shifted")
	var pr: Dictionary = recv.progress_of("aaaaaaaa")
	_check(int(pr["gaps"]) == 10 and int(pr["frames"]) == 30,
		"the books say 30 played, 10 filled")
	_check(said.is_empty(), "and not one word was spoken about any of it")

	clock["ns"] += (L.BUFFER_MS + 40 * L.FRAME_MS) * MS
	sender.stop()
	recv.drain(clock["ns"])
	_check(said.size() == 1, "ONE sentence at the end, as always")
	_check(said[0].find("25%") != -1,
		"and THIS one carries the loss, because 25%% is over the %d%% threshold: %s"
			% [L.LOSS_SPEAK_PCT, said[0]])


# ── 6. reorder, and a frame that came too late ───────────────────────────────

func _reorder_and_lateness() -> void:
	print("\n-- the radio shuffled the burst --")
	var L := LiveScript
	var clock := {"ns": 3_000_000_000}
	var rig := _pair(clock)
	var sender: RefCounted = rig[0]
	var recv: RefCounted = rig[1]
	var wire: Wire = rig[2]
	var heard := Heard.new()
	recv.wants_play.connect(heard.on)

	sender.start("shuffled")
	wire.hold = true
	wire.reverse = true
	sender.push(_run(12))
	_check(int(recv.progress_of("aaaaaaaa").get("booked", 0)) == 0,
		"the burst is parked on the wire - nothing has arrived")
	wire.release()
	_check(int(recv.progress_of("aaaaaaaa")["booked"]) == 12,
		"...and lands all at once, BACKWARDS: 11 first, 0 last")

	for i in 12:
		recv.drain(clock["ns"] + (L.BUFFER_MS + i * L.FRAME_MS) * MS)
	var fwd := true
	for i in 12:
		if heard.seqs[i] != i or heard.pcm[i] != _tone(i):
			fwd = false
	_check(fwd, "AND IT PLAYS FORWARDS - the clock decides order, not the radio")
	_check(heard.silents == 0, "with no invented silence")

	# A frame whose moment has already passed.
	var late_body := L.make_frame("shuffled", 3, sender.frame_play_ns(3), _tone(3))
	var n := heard.seqs.size()
	recv.on_event("aaaaaaaa", L.KIND_FRAME, late_body)
	recv.drain(clock["ns"] + (L.BUFFER_MS + 20 * L.FRAME_MS) * MS)
	_check(int(recv.progress_of("aaaaaaaa")["late"]) == 1,
		"a frame that arrives after its instant is counted LATE")
	var replayed := false
	for i in range(n, heard.seqs.size()):
		if heard.seqs[i] == 3:
			replayed = true
	_check(not replayed,
		"...and is NEVER played out of order - its moment is gone, and a click is worse")

	# A whole stream that arrives with no announcement at all is still followed.
	var clock2 := {"ns": 4_000_000_000}
	var rig2 := _pair(clock2)
	var s2: RefCounted = rig2[0]
	var r2: RefCounted = rig2[1]
	var heard2 := Heard.new()
	r2.wants_play.connect(heard2.on)
	var sent2: Array = []
	s2.wants_send.connect(func(k, b, _t):
		if k == LiveScript.KIND_FRAME:
			sent2.append(b))
	s2.start("orphan")
	s2.push(_run(5))
	# Replay the frames into a receiver that never heard the start.
	var r3: RefCounted = LiveScript.new(func(): return clock2["ns"])
	r3.fabric_id = "cccccccc"
	var heard3 := Heard.new()
	r3.wants_play.connect(heard3.on)
	var notes3: Array[String] = []
	r3.noted.connect(func(l: String): notes3.append(l))
	for b in sent2:
		r3.on_event("aaaaaaaa", LiveScript.KIND_FRAME, b)
	for i in 5:
		r3.drain(clock2["ns"] + (L.BUFFER_MS + i * L.FRAME_MS) * MS)
	_check(heard3.seqs.size() == 5,
		"A STREAM WITH NO ANNOUNCEMENT STILL PLAYS - one lost datagram is not a "
		+ "reason to go deaf")
	var noticed := false
	for l in notes3:
		if l.find("no announcement") != -1:
			noticed = true
	_check(noticed, "...and the missing start is noted, never spoken")


# ── 7. the shared clock is really used ───────────────────────────────────────
#
# THE POINT OF THE WHOLE FEATURE, and the one thing a stream cannot fake: two
# senders whose clocks disagree by half a second must be played at the SAME wall
# instant here, because each frame names an instant on ITS OWN clock and the
# chirp table is what converts it. If the offset were ignored, one of them would
# be half a second out.

func _the_shared_clock() -> void:
	print("\n-- the chirp clock, spent --")
	var L := LiveScript
	var clock := {"ns": 6_000_000_000}
	var now := func(): return clock["ns"]

	var recv: RefCounted = LiveScript.new(now)
	recv.fabric_id = "meeeeeee"
	# `aaaaaaaa`'s clock runs 500 ms AHEAD of ours; `cccccccc`'s agrees with ours.
	recv.offset_ms_for = func(src: String) -> float:
		return 500.0 if src == "aaaaaaaa" else 0.0
	var when := {}
	recv.wants_play.connect(func(_b: PackedByteArray, seq: int, _s: bool):
		when[seq] = clock["ns"])

	# Both senders stamp frame 0 for "one buffer from now on my own clock". The
	# ahead one's stamp is therefore 500 ms larger for the same real moment.
	var t0: int = clock["ns"] + L.BUFFER_MS * MS
	recv.on_event("aaaaaaaa", L.KIND_FRAME,
		L.make_frame("ahead", 0, t0 + 500 * MS, _tone(0)))
	var p_ahead: Dictionary = recv.progress_of("aaaaaaaa")
	_check(int(p_ahead["booked"]) == 1, "the ahead peer's frame is booked")

	var recv2: RefCounted = LiveScript.new(now)
	recv2.fabric_id = "meeeeeee"
	var when2 := {}
	recv2.wants_play.connect(func(_b: PackedByteArray, seq: int, _s: bool):
		when2[seq] = clock["ns"])
	recv2.on_event("cccccccc", L.KIND_FRAME, L.make_frame("level", 0, t0, _tone(0)))

	# Walk one wall clock forward and see when each fires.
	for step in 80:
		clock["ns"] = 6_000_000_000 + step * 10 * MS
		recv.drain(clock["ns"])
		recv2.drain(clock["ns"])
	_check(when.has(0) and when2.has(0), "both frames played")
	_check(absi(int(when[0]) - int(when2[0])) <= 10 * MS,
		"A PEER 500 ms AHEAD AND A PEER IN STEP PLAY AT THE SAME WALL INSTANT "
		+ "(%d ns apart) - the chirp table did that" % absi(int(when[0]) - int(when2[0])))

	# And with the offset ignored, they would NOT have — pinned so the sign
	# cannot silently invert.
	_check(L.local_play_ns(t0 + 500 * MS, 500.0) == L.local_play_ns(t0, 0.0),
		"the conversion is exactly what makes that true")
	_check(L.local_play_ns(t0 + 500 * MS, 0.0)
		- L.local_play_ns(t0 + 500 * MS, 500.0) == 500 * MS,
		"...and a 500 ms offset moves the instant by exactly 500 ms")


# ── 8. drift ─────────────────────────────────────────────────────────────────

func _drift() -> void:
	print("
-- the buffer's depth, and the two ways it wanders --")
	var L := LiveScript
	# The clock starts well past one slip window so the very first correction is
	# not refused for being too soon after a zero that never happened.
	var clock := {"ns": 20_000_000_000}
	var now := func(): return clock["ns"]
	var recv: RefCounted = LiveScript.new(now)
	recv.fabric_id = "meeeeeee"
	var heard := Heard.new()
	recv.wants_play.connect(heard.on)
	var notes: Array[String] = []
	recv.noted.connect(func(l: String): notes.append(l))

	# A SENDER OUTRUNNING US: it has stamped more than one buffer's worth of
	# future, so the play head must be pulled forward by exactly one frame.
	var deep := (L.BUFFER_MS + L.SLIP_MS) / L.FRAME_MS + 6
	var t0: int = clock["ns"]
	for i in deep:
		recv.on_event("aaaaaaaa", L.KIND_FRAME,
			L.make_frame("fast", i, t0 + i * L.FRAME_MS * MS, _tone(i)))
	var p0: Dictionary = recv.progress_of("aaaaaaaa")
	_check(int(p0["booked"]) == deep and int(p0["next"]) == 0,
		"%d frames are booked, %d ms deep - over the %d ms the buffer wants"
			% [deep, deep * L.FRAME_MS, L.BUFFER_MS])
	var before: int = int(p0["next"])
	# Drain one millisecond BEFORE frame 0 is due, so the only thing that can move
	# the head is the correction itself.
	recv.drain(t0 + L.BUFFER_MS * MS - MS)
	var after: Dictionary = recv.progress_of("aaaaaaaa")
	_check(heard.seqs.is_empty(), "nothing was due, so nothing was played")
	_check(int(after["slips"]) == 1, "one drift correction was made, not a cascade")
	_check(int(after["next"]) == before + 1,
		"and the play head moved forward by EXACTLY one frame (%d ms)" % L.FRAME_MS)
	var said_it := false
	for l in notes:
		if l.find("catch up") != -1:
			said_it = true
	_check(said_it, "...noted as a dropped frame, never spoken")

	# ...and only once inside the slip window, whatever the depth.
	var slips_before: int = int(after["slips"])
	recv.drain(t0 + L.BUFFER_MS * MS - MS)
	_check(int(recv.progress_of("aaaaaaaa")["slips"]) == slips_before,
		"a second correction inside %d ms is refused - a stutter is worse than %d ms of error"
			% [L.SLIP_EVERY_MS, L.SLIP_MS])

	# A SENDER FALLING BEHIND US: a thin buffer holds the head back rather than
	# racing through it.
	var clock2 := {"ns": 40_000_000_000}
	var recv2: RefCounted = LiveScript.new(func(): return clock2["ns"])
	recv2.fabric_id = "meeeeeee"
	var notes2: Array[String] = []
	recv2.noted.connect(func(l: String): notes2.append(l))
	var heard2 := Heard.new()
	recv2.wants_play.connect(heard2.on)
	var thin := (L.BUFFER_MS - L.SLIP_MS) / L.FRAME_MS - 6
	var u0: int = clock2["ns"]
	for i in thin:
		recv2.on_event("aaaaaaaa", L.KIND_FRAME,
			L.make_frame("slow", i, u0 + i * L.FRAME_MS * MS, _tone(i)))
	var epoch_before: int = u0 + L.BUFFER_MS * MS
	recv2.drain(u0 + L.BUFFER_MS * MS - MS)
	_check(int(recv2.progress_of("aaaaaaaa")["slips"]) == 1,
		"a %d ms buffer is too thin, and it corrects in the other direction"
			% (thin * L.FRAME_MS))
	var held := false
	for l in notes2:
		if l.find("held the play head back") != -1:
			held = true
	_check(held, "...by holding the head back one frame rather than dropping one")
	_check(heard2.seqs.is_empty(),
		"AND NOTHING WAS PLAYED TWICE OR THROWN AWAY to do it")
	_check(int(recv2.progress_of("aaaaaaaa")["booked"]) == thin,
		"every frame that had arrived is still in hand")
	# The correction's authority, stated as the number it must beat.
	var ppm := L.FRAME_MS * 1000000 / L.SLIP_EVERY_MS
	_check(ppm > 50,
		"one frame per %d s is %d ppm of authority, which outruns the 50 ppm two "
			% [L.SLIP_EVERY_MS / 1000, ppm] + "phones actually differ by")


# ── 9. the refusals ──────────────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- what is refused, and how loudly --")
	var L := LiveScript
	var clock := {"ns": 9_000_000_000}
	var now := func(): return clock["ns"]
	var recv: RefCounted = LiveScript.new(now)
	recv.fabric_id = "meeeeeee"
	var said: Array[String] = []
	var notes: Array[String] = []
	recv.said.connect(func(l: String): said.append(l))
	recv.noted.connect(func(l: String): notes.append(l))
	var heard := Heard.new()
	recv.wants_play.connect(heard.on)

	# A FORMAT THIS BUILD CANNOT PLAY.
	recv.on_event("aaaaaaaa", L.KIND_START, L.make_start("odd", 44100, 2, 20, 300))
	_check(recv.listening_count() == 0, "a stream in a foreign format is not followed")
	_check(said.is_empty() and notes.size() == 1,
		"...and it is NOTED, not spoken - one peer's format is not news for a mouth")

	# A CLOCK WE DO NOT SHARE. The exact field fault ChirpSync.RAVE_SLACK_MS was
	# written for, wearing a live stream's hat.
	recv.on_event("aaaaaaaa", L.KIND_FRAME,
		L.make_frame("mad", 0, clock["ns"] + 3600 * 1000 * MS, _tone(0)))
	_check(int(recv.progress_of("aaaaaaaa").get("booked", 0)) == 0,
		"a frame claiming to sound an hour from now is REFUSED, not scheduled")
	_check(said.is_empty(), "still nothing spoken")

	# A SHORT FRAME.
	var runt := L.make_frame("mad", 1, clock["ns"] + L.BUFFER_MS * MS,
		PackedByteArray([1, 2, 3, 4]))
	recv.on_event("aaaaaaaa", L.KIND_FRAME, runt)
	_check(int(recv.progress_of("aaaaaaaa").get("booked", 0)) == 0,
		"a frame of the wrong length is not a frame")
	_check(said.is_empty(), "and STILL nothing spoken - these are log lines")

	# OUR OWN FRAMES, COME BACK. A phone that booked its own audio would play
	# everything twice.
	var mine: RefCounted = LiveScript.new(now)
	mine.fabric_id = "meeeeeee"
	mine.on_event("meeeeeee", L.KIND_START, L.make_start("self", L.RATE_HZ,
		L.CHANNELS, L.FRAME_MS, L.BUFFER_MS))
	mine.on_event("meeeeeee", L.KIND_FRAME,
		L.make_frame("self", 0, clock["ns"] + L.BUFFER_MS * MS, _tone(0)))
	_check(mine.listening_count() == 0, "a phone never follows its own stream")

	# A stream nobody has fed goes idle and retires by itself.
	var quiet: RefCounted = LiveScript.new(now)
	quiet.fabric_id = "meeeeeee"
	var q_said: Array[String] = []
	quiet.said.connect(func(l: String): q_said.append(l))
	quiet.on_event("aaaaaaaa", L.KIND_FRAME,
		L.make_frame("walkout", 0, clock["ns"] + L.BUFFER_MS * MS, _tone(0)))
	quiet.drain(clock["ns"] + L.BUFFER_MS * MS)
	_check(quiet.listening_count() == 1, "a stream with one frame is still a stream")
	quiet.drain(clock["ns"] + (L.BUFFER_MS + L.STREAM_IDLE_MS + 1) * MS)
	_check(quiet.listening_count() == 0,
		"a sender that walked out of the room retires after %d ms of silence"
			% L.STREAM_IDLE_MS)
	_check(q_said.size() == 1, "with ONE spoken sentence, like every other ending")

	var st: Dictionary = recv.state()
	_check(int(st["frame_ms"]) == L.FRAME_MS and int(st["buffer_ms"]) == L.BUFFER_MS,
		"the panel can read the format off the state")
	_check(not bool(st["sending"]), "...and that this phone is not the one streaming")


# ── 10. the privacy law ──────────────────────────────────────────────────────

func _the_privacy_law() -> void:
	print("\n-- what a relay is allowed to carry --")
	var L := LiveScript
	_check(Envelope.PRIVATE_BODY_KEYS.has(L.KIND_FRAME),
		"a FRAME is private - it is eight milliseconds of one room's air")
	_check(not Envelope.PRIVATE_BODY_KEYS.has(L.KIND_START)
		and not Envelope.PRIVATE_BODY_KEYS.has(L.KIND_STOP),
		"the announcements are NOT - they are advertisements, like `cap` and "
		+ "`track_offer`, and they relay")

	var env := Envelope.make("e:1", "aaaaaaaa", L.KIND_FRAME,
		L.make_frame("s", 0, 1, _tone(0)), 3, Envelope.PROV_SELF, [], null, "")
	# (port) the port's envelope never relays a private body (may_relay) instead of stripping it
	_check(not Envelope.may_relay(env, L.make_frame("s", 0, 1, _tone(0))),
		"a relay STRIPS a frame even if a future kind forgot the ttl")
	var st := Envelope.make("e:2", "aaaaaaaa", L.KIND_START,
		L.make_start("s", L.RATE_HZ, L.CHANNELS, L.FRAME_MS, L.BUFFER_MS), 3,
		Envelope.PROV_SELF, [], null, "")
	_check(Envelope.may_relay(st, L.make_start("s", L.RATE_HZ, L.CHANNELS, L.FRAME_MS, L.BUFFER_MS)),
		"...and carries an announcement a hop further, which is how a room hears "
		+ "that somebody is streaming")
	_check(L.FRAME_TTL == 1,
		"frames leave at ttl 1 - the near half of the law, and the cheap half too")
	_check(L.CONTROL_TTL > 1, "an announcement leaves with a hop to spend")


# ── 11. the purity law ───────────────────────────────────────────────────────

func _the_purity_law() -> void:
	print("\n-- no disk, no OS, no speaker in the protocol --")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/live_stream.gd")
	for forbidden in ["FileAccess", "DirAccess", "ConfigFile", "user://",
			"ResourceLoader", "AudioStreamPlayer", "AudioStreamGenerator",
			"AudioServer", "OS.", "Time.get_"]:
		_check(src.find(forbidden) == -1,
			"the live stream reaches for no `%s`" % forbidden)
	_check(src.find("_now_ns") != -1 and src.find("offset_ms_for") != -1,
		"both its clocks are INJECTED, the way chirp_sync.gd's is")
	var deck := FileAccess.get_file_as_string("res://scripts/integration/live_deck.gd")
	_check(deck.find("AudioStreamGeneratorPlayback") != -1,
		"and the one generator in the feature lives alone in the deck adapter")
