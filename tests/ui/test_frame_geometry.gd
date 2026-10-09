extends SceneTree
## THE FRAME'S GEOMETRY (wire-k, ui/frame_geometry.gd), against the console's
## numbers (apps/hive .../design/ring.test.ts, seats.test.ts, the honeycomb and
## layout tests of interface.test.ts), at 412 x 840 and 360 x 740:
##   placer    place_cell of ring.test.ts, refused for count < 1
##   layout    r, needs, hours, creature, inner, size, depth; the gaps the
##             console asserts; the chord's sweep; the content disc clears every
##             seat; the rings overlap neither each other, nor the dials, nor
##             the chat band
##   arcs      cell_arc, the twelve 26-degree hour arcs, the six need arcs
##   hours     the period of a time of day, the lived / present / future phases
##   seats     the order, the angles, the complements, the symmetry under a
##             turn of k seats, Heaven on top and Earth below
##   links     twelve: six arcs, six chords; trimmed 16 px at both ends
##   marks     seat_marks: 0.45 + 0.55 x margin, never lights Earth unfed
##   honeycomb the cells, the shells, the capacity, ONE scale and no overlap
##   hits      point in hexagon (flat-top / pointy-top), on a ring cell, a seat, a link

const Frame = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")

## [screen w, screen h, r, needs, hours, creature, inner, depth]
const PHONES: Array = [[412.0, 840.0, 168.0, 124.0, 196.0, 108.0, 116.0, 144.0], [360.0, 740.0, 142.0, 98.0, 170.0, 82.0, 90.0, 118.0]]

var failed: bool = false


func _initialize() -> void:
	_placer()
	_layouts()
	_arcs()
	_hours()
	_seats()
	_links()
	_marks()
	_honeycomb()
	_hits()
	_clear_of_bands()
	_face_ring()
	quit(1 if failed else 0)


func _placer() -> void:
	check(_at(Frame.place_cell(100.0, 0.0, 8), 0.0, -100.0), "place_cell(100, 0, 8) = (0, -100)")
	check(_at(Frame.place_cell(100.0, 2.0, 8), 100.0, 0.0), "place_cell(100, 2, 8) = (100, 0)")
	check(_at(Frame.place_cell(100.0, 4.0, 8), 0.0, 100.0), "place_cell(100, 4, 8) = (0, 100)")
	check(_at(Frame.place_cell(100.0, 8.0, 8), 0.0, -100.0), "place_cell(100, 8, 8) = (0, -100): a full turn")
	check(_at(Frame.place_cell(100.0, 0.0, 6, 210.0 + 90.0), -86.6, -50.0), "place_cell(100, 0, 6, 300) = (-86.6, -50): the add-on angle 210")
	check(_at(Frame.place_cell(100.0, 0.0, 6, 150.0 + 90.0), -86.6, 50.0), "place_cell(100, 0, 6, 240) = (-86.6, 50): the add-on angle 150")
	check(Frame.polar(100.0, 90.0) == Vector2(100.0, 0.0) and Frame.polar(100.0, 180.0) == Vector2(0.0, 100.0), "a cardinal angle is exact")
	check(not is_finite(Frame.place_cell(100.0, 0.0, 0).x), "count 0 is refused (Vector2.INF)")
	check(not is_finite(Frame.place_cell(NAN, 0.0, 8).x) and not is_finite(Frame.place_cell(100.0, INF, 8).x), "a value that is not finite is refused")


