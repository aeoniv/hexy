extends "res://ui/face.gd"
## 08 OUT (out.ts outHtml, reflectout.css .out-map .out-cell .out-guide): everything
## Hexy has as one map of hexagons, drawn from the centre of the square it is
## handed (the whole scene: the column between the dials and the chat band) and
## scaled with it. The view is the model's `map` (scripts/integration/model/out.gd).
##   centre   the 01 hexagon (lit when the person came from 01); a touch is the pinch in
##   six      the views 02 to 07 on a ring of 65 (Live at the left, clockwise); lit = the one
##            the person came from
##   twelve   the settings on a ring of 128 (Dials ... Leave, Brain, Access, Guide), the
##            twelfth slot empty; two faint guide circles under the two rings
##   opened   a group: its name in the centre (solid, a touch closes it), its cells as the
##            kit's one honeycomb (pitch 64.09) around it, in place of the two rings
##   cells    solid = on, outline = off or a stepped level (filled from the bottom),
##            dim = cannot be changed now, dashed = the app holds no value for it
##            (it does nothing); at most one word each, and a count above it
##   pulse    the teaching pulse: the 01 hexagon (pinch) or the Reflect hexagon (swipe),
##            brighter, one at a time; fixed, not an animation (the drawing's too)
## Two units, as the drawing: the map's own (the console's CSS px scaled by `o` =
## min(1, (w / 2 - 60) / 158), x u for the screen) for the cells and the rings, so
## the map is 158 o out from the centre at most, 146 at 412 x 840 and 120 at 360 x 740.
## Nothing on it is a sentence: the only words are the cells'. A touch (a tap, not a
## drag) lands inside a cell's target and goes to the model as a face tap (the screen's
## "face" gesture): view {n}, group {group}, back, cell {key}, teach.

const Hex = preload("res://ui/hex_handle.gd")
const Frame = preload("res://ui/frame_geometry.gd")
## (rd2) The retired RD build page (D120, D121), opened from the twelfth slot.
## (cl2, build 533) the RD build page (about 140 KB of script with its body) loads when it opens.
const RD_BUILD: String = "res://ui/rd_build_sheet.gd"

## The cell: 60 x (30 sqrt3), the regular flat-top hexagon. Rounding its height
## to 52 puts the outer ring corners 0.017 units beyond the required reach.
const CELL: Vector2 = Vector2(60.0, 51.96152422706632)
## The two rings' radii and the map's reach (the farthest corner of a ring-of-twelve cell), before `o`.
const RING6: float = 65.0
const RING12: float = 128.0
const REACH: float = 158.0
## out.ts VIEW_CELLS: the honeycomb cell each cube position took; opposite faces on opposite cells.
const VIEW_CELLS: Array[int] = [5, 6, 4, 3, 1, 2]
## .out-guide i: 1 px rgba(123, 196, 220, .2).
const GUIDE: Color = Color(Style.LINE, 0.2)
## The word's smallest drawn size (px) and its longest (characters).
const WORD_PX: int = Style.SMALL
const WORD_MAX: int = 8
## Handed in by ui/screen.gd: called with (kind: String, arg: Variant).
var on_gesture: Callable = Callable()
## (rd2) The ring-of-twelve slot the RD build cell takes (the model leaves it empty), its word,
## and the CanvasLayer index the sheet opens on (above everything the screen draws).
const RD_SLOT: int = 11
const RD_WORD: String = "RD build"
const RD_LAYER: int = 100
## (rd2) The open sheet and its layer; null when closed (nothing kept, nothing rendering).
var rd_layer: CanvasLayer = null
var rd_sheet: Control = null


func _init() -> void:
	# The scene host owns the one recognizer, including the pinch on this map.
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# --- the drawing's numbers (out.ts outGeometry, outRing, outCell) ------------------------------

## The map's scale for a column `w` CSS px wide: min(1, (w / 2 - 60) / 158).
static func out_scale(w: float) -> float:
	return minf(1.0, (w / 2.0 - 60.0) / REACH)


## outGeometry: the scale, the cell's half width, the first and second honeycomb pitches
## (cell to cell along the longer way), the outer radius and the gap to the dials.
static func out_metrics(w: float, h: float) -> Dictionary:
	var s: float = out_scale(w)
	return {"scale": s, "cell": 30.0 * s, "shell1": sqrt(3.0) * 30.0 * Frame.HONEYCOMB_SCALE * s,
		"shell2": 2.0 * sqrt(3.0) * 30.0 * Frame.HONEYCOMB_SCALE * s, "outer": REACH * s, "dial_gap": (h - 88.0 - 176.0) / 2.0 - REACH * s}


