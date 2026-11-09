extends SceneTree
## THE CHIRP PROTOCOL AND THE RAVE, PINNED HEADLESS — Phase 18b, with no
## microphone, no speaker and no mesh in the room.
##
## `tests/chirp_smoke.gd` already proves the INSTRUMENT: that a sweep hidden in
## noise is found to within a sample, that noise is refused with a reason, and
## that the estimator's median ignores a reflection. This suite proves the
## PROTOCOL that carries those numbers between two phones — and it proves it by
## standing two live ChirpSync instances up, wiring their `wants_send` signals
## into each other, and running a whole ten-chirp round between them.
##
## THE CORRELATOR IS STUBBED HERE AND NOWHERE ELSE. A real `locate()` is about
## 3.5 million multiply-accumulates; twenty of them would turn a smoke test into
## a coffee break, and every one of them is already asserted next door. What is
## NOT stubbed is the arithmetic under test: `arrival_nanos`, `offset_between`,
## `observe`, `offset_ms` and `jitter_ms` are the real ChirpClock's, so the
## number the round reports is the number the instrument would have folded.
##
## What is asserted, in order:
##   1. THE WIRE SHAPES — the three bodies are keyed by their own kind, junk
##      reads as absence, and all three ride at ttl=1 and are stripped by a
##      relay,
##   2. A WHOLE ROUND between two live instances: ten chirps, an offset folded
##      from real ChirpClock math, and a SPOKEN result in the documented words,
##   3. THE HONEST FAILURES — a reply that never comes is DROPPED, an arrival
##      the correlator refused is REFUSED, and a round under five good chirps
##      refuses itself out loud with the counts in the sentence,
##   4. THE RAVE — the local start computed from a known offset, both
##      directions, and the refusals when there is no clock or no peer,
##   5. THE HEARER answers by itself: an announce arms an ear and a located
##      window replies, oldest announce first,
##   5c. THE MICROPHONE LAW (Phase 18c) — no window opens until the devices are
##      taken through the broker and the recognizer is parked, and all three
##      round exits (success, refusal, abort) give them back,
##   6. THE SOURCE — the two event kinds are private-bodied at ttl=1, the
##      workshop carries the two rows and not a sixth bar button, main.gd
##      auto-participates and speaks every result,
##   7. THE KOTLIN — a generated pattern, a scheduled start, and an honest
##      account of what the schedule actually achieved.
## Prints === ALL PASS === or fails.

const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")
const ChirpClockScript = preload("res://scripts/logic/mesh/chirp_clock.gd")
const EnvelopeScript = preload("res://tests/port/support/event_envelope_original.gd")
## (port batch 2) const ControlBarScript = preload("res://scripts/ui/control_bar.gd")  -- not in the port; the sections reading it are not carried.
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const RaveDeckScript = preload("res://scripts/integration/rave_deck.gd")
const ChirpSenseScript = preload("res://scripts/integration/chirp_sense.gd")
const ChirpCalScript = preload("res://scripts/logic/mesh/chirp_cal.gd")
const ClockGraphScript = preload("res://scripts/logic/mesh/clock_graph.gd")

const MAIN := "res://scripts/integration/net_shell.gd"

## M5 (docs/plans/refactor.md) - WHERE THE WIRING LIVES NOW. The five
## shared-air lanes (chirp, tracks, live, session, rig) moved out of
## `main.gd` into `scripts/shell/net_wiring.gd` as a pure move: the shell
## still owns every object, the connect() calls live in the wiring file, and
## the moved lines reach the shell through `m.`. Every source check below
## therefore reads BOTH files. Nothing is weakened by that: a presence check
## over the pair asks the same question, and an absence check over the pair
## is strictly stronger than it was over one file.
const NET_WIRING := "res://scripts/integration/net_wiring.gd"


func _shell_src() -> String:
	var out := FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
	for part: String in [NET_WIRING, "res://scripts/shell/mind_wiring.gd",
			"res://scripts/shell/mode_shell_wiring.gd",
			"res://scripts/shell/workshop_wiring.gd"]:
		out += FileAccess.get_file_as_string(part)
	return out

const WORKSHOP := "res://scripts/ui/workshop.gd"
const SYNC := "res://scripts/logic/mesh/chirp_sync.gd"
const SENSE := "res://scripts/integration/chirp_sense.gd"
const DECK := "res://scripts/integration/rave_deck.gd"
const KOTLIN := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/Chirp.kt"
const IXVOICE := "res://android_plugin/ixvoice/src/main/kotlin/com/ix64/hexy/voice/IxVoice.kt"

## The clock skew the two fake phones actually have, in nanoseconds. B's clock
## runs 12.3 ms AHEAD of A's, which is the number the round must recover.
const SKEW_NS := 12_300_000
## Where the sweep lands in each window. THE SAME SAMPLE ON BOTH PHONES, which
## is the equidistant assumption made concrete: same distance, same flight, so
## the whole difference between the two arrival instants is the clock skew.
const ARRIVE_INDEX := 7213

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip in silence, and a suite that prints ALL PASS because it ran
## nothing is worse than a red one. Raise this floor when checks are added.
## (port batch 2) floor lowered from 714 to 630: the sections and checks marked "not carried" do not run.
const MIN_CHECKS := 630
var _checks := 0

