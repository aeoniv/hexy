extends Control
## THE SCENE BAND (s6 screen): the cube and, inside its front face, the face
## of the active state (interface.screen.cube). Drawn, not built of widgets:
##   outer square  = 0.94 x min(width, height - 24 u), centred in the scene
##                   above the hint row -- the back corners sit on it; the
##                   front face is 0.875 of it (wireframes: 196 / 224).
##                   Everything on the cube and in the face scales with the
##                   edge: k = edge / 376 (the edge at the 400 px design)
##   front face    flat fill; 1.0 on a face state, 0.3 in 01 / 08 (no active
##                 face: the outlined last face)
##   12 edges      the 4 of the active face 2 px bright, the other 8 1 px faint
##   8 corners     icons ON the corners, 1.0 on the active face, else 0.3
##                 (the icon glyph drawn untinted: a colour emoji multiplied
##                 by the text colour read dim even at 1.0);
##                 the blue ring on the person's corner (Hexy's green ring is
##                 absent: the model says why)
##   face content  inset 14 % of the front face, clipped (ui/face.gd)
##   hint row      "↕ time · ×2 reach · ⇔ giving", just under the cube (24 px kept)
## Every gesture on the scene lands here and is handed to the screen:
##   tap / double tap / long press 600 ms / swipe >= 40 px / corner hold.
## A single tap acts only after the 300 ms double-tap window has passed.

const Kit = preload("res://ui/kit.gd")
const FACE_SCRIPTS: Array[Script] = [
	preload("res://ui/faces/face_hexy.gd"), preload("res://ui/faces/face_live.gd"),
	preload("res://ui/faces/face_learn.gd"), preload("res://ui/faces/face_teach.gd"),
	preload("res://ui/faces/face_connect.gd"), preload("res://ui/faces/face_share.gd"),
	preload("res://ui/faces/face_reflect.gd"), preload("res://ui/faces/face_out.gd"),
]
const HINT: String = "↕ time · ×2 reach · ⇔ giving"
const LONG_MS: int = 600
## The cube edge at the 400 px design (400 x 890: 0.94 x 400).
const DESIGN_EDGE: float = 376.0
const DOUBLE_MS: int = 300

## Handed in by ui/screen.gd: called with (kind: String, arg: Variant).
var on_gesture: Callable = Callable()
var u: float = 1.0
## The cube's own unit: edge / 376. The face and every cube mark scale by it.
var k: float = 1.0
var view: Dictionary = {}
var face: Control = null
var face_state: int = 0

var outer: Rect2 = Rect2()
var front: Rect2 = Rect2()
var content: Rect2 = Rect2()
var slots: Array[Vector2] = []
var turn: float = 0.0
var turn_axis: int = -1

var _pressing: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _press_ms: int = 0
var _press_corner: String = ""
var _long_fired: bool = false
var _last_tap_ms: int = -10000
var _last_tap_pos: Vector2 = Vector2.ZERO
## A single tap waits out the double-tap window (300 ms) before it acts, so a
## double tap fires only the reach flip.
var _tap_pending: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)


## Lay out the cube for the model's cube view and show face `state`.
func show_view(cube: Dictionary, state: int, face_view: Dictionary, unit: float, turn_progress: float, axis: int) -> void:
	view = cube
	u = unit
	turn = turn_progress
	turn_axis = axis
	_geometry()
	if face_state != state or face == null:
		if face != null:
			face.queue_free()
			remove_child(face)
		face = FACE_SCRIPTS[state - 1].new() as Control
		face.name = "Face%02d" % state
		add_child(face)
		face_state = state
	face.position = content.position
	face.size = content.size
	face.pivot_offset = content.size / 2.0
	face.scale = squash_scale()
	face.call("show_view", face_view, k)
	queue_redraw()


## Only the turn moves: squash the drawn cube and the face, no relayout.
func set_turn(turn_progress: float, axis: int) -> void:
	turn = turn_progress
	turn_axis = axis
	if face != null:
		face.scale = squash_scale()
	queue_redraw()


## The turn's squash, 1 at rest. |cos(pi t)|^(1/3): the face still passes
## edge-on at mid-turn (it is a turn), but stays above half width for all
## but ~50 ms of the 0.65 s, so it is never left unreadably flat.
static func squash_at(t: float) -> float:
	return pow(absf(cos(PI * t)), 1.0 / 3.0) if t > 0.0 and t < 1.0 else 1.0


