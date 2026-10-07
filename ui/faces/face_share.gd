extends "res://ui/faces/face_connect.gd"
## 06 Share (connectshare.ts shareHtml): what this phone holds and gives, drawn
## from the middle of the square it is handed and scaled with it (the helpers
## of 05 are inherited: one geometry, one honeycomb, one hexagon).
##   web           the newest entries, each a dot with a line to each parent
##                 held in the web; layers of 6, 8, 10, 12, 14 at 17 / 29 / 42 /
##                 56 / 71 units, oldest innermost; a mint is filled, a pay has
##                 a dark inside, a void entry is hollow and gold-rimmed
##   balance       one small hexagon per coin at the centre (up to 19; above
##                 that the full cluster and the exact count printed); an empty
##                 outlined hexagon at zero, dashed while the wallet is absent
##   kinds         skill, coin, history, figure, song, shot on a ring: solid
##                 when it can go to a Hexy linked directly now, outlined when
##                 held but it cannot, dim when none; small cells above it count
##                 what is held; the chosen kind has a glow
##   recipients    one node per Hexy linked directly, at 88 units
##   transfers     a line from the centre to the node, a hexagon on it: dashed
##                 while pending, solid when arrived, dashed and dimmed when
##                 lost or refused; a hexagon from the node that waits for me
##                 is hollow (touch: Keep / Refuse in the chat)
##   exchange      a skill asked of a Hexy for one coin: its hexagon walks from
##                 the node to the centre by its step (confirm, receive, staged,
##                 restore, done); it waits for my touch (confirm / refuse) or
##                 failed (retry) in a shell like 05's
## Nothing is paid or received on it that the wallet does not hold. The only
## words are the six kinds, the shell's handles and the exact coin count.

const FLIGHT: Vector2 = Vector2(7.0, 8.0)
const COIN_CELL: Vector2 = Vector2(6.0, 7.0)
const COIN_SCALE: float = 0.23
const EMPTY: Vector2 = Vector2(24.0, 28.0)
const EMPTY_RIM: Color = Color("#79cbe3")
const ENTRY: Color = Color("#8bdccb")
const ENTRY_DARK: Color = Color("#102d35")
const VOID_RIM: Color = Color("#caa978")
const WEB_LAYERS: Array[int] = [6, 8, 10, 12, 14]
const WEB_RADII: Array[float] = [17.0, 29.0, 42.0, 56.0, 71.0]
const NODE_UNITS: float = 88.0
const KIND_INSET: float = 38.0
## Up to this many cells count a kind; above it the exact number is printed in their place.
const COUNT_CELLS: int = 16
const KINDS: PackedStringArray = ["skill", "coin", "history", "figure", "song", "shot"]


## The place of web entry `i` (oldest first): drawing units from the centre and degrees from the top.
static func web_place(i: int) -> Dictionary:
	var layer: int = 0
	var slot: int = i
	while layer < WEB_LAYERS.size() - 1 and slot >= WEB_LAYERS[layer]:
		slot -= WEB_LAYERS[layer]
		layer += 1
	return {"layer": layer, "slot": slot, "capacity": WEB_LAYERS[layer], "units": WEB_RADII[layer], "start": float(layer) * 11.0}


## Where kind `i` of six sits: on the ring `KIND_INSET` px inside the circle, clockwise from the top.
func kind_at(i: int) -> Vector2:
	var fig: Variant = view.get("figure")
	var sq: int = (int(fig) ^ (1 << i)) if fig is int else i * 10
	return board_point(sq, BOARD_PIECE)


## (sh1) The 64 board around the doors: square `n` (a figure, King Wen wheel
## order of Graph.wheel_index) at fraction `f` of the disc's radius.
const Graph = preload("res://scripts/logic/q6/graph.gd")
const BOARD_IN: float = 0.86
const BOARD_OUT: float = 0.97
const BOARD_PIECE: float = 0.78
func board_point(n: int, f: float) -> Vector2:
	var k: int = Graph.wheel_index(n & 63, "head")
	var a: float = deg_to_rad(-90.0 + 360.0 * (float(k) + 0.5) / 64.0)
	return _ctr() + Vector2(cos(a), sin(a)) * side() / 2.0 * f


