extends "res://scripts/integration/body_deck.gd"
## THE SKELETON, WITH THE ROOM LEFT IN — `body_deck.gd` minus its background.
##
## THE ONE LINE THAT CHANGED, AND WHY IT WAS THE WHOLE PROBLEM. The deck's
## `_draw` opened with `draw_rect(Rect2(Vector2.ZERO, size), BACK)` — a full-rect
## fill at (0.05, 0.06, 0.07). On a phone with the camera consent switch down
## that fill WAS the feature: a near-black rectangle over the entire glass with
## one grey HUD line on it, which is the owner's black screen, exactly. And even
## with the camera on it was still wrong, because it painted OVER the camera
## picture that the whole point of the screen was to draw a body on top of.
##
## So this subclass exists to delete one rectangle. Everything else — the 35
## bones, the visibility floor, the aspect-preserving mapping, the mirror, the
## staleness clock, the HUD sentence — is inherited unchanged from the deck,
## which is also what keeps `tests/body_deck_smoke.gd` meaningful: the brains are
## still in the file the suite asserts against.
##
## AN OVERLAY IS INPUT-TRANSPARENT. A Control defaults to MOUSE_FILTER_STOP, and
## a full-rect Control that stops input is a screen where nothing below it can be
## pressed — which is how a skeleton ends up eating the control bar's touches.
## Nothing here is pressable, so nothing here takes a press.

## (gd6) false on Live's remote: lines and joints only, no words (owner: no status text).
var hud: bool = true


func _init() -> void:
	name = "SkeletonOverlay"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## (b205a3, Fold camera test: "stretched wider than the disc, legs drawn through the ring") THE BODY
## FITS THE DISC: the camera frame (portrait, FRAME_ASPECT w/h) scaled uniformly into the circle
## (disc_c, disc_r, this control's px; disc_r 0 = the old square fit) and every bone clipped to it.
const FRAME_ASPECT: float = 0.75
var disc_c: Vector2 = Vector2.ZERO
var disc_r: float = 0.0


## A normalized point in the disc: the frame's rectangle inscribed in the circle, mirrored.
static func fit_norm(x: float, y: float, c: Vector2, r: float, mirror_x: bool) -> Vector2:
	var k: float = 2.0 * r / sqrt(FRAME_ASPECT * FRAME_ASPECT + 1.0)  # frame height in px
	var fx: float = (1.0 - x) if mirror_x else x
	return c + Vector2((fx - 0.5) * k * FRAME_ASPECT, (y - 0.5) * k)


## The part of segment a-b inside the circle (c, r), or [] when none.
static func clip_seg(a: Vector2, b: Vector2, c: Vector2, r: float) -> Array:
	var d: Vector2 = b - a
	var f: Vector2 = a - c
	var A: float = d.dot(d)
	if A < 1e-6:
		return [a, b] if f.length() <= r else []
	var B: float = 2.0 * f.dot(d)
	var C: float = f.dot(f) - r * r
	var disc: float = B * B - 4.0 * A * C
	if disc <= 0.0:
		return []
	var sq: float = sqrt(disc)
	var t0: float = maxf(0.0, (-B - sq) / (2.0 * A))
	var t1: float = minf(1.0, (-B + sq) / (2.0 * A))
	if t0 >= t1:
		return []
	return [a + d * t0, a + d * t1]


func _p(j: int) -> Vector2:
	if disc_r <= 0.0:
		return super(j)
	return fit_norm(_pose[j * STRIDE], _pose[j * STRIDE + 1], disc_c, disc_r, mirror)


func _draw_body(is_fresh: bool) -> void:
	if disc_r <= 0.0:
		super(is_fresh)
		return
	var bone_c := BONE if is_fresh else FAINT
	var joint_c := JOINT if is_fresh else FAINT
	for b: Array in BONES:
		var a: int = int(b[0])
		var z: int = int(b[1])
		var sure: bool = _pose[a * STRIDE + 3] >= VIS_FLOOR and _pose[z * STRIDE + 3] >= VIS_FLOOR
		var seg: Array = clip_seg(_p(a), _p(z), disc_c, disc_r)
		if seg.size() == 2:
			draw_line(seg[0], seg[1], bone_c if sure else FAINT, BONE_W if sure else 1.0)
	for j in JOINTS:
		var p := _p(j)
		if p.distance_to(disc_c) > disc_r - JOINT_R:
			continue
		if _pose[j * STRIDE + 3] < VIS_FLOOR:
			draw_arc(p, JOINT_R, 0.0, TAU, 12, FAINT, 1.5)
		else:
			draw_circle(p, JOINT_R, joint_c)


## No fill. The camera underneath IS the background, and the HUD line stays
## because a person looking at an empty screen is owed the reason.
func _draw() -> void:
	if _pose.size() == POSE_FLOATS:
		_draw_body(fresh())
	if hud and _font != null:
		draw_string(_font, Vector2(12, 24), hud_line(),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 16, INK)