func _layouts() -> void:
	for p: Array in PHONES:
		var w: float = p[0]
		var h: float = p[1]
		var tag: String = "%d x %d" % [int(w), int(h)]
		var sl: Dictionary = Frame.screen_layout(w, h)
		var scene: Rect2 = sl["scene"]
		check(scene == Rect2(1.0, 1.0 + Frame.DIALS_BAND, w - 2.0, h - 2.0 - Frame.DIALS_BAND - Frame.CHAT_BAND), "%s: the scene is the screen less the border and the bands (%s)" % [tag, str(scene)])
		var l: Dictionary = Frame.ring_layout(w - 2.0, h - 2.0 - Frame.DIALS_BAND - Frame.CHAT_BAND)
		check(float(sl["r"]) == float(l["r"]) and float(sl["inner"]) == float(l["inner"]), "%s: screen_layout is ring_layout of the scene" % tag)
		check(l["r"] == p[2] and l["needs"] == p[3] and l["hours"] == p[4] and l["creature"] == p[5],
			"%s: parts %d, needs %d, hours %d, creature %d" % [tag, p[2], p[3], p[4], p[5]])
		check(l["inner"] == p[6] and l["size"] == 2.0 * p[6] and l["depth"] == p[7], "%s: content disc %d (size %d), chord depth %d" % [tag, p[6], 2 * p[6], p[7]])
		check(is_equal_approx(sl["centre"].x, w / 2.0) and is_equal_approx(sl["centre"].y, 1.0 + Frame.DIALS_BAND + (h - 2.0 - Frame.DIALS_BAND - Frame.CHAT_BAND) / 2.0), "%s: the rings' centre is the scene's" % tag)
		check(float(l["needs"]) - 2.0 - float(l["creature"]) == 14.0, "%s: needs - 2 - creature = 14" % tag)
		check(float(l["depth"]) - 5.0 - (float(l["needs"]) + 2.0) == 13.0, "%s: depth - 5 - (needs + 2) = 13" % tag)
		check(float(l["hours"]) - 1.5 - (float(l["r"]) + 20.0) == 6.5, "%s: hours - 1.5 - (r + 20) = 6.5" % tag)
		check((w - 2.0) / 2.0 - float(l["hours"]) - 1.5 == 7.5, "%s: (w - 2) / 2 - hours - 1.5 = 7.5" % tag)
		check(float(l["needs"]) - 2.0 - float(l["inner"]) == 6.0, "%s: needs - 2 - inner = 6" % tag)
		var lens: Dictionary = Frame.lens_of(l["r"], l["depth"], 135.0)
		var ok: bool = true
		var psi: float = -67.5
		while psi <= 67.5:
			ok = ok and Frame.lens_radius(lens, psi) - 5.0 > float(l["needs"]) + 2.0 and Frame.lens_radius(lens, psi) > float(l["inner"])
			psi += 0.5
		check(ok, "%s: the chord's every point clears the needs ring and the content disc" % tag)
		check(is_equal_approx(Frame.lens_radius(lens, 0.0), l["depth"]) and is_equal_approx(Frame.lens_radius(lens, 67.5), l["r"]),
			"%s: a chord meets the ring at both seats and is deepest halfway" % tag)
		check(float(l["r"]) - Frame.lens_radius(lens, 22.5) > 13.0 + 4.0, "%s: it passes inside the two seats it skips by more than 17" % tag)
		var clear: bool = true
		for i in range(8):
			clear = clear and Frame.polar(l["r"], 45.0 * i).length() - float(l["inner"]) >= float(l["node_px"]) / 2.0
		check(clear, "%s: the content disc reaches no seat (40 px targets)" % tag)
		check(float(l["r"]) + float(l["node_px"]) / 2.0 <= minf(w - 2.0, h - 266.0) / 2.0, "%s: the seats' targets stay inside the scene" % tag)
	for s: Array in [[412.0, 536.0], [360.0, 476.0], [410.0, 530.0]]:
		var l2: Dictionary = Frame.ring_layout(s[0], s[1])
		check(l2["size"] == 2.0 * l2["inner"] and absf(float(l2["size"]) - (minf(s[0], s[1]) - 178.0)) <= 2.0,
			"scene %d x %d: size %d is the short side less 178 (within 2)" % [int(s[0]), int(s[1]), int(l2["size"])])
	check(float(Frame.ring_layout(410.0, 504.0)["size"]) >= 232.0 and float(Frame.ring_layout(358.0, 476.0)["size"]) >= 180.0,
		"the content is about half again the old square box: >= 232 and >= 180")
	check(Frame.ring_layout(0.0, 500.0).is_empty() and Frame.ring_layout(NAN, 500.0).is_empty() and Frame.screen_layout(100.0, 200.0).is_empty(),
		"an unusable scene gives no layout")
	var a: Dictionary = Frame.ring_layout(410.0, 574.0)
	a["r"] = 1.0
	check(float(Frame.ring_layout(410.0, 574.0)["r"]) == 168.0, "a caller's change never reaches the cached layout")
	check(float(Frame.ring_layout(410.0, 574.0, 50.0)["r"]) == 163.0, "the node size is a parameter (r = hours - node / 2 - 8)")


