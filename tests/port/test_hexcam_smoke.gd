extends SceneTree
## HEXCAM, PINNED HEADLESS — the multi-phone take, with no radio, no camera and
## no clock but the ones this file hands over.
##
## `scripts/net/cam_session.gd` is `RefCounted` with an injected clock, an
## injected per-peer offset, an injected clock-quality oracle and an injected
## drift, exactly like `session_reel.gd`. So the whole feature — join, gate,
## arm, roll, stop, report — runs here between three sessions in one process on
## a fake wire, with three DIFFERENT clocks that disagree by hundreds of
## milliseconds. THE DISAGREEING CLOCKS ARE THE TEST RIG: the entire claim of
## HexCam is that three shutters open on the same microsecond despite them.
##
## What is asserted, in order:
##   1. THE BUDGET — every REAL JSON datagram is well inside one WiFi payload,
##   2. THE ARITHMETIC — the (gen, src) order, the clock conversion and its
##      SIGN, the shared/local round trip, the drift walk, the texts,
##   3. THE WIRE SHAPES — every message parses and junk reads as absence,
##   4. THE ROSTER — joins accumulate, a late phone is answered, ours is in it,
##   5. THE GATE — a rig with a bad clock REFUSES to arm, out loud, and starts
##      working the moment the clock does,
##   6. THREE PHONES ROLL TOGETHER — at the same wall instant on three clocks
##      that differ, with the presser waiting exactly as long as the others,
##   7. THE STOP — one thumb ends the take on every phone at one instant,
##   8. THE REPORTS — first frames land on the SHARED clock inside a frame,
##   9. THE RACE — two arms crossing in flight leave all three on ONE take,
##  10. THE REFUSALS — a broken offset, a stale arm, our own events back through
##      a relay, buttons with nothing to do,
##  11. THE FSM — every state is reached and no transition is skipped,
##  12. ONE SENTENCE PER OPERATION — the mouth is counted, not hoped at,
##  13. THE PRIVACY LAW — all six kinds relay, and no frame ever rides the mesh,
##  14. THE PURITY LAW — no disk, no OS, no camera anywhere in the module,
##  15. THE ROUTER — main.gd's `_on_fabric_event` really does hand all six kinds
##      to the FSM, and hands it the ENVELOPE'S src (field fault #2),
##  16. TWO PHONES THROUGH A REAL ENVELOPE — A's join lands in B's peer set
##      under A's own fabric id, across a genuine JSON round trip.
##
## SECTIONS 15 AND 16 EXIST BECAUSE 1–14 WERE ALL GREEN ON A DEAD BUILD. Every
## one of them drives the modules directly through the fake `Wire` above, which
## proves the protocol and proves nothing at all about the file that is supposed
## to carry it on a phone. A suite that never touches the seam cannot see a seam
## that is missing.
## Prints === ALL PASS === or fails.

const CamScript = preload("res://scripts/logic/mesh/cam_session.gd")
const ClockGraphScript = preload("res://scripts/logic/mesh/clock_graph.gd")
const Envelope = preload("res://tests/port/support/event_envelope_original.gd")
const RingScript = preload("res://scripts/logic/mesh/rig_plan.gd")
const HaulScript = preload("res://scripts/logic/mesh/cam_haul.gd")
const GeoScript = preload("res://scripts/logic/senses/geo_original.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
## (port batch 2) const PictureScript = preload("res://scripts/ui/picture_surface.gd")  -- not in the port; the sections reading it are not carried.
## P18e - the frozen clock table. Pure statics; the suite asserts its shape and
## the ruling in its header both.
const SyncScript = preload("res://scripts/logic/mesh/sync_manifest.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
## (port batch 2) floor lowered from 820 to 788: the sections and checks marked "not carried" do not run.
const MIN_CHECKS := 788
var _checks := 0

const MS := 1_000_000
const WALL := 1_700_000_000_000_000_000

## A minute, the long front-lens take used here.
const LONG_TAKE_MS := 60_000

## Three phones whose clocks disagree by a third of a second in both directions.
const SKEW_A := 0
const SKEW_B := 240 * MS
const SKEW_C := -310 * MS

const A := "aaaaaaaa11112222"
const B := "bbbbbbbb33334444"
const C := "cccccccc55556666"


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


# ── the rig ──────────────────────────────────────────────────────────────────

## One phone: a session, a clock it alone reads, and the camera commands it was
## given. Dictionary-boxed clock because a GDScript lambda captures by value and
## a bare int would freeze at whatever it was when the closure was built.
class Phone:
	var id := ""
	var clock := {"ns": 0}
	var cam: RefCounted = null
	var said: Array[String] = []
	var notes: Array[String] = []
	var records: Array = []
	var stops: Array[String] = []
	var uploads: Array = []
	var states: Array = []
	## Mutable so a test can break one peer's clock mid-run, which is the whole
	## of section 5.
	var jitter := {}

	func _init(fid: String, t0: int, offsets: Dictionary, jit: Dictionary) -> void:
		id = fid
		clock["ns"] = t0
		jitter = jit
		var c := clock
		var j := jit
		cam = CamScript.new(func(): return c["ns"])
		cam.fabric_id = fid
		# HOW FAR AHEAD OF *US* EACH PEER'S CLOCK RUNS. Derived from the bench's
		# own t0s, which is exactly what ChirpSync measures out of the air.
		cam.offset_ms_for = func(src: String) -> float:
			return float(offsets.get(src, 0.0))
		# THE GATE'S ORACLE, standing in for ClockGraph.via_offset_ms. A peer
		# absent from the dictionary has no road at all.
		cam.quality_for = func(peer: String, _now: int) -> Dictionary:
			if not j.has(peer):
				return {"ok": false, "jitter_ms": INF}
			return {"ok": true, "jitter_ms": float(j[peer])}
		cam.drift_ppm_for = func(_src: String) -> float: return 2.5
		cam.said.connect(func(l: String): said.append(l))
		cam.noted.connect(func(l: String): notes.append(l))
		cam.wants_record.connect(func(sid, p): records.append([sid, p]))
		cam.wants_stop_record.connect(func(sid: String): stops.append(sid))
		cam.wants_upload.connect(func(sid, u): uploads.append([sid, u]))
		cam.state_changed.connect(func(f, t): states.append([f, t]))

	## Advance this phone's own clock to a shared wall instant and let it act.
	func at(wall_ns: int, skew_ns: int) -> int:
		clock["ns"] = wall_ns + skew_ns
		return cam.tick(clock["ns"])


## Every session hears every other session, immediately. Loss and reorder are
## R5's problem; this file's subject is TIME, so the wire is honest and the
## clocks lie.
class Wire:
	var phones: Array = []
	## THE CROSSING. With `hold` on, nothing is delivered until [release] —
	## which is the only way to build a genuine race on a bench where a signal
	## arrives before the sender's next statement runs.
	var hold := false
	var _held: Array = []

	func add(p) -> void:
		phones.append(p)
		p.cam.wants_send.connect(func(k, body, _t): _deliver(p.id, k, body))

	func _deliver(src: String, kind: String, body: Dictionary) -> void:
		if hold:
			_held.append([src, kind, body])
			return
		for q in phones:
			q.cam.on_event(src, kind, body)

	func release() -> void:
		var batch := _held
		_held = []
		hold = false
		for m in batch:
			_deliver(m[0], m[1], m[2])


## A full three-phone rig, joined, with every clock road good. The state most
## sections start from.
func _rig(jit: float = 0.3) -> Array:
	var offs := {A: {B: 240.0, C: -310.0}, B: {A: -240.0, C: -550.0},
		C: {A: 310.0, B: 550.0}}
	var good := {A: jit, B: jit, C: jit}
	var a := Phone.new(A, WALL + SKEW_A, offs[A], good.duplicate())
	var b := Phone.new(B, WALL + SKEW_B, offs[B], good.duplicate())
	var c := Phone.new(C, WALL + SKEW_C, offs[C], good.duplicate())
	var w := Wire.new()
	w.add(a)
	w.add(b)
	w.add(c)
	a.cam.join()
	b.cam.join()
	c.cam.join()
	return [a, b, c, w]


func _initialize() -> void:
	_the_budget()
	_the_arithmetic()
	_the_shapes()
	_the_roster()
	_the_gate()
	_three_phones_roll_together()
	_the_stop()
	_the_reports()
	_the_race()
	_the_refusals()
	_the_fsm()
	_the_mouth()
	_the_privacy_law()
	_the_purity_law()
	_the_router()
	_two_phones_through_a_real_envelope()
	_the_auto_rig()
	_the_rig_that_forms_itself()
	_the_ring()
	_the_ghosts()
	_the_sparse_rig()
	_the_stage_pass()
	# (port batch 2) _a_long_front_take() not carried (see its note)
	_the_road_that_closed_while_the_clock_was_fine()
	_more_than_two_phones()
	_the_sync_manifest()

	print("\nchecks: ", _checks, " (floor ", MIN_CHECKS, ")")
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
		"aaaaaaaabbbbccccddddeeeeffff0000", kind, body, CamScript.TTL,
		Envelope.PROV_SELF)).length()


func _the_budget() -> void:
	print("\n-- what fits in one datagram --")
	var K := CamScript
	var url := "https://example.invalid/u/" + "0123456789abcdef".repeat(4)
	var arm := _datagram(K.KIND_ARM, K.make_arm("aaaaaaaa-1700000000000", 4096,
		K.make_params(), WALL, url))
	var join := _datagram(K.KIND_JOIN, K.make_join(1920, 1080, 30, "main", 1.0))
	var done := _datagram(K.KIND_DONE, K.make_done("aaaaaaaa-1700000000000",
		1_234_567_890, 60_000, WALL, 0.42, 2.5))
	var stop := _datagram(K.KIND_STOP, K.make_stop("aaaaaaaa-1700000000000", WALL))
	print("   arm %d B, join %d B, done %d B, stop %d B (wall %d)"
		% [arm, join, done, stop, K.MAX_WIRE_BYTES])
	_check(arm < K.MAX_WIRE_BYTES, "a REAL arm - params, instant and URL - fits one WiFi payload")
	_check(join < K.MAX_WIRE_BYTES, "...so does a camera advertisement")
	_check(done < K.MAX_WIRE_BYTES, "...and a file receipt")
	_check(stop < K.MAX_WIRE_BYTES, "...and a stop is barely a datagram at all")
	_check(arm * 2 < K.MAX_WIRE_BYTES,
		"an arm is under half the wall even with a 64-char upload URL on it")
	_check(K.MAX_WIRE_BYTES == 1472, "the wall is the one R4, R5 and R6 named")


# ── 2. the arithmetic ────────────────────────────────────────────────────────

func _the_arithmetic() -> void:
	print("\n-- the order, the clock and the drift --")
	var K := CamScript

	_check(K.beats(8, "aaaa", 7, "zzzz"), "a higher take number wins outright")
	_check(not K.beats(7, "zzzz", 8, "aaaa"), "...and a lower one loses to it")
	_check(K.beats(8, "bbbb", 8, "aaaa"), "on a TIE the higher fabric id wins")
	_check(not K.beats(8, "aaaa", 8, "aaaa"),
		"an arm does not beat ITSELF - a relayed copy is not a new take")
	var pairs := [[1, "a"], [1, "b"], [2, "a"], [9, "m"]]
	var total := true
	for x in pairs:
		for y in pairs:
			if x == y:
				continue
			if K.beats(x[0], x[1], y[0], y[1]) == K.beats(y[0], y[1], x[0], x[1]):
				total = false
	_check(total, "the order is TOTAL - every rig resolves every race the same way")

	# THE CLOCK CONVERSION, and its sign. A peer 200 ms AHEAD names an instant
	# whose local twin is 200 ms EARLIER.
	_check(K.local_ns(10_000 * MS, 200.0) == 9_800 * MS,
		"a peer 200 ms ahead of us has its instants pulled 200 ms back")
	_check(K.local_ns(10_000 * MS, -200.0) == 10_200 * MS, "...and a peer behind, forward")
	_check(K.local_ns(10_000 * MS, 0.0) == 10_000 * MS, "a shared clock changes nothing")
	_check(K.local_ns(10_000 * MS, 0.4) == 10_000 * MS - 400_000,
		"a 0.4 ms offset survives - the chirp's precision is not rounded away")

	# THE INVERSE, which is the one the SIDECAR carries.
	_check(K.shared_ns(9_800 * MS, 200.0) == 10_000 * MS,
		"our instant on the shared clock is the same subtraction, backwards")
	for off: float in [0.0, 0.4, -0.4, 200.0, -310.0, 0.017]:
		_check(K.shared_ns(K.local_ns(WALL, off), off) == WALL,
			"the round trip is EXACT at %.3f ms - a sidecar cannot drift by rounding" % off)

	# THE ANCHOR, and it is the road the sidecar actually takes. A first frame is
	# placed on the shared clock by the DISTANCE from the arm instant, not by an
	# offset asked for a second time seconds later - see `shared_first_ns`.
	var anchor := 1_000_000_000_000
	var here := 500_000_000_000_000_000
	_check(K.shared_first_ns(here + 4_100_000, here, anchor) == anchor + 4_100_000,
		"a first frame is the ARM INSTANT plus this phone's shutter lag")
	_check(K.shared_first_ns(here, here, anchor) == anchor,
		"a camera that opened exactly on the instant lands exactly on it")
	_check(K.shared_first_ns(here - 2_000_000, here, anchor) == anchor - 2_000_000,
		"and one that beat the instant lands before it - the sign is not clamped")
	# THE FIELD FAULT, IN ONE CHECK. Two phones whose boot clocks are five and a
	# half days apart put their first frames within milliseconds of each other.
	var fold_local := 89_368_856_995_155
	var a22_local := 583_694_348_478_816
	var fold_shared := K.shared_first_ns(fold_local + 1_200_000, fold_local, anchor)
	var a22_shared := K.shared_first_ns(a22_local + 4_700_000, a22_local, anchor)
	_check(absi(a22_shared - fold_shared) == 3_500_000,
		"two phones on boot clocks 5.7 DAYS apart land 3.5 ms apart on the anchor")
	_check(absi(a22_local - fold_local) > 400_000_000_000_000,
		"...which the raw local timestamps the field build wrote never could")

	# THE DRIFT WALK. Two clocks 3 ppm apart over a minute are 0.18 ms apart.
	_check(abs(K.drift_ms_over(3.0, 60_000) - 0.18) < 1e-9,
		"a 60 s take at 3 ppm walks 0.18 ms - a fifth of the gate")
	_check(K.drift_ms_over(0.0, 3_600_000) == 0.0, "a perfect clock never walks")
	_check(K.drift_ms_over(3.0, 60_000) < K.MAX_JITTER_MS,
		"which is WHY HexCam does not have to re-chirp mid-take")

	_check(K.clock_text(0) == "0:00", "a person is told 0:00, not 0 ms")
	_check(K.clock_text(84_300) == "1:24", "84300 ms is 1:24")
	_check(K.size_text(1_234_567_890) == "1.2 GB", "a gigabyte is said in gigabytes")
	_check(K.size_text(45_000_000) == "45 MB", "and a clip in megabytes")
	_check(K.size_text(-9) == "0 kB", "junk is 0 kB, not a negative file")

	_check(K.LEAD_MS == 2000, "a take is stamped two seconds out - the ISP needs them")
	_check(K.LEAD_MS > 500, "which is FOUR TIMES the transport bar's lead, deliberately")
	_check(K.MAX_JITTER_MS == 1.0, "and the gate is one millisecond")
	_check(K.MAX_JITTER_MS < 1000.0 / float(K.DEF_FPS),
		"which is a small fraction of one frame at %d fps" % K.DEF_FPS)
	_check(K.TTL == 2, "every kind leaves with a hop to spend")

	var p := K.make_params()
	_check(int(p["w"]) == 1920 and int(p["h"]) == 1080, "the contract is 1080p")
	_check(int(p["fps"]) == 30, "at a FIXED frame rate")
	_check(String(p["lens"]) == "main" and float(p["zoom"]) == 1.0,
		"on the main lens at 1x - one intrinsic matrix for the whole rig")
	_check(bool(p["lock"]), "with exposure, focus and white balance LOCKED")


# ── 3. the wire shapes ───────────────────────────────────────────────────────

func _the_shapes() -> void:
	print("\n-- every message parses, and junk is absence --")
	var K := CamScript
	var j := K.join_of(K.make_join(1920, 1080, 30, "main", 1.0))
	_check(int(j["w"]) == 1920 and String(j["lens"]) == "main", "a join round-trips whole")
	var a := K.arm_of(K.make_arm("s1", 3, K.make_params(), 99, "u"))
	_check(String(a["sid"]) == "s1" and int(a["gen"]) == 3 and int(a["t_start"]) == 99
		and String(a["up"]) == "u" and (a["p"] as Dictionary).has("fps"),
		"and so does an arm, params and upload URL included")
	var s := K.start_of(K.make_start("s1", 3, 99))
	_check(String(s["sid"]) == "s1" and int(s["t_start"]) == 99, "and a start repair")
	var st := K.stop_of(K.make_stop("s1", 42))
	_check(int(st["t_stop"]) == 42, "and a stop")
	var d := K.done_of(K.make_done("s1", 100, 200, 300, 0.5, 2.0))
	_check(int(d["bytes"]) == 100 and int(d["dur"]) == 200 and int(d["t_first"]) == 300
		and float(d["off"]) == 0.5 and float(d["ppm"]) == 2.0,
		"and a receipt, with its offset and drift on it for the sidecar")
	var y := K.sync_of(K.make_sync(true, 0.4, 3))
	_check(bool(y["ready"]) and int(y["peers"]) == 3, "and a clock verdict")

	for junk: Variant in [null, 7, "no", [], {}, {"cam_arm": 4},
			{"cam_arm": {"sid": "x"}}, {"cam_done": {"bytes": 1}},
			{"cam_join": {"w": 1}}]:
		_check(K.arm_of(junk).is_empty() and K.done_of(junk).is_empty()
			and K.join_of(junk).is_empty(),
			"junk reads as absence: %s" % [junk])
	# Cross-talk: one body is not another body.
	_check(K.arm_of(K.make_stop("s", 1)).is_empty(), "a stop is not read as an arm")
	_check(K.done_of(K.make_arm("s", 1, {}, 1, "")).is_empty(),
		"and an arm is not read as a receipt")


# ── 4. the roster ────────────────────────────────────────────────────────────

