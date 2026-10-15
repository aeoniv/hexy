extends RefCounted
## (cl2, test_layers) the ui keeps to ui: the honeycomb is frame_geometry\'s.
const Frame = preload("res://ui/frame_geometry.gd")
## THE ONE HONEYCOMB (sh1, v8 wireframe): every hexagonal face (Teach, Learn,
## Share's doors, Settings, Connect's acts) lays its cells out here, and only
## here. Flat-top hexagons edge to edge, no gaps, axial (q, r):
##     x = 1.5 s q,   y = s sqrt(3) (r + q / 2)
## which is ui/frame_geometry.gd honeycomb_cell (its unit grid has side 20:
## x = 30 q, y = 20 sqrt(3) (r + q / 2)) at scale s / 20 -- one scale, one grid.
## Cell 0 is the centre; ring n holds 6 n cells; rings 0..2 make the 19 cells.
## A hex cell belongs to this honeycomb or it does not exist.
const UNIT_SIDE: float = 20.0


## Cells in rings 0..rings: 1 + 3 n (n + 1) (1, 7, 19).
static func count(rings: int) -> int:
	return 1 + 3 * rings * (rings + 1)


## Centre of cell k for hexagons of side `side`, relative to the honeycomb's centre.
static func point(k: int, side: float) -> Vector2:
	return Frame.honeycomb_point(k, side / UNIT_SIDE)


## The ring cell k lies on (0 for the centre).
static func ring_of(k: int) -> int:
	return Frame.honeycomb_shell(k)


## Cell k's place along its ring, 0 .. 6 n - 1 (0 for the centre).
static func index_in_ring(k: int) -> int:
	return int(Frame.honeycomb_cell(k).get("position", 0))


## The side that makes ring `rings`' farthest corner touch a circle of
## `radius` (measured on the unit grid: sqrt(7) s for one ring, sqrt(19) s for two).
static func side_to_touch(radius: float, rings: int) -> float:
	var far: float = 0.0
	for k in range(count(rings)):
		for p: Vector2 in hexagon(point(k, 1.0), 1.0):
			far = maxf(far, p.length())
	return radius / far


## The flat-top hexagon of cell k (side = circumradius).
static func hexagon(centre: Vector2, side: float) -> PackedVector2Array:
	return Frame.hexagon_points(centre, side, true)


## Every cell of rings 0..rings: {k, ring, i, at}.
static func cells(rings: int, side: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in range(count(rings)):
		out.append({"k": k, "ring": ring_of(k), "i": index_in_ring(k), "at": point(k, side)})
	return out


## The pairs of cells that share an edge (centres s sqrt(3) apart).
static func touching(rings: int, side: float) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var n: int = count(rings)
	var pitch: float = side * sqrt(3.0)
	for a in range(n):
		for b in range(a + 1, n):
			if absf(point(a, side).distance_to(point(b, side)) - pitch) < 0.01 * side:
				out.append(Vector2i(a, b))
	return out
