extends SceneTree
## POSE SENSE, pinned headless — Phase 13's harvest with no camera in the room,
## which is the only way most of these can be asserted at all.
##
## What is asserted, in order:
##   1. OFF MEANS NOTHING HAPPENS. Not "the flag is false" — that a full session
##      of injected plugin signals against a lane nobody switched on leaves every
##      accessor empty, every counter at zero and every signal unfired,
##   2. the shapes: 33x4 for a body, 21x3 for a hand, the point accessors, and
##      the refusal of anything that is not those exact sizes,
##   3. reception: the signals arrive, the latest reading is held, and the
##      accessors hand back a COPY rather than the seam's own array,
##      and — 3b — that a body carries WHEN ITS FRAME WAS on the rig's own clock
##      and says itself twice, in world metres and in [0, 1] image fractions,
##      with 0 and empty meaning "not measured" for both,
##   4. staleness: a reading older than the gap between windows is not returned,
##      and an empty array is what "nothing" looks like — never zeroed landmarks,
##   5. gestures: settled labels, unknown labels refused out loud, and the fact
##      that a gesture does NOT age the way a measurement does,
##   6. the recorded lane, which has no camera in it and no live switch over it,
##   7. the workshop's POSE lines, including the honest empty shapes,
##   8. NO LANDMARK CAN BECOME AN EVENT — body_sense's own cleanliness check,
##      run against the arrays this file produces, refuses every one of them.
## Prints === ALL PASS === or fails.

const PoseSense = preload("res://scripts/logic/body/pose_sense.gd")
const BodySense = preload("res://scripts/logic/body/body_sense.gd")
## (port batch 3) const Workshop = preload("res://scripts/ui/workshop.gd")  -- not in the port (the owner excluded the workshop panel); section 7 is not carried.

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 94
## (port batch 3) floor lowered from 102 to 94: section 7 (the workshop's POSE lines, 8 checks) is not carried.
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
	_shapes()
	_reception()
	_stamped()
	_staleness()
	_gestures()
	_recorded()
	_lines()
	_no_landmarks_on_the_wire()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. off means nothing happens ─────────────────────────────────────────────
## THE LOAD-BEARING SECTION. Everything else in this file is about a lane that is
## working; this is about the one that is not supposed to be.
func _off_means_off() -> void:
	var p := PoseSense.new()
	_check(not p.on(), "the lane is OFF on a fresh sense")
	_check(p.backend_name() == "mock", "and it never claims to be a camera")

	# A full session of plugin traffic against a lane nobody switched on.
	var heard := []
	p.pose_changed.connect(func(_t, _l, _n): heard.append("pose"))
	p.hand_changed.connect(func(_s, _l): heard.append("hand"))
	p.gesture_changed.connect(func(_s, _g): heard.append("gesture"))
	for i in 200:
		p.offer_mock(PoseSense.mock_pose(float(i)), PoseSense.mock_hand(),
			PoseSense.mock_hand(1.0))
		p.offer_mock_gesture(PoseSense.SIDE_LEFT, "open_palm")
	_check(heard.is_empty(), "200 frames at an OFF lane fire NOTHING")
	_check(p.pose().is_empty(), "...and no body is held")
	_check(p.hand(PoseSense.SIDE_LEFT).is_empty(), "...nor a left hand")
	_check(p.hand(PoseSense.SIDE_RIGHT).is_empty(), "...nor a right one")
	_check(p.gesture(PoseSense.SIDE_LEFT) == PoseSense.GESTURE_NONE,
		"...and no shape was settled on")
	_check(p.poses_seen() == 0 and p.hands_seen() == 0
		and p.gestures_settled() == 0, "...and every counter is still zero")

	# And switching off FORGETS. A skeleton outliving its lane is a reading
	# nothing is standing behind.
	p.set_on(true)
	p.offer_mock(PoseSense.mock_pose(), PoseSense.mock_hand())
	_check(p.has_pose(), "a body is held while the lane is on")
	p.set_on(false)
	_check(p.pose().is_empty(), "switching off forgets the body")
	_check(p.hand(PoseSense.SIDE_LEFT).is_empty(), "...and the hand")
	p.free()