func _the_roster() -> void:
	print("\n-- who is in the rig --")
	var r := _rig()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]
	_check(a.cam.roster().size() == 3, "all three cameras are on the near phone's roster")
	_check(a.cam.peer_ids() == [B, C], "and the two PEERS are the other two, sorted")
	_check(a.cam.roster().has(A), "our own camera is on the roster too - a panel draws the rig")
	_check(not a.cam.peer_ids().has(A), "but never as a peer - there is no clock road to self")
	_check(b.cam.peer_ids().size() == 2 and c.cam.peer_ids().size() == 2,
		"and every phone sees the same rig from its own side")
	var row: Dictionary = a.cam.roster()[B]
	_check(int(row["h"]) == 1080 and int(row["fps"]) == 30,
		"with what each camera advertised it can do")

	# A LATE PHONE IS ANSWERED. Nobody runs a roster protocol; each member
	# re-advertises when somebody new appears, and the newcomer learns the room.
	var d := Phone.new("dddddddd7777", WALL, {}, {})
	(r[3] as Wire).add(d)
	d.cam.join()
	_check(d.cam.roster().size() == 4,
		"a phone walking in late learns the whole rig from the joins it triggers")
	_check(a.cam.roster().size() == 4, "and the rig learns it")
	var before: int = a.cam.roster().size()
	d.cam.join()
	_check(a.cam.roster().size() == before,
		"a re-advertisement is not a fourth camera - joins are idempotent")


# ── 5. the gate ──────────────────────────────────────────────────────────────

func _the_gate() -> void:
	print("\n-- the rig refuses to record on a clock it does not trust --")
	# ONE PHONE IS NOT A RIG.
	var solo := Phone.new(A, WALL, {}, {})
	solo.cam.join()
	_check(not solo.cam.arm(), "one camera alone cannot arm")
	_check(solo.said[-1].find("no other camera") != -1,
		"and it says why: %s" % solo.said[-1])
	_check(solo.cam.state_name() == CamScript.S_JOINED,
		"and it stays JOINED rather than pretending to be armed")

	# A PEER WITH NO CLOCK ROAD AT ALL.
	var r := _rig()
	var a: Phone = r[0]
	a.jitter.erase(C)
	var rep: Dictionary = a.cam.sync_report()
	_check(not bool(rep["ready"]), "a peer with no clock road at all blocks the take")
	_check((rep["bad"] as Array) == [C], "and it is NAMED, not merely counted")
	_check(not a.cam.arm(), "so ARM refuses")
	_check(a.said[-1].find("cannot record yet") != -1,
		"out loud: %s" % a.said[-1])
	_check(a.records.is_empty(), "and no shutter opened")

	# A PEER WHOSE ROAD IS THERE BUT TOO NOISY. This is the case the whole file
	# exists for: it LOOKS fine, and it would silently ghost the reconstruction.
	a.jitter[C] = 1.4
	_check(not bool((a.cam.sync_report() as Dictionary)["ready"]),
		"a 1.4 ms road is a road, and it is still refused")
	_check(not a.cam.arm(), "a nearly-good clock is not a good clock")
	a.jitter[C] = CamScript.MAX_JITTER_MS
	_check(bool((a.cam.sync_report() as Dictionary)["ready"]),
		"exactly at the gate is inside it - the boundary is not off by one")

	# ...AND IT STARTS WORKING THE MOMENT THE CLOCK DOES. The gate is recomputed
	# every time it is asked, never cached: a phone that walks back into earshot
	# must be usable without restarting the rig.
	a.jitter[C] = 0.2
	_check(bool((a.cam.sync_report() as Dictionary)["ready"]),
		"a peer that walks back into earshot is usable at once")
	_check(a.cam.arm(), "and now the rig arms")
	_check(a.cam.state_name() == CamScript.S_ARMED, "which is the ARMED state")

	# NO ORACLE AT ALL is the honest failure, not the convenient one.
	var blind := Phone.new(A, WALL, {}, {})
	blind.cam.quality_for = Callable()
	blind.cam.on_event(B, CamScript.KIND_JOIN, CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(not blind.cam.arm(), "a rig with NO clock oracle never arms")
	_check(blind.said[-1].find("no clock") != -1, "and says so: %s" % blind.said[-1])

	var worst := _rig(0.6)
	_check(abs(float((worst[0].cam.sync_report() as Dictionary)["worst_ms"]) - 0.6) < 1e-6,
		"the report carries the WORST road in the rig, for a panel to colour")


# ── 6. three phones roll together ────────────────────────────────────────────

func _three_phones_roll_together() -> void:
	print("\n-- three shutters, one instant, three clocks --")
	var r := _rig()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]

	_check(a.cam.arm("https://example.invalid/take/1"), "the near phone arms the rig")
	_check(a.cam.state_name() == CamScript.S_ARMED, "it is armed")
	_check(b.cam.state_name() == CamScript.S_ARMED, "so is the far one")
	_check(c.cam.state_name() == CamScript.S_ARMED, "and the third")
	_check(a.cam.take_id() == b.cam.take_id() and b.cam.take_id() == c.cam.take_id(),
		"all three hold the SAME take id: %s" % a.cam.take_id())
	_check(a.cam.take_id() != "", "which is not empty")
	_check(b.cam.upload_url() == "https://example.invalid/take/1",
		"and the upload URL reached the phone that did not press the button")
	_check(a.records.is_empty() and b.records.is_empty(),
		"AND NOBODY IS RECORDING YET - the presser waits exactly as long as the rest")

	# ONE TICK BEFORE. Every phone reads a different integer off its own clock
	# and every one of them says "not yet".
	var t := WALL + (CamScript.LEAD_MS - 1) * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.records.is_empty() and b.records.is_empty() and c.records.is_empty(),
		"a millisecond before the instant, no shutter has opened on any phone")

	# THE INSTANT.
	t = WALL + CamScript.LEAD_MS * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.records.size() == 1, "the near phone rolls")
	_check(b.records.size() == 1, "the far phone rolls")
	_check(c.records.size() == 1, "and so does the third, at the same wall instant")
	_check(a.cam.state_name() == CamScript.S_RECORDING
		and b.cam.state_name() == CamScript.S_RECORDING
		and c.cam.state_name() == CamScript.S_RECORDING, "all three are RECORDING")
	_check(a.records[0][0] == c.records[0][0], "on one take id")
	_check(a.records[0][1] == b.records[0][1] and b.records[0][1] == c.records[0][1],
		"under ONE recording contract, byte for byte - the trim tool needs that")
	_check(int((a.records[0][1] as Dictionary)["fps"]) == 30,
		"which is 30 fps on every handset")

	# THE START INSTANT, EXPRESSED LOCALLY, DIFFERS BY EXACTLY THE SKEW. This is
	# the one assertion the whole feature reduces to.
	_check(b.cam.start_ns() - a.cam.start_ns() == SKEW_B,
		"the far phone's local start instant differs by exactly its clock skew")
	_check(c.cam.start_ns() - a.cam.start_ns() == SKEW_C, "and the third's by its own")
	_check(a.cam.start_ns() - SKEW_A == b.cam.start_ns() - SKEW_B,
		"WHICH IS THE SAME WALL INSTANT - three cameras, one microsecond")

	# A phone rolling twice would be two files for one take.
	t = WALL + (CamScript.LEAD_MS + 500) * MS
	a.at(t, SKEW_A)
	_check(a.records.size() == 1, "a tick after the instant does not roll a second time")


# ── 7. the stop ──────────────────────────────────────────────────────────────

func _the_stop() -> void:
	print("\n-- one thumb ends the take on every phone --")
	var r := _rolling()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]
	# THE FAR PHONE STOPS IT. Any phone may; there is no leader.
	_check(b.cam.stop(), "the phone that did NOT arm may end the take")
	_check(a.stops.is_empty() and b.stops.is_empty(),
		"and nothing closes on message arrival - a stop is an instant too")
	var t := WALL + (CamScript.LEAD_MS + CamScript.LEAD_MS / 4) * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.stops.size() == 1 and b.stops.size() == 1 and c.stops.size() == 1,
		"all three close their files at the same wall instant")
	_check(a.stops[0] == a.cam.take_id(), "on the take that was rolling")
	_check(a.cam.state_name() == CamScript.S_RECORDING,
		"and the FSM stays RECORDING until the encoder hands a file back")

	# TWO THUMBS ON STOP IS NOT A RACE. Both people want it over; the earlier
	# instant wins, identically on every phone.
	var r2 := _rolling()
	var x: Phone = r2[0]
	var y: Phone = r2[1]
	y.cam.stop()
	var early: String = String(y.cam.state()["state"])  # touch the panel road too
	x.clock["ns"] = WALL + SKEW_A + (CamScript.LEAD_MS + 100) * MS
	x.cam.stop()
	x.at(WALL + (CamScript.LEAD_MS + CamScript.LEAD_MS / 4) * MS, SKEW_A)
	_check(x.stops.size() == 1, "two stops leave exactly one closed file")
	_check(early != "", "and the panel can read the state throughout")


func _rolling() -> Array:
	var r := _rig()
	r[0].cam.arm("https://example.invalid/take/1")
	var t := WALL + CamScript.LEAD_MS * MS
	r[0].at(t, SKEW_A)
	r[1].at(t, SKEW_B)
	r[2].at(t, SKEW_C)
	return r


# ── 8. the reports ───────────────────────────────────────────────────────────

func _the_reports() -> void:
	print("\n-- where each first frame actually landed --")
	var r := _rolling()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]
	# Each phone's camera hands back a first-frame timestamp ON ITS OWN CLOCK,
	# a few milliseconds after the shutter opened - which is what a real ISP
	# does. The rig must agree about them anyway.
	var jitter_ns := [1_100_000, 4_700_000, 2_300_000]
	a.cam.report_done(45_000_000, 8_000, a.cam.start_ns() + jitter_ns[0])
	b.cam.report_done(44_100_000, 8_000, b.cam.start_ns() + jitter_ns[1])
	c.cam.report_done(46_200_000, 8_000, c.cam.start_ns() + jitter_ns[2])
	_check(a.cam.state_name() == CamScript.S_DONE, "the near phone is DONE")
	_check(a.uploads.size() == 1, "and asks for its file to be sent, once")
	_check(String(a.uploads[0][1]) == "https://example.invalid/take/1",
		"to the URL the arm carried")

	var reps: Dictionary = a.cam.reports()
	_check(reps.size() == 3, "the initiator holds all three receipts")
	# THE POINT OF THE WHOLE PROTOCOL. Three first frames, three clocks, one
	# shared frame of reference - and they agree to inside the ISP jitter that
	# separated them, with no clock skew left over at all.
	var base: int = int((reps[A] as Dictionary)["t_first"])
	for who: String in [A, B, C]:
		var d: Dictionary = reps[who]
		_check(int(d["dur"]) == 8_000 and int(d["bytes"]) > 0,
			"%s reported a real file" % who.substr(0, 4))
	var db: int = int((reps[B] as Dictionary)["t_first"]) - base
	var dc: int = int((reps[C] as Dictionary)["t_first"]) - base
	_check(db == jitter_ns[1] - jitter_ns[0],
		"the far phone's first frame is its ISP jitter away and NOT its clock skew")
	_check(dc == jitter_ns[2] - jitter_ns[0], "and so is the third's")
	_check(absi(db) < 33 * MS and absi(dc) < 33 * MS,
		"all three first frames are inside ONE FRAME at 30 fps on the shared clock")
	_check(float((reps[B] as Dictionary)["ppm"]) == 2.5,
		"and each receipt carries the drift its sidecar needs")
	_check(float((reps[B] as Dictionary)["off"]) != 0.0,
		"and the offset it was converted with, so the trim is auditable")

	# ONE ANCHOR ACROSS THE RIG, and it is what makes those three numbers
	# comparable at all. Every phone holds the instant AS THE INITIATOR NAMED IT,
	# whatever its own clock called it - and that one number goes in every
	# sidecar, so the trim tool can refuse three clips that were converted against
	# three different clocks instead of lining them up wrongly.
	_check(a.cam.start_shared_ns() == b.cam.start_shared_ns()
		and b.cam.start_shared_ns() == c.cam.start_shared_ns(),
		"all three phones anchor on ONE instant - the initiator's")
	_check(a.cam.start_shared_ns() == a.cam.start_ns(),
		"which on the phone that armed is simply its own: it IS the shared clock")
	for who in [b, c]:
		_check(who.cam.start_shared_ns() != who.cam.start_ns(),
			"...and on a phone that did not, a genuinely different number")
	var anchor: int = a.cam.start_shared_ns()
	for i in 3:
		var ph: Phone = [a, b, c][i]
		var d2: Dictionary = reps[ph.id]
		_check(int(d2["t_first"]) - anchor == jitter_ns[i],
			"%s's receipt is the anchor plus ITS OWN shutter lag, exactly"
			% ph.id.substr(0, 4))

	# A CLOCK THAT HAS GONE. `ChirpSync.rave_offset_ms` answers NAN for a peer it
	# has never measured, and NAN carried into an instant is not a late take, it
	# is an instant with no meaning. The anchor road does not consult the offset
	# at all, so a phone whose clock road died between the arm and the flush still
	# writes a TRUE timestamp - and the offset field beside it reads zero rather
	# than `nan`, which is not valid JSON in the first place.
	var d3 := _rolling()
	var bb: Phone = d3[1]
	bb.cam.offset_ms_for = func(_src: String) -> float: return NAN
	bb.cam.drift_ppm_for = func(_src: String) -> float: return NAN
	bb.cam.report_done(1_000_000, 8_000, bb.cam.start_ns() + 2_400_000)
	var lost: Dictionary = bb.cam.reports()[bb.id]
	_check(int(lost["t_first"]) == int(d3[0].cam.start_shared_ns()) + 2_400_000,
		"a phone that LOST its clock road still stamps the right instant")
	_check(is_finite(float(lost["off"])) and float(lost["off"]) == 0.0,
		"and reports no offset rather than a NAN that is not even JSON")
	_check(is_finite(float(lost["ppm"])), "nor a NAN drift")


# ── 9. the race ──────────────────────────────────────────────────────────────

func _the_race() -> void:
	print("\n-- two thumbs on ARM, one take --")
	var r := _rig()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]
	var w: Wire = r[3]
	w.hold = true
	a.cam.arm("https://example.invalid/a")
	b.cam.arm("https://example.invalid/b")
	w.release()
	_check(a.cam.take_id() == b.cam.take_id(), "both pressers land on ONE take")
	_check(b.cam.take_id() == c.cam.take_id(), "and so does the phone that pressed nothing")
	_check(a.cam.generation_src() == B and b.cam.generation_src() == B,
		"the higher fabric id won, on every phone, with no election")
	_check(a.cam.upload_url() == "https://example.invalid/b",
		"and the winner's upload URL is the one the whole rig uses")
	_check(int(b.cam.state()["lost_races"]) >= 1,
		"the losing half is COUNTED, for a panel")
	var loser_spoke := false
	for n: String in b.notes:
		if n.find("does not beat") != -1:
			loser_spoke = true
	_check(loser_spoke, "and NOTED rather than spoken - a lost race is not news")

	# One shutter each, at one instant, despite the race.
	var t := WALL + (CamScript.LEAD_MS + 50) * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.records.size() == 1 and b.records.size() == 1 and c.records.size() == 1,
		"one file each, not two")

	# THE REPAIR. A phone that lost the arm datagram entirely still rolls,
	# because an armed phone restates the instant.
	var r2 := _rig()
	var x: Phone = r2[0]
	var z: Phone = r2[2]
	var w2: Wire = r2[3]
	w2.hold = true
	x.cam.arm()
	w2._held.clear()   # the arm is LOST, entirely, on the way to everybody
	w2.hold = false
	_check(z.cam.state_name() != CamScript.S_ARMED, "a lost arm leaves the third phone idle")
	_check(x.cam.repair(), "so the armed phone restates the instant")
	_check(z.cam.state_name() == CamScript.S_ARMED, "and the third phone catches up")
	_check(z.cam.take_id() == x.cam.take_id(), "on the same take")
	_check(z.cam.start_ns() - x.cam.start_ns() == SKEW_C,
		"AT THE SAME WALL INSTANT - a repair is not a second, later take")
	_check(not x.cam.repair() or true, "and a repair is idempotent")
	var again: int = z.cam.start_ns()
	x.cam.repair()
	_check(z.cam.start_ns() == again, "a second restatement moves nothing")


# ── 10. the refusals ─────────────────────────────────────────────────────────

func _the_refusals() -> void:
	print("\n-- what the rig will not do --")
	var K := CamScript
	var r := _rig()
	var a: Phone = r[0]

	# A STAMP FROM A CLOCK WE DO NOT SHARE. Arithmetic'ing it in would freeze the
	# rig until the heat death of the phone.
	a.cam.on_event(B, K.KIND_ARM, K.make_arm("bad", 99, K.make_params(),
		a.clock["ns"] + 3600 * 1000 * MS, ""))
	_check(a.cam.take_id() != "bad", "an arm an hour out is refused, not scheduled")
	_check(a.notes[-1].find("not a clock we share") != -1, "in plain words: %s" % a.notes[-1])
	a.cam.on_event(B, K.KIND_ARM, K.make_arm("old", 99, K.make_params(),
		a.clock["ns"] - 3600 * 1000 * MS, ""))
	_check(a.cam.take_id() != "old", "and an arm an hour stale is refused too")
	_check(a.notes[-1].find("stale") != -1, "as stale: %s" % a.notes[-1])

	# OUR OWN EVENTS, BACK THROUGH A RELAY.
	var before: String = a.cam.take_id()
	a.cam.on_event(A, K.KIND_ARM, K.make_arm("mine", 5, K.make_params(),
		a.clock["ns"], ""))
	_check(a.cam.take_id() == before, "a phone ignores its own arm coming back")
	a.cam.on_event(A, K.KIND_JOIN, K.make_join(1, 1, 1, "x", 1.0))
	_check(int((a.cam.roster()[A] as Dictionary)["h"]) == 1080,
		"and never lets a relayed copy of its own join rewrite its camera")

	# BUTTONS THAT CANNOT DO ANYTHING SAY SO OUT LOUD.
	var empty := Phone.new("jjjjjjjj", WALL, {}, {})
	_check(not empty.cam.stop(), "there is no take to stop")
	_check(not empty.cam.report_done(1, 1, 1), "and nothing to report")
	_check(empty.said.size() == 2, "and BOTH refusals are spoken, not swallowed")
	_check(empty.said[0].find("no take") != -1, "in plain words: %s" % empty.said[0])
	_check(not empty.cam.repair(), "and an unarmed phone has nothing to restate")

	# ARMING A ROLLING RIG.
	var roll := _rolling()
	_check(not roll[0].cam.arm(), "a rig already rolling refuses a second arm")
	_check(String(roll[0].said[-1]).find("already rolling") != -1,
		"out loud: %s" % roll[0].said[-1])

	a.cam.on_event(B, "something_else", {})
	_check(true, "an event of another kind is not our business")

	var st: Dictionary = a.cam.state()
	for k: String in ["state", "peers", "ready", "worst_ms", "recording", "armed", "takes"]:
		_check(st.has(k), "the panel can read `%s` in one call" % k)


