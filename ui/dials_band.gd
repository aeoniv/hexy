extends Control
## THE DIALS (s6 screen; face-f; dl1 the readings): three dials side by side,
## centred, top 6, padding 2 10, gap 10; each a ring (viewBox -22 -22 44 44 at
## 46 px). (ui1) No word under a ring: a touch says the dial in the chat. In
## 08 they are drawn large: top 40, gap 18, rings 84 px.
##   ring     six arcs r 17 (arc 0 at the bottom, clockwise; each from
##            90 + 60 i + 4 to + 56 degrees), stroke 3.4: each arc one reading
##            of its dial (scripts/logic/dials/readings.gd), its track
##            rgba(142,163,181,0.25) and over it the dial's colour (human
##            accent, world gold, hexy emerald) from the arc's start for the
##            reading's fraction 0..1; a reading the phone does not hold:
##            the arc dashed 2.4 2.4 at rgba(142,163,181,0.4)
##   needle   white 1.4 from the hub to 12, pointing at the middle of the live
##            arc (90 + 60 s + 30 degrees), turned over NEEDLE_S along the
##            shorter way, never a jump; hub r 2 in the dial's colour
##   absent   all six arcs dashed, no needle, the hub grey
##   values   a touch on a dial shows its six values on the arcs for 4 s (the
##            model says the dial and its live reading in the chat); a touch
##            on an arc while they show names that reading (the gesture
##            "dial" with ARC_TAP + dial * 6 + arc); no hold (D13)
## The in / out handle (F4): 08's handle (the gear gesture), one plain
## flat-top hexagon, no glyph, 40 x 40, right 8, (ui1) its centre on the
## dials' centre line; a handle, not a block: its rim only (dim accent) while
## 08 is closed, filled with the accent while 08 is open (ui/hex_handle.gd). No number, mark or word on a ring: the words go to the
## chat line.

const Kit = preload("res://ui/kit.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
const COLORS: Array[Color] = [Kit.ACCENT, Kit.GOLD, Kit.EMERALD]
const NEEDLE_S: float = 0.3
const ARC_TAP: int = 100

var on_gesture: Callable = Callable()
var dials: Array[Dictionary] = []
var u: float = 1.0
var big: bool = false
var gear_on: bool = false
var teach: String = ""
## The dial whose six values show now (-1 none) and the values.
var holding: int = -1
var vals: Array = []

var _pressing: int = -2
## The needles as drawn (degrees, null none) and their turn: from, to, elapsed s.
var _needle_from: Array = [null, null, null]
var _needle_to: Array = [null, null, null]
var _needle_t: Array[float] = [NEEDLE_S, NEEDLE_S, NEEDLE_S]


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)


func show_view(p_dials: Array[Dictionary], unit: float, p_big: bool, p_holding: int = -1, p_vals: Array = []) -> void:
	dials = p_dials
	u = unit
	big = p_big
	gear_on = p_big
	holding = p_holding
	vals = p_vals
	for i in range(3):
		var n: Variant = dials[i].get("needle") if i < dials.size() and not bool(dials[i].get("absent", true)) else null
		# 07 Reflect hands its figure distances (bool arcs, the needle a count
		# at 180 + 30 n, as before dl1); the frame hands the live arc.
		var on_reflect: bool = n != null and (dials[i]["segments"] as Array).size() == 6 and dials[i]["segments"][0] is bool
		var to: Variant = null if n == null else (180.0 + 30.0 * int(n) if on_reflect else arc_mid(int(n)))
		if to == null or _needle_to[i] == null:
			_needle_from[i] = to
			_needle_to[i] = to
			_needle_t[i] = NEEDLE_S
		elif not is_equal_approx(float(to), float(_needle_to[i])):
			_needle_from[i] = needle_deg(i)
			_needle_to[i] = to
			_needle_t[i] = 0.0
	queue_redraw()


## The middle of arc s, degrees.
static func arc_mid(s: int) -> float:
	return 90.0 + 60.0 * s + 30.0