func _arcs() -> void:
	var arc: PackedVector2Array = Frame.cell_arc(100.0, 0.0, 6, 300.0, 0.5, 10.0)
	check(_at(arc[0], -99.62, -8.72) and _at(arc[arc.size() - 1], -86.6, -50.0), "cell_arc(100, 0, 6, 300, .5, 10) runs from (-99.62, -8.72) to (-86.6, -50)")
	check(_steps_ok(arc, 100.0), "its points all lie on the ring and no step is longer than 3 px")
	check(Frame.cell_arc(100.0, 0.0, 6, 300.0, 0.0, 10.0).is_empty() and Frame.cell_arc(100.0, 0.0, 6, 0.0, NAN).is_empty(), "no fraction, nothing to draw")
	check(Frame.cell_arc(100.0, 0.0, 6, 0.0, 7.0, 10.0).size() == Frame.cell_arc(100.0, 0.0, 6, 0.0, 1.0, 10.0).size(), "a fraction over 1 is 1")
	var turns: bool = true
	var apart: bool = true
	for k in range(12):
		var centre: float = Frame.hour_center_angle(k)
		var pts: PackedVector2Array = Frame.hour_arc(100.0, k)
		turns = turns and _at(pts[0], Frame.place_cell(100.0, 0.0, 12, centre - 13.0).x, Frame.place_cell(100.0, 0.0, 12, centre - 13.0).y) \
			and _at(pts[pts.size() - 1], Frame.place_cell(100.0, 0.0, 12, centre + 13.0).x, Frame.place_cell(100.0, 0.0, 12, centre + 13.0).y) \
			and absf(rad_to_deg(pts[0].angle_to(pts[pts.size() - 1])) - 26.0) < 0.01 and _steps_ok(pts, 100.0)
		apart = apart and is_equal_approx(fposmod(Frame.hour_center_angle(k + 1) - centre + 360.0, 360.0), 30.0)
	check(turns, "twelve distinct arcs, each 26 degrees centred on its period, starting 13 degrees before it")
	check(apart, "consecutive hour centres differ by 30")
	var need_ok: bool = true
	for i in range(6):
		var half: PackedVector2Array = Frame.cell_arc(100.0, 0.0, 6, Frame.need_angle(i), 0.5, 10.0)
		need_ok = need_ok and absf(rad_to_deg(half[0].angle_to(half[half.size() - 1])) - 25.0) < 0.01
		var full: PackedVector2Array = Frame.cell_arc(100.0, 0.0, 6, Frame.need_angle(i), 1.0, 10.0)
		var mid: Vector2 = Frame.polar(100.0, Frame.need_angle(i))
		need_ok = need_ok and absf(rad_to_deg(full[0].angle_to(full[full.size() - 1])) - 50.0) < 0.01 and absf(rad_to_deg(full[0].angle_to(mid)) - 25.0) < 0.01
	check(need_ok, "a need arc is 50 degrees (a 10 degree gap) and a level fills it clockwise from its start")
	var centres: Array = []
	for i in range(6):
		centres.append(Frame.need_angle(i))
	check(centres == [300.0, 240.0, 180.0, 120.0, 60.0, 0.0], "lines 1..6 are centred on 300, 240, 180, 120, 60, 0 (the add-on angles 210 .. 270 plus 90)")


func _hours() -> void:
	for c: Array in [[22, 59, 59, 11], [23, 0, 0, 0], [0, 59, 59, 0], [1, 0, 0, 1], [12, 0, 0, 6], [13, 25, 0, 7]]:
		var secs: float = float(c[0] * 3600 + c[1] * 60 + c[2])
		check(Frame.hour_period(secs) == c[3], "%02d:%02d:%02d is period %d" % [c[0], c[1], c[2], c[3]])
	for c: Array in [[1, 1], [13, 7], [23, 0]]:
		var phases: Array[String] = Frame.hour_phases(float(c[0] * 3600))
		check(phases.count("present") == 1 and phases[c[1]] == "present" and phases.count("lived") == c[1] and phases.count("future") == 11 - c[1],
			"at %02d:00 exactly one period is present, period %d, with %d lived" % [c[0], c[1], c[1]])
	check(Frame.hour_period(59.0 * 60.0 + 50.0) == 0 and Frame.hour_period(59.0 * 60.0 + 80.0) == 1, "at 00:59:50 period 0 is present, 30 s later period 1")
	check(Frame.hour_period(-1.0) == 0 and Frame.hour_period(90000.0) == 1 and Frame.hour_period(NAN) == -1 and Frame.hour_phase(NAN, 0) == "",
		"a time outside the day wraps; a value that is not finite is no period")
	var centres: Array = []
	for k in [0, 3, 6, 7, 9]:
		centres.append(Frame.hour_center_angle(k))
	check(centres == [180.0, 270.0, 0.0, 30.0, 90.0], "periods 0, 3, 6, 7, 9 are centred on 180, 270, 0, 30, 90")
	check(_at(Frame.polar(100.0, Frame.hour_center_angle(0)), 0.0, 100.0) and _at(Frame.polar(100.0, Frame.hour_center_angle(6)), 0.0, -100.0),
		"midnight is below the centre, noon above")