# ── 2. the shapes ────────────────────────────────────────────────────────────
func _shapes() -> void:
	_check(PoseSense.POSE_FLOATS == 33 * 4, "a body is 33 landmarks of x,y,z,vis")
	_check(PoseSense.HAND_FLOATS == 21 * 3, "a hand is 21 landmarks of x,y,z")
	var body := PoseSense.mock_pose()
	var hand := PoseSense.mock_hand()
	_check(PoseSense.pose_is_whole(body), "the mock body is a whole body")
	_check(PoseSense.hand_is_whole(hand), "the mock hand is a whole hand")
	_check(not PoseSense.pose_is_whole(hand), "a hand is not a body")
	_check(not PoseSense.pose_is_whole(body.slice(0, 8)),
		"and half a body is not one either")
	_check(PoseSense.pose_point(body, 0).size() == 4, "one pose point is four numbers")
	_check(PoseSense.hand_point(hand, 20).size() == 3, "one hand point is three")
	_check(PoseSense.pose_point(body, 33).is_empty(),
		"a landmark this body does not have is EMPTY, not zeroed")
	_check(PoseSense.pose_point(body, -1).is_empty(), "...and so is a negative index")
	_check(PoseSense.hand_point(hand, 21).is_empty(), "same for a hand")
	# Deterministic, so a test that passes once passes twice.
	_check(PoseSense.mock_pose(0.5) == PoseSense.mock_pose(0.5),
		"the mock is deterministic in its seed")
	_check(PoseSense.mock_pose(0.5) != PoseSense.mock_pose(1.5),
		"...and different seeds are different bodies")


# ── 3. reception ─────────────────────────────────────────────────────────────
func _reception() -> void:
	var p := PoseSense.new()
	p.set_on(true)
	var bodies := []
	var hands := []
	p.pose_changed.connect(func(t, l, n): bodies.append([t, l, n]))
	p.hand_changed.connect(func(s, l): hands.append([s, l]))

	p.offer_mock(PoseSense.mock_pose(2.0), PoseSense.mock_hand(3.0),
		PoseSense.mock_hand(4.0))
	_check(bodies.size() == 1, "one body in, one body announced")
	_check(hands.size() == 2, "both hands announced, each with its side")
	_check(hands[0][0] == PoseSense.SIDE_LEFT and hands[1][0] == PoseSense.SIDE_RIGHT,
		"...left first, right second, each named")
	_check(p.poses_seen() == 1 and p.hands_seen() == 2, "the counters moved")
	_check(p.has_pose() and p.has_hand(PoseSense.SIDE_LEFT)
		and p.has_hand(PoseSense.SIDE_RIGHT), "all three are held")
	_check(p.pose() == PoseSense.mock_pose(2.0), "the body held is the body sent")
	_check(p.hand(PoseSense.SIDE_RIGHT) == PoseSense.mock_hand(4.0),
		"and each hand is the hand sent, not the other one")

	# A COPY, not the seam's own array. A caller that mutated what it was handed
	# would be editing the sense's memory of a person's body.
	var got: PackedFloat32Array = p.pose()
	got[0] = 999.0
	_check(p.pose()[0] != 999.0, "the accessor hands back a copy, not the original")

	# The latest wins, and nothing is accumulated.
	p.offer_mock(PoseSense.mock_pose(9.0))
	_check(p.pose() == PoseSense.mock_pose(9.0), "the newest body replaces the old")
	_check(p.poses_seen() == 2, "...and is counted, not merged")

	# A malformed array is dropped rather than stored short.
	var short := PoseSense.mock_pose().slice(0, 40)
	p.offer_mock(short)
	_check(p.pose() == PoseSense.mock_pose(9.0),
		"half a body is DROPPED, not stored — a shin read as a shoulder is worse "
		+ "than no body")
	_check(p.poses_seen() == 2, "...and not counted either")
	_check(p.hand("middle").is_empty(), "a side that does not exist holds nothing")
	p.free()


