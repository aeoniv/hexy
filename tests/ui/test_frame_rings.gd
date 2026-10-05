extends SceneTree
## THE RINGS OF 6, 8 AND 12 (wire-k, ui/frame_rings.gd), read from its plan:
##   ring of 12  lived .5, the present one brighter (with a glow), the future .08;
##               no day known = nothing drawn
##   ring of 6   six tracks; a level fills clockwise (clamped to 0..1, 0 = no fill);
##               an absent level draws the track only; the lowest is brighter;
##               a fed line's flash and its mark on the day
##   ring of 8   plain seats on 01; the human lights the circle of its seat, Hexy its
##               centre, at 0.45 + 0.55 x margin; an absent vote draws nothing; both on one seat
##               on 02-07 absent / dim / present seats, lit links, a pulse
##   frame       a ring that is hidden moves no seat; rings sit on their radii at
##               both sizes; no text, no emoji (the plan holds only lines and circles);
##               and the whole frame draws on an off-screen canvas item without error
##   kit         the colours and widths the frame uses are in the kit; the old names stay

const Rings = preload("res://ui/frame_rings.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Kit = preload("res://ui/kit.gd")

const SIZES: Array = [Vector2(412, 840), Vector2(360, 740)]

var failed: bool = false
var phone: Vector2 = SIZES[0]


## An off-screen canvas item: its _draw hands itself to the rings.
class Canvas:
	extends Control
	var views: Array = []
	var drawn: int = 0
	var rings: Variant = null

	func _draw() -> void:
		drawn = 0
		for v in views:
			rings.draw(self, v)
			drawn += 1


func _initialize() -> void:
	for sz in SIZES:
		phone = sz
		_hours()
		_needs()
		_seats()
		_votes()
		_links()
		_frame()
	_kit()
	await _draws()
	quit(1 if failed else 0)


func _view(size: Vector2, extra: Dictionary = {}) -> Dictionary:
	var v: Dictionary = {"layout": Frame.screen_layout(size.x, size.y)}
	v.merge(extra, true)
	return v


func _ops(view: Dictionary, ring: String, tag: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for op in Rings.plan(view):
		if String(op["ring"]) == ring and (tag == "" or String(op["tag"]) == tag):
			out.append(op)
	return out


func _hours() -> void:
	var v: Dictionary = _view(phone, {"hours": Frame.hour_phases(13.0 * 3600.0 + 25.0 * 60.0)})
	check(_ops(v, "hours", "lived").size() == 7 and _ops(v, "hours", "present").size() == 1 and _ops(v, "hours", "future").size() == 4,
		"13:25: seven periods lived, one present, four future")
	var alpha: Callable = func(tag: String) -> float: return (_ops(v, "hours", tag)[0]["color"] as Color).a
	check(is_equal_approx(alpha.call("lived"), 0.5) and is_equal_approx(alpha.call("future"), 0.08) and is_equal_approx(alpha.call("present"), 1.0), "lived .5, present 1, future .08")
	check((_ops(v, "hours", "present")[0]["color"] as Color) == Kit.HOUR_PRESENT and (_ops(v, "hours", "lived")[0]["color"] as Color).is_equal_approx(Color(Kit.HUMAN, 0.5)), "the present hour is the pale one, the lived ones the human's")
	check(_ops(v, "hours", "glow").size() == 1 and _ops(v, "hours", "glow")[0]["op"] == "glow_line", "the present hour has a glow")
	var widths: bool = true
	for op in _ops(v, "hours"):
		widths = widths and (op["op"] == "glow_line" or float(op["width"]) == 3.0)
	check(widths, "stroke 3")
	var radius_ok: bool = true
	var l: Dictionary = v["layout"]
	for op in _ops(v, "hours", "lived"):
		for p in (op["pts"] as PackedVector2Array):
			radius_ok = radius_ok and absf((p - (l["centre"] as Vector2)).length() - float(l["hours"])) < 1e-3
	check(radius_ok, "every hour arc lies on the hours radius, about the scene's centre")
	var first: Dictionary = _ops(v, "hours", "lived")[0]
	var pts: PackedVector2Array = first["pts"]
	check(absf(rad_to_deg((pts[0] - l["centre"]).angle_to(pts[pts.size() - 1] - l["centre"])) - 26.0) < 0.01, "each arc spans 26 degrees")
	check(_ops(_view(phone), "hours").is_empty(), "no day known: the ring of 12 draws nothing")
	check(_ops(_view(phone, {"hours": ["lived", "present"]}), "hours").is_empty(), "a list that is not twelve long is no day")
	check(_ops(_view(phone, {"hours": Frame.hour_phases(0.0), "show": {"hours": false}}), "hours").is_empty(), "a hidden ring draws nothing")
	var present_at: Array = []
	for c: Array in [[1, 1], [13, 7], [23, 0]]:
		var h: Array[String] = Frame.hour_phases(float(c[0] * 3600))
		var t: Dictionary = _view(phone, {"hours": h})
		present_at.append(_ops(t, "hours", "present").size() == 1 and h.find("present") == c[1])
	check(not present_at.has(false), "at 01:00, 13:00 and 23:00 exactly one period is present: 1, 7, 0")


func _needs() -> void:
	var levels: Array = [-1.0, 0.2, 0.5, 1.0, 2.0, 0.8]
	var needs: Array = []
	for lv in levels:
		needs.append({"level": lv})
	var v: Dictionary = _view(phone, {"needs": needs, "lowest": 0})
	check(_ops(v, "needs", "track").size() == 6, "six tracks")
	var fills: Array[Dictionary] = _ops(v, "needs", "level")
	var lines: Array = []
	for f in fills:
		lines.append(f["line"])
	check(lines == [1, 2, 3, 4, 5], "levels -1, .2, .5, 1, 2, .8: level 0 (-1 clamped) draws no fill; the others do")
	var sweeps: Array = []
	var l: Dictionary = v["layout"]
	for f in fills:
		var pts: PackedVector2Array = f["pts"]
		sweeps.append(int(round(rad_to_deg((pts[0] - l["centre"]).angle_to(pts[pts.size() - 1] - l["centre"])))))
	check(sweeps == [10, 25, 50, 50, 40], "read .2, .5, 1, 1 (2 clamped), .8 of a 50 degree arc: 10, 25, 50, 50, 40 degrees")
	var on_ring: bool = true
	for op in _ops(v, "needs"):
		for p in (op["pts"] as PackedVector2Array):
			on_ring = on_ring and absf((p - (l["centre"] as Vector2)).length() - float(l["needs"])) < 1e-3
	check(on_ring, "every need arc lies on the needs radius")
	var starts: Array = []
	for t in _ops(v, "needs", "track"):
		var pts: PackedVector2Array = t["pts"]
		var mid: Vector2 = (pts[0] + pts[pts.size() - 1]) / 2.0 - (l["centre"] as Vector2)
		starts.append(int(round(fposmod(rad_to_deg(atan2(mid.x, -mid.y)), 360.0))))
	check(starts == [300, 240, 180, 120, 60, 0], "the six arcs are centred on 300, 240, 180, 120, 60, 0")
	var low_track: Dictionary = _ops(v, "needs", "track")[0]
	var other_track: Dictionary = _ops(v, "needs", "track")[1]
	check((low_track["color"] as Color).is_equal_approx(Color(Kit.NEED_LOWEST, 0.65)) and (other_track["color"] as Color).is_equal_approx(Color(Kit.EDGE, 0.12)), "the lowest track is brighter (.65 against .12)")
	var low_fill: Array[Dictionary] = _ops(_view(phone, {"needs": [{"level": 0.3}, {"level": 0.9}], "lowest": 0}), "needs", "level")
	check((low_fill[0]["color"] as Color) == Kit.NEED_LOWEST and (low_fill[1]["color"] as Color).is_equal_approx(Color(Kit.EDGE, 0.5)), "the lowest level is full strength, the others .5")
	var absent: Dictionary = _view(phone, {"needs": [{"level": null}, {}, null, {"level": NAN}, {"level": "x"}, {"level": 0.0}]})
	check(_ops(absent, "needs", "track").size() == 6 and _ops(absent, "needs", "level").is_empty(), "an absent level (null, missing, NaN, text) or a zero level draws the track only")
	check(_ops(_view(phone), "needs", "track").size() == 6 and _ops(_view(phone), "needs", "level").is_empty(), "no levels at all: six bare tracks, no made-up fill")
	var flash: Dictionary = _view(phone, {"needs": [{"level": 0.6, "flash": 0.5}, {"level": 0.6}, {"level": null, "flash": 1.0}]})
	check(_ops(flash, "needs", "flash").size() == 1 and (_ops(flash, "needs", "flash")[0]["color"] as Color).is_equal_approx(Color(Kit.EDGE_LIT, 0.5)), "a fed line's flash lights its own fill, at its own strength; an absent line cannot flash")
	var day: Dictionary = _view(phone, {"needs": [{"level": 0.6, "day": true}, {"level": 0.6}]})
	var dots: Array[Dictionary] = _ops(day, "needs", "day")
	check(dots.size() == 2 and dots[1]["op"] == "disc" and absf(((dots[1]["c"] as Vector2) - (day["layout"]["centre"] as Vector2)).length() - (float(day["layout"]["needs"]) + 7.0)) < 1e-3,
		"a line fed today carries one small mark just outside its arc (needs + 7)")
	var clear: bool = true
	for s: Vector2 in SIZES:
		var lay: Dictionary = Frame.screen_layout(s.x, s.y)
		clear = clear and float(lay["needs"]) + 7.0 + 2.0 + 3.0 < float(lay["depth"]) - 5.0
	check(clear, "the day's mark and its glow stay inside the chords' clearance at both sizes")


func _seats() -> void:
	for s: Vector2 in SIZES:
		var tag: String = "%d x %d" % [int(s.x), int(s.y)]
		var v: Dictionary = _view(s, {"plain": true})
		var l: Dictionary = v["layout"]
		var plain: Array[Dictionary] = _ops(v, "seats", "plain")
		check(plain.size() == 8 and _ops(v, "seats").size() == 8, "%s: 01: eight plain circles, nothing else on the seats" % tag)
		var placed: bool = true
		var i: int = 0
		for seat in Frame.SEAT_ORDER:
			var want: Vector2 = (l["centre"] as Vector2) + Frame.polar(l["r"], 45.0 * i)
			var got: Dictionary = {}
			for op in plain:
				if int(op["seat"]) == seat:
					got = op
			placed = placed and not got.is_empty() and (got["c"] as Vector2).distance_to(want) < 1e-3
			i += 1
		check(placed, "%s: seats sit on the ring at 0, 45, ... 315 from the top, Heaven first" % tag)
		check(is_equal_approx(plain[0]["width"], 1.75) and (plain[0]["color"] as Color).is_equal_approx(Kit.SEAT_PLAIN), "%s: a plain seat is a 1.75 px rim of rgba(142,163,181,.48)" % tag)
	var states: Dictionary = _view(phone, {"seats": [{"state": "present"}, {"state": "dim", "alpha": 0.3}, {"state": "absent"}, {}, null, {"state": "nonsense"}, {"state": "present", "pulse": 0.5}, {"state": "present", "pulse": 1.0}]})
	var tags: Dictionary = {}
	for op in _ops(states, "seats"):
		if String(op["tag"]) != "well":
			tags[int(op["seat"])] = tags.get(int(op["seat"]), []) + [String(op["tag"])]
	check(tags[0] == ["present"] and tags[1] == ["dim"] and tags[2] == ["absent"] and tags[3] == ["absent"] and tags[4] == ["absent"] and tags[5] == ["absent"],
		"present / dim / absent; a seat with no state, or an unknown one, is absent (nothing made up)")
	check(tags[6] == ["present", "pulse"] and tags[7] == ["present"], "a pulse in 0..1 adds one ring; at 1 it is over")
	var dashed: Array[Dictionary] = _ops(states, "seats", "absent")
	check(dashed[0]["dash"] == true and _ops(states, "seats", "present")[0]["dash"] == false, "an absent seat's rim is dashed, a present one solid")
	var dim: Dictionary = {}
	for op in _ops(states, "seats", "dim"):
		dim = op
	check((dim["color"] as Color).is_equal_approx(Color(Kit.SEAT_DIM, Kit.SEAT_DIM.a * 0.3)), "a seat's alpha (0.3 off the face) fades its rim")
	var pulse: Array[Dictionary] = _ops(states, "seats", "pulse")
	check(pulse.size() == 1 and absf(float(pulse[0]["r"]) - 13.0 * 1.4) < 1e-3 and (pulse[0]["color"] as Color).is_equal_approx(Color(Kit.EDGE, 0.5)), "half way a pulse is 1.4 x the circle at half opacity")
	var plain_pulse: Dictionary = _view(phone, {"plain": true, "seats": [{"pulse": 0.5}]})
	check(_ops(plain_pulse, "seats", "pulse").is_empty(), "01 pulses nothing")


func _votes() -> void:
	for margin in [null, "0.5", true, NAN, INF, [], {}]:
		check(_ops(_view(phone, {"plain": true, "votes": {"human": {"seat": 0, "present": true, "margin": margin}}}), "votes").is_empty(), "absent or invalid margin draws no vote %s" % str(margin))
	check(_ops(_view(phone, {"plain": true, "votes": {"hexy": {"seat": 0, "present": true}}}), "votes").is_empty(), "missing margin draws no vote")
	var vote: Callable = func(seat: int, margin: float) -> Dictionary: return {"seat": seat, "margin": margin, "present": true}
	var v: Dictionary = _view(phone, {"plain": true, "votes": {"human": vote.call(3, 0.3), "hexy": vote.call(6, 1.0)}})
	var l: Dictionary = v["layout"]
	var away: Dictionary = v.duplicate(true)
	away.plain = false
	check(_ops(away, "votes").is_empty(), "election marks are absent away from 01")
	var human: Array[Dictionary] = _ops(v, "votes", "human")
	var hexy: Array[Dictionary] = _ops(v, "votes", "hexy")
	check(human.size() == 2 and hexy.size() == 2, "pick it up: the human on seat 3 and Hexy on seat 6, two marks each (a glow and the mark)")
	check((human[1]["color"] as Color).is_equal_approx(Color(Kit.HUMAN, 0.615)) and (hexy[1]["color"] as Color).is_equal_approx(Color(Kit.ACCENT, 1.0)), "at opacity .615 (margin .3) and 1 (margin 1)")
	check(human[1]["op"] == "circle" and is_equal_approx(human[1]["width"], 2.5) and hexy[1]["op"] == "disc" and is_equal_approx(hexy[1]["r"], 8.0),
		"the human lights the circle of its seat (2.5 px), Hexy lights its centre (a 16 px dot)")
	check((human[1]["c"] as Vector2).distance_to((l["centre"] as Vector2) + Frame.seat_point(3, l["r"])) < 1e-3 and (hexy[1]["c"] as Vector2).distance_to((l["centre"] as Vector2) + Frame.seat_point(6, l["r"])) < 1e-3,
		"each on its own seat")
	var flat: Dictionary = _view(phone, {"plain": true, "votes": {"human": null, "hexy": vote.call(4, 0.5)}})
	check(_ops(flat, "votes", "human").is_empty() and _ops(flat, "votes", "hexy").size() == 2, "lay it flat: Hexy on seat 4, no human mark")
	var back: Dictionary = _view(phone, {"plain": true, "votes": {"human": vote.call(4, 0.5), "hexy": vote.call(4, 0.5)}})
	var one_seat: bool = (_ops(back, "votes", "human")[1]["c"] as Vector2).is_equal_approx(_ops(back, "votes", "hexy")[1]["c"] as Vector2)
	check(one_seat and _ops(back, "votes").size() == 4, "back from half an hour face down: both on seat 4, one seat carrying both")
	check(_ops(_view(phone, {"plain": true, "votes": {"human": null, "hexy": null}}), "votes").is_empty() and _ops(_view(phone, {"plain": true}), "votes").is_empty(),
		"nothing sensed: no marks")
	var unfed: Dictionary = _view(phone, {"plain": true, "votes": {"human": {"seat": 0, "margin": 1.0, "score": 1.0}, "hexy": {"seat": 0, "margin": 1.0, "present": false}}})
	check(_ops(unfed, "votes").is_empty(), "a missing or false presence gate never lights Earth")
	var faint: Dictionary = _view(phone, {"plain": true, "votes": {"human": vote.call(2, 0.0), "hexy": null}})
	check((_ops(faint, "votes", "human")[1]["color"] as Color).is_equal_approx(Color(Kit.HUMAN, 0.45)), "margin 0 is opacity .45")


func _links() -> void:
	var v: Dictionary = _view(phone, {})
	var all: Array[Dictionary] = _ops(v, "links")
	var arcs: int = 0
	var chords: int = 0
	var alphas_ok: bool = true
	for op in all:
		var c: Color = op["color"]
		match String(op["tag"]):
			"arc":
				arcs += 1
				alphas_ok = alphas_ok and is_equal_approx(c.a, 0.25) and float(op["width"]) == 1.0
			"chord":
				chords += 1
				alphas_ok = alphas_ok and is_equal_approx(c.a, 0.1) and float(op["width"]) == 1.0
	check(all.size() == 12 and arcs == 6 and chords == 6 and alphas_ok, "twelve links: six arcs at .25, six chords at .1, 1 px")
	var lit: Dictionary = _view(phone, {"links": [{"on": true}, {"shine": true}, {}, null]})
	var lit_ops: Array[Dictionary] = _ops(lit, "links", "lit")
	check(lit_ops.size() == 2 and float(lit_ops[0]["width"]) == 2.0 and is_equal_approx((lit_ops[0]["color"] as Color).a, 1.0), "a lit or shining link is 2 px at full opacity")
	var l: Dictionary = v["layout"]
	var clear: bool = true
	for op in all:
		for p in (op["pts"] as PackedVector2Array):
			clear = clear and ((p - (l["centre"] as Vector2)).length() > float(l["inner"]))
	check(clear, "no link reaches the content disc")


func _frame() -> void:
	for s: Vector2 in SIZES:
		var tag: String = "%d x %d" % [int(s.x), int(s.y)]
		var full: Dictionary = _view(s, {"hours": Frame.hour_phases(40000.0), "needs": [{"level": 0.5}, {"level": 0.1}, {"level": 0.9}, {"level": null}, {"level": 0.3}, {"level": 0.7}],
			"lowest": 1, "seats": [{"state": "present"}, {"state": "present"}, {"state": "dim"}, {"state": "absent"}, {"state": "present"}, {"state": "present"}, {"state": "present"}, {"state": "present"}],
			"votes": {"human": {"seat": 3, "margin": 0.2, "present": true}, "hexy": null}})
		var l: Dictionary = full["layout"]
		var seat_pos: Array = _positions(full)
		for hide: Dictionary in [{"needs": false}, {"hours": false}, {"needs": false, "hours": false}, {"parts": true}]:
			var t: Dictionary = full.duplicate()
			t["show"] = hide
			check(_positions(t) == seat_pos, "%s: hiding %s moves no seat" % [tag, str(hide)])
		var hidden: Dictionary = full.duplicate()
		hidden["show"] = {"needs": false, "hours": false, "parts": false}
		check(Rings.plan(hidden).is_empty(), "%s: all three hidden, nothing is drawn" % tag)
		var ring_ok: bool = true
		var centre: Vector2 = l["centre"]
		for op in Rings.plan(full):
			var ring: String = String(op["ring"])
			if op.has("pts") and ring in ["needs", "hours"]:
				var want: float = float(l[ring])
				for p in (op["pts"] as PackedVector2Array):
					ring_ok = ring_ok and absf((p - centre).length() - want) < 1e-3
		check(ring_ok, "%s: the six arcs sit on the needs radius (%d), the twelve on the hours radius (%d)" % [tag, int(l["needs"]), int(l["hours"])])
		var kinds: Dictionary = {}
		for op in Rings.plan(full):
			kinds[String(op["op"])] = true
		check(kinds.keys().all(func(k: String) -> bool: return k in ["line", "glow_line", "circle", "disc", "glow"]), "%s: the frame is lines and circles only: no text, no glyph" % tag)
		var inside: bool = true
		var bounds: Rect2 = l["scene"]
		for op in Rings.plan(full):
			if op.has("pts"):
				for p in (op["pts"] as PackedVector2Array):
					inside = inside and bounds.has_point(p)
			elif op.has("c"):
				inside = inside and bounds.has_point(op["c"] as Vector2)
		check(inside, "%s: everything lies inside the scene: nothing crosses the dials band or the chat band" % tag)
	check(Rings.plan({}).is_empty() and Rings.plan({"layout": {}}).is_empty(), "no layout, no plan")


## The seats' circles in the plan, by seat, so two views can be compared.
func _positions(view: Dictionary) -> Array:
	var out: Array = []
	for op in Rings.plan(view):
		if String(op["ring"]) == "seats":
			out.append([op["seat"], op["c"], op["r"]])
	return out


func _kit() -> void:
	var kept: bool = Kit.INK == Color("#f0f6fc") and Kit.ACCENT == Color("#38bdf8") and Kit.GOLD == Color("#f59e0b") and Kit.EMERALD == Color("#10b981") and Kit.PURPLE == Color("#a855f7")
	kept = kept and Kit.FACE == Color("#0b1626") and Kit.FACE_ACTIVE == Color("#16304a") and Kit.EDGE == Color("#5aa9d6") and Kit.GREY.a == 1.0 and Kit.FAINT == 0.3 and Kit.MONO != null
	check(kept, "the kit keeps its old names and values")
	check(Kit.HUMAN == Color("#a8dbe8") and Kit.NEED_LOWEST == Color("#c3efff") and Kit.HOUR_PRESENT == Color("#e1f7ff") and Kit.WELL == Color("#071321"), "the human, lowest-need and present-hour colours of the drawings")
	check(is_equal_approx(Kit.HEX_FILL.a, 0.28) and is_equal_approx(Kit.HEX_SOLID.a, 0.65) and is_equal_approx(Kit.HEX_SOLID_STRONG.a, 0.77) and is_equal_approx(Kit.HEX_REC.a, 0.47) and is_equal_approx(Kit.HEX_LEVEL.a, 0.66),
		"the hexagon's body strengths .28 .65 .77 .47 .66")
	check(Kit.W_NEED == 4.0 and Kit.W_HOUR == 3.0 and Kit.W_LINK == 1.0 and Kit.W_LINK_ON == 2.0 and Kit.W_SEAT == 1.75 and Kit.W_SEAT_HUMAN == 2.5 and Kit.W_HEX == 2.0 and Kit.W_EDGE_LIT == 3.0 and Kit.W_EDGE_RUN == 4.0,
		"the line widths: need 4, hour 3, link 1 / 2, seat 1.75, human 2.5, hexagon rim 2, edges 2 / 3 / 4")
	check(Kit.A_NEED_TRACK == 0.12 and Kit.A_NEED_LEVEL == 0.5 and Kit.A_HOUR_LIVED == 0.5 and Kit.A_HOUR_FUTURE == 0.08 and Kit.A_LINK == 0.25 and Kit.A_LINK_CHORD == 0.1, "the stroke opacities")


func _draws() -> void:
	var canvas: Canvas = Canvas.new()
	canvas.size = Vector2(412, 840)
	canvas.rings = Rings
	root.add_child(canvas)
	var vote: Dictionary = {"seat": 3, "margin": 0.4, "present": true}
	for s: Vector2 in SIZES:
		var states: Array = []
		for i in range(8):
			states.append({"state": ["present", "dim", "absent"][i % 3], "alpha": 1.0 if i < 4 else 0.3, "pulse": 0.4 if i == 2 else -1.0})
		canvas.views.append(_view(s, {"hours": Frame.hour_phases(50000.0), "needs": [{"level": 0.5, "flash": 0.4, "day": true}, {"level": 0.0}, {"level": 1.0}, {"level": null}, {"level": 0.2}, {"level": 0.9}], "lowest": 4,
			"plain": false, "seats": states, "links": [{"on": true}, {"shine": true}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}], "votes": {"human": vote, "hexy": vote}}))
		canvas.views.append(_view(s, {"plain": true, "votes": {"human": vote, "hexy": {"seat": 4, "margin": 1.0, "present": true}}, "hours": Frame.hour_phases(0.0)}))
		canvas.views.append(_view(s, {"show": {"parts": false}, "u": 0.874}))
		canvas.views.append(_view(s, {}))
	for v in canvas.views:
		var ops: Array = Rings.plan(v)
		var correct: bool = true
		var centre: Vector2 = v.layout.centre
		for op in ops:
			if op.ring == "seats":
				correct = correct and op.c.distance_to(centre + Frame.seat_point(op.seat, v.layout.r)) < 0.001
				if op.tag == "absent":
					correct = correct and op.dash and op.color.a > 0.0
			if op.ring == "votes":
				correct = correct and v.get("plain", false) and op.c.distance_to(centre + Frame.seat_point(v.votes[op.tag].seat, v.layout.r)) < 0.001
			if op.ring in ["hours", "needs"] and op.has("pts"):
				for point in op.pts:
					correct = correct and absf(point.distance_to(centre) - float(v.layout[op.ring])) < 0.001
		check(correct and not ops.is_empty(), "draw plan keeps every seat, vote and arc at its prescribed place and state")
	var want: int = canvas.views.size()
	canvas.queue_redraw()
	await process_frame
	await process_frame
	check(canvas.drawn == want, "the whole frame draws on an off-screen canvas item without error: %d views at two sizes (%d drawn)" % [want, canvas.drawn])
	canvas.queue_free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