func squash_scale() -> Vector2:
	var q: float = squash_at(turn)
	return Vector2(q, 1.0) if turn_axis != 0 else Vector2(1.0, q)


func _geometry() -> void:
	var hint_h: float = 24.0 * u
	var avail: Vector2 = Vector2(size.x, maxf(0.0, size.y - hint_h))
	var edge: float = 0.94 * minf(avail.x, avail.y)
	k = maxf(0.05, edge / DESIGN_EDGE)
	outer = Rect2((avail - Vector2(edge, edge)) / 2.0, Vector2(edge, edge))
	var f: float = edge * 0.875
	front = Rect2(outer.position + Vector2(edge - f, edge - f) / 2.0, Vector2(f, f))
	content = Rect2(front.position + front.size * 0.14, front.size * 0.72)
	slots = [front.position, Vector2(front.end.x, front.position.y), Vector2(front.position.x, front.end.y), front.end,
		outer.position, Vector2(outer.end.x, outer.position.y), Vector2(outer.position.x, outer.end.y), outer.end]


## A corner's opacity (screen.cube.corners): 1.0 on the active face, else 0.3.
static func corner_alpha(corner: Dictionary) -> float:
	return 1.0 if bool(corner["active"]) else Kit.FAINT


## The icon size: 17 px in the 28 px front disc, 12 px in the back's 18 px.
func corner_font(slot: int) -> int:
	return int(round((17.0 if slot < 4 else 12.0) * k))


func corner_radius(slot: int) -> float:
	return (14.0 if slot < 4 else 9.0) * k


func hint_rect() -> Rect2:
	var w: float = Kit.width_of(HINT, _hint_size())
	return Rect2(Vector2((size.x - w) / 2.0, outer.end.y + 6.0 * u), Vector2(w, Kit.font().get_height(_hint_size())))


func _hint_size() -> int:
	return int(round(12.0 * u))


## The corner bits whose icon is under p ("" = none); hit radius >= 20 px.
func corner_at(p: Vector2) -> String:
	if view.is_empty():
		return ""
	var best: String = ""
	var best_d: float = maxf(20.0 * u, 20.0 * k)
	for c in view["corners"]:
		var d: float = p.distance_to(slots[int(c["slot"])])
		if d <= maxf(best_d, corner_radius(int(c["slot"]))) and (best == "" or d < best_d):
			best = String(c["bits"])
			best_d = d
	return best


## The edge n under p (0 = none): within 12 px of the segment, away from its ends.
func edge_at(p: Vector2) -> int:
	if view.is_empty():
		return 0
	for e in view["edges"]:
		var a: Vector2 = slots[int(e["slot_a"])]
		var b: Vector2 = slots[int(e["slot_b"])]
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(p, a, b)
		if q.distance_to(p) <= 12.0 * u and q.distance_to(a) > 20.0 * u and q.distance_to(b) > 20.0 * u:
			return int(e["n"])
	return 0


## The active-face edge leaving corner `bits` in the direction of `d` (0 = none).
func edge_along(bits: String, d: Vector2) -> int:
	if view.is_empty() or String(view["face"]) == "":
		return 0
	for e in view["edges"]:
		if not bool(e["active"]):
			continue
		var from: String = String(e["a"]) if String(e["a"]) == bits else (String(e["b"]) if String(e["b"]) == bits else "")
		if from == "":
			continue
		var to_slot: int = int(e["slot_b"]) if from == String(e["a"]) else int(e["slot_a"])
		var from_slot: int = int(e["slot_a"]) if from == String(e["a"]) else int(e["slot_b"])
		var dir: Vector2 = (slots[to_slot] - slots[from_slot]).normalized()
		if d.normalized().dot(dir) > 0.8:
			return int(e["n"])
	return 0


# --- input ----------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			press(mb.position, Time.get_ticks_msec())
		else:
			release(mb.position, Time.get_ticks_msec())
		accept_event()


func press(p: Vector2, now_ms: int) -> void:
	_pressing = true
	_press_pos = p
	_press_ms = now_ms
	_press_corner = corner_at(p)
	_long_fired = false
	set_process(true)


func _process(_dt: float) -> void:
	var now: int = Time.get_ticks_msec()
	if _pressing and not _long_fired:
		poll_long(now)
	poll_tap(now)
	if not _pressing and not _tap_pending:
		set_process(false)