## Where recipient node `i` of `n` sits: 88 units out, from 30 degrees.
func node_at(i: int, n: int) -> Vector2:
	return _ctr() + Frame.place_cell(side() / 2.0 * 0.62, i, n, 30.0)


## A hexagon of w x h CSS px about `at`, filled, or hollow (its rim only).
func _small(at: Vector2, size_px: Vector2, color: Color, hollow: bool = false) -> void:
	if hollow:
		poly(Hex.shape(at, px(size_px.x), px(size_px.y), px(1.0)), Color(0, 0, 0, 0), color, px(1.5))
	else:
		poly(Hex.shape(at, px(size_px.x), px(size_px.y)), color)


func build(v: Dictionary) -> void:
	if side() < 1.0:
		return
	var c: Vector2 = _ctr()
	var uu: float = _uu()
	var xchg: Variant = v.get("skill_exchange")
	var modal: bool = xchg is Dictionary and (bool((xchg as Dictionary).get("confirm", false)) or bool((xchg as Dictionary).get("failed", false)))
	_board(v)
	# The recipients, and a line to each that has a transfer.
	var nodes: Array = v.get("nodes", []) if v.get("nodes") is Array else []
	var npos: Dictionary = {}
	for i in range(nodes.size()):
		npos[String(nodes[i]["id"])] = node_at(i, nodes.size())
	var transfers: Array = v.get("transfers", []) if v.get("transfers") is Array else []
	for t in transfers:
		if npos.has(String(t["to"])):
			_transfer_line(npos[String(t["to"])], String(t["state"]))
	for i in range(nodes.size()):
		var np: Vector2 = npos[String(nodes[i]["id"])]
		circle(np, 4.0 * uu, MARK, true)
		if not modal:
			hit(Rect2(np - Vector2(HIT_UNITS, HIT_UNITS) * uu, Vector2(HIT_UNITS, HIT_UNITS) * uu * 2.0),
				{"do": "to", "id": String(nodes[i]["id"]), "name": String(nodes[i]["name"]), "linked": bool(nodes[i]["linked"])})
	# The balance: one hexagon per coin, or the empty cell.
	_doors(v, modal)
	# The six kinds, each with its count above it.
	var kinds: Array = v.get("kinds", []) if v.get("kinds") is Array else []
	for i in range(kinds.size()):
		var k: Dictionary = kinds[i]
		var at: Vector2 = kind_at(i)
		var pr: float = side() * 0.035
		if String(v.get("chosen", "")) == String(k["kind"]):
			circle(at, pr * 1.5, Color(Kit.HEX_GLOW, 0.5), false, px(2.0))
		var st: String = String(k["state"])
		circle(at, pr, SOLID if st == "solid" else Kit.ACCENT, st == "solid", px(1.2), px(3.0) if st == "dim" else 0.0, px(2.0))
		if not modal:
			hit(Rect2(at - Vector2.ONE * pr, Vector2.ONE * pr * 2.0), {"do": "pick", "kind": String(k["kind"])})
	# The hexagons on their way.
	for t in transfers:
		if npos.has(String(t["to"])) and String(t["dir"]) != "xchg":
			_flight(npos[String(t["to"])], t, not modal)
	if modal:
		_exchange_shell(npos, xchg as Dictionary, transfers)
	else:
		for t in transfers:
			if npos.has(String(t["to"])) and String(t["dir"]) == "xchg":
				_flight(npos[String(t["to"])], t)


## The line from the centre to a node: dashed while pending, solid when arrived, dashed and dimmed when lost
## or refused.
func _transfer_line(node: Vector2, state: String) -> void:
	var uu: float = _uu()
	var lh: Dictionary = _hair(STROKE, 0.6, 1.0)
	match state:
		"arrived":
			line(_ctr(), node, lh["color"], lh["width"])
		"lost", "refused":
			line(_ctr(), node, Color(STROKE, lh["color"].a * 0.72), lh["width"], 3.0 * uu, 3.0 * uu)
		_:
			line(_ctr(), node, lh["color"], lh["width"], 3.0 * uu, 3.0 * uu)


