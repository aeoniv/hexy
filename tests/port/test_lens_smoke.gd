extends SceneTree
## THE LENS, pinned headless — an AR feature with no AR in the room, which is the
## only way most of these can be asserted at all.
##
## What is asserted, in order:
##   1. OFF MEANS NOTHING HAPPENS. Not "the flag is false" — that a full session
##      of injected backend traffic against a lens nobody started leaves every
##      accessor honest-empty, every counter at zero and every signal unfired,
##   2. THE CONTENTION LAW. A lens refuses to start while the face camera is on,
##      while a look is open, and while the rig is armed or recording — and a
##      RUNNING one stands itself down the moment any of them becomes true,
##   3. the tracking flow, driven through the mock backend the desktop uses,
##      including staleness and the honest nulls,
##   4. the anchor book: place, name, list, drop, the cap, and the forgetting,
##   5. ARROW's arithmetic — direction, bearing, and which rim of the glass,
##   6. LABEL's arithmetic — upright facing, fade, and the hard cut behind,
##   7. GHOST's arithmetic — standing on the found floor, facing, and filled,
##   8. ZONE's arithmetic — containment on a concave ring, area, middle,
##   9. the workshop's LENS lines, including the honest empty shapes,
##  10. THE HAS_METHOD LAW: no plugin call in the seam is guarded by has_method,
##      and all six actually land on the backend,
##  11. THE ASYNCHRONOUS AVAILABILITY LAW: a backend that has not finished
##      deciding is not a phone without a lens, and the answer that lands later
##      is believed — while a definitive no needs no signal at all,
##  12. THE RULING — camera and screen together, always. The view is up whenever
##      the room is being tracked, it is gone the moment the session stops, a
##      view a person closes STOPS the session, and frames only flow through a
##      lens somebody actually started.
## Prints === ALL PASS === or fails.

const LensSense = preload("res://scripts/logic/lens/lens_sense.gd")
const MockLens = preload("res://scripts/logic/lens/mock_lens.gd")
const Arrow = preload("res://scripts/logic/lens/primitives/arrow.gd")
const Label3 = preload("res://scripts/logic/lens/primitives/label.gd")
## (port batch 4) NOT CARRIED: 7 the ghost and 8 the zone (primitives FIND does not use,
## not copied), 9 the workshop's LENS lines and the two workshop rows in 11 (no workshop
## panel in the port), 12 the view law (overlay_stack.gd is not in the port), and in 13
## the docs/SURFACE.md read (no such doc in the port). 13's main.gd reads are made on
## teach_find.gd, where the port's _tick_find_lens is. Paths only otherwise.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
## (port batch 4) 276 -> 190: the sections not carried (header) held the other 86.
const MIN_CHECKS := 190
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_off_means_off()
	_contention()
	_tracking()
	_anchors()
	_arrow()
	_label()
	_has_method_law()
	_late_support()
	_finds_tenant()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


## A lens with a mock backend bound and nothing started.
func _lens() -> Node:
	var l := LensSense.new()
	var m := MockLens.new()
	# Parented rather than dangling, so freeing the lens frees its backend and
	# the suite exits with nothing leaked.
	l.add_child(m)
	l.attach_backend(m)
	return l


# ── 1. off means nothing happens ─────────────────────────────────────────────
## THE LOAD-BEARING SECTION. Everything else in this file is about a lens that is
## working; this is about the one that is not supposed to be.
func _off_means_off() -> void:
	var l := _lens()
	_check(l.state() == LensSense.S_OFF, "the lens is OFF on a fresh sense")
	_check(l.why() == "", "nothing has been refused yet, and it says so")
	_check(not l.running(), "...and running() agrees")
	_check(l.backend_name() == "mock", "and it never claims to be a camera")

	var heard := []
	l.pose_changed.connect(func(_x): heard.append("pose"))
	l.floor_changed.connect(func(_y): heard.append("floor"))
	l.state_changed.connect(func(_f, _t): heard.append("state"))
	for i in 200:
		l.offer_mock_pose(LensSense.mock_pose(Vector3(float(i), 0.0, 0.0)))
		l.offer_mock_floor(-1.4)
		l.offer_mock_tracking(true)
	_check(heard.is_empty(), "200 frames at an OFF lens fire NOTHING")
	_check(l.pose() == null, "...and no pose is held")
	_check(l.floor_plane().is_empty(), "...nor a floor")
	_check(l.poses_seen() == 0 and l.losses() == 0,
		"...and every counter is still zero")
	_check(l.place("bottle", Vector3.ZERO) == "",
		"...and nothing can be pinned to a room that is not being tracked")

	# THE HONEST SHAPES, law 3. An identity transform is a real and different
	# claim from "nobody measured", and so is a floor at y=0.
	_check(l.pose() == null, "an unmeasured pose is NULL, never an identity")
	_check(l.floor_y() == null, "an unfound floor is NULL, never 0.0")
	_check(l.anchors().is_empty(), "and the book is empty, not stale")
	l.free()


