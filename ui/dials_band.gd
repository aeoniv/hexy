extends Control
const Style = preload("res://ui/style.gd")
## (sh1, owner D125 "original circular dials") Each dial is the retired 64-tick
## dial (D:/GitHub/hexy scripts/glass/hud3.gd, body_dial_2d.gd, read only): its
## rim, 64 ticks on its edge (every 8th long and gold), the 8 stations as ticks,
## and its figure at the hub as the icosahedron glyph (six lines outside Reflect
## are the brain in miniature; the moving line the yellow strut). The port's
## hm1 six-ring band is replaced by this. The readings band stays.
## THE DIALS (s6 screen; face-f; dl1 the readings; hm1 two dials as rings):
## (hm1, D120, D121, D124) two dials, You (the model's dial 0, Human) and
## Hexy (dial 2), at 1/4 and 3/4 of the band's width clear of the gear; the
## World dial left the band (its day figure is read on 07 Reflect, its
## radar is 05 Connect's). Each dial is 56 dp (64 dp in 08) and draws ONLY:
##   rings    the six lines of its figure as six concentric rings (dp1 s4):
##            line 1 innermost, radii 9 13 17 21 25 29 of 32, 2.5 wide; yang
##            a full ring, yin the ring broken by two 30 degree gaps at 3
##            and 9 o'clock; the moving line orange and 1 dp wider
##   readings the six readings of dl1 as one faint 3 dp band on 29..32, 60
##            degrees each from 12 o'clock clockwise, its strength the
##            reading; a reading the phone does not hold is not drawn
##   rim      a 0.5 dp circle at 32: the handle itself, nothing else
## A tap on a dial: "dial" i to the model (one sentence in the chat: its
## figure's name and its lowest reading). A drag: nothing.
## The in / out handle (F4): 08's handle (the gear gesture), one plain
## flat-top hexagon, no glyph, 40 x 40, right 8, its centre on the dials'
## centre line; its rim only while 08 is closed, filled while it is open.