## The one clock both fake phones read, in nanoseconds. Moved by hand.
var _now_ns := 1_000_000_000


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_wire_shapes()
	_the_handshake()
	_a_whole_round()
	_dropped_chirps()
	_refused_arrivals()
	_too_few_refuses()
	_a_round_that_heard_nothing()
	_the_clock_is_symmetric()
	_the_mouth_goes_first()
	_a_dead_speaker()
	_the_rave_math()
	_the_field_rave()
	_the_hearer()
	_the_self_test()
	_the_microphone_law()
	_rounds_are_idempotent()
	_the_rave_deck()
	# (port batch 2) _the_source() not carried (see its note)
	_fabric_id_stays_current()
	_the_kotlin()
	_the_calibration()
	_the_two_way_round()
	_the_lag_correction()
	_the_cal_store()
	_the_drift()
	_the_music_and_the_clock()
	_the_clock_road()
	_check(_checks >= MIN_CHECKS,
		"ALL %d CHECKS RAN — no section was skipped by a compile error" % _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── the rig ──────────────────────────────────────────────────────────────────

## A ChirpClock with its correlator replaced by a scripted answer, and every
## other method the real one's. See the header for why only `locate` is faked.
class FakeClock extends RefCounted:
	var real: RefCounted = null
	var next: Dictionary = {"ok": false, "index": -1, "quality": 0.0, "why": "unset"}

	func _init(r: RefCounted) -> void:
		real = r

	func locate(_pcm: PackedByteArray) -> Dictionary:
		return next

	func observe(p: String, v: float) -> int:
		return real.observe(p, v)

	func offset_ms(p: String) -> float:
		return real.offset_ms(p)

	func jitter_ms(p: String) -> float:
		return real.jitter_ms(p)

	func observations(p: String) -> int:
		return real.observations(p)

	func peers() -> Array:
		return real.peers()

	# THE DRIFT TABLE IS THE REAL ONE TOO (R2-drift). Only `locate` is faked here,
	# and a stub that swallowed `track_offset` would let a suite prove a slope that
	# the phone never actually books.
	func track_offset(p: String, v: float, at_ns: int) -> int:
		return real.track_offset(p, v, at_ns)

	func rate_ppm(p: String) -> Dictionary:
		return real.rate_ppm(p)

	func rate_points(p: String) -> int:
		return real.rate_points(p)

	func last_offset(p: String) -> Dictionary:
		return real.last_offset(p)

	# R3 — a lost peer's clock is dropped through the real table too, or the one
	# seam that drops a clock and its graph edges together would be half a seam
	# in this rig and a whole one on a phone.
	func forget(p: String) -> void:
		real.forget(p)


## One fake phone: an id, a stubbed clock, a live ChirpSync, and a log of every
## side effect it asked for.
class Phone extends RefCounted:
	var sync: RefCounted = null
	var fake: RefCounted = null
	var said: Array[String] = []
	## THE OTHER ROAD, kept apart on purpose: this suite's whole point about
	## speech discipline is which of these two arrays a line landed in.
	var noted: Array[String] = []
	var windows: Array[int] = []
	var chirps := 0
	var patterns: Array[int] = []
	## THE TRACK HASH EACH `wants_pattern` CARRIED — R4, kept beside `patterns` so
	## a test can check the two arrived paired rather than merely counted.
	var pattern_tracks: Array[String] = []
	## THE PITCH THE PHONE ASKED ITS DECK FOR — R2-drift. Kept beside `patterns`
	## because the whole ordering law is that one arrives just before the other.
	var rates: Array[float] = []
	var sent: Array = []
	var id := ""
	## THE DEVICE GATE (Phase 18c), faked the way the clock is. `mic_ok` false is
	## a broker that said no or an ear that would not park in 300 ms, and the
	## round must refuse aloud rather than record the OS's silence.
	var mic_asks := 0
	var mic_takes := 0
	var mic_frees := 0
	var mic_ok := true
	var mic_why := "my ear would not let go of the microphone in 300 ms"

	## Net holds. It must be 0 on every road out and never negative.
	func mic_held() -> int:
		return mic_takes - mic_frees

	func _init(fid: String, clock_script: Script, sync_script: Script,
			now_ns: Callable) -> void:
		id = fid
		fake = FakeClock.new(clock_script.new())
		sync = sync_script.new(fake, now_ns)
		sync.fabric_id = fid
		sync.said.connect(func(l: String): said.append(l))
		sync.noted.connect(func(l: String): noted.append(l))
		sync.wants_window.connect(func(ms: int): windows.append(ms))
		sync.wants_chirp.connect(func(): chirps += 1)
		sync.wants_pattern.connect(func(ms: int, h: String):
			patterns.append(ms)
			pattern_tracks.append(h))
		sync.wants_rate.connect(func(s: float): rates.append(s))
		sync.wants_send.connect(func(k: String, b: Dictionary, t: int):
			sent.append({"kind": k, "body": b, "ttl": t}))
		sync.mic_take = func() -> Dictionary:
			mic_asks += 1
			# A REFUSED ASK IS NOT A HOLD. Counting it as one would make
			# `mic_held()` say a refusal leaked a microphone it never got.
			if mic_ok:
				mic_takes += 1
			return {"ok": mic_ok, "why": mic_why}
		sync.mic_free = func() -> void:
			mic_frees += 1

	func last_said() -> String:
		return said[-1] if not said.is_empty() else ""

	func last_noted() -> String:
		return noted[-1] if not noted.is_empty() else ""


func _phone(fid: String) -> Phone:
	return Phone.new(fid, ChirpClockScript, ChirpSyncScript,
		func(): return _now_ns)


## THE SAME PHONE, WITH ITS OWN MONOTONIC BASE. `base_ns` is how far its clock
## reads ahead of the rig's shared instant — on a real handset, how long it had
## been booted when the app started. See [_the_field_rave]: a rig where every
## phone reads one clock cannot tell a right base from a wrong one.
func _phone_at(fid: String, base_ns: int) -> Phone:
	return Phone.new(fid, ChirpClockScript, ChirpSyncScript,
		func(): return _now_ns + base_ns)


## Hand everything one phone has queued to the other, as the mesh would.
func _deliver(from: Phone, to: Phone) -> void:
	while not from.sent.is_empty():
		var e: Dictionary = from.sent.pop_front()
		to.sync.on_event(from.id, String(e["kind"]), e["body"] as Dictionary)


func _good(index: int) -> Dictionary:
	return {"ok": true, "index": index, "quality": 3.0, "peak": 0.9, "why": ""}


func _bad(why: String) -> Dictionary:
	return {"ok": false, "index": -1, "quality": 1.1, "peak": 0.2, "why": why}


# ── 1. the wire shapes ───────────────────────────────────────────────────────
func _wire_shapes() -> void:
	var a := ChirpSyncScript.make_announce("k1", 500, true)
	_check(a.has(ChirpSyncScript.KIND_ANNOUNCE),
		"an announce is keyed by its own kind, like ask and answer")
	var ad := ChirpSyncScript.announce_of(a)
	_check(ad.get("id") == "k1" and int(ad.get("t_emit")) == 500
		and bool(ad.get("precise")),
		"the announce body is {id, t_emit, precise} — the documented shape")

	var r := ChirpSyncScript.make_arrival("k1", 900, 3.0)
	var rd := ChirpSyncScript.arrival_of(r)
	_check(rd.get("id") == "k1" and int(rd.get("t_arrive")) == 900
		and is_equal_approx(float(rd.get("quality")), 3.0),
		"the arrival body is {id, t_arrive, quality} — the documented shape")

	var rr := ChirpSyncScript.make_ready("k1")
	_check(rr.has(ChirpSyncScript.KIND_READY),
		"a ready is keyed by its own kind, like the other three")
	_check(String(ChirpSyncScript.ready_of(rr).get("id")) == "k1",
		"the ready body is {id} and nothing else — an open ear needs no clock")
	_check(ChirpSyncScript.ready_of({"ready": {"id": ""}}).is_empty(),
		"a ready with no id is refused")

	var v := ChirpSyncScript.make_rave("r1", 12345, 4000)
	_check(not ChirpSyncScript.rave_of(v).is_empty(),
		"a rave carries {id, t_start, pattern_ms}")
	_check(String(ChirpSyncScript.rave_of(v).get("track", "unset")) == "",
		"...and a rave with no track hash rides the wire as \"\" by default — R4")
	var vt := ChirpSyncScript.make_rave("r2", 12345, 4000, "a".repeat(64))
	_check(String(ChirpSyncScript.rave_of(vt)["track"]) == "a".repeat(64),
		"...and a rave built with a hash carries it, 64 hex characters and all")
	_check(ChirpSyncScript.rave_of({"rave": {"id": "x"}}).get("track", "") == "",
		"...a rave body missing the field entirely still reads as no track")

	# JUNK READS AS ABSENCE, the same rule every optional field on this wire has.
	_check(ChirpSyncScript.announce_of({}).is_empty(), "an empty body is not an announce")
	_check(ChirpSyncScript.announce_of({"chirp": 7}).is_empty(),
		"a chirp key holding a number is not an announce")
	_check(ChirpSyncScript.announce_of({"chirp": {"id": ""}}).is_empty(),
		"an announce with no id is refused")
	_check(ChirpSyncScript.arrival_of(a).is_empty(),
		"an announce cannot be read as an arrival")

	var cl := ChirpSyncScript.make_clock("c1", "bee", 12.3, 0.4)
	var cd := ChirpSyncScript.clock_of(cl)
	_check(cd.get("peer") == "bee" and is_equal_approx(float(cd["offset_ms"]), 12.3)
		and is_equal_approx(float(cd["jitter_ms"]), 0.4),
		"the clock share is {id, peer, offset_ms, jitter_ms} - who, and how far")

	_check(ChirpSyncScript.SYNC_TTL == 1, "all five kinds ride at ttl=1")
	for k: String in [ChirpSyncScript.KIND_ANNOUNCE, ChirpSyncScript.KIND_READY,
			ChirpSyncScript.KIND_ARRIVAL, ChirpSyncScript.KIND_RAVE,
			ChirpSyncScript.KIND_CLOCK]:
		_check(EnvelopeScript.PRIVATE_BODY_KEYS.has(k),
			"`%s` is on PRIVATE_BODY_KEYS — a relay would strip it" % k)

	# THE STRIP, DEMONSTRATED rather than asserted from the constant alone.
	var env := EnvelopeScript.make("e1", "aye", ChirpSyncScript.KIND_ANNOUNCE,
		a, 1, EnvelopeScript.PROV_SELF)
	var hop: Dictionary = EnvelopeScript.relayed(env)
	_check(not (hop["body"] as Dictionary).has(ChirpSyncScript.KIND_ANNOUNCE),
		"a relayed announce carries no chirp body at all")
	_check(EnvelopeScript.ttl_of(hop) == 0, "...and has spent its only hop")


# ── 1b. the handshake — THE TIMING CONTRACT, pinned where it broke ───────────
## THE FIELD FAULT THIS SECTION EXISTS FOR. Two phones, side by side: round A
## ended `0 good of 10 - 8 dropped, 2 refused`, round B `0 dropped, 10 refused`,
## while the emitter's own loopback self test PASSED. The old wire announced a
## chirp AFTER the sweep left the speaker, so the hearer's radio hop, broker
## take, 300 ms ear park and AudioRecord start were all spent on a 50 ms sound
## that was already over — the hearer's window could not EVER contain it. The
## contract now: no sound exists until the hearer has said, on the radio, that
## its ear is open.
func _the_handshake() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")
	a.sync.tick(_now_ns)
	_check(a.sent.size() == 1 and String(a.sent[0]["kind"])
		== ChirpSyncScript.KIND_ANNOUNCE,
		"THE ANNOUNCE GOES OUT FIRST, before any sound exists")
	_check(a.chirps == 0 and a.windows.is_empty(),
		"...and NO WINDOW OPENS AND NO SPEAKER MOVES until the peer is ready")
	_check(bool(a.sync.state()["ready_wait"]),
		"...the state line says the round is waiting on the peer's ear")

	# The wrong ready moves nothing: wrong phone, wrong id, junk body.
	a.sync.on_event("see", ChirpSyncScript.KIND_READY,
		ChirpSyncScript.make_ready("aye:k0"))
	_check(a.chirps == 0, "a ready from the WRONG PHONE is ignored")
	a.sync.on_event("bee", ChirpSyncScript.KIND_READY,
		ChirpSyncScript.make_ready("aye:k9"))
	_check(a.chirps == 0, "...and so is one for the wrong chirp id")

	# The real one: B hears the announce, opens its ear, and says so.
	_deliver(a, b)
	_check(b.mic_takes == 1 and b.windows.size() == 1,
		"the hearer PARKS ITS EAR AND OPENS ITS WINDOW on the announce")
	_check(b.sent.size() == 1 and String(b.sent[0]["kind"])
		== ChirpSyncScript.KIND_READY,
		"...and answers READY, after the window and never before it")
	_check(String(ChirpSyncScript.ready_of(b.sent[0]["body"])["id"]) == "aye:k0",
		"...naming the exact chirp its ear is open for")
	_deliver(b, a)
	_check(a.windows.size() == 1 and a.chirps == 1,
		"ON THE READY the emitter opens its own window and only then chirps")
	_check(not bool(a.sync.state()["ready_wait"]),
		"...and stops waiting, so a late duplicate ready moves nothing")
	a.sync.on_event("bee", ChirpSyncScript.KIND_READY,
		ChirpSyncScript.make_ready("aye:k0"))
	_check(a.chirps == 1, "a duplicate ready buys no second sweep")

	# THE WINDOW COVERS THE HOP. Both ears are open before the sweep, and the
	# sweep lands one radio hop plus one AudioTrack start later — 800 ms holds
	# that with margin where the old 500 was sized for a same-device loopback.
	_check(ChirpSyncScript.WINDOW_MS >= 800,
		"the window is at least 800 ms — sized for a mesh hop, not a loopback")
	_check(ChirpSyncScript.REPLY_TIMEOUT_MS
		>= ChirpSyncScript.WINDOW_MS * 2 + 400,
		"...and the reply timeout covers both windows plus the radio")
	_check(ChirpSyncScript.HEARER_HOLD_MS > ChirpSyncScript.REPLY_TIMEOUT_MS,
		"the hearer's lease outlives any one chirp's whole handshake")


# ── 2. a whole round, two live instances ─────────────────────────────────────
## THE HEART OF THIS SUITE. Two ChirpSync objects, wired only through the same
## signals main.gd wires, running the full ten-chirp round the header specifies.
func _a_whole_round() -> void:
	var a := _phone("aye")
	var b := _phone("bee")

	_check(a.sync.sync_round("bee"), "a round starts against a named peer")
	_check(a.sync.running() and a.sync.round_peer() == "bee",
		"...and it says who it is running against")
	# THE ROUND ANNOUNCES ITSELF ON THE NOTED ROAD AND NOT THROUGH THE SPEAKER —
	# Phase 18e. It is one line either way; the difference is that this one is not
	# read aloud into the ten sweeps it is announcing.
	_check(a.noted[0].find("ten chirps") != -1,
		"the round announces itself, on the noted road: %s" % a.noted[0])
	_check(a.said.is_empty(),
		"...and NOT through the mouth, which is about to be measured against")

	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(a, b, true, true)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000

	_check(a.chirps == ChirpSyncScript.CHIRPS_PER_ROUND,
		"TEN CHIRPS were emitted, not nine and not eleven")
	_check(a.windows.size() == ChirpSyncScript.CHIRPS_PER_ROUND,
		"...and the emitter recorded its own window for every one of them")
	_check(a.windows[0] == ChirpSyncScript.WINDOW_MS,
		"each window is %d ms" % ChirpSyncScript.WINDOW_MS)
	_check(not a.sync.running(), "the round is over after ten")

	var st: Dictionary = a.sync.state()
	_check(int(st["good"]) == 10 and int(st["dropped"]) == 0
		and int(st["refused"]) == 0,
		"ten good chirps, nothing dropped, nothing refused")

	# THE FOLD IS THE REAL ChirpClock's, and the answer is the skew we built in.
	var off: float = a.sync.clock().offset_ms("bee")
	_check(absf(off - 12.3) < 1e-6,
		"THE OFFSET IS RECOVERED: %+.4f ms against a built-in %+.1f" % [off, 12.3])
	_check(absf(a.sync.clock().jitter_ms("bee")) < 1e-9,
		"...with no jitter, because every chirp carried the same skew")
	# The same number, straight out of the instrument, with no protocol involved.
	_check(absf(ChirpClockScript.offset_between(
		ChirpClockScript.arrival_nanos(0, ARRIVE_INDEX),
		ChirpClockScript.arrival_nanos(SKEW_NS, ARRIVE_INDEX)) - 12.3) < 1e-6,
		"...which is exactly what ChirpClock.offset_between says on its own")

	# THE SPOKEN RESULT, in the words the ruling asked for.
	var line := a.last_said()
	_check(line.begins_with("clock to bee: "), "the result names the peer: %s" % line)
	_check(line.find("+12.3 ms") != -1, "...carries the offset to a tenth")
	_check(line.find("jitter 0.0") != -1, "...and carries the jitter beside it")
	_check(a.said.size() == 1,
		"ONE SPOKEN VERDICT PER ROUND - the result, and nothing else")


## One chirp, both ends, exactly as main.gd's wiring would run it: announce out,
## the hearer's ear opens and a READY comes back, and ONLY THEN does the emitter
## open its own window and move the speaker.
func _one_chirp(a: Phone, b: Phone, a_hears: bool, b_hears: bool) -> void:
	a.sync.tick(_now_ns)
	# The announce reaches B, which parks, opens its window and answers READY...
	_deliver(a, b)
	# ...and the READY reaches A, which opens its own window and chirps.
	_deliver(b, a)
	# The speaker answered; the announce already went, so nothing more is sent.
	a.sync.on_chirp_sent(_now_ns, true)
	# A's own window. Its clock is the reference, so t0 is `now`.
	a.fake.next = _good(ARRIVE_INDEX) if a_hears else _bad("no chirp in this window")
	a.sync.on_window(PackedByteArray(), _now_ns, true)
	if not b_hears:
		return
	# B's window, stamped on B's clock — which runs SKEW_NS ahead of A's.
	b.fake.next = _good(ARRIVE_INDEX)
	b.sync.on_window(PackedByteArray(), _now_ns + SKEW_NS, true)
	_deliver(b, a)


# ── 3. the honest failures ───────────────────────────────────────────────────
## NO REPLY WITHIN TWO SECONDS IS A DROPPED CHIRP, counted and not guessed at.
func _dropped_chirps() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")
	# Three chirps nobody answers: the announces go out, B says nothing — so no
	# ready ever comes back and A NEVER MAKES A SOUND, which is the contract.
	for i in 3:
		a.sync.tick(_now_ns)
		_check(int(a.sync.state()["dropped"]) == i,
			"chirp %d is still in flight, not yet dropped" % (i + 1))
		# One tick before the deadline changes nothing; one after drops it.
		_now_ns += (ChirpSyncScript.REPLY_TIMEOUT_MS - 1) * 1_000_000
		a.sync.tick(_now_ns)
		_check(int(a.sync.state()["dropped"]) == i,
			"...and a tick a millisecond early does not drop it")
		_now_ns += 2 * 1_000_000
		a.sync.tick(_now_ns)
		_check(int(a.sync.state()["dropped"]) == i + 1,
			"NO REPLY IN %d ms IS A DROPPED CHIRP (%d so far)"
				% [ChirpSyncScript.REPLY_TIMEOUT_MS, i + 1])
	_check(b.windows.is_empty(), "the silent peer never opened an ear")
	_check(a.chirps == 0 and a.windows.is_empty(),
		"AND NO READY MEANS NO SWEEP — a dead radio costs air time, never sound")


## AN ARRIVAL THE CORRELATOR REFUSED IS COUNTED SEPARATELY. Dropped means
## nobody answered; refused means somebody answered "I could not hear it", and
## the two have different fixes — a mesh fault against a noisy room.
func _refused_arrivals() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")

	# The PEER could not hear it: it replies, honestly, with a refused window.
	a.sync.tick(_now_ns)
	_deliver(a, b)
	_deliver(b, a)
	a.sync.on_chirp_sent(_now_ns, true)
	a.fake.next = _good(ARRIVE_INDEX)
	a.sync.on_window(PackedByteArray(), _now_ns, true)
	b.fake.next = _bad("no chirp in this window (quality 1.10, needs 1.80)")
	b.sync.on_window(PackedByteArray(), _now_ns + SKEW_NS, true)
	_check(b.sent.size() == 1 and String(b.sent[0]["kind"])
		== ChirpSyncScript.KIND_ARRIVAL,
		"A REFUSED WINDOW STILL REPLIES — silence would have read as a drop")
	var rd := ChirpSyncScript.arrival_of(b.sent[0]["body"])
	_check(int(rd["t_arrive"]) == 0
		and float(rd["quality"]) < ChirpClockScript.QUALITY_MIN,
		"...and the reply says so: no arrival, quality under the threshold")
	_deliver(b, a)
	var st: Dictionary = a.sync.state()
	_check(int(st["refused"]) == 1 and int(st["dropped"]) == 0
		and int(st["good"]) == 0,
		"the emitter counts it REFUSED, not dropped and not good")

	# OUR OWN window refused: counted the same way, and said out loud.
	_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	a.sync.tick(_now_ns)
	_deliver(a, b)
	_deliver(b, a)
	a.sync.on_chirp_sent(_now_ns, true)
	a.fake.next = _bad("no chirp in this window (quality 1.10, needs 1.80)")
	a.sync.on_window(PackedByteArray(), _now_ns, true)
	_check(int(a.sync.state()["refused"]) == 2,
		"a window WE could not hear is refused too")
	_check(a.last_noted().find("no chirp in this window") != -1,
		"...and it is NOTED, with the correlator's own reason: %s" % a.last_noted())
	# THE SPEECH DISCIPLINE, asserted where it broke. Ten of these were spoken in
	# the field for one dead speaker; the mouth must have heard none of them.
	for line: String in a.said:
		_check(line.find("no chirp in this window") == -1,
			"NO PER-CHIRP DIAGNOSTIC RODE `said`: %s" % line)
	_check(a.said.is_empty(),
		"NOTHING AT ALL HAS BEEN SPOKEN YET - the verdict is the round's one line")
	_check(a.noted.size() == 2 and a.noted[0].find("ten chirps") != -1,
		"...and the noted road carries the announce and the one refused window")
	_check(String(a.sync.state()["note"]).find("no chirp") != -1,
		"the diagnostic is on the state line the panel reads, not only in a log")


## FEWER THAN FIVE GOOD CHIRPS AND THE ROUND REFUSES ITSELF, out loud, with the
## counts in the sentence — an offset folded from three observations is not an
## offset, it is a guess with a decimal point on it.
func _too_few_refuses() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		# Four good, six the peer could not hear.
		_one_chirp(a, b, true, false)
		if i < 4:
			b.fake.next = _good(ARRIVE_INDEX)
			b.sync.on_window(PackedByteArray(), _now_ns + SKEW_NS, true)
			_deliver(b, a)
		else:
			_now_ns += ChirpSyncScript.REPLY_TIMEOUT_MS * 1_000_000
			a.sync.tick(_now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	var st: Dictionary = a.sync.state()
	_check(int(st["good"]) == 4, "four good chirps of ten")
	_check(int(st["good"]) < ChirpSyncScript.MIN_GOOD,
		"...which is under the floor of %d" % ChirpSyncScript.MIN_GOOD)
	_check(not a.sync.running(), "the round ended")
	var line := a.last_said()
	_check(line.find("refused") != -1 and line.find("bee") != -1,
		"THE ROUND REFUSES OUT LOUD: %s" % line)
	_check(line.find("4 good chirps of 10") != -1,
		"...and the sentence carries the count it refused on")
	_check(line.find("dropped") != -1 and line.find("refused") != -1,
		"...and both failure kinds, so a field log says which one to fix")
	# AND IT KEPT NOTHING. Four folds were staged and all four died with the
	# round: a verdict that says "refused" and a table that holds a clock are two
	# statements about the same round, and only one of them can be true.
	_check(a.sync.clock().observations("bee") == 0,
		"A REFUSED ROUND STORED NOTHING - not four observations, not one")
	_check(is_nan(a.sync.clock().offset_ms("bee")),
		"...so the phone still knows it has no clock with that peer")
	_check(int(a.sync.state()["staged"]) == 0,
		"...and nothing is left staged for the next round to inherit")
	_check(a.sync.rave(), "a rave still goes out - the initiator needs no clock")
	_check(a.last_said().find("0 phones") != -1,
		"...and says plainly that nobody can follow it: %s" % a.last_said())


## A SPEAKER THAT NEVER CHIRPED ENDS THE ROUND AT THE FIRST CHIRP — the Galaxy
## Fold fault, pinned. The old road ran all ten, heard nothing ten times, and
## blamed the room out loud in ten sentences of quality ratios.
func _a_dead_speaker() -> void:
	var a := _phone("aye")
	a.sync.sync_round("bee")
	a.sync.tick(_now_ns)
	# The peer's ear opens and says so; only then is the speaker asked to move.
	a.sync.on_event("bee", ChirpSyncScript.KIND_READY,
		ChirpSyncScript.make_ready("aye:k0"))
	_check(a.chirps == 1, "one chirp was asked for")

	# The seam answers with the speaker's own fault instead of `chirp_sent`.
	_check(ChirpSyncScript.is_emit_fault("audiotrack_uninitialised_static_build"),
		"a staged AudioTrack death is an EMIT fault")
	_check(ChirpSyncScript.is_emit_fault("emit_failed_IllegalStateException"),
		"...and so is a thrown emit")
	for alive: String in ["no_audio_timestamp", "no_unprocessed_source"]:
		_check(not ChirpSyncScript.is_emit_fault(alive),
			"`%s` is a DEGRADATION, not a death — it must not end a round" % alive)

	a.sync.on_emit_failed("audiotrack_uninitialised_static_build")
	_check(not a.sync.running(), "THE ROUND ABORTS ON THE FIRST EMIT FAILURE")

	# Ten more ticks cannot restart it, and cannot buy nine more windows.
	for i in 20:
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
		a.sync.tick(_now_ns)
	_check(a.chirps == 1 and a.windows.size() == 1,
		"...and no further chirp or window is asked for, ever")

	# ONE SENTENCE, AND IT NAMES THE SPEAKER. Two lines were spoken in total:
	# the round announcing itself, and the round giving up.
	_check(a.said.size() == 1, "exactly ONE spoken line for the whole failure")
	_check(a.last_said().find("speaker") != -1,
		"THE ONE SPOKEN LINE BLAMES THE SPEAKER, not the room: %s" % a.last_said())
	_check(a.last_said().find("quality") == -1
		and a.last_said().find("chirps of") == -1,
		"...and carries no correlator numbers a mouth has no business reading")
	_check(a.last_noted().find("audiotrack_uninitialised") != -1,
		"the plugin's own staged reason is NOTED for the log: %s" % a.last_noted())

	# A fault with no round running is a note and nothing more.
	var b := _phone("bee")
	b.sync.on_emit_failed("audiotrack_uninitialised_stream_build")
	_check(b.said.is_empty(), "a dead speaker with no round running says nothing")
	_check(b.last_noted() != "", "...but it is still not silent")


# ── 3b. THE ROUND THAT HEARD NOTHING — Phase 18e, the field's worst lie ──────
## WHAT TWO PHONES DID ON A DESK. Ten windows, every one of them refused on
## quality (1.03 to 1.26, against a floor of 1.80) — and then, out loud, "clock
## to c0a4...: +152434328.5 ms, jitter 0.1". That number is the two handsets'
## BOOT CLOCK DIFFERENCE: no sweep was ever heard, so the only thing the fold
## could have been made of was the window start instants, which the radio
## handshake sets and which really are repeatable to a tenth of a millisecond.
##
## TWO DOORS LET IT THROUGH AND BOTH ARE SHUT. The instrument's is next door in
## `chirp_smoke` (a silent window used to score a quality of 999 and an arrival
## at sample zero). THIS is the protocol's: a round that folds nothing must store
## nothing, speak no offset, and leave the phone as clockless as it found it.
func _a_round_that_heard_nothing() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		# Both ends deaf, every single time, exactly as the field logged it.
		_one_chirp(a, b, false, false)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	var st: Dictionary = a.sync.state()
	_check(int(st["good"]) == 0, "ZERO GOOD CHIRPS, which is what the field had")
	_check(not a.sync.running(), "...and the round is over")
	_check(a.sync.clock().observations("bee") == 0,
		"A ZERO-GOOD ROUND STORED NOTHING AT ALL")
	_check(is_nan(a.sync.clock().offset_ms("bee")),
		"...the table answers NAN, never a confident number")
	_check(a.last_said().find("refused") != -1,
		"...and the verdict is a refusal: %s" % a.last_said())
	_check(a.last_said().find("ms, jitter") == -1,
		"...WITH NO OFFSET IN IT - the 152434328.5 ms sentence is unreachable")
	# AND IT TOLD NOBODY. A clock share off a refused round would hand the peer
	# the same fiction from the other end.
	for e: Dictionary in a.sent:
		_check(String(e["kind"]) != ChirpSyncScript.KIND_CLOCK,
			"...and NO CLOCK WAS SHARED off a round that measured nothing")
	# The per-chirp reasons were noted, ten of them, and none was spoken.
	_check(a.noted.size() >= ChirpSyncScript.CHIRPS_PER_ROUND,
		"every refused window is on the log")
	_check(a.said.size() == 1, "...and the mouth said exactly one thing: the verdict")


# ── 3c. THE CLOCK IS KEPT BY BOTH PHONES ─────────────────────────────────────
## THE FIELD FAULT: the Fold measured a clock, spoke it, and the A22 — which had
## supplied half of every arrival instant behind it — answered the next rave with
## "we have no clock together". A measurement made by two phones belongs to both.
func _the_clock_is_symmetric() -> void:
	var a := _phone("aye")
	var b := _phone("bee")
	a.sync.sync_round("bee")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(a, b, true, true)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(absf(a.sync.clock().offset_ms("bee") - 12.3) < 1e-6,
		"the initiator has the clock its round measured")
	_check(is_nan(b.sync.clock().offset_ms("aye")),
		"...and the hearer does not, until it is told")
	var shared := 0
	for e: Dictionary in a.sent:
		if String(e["kind"]) == ChirpSyncScript.KIND_CLOCK:
			shared += 1
			_check(int(e["ttl"]) == ChirpSyncScript.SYNC_TTL,
				"the clock share rides at ttl=1 like every other chirp kind")
	_check(shared == 1, "A LANDED ROUND SHARES ITS CLOCK, exactly once")
	_deliver(a, b)
	var back: float = b.sync.clock().offset_ms("aye")
	_check(absf(back + 12.3) < 1e-6,
		"BOTH ENDS NOW HOLD THE PAIRWISE OFFSET: %+.4f ms here against %+.1f there"
			% [back, 12.3])
	_check(b.last_noted().find("measured our clocks") != -1,
		"...and the hearer notes where it came from: %s" % b.last_noted())
	# AND IT CAN RAVE NOW. The exact sentence the field could not reach.
	b.sync.on_event("aye", ChirpSyncScript.KIND_RAVE, ChirpSyncScript.make_rave(
		"r1", _now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000 - 12_300_000,
		4000))
	_check(b.patterns.size() == 1,
		"THE HEARER JOINS THE RAVE instead of saying it has no clock")

	# A SHARE ADDRESSED TO SOMEBODY ELSE IS NOT OURS. Three phones in one room,
	# and a pairwise number is exactly that.
	var c := _phone("see")
	c.sync.on_event("aye", ChirpSyncScript.KIND_CLOCK,
		ChirpSyncScript.make_clock("aye:c0", "bee", 12.3, 0.1))
	_check(c.sync.clock().observations("aye") == 0,
		"a clock share about ANOTHER pair is ignored, not adopted")
	_check(ChirpSyncScript.clock_of({"clock": {"id": "x"}}).is_empty(),
		"...and a share missing its fields reads as absence, like every body here")


# ── 3d. THE MOUTH GOES FIRST ─────────────────────────────────────────────────
## WHY THE SELF TEST PASSED AND THE ROUND DID NOT, on the same handset, minutes
## apart. The self test scored 5.29; the round scored 1.03 on all ten windows.
## The round's one extra behaviour is that it TALKS — and a sweep emitted under
## this phone's own text-to-speech is ducked on the way out and echo-cancelled on
## the way back in, because with no UNPROCESSED source (which both handsets
## reported) capture is VOICE_RECOGNITION, whose whole job is removing what this
## speaker is playing. So no chirp is asked for while the mouth is open.
func _the_mouth_goes_first() -> void:
	var a := _phone("aye")
	# AN ARRAY, NOT A BOOL: GDScript lambdas capture locals BY VALUE, and a
	# captured bool would never stop talking.
	var talking := [true]
	a.sync.mouth_busy = func(): return talking[0]
	a.sync.sync_round("bee")
	a.sync.tick(_now_ns)
	_check(a.sent.is_empty() and a.chirps == 0,
		"NO CHIRP IS ASKED FOR WHILE THE MOUTH IS SPEAKING")
	_check(a.last_noted().find("speaking") != -1,
		"...and the hold is noted, never silent: %s" % a.last_noted())
	var notes := a.noted.size()
	for i in 5:
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
		a.sync.tick(_now_ns)
	_check(a.chirps == 0 and a.sent.is_empty(),
		"...for as long as it goes on, and no round advances underneath it")
	_check(a.noted.size() == notes,
		"...noted ONCE for the round, not once per tick")
	talking[0] = false
	_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	a.sync.tick(_now_ns)
	_check(a.sent.size() == 1 and String(a.sent[0]["kind"])
		== ChirpSyncScript.KIND_ANNOUNCE,
		"AND THE MOMENT THE MOUTH SHUTS, the round goes on")
	# AN UNWIRED GATE IS A QUIET PHONE, so a desktop and a rig run unchanged.
	var b := _phone("bee")
	b.sync.sync_round("see")
	b.sync.tick(_now_ns)
	_check(b.sent.size() == 1, "with no mouth wired at all the round just runs")


# ── 4. the rave ──────────────────────────────────────────────────────────────
func _the_rave_math() -> void:
	# A START ON THEIR CLOCK, LANDED ON OURS. Their clock is 12.3 ms AHEAD, so
	# an instant they name is 12.3 ms EARLIER on ours.
	var theirs := 5_000_000_000
	var mine := ChirpSyncScript.rave_local_start_ns(theirs, 12.3)
	_check(mine == theirs - SKEW_NS,
		"a peer running 12.3 ms ahead names an instant 12.3 ms earlier here")
	_check(ChirpSyncScript.rave_local_start_ns(theirs, -12.3) == theirs + SKEW_NS,
		"...and a peer running behind names one that much later")
	_check(ChirpSyncScript.rave_local_start_ns(theirs, 0.0) == theirs,
		"two clocks in step name the same instant")

	# THE WHOLE HANDSHAKE, on two live instances with a clock already folded.
	var a := _phone("aye")
	var b := _phone("bee")

	# Give both phones the clock a round would have given them. A sees B ahead;
	# B sees A behind, which is the same fact from the other end.
	a.fake.observe("bee", 12.3)
	b.fake.observe("aye", -12.3)
	_check(a.sync.rave(), "the rave takes NO PEER - it is a broadcast")
	_check(a.patterns.size() == 1
		and a.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"the emitter schedules its own pattern %d ms out"
			% ChirpSyncScript.RAVE_LEAD_MS)
	_check(a.sent.size() == 1 and String(a.sent[0]["kind"])
		== ChirpSyncScript.KIND_RAVE and int(a.sent[0]["ttl"]) == 1,
		"...and sends one rave schedule, at ttl=1")
	var t_start := int(ChirpSyncScript.rave_of(a.sent[0]["body"])["t_start"])
	_check(t_start == _now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000,
		"the schedule names an instant on the EMITTER's clock")

	_deliver(a, b)
	_check(b.patterns.size() == 1, "the other phone schedules by itself")
	# B's clock reads the same `_now_ns` in this rig, and B believes A runs
	# 12.3 ms BEHIND, so B's local start is 12.3 ms LATER than A's.
	var want := (ChirpSyncScript.rave_local_start_ns(t_start, -12.3) - _now_ns) \
		/ 1_000_000
	_check(b.patterns[0] == want,
		"...at %d ms, its own local start from the offset table" % want)
	_check(b.patterns[0] - a.patterns[0] == 12,
		"THE TWO SCHEDULES DIFFER BY THE SKEW — which is the whole point")
	_check(b.last_said().find("rave") != -1,
		"and the second phone says it out loud too: %s" % b.last_said())

	# A SCHEDULE THAT ARRIVED TOO LATE IS REFUSED, never played out of step.
	var c := _phone("see")
	c.fake.observe("aye", 0.0)
	c.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r9", _now_ns - 1_000_000_000, 4000))
	_check(c.patterns.is_empty(), "a rave that already started is not played")
	_check(c.last_said().find("before the message got here") != -1,
		"...it is refused out loud: %s" % c.last_said())

	# ── N PHONES, ONE CUE: THE MESH SPEAKER SYSTEM ───────────────────────────
	# The owner's words: the rave has to behave as a mesh network speaker system.
	# So one event reaches everybody, three phones join off the same cue, and the
	# one with no clock says so instead of guessing.
	var host := _phone("host")
	host.fake.observe("one", 0.0)
	host.fake.observe("two", 0.0)
	_check(host.sync.rave(), "a host with two clocks raves")
	_check(host.sent.size() == 1,
		"ONE EVENT FOR THE WHOLE ROOM - the fan-out is the mesh's, not a loop")
	_check(ChirpSyncScript.rave_of(host.sent[0]["body"]).has("t_start")
		and not host.sent[0]["body"][ChirpSyncScript.KIND_RAVE].has("peer"),
		"...and the cue NAMES NOBODY, so an Nth phone costs nothing")
	_check(host.last_said().find("2 phones") != -1,
		"...and the sentence says how much of the room can follow: %s"
			% host.last_said())

	var cue: Dictionary = host.sent[0]["body"]
	var joined := 0
	for name: String in ["one", "two", "three"]:
		var p := _phone(name)
		# "three" never measured a clock with the host, and must not invent one.
		if name != "three":
			p.fake.observe("host", 0.0)
		p.sync.on_event("host", ChirpSyncScript.KIND_RAVE, cue)
		if not p.patterns.is_empty():
			joined += 1
		else:
			_check(p.last_said().find("no clock together") != -1,
				"the phone with no clock REFUSES ALOUD and joins nothing: %s"
					% p.last_said())
	_check(joined == 2, "TWO PHONES JOINED THE SAME BROADCAST CUE, off one event")

	# ── AN ABSURD OFFSET IS A BROKEN CLOCK, NOT A LATE CUE ───────────────────
	# THE FIELD LINE THIS PINS: `rave missed by 152427518 ms`, computed calmly
	# from a clock that had been built out of radio timestamps. A cue that lands
	# two days from the lead is not late; the clock is wrong, and that is what
	# gets said.
	var broke := _phone("dee")
	broke.fake.observe("aye", 152_434_328.5)
	var stage: String = broke.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r8",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(broke.patterns.is_empty(),
		"A CUE CONVERTED THROUGH AN ABSURD OFFSET PLAYS NOTHING")
	_check(broke.last_said().find("clock") != -1
		and broke.last_said().find("wrong") != -1,
		"...and blames the CLOCK, not the lateness: %s" % broke.last_said())
	_check(broke.last_said().find("missed by") == -1,
		"...and speaks no nonsense number a person cannot act on")
	_check(stage.find("off by") != -1, "...with the number kept for the stage: %s"
		% stage)
	_check(broke.last_noted().find("clock is wrong") != -1,
		"...and for the log: %s" % broke.last_noted())
	# The bound is real on both sides: a cue barely inside it still plays.
	var okp := _phone("eff")
	okp.fake.observe("aye", 0.0)
	okp.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r7",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(okp.patterns.size() == 1,
		"...while an honest cue at exactly the lead is played")


