extends SceneTree
## THE SHARED TRANSPORT BAR, PINNED HEADLESS — R6, with no radio, no speaker and
## no clock but the ones this file hands over.
##
## `scripts/net/session_reel.gd` is `RefCounted` with an injected clock, an
## injected per-peer offset and an injected "do I hold this song", exactly like
## `live_stream.gd`. So the whole feature — pause, resume, seek, the race between
## two thumbs, and the handshake that catches a latecomer up — runs here between
## three reels in one process on a fake wire, with three DIFFERENT clocks that
## disagree by hundreds of milliseconds. THE DISAGREEING CLOCKS ARE THE TEST RIG:
## the entire claim of this feature is that a room flips together despite them,
## and a bench where every phone read the same integer would prove nothing.
##
## What is asserted, in order:
##   1. THE BUDGET — every REAL JSON datagram is an order of magnitude inside one
##      WiFi payload, commands and states and asks alike,
##   2. THE ARITHMETIC — the (gen, src) total order, the clock conversion and its
##      SIGN, the position walk, the clock text,
##   3. THE WIRE SHAPES — every message parses and junk reads as absence,
##   4. TWO PHONES PAUSE TOGETHER — at the same instant on two clocks that differ,
##      with the presser waiting exactly as long as the far phone,
##   5. RESUME AND SEEK — the position survives a pause, and a seek keeps whatever
##      the reel was doing,
##   6. THE RACE — two pauses crossing in flight leave both phones on ONE command,
##      and the loser is noted rather than spoken,
##   7. THE LATE JOINER — asks, is answered, and lands at the right millisecond on
##      a drifted clock; and says so honestly when it lacks the track,
##   8. THE REFUSALS — a stamp from a clock we do not share, a stale command, a
##      pause with nothing to pause, our own events come back through a relay,
##   9. ONE SENTENCE PER OPERATION — the mouth is counted, not hoped at,
##  10. THE PRIVACY LAW — all three kinds RELAY, deliberately, and a relay proves
##      it,
##  11. THE PURITY LAW — no disk, no OS, no audio device anywhere in the module.
## Prints === ALL PASS === or fails.