func _seats() -> void:
	check(Frame.SEAT_ORDER == [7, 6, 2, 4, 0, 1, 5, 3], "the seats clockwise from the top: 7, 6, 2, 4, 0, 1, 5, 3")
	var names: Array = []
	for s in Frame.SEAT_ORDER:
		names.append(Frame.SEAT_NAMES[s])
	check(names == ["Heaven", "Wind", "Water", "Mountain", "Earth", "Thunder", "Fire", "Lake"], "Earlier Heaven: Heaven, Wind, Water, Mountain, Earth, Thunder, Fire, Lake")
	var angles: Array = []
	for s in Frame.SEAT_ORDER:
		angles.append(Frame.seat_angle(s))
	check(angles == [0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0], "their angles are 0, 45, ... 315")
	check(Frame.seat_angle(7) == 0.0 and Frame.seat_angle(0) == 180.0 and is_nan(Frame.seat_angle(8)) and is_nan(Frame.seat_angle(-1)), "Heaven at 0, Earth at 180, a bad seat is NaN")
	var comp: bool = true
	for i in range(4):
		comp = comp and (int(Frame.SEAT_ORDER[i]) ^ int(Frame.SEAT_ORDER[i + 4])) == 7
		comp = comp and Frame.seat_point(Frame.SEAT_ORDER[i], 100.0).distance_to(-Frame.seat_point(Frame.SEAT_ORDER[i + 4], 100.0)) < 1e-3
	check(comp, "opposite seats are complements (xor 7) and sit opposite each other")
	var one: int = 0
	for i in range(8):
		var x: int = int(Frame.SEAT_ORDER[i]) ^ int(Frame.SEAT_ORDER[(i + 1) % 8])
		one += 1 if x == 1 or x == 2 or x == 4 else 0
	check(one == 6, "exactly 6 of the 8 neighbour pairs differ by one bit")
	check(_at(Frame.seat_point(7, 100.0), 0.0, -100.0) and Frame.seat_point(0, 100.0).y > 0.0 and _at(Frame.seat_point(0, 100.0), 0.0, 100.0), "Heaven is at (0, -100) at ring radius 100, Earth below the centre")
	var turned: bool = true
	for k in range(8):
		for i in range(8):
			var from_seat: int = Frame.SEAT_ORDER[i]
			var to_seat: int = Frame.SEAT_ORDER[(i + k) % 8]
			turned = turned and is_equal_approx(fposmod(Frame.seat_angle(to_seat) - Frame.seat_angle(from_seat), 360.0), fposmod(45.0 * k, 360.0))
			turned = turned and Frame.seat_point(to_seat, 142.0).distance_to(Frame.seat_point(from_seat, 142.0).rotated(deg_to_rad(45.0 * k))) < 1e-3
	check(turned, "turning the seats by k steps turns every angle and every point by k x 45 degrees")
	var gap: float = INF
	var radial: bool = true
	for p: Array in PHONES:
		for i in range(8):
			radial = radial and is_equal_approx(Frame.seat_point(Frame.SEAT_ORDER[i], p[2]).length(), p[2])
			gap = minf(gap, Frame.seat_point(Frame.SEAT_ORDER[i], p[2]).distance_to(Frame.seat_point(Frame.SEAT_ORDER[(i + 1) % 8], p[2])))
	check(radial and gap > 2.0 * Frame.NODE_DRAWN, "the seats lie on the ring and their circles never touch (nearest %.1f px apart)" % gap)
	check(Frame.seat_place(4) == 3 and Frame.seat_place(9) == -1, "seat_place: Mountain is the fourth, 9 is no seat")