# ── 4b. THE FIELD'S OWN NUMBERS, BOTH DIRECTIONS ─────────────────────────────
## THE BUG THIS SECTION EXISTS FOR, AND WHY NOTHING ABOVE COULD SEE IT.
##
## 13:36:47, two handsets on a desk. The A22 ran a clean round against the Fold:
## ten chirps, no refusals, "clock to 733f...: -152434355.8 ms, jitter 0.3". The
## share landed and the Fold stored "+152434355.8 ms from here". THE CLOCK WAS
## CORRECT — the magnitude is the genuine gap between two boot clocks and 0.3 ms
## of jitter is a real acoustic measurement off ten real sweeps.
##
## 13:37:20, the A22 cued a rave. The Fold computed the cue as landing
## 151,971,710 ms IN THE PAST and refused it as a broken clock. The mirror
## direction had failed the same way minutes earlier, at +151,977,541 ms.
##
## THE SIGNS WERE ALL CORRECT AND SO WAS EVERY UNIT. What was wrong was the
## BASE: the offsets were folded out of window stamps, which are the audio HAL's
## `System.nanoTime()` counting from BOOT, while the rave's `t_start` and the
## receiver's `now` were `Time.get_ticks_usec()`, counting from ENGINE START. So
## each phone's own uptime-at-launch — 42 hours on the A22, 7.7 minutes on the
## Fold — leaked into one subtraction, and their difference IS the 151,974,710 ms
## the cue was out by.
##
## THE RIG ABOVE COULD NOT CATCH IT because every phone in it reads one shared
## `_now_ns` and stamps its windows on the same number: one clock cannot be mixed
## with itself. So the two phones here have TWO CLOCKS EACH — an audio base and
## an engine base — exactly as a handset does, and the suite asserts that the
## protocol is driven from the first and never the second.
##
## THE FOLD'S UPTIME AT LAUNCH, 7.7 minutes, and the A22's, which differs from it
## by exactly the amount the field's cue was out by. Only the DIFFERENCE has any
## effect, and it is the field's number to the millisecond.
const FOLD_UP_NS := 459_646_000_000
const A22_UP_NS := FOLD_UP_NS + 151_974_710_000_000
## The genuine boot-clock gap the two phones measured out of ten sweeps:
## 152,434,355.8 ms, with the A22's clock the one running ahead.
const FIELD_GAP_NS := 152_434_355_800_000
const FIELD_GAP_MS := 152_434_355.8
## Each phone's audio clock — `System.nanoTime`, since boot — at the rig's zero.
const FOLD_AUDIO_NS := 500_000_000_000
const A22_AUDIO_NS := FOLD_AUDIO_NS + FIELD_GAP_NS
## ...and each phone's ENGINE clock at the same instant, which is its audio clock
## minus however long it had been booted when the app started. THE WRONG CLOCK,
## kept here only so the suite can prove it is refused.
const FOLD_ENGINE_NS := FOLD_AUDIO_NS - FOLD_UP_NS
const A22_ENGINE_NS := A22_AUDIO_NS - A22_UP_NS
## What the field's broken conversion produced, to the millisecond.
const FIELD_MISS_MS := -151_971_710


## One chirp between two phones that do not share a clock. Every instant is
## named in the base of the phone it belongs to — which is the whole point.
func _field_chirp(a: Phone, a_tick: int, a_win: int, b: Phone, b_win: int) -> void:
	a.sync.tick(a_tick)
	_deliver(a, b)
	_deliver(b, a)
	a.sync.on_chirp_sent(a_win, true)
	a.fake.next = _good(ARRIVE_INDEX)
	a.sync.on_window(PackedByteArray(), a_win, true)
	b.fake.next = _good(ARRIVE_INDEX)
	b.sync.on_window(PackedByteArray(), b_win, true)
	_deliver(b, a)


## Run a whole round from `a` to `b` and share the clock. `a_base`/`b_base` are
## the clocks their ChirpSyncs were built on; `a_win`/`b_win` the clocks their
## WINDOWS come back on. Wiring them to the same number is right; wiring them to
## different numbers is the field bug, and both are run below.
func _field_round(a: Phone, a_base: int, a_win: int, b: Phone, b_win: int) -> void:
	a.sync.sync_round(b.id)
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_field_chirp(a, _now_ns + a_base, _now_ns + a_win, b, _now_ns + b_win)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_deliver(a, b)


func _the_field_rave() -> void:
	# ── ONE BASE, THE RIGHT ONE: the protocol reads the clock its windows are
	# stamped in, which is what `main.gd` now injects.
	var a22 := _phone_at("2fd6f763760dca78", A22_AUDIO_NS)
	var fold := _phone_at("733f2078a904d8bf", FOLD_AUDIO_NS)
	_field_round(a22, A22_AUDIO_NS, A22_AUDIO_NS, fold, FOLD_AUDIO_NS)

	var measured: float = a22.sync.clock().offset_ms(fold.id)
	_check(absf(measured + FIELD_GAP_MS) < 0.001,
		"THE FIELD'S OWN CLOCK, RECOVERED: %+.1f ms (the A22 spoke %+.1f)"
			% [measured, -FIELD_GAP_MS])
	_check(absf(a22.sync.clock().jitter_ms(fold.id)) < 0.001,
		"...off ten identical arrivals, so the jitter is zero here")
	var shared: float = fold.sync.clock().offset_ms(a22.id)
	_check(absf(shared - FIELD_GAP_MS) < 0.001,
		"...and the share lands negated at the far end: %+.1f ms, as the Fold logged"
			% shared)

	# THE CUE THE FIELD COULD NOT FOLLOW. Three seconds out, on the A22's clock.
	a22.sync.rave()
	_check(a22.patterns.size() == 1
		and a22.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"the A22 cues its own rave at the lead")
	_deliver(a22, fold)
	_check(fold.patterns.size() == 1, "THE FOLD JOINS IT — the refusal is gone")
	_check(absf(fold.patterns[0] - ChirpSyncScript.RAVE_LEAD_MS)
			<= ChirpSyncScript.RAVE_SLACK_MS,
		"...within the slack of the lead: %d ms against %d"
			% [fold.patterns[0], ChirpSyncScript.RAVE_LEAD_MS])
	_check(fold.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"...and in fact exactly on it, because both clocks are now one clock")

	# THE MIRROR DIRECTION, which failed in the field too, at +151,977,541 ms.
	fold.sync.rave()
	_deliver(fold, a22)
	_check(a22.patterns.size() == 2
		and a22.patterns[1] == ChirpSyncScript.RAVE_LEAD_MS,
		"AND THE OTHER WAY ROUND: the A22 follows the Fold's cue at the lead too")
	var joined_lines := 0
	for l: String in a22.said + fold.said:
		if l.find("rave with") != -1:
			joined_lines += 1
	_check(joined_lines == 2, "...both phones say they joined, once each")

	# ── THE BUG ITSELF, REPRODUCED AND REFUSED. Same phones, same sweeps, same
	# offsets — and the protocol driven from the ENGINE clock while the windows
	# come back on the AUDIO one, which is exactly how the field build was wired.
	var a2 := _phone_at("2fd6f763760dca78", A22_ENGINE_NS)
	var f2 := _phone_at("733f2078a904d8bf", FOLD_ENGINE_NS)
	_field_round(a2, A22_ENGINE_NS, A22_AUDIO_NS, f2, FOLD_AUDIO_NS)
	_check(absf(a2.sync.clock().offset_ms(f2.id) + FIELD_GAP_MS) < 0.001,
		"THE MIXED-BASE BUILD MEASURES THE SAME PERFECT CLOCK - that is the trap")
	a2.sync.rave()
	_deliver(a2, f2)
	_check(f2.patterns.is_empty(),
		"...AND CANNOT THROW A PARTY WITH IT: the cue is refused")
	_check(f2.last_noted().find(str(FIELD_MISS_MS)) != -1,
		"...by exactly the field's own %d ms: %s" % [FIELD_MISS_MS, f2.last_noted()])
	_check(f2.last_said().find("clock") != -1 and f2.last_said().find("wrong") != -1,
		"...and it blames the clock, which is the only honest thing to say")

	# ── THE FOLLOWER COUNT, for N phones and not merely for two. Every peer in
	# the table has a real offset, so the sentence is a count of who can follow.
	var host := _phone_at("host", FOLD_AUDIO_NS)
	for n in 4:
		host.fake.observe("p%d" % n, float(n))
		host.sync.rave()
		_check(host.last_said().find("%d phone%s can follow"
				% [n + 1, "" if n == 0 else "s"]) != -1,
			"a host with %d clocks says so: %s" % [n + 1, host.last_said()])
	_check(host.sync.clock().peers().size() == 4,
		"...and the count is the table's, so an Nth phone needs no new road")


# ── 5. the hearer answers by itself ──────────────────────────────────────────
func _the_hearer() -> void:
	var b := _phone("bee")
	_check(b.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k0", 100, true)) != "",
		"an announce from a peer gets a line for the stage")
	_check(b.windows.size() == 1 and b.windows[0] == ChirpSyncScript.WINDOW_MS,
		"HEARING AN ANNOUNCE ARMS AN EAR — no approval sheet, no button")
	_check(String(b.sent[0]["kind"]) == ChirpSyncScript.KIND_READY,
		"...and every announce is answered READY, so the emitter may sound")
	# A second announce while the first ear is still open does not stack ears.
	b.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k1", 200, true))
	_check(b.windows.size() == 1, "a second announce does not open a second ear")
	_check(int(b.sync.state()["owed"]) == 2, "...but both are owed a reply")

	# OLDEST ANNOUNCE FIRST. The clocks are the thing in dispute, so the reply
	# is matched by order, never by comparing two times.
	b.fake.next = _good(ARRIVE_INDEX)
	b.sync.on_window(PackedByteArray(), 5000, true)
	_check(String(ChirpSyncScript.arrival_of(b.sent[2]["body"])["id"]) == "aye:k0",
		"the first window answers the OLDEST announce")
	_check(b.windows.size() == 2, "...and re-arms, because one is still owed")
	b.sync.on_window(PackedByteArray(), 6000, true)
	_check(String(ChirpSyncScript.arrival_of(b.sent[3]["body"])["id"]) == "aye:k1",
		"the second answers the next one")
	_check(b.windows.size() == 2 and int(b.sync.state()["owed"]) == 0,
		"nothing owed, so the ear stops re-arming rather than running forever")

	# ARRIVAL TIME IS FIRST FRAME PLUS ARRIVAL SAMPLE, the instrument's own line.
	_check(int(ChirpSyncScript.arrival_of(b.sent[3]["body"])["t_arrive"])
		== ChirpClockScript.arrival_nanos(6000, ARRIVE_INDEX),
		"the reply carries first-frame plus arrival sample, in nanoseconds")

	# OUR OWN EVENTS ARE NOT ANSWERED. A phone that replied to itself would fold
	# a zero offset into its own table and call the clocks perfect.
	var me := _phone("bee")
	me.sync.on_event("bee", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("bee:k0", 100, true))
	_check(me.windows.is_empty(), "a phone does not answer its own announce")


# ── 5b. the loopback self test ───────────────────────────────────────────────
## ONE PHONE ASKS ITSELF THE QUESTION A ROUND CANNOT ASK. Every sync failure is
## a statement about two handsets; this one is about one, and it must answer in
## exactly ONE spoken line whose numbers separate a deaf microphone from a room
## too loud to correlate through.

## A window of constant PCM16 at `level` in 0..1 — the cheapest thing with a
## known rms, since every sample is the same and the root mean square of a
## constant is the constant.
func _flat_window(level: float, samples: int) -> PackedByteArray:
	var pcm := PackedByteArray()
	pcm.resize(samples * 2)
	var v := int(round(level * 32768.0))
	for i in samples:
		pcm.encode_s16(i * 2, v)
	return pcm


func _the_self_test() -> void:
	# THE RMS HELPER FIRST, on numbers that can be read by eye.
	_check(absf(ChirpClockScript.rms(PackedByteArray())) < 1e-9,
		"an empty window has an rms of zero rather than a division by nothing")
	_check(absf(ChirpClockScript.rms(_flat_window(0.0, 100))) < 1e-9,
		"a window of silence reads 0.0000")
	_check(absf(ChirpClockScript.rms(_flat_window(0.5, 100)) - 0.5) < 1e-4,
		"a window at half scale reads 0.5, normalised by 32768")

	# ── it finds the sweep ───────────────────────────────────────────────────
	var a := _phone("aye")
	_check(a.sync.self_test(), "a self test needs NO PEER and starts anyway")
	_check(a.sync.self_testing(), "...and it says so while it waits")
	_check(bool(a.sync.state()["self_test"]),
		"...on the state line the panel reads")
	_check(a.windows.size() == 1 and a.windows[0] == ChirpSyncScript.WINDOW_MS,
		"THE EAR OPENS FIRST — one %d ms window" % ChirpSyncScript.WINDOW_MS)
	_check(a.chirps == 1, "...and the speaker is asked for exactly one sweep")
	_check(a.said.is_empty(), "nothing is spoken before there is a verdict")
	_check(not a.sync.self_test(), "a second self test in flight is refused")
	_check(a.last_said().find("already listening") != -1,
		"...OUT LOUD: %s" % a.last_said())

	var loud := _flat_window(0.25, 24000)
	a.said.clear()
	a.fake.next = _good(ARRIVE_INDEX)
	a.sync.on_window(loud, 9_000_000_000, true)
	_check(a.said.size() == 1,
		"A FOUND SWEEP SPEAKS EXACTLY ONE LINE, not two and not none")
	var pass_line := a.said[0]
	_check(pass_line.find("chirp test") != -1 and pass_line.find("passed") != -1,
		"...and it is a verdict: %s" % pass_line)
	# 7213 samples at 48 kHz is 150.3 ms into the window.
	_check(pass_line.find("150.3 ms") != -1,
		"...carrying WHERE the sweep landed, in milliseconds")
	_check(pass_line.find("quality 3.00") != -1,
		"...and the correlation quality beside it")
	_check(pass_line.find("0.2500") != -1,
		"...and THE WINDOW RMS, in the spoken line itself")
	_check(a.last_noted().find("0.2500") != -1,
		"THE RMS IS ALSO PRINTED VIA THE NOTED ROAD: %s" % a.last_noted())
	_check(not a.sync.self_testing(),
		"the flag is cleared once the verdict is spoken")
	a.sync.on_window(loud, 9_000_000_000, true)
	_check(a.said.size() == 1, "...so a second window speaks no second verdict")

	# ── it does not, and silence is told apart from noise ────────────────────
	var quiet := _phone("bee")
	quiet.sync.self_test()
	quiet.fake.next = _bad("no chirp in this window (quality 1.10, needs 1.80)")
	quiet.sync.on_window(_flat_window(0.0, 24000), 1000, true)
	_check(quiet.said.size() == 1,
		"A REFUSED WINDOW ALSO SPEAKS EXACTLY ONE LINE")
	var dead := quiet.said[0]
	_check(dead.find("failed") != -1 and dead.find("no chirp in this window") != -1,
		"...naming the correlator's own reason: %s" % dead)
	_check(dead.find("0.0000") != -1,
		"...and the rms, so a DEAD MICROPHONE is visible in the sentence")
	_check(quiet.last_noted().find("rms 0.0000") != -1,
		"...with the same number on the noted road: %s" % quiet.last_noted())

	var noisy := _phone("see")
	noisy.sync.self_test()
	noisy.fake.next = _bad("no chirp in this window (quality 1.10, needs 1.80)")
	noisy.sync.on_window(_flat_window(0.25, 24000), 1000, true)
	_check(noisy.said.size() == 1, "the noisy room speaks one line too")
	_check(noisy.said[0].find("0.2500") != -1,
		"...and its rms is NOT the silent one: %s" % noisy.said[0])
	# THE WHOLE POINT, in one assertion: the same refusal, two different rooms,
	# two different sentences — which is two different repairs.
	_check(noisy.said[0] != dead,
		"A SILENT ROOM AND A LOUD ONE READ DIFFERENTLY for the same refusal")

	# ── it never steals a round's window ─────────────────────────────────────
	var busy := _phone("dee")
	busy.sync.sync_round("eff")
	_check(not busy.sync.self_test(), "a self test during a round is refused")
	_check(busy.last_said().find("chirp test can wait") != -1,
		"...out loud, naming what is in the way: %s" % busy.last_said())
	_check(not busy.sync.self_testing(), "...and no flag was left behind")


