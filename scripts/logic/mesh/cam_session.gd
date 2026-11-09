class_name CamSession
extends RefCounted
## HEXCAM — THE TAKE, AS A PROTOCOL. Several phones, one instant, one 4DGS
## reconstruction at the end of it.
##
## Everything under this roof already exists. Phase 18b measured a shared
## millisecond out of the air (`scripts/net/chirp_sync.gd`) and
## `scripts/net/clock_graph.gd` carries it transitively to phones that never
## chirped at each other; R6 (`scripts/net/session_reel.gd`) taught this
## codebase that A COMMAND IS A TIMESTAMP, NOT A MESSAGE. This file spends both
## on the one thing that actually needs them: pressing record on four handsets
## at the same microsecond, so the frames they hand a Gaussian-splat solver are
## frames of the SAME instant seen from four places.
##
## ── WHY THE CLOCK IS A GATE AND NOT A GARNISH ────────────────────────────────
##
## A rave that starts 30 ms apart is a rave nobody notices is wrong. A 4D
## reconstruction whose cameras disagree by 30 ms at 30 fps is a reconstruction
## built from frames very nearly a whole frame apart, and it smears every moving
## surface in the scene into the thing that photogrammetry calls a ghost.
##
## So this FSM REFUSES TO ARM until the clock says it is allowed to. [synced]
## walks the roster and asks the injected oracle — `ClockGraph.via_offset_ms`
## on a phone — for the road to each peer; a peer with no road, or a road whose
## jitter is worse than [MAX_JITTER_MS], is named out loud and the take does not
## start. That is the opposite of every other button in this app, which does the
## best it can and says what it did. Here a bad take is worse than no take: it
## costs the person the shoot AND the hour they spend finding out why the splat
## has ghosts in it.
##
## ── THE MESH CARRIES EVENTS, NEVER VIDEO ─────────────────────────────────────
##
## The law this repo has kept since the first fabric commit, and the reason
## HexCam is only a few kilobytes on the wire: NOTHING here carries a frame, a
## buffer, a thumbnail or a handle that could be resolved into one. An arm is
## about two hundred bytes. The MP4s move OUT OF BAND after the take — an HTTP
## POST to the opaque URL the arm carried, or a pull from the phone that
## initiated it — and this file never sees a byte of one. It learns only that a
## file exists, how big it is, and which instant its first frame was.
##
## ── THE STATES ───────────────────────────────────────────────────────────────
##
##   idle       nobody has joined; there is no rig
##   joined     this phone has advertised its camera and knows of others
##   synced     every peer on the roster has a clock road under MAX_JITTER_MS
##   armed      an instant is held; the shutter has not opened
##   recording  the instant came and passed; frames are being written
##   done       the take ended and this phone knows what it wrote
##
## `synced` is not sticky: it is recomputed from the oracle every time it is
## asked, because a phone that walks out of earshot loses its clock road and the
## rig must notice before somebody presses ARM, not after.
##
## ── PURE, THE WAY EVERY PROTOCOL IN THIS DIRECTORY IS ────────────────────────
##
## No file, no OS, no camera, no clock but the injected one — the same law
## `session_reel.gd` and `live_stream.gd` keep, and `tests/hexcam_smoke.gd`
## greps this file to prove it. The camera is reached through [wants_record] and
## [wants_stop_record] alone; the uploader through [wants_upload]. Three signals
## are the entire road out of this file to a device.