const ReelScript = preload("res://scripts/logic/mesh/session_reel.gd")
const Envelope = preload("res://tests/port/support/event_envelope_original.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 159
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

## One phone: a reel, a clock it alone reads, and the jumps its deck was told to
## make. Dictionary-boxed clock because a GDScript lambda captures by value and a
## bare int would freeze at whatever it was when the closure was built.
class Phone:
	var id := ""
	var clock := {"ns": 0}
	var reel: RefCounted = null
	var said: Array[String] = []
	var notes: Array[String] = []
	var jumps: Array = []
	var missing: Array[String] = []

	func _init(fid: String, t0: int, offsets: Dictionary, held: Dictionary) -> void:
		id = fid
		clock["ns"] = t0
		var c := clock
		reel = ReelScript.new(func(): return c["ns"])
		reel.fabric_id = fid
		# HOW FAR AHEAD OF *US* EACH PEER'S CLOCK RUNS. Derived from the bench's own
		# t0s, which is exactly what ChirpSync measures out of the air.
		reel.offset_ms_for = func(src: String) -> float:
			return float(offsets.get(src, 0.0))
		reel.have_track = func(h: String) -> bool: return bool(held.get(h, true))
		reel.said.connect(func(l: String): said.append(l))
		reel.noted.connect(func(l: String): notes.append(l))
		reel.wants_jump.connect(func(t, p, pl): jumps.append([t, p, pl]))
		reel.missing_track.connect(func(h: String): missing.append(h))

	## Advance this phone's own clock to a shared wall instant and let it flip.
	func at(wall_ns: int, skew_ns: int) -> int:
		clock["ns"] = wall_ns + skew_ns
		return reel.tick(clock["ns"])


## Every reel hears every other reel, immediately. Loss and reorder are R5's
## problem; this file's subject is TIME, so the wire is honest and the clocks lie.
class Wire:
	var phones: Array = []
	## THE CROSSING. With `hold` on, nothing is delivered until [release] — which
	## is the only way to build a genuine race on a bench where a signal arrives
	## before the sender's next statement runs. A room where the radio were this
	## instant would never HAVE a race, and the race is the thing being tested.
	var hold := false
	var _held: Array = []

	func add(p) -> void:
		phones.append(p)
		p.reel.wants_send.connect(func(k, body, _t): _deliver(p.id, k, body))

	func _deliver(src: String, kind: String, body: Dictionary) -> void:
		if hold:
			_held.append([src, kind, body])
			return
		for q in phones:
			q.reel.on_event(src, kind, body)

	func release() -> void:
		var batch := _held
		_held = []
		hold = false
		for m in batch:
			_deliver(m[0], m[1], m[2])


func _initialize() -> void:
	_the_budget()
	_the_arithmetic()
	_the_shapes()
	_two_phones_pause_together()
	_resume_and_seek()
	_the_race()
	_the_late_joiner()
	_the_refusals()
	_the_mouth()
	_the_lane_prefix()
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

func _datagram(kind: String, body: Dictionary) -> int:
	# A REAL envelope, JSON-encoded exactly as LanMesh puts it on the air.
	return JSON.stringify(Envelope.make("e:0123456789abcdef",
		"aaaaaaaabbbbccccddddeeeeffff0000", kind, body, ReelScript.TTL,
		Envelope.PROV_SELF)).length()


func _the_budget() -> void:
	print("\n-- what fits in one datagram --")
	var R := ReelScript
	var hash64 := "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
	var cmd := _datagram(R.KIND_CMD, R.make_cmd(4096, hash64, 5_999_000, false,
		1_700_000_000_000_000_000))
	var st := _datagram(R.KIND_STATE, R.make_state(4096, "ffffffffffffffff", hash64,
		5_999_000, true, 1_700_000_000_000_000_000))
	var ask := _datagram(R.KIND_ASK, R.make_ask())
	print("   cmd %d B, state %d B, ask %d B (wall %d)"
		% [cmd, st, ask, R.MAX_WIRE_BYTES])
	_check(cmd < R.MAX_WIRE_BYTES, "a REAL command datagram fits one WiFi payload")
	_check(st < R.MAX_WIRE_BYTES, "...so does a full state answer")
	_check(ask < R.MAX_WIRE_BYTES, "...and an ask is barely a datagram at all")
	# Not "it fits" but "it fits with room to spare": a control message that was
	# CLOSE to the wall would be a fragmentation bug waiting for a longer hash.
	_check(cmd * 4 < R.MAX_WIRE_BYTES,
		"a command is under a quarter of the wall - room for a longer id, forever")
	_check(st * 4 < R.MAX_WIRE_BYTES, "and so is a state")
	_check(R.MAX_WIRE_BYTES == 1472, "the wall is the one R4 and R5 named")


# ── 2. the arithmetic ────────────────────────────────────────────────────────

func _the_arithmetic() -> void:
	print("\n-- the order, the clock and the walk --")
	var R := ReelScript

	# THE TOTAL ORDER. Higher generation first, fabric id only on a tie.
	_check(R.beats(8, "aaaa", 7, "zzzz"), "a higher generation wins outright")
	_check(not R.beats(7, "zzzz", 8, "aaaa"), "...and a lower one loses to it")
	_check(R.beats(8, "bbbb", 8, "aaaa"), "on a TIE the higher fabric id wins")
	_check(not R.beats(8, "aaaa", 8, "bbbb"), "...and the lower one yields")
	_check(not R.beats(8, "aaaa", 8, "aaaa"),
		"a command does not beat ITSELF - a relayed copy is not a new decision")
	# The order is TOTAL: for any two distinct (gen, src), exactly one beats.
	var pairs := [[1, "a"], [1, "b"], [2, "a"], [2, "b"], [9, "m"]]
	var total := true
	for x in pairs:
		for y in pairs:
			if x == y:
				continue
			var one: bool = R.beats(x[0], x[1], y[0], y[1])
			var other: bool = R.beats(y[0], y[1], x[0], x[1])
			if one == other:
				total = false
	_check(total, "the order is TOTAL - every room resolves every race the same way")

	# THE CLOCK CONVERSION, and its sign. A peer 200 ms AHEAD names an instant
	# whose local twin is 200 ms EARLIER.
	_check(R.local_ns(10_000 * MS, 200.0) == 9_800 * MS,
		"a peer 200 ms ahead of us has its instants pulled 200 ms back")
	_check(R.local_ns(10_000 * MS, -200.0) == 10_200 * MS, "...and a peer behind, forward")
	_check(R.local_ns(10_000 * MS, 0.0) == 10_000 * MS, "a shared clock changes nothing")
	# Sub-millisecond offsets are what the chirp actually measures.
	_check(R.local_ns(10_000 * MS, 0.4) == 10_000 * MS - 400_000,
		"a 0.4 ms offset survives - the chirp's precision is not rounded away")

	# THE WALK. A paused reel stands still; a playing one moves at wall speed.
	_check(R.position_at(5_000 * MS, 1_000 * MS, 84_000, false) == 84_000,
		"a paused song is exactly where it was left, however long ago")
	_check(R.position_at(5_000 * MS, 1_000 * MS, 84_000, true) == 88_000,
		"a playing song has walked forward by the wall time since its anchor")
	_check(R.position_at(0, 1_000 * MS, 0, true) == 0,
		"a clock read before the anchor is never a negative position")
	_check(R.position_at(5_000 * MS, 5_000 * MS, 0, true) == 0, "and zero is zero")

	_check(R.clock_text(0) == "0:00", "a person is told 0:00, not 0 ms")
	_check(R.clock_text(84_300) == "1:24", "84300 ms is 1:24")
	_check(R.clock_text(605_000) == "10:05", "and the seconds are zero-padded")
	_check(R.clock_text(-9) == "0:00", "junk is 0:00, not a negative clock")

	_check(R.LEAD_MS == 500, "a command is stamped half a second out")
	_check(R.TTL == 2, "and it leaves with a hop to spend")


# ── 3. the wire shapes ───────────────────────────────────────────────────────

func _the_shapes() -> void:
	print("\n-- every message parses, and junk is absence --")
	var R := ReelScript
	var c := R.cmd_of(R.make_cmd(3, "abc", 1234, true, 99))
	_check(int(c["gen"]) == 3 and String(c["track"]) == "abc"
		and int(c["pos"]) == 1234 and bool(c["playing"]) and int(c["t_exec"]) == 99,
		"a command round-trips whole")
	var s := R.state_of(R.make_state(3, "src", "abc", 7, false, 42))
	_check(int(s["gen"]) == 3 and String(s["gen_src"]) == "src"
		and int(s["pos"]) == 7 and not bool(s["playing"]) and int(s["t_at"]) == 42,
		"and so does a state answer, generation SOURCE included")
	_check(not R.ask_of(R.make_ask()).is_empty(), "an ask is an ask")

	for junk: Variant in [null, 7, "no", [], {}, {"session_cmd": 4},
			{"session_cmd": {"gen": 1}}, {"session_state": {"gen": 1}}]:
		_check(R.cmd_of(junk).is_empty() and R.state_of(junk).is_empty(),
			"junk reads as absence: %s" % [junk])
	_check(R.ask_of({"session_ask": "yes"}).is_empty(), "and a malformed ask is no ask")
	# Cross-talk: a state body is not a command body.
	_check(R.cmd_of(R.make_state(1, "s", "t", 0, true, 0)).is_empty(),
		"a state is not read as a command")


# ── 4. two phones pause together ─────────────────────────────────────────────

## The room's shared wall clock. Each phone's own clock is this plus its skew,
## which is exactly the thing ChirpSync measures and this feature must survive.
const WALL := 1_000_000 * MS
const SKEW_A := 0
const SKEW_B := 250 * MS
const TRACK := "beef0123456789abcdef"


## Two phones whose clocks disagree by 250 ms, each told how far ahead the other
## runs, both already playing the same track from the same wall instant.
func _pair(held := {}) -> Array:
	var a := Phone.new("aaaaaaaa", WALL + SKEW_A, {"bbbbbbbb": 250.0}, held)
	var b := Phone.new("bbbbbbbb", WALL + SKEW_B, {"aaaaaaaa": -250.0}, held)
	var w := Wire.new()
	w.add(a)
	w.add(b)
	a.reel.adopt_start(TRACK, a.clock["ns"])
	b.reel.adopt_start(TRACK, b.clock["ns"])
	return [a, b, w]


func _two_phones_pause_together() -> void:
	print("\n-- one thumb, two phones, one instant --")
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]

	# Ten seconds into the song, A's thumb comes down.
	var t := WALL + 10_000 * MS
	a.clock["ns"] = t + SKEW_A
	b.clock["ns"] = t + SKEW_B
	_check(a.reel.position_ms() == 10_000 and b.reel.position_ms() == 10_000,
		"both phones agree the song is ten seconds in, on clocks 250 ms apart")

	_check(a.reel.pause(), "the pause is accepted")
	_check(a.reel.playing(), "AND NOTHING HAS HAPPENED YET on the phone that pressed it")
	_check(a.reel.armed() and b.reel.armed(), "both phones are armed instead")
	_check(a.said.is_empty() and b.said.is_empty(),
		"and nothing is spoken yet - the sentence belongs to the flip")

	# One millisecond before the instant, on BOTH clocks.
	var flip := t + ReelScript.LEAD_MS * MS
	a.at(flip - MS, SKEW_A)
	b.at(flip - MS, SKEW_B)
	_check(a.reel.playing() and b.reel.playing(),
		"a millisecond early, the room is still playing - on both clocks")

	_check(a.at(flip, SKEW_A) == 1, "at the instant, the presser flips")
	_check(b.at(flip, SKEW_B) == 1, "...and so does the far phone, on its own clock")
	_check(not a.reel.playing() and not b.reel.playing(), "the room is paused")
	_check(a.reel.position_ms() == b.reel.position_ms(),
		"AT THE SAME SAMPLE - %d ms on both" % a.reel.position_ms())
	_check(a.reel.position_ms() == 10_500,
		"which is ten and a half seconds: the pause landed where it was aimed")
	_check(a.jumps.size() == 1 and b.jumps.size() == 1, "each deck was told once")
	_check(a.jumps[0][1] == 10_500 and not bool(a.jumps[0][2]),
		"and told to sit at 10500 ms, not sounding")
	_check(String(a.jumps[0][0]) == TRACK, "on the track the room was already on")
	_check(a.said.size() == 1 and b.said.size() == 1,
		"ONE sentence each, at the flip")
	_check(a.said[0].find("pauses together") != -1
		and a.said[0].find("0:10") != -1,
		"and it says the room paused together, at a time a person reads: %s" % a.said[0])
	_check(a.said[0] == b.said[0], "both phones say the SAME sentence")
	_check(a.reel.generation() == 1 and b.reel.generation() == 1,
		"the room is on generation 1")
	_check(b.reel.generation_src() == "aaaaaaaa", "and it knows whose thumb it was")

	# A paused reel does not walk.
	a.at(flip + 30_000 * MS, SKEW_A)
	_check(a.reel.position_ms() == 10_500,
		"thirty seconds later a paused room is still at 10500 ms")


