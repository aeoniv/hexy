extends "res://ui/face.gd"
## (gd6 connect, owner 2026-11-17) WHAT SITS AROUND THE RADAR, drawn by the scene (not on the
## cube: the radar stays alone in its circle):
##   the MOONS (compatibility uses the Moon only)  BIG, above the circle: my Moon and the friend's,
##                             the bar between them coloured by their relation in match.gd's lines
##                             table: harmonic cyan, neutral dim blue, challenging amber; dashed
##                             while a figure is missing
##   DO TOGETHER               the one handle right of the moons
##   the CROSS OF INCARNATION  BIG, below the circle: personality Sun top, personality Earth bottom,
##                             design Sun left, design Earth right (Sun and Earth opposite); each
##                             hexagram turned so its line 1 is nearest the cross centre (its lines
##                             perpendicular to the ray); the birth date written in the centre;
##                             the active line bright, the others dim
## No act row: a touched Hexy's chat / match / leave are chips on Hexy's line in the chat.
## Every mark is one click (connect.gd: "gate", "moon", "together_rule"): Hexy says it.
## Prints "hexy drawn: connect_rows <...>" when what it shows changes.

const HexGrid = preload("res://ui/hex_grid.gd")

const TONE_COLOR: Dictionary = {"harmonic": Style.LINE, "neutral": Style.DIM, "challenging": Style.AMBER}
## A hexagram's proportions in units of its width w: six lines LH thick, LG apart.
const LH: float = 0.11
const LG: float = 0.09
## The cross hub (centre to each gate's line 1), in units of w: room for the date.
const HUB: float = 0.62
const GAP: float = 10.0
## The clock's ring radius, in units of a gate's width.
const RING: float = 1.25
## The cross: each gate's direction from the cross centre.
const GATES: Array = [["p_sun", Vector2(0, -1)], ["p_earth", Vector2(0, 1)], ["d_sun", Vector2(-1, 0)], ["d_earth", Vector2(1, 0)]]

## The radar's disc in this control's px (cube_view sets them).
var disc_c: Vector2 = Vector2.ZERO
var disc_r: float = 0.0
## Kept for the older callers: the disc's bottom.
var band_top: float = 0.0
var _said: String = ""


func _init() -> void:
	super()
	visible = false
	# (phone 139 screenshot: the cross cut off at the cube field's bottom) face.gd clips to its rect;
	# this layer draws outside the field (above and below the disc), so it never clips
	clip_contents = false


func _c() -> Vector2:
	return disc_c if disc_r > 0.0 else Vector2(size.x / 2.0, band_top - size.x / 2.0)


func _r() -> float:
	return disc_r if disc_r > 0.0 else size.x / 2.0


## A hexagram's stack height for width w.
static func stack(w: float) -> float:
	return w * (6.0 * LH + 5.0 * LG)


## The moons' width: as big as the room above the disc allows.
func moon_w() -> float:
	var room: float = _c().y - _r() - px(GAP) * 2.0
	return clampf(room / (6.0 * LH + 5.0 * LG), px(20.0), minf(px(72.0), size.x * 0.22))


## (owner 2026-11-17 "bigger") The lower area the cross fills: from the disc to above the chat.
const FLOOR: float = 0.82


## (phone 137: the cross came out tiny) this control is the cube's field, not the screen: the
## floor is FLOOR of the SCREEN's height, in this control's px; the control's own height off-tree.
## Prints "hexy proof: connect_cross w=<px> room=<px>" when it changes.
func floor_y() -> float:
	if is_inside_tree():
		var vh: float = get_viewport_rect().size.y
		var gy: float = vh * FLOOR
		var ct: Variant = chat_top()
		if ct != null:
			gy = minf(gy, float(ct))
		return (get_global_transform().affine_inverse() * Vector2(0.0, gy)).y
	return size.y * FLOOR