func _links() -> void:
	var pairs: Array[Vector2i] = Frame.one_line_pairs()
	var bits_ok: bool = pairs.size() == 12
	for pr in pairs:
		var x: int = pr.x ^ pr.y
		bits_ok = bits_ok and (x == 1 or x == 2 or x == 4) and pr.x < pr.y
	check(bits_ok, "twelve pairs of seats differ in one bit (the cube's edges)")
	var links: Array[Dictionary] = Frame.seat_links()
	var arcs: int = 0
	var chords2: int = 0
	var chords3: int = 0
	var arc_pairs: bool = true
	for e in links:
		match String(e["kind"]):
			"arc":
				arcs += 1
				var ia: int = Frame.seat_place(e["a"])
				var ib: int = Frame.seat_place(e["b"])
				arc_pairs = arc_pairs and (posmod(ia - ib, 8) == 1 or posmod(ib - ia, 8) == 1) and int(e["span"]) == 1
			"chord":
				chords2 += 1 if int(e["span"]) == 2 else 0
				chords3 += 1 if int(e["span"]) == 3 else 0
	check(links.size() == 12 and arcs == 6 and arc_pairs, "the twelve links: six arcs between ring neighbours")
	check(chords2 == 4 and chords3 == 2, "and six chords across: four of two places, two of three (not all 135 degrees, as the cut map says)")
	var generic: Array[Dictionary] = Frame.ring_edges(["a", "b", "c", "d", "e", "f", "g", "h"], [["h", "a"], ["a", "c"], ["a", "e"], ["f", "a"]])
	check(generic[0]["kind"] == "arc" and generic[0]["from"] == 7 and generic[0]["span"] == 1, "ring_edges: h to a wraps the short way (from place 7, one place)")
	check(generic[1]["span"] == 2 and generic[2]["span"] == 4 and generic[3]["from"] == 5 and generic[3]["span"] == 3, "ring_edges: the short way round, 2, 4 and 3 places")
	for p: Array in PHONES:
		var l: Dictionary = Frame.ring_layout(p[0] - 2.0, p[1] - 266.0)
		var tag: String = "%d x %d" % [int(p[0]), int(p[1])]
		var ends: bool = true
		var steps: bool = true
		var on_ring: bool = true
		var outside: bool = true
		var deepest: float = INF
		var apart: bool = true
		for e in links:
			var pts: PackedVector2Array = Frame.edge_points(e, l)
			var from_c: Vector2 = Frame.polar(l["r"], Frame.ring_angle(e["from"]))
			var to_c: Vector2 = Frame.polar(l["r"], Frame.ring_angle(int(e["from"]) + int(e["span"])))
			ends = ends and pts.size() >= 3 and absf(pts[0].distance_to(from_c) - 16.0) < 0.1 and absf(pts[pts.size() - 1].distance_to(to_c) - 16.0) < 0.1
			for i in range(pts.size() - 1):
				steps = steps and pts[i].distance_to(pts[i + 1]) <= 3.01
			for q in pts:
				outside = outside and q.length() > float(l["inner"])
				if String(e["kind"]) == "arc":
					on_ring = on_ring and absf(q.length() - float(l["r"])) < 1e-3
				else:
					deepest = minf(deepest, q.length())
				for s in Frame.SEAT_ORDER:
					var c: Vector2 = Frame.seat_point(s, l["r"])
					if c.distance_to(from_c) > 0.01 and c.distance_to(to_c) > 0.01:
						apart = apart and q.distance_to(c) > Frame.NODE_DRAWN + 4.0
		check(ends, "%s: every link stops 16 px short of both its seats" % tag)
		check(steps, "%s: no step of a link is longer than 3 px" % tag)
		check(on_ring and outside and absf(deepest - float(l["depth"])) < 0.5, "%s: arcs lie on the ring, chords bow in to %d and never reach the content disc" % [tag, int(l["depth"])])
		check(apart, "%s: a link passes every seat it does not join by more than the circle and 4 px" % tag)


func _marks() -> void:
	var none: Dictionary = Frame.seat_marks(null, null)
	check(none["human"] == null and none["hexy"] == null, "no votes: both marks null")
	var vote: Callable = func(seat: int, margin: float) -> Dictionary: return {"seat": seat, "margin": margin, "present": true}
	var m: Dictionary = Frame.seat_marks(vote.call(4, 0.0), vote.call(4, 1.0))
	check(is_equal_approx(m["human"], 0.45) and is_equal_approx(m["hexy"], 1.0), "(4, margin 0) / (4, margin 1): 0.45 / 1")
	m = Frame.seat_marks(vote.call(3, 0.3), vote.call(7, 0.34))
	check(is_equal_approx(m["human"], 0.615) and is_equal_approx(m["hexy"], 0.637), "(3, .3) / (7, .34): 0.615 / 0.637")
	var cases: Array = [[0.0, 0.45], [0.5, 0.725], [1.0, 1.0], [-1.0, 0.45], [2.0, 1.0]]
	var ok: bool = true
	for c: Array in cases:
		ok = ok and is_equal_approx(float(Frame.seat_marks(vote.call(3, c[0]), null)["human"]), c[1])
	check(ok, "finite margins clamp to the drawn range")
	check(Frame.seat_marks(vote.call(3, NAN), null).human == null, "NaN margin is absent")
	var bad: Array = [{"seat": 0, "margin": 1.0}, {"seat": 0, "margin": 1.0, "present": false},
		{"seat": 0, "margin": 1.0, "present": "true"}, {"seat": 8, "margin": 1.0, "present": true},
		{"margin": 1.0, "present": true}, "seat 0", 3]
	var never: bool = true
	for b in bad:
		var both: Dictionary = Frame.seat_marks(b, null)
		var other: Dictionary = Frame.seat_marks(null, b)
		never = never and both["human"] == null and both["hexy"] == null and other["human"] == null and other["hexy"] == null
	check(never, "an absent, invalid-gate, missing or out-of-range vote lights nothing (never Earth)")


