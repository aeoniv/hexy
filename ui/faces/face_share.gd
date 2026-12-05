extends "res://ui/faces/face_connect.gd"
const Spine = preload("res://scripts/logic/floor/spine.gd")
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
##   doors         pay, rhythm, song, shot around the wallet; a linked Hexy
##                 is picked on its node before a door is touched
##   rhythm        an offered act puts Join at the centre; a joined act draws
##                 its countdown and a mark on a successful buzz
##   exchange      a skill asked of a Hexy for one coin: its hexagon walks from
##                 the node to the centre by its step
## Nothing is paid or received on it that the wallet does not hold. The only
## words are the six kinds, the shell's handles and the exact coin count.

const FLIGHT: Vector2 = Vector2(7.0, 8.0)
const COIN_CELL: Vector2 = Vector2(6.0, 7.0)
const COIN_SCALE: float = 0.23
const EMPTY: Vector2 = Vector2(24.0, 28.0)
const EMPTY_RIM: Color = Style.LINE
const ENTRY: Color = Style.LINE
const ENTRY_DARK: Color = Color(Style.GROUND, 0.9)
const VOID_RIM: Color = Style.DIM
const WEB_LAYERS: Array[int] = [6, 8, 10, 12, 14]
const WEB_RADII: Array[float] = [17.0, 29.0, 42.0, 56.0, 71.0]
const NODE_UNITS: float = 88.0
const KIND_INSET: float = 38.0
const KINDS: PackedStringArray = [Spine.RADIO.skill, Spine.RADIO.coin, "history", "figure", Spine.RADIO.song, Spine.RADIO.shot]
var _rhythm_drawn: String = ""
var _pay_drawn: String = ""
var _pay_seen: Dictionary = {}
var _pay_ready: bool = false
var _song_drawn: String = ""
var _step_drawn: String = ""
var _dots_drawn: Array = []
var _dots_now: Array = []
var _acts_drawn: Dictionary = {}
var _shot_drawn: String = ""
var _shot_textures: Dictionary = {}
var _handles_drawn: String = ""


## Where kind `i` of six sits: on the ring `KIND_INSET` px inside the circle, clockwise from the top.
func kind_at(i: int) -> Vector2:
	var fig: Variant = view.get("figure")
	if not (fig is int):
		return Vector2.INF  # no figure: the pieces have no square, nothing is drawn
	return board_point(int(fig) ^ (1 << i), BOARD_PIECE)


## (sh1) The 64 board around the doors: square `n` (a figure, King Wen wheel
## order of Graph.wheel_index) at fraction `f` of the disc's radius.
## (cl2, test_layers) graph.gd wheel_index(n, "head") for n 0..63; tests/ui/test_ui_tables.gd holds it equal.
const WHEEL_HEAD: Array[int] = [18, 17, 34, 1, 26, 9, 42, 57, 22, 13, 38, 61, 30, 5, 46, 53, 20, 15, 36, 63, 28, 7, 44, 55, 24, 11, 40, 59, 32, 3, 48, 51, 19, 16, 35, 0, 27, 8, 43, 56, 23, 12, 39, 60, 31, 4, 47, 52, 21, 14, 37, 62, 29, 6, 45, 54, 25, 10, 41, 58, 33, 2, 49, 50]
const BOARD_IN: float = 0.81
const BOARD_OUT: float = 0.92
const BOARD_PIECE: float = 0.78
func board_point(n: int, f: float) -> Vector2:
	var k: int = WHEEL_HEAD[n & 63]
	var a: float = deg_to_rad(-90.0 + 360.0 * (float(k) + 0.5) / 64.0)
	return _ctr() + Vector2(cos(a), sin(a)) * side() / 2.0 * f


## (gd6, owner-approved Share redesign) THE ONE CIRCLE of the near Hexys: radius PEER_FRAC of
## the disc, outside the honeycomb's second ring (where the shot hexagons sit).
const PEER_FRAC: float = 0.74