## (owner, build 138: "the chat component is covering the cross") the top of the floating chat's
## drawn lines and chips, in global px, read at runtime from the screen's chat room; null when
## there is none (or the history is raised: then the chat covers the face by design).
var _chat_top_said: int = -1
func chat_top() -> Variant:
	var n: Node = get_parent()
	while n != null and not ("chat" in n and n.get("chat") is Control):
		n = n.get_parent()
	if n == null:
		return null
	var band: Control = n.get("chat")
	var room: Variant = band.get("room")
	if not (room is Control) or not bool((room as Control).get("collapsed")) or not band.is_visible_in_tree():
		return null
	var top: float = INF
	for b: Dictionary in (room as Control).call("bubbles"):
		if float(b.get("alpha", 1.0)) > 0.05:
			top = minf(top, ((room as Control).get_global_transform() * (b.rect as Rect2).position).y)
	for c: Dictionary in (room as Control).call("chips"):
		if c.get("rect") is Rect2:
			top = minf(top, ((room as Control).get_global_transform() * (c.rect as Rect2).position).y)
	if top == INF:
		top = (band.get_global_transform() * (band.call("prompt_rect") as Rect2).position).y
	if int(top) != _chat_top_said:
		_chat_top_said = int(top)
		print("hexy proof: connect_cross chat_top=%d" % int(top))
	return top - px(GAP)


## The gates' width: the whole lower area (extent = 2 (hub + stack)), at most a quarter of the width.
func cross_w() -> float:
	var room: float = floor_y() - (_c().y + _r()) - px(GAP) * 2.0
	# (owner, build 138: "turn the hexagrams 90 degrees to look like a clock") each gate's lines run
	# along its ray like a clock hand: its extent along the ray is w, across it the stack
	# (owner, build 139: "circular like a clock") a ring of radius RING w; each gate on it, its
	# lines radial: extent = 2 (RING + 1/2) w
	var w: float = room / (2.0 * (RING + 0.5))
	return clampf(w, px(16.0), size.x * 0.2)


func cross_c() -> Vector2:
	var w: float = cross_w()
	return Vector2(size.x / 2.0, _c().y + _r() + px(GAP) + w * (RING + 0.5))


## Where the gate in direction dir sits (its figure's centre).
func gate_at(dir: Vector2) -> Vector2:
	var w: float = cross_w()
	return cross_c() + dir * (w * RING)


## The moons' centre line, above the disc.
func row_y() -> float:
	return _c().y - _r() - px(GAP) - stack(moon_w()) / 2.0


