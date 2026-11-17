extends "res://ui/face.gd"
const ConnectSpine = preload("res://scripts/logic/floor/spine.gd")
## 05 Connect (connectshare.ts connectHtml): the radar of the Hexys near,
## drawn from the middle of the square it is handed and scaled with it.
##   a disc of 200 drawing units across (one unit = side / 200); the cells and
##   strokes in CSS px times u (the two units of the drawing).
##   hop circles   three, 38 / 57 / 76 units out (ds1: the retired TOUCH / ROOM
##                 / FAR rings, radar_draw.ring_of); dashed while the mesh holds
##                 no list (absent); nothing to touch
##   sectors       the brain's eight levels fill the eight wedges from the
##                 centre out (78 units at 1); no source, no fill
##   rim           eight arcs, one per wedge; the heading's bump lights them
##                 (absent without a heading); the bump's wedge says the heading
##   marks         one per Hexy near in a fixed slot, on ROOM (57) at 1 hop, FAR (76)
##                 at 2 or 3 (radar_draw.ring_of; TOUCH only when the link says so)
##                 (hollow when it sent none); light by how lately it was heard;
##                 a relayed one is soft, has an arc over its wedge and a line
##                 to the Hexy it is heard through; touch = take it as the other
##   facing        this phone's measured heading as a needle; a peer's as a short tick
##   links         the pairs that claim each other; a gathering lights its room
##   creature      (cl1) the original tensegrity over the centre, drawn by the cube (no glyph)
##   sweep         (cut1) with no Hexy near, one hair turning from the centre to the rim
##   centre        the one hexagon: outlined (touch says what the mesh holds),
##                 dashed when the mesh is absent (then the handle to Allow all)
##   shell         a touched Hexy: a dark disc over the radar, chat and match in
##                 one honeycomb shell (solid = the app can do it now, dim says
##                 why in the chat), the centre closes
##   roster        (ws) a Hexy in the current act together: a small kit hexagon
##                 beside its mark (a reading, no word)
## Nothing on it is a sentence: chat is a word, match shows two numbers.
## Nothing is drawn beyond the circle of radius side / 2.

const Frame = preload("res://ui/frame_geometry.gd")
const Hex = preload("res://ui/hex_handle.gd")
const Ico = preload("res://ui/ico_glyph.gd")
const HexGrid = preload("res://ui/hex_grid.gd")

## (ds1) The radar's constants and its shared strokes live once in ui/radar_draw.gd (01 draws it too).
const Radar = preload("res://ui/radar_draw.gd")
const STROKE: Color = Radar.STROKE
const SECTOR: Color = Radar.SECTOR
const MARK: Color = Radar.MARK
const SOLID: Color = Radar.SOLID
const SECTOR_UNITS: float = Radar.SECTOR_UNITS
const RIM_UNITS: float = Radar.RIM_UNITS
const MARK_UNITS: float = Radar.MARK_UNITS
const HIT_UNITS: float = Radar.HIT_UNITS

var _drawn_heading: Variant = null
var _drawn_blips: Dictionary = {}
var _needle: Variant = null
var _needle_said: String = ""
var _blip_said: Dictionary = {}
var _icons_said: Dictionary = {}


static func _metres(d: float) -> String:
	return ("%.1f" % d) if d < 10.0 else str(int(roundf(d)))


## (connect refactor) The metric rings: 1 m, 3 m, 10 m (the only numbers), and the dashed ring
## of the Hexys with no distance yet.
func _metric_rings(mt: Dictionary, dashed: bool, labelled: bool = true) -> void:
	var r0: float = side() / 2.0
	var hc: Dictionary = _hair(STROKE, 0.6, 0.35)
	for ring: Dictionary in mt.get("rings", []):
		var r: float = r0 * float(ring["frac"])
		circle(_ctr(), r, hc["color"], false, hc["width"], px(3.0) if dashed else 0.0, px(3.0) if dashed else 0.0)
		if labelled:
			label(_ctr() + Vector2(px(3.0), -r - px(1.0)), "%d m" % int(ring["m"]), Style.type_px(Style.TINY, u), Color(STROKE, 0.7), false)
	circle(_ctr(), r0 * float(mt.get("unknown_frac", 0.92)), Color(STROKE, 0.3), false, hc["width"], px(2.0), px(4.0))