# ── 2. the contention law ────────────────────────────────────────────────────
## THE ONE THAT COSTS A SHOOT IF IT IS WRONG. ARCore fights CameraX; a lens that
## is open when the rig arms is a take that does not happen.
func _contention() -> void:
	var l := _lens()
	# ONE ARBITER, AND REAL LANES STANDING IN FRONT OF IT. This section used to
	# hand the seam three duck-typed stand-ins, because the seam asked three
	# subsystems three questions of its own. It asks the broker one question
	# now, so the fixture is the broker — and the face lane is a REAL BodySense
	# rather than a fake, because the bug this section exists to fence was a
	# wrong question about exactly that object.
	var Broker = load("res://scripts/logic/mesh/broker.gd")
	var BodySense = load("res://scripts/logic/body/body_sense.gd")
	var arb = Broker.new()
	var body = BodySense.new()
	body.broker = arb
	l.watch(arb)
	_check(l.contention() == "", "with the camera free, nothing is in the way")
	_check(l.start(), "...so the lens opens")
	l.stop()

	var refusals := []
	l.refused.connect(func(w): refusals.append(w))

	# ── THE REGRESSION FENCE, and the bug it fences is the one that made the
	# lens unusable on every phone out of the box. `contention()` used to ask
	# `consented()`, which DEFAULTS TO TRUE — the person's standing yes, not a
	# camera. The face lane runs a duty cycle: 1.5 s of window in every 30 s. So
	# a consented, idle body was read as "ixbody has the lens" for 28.5 seconds
	# out of every 30, the lens was refused at every start, and a session that
	# did open was torn down on the next guard tick. A CONSENTED BODY WITH NO
	# WINDOW OPEN IS A FREE CAMERA, and this is the check that says so.
	body.set_consent(true)
	_check(body.consented() and not body.window_open(),
		"the face lane is allowed and idle, which is the ordinary phone")
	_check(l.contention() == "",
		"a CONSENTED but idle body is not contention — consent is not a camera")
	_check(l.start(), "...so the lens opens over a body that is merely allowed")
	_check(not l.guard(),
		"...and the guard does not tear it down on the next tick either")
	l.stop()

	# AND THE OTHER DIRECTION, WHICH THE OLD SHAPE COULD NOT DO AT ALL: the lens
	# TAKES the camera now, so the face window loses it while a session is up.
	_check(l.start(), "the lens opens")
	_check(body.held(),
		"AND THE FACE WINDOW KNOWS IT — the lens took the lens, and said so")
	body.tick(0)
	_check(not body.window_open(),
		"...so no duty window opens into an ARCore session")
	l.stop()
	_check(not body.held(), "and the camera comes back when the session closes")

	# AN AMBIENT WINDOW IS PREEMPTED, NOT DEFERRED TO — and this is the one
	# place the policy genuinely CHANGED rather than moving. The old law said
	# the lens loses to ixbody, full stop. But the ambient window is 1.5 s of
	# camera in every 30 that NOBODY IS WATCHING; it is the only holder in the
	# building that nobody pressed anything for, and it is the one the broker
	# has ranked lowest since Phase 12 for exactly that reason. A person who
	# pressed for a lens outranks a window that exists to notice them walk in.
	body.tick(0)
	_check(body.window_open(), "the face window opens on its own cadence")
	_check(l.contention() == "",
		"an AMBIENT window nobody is watching does not refuse the lens")
	_check(l.start(), "...the lens opens over it")
	_check(body.held(), "...and the face window is told it lost the camera")
	l.stop()
	body.tick(1)
	_check(body.window_open(), "and the ambient window comes back afterwards")

	# A HELD WINDOW IS A DIFFERENT ANIMAL. A screen holding the eye open by name
	# (the body screen, the calibrate room) is a person standing in front of the
	# glass watching themselves — something they pressed for, ranked with a find
	# and a look, and equal rank is how this app spells "refused rather than
	# served". The lens does not close somebody's screen for them.
	_check(body.hold_open("body_deck", 1), "a screen holds the eye open")
	_check(l.contention() != "", "a HELD-open window IS contention")
	_check(not l.start(), "...and the lens refuses over a held eye")
	_check(l.state() == LensSense.S_OFF, "...and stays off, not 'starting'")
	_check(refusals.size() == 1 and String(refusals[0]).find("deck") != -1,
		"...saying WHICH lane took the camera: `%s`" % String(refusals[0]))
	body.release_open("body_deck", 1)
	_check(l.contention() == "", "...and the camera is free again once released")

	# A LOOK ON THE BACK LENS.
	arb.take(Broker.BACK_LENS, Broker.HOLDER_LOOK, "")
	_check(not l.start(), "the lens refuses to open under a look")
	arb.release(Broker.BACK_LENS, Broker.HOLDER_LOOK)

	# THE RIG, WHICH OUTRANKS EVERYTHING IN THE BUILDING. This used to be a
	# duck-typed `state()` dictionary read here and TWO hand-written
	# `state_name() == "armed"` guards in main.gd; it is one holder now.
	arb.take(Broker.BACK_LENS, Broker.HOLDER_RIG, "")
	_check(not l.start(), "the lens refuses to open while the rig has the camera")
	_check(l.contention().find("rig") != -1,
		"...and the sentence names the rig: `%s`" % l.contention())
	arb.release(Broker.BACK_LENS, Broker.HOLDER_RIG)

	# THE SECOND HALF, and the reason it is a law rather than a check: a running
	# session must let go, not merely decline to start.
	_check(l.start(), "with the camera free again the lens opens")
	l.offer_mock_pose(LensSense.mock_pose())
	_check(l.state() == LensSense.S_TRACKING, "...and tracks")
	arb.take(Broker.BACK_LENS, Broker.HOLDER_RIG, "")
	_check(l.guard(), "the guard stands the lens down when the rig arms")
	_check(l.state() == LensSense.S_OFF, "TEARDOWN BEFORE ARM: the lens is off")
	_check(l.pose() == null, "...and it forgot the room it was in")
	_check(l.why().find("rig") != -1, "...and says why, verbatim")

	# tick() runs the same guard, which is what main.gd leans on every frame.
	arb.release(Broker.BACK_LENS, Broker.HOLDER_RIG)
	l.start()
	l.offer_mock_pose(LensSense.mock_pose())
	arb.take(Broker.BACK_LENS, Broker.HOLDER_RIG, "")
	l.tick(Time.get_ticks_msec())
	_check(l.state() == LensSense.S_OFF, "and the per-frame tick guards too")
	body.free()
	arb.free()
	l.free()