# ── 5. resume and seek ───────────────────────────────────────────────────────

func _resume_and_seek() -> void:
	print("\n-- the position survives, and a scrub keeps its mind --")
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]
	var t := WALL + 10_000 * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	a.reel.pause()
	var flip := t + ReelScript.LEAD_MS * MS
	a.at(flip, SKEW_A)
	b.at(flip, SKEW_B)

	# A minute of nothing, then B resumes.
	var t2 := flip + 60_000 * MS
	a.at(t2, SKEW_A)
	b.at(t2, SKEW_B)
	_check(b.reel.resume(), "the far phone may resume - nobody is in charge")
	var flip2 := t2 + ReelScript.LEAD_MS * MS
	a.at(flip2, SKEW_A)
	b.at(flip2, SKEW_B)
	_check(a.reel.playing() and b.reel.playing(), "the room plays again")
	_check(a.reel.position_ms() == 10_500,
		"FROM WHERE IT STOPPED - a minute of pause cost the song nothing")
	_check(a.reel.generation() == 2 and a.reel.generation_src() == "bbbbbbbb",
		"generation 2, and it was the other phone's thumb")
	_check(a.said[1].find("plays again") != -1 and a.said[1].find("0:10") != -1,
		"and the sentence names where it resumed: %s" % a.said[1])

	# ...and it walks again.
	a.at(flip2 + 5_000 * MS, SKEW_A)
	b.at(flip2 + 5_000 * MS, SKEW_B)
	_check(a.reel.position_ms() == 15_500 and b.reel.position_ms() == 15_500,
		"five seconds later both phones are five seconds further in")

	# A SEEK while playing keeps playing.
	_check(a.reel.seek(200_000), "a seek is accepted")
	var flip3 := flip2 + 5_000 * MS + ReelScript.LEAD_MS * MS
	a.at(flip3, SKEW_A)
	b.at(flip3, SKEW_B)
	_check(a.reel.playing() and b.reel.playing(), "a seek made while playing keeps playing")
	_check(a.reel.position_ms() == 200_000 and b.reel.position_ms() == 200_000,
		"and both phones land on 200000 ms together")
	_check(a.said[2].find("jumps to") != -1 and a.said[2].find("3:20") != -1,
		"the sentence is a jump, not a pause: %s" % a.said[2])
	a.at(flip3 + 1_000 * MS, SKEW_A)
	_check(a.reel.position_ms() == 201_000, "and it keeps walking from there")

	# A SEEK while paused stays paused.
	a.reel.pause()
	var flip4 := flip3 + 1_000 * MS + ReelScript.LEAD_MS * MS
	a.at(flip4, SKEW_A)
	b.at(flip4, SKEW_B)
	_check(not a.reel.playing(), "paused again")
	a.reel.seek(0)
	var flip5 := flip4 + ReelScript.LEAD_MS * MS
	a.at(flip5, SKEW_A)
	b.at(flip5, SKEW_B)
	_check(not a.reel.playing() and not b.reel.playing(),
		"a scrub on a PAUSED room leaves it paused - that is what a scrub bar does")
	_check(a.reel.position_ms() == 0 and b.reel.position_ms() == 0,
		"...at the top of the track")

	# The buttons that do nothing say so.
	_check(not a.reel.pause(), "a PAUSED room refuses another pause, out loud")
	_check(a.said[a.said.size() - 1].find("already paused") != -1,
		"in words: %s" % a.said[a.said.size() - 1])
	_check(a.reel.resume(), "...and accepts a resume")


