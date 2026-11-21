extends RefCounted
## (gd6, owner: "teach your own gesture") THE GESTURE CHANNELS: one compact row per body
## frame for the fly-brain skill memory (skills.gd / FlySkillMemory, the same KC code and
## PAM - PPL1 score every other skill uses; no DTW). Pure: no node, no clock.
##
## C = 18 channels, every one invariant to where the person stands in the picture and how
## far away (shift: all positions are taken from the shoulders' midpoint / the hand's wrist;
## scale: all lengths are divided by the shoulder width / the palm length):
##    0  1   left wrist x, y   (shoulder widths from the shoulders' midpoint)
##    2  3   right wrist x, y
##    4  5   left / right elbow bend: cos of the shoulder-elbow-wrist angle (-1 straight .. 1 folded)
##    6  7   left / right upper arm lift: (shoulder.y - elbow.y) / arm length (-1 down .. 1 up)
##    8..12  thumb, index, middle, ring, little: tip-to-wrist / palm (open hand ~2, folded ~1)
##   13      pinch: thumb tip to index tip / palm
##   14 15   left wrist velocity x, y   (shoulder widths per second, from the row before)
##   16 17   right wrist velocity x, y
## A part not seen (pose missing, a joint under VIS_FLOOR, no fresh hand) reads 0 on its rows.

const C: int = 18
const STATIC_C: int = 14
const VIS_FLOOR: float = 0.5
const NAMES: PackedStringArray = ["l_wrist_x", "l_wrist_y", "r_wrist_x", "r_wrist_y", "l_elbow_bend", "r_elbow_bend",
	"l_arm_lift", "r_arm_lift", "thumb_ext", "index_ext", "middle_ext", "ring_ext", "little_ext", "pinch",
	"l_wrist_vx", "l_wrist_vy", "r_wrist_vx", "r_wrist_vy"]

const L_SH: int = 11
const R_SH: int = 12
const L_EL: int = 13
const R_EL: int = 14
const L_WR: int = 15
const R_WR: int = 16
const TIPS: Array[int] = [4, 8, 12, 16, 20]


static func _p(n: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(n[i * 4], n[i * 4 + 1])


static func _seen(n: PackedFloat32Array, i: int) -> bool:
	return n[i * 4 + 3] >= VIS_FLOOR


static func _h(h: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(h[i * 3], h[i * 3 + 1])


## The 14 still channels of one frame: pose 33 x (x, y, z, vis) normalized (or empty),
## hand 21 x (x, y, z) (or empty).
static func still(pose: PackedFloat32Array, hand: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(STATIC_C)
	if pose.size() == 33 * 4 and _seen(pose, L_SH) and _seen(pose, R_SH):
		var ls: Vector2 = _p(pose, L_SH)
		var rs: Vector2 = _p(pose, R_SH)
		var sw: float = ls.distance_to(rs)
		if sw >= 0.02:
			var mid: Vector2 = (ls + rs) / 2.0
			var k: int = 0
			for side: Array in [[L_SH, L_EL, L_WR], [R_SH, R_EL, R_WR]]:
				var sh: Vector2 = _p(pose, int(side[0]))
				var el: Vector2 = _p(pose, int(side[1]))
				var wr: Vector2 = _p(pose, int(side[2]))
				if _seen(pose, int(side[2])):
					out[k * 2] = (wr.x - mid.x) / sw
					out[k * 2 + 1] = (wr.y - mid.y) / sw
				if _seen(pose, int(side[1])) and _seen(pose, int(side[2])):
					var a: Vector2 = sh - el
					var b: Vector2 = wr - el
					if a.length() > 0.0 and b.length() > 0.0:
						out[4 + k] = a.normalized().dot(b.normalized())
				if _seen(pose, int(side[1])) and sh.distance_to(el) > 0.0:
					out[6 + k] = (sh.y - el.y) / sh.distance_to(el)
				k += 1
	if hand.size() == 21 * 3:
		var w: Vector2 = _h(hand, 0)
		var palm: float = w.distance_to(_h(hand, 9))
		if palm >= 0.005:
			for i in range(5):
				out[8 + i] = w.distance_to(_h(hand, TIPS[i])) / palm
			out[13] = _h(hand, 4).distance_to(_h(hand, 8)) / palm
	return out


## The full row: the still channels and the wrists' velocity against the row before
## (`prev`, empty for the first row) `dt_s` seconds earlier.
static func row(pose: PackedFloat32Array, hand: PackedFloat32Array, prev: PackedFloat32Array, dt_s: float) -> PackedFloat32Array:
	var s: PackedFloat32Array = still(pose, hand)
	var out := PackedFloat32Array()
	out.resize(C)
	for i in range(STATIC_C):
		out[i] = s[i]
	if prev.size() == C and dt_s > 0.0:
		for i in range(4):
			# a wrist that came or went is not a motion
			if (s[i] == 0.0) != (prev[i] == 0.0):
				continue
			out[STATIC_C + i] = (s[i] - prev[i]) / dt_s
	return out


## (b176, owner: "Learn body must learn custom body poses") THE BODY POSE CHANNELS: the whole
## skeleton held still, not the hand. Origin the hips' midpoint (else the shoulders'), unit the
## torso (shoulders' midpoint to hips' midpoint; else the shoulder width), so the pose reads the
## same wherever the person stands and however far:
##    0..3   left / right wrist x, y        4..7   left / right elbow x, y
##    8..11  left / right knee x, y         12 13  left / right ankle y
## then (as row) 14..17 the wrists' velocity, which a held pose keeps near zero.
const L_HIP: int = 23
const R_HIP: int = 24
const L_KN: int = 25
const R_KN: int = 26
const L_AN: int = 27
const R_AN: int = 28


static func pose_still(pose: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(STATIC_C)
	if pose.size() != 33 * 4 or not (_seen(pose, L_SH) and _seen(pose, R_SH)):
		return out
	var sm: Vector2 = (_p(pose, L_SH) + _p(pose, R_SH)) / 2.0
	var o: Vector2 = sm
	var unit: float = _p(pose, L_SH).distance_to(_p(pose, R_SH))
	if _seen(pose, L_HIP) and _seen(pose, R_HIP):
		o = (_p(pose, L_HIP) + _p(pose, R_HIP)) / 2.0
		unit = maxf(unit, sm.distance_to(o))
	if unit < 0.02:
		return out
	var k: int = 0
	for j: int in [L_WR, R_WR, L_EL, R_EL, L_KN, R_KN]:
		if _seen(pose, j):
			var q: Vector2 = (_p(pose, j) - o) / unit
			out[k] = q.x
			out[k + 1] = q.y
		k += 2
	for j: int in [L_AN, R_AN]:
		if _seen(pose, j):
			out[k] = (_p(pose, j).y - o.y) / unit
		k += 1
	return out


static func pose_row(pose: PackedFloat32Array, prev: PackedFloat32Array, dt_s: float) -> PackedFloat32Array:
	var s: PackedFloat32Array = pose_still(pose)
	var out := PackedFloat32Array()
	out.resize(C)
	for i in range(STATIC_C):
		out[i] = s[i]
	if prev.size() == C and dt_s > 0.0:
		for i in range(4):
			if (s[i] == 0.0) != (prev[i] == 0.0):
				continue
			out[STATIC_C + i] = (s[i] - prev[i]) / dt_s
	return out