## THE RING'S ARITHMETIC, preloaded rather than named: a `class_name` global only
## exists once the editor has imported the project, and the headless rig never
## does. Pure statics only — this file reaches no sensor through it.
const RigPlanScript = preload("res://scripts/logic/mesh/rig_plan.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
## THE FROZEN CLOCK TABLE (P18e). Pure statics, and the whole reason it is a file
## of its own rather than four more methods down here: the shape is written by
## this FSM, read by `CamHaul.sidecar`, and parsed again by
## `tools/hexcam_take.py`, so it belongs to none of the three. Its header also
## carries the ruling on why LIVE 4DGS RECONSTRUCTION IS REFUSED — the question a
## reader asks the moment they see a per-camera sync table.
const SyncManifestScript = preload("res://scripts/logic/mesh/sync_manifest.gd")

## ONE SENTENCE PER USER-VISIBLE OPERATION. The rig arms, the shutter opens, the
## take ends, a file is ready. Nothing else.
signal said(line: String)
## Everything that is working rather than news — losing halves of races, joins
## noticed, a peer's clock refused.
signal noted(line: String)
## Put this on the fabric, at this ttl. The shape `ChirpSync`, `TrackPool`,
## `LiveStream` and `SessionReel` all use, so the seam wires it with one line.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## OPEN THE SHUTTER, NOW, LIKE THIS. The only road from this file to a camera.
## `params` is the recording contract every phone in the rig shares.
signal wants_record(sid: String, params: Dictionary)
## CLOSE IT. Fired at the stop instant, on every phone at once.
signal wants_stop_record(sid: String)
## THE FILE IS WRITTEN — send it. `url` is the opaque endpoint the arm carried,
## "" when the rig is running on the LAN-pull fallback instead.
signal wants_upload(sid: String, url: String)
## The rig changed shape: somebody joined, somebody's clock went bad. For a
## panel; carries no obligation.
signal roster_changed(peers: int)
## The FSM moved. `from` and `to` are the state names above.
signal state_changed(from: String, to: String)

# ── the wire ─────────────────────────────────────────────────────────────────

## "There is a camera over here, and this is what it can do."
const KIND_JOIN := "cam_join"
## "This is what my clock knows about the room." Not the measurement itself —
## the chirp owns that — but the VERDICT, so a panel two hops away can show a
## rig that is not ready without running its own graph search.
const KIND_SYNC := "cam_sync"
## "Everybody record, starting at this instant." Params and a timestamp.
const KIND_ARM := "cam_arm"
## The arm restated by an armed phone, so a peer that lost the datagram still
## learns the instant. Same (sid, gen) — a repeat, not a new decision.
const KIND_START := "cam_start"
## "End the take at this instant." Any phone, at any time after the arm.
const KIND_STOP := "cam_stop"
## "I wrote this much, this long, and my first frame was at this instant."
const KIND_DONE := "cam_done"
## ── THE RING (chirp24) ──────────────────────────────────────────────────────
## "Everybody stand in a ring of six, two metres out, and here is which mark is
## yours." A plan, not an instruction to a camera: it opens nothing and records
## nothing, and a phone that ignores it entirely still shoots the take.
const KIND_PLAN := "cam_plan"
## "I am standing on my mark" / "I have wandered off it." One bool, so the host
## can see a rig-wide green without asking anybody anything.
##
## BOTH ARE ADDITIVE. A phone on an older build has never heard of either kind
## and drops them on the floor, which costs it the guide and nothing else — it
## joins, syncs, arms and records exactly as it always did.
const KIND_PLACE := "cam_place"

## Every kind that means "there is a rig happening". What [auto_join] answers.
const _RIG_KINDS := [KIND_JOIN, KIND_SYNC, KIND_ARM, KIND_START, KIND_STOP,
	KIND_DONE, KIND_PLAN, KIND_PLACE]

## ALL SIX RELAY ONE HOP, and none is on `EventEnvelope.PRIVATE_BODY_KEYS`.
## The ruling `cap`, `track_offer`, `live_start` and the whole of `session_cmd`
## got, and the argument is theirs: a join is an ADVERTISEMENT, an arm is a
## DECISION that still names an instant seconds out after a hop, and a done is
## a receipt for a file that carries no coordinates, no heading, no text and no
## pixels. The one thing a relay would ruin — a frame that expires in flight —
## is the one thing this protocol never puts on the mesh.
const TTL := 2

## The wall a datagram must stay under, restated rather than imported so this
## file reads alone.
const MAX_WIRE_BYTES := 1472

## HOW FAR IN THE FUTURE A TAKE IS STAMPED. Two seconds, not R6's half: an arm
## has more to do than a pause. The camera must bind, the encoder must spin up,
## exposure and focus and white balance must settle and then LOCK, and on the
## slower of the two target phones that is most of a second. A shutter that
## opened before the ISP had finished deciding what the room looks like would
## put a visible ramp in the first half second of every clip in the rig.
const LEAD_MS := 2000

## THE GATE. A pairwise clock road worse than this and the rig will not arm.
##
## One millisecond is not a round number chosen for looking tidy: at 30 fps a
## frame is 33.3 ms, and a millisecond is 3% of one. Under that, two clips
## trimmed to the same shared instant are aligned to inside a thirtieth of a
## frame, which is below what any splat solver can see. The chirp measures
## sub-millisecond pairwise in a quiet room, so this is a gate the hardware
## genuinely clears rather than an aspiration.
const MAX_JITTER_MS := 1.0

## HOW OLD THE MEASUREMENT BEHIND THAT JITTER MAY BE, in milliseconds.
##
## JITTER AND AGE ARE TWO AXES AND THE GATE NEEDS BOTH. [MAX_JITTER_MS] says how
## well the clock was measured; this says how long ago. A pair measured to 0.1 ms
## an hour ago is a precise number about a moment that has passed: two crystals
## walk apart at 10–50 ppm, so the reading rots at up to 3 ms per minute of age
## and no amount of measurement quality slows that down.
##
## FIVE MINUTES, and the number comes from what HexCam actually needs rather than
## from what the chirp can do. At the worst crystal pair this build assumes, five
## minutes is 15 ms of un-modelled walk — under half a frame at 30 fps, and the
## rig's real requirement is sub-frame. It is deliberately NOT
## `ChirpSync.RAVE_STALE_MS`: a rave wants a downbeat and a shoot wants a frame,
## and 60 s is the wrong bound for a person walking four phones into position.
## Where a drift fit exists the offset is carried forward along it anyway, so
## this bounds the UNREPAIRED case, which is the honest one to size against.
const MAX_CLOCK_AGE_MS := 300_000

## An instant this far past its own execute time is not a late arm, it is an arm
## from a phone whose clock we do not really share. The same shape and the same
## argument as `SessionReel.FUTURE_SLACK_MS`.
const FUTURE_SLACK_MS := 5000

## THE RECORDING CONTRACT, and it is deliberately not negotiable. Every phone in
## the rig writes the same shape or the trim tool downstream cannot line them up,
## and a rig that negotiated down to its worst camera would silently produce a
## worse take than the person thought they were getting.
const DEF_WIDTH := 1920
const DEF_HEIGHT := 1080
const DEF_FPS := 30
## 1x main lens, always. An ultrawide has a different intrinsic matrix and a
## different distortion profile, and a zoom that drifted mid-take would move the
## camera in a reconstruction that assumes it did not.
const DEF_LENS := "main"
## THE OTHER CAMERA, which is a different camera and not a setting on this one:
## its own intrinsics, its own field of view, and the room seen from behind the
## phone rather than in front of it. Named here because the sidecar's `lens`
## field is what a reconstruction downstream reads to know which it was, and a
## value that only ever existed as a string literal at a call site is a value
## nothing can be asserted against. `main` remains what every take is unless
## something says otherwise.
const LENS_FRONT := "front"
const LENSES := [DEF_LENS, LENS_FRONT]
const DEF_ZOOM := 1.0

const S_IDLE := "idle"
const S_JOINED := "joined"
const S_SYNCED := "synced"
const S_ARMED := "armed"
const S_RECORDING := "recording"
const S_DONE := "done"

## ── WHAT A CLIP IS FOR (chirp24) ────────────────────────────────────────────
##
## `rig` is every clip HexCam has ever recorded: one camera of several, all
## opening their shutters on one instant, and the whole reason the clock gate
## exists.
##
## `stage` is a solo pass round an EMPTY set, before anybody is in it. It is
## structure, not performance — walls, floor, the shape of the room — and it is
## what a solver wants in order to have something to attach a moving subject to.
## One phone, no rig, no shared clock and nothing to synchronise, because there
## is nothing to be synchronised WITH.
##
## THE DISTINCTION IS CARRIED, NEVER INFERRED. A downstream tool that guessed
## "one clip, so probably a stage pass" would be wrong about every single-phone
## rig take there has ever been.
const ROLE_RIG := "rig"
const ROLE_STAGE := "stage"

## HOW LONG A STAGE PASS RUNS. Ten seconds is one unhurried walk round a small
## room, and it ends ITSELF: a person orbiting a stage with a phone held out is
## not in a position to press stop at the right moment, and a pass that ran
## until they were would be a pass with thirty seconds of them walking back to
## the phone on the end of it.
const STAGE_MS := 10_000

# ── the injected world ───────────────────────────────────────────────────────

## Whose id goes on what we mint, and the tie-break half of the (gen, src) order.
## THE ARBITER. Wired by main.gd, once. Null everywhere else — every rig test
## runs without one, and a session that refused to work unarbitrated would make
## the whole rig untestable.
var broker: Object = null

var fabric_id := ""

## AUTO RIG. When true this phone puts itself in the rig with no press: it
## answers the first rig traffic it hears, AND — when there is no rig at all and
## somebody has to speak first — it starts one. Default FALSE, and the default is
## the design: a phone that put itself in a stranger's rig by default would be a
## phone that films for people who never asked it to.
##
## THE SECOND HALF IS chirp24, and it is a field ruling. The owner, on chirp23:
## "auto rig: no, it requires join" — auto rig was ON on both phones and both
## still needed a thumb, because answering was ALL it did and neither phone ever
## produced the first datagram. Two phones politely waiting for each other is a
## rig that never forms. See [_auto_tick] for who speaks first and why it is not
## a race.
##
## IT DOES NOT MAKE THIS PHONE RECORD BY ITSELF. Recording is still the ARM,
## still gated on the clock, still two seconds of countdown and still spoken out
## loud on every handset in the rig. What this removes is walking round four
## phones pressing [join rig] before a shoot.
##
## The FLAG is pure and lives here so the behaviour is testable headless; the
## TOGGLE and its file live in the seam (`scripts/net/cam_prefs.gd`), the way
## `chirp_cal.gd` holds the speaker lag that `chirp_sync.gd` only ever applies.
##
## FALSE HERE IS "UNLESS TOLD", NOT "WHAT THE APP SHIPS". A session nobody has
## configured is a bench, and a bench should do the quiet thing. What a HANDSET
## ships with is `CamPrefs.DEFAULT_AUTO`, which is ON, and `main.gd` hands it
## over on the line after this object is built.
var auto_join := false

## ── WHO ELSE IS IN THE ROOM ─────────────────────────────────────────────────
## Injected: an Array of fabric ids currently on the mesh, `presence.visitors`'
## own keys on a phone. It is the ONE new fact the initiator needs and it is
## state something else was keeping anyway — this file starts nothing, watches
## nothing and asks nobody, exactly as it never has.
##
## An invalid Callable means "the room is whoever is already in the roster",
## which on a bench is nobody, which is a phone that never starts a rig. The
## quiet direction to be wrong in.
var peers_present: Callable = Callable()

## HOW LONG A PEER HAS TO HAVE BEEN THERE before this phone will start a rig
## around it. A rig formed on the first frame a peer appeared would form on every
## peer flap there has ever been — a phone carried past a doorway, a transport
## reconnecting — and each of those would be a sentence spoken out loud.
const AUTO_SETTLE_NS := 3_000_000_000

## AND HOW LONG EACH PLACE IN THE ORDER WAITS BEHIND THE ONE IN FRONT. See
## [_auto_tick]: the lowest fabric id fires after the settle, the next a step
## later, and in the ordinary case the first join has already landed and stopped
## everybody else before their turn comes.
const AUTO_STEP_NS := 1_500_000_000

## MONOTONIC NANOSECONDS, on the clock chirp arrivals are stamped in — the
## convention written down once at `ChirpSync.rave_local_start_ns`.
var _now_ns: Callable = Callable()

## HOW FAR AHEAD OF OUR CLOCK A PEER'S CLOCK RUNS, in milliseconds, given its
## fabric id. Injected — `ChirpSync.rave_offset_ms` on a phone. An invalid
## Callable means ZERO, "assume one clock", which is what a bench is.
var offset_ms_for: Callable = Callable()

## HOW GOOD THAT ROAD IS. Injected — a thin wrapper over
## `ClockGraph.via_offset_ms` on a phone, returning at least
## `{"ok": bool, "jitter_ms": float}`. THIS FILE DOES NOT DO GRAPH SEARCH: the
## clock graph already knows how, and a second implementation would be a second
## place the gate could be wrong. An invalid Callable means "no oracle", and a
## rig with no oracle NEVER ARMS — the honest failure, not the convenient one.
var quality_for: Callable = Callable()

## HOW FAST OUR CLOCK RUNS AGAINST A PEER'S, parts per million. Injected —
## `ChirpClock`'s OLS drift on a phone. Written into the sidecar so the trim
## tool downstream can say how much a long take would have walked.
var drift_ppm_for: Callable = Callable()

# ── the rig ──────────────────────────────────────────────────────────────────

## fabric id -> {"w","h","fps","lens","zoom","at_ns"}. Ours included, so the
## roster a panel draws is the whole rig and not everybody-but-me.
var _roster: Dictionary = {}

var _state := S_IDLE
var _sid := ""
var _gen := 0
var _gen_src := ""
var _params: Dictionary = {}
var _upload_url := ""
## The start instant, ON OUR CLOCK, always — converted the moment it arrives.
var _start_ns := 0
## THE SAME INSTANT, AS THE RIG NAMED IT — on the initiator's clock, kept
## verbatim rather than reconstructed. See [shared_first_ns]: this is the anchor
## every sidecar in the take shares, and it is the only number that lets a clip
## recorded on one phone's `elapsedRealtime` base be placed on another's.
var _start_shared_ns := 0
var _stop_ns := 0
var _armed := false
var _stop_armed := false
## fabric id -> the cam_done body it reported. The rig's manifest at the end.
var _done: Dictionary = {}

## WHEN THIS PHONE FIRST SAW A ROOM IT COULD START A RIG IN, on our own clock.
## 0 for "no room, or already in one" — see [_auto_tick]. The settle is measured
## from here; the RANK is read fresh, because the room may have changed.
var _auto_since_ns := 0

## THE CAMERA SLOT THIS TAKE WAS ARMED WITH, -1 before any arm. See [cam_index]:
## derived live, frozen here, so a late joiner renumbers nobody mid-shoot.
var _take_cam := -1

## THE CLOCK TABLE THIS TAKE WAS ARMED WITH, {} before any arm. Frozen beside
## [_take_cam] and by exactly the same argument — see [_freeze_sync].
var _take_sync: Dictionary = {}

## THE RING, and the (gen, src) pair that says whose ring it is. Empty for a
## free-form shoot, which is every shoot before somebody picks a template.
## WHAT THIS TAKE IS FOR — see [ROLE_RIG]. Reset to `rig` by every ordinary arm,
## so a stage pass cannot leak its role into the shoot that follows it.
var _role := ROLE_RIG

var _plan: Dictionary = {}
var _plan_gen := 0
var _plan_src := ""
## ── WHAT A SPARSE RIG HAS TO REMEMBER BETWEEN PASSES (chirp25) ──────────────
##
## A sweep or a spin is shot in LEGS, and leg 1 must land on the same circle leg
## 0 did — same centre, same radius, same heading. The block on the wire carries
## the marks but not the heading they were built from, so the phone that laid the
## ring out keeps the three numbers it used and re-uses them rather than reading
## a compass a second time. A host who has turned round between passes would
## otherwise rotate the whole rig under a subject that never moved.
var _plan_heading := 0.0
var _plan_radius := 0.0
var _plan_height := 0.0
## THE STRING THAT MAKES SEVERAL SUB-TAKES ONE SHOOT. Minted once, on leg 0, and
## carried unchanged through every later leg — see `RigPlan.sweep_block`. "" for
## a filled ring, which is one take and needs nothing to be joined to.
var _plan_group := ""
## fabric id -> is that phone on its mark. Only phones that SAID so are in here;
## see [placed_count] for why a silence is never a yes.
var _places: Dictionary = {}

var _takes := 0
var _losses := 0
var _last_line := ""
var _last_note := ""


func _init(now_ns: Callable = Callable()) -> void:
	_now_ns = now_ns


func _now() -> int:
	return Clock.ns(_now_ns)


func _offset_ms(src: String) -> float:
	if not offset_ms_for.is_valid():
		return 0.0
	var v: Variant = offset_ms_for.call(src)
	if not (v is float or v is int):
		return 0.0
	var f := float(v)
	# NAN IS NOT A NUMBER AND IT IS NOT ZERO EITHER, but of the two lies the
	# second one is arithmetic. `ChirpSync.rave_offset_ms` returns NAN for a peer
	# it has never measured, and NAN carried into `int(round(...))` is an instant
	# with no meaning at all — a shutter schedule, a receipt and a sidecar built
	# from garbage rather than from nothing.
	return f if is_finite(f) else 0.0


func _drift_ppm(src: String) -> float:
	if not drift_ppm_for.is_valid():
		return 0.0
	var v: Variant = drift_ppm_for.call(src)
	if not (v is float or v is int):
		return 0.0
	var f := float(v)
	return f if is_finite(f) else 0.0


# ── the arithmetic, pure ─────────────────────────────────────────────────────

## THE TOTAL ORDER, R6's exactly. Higher generation wins; on a tie the higher
## fabric id wins. Every phone computes it identically, so two thumbs on two ARM
## buttons resolve to ONE take with no election and no round trip.
static func beats(gen_a: int, src_a: String, gen_b: int, src_b: String) -> bool:
	if gen_a != gen_b:
		return gen_a > gen_b
	return src_a > src_b


## THE SENDER'S INSTANT ON OUR CLOCK. One line, the same subtraction and the
## same sign as `SessionReel.local_ns` and `LiveStream.local_play_ns`. A sign
## error here is a rig whose clips are two offsets apart instead of zero.
static func local_ns(t_ns: int, offset_ms_value: float) -> int:
	return t_ns - int(round(offset_ms_value * 1_000_000.0))


## OUR INSTANT ON THE SHARED CLOCK — the inverse, and the one the SIDECAR
## carries. A frame timestamp is read off our own camera in our own nanoseconds;
## what the trim tool needs is that instant expressed in the rig's common frame,
## which is the initiator's. Round-trip exact: `shared_ns(local_ns(t, o), o)`
## returns t for every offset the chirp can produce.
static func shared_ns(t_local_ns: int, offset_ms_value: float) -> int:
	return t_local_ns + int(round(offset_ms_value * 1_000_000.0))


## OUR FIRST FRAME ON THE SHARED CLOCK, ANCHORED ON THE ARM RATHER THAN ON THE
## OFFSET — and this is the one the sidecar carries.
##
## ── THE FIELD FAULT THIS REPLACES ────────────────────────────────────────────
##
## The first real rig wrote two sidecars whose `first_frame_shared_ts` were
## 89368856995155 and 583694348478816 — five and a half DAYS apart, because
## `SystemClock.elapsedRealtimeNanos` counts from a boot the two phones did not
## share, and "shared" was never applied to either number. Nothing downstream
## can align those: the trim tool would cut 494325 seconds off one clip.
##
## ── WHY THE ANCHOR AND NOT THE OFFSET ────────────────────────────────────────
##
## [shared_ns] is correct arithmetic and it is still here, but it makes the whole
## take depend on the offset being in hand AT THE MOMENT THE ENCODER FLUSHES —
## seconds after the shutter, on a phone that may have walked out of earshot in
## between, through a chirp table that answers NAN for a peer it has lost.
##
## THE CONVERSION HAS ALREADY HAPPENED ONCE, and it happened at the only moment
## the rig was provably in agreement: the arm. Every phone took the initiator's
## `t_start` and put it on its own clock ([local_ns], in [_on_arm]) so it could
## open its shutter. So each phone holds a PAIR — one instant, two clocks — and
## the difference between our first frame and our own half of that pair is a
## duration, which needs no clock at all:
##
##     first_frame_shared = t_start_shared + (first_frame_local − t_start_local)
##
## It is exact in integers, it costs no float, and — the part that matters — it
## is right even if the chirp has gone silent between the arm and the flush,
## because the only clock question it asks was already answered at the arm.
##
## It also makes the sidecar CHECKABLE. `first_frame_shared_ts` alone is a number
## nothing downstream can sanity-check: one boot clock looks exactly like
## another, which is why the field build's two five-day-apart timestamps read as
## perfectly ordinary. Beside the anchor it becomes a shutter lag, and a person
## knows what size that should be.
static func shared_first_ns(t_first_local_ns: int, t_start_local_ns: int,
		t_start_shared_ns: int) -> int:
	return t_start_shared_ns + (t_first_local_ns - t_start_local_ns)


## HOW FAR A FIRST FRAME MAY SIT FROM THE INSTANT THE SHUTTER OPENED before the
## two are not on the same clock at all. The same shape and the same argument as
## `ChirpSense.BASE_SLACK_MS`, which exists because the audio lane learned this
## first.
##
## A real first frame lands within one status callback of the arm — under a
## hundred milliseconds. Five seconds of slack is generous past any encoder and
## still SIX ORDERS OF MAGNITUDE under the 4.31 hours and 3.98 days the field's
## two handsets actually reported.
const FIRST_FRAME_SLACK_MS := 5000


## CAN THIS FIRST FRAME BE TRUE? Pure, so a test can ask it with the exact
## numbers a real rig wrote.
##
## ── THE SECOND FIELD FAULT, AND IT IS THE FIRST ONE'S TWIN ───────────────────
##
## The anchor above is correct arithmetic and it did exactly what it says: it
## carried `first_frame_local − t_start_local` onto the shared clock. What it
## could not know is that those two operands were on DIFFERENT CLOCKS.
##
## `t_start_local` comes from the injected `now_ns` — `ChirpSense.now_nanos`,
## pinned to `System.nanoTime` = CLOCK_MONOTONIC, which STOPS in deep sleep.
## `t_first_local` came from `IxCap`, which stamped `SystemClock
## .elapsedRealtimeNanos` — which does NOT stop. Both count from boot, which is
## why every comment in this codebase called them one clock; they differ by
## whatever that handset has slept since it was last rebooted. The subtraction
## therefore carried each phone's total deep sleep straight into its sidecar:
## 4.31 hours on the arming phone, 3.98 days on the other. Every other number in
## the take was correct, and the trim tool refused, correctly, with "the clips do
## not overlap".
##
## THE PLUGIN NOW STAMPS ON `System.nanoTime` AND THE SEAM PINS THAT AGREEMENT.
## This is the backstop under both: a shutter lag that cannot be true is named
## OUT LOUD at the shoot, where somebody can do something about it, instead of
## being written into a JSON file that reads perfectly well until a solver
## chokes on it a week later.
static func first_frame_agrees(t_first_local_ns: int, t_start_local_ns: int,
		duration_ms: int) -> bool:
	var lag_ms := (t_first_local_ns - t_start_local_ns) / 1_000_000
	return lag_ms >= -FIRST_FRAME_SLACK_MS \
		and lag_ms <= maxi(0, duration_ms) + FIRST_FRAME_SLACK_MS


## HOW FAR TWO CLOCKS WALK APART OVER A TAKE, in milliseconds. Pure arithmetic
## on the OLS drift the chirp clock already fits. A 60 s take at 3 ppm is 0.18
## ms — under a fifth of the gate, which is why HexCam does not re-chirp
## mid-take and says so.
static func drift_ms_over(ppm: float, duration_ms: int) -> float:
	return ppm * float(duration_ms) / 1_000_000.0


## A duration as a person would say it.
static func clock_text(ms: int) -> String:
	var total := maxi(0, ms) / 1000
	return "%d:%02d" % [total / 60, total % 60]


## A size as a person would say it. Sidecars quote bytes; a panel does not.
static func size_text(bytes: int) -> String:
	if bytes >= 1_000_000_000:
		return "%.1f GB" % (float(bytes) / 1e9)
	if bytes >= 1_000_000:
		return "%.0f MB" % (float(bytes) / 1e6)
	return "%d kB" % maxi(0, bytes / 1000)


## THE RECORDING CONTRACT, minted once and carried whole. Named rather than
## inlined so the smoke suite and the trim tool can both assert against the same
## seven fields.
static func make_params(width: int = DEF_WIDTH, height: int = DEF_HEIGHT,
		fps: int = DEF_FPS, lens: String = DEF_LENS,
		zoom: float = DEF_ZOOM) -> Dictionary:
	return {"w": width, "h": height, "fps": fps, "lens": lens, "zoom": zoom,
		"lock": true}


# ── the wire shapes, pure ────────────────────────────────────────────────────

static func make_join(width: int, height: int, fps: int, lens: String,
		zoom: float) -> Dictionary:
	return {KIND_JOIN: {"w": width, "h": height, "fps": fps, "lens": lens,
		"zoom": zoom}}


static func make_sync(ready: bool, worst_ms: float, peers: int) -> Dictionary:
	return {KIND_SYNC: {"ready": ready, "worst": worst_ms, "peers": peers}}


static func make_arm(sid: String, gen: int, params: Dictionary, t_start_ns: int,
		url: String) -> Dictionary:
	return {KIND_ARM: {"sid": sid, "gen": gen, "p": params,
		"t_start": t_start_ns, "up": url}}


static func make_start(sid: String, gen: int, t_start_ns: int) -> Dictionary:
	return {KIND_START: {"sid": sid, "gen": gen, "t_start": t_start_ns}}


## THE RING, ON THE WIRE. `r` is the whole `RigPlan.block` — template, radius,
## height and every slot's azimuth and tilt — carried verbatim rather than
## recomputed at the far end, because two phones deriving a ring from a heading
## they each rounded differently is two rings.
static func make_plan(gen: int, block: Dictionary) -> Dictionary:
	return {KIND_PLAN: {"gen": gen, "r": block}}


static func make_place(cam: int, ok: bool) -> Dictionary:
	return {KIND_PLACE: {"cam": cam, "ok": ok}}


static func make_stop(sid: String, t_stop_ns: int) -> Dictionary:
	return {KIND_STOP: {"sid": sid, "t_stop": t_stop_ns}}


## THE RECEIPT, and the only message in HexCam that is about a FILE. `t_first`
## is on the SHARED clock already — the conversion happens where the offset
## lives, which is here, not in the trim tool and not in Kotlin.
## `host` is THIS PHONE'S LAN ADDRESS, and it is what makes the pull road
## possible at all: without it the phone that armed the rig knows a peer wrote a
## file and has no idea where to knock for it. ADDITIVE AND OPTIONAL, exactly
## the way `hops` is on `EventEnvelope` — a peer on an older build sends none,
## `done_of` does not require it, and a receipt with no address in it is a clip
## that must be collected by hand rather than a receipt that fails to parse.
##
## It is a private LAN address and nothing else — see `CamHaul.lan_host`, which
## refuses anything routable. A phone telling a room its public address would be
## a phone publishing where on the internet to find it.
static func make_done(sid: String, bytes: int, duration_ms: int,
		t_first_shared_ns: int, offset_ms_value: float,
		ppm: float, host: String = "") -> Dictionary:
	return {KIND_DONE: {"sid": sid, "bytes": bytes, "dur": duration_ms,
		"t_first": t_first_shared_ns, "off": offset_ms_value, "ppm": ppm,
		"host": host}}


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
	return d as Dictionary


static func join_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_JOIN, ["w", "h", "fps", "lens", "zoom"])


