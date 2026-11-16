extends Node3D
## ARROW — that way, and how far.
##
## The second primitive, and the one the app already half has: FIND draws a
## guidance arrow on the flat glass today and `docs/SURFACE.md` rules that it
## stays there, dial open or shut. This does not replace it. It is the same
## bearing, drawn in the room instead of on the chrome, on the phones that can —
## and on the phones that cannot, the flat one is still the answer.
##
## THE OFF-SCREEN CASE IS THE WHOLE POINT. A thing you can see does not need an
## arrow; a thing behind you does. So the interesting half of this file is not
## the shaft in the world, it is [edge_side] and [edge_point]: where on the rim
## of the glass to put the nudge that says "turn that way", and which way "that
## way" is when the target is 170 degrees round.
##
## DOOR-AGNOSTIC. It takes a point and a camera pose. It does not know whether
## the point is a lost bottle, a peer's phone or slot 3 of a rig.
##
## THE CONVENTION, once, here, so nothing else has to restate it: bearing is
## degrees off the phone's own heading, 0 dead ahead, POSITIVE TO THE RIGHT,
## +/-180 behind. It comes from `LensSense.bearing_deg` and this file does no
## trigonometry of its own about where the phone is pointing.

const LensSense = preload("res://scripts/logic/lens/lens_sense.gd")

## Where the arrow is pointing. Set by [aim].
var at := Vector3.ZERO

## Half the horizontal field of view, in degrees. A target further off-axis than
## this is off the glass and gets an edge nudge instead of a shaft. Sized to a
## phone's rear camera rather than to a nice round number: too wide and the arrow
## vanishes while the thing is still off-screen, which reads as broken.
const HALF_FOV_DEG := 30.0
## How far in from the rim the nudge sits, in pixels. Far enough that it is not
## half-clipped, near enough that it still reads as "beyond this edge".
const EDGE_MARGIN_PX := 48.0
## How long the shaft is drawn, in metres, whatever the range. An arrow scaled to
## the distance is an arrow that is a dot when it matters most.
const SHAFT_M := 0.35

## The words for where the nudge sits. NONE is the reading "it is on the glass,
## draw the shaft" — an honest fifth value rather than an empty string somebody
## compares against by accident.
const EDGE_NONE := "none"
const EDGE_LEFT := "left"
const EDGE_RIGHT := "right"
const EDGE_BEHIND := "behind"
const EDGES := [EDGE_NONE, EDGE_LEFT, EDGE_RIGHT, EDGE_BEHIND]

## Past this the target is not off to one side, it is at your back, and the
## honest nudge is "turn round" rather than a chevron drifting on one rim.
const BEHIND_DEG := 135.0

var _mesh: MeshInstance3D = null


func _ready() -> void:
	# A cone on a stick, pointing down its own -Z so it agrees with every other
	# forward in this feature. Built rather than loaded: a primitive that needs a
	# .tscn beside it is a primitive that cannot be made from code in a test.
	_mesh = MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.012
	cyl.bottom_radius = 0.012
	cyl.height = SHAFT_M
	_mesh.mesh = cyl
	# The cylinder stands along +Y; lay it along -Z and push it out ahead.
	_mesh.rotation = Vector3(-PI / 2.0, 0.0, 0.0)
	_mesh.position = Vector3(0.0, 0.0, -SHAFT_M / 2.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.85)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.no_depth_test = true
	_mesh.material_override = mat
	add_child(_mesh)


## Point at something, from where the phone is now. Returns the same reading
## [edge_side] gives, so a caller draws the shaft on NONE and a rim nudge
## otherwise — one call, one answer, no second computation of the bearing.
func aim(eye: Transform3D, at_v: Vector3) -> String:
	at = at_v
	global_position = eye.origin
	var dir := direction(eye.origin, at)
	if dir != Vector3.ZERO:
		# look_at refuses a target on top of the eye and refuses one straight up
		# the up-axis; both are handled by the caller having a direction at all.
		var target := eye.origin + dir
		if absf(dir.dot(Vector3.UP)) < 0.999:
			look_at(target, Vector3.UP)
	var side := edge_side(LensSense.bearing_deg(eye, at))
	visible = side == EDGE_NONE
	return side


# ── the arithmetic ───────────────────────────────────────────────────────────


## Unit vector from the eye to the thing. Vector3.ZERO when they are the same
## point — an honest "there is no direction" rather than a normalised NaN, and
## the reason every caller above checks it.
static func direction(eye: Vector3, at_v: Vector3) -> Vector3:
	var to := at_v - eye
	if to.length() < 0.0001:
		return Vector3.ZERO
	return to.normalized()


## Metres to the thing, flattened onto the floor: "how far to walk", not "how far
## through the ceiling". What a door prints beside the arrow.
static func ground_range(eye: Vector3, at_v: Vector3) -> float:
	return Vector2(at_v.x - eye.x, at_v.z - eye.z).length()


## Where the nudge goes, from a bearing. NONE inside the field of view, LEFT or
## RIGHT out to BEHIND_DEG, and BEHIND past it — because a chevron sliding along
## one rim cannot tell a person whether the shorter turn is left or right when
## the answer is "either, it is straight back".
static func edge_side(bearing_deg: float, half_fov_deg: float = HALF_FOV_DEG) -> String:
	var b := LensSense.wrap_deg(bearing_deg)
	if absf(b) <= half_fov_deg:
		return EDGE_NONE
	if absf(b) >= BEHIND_DEG:
		return EDGE_BEHIND
	return EDGE_RIGHT if b > 0.0 else EDGE_LEFT


## Where on the glass the nudge is drawn, in pixels, for a screen of `size`.
## Vertically centred and pinned a margin in from whichever rim [edge_side]
## named; the centre of the glass for NONE, which is where the shaft already is.
## Kept here rather than in a UI script so the one piece of this feature a person
## actually looks at can be asserted headless.
static func edge_point(bearing_deg: float, size: Vector2,
		margin_px: float = EDGE_MARGIN_PX) -> Vector2:
	var side := edge_side(bearing_deg)
	var mid := size * 0.5
	match side:
		EDGE_LEFT:
			return Vector2(margin_px, mid.y)
		EDGE_RIGHT:
			return Vector2(size.x - margin_px, mid.y)
		EDGE_BEHIND:
			# Bottom centre. Behind you is behind you: down the glass, past your
			# own thumbs, is the only rim that does not claim a side.
			return Vector2(mid.x, size.y - margin_px)
		_:
			return mid


## Which way to turn, as a word a mouth can say. The one place in this feature
## where a bearing becomes language, and it stays coarse on purpose: "twelve
## degrees left" is a number nobody can act on with their feet.
static func spoken_turn(bearing_deg: float) -> String:
	var b := LensSense.wrap_deg(bearing_deg)
	if absf(b) <= HALF_FOV_DEG:
		return "ahead"
	if absf(b) >= BEHIND_DEG:
		return "behind you"
	return "to your right" if b > 0.0 else "to your left"
