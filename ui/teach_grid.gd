extends RefCounted
## (gd6, owner-approved Teach redesign) THE ONE VISION GRID: every cell Teach shows (look,
## find, gallery, anchor) sits on one flat-top hexagonal lattice in axial (q, r), the same
## lattice as ui/hex_grid.gd:  x = 1.5 s q,  y = s sqrt(3) (r + q / 2).
## Cells fill outward in rings (cell 0 = the centre, ring n holds 6 n), so the grid grows
## like a honeycomb and no two cells ever share a centre. Pan and zoom are bounded so the
## grid can never leave the disc: the pan reach is the grid's extent (times zoom) minus the
## disc radius, never below zero.

## Zoom steps a pinch walks (out = one step bigger, in = one step smaller).
const ZOOMS: Array[float] = [1.0, 1.5, 2.25]

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1),
	Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]


## Axial coordinate of cell k (ring spiral).
static func axial(k: int) -> Vector2i:
	if k <= 0:
		return Vector2i.ZERO
	var n: int = 1
	var first: int = 1
	while k >= first + 6 * n:
		first += 6 * n
		n += 1
	var at: Vector2i = DIRS[4] * n
	var left: int = k - first
	for i in range(6):
		for _j in range(n):
			if left == 0:
				return at
			at += DIRS[i]
			left -= 1
	return at


## Hex distance of an axial coordinate from the centre (its ring).
static func ring(qr: Vector2i) -> int:
	return (absi(qr.x) + absi(qr.y) + absi(qr.x + qr.y)) / 2


## Pixel centre of axial (q, r) for side `side`.
static func center(qr: Vector2i, side: float) -> Vector2:
	return Vector2(1.5 * side * float(qr.x), side * sqrt(3.0) * (float(qr.y) + float(qr.x) / 2.0))


## n cells: [{k, q, r, at}].
static func layout(n: int, side: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for k in range(maxi(0, n)):
		var qr: Vector2i = axial(k)
		out.append({"k": k, "q": qr.x, "r": qr.y, "at": center(qr, side)})
	return out


## The farthest corner of n cells from the centre.
static func extent(n: int, side: float) -> float:
	var far: float = 0.0
	for c: Dictionary in layout(n, side):
		far = maxf(far, Vector2(c["at"]).length() + side)
	return far


## How far the grid may be panned (px): zero while it fits inside the disc.
static func pan_limit(n: int, side: float, zoom: float, view_radius: float) -> float:
	return maxf(0.0, extent(n, side) * zoom - view_radius)


## The offset kept within the pan limit (a disc of that radius).
static func clamp_pan(offset: Vector2, n: int, side: float, zoom: float, view_radius: float) -> Vector2:
	var lim: float = pan_limit(n, side, zoom, view_radius)
	return offset.limit_length(lim)


## The next zoom for a pinch "out" (bigger) or "in" (smaller), held to ZOOMS.
static func step_zoom(zoom: float, dir: String) -> float:
	var i: int = 0
	for k in range(ZOOMS.size()):
		if absf(ZOOMS[k] - zoom) < 0.01:
			i = k
	i = clampi(i + (1 if dir == "out" else -1 if dir == "in" else 0), 0, ZOOMS.size() - 1)
	return ZOOMS[i]
