extends RefCounted
## (b205 A2, mock v7) THE SHELL'S RING: one true hexagonal ring of cells around the cube's
## disc, the same on every face. Axial ring k = RING of a flat-top lattice (6 RING = 42 cells),
## centres  x = 1.5 s q,  y = s sqrt(3) (r + q / 2)  (hex_grid.gd's own lattice), ordered
## clockwise from the top (mock7.html LAT). A cell is drawn only when something fills it; the
## empty ones stay as faint outlines. Pure geometry: no node, no model.
const HexGrid = preload("res://ui/hex_grid.gd")

const RING: int = 7
const COUNT: int = 6 * RING
const SQRT3: float = 1.7320508075688772
## The six axial steps around a ring.
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]


## The cell side for a ring whose farthest corner touches a circle of radius `shell`:
## the corner cells' centres sit RING sqrt(3) s out, one side s more to their tips.
static func side_for(shell: float) -> float:
	return maxf(0.0, shell / (float(RING) * SQRT3 + 1.0))


## The cube's disc inside the ring: the nearest cells' centres are 1.5 RING s out (an edge's
## middle of the big hexagon), less one side to their inner edge, less `gap`.
static func disc_for(shell: float, gap: float) -> float:
	var s: float = side_for(shell)
	return maxf(0.0, (1.5 * float(RING) - 1.0) * s - gap)


## The 42 centres relative to the disc's centre, clockwise from the top.
static func centres(side: float) -> Array[Vector2]:
	var raw: Array = []
	var q: int = -RING
	var r: int = RING
	for d in range(6):
		for _k in range(RING):
			var p: Vector2 = Vector2(1.5 * side * float(q), side * SQRT3 * (float(r) + float(q) / 2.0))
			raw.append([fposmod(rad_to_deg(atan2(p.x, -p.y)), 360.0), p])
			q += DIRS[d].x
			r += DIRS[d].y
	raw.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var out: Array[Vector2] = []
	for e: Array in raw:
		out.append(e[1])
	return out


## Cell i's hexagon (flat-top, drawn a hair inside its side so neighbours keep a seam).
static func hexagon(c: Vector2, side: float) -> PackedVector2Array:
	return HexGrid.hexagon(c, side * 0.9)


## The cell under `p` (relative to the disc's centre), -1 none.
static func cell_at(p: Vector2, side: float) -> int:
	if side <= 0.0:
		return -1
	var cs: Array[Vector2] = centres(side)
	for i in range(cs.size()):
		if p.distance_to(cs[i]) <= side * 0.9:
			return i
	return -1