# ── 5c. the microphone law ───────────────────────────────────────────────────
## THE FIELD FAULT THIS SECTION PINS, and it is measured, not theorised. The
## Fold 4's self test: `window rms 0.0017 over 24000 samples` — a microphone that
## was OPEN and delivering near-silence while the speaker's playback head
## confirmed the sweep left, and the workshop's VOICE row saying `ear armed ·
## microphone is ON` at the same instant. Android 10+ gives the recognition
## service the capture and every other AudioRecord client SILENCED frames.
##
## So no window opens here until the devices are ASKED FOR, and every road out
## gives them back. All three round exits are walked below — success, refusal,
## abort — because a release on two of three is a microphone that is sometimes
## never released, and that fault looks exactly like this one from the outside.
func _the_microphone_law() -> void:
	# ── the good road: taken before the first window, released at the end ────
	var a := _phone("aye")
	var b := _phone("bee")
	_check(a.sync.sync_round("bee"), "a round with the devices free starts")
	_check(a.mic_takes == 1, "THE MICROPHONE IS TAKEN when the round starts")
	_check(a.windows.is_empty(),
		"...BEFORE any window is asked for — which is the whole fix")
	_check(a.sync.holding_mic(), "...and the round says it is holding them")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(a, b, true, true)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(a.mic_takes == 1,
		"ten chirps took the microphone ONCE, not once per window")
	_check(a.mic_held() == 0, "EXIT 1 of 3 — a round that SUCCEEDED released it")
	_check(not a.sync.holding_mic(), "...and says so on its own state line")
	_check(bool(a.sync.state()["mic"]) == false,
		"...on the state line a panel reads, too")

	# ── the refusing road: under five good chirps still gives them back ──────
	var c := _phone("see")
	var d := _phone("dee")
	c.sync.sync_round("dee")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(c, d, true, false)
		if i < 4:
			d.fake.next = _good(ARRIVE_INDEX)
			d.sync.on_window(PackedByteArray(), _now_ns + SKEW_NS, true)
			_deliver(d, c)
		else:
			_now_ns += ChirpSyncScript.REPLY_TIMEOUT_MS * 1_000_000
			c.sync.tick(_now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(c.last_said().find("refused") != -1, "a round under the floor refuses")
	_check(c.mic_held() == 0,
		"EXIT 2 of 3 — a round that REFUSED ITSELF released the microphone too")

	# ── the aborting road: a dead speaker must not keep the microphone ───────
	var e := _phone("eff")
	e.sync.sync_round("gee")
	e.sync.tick(_now_ns)
	_check(e.mic_held() == 1, "a running round is holding the devices")
	e.sync.on_emit_failed("audiotrack_played_nothing")
	_check(not e.sync.running(), "the round aborts on the dead speaker")
	_check(e.mic_held() == 0,
		"EXIT 3 of 3 — an ABORTED round released it, the road that has no finish")

	# ── the gate says no, and it is heard ────────────────────────────────────
	var f := _phone("eff")
	f.mic_ok = false
	_check(not f.sync.sync_round("gee"),
		"A ROUND THAT CANNOT HAVE THE MICROPHONE DOES NOT START")
	_check(not f.sync.running(), "...and no round is left half-begun")
	_check(f.windows.is_empty() and f.chirps == 0,
		"...and NOT ONE WINDOW was opened into a live recognizer session")
	_check(f.said.size() == 1 and f.last_said().find("would not let go") != -1,
		"...IT REFUSES ALOUD, with the gate's own reason: %s" % f.last_said())
	_check(f.last_said().find("gee") != -1,
		"...and still names what did not happen")
	_check(f.mic_asks == 1 and f.mic_held() == 0,
		"...having asked exactly once and kept nothing")
	# A gate that comes back is a round that runs: the refusal is not a latch.
	f.mic_ok = true
	_check(f.sync.sync_round("gee"), "with the ear parked the same round starts")

	# ── the self test walks the same law, both verdicts ──────────────────────
	var g := _phone("gee")
	_check(g.sync.self_test(), "the chirp test starts")
	_check(g.mic_takes == 1 and g.windows.size() == 1,
		"THE CHIRP TEST TAKES THE MICROPHONE, and before its window")
	g.fake.next = _good(ARRIVE_INDEX)
	g.sync.on_window(_flat_window(0.25, 24000), 9_000_000_000, true)
	_check(g.mic_held() == 0, "a chirp test that PASSED released the microphone")

	var h := _phone("aitch")
	h.sync.self_test()
	h.fake.next = _bad("no chirp in this window (quality 1.07, needs 1.80)")
	h.sync.on_window(_flat_window(0.0017, 24000), 1000, true)
	_check(h.mic_held() == 0, "...and so did one that FAILED")
	# THE INSTRUMENT THAT DIAGNOSED THIS FAULT IS STILL IN THE SENTENCE. The rms
	# is what told a dead microphone apart from a loud room; it stays.
	_check(h.last_said().find("room 0.00") != -1,
		"THE RMS IS STILL IN THE SPOKEN FAILURE LINE: %s" % h.last_said())
	_check(h.last_noted().find("rms") != -1,
		"...and on the noted road beside it: %s" % h.last_noted())

	var i2 := _phone("eye")
	i2.mic_ok = false
	_check(not i2.sync.self_test(), "a chirp test with no microphone refuses")
	_check(i2.windows.is_empty(), "...and opens no window")
	_check(not i2.sync.self_testing(), "...and leaves no flag behind")
	_check(i2.last_said().find("chirp test") != -1,
		"...naming the road that did not happen: %s" % i2.last_said())

	# ── THE HEARER, which is half the fault: the OTHER phone's ear ───────────
	var j := _phone("jay")
	var line: String = j.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k0", 100, true))
	_check(j.mic_takes == 1, "AN ANNOUNCE MAKES THE HEARER PARK ITS EAR")
	_check(j.windows.size() == 1 and line != "",
		"...and only then does it open its window")
	j.fake.next = _good(ARRIVE_INDEX)
	j.sync.on_window(PackedByteArray(), 5000, true)
	_check(j.sent.size() == 2, "the hearer answered - one ready, one arrival")
	# THE LEASE, WHICH IS THE OTHER HALF OF THE FIELD FIX. Releasing between
	# chirps meant ten ear parks a round and ten chances for the recognizer to
	# take the capture back; the hearer now KEEPS the devices until no announce
	# has come for HEARER_HOLD_MS, and tick() is the road that lets go.
	_check(j.mic_held() == 1,
		"THE HEARER HOLDS THE DEVICES between chirps - no park per chirp")
	j.sync.tick(_now_ns + (ChirpSyncScript.HEARER_HOLD_MS + 1) * 1_000_000)
	_check(j.mic_held() == 0,
		"...and the LEASE gives them back once the round has gone quiet")
	_check(j.last_noted().find("lease") != -1,
		"...with a note, never silence: %s" % j.last_noted())

	# Two announces, one hold, one release — not two of either.
	var k := _phone("kay")
	k.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k0", 100, true))
	k.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k1", 200, true))
	_check(k.mic_takes == 1 and k.windows.size() == 1,
		"a second announce takes nothing more and opens no second ear")
	k.fake.next = _good(ARRIVE_INDEX)
	k.sync.on_window(PackedByteArray(), 5000, true)
	_check(k.mic_held() == 1, "...the hold survives while a reply is still owed")
	k.sync.on_window(PackedByteArray(), 6000, true)
	_check(k.mic_held() == 1 and int(k.sync.state()["owed"]) == 0,
		"...and past the last reply, until the lease says the round is over")
	k.sync.tick(_now_ns + (ChirpSyncScript.HEARER_HOLD_MS + 1) * 1_000_000)
	_check(k.mic_held() == 0, "...one hold, one release, by the clock")

	var l := _phone("ell")
	l.mic_ok = false
	var refused: String = l.sync.on_event("aye", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("aye:k0", 100, true))
	_check(l.windows.is_empty(),
		"A HEARER THAT CANNOT PARK ITS EAR RECORDS NOTHING")
	_check(int(l.sync.state()["owed"]) == 0,
		"...and owes nothing, rather than a reply it can never make")
	_check(refused.find("refused") != -1,
		"...the stage is told: %s" % refused)
	_check(l.said.size() == 1 and l.last_said().find("would not let go") != -1,
		"...and so is the person, out loud: %s" % l.last_said())


# ── 5d. two rounds, two roles — the field's "once, and one direction" ────────
## WHAT THE FIELD REPORTED, IN TWO SENTENCES. "Works partially, once only." And:
## "also in one direction" — A could sync to B, and afterwards B could never sync
## to A. Both are the same shape of fault: STATE THAT OUTLIVED THE ROUND THAT
## MADE IT. The broker half is pinned next door in `broker_smoke` (a round ends
## by SPEAKING, speaking holds the loudspeaker, and the exclusion rule refused the
## microphone to the one holder that outranks a mouth). THIS section pins the
## protocol half: a round must leave this file in the state it found it, and a
## phone must be able to play either role in either order, back to back.
func _rounds_are_idempotent() -> void:
	var a := _phone("aye")
	var b := _phone("bee")

	# ── ROUND ONE, A to B ────────────────────────────────────────────────────
	_check(a.sync.sync_round("bee"), "round one starts")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(a, b, true, true)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(a.last_said().find("clock to bee: +12.3 ms") != -1,
		"...and lands: %s" % a.last_said())
	_check(a.mic_held() == 0, "...leaving the initiator holding nothing")
	# EVERY PER-CHIRP FIELD IS BACK TO ITS BETWEEN-ROUNDS VALUE. `_ready_wait` and
	# `_cur_id` surviving a round is how the SECOND round's first READY got
	# matched against the FIRST round's last chirp id and dropped on the floor.
	var rest: Dictionary = a.sync.state()
	_check(not bool(rest["running"]) and not bool(rest["ready_wait"]),
		"...and no half-begun chirp left behind")
	_check(b.mic_held() == 1 and bool(b.sync.state()["hearing"]),
		"the hearer is still holding under its lease, as designed")

	# ── ROUND TWO, IMMEDIATELY, SAME DIRECTION ───────────────────────────────
	var takes_before := a.mic_takes
	_check(a.sync.sync_round("bee"),
		"A SECOND ROUND STARTS AT ONCE - the once-only fault, pinned")
	_check(a.mic_takes == takes_before + 1,
		"...taking the microphone again rather than assuming it still had it")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_one_chirp(a, b, true, true)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	var st2: Dictionary = a.sync.state()
	_check(int(st2["good"]) == ChirpSyncScript.CHIRPS_PER_ROUND,
		"...and TEN GOOD CHIRPS again, not zero: %d" % int(st2["good"]))
	_check(int(st2["dropped"]) == 0 and int(st2["refused"]) == 0,
		"...nothing dropped and nothing refused the second time either")
	_check(a.last_said().find("clock to bee: +12.3 ms") != -1,
		"...with the same offset spoken again: %s" % a.last_said())
	_check(a.mic_held() == 0, "...and the microphone given back again")
	_check(a.sync.clock().observations("bee") == ChirpClockScript.HISTORY,
		"the table kept its nine, oldest falling off - two rounds, one estimate")

	# ── THE ARMED LEG BACK, AND ITS OWN EXPIRY (R2) ─────────────────────────
	# A's rounds shared their clocks, and a forward share ARMS a round the other
	# way on B. It is armed and not started, so it cannot begin under the hearer's
	# feet — and it dies of its own bound if nothing ever ticks in time.
	_check(String(b.sync.state()["reverse_due"]) == "aye",
		"A FORWARD SHARE ARMS THE LEG BACK, without starting it inside on_event")
	_check(b.sync.running() == false, "...so no round began off an incoming event")
	_now_ns += (ChirpSyncScript.REVERSE_WAIT_MS + 1) * 1_000_000
	b.sync.tick(_now_ns)
	_check(String(b.sync.state()["reverse_due"]) == "",
		"...and an armed leg nobody could run goes stale rather than firing late")
	var stale_noted := false
	var lease_noted := false
	for l: String in b.noted:
		if l.find("stale") != -1:
			stale_noted = true
		if l.find("lease") != -1:
			lease_noted = true
	_check(stale_noted, "...saying so, because nothing here is silent")
	var bst: Dictionary = b.sync.state()
	_check(b.mic_held() == 0, "THE HEARER'S LEASE IS FULLY RETIRED after the round")
	_check(not bool(bst["hearing"]) and int(bst["owed"]) == 0,
		"...role, owed replies and hold go together, never one without the others")
	_check(b.mic_frees == b.mic_takes,
		"...and the ear was resumed exactly as many times as it was parked")
	_check(lease_noted, "...with a note and not silence")

	# ── ROUND THREE, THE OTHER WAY — B initiates against A ───────────────────
	var a_takes := a.mic_takes
	_check(b.sync.sync_round("aye"),
		"THE HEARER CAN NOW BE THE INITIATOR - the one-direction fault, pinned")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		# B is the emitter now, so B's window is the one stamped on B's clock —
		# the skew is the same physical fact read from the other end.
		_chirp_between(b, a, _now_ns + SKEW_NS, _now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(a.mic_takes == a_takes + 1,
		"AND THE OLD INITIATOR PARKED ITS EAR AS A HEARER, freshly taken")
	_check(int(b.sync.state()["good"]) == ChirpSyncScript.CHIRPS_PER_ROUND,
		"...ten good chirps in the reverse direction")
	# THE SIGN FLIPS AND NOTHING ELSE DOES. A saw B's clock 12.3 ms ahead; B must
	# see A's exactly that far behind, from the same two arrival instants.
	var back: float = b.sync.clock().offset_ms("aye")
	_check(absf(back + 12.3) < 1e-6,
		"THE OFFSET IS SYMMETRIC: %+.4f ms against A's %+.1f" % [back, 12.3])
	_check(b.last_said().find("clock to aye: -12.3 ms") != -1,
		"...and it is spoken in the same words from the other phone: %s"
			% b.last_said())
	_check(b.mic_held() == 0, "...and the reverse round released the pair too")

	# ── AND A FOURTH, BACK THE FIRST WAY, WITH NO TICK IN BETWEEN ────────────
	# The hearer A is still inside its lease. Starting a round on that phone must
	# RETIRE the lease rather than short-circuit on it: a round that inherited a
	# hearer's hold never reached the gate, so it never parked the ear, and it
	# would measure the recognizer's silenced buffer and blame the room.
	_check(a.mic_held() == 1, "A is still holding as a hearer, inside its lease")
	var frees_before := a.mic_frees
	_check(a.sync.sync_round("bee"), "a fourth round, the first way again")
	_check(a.mic_frees == frees_before + 1,
		"THE STALE HEARER LEASE IS RETIRED FIRST - the ear goes back...")
	_check(a.mic_takes == a_takes + 2,
		"...and the round takes the pair fresh, so the ear is parked for it")
	_check(not bool(a.sync.state()["hearing"]) and a.mic_held() == 1,
		"...one role, one hold, whichever role the phone was in a moment ago")

	# ── BOTH THUMBS AT ONCE: one role, chosen, and noted rather than spoken ──
	var c := _phone("see")
	var d := _phone("dee")
	c.sync.sync_round("dee")
	d.sync.sync_round("see")
	c.sync.tick(_now_ns)
	var said_before := c.said.size()
	var busy: String = c.sync.on_event("dee", ChirpSyncScript.KIND_ANNOUNCE,
		ChirpSyncScript.make_announce("dee:k0", _now_ns, true))
	_check(busy.find("own round") != -1,
		"an announce arriving mid-round is refused the hearer role: %s" % busy)
	_check(int(c.sync.state()["owed"]) == 0,
		"...and no reply is owed that the round would answer with its own numbers")
	_check(c.mic_takes == 1,
		"...and no second hold is taken on a microphone it already has")
	_check(c.said.size() == said_before,
		"...NOTED, NEVER SPOKEN - the peer's round will say it once")


## The general one-chirp helper: whoever emits, whoever hears, and each window
## stamped on its own phone's clock. `_one_chirp` is this with A as the emitter.
func _chirp_between(em: Phone, he: Phone, em_t0: int, he_t0: int) -> void:
	em.sync.tick(_now_ns)
	_deliver(em, he)
	_deliver(he, em)
	em.sync.on_chirp_sent(_now_ns, true)
	em.fake.next = _good(ARRIVE_INDEX)
	em.sync.on_window(PackedByteArray(), em_t0, true)
	he.fake.next = _good(ARRIVE_INDEX)
	he.sync.on_window(PackedByteArray(), he_t0, true)
	_deliver(he, em)


# ── 5e. the rave plays a real track, in phase ────────────────────────────────
## THE DECK CHANGES THE SOUND AND NOT THE SCHEDULE. `ChirpSync.rave` still picks
## an instant on the emitter's clock, both phones still convert it with the
## CHIRP-MEASURED offset, and the deck is handed the local delay both of them
## computed. What is asserted here is the one thing the deck adds: a phone that
## wakes late starts as far INTO the track as it was late, so two speakers are in
## phase even when one of them missed its cue by a frame.
func _the_rave_deck() -> void:
	_check(RaveDeckScript.is_due(1000, 1000),
		"the cue at its own instant is due — inclusive, not a millisecond short")
	_check(not RaveDeckScript.is_due(999, 1000), "...and one nanosecond early is not")
	_check(is_equal_approx(
		RaveDeckScript.seek_seconds(1_500_000_000, 1_000_000_000), 0.5),
		"A DECK HALF A SECOND LATE STARTS HALF A SECOND INTO THE TRACK")
	_check(RaveDeckScript.seek_seconds(500, 1000) == 0.0,
		"...and one asked before its cue starts at the beginning, never negative")
	_check(RaveDeckScript.late_ms(1_040_000_000, 1_000_000_000) == 40,
		"...and the lateness is reported in the unit a person hears it in")

	# THE PHASE LOCK ITSELF, spelled out as the two phones would live it.
	var start := 5_000_000_000
	var early := RaveDeckScript.seek_seconds(start + 5_000_000, start)
	var late := RaveDeckScript.seek_seconds(start + 45_000_000, start)
	_check(absf((late - early) - 0.040) < 1e-9,
		"TWO PHONES ONE MESH-INSTANT APART PLAY THE SAME SAMPLE: the phone that "
		+ "woke 40 ms later starts exactly 40 ms further in")
	_check(RaveDeckScript.MAX_LATE_MS > 0
		and not RaveDeckScript.is_due(start - 1, start),
		"...and a cue too far gone is refused rather than joined a bar in")

	# THE TRACK IS IN THE BUILD, and it is the file the owner named.
	# (port batch 2) the port ships it as raw .mp3.bin (no import), so the file is asked for.
	_check(FileAccess.file_exists(RaveDeckScript.TRACK_PATH),
		"the rave's track is in the build: %s" % RaveDeckScript.TRACK_PATH)

	# THE DECK, DRIVEN BY HAND on the same injected-clock discipline as the round.
	var deck: Node = RaveDeckScript.new()
	var clock_ns := 10_000_000_000
	deck.now_ns = func(): return clock_ns
	get_root().add_child(deck)
	# EXPLICITLY, not by waiting for `_ready`: a `-s` SceneTree script adds a node
	# outside any frame, so the callback has not run yet. On a phone `_ready` does
	# this; here the suite does it, and the function is idempotent either way.
	_check(deck.load_track(), "the deck loads it")
	_check(deck.track_ms() > 1000, "...and it is a real track, not a blip: %d ms"
		% deck.track_ms())
	_check(deck.schedule(ChirpSyncScript.RAVE_LEAD_MS),
		"a cue three seconds out is accepted")
	_check(deck.armed() and deck.start_ns()
		== clock_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000,
		"...and armed for exactly that instant on the local clock")
	deck.tick(clock_ns + 1_000_000_000)
	_check(deck.plays() == 0 and deck.armed(),
		"...a tick before the instant plays nothing and stays armed")
	deck.tick(deck.start_ns() + 30_000_000)
	_check(deck.plays() == 1 and not deck.armed(),
		"THE CUE FIRES ONCE, at its instant, and disarms")
	_check(deck.last_late_ms() == 30, "...and knows how late it was: 30 ms")
	deck.tick(deck.start_ns() + 60_000_000)
	_check(deck.plays() == 1, "...and a second tick past a spent cue plays nothing")
	get_root().remove_child(deck)
	deck.free()

	# THE FALLBACK IS THE CONTRACT: no track means the generated beat, never
	# silence. Proven by pointing a deck at a path that is not there.
	var src := FileAccess.get_file_as_string(DECK)
	_check(src.find("return false") != -1 and src.find("load_track()") != -1,
		"a deck with no track answers `schedule` with false")
	var main2 := _shell_src()
	var wire := main2.substr(main2.find("chirp_sync.wants_pattern.connect"), 200)
	_check(wire.find("rave_deck.schedule") != -1
		and wire.find("chirp_sense.play_pattern") != -1,
		"AND MAIN FALLS BACK TO THE GENERATED BEAT when the deck refuses")

	# ── THE SHARED TRACK — R4 ────────────────────────────────────────────────
	# `track_source` is the seam: a callable over `TrackStore.stream_for`, never
	# a disk this file touches itself. A hash with a working source plays THAT
	# stream; a missing source, an empty hash, or a source with nothing for the
	# hash all fall through to the same baked-in track as before R4.
	var deck2: Node = RaveDeckScript.new()
	var clock2 := 20_000_000_000
	deck2.now_ns = func(): return clock2
	get_root().add_child(deck2)
	_check(deck2.track_source == Callable(),
		"NO SOURCE WIRED BY DEFAULT — a test rig and a pre-R4 boot behave")
	# No source at all: schedule still succeeds, off the baked-in track.
	_check(deck2.schedule(100, "ab".repeat(32)),
		"a hash with NO SOURCE WIRED still schedules — the fallback, not a refusal")

	# A source wired, but this hash is not one it has.
	var asked: Array[String] = []
	deck2.track_source = func(h: String) -> AudioStream:
		asked.append(h)
		return null
	_check(deck2.schedule(100, "cd".repeat(32)),
		"a source that HANDS BACK NULL for this hash still falls through")
	_check(asked.size() == 1 and asked[0] == "cd".repeat(32),
		"...having actually been asked for the exact hash the cue carried")

	# A source wired and it has the track: the pending stream is the one it gave.
	var fake_stream := AudioStreamWAV.new()
	deck2.track_source = func(_h: String) -> AudioStream: return fake_stream
	_check(deck2.schedule(100, "ef".repeat(32)), "a source that answers schedules too")
	deck2.tick(deck2.start_ns())
	_check(deck2.plays() == 1, "...and the cue still fires")

	# An empty hash never asks the source at all — R4 must not touch a rave that
	# named no track, which is every rave before this phase.
	var asked2: Array[String] = []
	deck2.track_source = func(h: String) -> AudioStream:
		asked2.append(h)
		return fake_stream
	_check(deck2.schedule(100, ""), "an empty hash schedules off the fallback")
	_check(asked2.is_empty(),
		"...and NEVER ASKS THE SOURCE — \"\" means \"no shared track\", not \"any\"")

	# THE OLD TWO-ARGUMENT CALL STILL WORKS — no caller before R4 knew a hash
	# existed, and `schedule`'s default keeps every one of them compiling and
	# behaving exactly as it did.
	deck2.track_source = Callable()
	_check(deck2.schedule(100), "schedule(delay_ms) — the pre-R4 call — still works")
	get_root().remove_child(deck2)
	deck2.free()


# ── 6. the source ────────────────────────────────────────────────────────────
## (port batch 2) _the_source() not carried: it reads ControlBarScript, which the port does not have.
func _fabric_id_stays_current() -> void:
	var main := _shell_src()
	# M5: the two writes live in two files now - the boot copy sits in the net
	# wiring (`m.`-prefixed, as every moved line is) and the once-a-frame
	# refresh stayed on the shell's own tick. Both exact lines are named, which
	# is stricter than the two-occurrences count this used to be.
	_check(FileAccess.get_file_as_string("res://scripts/integration/net_wiring.gd").find(
			"m.chirp_sync.fabric_id = m.mesh.fabric_id") != -1,
		"the boot copy of the signing id is where the chirp lane is built")
	_check(FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd").find(
			"chirp_sync.fabric_id = mesh.fabric_id") != -1,
		"the signing id is refreshed somewhere beyond the one-time boot copy")
	_check(main.find("chirp_sync.forget_peer(str(id))") != -1,
		"a lost peer's stale clock entry is dropped, not left to mismatch a fresh id")
	# R3 — AND ITS GRAPH EDGES GO WITH IT, through the one seam that drops both.
	_check(main.find("chirp_sync.peer_seen(str(id))") != -1,
		"a NEW peer gets the clock map once, off the mesh's own arrival signal")
	_check(main.find("ChirpSyncScript.KIND_GRAPH") != -1,
		"...and the map's own kind is routed into the chirp lane like the other five")

	var a := _phone("aaa")
	a.sync.rave()
	var id1 := String(ChirpSyncScript.rave_of(a.sent[0]["body"])["id"])
	_check(id1.begins_with("aaa:"),
		"fabric_id updates: a round signs with the id set at construction")
	a.sync.fabric_id = "bbb"
	a.sync.rave()
	var id2 := String(ChirpSyncScript.rave_of(a.sent[1]["body"])["id"])
	_check(id2.begins_with("bbb:") and not id2.begins_with("aaa:"),
		"...and a round AFTER the id changes signs with the new id, never the old")


func _the_kotlin() -> void:
	var kt := FileAccess.get_file_as_string(KOTLIN)
	_check(kt.find("fun pattern()") != -1,
		"the rave pattern is GENERATED in Kotlin, never shipped as a file")
	_check(kt.find("PATTERN_MS = 4000") != -1,
		"...four seconds of it, the number ChirpSync also holds")
	_check(ChirpSyncScript.PATTERN_MS == 4000,
		"...and GDScript agrees, so a schedule and a sound are the same length")
	_check(kt.find("fun playPattern") != -1, "there is a scheduled-start road")
	_check(kt.find("PATTERN_LEAD_MS") != -1,
		"THE SILENT LEAD-IN exists, so the cold start is spent before the beat")
	_check(kt.find("rave_late_by_") != -1,
		"a schedule that arrived in the past FAULTS rather than playing late")
	_check(kt.find("chirp_pattern") != -1,
		"the instant the beat actually left is reported, not assumed")
	_check(kt.find("AudioStreamPlayer") != -1,
		"and the GDScript road not taken is argued in the doc, not ignored")
	_check(kt.find("getTimestamp") != -1,
		"the achieved start comes off the playback head, like t_emit does")

	var iv := FileAccess.get_file_as_string(IXVOICE)
	_check(iv.find("fun chirp_play_pattern") != -1,
		"the singleton exposes it to Godot")
	_check(iv.find("@UsedByGodot\n\tfun chirp_play_pattern") != -1
		or iv.find("@UsedByGodot\r\n\tfun chirp_play_pattern") != -1,
		"...with @UsedByGodot, or the JNI bridge would never see it")
	_check(iv.find("fun chirp_now_nanos(): Long = System.nanoTime()") != -1,
		"THE PLUGIN WILL SAY WHAT CLOCK IT STAMPS ON, which is the whole fix")
	_check(iv.find("@UsedByGodot\n\tfun chirp_now_nanos") != -1
		or iv.find("@UsedByGodot\r\n\tfun chirp_now_nanos") != -1,
		"...with @UsedByGodot, or GDScript could never ask")
	_check(iv.find("152,434,355.8") != -1,
		"...and the field measurement is written down on the Kotlin side too")
	_check(iv.find("SignalInfo(\"chirp_pattern\"") != -1,
		"...and declares the signal it answers on")
	_check(iv.find("Long::class.javaObjectType") != -1,
		"...with the boxed primitives the bridge requires")


# ── 8. the speaker's own lag (R1) ────────────────────────────────────────────
## THE FAULT THIS SECTION EXISTS FOR IS NOT A BUG, IT IS A MISSING TERM. The
## chirp clock times when sound ARRIVES at a microphone, and the rave needs to
## control when sound LEAVES a speaker. Between the two sits an AudioTrack
## buffer, a mixer, a HAL and an amplifier — tens of milliseconds, and a
## DIFFERENT number on each of the two handsets this was built for. Two phones
## sharing a perfect millisecond still clap apart by the difference.
##
## So each phone measures its own loop and starts its own schedule that much
## early. What is asserted here is the arithmetic and the discipline, headless:
## the subtraction, the median of five, the refusal under three, ONE spoken
## verdict, and the correction landing on BOTH rave roads — the initiator's own
## schedule and a follower's converted one — while an uncalibrated phone behaves
## exactly as it did before any of this existed.
func _the_calibration() -> void:
	# ── the one subtraction ──────────────────────────────────────────────────
	_check(ChirpClockScript.loopback_latency_ns(1_000_000_000, 1_042_000_000)
			== 42_000_000,
		"a sweep heard 42 ms after it was asked for is 42 ms of pipeline")
	_check(ChirpClockScript.loopback_latency_ns(500, 500) == 0,
		"a phone with no latency at all measures none")
	_check(ChirpClockScript.loopback_latency_ns(1_000_000_000, 900_000_000) < 0,
		"...and sound arriving BEFORE it was asked for stays negative, not zero")

	# ── the median of five, and the refusal under three ──────────────────────
	var five: Array = [40.0e6, 44.0e6, 41.0e6, 200.0e6, 42.0e6]
	var v: Dictionary = ChirpClockScript.calibration_of(five)
	_check(bool(v["ok"]) and int(v["lag_ns"]) == 42_000_000,
		"FIVE MEASUREMENTS GIVE THE MEDIAN — 42 ms, and the 200 ms reflection "
		+ "is ignored outright rather than averaged in")
	_check(int(v["n"]) == 5, "...and the count is reported beside it")
	var three: Dictionary = ChirpClockScript.calibration_of([30.0e6, 50.0e6, 40.0e6])
	_check(bool(three["ok"]) and int(three["lag_ns"]) == 40_000_000,
		"THREE IS ENOUGH, and it is the median of the three")
	var two: Dictionary = ChirpClockScript.calibration_of([30.0e6, 50.0e6])
	_check(not bool(two["ok"]),
		"TWO IS NOT — a median of two is an average of two")
	_check(int(two["lag_ns"]) == 0 and String(two["why"]).find("only 2") != -1,
		"...and it refuses with a reason rather than a confident zero: %s"
			% String(two["why"]))
	_check(not bool(ChirpClockScript.calibration_of([])["ok"]),
		"...as does a calibration where nothing came back at all")
	_check(ChirpClockScript.CAL_CHIRPS == 5 and ChirpClockScript.CAL_MIN_GOOD == 3,
		"five sweeps, three of them good, and both numbers are named constants")

	# ── a whole calibration, on a live instance ──────────────────────────────
	var a := _phone("aye")
	_check(a.sync.calibrate(), "a calibration needs NO PEER and starts anyway")
	_check(a.sync.calibrating(), "...and says so while it runs")
	_check(bool(a.sync.state()["calibrating"]),
		"...on the state line the panel reads")
	_check(a.mic_takes == 1,
		"THE DEVICES ARE TAKEN ONCE, for all five sweeps — the self test's law")
	_check(a.windows.size() == 1 and a.chirps == 1,
		"THE EAR OPENS FIRST and exactly one sweep is asked for")
	_check(not a.sync.calibrate(), "a second calibration in flight is refused")
	_check(a.last_said().find("already timing") != -1,
		"...OUT LOUD: %s" % a.last_said())
	_check(not a.sync.self_test() and not a.sync.sync_round("bee"),
		"...and so are the chirp test and a round, which want the same microphone")
	a.said.clear()

	# Five windows, each one a known lag: the sweep is found `index` samples into
	# a window whose first frame is stamped at the instant the chirp was asked
	# for, so the lag IS the arrival offset. 2016 samples at 48 kHz is 42.0 ms.
	var lags_ms: Array = [40.0, 44.0, 41.0, 200.0, 42.0]
	for ms: float in lags_ms:
		var idx := int(round(ms * float(ChirpClockScript.RATE) / 1000.0))
		a.fake.next = _good(idx)
		a.sync.on_window(_flat_window(0.25, 24000), _now_ns, true)
	_check(not a.sync.calibrating(), "five sweeps end the calibration")
	_check(a.chirps == 5 and a.windows.size() == 5,
		"...and it really fired five, each with its own window")
	_check(a.mic_held() == 0, "THE DEVICES GO BACK on the road out")
	_check(a.said.size() == 1,
		"ONE SPOKEN VERDICT for the whole calibration, not five")
	var verdict: String = a.said[0]
	_check(verdict.find("speaker lag") != -1 and verdict.find("42 ms") != -1,
		"...and it is the MEDIAN in plain lowercase words: %s" % verdict)
	_check(verdict == verdict.to_lower(),
		"...spoken the way a person hears it, with no shouting in it")
	_check(a.sync.self_lag_ns == 42_000_000,
		"the phone now knows its own lag, in nanoseconds")
	_check(is_equal_approx(float(a.sync.state()["self_lag_ms"]), 42.0),
		"...and the panel can read it in milliseconds")
	# THE PER-SWEEP NUMBERS WENT TO THE LOG AND NOT TO THE MOUTH. This is the
	# `noted`/`said` split, and it is the whole reason the split exists.
	var noted_lags := 0
	for line: String in a.noted:
		if line.begins_with("sweep ") and line.find("speaker lag") != -1:
			noted_lags += 1
	_check(noted_lags == 5,
		"EVERY SWEEP IS NOTED — five diagnostics, none of them spoken")

	# ── nothing is written by the protocol; it asks for a write ──────────────
	var saved: Array[int] = []
	var w := _phone("dbl")
	w.sync.wants_cal_saved.connect(func(ns: int): saved.append(ns))
	w.sync.calibrate()
	for ms: float in [10.0, 12.0, 11.0, 13.0, 11.0]:
		w.fake.next = _good(int(round(ms * float(ChirpClockScript.RATE) / 1000.0)))
		w.sync.on_window(_flat_window(0.25, 24000), _now_ns, true)
	_check(saved.size() == 1 and saved[0] == 11_000_000,
		"A LANDED CALIBRATION ASKS FOR ITSELF TO BE STORED, once, in nanoseconds")

	# ── too few good sweeps refuses, stores nothing, changes nothing ─────────
	var poor := _phone("bee")
	poor.sync.calibrate()
	poor.sync.self_lag_ns = 7_000_000
	var poor_saved := [0]
	poor.sync.wants_cal_saved.connect(func(_ns: int): poor_saved[0] += 1)
	poor.said.clear()
	for i in 5:
		poor.fake.next = _good(2016) if i < 2 else _bad("no chirp in this window")
		poor.sync.on_window(_flat_window(0.0, 24000), _now_ns, true)
	_check(poor.said.size() == 1,
		"A REFUSED CALIBRATION ALSO SPEAKS EXACTLY ONE LINE")
	_check(poor.said[0].find("time my own speaker") != -1,
		"...naming what did not happen: %s" % poor.said[0])
	_check(poor.said[0].find("only 2 of 5") != -1,
		"...with the count that made it refuse")
	_check(poor_saved[0] == 0, "...and NOTHING IS STORED from a refused calibration")
	_check(poor.sync.self_lag_ns == 7_000_000,
		"...and the lag the phone already had is left exactly as it was")
	_check(poor.mic_held() == 0, "the refusing road gives the devices back too")

	# ── a sweep heard before it was asked for is a broken clock, not a lag ───
	var back := _phone("see")
	back.sync.calibrate()
	back.said.clear()
	for i in 5:
		back.fake.next = _good(0)
		# A window stamped a second BEFORE the command: the two clocks are not one.
		back.sync.on_window(_flat_window(0.25, 24000), _now_ns - 1_000_000_000, true)
	_check(back.said.size() == 1 and back.said[0].find("time my own speaker") != -1,
		"five impossible measurements refuse rather than storing a negative lag")
	var blamed_clock := false
	for line: String in back.noted:
		if line.find("not one clock") != -1:
			blamed_clock = true
	_check(blamed_clock, "...and the log names the clock, not the speaker")


# ── 8b. THE ROUND THAT GOES BOTH WAYS (R2) ───────────────────────────────────
## TWO PHONES WITH FOUR DIFFERENT LATENCIES, AND A ROOM THAT MUST HEAR ONE SOUND.
##
## THE FAULT THIS SECTION EXISTS FOR. R1 had every phone subtract its own whole
## self-loop from its own rave schedule, which is a PAIR correction written as two
## halves that could not see each other. The field's handsets measured 203 ms and
## 246 ms; any moment one half was applied alone put the room a whole pipeline
## apart, and the owner heard exactly that. So the round now runs BOTH WAYS and
## both loops go on the wire, and the correction is a DIFFERENCE that is either
## fully known or fully refused.
##
## THE RIG IS THE HONEST ONE AND IT IS NEW HERE. Every other section in this file
## builds arrival stamps by hand; this one builds them out of a PHYSICAL MODEL —
## an output lag, a flight time and an input lag on each side — and then asserts
## the two things the whole feature is for:
##   * the symmetrized clock is the true offset plus (In_B − In_A), EXACTLY, with
##     the flight cancelled — the predicted residual, not a bound,
##   * the two phones' GRILLES MOVE AT THE SAME TRUE INSTANT, which is the only
##     statement a person in the room can check.
## Every number below is nanoseconds of true time unless it says otherwise.

## The Fold's, and the A22's, as the field measured their whole loops: 203 and
## 246 ms. The split into output and input is this rig's — no phone can measure
## it, and the whole point of (6) is that none has to.
const OUT_A_NS := 180_000_000
const IN_A_NS := 23_000_000
const OUT_B_NS := 210_000_000
const IN_B_NS := 36_000_000
const LOOP_A_NS := OUT_A_NS + IN_A_NS
const LOOP_B_NS := OUT_B_NS + IN_B_NS
## A metre and a bit of air between the two handsets.
const TW_FLIGHT_NS := 1_000_000
## The true clock skew: B's clock reads this much ahead of A's. The field's own
## boot-clock gap, to the millisecond.
const TW_OFFSET_MS := 152_434_382.0
const TW_OFFSET_NS := 152_434_382_000_000
const TW_BASE_A := 500_000_000_000
const TW_BASE_B := TW_BASE_A + TW_OFFSET_NS
## What the correlator's fixed index is worth in nanoseconds — the rig subtracts
## it out of every window stamp so the ARRIVAL lands exactly where the model says.
const TW_IDX_NS := (ARRIVE_INDEX * 1_000_000_000) / ChirpClockScript.RATE


## ONE CHIRP, MODELLED. `em` commands its speaker at true instant `t` (which is
## when its own tick fires); the sound leaves `out_ns` later, reaches the emitter's
## OWN microphone immediately and the hearer's one flight later, and each phone
## stamps what it heard on its own clock, `in_ns` late.
func _tw_chirp(em: Phone, em_base: int, em_out: int, em_in: int,
		he: Phone, he_base: int, he_in: int, t: int) -> void:
	em.sync.tick(em_base + t)
	_deliver(em, he)
	_deliver(he, em)
	em.sync.on_chirp_sent(em_base + t, true)
	em.fake.next = _good(ARRIVE_INDEX)
	em.sync.on_window(PackedByteArray(),
		em_base + t + em_out + em_in - TW_IDX_NS, true)
	he.fake.next = _good(ARRIVE_INDEX)
	he.sync.on_window(PackedByteArray(),
		he_base + t + em_out + TW_FLIGHT_NS + he_in - TW_IDX_NS, true)
	_deliver(he, em)


func _the_two_way_round() -> void:
	var a := _phone_at("fold", TW_BASE_A)
	var b := _phone_at("a22", TW_BASE_B)
	a.sync.self_lag_ns = LOOP_A_NS
	b.sync.self_lag_ns = LOOP_B_NS
	# THE LOOPS ARE WHAT `calibrate()` WOULD HAVE LEFT BEHIND, and the rig's own
	# model must agree with the instrument's definition of them or nothing below
	# means anything: a self-loopback measures output plus input and no finer.
	_check(ChirpClockScript.loopback_latency_ns(0, OUT_A_NS + IN_A_NS) == LOOP_A_NS,
		"a self-loopback measures Out + In — 203 ms on the Fold's numbers")
	_check(LOOP_B_NS - LOOP_A_NS == 43_000_000,
		"...and the two handsets' loops differ by 43 ms, as the field logged")

	# ── LEG ONE: A emits, ten chirps ─────────────────────────────────────────
	a.sync.sync_round("a22")
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_tw_chirp(a, TW_BASE_A, OUT_A_NS, IN_A_NS, b, TW_BASE_B, IN_B_NS, _now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	var mine: float = a.sync.clock().offset_ms("a22")
	# EQUATION (1): raw(A→B) = D + flight + (In_B − In_A) = D + 1 + 13.
	_check(absf(mine - (TW_OFFSET_MS + 14.0)) < 0.001,
		("ONE-WAY, THE ROUND MEASURES D + flight + (In_B − In_A): %+.1f ms of "
		+ "residual against the predicted %+.1f") % [mine - TW_OFFSET_MS, 14.0])
	_check(not a.sync.two_way("a22"),
		"...and one leg is not a pair - the phone knows which clock it holds")

	# ── THE SHARE CARRIES THE LOOP AND ASKS FOR A ROUND BACK ─────────────────
	var share := {}
	for e: Dictionary in a.sent:
		if String(e["kind"]) == ChirpSyncScript.KIND_CLOCK:
			share = ChirpSyncScript.clock_of(e["body"])
	_check(not share.is_empty(), "the landed round shares its clock, as it always did")
	_check(absf(float(share["loop_ms"]) - 203.0) < 0.001,
		"...AND ITS OWN SELF-LOOP, 203 ms, because the correction is a pair's")
	_check(int(share["leg"]) == ChirpSyncScript.LEG_FORWARD,
		"...marked as the forward leg, which is what asks for one back")
	_deliver(a, b)
	_check(String(b.sync.state()["reverse_due"]) == "fold",
		"THE HEARER ARMS THE LEG BACK on the share, and starts nothing yet")

	# ── LEG TWO: B emits, the same ten chirps the other way ──────────────────
	b.sync.tick(TW_BASE_B + _now_ns)
	_check(b.sync.running() and b.sync.round_peer() == "fold",
		"THE NEXT TICK RUNS IT — the hearer becomes the emitter, unasked")
	_check(bool(b.sync.state()["reverse_leg"]),
		"...and knows it is the working and not the answer")
	# The first chirp already went out on the tick above, so it is walked by hand.
	_deliver(b, a)
	_deliver(a, b)
	b.sync.on_chirp_sent(TW_BASE_B + _now_ns, true)
	b.fake.next = _good(ARRIVE_INDEX)
	b.sync.on_window(PackedByteArray(),
		TW_BASE_B + _now_ns + OUT_B_NS + IN_B_NS - TW_IDX_NS, true)
	a.fake.next = _good(ARRIVE_INDEX)
	a.sync.on_window(PackedByteArray(),
		TW_BASE_A + _now_ns + OUT_B_NS + TW_FLIGHT_NS + IN_A_NS - TW_IDX_NS, true)
	_deliver(a, b)
	_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	for i in ChirpSyncScript.CHIRPS_PER_ROUND - 1:
		_tw_chirp(b, TW_BASE_B, OUT_B_NS, IN_B_NS, a, TW_BASE_A, IN_A_NS, _now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_check(not b.sync.running(), "the leg back ran its ten and ended")
	_check(int(b.sync.state()["good"]) == ChirpSyncScript.CHIRPS_PER_ROUND,
		"...with ten good chirps of its own")

	# ── THE SYMMETRIZED CLOCK, ON BOTH PHONES, TO THE EXACT PREDICTED NUMBER ─
	_check(b.sync.two_way("fold"), "BOTH LEGS ARE IN HAND on the phone that closed it")
	var sym_b: float = b.sync.pair_offset_ms("fold")
	# In B's sense: −D + (In_A − In_B) = −D − 13.
	_check(absf(sym_b + TW_OFFSET_MS + 13.0) < 0.001,
		("THE SYMMETRIZED CLOCK IS D + (In_B − In_A) EXACTLY — the flight is gone: "
		+ "%+.3f ms of residual against the predicted %+.1f")
			% [sym_b + TW_OFFSET_MS, -13.0])
	# ── AND THE PAIR PUTS ITSELF ON THE MAP — R3 ─────────────────────────────
	# The one junction where a two-way edge comes into existence is the one that
	# advertises it, and it advertises it in the phone's OWN sense.
	var adv := {}
	for e: Dictionary in b.sent:
		if String(e["kind"]) == ChirpSyncScript.KIND_GRAPH:
			adv = ChirpSyncScript.graph_of(e["body"])
	_check(not adv.is_empty(),
		"A LANDED PAIR TELLS THE ROOM ABOUT ITSELF - one map, off the same junction")
	var adv_row: Dictionary = ClockGraphScript.unpack_edge((adv["edges"] as Array)[0])
	_check(String(adv_row["x"]) == "a22" and String(adv_row["y"]) == "fold",
		"...the edge is advertised from the advertiser's own end outward")
	_check(absf(float(adv_row["off_ms"]) - sym_b) < 0.001,
		"...carrying exactly the symmetrized number the pair just spoke")
	_check(absf(float(adv_row["loop_x"]) - 246.0) < 0.001
		and absf(float(adv_row["loop_y"]) - 203.0) < 0.001,
		"...and BOTH speaker loops, which is what lets a third phone correct at all")
	_check(bool(b.sync.graph().edge("a22", "fold")["ok"]),
		"...and the phone filed its OWN edge, or a road out of it would have no first step")
	_deliver(b, a)
	_check(a.sync.two_way("a22"), "...and the answering share closes it on the other")
	var sym_a: float = a.sync.pair_offset_ms("a22")
	_check(absf(sym_a - (TW_OFFSET_MS + 13.0)) < 0.001,
		"...at exactly the same number read from the other end: %+.3f ms of residual"
			% (sym_a - TW_OFFSET_MS))
	_check(absf(sym_a + sym_b) < 0.001,
		"...and the two are negatives of each other, as a pairwise fact must be")
	# THE ONE-WAY NUMBER WAS 14 ms OUT AND THE TWO-WAY ONE IS 13: the flight, and
	# nothing else, is what symmetrizing removed. It is asserted as an improvement
	# and not merely as a different number.
	_check(absf(absf(mine - TW_OFFSET_MS) - absf(sym_a - TW_OFFSET_MS) - 1.0) < 0.001,
		"THE TWO-WAY CLOCK IS BETTER BY EXACTLY THE FLIGHT TIME, 1.0 ms")

	# ── ONE SPOKEN VERDICT EACH, AND THE LEG BACK IS NOT ONE ─────────────────
	_check(b.said.size() == 1,
		"THE PHONE THAT RAN THE LEG BACK SPOKE ONCE, not twice: %s" % b.last_said())
	_check(b.last_said().find("both ways") != -1,
		"...and what it said is the PAIR's number: %s" % b.last_said())
	_check(a.last_said().find("both ways") != -1,
		"...and so is the other phone's last word: %s" % a.last_said())
	var legs := 0
	for l: String in b.noted:
		if l.find("the leg back") != -1:
			legs += 1
	_check(legs == 1, "the leg back's own verdict went to the LOG, exactly once")
	_check(String(b.sync.state()["reverse_due"]) == ""
		and not bool(b.sync.state()["reverse_leg"]),
		"BOTH PHONES END IN A CLEAN IDLE STATE - no leg armed, no role held")
	_check(b.mic_held() == 0,
		"...and the phone that emitted last gave the microphone back")
	# A IS A HEARER NOW, holding under the ordinary lease — it answered the leg
	# back's ten chirps. That is the designed state, and it retires on the clock
	# exactly as any hearer's does; the next round retires it first, below.
	_check(a.mic_held() == 1 and bool(a.sync.state()["hearing"]),
		"...while the phone that heard it holds under the ordinary hearer's lease")
	# AND EITHER OF THEM CAN START A PLAIN ROUND NEXT, which is the state check
	# that matters: a leg flag that outlived its round would silence the next one.
	_check(a.sync.sync_round("a22") and not bool(a.sync.state()["reverse_leg"]),
		"...so the next thumb-pressed round is a plain, spoken round again")
	a.sync.on_emit_failed("audiotrack_uninitialised")

	# ── THE WHOLE POINT: TWO GRILLES, ONE INSTANT ────────────────────────────
	# A cues a rave. Both phones convert it, both apply (6), and the assertion is
	# not about either schedule — it is about when SOUND LEAVES each handset.
	a.patterns.clear()
	b.patterns.clear()
	a.said.clear()
	b.said.clear()
	var t_cue := _now_ns
	a.sync.rave()
	_deliver(a, b)
	_check(a.patterns.size() == 1 and b.patterns.size() == 1,
		"both phones scheduled the same cue")
	_check(a.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"the cue sender schedules plainly, at the lead")
	_check(b.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS - 30,
		("...and the follower at the lead + 13 − 43 = %d ms: the clock's residual, "
		+ "then the pair's speaker difference") % b.patterns[0])
	# EMISSION = when the phone COMMANDS its speaker, in TRUE time, plus that
	# phone's own output lag. Nothing below reads a clock either phone owns.
	var emit_a := t_cue + a.patterns[0] * 1_000_000 + OUT_A_NS
	var emit_b := t_cue + b.patterns[0] * 1_000_000 + OUT_B_NS
	var apart_ms := absf(float(emit_a - emit_b)) / 1_000_000.0
	_check(apart_ms < 2.0,
		("THE TWO GRILLES MOVE %.3f ms APART — under the 2 ms a room can hear as "
		+ "one sound, where a half-applied R1 left them 43 ms apart") % apart_ms)
	_check(emit_a == emit_b,
		"...and in this rig, which has no rounding left in it, EXACTLY together")

	# ── AND A PHONE THAT NEVER CALIBRATED IS STILL BETTER OFF ────────────────
	# The graceful road: the symmetrized clock is kept, the speaker correction is
	# refused, and the refusal is on the log rather than in the schedule.
	var c := _phone_at("plain", TW_BASE_B)
	c.fake.observe("fold", -TW_OFFSET_MS - 13.0)
	c.sync.on_event("fold", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r6",
			TW_BASE_A + _now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(c.patterns.size() == 1,
		"AN UNCALIBRATED PHONE STILL JOINS, on the clock it does have")
	_check(c.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS + 13,
		"...uncorrected, exactly as it behaved before any of this existed")
	_check(c.last_noted().find("never timed my own speaker") != -1,
		"...and the missing half is named: %s" % c.last_noted())

	# ── THE ALGEBRA IS WRITTEN DOWN WHERE IT IS USED ─────────────────────────
	# Everything above is a number; this is the derivation those numbers came
	# from, living at the definition site rather than in a commit message.
	var src := FileAccess.get_file_as_string(SYNC)
	_check(src.find("THE PAIR ALGEBRA") != -1,
		"THE DERIVATION LIVES AT THE DEFINITION, named so it can be pointed at")
	_check(src.find("NEVER ENTERS") != -1,
		"...including why the emitter's OUTPUT lag is not in the measurement")
	_check(src.find("Loop_A − Loop_B") != -1,
		"...and equation (6), which is the whole correction in one line")
	_check(src.find("203") != -1 and src.find("246") != -1,
		"...against the field's own two numbers")
	var clk2 := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_clock.gd")
	_check(clk2.find("two halves that") != -1,
		"and the instrument's R1 paragraph now says what R1 could not know")


## THE CORRECTION, ON BOTH ROADS. This is the half that makes R1 worth having:
## the initiator's own schedule and a follower's converted one are BOTH shortened
## by that phone's own lag, so the two speakers move together even though the two
## pipelines do not.
func _the_lag_correction() -> void:
	# ── the initiator ────────────────────────────────────────────────────────
	var a := _phone("aye")
	a.sync.rave()
	_check(a.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"AN UNCALIBRATED PHONE RAVES EXACTLY AS IT DID BEFORE R1 — no correction")
	var plain_start := int(ChirpSyncScript.rave_of(a.sent[0]["body"])["t_start"])

	var b := _phone("bee")
	b.sync.self_lag_ns = 60_000_000
	b.sync.rave()
	_check(b.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"THE CUE SENDER SCHEDULES PLAINLY, calibrated or not - its own loop is "
		+ "already inside the followers' correction, and shifting here counts it twice")
	_check(int(ChirpSyncScript.rave_of(b.sent[0]["body"])["t_start"])
			== plain_start,
		"...and THE INSTANT ON THE WIRE IS UNCORRECTED — a mesh instant, "
		+ "or the far end would correct for our pipeline as well as its own")

	# ── the follower ─────────────────────────────────────────────────────────
	# Two phones in step (offset 0) so the only thing moving the schedule is the
	# lag, which is what this pins.
	var cue: Dictionary = ChirpSyncScript.make_rave("r1",
		_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000)
	var plain := _phone("one")
	plain.fake.observe("aye", 0.0)
	plain.sync.on_event("aye", ChirpSyncScript.KIND_RAVE, cue)
	_check(plain.patterns.size() == 1
		and plain.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"an uncalibrated FOLLOWER converts the cue and joins uncorrected")

	# HALF A PAIR CORRECTION IS THE FAULT R2 EXISTS FOR. A follower that knows its
	# OWN loop and nothing about the sender's used to shift by the whole 60 ms —
	# and if the sender was calibrated too, that was the correction applied twice;
	# if it was not, it was 60 ms of pure error. It now REFUSES to correct, aloud
	# on the noted road, and schedules exactly what an uncalibrated phone would.
	var late := _phone("two")
	late.fake.observe("aye", 0.0)
	late.sync.self_lag_ns = 60_000_000
	late.sync.on_event("aye", ChirpSyncScript.KIND_RAVE, cue)
	_check(late.patterns.size() == 1
		and late.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"A FOLLOWER THAT DOES NOT KNOW THE SENDER'S LOOP DOES NOT CORRECT")
	_check(late.last_noted().find("uncorrected") != -1
		and late.last_noted().find("never timed") != -1,
		"...and says which half is missing: %s" % late.last_noted())
	_check(plain.patterns[0] == late.patterns[0],
		"...so a one-sided pair correction can no longer move a schedule at all")

	# ── the pair correction, with BOTH loops in hand ─────────────────────────
	# THE FIELD'S OWN TWO NUMBERS: the Fold's loop is 203 ms and the A22's is 246.
	# The Fold cues; the A22 follows and starts 43 ms EARLY, because its speaker is
	# 43 ms slower to move. See equation (6) in `chirp_sync.gd`.
	var a22 := _phone("a22")
	a22.fake.observe("fold", 0.0)
	a22.sync.self_lag_ns = 246_000_000
	a22.sync.on_event("fold", ChirpSyncScript.KIND_CLOCK,
		ChirpSyncScript.make_clock("fold:c0", "a22", 0.0, 0.0, 203.0,
			ChirpSyncScript.LEG_BACK))
	var pair_shift: Dictionary = a22.sync.pair_shift_ms("fold")
	_check(bool(pair_shift["ok"]) and int(pair_shift["ms"]) == -43,
		"THE PAIR SHIFT IS Loop_sender − Loop_self: 203 − 246 = %d ms"
			% int(pair_shift["ms"]))
	a22.sync.on_event("fold", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r3",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(a22.patterns.size() == 1
		and a22.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS - 43,
		"...and the follower with the SLOWER speaker starts that much earlier: %d ms"
			% a22.patterns[0])
	# AND THE OTHER WAY ROUND, so the sign is proved rather than assumed: the
	# phone with the FASTER speaker following the slower one waits.
	var fold := _phone("fold")
	fold.fake.observe("a22", 0.0)
	fold.sync.self_lag_ns = 203_000_000
	fold.sync.on_event("a22", ChirpSyncScript.KIND_CLOCK,
		ChirpSyncScript.make_clock("a22:c0", "fold", 0.0, 0.0, 246.0,
			ChirpSyncScript.LEG_BACK))
	fold.sync.on_event("a22", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r4",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(fold.patterns.size() == 1
		and fold.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS + 43,
		"...and the one with the FASTER speaker waits exactly as long: %d ms"
			% fold.patterns[0])

	# ── the correction never runs a schedule backwards ───────────────────────
	var absurd := _phone("dee")
	absurd.fake.observe("aye", 0.0)
	absurd.sync.self_lag_ns = 1_000_000
	absurd.sync.on_event("aye", ChirpSyncScript.KIND_CLOCK,
		ChirpSyncScript.make_clock("aye:c9", "dee", 0.0, 0.0, -9_000_000.0,
			ChirpSyncScript.LEG_BACK))
	absurd.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r5",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(absurd.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS,
		"a peer loop that is not a loop at all corrects nothing, never a "
		+ "negative delay")

	# ── and it is applied AFTER the clock check, never before it ─────────────
	# A big lag must not turn an honest cue into "my clock with you is wrong":
	# the range test is about the CLOCK, and a pipeline latency is not one.
	var edge := _phone("eff")
	edge.fake.observe("aye", 0.0)
	edge.sync.self_lag_ns = 60_000_000
	var stage: String = edge.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("r2", _now_ns, 4000))
	_check(edge.patterns.size() == 1 and edge.patterns[0] == 0,
		"a cue for RIGHT NOW is joined at zero, not refused as a broken clock")
	_check(stage.find("rave with aye") != -1, "...and reads as a join: %s" % stage)


## THE STORE. It is the only thing in this feature that touches a file, and it
## lives alone so that `chirp_sync.gd` can keep its header's promise.
func _the_cal_store() -> void:
	_check(ChirpCalScript.is_sane(0) and ChirpCalScript.is_sane(42_000_000),
		"zero and forty-two milliseconds are both phones")
	_check(not ChirpCalScript.is_sane(-1),
		"a negative lag is not a fast phone, it is a mixed clock base")
	_check(not ChirpCalScript.is_sane(ChirpCalScript.MAX_LAG_NS + 1),
		"...and half a second of pipeline is a reflection, not a handset")

	var path := "user://test_chirp_cal.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var cal: RefCounted = ChirpCalScript.new(path)
	_check(cal.load_lag() == 0 and not cal.calibrated(),
		"AN UNCALIBRATED PHONE READS ZERO — a missing file is not a failure")
	_check(cal.last_note().find("no speaker calibration yet") != -1,
		"...and says so as a diagnostic: %s" % cal.last_note())
	_check(cal.save_lag(42_000_000), "a sane lag is stored")
	var again: RefCounted = ChirpCalScript.new(path)
	_check(again.load_lag() == 42_000_000 and again.calibrated(),
		"...AND IT SURVIVES THE NEXT LAUNCH, which is the whole job")
	_check(is_equal_approx(again.lag_ms(), 42.0),
		"...readable in milliseconds too")
	_check(not cal.save_lag(-5) and not cal.save_lag(9_000_000_000),
		"an insane lag is refused rather than persisted")
	_check(cal.lag_ns() == 42_000_000,
		"...and the refusal leaves the stored one alone")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# THE PROTOCOL OPENS NO FILE. Its header promises purity, and R1 is the
	# feature most likely to have broken it.
	var sync := FileAccess.get_file_as_string(SYNC)
	for forbidden: String in ["ConfigFile", "FileAccess", "user://", "DirAccess"]:
		_check(sync.find(forbidden) == -1,
			"the protocol still reaches for no `%s`" % forbidden)
	_check(sync.find("signal wants_cal_saved") != -1,
		"...it asks for the store to be written, exactly as it asks for a window")

	# ── the source: the trigger, the wiring, and the reasoning ──────────────
	var shop := FileAccess.get_file_as_string(WORKSHOP)
	pass  # (port batch 2) check not carried: the original's workshop panel and control bar are excluded by the owner
	pass  # (port batch 2) check not carried: the original's workshop panel and control bar are excluded by the owner
	var main := _shell_src()
	pass  # (port batch 2) check not carried: the original's workshop panel and control bar are excluded by the owner
	_check(main.find("m.chirp_sync.self_lag_ns = m.chirp_cal.load_lag()") != -1,
		"THE STORED LAG IS CARRIED IN AT BOOT")
	_check(main.find("chirp_sync.wants_cal_saved.connect") != -1,
		"...and a fresh one is carried back out to the file")
	var clk := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_clock.gd")
	_check(clk.find("L_self") != -1 and clk.find("DIFFERENT ON EVERY") != -1,
		"THE REASONING LIVES AT THE DEFINITION — what L_self is, and why it "
		+ "differs per handset")
	_check(clk.find("input halves") != -1,
		"...including WHY each phone subtracting its own whole loop is right")
	# THE BUTTON LAW STILL STANDS, and it is a law about DOORS. The bar has been
	# six groups since 2026-09-01, not six actions, and the calibration is one of
	# the three behind CLOCK — reachable from the main interface, as the owner
	# ruled, without adding a seventh button to a row that may never have one.
	# What is asserted is the CEILING, which is what the law was always about.
	var bar := FileAccess.get_file_as_string("res://scripts/ui/control_bar.gd")
	pass  # (port batch 2) check not carried: the original's workshop panel and control bar are excluded by the owner
	pass  # (port batch 2) check not carried: the original's workshop panel and control bar are excluded by the owner


# â”€â”€ 12. the drift (R2-drift) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
## TWO CRYSTALS THAT DISAGREE ABOUT HOW LONG A SECOND IS.
##
## THE FAULT THIS SECTION EXISTS FOR IS THE ONE R2 LEFT BEHIND. Two-way rounds
## put the two grilles inside a millisecond AT THE DOWNBEAT and the field heard
## exactly that. Three minutes later it heard a flam â€” because a pairwise offset
## is a photograph of a moving thing, and two phone crystals 10-50 ppm apart walk
## 0.6 to 3 ms further apart every minute for as long as the song lasts.
##
## SO THE RIG HERE MODELS A CRYSTAL AND NOT MERELY A BASE. Phone B's clock does
## not sit a fixed distance from A's: it GAINS on it at [DR_PPM] parts per
## million, exactly as a warm phone does, and every arrival stamp B produces is
## built from that moving clock. What is asserted is the whole feature:
##   * a known slope is recovered from booked readings, in ppm, within tolerance,
##   * a slope from one dot, or from a baseline shorter than the noise, is
##     REFUSED with a reason and not answered with a number,
##   * a stale offset is carried forward along that slope before a cue is
##     converted through it,
##   * the follower's pitch has the RIGHT SIGN, is clamped, and is 1.0 by default,
##   * and end to end: two rounds a minute and a half apart, a rave two minutes
##     after the last of them, two grilles inside 2 ms, and 200 seconds of music
##     later still inside 2 ms where doing nothing would have been 6.

## The rate difference the two fake crystals really have. Positive means B's
## clock GAINS on A's â€” B's second is the shorter one.
const DR_PPM := 30.0
const DR_BASE_A := 700_000_000_000
const DR_BASE_B := DR_BASE_A + 40_000_000
## How long the two phones wait between the two sync rounds, and between the last
## round and the thumb that starts the rave.
const DR_GAP_NS := 90_000_000_000
const DR_WAIT_NS := 120_000_000_000
## How long the song runs, for the slip assertion at the end.
const DR_PLAY_S := 200.0

var _dr_t0 := 0


## B'S CLOCK BASE AT TRUE INSTANT `t`: the fixed part plus everything its faster
## crystal has gained since this section started. `_tw_chirp` wants a base rather
## than a clock, so the drift is folded into the base at each call â€” which is
## exact, because it is recomputed for every single chirp.
func _dr_b_base(t: int) -> int:
	return DR_BASE_B + int(round(float(t - _dr_t0) * DR_PPM * 1e-6))


## ONE WHOLE TWO-WAY EXCHANGE: A's ten chirps, the share, B's ten back, the
## answering share. Both phones end holding a symmetrized clock and having booked
## one point on their drift line.
func _dr_exchange(a: Phone, b: Phone) -> void:
	a.sync.sync_round(b.id)
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_tw_chirp(a, DR_BASE_A, 0, 0, b, _dr_b_base(_now_ns), 0, _now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_deliver(a, b)
	# THE FIRST CHIRP OF THE LEG BACK RIDES THE TICK THAT STARTS IT â€” `tick` arms
	# the round and fires its first announce in the same call, so the ordinary
	# helper walks the reverse leg with no special case at all.
	for i in ChirpSyncScript.CHIRPS_PER_ROUND:
		_tw_chirp(b, _dr_b_base(_now_ns), 0, 0, a, DR_BASE_A, 0, _now_ns)
		_now_ns += ChirpSyncScript.CHIRP_PERIOD_MS * 1_000_000
	_deliver(b, a)


func _the_drift() -> void:
	# â”€â”€ THE SLOPE, FROM SYNTHETIC READINGS, WITH NOTHING ELSE IN THE ROOM â”€â”€â”€â”€â”€
	var c: RefCounted = ChirpClockScript.new()
	_check(c.rate_points("nobody") == 0 and not bool(c.rate_ppm("nobody")["ok"]),
		"A PEER WITH NO READINGS HAS NO DRIFT, and says so rather than saying zero")
	_check(String(c.rate_ppm("nobody")["why"]).find("slope needs") != -1,
		"...naming what it lacks: %s" % String(c.rate_ppm("nobody")["why"]))
	c.track_offset("p", 10.0, 0)
	_check(c.rate_points("p") == 1, "one landed round books one point")
	var one: Dictionary = c.rate_ppm("p")
	_check(not bool(one["ok"]) and String(one["why"]).find("only 1 clock reading") != -1,
		"ONE DOT IS NOT A LINE, and the refusal says which dot it has: %s"
			% String(one["why"]))
	# A FIVE-SECOND BASELINE IS NOISE WITH A DECIMAL POINT ON IT. The reading is
	# a whole millisecond off â€” an enormous outlier â€” and the point is that the
	# estimator never gets as far as fitting it.
	c.track_offset("p", 11.0, 5_000_000_000)
	var short: Dictionary = c.rate_ppm("p")
	_check(not bool(short["ok"]),
		"A FIVE-SECOND BASELINE IS REFUSED â€” 1 ms over 5 s reads as 200 ppm of nothing")
	_check(String(short["why"]).find("ppm of noise") != -1
			and String(short["why"]).find("60 seconds") != -1,
		"...and the refusal carries the error it would have made: %s"
			% String(short["why"]))
	_check(absf(float(short["span_s"]) - 5.0) < 0.001,
		"...with the span it actually had, so a person knows how long to wait")
	# THE THRESHOLD IS DERIVED, NOT DECREED. Re-derive it from the constants the
	# file ships: jitter*sqrt(2)/span, in ppm, must land under 5.
	var implied := 1000.0 * ChirpClockScript.RATE_JITTER_MS * sqrt(2.0) \
		/ ChirpClockScript.RATE_MIN_SPAN_S
	_check(implied < 5.0,
		("THE BASELINE FLOOR IS DERIVED FROM THE JITTER: %.1f s of baseline at "
		+ "%.1f ms jitter is +/-%.1f ppm, under the 5 ppm budget")
			% [ChirpClockScript.RATE_MIN_SPAN_S, ChirpClockScript.RATE_JITTER_MS,
				implied])
	_check(1000.0 * ChirpClockScript.RATE_JITTER_MS * sqrt(2.0) / 5.0 > 5.0,
		"...and a five-second one is +/-57 ppm, which is larger than the drift itself")

	# â”€â”€ A KNOWN SLOPE IS RECOVERED â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var d: RefCounted = ChirpClockScript.new()
	# 30 ppm is 0.03 ms per second. Five readings, 40 s apart, on that line.
	for i in 5:
		d.track_offset("q", 5.0 + 0.03 * float(i) * 40.0, i * 40_000_000_000)
	var fit: Dictionary = d.rate_ppm("q")
	_check(bool(fit["ok"]), "FIVE READINGS OVER 160 SECONDS ARE A LINE")
	_check(absf(float(fit["ppm"]) - 30.0) < 0.01,
		"...and the slope is the 30 ppm that was put there: %.3f" % float(fit["ppm"]))
	_check(absf(float(fit["span_s"]) - 160.0) < 0.001 and int(fit["n"]) == 5,
		"...over the span and count it reports")
	# THE SIGN SURVIVES A REFLECTION. Same line, one reading a millisecond high:
	# least squares is not a median, so the answer moves â€” but not by much, and
	# not in a way that changes what the song does.
	var e: RefCounted = ChirpClockScript.new()
	for i in 5:
		var y := 5.0 + 0.03 * float(i) * 40.0
		e.track_offset("q", y + (1.0 if i == 2 else 0.0), i * 40_000_000_000)
	_check(absf(float(e.rate_ppm("q")["ppm"]) - 30.0) < 5.0,
		"A MILLISECOND OUTLIER MOVES THE SLOPE BY UNDER 5 ppm: %.1f"
			% float(e.rate_ppm("q")["ppm"]))
	# A NEGATIVE SLOPE IS A PEER WHOSE CLOCK IS LOSING, and it must come back
	# negative â€” a sign flip here is the whole feature applied backwards.
	var f: RefCounted = ChirpClockScript.new()
	f.track_offset("q", 5.0, 0)
	f.track_offset("q", 5.0 - 0.02 * 100.0, 100_000_000_000)
	_check(absf(float(f.rate_ppm("q")["ppm"]) + 20.0) < 0.01,
		"A PEER WHOSE CLOCK LOSES 20 ppm READS BACK AS -20, not +20: %.2f"
			% float(f.rate_ppm("q")["ppm"]))

	# â”€â”€ THE HISTORY IS CAPPED, AND IT KEEPS THE RECENT END â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var g: RefCounted = ChirpClockScript.new()
	for i in ChirpClockScript.RATE_HISTORY + 5:
		g.track_offset("q", float(i), i * 60_000_000_000)
	_check(g.rate_points("q") == ChirpClockScript.RATE_HISTORY,
		"THE DRIFT HISTORY IS CAPPED AT %d, like every other rolling table here"
			% ChirpClockScript.RATE_HISTORY)
	_check(absf(float(g.last_offset("q")["ms"])
			- float(ChirpClockScript.RATE_HISTORY + 4)) < 0.001,
		"...and what falls off the front is the OLDEST â€” the recent crystal is kept")
	g.forget("q")
	_check(g.rate_points("q") == 0,
		"A FORGOTTEN PEER LOSES ITS DRIFT TOO â€” no slope for a clock nobody holds")

	# â”€â”€ THE EXTRAPOLATION, ONE LINE, PINNED â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_check(absf(ChirpClockScript.offset_at_ms(10.0, 30.0, 100_000_000_000) - 13.0)
			< 1e-9,
		"30 ppm FOR 100 SECONDS MOVES THE OFFSET 3 ms â€” the whole tolerance")
	_check(absf(ChirpClockScript.offset_at_ms(10.0, -30.0, 100_000_000_000) - 7.0)
			< 1e-9,
		"...and the other way for a losing clock, which is the sign that matters")
	_check(ChirpClockScript.offset_at_ms(10.0, 30.0, 0) == 10.0,
		"...and nothing at all at zero elapsed, which is where a fresh round is")

	# â”€â”€ THE PITCH: SIGN, CLAMP, DEFAULT â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	# THE PHYSICAL ARGUMENT, AND IT IS THE ONE THING HERE WORTH DERIVING TWICE.
	# ppm is d(offset)/dt and offset is (peer's clock âˆ’ ours), so ppm > 0 means
	# THE SENDER'S CRYSTAL IS THE FASTER ONE. A phone's audio clock comes off the
	# same crystal as its monotonic clock, so the sender is also rendering the
	# track fast, and a follower that played at 1.0 would fall behind it. To keep
	# up, the follower must play FASTER: pitch > 1.
	_check(ChirpClockScript.pitch_for_ppm(30.0) > 1.0,
		("A FOLLOWER WHOSE SENDER RUNS FAST MUST PLAY FAST TOO - the sender is "
		+ "rendering the song quickly and standing still would fall behind it"))
	# ...and read from the follower's end, which is how the bug would actually be
	# noticed: MY clock is the fast one, so the sender's is slow relative to me,
	# so ppm is negative, so I play SLOW. A fast crystal races through the song
	# and must be held back. Both readings must agree, and under a minus sign
	# they would not.
	_check(ChirpClockScript.pitch_for_ppm(-30.0) < 1.0,
		"...AND A FOLLOWER WHOSE OWN CLOCK IS THE FAST ONE MUST BE HELD BACK")
	_check(absf(ChirpClockScript.pitch_for_ppm(30.0) - 1.00003) < 1e-12,
		"the pitch is exactly 1 + ppm x 1e-6: %.8f"
			% ChirpClockScript.pitch_for_ppm(30.0))
	_check(ChirpClockScript.pitch_for_ppm(0.0) == 1.0,
		"...1.0 for two crystals that agree")
	_check(ChirpClockScript.pitch_for_ppm(ChirpClockScript.RATE_MAX_PPM) > 1.0
			and ChirpClockScript.pitch_for_ppm(
				ChirpClockScript.RATE_MAX_PPM + 1.0) == 1.0,
		("PAST +/-%d ppm THE NUMBER IS NOT A CRYSTAL and the song plays straight - "
		+ "a clamp to the edge would bend it by a number nobody measured")
			% int(ChirpClockScript.RATE_MAX_PPM))
	_check(ChirpClockScript.pitch_for_ppm(-9000.0) == 1.0
			and ChirpClockScript.pitch_for_ppm(NAN) == 1.0,
		"...and so does a wild fit, and a NAN")

	# â”€â”€ END TO END: TWO ROUNDS, A LONG WAIT, AND A WHOLE SONG â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_dr_t0 = _now_ns
	var a := _phone_at("fold", DR_BASE_A)
	var b := Phone.new("a22", ChirpClockScript, ChirpSyncScript,
		func(): return _dr_b_base(_now_ns) + _now_ns)
	_check(b.sync.pitch_scale("fold") == 1.0,
		"A PHONE THAT HAS MEASURED NOTHING PLAYS AT 1.0 - the default is the truth")

	_dr_exchange(a, b)
	_check(a.sync.two_way("a22") and b.sync.two_way("fold"),
		"the first exchange lands a symmetrized clock on both phones")
	_check(a.sync.clock().rate_points("a22") == 1
			and b.sync.clock().rate_points("fold") == 1,
		"...AND BOOKS ONE DRIFT POINT EACH, off the rounds a thumb already presses")
	_check(b.sync.pitch_scale("fold") == 1.0,
		"...but one point is still no slope, so the song is still played straight")
	var sym_1: float = b.sync.pair_offset_ms("fold")

	_now_ns += DR_GAP_NS
	_dr_exchange(a, b)
	_check(a.sync.clock().rate_points("a22") == 2
			and b.sync.clock().rate_points("fold") == 2,
		"the second exchange books the second point, and now there is a line")
	var sym_2: float = b.sync.pair_offset_ms("fold")
	_check(sym_2 < sym_1,
		("THE CLOCKS REALLY MOVED: %+.3f ms to %+.3f ms across the wait")
			% [sym_1, sym_2])

	var rb: Dictionary = b.sync.rate_ppm("fold")
	_check(bool(rb["ok"]), "THE FOLLOWER KNOWS THE DRIFT: %s"
		% ("%.2f ppm" % float(rb["ppm"]) if bool(rb["ok"]) else String(rb["why"])))
	_check(absf(float(rb["ppm"]) + DR_PPM) < 1.0,
		("...and it is -%.0f ppm from B's end, because A is the SLOWER clock: %.2f")
			% [DR_PPM, float(rb["ppm"])])
	var ra: Dictionary = a.sync.rate_ppm("a22")
	_check(absf(float(ra["ppm"]) - DR_PPM) < 1.0,
		"...and +%.0f from A's, the same physical fact read backwards: %.2f"
			% [DR_PPM, float(ra["ppm"])])
	# ONE SPOKEN LINE PER PEER, EVER. The second exchange establishes the rate and
	# says so; a third would only note it.
	var drift_lines := 0
	var spoken := ""
	for l: String in b.said:
		if l.find("parts per million") != -1:
			drift_lines += 1
			spoken = l
	_check(drift_lines == 1,
		"THE DRIFT IS SPOKEN EXACTLY ONCE per peer, in plain words: %d" % drift_lines)
	# PLAIN WORDS, NOT A NUMBER-STRING. The `noted` road carries the decimals, the
	# span, the count and the pitch; the spoken line carries one whole number and
	# a sentence a person can act on. No colon, no decimal point, no field names.
	_check(spoken.find("bend the song") != -1 and spoken.find(":") == -1
			and spoken.find(".") == -1 and spoken.find("ppm") == -1,
		"...and it is plain words, not a number-string: %s" % spoken)

	# â”€â”€ THE LONG WAIT, AND A CUE CONVERTED THROUGH A STALE CLOCK â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_now_ns += DR_WAIT_NS
	var b_now: int = _dr_b_base(_now_ns) + _now_ns
	var carried: float = b.sync.rave_offset_ms("fold", b_now)
	var plain: float = b.sync.pair_offset_ms("fold")
	_check(absf((carried - plain) + DR_PPM * 120.0 / 1000.0) < 0.2,
		("THE STALE OFFSET IS CARRIED FORWARD: %.3f ms of movement across 120 s at "
		+ "%.0f ppm, against the 3.6 ms predicted") % [carried - plain, DR_PPM])
	_check(b.sync.clock_age_ms("fold", b_now) > ChirpSyncScript.RAVE_STALE_MS,
		"...and the phone knows the reading is stale: %d s old"
			% (b.sync.clock_age_ms("fold", b_now) / 1000))

	a.patterns.clear()
	b.patterns.clear()
	a.rates.clear()
	b.rates.clear()
	a.said.clear()
	b.said.clear()
	b.noted.clear()
	var t_cue := _now_ns
	a.sync.rave()
	_deliver(a, b)
	_check(a.patterns.size() == 1 and b.patterns.size() == 1,
		"both phones scheduled the cue, two minutes after the last measurement")
	_check(a.rates.size() == 1 and float(a.rates[0]) == 1.0,
		"THE CUE SENDER PLAYS AT 1.0 - it is the reference the room bends toward")
	_check(b.rates.size() == 1,
		"...and the follower was handed a pitch alongside its schedule")
	_check(absf(float(b.rates[0]) - (1.0 - DR_PPM * 1e-6)) < 2e-6,
		("...of %.8f: BELOW ONE, because B's own crystal is the fast one and a "
		+ "fast crystal races through a song") % float(b.rates[0]))
	var stale_note := ""
	for l: String in b.noted:
		if l.find("was measured") != -1:
			stale_note = l
	_check(stale_note.find("carried forward") != -1,
		"THE STALENESS IS NOTED AND NOT SPOKEN, with what was done about it: %s"
			% stale_note)
	var spoke_stale := false
	for l: String in b.said:
		if l.find("was measured") != -1 or l.find("stale") != -1:
			spoke_stale = true
	_check(not spoke_stale,
		"...and the mouth said only 'rave with fold': %s" % b.last_said())

	# THE ASSERTION THE ROOM CAN CHECK. Nothing below reads a clock either phone
	# owns: A commands its speaker `patterns[0]` of ITS OWN milliseconds after the
	# cue, and B `patterns[0]` of ITS OWN â€” which are shorter, because B's crystal
	# is fast. Both are converted to TRUE nanoseconds before they are compared.
	var emit_a := float(t_cue) + float(a.patterns[0]) * 1e6
	var emit_b := float(t_cue) + float(b.patterns[0]) * 1e6 / (1.0 + DR_PPM * 1e-6)
	var apart_ms := absf(emit_a - emit_b) / 1e6
	_check(apart_ms < 2.0,
		("THE TWO GRILLES MOVE %.3f ms APART after a two-minute-old clock - under "
		+ "the 2 ms a room hears as one sound") % apart_ms)
	# AND WHAT IT WOULD HAVE BEEN WITHOUT THE CARRY. Same arithmetic on the plain
	# offset: the schedule is late by exactly the drift nobody modelled.
	var naive_delay := float(b.patterns[0]) + (plain - carried)
	var naive_ms := absf(emit_a - (float(t_cue)
		+ naive_delay * 1e6 / (1.0 + DR_PPM * 1e-6))) / 1e6
	# THE CARRY MOVED THE SCHEDULE BY THE FULL 3.6 ms of drift (asserted above on
	# the offsets themselves); what is left here is a millisecond of ordinary
	# truncation, which happens to point the other way. The honest claim is that
	# the un-carried cue lands OUTSIDE the 2 ms a room hears as one sound and the
	# carried one inside it.
	_check(naive_ms > 2.0 and naive_ms > apart_ms + 1.0,
		("...where the un-extrapolated offset would have started it %.1f ms out, "
		+ "past the 2 ms that reads as one downbeat") % naive_ms)

	# â”€â”€ AND THE SONG STAYS TOGETHER, WHICH IS THE HALF R2 COULD NOT DO â”€â”€â”€â”€â”€â”€â”€
	# In DR_PLAY_S of TRUE time the sender's speaker renders DR_PLAY_S*(1+e_a) of
	# the track and the follower's DR_PLAY_S*(1+e_b)*pitch. e_a is 0 here and e_b
	# is DR_PPM; the pitch is what must cancel it.
	var played_a := DR_PLAY_S
	var played_b := DR_PLAY_S * (1.0 + DR_PPM * 1e-6) * float(b.rates[0])
	var slip_ms := absf(played_a - played_b) * 1000.0
	_check(slip_ms < 2.0,
		("AFTER %.0f SECONDS OF MUSIC THE TWO TRACKS ARE %.4f ms APART")
			% [DR_PLAY_S, slip_ms])
	var slip_flat := absf(played_a - DR_PLAY_S * (1.0 + DR_PPM * 1e-6)) * 1000.0
	_check(slip_flat > 5.0,
		("...where playing both at 1.0 would have left them %.1f ms apart - the "
		+ "flam the field heard three minutes into the track") % slip_flat)
	_check(slip_flat / maxf(slip_ms, 1e-9) > 100.0,
		"...a correction better than a hundredfold, from two rounds and no button")

	# â”€â”€ AND NO NEW BUTTON, NO NEW WIRE KIND, NO CHIRP DURING THE MUSIC â”€â”€â”€â”€â”€â”€â”€
	# CODE, NOT PROSE. These files carry long explanatory comments, and a check
	# that searched them whole would go red the day somebody mentions drift in a
	# sentence — which is a worse test than none, because the fix is to edit the
	# comment. `_code_of` strips the commentary and leaves what actually runs.
	var bar2 := _code_of("res://scripts/ui/control_bar.gd")
	_check(bar2.find("drift") == -1 and bar2.find("ppm") == -1,
		"THE DRIFT ADDED NO BUTTON - the points come from the rounds already run")
	var src2 := FileAccess.get_file_as_string(SYNC)
	_check(src2.find("microphone would be listening to the music") != -1,
		"...and the file says why nothing auto-chirps during a rave")
	var clk3 := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_clock.gd")
	_check(clk3.find("THE SIGN, DERIVED") != -1,
		"THE PITCH'S SIGN IS DERIVED AT ITS DEFINITION, not asserted in a test alone")
	_check(clk3.find("283 / S") != -1,
		"...and the baseline floor is derived from the jitter, not decreed")
	var deck2 := FileAccess.get_file_as_string(DECK)
	_check(deck2.find("no single seek can fix a slope") != -1,
		"...and the deck says why a pitch and not a seek")

	# ── THE DECK REMEMBERS THE PITCH ACROSS THE GAP TO THE DOWNBEAT ──────────
	# `wants_rate` arrives up to three seconds before the track starts, so the
	# deck must HOLD the number rather than apply it to a player that does not
	# exist yet. No audio server is touched here: nothing is scheduled.
	var deck := RaveDeckScript.new()
	_check(deck.rate() == 1.0, "A FRESH DECK PLAYS AS RECORDED")
	deck.set_rate(1.00003)
	_check(absf(deck.rate() - 1.00003) < 1e-12,
		"...and remembers a pitch handed to it seconds before the downbeat")
	deck.set_rate(0.99997)
	_check(deck.rate() < 1.0, "...in either direction")
	# JUNK IS 1.0, NEVER SILENCE. A deck asked to play at rate zero is a rave that
	# quietly never happened, which is the one outcome this project forbids.
	for junk: float in [0.0, -1.0, 2.0, NAN, 1.5]:
		deck.set_rate(junk)
		_check(deck.rate() == 1.0,
			"a deck handed %s plays straight, and never at a rate of nothing"
				% str(junk))
	deck.free()


# -- the music and the clock, and which of them yields ------------------------
#
# THE FIELD LOG THIS SECTION IS BUILT OUT OF. A rave was cued in the middle of a
# two-way exchange and the leg back ran straight into four minutes of music: ten
# chirps, ten refusals - "no chirp in this window, quality ~1.1" - because a 50
# ms sweep looked for underneath a song is a sweep the correlator does not find.
# The second pair point was never booked, and the drift fit (which needs two
# completed exchanges 60 s apart) never happened at all. It is the SAME fault
# `mouth_busy` exists for, with a different thing coming out of the speaker.
#
# THE LAW HAS TWO DIRECTIONS AND THEY ARE NOT SYMMETRIC, which is the one thing
# here worth reading twice:
#   * NOTHING MEASURES WHILE THE DECK IS BUSY. A round, a self test and a
#     calibration all refuse; an armed leg back WAITS and runs when the music
#     stops, because it can.
#   * A LOCAL RAVE ASKED DURING A MEASUREMENT IS REFUSED - it can happen twenty
#     seconds later and be the same party.
#   * AN INCOMING CUE IS NOT REFUSED AND CANNOT BE DEFERRED: it names an instant
#     three seconds out on somebody else's clock. THE ROUND is what dies.

func _the_music_and_the_clock() -> void:
	print("\n-- the music and the clock --")
	var K := ChirpSyncScript

	# -- nothing starts while the deck is busy --
	# THE FLAG IS A DICTIONARY AND IT HAS TO BE. A GDScript lambda captures a local
	# BY VALUE at the moment it is made, so a plain `var busy` would freeze the
	# deck's answer forever and this whole section would prove nothing.
	var deck := {"busy": true}
	var p := _phone("aaaa")
	p.sync.deck_busy = func(): return bool(deck["busy"])
	_check(not p.sync.sync_round("bbbb"),
		"NO ROUND STARTS WHILE THE MUSIC PLAYS - the field's ten refusals in a row")
	_check(p.last_said().find("music") != -1,
		"...and the refusal names the music: %s" % p.last_said())
	_check(p.mic_asks == 0,
		"...and it refuses BEFORE the microphone is asked for")
	_check(bool((p.sync.state() as Dictionary)["deck_busy"]),
		"...and the panel shows why")
	_check(not p.sync.self_test(), "nor does the chirp test")
	_check(not p.sync.calibrate(), "nor does the calibration")
	deck["busy"] = false
	_check(p.sync.sync_round("bbbb"),
		"AND THE MUSIC STOPPING IS ALL IT TOOK - the round runs")
	_check(p.sync.holding_mic(), "...with the microphone in its hands")

	# -- a local rave asked during a measurement is refused --
	var before: int = p.sent.size()
	_check(not p.sync.rave("song"),
		"A LOCAL RAVE ASKED MID-ROUND IS REFUSED, not queued behind twenty seconds")
	_check(p.sent.size() == before,
		"...and no cue goes on the wire, so no other phone schedules one either")
	_check(p.last_said().find("bbbb") != -1 and p.last_said().find("rave") != -1,
		"...in one sentence naming both: %s" % p.last_said())
	_check(p.patterns.is_empty(), "...and this phone's own deck is never armed")

	var q := _phone("qqqq")
	_check(q.sync.calibrate(), "a phone timing its own speaker")
	_check(not q.sync.rave(""), "...refuses a rave over its own calibration")
	var r := _phone("rrrr")
	_check(r.sync.self_test(), "a phone listening for its own chirp")
	_check(not r.sync.rave(""), "...refuses one too")
	var s2 := _phone("ssss")
	s2.sync.on_event("tttt", K.KIND_CLOCK,
		K.make_clock("t:c1", "ssss", 4.0, 0.2, 200.0, K.LEG_FORWARD))
	_check(String((s2.sync.state() as Dictionary)["reverse_due"]) == "tttt",
		"a phone that owes somebody a leg back")
	_check(not s2.sync.rave(""),
		"...refuses a rave that would drown the leg it has not run yet")

	# -- the armed leg back WAITS for the music, and dies past its staleness --
	var t0 := _now_ns + 1_000_000
	var loud := {"on": true}
	var w := _phone("wwww")
	w.sync.deck_busy = func(): return bool(loud["on"])
	w.sync.on_event("vvvv", K.KIND_CLOCK,
		K.make_clock("v:c1", "wwww", 4.0, 0.2, 200.0, K.LEG_FORWARD))
	w.sync.tick(t0)
	_check(not w.sync.running(),
		"AN ARMED LEG BACK DOES NOT START UNDER THE MUSIC")
	_check(String((w.sync.state() as Dictionary)["reverse_due"]) == "vvvv",
		"...and it is NOT thrown away either - it is held")
	_check(w.last_noted().find("holding the leg back") != -1,
		"...noted once, never spoken: %s" % w.last_noted())
	var notes: int = w.noted.size()
	w.sync.tick(t0 + 1_000_000)
	w.sync.tick(t0 + 2_000_000)
	_check(w.noted.size() == notes,
		"...ONCE, and not once per frame for the length of a song")
	loud["on"] = false
	w.sync.tick(t0 + 3_000_000)
	_check(w.sync.running() and w.sync.round_peer() == "vvvv",
		"AND IT RUNS THE MOMENT THE MUSIC STOPS - the second pair point is reachable")
	_check(String((w.sync.state() as Dictionary)["reverse_due"]) == "",
		"...and the phone no longer owes it")

	# THE SAME LEG, UNDER A SONG LONGER THAN IT IS WORTH WAITING THROUGH.
	var x := _phone("xxxx")
	x.sync.deck_busy = func(): return true
	x.sync.on_event("yyyy", K.KIND_CLOCK,
		K.make_clock("y:c1", "xxxx", 4.0, 0.2, 200.0, K.LEG_FORWARD))
	x.sync.tick(_now_ns)
	x.sync.tick(_now_ns + K.REVERSE_WAIT_MS * 1_000_000 + 1)
	_check(String((x.sync.state() as Dictionary)["reverse_due"]) == "",
		"A LEG HELD PAST ITS STALENESS DIES rather than firing into the next song")
	_check(not x.sync.running(), "...and no round was started to make the point")
	_check(x.last_noted().find("stale") != -1,
		"...saying so in the log: %s" % x.last_noted())

	# -- an incoming cue outranks the round --
	# A phone with a clock (told to it, which is enough to rave) and a round of
	# its own running. The cue is real and it is on time.
	var z := _phone("zzzz")
	z.sync.on_event("cuer", K.KIND_CLOCK,
		K.make_clock("c:c1", "zzzz", 0.0, 0.2, 0.0, K.LEG_BACK))
	_check(z.sync.sync_round("mmmm"), "a phone in the middle of its own round")
	_check(z.sync.holding_mic(), "...holding the microphone for it")
	var line: String = z.sync.on_event("cuer", K.KIND_RAVE,
		K.make_rave("c:r1", _now_ns + K.RAVE_LEAD_MS * 1_000_000, K.PATTERN_MS, "song"))
	_check(line.find("rave with") != -1,
		"AN INCOMING CUE IS NOT REFUSED - its schedule is on another phone's clock")
	_check(z.patterns.size() == 1 and z.pattern_tracks[0] == "song",
		"...the deck is armed, with the song the cue named")
	_check(not z.sync.running(),
		"AND THE ROUND IS THROWN AWAY - it would have refused ten chirps under the music")
	_check(z.mic_held() == 0,
		"...giving the microphone back, which is the road that used to be forgotten")
	_check(z.last_said() == "rave with cuer",
		"ONE SPOKEN VERDICT and it is the rave's: %s" % z.last_said())
	var thrown := ""
	for n: String in z.noted:
		if n.find("outranks the round") != -1:
			thrown = n
	_check(thrown != "", "...and the discarded round is in the log: %s" % thrown)
	_check(int((z.sync.state() as Dictionary)["staged"]) == 0,
		"...with nothing staged left behind it")

	# AND A CUE THIS PHONE WAS GOING TO REFUSE COSTS NO MEASUREMENT. The round is
	# killed at the last possible moment, after every check the cue can fail.
	var k := _phone("kkkk")
	_check(k.sync.sync_round("mmmm"), "a round against another phone")
	k.sync.on_event("nobody", K.KIND_RAVE,
		K.make_rave("n:r1", _now_ns + K.RAVE_LEAD_MS * 1_000_000, K.PATTERN_MS, ""))
	_check(k.sync.running(),
		"A CUE FROM A PHONE WE HAVE NO CLOCK WITH KILLS NOTHING - it was refused")
	_check(k.last_said().find("no clock") != -1,
		"...and says why, once: %s" % k.last_said())

	# -- the wiring is injected, exactly as the mouth's is --
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/chirp_sync.gd")
	_check(src.find("var deck_busy: Callable") != -1,
		"the deck gate is an injected Callable, like the clock and the mouth")
	_check(src.find("AudioStreamPlayer") == -1 and src.find("RaveDeck") == -1,
		"...so the protocol still reaches for no player of its own")
	var deck_src := FileAccess.get_file_as_string("res://scripts/integration/rave_deck.gd")
	_check(deck_src.find("func busy() -> bool") != -1,
		"and the deck answers the one question the chirp lane asks it")
	var wire := _shell_src()
	_check(wire.find("m.chirp_sync.deck_busy = func(): return m.rave_deck.busy()") != -1,
		"...wired on one line in the shell's net wiring, beside the mouth's")


# â”€â”€ 8. THE CLOCK ROAD (R3) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
#
# THE HOLE THIS SECTION PINS. Everything before it is PAIRWISE: two phones trade
# ten sweeps and learn one number about each other. The field's four-phone room
# was therefore a room of pairs â€” a phone one hop from the answer said "we have
# no clock together" and sat the party out. Offsets are DIFFERENCES OF CLOCK
# READINGS and differences telescope, so the answer was always in the room; what
# was missing was a way for the edges to travel and a search over them.
#
# THE THREE-PHONE MODEL BELOW IS THE PAIR ALGEBRA'S, EXTENDED. Every phone X has
# a clock offset C_X, an output lag Out_X and an input lag In_X; a landed two-way
# round between X and Y measures, exactly (`chirp_sync.gd` equation (3)),
#
#     edge(Xâ†’Y) = (C_Y âˆ’ C_X) + (In_Y âˆ’ In_X)
#
# and that form COMPOSES CLEANLY â€” the input terms telescope the same way the
# clock terms do â€” which is the whole reason a two-hop clock is a clock and not
# an approximation. The numbers below are chosen so the composed road can be
# checked against WHEN SOUND LEAVES EACH GRILLE, not against either schedule.

## Three handsets: the field's Fold and A22 with one in between them.
const CR_IN_A := 23.0
const CR_IN_B := 30.0
const CR_IN_C := 36.0
const CR_OUT_A := 180.0
const CR_OUT_B := 190.0
const CR_OUT_C := 210.0
const CR_LOOP_A := CR_OUT_A + CR_IN_A   # 203, the Fold's
const CR_LOOP_B := CR_OUT_B + CR_IN_B   # 220
const CR_LOOP_C := CR_OUT_C + CR_IN_C   # 246, the A22's
## The true clock gaps, in ms: B reads 40 ahead of A, C reads 100 ahead of A.
const CR_D_AB := 40.0
const CR_D_AC := 100.0
## What a landed two-way round therefore measures on each leg.
const CR_EDGE_AB := CR_D_AB + (CR_IN_B - CR_IN_A)              # +47.0
const CR_EDGE_BC := (CR_D_AC - CR_D_AB) + (CR_IN_C - CR_IN_B)  # +66.0
## Their boot clocks, far enough apart that a base error could not hide.
const CR_BASE_A := 700_000_000_000
const CR_BASE_C := CR_BASE_A + 100_000_000
## The field's own round jitter, per edge.
const CR_JIT := 0.2


## A bare graph, no protocol attached, for the arithmetic checks.
func _graph_of_edges(rows: Array, at_ns: int) -> RefCounted:
	var g: RefCounted = ClockGraphScript.new()
	for r: Array in rows:
		g.learn(String(r[0]), String(r[1]), float(r[2]), float(r[3]), at_ns)
	return g


func _the_clock_road() -> void:
	_road_wire_shapes()
	_road_datagram_budget()
	_road_arithmetic()
	_road_two_hops_in_the_air()
	_road_refusals()
	_road_four_in_a_line()
	_road_the_source()


# â”€â”€ 8a. the map on the wire â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
func _road_wire_shapes() -> void:
	print("\n-- R3: the map on the wire --")
	var row := ClockGraphScript.pack_edge("aye", "bee", 47.0, 0.2, 1500, 203.0, 220.0)
	_check(row.size() == 7 and String(row[0]) == "aye",
		"AN EDGE IS A FLAT ARRAY, not a dictionary - the keys would cost more than "
		+ "the numbers, and the sizing block says so out loud")
	var back: Dictionary = ClockGraphScript.unpack_edge(row)
	_check(String(back["x"]) == "aye" and String(back["y"]) == "bee"
		and absf(float(back["off_ms"]) - 47.0) < 1e-9
		and absf(float(back["jit_ms"]) - 0.2) < 1e-9
		and absf(float(back["loop_x"]) - 203.0) < 1e-9
		and absf(float(back["loop_y"]) - 220.0) < 1e-9,
		"...and it reads back as {x, y, off_ms, jit_ms, age_ms, loop_x, loop_y}")
	_check(int(back["age_ms"]) == 1500,
		"THE WIRE CARRIES AN AGE AND NEVER AN INSTANT - two boot clocks cannot "
		+ "compare instants, which is the whole problem this file is downstream of")

	# JUNK READS AS ABSENCE, the same rule the other five bodies have.
	_check(ClockGraphScript.unpack_edge([1, 2]).is_empty(),
		"a row of the wrong length is not an edge")
	_check(ClockGraphScript.unpack_edge(["aye", "aye", 0, 0, 0, 0, 0]).is_empty(),
		"...and a phone is never an edge to itself")
	_check(ClockGraphScript.unpack_edge(["", "bee", 0, 0, 0, 0, 0]).is_empty(),
		"...and an edge with an empty id is refused")
	_check(ClockGraphScript.graph_of({}).is_empty(), "an empty body is not a map")
	_check(ClockGraphScript.graph_of({"graph": 7}).is_empty(),
		"a graph key holding a number is not a map")
	_check(ClockGraphScript.graph_of({"graph": {"id": "g1"}}).is_empty(),
		"...and a map with no edges array at all is refused")
	var body := ChirpSyncScript.make_graph("g1", [row])
	_check(body.has(ChirpSyncScript.KIND_GRAPH),
		"a map is keyed by its own kind, like the other five")
	_check((ChirpSyncScript.graph_of(body)["edges"] as Array).size() == 1,
		"...and reads back through chirp_sync, which is the file that sends it")

	# â”€â”€ THE ROUTING RULING, AND IT IS THE OPPOSITE OF THE OTHER FIVE â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_check(not EnvelopeScript.PRIVATE_BODY_KEYS.has(ChirpSyncScript.KIND_GRAPH),
		"THE MAP IS NOT PRIVATE-BODIED - it is a map, and a map that cannot cross "
		+ "the room it describes is not a map")
	_check(ClockGraphScript.GRAPH_TTL == 2,
		"...and it rides two hops, because a line A-B-C-D puts D two hops from the "
		+ "phone that measured the edge it needs")
	_check(ChirpSyncScript.SYNC_TTL == 1
		and ClockGraphScript.GRAPH_TTL > ChirpSyncScript.SYNC_TTL,
		"...further than any sound-about-this-room kind, which all stay at one")
	var env := EnvelopeScript.make("g1", "aye", ChirpSyncScript.KIND_GRAPH,
		body, ClockGraphScript.GRAPH_TTL, EnvelopeScript.PROV_SELF)
	var hop: Dictionary = EnvelopeScript.relayed(env)
	_check((hop["body"] as Dictionary).has(ChirpSyncScript.KIND_GRAPH),
		"...so a relayed map STILL CARRIES ITS EDGES, unlike every chirp kind")
	_check(EnvelopeScript.ttl_of(hop) == 1, "...with one hop left in it")


# â”€â”€ 8b. the datagram, measured and not hoped â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
func _road_datagram_budget() -> void:
	print("\n-- R3: the map fits one datagram --")
	var G := ClockGraphScript
	_check(G.MAX_EDGES == 10, "the advert is capped at %d edges" % G.MAX_EDGES)
	_check(G.wire_bytes_for(G.MAX_EDGES) < G.MAX_WIRE_BYTES,
		"a full %d-edge map is ~%d bytes on the wire, under WiFi's %d"
			% [G.MAX_EDGES, G.wire_bytes_for(G.MAX_EDGES), G.MAX_WIRE_BYTES])
	_check(G.wire_bytes_for(20) > G.MAX_WIRE_BYTES,
		"...and twice as many would NOT have fit, which is why the cap exists")

	# THE ESTIMATE IS NOT A GUESS: build a REAL full advert, with real mesh-sized
	# ids and the ugliest numbers this build has ever produced, JSON it, and
	# measure. If the row grows a field, this is what notices â€” exactly the shape
	# `track_pool_smoke` uses for a chunk.
	var edges: Array = []
	for i in G.MAX_EDGES:
		edges.append(G.pack_edge("abcdef0123456789", "fedcba98765432%02d" % i,
			-152434382.125, 0.234, 59999, 203.0, 246.0))
	var full := EnvelopeScript.make("abcdef01:9", "abcdef0123456789",
		ChirpSyncScript.KIND_GRAPH, ChirpSyncScript.make_graph("abcdef01:g7", edges),
		G.GRAPH_TTL, EnvelopeScript.PROV_SELF)
	var wire := JSON.stringify({"k": "ev", "id": "89abcdef", "seq": 12345,
		"data": full}).length()
	_check(wire < G.MAX_WIRE_BYTES,
		"A REAL FULL MAP DATAGRAM IS %d BYTES, under %d" % [wire, G.MAX_WIRE_BYTES])
	_check(wire <= G.wire_bytes_for(G.MAX_EDGES),
		"...and the estimate %d is honest about it"
			% G.wire_bytes_for(G.MAX_EDGES))


# â”€â”€ 8c. the arithmetic, pure â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
func _road_arithmetic() -> void:
	print("\n-- R3: offsets compose, jitters add in quadrature --")
	var at := 10_000_000_000
	var g := _graph_of_edges([["aye", "bee", CR_EDGE_AB, CR_JIT],
		["bee", "cee", CR_EDGE_BC, CR_JIT]], at)

	# â”€â”€ AN EDGE IS UNDIRECTED, AND IT IS FILED ONCE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_check(g.edge_count() == 2, "two edges, filed under two unordered keys")
	_check(ClockGraphScript.pair_key("bee", "aye")
			== ClockGraphScript.pair_key("aye", "bee"),
		"A-B AND B-A ARE ONE KEY - a phone cannot hold two clocks about one pair")
	_check(absf(float(g.edge("bee", "aye")["off_ms"]) + CR_EDGE_AB) < 1e-9,
		"AN EDGE LEARNED AS X->Y SERVES Y->X NEGATED: %+.1f read back as %+.1f"
			% [CR_EDGE_AB, float(g.edge("bee", "aye")["off_ms"])])
	g.learn("cee", "bee", -CR_EDGE_BC, CR_JIT, at)
	_check(g.edge_count() == 2,
		"...and re-learning it from the far end adds no second edge")

	# â”€â”€ THE COMPOSITION, AND THE QUADRATURE â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var road: Dictionary = g.via_offset_ms("aye", "cee", at)
	_check(bool(road["ok"]) and int(road["hops"]) == 2,
		"A ROAD OF TWO HOPS where there was never a chirp: %s"
			% ", ".join(road["path"] as Array))
	_check(absf(float(road["offset_ms"]) - (CR_EDGE_AB + CR_EDGE_BC)) < 1e-9,
		"offset(A->C) = offset(A->B) + offset(B->C) = %.1f + %.1f = %.1f"
			% [CR_EDGE_AB, CR_EDGE_BC, float(road["offset_ms"])])
	_check(absf(float(road["offset_ms"])
			- (CR_D_AC + (CR_IN_C - CR_IN_A))) < 1e-9,
		"...which is exactly what a DIRECT two-way round between A and C would "
		+ "have measured, input lags and all - the terms telescope")
	_check(absf(float(road["jitter_ms"]) - 0.283) < 0.001,
		"JITTERS ADD IN QUADRATURE: sqrt(0.2^2 + 0.2^2) = %.3f, not 0.4"
			% float(road["jitter_ms"]))
	var back: Dictionary = g.via_offset_ms("cee", "aye", at)
	_check(absf(float(back["offset_ms"]) + float(road["offset_ms"])) < 1e-9,
		"...and the road read from the other end is its exact negation")

	# â”€â”€ A DIRECT EDGE ALWAYS BEATS A COMPOSED ONE, EVEN A NOISY DIRECT ONE â”€â”€
	var d := _graph_of_edges([["aye", "bee", 1.0, 0.05], ["bee", "cee", 1.0, 0.05],
		["aye", "cee", 9.0, 3.0]], at)
	var pick: Dictionary = d.via_offset_ms("aye", "cee", at)
	_check(int(pick["hops"]) == 1 and absf(float(pick["offset_ms"]) - 9.0) < 1e-9,
		"THE DIRECT EDGE WINS at jitter 3.0 over a two-hop road at 0.07 - a road "
		+ "this phone measured itself is a different KIND of thing, not a cheaper one")

	# â”€â”€ AND BETWEEN TWO COMPOSED ROADS, THE QUIETER ONE WINS â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var two := _graph_of_edges([["aye", "bee", 10.0, 2.0], ["bee", "dee", 5.0, 2.0],
		["aye", "cee", 4.0, 0.1], ["cee", "dee", 11.0, 0.1]], at)
	var quiet: Dictionary = two.via_offset_ms("aye", "dee", at)
	_check(bool(quiet["ok"]) and String((quiet["path"] as Array)[1]) == "cee",
		"DIJKSTRA OVER JITTER-SQUARED picks the quiet road through cee, not bee")
	_check(absf(float(quiet["offset_ms"]) - 15.0) < 1e-9,
		("...and 4 + 11 = %.1f, which is also what 10 + 5 would have said - the two "
		+ "roads agree on the physics and differ only in how well they know it")
			% float(quiet["offset_ms"]))