## (sh1) Cell i of `count` (6 views or 12 settings) on ring 1 or ring 2 of ONE
## flat-top honeycomb (ui/hex_grid.gd), side 30: the regular cells (60 x 30 sqrt3)
## edge to edge, no hexagon floating on a circle; before `o`.
const HexGrid = preload("res://ui/hex_grid.gd")
static func out_ring(i: int, count: int) -> Vector2:
	return HexGrid.point((1 if count == 6 else 7) + i, CELL.x / 2.0)


## outCell: cell k of the honeycomb at the drawing's pitch (the kit's one scale, 1.85); before `o`.
static func out_cell(k: int) -> Vector2:
	return Frame.honeycomb_point(k)


## The smallest font size (CSS px) whose drawn size is at least WORD_PX at scale `k`.
static func word_px(k: float) -> int:
	var f: int = WORD_PX
	while int(round(float(f) * k)) < WORD_PX and f < 32:
		f += 1
	return f


## The word as the cell shows it: at most WORD_MAX characters, the first five when those are
## too wide for the hexagon (width `w` px at font size `px`).
static func fit_word(word: String, px: int, w: float) -> String:
	var s: String = word.substr(0, WORD_MAX)
	if s != "" and Kit.width_of(s, px, Kit.sans_bold()) > w:
		s = word.substr(0, 5)
	return s


## The scale the cells are drawn at, in px per CSS px: o x u.
func map_scale() -> float:
	return out_scale(size.x / u) * u


# --- the map -----------------------------------------------------------------------------------

func build(v: Dictionary) -> void:
	var map: Variant = v.get("map")
	if not (map is Dictionary) or size.x < 1.0 or size.y < 1.0:
		return
	var m: Dictionary = map
	if not (m.get("open") is String):
		return
	var k: float = map_scale()
	var c: Vector2 = size / 2.0
	var centre: Dictionary = m.get("centre", {})
	var teach: String = String(m.get("teach", ""))
	if String(m.get("open", "")) == "":
		_hex(c, k, {"status": _lit_status(centre.get("lit")), "word": String(centre.get("word", "")), "level": -1.0, "count": 0},
			{"do": "view", "n": 1}, teach == "pinch")
		for vw in m.get("views", []):
			var i: int = int(vw["n"]) - 2
			_hex(c + out_ring(i, 6) * k, k, {"status": _lit_status(vw.get("lit")), "word": String(vw["word"]), "level": -1.0, "count": 0},
				{"do": "view", "n": int(vw["n"])}, teach == "swipe" and int(vw["n"]) == 7)
		for slot in m.get("slots", []):
			var act: Dictionary = {"do": "teach"} if bool(slot["teach"]) else {"do": "group", "group": String(slot["group"])}
			_hex(c + out_ring(int(slot["slot"]), 12) * k, k, {"status": "off", "word": String(slot["word"]), "level": -1.0, "count": 0}, act, false)
		# (rd2) the twelfth slot: the RD build page, drawn as the other settings cells.
		_hex(c + out_ring(RD_SLOT, 12) * k, k, {"status": "off", "word": RD_WORD, "level": -1.0, "count": 0}, {"do": "rd_build"}, false)
		return
	_hex(c, k, {"status": "on", "word": String(centre.get("word", "")), "level": -1.0, "count": 0}, {"do": "back"}, false)
	var cells: Array = m.get("cells", [])
	for j in range(cells.size()):
		var cell: Dictionary = cells[j]
		_hex(c + out_cell(j + 1) * k, k, cell, {"do": "cell", "key": String(cell["key"])}, false)


## A lit flag as a status: solid when lit, outline when not, dashed when the view does not say.
static func _lit_status(lit: Variant) -> String:
	if not (lit is bool):
		return "dashed"
	return "on" if bool(lit) else "off"


## One hexagon of the kit at `at`: its status and word, its level and count, its touch.
func _hex(at: Vector2, k: float, cell: Dictionary, action: Dictionary, pulse: bool) -> void:
	var h: Variant = Hex.new()
	h.centre = at
	h.size = CELL
	h.u = k
	h.font_px = word_px(k)
	h.word = fit_word(String(cell.get("word", "")), WORD_PX, 54.0 * k)
	match String(cell.get("status", "dashed")):
		"on":
			h.mode = Hex.Mode.FILLED
			h.fill = Kit.HEX_SOLID_STRONG if pulse else Kit.HEX_SOLID
		"dim":
			h.mode = Hex.Mode.DIM
		"off":
			h.mode = Hex.Mode.OUTLINED
			h.well = true
		_:
			# dashed, and any status the view does not know: a value the panel is not given is absent
			h.mode = Hex.Mode.DASHED
			h.well = true
	var level: float = float(cell.get("level", -1.0))
	if level >= 0.0 and h.mode == Hex.Mode.OUTLINED:
		h.level = level
	h.count = int(cell.get("count", 0))
	if pulse:
		h.rim = Kit.HEX_LIT
		h.glow = Color(Kit.HEX_GLOW, 0.55)
	items.append({"type": "hex", "rect": h.touch_rect(), "hex": h, "mode": h.mode, "level": h.level, "word": h.word, "count": h.count,
		"pulse": pulse, "number": cell.get("number"), "counts": cell.get("counts"),
		"readings": _readings(cell, at + Vector2(0, 14 * k), k),
		"key": String(action.get("key", action.get("group", action.get("do", ""))))})
	# A square centred inside the hexagon avoids overlap between neighbouring targets.
	hit(Rect2(at - Vector2.ONE * 20.0 * k, Vector2.ONE * 40.0 * k), action)