func _honeycomb() -> void:
	var c0: Dictionary = Frame.honeycomb_cell(0)
	check(c0["shell"] == 0 and c0["position"] == 0 and c0["x"] == 0.0 and c0["y"] == 0.0, "cell 0 is the centre")
	var want: Array = [[0, 1, 0], [1, 1, 1], [6, 2, 0], [7, 2, 1], [19, 3, 1]]
	var ok: bool = true
	for w: Array in want:
		var c: Dictionary = Frame.honeycomb_cell(w[0] + 1)
		ok = ok and c["shell"] == w[1] and c["position"] == w[2]
	check(ok, "the last cell of 0, 1, 6, 7, 19 add-ons sits at (shell, position) (1,0) (1,1) (2,0) (2,1) (3,1)")
	var seen: Dictionary = {}
	for k in range(37):
		var c: Dictionary = Frame.honeycomb_cell(k)
		seen["%.3f,%.3f" % [c["x"], c["y"]]] = true
	check(seen.size() == 37, "the first 37 cells are 37 distinct places")
	var shells: Array = []
	var places: Dictionary = {}
	for k in [0, 1, 6, 7, 18, 19, 36]:
		shells.append(Frame.honeycomb_shell(k))
		places["%.3f,%.3f" % [Frame.honeycomb_cell(k)["x"], Frame.honeycomb_cell(k)["y"]]] = true
	check(shells == [0, 1, 1, 2, 2, 3, 3] and places.size() == 7, "the shells of cells 0, 1, 6, 7, 18, 19, 36 are 0, 1, 1, 2, 2, 3, 3, all different places")
	check(Frame.honeycomb_cell(-1).is_empty() and not is_finite(Frame.honeycomb_point(-1).x), "a negative cell is refused")
	check(Frame.honeycomb_capacity(232.0, 1.0) == 17 and Frame.honeycomb_capacity(180.0, 1.0) == 5, "at the console's scale 1: capacity 17 for 232, 5 for 180")
	check(Frame.honeycomb_capacity(232.0) == 5 and Frame.honeycomb_capacity(180.0) == 5, "at the shared scale 1.85: 5 add-ons (+ the empty cell = shell 1) at both sizes")
	var o3: Array = [[1, 55.5, 32.04], [2, 0.0, 64.09], [6, 55.5, -32.04], [7, 111.0, 64.09], [19, 166.5, 96.13]]
	var pt_ok: bool = true
	for o: Array in o3:
		var p: Vector2 = Frame.honeycomb_point(o[0])
		pt_ok = pt_ok and absf(p.x - o[1]) < 0.01 and absf(p.y - o[2]) < 0.01
	check(pt_ok, "03's cells 1, 2, 6, 7, 19 sit at (55.5, 32.0) (0, 64.1) (55.5, -32.0) (111, 64.1) (166.5, 96.1)")
	check(absf(Frame.honeycomb_pitch() - 64.086) < 0.001, "the shared pitch is 64.09")
	var nearest: float = INF
	var neighbours: int = 0
	var pitch: float = Frame.honeycomb_pitch()
	for i in range(61):
		for j in range(i + 1, 61):
			var d: float = Frame.honeycomb_point(i).distance_to(Frame.honeycomb_point(j))
			nearest = minf(nearest, d)
	for j in range(1, 7):
		neighbours += 1 if absf(Frame.honeycomb_point(0).distance_to(Frame.honeycomb_point(j)) - pitch) < 1e-3 else 0
	check(nearest >= pitch - 1e-3 and neighbours == 6, "no two of 61 cells are closer than the pitch; the centre has six neighbours at exactly the pitch")
	# One scale for every face: the 40 x 46 cells overlap at the console's 02 scale, not at the shared one.
	var shared_gap: float = INF
	var unit_overlap: bool = false
	for i in range(19):
		for j in range(i + 1, 19):
			var a1: PackedVector2Array = Hex.shape(Frame.honeycomb_point(i), 40.0, 46.0)
			var b1: PackedVector2Array = Hex.shape(Frame.honeycomb_point(j), 40.0, 46.0)
			shared_gap = minf(shared_gap, _gap(a1, b1))
			var a0: PackedVector2Array = Hex.shape(Frame.honeycomb_point(i, 1.0), 40.0, 46.0)
			var b0: PackedVector2Array = Hex.shape(Frame.honeycomb_point(j, 1.0), 40.0, 46.0)
			unit_overlap = unit_overlap or _gap(a0, b0) < 0.0
	check(shared_gap > 4.0, "at the shared scale no two 40 x 46 cells come nearer than 4 px (nearest %.1f)" % shared_gap)
	check(unit_overlap, "at scale 1 (02's) neighbours overlap: why the larger pitch is the one scale")
	for p: Array in PHONES:
		var inner: float = p[6]
		var fits: bool = true
		for k in range(1, 7):
			for v in Hex.shape(Frame.honeycomb_point(k), 40.0, 46.0):
				fits = fits and v.length() <= inner
		var spills: bool = true
		for k in range(7, 19):
			var far: float = 0.0
			for v in Hex.shape(Frame.honeycomb_point(k), 40.0, 46.0):
				far = maxf(far, v.length())
			spills = spills and far > inner
		check(fits and spills, "%d wide: shell 1 lies whole inside the content disc (%d), shell 2 does not: the rest by pan" % [int(p[0]), int(inner)])