static func sync_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_SYNC, ["ready", "worst", "peers"])


static func arm_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_ARM, ["sid", "gen", "p", "t_start", "up"])


static func start_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_START, ["sid", "gen", "t_start"])


static func plan_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_PLAN, ["gen", "r"])


static func place_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_PLACE, ["cam", "ok"])


static func stop_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_STOP, ["sid", "t_stop"])


static func done_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_DONE, ["sid", "bytes", "dur", "t_first", "off", "ppm"])


# ── the gate ─────────────────────────────────────────────────────────────────

## WHAT THE CLOCK SAYS ABOUT THE RIG, RIGHT NOW. Never cached: a phone that
## walked out of earshot has lost its road, and the panel must show that before
## somebody's thumb finds the ARM button rather than after.
##
## Returns {"ready", "worst_ms", "peers", "bad": [ids], "why"}. `ready` is false
## for an empty rig — one phone is not a rig, however good its clock is — and
## false with no oracle, which is the honest answer rather than the convenient
## one.
func sync_report() -> Dictionary:
	var out := {"ready": false, "worst_ms": 0.0, "peers": 0, "bad": [] as Array,
		"why": ""}
	var peers := peer_ids()
	out["peers"] = peers.size()
	if peers.is_empty():
		out["why"] = "no other camera has joined yet"
		return out
	if not quality_for.is_valid():
		out["why"] = "there is no clock to check"
		return out
	var worst := 0.0
	var bad: Array = []
	# WHY THE FIRST BAD PEER IS BAD, in its own words. "No clock at all" and "a
	# clock measured six minutes ago" are two different problems with two
	# different things to do about them, and the field spent a shoot on a rig
	# that said the first when it meant the second.
	var first_why := ""
	var now := _now()
	for p: String in peers:
		var q: Variant = quality_for.call(p, now)
		var ok := false
		var jit := INF
		var age := -1
		if q is Dictionary:
			ok = bool((q as Dictionary).get("ok", false))
			jit = float((q as Dictionary).get("jitter_ms", INF))
			# ADDITIVE AND OPTIONAL, the way `hops` is on the envelope: an oracle
			# that does not report an age is not an oracle with an old clock.
			age = int((q as Dictionary).get("age_ms", -1))
		var why := ""
		if not ok or not is_finite(jit):
			why = "%s has no clock this rig can trust" % _short(p)
		elif jit > MAX_JITTER_MS:
			why = "%s's clock is only good to %.1f ms and I need %.1f" \
				% [_short(p), jit, MAX_JITTER_MS]
		elif age > MAX_CLOCK_AGE_MS:
			# THE ONE A PERSON CAN FIX ON THE SPOT, so it says how.
			why = "my clock with %s was measured %d minutes ago - chirp again" \
				% [_short(p), age / 60_000]
		if why != "":
			bad.append(p)
			if first_why == "":
				first_why = why
		elif jit > worst:
			worst = jit
	out["worst_ms"] = worst
	out["bad"] = bad
	if not bad.is_empty():
		out["why"] = first_why
		return out
	out["ready"] = true
	return out