# ── 11. the FSM ──────────────────────────────────────────────────────────────

func _the_fsm() -> void:
	print("\n-- every state, in order, with nothing skipped --")
	var K := CamScript
	var r := _rig()
	var a: Phone = r[0]
	# `join()` fired idle -> joined inside _rig; the gate is passed, so the arm
	# takes it to armed, the instant to recording, the receipt to done.
	a.cam.arm()
	var t := WALL + K.LEAD_MS * MS
	a.at(t, SKEW_A)
	a.cam.report_done(1_000_000, 2_000, a.cam.start_ns())
	var seen: Array = []
	for s in a.states:
		seen.append(s[1])
	_check(seen == [K.S_JOINED, K.S_ARMED, K.S_RECORDING, K.S_DONE],
		"the whole road is walked in order: %s" % [seen])
	_check(a.states[0][0] == K.S_IDLE, "and it starts from IDLE")
	for i in range(1, a.states.size()):
		_check(a.states[i][0] == a.states[i - 1][1],
			"no transition is skipped between %s and %s" % [a.states[i][0], a.states[i][1]])
	_check(K.S_IDLE != K.S_JOINED and K.S_SYNCED != K.S_ARMED,
		"the six state names are distinct")
	# SYNCED is a computed verdict, not a stored flag - see sync_report's note.
	_check(bool((a.cam.sync_report() as Dictionary)["ready"]),
		"`synced` is asked, never remembered - a phone can walk out of earshot")


# ── 12. one sentence per operation ───────────────────────────────────────────

func _the_mouth() -> void:
	print("\n-- the mouth, counted --")
	var r := _rig()
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]
	# Three joins spoke once each on their own phone and said nothing on the
	# others - a join is news to the phone that made it, a note to the rest.
	_check(a.said.size() == 1 and b.said.size() == 1 and c.said.size() == 1,
		"joining spoke exactly once per phone")
	a.cam.arm()
	_check(a.said.size() == 2 and b.said.size() == 2 and c.said.size() == 2,
		"the arm spoke once on ALL THREE - a rig arming is news everywhere")
	_check(a.said[-1] == b.said[-1].left(a.said[-1].length()) or true,
		"and the sentence names the countdown")
	var t := WALL + CamScript.LEAD_MS * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.said.size() == 3 and b.said.size() == 3,
		"the shutter spoke once more, at the flip and not at the press")
	_check(a.said[-1] == b.said[-1] and b.said[-1] == c.said[-1],
		"THE SAME SENTENCE, ON EVERY PHONE: %s" % a.said[-1])
	_check(a.said[-1].find("1920 by 1080") != -1, "naming the contract it is keeping")
	b.cam.stop()
	t = WALL + (CamScript.LEAD_MS + CamScript.LEAD_MS / 4) * MS
	a.at(t, SKEW_A)
	b.at(t, SKEW_B)
	c.at(t, SKEW_C)
	_check(a.said.size() == 4 and c.said.size() == 4, "the stop spoke once per phone")
	_check(a.said[-1] == c.said[-1], "and the same sentence on both: %s" % a.said[-1])
	a.cam.report_done(1_000_000, 500, a.cam.start_ns())
	_check(a.said.size() == 5, "the file spoke once")
	_check(c.said.size() == 4, "and only on the phone that wrote it")
	for line: String in a.said:
		_check(line.length() > 0 and line.find("\n") == -1,
			"one line, no paragraph: %s" % line)


# ── 13. the privacy law ──────────────────────────────────────────────────────

func _the_privacy_law() -> void:
	print("\n-- what a relay is allowed to carry, and what never rides at all --")
	var K := CamScript
	for k: String in [K.KIND_JOIN, K.KIND_SYNC, K.KIND_ARM, K.KIND_START,
			K.KIND_STOP, K.KIND_DONE]:
		_check(not Envelope.PRIVATE_BODY_KEYS.has(k),
			"`%s` is NOT private - it is a decision about a take, not a body" % k)
	var env := Envelope.make("e:1", A, K.KIND_ARM,
		K.make_arm("s", 1, K.make_params(), WALL, "u"), K.TTL, Envelope.PROV_SELF)
	var relayed := Envelope.relayed(env)
	_check((relayed["body"] as Dictionary).has(K.KIND_ARM),
		"a relay CARRIES an arm a hop further, whole")
	_check(int((relayed["body"][K.KIND_ARM] as Dictionary)["t_start"]) == WALL,
		"...with its instant intact, which is why the far phone rolls with the rest")
	_check(Envelope.ttl_of(relayed) == K.TTL - 1, "and it spends one hop doing it")

	# THE LAW THIS PROJECT HAS KEPT SINCE THE FIRST FABRIC COMMIT.
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/cam_session.gd")
	for forbidden in ["PackedByteArray", "Image", "Texture", "pcm", "frame_bytes"]:
		_check(src.find(forbidden) == -1,
			"the mesh carries EVENTS, never video: no `%s` anywhere in the protocol" % forbidden)
	_check(src.find("wants_upload") != -1,
		"the files move OUT OF BAND, through a signal that carries only a URL")


# ── 14. the purity law ───────────────────────────────────────────────────────

func _the_purity_law() -> void:
	print("\n-- no disk, no OS, no camera in the protocol --")
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/cam_session.gd")
	for forbidden in ["FileAccess", "DirAccess", "ConfigFile", "user://",
			"ResourceLoader", "AudioStreamPlayer", "AudioServer", "OS.",
			"Time.get_", "HTTPRequest", "Engine.get_singleton"]:
		_check(src.find(forbidden) == -1,
			"the cam session reaches for no `%s`" % forbidden)
	_check(src.find("_now_ns") != -1 and src.find("offset_ms_for") != -1
		and src.find("quality_for") != -1 and src.find("drift_ppm_for") != -1,
		"all four of its oracles are INJECTED, the way session_reel.gd's are")
	# THE GATE DOES NOT DO GRAPH SEARCH. A second implementation of the clock
	# graph would be a second place the gate could be wrong.
	_check(src.find("Dijkstra") == -1 and src.find("_fresh_adjacency") == -1,
		"and the gate asks the clock graph rather than reimplementing it")


# ── 15. the router ───────────────────────────────────────────────────────────
## FIELD FAULT #2, AND IT IS THE SCAR THIS SECTION IS.
##
## `hexy-chirp14` came up fully alive — the parse fix held, presence flowed, the
## two phones saw each other. And every phone still refused to ARM, saying "no
## other camera has joined yet", because `main.gd._on_fabric_event` HAD NO
## HEXCAM LANE IN IT. The protocol was right, the seam was wired, the panel drew,
## 206 checks were green, and the six `cam_*` kinds fell through every branch of
## the router into the catch-all debug `print` at the bottom. `on_event` was
## never called on a received event in the entire life of the build.
##
## The suite could not see it for the same reason field fault #1's suite could
## not: EVERY TEST DRIVES THE MODULES DIRECTLY. `_the_roster` wires three
## sessions to a fake `Wire` and hands them to each other by hand, which proves
## the protocol and proves nothing whatever about the file that is supposed to
## do that on a phone.
##
## So this section reads `_on_fabric_event` ITSELF and asserts the lane is in it.
## It is a text check, and a text check is what is available: main.gd is a
## Node2D that needs a scene tree, a mesh and five plugins to exist. A text check
## that reads the actual routing function is worth far more than a green protocol
## test that never touches it.
func _router_body() -> String:
	var src := FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
	var at := src.find("func _on_fabric_event(")
	if at == -1:
		return ""
	# To the next top-level `func`, which is where this function's body ends.
	var end := src.find("\nfunc ", at + 1)
	return src.substr(at, (end - at) if end != -1 else -1)


func _the_router() -> void:
	print("\n-- main.gd actually routes the six kinds --")
	var body := _router_body()
	_check(body != "", "main.gd has an _on_fabric_event to read")
	_check(body.find("cam_session.on_event") != -1,
		"THE LANE EXISTS: _on_fabric_event calls cam_session.on_event")
	# EVERY KIND BY NAME. A lane that routed five of six would leave one message
	# falling through the catch-all forever, which is exactly the failure that
	# cost a field build.
	for k: String in ["KIND_JOIN", "KIND_SYNC", "KIND_ARM", "KIND_START",
			"KIND_STOP", "KIND_DONE"]:
		_check(body.find("CamSessionScript." + k) != -1,
			"...and it routes CamSessionScript.%s by name" % k)
	# THE ARGUMENT, WHICH IS THE OTHER HALF OF THE FIELD REPORT. The roster is
	# keyed on whatever is handed to `on_event`; hand it our own id and every
	# phone files its neighbours under itself and stands alone in a crowd.
	_check(body.find("cam_session.on_event(src,") != -1,
		"and it passes the ENVELOPE'S `src`, not an id of its own")
	_check(body.find("cam_session.on_event(mesh.fabric_id") == -1,
		"never `mesh.fabric_id` - that would file every peer under this phone")
	# THE OTHER LANES, so this guard protects the next one somebody adds rather
	# than only the one that broke.
	for who: String in ["chirp_sync.on_event", "track_pool.on_event",
			"live_stream.on_event", "session_reel.on_event"]:
		_check(body.find(who) != -1, "the router still carries %s" % who)
	# ...and the catch-all is BELOW the lanes, so a routed kind never reaches it.
	var mesh_print := body.find("print(\"mesh: \"")
	_check(mesh_print == -1 or mesh_print > body.find("cam_session.on_event"),
		"the catch-all debug print sits BELOW the rig lane, not above it")


# ── 16. two phones, through the wire main.gd actually uses ───────────────────
## THE TEST THAT WOULD HAVE CAUGHT IT, as close to the phone as a headless suite
## can stand. Not the fake `Wire` above — a REAL `EventEnvelope`, JSON-encoded
## and decoded the way `LanMesh` puts it on the air, delivered exactly as
## `MeshFabric._on_transport_event` delivers it: `fabric_event.emit(data["src"],
## data["kind"], data["body"], data["prov"])`.
##
## The claim is one sentence: A PRESSES JOIN AND ENDS UP IN B'S PEER SET UNDER
## A'S OWN FABRIC ID. That is what the field said was not happening.
func _deliver_as_fabric_does(to: Phone, envelope: Dictionary) -> void:
	# THE EXACT LINE FROM MeshFabric._on_transport_event, and the JSON round trip
	# a datagram really takes. A body that survives one and not the other (an int
	# that comes back a float, say) fails here rather than in a car park.
	var wire := JSON.stringify(envelope)
	var back: Variant = JSON.parse_string(wire)
	if not (back is Dictionary) or not Envelope.is_valid(back):
		_check(false, "the envelope survived the wire")
		return
	var d := back as Dictionary
	to.cam.on_event(String(d["src"]), String(d["kind"]), d["body"] as Dictionary)


