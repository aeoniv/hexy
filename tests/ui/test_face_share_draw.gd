extends SceneTree
## 06 SHARE DRAWN (face-l3, ui/faces/face_share.gd), headless, off-screen, at the two discs of the frame:
## 232 px (412 x 840, u 1) and 180 px (360 x 740, u .874), plus the old host's larger square.
## The face is built from the model's own view (the tick shapes of reports/wire-a.md), and a state is
## reached the way a person reaches it: through the face's hits and the tap ids (hit_at -> face_tap).
##   fresh     one empty outlined hexagon (dashed when the wallet is absent), six dim kinds, no web, no node
##   coins     one small hexagon per coin at .23 x the honeycomb (console 6): 1, 7, 19; above 19 the exact count
##   web       the newest entries in layers of 6, 8, 10, 12, 14 at 17..71 units (console 7); mint, pay, void
##   kinds     solid, outlined, dim; the count cells above each kind (console 8); the chosen kind glows
##   nodes     one per Hexy linked directly at 88 units from 30 degrees; kind, node, node sends (console 9)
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
	tk.merge(extra, true)
	m.update(tk, now)


func _face(m: Object, side: float, u: float, tag: String):
	var f = FaceScript.new()
	f.size = Vector2(side, side)
	f.show_view(m.face_view(6), u)
	_audit(f, tag)
	return f


func _redraw(m: Object, f, u: float, tag: String) -> void:
	f.show_view(m.face_view(6), u)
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


func _kind_at(side: float, u: float, i: int) -> Vector2:
	var a: float = deg_to_rad(60.0 * float(i))
	return Vector2(side / 2.0, side / 2.0) + Vector2(sin(a), -cos(a)) * (side / 2.0 - 38.0 * u)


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


func _kind_state(f, at: Vector2, u: float) -> String:
	var it: Dictionary = _cell(f, at, u)
	if it.is_empty():
		return "none"
	if it["fill"].a < 0.01:
		return "outline" if it["stroke"].a > 0.0 and float(it["dash"]) == 0.0 else "dashed"
	if _same_rgb(it["fill"], Kit.HEX_SOLID):
		return "dim"
	return "solid" if _same_rgb(it["fill"], Color("#6bcbe1")) else "other"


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
	var rim: Array = _polys(f, 24.0, 28.0, u, Color("#79cbe3"))
	var well: Array = _polys(f, 20.0, 24.0, u, Kit.WELL, 0.99)
	check(rim.size() == 1 and well.size() == 1 and _near(_bbox(rim[0]).get_center(), c, 0.01) and _near(_bbox(well[0]).get_center(), c, 0.01),
		"[%s] console 12: fresh and readable: one empty outlined hexagon, 24 x 28 CSS px, a 2 px rim, at the centre" % tag)
	check(_polys(f, 6.0, 7.0, u, Kit.COIN).is_empty() and _items(f, "circle").is_empty() and _items(f, "line").is_empty(), "[%s] console 14: no coin, no web dot, no line, no node" % tag)
	check(_words(f) == KINDS, "[%s] the only words are the six kinds, skill coin history figure song shot" % tag)
	var dim: bool = true
	var placed: bool = true
	for i in range(6):
		dim = dim and _kind_state(f, _kind_at(side, u, i), u) == "dim"
		placed = placed and f.hit_at(_kind_at(side, u, i)) == {"do": "pick", "kind": KINDS[i]}
	check(dim and placed and f.hits.size() == 6, "[%s] six dim kinds on the ring inside the circle (CSS 38 px in), clockwise from the top, each a handle for its kind" % tag)
	var counts: Array = _items(f, "rect")
	check(counts.is_empty(), "[%s] nothing is held, nothing is counted" % tag)
	var dim_fill: Color = _cell(f, _kind_at(side, u, 0), u)["fill"]
	check(absf(dim_fill.a - 0.65 * 0.72) < 0.002, "[%s] a dim kind is the cell at .72 opacity" % tag)
	# A wallet that cannot be read is absent: the same cell, dashed.
	var m2 = _model({"wallet": null})
	var f2 = _face(m2, side, u, tag)
	var dashed: Array = _items(f2, "poly").filter(func(it): return float(it["dash"]) > 0.0 and _near(_bbox(it).get_center(), c, 0.01))
	check(dashed.size() == 1 and dashed[0]["fill"].a == 0.0 and _polys(f2, 24.0, 28.0, u, Color("#79cbe3")).is_empty(), "[%s] no readable wallet: the empty cell is dashed, nothing inside" % tag)