## The pending single tap acts once the double-tap window has closed.
func poll_tap(now_ms: int) -> void:
	if _tap_pending and now_ms - _last_tap_ms > DOUBLE_MS:
		_tap_pending = false
		tap(_last_tap_pos)


## Fires the long press / corner hold once the press has lasted 600 ms.
func poll_long(now_ms: int) -> void:
	if _pressing and not _long_fired and now_ms - _press_ms >= LONG_MS:
		_long_fired = true
		_emit("hold_corner" if _press_corner != "" else "long_press", _press_corner)


func release(p: Vector2, now_ms: int) -> void:
	if not _pressing:
		return
	poll_long(now_ms)
	_pressing = false
	if _long_fired and _press_corner != "":
		_emit("release_corner", _press_corner)
	var d: Vector2 = p - _press_pos
	if d.length() >= 40.0 * u:
		var along: int = edge_along(_press_corner, d) if _press_corner != "" else 0
		if along > 0:
			_emit("swipe_edge", along)
		else:
			_emit("swipe", d)
		return
	if _long_fired:
		return
	if _tap_pending and now_ms - _last_tap_ms <= DOUBLE_MS and p.distance_to(_last_tap_pos) < 40.0 * u:
		_tap_pending = false
		_last_tap_ms = -10000
		_emit("double_tap", null)
		return
	poll_tap(now_ms)
	_last_tap_ms = now_ms
	_last_tap_pos = p
	_tap_pending = true
	set_process(true)


## One tap: corner, then edge, then a face element, then the centre, then the
## empty face (raises the state's card). Outside the cube: nothing.
func tap(p: Vector2) -> void:
	var c: String = corner_at(p)
	if c != "":
		_emit("corner", c)
		return
	var e: int = edge_at(p)
	if e > 0:
		_emit("edge", e)
		return
	if face != null and content.has_point(p):
		var action: Dictionary = face.call("hit_at", p - content.position)
		if not action.is_empty():
			_emit("face", action)
			return
	if p.distance_to(front.get_center()) <= 20.0 * u:
		_emit("centre", null)
		return
	if front.has_point(p):
		_emit("empty_face", null)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


# --- drawing --------------------------------------------------------------------

func _draw() -> void:
	if view.is_empty():
		return
	var on_face: bool = String(view["face"]) != ""
	var c: Vector2 = front.get_center()
	var sc: Vector2 = squash_scale()
	draw_set_transform(c - c * sc, 0.0, sc)
	var fill: Color = Kit.FACE
	fill.a = 1.0 if on_face else Kit.FAINT
	draw_rect(front, fill, true)
	for e in view["edges"]:
		var a: Vector2 = slots[int(e["slot_a"])]
		var b: Vector2 = slots[int(e["slot_b"])]
		if bool(e["bright"]):
			draw_line(a, b, Kit.BRIGHT, 2.0 * k)
		elif bool(e["active"]):
			draw_line(a, b, Kit.FACE_EDGE, 2.0 * k)
		else:
			draw_line(a, b, Kit.EDGE, 1.0 * k)
	for q in view["corners"]:
		var slot: int = int(q["slot"])
		var p: Vector2 = slots[slot]
		var r: float = corner_radius(slot)
		var alpha: float = corner_alpha(q)
		draw_circle(p, r, Color(Kit.PANEL, alpha))
		draw_arc(p, r, 0.0, TAU, 32, Color(Kit.FACE_EDGE if slot < 4 else Kit.EDGE, alpha), 1.0 * k)
		var fsz: int = corner_font(slot)
		var icon: String = String(q["icon"])
		var w: float = Kit.width_of(icon, fsz)
		# Untinted: the glyph's own colours at exactly 1.0 / 0.3.
		draw_string(Kit.font(), p + Vector2(-w / 2.0, Kit.font().get_ascent(fsz) / 2.0 - 1.0 * k),
			icon, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(1.0, 1.0, 1.0, alpha))
		if bool(q["user"]):
			draw_arc(p, r + 3.0 * k, 0.0, TAU, 32, Kit.ACCENT, 2.0 * k)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var hr: Rect2 = hint_rect()
	draw_string(Kit.font(), Vector2(hr.position.x, hr.position.y + Kit.font().get_ascent(_hint_size())),
		HINT, HORIZONTAL_ALIGNMENT_LEFT, -1, _hint_size(), Kit.DIM)