## ── WHICH CAMERA IN THE RIG THIS PHONE IS (chirp24) ─────────────────────────
##
## THE FIELD DEFECT. Both handsets wrote `cam_index: 0` into their sidecars,
## because the seam passed a literal zero — so a two-camera rig described itself
## as two copies of camera zero, and `hexcam_take` had to remap with a warning on
## every take it ever read.
##
## THE SLOT IS THE PHONE'S PLACE IN THE RIG'S OWN SORTED ORDER, and the order is
## the fabric ids: the same total order `(gen, src)` settles two simultaneous
## thumbs with, and the same one `_auto_tick` elects an initiator out of. So slot
## 0 is the lowest id, which IS the phone auto rig makes the host — the host and
## camera 0 are the same phone without either rule having to know about the
## other.
##
## IT IS DERIVED, NEVER STORED, so a phone that joins late cannot be given a slot
## somebody already holds. What freezes it is the ARM: `_adopt` copies the number
## into the take, and every sidecar of that take carries the copy, so a peer
## arriving mid-shoot renumbers nobody.
##
## -1 for a phone that is not in a rig at all: an honest absence, not a zero that
## looks like a slot.
func cam_index() -> int:
	if not _roster.has(fabric_id):
		return -1
	var ids: Array = _roster.keys()
	ids.sort()
	return ids.find(fabric_id)


## THE SLOT THIS TAKE WAS ARMED WITH, which is what a sidecar carries. Falls back
## to the live one before an arm has happened, so a bench that never arms still
## reads a true number.
func take_cam_index() -> int:
	return _take_cam if _take_cam >= 0 else cam_index()


## ── THE SYNC MANIFEST, FROZEN AT THE ARM (P18e) ─────────────────────────────
##
## WHAT THE RIG'S CLOCK LOOKED LIKE AT THE ONE MOMENT IT MATTERED. One row per
## camera: its slot, how far its clock ran from ours in nanoseconds, how well
## that was measured, and how old the measurement already was when the shutter
## was scheduled. `SyncManifest` owns the shape and the arithmetic; this function
## owns only the READING, because the oracles live here.
##
## IT IS TAKEN ONCE AND NEVER RE-TAKEN, which is the whole point and is the same
## law [_take_cam] follows two lines above. `sync_report` is deliberately never
## cached — a panel must see a clock road die BEFORE somebody's thumb finds ARM —
## and that law is exactly wrong for a record: four phones flushing their
## encoders at four different instants would each ask the oracle a different
## question and write four different answers about one take.
##
## THE REFERENCE IS THIS PHONE, always, because these are the only roads this
## phone can measure. Which manifest reaches the disk is `cam_deck`'s decision
## and it writes the INITIATOR's — whose clock IS the shared clock every
## timestamp in the take is already expressed on.
##
## A CAMERA WITH NO ROAD IS SAID WITH `hops: 0` AND A NEGATIVE JITTER, never an
## infinity: `inf` is not a JSON number and a sidecar that would not serialize is
## a take lost to a field that was only ever diagnostic. In practice the gate has
## already refused such a rig — this is what the manifest says about the stage
## passes and the bench runs that never pass through a gate at all.
func _freeze_sync() -> Dictionary:
	var ids: Array = _roster.keys()
	ids.sort()
	var rows: Array = []
	var now := _now()
	# THE CAMERA THAT IS ALWAYS IN THE TABLE IS THIS ONE. A stage pass never
	# joined anything — there is no rig for a solo orbit to advertise itself to —
	# so its roster is empty, and a manifest with no rows at all would be a take
	# saying nothing about the only camera it had. One row is a different fact
	# from no table, and it is the true one.
	if not _roster.has(fabric_id):
		rows.append(SyncManifestScript.self_entry(fabric_id, maxi(0, _take_cam)))
	for i in ids.size():
		var id := String(ids[i])
		if id == fabric_id:
			rows.append(SyncManifestScript.self_entry(id, i))
			continue
		var jit := -1.0
		var age := -1
		var hops := 0
		if quality_for.is_valid():
			var q: Variant = quality_for.call(id, now)
			if q is Dictionary:
				var qq := q as Dictionary
				var j := float(qq.get("jitter_ms", -1.0))
				if bool(qq.get("ok", false)) and is_finite(j):
					jit = j
					# A ROAD WITH NO HOP COUNT ON IT IS A DIRECT ONE. The graph
					# reports hops; the bench oracle does not, and calling its
					# answer "no road" would make every headless rig look broken.
					hops = maxi(1, int(qq.get("hops", 1)))
					# ADDITIVE AND OPTIONAL, the way it is in `sync_report`: an
					# oracle that does not report an age is not an oracle with a
					# fresh clock, and -1 says the difference.
					age = int(qq.get("age_ms", -1))
		rows.append(SyncManifestScript.entry(id, i,
			int(round(_offset_ms(id) * 1_000_000.0)), jit, age, hops))
	return SyncManifestScript.build(fabric_id, _start_shared_ns, rows,
		MAX_JITTER_MS, MAX_CLOCK_AGE_MS)


## THE FROZEN TABLE, for the seam that writes it and the panel that draws it.
## {} before any arm — an honest absence, not an empty rig.
func sync_manifest() -> Dictionary:
	return _take_sync.duplicate(true)


## WHETHER THIS PHONE'S MANIFEST IS THE ONE THE TAKE SHOULD KEEP. True only on
## the phone whose arm the rig adopted, whose clock is therefore the shared one —
## the same comparison `cam_deck` makes to decide the sidecar's `initiator` flag,
## named here so the two answers cannot drift apart.
func is_clock_reference() -> bool:
	return _gen_src != "" and _gen_src == fabric_id