func _coins(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	for n in [1, 3, 7, 19]:
		var m = _model({"wallet": _wallet(n)})
		var f = _face(m, side, u, tag)
		var cells: Array = _polys(f, 6.0, 7.0, u, Kit.COIN)
		var ok: bool = cells.size() == n
		for k in COIN_AT:
			if k < n and k < cells.size():
				ok = ok and _near(_bbox(cells[k]).get_center(), c + (COIN_AT[k] as Vector2) * u, 0.02 * u + 0.01)
		check(ok, "[%s] console 6: %d coins are %d small hexagons at .23 x the honeycomb about the centre" % [tag, n, n])
		var named: Array = _words(f).filter(func(w): return not String(w).is_valid_int())
		var centre_words: Array = _items(f, "text").filter(func(it): return (it["rect"] as Rect2).get_center().distance_to(c) < side * 0.1)
		check(named == KINDS and centre_words.is_empty() and _polys(f, 24.0, 28.0, u, Color("#79cbe3")).is_empty(), "[%s] up to 19 coins nothing is printed at the centre and the empty cell is gone" % tag)
	for n in [20, 1000000]:
		var m = _model({"wallet": _wallet(n)})
		var f = _face(m, side, u, tag)
		var printed: Array = _items(f, "text").filter(func(it): return it["text"] == str(n) and (it["rect"] as Rect2).get_center().distance_to(c) < side * 0.1)
		var white: Array = printed.filter(func(it): return _same_rgb(it["color"], Color.WHITE))
		check(_polys(f, 6.0, 7.0, u, Kit.COIN).size() == 19 and printed.size() == 2 and white.size() == 1 and absf((white[0]["rect"] as Rect2).get_center().x - c.x) < 0.01,
			"[%s] console 6: %d coins: the full 19 cells and the exact count printed at the centre" % [tag, n])


func _web(side: float, u: float, tag: String) -> void:
	var c: Vector2 = Vector2(side, side) / 2.0
	var uu: float = side / 200.0
	var m = _model({"wallet": _wallet(40, _chain(40))})
	var f = _face(m, side, u, tag)
	var dots: Array = _items(f, "circle").filter(func(it): return bool(it["filled"]) and absf(float(it["r"]) - 2.0 * uu) < 0.01)
	check(dots.size() == 40, "[%s] console 7: forty entries are forty dots" % tag)
	var layers: Array = [6, 8, 10, 12, 14]
	var radii: Array = [17.0, 29.0, 42.0, 56.0, 71.0]
	var ok: bool = dots.size() == 40
	var nondecreasing: bool = true
	var last: float = 0.0
	for i in range(mini(40, dots.size())):
		var layer: int = 0
		var slot: int = i
		while layer < 4 and slot >= layers[layer]:
			slot -= layers[layer]
			layer += 1
		var want: Vector2 = _at(side, radii[layer], float(layer) * 11.0 + float(slot) * 360.0 / float(layers[layer]))
		ok = ok and _near(dots[i]["c"], want, 0.02 * uu + 0.01)
		var r: float = (dots[i]["c"] as Vector2).distance_to(c)
		nondecreasing = nondecreasing and r >= last - 0.01
		last = r
	check(ok, "[%s] console 7: entries are placed by their walk ordinal alone, layers of 6, 8, 10, 12, 14 at 17, 29, 42, 56, 71 units, each layer 11 degrees on" % tag)
	check(absf((dots[0]["c"] as Vector2).distance_to(c) - 17.0 * uu) < 0.01 and absf((dots[39]["c"] as Vector2).distance_to(c) - 71.0 * uu) < 0.01 and nondecreasing,
		"[%s] console 7: the first is 17 units out, the 40th 71, and the radius never decreases with the ordinal" % tag)
	var gap: float = INF
	for i in range(dots.size()):
		for j in range(i + 1, dots.size()):
			gap = minf(gap, (dots[i]["c"] as Vector2).distance_to(dots[j]["c"]))
	check(gap / uu > 8.0, "[%s] console 7 / polish 13: no two dots closer than 8 units (%.1f)" % [tag, gap / uu])
	var parents: Array = _items(f, "line").filter(func(it): return it["color"].a < 0.2)
	check(parents.size() == 77, "[%s] each entry has a line to each parent held: 1 + 38 x 2 = 77 (%d)" % [tag, parents.size()])
	var m2 = _model({"wallet": _wallet(40, _chain(40, "other"))})
	var f2 = _face(m2, side, u, tag)
	var dots2: Array = _items(f2, "circle").filter(func(it): return bool(it["filled"]) and absf(float(it["r"]) - 2.0 * uu) < 0.01)
	var same: bool = dots2.size() == 40
	for i in range(mini(40, dots2.size())):
		same = same and _near(dots2[i]["c"], dots[i]["c"], 0.001)
	check(same, "[%s] console 7: new ids give the same layout" % tag)
	# A payment has a dark inside; a void one is hollow and gold-rimmed.
	var entries: Array = [{"id": "a", "kind": "mint", "parents": ["", ""], "void": false}, {"id": "b", "kind": "mint", "parents": ["a", ""], "void": false},
		{"id": "p", "kind": "pay", "parents": ["b", "a"], "void": false}, {"id": "v", "kind": "pay", "parents": ["p", "b"], "void": true}]
	var m3 = _model({"wallet": _wallet(2, entries)})
	var f3 = _face(m3, side, u, tag)
	var pos: Array = []
	for i in range(4):
		pos.append(_at(side, 17.0, float(i) * 60.0))
	var circles: Array = _items(f3, "circle")
	var at_pos: Callable = func(i: int) -> Array: return circles.filter(func(it): return (it["c"] as Vector2).distance_to(pos[i]) < 0.02 * uu + 0.01)
	var a_: Array = at_pos.call(0)
	var p_: Array = at_pos.call(2)
	var v_: Array = at_pos.call(3)
	check(a_.size() == 1 and a_[0]["filled"] and _same_rgb(a_[0]["color"], Color("#8bdccb")), "[%s] a mint is a filled dot" % tag)
	check(p_.size() == 2 and p_[0]["filled"] and _same_rgb(p_[0]["color"], Color("#102d35")) and not p_[1]["filled"] and _same_rgb(p_[1]["color"], Color("#8bdccb")),
		"[%s] a payment is a dark dot with a rim" % tag)
	check(v_.size() == 1 and not v_[0]["filled"] and _same_rgb(v_[0]["color"], Color("#caa978")), "[%s] console 10: a void payment is hollow, gold-rimmed: drawn void" % tag)
	check(_items(f3, "line").filter(func(it): return it["color"].a < 0.2).size() == 1 + 2 + 2, "[%s] and joined to the parents held (1 + 2 + 2 lines)" % tag)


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
	# The count cells above each kind: 2 x 2.5 CSS px, rows of eight, -25 px above its centre.
	var boxes: Array = _items(f, "rect")
	var ok: bool = boxes.size() == 3 + 3 + 5
	var n_at: Array = [3, 3, 5]
	var k: int = 0
	for i in range(3):
		for j in range(n_at[i]):
			var want_at: Vector2 = _kind_at(side, u, i) + Vector2((float(j % 8) - 3.5) * 3.0, -25.0 - floorf(float(j) / 8.0) * 3.0) * u
			ok = ok and k < boxes.size() and _near((boxes[k]["rect"] as Rect2).get_center(), want_at, 0.01) and absf((boxes[k]["rect"] as Rect2).size.x - 2.0 * u) < 0.01 \
				and absf((boxes[k]["rect"] as Rect2).size.y - 2.5 * u) < 0.01
			k += 1
	check(ok, "[%s] console 8: three skills, three coins, five hours are 3 + 3 + 5 cells of 2 x 2.5 px; three sit at x = -10.5, -7.5, -4.5 above the kind" % tag)
	_tick(m, {"records": [], "wallet": _wallet(3, [], 20), "peers": [_peer("p1", 0, 1)], "events": []}, 10)
	_redraw(m, f, u, tag)
	var number: Array = _items(f, "text").filter(func(it): return it["text"] == "20")
	check(number.size() == 1 and absf((number[0]["rect"] as Rect2).get_center().x - _kind_at(side, u, 2).x) < 0.01 and _items(f, "rect").size() == 3,
		"[%s] more than sixteen of a kind: the exact number takes the place of the cells (20 hours; the 3 coins still count in cells)" % tag)
	# Choosing a kind, by touching it.
	_tick(m, extra, 20)
	_redraw(m, f, u, tag)
	var glow: Array = _items(f, "poly").filter(func(it): return it["fill"].a == 0.0 and _same_rgb(it["stroke"], Kit.HEX_GLOW))
	check(glow.is_empty(), "[%s] no kind is chosen: no glow" % tag)
	_press(m, f, _kind_at(side, u, 0), 30, u, tag)
	glow = _items(f, "poly").filter(func(it): return it["fill"].a == 0.0 and _same_rgb(it["stroke"], Kit.HEX_GLOW))
	check(m.face_view(6)["chosen"] == "skill" and glow.size() == 1 and _near(_bbox(glow[0]).get_center(), _kind_at(side, u, 0), 0.05)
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
	var nodes: Array = _items(f, "circle").filter(func(it): return bool(it["filled"]) and absf(float(it["r"]) - 4.0 * uu) < 0.01)
	check(nodes.size() == 1 and _near(nodes[0]["c"], _at(side, 88.0, 30.0), 0.01) and _near(nodes[0]["c"], Vector2(side, side) / 2.0 + Vector2(44.0, -76.21) * uu, 0.1),
		"[%s] cut map 06.8: one Hexy linked directly is one node at (44, -76.2) units" % tag)
	check(f.hit_at(nodes[0]["c"]) == {"do": "to", "id": "p1", "name": "hexy-p1", "linked": true} and f.hits.size() == 7, "[%s] the node is a handle for its Hexy (seven handles: six kinds and the node)" % tag)
	var m3 = _model({"peers": [_peer("p1", 0, 1), _peer("p2", 1, 1), _peer("p3", 2, 1), _peer("p4", 3, 2)], "wallet": _wallet(0)})
	var f3 = _face(m3, side, u, tag)
	var three: Array = _items(f3, "circle").filter(func(it): return bool(it["filled"]) and absf(float(it["r"]) - 4.0 * uu) < 0.01)
	var want: Array = [_at(side, 88.0, 30.0), _at(side, 88.0, 150.0), _at(side, 88.0, 270.0)]
	var ok: bool = three.size() == 3
	for i in range(mini(3, three.size())):
		ok = ok and _near(three[i]["c"], want[i], 0.01)
	check(ok and _near(want[1], Vector2(side, side) / 2.0 + Vector2(44.0, 76.21) * uu, 0.1) and _near(want[2], Vector2(side, side) / 2.0 + Vector2(-88.0, 0.0) * uu, 0.01),
		"[%s] cut map 06.8: three Hexys linked directly sit at (44,-76.2), (44, 76.2), (-88, 0) units; one heard through another has no node" % tag)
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
	check(m4.chat_line(10)["text"] == "Hexy · choose what to share", "[%s] a node touched before a kind: choose what to share" % tag)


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
	var node: Vector2 = _at(side, 88.0, 30.0)
	var base: Dictionary = {"records": [{"name": "wave"}], "wallet": _wallet(3), "peers": [_peer("p1", 0, 1)]}
	var m = _model(base)
	var f = _face(m, side, u, tag)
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
	var dir: Vector2 = (_at(side, 88.0, 30.0) - c).normalized()
	var steps: Array = [["confirm", false, null, 0.9], ["receive", false, null, 0.75], ["staged", false, null, 0.6], ["restore", false, null, 0.45], ["done", true, null, 0.3], ["failed", true, "link lost", 0.5]]
	var walked: bool = true
	var last: float = INF
	for st in steps:
		var e: Dictionary = base.duplicate()
		e["exchange"] = {"peer": "p1", "name": "x", "step": st[0], "done": st[1], "reason": st[2], "tx": "t", "started_ms": 1}
		_tick(m, e, 10)
		_redraw(m, f, u, tag)
		var fl: Array = _flights(f, u)
		var want: Vector2 = c + dir * float(st[3]) * 88.0 * uu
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
			walked = walked and not ids2.has("exch_confirm") and not ids2.has("exch_retry") and ids2.count("pick") == 6 and ids2.count("to") == 1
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
	check(f.hit_at(_kind_at(side, u, 0)).get("do") != "pick" and f.hit_at(_at(side, 88.0, 30.0)).get("do") != "to", "[%s] while it waits the kinds and the node beneath cannot be touched" % tag)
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
	var allowed: Array = KINDS + ["confirm", "refuse", "retry"]
	var stray: Array = _words(f).filter(func(w): return not allowed.has(w) and not String(w).is_valid_int())
	check(stray.is_empty(), "[%s] no word but the kinds, the handles and a count (%s)" % [tag, str(stray)])


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