## The needle of dial i as drawn now (degrees, null none): eased from its last
## place to the live arc along the shorter way.
func needle_deg(i: int) -> Variant:
	if _needle_to[i] == null:
		return null
	var f: float = clampf(_needle_t[i] / NEEDLE_S, 0.0, 1.0)
	var e: float = f * f * (3.0 - 2.0 * f)
	return rad_to_deg(lerp_angle(deg_to_rad(float(_needle_from[i])), deg_to_rad(float(_needle_to[i])), e))


## The turn goes on by dt seconds.
func advance(dt: float) -> void:
	var moving: bool = false
	for i in range(3):
		if _needle_t[i] < NEEDLE_S:
			_needle_t[i] = minf(NEEDLE_S, _needle_t[i] + dt)
			moving = true
	if moving:
		queue_redraw()


func _process(delta: float) -> void:
	advance(delta)


func ring_px() -> float:
	return (84.0 if big else 46.0) * u


func label_px() -> int:
	return maxi(6, int(round((11.0 if big else 8.0) * u)))


## The ring's centre. (ly1) The three dials spread over the band's width: at
## 1/6, 1/2 and 5/6 of the width left once the gear's column (its 48 dp box
## and the 8 px margin) is kept clear on both sides, so the dials stay
## symmetric and never meet the gear; the dial's size still comes from the height.
func centre(i: int) -> Vector2:
	var ring: float = ring_px()
	var top: float = (40.0 if big else 6.0) * u
	var m: float = gear_zone()
	var inner: float = maxf(0.0, size.x - 2.0 * m)
	return Vector2(m + inner * (2.0 * float(i) + 1.0) / 6.0, top + 4.0 * u + ring / 2.0)


## The gear's column kept clear on each side: its touch box and the margin.
func gear_zone() -> float:
	return 8.0 * u + maxf(HexHandle.HANDLE.x * u, Kit.touch_px())


## svg units -> px for this ring (viewBox 44 wide).
func k() -> float:
	return ring_px() / 44.0


## (ui1) No label is drawn: an empty rect under the ring (kept for callers).
func label_rect(i: int) -> Rect2:
	var c: Vector2 = centre(i)
	return Rect2(Vector2(c.x, c.y + ring_px() / 2.0), Vector2.ZERO)


## (ui1) How many words the band draws: none.
var _labels: int = 0


func labels_drawn() -> int:
	return _labels


## The hexagon handle's centre: right 8, on the dials' centre line.
func gear_centre() -> Vector2:
	return Vector2(size.x - 8.0 * u - 20.0 * u, centre(0).y)


func gear_radius() -> float:
	return 20.0 * u


## The in / out handle: the one hexagon, filled .28 accent, the accent in 08.
func handle() -> RefCounted:
	var h: RefCounted = HexHandle.new()
	h.set("centre", gear_centre())
	h.set("size", HexHandle.HANDLE)
	h.set("u", u)
	h.set("mode", HexHandle.Mode.FILLED if gear_on else HexHandle.Mode.OUTLINED)
	h.set("fill", Kit.ACCENT)
	h.set("rim", Color(Kit.ACCENT, 0.45))
	return h


## Every drawn element's rect (the fit tests).
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var r: float = ring_px() / 2.0
	for i in range(dials.size()):
		out.append(Rect2(centre(i) - Vector2(r, r), Vector2(r, r) * 2.0))
	out.append(handle().call("touch_rect"))
	return out


## Which dial is under p: 0..2, 3 = the handle, -1 = none (.dial-round min 40).
func target_at(p: Vector2) -> int:
	for i in range(3):
		var r: float = maxf(ring_px() / 2.0 + 4.0 * u, 20.0 * u)
		if p.distance_to(centre(i)) <= r:
			return i
	if (handle().call("touch_rect") as Rect2).has_point(p):
		return 3
	return -1