## (cut1 fix, build 505) The radar is the resting face: a drag on it is always the
## cube's turn, also when it starts on a blip, a door of the meeting or the centre
## (a tap still lands on them; face.gd's default "ignore" swallowed the swipe at home).
func swipe_mode(_p: Vector2) -> String:
	return ""


## The radius (drawing units) of hop circle h: 19 + 19 h = 38, 57, 76 (radar_draw.gd).
static func hop_radius(h: int) -> float:
	return Radar.hop_radius(h)


func _ctr() -> Vector2:
	return size / 2.0


## One drawing unit in px: the disc is 200 units across.
func _uu() -> float:
	return Radar.unit(self)


## A hairline: the drawing's stroke in units, at least 1 px wide, its opacity scaled by the width it lost.
func _hair(color: Color, units: float, opacity: float = 1.0) -> Dictionary:
	return Radar.hair(self, color, units, opacity)


## One cell of the honeycomb, 40 x 46 CSS px about `at`: "solid" (the app can do it now), "dim" (it cannot),
## "outline" (a handle that is only a place) or "dashed" (absent), with at most one word. Returns the box.
func hex_cell(at: Vector2, state: String, word: String = "") -> Rect2:
	# (sh1) a regular flat-top hexagon of the one honeycomb (ui/hex_grid.gd), side 23 CSS px
	var sd: float = px(Hex.CELL.y / 2.0)
	var pts: PackedVector2Array = HexGrid.hexagon(at, sd)
	var rim: float = px(Kit.W_HEX)
	var ink: Color = Kit.HEX_TEXT_DARK
	match state:
		"solid":
			poly(pts, SOLID)
		"dim":
			poly(pts, Color(Kit.HEX_SOLID, Kit.HEX_SOLID.a * Kit.HEX_DIM_OPACITY))
			ink = Color(Kit.HEX_TEXT_DARK, Kit.HEX_DIM_OPACITY)
		"outline":
			poly(HexGrid.hexagon(at, sd - rim / 2.0), Style.NONE, Kit.ACCENT, rim)
			ink = Kit.HEX_TEXT
		_:
			poly(HexGrid.hexagon(at, sd - rim / 2.0), Style.NONE, Kit.ACCENT, rim, px(4.0), px(3.0))
			ink = Kit.HEX_TEXT
	if word != "":
		var fs: int = Style.type_px(Style.SMALL, u)
		var fo: Font = Kit.bold()
		label(Vector2(at.x, at.y + (fo.get_ascent(fs) - fo.get_descent(fs)) / 2.0), word, fs, ink, true, fo)
	return Rect2(at - Vector2(sd, sd * sqrt(3.0) / 2.0), Vector2(sd * 2.0, sd * sqrt(3.0)))


## A cell that is touched: its box is its hit.
func hex_handle(at: Vector2, state: String, word: String, action: Dictionary) -> void:
	hit(hex_cell(at, state, word), action)


## The dark disc over the radar while a shell is open (connectshare.css .cs-shell: opaque to 62 % of the
## square's farthest corner, clear at 72 %), as three discs of rising opacity, none beyond the circle.
func backdrop() -> void:
	var s: float = side()
	circle(_ctr(), s * 0.5, Color(Kit.WELL, 0.31), true)
	circle(_ctr(), s * 0.4735, Color(Kit.WELL, 0.638), true)
	circle(_ctr(), s * 0.4384, Color(Kit.WELL, 1.0), true)


## The centre of cell k of the honeycomb around the centre (the kit's one honeycomb), in px.
func shell_cell(k: int) -> Vector2:
	return _ctr() + Frame.honeycomb_point(k) * u


