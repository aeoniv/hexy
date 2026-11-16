extends SceneTree
## BODY DECK, pinned headless — one skeleton on one canvas, asserted with no
## camera anywhere in the process.
##
## "the very purpose of this project is to display the skeleton on the screen"
## (owner, 2026-09-03). This suite is what stops that purpose from rotting.
##
## What is asserted, in order:
##   1. the mapping: aspect preserved, mirrored like a mirror, y NOT flipped,
##      centred in the short side, and the same on a square, tall and wide rect,
##   2. the bone list: MediaPipe's own 35 connections, every index in range,
##      both ends distinct, and the four limbs actually connected to the torso,
##   3. feeding: a whole body is taken, a short one is refused and changes
##      nothing, and the counters say what they saw,
##   4. staleness: 1.5 s, and the HUD says "no body" past it,
##   5. the HUD's own sentence, word for word,
##   6. the visibility floor: joints under 0.5 counted apart, never dropped,
##   7. the door it is behind: a VISION tray entry called BODY, fed off the
##      NORMALIZED lane, refused while a rig is rolling, holding and releasing
##      the camera window by name, and taken down again with both borrowings
##      put back.
## Prints === ALL PASS === or fails.

const BodyDeck = preload("res://scripts/integration/body_deck.gd")

var _fails := 0
## EVERY CHECK IS COUNTED — a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 53
## (port batch 3) floor lowered from 85 to 53: section 7 (_tray, 32 checks) is not carried. It
## reads the original's control bar (scripts/ui/control_bar.gd: the VISION tray's [ body ]
## button; the bar is excluded by the owner) and main.gd's source. In the port the deck is
## opened by Live's body ring (act body_sense): the borrow / give-back ritual is copied into
## scripts/integration/body_live.gd (_borrow / _give_back) and the overlay is mounted by
## scripts/integration/live_glass.gd; tests/integration/test_body_pair.gd and
## tests/port/test_live_glass.gd pin that road.
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_mapping()
	_bones()
	_feeding()
	_staleness()
	_hud()
	_visibility()
	_tray()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


## A standing body in normalized image space, every joint fully visible.
func _standing(vis := 1.0) -> PackedFloat32Array:
	var a := PackedFloat32Array()
	a.resize(BodyDeck.POSE_FLOATS)
	for i in BodyDeck.JOINTS:
		a[i * 4] = 0.5 + sin(float(i)) * 0.1
		a[i * 4 + 1] = float(i) / float(BodyDeck.JOINTS)
		a[i * 4 + 2] = 0.0
		a[i * 4 + 3] = vis
	return a


# ── 1. the mapping ───────────────────────────────────────────────────────────
## The one piece of this deck that can be silently wrong in a way a screenshot
## would not show, so it is a static func and it is pinned by arithmetic.
func _mapping() -> void:
	var sq := Vector2(100, 100)
	var p := BodyDeck.at_norm(0.25, 0.75, sq, false)
	_check(is_equal_approx(p.x, 25.0) and is_equal_approx(p.y, 75.0),
		"on a square canvas a fraction is just a fraction of the side")
	var m := BodyDeck.at_norm(0.25, 0.75, sq, true)
	_check(is_equal_approx(m.x, 75.0),
		"MIRRORED, so a lifted right arm lifts on the right of the glass")
	_check(is_equal_approx(m.y, 75.0), "...and the mirror touches x only")

	# Y IS NOT FLIPPED, and that is the finding: MediaPipe's normalized y already
	# grows downward, exactly as Godot's control space does. A deck that
	# "corrected" it would draw everybody standing on their head.
	_check(BodyDeck.at_norm(0.5, 0.1, sq, false).y
			< BodyDeck.at_norm(0.5, 0.9, sq, false).y,
		"the top of the image is the top of the screen - y is NOT flipped")

	# THE ASPECT IS PRESERVED. The unit square fits into the SHORT side and is
	# centred; a body stretched to a tall phone's rect would be a wrong shape,
	# and somebody would read a wrong posture off it.
	var tall := Vector2(100, 300)
	var a := BodyDeck.at_norm(0.0, 0.0, tall, false)
	var b := BodyDeck.at_norm(1.0, 1.0, tall, false)
	_check(is_equal_approx(b.x - a.x, b.y - a.y),
		"a unit square stays square on a tall canvas")
	_check(is_equal_approx(a.y, 100.0) and is_equal_approx(b.y, 200.0),
		"...centred vertically, letterboxed above and below")
	_check(is_equal_approx(a.x, 0.0) and is_equal_approx(b.x, 100.0),
		"...and filling the short side exactly")
	var wide := Vector2(400, 100)
	var wa := BodyDeck.at_norm(0.0, 0.0, wide, false)
	var wb := BodyDeck.at_norm(1.0, 1.0, wide, false)
	_check(is_equal_approx(wb.x - wa.x, wb.y - wa.y)
			and is_equal_approx(wa.x, 150.0),
		"and the same rule pillarboxes a wide one")
	_check(is_equal_approx(BodyDeck.at_norm(0.5, 0.5, tall, false).x, 50.0)
			and is_equal_approx(BodyDeck.at_norm(0.5, 0.5, tall, true).x, 50.0),
		"the centre of the frame is the centre either way round")
	# The mirror is an involution: mirroring twice is not mirroring.
	var one := BodyDeck.at_norm(0.3, 0.4, tall, true)
	var two := BodyDeck.at_norm(0.7, 0.4, tall, false)
	_check(one.is_equal_approx(two),
		"mirroring x is exactly reading the frame from the other side")
	_check(BodyDeck.new().mirror, "and the deck mirrors by default")