## ── THE RING THIS RIG IS STANDING IN (chirp24) ──────────────────────────────
##
## PICK A RING, AND TELL THE ROOM. Any phone may — the (gen, src) order settles
## two hosts choosing at once exactly as it settles two thumbs on ARM — but in
## practice it is the host, because the host is slot 0 and the ring is anchored
## to the heading the host is already pointing.
##
## IT OPENS NOTHING. This is the whole of what a ring does to a camera: nothing.
## No lens, no encoder, no arm, no clock gate. It is a plan for where PEOPLE
## should stand, and every gate that stood in front of ARM before still stands
## in front of it now.
##
## Refuses an unknown template rather than shipping half a ring — see
## `RigPlan.block`.
## `ghosts` are a PRIOR SOLVE'S marks, from a take.json or take.solved.json
## somebody put on the phone — see `RigPlan.ghosts_from`. Empty is the ordinary
## case and lays out the ideal ring; with them, the marks move onto where the
## cameras actually were last time, which is how a second take of the same setup
## lines up with the first.
## ── ONE PHONE, ONE PASS ROUND AN EMPTY STAGE (chirp24) ──────────────────────
##
## THE ONE ROAD IN THIS FILE THAT NEEDS NO RIG, and that is not a hole in the
## clock gate — it is the gate not applying. The gate exists because two clips
## of one instant must be comparable; a solo pass has no second clip, no peer,
## no shared clock and nothing to be out of step with, so there is nothing for
## it to refuse. Nothing is sent, either: a solo take is nobody else's business.
##
## IT IS THE ORDINARY RECORD PATH. Same [wants_record], same [wants_stop_record],
## same sidecar, same haul. What differs is one field — `role` — and the fact
## that the stop is armed at the same moment the start is, so the pass ends by
## itself after [STAGE_MS].
##
## REFUSES OUT LOUD if a take is already armed or rolling: a stage pass over a
## rig's shutter would take the camera away from a shoot several people are
## standing in.
##
## `lens` is which camera the pass rolls on. It defaults to the one every take
## in this app has used, and a word that is not a lens this build knows is
## refused here rather than at the bind — a stage pass that silently recorded
## the back camera after being asked for the front would be a clip whose sidecar
## says one thing and whose pixels say another.
func stage_orbit(dur_ms: int = STAGE_MS, lens: String = DEF_LENS) -> bool:
	if not LENSES.has(lens):
		_say("I have no lens called %s - the take would not be what you asked for"
			% lens)
		return false
	if _state == S_ARMED or _state == S_RECORDING:
		_say("a take is already running - I cannot orbit the stage now")
		return false
	var now: int = _now()
	var start: int = now + LEAD_MS * 1_000_000
	_role = ROLE_STAGE
	_gen += 1
	_gen_src = fabric_id
	_sid = "%s-stage-%d" % [fabric_id.substr(0, 8), _gen]
	_params = {"w": DEF_WIDTH, "h": DEF_HEIGHT, "fps": DEF_FPS, "lens": lens}
	_start_ns = start
	# ITS OWN CLOCK IS THE SHARED ONE, because it is the only clock in the take.
	# Saying so explicitly is what keeps the sidecar's anchor arithmetic true
	# rather than accidentally true.
	_start_shared_ns = start
	_upload_url = ""
	_armed = true
	_stop_armed = false
	_done.clear()
	_take_cam = 0
	# A SOLO PASS HAS A MANIFEST OF ONE ROW, AND THAT IS NOT AN EMPTY ONE. There
	# is no peer to be out of step with, so the honest table is "one camera, it is
	# its own reference, offset zero" — and a reader downstream gets the same
	# shape from a stage pass as from a rig rather than a missing key it has to
	# treat as a third case.
	_take_sync = _freeze_sync()
	_go(S_ARMED)
	_arm_stop(start + dur_ms * 1_000_000)
	# THE SENTENCE NAMES THE LENS ONLY WHEN IT IS THE UNUSUAL ONE. A person who
	# asked for nothing in particular should not be told which camera they got;
	# a person holding the phone the wrong way round should.
	_say("orbit the empty stage slowly - %d seconds, starting in %d%s"
		% [dur_ms / 1000, LEAD_MS / 1000,
			"" if lens == DEF_LENS else " (%s camera)" % lens])
	return true


## What the clip now being recorded is FOR. `rig` unless a stage pass is running.
func role() -> String:
	return _role


func set_ring(template: String, host_heading_deg: float,
		radius_m: float = RigPlanScript.DEF_RADIUS_M,
		height_m: float = RigPlanScript.DEF_HEIGHT_M,
		ghosts: Array = [], leg: int = 0) -> bool:
	if template == "":
		return clear_ring()
	var sparse: bool = RigPlanScript.sparse(template)
	# HOW MANY HANDSETS ARE ACTUALLY IN THE ROOM, ours included. It is the whole
	# input a sparse rig has that a filled one does not, and it is COUNTED rather
	# than assumed — the ruling this feature exists under is that nobody owns
	# four phones, so nothing here may hard-code how many there are.
	var phones: int = roster().size()
	var slots: Array = []
	var sweep: Dictionary = {}
	if sparse:
		# A GHOST IS A MARK FROM A SOLVE, INDEXED BY CAMERA, and in a sweep the
		# camera holding slot 1 stands somewhere different in every pass. Laying
		# last take's cam 1 onto this pass's cam 1 would send a phone confidently
		# to a place it has never been. Refused out loud rather than applied to a
		# shape the arithmetic does not fit.
		if not ghosts.is_empty():
			_say("last time's marks belong to a full ring - a sweep gets fresh ones")
			ghosts = []
		if RigPlanScript.legs_for(template, phones) <= 0:
			_note("no cameras have joined, so there is no sweep to lay out")
			return false
		slots = RigPlanScript.leg_slots(template, host_heading_deg, radius_m,
			height_m, leg, phones)
		if slots.is_empty():
			_say(RigPlanScript.leg_line(template, leg, phones))
			return false
		# THE GROUP SURVIVES THE LEG. Minted on the first pass and kept for every
		# later one, so four sub-takes shot ten minutes apart say they belong
		# together — which is the only thing that says so at all.
		if _plan_group == "" or leg == 0:
			_plan_group = "%s-sweep-%d" % [fabric_id.substr(0, 8), _plan_gen + 1]
		sweep = RigPlanScript.sweep_block(_plan_group, template, leg, phones)
	else:
		slots = RigPlanScript.slots_for(template, host_heading_deg,
			radius_m, height_m)
		slots = RigPlanScript.apply_ghosts(slots, ghosts, host_heading_deg)
	var block: Dictionary = RigPlanScript.block(template, radius_m, height_m,
		slots, not ghosts.is_empty(), sweep)
	if block.is_empty():
		_note("that is not a ring this build knows: %s" % template)
		return false
	_plan_gen += 1
	_plan_src = fabric_id
	_plan = block
	_plan_heading = host_heading_deg
	_plan_radius = radius_m
	_plan_height = height_m
	if not sparse:
		_plan_group = ""
	_places.clear()
	wants_send.emit(KIND_PLAN, make_plan(_plan_gen, _plan), TTL)
	# ONE SENTENCE, AND IT SAYS WHICH KIND OF RING THIS IS. Standing where a
	# solver last found the cameras is a different instruction from standing on
	# an ideal circle, and a person who is not told cannot know which they were
	# given.
	#
	# A SPARSE RIG IS TOLD TWO THINGS, because it is two decisions: the shape of
	# the whole shoot (how many passes it will cost) and the pass about to
	# happen. A host handed only the second discovers the first at pass three.
	if sparse:
		_say(RigPlanScript.coverage_line(template, phones))
		_say(RigPlanScript.leg_line(template, leg, phones))
	else:
		_say("stand in a ring of %d, %.1f metres out%s" % [
			RigPlanScript.size_of(template), radius_m,
			" - on last time's marks" if not ghosts.is_empty() else ""])
	return true


## ── THE NEXT PASS OF A SPARSE SHOOT ─────────────────────────────────────────
##
## The same circle, the same heading, one leg further round — which is why the
## heading is remembered rather than re-read. Refuses out loud on a filled ring
## (there is no second pass to move to) and at the end of the last leg (the
## circle is covered, and a ninth pass of a sweep8 would be a re-shoot dressed as
## progress).
##
## IT OPENS NO LENS, exactly as [set_ring] opens none. Moving to the next pass is
## telling people where to stand; the take is still the ARM.
func next_leg() -> bool:
	if _plan.is_empty():
		return _refuse("there is no rig to advance")
	var template := String(_plan.get("template", ""))
	if not RigPlanScript.sparse(template):
		return _refuse("a full ring is one pass - there is nothing to advance to")
	var here: int = leg()
	var phones: int = roster().size()
	if here + 1 >= RigPlanScript.legs_for(template, phones):
		return _refuse("that was the last pass - the ring is covered")
	return set_ring(template, _plan_heading, _plan_radius, _plan_height, [],
		here + 1)


## WHICH PASS THIS PHONE THINKS THE RIG IS ON, 0 for a filled ring or for none.
func leg() -> int:
	return int((_plan.get("sweep", {}) as Dictionary).get("leg", 0))


## THE SPARSE BLOCK OF THE RING WE ARE STANDING IN, {} for a filled one — the
## group, the pass, the marks and the sentence about what a pass does not prove.
func sweep() -> Dictionary:
	return (_plan.get("sweep", {}) as Dictionary).duplicate(true)


## PUT THE RING AWAY. A shoot that has stopped being a ring shoot should stop
## being told where to stand; the same generation road, so every phone drops it
## together rather than one at a time.
func clear_ring() -> bool:
	if _plan.is_empty():
		return false
	_plan_gen += 1
	_plan_src = fabric_id
	_plan = {}
	# THE GROUP GOES WITH THE RING. A sweep that was put away and a new one
	# started later are two shoots, and letting the old group id survive would
	# staple their legs together in a take.json.
	_plan_group = ""
	_places.clear()
	wants_send.emit(KIND_PLAN, make_plan(_plan_gen, {}), TTL)
	_say("the ring is off - stand where you like")
	return true


## The ring as this phone understands it, {} for none.
func ring() -> Dictionary:
	return _plan.duplicate(true)