func build(v: Dictionary) -> void:
	_needle = null
	if side() < 1.0:
		return
	var c: Vector2 = _ctr()
	var uu: float = _uu()
	var shell: Variant = v.get("shell")
	# (gd6 connect, owner 2026-11-17) THE FLY BRAIN'S REAL HEADING RING: the calcium radar as a
	# compass rose fixed to the world, turned by my magnetometer; its wedges and its rim's lit bump
	# are the central complex's compass cells. No needle, no sweep: every mark a reading.
	var fdeg: Variant = (v.get("facing", {}) as Dictionary).get("deg")
	Radar.calcium(self, {"sectors": v.get("sectors"), "bump": v.get("bump")}, fdeg)
	# `_needle` keeps the heading the rose is turned by (my compass), for the proof; nothing drawn
	_needle = float(fdeg) if (fdeg is float or fdeg is int) else null
	var cell: int = int(v.get("bump_cell", -1))
	var said: String = "%s %d" % [str(_needle), cell]
	if said != _needle_said:
		_needle_said = said
		print("hexy drawn: brain_bump cell=%d heading=%s" % [cell, str(int(roundf(float(_needle)))) if _needle != null else "none"])
	# The three hop circles: dashed while the mesh holds no list.
	var dashed: bool = bool(v.get("dashed", false))
	# (cl2) the rings are the original radar's (scripts/integration/radar/fly_calcium_radar_original.gd:
	# touch / room / far at 0.30 / 0.56 / 0.82 of its field), handed in by the model.
	if v.get("metric") is Dictionary:
		_metric_rings(v["metric"], dashed, not (shell is Dictionary))
	else:
		_orig_rings(v, dashed)
	if shell is Dictionary:
		_shell(v, shell)
		return
	# (gd6 connect) the GOAL: the friend's measured direction on the rim, only with my compass to
	# turn it onto the screen; none measured, nothing drawn (no fake arrow)
	_goal_mark(v.get("goal"), fdeg)
	# (gd6 connect) the triangle you / friend / hour on Q6 (it replaces the three dials here)
	_triangle(v.get("triangle"), v.get("together_rule"))
	# The marks of the Hexys near, then what joins them.
	var marks: Array = v.get("marks", []) if v.get("marks") is Array else []
	var at: Dictionary = {}
	for mk in marks:
		at[String(mk["id"])] = blip_at(v, mk)
	var lh: Dictionary = _hair(STROKE, 0.6, 1.0)
	if v.get("links") is Array:
		for pair in v["links"]:
			if at.has(String(pair[0])) and at.has(String(pair[1])):
				line(at[String(pair[0])], at[String(pair[1])], lh["color"], lh["width"])
	var room: Variant = v.get("room")
	if room is Dictionary and bool((room as Dictionary).get("gathered", false)):
		_room(at, (room as Dictionary).get("who", []))
	for mk in marks:
		_mark(mk, at)
	if v.get("joined") is Array:
		for id in v["joined"]:
			if at.has(String(id)):
				_wish_hex(at[String(id)] + Vector2(0.0, -(MARK_UNITS + 5.0) * uu), true)
	# The centre: one outlined hexagon; dashed while the mesh is absent, then it is the way to Allow all.
	# (cl1) the creature is the original tensegrity drawn over the centre by the cube (its 3D
	# stage, 0.35 of the disc): no glyph here. The centre keeps its touch; only the absent
	# mesh's dashed hexagon (the way to Allow all) is drawn.
	var act: Dictionary = {"do": "allow"} if bool(v.get("allow", false)) else {"do": "me"}
	if dashed:
		hex_handle(c, "dashed", "", act)
	else:
		var sd: float = px(Hex.CELL.y / 2.0)
		hit(Rect2(c - Vector2(sd, sd), Vector2(sd, sd) * 2.0), act)