# ── 3. the tracking flow ─────────────────────────────────────────────────────
func _tracking() -> void:
	var l := LensSense.new()
	var mock := MockLens.new()
	l.add_child(mock)
	l.attach_backend(mock)
	var states := []
	l.state_changed.connect(func(f, t): states.append([f, t]))

	_check(l.start(), "the mock backend opens")
	_check(l.state() == LensSense.S_STARTING,
		"a session that has not seen the room yet is STARTING, not tracking")
	_check(l.pose() == null, "...and STARTING answers null, not a guess")
	_check(mock.running(), "...and the backend was actually told to start")

	mock.step(100)
	_check(l.state() == LensSense.S_TRACKING, "the first pose makes it TRACKING")
	_check(l.pose() != null, "...and there is a pose to read")
	_check(l.poses_seen() == 1, "...counted once")
	_check(l.floor_plane().is_empty(),
		"the floor has NOT resolved yet — a real session takes seconds")

	mock.step(1500)
	_check(l.has_floor(), "the floor resolves a beat later, as one does")
	_check(float(l.floor_y()) == MockLens.FLOOR_Y,
		"...below the origin, because the origin is where a phone was held")
	var f := l.floor_plane()
	_check(f.has("centre") and f.has("extent"), "...with a centre and an extent")
	f["y"] = 999.0
	_check(float(l.floor_y()) == MockLens.FLOOR_Y,
		"the accessor hands back a copy, not the seam's own plane")

	# THE SEVEN FLOATS. The pose crosses the JNI boundary as position and
	# quaternion, in ARCore's own order, and becomes a matrix in one place.
	var spun := Transform3D(Basis(Vector3.UP, deg_to_rad(37.0)),
		Vector3(1.0, 2.0, 3.0))
	l.offer_mock_pose(spun)
	var back: Transform3D = l.pose()
	_check(back.origin.is_equal_approx(spun.origin),
		"seven floats out and a matrix back: the position survives")
	_check(back.basis.get_euler().is_equal_approx(spun.basis.get_euler()),
		"...and so does the rotation")
	_check(LensSense.xform_of(0, 0, 0, 0, 0, 0, 0).basis.is_equal_approx(Basis()),
		"a zero quaternion is an uninitialised struct, not a rotation, and is "
		+ "read as none rather than divided by")

	# A plane with no area is what a session reports before it has one.
	l.offer_mock_floor(2.0, Vector3.ZERO, Vector2.ZERO)
	_check(float(l.floor_y()) == MockLens.FLOOR_Y,
		"a plane with no area is refused, not stored")

	# STALENESS, law 4. Asked at a stated time, so the test does not sleep. The
	# margin is off the clock read AFTER the pose, which is a millisecond or two
	# later than the stamp inside the seam — hence the slack rather than a
	# boundary this test would lose to its own scheduler.
	mock.step(1)
	var at := Time.get_ticks_msec()
	_check(l.tracking(at), "a fresh pose is a pose")
	_check(l.tracking(at + LensSense.STALE_MS - 50),
		"...still, well inside the window")
	_check(l.pose(at + LensSense.STALE_MS) == null,
		"a pose older than STALE_MS is NOT returned")
	l.tick(at + LensSense.STALE_MS)
	_check(l.state() == LensSense.S_LOST,
		"...and the session falls to LOST on its own")
	_check(l.losses() == 1, "...counted, because a lens that loses the room "
		+ "every second is a covered camera and the panel should say so")
	_check(l.running(), "LOST is still a live session — it comes back by itself")

	mock.step(50)
	_check(l.state() == LensSense.S_TRACKING, "and it does come back")

	# The backend's own verdict is believed immediately: it knows before the
	# staleness clock does.
	l.offer_mock_tracking(false)
	_check(l.state() == LensSense.S_LOST, "the backend saying 'lost' IS lost")

	# A fault tears the whole thing down rather than limping.
	mock.fail("the camera was taken by another app")
	_check(l.state() == LensSense.S_OFF, "a fault closes the session")
	_check(l.why() != "", "...and the reason is kept, verbatim")
	_check(states.size() >= 5, "every one of those moves was announced")
	l.free()