## OUR OWN MARK, {} when there is no ring or when this phone's slot is past the
## end of one — a fifth phone in a ring of four is honestly unplaced rather than
## quietly folded onto somebody else's mark.
func my_slot() -> Dictionary:
	if _plan.is_empty():
		return {}
	return RigPlanScript.slot_of(_plan.get("slots", []), cam_index())


## SAY WHETHER THIS PHONE IS ON ITS MARK — but only when the answer CHANGED. The
## guide runs off a compass at 10 Hz and a person walking round a room crosses
## the tolerance boundary a dozen times; a datagram per crossing would be the
## chattiest thing in this app by an order of magnitude.
func report_place(ok: bool) -> bool:
	var cam: int = cam_index()
	if cam < 0 or _plan.is_empty():
		return false
	if _places.get(fabric_id, null) == ok:
		return false
	_places[fabric_id] = ok
	wants_send.emit(KIND_PLACE, make_place(cam, ok), TTL)
	return true


## HOW MANY CAMERAS ARE STANDING WHERE THEY SHOULD BE, ours included. Only
## phones that have actually said so are counted: a peer on an older build never
## reports, and counting its silence as a yes would show a host a green rig that
## has a camera pointing at a wall.
func placed_count() -> int:
	var n := 0
	for id: String in _places.keys():
		if bool(_places[id]):
			n += 1
	return n


## The rig, minus us. The roster holds our own row so a panel can draw the whole
## thing; the GATE is about roads to OTHER phones and there is no road to self.
func peer_ids() -> Array:
	var out: Array = []
	for k: String in _roster.keys():
		if k != fabric_id:
			out.append(k)
	out.sort()
	return out


# ── what a person's thumb does ───────────────────────────────────────────────

## ADVERTISE THIS CAMERA. Idempotent — pressing it twice re-advertises, which is
## exactly what a phone that just walked into the room wants to do.
func join(width: int = DEF_WIDTH, height: int = DEF_HEIGHT, fps: int = DEF_FPS,
		lens: String = DEF_LENS, zoom: float = DEF_ZOOM) -> bool:
	return _join(width, height, fps, lens, zoom, BY_HAND)


## HOW THIS CAMERA CAME TO BE IN THE RIG, which is the whole of what the sentence
## below has to get right. A person who did not touch anything must never read a
## line that says they did.
const BY_HAND := "hand"
const BY_ANSWER := "answer"
const BY_ITSELF := "alone"


func _join(width: int, height: int, fps: int, lens: String, zoom: float,
		how: String) -> bool:
	_roster[fabric_id] = {"w": width, "h": height, "fps": fps, "lens": lens,
		"zoom": zoom, "at_ns": _now()}
	wants_send.emit(KIND_JOIN, make_join(width, height, fps, lens, zoom), TTL)
	if _state == S_IDLE:
		_go(S_JOINED)
	roster_changed.emit(peer_ids().size())
	# ONE SENTENCE, AND IT SAYS WHICH IT WAS. A phone that joined a rig without
	# being touched must say so in those words: "this camera is in the rig" reads
	# as something the person just did, and the whole point of auto-rig is that
	# they did not.
	match how:
		BY_ANSWER:
			_say("a rig started nearby - this camera joined it by itself at %dp%d"
				% [height, fps])
		BY_ITSELF:
			# THE FIRST DATAGRAM, and the sentence says exactly that: nobody else
			# had started anything, so this phone did. It is said ONCE PER RIG —
			# the guard is roster membership, the same guard the answer road has
			# always used — so a tick running sixty times a second says it once.
			_say("nobody else has started a rig - this camera started one by "
				+ "itself at %dp%d" % [height, fps])
		_:
			_say("this camera is in the rig at %dp%d" % [height, fps])
	return true


## TELL THE ROOM WHAT OUR CLOCK KNOWS. A verdict, not a measurement — see
## [KIND_SYNC]. Speaks nothing: a status report is not news.
func report_sync() -> void:
	var r := sync_report()
	wants_send.emit(KIND_SYNC, make_sync(bool(r["ready"]), float(r["worst_ms"]),
		int(r["peers"])), TTL)
	_note("told the room my clock is %s" % ("ready" if r["ready"] else String(r["why"])))


## ARM THE RIG. Any phone may; the (gen, src) order settles two thumbs.
##
## REFUSES OUT LOUD when the clock is not good enough, and that refusal is the
## entire reason this file exists — see the header. `url` is the opaque upload
## endpoint, carried to every phone in the arm; "" runs the LAN-pull fallback.
func arm(url: String = "", params: Dictionary = {}) -> bool:
	if _state == S_ARMED or _state == S_RECORDING:
		return _refuse("this rig is already rolling")
	var r := sync_report()
	if not bool(r["ready"]):
		# THE GATE. A bad take costs more than no take; see the header.
		return _refuse("cannot record yet - %s" % String(r["why"]))
	var p := params if not params.is_empty() else make_params()
	var start_ns := _now() + LEAD_MS * 1_000_000
	var sid := _mint_sid(start_ns)
	# WE ARE THE REFERENCE. The instant we minted is already on the shared clock,
	# because the shared clock is ours.
	_adopt(sid, _gen + 1, fabric_id, p, start_ns, url, start_ns)
	wants_send.emit(KIND_ARM, make_arm(sid, _gen, p, start_ns, url), TTL)
	return true


## END THE TAKE, at a shared instant a little out so every phone closes its file
## on the same frame. Any phone, at any time after the arm.
func stop() -> bool:
	if _state != S_RECORDING and _state != S_ARMED:
		return _refuse("there is no take to stop")
	var t := _now() + LEAD_MS * 1_000_000 / 4
	_arm_stop(t)
	wants_send.emit(KIND_STOP, make_stop(_sid, t), TTL)
	return true


## THE CAMERA CAME BACK WITH A FILE. Called by the seam once the encoder has
## flushed; `t_first_local_ns` is the first frame's timestamp on OUR clock and
## is converted here, where the offset lives.
##
## `to` is whose clock the rig shares — the initiator's — so a clip recorded on
## a phone that did not press ARM still reports its first frame in the same
## frame of reference as the one that did.
## THE RECEIPT ITSELF, WITHOUT SENDING IT. Pure but for reading this session's
## own state, and it exists because the SEAM needs the same four numbers to write
## the sidecar with.
##
## ── THE FIELD FAULT THIS FIXES ───────────────────────────────────────────────
##
## `cam_deck._write_sidecar` used to read them out of `reports()[fabric_id]` —
## which [report_done] fills in AFTER the sidecar has been written, and which
## `_adopt` had cleared at the arm. So the lookup missed every single time, and
## every sidecar the field build ever wrote took the three defaults beside it:
## the RAW LOCAL timestamp, `clock_offset_ms: 0.0` and `drift_ppm: 0.0`. Two
## phones both truthfully reported "my clock agrees with the rig exactly" while
## their timestamps were five days apart.
##
## A number computed in one place and read from another after the fact is a
## number with an ordering law. This has none: ask, and it is computed.
func receipt(bytes: int, duration_ms: int, t_first_local_ns: int,
		host: String = "") -> Dictionary:
	var to := _gen_src if _gen_src != "" else fabric_id
	var off := _offset_ms(to)
	var ppm := _drift_ppm(to)
	# THE ANCHOR when there is one, which is every take that was ever armed. The
	# offset road stays as the fallback for a report with no arm behind it,
	# because zero is a worse answer than an approximate conversion.
	var shared := 0
	if _start_shared_ns != 0:
		shared = shared_first_ns(t_first_local_ns, _start_ns, _start_shared_ns)
	else:
		shared = shared_ns(t_first_local_ns, off)
	var body: Dictionary = make_done(_sid, bytes, duration_ms, shared, off, ppm,
		host)
	return body[KIND_DONE]


func report_done(bytes: int, duration_ms: int, t_first_local_ns: int,
		host: String = "") -> bool:
	if _sid == "":
		return _refuse("there is no take to report")
	var d := receipt(bytes, duration_ms, t_first_local_ns, host)
	_done[fabric_id] = d
	wants_send.emit(KIND_DONE, {KIND_DONE: d}, TTL)
	_go(S_DONE)
	wants_upload.emit(_sid, _upload_url)
	_say("wrote %s of %s and it is ready to send"
		% [clock_text(duration_ms), size_text(bytes)])
	return true


# ── one event off the fabric ─────────────────────────────────────────────────

## Same shape `TrackPool.on_event`, `LiveStream.on_event` and
## `SessionReel.on_event` have, so the seam matches on kind and hands it over.
func on_event(src: String, kind: String, body: Dictionary) -> String:
	if src == fabric_id:
		return ""
	# AUTO RIG. Any rig traffic at all is enough: a join to answer, but equally
	# an arm from a rig that formed while this phone's screen was off. It fires
	# ONCE — the guard is roster membership, which `join` sets — so a room of
	# six phones auto-joining does not become thirty-six advertisements.
	if auto_join and not _roster.has(fabric_id) and _RIG_KINDS.has(kind):
		_join(DEF_WIDTH, DEF_HEIGHT, DEF_FPS, DEF_LENS, DEF_ZOOM, BY_ANSWER)
	match kind:
		KIND_JOIN:
			return _on_join(src, join_of(body))
		KIND_SYNC:
			return _on_sync(src, sync_of(body))
		KIND_ARM:
			return _on_arm(src, arm_of(body))
		KIND_START:
			return _on_start(src, start_of(body))
		KIND_STOP:
			return _on_stop(src, stop_of(body))
		KIND_DONE:
			return _on_done(src, done_of(body))
		KIND_PLAN:
			return _on_plan(src, plan_of(body))
		KIND_PLACE:
			return _on_place(src, place_of(body))
	return ""


func _on_join(src: String, j: Dictionary) -> String:
	if j.is_empty():
		return ""
	var fresh := not _roster.has(src)
	_roster[src] = {"w": int(j["w"]), "h": int(j["h"]), "fps": int(j["fps"]),
		"lens": String(j["lens"]), "zoom": float(j["zoom"]), "at_ns": _now()}
	roster_changed.emit(peer_ids().size())
	if not fresh:
		return ""
	# A JOIN IS ANSWERED WITH A JOIN, once. That is how a phone walking in late
	# learns the rig without anybody running a roster protocol: the room tells it
	# who is here by each member re-advertising itself.
	if _roster.has(fabric_id):
		var me: Dictionary = _roster[fabric_id]
		wants_send.emit(KIND_JOIN, make_join(int(me["w"]), int(me["h"]),
			int(me["fps"]), String(me["lens"]), float(me["zoom"])), TTL)
	_note("%s brought a %dp camera" % [_short(src), int(j["h"])])
	return "%s joined" % src