## One Hexy near: its via line, the arc over its wedge when it is heard through another, its mark.
func _mark(mk: Dictionary, at: Dictionary) -> void:
	var uu: float = _uu()
	var p: Vector2 = at[String(mk["id"])]
	var light: float = float(mk["light"])
	var direct: bool = bool(mk["direct"])
	if not direct and at.has(String(mk["via"])):
		var vh: Dictionary = _hair(STROKE, 0.35, 0.5 * light)
		line(p, at[String(mk["via"])], vh["color"], vh["width"])
	if not direct and int(mk["wedge"]) >= 0:
		var arc_pts: PackedVector2Array = PackedVector2Array()
		for q in Frame.cell_arc(p.distance_to(_ctr()), 0, 8, float(mk["angle"]), 1.0, 0.0):  # (cl2) on the blip's own ring
			arc_pts.append(_ctr() + q)
		if arc_pts.size() >= 2:
			polyline(arc_pts, Color(STROKE, 0.35 * light), Style.LINE_W * uu)
	if not direct:
		circle(p, (MARK_UNITS + 1.5) * uu, Color(MARK, 0.14 * light), true)
		circle(p, (MARK_UNITS + 0.75) * uu, Color(MARK, 0.22 * light), true)
	Radar.mark(self, p, light, bool(mk["hollow"]))
	var met: Variant = null
	if view.get("metric") is Dictionary:
		met = ((view["metric"] as Dictionary).get("marks", {}) as Dictionary).get(String(mk["id"]))
	if met is Dictionary:
		# (connect refactor) a small nose toward where its phone points (its compass against mine);
		# none without a compass on both phones
		var nose_deg: Variant = met.get("nose_deg")
		var na: float = deg_to_rad((float(nose_deg) if nose_deg != null else float(met["angle"])) - 90.0)
		var nd: Vector2 = Vector2(cos(na), sin(na))
		var tip: Vector2 = p + nd * (MARK_UNITS + 5.0) * uu
		var side_v: Vector2 = Vector2(-nd.y, nd.x) * 2.2 * uu
		var base: Vector2 = p + nd * (MARK_UNITS + 1.0) * uu
		if bool(met["nose"]):
			poly(PackedVector2Array([tip, base + side_v, base - side_v]), Color(MARK, light), Color(MARK, light), px(1.0))
		var dm: Variant = met.get("distance_m")
		var dtext: String = _metres(float(dm)) if (dm is float or dm is int) else "unknown"
		# (build 114) the label: "<x> m" after a landed round, "measuring..." while it runs,
		# "too noisy, retry" after a failed one (a handle that asks the round again)
		var said_label: String = String(met.get("label", ""))
		if said_label != "":
			var lr: Rect2 = label(p + Vector2((MARK_UNITS + 4.0) * uu, -(MARK_UNITS + 2.0) * uu), said_label, Style.type_px(Style.TINY, u), Color(MARK, light), false)
			if bool(met.get("retry", false)) and bool(mk.get("touchable", true)):
				hit(lr, {"do": "range_retry", "id": String(mk["id"])})
		var said: String = "%s m=%s angle=%d label=%s" % [String(mk["id"]).left(8), dtext, int(roundf(float(met["angle"]))), said_label]
		if String(_blip_said.get(String(mk["id"]), "")) != said:
			_blip_said[String(mk["id"])] = said
			print("hexy drawn: connect_blip " + said)
	else:
		Radar.facing_tick(self, p, mk.get("facing"), light)
	if bool(mk.get("wish", false)):
		_wish_hex(p + (_ctr() - p).normalized() * px(13.0), true)
	# (sh1) its figure as the vector equilibrium glyph beside the mark (six lines outside Reflect)
	if mk.get("figure") is int:
		six_dots(p + Vector2((MARK_UNITS + 7.0) * uu, 0.0), 4.0 * uu, int(mk["figure"]))
	if bool(mk.get("touchable", true)):
		hit(Radar.hit_rect(self, p), {"do": "peer", "id": String(mk["id"]), "name": String(mk["name"])})


## Proof follows the canvas draw, never just the model tick. The log keeps the
## last printed heading so small turns accumulate to the ten-degree boundary.
func _draw() -> void:
	super._draw()
	if not OS.is_debug_build():
		return
	_proof(int(view.get("now_ms", 0)))
	if _needle == null:
		_drawn_heading = null
	elif _drawn_heading == null or absf(wrapf(float(_needle) - float(_drawn_heading), -180.0, 180.0)) >= 10.0:
		print("hexy proof: radar_heading %.1f acc=none" % float(_needle))
		print("hexy drawn: needle %.1f" % float(_needle))
		_drawn_heading = _needle
	# Opening a card hides the radar; it says nothing about the real link age.
	if view.get("shell") is Dictionary:
		return
	var current: Dictionary = {}
	for mk: Dictionary in view.get("marks", []):
		if not (mk.get("age_ms") is int) or not mk.has("slot"):
			continue
		var id: String = String(mk.id)
		var row: Dictionary = {"slot": mk.slot, "level": mk.level, "seen": mk.last_seen_ms}
		current[id] = row
		var old: Dictionary = _drawn_blips.get(id, {})
		if old.get("slot") != row.slot or old.get("level") != row.level:
			print("hexy proof: radar_blip %s slot=%d level=%s age_ms=%d" % [id.left(8), row.slot, row.level, mk.age_ms])
	for id: String in _drawn_blips:
		if not current.has(id):
			var row: Dictionary = _drawn_blips[id]
			print("hexy proof: radar_blip %s slot=%d level=gone age_ms=%d" % [id.left(8), row.slot, maxi(0, int(view.get("now_ms", 0)) - int(row.seen))])
	_drawn_blips = current