# ── 4. the anchor book ───────────────────────────────────────────────────────
func _anchors() -> void:
	var l := _lens()
	l.start()
	l.offer_mock_pose(LensSense.mock_pose())
	var placed := []
	l.anchor_placed.connect(func(id, at): placed.append([id, at]))

	var a: String = l.place("bottle", Vector3(1.0, 0.0, 2.0))
	var b: String = l.place("bottle", Vector3(3.0, 0.0, 4.0))
	var c: String = l.place("keys", Vector3(0.0, 0.0, 1.0))
	_check(a != "" and b != "" and c != "", "three marks placed")
	_check(a != b, "...each with an id of its own")
	_check(placed.size() == 3, "...each announced")
	_check(l.anchor_count() == 3, "...and the book holds three")
	_check(Vector3(l.anchor(a).get("at")) == Vector3(1.0, 0.0, 2.0),
		"a mark remembers where it was put")
	_check(l.anchor("nope").is_empty(),
		"an id nothing was placed under holds NOTHING, not a zeroed mark")
	_check(l.named("bottle").size() == 2,
		"doors name their marks, and a name may hold two")
	_check(l.named("nothing").is_empty(), "...and a name nobody used holds none")

	var got: Dictionary = l.anchor(a)
	got["at"] = Vector3(99.0, 99.0, 99.0)
	_check(Vector3(l.anchor(a).get("at")) == Vector3(1.0, 0.0, 2.0),
		"reading a mark cannot move it")

	var dropped := []
	l.anchor_dropped.connect(func(id): dropped.append(id))
	_check(l.drop(b), "a mark can be dropped")
	_check(not l.drop(b), "...once, and the second answer is an honest no")
	_check(l.anchor_count() == 2 and dropped == [b], "...and the book shrank")

	# A TAP IS NOT A POINT until something in the room says where it landed. The
	# backend answers three floats or nothing, and the miss is the half worth
	# testing: a mark placed at the origin because a ray met the sky is a mark in
	# the middle of a room nobody pointed at.
	var mid: Variant = l.hit_test(MockLens.SCREEN.x * 0.5, MockLens.SCREEN.y * 0.75)
	_check(mid != null and mid is Vector3, "a tap on the floor answers a point")
	_check(is_equal_approx(Vector3(mid).y, MockLens.FLOOR_Y),
		"...and the point is ON the ground, not at the origin")
	_check(l.hit_test(MockLens.SCREEN.x * 0.5, 10.0) == null,
		"a tap at the sky answers NULL, never a guessed point")
	var tapped: String = l.place_at_tap("tapped", MockLens.SCREEN.x * 0.5,
		MockLens.SCREEN.y * 0.75)
	_check(tapped != "", "tap, hit and pin is one call, so no door has to know "
		+ "that pixels and metres are different things")
	_check(Vector3(l.anchor(tapped).get("at")) == Vector3(mid),
		"...and the mark stands exactly where the ray landed")
	_check(l.place_at_tap("missed", MockLens.SCREEN.x * 0.5, 10.0) == "",
		"a missed tap pins NOTHING")
	_check(l.why().find("met nothing") != -1, "...and says why, out loud")

	# THE CAP is a legibility bound: a room with forty labels in it has none.
	for i in LensSense.MAX_ANCHORS:
		l.place("many", Vector3(float(i), 0.0, 0.0))
	_check(l.anchor_count() == LensSense.MAX_ANCHORS,
		"the book stops at MAX_ANCHORS")
	_check(l.why().find("marks") != -1, "...and says so rather than dropping "
		+ "one silently")

	# STOPPING FORGETS. ARCore mints a new origin every session, so a mark kept
	# across one is a coordinate in a frame that no longer exists.
	l.stop()
	_check(l.anchor_count() == 0, "closing the session forgets every mark")
	_check(l.anchors().is_empty(), "...and the list is empty, not stale")
	l.free()


