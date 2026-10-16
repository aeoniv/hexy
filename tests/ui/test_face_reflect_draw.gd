extends SceneTree
## Reflect drawing: cut map 1.0 and 5 (reflectout, polish, second-polish).
const Face = preload("res://ui/faces/face_reflect.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Reflect = preload("res://scripts/integration/model/reflect.gd")
const Geometry = preload("res://ui/frame_geometry.gd")
const Hour = preload("res://scripts/logic/q6/hour_figure.gd")
const CASES: Array[String] = ["empty", "pair", "peers", "half", "forecast", "scored", "birth", "cast"]
var failed: bool = false


func _initialize() -> void:
	for phone: Vector2 in [Vector2(412, 840), Vector2(360, 740)]:
		_geometry(phone)
		_move_draw(phone)
		for key: String in CASES:
			_case(phone, key)
	_square()
	_coincident()
	quit(1 if failed else 0)


static func fixture(key: String) -> Dictionary:
	if key == "empty":
		return {}
	var tick: Dictionary = {"X": 45, "hour": Hour.reading_of_seconds(10 * 3600), "heading": 45.0,
		"seats": {"human": {"seat": 6, "present": true, "margin": 0.8}, "hexy": {"seat": 5, "present": true, "margin": 0.8}}}
	if key == "pair":
		return tick
	if key == "peers":
		# (hx1) Three linked signed adverts; one current figure absent.
		tick["peers"] = [{"id": "a", "linked": true, "hexagram": 9},
			{"id": "b", "linked": true, "hexagram": null}, {"id": "c", "linked": true, "hexagram": 40}]
		return tick
	var lived: Array = []
	for f: Variant in [1, 3, 7, 15, 31, 63, null, null, null, null, null, null]:
		var lines: Array = []
		for i in range(6):
			lines.append(null if f == null else ((int(f) >> i) & 1) == 1)
		lived.append(null if f == null else {"figure": f, "lines": lines})
	tick["periods"] = {"day": 100, "present": 5, "lived": lived}
	if key in ["forecast", "scored", "birth", "cast"]:
		var predictions: Array = []
		for f: int in [62, 60, 56, 48, 32, 0, 1, 3, 7, 15, 31, 63]:
			var tendency: Dictionary = Reflect.tendency(f, 7)
			predictions.append({"figure": f, "open": Reflect.Graph.popcount(f), "lean": tendency.lean})
		tick["forecast"] = {"day": 101, "periods": predictions}
	if key == "scored":
		tick["forecast_score"] = {"lines_right": 5.0, "of": 6, "n": 3}
	if key == "birth":
		tick["birth"] = {"figure": 17, "design": {"figure": 42}}
		tick["dial_figures"] = {"me": 17, "world": 63, "hexy": 45}
	if key == "cast":
		tick["cast"] = {"from": 45, "figure": 22, "moving": 59}
	return tick


func _geometry(phone: Vector2) -> void:
	var side: float = minf(388, phone.x - 24)
	var r: Dictionary = Face.plate_radii(side)
	var s: float = side / 388.0
	check(is_equal_approx(r.matrix, sqrt(2.0) * 32 * s) and r.seats == 66 * s and r.today == 100 * s
		and r.forecast == 126 * s and r.score == 139 * s and r.wheel == 151 * s, "1.0: exact radii at %s" % phone)
	check(r.seats-r.seatHalf-r.matrix > 7 and r.today-r.periodHalf-r.seats-r.seatHalf > 10
		and r.forecast-r.forecastHalf-r.today-r.periodHalf > 6 and r.score-r.forecast-r.forecastHalf > 4
		and r.wheel-3*s-r.score > 7, "1.0: all five radial clearances at %s" % phone)
	check(r.outer < phone.x/2-6 and (phone.y-88-176)/2-r.outer > 70, "1.0: outer and dial clearances at %s" % phone)
	check(2*r.seats*sin(PI/8) > 2*r.seatHalf and 2*r.today*sin(PI/12) > 2*r.periodHalf
		and 2*r.forecast*sin(PI/12) > 2*r.forecastHalf and 8*s-6*s > 1.7, "reflectout 1: neighbours and matrix gaps at %s" % phone)


func _square() -> void:
	var correct: bool = true
	for row in range(8):
		for col in range(8):
			var f: int = Geometry.SEAT_ORDER[row] * 8 + Geometry.SEAT_ORDER[col]
			correct = correct and Face.matrix_point(f).is_equal_approx(Vector2(col - 3.5, row - 3.5) * 8)
	check(correct, "reflectout 3: all 64 matrix centres follow kit seat order")
	check(Geometry.SEAT_ORDER == [7,6,2,4,0,1,5,3] and Geometry.one_line_pairs().size() == 12, "reflectout 15: kit order and twelve one-line links")
	var phases: Array = []
	for seconds in [82799, 82800, 3599, 3600, 43200, 48300]:
		phases.append(Geometry.hour_period(seconds))
	check(phases == [11,0,0,1,6,7], "ring 12: Zi boundaries 22:59:59,23:00,00:59:59,01:00,12:00,13:25")


func _case(phone: Vector2, key: String) -> void:
	var m = Model.new()
	m.go(7, 0)
	m.turn_until_ms = 0
	m.update(fixture(key), 3450)
	if key == "cast":
		m.set_meta("reflect_cast_started", 1000)
	if key == "birth":
		m.set_meta("reflect_dial", 0)
	var v: Dictionary = m.face_view(7)
	var f: Control = Face.new()
	root.add_child(f)
	f.size = Vector2.ONE * minf(388, phone.x - 24)
	f.show_view(v, phone.x / 412.0)
	var items: Array = f.items
	var counts: Dictionary = {}
	var text_free: bool = true
	var inside: bool = true
	var centre: Vector2 = f.size / 2
	var bound: float = 151 * f.size.x / 388.0 + 0.501
	for it: Dictionary in items:
		var mark: String = it.get("mark", "")
		counts[mark] = int(counts.get(mark, 0)) + 1
		text_free = text_free and (it.type != "text" or mark == "pair_count")
		var edge: bool = mark in ["pair_dial", "pair_count", "pair_line"]
		bound = (187 if edge else 151) * f.size.x / 388.0 + 0.501
		var width: float = float(it.get("width", 0)) / 2
		match it.type:
			"circle":
				inside = inside and centre.distance_to(it.c) + float(it.r) + (0.0 if it.filled else width) <= bound
			"line":
				inside = inside and centre.distance_to(it.a) + width <= bound and centre.distance_to(it.b) + width <= bound
			"polyline":
				for p: Vector2 in it.pts:
					inside = inside and centre.distance_to(p) + width <= bound
			"rect":
				var r: Rect2 = it.rect
				for p: Vector2 in [r.position, r.end, Vector2(r.position.x,r.end.y), Vector2(r.end.x,r.position.y)]:
					inside = inside and centre.distance_to(p) <= bound
	check(text_free and inside, "%s %s: only pair counts use text; plate and edge dials fit including stroke" % [phone,key])
	check(counts.get("trigram") == 36 and not counts.has("cell") and counts.get("seat") == 8 and counts.get("vote") == 8
		and counts.get("period") == 12 and counts.get("forecast") == 12 and counts.get("tick") == 64
		and not counts.has("diameter") and counts.get("ring") == 4 and counts.get("seat_link") == 12,
		"%s %s: all plate counts" % [phone,key])
	check(int(counts.get("marker",0)) == v.markers.size() and int(counts.get("spoke",0)) == v.markers.size(), "%s %s: held markers equal spokes" % [phone,key])
	var legal: bool = true
	for h: Dictionary in f.hits:
		legal = legal and Reflect.TAPS.has(h.action.do) and Rect2(Vector2.ZERO, f.size).encloses(h.rect)
	var handle_at: Vector2 = centre + Vector2(0, 170) * f.size.x / 388.0
	var centre_hit: Dictionary = f.hit_at(centre)
	var any_cast: bool = (v.get("casts", []) as Array).any(func(c): return c.get("a") != null)
	check(legal and f.hit_at(handle_at).get("do") == "rf_cast" and (not any_cast or (centre_hit.get("do") == "rf_read"
		and centre_hit.get("kind") == "cell")) and f.swipe_mode(centre) == "", "%s %s: hex casts; the centre reads the nearest of the three casts" % [phone,key])
	var positions: bool = true
	for it: Dictionary in items:
		if it.mark in ["period", "forecast", "seat"]:
			var radius: float = {"period": 100, "forecast":126, "seat":66}[it.mark] * f.size.x / 388
			positions = positions and absf(centre.distance_to(it.c) - radius) < 0.001
	check(positions, "%s %s: concentric cell centres" % [phone,key])
	if key == "empty":
		check(not counts.has("move") and not counts.has("needle") and not counts.has("marker") and not counts.has("score") and not counts.has("period_line"), "%s fresh: no fabricated readings" % phone)
	if key == "peers":
		var marks: Array = items.filter(func(it): return it.mark == "peer")
		var at: bool = marks.size() == 2
		for i in range(mini(2, marks.size())):
			var f_: int = [9, 40][i]
			at = at and marks[i].index == f_ and not marks[i].filled 				and (marks[i].c - centre).distance_to(Geometry.polar(146.5 * f.size.x / 388, v.angles[f_])) < 0.001
		check(at, "%s peers: one hollow mark per linked Hexy's latest figure on the wheel, the hole left out" % phone)
	else:
		check(not counts.has("peer"), "%s %s: no peer mark without a signed figure" % [phone, key])
	if key == "half":
		check(counts.get("period_line") == 36 and counts.get("present") == 1 and not counts.has("score"), "%s half: 36 lived lines, one present, no score" % phone)
	if key == "scored":
		var score: Dictionary = items.filter(func(it): return it.mark == "score")[0]
		var last: Vector2 = score.pts[-1] - centre
		check(is_equal_approx(float(v.score), 5.0/6) and last.distance_to(Geometry.polar(139*f.size.x/388,300)) < 0.001, "%s scored: 5/6 clockwise arc" % phone)
	if key == "cast":
		m.update(m.tick, 2750)
		check(int(m.face_view(7).cast_step) == 6, "%s cast: tick advances to six arcs at +1750" % phone)
		f.show_view(m.face_view(7), phone.x/412.0)
		check(f.items.filter(func(it): return it.mark == "cast_arc").size() == 6, "%s cast: six arcs drawn at +1750" % phone)
		m.update(m.tick, 3450)
		check(int(m.face_view(7).cast_step) == 8, "%s cast: tick advances to move lines at +2450" % phone)
		f.show_view(m.face_view(7), phone.x/412.0)
		check(f.items.filter(func(it): return it.mark == "cast_move").size() == 1, "%s cast: the move drawn on the wheel at +2450 (no grid)" % phone)
	if key == "pair":
		var needle: Dictionary = items.filter(func(it): return it.mark == "needle")[0]
		var casts_drawn: int = items.filter(func(it): return it.mark == "cast_line").size()
		check((needle.b-centre).distance_to(Geometry.polar(150.9*f.size.x/388,45)) < 0.001 and counts.get("move",0) == 0
			and casts_drawn >= 18 and counts.get("hour_cell", 0) == 1, "%s pair: the three casts and the hour drawn without an unearned move" % phone)
	if key == "birth":
		check(counts.get("marker") == 4 and counts.get("distance") == 1, "%s birth: supplied birth/design and dial arc" % phone)
	# Same model and face: no case may leak into the next fresh install.
	m.update({}, 8000)
	f.show_view(m.face_view(7), phone.x/412)
	check(f.items.all(func(it): return it.mark not in ["marker","move","needle","score","cast_arc","cast_move","peer"]), "%s %s -> empty: no stale marks" % [phone,key])
	f.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _coincident() -> void:
	var m = Model.new()
	m.update({"X": 0, "hour": {"bits": 0}, "birth": {"figure": 0, "design": {"figure": 0}},
		"cast": {"from": 0, "figure": 0, "moving": 0}}, 0)
	var face: Control = Face.new()
	root.add_child(face)
	face.size = Vector2.ONE * 388
	face.show_view(m.face_view(7), 1)
	check(face.items.filter(func(it): return it.mark == "marker").size() == 5
		and face.hits.filter(func(h): return h.action.get("kind") == "marker").size() == 5,
		"reflectout 9: five supplied markers, even at figure zero, retain five targets")
	face.free()

func _move_draw(phone: Vector2) -> void:
	var m = Model.new()
	m.update({"X": 5}, 0)
	m.update({"X": 9}, 1000)
	var f = Face.new()
	root.add_child(f)
	f.size = Vector2.ONE * minf(388, phone.x - 24)
	for age in [0, 30000, 60000]:
		m.update({"X": 9}, 1000 + age)
		f.show_view(m.face_view(7), 1)
		var moves: Array = f.items.filter(func(it): return it.mark in ["move", "move_dot"])
		check(moves.is_empty() if age == 60000 else moves.size() == 2 and moves.all(func(it): return is_equal_approx(it.color.a, 1.0 if age == 0 else 0.5)), "planned line and dot opacity at %d ms %s" % [age, phone])
		if age == 0:
			var angles: Array = m.face_view(7).angles
			var mp: PackedVector2Array = moves[0].pts
			check(mp[0].distance_to(f.point(143, angles[5])) < 0.5 and mp[mp.size() - 1].distance_to(f.point(143, angles[9])) < 0.5 or mp[0].distance_to(f.point(143, angles[9])) < 0.5 and mp[mp.size() - 1].distance_to(f.point(143, angles[5])) < 0.5, "(cl2) the drawn move rides the wheel from the predecessor to X, an arc, no chord %s" % phone)
	# Forecast periods have expanded touch targets: a north marker overlaps one.
	m.update({"X": 35}, 62000)
	f.show_view(m.face_view(7), phone.x / 412.0)
	var overlap: Vector2 = f.centre + Vector2(0, -139) * f.scale_plate
	var forecast_hit: Dictionary = f.hits.filter(func(h): return h.action.get("kind") == "forecast" and h.action.i == 6)[0]
	var forecast_area: Rect2 = forecast_hit.rect.grow(maxf(0.0, (40.0 * f.u - forecast_hit.rect.size.x) / 2.0))
	check(forecast_area.has_point(overlap) and f.hit_at(overlap).get("kind") == "marker", "natural wheel marker / forecast period overlap gives marker priority %s" % phone)
	# Real wheel marker with a period target deliberately overlapping its touch area.
	var marker: Dictionary = f.hits.filter(func(h): return h.action.get("kind") == "marker")[0]
	var period: Dictionary = f.hits.filter(func(h): return h.action.get("kind") == "period")[0]
	var at: Vector2 = marker.rect.get_center()
	period.rect = Rect2(at - Vector2.ONE * 10, Vector2.ONE * 20)
	check(f.hit_at(at).get("kind") == "marker", "wheel marker wins an overlapping period target %s" % phone)
	# rf9: all 64 figures are on the wheel as handles; the 8 trigram wedges too; each answers a reading.
	var seen: Dictionary = {}
	for t in range(64):
		var hh: Dictionary = f.hit_at(f.point(150.4, t * 5.625))
		if hh.get("kind") == "wheel":
			seen[int(hh.i)] = true
	check(seen.size() >= 60, "rf9 the 64 wheel ticks answer touch as distinct figures (markers may take a few) %s" % phone)
	var tri_seen: Dictionary = {}
	for w in range(8):
		var th: Dictionary = f.hit_at(f.point(113, w * 45.0))
		if th.get("kind") == "trigram":
			tri_seen[int(th.i)] = true
	check(tri_seen.size() == 8, "rf9 eight trigram wedges answer touch %s" % phone)
	var wheel_hits: Array = [{"action": f.hit_at(f.point(150.4, 5 * 5.625))}]
	check(f.hits.filter(func(h): return h.action.get("kind") == "wheel").is_empty(), "rf9 no wheel table is built at draw time %s" % phone)
	var wl: String = Reflect.reading(m.face_view(7), wheel_hits[0].action)
	check(wl.begins_with("Wheel place") and wl.contains("Human"), "rf9 a wheel tick reads its figure %s" % phone)
	check(Reflect.reading(m.face_view(7), {"kind": "trigram", "i": 7}).begins_with("Qian: lines 111"), "rf9 a trigram wedge reads its name and lines %s" % phone)
	f.free()