## A gathering: the room is lit, the Hexys in it joined to each other and to me, each ringed.
func _room(at: Dictionary, who: Variant) -> void:
	if not (who is Array):
		return
	var uu: float = _uu()
	var c: Vector2 = _ctr()
	var inside: Array = []
	for w in who:
		if at.has(String(w)):
			inside.append(String(w))
	for i in range(inside.size()):
		var p: Vector2 = at[inside[i]]
		var toward: Vector2 = (p - c).normalized()
		line(c + toward * px(26.0), p, Color(MARK, 0.9), Style.LINE_W * uu)
		circle(p, (MARK_UNITS + 2.5) * uu, Color(MARK, 0.9), false, maxf(1.0, 0.6 * uu))
		for j in range(i + 1, inside.size()):
			line(p, at[inside[j]], Color(MARK, 0.9), Style.LINE_W * uu)


## A touched Hexy: the dark disc, chat and match around the centre, the centre that closes, the Hexy beside it.
func _shell(_v: Dictionary, shell: Dictionary) -> void:
	backdrop()
	var acts: Array = shell.get("acts", [])
	# (connect refactor) three icons drawn as geometry: chat (a speech bubble), compatibility
	# (two overlapping circles and its score), leave (an arrow out of a door)
	var cells: Array = [1, 3, 5]
	for i in range(acts.size()):
		var cell: Dictionary = acts[i]
		var at: Vector2 = _ctr() + (shell_cell(cells[i] if i < cells.size() else 1) - _ctr()) * 0.78
		var lit: bool = bool(cell["lit"])
		# (build 114) big bright icons: a filled cell, the kit's bright stroke, a word under each
		var cr: float = px(Hex.CELL.y) * 0.6
		poly(HexGrid.hexagon(at, cr), Color(Kit.HEX_SOLID, 0.95 if lit else 0.35), Kit.INK if lit else Color(Kit.INK, 0.45), px(2.0))
		hit(Rect2(at - Vector2(cr, cr), Vector2(cr, cr) * 2.0), {"do": "peer_act", "act": String(cell["act"])})
		var col: Color = Kit.INK if lit else Color(Kit.INK, 0.45)
		var word: String = String(cell["act"])
		match String(cell["act"]):
			ConnectSpine.DOOR_CHAT:
				_icon_chat(at, col)
			ConnectSpine.DOOR_MATCH:
				_icon_match(at, col, shell.get("match"))
				var sc: Variant = match_score(shell.get("match"))
				word = "match %d%%" % int(sc) if sc != null else "match"
			"leave":
				_icon_leave(at, col)
		label(at + Vector2(0.0, cr + px(10.0)), word, Style.type_px(Style.SMALL, u), Kit.INK if lit else Color(Kit.INK, 0.5), true, Kit.bold())
		var isaid: String = "%s %s" % [String(cell["act"]), "lit" if lit else "dim"]
		if String(_icons_said.get(String(cell["act"]), "")) != isaid:
			_icons_said[String(cell["act"])] = isaid
			print("hexy drawn: connect_icon " + isaid)
	var pair: Variant = shell.get("pair")
	if pair is Dictionary and (pair as Dictionary).get("me") is int and (pair as Dictionary).get("them") is int:
		# (sh1) the pair: one vector equilibrium, struts coloured by pair state (amber me, cyan them)
		Ico.add_to(self, _ctr(), px(14.0), Ico.lines_of(int(pair["me"])), Ico.pair_colors(int(pair["me"]), int(pair["them"])))
	else:
		circle(_ctr() + Vector2(px(10.0), 0.0), px(3.0), MARK, true)

func _icon_chat(at: Vector2, col: Color) -> void:
	var w: float = px(32.0)
	var h: float = px(22.0)
	var r := Rect2(at - Vector2(w / 2.0, h / 2.0 + px(4.0)), Vector2(w, h))
	box(r, Style.NONE, col, px(2.6), px(6.0))
	poly(PackedVector2Array([r.position + Vector2(px(8.0), h), r.position + Vector2(px(18.0), h), r.position + Vector2(px(6.0), h + px(10.0))]), col)


## The match's score: the share of the six figure lines the two agree on, null without a result.
static func match_score(value: Variant) -> Variant:
	if value is Dictionary and (value as Dictionary).get("result") is Dictionary:
		var d: int = clampi(int(((value as Dictionary)["result"] as Dictionary).get("sun_figure_distance", 6)), 0, 6)
		return int(roundf(100.0 * float(6 - d) / 6.0))
	return null