# ── 5. the arrow ─────────────────────────────────────────────────────────────
## Facing -Z at the origin: dead ahead is -Z, right is +X.
func _arrow() -> void:
	var eye := LensSense.mock_pose()
	_check(LensSense.forward_of(eye).is_equal_approx(Vector3(0, 0, -1)),
		"a phone at rest looks down -Z, once, in one place")
	_check(Arrow.direction(Vector3.ZERO, Vector3(0, 0, -5))
		.is_equal_approx(Vector3(0, 0, -1)), "the direction is a unit vector")
	_check(Arrow.direction(Vector3.ZERO, Vector3.ZERO) == Vector3.ZERO,
		"...and a thing on top of you has NO direction, not a NaN")
	_check(is_equal_approx(Arrow.ground_range(Vector3.ZERO,
		Vector3(3.0, 100.0, 4.0)), 5.0),
		"range is how far to WALK, not how far through the ceiling")

	_check(absf(LensSense.bearing_deg(eye, Vector3(0, 0, -5))) < 0.01,
		"a thing dead ahead bears zero")
	_check(LensSense.bearing_deg(eye, Vector3(5, 0, 0)) > 0.0,
		"a thing to the RIGHT bears positive")
	_check(LensSense.bearing_deg(eye, Vector3(-5, 0, 0)) < 0.0,
		"...and to the left, negative")
	_check(absf(absf(LensSense.bearing_deg(eye, Vector3(0, 0, 5))) - 180.0) < 0.01,
		"a thing behind bears half a turn")
	_check(is_equal_approx(LensSense.wrap_deg(370.0), 10.0), "angles wrap")
	_check(is_equal_approx(LensSense.wrap_deg(-190.0), 170.0), "...both ways")

	# THE OFF-SCREEN INDICATOR, which is the whole point of this primitive.
	_check(Arrow.edge_side(0.0) == Arrow.EDGE_NONE,
		"a thing on the glass gets a shaft, not a rim nudge")
	_check(Arrow.edge_side(Arrow.HALF_FOV_DEG - 1.0) == Arrow.EDGE_NONE,
		"...right up to the edge of the field of view")
	_check(Arrow.edge_side(60.0) == Arrow.EDGE_RIGHT,
		"a thing off to the right nudges the RIGHT rim")
	_check(Arrow.edge_side(-60.0) == Arrow.EDGE_LEFT, "...and left, left")
	_check(Arrow.edge_side(170.0) == Arrow.EDGE_BEHIND,
		"a thing at your back is BEHIND, not a chevron on one rim")
	_check(Arrow.edge_side(-170.0) == Arrow.EDGE_BEHIND,
		"...whichever side of straight-back it is on")
	_check(Arrow.edge_side(300.0) == Arrow.EDGE_LEFT,
		"an unwrapped bearing is wrapped before it is judged: 300 is -60")
	_check(Arrow.edge_side(190.0) == Arrow.EDGE_BEHIND,
		"...and 190 is -170, which is at your back and not on your left")
	_check(Arrow.EDGES.has(Arrow.EDGE_NONE),
		"'on the glass' is a reading and belongs in the list")

	var size := Vector2(1080.0, 2400.0)
	_check(Arrow.edge_point(0.0, size) == size * 0.5,
		"on the glass, the nudge is the middle — where the shaft already is")
	_check(Arrow.edge_point(60.0, size).x > size.x * 0.5,
		"a right-hand nudge is on the right of the glass")
	_check(Arrow.edge_point(60.0, size).x < size.x,
		"...a margin in, not half-clipped off it")
	_check(Arrow.edge_point(-60.0, size).x == Arrow.EDGE_MARGIN_PX,
		"...and a left one a margin in from the left")
	_check(Arrow.edge_point(170.0, size).y > size.y * 0.5,
		"behind you is DOWN the glass — the one rim that claims no side")

	_check(Arrow.spoken_turn(0.0) == "ahead", "a bearing becomes a word")
	_check(Arrow.spoken_turn(90.0) == "to your right", "...a coarse one")
	_check(Arrow.spoken_turn(179.0) == "behind you",
		"...because degrees are not something a person can act on with feet")


# ── 6. the label ─────────────────────────────────────────────────────────────
func _label() -> void:
	var eye := LensSense.mock_pose(Vector3(0, 0, 0))
	_check(is_equal_approx(Label3.fade(0.5), 1.0), "a label near you is whole")
	_check(is_equal_approx(Label3.fade(Label3.NEAR_M), 1.0),
		"...right out to NEAR_M")
	_check(is_equal_approx(Label3.fade(Label3.FAR_M), 0.0),
		"and gone by FAR_M — eight overlapping words at the horizon is none")
	_check(Label3.fade(Label3.FAR_M + 10.0) == 0.0, "...and stays gone")
	var mid := Label3.fade((Label3.NEAR_M + Label3.FAR_M) * 0.5)
	_check(mid > 0.0 and mid < 1.0, "...with a straight line between")

	_check(not Label3.is_behind(eye, Vector3(0, 0, -3)),
		"a thing in front of the lens is drawn")
	_check(Label3.is_behind(eye, Vector3(0, 0, 3)),
		"a thing behind it is CUT, not faded — a projection behind a camera "
		+ "lands on the wrong side of the glass looking plausible")
	_check(Label3.is_behind(eye, Vector3(3, 0, 0)),
		"...and exactly abeam counts as behind, because it cannot be seen")

	# UPRIGHT, YAW ONLY. A label that tips with the phone is one you read by
	# tilting your head.
	var tipped := Transform3D(Basis(Vector3.RIGHT, deg_to_rad(40.0)),
		Vector3(0, 0, 0))
	var b := Label3.upright_basis(tipped.origin, Vector3(0, 0, -2))
	_check(b.y.is_equal_approx(Vector3.UP),
		"a label stands vertical however the phone is held")
	_check(absf(b.get_euler().x) < 0.001 and absf(b.get_euler().z) < 0.001,
		"...no pitch, no roll")
	# +Z of the returned basis points at the eye — the way a Label3D's glyphs
	# face. A basis that turned the node's forward at the reader would show them
	# the back of the word.
	var faced := (b * Vector3(0, 0, 1)).normalized()
	_check(faced.is_equal_approx(Vector3(0, 0, 1)),
		"...and it faces the eye, not away from it")
	_check(Label3.upright_basis(Vector3(0, 5, 0), Vector3.ZERO)
		.is_equal_approx(Basis()),
		"a label directly underfoot has no yaw to speak of, and says so "
		+ "rather than returning a NaN")