func _hits() -> void:
	var r: float = 50.0
	var c: Vector2 = Vector2(10.0, 20.0)
	check(Frame.point_in_hexagon(c, c, r) and Frame.point_in_hexagon(c + Vector2(0.95 * r, 0.0), c, r) and not Frame.point_in_hexagon(c + Vector2(1.05 * r, 0.0), c, r),
		"flat-top: its vertices are left and right")
	check(not Frame.point_in_hexagon(c + Vector2(0.0, 0.95 * r), c, r) and Frame.point_in_hexagon(c + Vector2(0.0, 0.85 * r), c, r), "flat-top: its flat edges are at 0.866 r above and below")
	check(Frame.point_in_hexagon(c + Vector2(0.0, 0.95 * r), c, r, false) and not Frame.point_in_hexagon(c + Vector2(0.95 * r, 0.0), c, r, false), "pointy-top: its vertices are above and below")
	var flat: PackedVector2Array = Frame.hexagon_points(c, r, true)
	var pointy: PackedVector2Array = Frame.hexagon_points(c, r, false)
	check(flat.size() == 6 and absf(flat[2].distance_to(c) - r) < 1e-3 and _at(flat[2], c.x + r, c.y) and _at(flat[0], c.x - r / 2.0, c.y - r * sqrt(3.0) / 2.0), "flat-top points run clockwise from the top left")
	check(_at(pointy[0], c.x, c.y - r) and _at(pointy[3], c.x, c.y + r), "pointy-top points run clockwise from the top")
	check(not Frame.point_in_polygon(Vector2.ZERO, PackedVector2Array([Vector2.ZERO, Vector2.RIGHT])), "fewer than three points hold nothing")
	var radius: float = 196.0
	check(Frame.point_on_ring_cell(Frame.polar(radius, 180.0), radius, 0.0, 12, 180.0, 4.0, 5.0), "a hour ring cell holds a point on its centre")
	check(Frame.point_on_ring_cell(Frame.polar(radius, 180.0 + 12.9), radius, 0.0, 12, 180.0, 4.0, 5.0) and not Frame.point_on_ring_cell(Frame.polar(radius, 180.0 + 13.5), radius, 0.0, 12, 180.0, 4.0, 5.0),
		"it ends 13 degrees from its centre (26 of 30)")
	check(not Frame.point_on_ring_cell(Frame.polar(radius + 8.0, 180.0), radius, 0.0, 12, 180.0, 4.0, 5.0) and Frame.point_on_ring_cell(Frame.polar(radius - 4.0, 180.0), radius, 0.0, 12, 180.0, 4.0, 5.0),
		"and holds a point within the band's half width of its line")
	check(not Frame.point_on_ring_cell(Vector2.ZERO, radius, 0.0, 12) and not Frame.point_on_ring_cell(Frame.polar(radius, 0.0), radius, 0.0, 0), "the centre and an empty ring hold nothing")
	var l: Dictionary = Frame.screen_layout(412.0, 840.0)
	var seat: bool = true
	for s in Frame.SEAT_ORDER:
		var p: Vector2 = Frame.seat_point(s, l["r"])
		seat = seat and Frame.seat_at(p, l) == s and Frame.seat_at(p + Vector2(19.0, 0.0), l) == s and Frame.seat_at(p + Vector2(21.0, 0.0), l) == -1
	check(seat, "seat_at: each seat's 40 px target answers with its seat")
	var links: Array[Dictionary] = Frame.seat_links()
	var hit: bool = true
	for i in range(links.size()):
		var pts: PackedVector2Array = Frame.edge_points(links[i], l)
		var mid: Vector2 = pts[pts.size() >> 1]
		hit = hit and Frame.link_at(mid, l) == i
	check(hit, "link_at: the middle of each of the twelve links answers with that link")
	check(Frame.link_at(Vector2.ZERO, l) == -1 and Frame.link_at(Vector2(0.0, -300.0), l) == -1, "and the centre and the outside answer none")