## Two overlapping circles and the match's score: the share of the six figure lines the two
## agree on (the match result's sun_figure_distance); no result, no number.
func _icon_match(at: Vector2, col: Color, _value: Variant) -> void:
	circle(at + Vector2(-px(8.0), 0.0), px(12.0), col, false, px(2.6))
	circle(at + Vector2(px(8.0), 0.0), px(12.0), col, false, px(2.6))


func _icon_leave(at: Vector2, col: Color) -> void:
	box(Rect2(at - Vector2(px(16.0), px(16.0)), Vector2(px(18.0), px(32.0))), Style.NONE, col, px(2.6))
	line(at + Vector2(-px(4.0), 0.0), at + Vector2(px(18.0), 0.0), col, px(2.6))
	poly(PackedVector2Array([at + Vector2(px(22.0), 0.0), at + Vector2(px(12.0), -px(8.0)), at + Vector2(px(12.0), px(8.0))]), col)


## Edges read the Sun figure distance; the two small kit hexagons read wishes.
func _match_marks(at: Vector2, value: Variant) -> void:
	if not (value is Dictionary):
		return
	var row: Dictionary = value
	var pts: PackedVector2Array = Hex.shape(at, px(Hex.CELL.x), px(Hex.CELL.y))
	var result: Variant = row.get("result")
	if result is Dictionary:
		for edge in range(6):
			line(pts[edge], pts[(edge + 1) % 6], Color(MARK, 0.25), px(Style.LINE_W))
		var figure_count: int = clampi(int(result.get("sun_figure_distance", 0)), 0, 6)
		for edge in range(figure_count):
			line(pts[edge], pts[(edge + 1) % 6], MARK, px(Style.STRUT))
		text(Rect2(at + Vector2(-px(25.0), -px(10.0)), Vector2(px(50.0), px(16.0))), "%d / %d" % [figure_count, int(result.sun_line_distance)], Style.type_px(Style.TINY, u), MARK, true)
		var line_count: int = clampi(int(result.get("sun_line_distance", 0)), 0, 5)
		for n in range(line_count):
			circle(at + Vector2((float(n) - 2.0) * px(5.0), -px(29.0)), px(1.8), MARK, true)
	_wish_hex(at + Vector2(-px(8.0), px(12.0)), bool(row.get("mine", false)))
	_wish_hex(at + Vector2(px(8.0), px(12.0)), bool(row.get("theirs", false)))

func _wish_hex(at: Vector2, standing: bool) -> void:
	var mark = Hex.new()
	mark.centre = at
	mark.size = Vector2(px(10.0), px(12.0))
	mark.mode = Hex.Mode.FILLED if standing else Hex.Mode.DASHED
	for op: Dictionary in mark.plan():
		match String(op.op):
			"fill": poly(op.pts, op.color)
			"rim": poly(op.pts, Style.NONE, op.color, op.width, op.dash, op.gap)


## (sh1) Two Hexys meet, no tap: the pair cast at the centre (one vector equilibrium,
## struts by pair state) and the six doors suggested around it on the 7-cell
## honeycomb (ui/hex_grid.gd), lit = open here; a door opens the acts with them.
func _meeting(mt: Dictionary) -> void:
	# (cl2, A22 build 522: the doors and their words over the egg) the six doors sit on a ring
	# OUTSIDE the creature's disc (0.35): cell centres at 0.55 of the disc's radius, side 0.17,
	# never over it; no words on them and no pair cast at the centre (the chat says the meeting).
	var c: Vector2 = _ctr()
	var R: float = side() / 2.0
	var sd: float = R * DOOR_SIDE
	var doors: Array = mt.get("doors", [])
	for i in range(6):
		var a: float = deg_to_rad(-90.0 + 60.0 * float(i))
		var at: Vector2 = c + Vector2(cos(a), sin(a)) * R * DOOR_RING
		var d: Dictionary = doors[i] if i < doors.size() else {}
		var lit: bool = bool(d.get("lit", false))
		poly(HexGrid.hexagon(at, sd), Color(Kit.ACCENT, 0.18) if lit else Style.NONE, Kit.ACCENT if lit else Color(STROKE, 0.45), px(Style.LINE_W if lit else Style.HAIR))
		hit(Rect2(at - Vector2.ONE * sd * 0.9, Vector2.ONE * sd * 1.8), {"do": "meet_door", "door": String(d.get("name", "")), "id": String(mt["id"])})