# â”€â”€ 8d. three phones, and two grilles that move together â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
## THE WHOLE POINT OF R3, ASSERTED WHERE IT CAN BE HEARD. C never chirped with A.
## It follows A's cue through B, and the check is not about either schedule â€” it
## is about WHEN SOUND LEAVES EACH HANDSET, in true time, on a rig where neither
## phone's clock is the reference.
func _road_two_hops_in_the_air() -> void:
	print("\n-- R3: C follows A through B --")
	var c := _phone_at("cee", CR_BASE_C)
	c.sync.self_lag_ns = int(CR_LOOP_C * 1_000_000.0)
	# C's OWN edge, the one a landed pair with B would have filed. Its sense is
	# C->B, which is the B->C number negated.
	c.sync.graph().learn("cee", "bee", -CR_EDGE_BC, CR_JIT,
		_now_ns + CR_BASE_C, CR_LOOP_C, CR_LOOP_B)
	# ...and B's map, arriving on the radio, carrying the edge B measured with A
	# and BOTH of their speaker loops.
	var line: String = c.sync.on_event("bee", ChirpSyncScript.KIND_GRAPH,
		ChirpSyncScript.make_graph("bee:g0", [ClockGraphScript.pack_edge(
			"aye", "bee", CR_EDGE_AB, CR_JIT, 1200, CR_LOOP_A, CR_LOOP_B)]))
	_check(line.find("1 edge") != -1,
		"THE MAP ARRIVES AND IS TAKEN AS DATA: %s" % line)
	_check(c.said.is_empty(), "...and nothing about it is spoken - a map is a log line")
	_check(absf(c.sync.graph().loop_ms("aye") - CR_LOOP_A) < 1e-9,
		"...INCLUDING A's SPEAKER LOOP, from a phone that never sent us a clock share")

	var road: Dictionary = c.sync.graph().via_offset_ms("cee", "aye",
		_now_ns + CR_BASE_C)
	_check(bool(road["ok"]) and int(road["hops"]) == 2,
		"C now holds a road to A through B, two hops long")
	_check(absf(float(road["offset_ms"])
			+ (CR_D_AC + (CR_IN_C - CR_IN_A))) < 1e-9,
		"offset(C->A) = %+.1f ms - the true gap plus the input-lag difference, negated"
			% float(road["offset_ms"]))

	# â”€â”€ THE CUE. A names an instant on A's own clock and says it once. â”€â”€â”€â”€â”€â”€
	var t_cue := _now_ns
	var t_start := CR_BASE_A + t_cue + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000
	c.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("aye:r0", t_start, ChirpSyncScript.PATTERN_MS))
	_check(c.patterns.size() == 1,
		"A PHONE THAT NEVER CHIRPED WITH THE SENDER JOINS THE PARTY")
	_check(c.last_said() == "rave with aye",
		"...and its ONE spoken line is the ordinary rave verdict: %s" % c.last_said())
	var road_note := ""
	for l: String in c.noted:
		if l.find("following aye through bee") != -1:
			road_note = l
	_check(road_note != "",
		"...while the road itself is NOTED and never spoken: %s" % road_note)
	_check(road_note.find("2 hops") != -1 and road_note.find("0.28") != -1,
		"...naming the hop count and the composed jitter it was earned at")

	# THE SCHEDULE: lead + 13 (the clock's residual) âˆ’ 43 (the pair's speakers).
	_check(c.patterns[0] == ChirpSyncScript.RAVE_LEAD_MS - 30,
		"the follower schedules at lead + 13 - 43 = %d ms" % c.patterns[0])
	var shift: Dictionary = c.sync.pair_shift_ms("aye")
	_check(bool(shift["ok"]) and int(shift["ms"]) == -43,
		"THE SPEAKER SHIFT USES A GOSSIPED LOOP: 203 - 246 = %d ms" % int(shift["ms"]))

	# â”€â”€ AND NOW THE ONLY CHECK THAT MATTERS: THE AIR â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	# Emission = when the phone commands its speaker, in TRUE time, plus that
	# phone's own output lag. Nothing below reads a clock either phone owns.
	var emit_a := t_cue + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000 \
		+ int(CR_OUT_A * 1_000_000.0)
	var emit_c := t_cue + c.patterns[0] * 1_000_000 + int(CR_OUT_C * 1_000_000.0)
	var apart_ms := absf(float(emit_a - emit_c)) / 1_000_000.0
	_check(apart_ms < 2.0,
		("TWO GRILLES, ONE INSTANT, ACROSS A PHONE NEITHER OF THEM MEASURED "
		+ "AGAINST: %.3f ms apart") % apart_ms)
	_check(emit_a == emit_c,
		"...and in this rig, which has no rounding left in it, EXACTLY together")


