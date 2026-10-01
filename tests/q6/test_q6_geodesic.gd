extends SceneTree
## OWN TEST (s5 ring): the two contract methods marked NEW in
## sdlc/hexy/design/contracts.json (Q6 corner), implemented in
## scripts/logic/q6/q6_lattice.gd from sdlc/hexy/design/q6.json:
##   Q6.geodesic(X, H) -> line list, ascending, length = distance
##   Q6.becoming(X, moving) -> X ^ moving
## Checked over all 64 x 64 pairs: the walk is a real path on Q6 (one line
## per step), ends at H, has length popcount(X ^ H), and is the same list
## under the cube's symmetries that preserve line order (complement and any
## common XOR); under reverse the line set is mirrored.

const Lattice = preload("res://scripts/logic/q6/q6_lattice.gd")

var failed: bool = false


func _initialize() -> void:
	var walks_ok: bool = true
	var lengths_ok: bool = true
	var ascending_ok: bool = true
	var xor_ok: bool = true
	var reverse_ok: bool = true
	for x in range(64):
		for h in range(64):
			var g: Array[int] = Lattice.geodesic(x, h)
			if g.size() != Lattice.popcount(x ^ h):
				lengths_ok = false
			var at: int = x
			var prev: int = 0
			for line in g:
				if line <= prev or line < 1 or line > 6:
					ascending_ok = false
				prev = line
				var nxt: int = at ^ (1 << (line - 1))
				if Lattice.popcount(at ^ nxt) != 1:
					walks_ok = false
				at = nxt
			if at != h:
				walks_ok = false
			# Any common XOR (complement is g = 63) keeps the list.
			for gx in [63, 21, 5]:
				if Lattice.geodesic(x ^ gx, h ^ gx) != g:
					xor_ok = false
			# Reverse turns line i into 7 - i.
			var mirrored: Array[int] = []
			for line in g:
				mirrored.append(7 - line)
			mirrored.sort()
			if Lattice.geodesic(Lattice.reverse(x), Lattice.reverse(h)) != mirrored:
				reverse_ok = false
	check(lengths_ok, "geodesic length = Hamming distance for all 4096 pairs")
	check(walks_ok, "each step flips one line (a Q6 edge) and the walk ends at H")
	check(ascending_ok, "lines are 1..6, strictly ascending")
	check(xor_ok, "geodesic is invariant under complement and common XOR")
	check(reverse_ok, "geodesic under reverse is the mirrored line set")
	check(Lattice.geodesic(5, 5).is_empty(), "X = H: the empty walk")
	check(Lattice.geodesic(0, 63) == [1, 2, 3, 4, 5, 6], "Field to Force: all six lines, bottom first")
	check(Lattice.geodesic(0b000001, 0b100000) == [1, 6], "line 1 = bit 0 (q6.json bitOrder)")

	var becoming_ok: bool = true
	for x in range(64):
		for m in range(64):
			if Lattice.becoming(x, m) != (x ^ m):
				becoming_ok = false
	check(becoming_ok, "becoming(X, moving) = X ^ moving for all 4096 pairs")
	check(Lattice.becoming(31, 0) == 31, "no moving line: X becomes itself")
	check(Lattice.becoming(31, 1) == 30, "moving line 1 flips the bottom line")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