## (cl2) The meeting's door ring and door side, as fractions of the disc's radius.
const DOOR_RING: float = 0.55
const DOOR_SIDE: float = 0.17
## (cl2) The original radar's three rings, at their fractions of its field (the disc x field).
func _orig_rings(v: Dictionary, dashed: bool) -> void:
	var geo: Dictionary = v.get("radar_geo", {})
	var rings: Array = geo.get("rings", [])
	if rings.is_empty():
		Radar.hop_rings(self, dashed)
		return
	var field: float = side() / 2.0 * float(geo.get("field", 0.9))
	var hc: Dictionary = _hair(STROKE, 0.6, 0.35)
	for f in rings:
		circle(_ctr(), field * float(f), hc["color"], false, hc["width"], px(3.0) if dashed else 0.0, px(3.0) if dashed else 0.0)


## (cl2) Where a Hexy near sits: the original radar's place (its bearing when one exists,
## else its ring by hops at the fan angle), in this face's px.
func blip_at(v: Dictionary, mk: Dictionary) -> Vector2:
	if v.get("metric") is Dictionary:
		var mt: Variant = ((v["metric"] as Dictionary).get("marks", {}) as Dictionary).get(String(mk["id"]))
		if mt is Dictionary:
			var mr: float = side() / 2.0 * float(mt["frac"])
			var ma: float = deg_to_rad(float(mt["angle"]) - 90.0)
			return _ctr() + Vector2(cos(ma), sin(ma)) * mr
	var geo: Dictionary = v.get("radar_geo", {})
	var g: Variant = (geo.get("marks", {}) as Dictionary).get(String(mk["id"]))
	if not (g is Dictionary):
		return Radar.mark_at(self, int(mk.get("slot_hops", mk["hops"])), float(mk["angle"]))
	var r: float = side() / 2.0 * float(geo.get("field", 0.9)) * float(g["frac"])
	var a: float = deg_to_rad(float(g["angle"]) - 90.0)
	return _ctr() + Vector2(cos(a), sin(a)) * r


## (cl2) A figure as the 6-dot ring (no star): line i a dot at 60 i degrees from the top,
## filled for yang, an outline for yin.
func six_dots(at: Vector2, r: float, figure: int) -> void:
	for i in range(6):
		var a: float = deg_to_rad(-90.0 + 60.0 * float(i))
		var p: Vector2 = at + Vector2(cos(a), sin(a)) * r
		var yang: bool = ((figure >> i) & 1) == 1
		circle(p, r * 0.32, Color(MARK, 0.9), yang, Style.HAIR * u)


## (gd6 connect, owner 2026-11-17) THE PROOF, once a second while Connect is drawn:
##   hexy proof: connect_radar heading=<deg> bump=<cell> goal=<deg|none> goal_src=<gps|ear|none> steer=<v>
##   hexy proof: connect_peers peers=<id:dist_m:bearing|?>,...
##   hexy proof: connect_triangle you-friend=<n|?> you-hour=<n|?> friend-hour=<n|?> together=<activity|none>
const ConnectModel = preload("res://scripts/integration/model/connect.gd")
const PROOF_MS: int = 1000
var _proof_at: int = -PROOF_MS


func _proof(now_ms: int) -> void:
	if now_ms - _proof_at < PROOF_MS and now_ms >= _proof_at:
		return
	_proof_at = now_ms
	for l: String in ConnectModel.proof_lines(view):
		print("hexy proof: " + l)


## (gd6 connect) The goal on the rim: a small filled wedge pointing out at the friend's measured
## direction (true bearing less my compass: the rose is heads-up). Nothing without a goal or a compass.
func _goal_mark(goal: Variant, my_deg: Variant) -> void:
	if not (goal is Dictionary) or not ((goal as Dictionary).get("deg") is float or (goal as Dictionary).get("deg") is int):
		return
	if not (my_deg is float or my_deg is int):
		return
	var uu: float = _uu()
	var a: float = deg_to_rad(float(goal["deg"]) - float(my_deg) - 90.0)
	var d: Vector2 = Vector2(cos(a), sin(a))
	var n: Vector2 = Vector2(-d.y, d.x)
	var tip: Vector2 = _ctr() + d * (RIM_UNITS + 6.0) * uu
	var base: Vector2 = _ctr() + d * (RIM_UNITS - 3.0) * uu
	poly(PackedVector2Array([tip, base + n * 3.5 * uu, base - n * 3.5 * uu]), Kit.GOLD)


