extends "res://ui/face.gd"
## (gd6 connect, owner 2026-11-17) WHAT SITS AROUND THE RADAR, drawn by the scene (not on the
## cube: the radar stays alone in its circle):
##   the CROSS OF INCARNATION  my four gates just outside the circle: personality Sun at the top,
##                             personality Earth on the right, design Sun on the left, design Earth
##                             at the bottom; each its hexagram (six lines from the bottom, yang
##                             whole, yin broken), the active line bright, the others dim
##   the MOONS (compatibility uses the Moon only)  under the circle, my Moon and the friend's, the
##                             mark between them coloured by their relation in match.gd's lines
##                             table: harmonic cyan, neutral dim blue, challenging amber; hollow
##                             (dashed) while a figure is missing
##   DO TOGETHER               the one handle beside the moons
##   the ACTS                  a touched Hexy's chat, match, leave: big cells on the same row
## Every mark is one click (connect.gd: "gate", "moon", "together_rule", "peer_act"): Hexy says it.
## Prints "hexy drawn: connect_rows <...>" when what it shows changes.

const HexGrid = preload("res://ui/hex_grid.gd")

const TONE_COLOR: Dictionary = {"harmonic": Style.LINE, "neutral": Style.DIM, "challenging": Style.AMBER}
## A hexagram: W wide, six lines LH thick, LG apart (CSS px).
const W: float = 14.0
const LH: float = 2.0
const LG: float = 2.0
const GATE_GAP: float = 4.0
const ROW_GAP: float = 32.0
const ACT_R: float = 17.0
## The gates' places: key -> direction from the centre.
const GATES: Array = [["p_sun", Vector2(0, -1)], ["p_earth", Vector2(1, 0)], ["d_sun", Vector2(-1, 0)], ["d_earth", Vector2(0, 1)]]

## The radar's disc in this control's px (cube_view sets them).
var disc_c: Vector2 = Vector2.ZERO
var disc_r: float = 0.0
## Kept for the older callers: the disc's bottom.
var band_top: float = 0.0
var _said: String = ""


func _init() -> void:
	super()
	visible = false


func _h() -> float:
	return px(6.0 * LH + 5.0 * LG)


## Where gate k sits (its figure's centre).
func gate_at(dir: Vector2) -> Vector2:
	var c: Vector2 = disc_c if disc_r > 0.0 else Vector2(size.x / 2.0, band_top - size.x / 2.0)
	var r: float = disc_r if disc_r > 0.0 else size.x / 2.0
	var half: Vector2 = Vector2(px(W), _h()) / 2.0
	var at: Vector2 = c + dir * (r + px(GATE_GAP) + (half.x if dir.y == 0.0 else half.y))
	at.x = clampf(at.x, half.x + 1.0, size.x - half.x - 1.0)
	return at


## The bottom row's centre line.
func row_y() -> float:
	var bottom: float = (disc_c.y + disc_r) if disc_r > 0.0 else band_top
	# (gd6) on the bottom gate's line, so the chat floating below never covers it
	return bottom + px(GATE_GAP) + _h() / 2.0


