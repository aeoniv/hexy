extends Control
## ONE SKELETON, LIFE SIZE — the BODY screen behind the VISION door.
##
## "the very purpose of this project is to display the skeleton on the screen"
## (owner, 2026-09-03). Everything else in this repo that touches a body does it
## on the way to somewhere: `kp_live.gd` writes a body to a sidecar, the offline
## pass writes another. This file draws one body for the only reason it needs
## — so a person standing in front of the phone can SEE that the phone sees them.
##
## MEDIAPIPE ONLY, and that is not a limitation but the whole spec. There is no
## radio here, no HTTP poll, no second colour to compare against and no score:
## one camera, 33 landmarks, and the frame they were measured in.
##
## NORMALIZED IMAGE SPACE ONLY, exactly as the calibrate deck is, and for the
## same reason: MediaPipe's world coords are METRES FROM THE HIP and metres
## cannot be drawn on a screen without inventing a camera to look at them
## through. Feed it `pose_changed`'s third argument or `pose_sense.pose_norm()`.
## There is deliberately no door on this file that accepts the world array.
##
## THIS FILE HAS NO CAMERA AND NO SIGNAL CONNECTIONS. It is drawing and
## arithmetic behind two `set_*` calls, which is what lets
## `tests/body_deck_smoke.gd` assert the mapping and the HUD against hand-made
## bodies with no lens anywhere in the process.

## The 33 landmarks MediaPipe Pose puts out, and the 35 bones between them —
## the library's own POSE_CONNECTIONS, written out rather than imported because
## nothing on this side of the JNI boundary can import it. Face first (nose,
## eyes, ears, mouth), then the arms with their hand stubs, then the torso
## square, then the legs down to the feet.
const BONES := [
	[0, 1], [1, 2], [2, 3], [3, 7], [0, 4], [4, 5], [5, 6], [6, 8], [9, 10],
	[11, 12], [11, 13], [13, 15], [15, 17], [15, 19], [15, 21], [17, 19],
	[12, 14], [14, 16], [16, 18], [16, 20], [16, 22], [18, 20],
	[11, 23], [12, 24], [23, 24],
	[23, 25], [25, 27], [27, 29], [27, 31], [29, 31],
	[24, 26], [26, 28], [28, 30], [28, 32], [30, 32],
]
const JOINTS := 33
const STRIDE := 4
const POSE_FLOATS := JOINTS * STRIDE  ## 33 x [x, y, z, vis]

## A joint MediaPipe is under half sure of. It is DRAWN, hollow and dimmed, and
## its bones are not: a limb behind a person's back is a guess about a limb, and
## a solid line through it would be the screen claiming to have seen something it
## inferred. Honest dimming rather than honest silence, because a skeleton that
## loses an arm every time a hand goes behind a hip reads as a broken app.
const VIS_FLOOR := 0.5
## Nothing this old is a body any more. Shorter than pose_sense's own 3 s
## STALE_MS on purpose: that number decides whether a READING may be handed out,
## and this one decides whether a PICTURE may be believed by somebody looking
## straight at it. A person who has stepped out of frame should be told within a
## second and a half, not within three.
const STALE_MS := 1500

const BONE := Color(0.30, 0.95, 0.55)
const JOINT := Color(0.85, 1.00, 0.90)
const FAINT := Color(0.40, 0.42, 0.44)
const INK := Color(0.78, 0.82, 0.84)
const BACK := Color(0.05, 0.06, 0.07)

const BONE_W := 3.0
const JOINT_R := 5.0

## MIRROR X, so the glass behaves like a mirror. A person watching their own
## skeleton raises their right arm and expects the skeleton's arm on the same
## side of the screen to rise — which is the OPPOSITE of what an unmirrored
## image-space coordinate does, and the front camera's own preview is mirrored
## for exactly this reason. It is a display convention and nothing else: no
## number leaves this file, so there is nothing downstream for it to corrupt.
var mirror := true

var _pose := PackedFloat32Array()
var _at := -1
var _fps := 0.0
var _stamps: Array[int] = []
var _seen := 0
var _font: Font = null


func _ready() -> void:
	_font = ThemeDB.fallback_font


# ── the mapping ──────────────────────────────────────────────────────────────


## ONE NORMALIZED LANDMARK, ONE PIXEL. Static and pure so the suite can pin it
## without a canvas — the mapping is the one piece of this deck that can be
## silently wrong in a way a screenshot would not show.
##
## THE ASPECT IS PRESERVED by fitting the unit square into the SHORT side and
## centring it. Normalized coords are fractions of the ANALYSED IMAGE, and
## stretching them to a tall phone's rect would make a standing person wide and
## short — a body that is the wrong shape is a body somebody will read a wrong
## posture off. Letterboxing wastes glass and tells the truth; the alternative
## fills the glass and lies.
##
## Y IS NOT FLIPPED, and its not being flipped is the finding rather than an
## oversight: MediaPipe's normalized y already grows DOWNWARD from the top of
## the image, which is the direction Godot's control space grows in too. The
## only flip here is x, and only when [member mirror] is on.
static func at_norm(x: float, y: float, box: Vector2, mirror_x: bool) -> Vector2:
	var s := minf(box.x, box.y)
	var fx := (1.0 - x) if mirror_x else x
	return Vector2((box.x - s) * 0.5 + fx * s, (box.y - s) * 0.5 + y * s)