## (gd6 connect) The triangle's place: its centre below the creature, on the disc's lower half;
## node k (0 you, 1 friend, 2 hour) at TRI_R of the disc's radius from it.
const TRI_CENTRE: float = 0.60
const TRI_R: float = 0.17


func tri_node(k: int) -> Vector2:
	var R: float = side() / 2.0
	var at: Vector2 = _ctr() + Vector2(0.0, TRI_CENTRE * R)
	var deg: float = [150.0, 30.0, -90.0][k]
	return at + Vector2(cos(deg_to_rad(deg)), sin(deg_to_rad(deg))) * TRI_R * R


## The width of an edge of `d` lines apart: the closer the pair, the heavier (0 -> 3 px, 6 -> 0.6 px).
func edge_width(d: int) -> float:
	return px(0.6) + px(2.4) * float(6 - clampi(d, 0, 6)) / 6.0


## Three nodes (each figure as six small hexagons, yang filled; one dashed hexagon when missing),
## three edges (the Hamming distance as weight and its number at the edge's middle; dashed with no
## number when unknown), and the pair's activity at the centre (its line lit; a handle only when it
## can start). The triangle's one colour is AMBER (the pair's, ico_glyph.gd), apart from the radar's.
const TRI: Color = Style.AMBER


func _tri_node(at: Vector2, r: float, figure: Variant) -> void:
	if not (figure is int):
		poly(HexGrid.hexagon(at, r), Style.NONE, Color(TRI, 0.6), px(1.0), px(2.0), px(2.0))
		return
	for i in range(6):
		var a: float = deg_to_rad(-90.0 + 60.0 * float(i))
		var p: Vector2 = at + Vector2(cos(a), sin(a)) * r
		var yang: bool = ((int(figure) >> i) & 1) == 1
		poly(HexGrid.hexagon(p, r * 0.32), Color(TRI, 0.9) if yang else Style.NONE, Color(TRI, 0.9), px(1.0))


func _triangle(t: Variant, rule: Variant) -> void:
	if not (t is Dictionary):
		return
	var td: Dictionary = t
	var R: float = side() / 2.0
	var nodes: Array = [td.get("you"), td.get("friend"), td.get("hour")]
	var pts: Array = [tri_node(0), tri_node(1), tri_node(2)]
	var edges: Array = [[0, 1, td.get("you_friend")], [0, 2, td.get("you_hour")], [1, 2, td.get("friend_hour")]]
	var centre: Vector2 = (pts[0] + pts[1] + pts[2]) / 3.0
	for e: Array in edges:
		var a: Vector2 = pts[e[0]]
		var b: Vector2 = pts[e[1]]
		var dir: Vector2 = (b - a).normalized()
		var gap: float = R * 0.06
		if e[2] is int:
			line(a + dir * gap, b - dir * gap, Color(TRI, 0.85), edge_width(int(e[2])))
			var mid: Vector2 = (a + b) / 2.0
			var out: Vector2 = (mid - centre).normalized()
			var fs: int = Style.type_px(Style.TINY, u)
			label(mid + out * px(9.0) + Vector2(0.0, float(fs) * 0.35), str(int(e[2])), fs, Color(TRI, 0.9), true)
		else:
			line(a + dir * gap, b - dir * gap, Color(TRI, 0.5), px(1.0), px(3.0), px(3.0))
	for k in range(3):
		_tri_node(pts[k], R * 0.045, nodes[k])
	if rule is Dictionary and not (rule as Dictionary).is_empty():
		var rd: Dictionary = rule
		var hr: float = R * 0.05
		var live: bool = String(rd.get("start", "")) != ""
		poly(HexGrid.hexagon(centre, hr), Style.NONE, Color(TRI, 1.0 if live else 0.5), px(1.0 if not live else 1.6))
		var la: float = deg_to_rad(-90.0 + 60.0 * float(int(rd["line"])))
		poly(HexGrid.hexagon(centre + Vector2(cos(la), sin(la)) * hr * 0.55, hr * 0.25), Color(TRI, 1.0 if live else 0.6))
		if live:
			hit(Rect2(centre - Vector2(hr, hr), Vector2(hr, hr) * 2.0), {"do": "together_rule", "act": String(rd.get("activity", ""))})