# ── 3b. the frame's own instant, and its second tongue ───────────────────────
## The live lane says WHEN and says the body twice. The stamp is the FRAME's, on
## `chirp_sense.now_nanos` — `System.nanoTime` — so a body can be subtracted from
## a chirp arrival; the norm array is the same body in [0, 1] image space, which
## is the only shape an image-space consumer reads.
func _stamped() -> void:
	var p := PoseSense.new()
	p.set_on(true)
	var seen := []
	p.pose_changed.connect(func(t, l, n): seen.append([t, l, n]))

	# A whole frame: stamped, in both tongues.
	p.offer_mock(PoseSense.mock_pose(1.0), PackedFloat32Array(),
		PackedFloat32Array(), 1_234_567_890_123, PoseSense.mock_pose(7.0))
	_check(seen.size() == 1, "one stamped body in, one announced")
	_check(int(seen[0][0]) == 1_234_567_890_123,
		"the body carries the FRAME's instant, verbatim")
	_check(p.pose_at_nanos() == 1_234_567_890_123,
		"...and the accessor hands back the same number")
	_check(p.pose_norm() == PoseSense.mock_pose(7.0),
		"the normalized body is the one sent, not the world one")
	_check(p.pose() == PoseSense.mock_pose(1.0),
		"...and the world one is still held beside it")
	_check((seen[0][2] as PackedFloat32Array).size() == PoseSense.POSE_FLOATS,
		"both arrays cross on the signal, not just into the accessors")

	# THE STAMP AGES WITH THE BODY. A number about a frame nothing is standing
	# behind any more is not a time either.
	var at := Time.get_ticks_msec()
	_check(p.pose_at_nanos(at) == 1_234_567_890_123, "a fresh stamp is a stamp")
	_check(p.pose_at_nanos(at + PoseSense.STALE_MS) == 0,
		"a stale stamp is 0 — the absence of an answer, not a moment near boot")
	_check(p.pose_norm(at + PoseSense.STALE_MS).is_empty(),
		"...and the normalized body ages with the world one it IS")

	# An unstamped, image-spaceless frame — what the mock's own defaults are,
	# and what an older plugin would send.
	p.offer_mock(PoseSense.mock_pose(2.0))
	_check(p.pose() == PoseSense.mock_pose(2.0),
		"a body with neither stamp nor norm is still a body")
	_check(p.pose_at_nanos() == 0,
		"...and reads 0 rather than the previous frame's instant")
	_check(p.pose_norm().is_empty(),
		"...and honest-empty rather than the previous frame's fractions")

	# A negative stamp is not a time. Floored, so 0 keeps its one meaning.
	p.offer_mock(PoseSense.mock_pose(3.0), PackedFloat32Array(),
		PackedFloat32Array(), -5)
	_check(p.pose_at_nanos() == 0, "a negative instant reads as no instant")

	# A half-shaped norm array is refused exactly as a half-shaped body is.
	var before := seen.size()
	p.offer_mock(PoseSense.mock_pose(4.0), PackedFloat32Array(),
		PackedFloat32Array(), 99, PoseSense.mock_pose().slice(0, 4))
	_check(seen.size() == before,
		"a half-shaped normalized body is dropped like a half-shaped one")
	_check(p.pose_at_nanos() == 0, "...and takes no stamp with it")

	# And the switch still governs all of it — law 2 over the new fields too.
	p.set_on(false)
	_check(p.pose_at_nanos() == 0 and p.pose_norm().is_empty(),
		"switching off forgets the instant and the fractions with the body")
	p.free()


