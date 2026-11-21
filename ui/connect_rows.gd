extends "res://ui/face.gd"
## (gd6 connect, owner 2026-11-17, build 140) TWO CIRCULAR CLOCKS around the radar, drawn by the
## scene (this layer draws outside the cube field, so it never clips):
##   the MOONS clock (top)   12 positions: my design Moon's six lines on the left half, the friend's
##                           on the right half, line 1 at the bottom of each half; each line a radial
##                           mark (yang whole, yin broken); the two matched lines bright in the
##                           relation's tone; the relation's name (match.gd lines table) in the centre
##   the CROSS clock (bottom) 24 positions: personality Sun (12 o'clock quarter), design Earth (3),
##                           personality Earth (6), design Sun (9), each gate's six lines on six
##                           consecutive positions clockwise; the active line bright; the birth date
##                           in the centre
## Every mark is one click (connect.gd: "gate", "moon"): Hexy says it in the chat.
## Prints "hexy drawn: connect_rows <...>" when what it shows changes.

const TONE_COLOR: Dictionary = {"harmonic": Style.LINE, "neutral": Style.DIM, "challenging": Style.AMBER}
const GAP: float = 10.0
## The cross clock's quarters: key -> the angle (deg clockwise from 12) of its quarter's centre.
const GATES: Array = [["p_sun", 0.0], ["d_earth", 90.0], ["p_earth", 180.0], ["d_sun", 270.0]]
## A line mark runs radially from (1 - MARK) R to R; a yin mark leaves a gap in its middle.
const MARK: float = 0.34

## The radar's disc in this control's px (cube_view sets them).
var disc_c: Vector2 = Vector2.ZERO
var disc_r: float = 0.0
## Kept for the older callers: the disc's bottom.
var band_top: float = 0.0
var _said: String = ""


func _init() -> void:
	super()
	visible = false
	clip_contents = false


func _c() -> Vector2:
	return disc_c if disc_r > 0.0 else Vector2(size.x / 2.0, band_top - size.x / 2.0)


func _r() -> float:
	return disc_r if disc_r > 0.0 else size.x / 2.0


## The top the Moons clock may reach: under the screen's top bar.
## (gd7) Hexy's band on top (this control's px): the Moons clock stays under it.
var hexy_bottom: float = 0.0
func ceil_y() -> float:
	if is_inside_tree():
		return maxf(hexy_bottom, (get_global_transform().affine_inverse() * Vector2(0.0, px(64.0))).y)
	return hexy_bottom


## The Moons clock: radius and centre, filling the room above the disc.
## (owner build 162 "move the Sun and Moon from Connect to top") the strip at the top of Hexy's
## half (this control's px): the Moons clock in its left half, the Sun/Earth cross in its right.
var strip: Rect2 = Rect2()
func _top_r() -> float:
	if not strip.has_area():
		return 0.0
	var r: float = minf(strip.size.x / 4.0, strip.size.y / 2.0) - px(GAP)
	return r if r >= px(18.0) else 0.0


## (b173) the cube view's Moon and Sun circles (x, y, r; r 0 none): the clocks fold into them.
var sky_moon: Vector3 = Vector3.ZERO
var sky_sun: Vector3 = Vector3.ZERO


func moon_r() -> float:
	if sky_moon.z > 0.0:
		return sky_moon.z
	if _top_r() > 0.0:
		return _top_r()
	var room: float = _c().y - _r() - px(GAP) * 2.0 - ceil_y()
	return clampf(room / 2.0, px(18.0), size.x * 0.3)


func moon_c() -> Vector2:
	if sky_moon.z > 0.0:
		return Vector2(sky_moon.x, sky_moon.y)
	if _top_r() > 0.0:
		return Vector2(strip.position.x + strip.size.x / 4.0, strip.get_center().y)
	return Vector2(size.x / 2.0, _c().y - _r() - px(GAP) - moon_r())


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


## The cross clock: radius and centre, filling the room between the disc and the chat.
func cross_r() -> float:
	if sky_sun.z > 0.0:
		return sky_sun.z
	if _top_r() > 0.0:
		return _top_r()
	var room: float = floor_y() - (_c().y + _r()) - px(GAP) * 2.0
	return clampf(room / 2.0, px(24.0), size.x * 0.4)


func cross_c() -> Vector2:
	if sky_sun.z > 0.0:
		return Vector2(sky_sun.x, sky_sun.y)
	if _top_r() > 0.0:
		return Vector2(strip.position.x + strip.size.x * 0.75, strip.get_center().y)
	return Vector2(size.x / 2.0, _c().y + _r() + px(GAP) + cross_r())


## The centre of gate k's quarter on the ring (deg clockwise from 12).
func gate_at(deg: float) -> Vector2:
	return cross_c() + _dir(deg) * cross_r() * (1.0 - MARK / 2.0)


static func _dir(deg: float) -> Vector2:
	var a: float = deg_to_rad(deg)
	return Vector2(sin(a), -cos(a))


