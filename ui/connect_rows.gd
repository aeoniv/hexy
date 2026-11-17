extends "res://ui/face.gd"
## (gd6 connect, owner 2026-11-17: "keep the radar free, there's a lot of space around it";
## compatibility "requires sun and moon") THE COMPATIBILITY ROWS, drawn by the scene under the
## radar's disc (not on the cube: the radar stays alone in its circle). Seven cells in one line,
## no words: Sun, Earth, Moon at birth | Sun, Earth, Moon at design | the profile, then the one
## "do together" handle. Each cell is the relation of my line and the friend's
## (scripts/integration/model/connect.gd compat): filled in its tone's colour, harmonic
## (cyan), neutral (dim blue) or challenging (amber); hollow and dashed while no match holds it.
## The body is the mark inside: Sun a dot, Earth a ring, Moon a half disc; design cells have
## a doubled rim; the profile is a cell with two dots (the two Sun lines).
## Every cell is one click (connect.gd "compat_row": Hexy says the relation in the chat);
## the handle is connect.gd "together_rule" (says the activity and starts it when it can).
## Prints "hexy drawn: connect_rows <tones>" when what it shows changes.

const HexGrid = preload("res://ui/hex_grid.gd")

const HARMONIC: Color = Style.LINE
const NEUTRAL: Color = Style.DIM
const CHALLENGING: Color = Style.AMBER
const TONE_COLOR: Dictionary = {"harmonic": HARMONIC, "neutral": NEUTRAL, "challenging": CHALLENGING}
## A cell's side and the gaps (CSS px).
const CELL: float = 13.0
const STEP: float = 30.0
const GROUP_GAP: float = 12.0
const TOP_GAP: float = 52.0
## (gd6 fix) the touched Hexy's acts: a row of big cells right under the disc, above the rows
const ACT_R: float = 19.0
const ACT_STEP: float = 96.0
const ACT_TOP: float = 6.0

## Where the band starts (this control's px): the disc's bottom.
var band_top: float = 0.0
var _said: String = ""


func _init() -> void:
	super()
	visible = false


## The cell centres, left to right: 7 rows then the handle, centred on the control.
func cell_points() -> Array:
	var xs: Array = []
	var x: float = 0.0
	for k in range(8):
		if k == 3 or k == 6 or k == 7:
			x += GROUP_GAP
		xs.append(x)
		x += STEP
	var w: float = float(xs[7])
	var y: float = band_top + px(TOP_GAP + CELL)
	var out: Array = []
	for xv: float in xs:
		out.append(Vector2(size.x / 2.0 + px(xv - w / 2.0), y))
	return out


func build(v: Dictionary) -> void:
	_acts(v.get("shell"))
	var cp: Dictionary = v.get("compat", {}) if v.get("compat") is Dictionary else {}
	var rows: Array = cp.get("rows", []) if cp.get("rows") is Array and (cp.get("rows") as Array).size() == 7 else []
	if rows.is_empty():
		for k in range(7):
			rows.append({"key": "", "rel": "", "tone": ""})
	var pts: Array = cell_points()
	var r: float = px(CELL)
	var tones: PackedStringArray = PackedStringArray()
	for k in range(7):
		var row: Dictionary = rows[k]
		var tone: String = String(row.get("tone", ""))
		tones.append(tone if tone != "" else "?")
		var at: Vector2 = pts[k]
		var hexp: PackedVector2Array = HexGrid.hexagon(at, r)
		var ink: Color = Style.GROUND
		if tone == "":
			poly(hexp, Style.NONE, Color(Style.DIM, 0.8), px(1.0), px(3.0), px(2.0))
			ink = Color(Style.DIM, 0.8)
		else:
			poly(hexp, TONE_COLOR[tone], TONE_COLOR[tone], px(1.0))
		if k >= 3 and k <= 5:
			poly(HexGrid.hexagon(at, r + px(3.0)), Style.NONE, Color(ink if tone == "" else TONE_COLOR[tone], 0.7), px(1.0))
		_body(at, r, k, ink)
		hit(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "compat_row", "k": k})
	# the one handle: do together (a hexagon with the pair's line lit; dashed with no rule)
	var tr: Dictionary = v.get("together_rule", {}) if v.get("together_rule") is Dictionary else {}
	var hp: Vector2 = pts[7]
	if tr.is_empty():
		poly(HexGrid.hexagon(hp, r), Style.NONE, Color(Style.AMBER, 0.5), px(1.0), px(3.0), px(2.0))
	else:
		var live: bool = String(tr.get("start", "")) != ""
		poly(HexGrid.hexagon(hp, r), Style.NONE, Color(Style.AMBER, 1.0 if live else 0.6), px(1.6 if live else 1.0))
		var la: float = deg_to_rad(-90.0 + 60.0 * float(int(tr.get("line", 0))))
		poly(HexGrid.hexagon(hp + Vector2(cos(la), sin(la)) * r * 0.55, r * 0.25), Color(Style.AMBER, 1.0 if live else 0.6))
	hit(Rect2(hp - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "together_rule"})
	var said: String = ",".join(tones) + " together=" + String(tr.get("activity", "none"))
	if said != _said:
		_said = said
		print("hexy drawn: connect_rows " + said)


## The touched Hexy's acts, one big cell each with its word, lit when the app can do it now.
func _acts(shell: Variant) -> void:
	if not (shell is Dictionary):
		return
	var acts: Array = (shell as Dictionary).get("acts", [])
	var n: int = acts.size()
	var r: float = px(ACT_R)
	for i in range(n):
		var cell: Dictionary = acts[i]
		var at: Vector2 = Vector2(size.x / 2.0 + px(ACT_STEP) * (float(i) - float(n - 1) / 2.0), band_top + px(ACT_TOP) + r)
		var lit: bool = bool(cell.get("lit", false))
		poly(HexGrid.hexagon(at, r), Color(Style.LINE, 0.85 if lit else 0.25), Style.BRIGHT if lit else Color(Style.BRIGHT, 0.4), px(2.0))
		var fs: int = Style.type_px(Style.SMALL, u)
		label(at + Vector2(0.0, float(fs) * 0.35), String(cell.get("act", "")), fs, Style.GROUND if lit else Color(Style.BRIGHT, 0.6), true)
		hit(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "peer_act", "act": String(cell.get("act", ""))})


## The body's mark inside a cell: Sun a dot, Earth a ring, Moon a half disc, profile two dots.
func _body(at: Vector2, r: float, k: int, ink: Color) -> void:
	var b: float = r * 0.38
	match k:
		0, 3:
			circle(at, b, ink, true)
		1, 4:
			circle(at, b, ink, false, px(1.5))
		2, 5:
			var half: PackedVector2Array = PackedVector2Array()
			for i in range(13):
				var a: float = deg_to_rad(-90.0 + 15.0 * float(i))
				half.append(at + Vector2(cos(a), sin(a)) * b)
			poly(half, ink)
		_:
			circle(at + Vector2(-b * 0.8, 0.0), b * 0.5, ink, true)
			circle(at + Vector2(b * 0.8, 0.0), b * 0.5, ink, true)