# ── 4. staleness ─────────────────────────────────────────────────────────────
## The camera is shut 19 seconds in 20. A skeleton held across that gap would be
## a claim about a room nothing is looking at.
func _staleness() -> void:
	var p := PoseSense.new()
	p.set_on(true)
	p.offer_mock(PoseSense.mock_pose(), PoseSense.mock_hand())
	var at := Time.get_ticks_msec()
	_check(p.has_pose(at), "a fresh body is a body")
	_check(p.has_pose(at + PoseSense.STALE_MS - 1),
		"...still, one millisecond inside the window")
	_check(not p.has_pose(at + PoseSense.STALE_MS),
		"a body older than STALE_MS is NOT returned")
	_check(p.pose(at + PoseSense.STALE_MS).is_empty(),
		"...and what comes back is EMPTY, never 33 zeroed landmarks")
	_check(p.hand(PoseSense.SIDE_LEFT, at + PoseSense.STALE_MS).is_empty(),
		"a hand ages the same way")
	_check(PoseSense.STALE_MS > BodySense.WINDOW_MS,
		"the staleness outlives a window...")
	_check(PoseSense.STALE_MS < BodySense.PERIOD_MS,
		"...and dies well inside the gap between two")
	p.free()


# ── 5. gestures ──────────────────────────────────────────────────────────────
func _gestures() -> void:
	var p := PoseSense.new()
	p.set_on(true)
	var settled := []
	p.gesture_changed.connect(func(s, g): settled.append([s, g]))

	p.offer_mock_gesture(PoseSense.SIDE_RIGHT, "thumbs_up")
	_check(settled == [[PoseSense.SIDE_RIGHT, "thumbs_up"]], "a settled shape is announced")
	_check(p.gesture(PoseSense.SIDE_RIGHT) == "thumbs_up", "...and held")
	_check(p.gesture(PoseSense.SIDE_LEFT) == PoseSense.GESTURE_NONE,
		"...on that hand only")
	p.offer_mock_gesture(PoseSense.SIDE_RIGHT, "thumbs_up")
	_check(settled.size() == 1, "the same shape again is not a second occurrence")
	p.offer_mock_gesture(PoseSense.SIDE_RIGHT, PoseSense.GESTURE_NONE)
	_check(p.gesture(PoseSense.SIDE_RIGHT) == PoseSense.GESTURE_NONE,
		"a hand that left the frame settles back to none")
	_check(settled.size() == 2, "...which is itself a transition worth announcing")

	# An unknown label is refused rather than stored — a rename on one side of
	# the JNI boundary and not the other is exactly what this list is for.
	p.offer_mock_gesture(PoseSense.SIDE_LEFT, "shaka")
	_check(p.gesture(PoseSense.SIDE_LEFT) == PoseSense.GESTURE_NONE,
		"an unknown label is refused, not stored")
	_check(PoseSense.GESTURES.has(PoseSense.GESTURE_NONE),
		"'none' is a reading and belongs in the list")
	_check(PoseSense.GESTURES.size() == 8, "seven shapes and none, as MediaPipe ships")

	# A gesture is a transition that already happened, not a measurement.
	p.offer_mock_gesture(PoseSense.SIDE_LEFT, "victory")
	_check(p.gesture(PoseSense.SIDE_LEFT) == "victory",
		"a settled shape does NOT age the way a landmark does")
	p.free()