# ── 6. the race ──────────────────────────────────────────────────────────────

func _the_race() -> void:
	print("\n-- two thumbs, one second --")
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]
	var t := WALL + 10_000 * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)

	# BOTH PRESS while neither datagram has crossed the room - the exact crossing
	# a room of six phones produces, and the only case a counter cannot settle.
	var w: Wire = pair[2]
	w.hold = true
	a.reel.pause()
	b.reel.seek(90_000)
	_check(a.reel.generation_src() == "aaaaaaaa" and b.reel.generation_src() == "bbbbbbbb",
		"in flight, each phone believes its own generation 1")
	w.release()
	_check(a.reel.generation() == 1 and b.reel.generation() == 1,
		"both phones minted generation 1 - a counter alone cannot decide this")
	_check(a.reel.generation_src() == "bbbbbbbb" and b.reel.generation_src() == "bbbbbbbb",
		"the (gen, src) order picks the higher fabric id, identically on both")

	var flip := t + ReelScript.LEAD_MS * MS
	a.at(flip, SKEW_A)
	b.at(flip, SKEW_B)
	_check(a.reel.position_ms() == b.reel.position_ms(),
		"THE ROOM IS NOT SPLIT: both phones are at %d ms" % a.reel.position_ms())
	_check(a.reel.playing() and b.reel.playing(),
		"and both obey the WINNER's command (a seek), not the loser's pause")
	_check(a.jumps.size() == 1 and b.jumps.size() == 1,
		"each deck was moved exactly ONCE - the loser never reached a speaker")
	_check(a.said.size() == 1 and b.said.size() == 1,
		"and the mouth spoke once, for the command that actually happened")

	# THE LOSING HALF IS NOTED, NOT SPOKEN. It is not a fault; two people pressed.
	var noted_loss := false
	for l in b.notes:
		if l.find("does not beat") != -1:
			noted_loss = true
	_check(noted_loss, "the losing command is a LOG line - nobody did anything wrong")
	_check(int(b.reel.state()["lost_races"]) == 1, "and it is counted, so it is visible")

	# The room keeps counting from the winner, so the next press is unambiguous.
	a.reel.pause()
	_check(a.reel.generation() == 2, "the next thumb mints generation 2")
	var flip2 := flip + ReelScript.LEAD_MS * MS
	a.at(flip2, SKEW_A)
	b.at(flip2, SKEW_B)
	_check(not a.reel.playing() and not b.reel.playing(), "and the room obeys it")


