extends Control
const Style = preload("res://ui/style.gd")
## (sh1, owner D125 "original circular dials") Each dial is the retired 64-tick
## dial (D:/GitHub/hexy scripts/glass/hud3.gd, body_dial_2d.gd, read only): its
## rim, 64 ticks on its edge (every 8th long and gold), the 8 stations as ticks,
## and its figure at the hub as the vector equilibrium glyph (six lines outside Reflect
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
const DialMarks = preload("res://ui/dial_marks.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
const SenseGlyph = preload("res://ui/sense_glyph.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
## (b179, owner "replace the hexagon menu icon for a cube that mirrors the main cube": "simple
## cube with the screen icon and title beside") THE MENU CUBE: the in / out handle drawn as a
## small wireframe cube turned exactly as the main cube (ui/cube3d.gd shown()), the side that
## carries the current face lit; left of it the face's mark and its name. Same tap: "gear".
const FACE_MARK: Dictionary = {2: "body", 3: "sight", 4: "words", 5: "peer", 6: "near", 7: "clock"}
## The view the mini cube is seen from (a fixed tilt so its depth reads), applied over the turn.
const MENU_VIEW: Basis = Basis(Vector3(1, 0, 0), 0.42) * Basis(Vector3(0, 1, 0), -0.62)
## The cube's sides by outward normal (the skin keys of ui/cube3d.gd).
const SIDES: Dictionary = {5: Vector3(0, 0, 1), 3: Vector3(1, 0, 0), 4: Vector3(0, 0, -1),
	6: Vector3(-1, 0, 0), 2: Vector3(0, 1, 0), 7: Vector3(0, -1, 0)}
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

## (b179) The main cube's rotation now, its skin (side -> face) and the face in front.
var menu_basis: Basis = Basis.IDENTITY
var menu_skin: Dictionary = {5: 5, 3: 3, 4: 4, 6: 6, 2: 2, 7: 7}
var menu_face: int = 5
## (b205 A2) another face has something waiting: a gold dot on the menu cube.
var menu_waiting: bool = false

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
	out.append(menu_rect())
	return out


## The dial's touch radius: the ring plus 4 dp, at least half the 48 dp target.
## (cl1) The dials drawn and touched now: SHOWN on Live, none elsewhere.
func shown() -> Array:
	return Array(SHOWN) if dials_on else []


func touch_r() -> float:
	return maxf(radius() + 4.0 * u, Kit.touch_px() / 2.0)


## Which dial is under p: 0 or 2 (the model's index), 3 = the handle, -1 = none.
func target_at(p: Vector2) -> int:
	if menu_rect().has_point(p):
		return 3
	for i in shown():
		if p.distance_to(centre(i)) <= touch_r():
			return i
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
	_draw_menu()


## (b179) The menu's title: the current face's name ("" off the six faces).
func menu_title() -> String:
	return String(Spine.STATE_FACE_NAMES[menu_face - 2]) if menu_face >= 2 and menu_face <= 7 else ""


func _title_px() -> int:
	return Style.type_px(Style.SMALL, u)


## The mark and the title's width, left of the cube.
func _label_w() -> float:
	var t: String = menu_title()
	if t == "":
		return 0.0
	return Kit.sans().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, _title_px()).x + 22.0 * u


## The menu's touch box: the cube's handle box widened left over the mark and title, >= 44 px tall.
func menu_rect() -> Rect2:
	var hr: Rect2 = handle().call("touch_rect")
	var lw: float = _label_w()
	return Rect2(hr.position - Vector2(lw, 0.0), hr.size + Vector2(lw, 0.0))


static func _corner(i: int) -> Vector3:
	return Vector3(-1.0 if i & 1 == 0 else 1.0, -1.0 if i & 2 == 0 else 1.0, -1.0 if i & 4 == 0 else 1.0)


## The mini cube as lines: {edges: [[a, b, color]], front (the lit side's outline), side, facing}.
func menu_cube_plan() -> Dictionary:
	var c: Vector2 = gear_centre()
	var h: float = 9.0 * u
	var b: Basis = MENU_VIEW * menu_basis
	var pts: Array[Vector2] = []
	var zs: Array[float] = []
	for i in range(8):
		var w: Vector3 = b * _corner(i)
		pts.append(c + Vector2(w.x, -w.y) * h)
		zs.append(w.z)
	var edges: Array = []
	for i in range(8):
		for k: int in [1, 2, 4]:
			var j: int = i | k
			if j == i:
				continue
			var back: bool = zs[i] + zs[j] < -0.4
			edges.append([pts[i], pts[j], Color(Style.DIM, 0.8) if back else Style.LINE])
	# the side carrying the face (a face dressed on two sides: the one turned most to the viewer)
	var side: int = 5
	var best: float = -INF
	for sd: int in menu_skin:
		if int(menu_skin[sd]) == menu_face and (b * (SIDES[sd] as Vector3)).z > best:
			best = (b * (SIDES[sd] as Vector3)).z
			side = sd
	var n: Vector3 = SIDES[side]
	var quad: Array[int] = []
	for i in range(8):
		if is_equal_approx(_corner(i).dot(n), 1.0):
			quad.append(i)
	var front := PackedVector2Array()
	for i: int in [quad[0], quad[1], quad[3], quad[2]]:
		front.append(pts[i])
	return {"edges": edges, "front": front, "side": side, "facing": (b * n).z > 0.0}


func _draw_menu() -> void:
	var plan: Dictionary = menu_cube_plan()
	var front: PackedVector2Array = plan.front
	if bool(plan.facing):
		draw_colored_polygon(front, Color(Style.LINE, 0.34 if gear_on else 0.18))
	for e: Array in plan.edges:
		draw_line(e[0], e[1], e[2], Style.LINE_W * u, true)
	if bool(plan.facing):
		var loop: PackedVector2Array = front.duplicate()
		loop.append(front[0])
		draw_polyline(loop, Style.BRIGHT, Style.LINE_W * u, true)
	var wd: Dictionary = waiting_dot()
	if not wd.is_empty():
		draw_circle(wd.c, float(wd.r), Style.AMBER)
	var t: String = menu_title()
	if t == "":
		return
	var fs: int = _title_px()
	var tw: float = Kit.sans().get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var right: float = gear_centre().x - gear_radius() - 2.0 * u
	var y: float = gear_centre().y
	Kit.text_centre(self, Vector2(right - tw / 2.0, y), t, fs, Style.BRIGHT, Kit.sans())
	SenseGlyph.draw(self, String(FACE_MARK.get(menu_face, "")), Vector2(right - tw - 10.0 * u, y), 5.5 * u, Style.LINE, Style.LINE_W * u)


# The glyph pen (the calls ui/sense_glyph.gd makes).
func line(a: Vector2, b: Vector2, color: Color, width: float = Style.LINE_W) -> void:
	draw_line(a, b, color, width, true)


func polyline(pts: PackedVector2Array, color: Color, width: float = Style.LINE_W) -> void:
	draw_polyline(pts, color, width, true)


func circle(c: Vector2, r: float, color: Color, filled: bool = false, width: float = 1.0) -> void:
	if filled:
		draw_circle(c, r, color)
	else:
		draw_arc(c, r, 0.0, TAU, 24, color, width, true)


func arc(c: Vector2, r: float, a0: float, a1: float, color: Color, width: float) -> void:
	draw_arc(c, r, a0, a1, 16, color, width, true)


func poly(pts: PackedVector2Array, fill: Color, stroke: Color = Style.NONE, width: float = Style.LINE_W) -> void:
	if fill.a > 0.0:
		draw_colored_polygon(pts, fill)
	if stroke.a > 0.0:
		var loop: PackedVector2Array = pts.duplicate()
		loop.append(pts[0])
		draw_polyline(loop, stroke, width, true)


## (b179) The main cube's pose and face, mirrored; redraws only on a change.
func show_menu(p_basis: Basis, p_skin: Dictionary, p_face: int) -> void:
	if p_basis.is_equal_approx(menu_basis) and p_skin == menu_skin and p_face == menu_face:
		return
	menu_basis = p_basis
	menu_skin = p_skin.duplicate()
	menu_face = p_face
	queue_redraw()


## (hm1) Dial i's marks as arcs {kind, c, r, a0, a1, n, color, w}: kind
## "rim", "line" (with "line" 0..5, "yang", "moving") or "reading" (with
## "s"). Godot's angles: 0 at 3 o'clock, clockwise.
func dial_plan(i: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if i >= dials.size():
		return out
	out.assign(DialMarks.plan(dials[i], centre(i), k(), u, COLORS[i], Kit.GOLD))
	return out


func teaching_plan() -> Array[Dictionary]:
	if teach != "dial":
		return []
	return [{"op": "glow", "c": centre(0), "r": radius() + 2.0 * u, "color": Color(Kit.HEX_GLOW, 0.55)},
		{"op": "rim", "c": centre(0), "r": radius() + 2.0 * u, "color": Kit.HEX_LIT}]


func set_waiting(on: bool) -> void:
	if on != menu_waiting:
		menu_waiting = on
		queue_redraw()


## (b205a2) The gold dot on the menu cube's top-right corner while another face waits: {c, r}
## ({} none); r 5 dp, a dot a finger-width from the cube that reads on a phone.
func waiting_dot() -> Dictionary:
	if not menu_waiting:
		return {}
	return {"c": gear_centre() + Vector2(gear_radius(), -gear_radius()) * 0.75, "r": 5.0 * u}
