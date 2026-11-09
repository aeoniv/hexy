extends SceneTree
const Style = preload("res://ui/style.gd")
## 06 SHARE DRAWN (face-l3, ui/faces/face_share.gd), headless, off-screen, at the two discs of the frame:
## 232 px (412 x 840, u 1) and 180 px (360 x 740, u .874), plus the old host's larger square.
## The face is built from the model's own view (the tick shapes of reports/wire-a.md), and a state is
## reached the way a person reaches it: through the face's hits and the tap ids (hit_at -> face_tap).
##   doors     pay, rhythm, song and shot around the wallet cell;
##             the 64 board around as plain ticks, every 8th gold; the kinds are pieces (circles) on the
##             board, one changing line from my figure; a move = the arc from my figure to its becoming
##   kinds     solid, outlined, dim; the chosen kind glows
##   nodes     one per Hexy linked directly at .62 of the radius from 30 degrees; kind, node, node sends
##   transfers a line and a hexagon by the event's state (console 10)
##   exchange  its hexagon walks node -> centre by step; confirm / refuse and retry are handles
##   frame     nothing beyond the circle of radius size / 2; every hit has a tap id the model lists

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Share = preload("res://scripts/integration/model/share.gd")
const FaceScript = preload("res://ui/faces/face_share.gd")
const Kit = preload("res://ui/kit.gd")
## The two discs of the frame, and a larger square (the host before the frame lane): side, u.
const SIZES: Array = [[232.0, 1.0], [180.0, 0.874], [300.0, 1.0]]
const KINDS: Array = ["skill", "coin", "history", "figure", "song", "shot"]
## cut map 06.1: cell k of the coin cluster, CSS px (honeycomb x .23).
const COIN_AT: Dictionary = {0: Vector2(0.0, 0.0), 1: Vector2(6.9, 3.98), 2: Vector2(0.0, 7.97), 3: Vector2(-6.9, 3.98), 4: Vector2(-6.9, -3.98),
	5: Vector2(0.0, -7.97), 6: Vector2(6.9, -3.98), 18: Vector2(13.8, 0.0)}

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
	for sz in SIZES:
		_run(float(sz[0]), float(sz[1]))
	check(bad.is_empty() and audited > 80, "every drawn item lies inside the circle of radius size / 2 and every hit has a tap id the model lists (%d views, %s)" % [audited, str(bad.slice(0, 4))])
	quit(1 if failed else 0)


# --- helpers -------------------------------------------------------------------------------

func _peer(id: String, wedge: Variant, hops: int, extra: Dictionary = {}) -> Dictionary:
	var p: Dictionary = {"id": id, "name": "hexy-" + id, "ring": "here", "band": "here", "bearing": null, "wedge": wedge, "hexagram": null, "d": null,
		"linked": hops == 1, "hops": hops, "direct": hops == 1, "via": "" if hops == 1 else "A", "skills": [], "near_s": 12.0}
	p.merge(extra, true)
	return p


func _wallet(balance: int, entries: Array = [], hours: int = 0) -> Dictionary:
	return {"balance": balance, "entries": entries, "holds": {"skills": 0, "coins": balance, "history_hours": hours}}


func _chain(n: int, prefix: String = "e") -> Array:
	var out: Array = []
	for i in range(n):
		out.append({"id": "%s%d" % [prefix, i], "kind": "mint", "parents": ["%s%d" % [prefix, i - 1] if i > 0 else "", "%s%d" % [prefix, i - 2] if i > 1 else ""], "void": false})
	return out


func _ev(id: String, dir: String, peer: String, state: String) -> Dictionary:
	return {"id": id, "dir": dir, "item": "wave", "peer": peer, "peer_name": "hexy-" + peer, "state": state, "why": null}


func _model(extra: Dictionary, rec: Object = null) -> Object:
	var m = ScreenModel.new()
	if rec != null:
		m.ring = rec
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk["X"] = 9  # (sh1) the pieces stand one changing line from my figure: none without it
	tk.merge(extra, true)
	m.update(tk, 0)
	m.turn_until_ms = 0
	m.go(6, 0)
	m.turn_until_ms = 0
	return m