func _on_sync(src: String, s: Dictionary) -> String:
	if s.is_empty():
		return ""
	# A VERDICT FROM SOMEBODY ELSE'S CLOCK IS NEWS, NOT LAW. This rig's own gate
	# runs on this rig's own oracle; a peer saying it is ready never unlocks our
	# ARM, because a peer cannot see the road from US to a third phone.
	return _note_line("%s says its clock is %s"
		% [_short(src), "ready" if bool(s["ready"]) else "not ready"])


func _on_arm(src: String, a: Dictionary) -> String:
	if a.is_empty():
		return ""
	var gen := int(a["gen"])
	if not _outranks(gen, src):
		_losses += 1
		return _note_line("%s's take %d does not beat the %d I hold"
			% [_short(src), gen, _gen])
	var start_ns := local_ns(int(a["t_start"]), _offset_ms(src))
	var why := _sane(start_ns, src)
	if why != "":
		return _note_line(why)
	var p: Variant = a["p"]
	_adopt(String(a["sid"]), gen, src, (p as Dictionary) if p is Dictionary else make_params(),
		start_ns, String(a["up"]), int(a["t_start"]))
	return "armed by %s" % src


## THE ARM RESTATED. Same (sid, gen), so it repairs a phone that lost the
## original datagram and is silently dropped by every phone that did not.
func _on_start(src: String, s: Dictionary) -> String:
	if s.is_empty():
		return ""
	var gen := int(s["gen"])
	if _sid == String(s["sid"]) or not _outranks(gen, src):
		return ""
	# A start with no arm behind it carries no params, so the rig's defaults are
	# the honest fallback: better a clip at the contract's shape than none.
	var start_ns := local_ns(int(s["t_start"]), _offset_ms(src))
	if _sane(start_ns, src) != "":
		return ""
	_adopt(String(s["sid"]), gen, src, make_params(), start_ns, "", int(s["t_start"]))
	return "repaired by %s" % src


func _on_stop(src: String, s: Dictionary) -> String:
	if s.is_empty() or String(s["sid"]) != _sid or _sid == "":
		return ""
	if _state != S_RECORDING and _state != S_ARMED:
		return ""
	var t := local_ns(int(s["t_stop"]), _offset_ms(src))
	_arm_stop(t)
	return "stop from %s" % src


## ── SOMEBODY PICKED A RING ──────────────────────────────────────────────────
##
## THE SAME ORDER THE ARM USES. Two hosts choosing a template in the same second
## is the same race two thumbs on ARM is, and it is settled the same way, by
## (gen, src) — so every phone in the room ends up standing in the SAME ring
## rather than each in the last one it happened to hear about.
##
## A ring this build does not understand is dropped whole and said so in the log.
## Half a ring would put people on marks the host never meant.
func _on_plan(src: String, p: Dictionary) -> String:
	if p.is_empty():
		return ""
	var gen := int(p["gen"])
	if not beats(gen, src, _plan_gen, _plan_src):
		_losses += 1
		return "a ring from %s lost to the one already standing" % src.substr(0, 8)
	_plan_gen = gen
	_plan_src = src
	# An EMPTY block is a ring being taken down, which is a decision like any
	# other and travels the same road. `block_of` refuses junk to the same {}.
	var block: Dictionary = RigPlanScript.block_of(p["r"])
	var raw_had: bool = (p["r"] is Dictionary) and not (p["r"] as Dictionary).is_empty()
	if raw_had and block.is_empty():
		_plan = {}
		_places.clear()
		return "a ring this build does not understand - ignoring it whole"
	_plan = block
	_places.clear()
	if _plan.is_empty():
		_say("the ring is off - stand where you like")
		return "the ring was taken down"
	_say("stand in a ring of %d, %.1f metres out" % [
		RigPlanScript.size_of(String(_plan["template"])),
		float(_plan.get("radius_m", 0.0))])
	return "a ring of %d arrived" % RigPlanScript.size_of(String(_plan["template"]))


## A PEER IS ON ITS MARK, OR HAS LEFT IT. Working detail: the host's own line
## says how many cameras are standing, and one sentence per phone arriving on a
## mark would be four sentences for one operation.
func _on_place(src: String, p: Dictionary) -> String:
	if p.is_empty() or _plan.is_empty():
		return ""
	_places[src] = bool(p["ok"])
	return "cam %d is %s" % [int(p["cam"]),
		"in place" if bool(p["ok"]) else "off its mark"]


func _on_done(src: String, d: Dictionary) -> String:
	if d.is_empty() or String(d["sid"]) != _sid:
		return ""
	_done[src] = d
	return "%s wrote %d B" % [src, int(d["bytes"])]


func _outranks(gen: int, src: String) -> bool:
	if _sid == "" and _gen == 0:
		return true
	return beats(gen, src, _gen, _gen_src)


## A START INSTANT WE CAN BELIEVE, or the sentence saying why not. The same two
## walls `SessionReel._on_cmd` puts up, for the same reason: arithmetic'ing a
## broken offset into the schedule would either freeze the rig forever or open
## the shutter instantly on a take nobody else is in.
func _sane(start_ns: int, src: String) -> String:
	var now := _now()
	if start_ns > now + (LEAD_MS + FUTURE_SLACK_MS) * 1_000_000:
		return "%s says to roll %.1f s from now - that is not a clock we share" \
			% [_short(src), float(start_ns - now) / 1e9]
	if start_ns < now - FUTURE_SLACK_MS * 1_000_000:
		return "%s's arm is %.1f s stale - it rolled a take I was not in" \
			% [_short(src), float(now - start_ns) / 1e9]
	return ""


## A TAKE ID EVERY PHONE COMPUTES THE SAME WAY IS NOT NEEDED — the initiator
## mints it and it rides in the arm. It is derived from the instant and the
## minter so two rigs in one building never collide, and so a filename on disk
## says which take it belongs to without a lookup.
func _mint_sid(start_ns: int) -> String:
	return "%s-%d" % [_short(fabric_id), start_ns / 1_000_000]


## HOLD A TAKE UNTIL ITS INSTANT. Arming rather than rolling is the whole
## feature; [tick] is the only thing that opens a shutter.
## `start_shared_ns_value` is the instant AS THE RIG NAMED IT — the initiator's
## own `t_start`, kept verbatim. On the phone that armed, the two are the same
## number, because the shared clock IS the initiator's.
func _adopt(sid: String, gen: int, src: String, params: Dictionary,
		start_ns: int, url: String, start_shared_ns_value: int) -> void:
	_sid = sid
	_gen = gen
	_gen_src = src
	_params = params.duplicate(true)
	_start_ns = start_ns
	_start_shared_ns = start_shared_ns_value
	_upload_url = url
	_armed = true
	_stop_armed = false
	_stop_ns = 0
	_done.clear()
	# THE SLOT IS FROZEN INTO THE TAKE HERE, and this is the only place it is.
	# A phone that joins after the arm changes the live order, and every sidecar
	# of a take must name the same camera for the same clip or the whole point
	# of numbering them is lost. See [cam_index].
	_take_cam = cam_index()
	# AND THE CLOCK TABLE WITH IT, BY THE SAME LAW AND IN THE SAME BREATH. See
	# [_freeze_sync]: what the rig's clock looked like at the arm is a fact with
	# one value, and re-reading it at the flush would give every sidecar of one
	# take a different answer.
	_take_sync = _freeze_sync()
	# AN ORDINARY ARM IS A RIG TAKE, always. A stage pass that leaked its role
	# into the shoot after it would mark a whole rig clip structure-only, and a
	# solver would quietly drop the take it was actually given.
	_role = ROLE_RIG
	_go(S_ARMED)
	_say("the rig rolls in %.1f seconds" % (float(start_ns - _now()) / 1e9))


func _arm_stop(t_ns: int) -> void:
	# THE EARLIEST STOP WINS. Two thumbs on STOP is not a race that needs an
	# order: both people want the take to end, and the first instant named is
	# the one that ends it on every phone identically.
	if _stop_armed and _stop_ns <= t_ns:
		return
	_stop_armed = true
	_stop_ns = t_ns


## THE SHUTTER, CHECKED BY HAND. Called every frame by the seam and directly by
## the suite, exactly as `SessionReel.tick` is: it takes the time rather than
## asking for it, so a test runs a whole shoot in a microsecond. Returns how
## many transitions fired.
func tick(now_ns: int) -> int:
	var fired := 0
	# THE RIG THAT FORMS ITSELF, FIRST, because everything under it is about a
	# rig that already exists. It can only ever produce a JOIN — see [_auto_tick].
	if _auto_tick(now_ns):
		fired += 1
	if _armed and _state == S_ARMED and now_ns >= _start_ns:
		_armed = false
		_takes += 1
		_go(S_RECORDING)
		wants_record.emit(_sid, _params)
		_say("recording together at %d by %d, %d frames a second"
			% [int(_params.get("w", DEF_WIDTH)), int(_params.get("h", DEF_HEIGHT)),
				int(_params.get("fps", DEF_FPS))])
		fired += 1
	if _stop_armed and _state == S_RECORDING and now_ns >= _stop_ns:
		_stop_armed = false
		wants_stop_record.emit(_sid)
		# NOT `done` YET. The state moves when the encoder hands back a file —
		# a take that claimed to be finished before the MP4 was flushed would be
		# an upload of a truncated clip.
		_say("the take ends together after %s"
			% clock_text((_stop_ns - _start_ns) / 1_000_000))
		fired += 1
	# An armed phone restates the instant once, halfway to it, so a peer that
	# lost the arm datagram still opens its shutter with everybody else.
	return fired