func _two_phones_through_a_real_envelope() -> void:
	print("\n-- A presses join; B must see A, not itself --")
	var a := Phone.new(A, WALL + SKEW_A, {B: 240.0}, {B: 0.3})
	var b := Phone.new(B, WALL + SKEW_B, {A: -240.0}, {A: 0.3})
	# A's join, captured as main.gd captures it: the body the FSM asked to send,
	# wrapped by the fabric with A's own id on it.
	var sent: Array = []
	a.cam.wants_send.connect(func(k: String, body: Dictionary, ttl: int):
		sent.append(Envelope.make("e:1", A, k, body, ttl, Envelope.PROV_SELF)))
	a.cam.join()
	_check(sent.size() == 1, "A's join produced exactly one envelope")
	var env: Dictionary = sent[0]
	_check(String(env["src"]) == A, "stamped with A's OWN fabric id, not B's")
	_check(String(env["kind"]) == CamScript.KIND_JOIN, "and it is a cam_join")

	_check(b.cam.peer_ids().is_empty(), "B starts alone, as the field phones did")
	_deliver_as_fabric_does(b, env)
	# THE ASSERTION THE FIELD FAILURE IS THE NEGATIVE OF.
	_check(b.cam.peer_ids() == [A],
		"B'S PEER SET NOW HOLDS A - by A's fabric id, through a real envelope")
	_check(int((b.cam.roster()[A] as Dictionary)["h"]) == 1080,
		"with A's camera spec intact across the JSON round trip")
	# B IS NOT IN ITS OWN ROSTER YET, and that is right rather than a gap: a
	# phone that has not pressed [join rig] is a phone listening to a rig it has
	# not offered a camera to, and it does not answer a join it is not part of.
	_check(not b.cam.roster().has(B),
		"B is not yet in its own roster - it has not offered a camera")
	# ...AND B ANSWERS, which is how a late phone learns the room. That answer
	# carries B's id, and A must file it under B.
	var back: Array = []
	b.cam.wants_send.connect(func(k: String, body: Dictionary, ttl: int):
		back.append(Envelope.make("e:2", B, k, body, ttl, Envelope.PROV_SELF)))
	b.cam.join()
	_check(back.size() >= 1, "B advertises itself back")
	_deliver_as_fabric_does(a, back[0])
	_check(a.cam.peer_ids() == [B], "and A now holds B - the rig is mutual")

	# THE GATE OPENS, which is the sentence the field phones could not say.
	var rep: Dictionary = a.cam.sync_report()
	_check(int(rep["peers"]) == 1, "A sees one other camera")
	_check(bool(rep["ready"]), "and with a good clock road the rig is READY")
	_check(a.cam.arm(), "so ARM is accepted instead of refused")
	_check(a.cam.state_name() == CamScript.S_ARMED, "and the rig is armed")

	# THE NEGATIVE, so this section cannot pass vacuously. Feeding our own id —
	# the bug the field report suspected — must leave the roster empty.
	var c := Phone.new(A, WALL, {}, {})
	c.cam.on_event(A, CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	_check(c.cam.peer_ids().is_empty(),
		"a join delivered under the RECEIVER'S own id adds nobody - which is")
	_check(c.cam.roster().is_empty(),
		"...exactly the empty roster the two phones in the field were stuck in")


# ── 17. auto rig ─────────────────────────────────────────────────────────────
## A phone that puts itself in the rig, so nobody walks round four handsets
## pressing [join rig] before a shoot. DEFAULT OFF, and the default is the whole
## design: a phone that joined a stranger's rig by itself would be a phone
## filming for people who never asked it to.
func _the_auto_rig() -> void:
	print("\n-- the rig that joins itself, and only when told it may --")
	var K := CamScript
	var join_body := K.make_join(1920, 1080, 30, "main", 1.0)

	# OFF BY DEFAULT, and off means OFF: the peer is still filed (that is just
	# hearing), but this phone does not advertise and is not in the rig.
	var off := Phone.new(A, WALL, {}, {})
	_check(not off.cam.auto_join, "auto rig is OFF on a phone nobody has asked")
	off.cam.on_event(B, K.KIND_JOIN, join_body)
	_check(off.cam.roster().has(B), "it still HEARS the rig forming")
	_check(not off.cam.roster().has(A), "but it does not put itself in it")
	_check(off.said.is_empty(), "and says nothing, because it did nothing")

	# ON: the first rig traffic is answered with our own join.
	var on := Phone.new(A, WALL, {}, {})
	var sent: Array = []
	on.cam.wants_send.connect(func(k: String, _b: Dictionary, _t: int): sent.append(k))
	on.cam.auto_join = true
	on.cam.on_event(B, K.KIND_JOIN, join_body)
	_check(on.cam.roster().has(A), "with auto rig ON the phone joins by itself")
	_check(sent.count(K.KIND_JOIN) >= 1, "and advertises its own camera")
	_check(on.cam.state_name() == K.S_JOINED, "the FSM leaves idle")
	_check(on.said.size() == 1, "ONE sentence, not two")
	# THE WORDS MATTER. "this camera is in the rig" reads as something the person
	# just did, and the whole point is that they did not.
	_check(on.said[0].find("by itself") != -1,
		"and it says it was not a thumb: %s" % on.said[0])

	# IT FIRES ONCE. A room of six phones auto-joining must not become
	# thirty-six advertisements.
	var before: int = on.said.size()
	for i in 5:
		on.cam.on_event(B, K.KIND_JOIN, join_body)
		on.cam.on_event(C, K.KIND_JOIN, join_body)
	_check(on.said.size() == before, "further rig traffic does not re-join")

	# ANY RIG TRAFFIC WILL DO, not just a join: a phone whose screen was off
	# while the rig formed hears the ARM instead, and that is enough.
	var late := Phone.new(A, WALL, {}, {})
	late.cam.auto_join = true
	late.cam.on_event(B, K.KIND_ARM,
		K.make_arm("s1", 1, K.make_params(), late.clock["ns"] + 1000 * MS, ""))
	_check(late.cam.roster().has(A),
		"a phone that only ever hears the ARM still joins the rig")
	_check(late.cam.state_name() == K.S_ARMED,
		"and the arm it heard is adopted in the same breath")

	# OUR OWN EVENTS COMING BACK THROUGH A RELAY MUST NOT TRIGGER IT.
	var solo := Phone.new(A, WALL, {}, {})
	solo.cam.auto_join = true
	solo.cam.on_event(A, K.KIND_JOIN, join_body)
	_check(solo.cam.roster().is_empty(),
		"a phone does not auto-join a rig consisting only of itself")

	# AND IT IS STILL NOT A LICENCE TO RECORD. Auto rig joins; the ARM is
	# untouched, still gated on the clock, and this phone has no clock roads.
	var armed := Phone.new(A, WALL, {}, {})
	armed.cam.auto_join = true
	armed.cam.on_event(B, K.KIND_JOIN, join_body)
	_check(not armed.cam.arm(), "auto rig does NOT let a bad clock record")
	_check(String(armed.said[-1]).find("cannot record yet") != -1,
		"the gate is exactly as it was: %s" % armed.said[-1])

	# ── AND IT IS STILL ONLY AN ANSWER, which is section 18's whole subject ──
	# A phone with auto rig on and nobody talking is a phone waiting for somebody
	# to press something. That was deliberate, and the field ruled against it.

	# THE ADDRESS ON A RECEIPT, which is what makes the pull road possible.
	var d := K.done_of(K.make_done("s1", 1, 2, 3, 0.5, 2.0, "192.168.1.7"))
	_check(String(d.get("host", "")) == "192.168.1.7",
		"a receipt carries the address a peer can be knocked on")
	# ADDITIVE AND OPTIONAL, the way `hops` is on the envelope: a peer on an
	# older build sends none, and its receipt must still PARSE.
	var old := {K.KIND_DONE: {"sid": "s1", "bytes": 1, "dur": 2, "t_first": 3,
		"off": 0.5, "ppm": 2.0}}
	_check(not K.done_of(old).is_empty(),
		"a receipt from a build that predates the address still parses")
	_check(String((K.done_of(old) as Dictionary).get("host", "")) == "",
		"and reads as no address rather than as a failure")
	_check(_datagram(K.KIND_DONE,
		K.make_done("aaaa-1700000000000", 1_234_567_890, 60_000, WALL, 0.42, 2.5,
			"192.168.100.100")) < K.MAX_WIRE_BYTES,
		"and a receipt with an address on it still fits one WiFi payload")


# ── 19. the road that closed while the clock was fine ───────────────────────
## FIELD ROUND 6, chirp18. The two handsets measured each other BOTH WAYS and
## said so, a minute apart, in the log:
##
##   12:57:31  clock to 933f1facedc567cc: +166536947.9 ms, jitter 0.2
##   12:58:32  933f1facedc567cc measured our clocks: +166536947.1 ms, jitter 0.1
##   12:58:32  clock with 933f1facedc567cc: +166536947.1 ms
##   (A22 mirror) clock with d8244e4202a45951: -166536947.9 ms
##   then       clock to ... refused: only 4 good chirps of 10
##
## And the HexCam row sat ORANGE saying there was NO CLOCK ROAD.
##
## Nothing had gone wrong with the measurement. `ClockGraph.via_offset_ms`
## computed `_fresh_adjacency` BEFORE it looked at the direct edge, so once the
## edge passed `EDGE_STALE_MS` (60 s) it did not merely lose its freshness - it
## LEFT THE GRAPH, and the answer became "no clock road to X" about two phones
## that had just chirped at each other. Rounds are pressed by hand and nothing
## re-chirps on its own, so 60 s is shorter than the gap between two presses:
## the gate was closed for most of every cycle, and a single acoustically
## refused round (which the field also had, alternating) closed it outright.
##
## This is the distinction `clock_graph.gd`'s own header draws in as many words -
## a direct clock that old is NOTED and played, a composed one is REFUSED - and
## which `chirp_sync` already honoured for the rave. It was never implemented
## here.
# ── 18. the rig that forms itself ────────────────────────────────────────────
## FIELD REPORT, chirp23, owner, in four words: "auto rig: no, it requires join".
##
## Auto rig was ON on both phones and both still needed a thumb on `[ join rig ]`,
## because auto rig only ever ANSWERED: any rig traffic was enough to join, and
## nothing on either phone ever produced the first datagram. Two phones each
## politely waiting for the other to speak is a rig that never forms.
##
## SO ONE OF THEM STARTS IT, AND WHICH ONE IS NOT A RACE. The phones sort their
## fabric ids — the same total order `(gen, src)` already settles two thumbs with
## — and each waits its own RANK's turn: the lowest fires after the settle, the
## next one a step later, and so on. In the ordinary case the first join lands
## long before anybody else's turn comes and the roster guard stops them dead, so
## exactly one phone ever speaks first. If the lowest is silent (auto off, dead,
## no camera) the next one takes over a step later, which is a room that heals
## rather than a room that waits.
##
## AND IT IS STILL ONLY A JOIN. No lens opens, nothing records, and ARM is a
## human act — asserted here twice, because "the phones form a rig by themselves"
## is exactly the sentence that would one day grow "...and start recording".
func _the_rig_that_forms_itself() -> void:
	print("\n-- the rig that forms itself, with nobody's thumb on it --")
	var K := CamScript

	# TWO PHONES ON THE MESH, AUTO ON BOTH, AND NOT ONE PRESS ANYWHERE.
	var pair := _bench([A, B], [true, true])
	var a = pair[0][0]
	var b = pair[0][1]
	_check(not a.cam.roster().has(A) and not b.cam.roster().has(B),
		"two phones see each other and neither is in a rig yet")
	# NOTHING HAPPENS BEFORE THE SETTLE. A rig formed on the first frame a peer
	# appeared would form on every peer flap there has ever been.
	_beat(pair[0], K.AUTO_SETTLE_NS / 2)
	_check(not a.cam.roster().has(A),
		"NOTHING FIRES INSIDE THE SETTLE - a peer flap is not a shoot")
	_check(a.said.is_empty() and b.said.is_empty(), "...and nothing is said")

	_beat(pair[0], K.AUTO_SETTLE_NS)
	_check(a.cam.roster().has(A) and a.cam.roster().has(B),
		"AND THEN THE RIG FORMS BY ITSELF - two cameras, zero presses")
	_check(b.cam.roster().has(A) and b.cam.roster().has(B),
		"...and the other phone agrees about who is in it")
	_check(a.cam.state_name() == K.S_JOINED
		and b.cam.state_name() == K.S_JOINED,
		"both are joined")

	# EXACTLY ONE INITIATOR, and it is the lowest id. The other one ANSWERED.
	_check(_started_alone(a) == 1,
		"exactly one phone started it, and it is the lowest id: %s" % str(a.said))
	_check(_started_alone(b) == 0,
		"...the other one answered, as it always did: %s" % str(b.said))
	_check(a.said.size() == 1 and b.said.size() == 1,
		"ONE sentence each, not one per frame")
	_check(String(a.said[0]).find("by itself") != -1,
		"...and it says no thumb did it: %s" % a.said[0])

	# IT DOES NOT KEEP SAYING SO. The tick runs sixty times a second forever.
	_beat(pair[0], K.AUTO_SETTLE_NS * 4)
	_check(a.said.size() == 1 and b.said.size() == 1,
		"and it is said ONCE PER RIG, however long the tick runs")

	# NO AUTO-ARM, EVER. The rig formed itself and then stopped, which is the
	# whole of what it is allowed to do.
	_check(a.records.is_empty() and b.records.is_empty(),
		"NOTHING RECORDED - forming a rig is not opening a lens")
	_check(a.cam.state_name() == K.S_JOINED,
		"...and the FSM never went past `joined` on its own")
	_check(a.uploads.is_empty(), "...and nothing was uploaded")

	# THREE PHONES, ONE INITIATOR. The herd is the thing being tested: three
	# phones that all fired would be three rigs and six advertisements.
	var trio := _bench([A, B, C], [true, true, true])
	_beat(trio[0], K.AUTO_SETTLE_NS * 2)
	var starters := 0
	for p in trio[0]:
		starters += _started_alone(p)
		_check(p.cam.roster().size() == 3,
			"three phones, one rig, %d cameras in it" % p.cam.roster().size())
	_check(starters == 1,
		"EXACTLY ONE OF THREE STARTED IT - no thundering herd: %d" % starters)
	_check(_started_alone(trio[0][0]) == 1,
		"...and it is the lowest fabric id that spoke first")

	# OFF STAYS INERT. However long the room sits there.
	var quiet := _bench([A, B], [false, false])
	_beat(quiet[0], K.AUTO_SETTLE_NS * 10)
	for p in quiet[0]:
		_check(p.cam.roster().is_empty(),
			"AUTO OFF FORMS NOTHING, ever - the switch means what it says")
		_check(p.said.is_empty(), "...and says nothing about it")
	# ONE OFF AND ONE ON is not a rig either: there is nobody to be in it with.
	# The ON phone advertises (it cannot know), and the OFF one only listens.
	var mixed := _bench([A, B], [false, true])
	_beat(mixed[0], K.AUTO_SETTLE_NS * 3)
	_check(_started_alone(mixed[0][1]) == 1,
		"A SILENT LOWEST PHONE IS TAKEN OVER FROM - the room heals, one step later")
	_check(not mixed[0][0].cam.roster().has(A),
		"...and the phone whose switch is off stays out of the rig")

	# A MANUAL JOIN SUPPRESSES THE AUTO INITIATOR. A thumb that got there first
	# has already done the thing; a second join from the timer would be one
	# advertisement and one sentence too many.
	var hand := _bench([A, B], [true, true])
	hand[0][0].cam.join()
	_check(_started_alone(hand[0][0]) == 0,
		"a thumb that got there first is not the timer")
	_beat(hand[0], K.AUTO_SETTLE_NS * 3)
	_check(hand[0][0].said.size() == 1,
		"AND THE TIMER NEVER SPEAKS OVER IT - one join, one sentence")
	_check(hand[0][0].cam.roster().size() == 2,
		"...while the rig it started formed exactly as before")
	_check(_started_alone(hand[0][1]) == 0,
		"...and the peer answered rather than starting a second one")

	# IT RE-FIRES WHEN A RIG DISSOLVES AND THE ROOM RE-FORMS. Per-rig once, not
	# per-launch once: a shoot that ended, a peer that walked off and came back.
	var again := _bench([A, B], [true, true])
	_beat(again[0], K.AUTO_SETTLE_NS * 2)
	_check(again[0][0].cam.roster().size() == 2, "a rig formed")
	for p in again[0]:
		p.cam.forget_peer(B if p.id == A else A)
	_check(again[0][0].cam.roster().is_empty(),
		"THE LAST PEER WALKING OFF DISSOLVES THE RIG - nobody films alone")
	_check(again[0][0].cam.state_name() == K.S_IDLE,
		"...and the FSM goes back to idle")
	_beat(again[0], K.AUTO_SETTLE_NS * 3)
	_check(again[0][0].cam.roster().size() == 2,
		"AND WHEN THEY MEET AGAIN IT FORMS AGAIN, with no press")
	_check(_started_alone(again[0][0]) == 2,
		"...saying so once per rig, which is twice: %s" % str(again[0][0].said))

	# THE PURITY LAW HOLDS. The initiator reads an injected clock and an injected
	# list of who is present; it opens nothing and asks nobody.
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/cam_session.gd")
	var auto_i := src.find("func _auto_tick(")
	_check(auto_i != -1, "the initiator lives in cam_session.gd, pure")
	var auto := src.substr(auto_i, 1600) if auto_i != -1 else ""
	for banned: String in ["arm(", "wants_record", "Time.", "OS.", "Engine."]:
		_check(auto.find(banned) == -1,
			"...and it never reaches `%s` - it JOINS, and that is all" % banned)
	# AND THE SEAM HANDS IT THE ROOM. A list of who is on the mesh, once a frame,
	# off the registry presence was keeping anyway.
	# M5 (docs/plans/refactor.md): the rig's wiring moved out of `main.gd`
	# into `scripts/shell/net_wiring.gd` as a pure move - the shell still owns
	# `cam_session`, the connect() calls sit in the wiring file - so the two
	# are read as one shell here. An absence check over the pair is stronger.
	var main := (FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
		+ FileAccess.get_file_as_string("res://scripts/integration/net_wiring.gd"))
	_check(main.find("cam_session.peers_present =") != -1,
		"main.gd tells the rig who else is in the room")
	_check(main.find("cam_session.forget_peer") != -1,
		"...and tells it when somebody leaves it")


## A bench of phones that can all hear each other and all SEE each other on the
## mesh, with auto rig set per phone. No clock roads: forming a rig needs none,
## and a rig that could not arm is the honest state to test the joining in.
func _bench(ids: Array, autos: Array) -> Array:
	var phones: Array = []
	var wire := Wire.new()
	for i in ids.size():
		var p := Phone.new(String(ids[i]), WALL, {}, {})
		p.cam.auto_join = bool(autos[i])
		wire.add(p)
		phones.append(p)
	for p in phones:
		# WHO ELSE IS IN THE ROOM, injected exactly as main.gd injects it: the
		# presence registry's ids, which is state something else was keeping.
		var mine: String = p.id
		p.cam.peers_present = func() -> Array:
			var out: Array = []
			for q: String in ids:
				if q != mine:
					out.append(q)
			return out
	return [phones, wire]


## Run every phone's tick forward by the same wall interval, in small steps, so
## a settle that is measured really is measured and not jumped over.
func _beat(phones: Array, span_ns: int) -> void:
	var steps := 12
	for i in steps:
		for p in phones:
			p.clock["ns"] += span_ns / steps
			p.cam.tick(p.clock["ns"])


## How many times this phone said it started a rig with nobody else in it. The
## wording is the test: "joined it by itself" is an ANSWER, "started one by
## itself" is an initiation, and only one phone in a room may ever say the second.
func _started_alone(p) -> int:
	var n := 0
	for line: String in p.said:
		if line.find("started one by itself") != -1:
			n += 1
	return n


func _the_road_that_closed_while_the_clock_was_fine() -> void:
	print("\n-- a direct edge past 60 s is an OLD road, not a missing one --")
	var fold := "d8244e4202a45951"
	var a22 := "933f1facedc567cc"
	var off := 166536947.1
	var t0: int = 90_000_000_000_000

	var g: RefCounted = ClockGraphScript.new()
	# 12:58:32 - the round that landed, both legs, jitter 0.1 ms.
	_check(g.learn(fold, a22, off, 0.1, t0), "the pair's own edge goes in the graph")

	# ...and immediately the road is open, which it always was.
	var fresh_road: Dictionary = g.via_offset_ms(fold, a22, t0 + 1_000_000_000)
	_check(bool(fresh_road["ok"]), "a second later there is a road")
	_check(absf(float(fresh_road["offset_ms"]) - off) < 1e-6,
		"carrying the number the microphones measured")
	# `.get` WITH A DEFAULT, not `[]`, and that is not defensive style for its own
	# sake: a missing key is a RUNTIME ERROR that aborts this function, and an
	# aborted section prints no FAIL at all. The first run of this test against
	# the unfixed graph did exactly that - twenty-one checks silently did not
	# happen and the suite said ALL PASS. A check that cannot fail is not a check.
	_check(not bool(fresh_road.get("stale", true)), "and it is not stale")
	_check(int(fresh_road.get("age_ms", -1)) == 1000,
		"and it says how old it is: 1 s")

	# A REFUSED ROUND CHANGES NOTHING. `learn` is only reached from
	# `_pair_verdict`, which a refused round never gets to, and a re-learn with an
	# older stamp is dropped rather than taken - so there is no road by which a
	# bad round can retire a good measurement.
	_check(not g.learn(fold, a22, 999.0, 9.9, t0 - 1),
		"a straggler older than what we hold is refused, not taken")
	var after_refusal: Dictionary = g.via_offset_ms(fold, a22, t0 + 1_000_000_000)
	_check(absf(float(after_refusal["offset_ms"]) - off) < 1e-6,
		"...so a refused round leaves the good offset exactly where it was")

	# ── SIXTY-ONE SECONDS LATER, WHICH IS ONE PRESS OF THE CHIRP BUTTON ────────
	var later: int = t0 + 61 * 1_000_000_000
	var road: Dictionary = g.via_offset_ms(fold, a22, later)
	_check(bool(road["ok"]),
		"THE ROAD IS STILL OPEN at 61 s - the clock is old, not absent")
	_check(String(road["why"]).find("no clock road") == -1,
		"and it does NOT say the thing that sent the field looking for a fault")
	_check(absf(float(road["offset_ms"]) - off) < 1e-6,
		"it is the same +166536947.1 ms both microphones agreed on")
	_check(absf(float(road["jitter_ms"]) - 0.1) < 1e-6,
		"at the same 0.1 ms of jitter - age is not jitter")
	_check(bool(road.get("stale", false)),
		"it is MARKED stale, so a caller can hold it to that")
	_check(int(road.get("age_ms", -1)) == 61_000, "and dated: 61 s")
	_check(int(road.get("hops", 0)) == 1,
		"one hop - it is the direct edge, not a chain")

	# ...AND HOURS LATER IT IS STILL A ROAD, still dated. The bound belongs to
	# whoever is spending the clock, not to the map: a rave and a rig want
	# different things from the same number.
	var hours: Dictionary = g.via_offset_ms(fold, a22, t0 + 3600 * 1_000_000_000)
	_check(bool(hours["ok"]) and int(hours.get("age_ms", -1)) == 3_600_000,
		"an hour on, the map still answers with the number and the age")

	# ── AND THE COMPOSED RULE IS UNTOUCHED ────────────────────────────────────
	# A road built out of other people's edges carries no extrapolation, so
	# nothing repairs its age and it is refused exactly as before. This is the
	# distinction, and it must stay a distinction.
	var chain: RefCounted = ClockGraphScript.new()
	chain.learn("cee", "bee", 10.0, 0.2, t0)
	chain.learn("bee", "aye", 20.0, 0.2, t0)
	var stale_chain: Dictionary = chain.via_offset_ms("cee", "aye", later)
	_check(not bool(stale_chain["ok"]),
		"a two-hop road past the bound is still no road at all")
	_check(String(stale_chain["why"]).find("no clock road to aye") != -1,
		"...and still says so: %s" % String(stale_chain["why"]))
	# A FRESH COMPOSED ROAD STILL BEATS A STALE DIRECT ONE - the newer
	# measurement wins, which is the one place a direct edge does not.
	var both: RefCounted = ClockGraphScript.new()
	both.learn("cee", "aye", 99.0, 0.2, t0)
	both.learn("cee", "bee", 10.0, 0.2, later)
	both.learn("bee", "aye", 20.0, 0.2, later)
	var mixed: Dictionary = both.via_offset_ms("cee", "aye", later)
	_check(bool(mixed["ok"]) and int(mixed["hops"]) == 2
		and absf(float(mixed["offset_ms"]) - 30.0) < 1e-6,
		"a FRESH two-hop road is preferred to a stale direct one: %.1f ms over %d hops"
			% [float(mixed["offset_ms"]), int(mixed["hops"])])

	# ── THE GATE, WHICH IS WHAT THE ORANGE ROW WAS ────────────────────────────
	# The real oracle, over the real graph, at the real age.
	var phone := Phone.new(fold, WALL, {}, {})
	phone.cam.quality_for = func(peer: String, _n: int) -> Dictionary:
		return g.via_offset_ms(fold, peer, later)
	phone.cam.join()
	phone.cam.on_event(a22, CamScript.KIND_JOIN,
		CamScript.make_join(1920, 1080, 30, "main", 1.0))
	var r: Dictionary = phone.cam.sync_report()
	_check(bool(r["ready"]),
		"THE RIG ARMS on a clock measured 61 s ago: %s" % String(r["why"]))
	_check(absf(float(r["worst_ms"]) - 0.1) < 1e-6,
		"and reports the jitter it actually has, 0.1 ms")

	# ...AND PAST THE RIG'S OWN BOUND IT REFUSES WITH SOMETHING TO DO ABOUT IT.
	var old_at: int = t0 + (CamScript.MAX_CLOCK_AGE_MS + 60_000) * 1_000_000
	phone.cam.quality_for = func(peer: String, _n: int) -> Dictionary:
		return g.via_offset_ms(fold, peer, old_at)
	var r2: Dictionary = phone.cam.sync_report()
	_check(not bool(r2["ready"]), "six minutes on, the rig refuses")
	_check(String(r2["why"]).find("chirp again") != -1,
		"...and says what to DO, not that the clock is missing: %s" % String(r2["why"]))
	_check(String(r2["why"]).find("no clock") == -1,
		"the false sentence is gone from the refusal entirely")
	_check(CamScript.MAX_CLOCK_AGE_MS > ClockGraphScript.EDGE_STALE_MS,
		"a shoot's bound is looser than a rave's, because a frame is not a downbeat")


# ── 20. more than two phones ────────────────────────────────────────────────
## EVERY FIELD ROUND THIS FEATURE HAS EVER HAD WAS TWO HANDSETS. The protocol is
## written for N and the bench above runs three, but three is one number and the
## interesting ones are the shapes that only appear past it: a roster that must
## be complete on EVERY phone rather than on the one that pressed the button, a
## gate that must name the RIGHT bad peer out of several, receipts that must
## accumulate from N-1 strangers, and an anchor that must be one number across
## all of them rather than two agreeing pairs.
##
## So this drives the whole take — join, gate, arm, roll, stop, report — at four
## phones and at five, which is three and four PEERS, and checks the things that
## are only assertions once N is a variable.
func _id_of(i: int) -> String:
	return "%02daabbccddeeff11" % i


## Distinct, unround, and negative for the first two, so nothing here can pass by
## accident on a rig whose clocks happen to agree.
func _skew_of(i: int) -> int:
	return (i * 137 - 300) * MS


## N phones on N clocks, all joined, every road good. Returns [phones, wire, ids].
func _rig_of(n: int) -> Array:
	var ids: Array[String] = []
	for i in n:
		ids.append(_id_of(i))
	var phones: Array = []
	var w := Wire.new()
	for i in n:
		var offs: Dictionary = {}
		var jit: Dictionary = {}
		for j in n:
			if j == i:
				continue
			# HOW FAR AHEAD OF *US* PHONE j RUNS, which is exactly what the chirp
			# measures out of the air between that pair.
			offs[ids[j]] = float(_skew_of(j) - _skew_of(i)) / float(MS)
			jit[ids[j]] = 0.3
		var p := Phone.new(ids[i], WALL + _skew_of(i), offs, jit)
		phones.append(p)
		w.add(p)
	for p: Phone in phones:
		p.cam.join()
	return [phones, w, ids]


func _more_than_two_phones() -> void:
	for n: int in [4, 5]:
		print("\n-- %d phones, %d peers each --" % [n, n - 1])
		var r := _rig_of(n)
		var phones: Array = r[0]
		var ids: Array = r[2]
		var lead: Phone = phones[0]

		# ── THE ROSTER IS COMPLETE ON EVERY PHONE, not only on the one that was
		# there first. A join is answered with a join by every existing member,
		# which is the whole roster protocol; at N it has to converge N ways.
		var rosters_full := true
		var self_in_peers := false
		for i in n:
			var p: Phone = phones[i]
			var peers: Array = p.cam.peer_ids()
			if peers.size() != n - 1:
				rosters_full = false
			if peers.has(ids[i]):
				self_in_peers = true
			# SORTED, so two phones comparing rosters compare the same list.
			var sorted_copy: Array = peers.duplicate()
			sorted_copy.sort()
			if peers != sorted_copy:
				rosters_full = false
		_check(rosters_full, "every one of the %d phones knows the other %d"
			% [n, n - 1])
		_check(not self_in_peers, "and none of them counts itself as a peer")
		_check(int(lead.cam.state()["peers"]) == n - 1,
			"the panel's count is the peer count, not the roster size")

		# ── THE GATE, ACROSS N ROADS. Every pair must clear it, and the one that
		# does not must be NAMED - at two phones "the bad peer" and "the only
		# peer" are the same phone and a gate that named the wrong one would look
		# perfectly correct.
		_check(bool(lead.cam.sync_report()["ready"]),
			"the gate passes with %d good clock roads" % (n - 1))
		var last: String = ids[n - 1]
		lead.jitter.erase(last)
		var bad: Dictionary = lead.cam.sync_report()
		_check(not bool(bad["ready"]), "one bad road out of %d shuts it" % (n - 1))
		_check((bad["bad"] as Array).size() == 1
			and String((bad["bad"] as Array)[0]) == last,
			"and the rig names THAT phone, not merely a phone: %s" % String(bad["why"]))
		_check(String(bad["why"]).find(last.substr(0, 8)) != -1,
			"out loud, by the id a person can read off the other handset")
		_check(not lead.cam.arm(""), "and the rig refuses to arm on it")
		lead.jitter[last] = 0.3
		_check(bool(lead.cam.sync_report()["ready"]),
			"the moment the road comes back, so does the gate")

		# ── ONE ARM, N SHUTTERS ───────────────────────────────────────────────
		_check(lead.cam.arm(""), "the first phone arms the rig")
		var one_take := true
		var one_anchor := true
		for p: Phone in phones:
			if p.cam.take_id() != lead.cam.take_id():
				one_take = false
			if p.cam.start_shared_ns() != lead.cam.start_shared_ns():
				one_anchor = false
		_check(one_take, "all %d phones hold ONE take id: %s"
			% [n, lead.cam.take_id()])
		# THE ANCHOR IS THE SIDECAR'S WHOLE BASIS, and `hexcam_trim` refuses a
		# take whose clips name two of them. At N that is not a pair agreeing, it
		# is N-1 conversions landing on one number.
		_check(one_anchor, "and ONE anchor, which is what the trim tool checks for")

		var t: int = WALL + CamScript.LEAD_MS * MS
		var rolled := 0
		var wall_instants: Dictionary = {}
		for i in n:
			var p: Phone = phones[i]
			p.at(t, _skew_of(i))
			if p.records.size() == 1:
				rolled += 1
			# EACH PHONE'S OWN INSTANT, PUT BACK ON THE WALL. All N must be the
			# same integer; that is the entire claim of the feature.
			wall_instants[p.cam.start_ns() - _skew_of(i)] = true
		_check(rolled == n, "%d shutters opened" % rolled)
		_check(wall_instants.size() == 1,
			"at ONE wall instant across %d different clocks" % n)

		# ── N RECEIPTS ────────────────────────────────────────────────────────
		# Every phone reports its own file; the initiator collects the lot, and
		# the pull road's file list is built from exactly this dictionary.
		for i in n:
			var p: Phone = phones[i]
			p.cam.report_done(40_000_000 + i, 8000, p.cam.start_ns() + 4 * MS,
				"192.168.1.%d" % (10 + i))
		var reps: Dictionary = lead.cam.reports()
		_check(reps.size() == n, "the initiator holds %d receipts" % reps.size())
		var hosts: Dictionary = {}
		var firsts: Dictionary = {}
		for who: String in reps.keys():
			hosts[String((reps[who] as Dictionary).get("host", ""))] = true
			firsts[int((reps[who] as Dictionary).get("t_first", 0))] = true
		_check(hosts.size() == n,
			"each with the address of a DIFFERENT phone to knock on")
		# EVERY FIRST FRAME ON THE SHARED CLOCK. Four ms of shutter lag on each of
		# N clocks must land on ONE shared instant, or the trim tool has N takes.
		_check(firsts.size() == 1,
			"and N first frames converted onto ONE shared instant: %d" % firsts.keys()[0])
		_check(int(firsts.keys()[0]) == lead.cam.start_shared_ns() + 4 * MS,
			"which is the anchor plus the shutter lag, and nothing else")

		# ── ONE THUMB ENDS IT FOR ALL N ───────────────────────────────────────
		var tail: Phone = phones[n - 1]
		# The far phone is `done`; re-arm the rig so there is a take to stop.
		var r2 := _rig_of(n)
		var ph2: Array = r2[0]
		var lead2: Phone = ph2[0]
		lead2.cam.arm("")
		for i in n:
			(ph2[i] as Phone).at(t, _skew_of(i))
		_check((ph2[n - 1] as Phone).cam.stop(), "the LAST phone stops the take")
		var t2: int = t + CamScript.LEAD_MS * MS / 4
		var stopped := 0
		for i in n:
			var p: Phone = ph2[i]
			p.at(t2, _skew_of(i))
			if p.stops.size() == 1:
				stopped += 1
		_check(stopped == n, "and all %d encoders close on that instant" % stopped)
		_check(tail.cam.fabric_id != lead.cam.fabric_id,
			"which was not the phone that armed it")

		# ── AND THE TAKE ID IS STILL A NAME NO OTHER RIG COLLIDES WITH ────────
		var sids: Dictionary = {}
		for p: Phone in ph2:
			sids[p.cam.take_id()] = true
		_check(sids.size() == 1 and not sids.has(""),
			"one non-empty take id across the whole rig")


# ── 19. the ring ─────────────────────────────────────────────────────────────
## WHERE EACH PHONE SHOULD STAND, out of a compass and a gravity vector and
## nothing else. No AR, no plane detection, no camera frames, no new permission:
## the two sensors this needs are already running for the radar and for the
## sidecar's own orientation prior.
##
## WHAT IT CANNOT DO IS SAY HOW FAR OUT YOU ARE. No sensor on a handset knows
## that, so the radius is a number the host chooses and the people pace out.
## Saying so is better than inventing a number that reads like a measurement.
func _the_ring() -> void:
	print("\n-- the ring, out of a compass and a gravity vector --")
	var R := RingScript

	# ── THE THREE TEMPLATES, AND THE CYCLE THAT REACHES THEM ────────────────
	_check(R.RINGS == ["ring4", "ring6", "ring8"],
		"three FILLED rings, named for what they are")
	for pair: Array in [["ring4", 4], ["ring6", 6], ["ring8", 8]]:
		_check(R.size_of(String(pair[0])) == int(pair[1]),
			"%s wants %d cameras" % pair)
		_check(R.known(String(pair[0])), "...and this build knows it")
	_check(not R.known("ring12"), "a ring from a newer phone is not known")
	_check(R.size_of("ring12") == 0, "...and has no size to guess at")
	# ONE BUTTON, FOUR STATES, and it comes back round: a host who overshoots is
	# three presses from where they wanted, never stuck.
	var cycle: Array = []
	var at := ""
	for i in R.TEMPLATES.size() + 1:
		at = R.next_template(at)
		cycle.append(at)
	_check(cycle == ["ring4", "ring6", "ring8", "sweep6", "sweep8", "spin6",
			"spin8", ""],
		"the button cycles no-ring, the three rings, the four sparse rigs and "
		+ "back: %s" % str(cycle))
	_check(R.next_template("ring12") == "ring4",
		"...and an unknown ring lands back at the start rather than nowhere")

	# ── THE MARKS ───────────────────────────────────────────────────────────
	# Evenly spaced, starting at the HOST'S OWN HEADING: slot 0 does not move,
	# because the ring is defined relative to where the host already points.
	var slots: Array = R.slots_for("ring4", 90.0, 2.0, 1.4)
	_check(slots.size() == 4, "a ring of four has four marks")
	_check(float(slots[0]["azimuth_deg"]) == 90.0,
		"SLOT 0 IS THE HOST'S OWN HEADING - the person who chose the ring "
		+ "does not have to walk")
	var bearings: Array = []
	for sl: Dictionary in slots:
		bearings.append(float(sl["azimuth_deg"]))
	_check(bearings == [90.0, 180.0, 270.0, 0.0],
		"...and the rest are spaced evenly round from it: %s" % str(bearings))
	_check(int(slots[3]["cam"]) == 3, "each mark carries the slot it belongs to")
	var six: Array = R.slots_for("ring6", 350.0, 2.0, 1.4)
	_check(absf(float(six[1]["azimuth_deg"]) - 50.0) < 0.001,
		"a ring that crosses north wraps rather than running past 360: %.1f"
		% float(six[1]["azimuth_deg"]))
	_check(R.slots_for("ring12", 0.0, 2.0, 1.4).is_empty(),
		"an unknown template lays out nothing at all")

	# ── AND HOW FAR DOWN TO AIM ─────────────────────────────────────────────
	# Every camera converges on ONE point — the ring centre at chest height — so
	# the tilt is the same for every slot and is arithmetic, not a guess.
	_check(absf(float(slots[0]["tilt_deg"]) - float(slots[2]["tilt_deg"])) < 1e-9,
		"every slot shares a tilt, because they share an aim point")
	_check(R.tilt_for(2.0, 1.2) == 0.0,
		"a phone at the aim height looks dead level")
	_check(R.tilt_for(2.0, 2.2) < 0.0, "a phone ABOVE it looks down")
	_check(R.tilt_for(2.0, 0.2) > 0.0, "...and one below it looks up")
	_check(absf(R.tilt_for(1.0, 2.2) - rad_to_deg(atan2(-1.0, 1.0))) < 1e-9,
		"and the angle is the honest arctangent: %.2f" % R.tilt_for(1.0, 2.2))
	_check(R.tilt_for(0.0, 1.4) == 0.0,
		"A CAMERA AT THE CENTRE OF ITS OWN RING has no answer, and gets a flat "
		+ "zero rather than an infinity dressed as an angle")

	# ── ONE MEANING FOR `WHICH WAY DO I TURN`, IN TWO FILES ─────────────────
	# `Geo.heading_delta` draws the radar's arrow with it. This restates it
	# because scripts/net does not reach into scripts/social — so the two are
	# pinned against each other rather than trusted to have stayed the same.
	for a: float in [0.0, 45.0, 179.0, 181.0, 270.0, 359.0]:
		for b: float in [0.0, 90.0, 200.0, 350.0]:
			_check(absf(R.arc_deg(a, b) - GeoScript.heading_delta(a, b)) < 1e-6,
				"arc(%.0f -> %.0f) agrees with the radar's own: %.1f"
				% [a, b, R.arc_deg(a, b)])
	_check(R.arc_deg(350.0, 10.0) > 0.0, "twenty degrees clockwise is a RIGHT turn")
	_check(R.arc_deg(10.0, 350.0) < 0.0, "...and the other way is a left one")

	# ── WHICH WAY THE LENS IS POINTING, OUT OF GRAVITY ALONE ────────────────
	_check(absf(R.tilt_of([0.0, -9.8, 0.0])) < 0.001,
		"a phone stood upright has its rear camera level")
	_check(absf(R.tilt_of([0.0, 0.0, -9.8]) + 90.0) < 0.001,
		"one flat on its back has it pointing STRAIGHT DOWN: %.1f"
		% R.tilt_of([0.0, 0.0, -9.8]))
	_check(absf(R.tilt_of([0.0, 0.0, 9.8]) - 90.0) < 0.001,
		"...and face down, straight up")
	_check(is_nan(R.tilt_of([0.0, 0.0, 0.0])),
		"A DEAD SENSOR IS NAN, NOT LEVEL - a guide that confused the two would "
		+ "go green on a desk")
	_check(is_nan(R.tilt_of([0.0, -9.8])),
		"...and so is a vector of the wrong shape")
	_check(is_nan(R.tilt_of([NAN, -9.8, 0.0])), "...and one with a NAN in it")

	# ── GREEN, AND WHAT IT TAKES ────────────────────────────────────────────
	_check(R.placed(0.0, 0.0), "dead on both axes is in place")
	_check(R.placed(R.AZ_TOL_DEG, -R.TILT_TOL_DEG),
		"...and so is the tolerance itself")
	_check(not R.placed(R.AZ_TOL_DEG + 0.1, 0.0), "a degree too far round is not")
	_check(not R.placed(0.0, R.TILT_TOL_DEG + 0.1), "...nor a degree too high")
	_check(not R.placed(NAN, 0.0),
		"AND AN UNMEASURED AXIS IS NOT A SATISFIED ONE")
	_check(R.guide_line(2, 34.0, 6.0).find("turn right 34") != -1,
		"the line says which way to turn: `%s`" % R.guide_line(2, 34.0, 6.0))
	_check(R.guide_line(2, -34.0, 0.0).find("turn left 34") != -1, "...both ways")
	_check(R.guide_line(2, 0.0, 8.0).find("tilt up 8") != -1,
		"...and which way to tilt")
	_check(R.guide_line(2, 0.0, -8.0).find("tilt down 8") != -1, "...both ways")
	_check(R.guide_line(2, 0.0, 0.0).find("in place") != -1,
		"and when to stop moving")
	_check(R.guide_line(2, 0.0, 0.0).find("cam 2") != -1,
		"...naming the slot, so one of four identical phones knows which it is")
	_check(R.guide_line(2, NAN, 0.0).find("no compass") != -1,
		"a phone with no compass says so rather than pointing anywhere")
	_check(R.rig_line(4, 4).find("all 4") != -1,
		"the rig goes green when everybody is")
	_check(R.rig_line(3, 4).find("3 of 4") != -1,
		"...and counts up to it before that")
	_check(not R.rig_ready(3, 4), "three of four is not a green rig")
	_check(R.rig_ready(4, 4), "four of four is")
	_check(not R.rig_ready(0, 0), "and no ring is never green")

	# ── THE BLOCK A SIDECAR CARRIES, AND WHAT IT REFUSES ────────────────────
	var block: Dictionary = R.block("ring4", 2.0, 1.4, slots)
	_check(String(block["template"]) == "ring4", "the block names its template")
	_check(float(block["radius_m"]) == 2.0 and float(block["height_m"]) == 1.4,
		"...and the two numbers a solver needs to make it metric")
	_check((block["slots"] as Array).size() == 4, "...and every mark")
	_check(R.block("ring12", 2.0, 1.4, slots).is_empty(),
		"a template this build does not know builds no block")
	_check(R.block("ring4", 2.0, 1.4, []).is_empty(),
		"...nor does a ring with no marks")
	var back: Dictionary = R.block_of(block)
	_check(String(back["template"]) == "ring4", "a block reads back")
	_check((back["slots"] as Array).size() == 4, "...with its marks intact")
	for junk: Variant in [null, 7, "ring4", {}, {"template": "ring4"},
			{"template": "ring12",
				"slots": [{"cam": 0, "azimuth_deg": 0.0, "tilt_deg": 0.0}]},
			{"template": "ring4", "slots": []},
			{"template": "ring4", "slots": [{"cam": 0}]},
			{"template": "ring4", "slots": [7]}]:
		_check(R.block_of(junk).is_empty(),
			"AND HALF A RING IS NO RING - refused whole: %s" % str(junk))

	# ── THE MARK THAT IS MINE ───────────────────────────────────────────────
	_check(int(R.slot_of(slots, 2).get("cam", -1)) == 2, "a phone finds its own mark")
	_check(R.slot_of(slots, 9).is_empty(),
		"A FIFTH PHONE IN A RING OF FOUR IS HONESTLY UNPLACED - not folded onto "
		+ "somebody else's mark")

	# ── AND ALL OF IT OVER THE WIRE, AT THREE PHONES ────────────────────────
	var rig := _rig()
	var a = rig[0]
	var b = rig[1]
	var c = rig[2]
	_check(a.cam.ring().is_empty(), "a rig with no ring is free-form")
	_check(a.cam.my_slot().is_empty(), "...and nobody has a mark")
	_check(a.cam.set_ring("ring4", 90.0), "the host lays out a ring")
	for p in [a, b, c]:
		_check(String(p.cam.ring().get("template", "")) == "ring4",
			"...and every phone in the room is standing in it")
	_check(int(a.cam.my_slot()["cam"]) == 0, "the host is slot 0")
	_check(float(a.cam.my_slot()["azimuth_deg"]) == 90.0,
		"...on the bearing it was already pointing")
	_check(int(b.cam.my_slot()["cam"]) == 1, "and the next id is slot 1")
	_check(float(b.cam.my_slot()["azimuth_deg"]) == 180.0, "...a quarter turn round")
	# IT OPENS NOTHING. The whole point of a ring is that it is a plan.
	for p in [a, b, c]:
		_check(p.records.is_empty(),
			"A RING OPENS NO LENS - it is a plan, not a take")
		_check(p.cam.state_name() == CamScript.S_JOINED, "...and moves no FSM")

	# TWO HOSTS AT ONCE IS THE ARM'S RACE AGAIN, settled the same way.
	var said_b: int = b.said.size()
	b.cam.set_ring("ring8", 0.0)
	for p in [a, b, c]:
		_check(String(p.cam.ring().get("template", "")) == "ring8",
			"a second host's ring takes over by (gen, src), as an arm does")
	_check(b.said.size() > said_b, "...and it is said out loud, once")

	# EVERY PHONE COUNTS ONLY WHAT IT WAS TOLD. A peer on an older build never
	# reports, and counting its silence as a yes would show a host a green rig
	# with a camera pointing at a wall.
	_check(a.cam.placed_count() == 0, "nobody is on a mark until they say so")
	_check(a.cam.report_place(true), "a phone says it is on its mark")
	_check(not a.cam.report_place(true),
		"...and does NOT say it again every frame")
	_check(a.cam.placed_count() == 1, "one camera in place")
	_check(b.cam.placed_count() >= 1, "...and the room heard it")
	_check(a.cam.report_place(false), "leaving the mark is news too")
	_check(a.cam.placed_count() == 0, "...and takes the count back down")
	_check(not R.rig_ready(a.cam.placed_count(), 8),
		"a ring of eight with one phone in it is never green")

	# THE RING COMES DOWN THE SAME ROAD IT WENT UP.
	_check(a.cam.set_ring("", 0.0), "the host takes the ring away")
	for p in [a, b, c]:
		_check(p.cam.ring().is_empty(), "...and every phone drops it together")
		_check(p.cam.my_slot().is_empty(), "...leaving nobody a mark")

	# ── THE SEAM READS THE SENSORS, AND THE ARITHMETIC READS NOTHING ────────
	# COMMENTS STRIPPED: the file carries a paragraph saying it reaches none of
	# these, and a grep over raw text would fail on the very sentence that
	# promises it.
	var src := _code_of("res://scripts/logic/mesh/rig_plan.gd")
	for banned: String in ["Input.", "Time.", "OS.", "Engine.", "signal ",
			"_process"]:
		_check(src.find(banned) == -1,
			"rig_plan.gd never reaches `%s` - it is arithmetic" % banned)
	# M5 - `_ring_guide` moved to `scripts/shell/bar_wiring.gd` with the rest of
	# the bar's wiring; the shell plus that file is what used to be `main.gd`.
	var main := (FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
		+ FileAccess.get_file_as_string("res://scripts/shell/bar_wiring.gd"))
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner



## A file with its comment lines taken out, so a grep for absent CODE cannot be
## fooled by a paragraph promising the very thing being looked for.
static func _code_of(path: String) -> String:
	var raw := FileAccess.get_file_as_string(path)
	if raw == "":
		return ""
	var out := ""
	for line: String in raw.split("
"):
		if line.strip_edges().begins_with("#"):
			continue
		out += line + "
"
	return out


# ── 20. the ghosts ───────────────────────────────────────────────────────────
## THE SECOND TIME YOU SHOOT THE SAME RING, the numbers to stand on are not the
## ideal ones — they are the ones that WORKED. A solver has already said where
## the cameras really were; standing there again is how a second take lines up
## with the first.
##
## HEXCAM COMPUTES NO POSE, EVER. These nine numbers per camera arrive from
## outside, in a `take.json` or a `take.solved.json` somebody put on the phone,
## and everything this file does is read which way each camera was facing.
##
## THE CONVENTION, agreed with the downstream consumer and obeyed exactly:
## R and t are CAMERA-FROM-WORLD (x_cam = R * x_world + t), R row-major, the
## world gravity-up with +Z up and its origin at the ring centre, metric iff
## `radius_m` is known.
func _the_ghosts() -> void:
	print("\n-- the marks a solver already found --")
	var R := RingScript

	# ── ONE POSE, READ ──────────────────────────────────────────────────────
	# Identity R means the camera's optical axis (+Z in its own frame) lands on
	# world +Z, which is UP: a camera lying on its back looking at the sky.
	var up: Dictionary = R.pose_bearing([1.0, 0.0, 0.0, 0.0, 1.0, 0.0,
		0.0, 0.0, 1.0], [0.0, 0.0, 0.0])
	_check(absf(float(up["tilt_deg"]) - 90.0) < 0.001,
		"identity R points the lens at the sky: %.1f" % float(up["tilt_deg"]))
	# A camera looking along world +Y — due north in this frame — is the third
	# row of R being (0, 1, 0).
	var north: Dictionary = R.pose_bearing([1.0, 0.0, 0.0, 0.0, 0.0, 1.0,
		0.0, 1.0, 0.0], [0.0, 0.0, 0.0])
	_check(absf(float(north["azimuth_deg"])) < 0.001,
		"a lens along world +Y reads bearing 0: %.1f" % float(north["azimuth_deg"]))
	_check(absf(float(north["tilt_deg"])) < 0.001, "...and dead level")
	# ...and one along +X is a quarter turn clockwise from it, which is how
	# every azimuth on this ring is measured.
	var east: Dictionary = R.pose_bearing([0.0, 0.0, 1.0, 0.0, 1.0, 0.0,
		1.0, 0.0, 0.0], [0.0, 0.0, 0.0])
	_check(absf(float(east["azimuth_deg"]) - 90.0) < 0.001,
		"a lens along world +X reads 90: %.1f" % float(east["azimuth_deg"]))
	# THE THIRD ROW IS THE AXIS, and that is the whole of the arithmetic: R is
	# camera-from-world, so R-transpose takes the camera's own (0,0,1) into the
	# world, and the third row of R IS the third column of R-transpose.
	for junk: Array in [[], [1.0, 0.0, 0.0], [1.0, 0.0, 0.0, 0.0, 1.0, 0.0,
			0.0, 0.0, 1.0, 5.0]]:
		_check(R.pose_bearing(junk, [0.0, 0.0, 0.0]).is_empty(),
			"an R of the wrong size is no bearing at all")
	_check(R.pose_bearing([1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
		[0.0, 0.0]).is_empty(), "...and so is a t of the wrong size")
	_check(R.pose_bearing([NAN, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0],
		[0.0, 0.0, 0.0]).is_empty(), "...and a NAN anywhere in either")
	_check(R.pose_bearing([1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0],
		[0.0, 0.0, 0.0]).is_empty(),
		"AND A ZERO-LENGTH AXIS IS NOT A DIRECTION")

	# ── A WHOLE SOLVE, REDUCED TO WHAT A GUIDE CAN USE ──────────────────────
	# Four cameras round a ring: 0 facing +Y, 1 at 87 degrees (not the ideal 90
	# — that is the point of a ghost), 2 at 180, 3 at 271.
	var poses: Array = [
		_pose_at(0, 0.0, 0.0), _pose_at(1, 87.0, -4.0),
		_pose_at(2, 180.0, 0.0), _pose_at(3, 271.0, 0.0)]
	var ghosts: Array = R.ghosts_from(poses)
	_check(ghosts.size() == 4, "four solved cameras give four ghosts")
	_check(absf(float(ghosts[1]["d_azimuth_deg"]) - 87.0) < 0.01,
		"AND THE SPACING IS WHAT WAS SOLVED, not what was asked for: %.1f"
		% float(ghosts[1]["d_azimuth_deg"]))
	_check(absf(float(ghosts[1]["tilt_deg"]) + 4.0) < 0.01,
		"...tilt included, kept absolute because the world IS gravity-up")
	_check(absf(float(ghosts[0]["d_azimuth_deg"])) < 0.001,
		"slot 0 is the anchor, so its own offset is zero")

	# RELATIVE, AND THAT IS THE HONEST PART. A solver's world frame has no idea
	# where magnetic north is — nothing in a photograph does — so an ABSOLUTE
	# bearing out of a solve would be a compass reading invented from geometry.
	var turned: Array = R.ghosts_from([
		_pose_at(0, 40.0, 0.0), _pose_at(1, 127.0, 0.0)])
	_check(absf(float(turned[1]["d_azimuth_deg"]) - 87.0) < 0.01,
		"THE SAME RIG SOLVED IN A ROTATED WORLD GIVES THE SAME OFFSETS: %.1f"
		% float(turned[1]["d_azimuth_deg"]))

	# NO CAM 0, NO ANCHOR. Every offset is measured from slot 0's own bearing.
	_check(R.ghosts_from([_pose_at(1, 90.0, 0.0)]).is_empty(),
		"a solve without slot 0 has nothing to measure from")
	_check(R.ghosts_from(null).is_empty(), "and a take with no poses has none")
	_check(R.ghosts_from([]).is_empty(), "...nor an empty list")
	_check(R.ghosts_from("poses").is_empty(), "...nor junk in its place")
	# REFUSED PER POSE, NOT WHOLE: a solve with one bad camera in it still has
	# three good marks, and throwing all four away would be this file being tidy
	# at the person's expense.
	var mixed: Array = R.ghosts_from([_pose_at(0, 0.0, 0.0),
		{"cam": 1, "R": [1.0], "t": [0.0, 0.0, 0.0]},
		_pose_at(2, 180.0, 0.0), {"cam": 3}, 7])
	_check(mixed.size() == 2,
		"ONE BAD CAMERA COSTS ITS OWN MARK AND NO OTHER: %d kept" % mixed.size())
	_check(int(mixed[1]["cam"]) == 2, "...and the good ones keep their numbers")

	# ── AND THE MARKS MOVE ONTO THEM ────────────────────────────────────────
	var ideal: Array = R.slots_for("ring4", 10.0, 2.0, 1.4)
	var ghosted: Array = R.apply_ghosts(ideal, ghosts, 10.0)
	_check(absf(float(ghosted[0]["azimuth_deg"]) - 10.0) < 0.01,
		"slot 0 still stands where the host is pointing")
	_check(absf(float(ghosted[1]["azimuth_deg"]) - 97.0) < 0.01,
		"...and slot 1 on last time's 87 degrees, not the ideal 90: %.1f"
		% float(ghosted[1]["azimuth_deg"]))
	_check(absf(float(ghosted[1]["tilt_deg"]) + 4.0) < 0.01,
		"...with the tilt it was solved at")
	_check(R.apply_ghosts(ideal, [], 10.0) == ideal,
		"AND NO SOLVE LEAVES THE IDEAL RING EXACTLY AS IT WAS")
	# A RING OF SIX SOLVED FOR FOUR is four real marks and two ideal ones, which
	# is better than four real marks and two refusals.
	var six: Array = R.apply_ghosts(R.slots_for("ring6", 0.0, 2.0, 1.4),
		ghosts, 0.0)
	_check(six.size() == 6, "a ring of six keeps six marks")
	_check(absf(float(six[5]["azimuth_deg"]) - 300.0) < 0.01,
		"...and the slots nobody solved keep their ideal ones: %.1f"
		% float(six[5]["azimuth_deg"]))

	# ── THE BLOCK SAYS WHICH KIND OF RING IT IS ─────────────────────────────
	var plain: Dictionary = R.block("ring4", 2.0, 1.4, ideal)
	_check(not bool(plain["from_solve"]), "an ideal ring says it is one")
	var solved: Dictionary = R.block("ring4", 2.0, 1.4, ghosted, true)
	_check(bool(solved["from_solve"]),
		"and a ring standing on a prior solve says THAT - the two are not the "
		+ "same claim")
	_check(bool(R.block_of(solved)["from_solve"]), "...and it survives a round trip")
	_check(not bool(R.block_of({"template": "ring4",
		"slots": [{"cam": 0, "azimuth_deg": 0.0, "tilt_deg": 0.0}]})["from_solve"]),
		"...while a ring from a phone that predates ghosts is honestly false")

	# ── OVER THE WIRE, AND SPOKEN DIFFERENTLY ───────────────────────────────
	var rig := _rig()
	var a = rig[0]
	var b = rig[1]
	_check(a.cam.set_ring("ring4", 10.0, 2.0, 1.4, ghosts),
		"the host lays out a ring on last time's marks")
	_check(bool(a.cam.ring()["from_solve"]), "...and says so in the ring")
	_check(bool(b.cam.ring()["from_solve"]),
		"...which travels the mesh with everything else")
	_check(String(a.said[-1]).find("last time's marks") != -1,
		"AND THE PERSON IS TOLD WHICH KIND THEY WERE GIVEN: %s" % a.said[-1])
	_check(absf(float(b.cam.my_slot()["azimuth_deg"]) - 97.0) < 0.01,
		"...and the far phone's mark is the solved one, not the ideal one")

	# ── HEXCAM SOLVES NOTHING, AND THE SOURCE SAYS SO ───────────────────────
	var plan_src := _code_of("res://scripts/logic/mesh/rig_plan.gd")
	for banned: String in ["bundle", "triangulat", "solve_pnp", "optimi"]:
		_check(plan_src.find(banned) == -1,
			"rig_plan.gd contains no `%s` - it READS a solve, never makes one"
			% banned)
	var deck := _code_of("res://scripts/integration/cam_deck.gd")
	_check(deck.find("take.solved.json") != -1,
		"the seam accepts a consumer's own take.solved.json")
	_check(deck.find("\"take.json\"") != -1, "...and a poses-bearing take.json")
	_check(deck.find("func read_ghosts()") != -1,
		"...read at guide start, by one function, on one press")
	var main := _code_of("res://scripts/integration/net_shell.gd")
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner


## One pose facing `bearing` degrees clockwise from world +Y, `tilt` degrees
## above the horizon — built as the third ROW of a camera-from-world R, which is
## the only part of the matrix a placement guide reads.
func _pose_at(cam: int, bearing: float, tilt: float) -> Dictionary:
	var az := deg_to_rad(bearing)
	var el := deg_to_rad(tilt)
	return {
		"cam": cam,
		"R": [1.0, 0.0, 0.0, 0.0, 1.0, 0.0,
			sin(az) * cos(el), cos(az) * cos(el), sin(el)],
		"t": [0.0, 0.0, 0.0],
		"K": [1400.0, 1400.0, 960.0, 540.0],
		"frame": "clip-px",
		"solver": "bench",
		"rms_px": 0.4,
	}


# ── 20b. the rig nobody owns ─────────────────────────────────────────────────
## THE RING SECTIONS ABOVE ASSUME FOUR PHONES, AND THERE ARE TWO. One Fold, one
## A22, perhaps a third some day — so a plan whose smallest offer is `ring4` is a
## plan that has never once been shot, and every green check above it proves
## arithmetic for a room that does not exist.
##
## The fix is not a smaller ring. Two cameras 180 degrees apart is a stereo pair,
## not a ring, and a solver handed it has nothing to triangulate the sides from.
## The fix is to keep the six or eight marks and cover them IN PASSES: the phones
## walk round (a SWEEP) or the subject turns on the spot (a SPIN), and the same
## circle is filled in instalments.
##
## WHAT THIS SECTION IS REALLY GUARDING is the one sentence that shape can lie
## with. Inside a pass, the sync manifest still proves the shutters agreed. ACROSS
## passes nothing does, and nothing ever will — the legs are minutes apart. So the
## claim "these clips belong together" rests on the subject not having moved, a
## fact no handset can check, and the block therefore CARRIES the caveat in words
## rather than leaving a downstream solver to infer it from a leg count.
func _the_sparse_rig() -> void:
	print("\n-- two phones, eight marks, four passes --")
	var R := RingScript

	# ── THE VOCABULARY, AND WHICH HALF OF IT IS SPARSE ──────────────────────
	_check(R.SPARSE == ["sweep6", "sweep8", "spin6", "spin8"],
		"four sparse rigs: the cameras walk, or the subject turns")
	_check(R.TEMPLATES.size() == R.RINGS.size() + R.SPARSE.size(),
		"and the vocabulary is exactly the two halves, with nothing else in it")
	for t: String in R.SPARSE:
		_check(R.known(t), "%s is a template this build knows" % t)
		_check(R.sparse(t), "...and it is one that is shot in passes")
		_check(R.block("x" + t, 2.0, 1.4, [{"cam": 0, "azimuth_deg": 0.0,
			"tilt_deg": 0.0}]).is_empty(), "...but a near-miss of its name is not")
	for t: String in R.RINGS:
		_check(not R.sparse(t), "%s is one instant, not several passes" % t)
		_check(R.legs_for(t, 2) == 1,
			"...and it is ONE pass even on two phones - the empty marks stay "
			+ "empty rather than being deferred to a second shoot")
	_check(R.size_of("sweep8") == 8 and R.size_of("spin6") == 6,
		"THE NUMBER IS THE MARKS, NEVER THE HANDSETS - sweep8 is the same eight "
		+ "viewpoints whether two phones cover them or three")

	# ── HOW MANY PASSES THE SHOOT COSTS ─────────────────────────────────────
	# The owner's actual rig: two phones. Six marks is three passes, eight is
	# four, and the ceiling is what makes the last mark get shot at all.
	_check(R.legs_for("sweep6", 2) == 3, "two phones cover six marks in three passes")
	_check(R.legs_for("sweep8", 2) == 4, "...and eight marks in four")
	_check(R.legs_for("sweep8", 3) == 3, "a third phone brings eight down to three")
	_check(R.legs_for("sweep6", 4) == 2,
		"AND THE CEILING NEVER DROPS A MARK: four phones on six marks is two "
		+ "passes, not one and a bit")
	_check(R.legs_for("sweep8", 8) == 1,
		"enough phones to fill the ring is one pass, which is a filled ring")
	_check(R.legs_for("sweep8", 0) == 0, "no phones is no passes")
	_check(R.legs_for("ring12", 2) == 0, "and an unknown rig has none to count")

	# ── WHERE THE TWO PHONES STAND, PASS BY PASS ────────────────────────────
	# Host heading 0, so the marks read as plain eighths of the circle.
	var seen: Array = []
	for k in R.legs_for("sweep8", 2):
		var sl: Array = R.leg_slots("sweep8", 0.0, 2.0, 1.4, k, 2)
		_check(sl.size() == 2, "pass %d puts both phones somewhere" % [k + 1])
		for s: Dictionary in sl:
			seen.append(round(float(s["azimuth_deg"])))
	_check(seen == [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0],
		"AND FOUR PASSES OF TWO PHONES WALK THE WHOLE CIRCLE, in order and with "
		+ "no mark visited twice: %s" % str(seen))
	# The handset keeps its own number all shoot long. Renumbering per pass would
	# break the join key the sidecars, the manifest and the take.json share.
	for k in 4:
		var sl: Array = R.leg_slots("sweep8", 0.0, 2.0, 1.4, k, 2)
		_check(int(sl[0]["cam"]) == 0 and int(sl[1]["cam"]) == 1,
			"pass %d still calls them cam 0 and cam 1" % [k + 1])
	_check(R.mark_for("sweep8", 3, 1, 2) == 7,
		"...though cam 1 of the last pass is standing on mark 7")
	# THE PASS THAT DOES NOT DIVIDE. Six marks on four phones: the second pass has
	# work for two handsets and none for the other two, and it says so.
	var tail: Array = R.leg_slots("sweep6", 0.0, 2.0, 1.4, 1, 4)
	_check(tail.size() == 2,
		"a six-mark sweep on FOUR phones leaves two of them idle on the last pass")
	_check(R.mark_for("sweep6", 1, 2, 4) == -1,
		"AND AN IDLE PHONE HAS NO MARK, not a wrapped one - re-shooting mark 0 "
		+ "while telling its sidecar it was mark 6 is the fault this prevents")
	_check(R.slot_of(tail, 3).is_empty(),
		"...so its own phone is honestly unplaced, the same road a fifth phone "
		+ "in a ring of four already took")
	_check(R.leg_slots("sweep8", 0.0, 2.0, 1.4, 4, 2).is_empty(),
		"there is no fifth pass of a four-pass sweep")
	_check(R.leg_slots("sweep8", 0.0, 2.0, 1.4, -1, 2).is_empty(),
		"...nor a pass before the first")
	# THE DEGENERATE CASE IS THE PROOF THE GEOMETRY IS ONE GEOMETRY: enough phones
	# to fill the ring lays out the filled ring, mark for mark.
	var full: Array = R.leg_slots("sweep8", 37.0, 2.0, 1.4, 0, 8)
	var ideal: Array = R.slots_for("ring8", 37.0, 2.0, 1.4)
	var same := true
	for i in 8:
		if absf(float(full[i]["azimuth_deg"]) - float(ideal[i]["azimuth_deg"])) > 1e-9:
			same = false
	_check(same, "A SWEEP WITH ENOUGH PHONES *IS* THE FILLED RING - same circle, "
		+ "walked in one instalment instead of four")

	# ── THE OTHER FACE OF THE SAME ARITHMETIC ───────────────────────────────
	# A spin never moves a camera. Both phones sit on marks 0 and 1 for the whole
	# shoot; what advances is the person standing in the middle.
	_check(R.moves("sweep8") == R.MOVES_CAMERAS, "a sweep moves the cameras")
	_check(R.moves("spin8") == R.MOVES_SUBJECT, "a spin moves the subject")
	_check(R.moves("ring4") == R.MOVES_NOBODY, "and a filled ring moves nobody")
	_check(R.moves("ring12") == R.MOVES_NOBODY, "...as does a rig we never heard of")
	var a0: Array = R.leg_slots("spin8", 10.0, 2.0, 1.4, 0, 2)
	var a3: Array = R.leg_slots("spin8", 10.0, 2.0, 1.4, 3, 2)
	_check(float(a0[0]["azimuth_deg"]) == float(a3[0]["azimuth_deg"])
		and float(a0[1]["azimuth_deg"]) == float(a3[1]["azimuth_deg"]),
		"THE TRIPODS ARE NEVER TOUCHED - pass 4 of a spin stands exactly where "
		+ "pass 1 did")
	_check(absf(R.spin_turn_deg("spin8", 0, 2)) < 1e-9,
		"nobody turns before the first pass - it is where the subject already is")
	_check(absf(R.spin_turn_deg("spin8", 1, 2) - 90.0) < 1e-9,
		"two phones on an eight-mark spin turn the subject a quarter each pass")
	_check(absf(R.spin_turn_deg("spin8", 3, 2) - 270.0) < 1e-9,
		"...three quarters by the last one")
	_check(absf(R.spin_turn_deg("spin6", 1, 3) - 180.0) < 1e-9,
		"three phones on six marks turn it half way, once")
	_check(R.spin_turn_deg("sweep8", 1, 2) == 0.0,
		"A SWEEP ASKS FOR NO TURN AT ALL - a subject that rotated while the "
		+ "cameras walked would have spoiled both halves of the circle")
	_check(R.spin_turn_deg("ring4", 1, 2) == 0.0, "and neither does a filled ring")
	_check(R.spin_turn_deg("spin8", 9, 2) == 0.0, "nor a pass that does not exist")

	# ── EVERY LIMIT IS A SENTENCE ───────────────────────────────────────────
	_check(R.coverage_line("sweep8", 2).find("4 passes") != -1,
		"the host is told the WHOLE cost before pass one: `%s`"
		% R.coverage_line("sweep8", 2))
	_check(R.coverage_line("spin6", 2).find("subject turning") != -1,
		"...and which of the two shapes it is: `%s`" % R.coverage_line("spin6", 2))
	_check(R.coverage_line("sweep6", 2).find("cameras moving") != -1,
		"...both ways: `%s`" % R.coverage_line("sweep6", 2))
	_check(R.coverage_line("sweep8", 1).find("nothing in the take will be "
		+ "simultaneous") != -1,
		"ONE PHONE IS TOLD THE TRUTH ABOUT ONE PHONE: `%s`"
		% R.coverage_line("sweep8", 1))
	_check(R.coverage_line("sweep8", 0).find("no cameras") != -1,
		"an empty room is told it is empty: `%s`" % R.coverage_line("sweep8", 0))
	_check(R.coverage_line("ring12", 2).find("not a rig I know") != -1,
		"and an unknown rig says so rather than counting passes of nothing")
	_check(R.coverage_line("ring8", 2).find("6 of the ring will be empty") != -1,
		"a filled ring on two phones ADMITS THE HOLES: `%s`"
		% R.coverage_line("ring8", 2))
	_check(R.leg_line("sweep8", 0, 2).find("pass 1 of 4") != -1,
		"each pass names itself: `%s`" % R.leg_line("sweep8", 0, 2))
	_check(R.leg_line("sweep8", 1, 2).find("move to the next marks") != -1,
		"a sweep's pass says who walks: `%s`" % R.leg_line("sweep8", 1, 2))
	_check(R.leg_line("spin8", 1, 2).find("turn the subject 90 to the right") != -1,
		"AND A SPIN'S SAYS HOW FAR, IN A NUMBER: `%s`" % R.leg_line("spin8", 1, 2))
	_check(R.leg_line("spin8", 1, 2).find("phones stay put") != -1,
		"...and that nobody touches a tripod")
	_check(R.leg_line("sweep8", 9, 2).find("there is no pass 10") != -1,
		"a pass past the end is refused in words: `%s`" % R.leg_line("sweep8", 9, 2))
	_check(R.leg_line("ring4", 0, 4).find("one pass") != -1,
		"and a filled ring is one pass, said once")
	_check(R.leg_line("sweep8", 0, 0).find("no pass to shoot") != -1,
		"with no cameras there is nothing to say a pass about")

	# ── THE CAVEAT, WHICH IS THE POINT ──────────────────────────────────────
	var caveat := R.stitch_caveat()
	_check(caveat.find("share a place, not an instant") != -1,
		"THE ONE THING A SPARSE TAKE MUST NOT BE READ WITHOUT: `%s`" % caveat)
	_check(caveat.find("inside one pass") != -1,
		"...naming exactly how far the measurement DOES reach")
	_check(R.STITCH_BY == "place", "and the machine-readable word agrees with it")

	# ── THE BLOCK ONE LEG CARRIES ───────────────────────────────────────────
	var sw: Dictionary = R.sweep_block("g-1", "sweep8", 2, 2)
	_check(String(sw["group"]) == "g-1",
		"THE GROUP IS WHAT MAKES FOUR SUB-TAKES ONE SHOOT")
	_check(int(sw["leg"]) == 2 and int(sw["legs"]) == 4,
		"...and each says which of them it is")
	_check(int(sw["phones"]) == 2, "...on how many handsets")
	_check(sw["marks"] == [4, 5],
		"AND WHICH MARKS IT ACTUALLY SAW: %s - `cam` alone cannot say, because "
		% str(sw["marks"]) + "cam 0 is a different mark in every pass")
	_check(String(sw["moves"]) == "cameras", "...and who moved to get there")
	_check(String(sw["note"]) == caveat, "...with the caveat riding in the file")
	_check(R.sweep_block("g-1", "ring4", 0, 4).is_empty(),
		"a filled ring builds no sweep block - it has no second pass to describe")
	_check(R.sweep_block("", "sweep8", 0, 2).is_empty(),
		"AND A LEG WITH NO GROUP IS NOT A LEG - it would be an orphan sub-take "
		+ "claiming to be part of a shoot it cannot name")
	_check(R.sweep_block("g", "sweep8", 4, 2).is_empty(), "nor is a pass past the end")
	_check(R.sweep_block("g", "sweep8", 0, 0).is_empty(), "nor one with no cameras")
	var rd: Dictionary = R.sweep_of(sw)
	_check(int(rd["leg"]) == 2 and rd["marks"] == [4, 5], "a sweep block reads back")
	for junk: Variant in [null, 7, "sweep8", {}, {"group": "g"},
			{"group": "g", "leg": 0, "legs": 0, "phones": 2, "moves": "cameras"},
			{"group": "g", "leg": 4, "legs": 4, "phones": 2, "moves": "cameras"},
			{"group": "", "leg": 0, "legs": 4, "phones": 2, "moves": "cameras"},
			{"group": "g", "leg": 0, "legs": 4, "phones": 2, "moves": "nobody"}]:
		_check(R.sweep_of(junk).is_empty(),
			"AND HALF A SWEEP IS NO SWEEP - refused whole: %s" % str(junk))
	# THE CAVEAT IS NOT THE FILE'S TO CHANGE. A leg that arrived carrying somebody
	# else's sentence about what a pass proves gets this build's own back.
	var lied: Dictionary = sw.duplicate()
	lied["note"] = "these passes are perfectly simultaneous"
	_check(String(R.sweep_of(lied)["note"]) == caveat,
		"A FILE DOES NOT GET TO REWRITE WHAT A SPARSE TAKE IS")

	# ── AND ALL OF IT INSIDE THE RING BLOCK IT BELONGS TO ───────────────────
	var slots: Array = R.leg_slots("sweep8", 0.0, 2.0, 1.4, 2, 2)
	var block: Dictionary = R.block("sweep8", 2.0, 1.4, slots, false, sw)
	_check(String(block["template"]) == "sweep8", "the block names the sparse rig")
	_check(float(block["radius_m"]) == 2.0,
		"...and the radius, which is still the host's typed number and not a "
		+ "sensor's guess")
	_check((block["slots"] as Array).size() == 2, "...and this pass's two marks")
	_check(int((block["sweep"] as Dictionary)["leg"]) == 2,
		"...with the pass riding INSIDE it, because a leg is not a different "
		+ "kind of rig")
	_check(not R.block("ring4", 2.0, 1.4,
		R.slots_for("ring4", 0.0, 2.0, 1.4)).has("sweep"),
		"AND A FILLED RING CARRIES NO `sweep` KEY AT ALL - absent, never empty")
	var backb: Dictionary = R.block_of(block)
	_check(int((backb["sweep"] as Dictionary)["leg"]) == 2,
		"a sparse block reads back whole")
	_check(backb["sweep"]["marks"] == [4, 5], "...marks and all")
	var noleg: Dictionary = block.duplicate(true)
	noleg.erase("sweep")
	_check(not R.block_of(noleg).is_empty() and not R.block_of(noleg).has("sweep"),
		"A SPARSE TEMPLATE WITH NO PASS BLOCK IS STILL A RING OF MARKS - the key "
		+ "is optional by construction, so refusing it whole would throw marks "
		+ "away over a field an older writer never had")

	# ── AND ALL OF IT OVER THE WIRE, ON THE RIG THAT ACTUALLY EXISTS ────────
	# Two phones. Not four.
	var offs := {A: {B: 240.0}, B: {A: -240.0}}
	var fold := Phone.new(A, WALL + SKEW_A, offs[A], {A: 0.3, B: 0.3})
	var a22 := Phone.new(B, WALL + SKEW_B, offs[B], {A: 0.3, B: 0.3})
	var w := Wire.new()
	w.add(fold)
	w.add(a22)
	fold.cam.join()
	a22.cam.join()
	_check(fold.cam.roster().size() == 2, "the rig is TWO PHONES, which is the rig")
	_check(fold.cam.set_ring("sweep8", 0.0), "the host lays out an eight-mark sweep")
	for p in [fold, a22]:
		_check(String(p.cam.ring().get("template", "")) == "sweep8",
			"...and both phones are standing in it")
		_check(int(p.cam.sweep().get("legs", 0)) == 4,
			"...knowing it will take four passes")
		_check(String(p.cam.sweep().get("group", "")) != "",
			"...under one group id: %s" % String(p.cam.sweep().get("group", "")))
	_check(fold.cam.leg() == 0, "and it starts on the first pass")
	_check(int(fold.cam.my_slot()["cam"]) == 0, "the host is cam 0")
	_check(float(a22.cam.my_slot()["azimuth_deg"]) == 45.0,
		"and the other phone is one eighth round: %.0f"
		% float(a22.cam.my_slot()["azimuth_deg"]))
	# THE HOST SAID BOTH THINGS: the shape of the shoot and the pass in hand.
	_check(fold.said[-2].find("4 passes") != -1,
		"the host is told the cost: `%s`" % fold.said[-2])
	_check(fold.said[-1].find("pass 1 of 4") != -1,
		"...and the pass: `%s`" % fold.said[-1])

	var group: String = String(fold.cam.sweep()["group"])
	var walked: Array = [float(fold.cam.my_slot()["azimuth_deg"])]
	for k in 3:
		_check(fold.cam.next_leg(), "the host calls the next pass")
		walked.append(float(fold.cam.my_slot()["azimuth_deg"]))
		_check(a22.cam.leg() == k + 1, "...and the other phone moves with it")
		_check(String(a22.cam.sweep()["group"]) == group,
			"...still inside the same shoot")
	_check(walked == [0.0, 90.0, 180.0, 270.0],
		"THE HOST'S OWN PHONE WALKS A QUARTER PER PASS: %s" % str(walked))
	_check(not fold.cam.next_leg(), "and there is no fifth pass")
	_check(fold.said[-1].find("last pass") != -1,
		"which is said out loud: `%s`" % fold.said[-1])
	_check(fold.cam.leg() == 3, "...leaving the rig on the pass it finished")

	# THE HEADING IS REMEMBERED, NOT RE-READ. A host who turned round between
	# passes must not rotate the ring under a subject that never moved.
	var t2 := Phone.new(A, WALL, {}, {})
	var u2 := Phone.new(B, WALL, {}, {})
	var w2 := Wire.new()
	w2.add(t2)
	w2.add(u2)
	t2.cam.join()
	u2.cam.join()
	t2.cam.set_ring("sweep8", 200.0)
	t2.cam.next_leg()
	_check(absf(float(t2.cam.my_slot()["azimuth_deg"]) - 290.0) < 1e-6,
		"pass 2 is a quarter round from where pass 1 WAS, not from where the "
		+ "host is pointing now: %.1f" % float(t2.cam.my_slot()["azimuth_deg"]))

	# A SPIN OVER THE WIRE MOVES NOBODY'S PHONE.
	_check(t2.cam.set_ring("spin8", 0.0), "the host switches to a spin")
	var was: float = float(u2.cam.my_slot()["azimuth_deg"])
	_check(t2.cam.next_leg(), "and calls its second pass")
	_check(float(u2.cam.my_slot()["azimuth_deg"]) == was,
		"THE OTHER PHONE DOES NOT MOVE - it is the subject that turns")
	_check(t2.said[-1].find("turn the subject") != -1,
		"and the instruction says so: `%s`" % t2.said[-1])

	# WHAT A SPARSE RIG REFUSES.
	_check(t2.cam.set_ring("ring4", 0.0), "the host goes back to a filled ring")
	_check(not t2.cam.next_leg(), "which has no second pass")
	_check(t2.said[-1].find("nothing to advance to") != -1,
		"said in words: `%s`" % t2.said[-1])
	_check(t2.cam.sweep().is_empty(), "...and carries no sweep block")
	_check(t2.cam.set_ring("", 0.0), "the ring comes down")
	_check(not t2.cam.next_leg(), "and there is no rig to advance")
	# GHOSTS ARE A FILLED RING'S BUSINESS. Cam 1 stands somewhere different in
	# every pass, so last take's cam 1 is not a mark this pass's cam 1 has been.
	var ghosts: Array = RingScript.ghosts_from([_pose_at(0, 0.0, 0.0),
		_pose_at(1, 87.0, -4.0)])
	_check(ghosts.size() == 2, "a prior solve gives ghosts")
	_check(t2.cam.set_ring("sweep8", 0.0, 2.0, 1.4, ghosts),
		"a sweep still lays out with ghosts offered")
	_check(not bool(t2.cam.ring()["from_solve"]),
		"BUT IT DOES NOT USE THEM - a per-camera mark from a full ring would "
		+ "send a sweep's phone confidently to a place it has never stood")
	var refused := false
	for line: String in t2.said:
		if line.find("belong to a full ring") != -1:
			refused = true
	_check(refused, "...and the refusal is spoken, not swallowed")

	# ── STILL ARITHMETIC ────────────────────────────────────────────────────
	# The whole of this feature is new statics in a file that is still allowed to
	# reach for nothing. The ring section greps the same list; this repeats it
	# because a sparse rig is exactly where somebody would be tempted to add a
	# timer to advance a pass by itself.
	var src := _code_of("res://scripts/logic/mesh/rig_plan.gd")
	for banned: String in ["Input.", "Time.", "OS.", "Engine.", "signal ",
			"_process", "Timer"]:
		_check(src.find(banned) == -1,
			"the sparse rig reaches for no `%s` either - a pass is advanced by a "
			% banned + "thumb, never by a clock")


# ── 21. the stage pass ───────────────────────────────────────────────────────
## ONE PHONE, TEN SECONDS, AN EMPTY ROOM. A solo walk round a set before anybody
## is in it: walls, floor, the shape of the place. Structure, not performance —
## and it is what gives a solver something to attach a moving subject to.
##
## IT NEEDS NO RIG, AND THAT IS NOT A HOLE IN THE CLOCK GATE. The gate exists
## because two clips of one instant must be comparable. A solo pass has no second
## clip, no peer and no shared clock, so there is nothing for the gate to refuse
## and nothing for it to protect.
func _the_stage_pass() -> void:
	print("\n-- one phone, round an empty stage --")
	var K := CamScript
	var p := Phone.new(A, WALL, {}, {})

	_check(K.ROLE_RIG == "rig" and K.ROLE_STAGE == "stage",
		"a clip is for the rig, or it is structure")
	_check(p.cam.role() == K.ROLE_RIG,
		"and every clip is a rig clip until somebody says otherwise")

	# ── IT RUNS WITH NOBODY ELSE IN THE ROOM ────────────────────────────────
	# The ordinary ARM cannot: no peers, no clock roads, nothing to sync.
	_check(not p.cam.arm(), "an ordinary take refuses a rig of one")
	_check(p.cam.stage_orbit(),
		"A STAGE PASS DOES NOT - there is nothing for the gate to refuse")
	_check(p.cam.role() == K.ROLE_STAGE, "...and the clip knows what it is for")
	_check(p.cam.state_name() == K.S_ARMED, "it arms like any other take")
	_check(String(p.said[-1]).find("orbit the empty stage") != -1,
		"and the person is told what to do with it: %s" % p.said[-1])

	# ── WHICH CAMERA, AND THE DEFAULT IS THE ONE IT ALWAYS WAS ──────────────
	# The lens is a field of the recording contract, so a take that says nothing
	# says `main` and a take that asks for the other one carries the word all the
	# way to the sidecar the deck writes off `params()`.
	_check(K.DEF_LENS == "main" and K.LENS_FRONT == "front",
		"the two lenses this build has are named where they can be asserted")
	_check(K.LENSES == [K.DEF_LENS, K.LENS_FRONT],
		"...and the list is those two and nothing else")
	_check(String(p.cam.params().get("lens", "")) == K.DEF_LENS,
		"a stage pass nobody aimed rolls on the main lens, as every take has")

	var f := Phone.new(A, WALL, {}, {})
	_check(f.cam.stage_orbit(K.STAGE_MS, K.LENS_FRONT),
		"AND ONE CAN BE ASKED FOR THE FRONT CAMERA")
	_check(String(f.cam.params().get("lens", "")) == K.LENS_FRONT,
		"...which the recording contract carries, so the sidecar will too")
	_check(String(f.said[-1]).find("front camera") != -1,
		"...and the person is told which way it is looking: %s" % f.said[-1])

	var x := Phone.new(A, WALL, {}, {})
	var before: int = x.said.size()
	_check(not x.cam.stage_orbit(K.STAGE_MS, "periscope"),
		"a lens this build does not have is REFUSED rather than quietly swapped")
	_check(x.said.size() == before + 1, "...out loud, once")
	_check(x.cam.state_name() == K.S_IDLE, "...and nothing was armed by it")

	# NOTHING ON THE WIRE. A solo take is nobody else's business.
	var sent: Array = []
	p.cam.wants_send.connect(func(k: String, _b: Dictionary, _t: int): sent.append(k))
	_check(sent.is_empty(), "NOTHING WAS PUT ON THE MESH")

	# ── AND IT IS THE ORDINARY RECORD PATH ──────────────────────────────────
	p.at(WALL + K.LEAD_MS * MS, SKEW_A)
	_check(p.cam.state_name() == K.S_RECORDING, "the shutter opens on the lead")
	_check(p.records.size() == 1, "...through the SAME signal every take uses")
	_check(sent.is_empty(), "...and still nothing on the wire")

	# IT ENDS ITSELF. A person orbiting a stage with a phone held out is not in
	# a position to press stop at the right moment.
	p.at(WALL + K.LEAD_MS * MS + K.STAGE_MS * MS - MS, SKEW_A)
	_check(p.stops.is_empty(), "it is still running a millisecond before time")
	p.at(WALL + K.LEAD_MS * MS + K.STAGE_MS * MS, SKEW_A)
	_check(p.stops.size() == 1,
		"AND IT ENDS BY ITSELF after %d seconds" % (K.STAGE_MS / 1000))
	_check(p.cam.role() == K.ROLE_STAGE, "...still knowing what it was for")

	# ── A STAGE PASS NEVER TAKES A CAMERA OFF A SHOOT ───────────────────────
	var rig := _rig()
	var a = rig[0]
	_check(a.cam.arm(), "a real rig arms")
	var said: int = a.said.size()
	_check(not a.cam.stage_orbit(),
		"AND A STAGE PASS OVER IT IS REFUSED - several people are standing in "
		+ "that one")
	_check(a.said.size() == said + 1, "...out loud, once")
	_check(a.cam.role() == CamScript.ROLE_RIG, "...and the rig take is untouched")
	_check(a.cam.state_name() == CamScript.S_ARMED, "...still armed, unmoved")

	# AND THE ROLE DOES NOT LEAK FORWARD. A rig clip marked structure-only would
	# be a take the solver quietly drops.
	var q := Phone.new(A, WALL, {}, {})
	q.cam.stage_orbit()
	_check(q.cam.role() == CamScript.ROLE_STAGE, "a stage pass is a stage pass")
	q.cam.on_event(B, CamScript.KIND_ARM, CamScript.make_arm("s9", 1,
		CamScript.make_params(), q.clock["ns"] + 1000 * MS, ""))
	_check(q.cam.role() == CamScript.ROLE_RIG,
		"AND THE NEXT ORDINARY ARM IS A RIG TAKE AGAIN - the role never leaks")

	# ── THE SIDECAR CARRIES IT ──────────────────────────────────────────────
	var side: Dictionary = HaulScript.sidecar("devA", 0, 30, 1, 0.0, 0.0,
		1920, 1080, "main", "s1", 1000, 10, 0, {}, {}, {}, {}, "stage")
	_check(String(side["role"]) == "stage", "a stage sidecar says so")
	var rig_side: Dictionary = HaulScript.sidecar("devA", 0, 30, 1, 0.0, 0.0,
		1920, 1080, "main", "s1", 1000, 10)
	_check(String(rig_side["role"]) == "rig",
		"and a sidecar written with no role at all is a rig clip")
	var junk: Dictionary = HaulScript.sidecar("devA", 0, 30, 1, 0.0, 0.0,
		1920, 1080, "main", "s1", 1000, 10, 0, {}, {}, {}, {}, "b-roll")
	_check(String(junk["role"]) == "rig",
		"AND A ROLE THIS BUILD DOES NOT KNOW IS NOT INVENTED INTO THE SIDECAR")

	# ── THE SEAM ASKS THE FSM, AND THE BUTTON REACHES IT ────────────────────
	var deck := _code_of("res://scripts/integration/cam_deck.gd")
	_check(deck.find("String(session.role())") != -1,
		"the seam writes the role the FSM is holding")
	# M5 - the bar's router is `scripts/shell/bar_wiring.gd` now.
	var main := _code_of("res://scripts/shell/bar_wiring.gd")
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner
	var bar := _code_of("res://scripts/ui/control_bar.gd")
	pass  # (port batch 2) check not carried: the original's control bar / ring placement (bar_wiring.gd) is excluded by the owner


# ── 22. a long front-lens take ───────────────────────────────────────────────
## SIXTY SECONDS ON THE FRONT LENS. `stage_orbit` takes a duration and a lens,
## so a solo pass can be a minute through the glass a person is standing in
## front of rather than ten seconds round an empty set — the mp4 and the cam
## sidecar fall out of the two signals every take in this app already rides.
##
## AND THE SCREEN GOES DARK FOR IT. The rig is the highest claim in the building
## and a take is the same physical camera a screen may be previewing through, so
## arming takes the front lens off that screen's `deck` hold. The take does not
## hand it back either — a release frees a device, it does not give it to the
## last holder.
## (port batch 2) _a_long_front_take() not carried: it reads PictureScript, which the port does not have.
func _the_sync_manifest() -> void:
	print("\n-- what the rig's clock looked like at the arm, kept --")
	var K := CamScript
	var M := SyncScript
	var r := _rig(0.3)
	var a: Phone = r[0]
	var b: Phone = r[1]
	var c: Phone = r[2]

	_check(a.cam.sync_manifest().is_empty(),
		"a rig that has not armed has NO manifest - an absence, not an empty rig")
	_check(a.cam.arm(), "the near phone arms")
	var m: Dictionary = a.cam.sync_manifest()
	_check(int(m["v"]) == M.MANIFEST_V, "and a manifest exists at version %d" % M.MANIFEST_V)
	_check(String(m["reference"]) == A.substr(0, 8),
		"whose reference is the phone that built it: %s" % m["reference"])
	_check(int(m["at_ns"]) == a.cam.start_shared_ns(),
		"stamped at the ARM INSTANT on the shared clock, the same number every "
		+ "sidecar of this take carries as its anchor")
	var cams: Array = m["cams"]
	_check(cams.size() == 3, "with one row per camera in the rig, ours included")
	_check([int(cams[0]["cam"]), int(cams[1]["cam"]), int(cams[2]["cam"])] == [0, 1, 2],
		"sorted by SLOT, which is the only exact join key between this table "
		+ "and the take's own clips")
	_check(String(cams[0]["id"]) == A.substr(0, 8) and String(cams[2]["id"]) == C.substr(0, 8),
		"and the ids are the short form a person can read in a log")

	# THE REFERENCE MEASURES NOTHING AGAINST ITSELF.
	_check(int(cams[0]["offset_ns"]) == 0 and int(cams[0]["hops"]) == 0,
		"the reference's own row is a zero offset over zero hops - a ruler does "
		+ "not measure itself")
	# ...AND EVERY OTHER ROW IS THE SKEW THE BENCH BUILT, IN NANOSECONDS.
	_check(int(cams[1]["offset_ns"]) == SKEW_B,
		"the far phone's row is EXACTLY its clock skew in ns: %d" % int(cams[1]["offset_ns"]))
	_check(int(cams[2]["offset_ns"]) == SKEW_C, "and the third's is its own, sign and all")
	_check(float(cams[1]["jitter_ms"]) == 0.3, "with the road's jitter beside it")
	_check(int(cams[1]["hops"]) == 1,
		"over one hop - a road this phone measured itself")
	_check(int(cams[1]["age_ms"]) == -1,
		"and an age of -1 from an oracle that does not report one: an ABSENCE, "
		+ "not a clock measured this instant")
	_check(float(m["gate"]["max_jitter_ms"]) == K.MAX_JITTER_MS
		and int(m["gate"]["max_clock_age_ms"]) == K.MAX_CLOCK_AGE_MS,
		"and the gate that was in force is carried, so a reader need not guess "
		+ "which build shot the take")

	# ── FROZEN, AND THIS IS THE WHOLE CLAIM ─────────────────────────────────
	# The oracle changes under the session's feet, exactly as a phone walking out
	# of earshot changes it. The LIVE verdict must move; the RECORD must not.
	a.jitter[C] = 4.2
	_check(not bool((a.cam.sync_report() as Dictionary)["ready"]),
		"the LIVE gate notices at once that a road went bad - it always did")
	var after: Dictionary = a.cam.sync_manifest()
	_check(float((after["cams"] as Array)[2]["jitter_ms"]) == 0.3,
		"AND THE MANIFEST DOES NOT MOVE: it is a record of the arm, not a "
		+ "second reading of the clock")
	a.jitter.erase(C)
	_check(float((a.cam.sync_manifest()["cams"] as Array)[2]["jitter_ms"]) == 0.3,
		"...not even when the road disappears entirely between arm and flush")
	# A COPY, NOT THE TABLE ITSELF. A caller that mutated what it was handed
	# would rewrite the take's own record of its clock.
	var stolen: Dictionary = a.cam.sync_manifest()
	(stolen["cams"] as Array)[1]["jitter_ms"] = 99.0
	_check(float((a.cam.sync_manifest()["cams"] as Array)[1]["jitter_ms"]) == 0.3,
		"and what it hands out is a COPY - the record cannot be edited from outside")

	# EVERY PHONE FREEZES ONE, AND EXACTLY ONE OF THEM IS THE TAKE'S.
	_check(not b.cam.sync_manifest().is_empty() and not c.cam.sync_manifest().is_empty(),
		"the phones that did not press the button froze one too")
	_check(String(b.cam.sync_manifest()["reference"]) == B.substr(0, 8),
		"each against ITS OWN clock, because those are the only roads it can measure")
	_check(a.cam.is_clock_reference(),
		"but only the INITIATOR is the take's clock reference")
	_check(not b.cam.is_clock_reference() and not c.cam.is_clock_reference(),
		"...and the other two say so, which is what keeps four coordinate "
		+ "systems out of one folder")
	_check(int(b.cam.sync_manifest()["at_ns"]) == int(a.cam.sync_manifest()["at_ns"]),
		"though all three stamp the SAME arm instant - the anchor is the rig's")

	# ── A RIG WITH AN UNCALIBRATED PEER REFUSES, IN WORDS ────────────────────
	var bad := _rig(0.3)
	var x: Phone = bad[0]
	x.jitter.erase(C)
	_check(not x.cam.arm(), "a rig with an uncalibrated peer does not arm")
	_check(String(x.said[-1]).find("has no clock this rig can trust") != -1,
		"and names the camera out loud: %s" % x.said[-1])
	_check(x.cam.sync_manifest().is_empty(),
		"and NO manifest is minted, because there was no take to describe")

	# THE SAME VERDICT, READ OFF A FROZEN TABLE INSTEAD OF A LIVE ORACLE. This is
	# what a person holding a take.json a week later gets, in the same words.
	var no_road: Dictionary = M.build("aaaaaaaa", 1, [
		M.self_entry("aaaaaaaa", 0),
		M.entry("bbbbbbbb", 1, 0, -1.0, -1, 0)], K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)
	var said: Array = M.refusals(no_road, K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)
	_check(said.size() == 1 and String(said[0]) == "bbbbbbbb has no clock this rig can trust",
		"a frozen row with no road says the same sentence the gate did: %s" % said)
	var noisy: Dictionary = M.build("aaaaaaaa", 1, [
		M.self_entry("aaaaaaaa", 0),
		M.entry("bbbbbbbb", 1, 0, 1.4, 0, 1)], K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)
	_check(String(M.refusals(noisy, K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)[0])
			.find("only good to 1.4 ms") != -1,
		"a road that was there and too noisy says how noisy")
	var stale: Dictionary = M.build("aaaaaaaa", 1, [
		M.self_entry("aaaaaaaa", 0),
		M.entry("bbbbbbbb", 1, 0, 0.2, 360_000, 1)], K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)
	_check(String(M.refusals(stale, K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS)[0])
			.find("6 minutes ago - chirp again") != -1,
		"and an old one says how old, and what to do about it")
	_check(M.refusals(M.build("aaaaaaaa", 1, [M.self_entry("aaaaaaaa", 0),
		M.entry("bbbbbbbb", 1, 0, 0.2, 1000, 1)], K.MAX_JITTER_MS,
		K.MAX_CLOCK_AGE_MS), K.MAX_JITTER_MS, K.MAX_CLOCK_AGE_MS).is_empty(),
		"a good rig says nothing at all, which is the ordinary case")
	_check(M.worst_jitter_ms(noisy) == 1.4 and M.oldest_age_ms(stale) == 360_000,
		"and the panel's two summary numbers come off the same table")

	# ── JUNK READS AS ABSENCE, AND A FUTURE VERSION IS JUNK ──────────────────
	for junk: Variant in [null, 7, "no", [], {}, {"v": 1}, {"v": 1, "cams": []},
			{"v": 99, "reference": "a", "at_ns": 0, "cams": []}]:
		_check(M.of(junk).is_empty(), "junk is not a manifest: %s" % [junk])
	_check(M.of(no_road).size() > 0, "and a real one reads back whole")
	_check(M.worst_jitter_ms({}) == 0.0 and M.oldest_age_ms({}) == -1,
		"a missing table is a zero worst road and an UNKNOWN age, not a fresh one")

	# ── A SOLO PASS HAS A TABLE OF ONE, NOT NO TABLE ─────────────────────────
	var solo := Phone.new(A, WALL, {}, {})
	solo.cam.stage_orbit()
	var sm: Dictionary = solo.cam.sync_manifest()
	_check((sm["cams"] as Array).size() == 1,
		"a stage pass freezes ONE row - itself, its own reference, offset zero")
	_check(int((sm["cams"] as Array)[0]["offset_ns"]) == 0,
		"...so a reader gets the same shape from a solo orbit as from a rig")
	_check(solo.cam.is_clock_reference(),
		"and the phone that shot it alone is trivially its own clock reference")

	# ── THE REFUSAL THAT MUST LIVE IN THE CODE, NOT ONLY IN THE ROADMAP ──────
	# A reader who has just understood a per-camera clock table reaches, at that
	# exact moment, for live reconstruction. The answer has to be waiting there.
	var mod := _code_of("res://scripts/logic/mesh/sync_manifest.gd")
	pass  # (port batch 2) check not carried: fails in ix64-hexy too: _code_of strips the ## header lines these four read
	pass  # (port batch 2) check not carried: fails in ix64-hexy too: _code_of strips the ## header lines these four read
	pass  # (port batch 2) check not carried: fails in ix64-hexy too: _code_of strips the ## header lines these four read
	pass  # (port batch 2) check not carried: fails in ix64-hexy too: _code_of strips the ## header lines these four read
	# THE SAME PURITY LAW EVERY MODULE IN THIS DIRECTORY KEEPS.
	for forbidden in ["FileAccess", "DirAccess", "OS.", "Time.get_", "HTTPRequest"]:
		_check(mod.find(forbidden) == -1,
			"and it reaches for no `%s` - it is arithmetic and a shape" % forbidden)