## The hexagon of a transfer: `t` of the way from the centre to its node; dimmed when lost or refused, hollow while it
## waits for me.
func _flight(node: Vector2, t: Dictionary, touchable: bool = true) -> void:
	var at: Vector2 = _ctr() + (node - _ctr()) * float(t["t"])
	var state: String = String(t["state"])
	var color: Color = Color(Kit.COIN, 0.72) if state == "lost" or state == "refused" else Kit.COIN
	_small(at, FLIGHT, color, bool(t["hollow"]))
	var ev: Variant = t.get("event")
	if touchable and ev is Dictionary and not (ev as Dictionary).is_empty():
		hit(Rect2(at - Vector2(FLIGHT.x, FLIGHT.y) * u / 2.0, Vector2(FLIGHT.x, FLIGHT.y) * u),
			{"do": "incoming" if String(t["state"]) == "offered" else "state", "event": ev})


## The balance at the centre: the empty cell at zero (dashed while the wallet is absent), else one hexagon per coin
## (at most 19) and, above that, the exact count.
func _balance(coins: Variant) -> void:
	var c: Vector2 = _ctr()
	if not (coins is Dictionary):
		poly(Hex.shape(c, px(EMPTY.x), px(EMPTY.y), px(1.0)), Color(0, 0, 0, 0), EMPTY_RIM, px(2.0), px(4.0), px(3.0))
		return
	var n: int = int((coins as Dictionary)["count"])
	if n == 0:
		poly(Hex.shape(c, px(EMPTY.x), px(EMPTY.y)), EMPTY_RIM)
		poly(Hex.shape(c, px(EMPTY.x), px(EMPTY.y), px(2.0)), Kit.WELL)
		return
	for k in range(int((coins as Dictionary)["cells"])):
		_small(c + Frame.honeycomb_point(k, COIN_SCALE) * u, COIN_CELL, Kit.COIN)
	if bool((coins as Dictionary)["overflow"]):
		var fs: int = fpx(13.0)
		var fo: Font = Kit.bold()
		var base: Vector2 = Vector2(c.x, c.y + (fo.get_ascent(fs) - fo.get_descent(fs)) / 2.0)
		label(base + Vector2(0.0, px(1.0)), str(n), fs, Color(0, 0, 0, 0.8), true, fo)
		label(base, str(n), fs, Color.WHITE, true, fo)


## What is held of a kind: small cells (2 x 2.5 CSS px) in rows of eight above its hexagon, or the exact number
## when there are more than 16; nothing when none is held.
func _count(at: Vector2, n: Variant) -> void:
	if not (n is int) or int(n) <= 0:
		return
	if int(n) > COUNT_CELLS:
		var fs: int = fpx(8.0)
		label(at + Vector2(0.0, px(-25.0) + float(fs) / 2.0), str(int(n)), fs, Kit.COIN, true, Kit.bold())
		return
	for i in range(int(n)):
		var p: Vector2 = at + Vector2((float(i % 8) - 3.5) * 3.0, -25.0 - floorf(float(i) / 8.0) * 3.0) * u
		box(Rect2(p - Vector2(1.0, 1.25) * u, Vector2(2.0, 2.5) * u), Kit.COIN)


## An exchange that waits for my touch, or failed: the dark disc over the web and the kinds, the line and the
## hexagon of the exchange and its node over it, and the handles in one honeycomb shell (confirm and refuse; retry).
func _exchange_shell(npos: Dictionary, x: Dictionary, transfers: Array) -> void:
	backdrop()
	for t in transfers:
		if String(t["dir"]) == "xchg" and npos.has(String(t["to"])):
			_transfer_line(npos[String(t["to"])], String(t["state"]))
			circle(npos[String(t["to"])], 4.0 * _uu(), MARK, true)
			_flight(npos[String(t["to"])], t, false)
	if bool(x.get("failed", false)):
		hex_handle(shell_cell(1), "solid", "retry", {"do": "exch_retry"})
	else:
		hex_handle(shell_cell(1), "solid", "confirm", {"do": "exch_confirm"})
		hex_handle(shell_cell(4), "outline", "refuse", {"do": "exch_refuse"})


