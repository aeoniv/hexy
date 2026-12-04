extends RefCounted
## (b205a3, Fold camera test: "stretched wider than the disc, legs drawn through the ring") THE BODY
## FITS THE DISC: the camera frame (portrait, FRAME_ASPECT w/h) scaled uniformly into the circle,
## every bone clipped to it. Loaded lazily (skeleton_overlay.gd, live_glass.gd): off the first frame.
const FRAME_ASPECT: float = 0.75
const Style = preload("res://ui/style.gd")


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


## The skeleton drawn on `ov` (skeleton_overlay.gd) inside its disc.
static func draw_body(ov: Control, is_fresh: bool) -> void:
	var c: Vector2 = ov.disc_c
	var r: float = ov.disc_r
	var bone_c: Color = ov.BONE if is_fresh else ov.FAINT
	var joint_c: Color = ov.JOINT if is_fresh else ov.FAINT
	var pose: PackedFloat32Array = ov._pose
	var st: int = ov.STRIDE
	var vf: float = ov.VIS_FLOOR
	for b: Array in ov.BONES:
		var a: int = int(b[0])
		var z: int = int(b[1])
		var sure: bool = pose[a * st + 3] >= vf and pose[z * st + 3] >= vf
		var seg: Array = clip_seg(ov._p(a), ov._p(z), c, r)
		if seg.size() == 2:
			ov.draw_line(seg[0], seg[1], bone_c if sure else ov.FAINT, ov.BONE_W if sure else Style.LINE_W)
	for j in ov.JOINTS:
		var p: Vector2 = ov._p(j)
		if p.distance_to(c) > r - ov.JOINT_R:
			continue
		if pose[j * st + 3] < vf:
			ov.draw_arc(p, ov.JOINT_R, 0.0, TAU, 12, ov.FAINT, Style.W_LIGHT)
		else:
			ov.draw_circle(p, ov.JOINT_R, joint_c)