## Where a near Hexy sits: on the one circle at its angle (degrees clockwise from the top,
## share.gd peer_angles: its REAL bearing, else the radar's own slot; never random).
func peer_at(deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return _ctr() + Vector2(sin(a), -cos(a)) * side() / 2.0 * PEER_FRAC


## Where recipient node `i` of `n` sits when the view holds no angle for it: its even slot.
func node_at(i: int, n: int) -> Vector2:
	return peer_at(fposmod(30.0 + 360.0 * float(i) / float(maxi(1, n)), 360.0))


## Node `id`'s place: its angle from the view, else its even slot.
func _node_pos(v: Dictionary, id: String, i: int, n: int) -> Vector2:
	var pa: Variant = v.get("peer_angles")
	if pa is Dictionary and (pa as Dictionary).get(id) is Dictionary:
		return peer_at(float(((pa as Dictionary)[id] as Dictionary).get("angle", 0.0)))
	return node_at(i, n)


## A hexagon of w x h CSS px about `at`, filled, or hollow (its rim only).
func _small(at: Vector2, size_px: Vector2, color: Color, hollow: bool = false) -> void:
	if hollow:
		poly(Hex.shape(at, px(size_px.x), px(size_px.y), px(1.0)), Style.NONE, color, px(1.5))
	else:
		poly(Hex.shape(at, px(size_px.x), px(size_px.y)), color)


## (b176) LOOK: a near Hexy's camera picture, drawn in the disc while Share looks.
var _peek_img: Image = Image.new()
var _peek_tex: ImageTexture = null


func peek_frame(jpeg: PackedByteArray) -> bool:
	if _peek_img.load_jpg_from_buffer(jpeg) != OK:
		return false
	if _peek_tex == null or _peek_tex.get_size() != Vector2(_peek_img.get_size()):
		_peek_tex = ImageTexture.create_from_image(_peek_img)
		show_view(view, u)
	else:
		_peek_tex.update(_peek_img)
		queue_redraw()
	return true


func build(v: Dictionary) -> void:
	if side() < 1.0:
		return
	if bool(v.get("look_on", false)) and _peek_tex != null:
		var ps: Vector2 = _peek_tex.get_size()
		var half: float = side() * 0.36
		var k: float = half * 2.0 / maxf(ps.x, ps.y)
		var hs: Vector2 = ps * k / 2.0
		var cc: Vector2 = size / 2.0
		tex_poly(PackedVector2Array([cc - hs, cc + Vector2(hs.x, -hs.y), cc + hs, cc + Vector2(-hs.x, hs.y)]),
			PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]), _peek_tex, Style.TINT)
	var c: Vector2 = _ctr()
	var uu: float = _uu()
	var xchg: Variant = v.get("skill_exchange")
	var pay_picker: bool = bool(v.get("pay_picker", false))
	var modal: bool = pay_picker or (xchg is Dictionary and (bool((xchg as Dictionary).get("confirm", false)) or bool((xchg as Dictionary).get("failed", false))))
	# (share refactor, owner 2026-11-09: "other phones as named dots") no rings and no unnamed dot
	# on Share: the board (_board) is not drawn here; Connect keeps its radar
	# The recipients, and a line to each that has a transfer.
	# (b205c, mock v7) the live stage and the seats in the disc; the acts are the ring's cells
	var v7: Dictionary = v.get("v7", {}) if v.get("v7") is Dictionary else {}
	var nodes: Array = v.get("nodes", []) if v.get("nodes") is Array and v7.is_empty() else []
	var npos: Dictionary = load("res://ui/faces/social_draw.gd").share7(self, v7, modal) if not v7.is_empty() else {}
	for i in range(nodes.size()):
		npos[String(nodes[i]["id"])] = _node_pos(v, String(nodes[i]["id"]), i, nodes.size())
	var transfers: Array = v.get("transfers", []) if v.get("transfers") is Array else []
	for t in transfers:
		if npos.has(String(t["to"])):
			_transfer_line(npos[String(t["to"])], String(t["state"]))
	for i in range(nodes.size()):
		var np: Vector2 = npos[String(nodes[i]["id"])]
		# a named dot: filled when it is the Hexy chosen for the acts, hollow otherwise
		var nid: String = String(nodes[i]["id"])
		var chosen: bool = nid == String(v.get("selected_peer", ""))
		circle(np, 5.0 * uu, Kit.GOLD if chosen else MARK, chosen, px(1.4))
		var nname: String = "hexy-%s" % nid.left(4)
		label(np + Vector2(0.0, 12.0 * uu), nname, Style.type_px(Style.SMALL, u), Kit.INK if chosen else Kit.MUTED, true)
		var drawn_dot: String = "%s:%s" % [nname, "chosen" if chosen else "near"]
		if not _dots_drawn.has(drawn_dot):
			print("hexy drawn: share_dot %s %s" % [nname, "chosen" if chosen else "near"])
		_dots_now.append(drawn_dot)
		if not modal:
			hit(Rect2(np - Vector2(HIT_UNITS, HIT_UNITS) * uu, Vector2(HIT_UNITS, HIT_UNITS) * uu * 2.0),
				{"do": "to", "id": String(nodes[i]["id"]), "name": String(nodes[i]["name"]), "linked": bool(nodes[i]["linked"])})
	_dots_drawn = _dots_now.duplicate()
	_dots_now.clear()
	# The balance: one hexagon per coin, or the empty cell. (b205c) v7: the acts are ring cells.
	if v7.is_empty():
		_doors(v, modal)
	var count: Variant = v.get("rhythm_count")
	var mark: String = "buzz" if bool(v.get("rhythm_buzz", false)) else ("countdown %d" % int(count) if count is int else "")
	if mark != "":
		var at: Vector2 = c + Vector2(0.0, side() * 0.36)
		label(at, "buzz" if mark == "buzz" else str(count), Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		if mark != _rhythm_drawn:
			print("hexy drawn: rhythm " + mark)
	_rhythm_drawn = mark
	var song: String = String(v.get("song_state", ""))
	if song != "":
		if String(v.get("song_step", "")) == "":
			label(c + Vector2(0.0, side() * 0.30), song, Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		if song == "receiving":
			var progress: float = clampf(float(v.get("song_progress", 0.0)), 0.0, 1.0)
			var radius: float = side() * 0.15
			arc(c, radius, -PI / 2.0, -PI / 2.0 + TAU * progress, Kit.GOLD, px(Style.STRUT))  # (gd6, build 708) recorded, drawn in _draw
		if not modal and bool(v.get("song_starter", false)) and song in ["playing", "paused"]:
			var control: String = "song_pause" if song == "playing" else "song_resume"
			var at: Vector2 = c + Vector2(0.0, side() * 0.38)
			hex_handle(at, "solid", "pause" if song == "playing" else "resume", {"do": control})
		if song != _song_drawn:
			print("hexy drawn: song " + song)
	_song_drawn = song
	# (gd6, build 782: "no visual feedback of what is going on") the song's step, in plain
	# words; a failure that can be retried is the retry handle
	var step: String = String(v.get("song_step", ""))
	var song_notice: String = String(v.get("song_notice", ""))
	if step != "":
		var sat: Vector2 = c + Vector2(0.0, side() * 0.24)
		label(sat, step, Style.type_px(Style.SMALL, u), Kit.GOLD, true)
		if not modal and bool(v.get("song_retry", false)):
			var hw: float = side() * 0.30
			hit(Rect2(sat - Vector2(hw, side() * 0.04), Vector2(hw * 2.0, side() * 0.08)), {"do": "song_retry"})
		if step != _step_drawn:
			print("hexy drawn: song_step " + step)
	_step_drawn = step
	if song_notice != "" and song_notice != step:
		label(c + Vector2(0.0, side() * 0.30), song_notice, Style.type_px(Style.SMALL, u), Kit.GOLD, true)
	# (one tap per feature) the shot's result: two stills (the takes themselves are cells of Teach's grid).
	_draw_moment(v.get("shot_frames", []), modal)
	# (gd6, build 787) the six kind circles are gone (owner order): their ring holds the nearby
	# Hexys; their pick handles stole the act cells' taps (logcat: pick_shot over door_shot).
	# The hexagons on their way.
	for t in transfers:
		if npos.has(String(t["to"])) and String(t["dir"]) != "xchg":
			_flight(npos[String(t["to"])], t, not modal)
	if modal:
		if xchg is Dictionary and (bool((xchg as Dictionary).get("confirm", false)) or bool((xchg as Dictionary).get("failed", false))):
			_exchange_shell(npos, xchg as Dictionary, transfers)
		else:
			_pay_picker(v)
	else:
		for t in transfers:
			if npos.has(String(t["to"])) and String(t["dir"]) == "xchg":
				_flight(npos[String(t["to"])], t)
	var pay_state: String = "choose" if pay_picker else String((xchg as Dictionary).get("step", "")) if xchg is Dictionary else ""
	if pay_state != "" and pay_state != _pay_drawn:
		print("hexy drawn: pay " + pay_state)
	_pay_drawn = pay_state
	var wallet: Variant = v.get("wallet")
	if wallet is Dictionary and (wallet as Dictionary).get("entries") is Array:
		var first_wallet: bool = not _pay_ready
		_pay_ready = true
		for entry: Variant in ((wallet as Dictionary).get("entries") as Array):
			if not entry is Dictionary:
				continue
			var payment_row: Dictionary = entry
			if String(payment_row.get("kind", "")) != "pay" or bool(payment_row.get("void", false)):
				continue
			var payment: String = String(payment_row.get("id", ""))
			if payment != "" and not _pay_seen.has(payment):
				_pay_seen[payment] = true
				if not first_wallet and _pay_drawn != "done":
					print("hexy drawn: pay done")
					_pay_drawn = "done"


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


## The advertised names come from the selected linked peer's mesh advert.
func _pay_picker(v: Dictionary) -> void:
	backdrop()
	hex_handle(_ctr() + Vector2(-0.30, -0.38) * side(), "outline", "back", {"do": "share_back"})  # one level deep, a visible back
	var skills: Array = v.get("pay_skills", []) if v.get("pay_skills") is Array else []
	var c: Vector2 = _ctr()
	var shown: int = skills.size()
	if shown == 0:
		return
	var h: float = minf(px(22.0), side() * 0.68 / float(shown))
	var gap: float = h * 0.1
	var start_y: float = c.y - (float(shown) * (h + gap) - gap) / 2.0
	for i in range(shown):
		var at: Vector2 = Vector2(c.x, start_y + float(i) * (h + gap))
		var name: String = String(skills[i])
		var w: float = minf(side() * 0.72, maxf(px(100.0), float(name.length()) * px(9.0)))
		var rect := Rect2(at - Vector2(w / 2.0, h / 2.0), Vector2(w, h))
		poly(Hex.shape(at, w, h), Color(Kit.ACCENT, 0.18), Kit.GOLD, px(1.0))
		label(at, name, Style.type_px(Style.SMALL, u), Kit.INK, true)
		hit(rect, {"do": "pay_skill", "i": i})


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
		var tick_w: float = Style.LINE_W if k % 8 == 0 else Style.HAIR
		line(c + d * (r1 - (r1 - r0) * (1.0 if k % 8 == 0 else 0.5)), c + d * r1, Kit.GOLD if k % 8 == 0 else Color(STROKE, 0.6), px(tick_w))
	var fig: Variant = v.get("figure")
	var to: Variant = v.get("becoming")
	if fig is int:
		circle(board_point(int(fig), (BOARD_IN + BOARD_OUT) / 2.0), px(3.0), Style.BRIGHT, true)
	if fig is int and to is int and int(fig) != int(to):
		var a0: float = (board_point(int(fig), 1.0) - c).angle()
		var a1: float = (board_point(int(to), 1.0) - c).angle()
		if a1 < a0:
			a1 += TAU
		if a1 - a0 > PI:
			var t: float = a0
			a0 = a1 - TAU
			a1 = t
		arc(c, side() / 2.0 * (BOARD_IN - 0.03), a0, a1, Style.AMBER, px(Style.LINE_W))


## Share's act doors in the honeycomb around the wallet. The wallet cell holds
## the coin count (a reading), dashed while the wallet is absent.
func _doors(v: Dictionary, modal: bool) -> void:
	var c: Vector2 = _ctr()
	var s: float = HexGrid.side_to_touch(side() / 2.0 * 0.5, 1)
	var offer: Variant = v.get("rhythm_offer")
	if offer is Dictionary and String((offer as Dictionary).get("kind", "")) in [Spine.DOOR_RHYTHM, Spine.DOOR_SONG, Spine.DOOR_SHOT]:
		poly(HexGrid.hexagon(c, s), Color(Kit.ACCENT, 0.16), Kit.GOLD, px(1.2))
		label(c, "join " + String((offer as Dictionary).get("kind", "")), Style.type_px(Style.SMALL, u), Kit.INK, true)
		hit(Rect2(c - Vector2.ONE * s, Vector2.ONE * s * 2.0), {"do": "join_offer"})
		return
	var doors: Array = v.get("activity_doors", []) if v.get("activity_doors") is Array else []
	var acts: Array = v.get("acts", []) if v.get("acts") is Array else []
	for cell: Dictionary in HexGrid.cells(1, s):
		var at: Vector2 = c + Vector2(cell["at"])
		var pts: PackedVector2Array = HexGrid.hexagon(at, s)
		if int(cell["ring"]) == 0:
			var coins: Variant = v.get("coins")
			if coins is Dictionary:
				poly(pts, Color(Kit.COIN, 0.18), Kit.COIN, px(1.0))
				var fs: int = Style.type_px(Style.SMALL, u)
				label(at + Vector2(0, fs * 0.35), str(int((coins as Dictionary)["count"])), fs, Kit.COIN, true, Kit.bold())
			else:
				poly(pts, Style.NONE, EMPTY_RIM, px(1.0), px(4.0), px(3.0))
			continue
		var i: int = int(cell["i"])
		if i >= doors.size():
			poly(pts, Style.NONE, Color(STROKE, 0.4), px(0.7))
			continue
		var d: Dictionary = doors[i]
		var row: Dictionary = acts[i] if i < acts.size() else {}
		var running: bool = bool(row.get("running", false))
		var ready: bool = String(d.get("why", "")) == "" or running
		poly(pts, Color(Kit.ACCENT, 0.16) if ready else Style.NONE, Kit.ACCENT if ready else Color(STROKE, 0.6), px(1.0 if ready else 0.7))
		var fs: int = Style.type_px(Style.SMALL, u)
		# (share refactor, owner: "Start / Stop", "Progress bar") the act, its one button, its bar
		label(at + Vector2(0, -fs * 0.55), String(d["name"]), fs, Kit.INK if ready else Kit.MUTED, true)
		var button: String = "stop" if running else "start"
		label(at + Vector2(0, fs * 0.55), button, fs, Kit.GOLD if ready else Kit.MUTED, true, Kit.bold())
		var words: String = String(row.get("words", ""))
		var frac: Variant = row.get("frac")
		var bw: float = s * 1.2
		var by: float = at.y + s * 0.55
		if words != "" or frac is float:
			line(Vector2(at.x - bw / 2.0, by), Vector2(at.x + bw / 2.0, by), Color(STROKE, 0.5), px(Style.W_HEAVY))
			if frac is float:
				line(Vector2(at.x - bw / 2.0, by), Vector2(at.x - bw / 2.0 + bw * clampf(float(frac), 0.0, 1.0), by), Kit.GOLD, px(Style.W_HEAVY))
			if words != "":
				label(Vector2(at.x, by - fs * 0.15), words, Style.fine_px(fs), Kit.INK, true)
		var said: String = "%s %s %s %s" % [String(d["name"]), button, words, ("%.2f" % float(frac)) if frac is float else "-"]
		if String(_acts_drawn.get(String(d["name"]), "")) != said:
			_acts_drawn[String(d["name"])] = said
			print("hexy drawn: share_act " + said)
		# (gd6 Share redesign) one click: a running act stops; the selected act starts; any
		# other selects (its purpose and chips in the chat). The selected cell has a gold rim.
		var picked: bool = String(d["name"]) == String(v.get("share_open", ""))
		if picked:
			poly(HexGrid.hexagon(at, s * 0.92), Style.NONE, Kit.GOLD, px(1.6))
		if not modal:
			hit(Rect2(at - Vector2.ONE * s * 0.8, Vector2.ONE * s * 1.6),
				{"do": "share_stop" if running else ("activity_door" if picked else "share_cell"), "act": String(d["name"])})
		if String(d["name"]) == String(v.get("net_ring", "")):
			_handles(v, at, modal)


## (port batch 2) The handles a song or shot cell opens: the original bar's own controls for
## that lane (share / sync / beat / calibrate / pause / resume; join / arm / cut / gallery),
## small hexagons on an arc just outside the honeycomb, centred on the cell's own bearing.
func _handles(v: Dictionary, cell_at: Vector2, modal: bool) -> void:
	var c: Vector2 = _ctr()
	var s: float = HexGrid.side_to_touch(side() / 2.0 * 0.5, 1)
	var hs: Array = v.get("net_handles", []) if v.get("net_handles") is Array else []
	var base: float = (cell_at - c).angle()
	var rad: float = s * 3.35
	var step: float = deg_to_rad(21.0)
	var fs: int = Style.type_px(Style.SMALL, u)
	var drawn: Array[String] = []
	for k in range(hs.size()):
		var h: Array = hs[k]
		var a: float = base + (float(k) - float(hs.size() - 1) / 2.0) * step
		var at: Vector2 = c + Vector2(cos(a), sin(a)) * rad
		var hsz: float = s * 0.52
		poly(HexGrid.hexagon(at, hsz), Color(Kit.ACCENT, 0.16), Kit.GOLD, px(1.0))
		label(at + Vector2(0, fs * 0.35), String(h[1]), Style.fine_px(fs), Kit.INK, true)
		drawn.append(String(h[1]))
		if not modal:
			var act: Dictionary = {"do": "net_press", "handle": String(h[0])}
			hit(Rect2(at - Vector2.ONE * hsz, Vector2.ONE * hsz * 2.0), act)
	var said: String = ",".join(drawn)
	if said != _handles_drawn:
		_handles_drawn = said
		print("hexy drawn: share_handles " + said)




## Two real stills from one shot, once this phone holds both JPEGs.
func _draw_moment(value: Variant, modal: bool = true) -> void:
	var frames: Array = value if value is Array else []
	var textures: Array[Texture2D] = []
	var signature: Array[String] = []
	for frame: Variant in frames:
		if not frame is Dictionary:
			continue
		var path: String = String((frame as Dictionary).get("path", ""))
		if path == "":
			continue
		var texture: Texture2D = _shot_textures.get(path)
		if texture == null:
			var image: Image = Image.load_from_file(path)
			if image == null:
				continue
			texture = ImageTexture.create_from_image(image)
			_shot_textures[path] = texture
		textures.append(texture)
		signature.append(String((frame as Dictionary).get("id", "")) + ":" + path)
	if textures.size() != 2:
		_shot_drawn = ""
		return
	var radius: float = HexGrid.side_to_touch(side() / 2.0 * 0.5, 1) * 0.62
	for i in range(2):
		var at: Vector2 = shot_cell(i)
		var pts: PackedVector2Array = HexGrid.hexagon(at, radius)
		var uv := PackedVector2Array()
		for point: Vector2 in pts:
			uv.append((point - (at - Vector2.ONE * radius)) / (radius * 2.0))
		tex_poly(pts, uv, textures[i], Style.TINT)  # (gd6, build 708) recorded, drawn in _draw
		poly(pts, Style.NONE, Kit.GOLD, px(1.0))
	var now: String = "|".join(signature)
	if now != _shot_drawn:
		print("hexy drawn: shot hexagons 2")
	_shot_drawn = now


## (gd6 Share redesign) Where shot still `i` sits: on the doors' own honeycomb, its second ring,
## the cells lowest on the screen first (then left to right) -- a grid cell, never a free place.
func shot_cell(i: int) -> Vector2:
	var s: float = HexGrid.side_to_touch(side() / 2.0 * 0.5, 1)
	var ring2: Array = []
	for cell: Dictionary in HexGrid.cells(2, s):
		if int(cell["ring"]) == 2:
			ring2.append(Vector2(cell["at"]))
	ring2.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.y > b.y + 0.01 or (absf(a.y - b.y) <= 0.01 and a.x < b.x))
	return _ctr() + Vector2(ring2[i % ring2.size()])
