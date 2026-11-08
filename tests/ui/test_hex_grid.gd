extends SceneTree
## (sh1) The one honeycomb (ui/hex_grid.gd), the Gray wedge order and the vector equilibrium glyph.
const HexGrid = preload("res://ui/hex_grid.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const Wedge = preload("res://scripts/logic/q6/wedge_trigram.gd")
const Ico = preload("res://ui/ico_glyph.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	check(HexGrid.count(0) == 1 and HexGrid.count(1) == 7 and HexGrid.count(2) == 19, "rings 0..2 hold 1, 7, 19 cells")
	for s in [10.0, 44.0]:
		# flat-top axial: x = 1.5 s q, y = s sqrt(3) (r + q / 2); the six neighbours of the centre
		var ok: bool = true
		for k in range(1, 7):
			ok = ok and absf(HexGrid.point(k, s).length() - s * sqrt(3.0)) < 0.001
		check(ok, "ring 1 at pitch s sqrt(3) for s %d" % s)
		var ring: Array = []
		for k in range(1, 7):
			ring.append(HexGrid.point(k, s))
		var axial: bool = ring.has(Vector2(1.5 * s, s * sqrt(3.0) / 2.0)) or ring.any(func(p): return p.distance_to(Vector2(1.5 * s, s * sqrt(3.0) / 2.0)) < 0.001)
		check(axial, "cell (q 1, r 0) at (1.5 s, s sqrt(3) / 2) for s %d" % s)
		check(HexGrid.touching(2, s).size() == 42, "19 cells share 42 edges, no gaps, s %d" % s)
		var far: float = 0.0
		var side: float = HexGrid.side_to_touch(100.0, 2)
		for c: Dictionary in HexGrid.cells(2, side):
			for p: Vector2 in HexGrid.hexagon(c["at"], side):
				far = maxf(far, p.length())
		check(absf(far - 100.0) < 0.001, "ring 2's outer corners touch the circle")
	var same: bool = true
	for k in range(19):
		same = same and HexGrid.point(k, 20.0).is_equal_approx(Geo.honeycomb_point(k, 1.0))
	check(same, "one grid with frame_geometry.honeycomb_point")
	var shells: Array = []
	for k in range(19):
		shells.append(HexGrid.ring_of(k))
	check(shells.count(0) == 1 and shells.count(1) == 6 and shells.count(2) == 12, "ring_of splits 1 + 6 + 12")
	# Gray order of the wedges
	check(Wedge.TRIGRAM == [0, 1, 3, 2, 6, 7, 5, 4], "wedge -> trigram is the Gray order [0,1,3,2,6,7,5,4]")
	var one: bool = true
	for i in range(8):
		var x: int = Wedge.TRIGRAM[i] ^ Wedge.TRIGRAM[(i + 1) % 8]
		one = one and (x != 0 and (x & (x - 1)) == 0)
	check(one, "one wedge step = one changing line, around the ring")
	check(Wedge.TRIGRAM[0] == 0, "wedge 0 = Kun")
	# vector equilibrium glyph
	var g: Dictionary = Ico.parts(Vector2.ZERO, 10.0)
	check(g["tips"].size() == 12 and g["struts"].size() == 6 and g["cords"].size() == 24, "glyph: 12 tips, 6 struts, 24 cords")
	check(Ico.lines_of(0b000101, 1) == [1, 2, 1, 0, 0, 0], "glyph lines from bits, the moving one = 2")
	var yin: Array = Ico.strut_ends(g["struts"][0], 0)
	var yang: Array = Ico.strut_ends(g["struts"][0], 1)
	check(yin[0].distance_to(yin[1]) < yang[0].distance_to(yang[1]), "yin strut shorter than yang")
	quit(1 if failed else 0)
