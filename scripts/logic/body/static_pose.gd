extends RefCounted
## (b204, owner: "body gestures are not learned, always not detected pose") A HELD STANCE, NOT A
## MOVE. The sign poses are static stances (kung fu: hold about one second); the old capture waited
## for movement and refused a still body ("nothing moved"). This one catches STILLNESS:
##   in view   the shoulders and the hips seen (MediaPipe visibility >= VIS), MIN_SEEN joints in all;
##             else nothing is caught ("away")
##   stable    the skeleton, centred on the hips and scaled by the torso (SignPoses.normalise), keeps
##             its mean joint spread under STILL over the last HOLD_MS ("holding" fills 0..1)
##   caught    one held frame: the mean of the raw frames over the hold. Then REST_MS before the next
## Pure: landmark frames 33 x (x, y, z, vis) and times in, states out.

const SignPoses := preload("res://scripts/logic/body/sign_poses.gd")

const HOLD_MS: int = 1000
const REST_MS: int = 1200
## Mean joint distance to the hold's mean, in torso lengths (normalised units).
const STILL: float = 0.06
const VIS: float = 0.5
const MIN_SEEN: int = 20
const CORE: PackedInt32Array = [11, 12, 23, 24]

var _frames: Array = []   # [{t, z, raw}]
var _rest_until: int = -1


static func in_view(n: PackedFloat32Array) -> bool:
	if n.size() != 33 * 4:
		return false
	for j in CORE:
		if n[j * 4 + 3] < VIS:
			return false
	var seen: int = 0
	for j in range(33):
		if n[j * 4 + 3] >= VIS:
			seen += 1
	return seen >= MIN_SEEN


## The mean joint spread of normalised frames around their mean.
static func spread(zs: Array) -> float:
	if zs.size() < 2:
		return INF
	var k: int = (zs[0] as PackedFloat32Array).size()
	var mean := PackedFloat32Array()
	mean.resize(k)
	mean.fill(0.0)
	for z: PackedFloat32Array in zs:
		for i in k:
			mean[i] += z[i] / float(zs.size())
	var tot: float = 0.0
	for z: PackedFloat32Array in zs:
		tot += SignPoses.distance(z, Array(mean))
	return tot / float(zs.size())


func reset() -> void:
	_frames.clear()
	_rest_until = -1


## One frame at `now_ms`: {phase: away|resting|moving|holding|caught, hold: 0..1, spread, pose}.
## `pose` (the mean raw frame of the hold) only on "caught".
func feed(n: PackedFloat32Array, now_ms: int) -> Dictionary:
	if not in_view(n):
		_frames.clear()
		return {"phase": "away", "hold": 0.0, "spread": INF}
	if _rest_until >= 0 and now_ms < _rest_until:
		_frames.clear()
		return {"phase": "resting", "hold": 0.0, "spread": INF}
	_frames.append({"t": now_ms, "z": SignPoses.normalise(n), "raw": n})
	while _frames.size() > 2 and now_ms - int(_frames[0].t) > HOLD_MS:
		_frames.pop_front()
	var zs: Array = _frames.map(func(f: Dictionary) -> PackedFloat32Array: return f.z)
	var sp: float = spread(zs)
	if sp > STILL:
		# the body moved: the hold starts again from this frame
		_frames = [_frames[-1]]
		return {"phase": "moving", "hold": 0.0, "spread": sp}
	var span: int = now_ms - int(_frames[0].t)
	var frac: float = clampf(float(span) / float(HOLD_MS), 0.0, 1.0)
	if span < HOLD_MS - 50:
		return {"phase": "holding", "hold": frac, "spread": sp}
	var mean := PackedFloat32Array()
	mean.resize(33 * 4)
	mean.fill(0.0)
	for f: Dictionary in _frames:
		var raw: PackedFloat32Array = f.raw
		for i in raw.size():
			mean[i] += raw[i] / float(_frames.size())
	_frames.clear()
	_rest_until = now_ms + REST_MS
	return {"phase": "caught", "hold": 1.0, "spread": sp, "pose": mean}