# ── 7. the late joiner ───────────────────────────────────────────────────────

const SKEW_C := -1337 * MS


func _the_late_joiner() -> void:
	print("\n-- somebody walks in during the second chorus --")
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]
	var w: Wire = pair[2]

	# 84.3 seconds in. A third phone arrives, its clock 1.337 SECONDS off.
	var t := WALL + 84_300 * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	var c := Phone.new("cccccccc", t + SKEW_C,
		{"aaaaaaaa": float(SKEW_A - SKEW_C) / 1e6, "bbbbbbbb": float(SKEW_B - SKEW_C) / 1e6},
		{})
	w.add(c)
	_check(not c.reel.has_state(), "a phone that just walked in knows nothing")

	c.reel.ask()
	_check(c.reel.has_state(), "the ask was answered")
	_check(c.reel.position_ms() == 84_300,
		"AND IT LANDED ON THE MILLISECOND: %d ms, on a clock 1.337 s out"
			% c.reel.position_ms())
	_check(c.reel.playing(), "playing, because the room is")
	_check(String(c.reel.track_hash()) == TRACK, "on the room's track")
	_check(c.jumps.size() == 1, "its deck was told exactly once")
	_check(int(c.jumps[0][1]) == 84_300 and bool(c.jumps[0][2]),
		"to start sounding at 84300 ms")
	_check(c.said.size() == 1 and c.said[0].find("joining the song 84 seconds in") != -1,
		"ONE sentence, and it is the one a person wanted: %s" % c.said[0])
	_check(c.missing.is_empty(), "it holds the track, so nothing is claimed missing")

	# BOTH holders answered. The second answer loses the same comparison a losing
	# command does, and is dropped in silence - which is why redundancy is free.
	_check(int(a.reel.state()["answered"]) == 1 and int(b.reel.state()["answered"]) == 1,
		"both phones in the room answered the ask - the ask does not need a leader")
	_check(int(c.reel.state()["joins"]) == 1,
		"...and the joiner joined ONCE, ignoring the duplicate")

	# It keeps walking with the room, and it obeys the next command with everybody.
	c.at(t + 3_000 * MS, SKEW_C)
	a.at(t + 3_000 * MS, SKEW_A)
	b.at(t + 3_000 * MS, SKEW_B)
	_check(c.reel.position_ms() == 87_300, "three seconds later it is three seconds on")
	a.reel.pause()
	var flip := t + 3_000 * MS + ReelScript.LEAD_MS * MS
	a.at(flip, SKEW_A)
	b.at(flip, SKEW_B)
	c.at(flip, SKEW_C)
	_check(not c.reel.playing() and c.reel.position_ms() == a.reel.position_ms(),
		"and the newcomer pauses with the room, at the same sample")

	# A JOINER THAT LACKS THE SONG. It still adopts the state - the position is
	# true either way - and says so once instead of pretending.
	var pair2 := _pair()
	var a2: Phone = pair2[0]
	var w2: Wire = pair2[2]
	var t2 := WALL + 12_000 * MS
	a2.at(t2, SKEW_A)
	pair2[1].at(t2, SKEW_B)
	var d := Phone.new("dddddddd", t2, {}, {TRACK: false})
	w2.add(d)
	d.reel.ask()
	_check(d.reel.has_state() and d.reel.position_ms() == 12_000,
		"a phone with no copy of the song still learns where the room is")
	_check(d.missing.size() == 1 and d.missing[0] == TRACK,
		"and it names the hash it is missing, so a TrackPool pull can start")
	_check(d.said.size() == 1 and d.said[0].find("do not have it yet") != -1,
		"the ONE sentence is honest about it: %s" % d.said[0])

	# A ROOM THAT IS PAUSED reads differently to a person than a room mid-song.
	var pair3 := _pair()
	var a3: Phone = pair3[0]
	var t3 := WALL + 5_000 * MS
	a3.at(t3, SKEW_A)
	pair3[1].at(t3, SKEW_B)
	a3.reel.pause()
	var f3 := t3 + ReelScript.LEAD_MS * MS
	a3.at(f3, SKEW_A)
	pair3[1].at(f3, SKEW_B)
	var e := Phone.new("eeeeeeee", f3, {}, {})
	pair3[2].add(e)
	e.reel.ask()
	_check(not e.reel.playing() and e.reel.position_ms() == 5_500,
		"a phone joining a PAUSED room does not start playing")
	_check(e.said.size() == 1 and e.said[0].find("paused at 0:05") != -1,
		"and is told so in a sentence of its own: %s" % e.said[0])

	# Nobody answers an empty room.
	var lone := Phone.new("ffffffff", WALL, {}, {})
	var lone2 := Phone.new("gggggggg", WALL, {}, {})
	var w3 := Wire.new()
	w3.add(lone)
	w3.add(lone2)
	lone.reel.ask()
	_check(not lone.reel.has_state(),
		"a phone with no record answers nothing - silence is the honest answer")
	_check(lone2.said.is_empty(), "and says nothing while doing it")


