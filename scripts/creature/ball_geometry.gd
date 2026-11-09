class_name BallGeometry
extends RefCounted
## THE SIX-STRUT SHELL, AS NUMBERS. Pure functions, no scene, no physics.
##
## Six struts pivot at their midpoints on six hub points, one pair per axis,
## each pair offset along a third axis by U. Twelve tips. At rest every tip is
## exactly 2U from its four neighbours, which is the vector-equilibrium
## condition: the 24 cords all share one length. The rest shape is the
## icosahedron of the classic six-strut tensegrity, and the golden ratio
## between half-length H and offset U is what makes the cords come out equal.
##
## Strut i carries hexagram line i+1. Yang = extended by `ext`, yin = retracted.
## `fold` swings every strut toward the hub (0 open, 1 flat on the bumper).
##
## Units are millimetres of the real shell; the skin scales them to pixels.
## Mirrored from ix64-hexeract/sim/ball/ball_geometry.gd, where it is pinned by
## tests/ball_smoke.gd. Change it there first.

const PHI := 1.618033988749895
## Pivot offset from the hub centre, mm.
const U := 45.0
## Strut half-length at rest, mm. H = PHI * U is what makes every cord 2U.
const H := PHI * U
## Rest cord length, mm.
const CORD := 2.0 * U

## [pivot axis, strut direction] per strut. Pairs share a direction and sit on
## opposite sides of the hub.
const STRUTS := [
	[Vector3(0, 1, 0), Vector3(0, 0, 1)],
	[Vector3(0, -1, 0), Vector3(0, 0, 1)],
	[Vector3(0, 0, 1), Vector3(1, 0, 0)],
	[Vector3(0, 0, -1), Vector3(1, 0, 0)],
	[Vector3(1, 0, 0), Vector3(0, 1, 0)],
	[Vector3(-1, 0, 0), Vector3(0, 1, 0)],
]

static var _cords: Array = []


## Twelve tip positions, strut i at indices 2i and 2i+1.
static func tips(bits: int, ext: float = 15.0, fold: float = 0.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	out.resize(12)
	for i in 6:
		var p: Vector3 = STRUTS[i][0]
		var d: Vector3 = STRUTS[i][1]
		var centre := p * U
		var dir := d.rotated(p, fold * PI * 0.5)
		var yang := ((bits >> i) & 1) == 1
		var half := H + (ext if yang else -ext) * 0.5
		out[2 * i] = centre + dir * half
		out[2 * i + 1] = centre - dir * half
	return out


## The 24 cords as [a, b] tip index pairs. The twelve rest tips are a regular
## icosahedron, thirty edges of length 2U. Six of those join the ends of the
## two struts of a pair, and the classic six-strut tensegrity leaves exactly
## those six out: every tip then holds four cords. Computed once at rest, then
## fixed, because a cord does not re-pick its ends when the struts move.
static func cords() -> Array:
	if _cords.is_empty():
		var rest := tips(0b111111, 0.0, 0.0)
		for a in 12:
			for b in range(a + 1, 12):
				if (a / 2) / 2 == (b / 2) / 2:
					continue  # same strut pair
				if absf(rest[a].distance_to(rest[b]) - CORD) < 1.0:
					_cords.append([a, b])
	return _cords


## Strain of each cord for a tip set: (length - rest) / rest. Positive is
## taut, negative is slack. What the skin brightens.
static func strains(t: PackedVector3Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for c in cords():
		out.append((t[c[0]].distance_to(t[c[1]]) - CORD) / CORD)
	return out
