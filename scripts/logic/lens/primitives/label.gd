extends Node3D
## LABEL — a word, standing at a place in the room.
##
## The first of the four primitives, and the one every other door reaches for
## first: VISION knows what a thing is called, VIDEO knows which slot is slot 3,
## PEERS knows a phone's name. None of them wants a new button; all of them want
## somewhere to put a noun.
##
## DOOR-AGNOSTIC ON PURPOSE. It takes a string and a point and it draws them. It
## does not know what VISION is, it never asks `lens_sense` for anything, and it
## has no opinion about what a label means — the world point is handed in by
## whoever owns the sentence. A primitive that knew its caller would be four
## primitives, one per door, which is the thing this file exists instead of.
##
## THREE RULES, and the arithmetic for all three is static so a headless test can
## run it with nothing built.
##
## 1. IT STANDS UPRIGHT. Yaw only, never pitch or roll: a label that tips with
##    the phone is a label a person reads by tilting their head. `upright_basis`
##    turns to face the eye about the world's up axis and about nothing else.
##
## 2. IT DOES NOT SHOUT FROM ACROSS THE ROOM. `fade` takes it to nothing past
##    FAR_M and holds it whole inside NEAR_M, so a room with eight marks in it
##    reads as the two you are standing near rather than as eight overlapping
##    words at the horizon.
##
## 3. WHAT IS BEHIND YOU IS NOT DRAWN. `is_behind` is a hard cut rather than a
##    fade: a camera projects a point behind the lens to a perfectly plausible
##    screen position on the WRONG side, and a label that does that is not dim,
##    it is lying.

## The word this label is carrying, and where it stands. Read by whoever built it.
var text := ""
var at := Vector3.ZERO

## Whole inside this, gone past that. Two metres is arm's reach plus a step —
## close enough that a person could touch the thing being named.
const NEAR_M := 2.0
## Eight metres is across a room and a bit. Past it a word is smaller than the
## chrome around it and worth less than the space it covers.
const FAR_M := 8.0
## How tall the glyphs stand in the world, in metres. Sized so a label at NEAR_M
## reads at a glance and one at FAR_M is still a shape rather than a speck.
const HEIGHT_M := 0.08
## How far above the pinned point the word floats. A label centred ON the thing
## it names covers the thing it names.
const LIFT_M := 0.12

var _label: Label3D = null


func _ready() -> void:
	_label = Label3D.new()
	_label.text = text
	_label.font_size = 64
	_label.pixel_size = HEIGHT_M / 64.0
	# Godot's own billboard would roll with the camera. Rule 1 is applied by
	# hand in [face], so the node's billboard mode is deliberately DISABLED.
	_label.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	_label.no_depth_test = true
	_label.position = Vector3(0.0, LIFT_M, 0.0)
	add_child(_label)
	position = at


## Pin the word somewhere. Callable before or after the node enters the tree, so
## a door may build one and place it in either order.
func pin(text_v: String, at_v: Vector3) -> void:
	text = text_v
	at = at_v
	position = at
	if _label != null:
		_label.text = text


## Turn to the eye and set the fade, in one call, once per frame. Returns whether
## anything is visible at all — a caller that got false may skip its own work.
func face(eye: Transform3D) -> bool:
	if is_behind(eye, at):
		visible = false
		return false
	var a := fade(eye.origin.distance_to(at))
	visible = a > 0.0
	if not visible:
		return false
	basis = upright_basis(eye.origin, at)
	if _label != null:
		_label.modulate = Color(1.0, 1.0, 1.0, a)
	return true


# ── the arithmetic ───────────────────────────────────────────────────────────


## Yaw-only facing. The returned basis turns a node's +Z toward the eye about the
## world's up axis and about nothing else, so the word stands vertical however
## the phone is held. +Z and not -Z because that is the way a Label3D's glyphs
## face; a primitive that turned the node's forward at the reader would show them
## the back of the word. Degenerate directly above or below — where there is no yaw
## to speak of — falls back to no rotation rather than to a NaN.
static func upright_basis(eye: Vector3, at_v: Vector3) -> Basis:
	var to := eye - at_v
	var flat := Vector3(to.x, 0.0, to.z)
	if flat.length() < 0.0001:
		return Basis()
	return Basis(Vector3.UP, atan2(flat.x, flat.z))


## 1.0 inside NEAR_M, 0.0 past FAR_M, straight-line between. Rule 2.
static func fade(dist_m: float, near_m: float = NEAR_M,
		far_m: float = FAR_M) -> float:
	if dist_m <= near_m:
		return 1.0
	if dist_m >= far_m or far_m <= near_m:
		return 0.0
	return 1.0 - (dist_m - near_m) / (far_m - near_m)


## Whether a point is behind the lens. Rule 3, and a hard cut: the projection of
## a point behind a camera is a plausible-looking screen position on the wrong
## side, which is worse than nothing.
static func is_behind(eye: Transform3D, at_v: Vector3) -> bool:
	var to := at_v - eye.origin
	if to.length() < 0.0001:
		return false
	return to.dot(-eye.basis.z) <= 0.0