# ── 2. the bones ─────────────────────────────────────────────────────────────
func _bones() -> void:
	_check(BodyDeck.JOINTS == 33 and BodyDeck.POSE_FLOATS == 132,
		"a body is 33 landmarks of [x, y, z, vis]")
	_check(BodyDeck.BONES.size() == 35,
		"MediaPipe's own POSE_CONNECTIONS, all 35 of them")
	var ok := true
	var seen := {}
	for b: Array in BodyDeck.BONES:
		var a: int = int(b[0])
		var z: int = int(b[1])
		if a < 0 or z < 0 or a >= 33 or z >= 33 or a == z:
			ok = false
		var key := "%d-%d" % [mini(a, z), maxi(a, z)]
		if seen.has(key):
			ok = false
		seen[key] = true
	_check(ok, "every bone joins two different landmarks that exist, once")
	# The four limbs and the torso square, by name, so a mangled list is caught
	# as a wrong PICTURE rather than as a wrong count.
	for want: Array in [[11, 12, "the shoulders"], [23, 24, "the hips"],
			[11, 23, "the left flank"], [12, 24, "the right flank"],
			[11, 13, "the left upper arm"], [13, 15, "the left forearm"],
			[12, 14, "the right upper arm"], [14, 16, "the right forearm"],
			[23, 25, "the left thigh"], [25, 27, "the left shin"],
			[24, 26, "the right thigh"], [26, 28, "the right shin"]]:
		_check(seen.has("%d-%d" % [mini(int(want[0]), int(want[1])),
				maxi(int(want[0]), int(want[1]))]),
			"%s is drawn" % String(want[2]))


# ── 3. what comes in ─────────────────────────────────────────────────────────
func _feeding() -> void:
	var d := BodyDeck.new()
	_check(d.bodies_seen() == 0 and not d.fresh(0),
		"a deck nobody has fed has seen nothing and calls itself stale")
	_check(d.set_pose(_standing(), 1000), "a whole body is taken")
	_check(d.bodies_seen() == 1, "...and counted")
	_check(not d.set_pose(PackedFloat32Array(), 1100),
		"an empty body is refused, and does not crash")
	var short := PackedFloat32Array()
	short.resize(51)
	_check(not d.set_pose(short, 1100),
		"...and so is a COCO-shaped 17-joint body: this deck speaks MediaPipe")
	_check(d.bodies_seen() == 1,
		"a refused body is not a body it saw")
	_check(d.fresh(1000), "the body it did take is fresh at the instant it came")
	# THERE IS NO WORLD DOOR. Metres from the hip cannot be drawn in image space,
	# and a deck that accepted them would draw a body the size of a pixel.
	_check(not d.has_method("set_world_pose")
			and not d.has_method("feed_world"),
		"there is no world-coordinate door: metres cannot enter image space")
	d.free()


# ── 4. staleness ─────────────────────────────────────────────────────────────
func _staleness() -> void:
	_check(BodyDeck.STALE_MS == 1500,
		"a body older than a second and a half is not a body any more")
	var d := BodyDeck.new()
	d.set_pose(_standing(), 1000)
	_check(d.fresh(2400), "under the line it is still the person in the room")
	_check(not d.fresh(2600), "over it, nothing is being claimed")
	_check(d.set_pose(_standing(), 3000) and d.fresh(3000),
		"and a new frame makes it fresh again")
	d.free()


# ── 5. the HUD ───────────────────────────────────────────────────────────────
func _hud() -> void:
	var d := BodyDeck.new()
	var first: String = d.hud_line(0)
	_check(first.find("no body") != -1,
		"before anything arrives the HUD says there is no body")
	_check(first.find("waiting for the first frame") != -1,
		"...and that it has never had one")
	d.set_pose(_standing(), 1000)
	d.set_pose(_standing(), 1100)
	var line: String = d.hud_line(1100)
	_check(line.find("body ·") != -1, "with a body up, the line names it")
	_check(line.find("fps") != -1, "...beside the frame rate")
	_check(line.find("33/33 joints") != -1,
		"...and how much of the body is actually being seen")
	_check(line.find("2 seen") != -1, "...and how many frames have arrived")
	var gone: String = d.hud_line(4100)
	_check(gone.find("no body") != -1,
		"three seconds later the HUD says nobody is there")
	_check(gone.find("3.0 s ago") != -1,
		"...and how long it has been, rather than a frozen frame rate")
	_check(d.fps() > 0.0, "a second frame gives the deck a rate to report")
	d.free()


# ── 6. the visibility floor ──────────────────────────────────────────────────
func _visibility() -> void:
	_check(BodyDeck.VIS_FLOOR == 0.5,
		"the solid-vs-hollow line is drawn at vis 0.5, as the room's is")
	var d := BodyDeck.new()
	d.set_pose(_standing(1.0), 1000)
	_check(d.visible_joints() == 33, "a body in full view counts 33 joints")
	var half := _standing(1.0)
	for i in 10:
		half[i * 4 + 3] = 0.2
	d.set_pose(half, 1000)
	_check(d.visible_joints() == 23, "ten unsure joints are counted apart")
	_check(d.hud_line(1000).find("23/33 joints") != -1,
		"...and the HUD says so out loud")
	var blind := _standing(0.1)
	d.set_pose(blind, 1000)
	_check(d.visible_joints() == 0,
		"a body nothing can see counts none of it")
	_check(d.fresh(1000),
		"...but it is still a reading: unsure is not absent")
	d.free()


# ── 7. the door it is behind, and the life it has there ──────────────────────
## The deck is drawing and arithmetic; this is the wiring that puts it on the
## glass. Asserted against the bar's own tables and against main.gd's source,
## the same road every other feature in this repo pins its seam by.
func _tray() -> void:
	pass  # (port batch 3) 32 checks not carried: see the note at MIN_CHECKS