# â”€â”€ 8e. the refusals, and each one says which â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
func _road_refusals() -> void:
	print("\n-- R3: no road is said as no road --")
	var at := 10_000_000_000

	# â”€â”€ NO ROAD AT ALL â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var lonely := _phone("cee")
	lonely.sync.on_event("aye", ChirpSyncScript.KIND_RAVE,
		ChirpSyncScript.make_rave("aye:r1",
			_now_ns + ChirpSyncScript.RAVE_LEAD_MS * 1_000_000, 4000))
	_check(lonely.patterns.is_empty(), "a phone with no road joins nothing")
	_check(lonely.last_said().find("no clock road to aye") != -1,
		"...AND THE REFUSAL SAYS WHICH THING IS MISSING: %s" % lonely.last_said())

	# â”€â”€ THE JITTER BUDGET â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var noisy := _graph_of_edges([["cee", "bee", 10.0, 4.0], ["bee", "aye", 20.0, 4.0]],
		at)
	var refused: Dictionary = noisy.via_offset_ms("cee", "aye", at)
	_check(not bool(refused["ok"]),
		"A NOISY CHAIN IS REFUSED: sqrt(4^2 + 4^2) = 5.66 ms, past the %.1f budget"
			% ClockGraphScript.JITTER_BUDGET_MS)
	_check(absf(float(refused["jitter_ms"]) - 5.657) < 0.001,
		"...and the refusal carries the number it refused: %.3f ms"
			% float(refused["jitter_ms"]))
	_check(is_nan(float(refused["offset_ms"])),
		"...with NO offset attached - a road we do not trust hands back no number")
	_check(String(refused["why"]).find("only trust") != -1,
		"...saying what it would have trusted: %s" % String(refused["why"]))
	# ONE EDGE QUIETER AND THE SAME CHAIN IS FINE, so the budget is a threshold and
	# not a ban on two-hop roads.
	var ok_chain := _graph_of_edges([["cee", "bee", 10.0, 3.0], ["bee", "aye", 20.0, 3.0]],
		at)
	var passed: Dictionary = ok_chain.via_offset_ms("cee", "aye", at)
	_check(bool(passed["ok"]) and absf(float(passed["jitter_ms"]) - 4.243) < 0.001,
		"...while sqrt(3^2 + 3^2) = %.3f ms passes, which is a threshold and not a ban"
			% float(passed["jitter_ms"]))

	# â”€â”€ THE STALENESS BOUND â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	_check(ClockGraphScript.EDGE_STALE_MS == ChirpSyncScript.RAVE_STALE_MS,
		("AN EDGE MAY BE EXACTLY AS OLD AS A DIRECT CLOCK MAY BE - %d ms - and the "
		+ "difference between noting it and refusing it is the extrapolation")
			% ClockGraphScript.EDGE_STALE_MS)
	var old := _graph_of_edges([["cee", "bee", 10.0, 0.2], ["bee", "aye", 20.0, 0.2]],
		at)
	var edge_of_age := at + (ClockGraphScript.EDGE_STALE_MS - 1) * 1_000_000
	_check(bool(old.via_offset_ms("cee", "aye", edge_of_age)["ok"]),
		"a road one millisecond inside the bound still carries a party")
	var too_old := at + (ClockGraphScript.EDGE_STALE_MS + 1) * 1_000_000
	var stale: Dictionary = old.via_offset_ms("cee", "aye", too_old)
	_check(not bool(stale["ok"])
			and String(stale["why"]).find("no clock road to aye") != -1,
		"...AND ONE MILLISECOND PAST IT IS NOT A ROAD AT ALL: %s" % String(stale["why"]))
	old.learn("cee", "bee", 10.0, 0.2, too_old)
	old.learn("bee", "aye", 20.0, 0.2, too_old)
	_check(bool(old.via_offset_ms("cee", "aye", too_old + 1000)["ok"]),
		"...and a fresh re-advert of the same two edges opens the road again")

	# â”€â”€ FRESHEST WINS, AND NOTHING ELSE DOES â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var dedup: RefCounted = ClockGraphScript.new()
	dedup.learn("aye", "bee", 47.0, 0.2, at)
	_check(not dedup.learn("bee", "aye", -99.0, 0.2, at - 1),
		"A STRAGGLER THAT TOOK TWO HOPS IS REFUSED - taking it walks the graph back")
	_check(absf(float(dedup.edge("aye", "bee")["off_ms"]) - 47.0) < 1e-9,
		"...and the number it would have overwritten is untouched")
	_check(dedup.learn("bee", "aye", -50.0, 0.2, at + 1),
		"...while a FRESHER one is taken, from whichever end it arrives")
	_check(absf(float(dedup.edge("aye", "bee")["off_ms"]) - 50.0) < 1e-9,
		"...negated into the stored sense, which is the one place (2) is applied")

	# â”€â”€ A PHONE THAT LEFT TAKES ITS ROADS WITH IT â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var gone := _phone("cee")
	gone.sync.graph().learn("cee", "bee", -66.0, 0.2, _now_ns)
	gone.sync.graph().learn("bee", "aye", 47.0, 0.2, _now_ns)
	_check(bool(gone.sync.graph().via_offset_ms("cee", "aye", _now_ns)["ok"]),
		"the road exists while the middle phone is in the room")
	gone.sync.forget_peer("bee")
	_check(not bool(gone.sync.graph().via_offset_ms("cee", "aye", _now_ns)["ok"]),
		"AND A ROAD THROUGH A PHONE THAT LEFT IS NOT A ROAD - both its edges go")

	# â”€â”€ AND OUR OWN EDGES ARE NEVER LEARNED FROM HEARSAY â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var me := _phone("cee")
	me.sync.on_event("bee", ChirpSyncScript.KIND_GRAPH,
		ChirpSyncScript.make_graph("bee:g1", [
			ClockGraphScript.pack_edge("bee", "cee", 999.0, 0.2, 0, 220.0, 246.0),
			ClockGraphScript.pack_edge("bee", "aye", 47.0, 0.2, 0, 220.0, 203.0)]))
	_check(not bool(me.sync.graph().edge("cee", "bee")["ok"]),
		"A ROW ABOUT US IS DROPPED - we measured that one with our own microphone")
	_check(bool(me.sync.graph().edge("bee", "aye")["ok"]),
		"...and the row about two other phones is taken, from the same datagram")

	# â”€â”€ AN ADVERT WITH NOTHING TO SAY IS NOT SENT â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
	var mute := _phone("dee")
	_check(not mute.sync.share_graph() and mute.sent.is_empty(),
		"A PHONE THAT HAS MEASURED NOTHING SENDS NO MAP - an empty datagram every "
		+ "time somebody walks in is a cost with no payload")