## The tick changes (the app's own clock), the model is told, the face is built again.
func _tick(m: Object, extra: Dictionary, now: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk["mesh"] = {"state": "on", "why": null, "allow": false}
	tk["X"] = 9
	tk.merge(extra, true)
	m.update(tk, now)


func _face(m: Object, side: float, u: float, tag: String):
	var f = FaceScript.new()
	f.size = Vector2(side, side)
	f.show_view(m.face_view(6), u)
	_f_now = f
	_audit(f, tag)
	return f


func _redraw(m: Object, f, u: float, tag: String) -> void:
	f.show_view(m.face_view(6), u)
	_f_now = f
	_audit(f, tag)


## A person's touch: the action under `p`, said to the model, the face drawn again.
func _press(m: Object, f, p: Vector2, now: int, u: float, tag: String) -> Dictionary:
	var a: Dictionary = f.hit_at(p)
	if not a.is_empty():
		m.face_tap(a, now)
	_redraw(m, f, u, tag)
	return a


func _at(side: float, units: float, deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return Vector2(side / 2.0, side / 2.0) + Vector2(sin(a), -cos(a)) * units * side / 200.0


var _f_now = null
func _kind_at(_side: float, _u: float, i: int) -> Vector2:
	return _f_now.kind_at(i)


func _items(f, type: String) -> Array:
	return (f.items as Array).filter(func(it): return it["type"] == type)


func _words(f) -> Array:
	return _items(f, "text").map(func(it): return String(it["text"]))


func _same_rgb(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) < 0.01 and absf(a.g - b.g) < 0.01 and absf(a.b - b.b) < 0.01


func _near(a: Vector2, b: Vector2, tol: float = 0.06) -> bool:
	return a.distance_to(b) <= tol


func _bbox(it: Dictionary) -> Rect2:
	var pts: PackedVector2Array = it["pts"]
	var r: Rect2 = Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


## Polys whose box is w x h CSS px (times u) and whose fill is `color` (alpha above `min_a`).
func _polys(f, w: float, h: float, u: float, color: Color, min_a: float = 0.5) -> Array:
	return _items(f, "poly").filter(func(it): return absf(_bbox(it).size.x - w * u) < 0.02 and absf(_bbox(it).size.y - h * u) < 0.02 and _same_rgb(it["fill"], color) and it["fill"].a > min_a)


## The cell of a kind (its poly about `at`: 40 x 46, or 38 x 44 when only its rim is drawn).
func _cell(f, at: Vector2, u: float) -> Dictionary:
	for it in _items(f, "poly"):
		var b: Rect2 = _bbox(it)
		if _near(b.get_center(), at, 0.05) and (absf(b.size.x - 40.0 * u) < 0.05 or absf(b.size.x - 38.0 * u) < 0.05):
			return it
	return {}


func _kind_state(f, at: Vector2, _u: float) -> String:
	for it in _items(f, "circle"):
		if _near(it["c"], at, 0.05) and not _same_rgb(it["color"], Kit.HEX_GLOW):
			if bool(it["filled"]):
				return "solid"
			return "dim" if float(it["dash"]) > 0.0 else "outline"
	return "none"


## Every item inside the disc and every hit with an id of the model, noted in `bad`.
func _audit(f, tag: String) -> void:
	audited += 1
	var c: Vector2 = f.size / 2.0
	var reach: float = f.size.x / 2.0 + 0.5
	var allowed: Array = Array(Share.TAPS)
	for it in f.items:
		var pts: Array = []
		var pad: float = 0.0
		match String(it["type"]):
			"arc":
				if (it["c"] as Vector2).distance_to(c) + float(it["r"]) + float(it["width"]) / 2.0 > reach:
					bad.append("%s arc" % tag)
				continue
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


func _run(side: float, u: float) -> void:
	var tag: String = "%d px" % int(side)
	_fresh(side, u, tag)
	_coins(side, u, tag)
	_web(side, u, tag)
	_kinds(side, u, tag)
	_nodes_and_sending(side, u, tag)
	_transfers(side, u, tag)
	_exchange(side, u, tag)


func _fresh(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	var m = _model({"wallet": _wallet(0), "records": [], "peers": [], "events": []})
	var f = _face(m, side, u, tag)
	var cells: Array = _items(f, "poly").filter(func(it): return it["pts"].size() == 6)
	check(cells.size() == 7, "[%s] the Share doors and wallet use one 7-cell honeycomb (%d)" % [tag, cells.size()])
	var centre_cell: Array = cells.filter(func(it): return _near(_bbox(it).get_center(), c, 0.05))
	check(centre_cell.size() == 1, "[%s] the wallet cell at the centre" % tag)
	var words: Array = _words(f)
	check(words.slice(0, 1) == ["0"] and words.slice(1) == ["pay", "start", "rhythm", "start", "song", "start", "shot", "start", "look", "start", "live", "start"], "[%s] (port batch 2: six cells) the words are the coin count and Share doors, each with its start (%s)" % [tag, str(words)])
	var ticks: Array = _items(f, "line").filter(func(it): return (it["b"] as Vector2).distance_to(c) > side / 2.0 * 0.91)
	# (share refactor, owner 2026-11-09) no rings on Share: the board is not drawn here
	check(ticks.is_empty(), "[%s] no board ring and no ticks on Share (%d)" % [tag, ticks.size()])
	var placed: bool = true
	for i in range(6):
		placed = placed and f.hit_at(f.kind_at(i)) == {"do": "pick", "kind": KINDS[i]}
	check(placed and f.hits.size() == 12, "[%s] (port batch 2) six kinds and six Share cells are handles" % tag)
	var m0 = _model({"X": null, "wallet": _wallet(0)})
	var f0 = _face(m0, side, u, tag)
	check(f0.hits.filter(func(h): return h.action.do == "pick").is_empty(), "[%s] no figure: the pieces have no square and are not drawn" % tag)
	_f_now = f
	var door_hit: Array = f.hits.filter(func(h): return h.action == {"do": "activity_door", "act": "rhythm"})
	check(door_hit.size() == 1, "[%s] rhythm has one Share door handle" % tag)
	_f_now = f
	check(_items(f, "rect").is_empty(), "[%s] no rectangles" % tag)
	var m2 = _model({"wallet": null})
	var f2 = _face(m2, side, u, tag)
	var dashed: Array = _items(f2, "poly").filter(func(it): return float(it["dash"]) > 0.0 and _near(_bbox(it).get_center(), c, 0.05))
	check(dashed.size() == 1 and dashed[0]["fill"].a == 0.0, "[%s] no readable wallet: the wallet cell is dashed, nothing inside" % tag)


func _coins(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	for n in [1, 19, 1000000]:
		var m = _model({"wallet": _wallet(n)})
		var f = _face(m, side, u, tag)
		var printed: Array = _items(f, "text").filter(func(it): return it["text"] == str(n) and (it["rect"] as Rect2).get_center().distance_to(c) < side * 0.1)
		check(printed.size() == 1, "[%s] %d coins: the exact count read in the wallet cell" % [tag, n])


## Share's acts keep add-ons on Live; the board's move remains a reading.
func _web(side: float, u: float, tag: String) -> void:
	var addons: Array = [{"id": "ixvoice", "source": "sound", "on": true, "missing": [], "why": null},
		{"id": "ixvoice", "source": "sound", "on": false, "offer": true, "missing": [], "why": null},
		{"id": "hexy_sight", "source": "sight", "on": true, "missing": [], "why": null}]
	var rec := Rec.new()
	var m = _model({"wallet": _wallet(2), "addons": addons, "X": 9, "becoming": 13}, rec)
	var v: Dictionary = m.face_view(6)
	check(not v.has("doors") and (v["activity_doors"] as Array).map(func(d): return d["name"]) == ["pay", "rhythm", "song", "shot", "look", "live"],
		"[%s] (port batch 2: + look, live) Share shows only its own act doors" % tag)
	var f = _face(m, side, u, tag)
	check(f.hits.filter(func(h): return h.action.do == "door_addon").is_empty(), "[%s] Share offers no add-on handle" % tag)
	var moves: Array = _items(f, "arc").filter(func(it): return _same_rgb(it["color"], Style.AMBER))
	check(moves.is_empty(), "[%s] no board, so no move arc on Share" % tag)
	m.tick["together"] = {"phase": "offered", "kind": "rhythm", "offer": {"by": "p1", "kind": "rhythm", "act": "a1", "at": 105000}}
	f.show_view(m.face_view(6), u)
	_f_now = f
	check(f.hits.any(func(h): return h.action.do == "join_offer"), "[%s] the offered rhythm has a join handle" % tag)
	m.face_tap({"do": "join_offer"}, 6)
	check(rec.calls.has(["act_join", {"by": "p1"}]), "[%s] the Share join handle reaches the act" % tag)
	m.tick["together"] = {"phase": "counting", "kind": "rhythm", "count": 3, "offer": null, "buzz": false}
	f.show_view(m.face_view(6), u)
	check(_words(f).has("3"), "[%s] Share draws the room countdown" % tag)
	m.tick["together"]["buzz"] = true
	f.show_view(m.face_view(6), u)
	check(_words(f).has("buzz"), "[%s] Share draws the successful buzz mark" % tag)


func _kinds(side: float, u: float, tag: String) -> void:
	var rec := Rec.new()
	var extra: Dictionary = {"records": [{"name": "a"}, {"name": "b"}, {"name": "c"}], "wallet": _wallet(3, [], 5), "peers": [_peer("p1", 0, 1)], "events": []}
	var m = _model(extra, rec)
	var f = _face(m, side, u, tag)
	var want: Array = ["solid", "outline", "outline", "dim", "dim", "dim"]
	var got: Array = []
	for i in range(6):
		got.append(_kind_state(f, _kind_at(side, u, i), u))
	check(got == want, "[%s] console 8: a skill held with a Hexy linked directly is solid; a coin and the hours held but not by hand outlined; a figure, a song, a shot dim (%s)" % [tag, str(got)])
	# Choosing a kind, by touching it.
	_tick(m, extra, 20)
	_redraw(m, f, u, tag)
	var glow: Array = _items(f, "circle").filter(func(it): return _same_rgb(it["color"], Kit.HEX_GLOW) and is_equal_approx(it["color"].a, 0.5) and not it["filled"])
	check(glow.is_empty(), "[%s] no kind is chosen: no glow" % tag)
	_press(m, f, _kind_at(side, u, 0), 30, u, tag)
	glow = _items(f, "circle").filter(func(it): return _same_rgb(it["color"], Kit.HEX_GLOW) and is_equal_approx(it["color"].a, 0.5) and not it["filled"])
	check(m.face_view(6)["chosen"] == "skill" and glow.size() == 1 and _near(glow[0]["c"], _kind_at(side, u, 0), 0.05)
		and m.chat_line(30)["text"] == "Hexy · choose a linked Hexy for a", "[%s] touching the skill chooses it: it glows and the chat says to choose a Hexy" % tag)
	_press(m, f, _kind_at(side, u, 1), 40, u, tag)
	check(m.chat_line(40)["text"] == "Hexy · a coin pays only for a skill" and m.face_view(6)["chosen"] == "", "[%s] the coin cannot go by hand: the chat says why and nothing is chosen" % tag)
	_press(m, f, _kind_at(side, u, 3), 50, u, tag)
	check(m.chat_line(50)["text"] == "Hexy · no figure held", "[%s] a kind not held says so" % tag)


func _nodes_and_sending(side: float, u: float, tag: String) -> void:
	var uu: float = side / 200.0
	var rec := Rec.new()
	var extra: Dictionary = {"records": [{"name": "wave"}], "wallet": _wallet(3), "peers": [_peer("p1", 0, 1)], "events": []}
	var m = _model(extra, rec)
	var f = _face(m, side, u, tag)
	# (share refactor) a named dot, filled while it is the Hexy chosen (here the only one, chosen by itself)
	var nodes: Array = _items(f, "circle").filter(func(it): return bool(it["filled"]) and absf(float(it["r"]) - 5.0 * uu) < 0.01)
	check(nodes.size() == 1 and _near(nodes[0]["c"], f.node_at(0, 1), 0.01), "[%s] one Hexy linked directly is one node" % tag)
	check(f.hit_at(nodes[0]["c"]) == {"do": "to", "id": "p1", "name": "hexy-p1", "linked": true} and f.hits.size() == 13, "[%s] (port batch 2: six cells) the node is a handle for its Hexy" % tag)
	var m3 = _model({"peers": [_peer("p1", 0, 1), _peer("p2", 1, 1), _peer("p3", 2, 1), _peer("p4", 3, 2)], "wallet": _wallet(0)})
	var f3 = _face(m3, side, u, tag)
	var three: Array = _items(f3, "circle").filter(func(it): return absf(float(it["r"]) - 5.0 * uu) < 0.01)
	var ok: bool = three.size() == 3
	for i in range(mini(3, three.size())):
		ok = ok and _near(three[i]["c"], f3.node_at(i, 3), 0.01)
	check(ok, "[%s] three Hexys linked directly are three nodes; one heard through another has none" % tag)
	_f_now = f
	# A kind, then its node twice: the person's path through the face.
	_press(m, f, _kind_at(side, u, 0), 100, u, tag)
	check(m.face_view(6)["chosen"] == "skill" and rec.calls.is_empty(), "[%s] console 9: the skill is chosen; nothing is sent" % tag)
	_press(m, f, nodes[0]["c"], 200, u, tag)
	check(rec.calls.is_empty() and m.chat_line(200)["text"] == "Hexy · send wave to hexy-p1; touch their node again to confirm", "[%s] console 9: the first touch of the node says what goes where and sends nothing" % tag)
	_press(m, f, nodes[0]["c"], 300, u, tag)
	check(rec.calls == [["share_send", {"record": "wave", "peer": "p1"}]], "[%s] console 9: the second touch of the node sends the skill" % tag)
	# A node touched with no kind chosen.
	var m4 = _model(extra, Rec.new())
	var f4 = _face(m4, side, u, tag)
	_press(m4, f4, nodes[0]["c"], 10, u, tag)
	check(String(m4.chat_line(10)["text"]).contains("selected; choose an act") and String(m4.face_view(6)["selected_peer"]) == "p1",
		"[%s] a node touched before a kind selects the linked Hexy" % tag)


## A hexagon on its way: the filled one (7 x 8 CSS px, the coin's colour) or the hollow one of an offer that waits.
func _is_flight(it: Dictionary, u: float) -> bool:
	var b: Rect2 = _bbox(it)
	if absf(b.size.x - 7.0 * u) < 0.02 and absf(b.size.y - 8.0 * u) < 0.02 and _same_rgb(it["fill"], Kit.COIN):
		return true
	return it["fill"].a == 0.0 and _same_rgb(it["stroke"], Kit.COIN)


func _flights(f, u: float) -> Array:
	return _items(f, "poly").filter(func(it): return _is_flight(it, u))


func _line_to(f, a: Vector2, b: Vector2) -> Array:
	return _items(f, "line").filter(func(it): return _near(it["a"], a, 0.01) and _near(it["b"], b, 0.01))


func _transfers(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	var base: Dictionary = {"records": [{"name": "wave"}], "wallet": _wallet(3), "peers": [_peer("p1", 0, 1)]}
	var m = _model(base)
	var f = _face(m, side, u, tag)
	var node: Vector2 = f.node_at(0, 1)
	check(_flights(f, u).is_empty() and _line_to(f, c, node).is_empty(), "[%s] nothing sent: no line to the node, no hexagon" % tag)
	var cases: Array = [["pending", true, 0.9, 1.0], ["delivered", false, 1.0, 1.0], ["kept", false, 1.0, 1.0], ["failed", true, 0.5, 0.72], ["refused", true, 0.5, 0.72]]
	for cs in cases:
		var e: Dictionary = base.duplicate()
		e["events"] = [_ev("t1", "out", "p1", String(cs[0]))]
		_tick(m, e, 10)
		_redraw(m, f, u, tag)
		var fl: Array = _flights(f, u)
		var line: Array = _line_to(f, c, node)
		var want: Vector2 = c + (node - c) * float(cs[2])
		check(fl.size() == 1 and _near(_bbox(fl[0]).get_center(), want, 0.05) and absf(fl[0]["fill"].a - float(cs[3])) < 0.01,
			"[%s] console 10: an exchange %s: its hexagon %.0f %% of the way to its node, light %.2f" % [tag, cs[0], float(cs[2]) * 100.0, float(cs[3])])
		check(line.size() == 1 and (float(line[0]["dash"]) > 0.0) == bool(cs[1]), "[%s] and its line is %s" % [tag, "dashed" if bool(cs[1]) else "solid"])
	# An offer that waits for me: a hollow hexagon near its node; a touch on it raises Keep / Refuse.
	var e2: Dictionary = base.duplicate()
	e2["events"] = [_ev("t9", "in", "p1", "offered")]
	_tick(m, e2, 20)
	_redraw(m, f, u, tag)
	var hollow: Array = _flights(f, u)
	var at: Vector2 = c + (node - c) * 0.75
	check(hollow.size() == 1 and hollow[0]["fill"].a == 0.0 and _near(_bbox(hollow[0]).get_center(), at, 0.05), "[%s] an offer that waits: a hollow hexagon three quarters of the way out" % tag)
	_press(m, f, at, 30, u, tag)
	check(not m.override.is_empty() and m.override["yes_act"] == "share_keep" and m.override["args"]["event"] == "t9", "[%s] touching it raises Keep / Refuse in the chat" % tag)
	var e3: Dictionary = base.duplicate()
	e3["events"] = [_ev("t1", "out", "p1", "failed")]
	_tick(m, e3, 40)
	_redraw(m, f, u, tag)
	var stopped: Vector2 = _flights(f, u).map(func(it): return _bbox(it).get_center())[0]
	var seen: Dictionary = _press(m, f, stopped, 50, u, tag)
	check(seen.get("do") == "state" and String(m.chat_line(50)["text"]) == "Hexy · wave to hexy-p1: failed", "[%s] touching the hexagon of an exchange says its state (%s)" % [tag, m.chat_line(50)["text"]])


func _exchange(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	var uu: float = side / 200.0
	var rec := Rec.new()
	var base: Dictionary = {"records": [], "wallet": _wallet(3), "peers": [_peer("p1", 0, 1)], "events": []}
	var m = _model(base, rec)
	var f = _face(m, side, u, tag)
	var node_at: Vector2 = f.node_at(0, 1)
	var steps: Array = [["confirm", false, null, 0.9], ["receive", false, null, 0.75], ["staged", false, null, 0.6], ["restore", false, null, 0.45], ["done", true, null, 0.3], ["failed", true, "link lost", 0.5]]
	var walked: bool = true
	var last: float = INF
	for st in steps:
		var e: Dictionary = base.duplicate()
		e["exchange"] = {"peer": "p1", "name": "x", "step": st[0], "done": st[1], "reason": st[2], "tx": "t", "started_ms": 1}
		_tick(m, e, 10)
		_redraw(m, f, u, tag)
		var fl: Array = _flights(f, u)
		var want: Vector2 = c + (node_at - c) * float(st[3])
		var ok: bool = fl.size() == 1 and _near(_bbox(fl[0]).get_center(), want, 0.05)
		walked = walked and ok
		if st[0] != "failed":
			var d: float = _bbox(fl[0]).get_center().distance_to(c) if not fl.is_empty() else INF
			walked = walked and d < last
			last = d
		var backdrop: Array = _items(f, "circle").filter(func(it): return bool(it["filled"]) and _same_rgb(it["color"], Kit.WELL) and (it["c"] as Vector2).distance_to(c) < 0.01)
		var modal: bool = st[0] == "confirm" or st[0] == "failed"
		walked = walked and (backdrop.size() == 3) == modal
		if modal:
			var ids: Array = f.hits.map(func(h): return String(h["action"]["do"]))
			var words: Array = _words(f)
			if st[0] == "confirm":
				walked = walked and ids == ["exch_confirm", "exch_refuse"] and words.has("confirm") and words.has("refuse") and not words.has("retry")
			else:
				walked = walked and ids == ["exch_retry"] and words.has("retry") and not words.has("confirm")
		else:
			var ids2: Array = f.hits.map(func(h): return String(h["action"]["do"]))
			walked = walked and not ids2.has("exch_confirm") and not ids2.has("exch_retry") and ids2.count("pick") == 6 and ids2.count("to") == 1 and ids2.count("activity_door") + ids2.count("share_stop") == 6
	check(walked, "[%s] the exchange's hexagon walks from its node to the centre by step (confirm .9, receive .75, staged .6, restore .45, done .3; failed stops at .5); a shell with handles only while it waits for me or failed" % tag)
	# The handles are touched like any other: through the face.
	var e1: Dictionary = base.duplicate()
	e1["exchange"] = {"peer": "p1", "name": "x", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}
	_tick(m, e1, 100)
	_redraw(m, f, u, tag)
	var confirm_at: Vector2 = c + Vector2(sin(deg_to_rad(120.0)), -cos(deg_to_rad(120.0))) * 20.0 * sqrt(3.0) * 1.85 * u
	var refuse_at: Vector2 = c + Vector2(sin(deg_to_rad(300.0)), -cos(deg_to_rad(300.0))) * 20.0 * sqrt(3.0) * 1.85 * u
	check(f.hit_at(confirm_at) == {"do": "exch_confirm"} and f.hit_at(refuse_at) == {"do": "exch_refuse"}, "[%s] confirm sits at 120 degrees and refuse opposite it, in the honeycomb about the centre" % tag)
	_press(m, f, confirm_at, 110, u, tag)
	_press(m, f, refuse_at, 120, u, tag)
	check(rec.calls == [["skill_confirm", {}], ["skill_refuse", {}]], "[%s] touching them is skill_confirm and skill_refuse" % tag)
	check(f.hit_at(_kind_at(side, u, 0)).get("do") != "pick" and f.hit_at(node_at).get("do") != "to", "[%s] while it waits the kinds and the node beneath cannot be touched" % tag)
	var e2: Dictionary = base.duplicate()
	e2["exchange"] = {"peer": "p1", "name": "x", "step": "failed", "done": true, "reason": "link lost", "tx": "t", "started_ms": 1}
	_tick(m, e2, 200)
	_redraw(m, f, u, tag)
	_press(m, f, confirm_at, 210, u, tag)
	check(rec.calls[-1] == ["skill_retry", {}], "[%s] a failed exchange: the one handle is retry (skill_retry)" % tag)
	# The Hexy it was asked of is no longer linked directly: no node, no hexagon, the handles remain.
	var e3: Dictionary = {"records": [], "wallet": _wallet(3), "peers": [_peer("p1", 0, 2)], "events": [],
		"exchange": {"peer": "p1", "name": "x", "step": "confirm", "done": false, "reason": null, "tx": "", "started_ms": 1}}
	_tick(m, e3, 300)
	_redraw(m, f, u, tag)
	check(_flights(f, u).is_empty() and f.hits.size() == 2, "[%s] the exchange's Hexy is no node now: no hexagon is drawn, the two handles remain" % tag)
	# Only these words ever appear.
	var allowed: Array = KINDS + ["confirm", "refuse", "retry", "pay", "rhythm", "start", "stop", "sending", "done", "confirm to pay", "look", "live"]  # (port batch 2) + the look and live cells
	var stray: Array = _words(f).filter(func(w): return not allowed.has(w) and not String(w).is_valid_int() and not String(w).begins_with("hexy-"))
	check(stray.is_empty(), "[%s] no word but the kinds, the handles and a count (%s)" % [tag, str(stray)])


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