# ── what comes in ────────────────────────────────────────────────────────────


## The body: 33 x [x, y, z, vis] in normalized image space. False, LOUDLY, for
## anything else — a short array indexed as a body draws a shin where a shoulder
## goes, and this screen exists to be believed.
func set_pose(norm: PackedFloat32Array, now_ms: int = -1) -> bool:
	if norm.size() != POSE_FLOATS:
		printerr("body deck: refused a body of ", norm.size(), " floats (want ",
			POSE_FLOATS, ")")
		return false
	_pose = norm.duplicate()
	_at = _now(now_ms)
	_seen += 1
	_stamps.append(_at)
	while _stamps.size() > 30:
		_stamps.remove_at(0)
	_fps = _rate()
	queue_redraw()
	return true


func _now(now_ms: int) -> int:
	return Clock.ms_or_ticks(now_ms)


func _rate() -> float:
	if _stamps.size() < 2:
		return 0.0
	var span: int = _stamps[_stamps.size() - 1] - _stamps[0]
	if span <= 0:
		return 0.0
	return 1000.0 * float(_stamps.size() - 1) / float(span)


## Whether what is on the glass is a body and not a memory.
func fresh(now_ms: int = -1) -> bool:
	return _at >= 0 and _now(now_ms) - _at <= STALE_MS


func fps() -> float:
	return _fps


## How many whole bodies this deck has been handed. A screen that has been up
## for a minute at zero is a framing problem or a lane nobody switched on, and
## the HUD says the number for that reason.
func bodies_seen() -> int:
	return _seen


## How many of the 33 landmarks MediaPipe is at least half sure of. 0 for no
## body at all, which is a different 0 from "a body nothing can see" only in
## that the second one has a stamp — [method fresh] is the question for that.
func visible_joints() -> int:
	if _pose.size() != POSE_FLOATS:
		return 0
	var n := 0
	for j in JOINTS:
		if _pose[j * STRIDE + 3] >= VIS_FLOOR:
			n += 1
	return n


## The HUD's own sentence, built where a test can read it rather than only where
## a person can. "no body" is the whole line when there is nothing to draw: a
## frame rate beside an empty canvas would be the screen reporting on its own
## diligence instead of on the room.
## WHY THIS SCREEN IS FROZEN, WHEN SOMETHING ELSE HAS THE CAMERA. Set from the
## same sentence `picture_surface.words_for` puts on the state card, so the
## frozen skeleton and the dark glass under it never say different things.
## Empty is the ordinary case and changes nothing.
##
## PHASE 19b, THE ROOM TAKE. A take SEIZES the front lens for sixty seconds and
## the pose stops arriving; the deck went on drawing "no body · last seen 12.4 s
## ago", which is true, useless, and reads as a broken tracker rather than as a
## camera somebody else is holding on purpose.
var _waiting := ""


func set_waiting(why: String) -> void:
	if _waiting == why:
		return
	_waiting = why
	queue_redraw()


func waiting() -> String:
	return _waiting


func hud_line(now_ms: int = -1) -> String:
	# FIRST, AND IT REPLACES THE WHOLE LINE. A staleness clock beside "the take
	# has the camera" is the deck grading itself on a frame nobody sent it.
	if _waiting != "":
		return _waiting
	if not fresh(now_ms):
		if _at < 0:
			return "no body · waiting for the first frame"
		return "no body · last seen %.1f s ago" % (
			float(_now(now_ms) - _at) / 1000.0)
	return "body · %d fps · %d/%d joints · %d seen" % [int(round(_fps)),
		visible_joints(), JOINTS, _seen]


# ── the canvas ───────────────────────────────────────────────────────────────


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACK)
	if _pose.size() == POSE_FLOATS:
		_draw_body(fresh())
	if _font != null:
		draw_string(_font, Vector2(12, 24), hud_line(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, INK)


func _draw_body(is_fresh: bool) -> void:
	var bone_c := BONE if is_fresh else FAINT
	var joint_c := JOINT if is_fresh else FAINT
	for b: Array in BONES:
		var a: int = int(b[0])
		var z: int = int(b[1])
		# A BONE IS ONLY AS SURE AS ITS DIMMER END. Drawn faint rather than
		# dropped, so a person keeps the shape of themselves while an arm is
		# behind their back — see VIS_FLOOR.
		var sure: bool = (_pose[a * STRIDE + 3] >= VIS_FLOOR
			and _pose[z * STRIDE + 3] >= VIS_FLOOR)
		draw_line(_p(a), _p(z), bone_c if sure else FAINT,
			BONE_W if sure else 1.0)
	for j in JOINTS:
		var p := _p(j)
		if _pose[j * STRIDE + 3] < VIS_FLOOR:
			draw_arc(p, JOINT_R, 0.0, TAU, 12, FAINT, 1.5)
		else:
			draw_circle(p, JOINT_R, joint_c)


func _p(j: int) -> Vector2:
	return at_norm(_pose[j * STRIDE], _pose[j * STRIDE + 1], size, mirror)