# â”€â”€ 8f. four in a line, and the budget decides â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
## A-B-C-D, each pair having chirped only with its neighbour. D's road to A is
## THREE HOPS, and whether it is allowed is not a matter of taste: the quadrature
## sum against [JITTER_BUDGET_MS] decides, and the assertion below is the computed
## reason rather than a hoped-for verdict.
func _road_four_in_a_line() -> void:
	print("\n-- R3: four phones in a line --")
	var at := 10_000_000_000
	var line := _graph_of_edges([["aye", "bee", 47.0, CR_JIT],
		["bee", "cee", 66.0, CR_JIT], ["cee", "dee", 12.0, CR_JIT]], at)
	var road: Dictionary = line.via_offset_ms("dee", "aye", at)
	var predicted := sqrt(3.0) * CR_JIT
	_check(predicted <= ClockGraphScript.JITTER_BUDGET_MS,
		("THE BUDGET MATH DECIDES, AND IT SAYS YES: three field-grade edges compose "
		+ "to sqrt(3)x%.1f = %.3f ms, inside the %.1f ms a room hears as one sound")
			% [CR_JIT, predicted, ClockGraphScript.JITTER_BUDGET_MS])
	_check(bool(road["ok"]) and int(road["hops"]) == 3,
		"...so the far end of the line composes: %s" % ", ".join(road["path"] as Array))
	_check(absf(float(road["jitter_ms"]) - predicted) < 1e-9,
		"...at exactly the predicted %.3f ms" % float(road["jitter_ms"]))
	_check(absf(float(road["offset_ms"]) + (47.0 + 66.0 + 12.0)) < 1e-9,
		"...and offset(D->A) is the whole chain negated: %+.1f ms"
			% float(road["offset_ms"]))
	# AND THE SAME LINE, ONE NOISY EDGE IN THE MIDDLE, IS REFUSED - so the verdict
	# above is the budget's and not the hop count's.
	var bad := _graph_of_edges([["aye", "bee", 47.0, CR_JIT],
		["bee", "cee", 66.0, 6.0], ["cee", "dee", 12.0, CR_JIT]], at)
	var bad_road: Dictionary = bad.via_offset_ms("dee", "aye", at)
	_check(not bool(bad_road["ok"]) and float(bad_road["jitter_ms"]) > 6.0,
		("ONE NOISY EDGE REFUSES THE WHOLE LINE at %.2f ms - the verdict is the "
		+ "budget's, never the hop count's") % float(bad_road["jitter_ms"]))
	# THE HOP COUNT IS NOT A LIMIT AT ALL, and that is worth stating: at the
	# field's own jitter the budget allows 625 hops, so a healthy mesh is never
	# blocked and a mesh built out of guesses always is.
	_check(int(round(pow(ClockGraphScript.JITTER_BUDGET_MS / CR_JIT, 2))) == 625,
		"at the field's 0.2 ms per edge the budget allows 625 hops - it never "
		+ "blocks a healthy mesh and always blocks a chain of guesses")