# ── 10. the has_method law ───────────────────────────────────────────────────
## THE ONE THIS FILE EXISTS TO STOP COMING BACK. A JNISingleton answers FALSE to
## `has_method` for every @UsedByGodot method it owns, so `if
## backend.has_method("lens_stop")` is a session that is never torn down on a
## device — with `start()` faking success, `supported()` staying true on a phone
## that has no ARCore, and TEARDOWN-BEFORE-ARM quietly not happening. geo.gd paid
## for this once and pose_sense.gd:185 writes it down; the lens paid for it again
## on the Fold on 2026-09-03.
##
## Asserted twice, because neither half is enough alone: the SOURCE carries no
## guard, and all six calls actually land on a backend that counted them.
func _has_method_law() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/logic/lens/lens_sense.gd")
	_check(src != "", "the seam's source can be read, so the next check means "
		+ "something")
	for m: String in ["supported", "lens_start", "lens_stop", "lens_anchor",
			"lens_hit", "lens_drop"]:
		_check(src.find("has_method(\"%s\")" % m) == -1,
			"no has_method guard stands in front of %s()" % m)

	# ...and the calls land. A counting stand-in with the plugin's exact surface:
	# every method the seam may reach, and a tally of what actually arrived.
	var l := LensSense.new()
	var b := _CountingBackend.new()
	l.add_child(b)
	l.attach_backend(b)
	_check(b.calls.get("supported", 0) == 1,
		"binding a backend ASKS it whether this phone has a lens")
	_check(l.start(), "the stand-in opens")
	_check(b.calls.get("lens_start", 0) == 1, "...because lens_start was CALLED")
	l.offer_mock_pose(LensSense.mock_pose())
	var id: String = l.place("mark", Vector3(1.0, 0.0, 1.0))
	_check(id != "" and b.calls.get("lens_anchor", 0) == 1,
		"a mark placed here is a mark placed THERE")
	_check(l.hit_test(1.0, 2.0) != null and b.calls.get("lens_hit", 0) == 1,
		"a tap is put to the backend, which is the only thing that can answer it")
	_check(l.drop(id) and b.calls.get("lens_drop", 0) == 1,
		"...and dropping it tells the session too")
	l.stop()
	_check(b.calls.get("lens_stop", 0) == 1,
		"TEARDOWN BEFORE ARM: stop() actually stops the backend")

	# The other half of law 5: a backend that says no makes the whole seam say no.
	var l2 := LensSense.new()
	var no := _CountingBackend.new()
	no.can = false
	l2.add_child(no)
	l2.attach_backend(no)
	_check(not l2.supported(), "a backend that says 'not this phone' is BELIEVED")
	_check(not l2.start(), "...and the lens will not pretend to open")
	_check(no.calls.get("lens_start", 0) == 0, "...without troubling the session")
	l.free()
	l2.free()


# ── 11. the answer that arrives late ─────────────────────────────────────────
## THE FOLD BUG, PINNED. `ArCoreApk.checkAvailability` is ASYNCHRONOUS: its first
## reply on any process is UNKNOWN_CHECKING, which is not "no" — it is "not yet".
## The seam asked once at `attach_backend`, read the shrug as a verdict and
## latched it, so an ARCore-certified Fold with 1.56 installed carried a disabled
## lens toggle for the life of the process.
##
## Both halves are asserted, because either alone would pass the broken code:
## that a late YES actually lands and makes the lens startable, and that a
## definitive NO is not made to wait for a signal that is never coming.
func _late_support() -> void:
	var l := LensSense.new()
	var slow := _SlowBackend.new()
	l.add_child(slow)
	l.attach_backend(slow)
	# Listened to AFTER the bind, so what is counted below is the LATE answer and
	# not the opening shrug the bind already reported.
	var announced := []
	l.supported_changed.connect(func(can): announced.append(can))

	_check(not l.supported(),
		"a backend still checking is not yet a lens, and the seam says so")
	_check(not l.start(), "...so the toggle cannot open a session yet")
	_check(l.why() == LensSense.degrade_line(),
		"...and the refusal is the honest degrade line")

	# THE ANSWER ARRIVES. This is the whole fix: nothing else in the app has
	# happened, and the phone becomes a phone with a lens.
	slow.answer(true)
	_check(l.supported(), "the definitive YES lands and IS believed")
	_check(announced == [true], "...announced exactly once, so the panel repaints")
	_check(l.start(), "...and now the lens actually opens")
	l.stop()

	# A SECOND ANSWER SAYING THE SAME THING IS NOT NEWS. A row that flickered on
	# every re-poll would be a row nobody trusts.
	slow.answer(true)
	_check(announced == [true], "the same answer twice is announced once")
	l.free()

	# THE OTHER HALF OF LAW 5, and it must not have been softened into a maybe:
	# UNSUPPORTED_* and UNKNOWN_ERROR are verdicts, and a phone that answered no
	# definitively stays no without anything ever arriving later.
	var l2 := LensSense.new()
	var no := _CountingBackend.new()
	no.can = false
	l2.add_child(no)
	var said := []
	l2.supported_changed.connect(func(can): said.append(can))
	l2.attach_backend(no)
	_check(not l2.supported(), "a definitive NO is believed immediately")
	_check(said == [false], "...and announced, once, so the panel can say so")
	_check(not l2.start(), "...and no signal is waited for before refusing")
	_check(no.calls.get("lens_start", 0) == 0,
		"...without troubling a session that was never going to open")
	l2.free()