# ── 8. the refusals ──────────────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- what is refused, and how loudly --")
	var R := ReelScript
	var pair := _pair()
	var a: Phone = pair[0]
	var t := WALL + 1_000 * MS
	a.at(t, SKEW_A)
	var notes_before := a.notes.size()

	# A COMMAND FROM A CLOCK WE DO NOT SHARE. The field fault ChirpSync's slack was
	# written for, wearing a transport bar's hat.
	a.reel.on_event("zzzzzzzz", R.KIND_CMD,
		R.make_cmd(99, TRACK, 0, false, a.clock["ns"] + 3600 * 1000 * MS))
	_check(a.reel.generation() == 0 and not a.reel.armed(),
		"a command claiming to flip an hour from now is REFUSED, not armed")
	# ...and a stale one, from a room this phone was not in.
	a.reel.on_event("zzzzzzzz", R.KIND_CMD,
		R.make_cmd(99, TRACK, 0, false, a.clock["ns"] - 3600 * 1000 * MS))
	_check(a.reel.generation() == 0, "and one an hour stale is refused too")
	_check(a.said.is_empty(), "NOTHING IS SPOKEN for either - these are log lines")
	_check(a.notes.size() == notes_before + 2, "both are noted")

	# A STATE ANSWER stamped from the same broken clock.
	var fresh := Phone.new("hhhhhhhh", WALL, {}, {})
	fresh.reel.on_event("zzzzzzzz", R.KIND_STATE,
		R.make_state(9, "zzzzzzzz", TRACK, 0, true, WALL + 3600 * 1000 * MS))
	_check(not fresh.reel.has_state(),
		"an answer stamped an hour away is not a place to join")
	_check(fresh.said.is_empty(), "and still nothing spoken")

	# OUR OWN EVENTS, COME BACK THROUGH A RELAY. A phone that obeyed its own
	# echo would flip twice, and answer its own ask forever.
	var solo := Phone.new("iiiiiiii", WALL, {}, {})
	solo.reel.adopt_start(TRACK, WALL)
	solo.reel.on_event("iiiiiiii", R.KIND_CMD, R.make_cmd(5, TRACK, 0, false, WALL))
	_check(solo.reel.generation() == 0, "a phone ignores its own command coming back")
	solo.reel.on_event("iiiiiiii", R.KIND_ASK, R.make_ask())
	_check(int(solo.reel.state()["answered"]) == 0, "and never answers its own ask")
	solo.reel.on_event("iiiiiiii", R.KIND_STATE,
		R.make_state(5, "iiiiiiii", TRACK, 500, true, WALL))
	_check(int(solo.reel.state()["joins"]) == 0, "nor joins its own room")

	# BUTTONS THAT CANNOT DO ANYTHING SAY SO OUT LOUD - a silent no-op is a button
	# a person presses again, harder.
	var empty := Phone.new("jjjjjjjj", WALL, {}, {})
	_check(not empty.reel.pause(), "there is nothing to pause")
	_check(not empty.reel.resume(), "nothing to resume")
	_check(not empty.reel.seek(1000), "and nothing to seek")
	_check(empty.said.size() == 3, "and all three REFUSALS are spoken, not swallowed")
	_check(empty.said[0].find("no song") != -1, "in plain words: %s" % empty.said[0])
	solo.reel.on_event("kkkkkkkk", "something_else", {})
	_check(solo.reel.generation() == 0, "an event of another kind is not our business")

	var st: Dictionary = a.reel.state()
	_check(st.has("position_ms") and st.has("gen") and st.has("armed"),
		"the panel can read the whole record in one call")
	_check(String(st["at"]) == ReelScript.clock_text(int(st["position_ms"])),
		"including a time a person can read")