const Kit = preload("res://ui/kit.gd")
const Ico = preload("res://ui/ico_glyph.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
const COLORS: Array[Color] = [Kit.ACCENT, Kit.GOLD, Kit.EMERALD]
const ARC_TAP: int = 100
## (hm1) The dials drawn, by the model's index: You and Hexy.
const SHOWN: Array[int] = [0, 2]
## (dp1 s4) The rings' radii and width in a 32-unit dial radius.
const RING_R: Array[float] = [9.0, 13.0, 17.0, 21.0, 25.0, 29.0]
const RING_W: float = 2.5
const UNIT_R: float = 32.0
const YIN_GAP_DEG: float = 30.0
const BAR_SOLID: Color = Style.BRIGHT
const BAR_BROKEN: Color = Style.LINE
const BAR_CHANGING: Color = Style.AMBER

var on_gesture: Callable = Callable()
var dials: Array[Dictionary] = []
var u: float = 1.0
var big: bool = false
var gear_on: bool = false
## (cl1) The dials show on Live only; elsewhere the band holds only the gear.
var dials_on: bool = true
var teach: String = ""
## The dial the model says is open (-1 none) and its values (kept for the
## model's API; nothing of them is drawn).
var holding: int = -1
var vals: Array = []

var _pressing: int = -2
## Draws done (the cost report: on a change only).
var redraws: int = 0
## Draws a new view asked for (the cost test: none for an unchanged view).
var draw_asks: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func show_view(p_dials: Array[Dictionary], unit: float, p_big: bool, p_holding: int = -1, p_vals: Array = []) -> void:
	var same: bool = p_dials == dials and is_equal_approx(unit, u) and p_big == big and p_holding == holding and p_vals == vals
	dials = p_dials
	u = unit
	big = p_big
	gear_on = p_big
	holding = p_holding
	vals = p_vals
	if not same:
		draw_asks += 1
		queue_redraw()


## The dial's diameter: 56 dp, 64 in 08.
func ring_px() -> float:
	return (64.0 if big else 56.0) * u


## The ring's centre: the two dials at 1/4 and 3/4 of the width left once the
## gear's column is kept clear on both sides. `i` is the model's dial index.
func centre(i: int) -> Vector2:
	var ring: float = ring_px()
	var top: float = (40.0 if big else 6.0) * u
	var m: float = gear_zone()
	var inner: float = maxf(0.0, size.x - 2.0 * m)
	var slot: int = maxi(0, SHOWN.find(i))
	return Vector2(m + inner * (2.0 * float(slot) + 1.0) / 4.0, top + 4.0 * u + ring / 2.0)


## The gear's column kept clear on each side: its touch box and the margin.
func gear_zone() -> float:
	return 8.0 * u + maxf(HexHandle.HANDLE.x * u, Kit.touch_px())


func radius() -> float:
	return ring_px() / 2.0


## The dial's units (of 32) -> px.
func k() -> float:
	return radius() / UNIT_R


## (hm1) No line is written under a dial.
func labels_drawn() -> int:
	return 0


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


## Every drawn dial's rect and the handle (the fit tests).
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var r: float = radius()
	for i in shown():
		if i < dials.size():
			out.append(Rect2(centre(i) - Vector2(r, r), Vector2(r, r) * 2.0))
	out.append(handle().call("touch_rect"))
	return out


## The dial's touch radius: the ring plus 4 dp, at least half the 48 dp target.
## (cl1) The dials drawn and touched now: SHOWN on Live, none elsewhere.
func shown() -> Array:
	return Array(SHOWN) if dials_on else []


func touch_r() -> float:
	return maxf(radius() + 4.0 * u, Kit.touch_px() / 2.0)


## Which dial is under p: 0 or 2 (the model's index), 3 = the handle, -1 = none.
func target_at(p: Vector2) -> int:
	for i in shown():
		if p.distance_to(centre(i)) <= touch_r():
			return i
	if (handle().call("touch_rect") as Rect2).has_point(p):
		return 3
	return -1


## (hm1) The dials have no stations: no reading is touched apart.
func arc_at(_p: Vector2) -> int:
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			press(mb.position, 0)
		else:
			release(0, mb.position)
		accept_event()
	elif event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		accept_event()  # (hm1) a drag on a dial does nothing


func press(p: Vector2, _now_ms: int = 0) -> void:
	_pressing = target_at(p)


## (hm1) Kept for the callers: a drag does nothing (no scrub until a consumer exists).
func drag(_p: Vector2) -> void:
	pass


## A tap: a dial says its sentence; the handle opens / closes 08. Released
## off the handle it was pressed on: nothing.
func release(_now_ms: int = 0, at: Vector2 = Vector2.INF) -> void:
	var t: int = _pressing
	_pressing = -2
	if t < 0:
		return
	if at.is_finite() and target_at(at) != t:
		return
	_emit("gear" if t == 3 else "dial", t)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _draw() -> void:
	redraws += 1
	for op: Dictionary in teaching_plan():
		if op.op == "glow":
			Kit.glow_circle(self, op.c, op.r, op.color, 3.0 * u)
		else:
			draw_arc(op.c, op.r, 0.0, TAU, 48, op.color, Style.LINE_W * u, true)
	for i in shown():
		for op: Dictionary in dial_plan(i):
			if op.has("a") and op.has("b"):
				draw_line(op.a, op.b, op.color, op.w, true)
			else:
				draw_arc(op.c, op.r, op.a0, op.a1, op.n, op.color, op.w, true)
	handle().call("draw", self)


## (hm1) Dial i's marks as arcs {kind, c, r, a0, a1, n, color, w}: kind
## "rim", "line" (with "line" 0..5, "yang", "moving") or "reading" (with
## "s"). Godot's angles: 0 at 3 o'clock, clockwise.
func dial_plan(i: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if i >= dials.size():
		return out
	var d: Dictionary = dials[i]
	var c: Vector2 = centre(i)
	var kk: float = k()
	out.append({"kind": "rim", "c": c, "r": UNIT_R * kk, "a0": 0.0, "a1": TAU, "n": 48,
		"color": Color(COLORS[i], 0.3), "w": maxf(0.5 * u, 0.5)})
	# (sh1) the retired dial: 64 ticks, every 8th long and gold; 8 station ticks
	for t in range(64):
		var a: float = -PI / 2.0 + TAU * float(t) / 64.0
		var major: bool = t % 8 == 0
		var r1: float = UNIT_R * kk
		var r0: float = (UNIT_R - (5.0 if major else 2.5)) * kk
		out.append({"kind": "tick", "c": c, "a": c + Vector2(cos(a), sin(a)) * r0, "b": c + Vector2(cos(a), sin(a)) * r1,
			"color": Kit.GOLD if major else Color(COLORS[i], 0.45), "w": maxf(0.5, (1.0 if major else 0.4) * u)})
	var fb: Variant = d.get("bits")
	if fb is int or fb is float:
		var mv: int = int(d.get("moving_line", -1))
		var g: Dictionary = Ico.parts(c, 13.0 * kk)
		var lines: Array = Ico.lines_of(int(fb), mv)
		for cd: Array in g["cords"]:
			out.append({"kind": "cord", "c": c, "a": cd[0], "b": cd[1], "color": Ico.CORD, "w": maxf(0.5, 0.4 * u)})
		for li in range(6):
			var e: Array = Ico.strut_ends(g["struts"][li], lines[li])
			out.append({"kind": "line", "line": li, "yang": int(lines[li]) != 0, "moving": li == mv, "c": c, "a": e[0], "b": e[1],
				"color": Ico.strut_color(lines[li]), "w": maxf(1.0, 1.6 * kk)})
	var segs: Array = d.get("segments", [])
	for s in range(mini(6, segs.size())):
		var v: Variant = segs[s]
		if v is bool:
			v = 1.0 if v else null
		if not (v is float or v is int):
			continue
		var a0: float = -PI / 2.0 + deg_to_rad(60.0 * s + 2.0)
		out.append({"kind": "reading", "s": s, "c": c, "r": 30.5 * kk, "a0": a0, "a1": a0 + deg_to_rad(56.0), "n": 12,
			"color": Color(COLORS[i], 0.12 + 0.38 * clampf(float(v), 0.0, 1.0)), "w": 3.0 * kk})
	return out


func teaching_plan() -> Array[Dictionary]:
	if teach != "dial":
		return []
	return [{"op": "glow", "c": centre(0), "r": radius() + 2.0 * u, "color": Color(Kit.HEX_GLOW, 0.55)},
		{"op": "rim", "c": centre(0), "r": radius() + 2.0 * u, "color": Kit.HEX_LIT}]