## ── SOMEBODY HAS TO SPEAK FIRST (chirp24) ───────────────────────────────────
##
## THE FAULT. Auto rig only ANSWERED. Two phones in a field with the switch on
## both sat there politely waiting for each other, and the owner had to press
## `[ join rig ]` anyway: "auto rig: no, it requires join".
##
## THE RULE, AND IT IS NOT A RACE. The phones sort their fabric ids — the same
## total order `(gen, src)` already settles two thumbs with, reused rather than
## reinvented — and each waits its own RANK's turn: SETTLE for the lowest, one
## STEP more for each place after it. In the ordinary case the lowest phone's
## join is on the air long before anybody else's turn arrives, and the roster
## guard (`_roster.has(fabric_id)`, the same guard the answer road uses) stops
## every other phone dead. Exactly one datagram, from a phone everybody could
## have named in advance.
##
## AND THE ROOM HEALS. If the lowest id is silent — switch off, no camera, dead
## battery — the next one's turn comes a step later and it starts the rig
## instead. A rule that could only ever be obeyed by one particular handset would
## be a rule that turns one flat battery into a shoot that does not happen.
##
## WHAT IT MAY DO, EXHAUSTIVELY: advertise this camera. No lens opens, nothing
## records, no arm is minted and no clock is asked for. ARM IS A HUMAN ACT and
## nothing in this function is one step towards making it otherwise.
##
## PURE, like everything else in this file: the clock and the room are both
## arguments — one injected Callable each — so a bench runs a whole formation in
## a microsecond and the suite can prove there is exactly one initiator.
func _auto_tick(now_ns: int) -> bool:
	# ALREADY IN A RIG IS THE WHOLE GUARD, and it is the one the answer road has
	# always used. A thumb that got there first sets it too, which is why a
	# manual join silently retires the timer instead of racing it.
	if not auto_join or fabric_id == "" or _roster.has(fabric_id):
		_auto_since_ns = 0
		return false
	# A rig that exists is answered, never restarted: `on_event` has that road,
	# and a second initiator over a live take would be a second generation.
	if _state != S_IDLE or not _roster.is_empty():
		_auto_since_ns = 0
		return false
	var room: Array = _room()
	if room.is_empty():
		# NOBODY FILMS ALONE. One phone is not a rig, and a phone that advertised
		# to an empty room would be talking to itself once a settle, forever.
		_auto_since_ns = 0
		return false
	if _auto_since_ns == 0:
		_auto_since_ns = now_ns
		return false
	# THE RANK IS READ FRESH EVERY TICK while the settle is measured from the
	# first sighting: a phone that arrives during the settle changes who is
	# lowest, and the order has to be the order of the room as it stands.
	var rank: int = room.find(fabric_id)
	if rank < 0:
		return false
	if now_ns < _auto_since_ns + AUTO_SETTLE_NS + rank * AUTO_STEP_NS:
		return false
	_auto_since_ns = 0
	return _join(DEF_WIDTH, DEF_HEIGHT, DEF_FPS, DEF_LENS, DEF_ZOOM, BY_ITSELF)


## EVERY CAMERA-CAPABLE ID IN THE ROOM INCLUDING OURS, sorted — the total order
## the rank is read out of. Sorted here rather than trusted from the seam: the
## presence registry is a Dictionary and its key order is not a promise.
func _room() -> Array:
	if not peers_present.is_valid():
		return []
	var out: Array = []
	for id: Variant in peers_present.call():
		var s := String(id)
		if s != "" and s != fabric_id and not out.has(s):
			out.append(s)
	if out.is_empty():
		return []
	out.append(fabric_id)
	out.sort()
	return out


## A PHONE WALKED OFF THE MESH. Called by the seam on `peer_lost`, the same
## place `chirp_sync.forget_peer` is called from and for the same reason: an id
## that is never coming back is a row that can never be updated or compared.
##
## AND WHEN THE LAST ONE GOES, THE RIG IS GONE. Our own row goes with it and the
## FSM returns to idle, which is what makes auto rig PER-RIG rather than
## per-launch: the same two phones meeting again tomorrow form a rig again. A
## take that is actually rolling is left alone — a peer walking out of range
## mid-shoot does not stop this phone's camera, and never has.
func forget_peer(id: String) -> void:
	if id == "" or id == fabric_id or not _roster.has(id):
		return
	_roster.erase(id)
	_done.erase(id)
	if not peer_ids().is_empty():
		roster_changed.emit(peer_ids().size())
		return
	if _state == S_ARMED or _state == S_RECORDING:
		roster_changed.emit(0)
		return
	_roster.erase(fabric_id)
	_auto_since_ns = 0
	# A NOTE, NOT A SENTENCE. A peer flapping in and out of range must not become
	# a loudspeaker: the rig dissolving is a fact for the panel and the log, and
	# the only thing a person hears about it is the next rig saying hello.
	_note("the last camera left - the rig is gone")
	if _state != S_IDLE:
		_go(S_IDLE)
	roster_changed.emit(0)


## RESTATE THE ARM. Called by the seam beside [tick]; separate so a test can
## prove the repair without a timer.
func repair() -> bool:
	if _state != S_ARMED or _sid == "":
		return false
	# THE INSTANT AS THE RIG NAMED IT, restated VERBATIM. The first version
	# converted our local copy back through the offset — the same number in
	# arithmetic, and a different one in practice: it asks the chirp a question it
	# may no longer be able to answer, and a peer repaired with a zero for an
	# offset would roll a whole clock-gap early. A repair repeats the arm, it does
	# not re-derive it.
	wants_send.emit(KIND_START, make_start(_sid, _gen, _start_shared_ns), TTL)
	return true


# ── what a panel and a test can ask ──────────────────────────────────────────

func state_name() -> String:
	return _state


func take_id() -> String:
	return _sid


## HOW MUCH OF THE TAKE IS LEFT, in milliseconds, or -1 when nothing is running
## or nothing has been scheduled to stop it.
##
## PHASE 19b — THE MINUTE HAS TO BE LEGIBLE. A room take seizes the front lens
## for sixty seconds and the glass goes dark for all of them (`main.gd`,
## `_on_room_take_asked`). A dark screen for a known, finite, countable time is
## a different fact from a dark screen, and the difference is this number: it
## is what `picture_surface.words_for` turns into `recording - 0:42`. Nothing
## else in this file needed it, which is why it did not exist until a person
## sat through the minute wondering whether the app had died.
func left_ms(now_ns: int = -1) -> int:
	if _state != S_ARMED and _state != S_RECORDING:
		return -1
	if not _stop_armed:
		# A TAKE WITH NO SCHEDULED END IS NOT A TAKE WITH ZERO LEFT. Zero would
		# read as "about to finish" on the glass, which is a promise nobody made.
		return -1
	var now := now_ns if now_ns >= 0 else _now()
	return maxi(0, int((_stop_ns - now) / 1000000))


func generation() -> int:
	return _gen


func generation_src() -> String:
	return _gen_src


func params() -> Dictionary:
	return _params.duplicate(true)


func upload_url() -> String:
	return _upload_url


func start_ns() -> int:
	return _start_ns


## THE ARM INSTANT ON THE RIG'S SHARED CLOCK — the anchor every sidecar in the
## take carries, so a downstream tool can subtract it and read each phone's
## shutter lag directly.
func start_shared_ns() -> int:
	return _start_shared_ns


func roster() -> Dictionary:
	return _roster.duplicate(true)


func reports() -> Dictionary:
	return _done.duplicate(true)


## Everything the workshop panel's HEXCAM section needs, in one call.
func state() -> Dictionary:
	var r := sync_report()
	return {"state": _state, "sid": _sid, "gen": _gen, "gen_src": _gen_src,
		"peers": int(r["peers"]), "ready": bool(r["ready"]),
		"worst_ms": float(r["worst_ms"]), "bad": r["bad"], "why": String(r["why"]),
		"recording": _state == S_RECORDING, "armed": _state == S_ARMED,
		"takes": _takes, "reports": _done.size(), "lost_races": _losses,
		"line": _last_line, "note": _last_note}


## THE ONE TRANSITION, AND THE ONE PLACE THE CAMERA CHANGES HANDS.
##
## PHASE 19 — THIS FILE NEVER TOLD ANYBODY IT HAD THE CAMERA. A rig arming is
## the highest claim in the building and it was the only one nothing recorded:
## main.gd asked `state_name() == "armed"` by hand in two decks, `lens_sense`
## asked a third time through a duck-typed `state()` dictionary, and every one
## of those readers had to remember to ask. It takes a lens through the broker
## now, which is also where SEIZES says a take outranks everything — so a screen
## that opens during a shoot is refused by the arbiter rather than by whichever
## guard somebody remembered to write.
func _go(to: String) -> void:
	if to == _state:
		return
	var from := _state
	_state = to
	_tell_broker()
	state_changed.emit(from, to)


## ARMED OR ROLLING IS A CAMERA; ANYTHING ELSE IS NOT. Two seconds of lead is
## part of a take — the shutter is already scheduled — so the claim is made on
## the arm and not on the first frame.
func _tell_broker() -> void:
	if broker == null:
		return
	var want := _state == S_ARMED or _state == S_RECORDING
	if not want:
		broker.call("release_all", BrokerScript.HOLDER_RIG)
		return
	# WHICHEVER LENS THIS TAKE IS SHOT ON. The broker excludes the other one
	# anyway — one camera stack, one shoot — but naming the right one means the
	# panel says something true about which way the phone is pointing.
	var which := BrokerScript.BACK_LENS
	if String(_params.get("lens", DEF_LENS)) == LENS_FRONT:
		which = BrokerScript.FRONT_LENS
	broker.call("take", which, BrokerScript.HOLDER_RIG, "",
		BrokerScript.CLAIM_CONTINUOUS, "take %s" % _short(_sid))


func _short(id: String) -> String:
	return id.substr(0, 8) if id.length() > 8 else id


func _say(line: String) -> String:
	_last_line = line
	said.emit(line)
	return line


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


func _note_line(line: String) -> String:
	_note(line)
	return ""


## A refusal a PERSON should hear: the button they pressed did nothing, and the
## reason it did nothing is the most important sentence in this file.
func _refuse(line: String) -> bool:
	_say(line)
	return false