## The arc of the open dial under p (its values showing): 0..5, -1 none. Its
## hit area is the arc's whole sector of the dial disc, (ui1) its middle excluded (a tap there closes the dial), out to
## arc_reach() (never under 48 dp, past the 17-unit stroke).
func arc_at(p: Vector2) -> int:
	if holding < 0 or holding > 2:
		return -1
	var v: Vector2 = p - centre(holding)
	if v.length() > arc_reach() or v.length() < ring_px() * 0.28:
		return -1  # (ui1) the dial's middle is the dial itself: a tap there closes it
	return int(floor(fposmod(rad_to_deg(v.angle()) - 90.0, 360.0) / 60.0)) % 6


## The open dial's touch radius: the ring plus a 12 dp margin, at least 48 dp.
func arc_reach() -> float:
	return maxf(ring_px() / 2.0 + 12.0 * u, 48.0 * u)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			press(mb.position, 0)
		else:
			release(0, mb.position)
		accept_event()


func press(p: Vector2, _now_ms: int = 0) -> void:
	_pressing = _key_at(p)


## The handle under p: a dial 0..2, the gear 3, an open dial's arc ARC_TAP + ..., -1 none.
func _key_at(p: Vector2) -> int:
	var t: int = target_at(p)
	if t != 3 and arc_at(p) >= 0:
		t = ARC_TAP + holding * 6 + arc_at(p)
	return t


## A tap: a dial says its value and shows its six values; the handle opens / closes 08.
## (ly1) Released at `at` off the handle it was pressed on: nothing.
func release(_now_ms: int = 0, at: Vector2 = Vector2.INF) -> void:
	var t: int = _pressing
	_pressing = -2
	if t < 0:
		return
	if at.is_finite() and _key_at(at) != t:
		return
	_emit("gear" if t == 3 else "dial", t)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _pt(c: Vector2, deg: float, r: float) -> Vector2:
	return c + Vector2.from_angle(deg_to_rad(deg)) * r * k()


func _draw() -> void:
	_labels = 0
	for op: Dictionary in teaching_plan():
		if op.op == "glow":
			Kit.glow_circle(self, op.c, op.r, op.color, 3.0 * u)
		else:
			draw_arc(op.c, op.r, 0.0, TAU, 48, op.color, 1.0 * u, true)
	for i in range(dials.size()):
		var d: Dictionary = dials[i]
		var c: Vector2 = centre(i)
		var absent: bool = bool(d["absent"])
		var col: Color = COLORS[i]
		var segs: Array = d["segments"]
		for s in range(6):
			var a0: float = deg_to_rad(90.0 + 60.0 * s + 4.0)
			var a1: float = deg_to_rad(90.0 + 60.0 * s + 56.0)
			var v: Variant = null if absent else segs[s]
			if v == null:
				Kit.dash_arc(self, c, 17.0 * k(), a0, a1, Color(Kit.GREY, 0.4), 3.4 * k(), 2.4 * k(), 2.4 * k())
			else:
				draw_arc(c, 17.0 * k(), a0, a1, 12, Color(Kit.GREY, 0.25), 3.4 * k(), true)
				if float(v) > 0.0:
					draw_arc(c, 17.0 * k(), a0, a0 + (a1 - a0) * clampf(float(v), 0.0, 1.0), 12, col, 3.4 * k(), true)
		if absent:
			draw_circle(c, 2.0 * k(), Color(Kit.GREY, 0.4))
		else:
			if holding == i and vals.size() == 6:
				var fsv: int = maxi(4, int(round(3.6 * k())))
				for s in range(6):
					Kit.text_centre(self, _pt(c, arc_mid(s), 12.5), String(vals[s]), fsv, Color.WHITE, Kit.bold())
			var nd: Variant = needle_deg(i)
			if nd != null:
				draw_line(c, _pt(c, float(nd), 12.0), Color.WHITE, 1.4 * k(), true)
			draw_circle(c, 2.0 * k(), col)
	handle().call("draw", self)


func teaching_plan() -> Array[Dictionary]:
	if teach != "dial":
		return []
	return [{"op": "glow", "c": centre(0), "r": 19.0 * k(), "color": Color(Kit.HEX_GLOW, 0.55)},
		{"op": "rim", "c": centre(0), "r": 19.0 * k(), "color": Kit.HEX_LIT}]