# ── 9. one sentence per operation ────────────────────────────────────────────

func _the_mouth() -> void:
	print("\n-- the mouth, counted --")
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]
	var t := WALL
	var ops := 0
	# Ten flips, alternating phones, and the mouth must speak exactly ten times on
	# each - not twenty (once at the press and once at the flip), not five.
	for i in 10:
		t += 2_000 * MS
		a.at(t, SKEW_A)
		b.at(t, SKEW_B)
		var who: Phone = a if i % 2 == 0 else b
		if i % 3 == 0:
			who.reel.seek(i * 1000)
		elif who.reel.playing():
			who.reel.pause()
		else:
			who.reel.resume()
		ops += 1
		t += ReelScript.LEAD_MS * MS
		a.at(t, SKEW_A)
		b.at(t, SKEW_B)
	_check(a.said.size() == ops, "%d operations, %d sentences on the near phone"
		% [ops, a.said.size()])
	_check(b.said.size() == ops, "and %d on the far one" % b.said.size())
	_check(a.said == b.said, "THE SAME SENTENCES, IN THE SAME ORDER, on both phones")
	_check(a.jumps.size() == ops, "and one deck move per operation, never two")
	_check(a.reel.position_ms() == b.reel.position_ms(),
		"after ten flips the two clocks are still on the same sample")
	_check(int(a.reel.state()["commands"]) == ops, "the count is on the panel too")