func build(v: Dictionary) -> void:
	var said: PackedStringArray = PackedStringArray()
	# THE CROSS OF INCARNATION, below the radar
	var cr: Dictionary = v.get("cross", {}) if v.get("cross") is Dictionary else {}
	var cw: float = cross_w()
	# the clock face: its ring through the four gates, a tick at each hour between them
	var cc0: Vector2 = cross_c()
	circle(cc0, cw * RING, Color(Style.LINE, 0.35), false, px(1.5))
	for hr in range(12):
		if hr % 3 != 0:
			var ha: float = TAU * float(hr) / 12.0
			var hd: Vector2 = Vector2(sin(ha), -cos(ha))
			line(cc0 + hd * cw * (RING - 0.12), cc0 + hd * cw * (RING + 0.12), Color(Style.LINE, 0.5), px(1.5))
	for g: Array in GATES:
		var dir: Vector2 = g[1]
		var at: Vector2 = gate_at(dir)
		# line 1 on the clockwise side of the hand: the six lines read round the clock face
		var inward: Vector2 = Vector2(-dir.y, dir.x)
		_figure(at, cr.get(g[0]), Style.BRIGHT, cw, inward)
		hit(_box(at, cw, inward), {"do": "gate", "k": String(g[0])})
		said.append("%s=%s" % [g[0], "y" if cr.get(g[0]) is Dictionary else "?"])
	var date: String = String(cr.get("date", ""))
	var fs: int = clampi(int(cw * 0.32), Style.type_px(Style.SMALL, u), Style.type_px(Style.BODY * 2, u))
	label(cross_c() + Vector2(0.0, float(fs) * 0.35), date if date != "" else "?", fs, Style.BRIGHT if date != "" else Style.DIM, true)
	said.append("date=%s w=%d" % [date if date != "" else "?", int(cw)])
	# THE MOONS, above the radar: mine left, the friend's right
	var mw: float = moon_w()
	var cx: float = size.x / 2.0
	var y: float = row_y()
	var mp: Dictionary = v.get("moon", {}) if v.get("moon") is Dictionary else {}
	var tone: String = String(mp.get("tone", ""))
	var a: Vector2 = Vector2(cx - mw * 1.1, y)
	var b: Vector2 = Vector2(cx + mw * 1.1, y)
	_figure(a, mp.get("mine"), Style.BRIGHT, mw, Vector2.DOWN)
	_figure(b, mp.get("theirs"), Style.BRIGHT, mw, Vector2.DOWN)
	hit(_box(a, mw, Vector2.UP), {"do": "moon", "k": "mine"})
	hit(_box(b, mw, Vector2.UP), {"do": "moon", "k": "theirs"})
	var l0: Vector2 = a + Vector2(mw / 2.0 + px(6.0), 0.0)
	var l1: Vector2 = b - Vector2(mw / 2.0 + px(6.0), 0.0)
	if tone == "":
		line(l0, l1, Color(Style.DIM, 0.8), px(2.0), px(3.0), px(3.0))
	else:
		line(l0, l1, TONE_COLOR[tone], px(4.0))
	# (owner, build 138: "look at the 6 kinds of relationship") six dots on the bar, Companionship
	# (0 lines apart) .. Karmic (5 apart), the pair's kind lit in its tone
	var kind: int = int(mp.get("kind", -1))
	for i in range(6):
		var dp: Vector2 = l0.lerp(l1, (float(i) + 0.5) / 6.0)
		var lit: bool = i == kind
		poly(HexGrid.hexagon(dp, px(6.5 if lit else 3.5)), (TONE_COLOR[tone] if tone != "" else Style.DIM) if lit else Color(Style.DIM, 0.6))
	hit(Rect2(Vector2(l0.x, y - px(14.0)), Vector2(maxf(px(24.0), l1.x - l0.x), px(28.0))), {"do": "moon", "k": "link"})
	said.append("moon=%s kind=%d" % [tone if tone != "" else "?", kind])
	# (owner, build 139) no Do together handle here: it is the "together" chip on a touched Hexy
	var tr: Dictionary = v.get("together_rule", {}) if v.get("together_rule") is Dictionary else {}
	var line_said: String = " ".join(said) + " together=" + String(tr.get("activity", "none"))
	if line_said != _said:
		_said = line_said
		print("hexy drawn: connect_rows " + line_said)


## A figure's box: w across its lines, its stack along dir (vertical for an up/down figure).
func _box(at: Vector2, w: float, dir: Vector2) -> Rect2:
	var half: Vector2 = (Vector2(w, stack(w)) if is_zero_approx(dir.x) else Vector2(stack(w), w)) / 2.0
	return Rect2(at - half, half * 2.0)


## A hexagram {bits, line} centred at `at`, width w; `inward` points from the figure toward its
## line 1 (DOWN = upright; toward the cross centre for a gate). Yang whole, yin broken; the active
## line in `bright`, the others dim. No figure: a dashed box.
func _figure(at: Vector2, g: Variant, bright: Color, w: float, inward: Vector2) -> void:
	if not (g is Dictionary) or int((g as Dictionary).get("bits", -1)) < 0:
		var bx: Rect2 = _box(at, w, inward)
		poly(PackedVector2Array([bx.position, Vector2(bx.end.x, bx.position.y), bx.end, Vector2(bx.position.x, bx.end.y)]),
			Style.NONE, Color(Style.DIM, 0.8), px(1.0), px(2.0), px(2.0))
		return
	var bits: int = int(g["bits"])
	var active: int = int(g.get("line", 0))
	var lh: float = w * LH
	var step: float = w * (LH + LG)
	var across: Vector2 = Vector2(-inward.y, inward.x)
	var first: Vector2 = at + inward * (stack(w) / 2.0 - lh / 2.0)
	for i in range(6):
		var mid: Vector2 = first - inward * step * float(i)
		var col: Color = bright if i + 1 == active else Color(Style.LINE, 0.55)
		var p0: Vector2 = mid - across * w / 2.0
		if ((bits >> i) & 1) == 1:
			line(p0, p0 + across * w, col, lh)
		else:
			line(p0, p0 + across * w * 0.4, col, lh)
			line(p0 + across * w * 0.6, p0 + across * w, col, lh)
