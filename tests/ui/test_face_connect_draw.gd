extends SceneTree
const Style = preload("res://ui/style.gd")
## 05 CONNECT DRAWN (face-l3, ui/faces/face_connect.gd), headless, off-screen, at the two discs of the
## frame: 232 px (412 x 840, u 1) and 180 px (360 x 740, u .874), plus the old host's larger square.
## The face is built from the model's own view, and a state is reached the way a person reaches it:
## through the face's hits and the tap ids (hit_at -> face_tap), never by setting a state by hand.
##   empty    the three hop circles (dashed while the mesh is absent), eight rim arcs, no word, one handle
##   levels   the brain's eight levels fill the wedges to 78 x level units (console 4)
##   marks    one Hexy on its hop circle at its wedge; the fan; rotation by k wedges (console 1, 2, 13)
##   bands    here, near, away light; gone, hops out of range: not drawn (console 3)
##   relayed  soft, an arc over its wedge, a line to the Hexy it is heard through
##   hollow   a Hexy that sent no wedge
##   room     the pairs that claim each other; a gathering lights its members
##   bump     the heading's wedge; absent without a heading
##   shell    a touched Hexy: the dark disc, six acts in the honeycomb, solid or dim, the centre closes
##   frame    nothing beyond the circle of radius size / 2; every hit has a tap id the model lists;
##            console 11: the drawing fits the frame's disc

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Connect = preload("res://scripts/integration/model/connect.gd")
const FaceScript = preload("res://ui/faces/face_connect.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Kit = preload("res://ui/kit.gd")
## The two discs of the frame, and a larger square (the host before the frame lane): side, u.
const SIZES: Array = [[232.0, 1.0], [180.0, 0.874], [300.0, 1.0]]
## (connect refactor, owner 2026-11-09) a Hexy with no chirp distance yet sits on the dashed
## unknown ring at its slot angle (Connect.UNKNOWN_FRAC of the disc's 100-unit radius)
const UNK: float = Connect.UNKNOWN_FRAC * 100.0

var failed: bool = false
var audited: int = 0
var bad: Array = []


class Rec:
	extends RefCounted
	var calls: Array = []

	func act(id: String, args: Dictionary) -> Dictionary:
		calls.append([id, args])
		return {"ok": true, "reason": ""}


func _initialize() -> void:
	_frame_fit()
	_match_states()
	_meeting_swipe()
	for sz in SIZES:
		_run(float(sz[0]), float(sz[1]))
	check(bad.is_empty() and audited > 60, "every drawn item lies inside the circle of radius size / 2 and every hit has a tap id the model lists (%d views, %s)" % [audited, str(bad.slice(0, 4))])
	quit(1 if failed else 0)

func _match_states() -> void:
	var f = FaceScript.new()
	f.size = Vector2(232.0, 232.0)
	f._match_marks(f.size / 2.0, {"mine": true, "theirs": false,
		"result": {"sun_figure_distance": 2, "sun_line_distance": 1}})
	var marks: Array = _items(f, "poly")
	check(marks.size() == 2 and (marks[0].fill as Color).a > 0.0 and float(marks[1].dash) > 0.0,
		"kept result and standing wish show filled and dashed kit hexagons together")
	f.items.clear()
	f._match_marks(f.size / 2.0, {"mine": true, "theirs": true, "result": null})
	marks = _items(f, "poly")
	check(marks.size() == 2 and (marks[0].fill as Color).a > 0.0 and (marks[1].fill as Color).a > 0.0,
		"both standing wishes show two filled kit hexagons")


# --- helpers -------------------------------------------------------------------------------

## (cut1 fix, build 505) With the meeting on (a Hexy near), a swipe that starts on any
## target of the radar (the doors, the pair cast, the blip) is the cube's turn, never ignored.
func _meeting_swipe() -> void:
	var f = FaceScript.new()
	f.size = Vector2(232, 232)
	var v: Dictionary = {"marks": [{"id": "p1", "name": "Ana", "hops": 1, "angle": 180.0, "light": 1.0, "direct": true, "hollow": false, "via": "", "wedge": 4, "figure": 9}],
		"meeting": {"id": "p1", "name": "Ana", "me": 5, "them": 9, "doors": []}, "me": {"figure": 5, "moving": -1}}
	f.show_view(v, 1.0)
	var swallowed: Array = []
	for h in f.hits:
		var c: Vector2 = (h["rect"] as Rect2).get_center()
		if String(f.swipe_mode(c)) == "ignore":
			swallowed.append(c)
	check(f.hits.size() >= 2 and swallowed.is_empty(), "(cut1) the meeting at home: a swipe from any of its %d targets turns the cube (ignored at %s)" % [f.hits.size(), str(swallowed)])


func _peer(id: String, wedge: Variant, hops: int, band: String = "here", extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": id, "name": "hexy-" + id, "ring": band, "band": band, "bearing": null, "wedge": wedge, "hexagram": null, "d": null,
		"linked": hops == 1, "hops": hops, "direct": hops == 1, "via": "" if hops == 1 else "A", "skills": [], "near_s": 12.0,
		"last_seen_ms": {"here": 0, "near": -6000, "away": -16000, "gone": -16000}.get(band)}
	p.merge(extra, true)
	return p


func _model(extra: Dictionary, rec: Object = null) -> Object:
	var m = ScreenModel.new()
	if rec != null:
		m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk.merge(extra, true)
	if extra.get("heading") is float or extra.get("heading") is int:
		tk["radar_facing"] = {"deg": extra.heading, "accuracy_level": 3}
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(5, 0)
	m.turn_until_ms = 0
	return m


func _face(m: Object, side: float, u: float, tag: String):
	var f = FaceScript.new()
	f.size = Vector2(side, side)
	f.show_view(m.face_view(5), u)
	_audit(f, tag)
	return f


## A person's touch: the action under `p`, said to the model, the face drawn again.
func _press(m: Object, f, p: Vector2, now: int, u: float, tag: String) -> Dictionary:
	var a: Dictionary = f.hit_at(p)
	if not a.is_empty():
		m.face_tap(a, now)
	f.show_view(m.face_view(5), u)
	_audit(f, tag)
	return a


## A point of the drawing: `units` of the 200 unit disc out, `deg` clockwise from the top.
func _at(side: float, units: float, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return Vector2(side / 2.0, side / 2.0) + Vector2(sin(a), -cos(a)) * units * side / 200.0


func _items(f, type: String) -> Array:
	return (f.items as Array).filter(func(it): return it["type"] == type)


## The marks of the Hexys: filled circles 3 units across their radius.
func _marks(f, side: float) -> Array:
	var out: Array = []
	for it in _items(f, "circle"):
		# (b191, owner) no measured bearing: every mark is hollow, so a mark is filled or not
		if absf(float(it["r"]) - 3.0 * side / 200.0) < 0.01 and _same_rgb(it["color"], FaceScript.MARK):
			out.append(it)
	return out


func _hollow_marks(f, side: float) -> Array:
	var out: Array = []
	for it in _items(f, "circle"):
		if not bool(it["filled"]) and absf(float(it["r"]) - 3.0 * side / 200.0) < 0.01 and _same_rgb(it["color"], FaceScript.MARK):
			out.append(it)
	return out


## The radii of the circles drawn round the centre (the hop circles), smallest first.
func _hops(f) -> Array:
	var out: Array = []
	var c: Vector2 = f.size / 2.0
	for it in _items(f, "circle"):
		if not bool(it["filled"]) and (it["c"] as Vector2).distance_to(c) < 0.01:
			out.append(float(it["r"]))
	out.sort()
	return out


func _words(f) -> Array:
	return _items(f, "text").map(func(it): return String(it["text"]))


func _same_rgb(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


func _near(a: Vector2, b: Vector2, tol: float = 0.06) -> bool:
	return a.distance_to(b) <= tol


func _poly_centre(it: Dictionary) -> Vector2:
	var s: Vector2 = Vector2.ZERO
	for p in (it["pts"] as PackedVector2Array):
		s += p
	return s / float((it["pts"] as PackedVector2Array).size())


## Every item inside the disc and every hit with an id of the model, noted in `bad`.
func _audit(f, tag: String) -> void:
	audited += 1
	var c: Vector2 = f.size / 2.0
	var reach: float = f.size.x / 2.0 + 0.5
	var allowed: Array = Array(Connect.TAPS) + ["allow"]
	for it in f.items:
		var pts: Array = []
		var pad: float = 0.0
		match String(it["type"]):
			"circle":
				var r: float = float(it["r"]) + (0.0 if bool(it["filled"]) else float(it["width"]) / 2.0)
				if (it["c"] as Vector2).distance_to(c) + r > reach:
					bad.append("%s circle" % tag)
				continue
			"line":
				pts = [it["a"], it["b"]]
				pad = float(it["width"]) / 2.0
			"polyline", "poly":
				pts = Array(it["pts"])
				pad = float(it["width"]) / 2.0
			_:
				var r2: Rect2 = it["rect"]
				pts = [r2.position, r2.end, Vector2(r2.position.x, r2.end.y), Vector2(r2.end.x, r2.position.y)]
		for p in pts:
			if (p as Vector2).distance_to(c) + pad > reach:
				bad.append("%s %s %s" % [tag, it["type"], str(p)])
				break
	for h in f.hits:
		if not allowed.has(String((h["action"] as Dictionary).get("do", ""))):
			bad.append("%s hit %s" % [tag, str(h["action"])])


func _level_fixture(side: float) -> Dictionary:
	return {"peers": [_peer("A", 0, 1, "here", {"skills": ["wave"]})], "radar": [0.15, 0.35, 0.65, 0.9, 0.6, 0.4, 0.2, 0.1],
		"wallet": {"balance": 3, "entries": [], "holds": {"skills": 0, "coins": 3, "history_hours": 0}}, "records": [], "exchange": null, "heading": null}


# --- the frame ------------------------------------------------------------------------------

## Console 11: the drawing fits the two phones' frame (the same three inequalities on the real layout).
func _frame_fit() -> void:
	for wh in [[412.0, 840.0, 232.0], [360.0, 740.0, 180.0]]:
		var lay: Dictionary = Frame.screen_layout(float(wh[0]), float(wh[1]))
		var inner: float = float(lay["inner"])
		check(float(lay["size"]) == float(wh[2]) and inner * 78.0 / 100.0 < float(lay["r"]) - 20.0 and 71.0 < inner and inner - 38.0 + 23.0 < inner,
			"console 11: %dx%d: the disc is %d across and the sectors (78), the web (71) and the kinds' ring fit it" % [int(wh[0]), int(wh[1]), int(wh[2])])


func _run(side: float, u: float) -> void:
	var tag: String = "%d px" % int(side)
	var uu: float = side / 200.0
	var c: Vector2 = Vector2(side, side) / 2.0
	_empty(side, u, tag, uu, c)
	_permission(side, u, tag, uu, c)
	_one_hexy(side, u, tag, uu, c)
	_three_linked(side, u, tag, uu, c)
	_relayed_and_bands(side, u, tag, uu, c)
	_hollow_and_fan(side, u, tag, uu, c)
	_rotation(side, u, tag, uu, c)
	_bump(side, u, tag, uu, c)
	_together(side, u, tag, uu, c)
	_idle_together(side, u, tag, uu, c)


func _empty(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	m.turn_until_ms = 0
	m.go(5, 0)
	m.turn_until_ms = 0
	var f = _face(m, side, u, tag)
	var radii: Array = _hops(f)
	var want_r: Array = [Connect.metric_frac(1.0) * 100.0 * uu, Connect.metric_frac(3.0) * 100.0 * uu, Connect.metric_frac(10.0) * 100.0 * uu, UNK * uu]
	var rings_ok: bool = radii.size() == 4
	for i in range(mini(4, radii.size())):
		rings_ok = rings_ok and absf(radii[i] - want_r[i]) < 0.01
	check(rings_ok, "[%s] (connect refactor) the metric rings 1 m, 3 m, 10 m and the unknown ring (%s)" % [tag, str(radii)])
	var dashed: bool = true
	for it in _items(f, "circle"):
		dashed = dashed and float(it["dash"]) > 0.0
	check(dashed, "[%s] the hop circles are dashed while the mesh holds no list" % tag)
	var sectors: Array = _items(f, "poly").filter(func(it): return _same_rgb(it["fill"], FaceScript.SECTOR) and it["fill"].a > 0.0)
	var rim: Array = _items(f, "polyline")
	var rim_ok: bool = rim.size() == 8
	for it in rim:
		rim_ok = rim_ok and absf(it["color"].a - 0.12) < 1e-6
		for p in (it["pts"] as PackedVector2Array):
			rim_ok = rim_ok and absf(p.distance_to(c) - 90.0 * uu) < 0.01
	# (connect refactor, build 114) the calcium radar (wedges, rim, needle) moved to Live
	# (owner 2026-11-09) the calcium radar stays on Connect as a world-fixed compass rose
	check(sectors.is_empty() and rim.size() == 8 and rim.all(func(it): return absf(it["color"].a - 0.12) < 1e-6),
		"[%s] no source, no fill; eight rim arcs at .12 (the rose, no brain heading yet)" % tag)
	check(_words(f) == ["1 m", "3 m", "10 m"] and _marks(f, side).is_empty() and _hollow_marks(f, side).is_empty(), "[%s] no word but the rings' metres, no mark on the empty radar (%s)" % [tag, str(_words(f))])
	var centre: Array = _items(f, "poly").filter(func(it): return _near(_poly_centre(it), c, 0.01))
	check(centre.size() == 1 and float(centre[0]["dash"]) > 0.0 and centre[0]["fill"].a == 0.0, "[%s] the centre is one dashed hexagon with nothing inside" % tag)
	# (gd6 connect, owner 2026-11-17) the real heading ring is the rim: one handle of its own beside the centre
	var me_hits: Array = f.hits.filter(func(h): return h["action"].get("do") == "me")
	# (one tap per feature, owner 2026-11-10) each metric ring (1 / 3 / 10 m) is a handle of its own
	var ring_hits: Array = f.hits.filter(func(h): return h["action"].get("do") == "metric_ring").map(func(h): return int(h["action"]["m"]))
	check(f.hits.size() == 5 and me_hits.size() == 1 and ring_hits == [1, 3, 10] and f.hits.any(func(h): return h["action"] == {"do": "heading"}) and f.hit_at(c) == {"do": "me"},
		"[%s] console 14: the centre, the heading ring and the three metric rings are the handles %s" % [tag, str(f.hits.map(func(h): return h["action"]))])
	var cell: Rect2 = me_hits[0]["rect"]
	check(absf(cell.size.x - 46.0 * u) < 0.01 and absf(cell.size.y - 23.0 * sqrt(3.0) * u) < 0.01 and _near(cell.get_center(), c, 0.01), "[%s] (sh1) the centre is a regular flat-top hexagon of side 23 CSS px about the centre" % tag)
	# The mesh absent for a permission: the centre is the way to Allow all, and a touch asks it.
	var fb := Fakes.FakeBackend.new()
	var m2 = ScreenModel.new()
	m2.ring = fb
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.tick_fields(0.7), true)
	m2.update(tk, 0)
	m2.turn_until_ms = 0
	m2.go(5, 0)
	m2.turn_until_ms = 0
	var f2 = _face(m2, side, u, tag)
	check(f2.hit_at(c) == {"do": "allow"}, "[%s] the mesh absent for a permission: the centre handle is Allow all" % tag)
	_press(m2, f2, c, 10, u, tag)
	check(fb.calls[-1][0] == "allow_all", "[%s] touching it is the one Allow all request" % tag)
	tk = Fakes.nothing()
	tk.merge(fb.tick_fields(0.7), true)
	m2.update(tk, 20)
	f2.show_view(m2.face_view(5), u)
	_audit(f2, tag)
	var solid: bool = true
	for it in _items(f2, "circle"):
		# (connect refactor) the unknown ring stays dashed: it is the place of the Hexys not measured
		solid = solid and (float(it["dash"]) == 0.0 or absf(float(it["r"]) - UNK * f.size.x / 200.0) < 0.01)
	check(solid and f2.hit_at(c) == {"do": "me"}, "[%s] granted: the circles are solid and the centre is no longer the permission handle" % tag)


func _permission(side: float, u: float, tag: String, _uu: float, c: Vector2) -> void:
	var m = _model({"peers": []})
	var f = _face(m, side, u, tag)
	var circles: Array = _items(f, "circle")
	var solid: bool = circles.size() == 4
	for it in circles:
		# (connect refactor) the unknown ring stays dashed: it is the place of the Hexys not measured
		solid = solid and (float(it["dash"]) == 0.0 or absf(float(it["r"]) - UNK * f.size.x / 200.0) < 0.01)
	var centre: Array = _items(f, "poly").filter(func(it): return _near(_poly_centre(it), c, 0.01))
	check(solid and centre.is_empty() and f.hit_at(c) == {"do": "me"},
		"[%s] the mesh on and nobody near: solid circles, the centre is the creature's (cl1: no hexagon drawn), a touch on it is the mesh's own" % tag)
	var m2 = _model({"peers": []})
	var f2 = _face(m2, side, u, tag)
	_press(m2, f2, c, 5, u, tag)
	check(m2.chat_line(5)["text"] == "Hexy · nobody near", "[%s] the centre says nobody is near" % tag)


func _one_hexy(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	var rec := Rec.new()
	var m = _model(_level_fixture(side), rec)
	var f = _face(m, side, u, tag)
	var marks: Array = _marks(f, side)
	check(marks.size() == 1 and _near(marks[0]["c"], _at(side, UNK, 0.0), 0.01), "[%s] one direct Hexy with no distance yet: on the unknown ring at its slot, straight up" % tag)
	var top: Control = f.get("_top")
	check(top != null and not top.z_as_relative and top.z_index > 4 and (f.get("_top_dots") as Array).size() == 1
		and _near((f.get("_top_dots") as Array)[0]["p"], marks[0]["c"], 0.01), "[%s] (b193) the dot is drawn again above the creature's layer" % tag)
	var sectors: Array = _items(f, "poly").filter(func(it): return _same_rgb(it["fill"], FaceScript.SECTOR) and it["fill"].a > 0.0)
	check(sectors.size() == 8, "[%s] the wedge fill is the brain's activity (its eight levels)" % tag)
	# A touch on the mark opens its shell.
	check(f.hit_at(_at(side, UNK, 0.0)) == {"do": "peer", "id": "A", "name": "hexy-A"}, "[%s] the mark is a handle: it names the Hexy" % tag)
	_press(m, f, _at(side, UNK, 0.0), 100, u, tag)
	# (gd6 fix, owner 2026-11-17; owner build 139) a touched Hexy's acts are a row of Hexy's chips in
	# the chat -- chat, match, together, leave -- and nothing is drawn over the radar
	check(m.face_view(5)["selected"] == "A" and f.hits.all(func(h): return h["action"].get("do") != "peer_act"),
		"[%s] a touch on the mark takes it as the other one; no act handle over the radar" % tag)
	var chips: Array = []
	for bb: Dictionary in m.chat_view(100).bubbles:
		for ch: Dictionary in bb.chips:
			if String(ch.id) in ["guide|match", "guide|together", "peer|match", "peer|together"]:
				chips.append(String(ch.id).get_slice("|", 1))
	check(chips == ["match", "together"], "[%s] Hexy's chips: match, together (mock v7: chat is the ring's hi, no leave) %s" % [tag, str(chips)])
	var lit: Dictionary = {}
	for a: Dictionary in Connect.acts_of(m, Connect.peer_row(m, "A")):
		lit[String(a.act)] = bool(a.lit)
	check(lit == {"chat": true, "match": false, "together": true, "leave": true}, "[%s] chat, together and leave lit, match dim (no birth): only what the app can do now %s" % [tag, str(lit)])
	check(_items(f, "circle").filter(func(it): return bool(it["filled"]) and _same_rgb(it["color"], Kit.WELL)).is_empty(), "[%s] no dark disc: the radar stays as it is" % tag)
	# The match chip stays a real handle even before birth is known.
	m.chip_pressed(("guide" if (m.guide_view().get("chips", []) as Array).size() > 0 else "peer") + "|match", 200)
	check(rec.calls == [["match_tap", {"peer": "A"}]], "[%s] match calls the match action %s" % [tag, str(rec.calls)])
	m.chip_pressed("peer|leave", 500)
	f.show_view(m.face_view(5), u)
	check(m.face_view(5)["selected"] == "" and f.hit_at(_at(side, UNK, 0.0)).get("do") == "peer",
		"[%s] leave closes it: the radar and its marks are back" % tag)


func _three_linked(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	var extra: Dictionary = {"peers": [_peer("A", 0, 1), _peer("B", 3, 1), _peer("C", 6, 1)], "nodes": [{"id": "me", "me": true}, {"id": "A"}, {"id": "B"}, {"id": "C"}],
		"links": [["A", "B"], ["B", "C"], ["A", "C"], ["me", "A"], ["me", "B"], ["me", "C"]], "gathering": {"gathered": false, "who": ["me"], "count": 1}}
	var m = _model(extra)
	var f = _face(m, side, u, tag)
	var marks: Array = _marks(f, side)
	var want: Array = [_at(side, UNK, 0.0), _at(side, UNK, 135.0), _at(side, UNK, 270.0)]
	var ok: bool = marks.size() == 3
	for i in range(mini(3, marks.size())):
		ok = ok and _near(marks[i]["c"], want[i], 0.01)
	check(ok and _near(want[2], c + Vector2(-UNK, 0.0) * uu, 0.01),
		"[%s] three Hexys with no distance on wedges 0, 3, 6 sit on the unknown ring at their slots" % tag)
	var gap: float = INF
	for i in range(3):
		for j in range(i + 1, 3):
			gap = minf(gap, (marks[i]["c"] as Vector2).distance_to(marks[j]["c"]))
	check(gap / uu > 6.0, "[%s] console 13: no two marks closer than 6 units (%.1f)" % [tag, gap / uu])
	check(UNK - 26.0 - 3.0 > 8.0, "[%s] the unknown ring clears the centre hexagon" % tag)
	var edges: Array = _items(f, "line").filter(func(it): return _same_rgb(it["color"], FaceScript.STROKE) and (it["a"] as Vector2).distance_to(it["b"]) > 10.0 * uu)
	var joined: int = 0
	for it in edges:
		for i in range(3):
			for j in range(3):
				if i != j and _near(it["a"], marks[i]["c"], 0.01) and _near(it["b"], marks[j]["c"], 0.01):
					joined += 1
	check(edges.size() == 3 and joined == 3, "[%s] the three pairs that claim each other are joined; the edges to me are not drawn" % tag)
	check(_items(f, "line").filter(func(it): return _same_rgb(it["color"], FaceScript.MARK)).is_empty() and _hollow_marks(f, side).size() == 3, "[%s] no gathering held: no room lit, no ring (the three marks hollow: no bearing)" % tag)
	# A gathering lights its room.
	var extra2: Dictionary = extra.duplicate()
	extra2["gathering"] = {"gathered": true, "who": ["me", "A", "B", "C"], "count": 4, "since_ms": 5, "figure": null}
	var m2 = _model(extra2)
	var f2 = _face(m2, side, u, tag)
	var lit: Array = _items(f2, "line").filter(func(it): return _same_rgb(it["color"], FaceScript.MARK))
	var rings: Array = _hollow_marks(f2, side)
	var ring_count: int = _items(f2, "circle").filter(func(it): return not bool(it["filled"]) and absf(float(it["r"]) - 5.5 * uu) < 0.01).size()
	check(lit.size() == 6 and ring_count == 3 and rings.size() == 3, "[%s] a gathering: each member joined to me and to each other (6 lines), each ringed" % tag)
	# Each mark is its own handle.
	var ids: Array = []
	for i in range(3):
		ids.append(String(f.hit_at(want[i]).get("id")))
	check(ids == ["A", "B", "C"], "[%s] each mark answers for its own Hexy" % tag)


func _relayed_and_bands(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	var m = _model({"peers": [_peer("A", 0, 1), _peer("B", 2, 2, "here", {"via": "A"}), _peer("N", 5, 1, "near"), _peer("W", 6, 1, "away"), _peer("G", 7, 1, "gone"), _peer("Z", 1, 4)]})
	var f = _face(m, side, u, tag)
	var marks: Array = _marks(f, side)
	check(marks.size() == 3, "[%s] console 3: expired adverts and a peer at 4 hops are not drawn (%d marks)" % [tag, marks.size()])
	check(_near(marks[1]["c"], _at(side, UNK, 90.0), 0.01), "[%s] a relayed Hexy (2 hops) with no distance: on the unknown ring at its wedge; hops only make it soft" % tag)
	check(absf(marks[0]["color"].a - 1.0) < 1e-6 and absf(marks[2]["color"].a - 0.55) < 1e-6,
		"[%s] fresh advert is full light, six seconds old is .55, expired is absent" % tag)
	# The relayed one is soft: halos about its mark, an arc over its wedge, a line to the Hexy it is heard through.
	# (b205c, mock v7) each mark also carries its bond ring (the match's share; a dashed track
	# without one), radius MARK_UNITS + 4 units: a reading of its own, not a halo
	var bond_r: float = 7.0 * uu
	var halos: Array = _items(f, "circle").filter(func(it): return (it["c"] as Vector2).distance_to(marks[1]["c"]) < 0.01 and absf(float(it["r"]) - bond_r) > 0.01)
	check(halos.size() == 3, "[%s] the relayed mark is soft (two halos and its mark) and the direct one sharp" % tag)
	var own: Array = _items(f, "circle").filter(func(it): return (it["c"] as Vector2).distance_to(marks[0]["c"]) < 0.01 and absf(float(it["r"]) - bond_r) > 0.01)
	check(own.size() == 1, "[%s] a Hexy heard directly has no halo" % tag)
	var bonds: Array = _items(f, "circle").filter(func(it): return absf(float(it["r"]) - bond_r) < 0.01)
	check(bonds.size() == marks.size(), "[%s] every mark carries its bond ring (%d of %d)" % [tag, bonds.size(), marks.size()])
	var arcs: Array = _items(f, "polyline").filter(func(it): return absf(float(it["width"]) - Style.LINE_W * uu) < 0.01 and absf(it["color"].a - 0.35) < 1e-6)
	var arc_ok: bool = arcs.size() == 1
	if arc_ok:
		var pts: PackedVector2Array = arcs[0]["pts"]
		for p in pts:
			arc_ok = arc_ok and absf(p.distance_to(c) - UNK * uu) < 0.01
		var span: float = rad_to_deg(atan2(pts[pts.size() - 1].x - c.x, -(pts[pts.size() - 1].y - c.y)) - atan2(pts[0].x - c.x, -(pts[0].y - c.y)))
		arc_ok = arc_ok and absf(absf(span) - 45.0) < 0.5 and absf(arcs[0]["color"].a - 0.35) < 1e-6
	check(arc_ok, "[%s] an arc of 45 degrees over its wedge on its own circle" % tag)
	var via: Array = _items(f, "line").filter(func(it): return _near(it["a"], marks[1]["c"], 0.01) and _near(it["b"], marks[0]["c"], 0.01))
	check(via.size() == 1 and via[0]["color"].a < 0.5, "[%s] a thin line from the relayed mark to the Hexy it is heard through" % tag)


func _hollow_and_fan(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	var m = _model({"peers": [_peer("A", null, 1), _peer("B", null, 1), _peer("C", 2, 1)]})
	var f = _face(m, side, u, tag)
	var hollow: Array = _hollow_marks(f, side).filter(func(it): return absf((it["c"] as Vector2).distance_to(c) - UNK * uu) < 0.01 and not _near(it["c"], _at(side, UNK, 90.0), 0.01))
	var filled: Array = _marks(f, side)
	check(_hollow_marks(f, side).size() == 3 and filled.size() == 3, "[%s] (b191) no measured bearing: every mark is hollow (3 of 3)" % tag)
	check(_near(hollow[0]["c"], _at(side, UNK, 22.5), 0.01) and _near(hollow[1]["c"], _at(side, UNK, 202.5), 0.01),
		"[%s] hollow marks sit on the unknown ring, spread from 22.5 degrees, claiming no wedge" % tag)
	check(f.hit_at(hollow[0]["c"]).get("id") == "A", "[%s] and are touched like the others" % tag)
	# Four on one wedge and hop fan along the circle, never stacked.
	var m2 = _model({"peers": [_peer("a", 0, 1), _peer("b", 0, 1), _peer("c", 0, 1), _peer("d", 0, 1)]})
	var f2 = _face(m2, side, u, tag)
	var marks: Array = _marks(f2, side)
	var want: Array = []
	for deg: float in [-15.0, -5.0, 5.0, 15.0]:
		want.append(Vector2(sin(deg_to_rad(deg)), -cos(deg_to_rad(deg))) * UNK)
	var ok: bool = marks.size() == 4
	var ids: Array = []
	for i in range(mini(4, marks.size())):
		ok = ok and _near(marks[i]["c"], c + want[i] * uu, 0.3) and absf((marks[i]["c"] as Vector2).distance_to(c) - UNK * uu) < 0.01
		ids.append(String(f2.hit_at(marks[i]["c"]).get("id")))
	check(ok, "[%s] four Hexys on wedge 0 fan along the unknown ring" % tag)
	check(ids == ["a", "b", "c", "d"], "[%s] each of the fanned marks is touched for itself" % tag)


func _rotation(side: float, u: float, tag: String, _uu: float, c: Vector2) -> void:
	var base: Array = []
	var good: bool = true
	for k in range(8):
		var m = _model({"peers": [_peer("a", k % 8, 1, "here", {"name": "n%d" % k}), _peer("b", k % 8, 1, "here", {"name": "m%d" % k}), _peer("c", (7 + k) % 8, 3)]})
		var f = _face(m, side, u, tag)
		var marks: Array = _marks(f, side)
		if k == 0:
			for mk in marks:
				base.append((mk["c"] as Vector2) - c)
		else:
			good = good and marks.size() == 3
			for i in range(mini(3, marks.size())):
				good = good and _near((marks[i]["c"] as Vector2) - c, (base[i] as Vector2).rotated(deg_to_rad(45.0 * float(k))), 0.1)
	check(good, "[%s] console 2: turning every wedge by k turns every mark about the centre by k x 45 degrees (k = 0..7), names do not matter" % tag)


func _bump(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	# (gd6 connect, owner 2026-11-17) the rim's bump IS the brain's compass cells (tick radar =
	# cx_activity), the brightest at 1: here cell 1 (the rose turned by my compass, 45)
	var cells: Array = [0.1, 0.9, 0.2, 0.05, 0.05, 0.05, 0.05, 0.1]
	var m = _model({"peers": [], "heading": 45.0, "radar": cells})
	var f = _face(m, side, u, tag)
	var rim: Array = _items(f, "polyline")
	var ok: bool = rim.size() == 8
	for k in range(mini(8, rim.size())):
		var want: float = 0.12 + 0.88 * float(cells[k]) / 0.9
		ok = ok and absf(rim[k]["color"].a - want) < 1e-5
	check(ok and absf(rim[1]["color"].a - 1.0) < 1e-6, "[%s] the brain's compass cells light the rim; the bump on cell 1" % tag)
	# (gd6 connect, owner 2026-11-17) the rim is the real heading ring: a reading with one handle that says it
	check(f.hit_at(_at(side, 90.0, 45.0)) == {"do": "heading"}, "[%s] the rim is a reading with one handle, the heading ring" % tag)


## A phone holds an idle together dictionary even before anyone is near.
func _idle_together(side: float, u: float, tag: String, uu: float, c: Vector2) -> void:
	for absent in [false, true]:
		var m = _model({"peers": [] if not absent else null, "heading": 45.0,
			"mesh": {"state": "absent" if absent else "on", "allow": absent},
			"together": {"phase": "idle", "roster": []}})
		var v: Dictionary = m.face_view(5)
		var f = _face(m, side, u, tag)
		check(v.get("joined") is Array and v.shell == null, "[%s] idle phone fixture reaches the joined array without a shell" % tag)
		check(f.hit_at(c) == {"do": "allow" if absent else "me"}, "[%s] idle phone keeps its centre handle (absent=%s)" % [tag, absent])
		# (gd6 connect, owner 2026-11-17) the heading ring is on Connect again, as a reading with one handle
		check(f.hit_at(_at(side, 90.0, 45.0)) == {"do": "heading"}, "[%s] idle phone: the heading ring is the rim's one handle" % tag)
		# (gd6 connect) no sweep: a hair turning on the model's clock read nothing
		check(v.sweep == null and not _items(f, "line").any(func(it): return _near(it.a, c, 0.01)), "[%s] idle phone draws no sweep" % tag)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A Share session never replaces Connect's two handles with leave or stop.
func _together(side: float, u: float, tag: String, _uu: float, _c: Vector2) -> void:
	var m = _model({"peers": [_peer("A", 0, 1)],
		"together": {"phase": "running", "kind": "rhythm", "by": "me", "roster": ["me", "A"]}})
	var f = _face(m, side, u, tag)
	_press(m, f, _at(side, UNK, 0.0), 100, u, tag)
	var acts: Array = Connect.acts_of(m, Connect.peer_row(m, "A")).map(func(a): return String(a.act))
	check(acts == ["chat", "match", "together", "leave"], "[%s] a session leaves only chat, match, together and leave %s" % [tag, str(acts)])