# ── 9b. THE LANE'S NAME BELONGS TO WHOEVER PRINTS IT ────────────────────────
## The field logs of round 3 carried lines reading `session: session: ...`. The
## cause was this module baking its own lane prefix into strings that main.gd
## then prints through `print("session: ", line)` — the identical defect
## `cam_session.gd` had as `cam: cam:`, fixed in 60bc708 and deliberately left
## here on that hot fix. This is the guard on the other half.
##
## The rule is one sentence: A MODULE RETURNS A BARE LINE AND THE SEAM NAMES THE
## LANE. It is not merely cosmetic — a caller that routed one of these lines to
## a transcript, a peer or a spoken sentence would have to strip a word out of
## it first, and every one of those callers would have to know to.
func _the_lane_prefix() -> void:
	print("\n-- one prefix, and the module is not the one who adds it --")

	# THE SOURCE, first: no return in this file may carry the lane's name.
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/session_reel.gd")
	for line: String in src.split("\n"):
		var t := line.strip_edges()
		if t.begins_with("return ") and t.find("session:") != -1:
			_check(false, "a return bakes in the lane: %s" % t)
	_check(src.find('return "session:') == -1,
		"NO RETURN IN session_reel.gd BAKES IN `session:`")

	# ...and the seam still adds it, exactly once, on the road these lines take.
	var main := FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
	_check(main.find('print("session: ", sline)') != -1,
		"main.gd is the one that names the lane, on the on_event road")

	# THE BEHAVIOUR, which is what actually broke in the field. Drive a real
	# command and a real join and read what `on_event` hands back.
	var pair := _pair()
	var a: Phone = pair[0]
	var b: Phone = pair[1]
	var t := WALL + 10_000 * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)

	# A COMMAND, taken straight off the wire rather than through the Wire helper,
	# so the RETURN VALUE is visible.
	var gen := int(a.reel.generation()) + 1
	var cmd := ReelScript.make_cmd(gen, TRACK, 12_345, false,
		a.clock["ns"] + ReelScript.LEAD_MS * MS)
	var cline := String(b.reel.on_event("aaaaaaaa", ReelScript.KIND_CMD, cmd))
	_check(cline != "", "an adopted command reports back")
	_check(not cline.begins_with("session:"),
		"...and it does NOT open with the lane its printer will add")
	_check(cline.find("session:") == -1,
		"...nor carry it anywhere else in the line")
	_check(cline.begins_with("commanded by "),
		"it names the DOER, the shape `cam_session` returns: %s" % cline)

	# THE JOIN, the other line that carried the double prefix.
	var c := Phone.new("cccccccc", t + SKEW_C,
		{"aaaaaaaa": float(SKEW_A - SKEW_C) / 1e6}, {})
	var st := ReelScript.make_state(gen, "aaaaaaaa", TRACK, 5_000, true,
		a.clock["ns"])
	var sline := String(c.reel.on_event("aaaaaaaa", ReelScript.KIND_STATE, st))
	_check(sline != "", "a join reports back too")
	_check(not sline.begins_with("session:") and sline.find("session:") == -1,
		"...and it is bare as well: %s" % sline)
	_check(sline.begins_with("joined at "),
		"the join says what it did and lets the seam say where")

	# AND WHAT THE MOUTH SAYS IS BARE TOO — the spoken road is prefixed by
	# main.gd on the way to `print`, and a sentence a person HEARS must never
	# have a lane name in it at all.
	for l: String in c.said:
		_check(l.find("session:") == -1,
			"a spoken sentence carries no lane name: %s" % l)

	# THE TWIN, asserted so the two files cannot drift apart again: the pattern
	# this fix restores is the one cam_session.gd already keeps.
	var cam := FileAccess.get_file_as_string("res://scripts/logic/mesh/cam_session.gd")
	_check(cam.find('return "cam:') == -1,
		"and cam_session.gd still bakes in no `cam:` either - one rule, both lanes")


# ── 10. the privacy law ──────────────────────────────────────────────────────

func _the_privacy_law() -> void:
	print("\n-- what a relay is allowed to carry --")
	var R := ReelScript
	for k: String in [R.KIND_CMD, R.KIND_ASK, R.KIND_STATE]:
		_check(not Envelope.PRIVATE_BODY_KEYS.has(k),
			"`%s` is NOT private - it is a decision about a song, not a body" % k)
	# The relay is not a tolerated cost here, it is why the far phone works: a
	# command still names an instant LEAD_MS out after a hop, unlike a live frame.
	var env := Envelope.make("e:1", "aaaaaaaa", R.KIND_CMD,
		R.make_cmd(1, TRACK, 0, false, WALL), R.TTL, Envelope.PROV_SELF)
	var relayed := Envelope.relayed(env)
	_check((relayed["body"] as Dictionary).has(R.KIND_CMD),
		"a relay CARRIES a command a hop further, whole")
	_check(int((relayed["body"][R.KIND_CMD] as Dictionary)["t_exec"]) == WALL,
		"...with its instant intact, which is the whole reason it survives the hop")
	_check(Envelope.ttl_of(relayed) == R.TTL - 1, "and it spends one hop doing it")
	_check(Envelope.PRIVATE_BODY_KEYS.has("live_frame"),
		"a live FRAME still is private - it expires in flight and a command does not")
	var st := Envelope.relayed(Envelope.make("e:2", "aaaaaaaa", R.KIND_STATE,
		R.make_state(1, "a", TRACK, 0, true, WALL), R.TTL, Envelope.PROV_SELF))
	_check((st["body"] as Dictionary).has(R.KIND_STATE),
		"and a state answer reaches the joiner two hops from the phone that heard it")


# ── 11. the purity law ───────────────────────────────────────────────────────

func _the_purity_law() -> void:
	print("\n-- no disk, no OS, no speaker in the protocol --")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/session_reel.gd")
	for forbidden in ["FileAccess", "DirAccess", "ConfigFile", "user://",
			"ResourceLoader", "AudioStreamPlayer", "AudioStreamGenerator",
			"AudioServer", "OS.", "Time.get_"]:
		_check(src.find(forbidden) == -1,
			"the session reel reaches for no `%s`" % forbidden)
	_check(src.find("_now_ns") != -1 and src.find("offset_ms_for") != -1
		and src.find("have_track") != -1,
		"all three of its oracles are INJECTED, the way live_stream.gd's are")
	var deck := FileAccess.get_file_as_string("res://scripts/integration/rave_deck.gd")
	_check(deck.find("stream_paused") != -1,
		"and the one pause that touches a speaker lives alone in the deck")