## (sh1) The board: 64 squares as plain ticks (every 8th gold, no glyphs) and a
## move = the changing lines' arc from my figure to where they take it.
func _board(v: Dictionary) -> void:
	var c: Vector2 = _ctr()
	var r0: float = side() / 2.0 * BOARD_IN
	var r1: float = side() / 2.0 * BOARD_OUT
	circle(c, r0, Color(STROKE, 0.35), false, px(0.6))
	for k in range(64):
		var a: float = deg_to_rad(-90.0 + 360.0 * float(k) / 64.0)
		var d: Vector2 = Vector2(cos(a), sin(a))
		line(c + d * (r1 - (r1 - r0) * (1.0 if k % 8 == 0 else 0.5)), c + d * r1, Kit.GOLD if k % 8 == 0 else Color(STROKE, 0.6), px(0.8 if k % 8 == 0 else 0.5))
	var fig: Variant = v.get("figure")
	var to: Variant = v.get("becoming")
	if fig is int:
		circle(board_point(int(fig), (BOARD_IN + BOARD_OUT) / 2.0), px(3.0), Color("#e8a33a"), true)
	if fig is int and to is int and int(fig) != int(to):
		var a0: float = (board_point(int(fig), 1.0) - c).angle()
		var a1: float = (board_point(int(to), 1.0) - c).angle()
		if a1 < a0:
			a1 += TAU
		if a1 - a0 > PI:
			var t: float = a0
			a0 = a1 - TAU
			a1 = t
		arc(c, side() / 2.0 * (BOARD_IN - 0.03), a0, a1, Kit.GOLD, px(1.4))


## (sh1) The six doors in one 7-cell honeycomb (ui/hex_grid.gd) around the
## wallet cell: each door's add-on state dot and its two half-rings, mine
## (amber, left) and theirs (cyan, right); agreed when both are on. The wallet
## cell holds the coin count (a reading), dashed while the wallet is absent.
func _doors(v: Dictionary, _modal: bool) -> void:
	var c: Vector2 = _ctr()
	var s: float = HexGrid.side_to_touch(side() / 2.0 * 0.5, 1)
	var doors: Array = v.get("doors", []) if v.get("doors") is Array else []
	for cell: Dictionary in HexGrid.cells(1, s):
		var at: Vector2 = c + Vector2(cell["at"])
		var pts: PackedVector2Array = HexGrid.hexagon(at, s)
		if int(cell["ring"]) == 0:
			var coins: Variant = v.get("coins")
			if coins is Dictionary:
				poly(pts, Color(Kit.COIN, 0.18), Kit.COIN, px(1.0))
				var fs: int = maxi(7, int(s * 0.5))
				label(at + Vector2(0, fs * 0.35), str(int((coins as Dictionary)["count"])), fs, Kit.COIN, true, Kit.bold())
			else:
				poly(pts, Color(0, 0, 0, 0), EMPTY_RIM, px(1.0), px(4.0), px(3.0))
			continue
		var i: int = int(cell["i"])
		if i >= doors.size():
			poly(pts, Color(0, 0, 0, 0), Color(STROKE, 0.4), px(0.7))
			continue
		var d: Dictionary = doors[i]
		var agreed: bool = bool(d.get("agreed", false))
		poly(pts, Color(Kit.ACCENT, 0.16) if agreed else Color(0, 0, 0, 0), Kit.ACCENT if agreed else Color(STROKE, 0.6), px(1.0 if agreed else 0.7))
		var hr: float = s * 0.62
		arc(at, hr, PI * 0.5, PI * 1.5, Color("#e8a33a", 1.0 if bool(d.get("mine", false)) else 0.25), px(1.2))
		arc(at, hr, -PI * 0.5, PI * 0.5, Color("#58c4f2", 1.0 if bool(d.get("theirs", false)) else 0.25), px(1.2))
		var fs: int = maxi(6, int(s * 0.28))
		label(at + Vector2(0, fs * 0.35), String(d["name"]), fs, Kit.INK if agreed or bool(d.get("mine", false)) else Kit.MUTED, true)
		var has_addon: bool = not (d.get("addons", []) as Array).is_empty()
		circle(at + Vector2(0, s * 0.45), px(2.0), Kit.EMERALD if bool(d.get("lit", false)) else Kit.MUTED, bool(d.get("lit", false)), px(0.6), 0.0 if has_addon else px(1.5), px(1.5))