func _clear_of_bands() -> void:
	for p: Array in PHONES:
		var w: float = p[0]
		var h: float = p[1]
		var tag: String = "%d x %d" % [int(w), int(h)]
		var l: Dictionary = Frame.screen_layout(w, h)
		var centre: Vector2 = l["centre"]
		var scene: Rect2 = l["scene"]
		var dials: Rect2 = Rect2(0.0, 0.0, w, 1.0 + Frame.DIALS_BAND)  # (cl1) hm1 made the band 72 (was 88): read, not written
		var chat: Rect2 = Rect2(0.0, h - 1.0 - Frame.CHAT_BAND, w, 1.0 + Frame.CHAT_BAND)
		var hours_box: Rect2 = Rect2(centre - Vector2.ONE * (float(l["hours"]) + 1.5), Vector2.ONE * 2.0 * (float(l["hours"]) + 1.5))
		var seats_box: Rect2 = Rect2(centre - Vector2.ONE * (float(l["r"]) + 13.0), Vector2.ONE * 2.0 * (float(l["r"]) + 13.0))
		check(scene.encloses(hours_box) and scene.encloses(seats_box), "%s: the hours ring and the seats lie inside the scene" % tag)
		check(not hours_box.intersects(dials) and not hours_box.intersects(chat) and not scene.intersects(dials) and not scene.intersects(chat),
			"%s: and clear of the dials band and the chat band" % tag)
		check(hours_box.position.x >= 1.0 + 7.0 and hours_box.end.x <= w - 1.0 - 7.0, "%s: 7.5 px between the hours stroke and the phone's edge" % tag)
		var radii: Array = [float(l["creature"]), float(l["inner"]), float(l["needs"]) - 2.0, float(l["needs"]) + 2.0, float(l["depth"]) - 5.0, float(l["r"]) - 13.0, float(l["r"]) + 13.0, float(l["hours"]) - 1.5, float(l["hours"]) + 1.5]
		var ascending: bool = true
		for i in range(radii.size() - 1):
			ascending = ascending and radii[i] < radii[i + 1]
		check(ascending, "%s: creature < content < needs < chords < seats < hours: no ring overlaps another" % tag)


# --- helpers ---------------------------------------------------------------------------

## (cb1) The one ring standard: a 0.5 circle, eight 3 dp dots on it, twelve hairlines; the same values give the same ring.
func _face_ring() -> void:
	var seats: Array = []
	for i in range(8):
		seats.append({"state": "present" if i == 7 else ("dim" if i == 0 else "absent"), "alpha": 1.0})
	var links: Array = []
	for i in range(12):
		links.append({"on": i == 0, "shine": false})
	var ops: Array[Dictionary] = Frame.face_ring(116.0, seats, links, 2.0)
	var circles: Array = ops.filter(func(o: Dictionary) -> bool: return o.op == "circle")
	var lines: Array = ops.filter(func(o: Dictionary) -> bool: return o.op == "line")
	var dots: Array = ops.filter(func(o: Dictionary) -> bool: return o.op == "disc")
	check(circles.size() == 1 and is_equal_approx(float(circles[0].width), 1.0) and is_equal_approx(float(circles[0].r), 221.0), "(cb1) face ring: one circle at the face's edge, 0.5 dp")
	check(dots.size() == 8 and dots.all(func(o: Dictionary) -> bool: return is_equal_approx(float(o.r), 3.0) and is_equal_approx((o.c as Vector2).length(), 221.0)), "(cb1) face ring: eight 3 dp dots on the circle")
	check(lines.size() == 12 and lines.all(func(o: Dictionary) -> bool: return is_equal_approx(float(o.width), 1.0)), "(cb1) face ring: twelve hairlines")
	check(float(lines[0].alpha) == 1.0 and float(lines[1].alpha) < 0.5, "(cb1) face ring: a lit link full, an unlit one faint")
	var top: Dictionary = dots.filter(func(o: Dictionary) -> bool: return o.seat == 7)[0]
	check(top.tag == "present" and float(top.alpha) == 1.0 and _at(top.c, 0.0, -221.0), "(cb1) face ring: Heaven present at the top")
	check(Frame.face_ring(116.0, seats, links, 2.0) == ops and Frame.face_ring(116.0, null, null).size() == 21, "(cb1) face ring: the same values, the same ring; absent values still draw 21 marks")


func _at(v: Vector2, x: float, y: float, eps: float = 0.005) -> bool:
	return absf(v.x - x) <= eps and absf(v.y - y) <= eps


## True when every point lies on `radius` (to 1e-3) and no step is over 3 px.
func _steps_ok(pts: PackedVector2Array, radius: float) -> bool:
	for i in range(pts.size()):
		if absf(pts[i].length() - radius) > 1e-3:
			return false
		if i > 0 and pts[i].distance_to(pts[i - 1]) > 3.0 + 1e-3:
			return false
	return true


## The distance between two convex polygons that do not touch; negative when they overlap.
func _gap(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if not Geometry2D.intersect_polygons(a, b).is_empty():
		return -1.0
	var best: float = INF
	for pair: Array in [[a, b], [b, a]]:
		var from: PackedVector2Array = pair[0]
		var to: PackedVector2Array = pair[1]
		for v in from:
			for i in range(to.size()):
				best = minf(best, v.distance_to(Geometry2D.get_closest_point_to_segment(v, to[i], to[(i + 1) % to.size()])))
	return best


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