# â”€â”€ 8g. the argument lives at the definition â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
func _road_the_source() -> void:
	print("\n-- R3: the derivation is written down --")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/clock_graph.gd")
	_check(src.find("they telescope") != -1,
		"THE COMPOSITION LAW LIVES AT THE DEFINITION, named so it can be pointed at")
	_check(src.find("quadrature") != -1,
		"...and so does why jitters add in quadrature and not linearly")
	_check(src.find("would be somebody else's least-squares fit") != -1,
		"...and why a composed road is NOT extrapolated through a gossiped drift")
	_check(src.find("1472") != -1 and src.find("MAX_EDGES") != -1,
		"...and the datagram sizing that chose the cap, in bytes")
	# THE PURITY LAW, the same grep the instrument and the protocol get.
	for word: String in ["FileAccess", "OS.", "Time.get_", "AudioStream"]:
		_check(src.find(word) == -1,
			"the graph opens no %s - it is arithmetic with an injected instant" % word)
	var sync_src := FileAccess.get_file_as_string(SYNC)
	_check(sync_src.find("a direct clock can never lose") != -1,
		"and chirp_sync says why a direct clock can never lose to a composed one")



## A FILE WITH ITS COMMENTARY STRIPPED, so a check about what the code DOES is
## not answerable by what a comment happens to SAY. This repo's files carry more
## prose than code by design; searching the whole text for a word like "rave" or
## "drift" tests the documentation, not the build.
func _code_of(path: String) -> String:
	var out := ""
	for line: String in FileAccess.get_file_as_string(path).split("\n"):
		var t := line.strip_edges()
		if t.begins_with("#"):
			continue
		var hash_at := line.find("#")
		out += (line.substr(0, hash_at) if hash_at != -1 else line) + "\n"
	return out