# ── the stand-ins ────────────────────────────────────────────────────────────
# Exactly the accessors the three real camera owners have, and nothing else.
# Duck-typed, which is how the seam asks: it imports none of them.

## The plugin's whole surface, and a tally of what actually reached it. Stands in
## for `IxLens` in the one test that is about the CALLS rather than the poses.
class _CountingBackend:
	extends Node
	signal lens_pose(px: float, py: float, pz: float,
		qx: float, qy: float, qz: float, qw: float)
	signal lens_plane(y: float, cx: float, cy: float, cz: float,
		ex: float, ez: float)
	signal lens_tracking(ok: bool)
	signal lens_error(why: String)
	signal lens_supported(can: bool)

	var calls := {}
	var can := true

	func _note(m: String) -> void:
		calls[m] = int(calls.get(m, 0)) + 1

	func supported() -> bool:
		_note("supported")
		# The plugin's shape: an opening return value AND a definitive signal.
		lens_supported.emit(can)
		return can

	func lens_start() -> bool:
		_note("lens_start")
		return true

	func lens_stop() -> void:
		_note("lens_stop")

	func lens_anchor(_id: String, _x: float, _y: float, _z: float) -> void:
		_note("lens_anchor")

	func lens_drop(_id: String) -> void:
		_note("lens_drop")

	func lens_hit(_sx: float, _sy: float) -> Array:
		_note("lens_hit")
		return [0.0, -1.0, -2.0]

	func lens_projection(_near: float, _far: float) -> Array:
		_note("lens_projection")
		return []


## A BACKEND THAT HAS NOT MADE UP ITS MIND — the device's real opening move.
## `supported()` answers false because there is no answer yet, not because there
## is no lens, and [answer] is ARCore finally committing.
class _SlowBackend:
	extends Node
	signal lens_pose(px: float, py: float, pz: float,
		qx: float, qy: float, qz: float, qw: float)
	signal lens_plane(y: float, cx: float, cy: float, cz: float,
		ex: float, ez: float)
	signal lens_tracking(ok: bool)
	signal lens_error(why: String)
	signal lens_supported(can: bool)

	func supported() -> bool:
		# Still checking. No signal — that is the point of this stand-in.
		return false

	func answer(can: bool) -> void:
		lens_supported.emit(can)

	func lens_start() -> bool:
		return true

	func lens_stop() -> void:
		pass

	func lens_anchor(_id: String, _x: float, _y: float, _z: float) -> void:
		pass

	func lens_drop(_id: String) -> void:
		pass

	func lens_hit(_sx: float, _sy: float) -> Array:
		return []

	func lens_projection(_near: float, _far: float) -> Array:
		return []