## Numeric marks and their exact font boxes, shared by drawing and bounds checks.
func _readings(cell: Dictionary, at: Vector2, k: float) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if cell.get("number") != null:
		rows.append({"at": at, "text": str(snappedf(float(cell.number), 0.01)) if cell.number is float else str(cell.number)})
	if cell.get("counts") is Array:
		for i in range(2):
			rows.append({"at": at + Vector2((i * 2 - 1) * 10 * k, 0), "text": str(cell.counts[i])})
	for row: Dictionary in rows:
		var extent: Vector2 = Vector2(Kit.width_of(row.text, WORD_PX, Kit.sans_bold()), Kit.sans_bold().get_height(WORD_PX))
		row["rect"] = Rect2(row.at - extent / 2, extent)
	return rows


func hit_at(p: Vector2) -> Dictionary:
	var t: Dictionary = _target_at(p)
	return t.action if not t.is_empty() else {}


## (ly1) The touch rect of the cell under `p` (48 dp at least), or an empty Rect2.
func hit_rect_at(p: Vector2) -> Rect2:
	var t: Dictionary = _target_at(p)
	return Kit.touch_rect(t.rect) if not t.is_empty() else Rect2()


## The cell whose drawn box holds `p`; else (ly1) the nearest whose box grown
## to the 48 dp touch minimum holds it (the drawn boxes never overlap).
func _target_at(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var best_d: float = INF
	for target: Dictionary in hits:
		if target.rect.has_point(p):
			return target
		var d: float = p.distance_to((target.rect as Rect2).get_center())
		if Kit.touch_rect(target.rect).has_point(p) and d < best_d:
			best_d = d
			best = target
	return best


# --- input -------------------------------------------------------------------------------------

## A tap at `p` (this control's px): the cell's action goes to the model.
func tap(p: Vector2) -> void:
	var a: Dictionary = hit_at(p)
	if String(a.get("do", "")) == "rd_build":
		open_rd_build()
		return
	if not a.is_empty() and on_gesture.is_valid():
		on_gesture.call("face", a)


# --- (rd2) the RD build page -------------------------------------------------------------------

## Opens the sheet on its own CanvasLayer at the viewport's root and hides the screen (the
## creature stage, the rings, the dials, the chat, this panel), as the retired front.gd did.
func open_rd_build() -> void:
	if rd_sheet != null or not is_inside_tree():
		return
	rd_layer = CanvasLayer.new()
	rd_layer.name = "RdBuildLayer"
	rd_layer.layer = RD_LAYER
	rd_sheet = (load(RD_BUILD) as GDScript).new()
	rd_sheet.name = "RdBuildSheet"
	rd_sheet.connect("closed", close_rd_build)
	rd_layer.add_child(rd_sheet)
	get_tree().root.add_child(rd_layer)
	var screen: Node = get_parent()
	if screen is CanvasItem:
		(screen as CanvasItem).visible = false


## The sheet's `closed` (its CLOSE or the swipe down): the sheet and its SubViewport are freed
## and 08 shows again as it was (the model never moved).
func close_rd_build() -> void:
	if rd_layer != null:
		rd_layer.queue_free()
	rd_layer = null
	rd_sheet = null
	var screen: Node = get_parent()
	if screen is CanvasItem:
		(screen as CanvasItem).visible = true


func rd_build_open() -> bool:
	return rd_sheet != null


# --- drawing -----------------------------------------------------------------------------------

func _draw() -> void:
	super._draw()
	for it: Dictionary in items:
		if String(it["type"]) == "hex":
			(it["hex"] as RefCounted).call("draw", self)
			for reading: Dictionary in it.readings:
				Kit.text_centre(self, reading.at, reading.text, WORD_PX, Kit.HEX_TEXT, Kit.sans_bold())