func build(v: Dictionary) -> void:
	var said: PackedStringArray = PackedStringArray()
	# THE CROSS CLOCK, below the radar: 24 positions, 15 deg apart
	var cr: Dictionary = v.get("cross", {}) if v.get("cross") is Dictionary else {}
	var cc: Vector2 = cross_c()
	var rr: float = cross_r()
	circle(cc, rr * (1.0 - MARK) - px(4.0), Color(Style.LINE, 0.3), false, px(1.0))
	for g: Array in GATES:
		var gv: Variant = cr.get(g[0])
		for i in range(6):
			_line_mark(cc, rr, float(g[1]) - 37.5 + 15.0 * float(i), gv, i)
		var at: Vector2 = gate_at(float(g[1]))
		var hw: float = rr * 0.4
		hit(Rect2(at - Vector2(hw, hw), Vector2(hw, hw) * 2.0), {"do": "gate", "k": String(g[0])})
		said.append("%s=%s" % [g[0], ("%d.%d" % [int(gv["king_wen"]), int(gv["line"])]) if gv is Dictionary else "?"])
	var date: String = String(cr.get("date", ""))
	var fs: int = clampi(int(rr * 0.16), Style.type_px(Style.SMALL, u), Style.type_px(Style.BODY * 2, u))
	# (b174) no birth typed in the chat: no date (Hexy asks in the chat), never a "?"
	if date != "":
		label(cc + Vector2(0.0, float(fs) * 0.35), date, fs, Style.BRIGHT, true)
	said.append("date=%s r=%d" % [date if date != "" else "none", int(rr)])
	# THE MOONS CLOCK, above the radar: 12 positions, 30 deg apart
	var mp: Dictionary = v.get("moon", {}) if v.get("moon") is Dictionary else {}
	var tone: String = String(mp.get("tone", ""))
	var mc: Vector2 = moon_c()
	var mr: float = moon_r()
	var hl: Color = TONE_COLOR[tone] if tone != "" else Style.BRIGHT
	circle(mc, mr * (1.0 - MARK) - px(3.0), Color(Style.LINE, 0.3), false, px(1.0))
	for i in range(6):
		# the friend's on the right half (line 1 at 165 deg .. line 6 at 15), mine mirrored on the left
		_line_mark(mc, mr, 165.0 - 30.0 * float(i), mp.get("theirs"), i, hl)
		_line_mark(mc, mr, 195.0 + 30.0 * float(i), mp.get("mine"), i, hl)
	var ch: float = mr * 0.45
	hit(Rect2(mc.x - mr, mc.y - mr, mr - ch, mr * 2.0), {"do": "moon", "k": "mine"})
	hit(Rect2(mc.x + ch, mc.y - mr, mr - ch, mr * 2.0), {"do": "moon", "k": "theirs"})
	var rel: String = String(mp.get("rel", ""))
	var mfs: int = clampi(int(mr * 0.2), Style.type_px(Style.TINY, u), Style.type_px(Style.BODY, u))
	# (b174, owner: "the Moon circle shows ?") the real reading or nothing: the relation with the
	# friend, else my own design Moon (King Wen.line), else no label
	var mm: Variant = mp.get("mine")
	var reading: String = rel if rel != "" else (("%d.%d" % [int(mm["king_wen"]), int(mm["line"])]) if mm is Dictionary and (mm as Dictionary).has("king_wen") else "")
	var lr: Rect2 = Rect2()
	if reading != "":
		lr = label(mc + Vector2(0.0, float(mfs) * 0.35), reading, mfs, hl, true)
	hit(Rect2(mc - Vector2(ch, ch), Vector2(ch, ch) * 2.0), {"do": "moon", "k": "link"})
	if lr.size.x > ch * 2.0:
		pass  # a long name overflows the centre's touch; its middle stays inside it
	said.append("moon=%s rel=%s kind=%d" % [tone if tone != "" else "none", rel if rel != "" else "none", int(mp.get("kind", -1))])
	var line_said: String = " ".join(said)
	if line_said != _said:
		_said = line_said
		print("hexy drawn: connect_rows " + line_said)


## Line i (0 = line 1) of figure g as a radial mark at `deg` on the ring (c, r): yang whole, yin
## broken; the figure's active line in `bright`, the others dim. No figure: a dashed stub.
func _line_mark(c: Vector2, r: float, deg: float, g: Variant, i: int, bright: Color = Style.BRIGHT) -> void:
	var d: Vector2 = _dir(deg)
	var p0: Vector2 = c + d * r * (1.0 - MARK)
	var p1: Vector2 = c + d * r
	var w: float = clampf(r * 0.07, px(2.0), px(9.0))
	if not (g is Dictionary) or int((g as Dictionary).get("bits", -1)) < 0:
		line(p0, p1, Color(Style.DIM, 0.6), px(Style.LINE_W), px(2.0), px(2.0))
		return
	var col: Color = bright if i + 1 == int(g.get("line", 0)) else Color(Style.LINE, 0.55)
	if ((int(g["bits"]) >> i) & 1) == 1:
		line(p0, p1, col, w)
	else:
		line(p0, p0.lerp(p1, 0.4), col, w)
		line(p0.lerp(p1, 0.6), p1, col, w)