# ── 13. FIND's tenant, in the room ──────────────────────────────────────────
## PHASE 4 OF docs/ar-lens.md — the first door to borrow the lens for itself.
##
## THE HONEST PART IS THE PART THIS SECTION IS MOSTLY ABOUT. EfficientDet gives
## a box in fractions of the frame; the horizontal centre of that box is a REAL
## angle off the phone's heading, and it is the same number the haptic beat has
## been made from since Phase 14. What the detector does not give is a distance
## — no depth, no plane under the thing, no anchor. So the mark is drawn on a
## RAY: measured bearing, assumed range. That is enough for which way to turn,
## which is what the feature is for, and it is not enough to say "it is there",
## which is why nothing here mints an anchor or writes a place down.
func _finds_tenant() -> void:
	print("--- FIND in the room ---")
	var Tenant = load("res://scripts/logic/lens/find_tenant.gd")

	# ── THE ARITHMETIC, PURE ────────────────────────────────────────────────
	# A phone at the origin, facing -Z, which is where a Godot camera looks.
	var eye := Transform3D.IDENTITY
	var ahead: Vector3 = Tenant.at_bearing(eye, 0.0)
	_check(absf(ahead.z + Tenant.ASSUMED_M) < 0.001 and absf(ahead.x) < 0.001,
		"a bearing of zero puts the mark DEAD AHEAD at the assumed range")
	var right: Vector3 = Tenant.at_bearing(eye, 90.0)
	_check(absf(right.x - Tenant.ASSUMED_M) < 0.001 and absf(right.z) < 0.001,
		"POSITIVE IS TO THE RIGHT, the convention the whole feature reads in")
	var left: Vector3 = Tenant.at_bearing(eye, -90.0)
	_check(absf(left.x + Tenant.ASSUMED_M) < 0.001,
		"...and negative to the left")
	var behind: Vector3 = Tenant.at_bearing(eye, 180.0)
	_check(behind.z > 0.0, "and 180 is behind the phone, where an arrow is "
		+ "worth most")

	# THE RANGE IS ASSUMED AND THE ASSUMPTION IS VISIBLE. A caller may say a
	# different one; nothing in this file pretends the default is measured.
	var near: Vector3 = Tenant.at_bearing(eye, 0.0, 1.0)
	_check(absf(near.length() - 1.0) < 0.001,
		"the range is a parameter, not a fact hidden in the arithmetic")
	_check(absf(ahead.length() - Tenant.ASSUMED_M) < 0.001,
		"...and the default is %.1f m, a room" % Tenant.ASSUMED_M)

	# ON THE HORIZONTAL PLANE, whatever the phone is doing. A person pointing
	# the phone at the floor to look under a table must still get a mark out in
	# the room rather than one buried a metre into the carpet.
	var tilted := Transform3D(Basis(Vector3(1.0, 0.0, 0.0), deg_to_rad(-60.0)),
		Vector3.ZERO)
	var on_tilt: Vector3 = Tenant.at_bearing(tilted, 0.0)
	_check(absf(on_tilt.y) < 0.001,
		"A PHONE TILTED AT THE FLOOR STILL PUTS THE MARK IN THE ROOM")
	_check(absf(on_tilt.length() - Tenant.ASSUMED_M) < 0.001,
		"...at the same range, on the flat")

	# STRAIGHT DOWN HAS NO HEADING, and the fallback is a direction rather than
	# a normalised zero — which is a NaN, and then a mark at nowhere.
	var down := Transform3D(Basis(Vector3(1.0, 0.0, 0.0), deg_to_rad(-90.0)),
		Vector3.ZERO)
	var from_down: Vector3 = Tenant.at_bearing(down, 0.0)
	_check(not is_nan(from_down.x) and not is_nan(from_down.z),
		"a phone pointed straight down produces a point, not a NaN")

	# ── THE PRIMITIVES, LIVE ────────────────────────────────────────────────
	var t = Tenant.new()
	_check(not t.up(), "nothing is in the room before it is attached")
	_check(t.aim(eye, 0.0, "bottle") == "",
		"...and aiming at nothing is not an error - most phones have no lens")
	_check(t.line().find("no lens") != -1,
		"...and the panel says so: `%s`" % t.line())

	var world := Node3D.new()
	t.attach(world)
	_check(t.up(), "attached, there is an arrow and a label")
	_check(world.get_child_count() == 2, "...exactly two nodes, no more")
	t.attach(world)
	_check(world.get_child_count() == 2,
		"...and attaching twice to the same world changes nothing")

	# THE OFF-SCREEN CASE IS THE HALF THE FLAT ARROW DOES WORST, and it is the
	# reason to draw in the room at all: a thing you can see does not need an
	# arrow, a thing behind you does.
	_check(t.aim(eye, 0.0, "bottle") == Arrow.EDGE_NONE,
		"a thing in view needs no edge nudge")
	_check(t.aim(eye, 60.0, "bottle") == Arrow.EDGE_RIGHT,
		"a thing off the right of the glass says so")
	_check(t.aim(eye, -60.0, "bottle") == Arrow.EDGE_LEFT, "...and off the left")
	_check(t.aim(eye, 170.0, "bottle") == Arrow.EDGE_BEHIND,
		"AND A THING BEHIND YOU SAYS BEHIND, which is the whole point")
	_check(t.edge() == Arrow.EDGE_BEHIND, "...and remembers which, for the panel")
	_check(absf(t.bearing() - 170.0) < 0.001, "...and the angle it was given")
	_check(t.frames() == 4, "four aims, four frames counted")
	_check(t.line().find("bottle") != -1 and t.line().find("behind") != -1,
		"the panel line names the thing and the rim: `%s`" % t.line())

	# AND IT COMES DOWN AND FORGETS. An arrow left standing after a hunt ended
	# is a direction to a thing nobody is looking for any more.
	t.drop()
	_check(not t.up(), "dropped, there is nothing in the room")
	_check(t.line().find("no lens") != -1, "...and the panel says so again")
	t.drop()
	_check(not t.up(), "...and dropping twice is a no-op")
	world.free()
	t.free()

	# ── AND MAIN.GD ONLY RUNS IT WHEN ALL THREE ARE TRUE ────────────────────
	var main := FileAccess.get_file_as_string("res://scripts/integration/teach_find.gd")
	_check(main.find("func _tick_find_lens(") != -1,
		"main.gd drives the tenant off the tick that already has the bearing")
	_check(main.find("world.find_armed() and lens != null and lens.tracking()") != -1
			and main.find("overlays.stage_up()") != -1,
		"...only while a hunt is live AND the lens is tracking AND the stage is up")
	_check(main.find("find_tenant.drop()") != -1,
		"...and takes it down when any of the three stops being true")
	_check(main.find("_tick_find_lens(angle)") != -1,
		"ONE BEARING, THREE WAYS OF SAYING IT - the beat, the phrase and the "
		+ "arrow are the same number, so they cannot disagree")