# ── 6. the recorded lane ─────────────────────────────────────────────────────
## No camera, no window, no live switch — and no plugin here, so what is pinned
## is the refusal rather than the bake.
func _recorded() -> void:
	var p := PoseSense.new()
	_check(not p.video_running(), "nothing is baking on a fresh sense")
	_check(p.video_frames() == 0, "...and nothing has been baked")
	_check(p.video_pose_last().is_empty() and p.video_norm().is_empty(),
		"...so both baked arrays are honest-empty rather than zeroed bodies")
	_check(not p.process_video(""), "an empty path starts nothing")
	_check(not p.process_video("res://nope.mp4"),
		"and with no plugin the answer is an honest NO, not a silent wait")
	_check(not p.video_running(), "...so nothing is left claiming to run")

	# The bake's own signals, driven the way the plugin would drive them.
	var frames := []
	var done := []
	var failed := []
	p.video_pose.connect(func(ms, l, n): frames.append([ms, l, n]))
	p.video_done.connect(func(n): done.append(n))
	p.video_failed.connect(func(w): failed.append(w))
	p._on_video_pose(41.0, PoseSense.mock_pose(), PoseSense.mock_pose(1.0))
	p._on_video_pose(83.0, PoseSense.mock_pose().slice(0, 4), PackedFloat32Array())
	_check(frames.size() == 1, "a malformed baked body is dropped like a live one")
	_check(float(frames[0][0]) == 41.0, "the frame carries its place in the file")
	_check((frames[0][2] as PackedFloat32Array).size() == PoseSense.POSE_FLOATS,
		"the frame carries a normalized image-space array alongside the world one")
	_check(p.video_norm() == PoseSense.mock_pose(1.0),
		"...and the accessor hands back that array and not the world one")
	_check(p.video_pose_last() == PoseSense.mock_pose(),
		"...while the world array is still held beside it")

	# A frame with no image-space reading at all is honest-empty, not dropped.
	var normless := []
	p.video_pose.connect(func(ms, l, n): normless.append(n))
	p._on_video_pose(125.0, PoseSense.mock_pose())
	_check(normless.size() == 1 and (normless[0] as PackedFloat32Array).is_empty(),
		"no norm array at all reads as honest-empty, not a fabricated one")
	_check(p.video_norm().is_empty(),
		"...and the accessor forgets the previous frame's rather than holding it")

	# A norm array that is neither whole nor empty is exactly the malformed
	# shape law 4 refuses everywhere else in this file.
	var before := frames.size()
	p._on_video_pose(167.0, PoseSense.mock_pose(), PoseSense.mock_pose().slice(0, 4))
	_check(frames.size() == before,
		"a half-shaped norm array is dropped like a half-shaped body")
	p._on_video_done(1)
	_check(done == [1] and p.video_frames() == 1, "the bake reports its count")
	_check(not p.video_running(), "...and stops claiming to run")
	p._on_video_error("could not read the video's duration")
	_check(failed.size() == 1 and p.fault() != "", "a bake that failed says why")

	# THE LANE IS NOT GATED ON THE LIVE SWITCH, and that is deliberate: the
	# frames are already on the phone and there is no lens to gate.
	_check(not p.on(), "the live lane was never switched on for any of that")
	p.free()


# ── 7. what the panel says ───────────────────────────────────────────────────
func _lines() -> void:
	pass  # (port batch 3) 8 checks not carried: they read the original's workshop panel (scripts/ui/workshop.gd), which the port does not have


# ── 8. no landmark can become an event ───────────────────────────────────────
## THE LAW THIS FILE SHARES WITH ITS NEIGHBOUR, asserted against the arrays this
## one actually produces. body_sense.gd refuses a float array at any depth under
## any name; here is the proof that the pose lane's own output is exactly what
## that check refuses.
func _no_landmarks_on_the_wire() -> void:
	_check(not BodySense.event_is_clean(PoseSense.mock_pose()),
		"a body is refused by the event cleanliness check")
	_check(not BodySense.event_is_clean(PoseSense.mock_hand()),
		"...and so is a hand")
	_check(not BodySense.event_is_clean({"detail": PoseSense.mock_pose()}),
		"...smuggled under an innocent name")
	_check(not BodySense.event_is_clean({"a": {"b": [PoseSense.mock_hand()]}}),
		"...or buried three deep")
	_check(not BodySense.event_is_clean({"landmarks": "x"}),
		"and the WORD is refused too, whatever it holds")
	# The words, though, cross freely — that is the whole shape of the seam.
	_check(BodySense.event_is_clean({"gesture": "thumbs_up", "side": "right"}),
		"a hand shape as a word is clean, because a word is all it is")