func build(v: Dictionary) -> void:
	var said: PackedStringArray = PackedStringArray()
	var cr: Dictionary = v.get("cross", {}) if v.get("cross") is Dictionary else {}
	for g: Array in GATES:
		var at: Vector2 = gate_at(g[1])
		_figure(at, cr.get(g[0]), Style.BRIGHT)
		hit(_box(at), {"do": "gate", "k": String(g[0])})
		said.append("%s=%s" % [g[0], "y" if cr.get(g[0]) is Dictionary else "?"])
	var cx: float = size.x / 2.0
	var y: float = row_y()
	var mp: Dictionary = v.get("moon", {}) if v.get("moon") is Dictionary else {}
	var tone: String = String(mp.get("tone", ""))
	var a: Vector2 = Vector2(cx - px(140.0), y)
	var b: Vector2 = Vector2(cx - px(80.0), y)
	_figure(a, mp.get("mine"), Style.BRIGHT)
	_figure(b, mp.get("theirs"), Style.BRIGHT)
	hit(_box(a), {"do": "moon", "k": "mine"})
	hit(_box(b), {"do": "moon", "k": "theirs"})
	# the joining mark: a bar between the two moons in the relation's colour, dashed when unknown
	var l0: Vector2 = a + Vector2(px(W) / 2.0 + px(4.0), 0.0)
	var l1: Vector2 = b - Vector2(px(W) / 2.0 + px(4.0), 0.0)
	if tone == "":
		line(l0, l1, Color(Style.DIM, 0.8), px(2.0), px(3.0), px(3.0))
	else:
		line(l0, l1, TONE_COLOR[tone], px(4.0))
	hit(Rect2((l0 + l1) / 2.0 - Vector2(px(12.0), px(12.0)), Vector2(px(24.0), px(24.0))), {"do": "moon", "k": "link"})
	said.append("moon=%s" % (tone if tone != "" else "?"))
	# do together: one handle
	var tr: Dictionary = v.get("together_rule", {}) if v.get("together_rule") is Dictionary else {}
	var hp: Vector2 = Vector2(cx - px(36.0), y)
	var r: float = px(13.0)
	if tr.is_empty():
		poly(HexGrid.hexagon(hp, r), Style.NONE, Color(Style.AMBER, 0.5), px(1.0), px(3.0), px(2.0))
	else:
		var live: bool = String(tr.get("start", "")) != ""
		poly(HexGrid.hexagon(hp, r), Style.NONE, Color(Style.AMBER, 1.0 if live else 0.6), px(1.6 if live else 1.0))
		var la: float = deg_to_rad(-90.0 + 60.0 * float(int(tr.get("line", 0))))
		poly(HexGrid.hexagon(hp + Vector2(cos(la), sin(la)) * r * 0.55, r * 0.25), Color(Style.AMBER, 1.0 if live else 0.6))
	hit(Rect2(hp - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "together_rule"})
	_acts(v.get("shell"), cx, y)
	var line_said: String = " ".join(said) + " together=" + String(tr.get("activity", "none"))
	if line_said != _said:
		_said = line_said
		print("hexy drawn: connect_rows " + line_said)


func _box(at: Vector2) -> Rect2:
	var half: Vector2 = Vector2(px(W), _h()) / 2.0
	return Rect2(at - half, half * 2.0)


## A hexagram {bits, line} at `at`: line 1 at the bottom, yang whole, yin broken; the active line
## in `bright`, the others dim. No figure: a dashed box.
func _figure(at: Vector2, g: Variant, bright: Color) -> void:
	var w: float = px(W)
	if not (g is Dictionary) or int((g as Dictionary).get("bits", -1)) < 0:
		var bx: Rect2 = _box(at)
		poly(PackedVector2Array([bx.position, Vector2(bx.end.x, bx.position.y), bx.end, Vector2(bx.position.x, bx.end.y)]),
			Style.NONE, Color(Style.DIM, 0.8), px(1.0), px(2.0), px(2.0))
		return
	var bits: int = int(g["bits"])
	var active: int = int(g.get("line", 0))
	var top: float = at.y - _h() / 2.0
	for i in range(6):
		var y: float = top + _h() - px(LH) / 2.0 - float(i) * px(LH + LG)
		var col: Color = bright if i + 1 == active else Color(Style.LINE, 0.55)
		var x0: float = at.x - w / 2.0
		if ((bits >> i) & 1) == 1:
			line(Vector2(x0, y), Vector2(x0 + w, y), col, px(LH))
		else:
			line(Vector2(x0, y), Vector2(x0 + w * 0.4, y), col, px(LH))
			line(Vector2(x0 + w * 0.6, y), Vector2(x0 + w, y), col, px(LH))


## The touched Hexy's acts, one big cell each with its word, lit when the app can do it now.
func _acts(shell: Variant, cx: float, y: float) -> void:
	if not (shell is Dictionary):
		return
	var acts: Array = (shell as Dictionary).get("acts", [])
	var r: float = px(ACT_R)
	for i in range(acts.size()):
		var cell: Dictionary = acts[i]
		var at: Vector2 = Vector2(cx + px(42.0 + 56.0 * float(i)), y)
		var lit: bool = bool(cell.get("lit", false))
		poly(HexGrid.hexagon(at, r), Color(Style.LINE, 0.85 if lit else 0.25), Style.BRIGHT if lit else Color(Style.BRIGHT, 0.4), px(2.0))
		var fs: int = Style.type_px(Style.SMALL, u)
		label(at + Vector2(0.0, float(fs) * 0.35), String(cell.get("act", "")), fs, Style.GROUND if lit else Color(Style.BRIGHT, 0.6), true)
		hit(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), {"do": "peer_act", "act": String(cell.get("act", ""))})
