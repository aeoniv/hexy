extends RefCounted
## (b176, owner: "Hexy and Havata are twins") A HELD POSE READ AS HAVATA'S SIGN. Havata (apps/havata
## scripts/canon/canon_wing.gd, copied here as data, never edited there) reads a body as six
## lines, one per joint, bottom up: ankle, knee, hip, shoulder, elbow, wrist; a line is yang when
## its joint is extended (the shoulder: abducted), yin when folded; the six bits are one of its 64
## sign poses (mask bit i = line i + 1). The threshold of each line is the midpoint of Havata's two
## sign corners (SIGN_CORNER, in degrees): a pose learned in Hexy names the same sign Havata does.
## Pure: MediaPipe pose landmarks 33 x (x, y, z, vis) in, mask out.

const JOINT_OF_LINE: PackedStringArray = ["ankle", "knee", "hip", "shoulder", "elbow", "wrist"]
## Havata's corners [yin, yang] in degrees of the primary DOF (canon_wing.gd comments).
const CORNER_DEG: Dictionary = {
	"ankle": [15.0, -15.0], "knee": [120.0, 5.0], "hip": [100.0, 0.0],
	"shoulder": [-10.0, 75.0], "elbow": [120.0, 5.0], "wrist": [40.0, 0.0],
}
const VIS: float = 0.5
# landmark triples per side [left, right]: the joint's angle is at the middle point
const TRIPLES: Dictionary = {
	"ankle": [[25, 27, 31], [26, 28, 32]],
	"knee": [[23, 25, 27], [24, 26, 28]],
	"hip": [[11, 23, 25], [12, 24, 26]],
	"shoulder": [[23, 11, 13], [24, 12, 14]],
	"elbow": [[11, 13, 15], [12, 14, 16]],
	"wrist": [[13, 15, 19], [14, 16, 20]],
}


static func _p(n: PackedFloat32Array, i: int) -> Vector2:
	return Vector2(n[i * 4], n[i * 4 + 1])


static func _ok(n: PackedFloat32Array, t: Array) -> bool:
	for i: int in t:
		if n[i * 4 + 3] < VIS:
			return false
	return true


## The primary DOF in degrees from a landmark triple: flexion = 180 - the inner angle; the
## shoulder's abduction = the angle between the torso (down) and the upper arm; the ankle's =
## the foot's angle off square to the shin (positive: dorsiflexed).
static func degrees(joint: String, n: PackedFloat32Array, t: Array) -> float:
	var a: Vector2 = _p(n, int(t[0])) - _p(n, int(t[1]))
	var b: Vector2 = _p(n, int(t[2])) - _p(n, int(t[1]))
	if a.length() < 1e-5 or b.length() < 1e-5:
		return NAN
	var inner: float = rad_to_deg(a.angle_to(b))
	inner = absf(inner)
	match joint:
		"shoulder":
			return inner
		"ankle":
			return 90.0 - inner
	return 180.0 - inner


## The six lines (1 yang, 0 yin, -1 unseen) and the mask (unseen lines read yin).
static func lines(n: PackedFloat32Array) -> Dictionary:
	var out: Array = []
	var mask: int = 0
	if n.size() != 33 * 4:
		return {"lines": [-1, -1, -1, -1, -1, -1], "mask": 0, "seen": 0}
	var seen: int = 0
	for i in range(6):
		var j: String = JOINT_OF_LINE[i]
		var c: Array = CORNER_DEG[j]
		var mid: float = (float(c[0]) + float(c[1])) / 2.0
		var yang_up: bool = float(c[1]) > float(c[0])
		var votes: int = 0
		var n_seen: int = 0
		for t: Array in TRIPLES[j]:
			if not _ok(n, t):
				continue
			var d: float = degrees(j, n, t)
			if is_nan(d):
				continue
			n_seen += 1
			votes += 1 if ((d > mid) == yang_up) else 0
		if n_seen == 0:
			out.append(-1)
			continue
		seen += 1
		var yang: bool = votes * 2 >= n_seen
		out.append(1 if yang else 0)
		if yang:
			mask |= 1 << i
	return {"lines": out, "mask": mask, "seen": seen}


## The sign of a held pose: the most common mask over its rows of landmarks.
static func sign_of(poses: Array) -> int:
	var count: Dictionary = {}
	for n: PackedFloat32Array in poses:
		var r: Dictionary = lines(n)
		if int(r.seen) >= 3:
			count[int(r.mask)] = int(count.get(int(r.mask), 0)) + 1
	var best: int = -1
	for k: int in count:
		if best < 0 or int(count[k]) > int(count[best]):
			best = k
	return best
