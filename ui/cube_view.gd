extends Control
## THE SCENE (s6 screen): the prototype's 3D cube (engine.ts + interface.css)
## drawn by projecting it ourselves in _draw.
##
## WHY THIS WAY. The CSS cube is a handful of flat quads, 12 lines and 8
## billboarded discs under one perspective; the core is 12 discs and 30
## lines. Projecting them in GDScript is ~60 points a frame -- nothing for a
## Galaxy A22 -- and gives the CSS numbers exactly (perspective 1400 px,
## transform order, the 0.4 parallax), where a Node3D camera would need its
## FOV / distance / pixel scale matched to CSS and a second render pass. The
## active face's content (ui/faces/*) is drawn into a SubViewport (updated
## only when it changes) and mapped onto the projected face: 1:1 at rest,
## through an 8 x 8 grid of textured quads while the cube turns.
##
## GEOMETRY (CSS px x u):
##   edge      0.94 x min(scene w, scene h - 24) (engine.ts:85 cubeEdge),
##             centred in the scene (.stage place-items center); capped at
##             scene w - 30 so the corner discs (28 + 2) stay on screen (the
##             prototype's phone frame clips them instead)
##   transform translateZ(-half) rotateX(rx) rotateY(ry) (engine.ts orient),
##             perspective 1400 at the stage centre (interface.css:315)
##   faces     .front translateZ(half), .top rotateX(90) ... (interface.css:40-45),
##             backface hidden; fill #0b1626, the active #16304a; in 01 at 0.3
##   edges     12 lines #5aa9d6, 1 px at 0.3, the active face's 4 at 2 px / 1.0
##   corners   8 node-btns billboarded at the vertices: a 28 px disc #0b1626,
##             1 px #5aa9d6 border, the icon 16 px; 1.0 on the active face,
##             else 0.3 (interface.css:330-333); 0.3 in 01
##   content   the active face's .face-content, inset 14 %
##   core      01 only: the tensegrity icosahedron (engine.ts:37-70: 12
##             vertices of 3 golden rectangles, ICO 110, 6 struts, 24 cords),
##             counter-rotated at 0.4 of the cube's rotation and breathing
##             1.25 +- 0.05 (engine.ts breathe); faded 0.4 s in and out
## Every gesture on the scene lands here (engine.ts pointerdown / up):
##   tap / double tap (300 ms) / hold 600 ms / swipe >= 40 px / wheel.

const Kit = preload("res://ui/kit.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const FACE_SCRIPTS: Dictionary = {
	2: preload("res://ui/faces/face_live.gd"), 3: preload("res://ui/faces/face_learn.gd"),
	4: preload("res://ui/faces/face_teach.gd"), 5: preload("res://ui/faces/face_connect.gd"),
	6: preload("res://ui/faces/face_share.gd"), 7: preload("res://ui/faces/face_reflect.gd"),
}
const CoreFace = preload("res://ui/faces/face_hexy.gd")

## interface.css:315 .stage perspective.
const PERSPECTIVE: float = 1400.0
## engine.ts:39-70.
const PHI: float = 1.618033988749895
const ICO: float = 110.0
const STRUT_PAIRS: Array = [[0, 1], [2, 3], [4, 5], [6, 7], [8, 9], [10, 11]]
const CORDS: Array = [[0, 5], [0, 7], [0, 10], [0, 11], [1, 5], [1, 7], [1, 8], [1, 9], [2, 4], [2, 6], [2, 10], [2, 11],
	[3, 4], [3, 6], [3, 8], [3, 9], [4, 9], [4, 11], [5, 9], [5, 11], [6, 8], [6, 10], [7, 8], [7, 10]]
const MOVE_PX: float = 40.0
const HOLD_MS: int = 600
const DOUBLE_MS: int = 300
const GRID: int = 8

## Handed in by ui/screen.gd: called with (kind: String, arg: Variant).
var on_gesture: Callable = Callable()
var model: Object = null
var u: float = 1.0
var edge: float = 0.0
var half: float = 0.0
var centre: Vector2 = Vector2.ZERO
## The active face's content box on screen at rest (inset 14 %).
var content: Rect2 = Rect2()
var now_ms: int = 0

var vp: SubViewport = null
var face: Control = null
var face_state: int = 0
var core_face: Control = null
var core_view: Dictionary = {}
## Layers over the cube's own drawing: the face content (premultiplied: the
## SubViewport's texture is), then the visible edges and corners.
var content_layer: Control = null
var top_layer: Control = null

var _press: Dictionary = {}
var _last_tap_ms: int = -10000


static func ico_verts() -> Array[Vector3]:
	var h: float = 0.5 * ICO
	var g: float = PHI * 0.5 * ICO
	var out: Array[Vector3] = [Vector3(-h, g, 0), Vector3(h, g, 0), Vector3(-h, -g, 0), Vector3(h, -g, 0),
		Vector3(0, -h, g), Vector3(0, h, g), Vector3(0, -h, -g), Vector3(0, h, -g),
		Vector3(g, 0, -h), Vector3(g, 0, h), Vector3(-g, 0, -h), Vector3(-g, 0, h)]
	return out


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	vp = SubViewport.new()
	vp.name = "FaceViewport"
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.gui_disable_input = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	content_layer = Control.new()
	content_layer.name = "Content"
	content_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat: CanvasItemMaterial = CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	content_layer.material = mat
	content_layer.draw.connect(_draw_content)
	add_child(content_layer)
	top_layer = Control.new()
	top_layer.name = "Top"
	top_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_layer.draw.connect(_draw_top)
	add_child(top_layer)
	core_face = CoreFace.new()
	core_face.name = "Core"
	add_child(core_face)
	set_process(false)


# --- the math (CSS 3D transforms) ------------------------------------------------------

## CSS rotateX(deg) of a point (y down, z to the viewer).
static func rot_x(p: Vector3, deg: float) -> Vector3:
	var a: float = deg_to_rad(deg)
	return Vector3(p.x, p.y * cos(a) - p.z * sin(a), p.y * sin(a) + p.z * cos(a))


## CSS rotateY(deg).
static func rot_y(p: Vector3, deg: float) -> Vector3:
	var a: float = deg_to_rad(deg)
	return Vector3(p.x * cos(a) + p.z * sin(a), p.y, -p.x * sin(a) + p.z * cos(a))


## A point of the cube (px, cube-local) under the cube's transform
## "translateZ(-half) rotateX(rx) rotateY(ry)": rotateY first.
static func cube_transform(p: Vector3, rot: Vector2, h: float) -> Vector3:
	var q: Vector3 = rot_x(rot_y(p, rot.y), rot.x)
	return Vector3(q.x, q.y, q.z - h)


## Perspective `persp` at `c`: (screen x, screen y, scale).
static func perspective(q: Vector3, c: Vector2, persp: float) -> Vector3:
	var s: float = persp / maxf(1.0, persp - q.z)
	return Vector3(c.x + q.x * s, c.y + q.y * s, s)


## A unit point (u, v in -1..1) on face `p` in cube-local units: the face's
## CSS transform (rotateX / rotateY then translateZ(half)), which is the
## inverse of ROT[p].
static func face_point(p: int, uv: Vector2) -> Vector3:
	var r: Vector2 = ScreenModel.ROT[p]
	return rot_y(rot_x(Vector3(uv.x, uv.y, 1.0), -r.x), -r.y)


## Screen position (x, y, scale) of a unit cube point at orientation rot.
static func project_unit(p: Vector3, rot: Vector2, h: float, c: Vector2, persp: float) -> Vector3:
	return perspective(cube_transform(p * h, rot, h), c, persp)


## The face's outward normal faces the viewer (backface-visibility hidden).
static func facing(p: int, rot: Vector2, h: float, persp: float) -> bool:
	var n: Vector3 = face_point(p, Vector2.ZERO)
	var centre_q: Vector3 = cube_transform(n * h, rot, h)
	var nq: Vector3 = rot_x(rot_y(n, rot.y), rot.x)
	return nq.dot(Vector3(0, 0, persp) - centre_q) > 0.0


# --- layout ----------------------------------------------------------------------------

## engine.ts:85 cubeEdge = 0.94 x min(scene w, scene h - 24), capped so the
## corner discs stay on screen.
static func cube_edge(w: float, h: float, unit: float) -> float:
	return maxf(0.0, minf(0.94 * minf(w, h - 24.0 * unit), w - 30.0 * unit))


func layout_cube() -> void:
	for l: Control in [content_layer, top_layer]:
		l.position = Vector2.ZERO
		l.size = size
	edge = cube_edge(size.x, size.y, u)
	half = edge / 2.0
	centre = size / 2.0
	var s: float = edge * 0.72
	content = Rect2(centre - Vector2(s, s) / 2.0, Vector2(s, s))


func persp() -> float:
	return PERSPECTIVE * u


## Draw the model as it is now; the face content is rebuilt (on a tick or a
## gesture, never per frame).
func show_model(p_model: Object, unit: float, now: int) -> void:
	model = p_model
	u = unit
	now_ms = now
	layout_cube()
	var st: int = int(model.get("state"))
	if st >= 2 and st <= 7:
		if face_state != st or face == null:
			if face != null:
				vp.remove_child(face)
				face.queue_free()
			face = (FACE_SCRIPTS[st] as Script).new() as Control
			face.name = "Face%02d" % st
			vp.add_child(face)
			face_state = st
		var k: float = canvas_scale()
		vp.size = Vector2i(int(ceil(content.size.x * k)), int(ceil(content.size.y * k)))
		face.position = Vector2.ZERO
		face.scale = Vector2(k, k)
		face.size = content.size
		face.call("show_view", model.call("face_view"), u)
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	core_view = model.call("face_view", 1)
	core_face.position = content.position
	core_face.size = content.size
	core_face.call("show_view", core_view, u)
	core_face.visible = st == 1
	animate(now)


## The canvas' scale to physical pixels (the SubViewport renders at it so
## the face's text is as sharp as the rest).
func canvas_scale() -> float:
	if not is_inside_tree():
		return 1.0
	return maxf(1.0, get_viewport().get_screen_transform().get_scale().x)


## Per frame while something moves: only the redraw.
func animate(now: int) -> void:
	now_ms = now
	if model != null:
		core_face.modulate.a = _core_alpha(now, 350.0)
	queue_redraw()
	content_layer.queue_redraw()
	top_layer.queue_redraw()


## extras / interface.css: .tensegrity-3d opacity 0.4 s ease, .core-wrap 0.35 s.
func _core_alpha(now: int, ms: float) -> float:
	var t: float = clampf(float(now - int(model.get("mode_ms"))) / ms, 0.0, 1.0)
	var e: float = ScreenModel.cubic_bezier(t, 0.25, 0.1, 0.25, 1.0)
	return e if bool(model.get("core_mode")) and not bool(model.get("config_mode")) else 1.0 - e if int(model.get("state")) != 8 else 0.0


# --- what is where (for drawing, hits and the tests) -------------------------------------

## The cube's corners projected now: {bits, xyz, at, scale, z, visible, alpha, on_face, icon, pop}.
func corners_now() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if model == null:
		return out
	var rot: Vector2 = model.call("orientation", now_ms)
	var core: bool = bool(model.get("core_mode"))
	var cv: Dictionary = model.call("cube_view", now_ms)
	var front: Array[bool] = _front(rot)
	for c in cv["corners"]:
		var xyz: Vector3 = c["xyz"]
		var q: Vector3 = cube_transform(xyz * half, rot, half)
		var pr: Vector3 = perspective(q, centre, persp())
		var vis: bool = false
		for p in range(6):
			if front[p] and ScreenModel.on_face(p, xyz):
				vis = true
		out.append({"bits": c["bits"], "xyz": xyz, "at": Vector2(pr.x, pr.y), "scale": pr.z, "z": q.z, "visible": vis,
			"alpha": Kit.FAINT if core or not bool(c["on_face"]) else 1.0, "on_face": c["on_face"], "icon": c["icon"], "pop": c["pop"]})
	return out


## The 12 edges projected now: {i, a, b, from, to, scale, visible, on, alpha, width}.
func edges_now() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if model == null:
		return out
	var rot: Vector2 = model.call("orientation", now_ms)
	var core: bool = bool(model.get("core_mode"))
	var cv: Dictionary = model.call("cube_view", now_ms)
	var front: Array[bool] = _front(rot)
	for e in cv["edges"]:
		var ends: Array = e["ends"]
		var qa: Vector3 = cube_transform((ends[0] as Vector3) * half, rot, half)
		var qb: Vector3 = cube_transform((ends[1] as Vector3) * half, rot, half)
		var pa: Vector3 = perspective(qa, centre, persp())
		var pb: Vector3 = perspective(qb, centre, persp())
		var bright: bool = bool(e["on"]) or bool(e["held"]) or bool(e["flash"])
		out.append({"i": e["i"], "a": e["a"], "b": e["b"], "from": Vector2(pa.x, pa.y), "to": Vector2(pb.x, pb.y),
			"scale": (pa.z + pb.z) / 2.0, "z": (qa.z + qb.z) / 2.0, "visible": front[int(e["a"])] or front[int(e["b"])],
			"on": e["on"], "alpha": Kit.FAINT if core else (1.0 if bright else Kit.FAINT),
			"width": (2.0 if bright else 1.0) * u})
	return out


func _front(rot: Vector2) -> Array[bool]:
	var out: Array[bool] = []
	for p in range(6):
		out.append(facing(p, rot, half, persp()))
	return out


## The face's four corners on screen (TL, TR, BR, BL of the face as seen
## when active).
func face_quad(p: int, rot: Vector2, inset: float = 1.0) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for uv in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var pr: Vector3 = project_unit(face_point(p, uv * inset), rot, half, centre, persp())
		pts.append(Vector2(pr.x, pr.y))
	return pts


## Every drawn element's rect at rest (the fit tests).
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if model == null or bool(model.get("config_mode")):
		return out
	for c in corners_now():
		if bool(c["visible"]) or bool(model.get("core_mode")):
			var r: float = (14.0 + 1.0) * u * float(c["scale"])
			out.append(Rect2(Vector2(c["at"]) - Vector2(r, r), Vector2(r, r) * 2.0))
	for e in edges_now():
		out.append(Rect2(e["from"], Vector2.ZERO).expand(e["to"]).grow(float(e["width"]) / 2.0))
	return out


# --- hits ---------------------------------------------------------------------------------

## The corner under p ("" none): node-btn 40 px, visible ones only; none in 01.
func corner_at(p: Vector2) -> String:
	if model == null or not bool(model.call("is_face")):
		return ""
	var best: String = ""
	var best_d: float = INF
	for c in corners_now():
		if not bool(c["visible"]):
			continue
		var d: float = p.distance_to(c["at"])
		if d <= 20.0 * u * float(c["scale"]) and d < best_d:
			best = String(c["bits"])
			best_d = d
	return best


## The edge under p (-1 none): the 40 px strip along it, away from its
## corners; visible ones only; none in 01.
func edge_at(p: Vector2) -> int:
	if model == null or not bool(model.call("is_face")):
		return -1
	var best: int = -1
	var best_d: float = INF
	for e in edges_now():
		if not bool(e["visible"]):
			continue
		var a: Vector2 = e["from"]
		var b: Vector2 = e["to"]
		var q: Vector2 = Geometry2D.get_closest_point_to_segment(p, a, b)
		var d: float = q.distance_to(p)
		if d <= 20.0 * u * float(e["scale"]) and q.distance_to(a) > 20.0 * u and q.distance_to(b) > 20.0 * u and d < best_d:
			best = int(e["i"])
			best_d = d
	return best


## 01: an anchor / strut of the core under p, outside the content box
## (.core-wrap .face-content covers the middle).
func core_at(p: Vector2) -> Dictionary:
	if model == null or not bool(model.get("core_mode")) or content.has_point(p):
		return {}
	var tv: Array[Vector3] = _tens_points()
	for i in range(tv.size()):
		if p.distance_to(Vector2(tv[i].x, tv[i].y)) <= maxf(8.0 * u * tv[i].z, 20.0 * u):
			return {"do": "anchor"}
	for i in range(STRUT_PAIRS.size()):
		var a: Vector3 = tv[int(STRUT_PAIRS[i][0])]
		var b: Vector3 = tv[int(STRUT_PAIRS[i][1])]
		if Geometry2D.get_closest_point_to_segment(p, Vector2(a.x, a.y), Vector2(b.x, b.y)).distance_to(p) <= 12.0 * u:
			return {"do": "strut", "i": i}
	return {}


## The face action under p (face-local), {} none.
func face_action_at(p: Vector2) -> Dictionary:
	if model == null:
		return {}
	var st: int = int(model.get("state"))
	if st == 1:
		if content.has_point(p):
			return core_face.call("hit_at", p - content.position)
		return {}
	if face != null and st >= 2 and st <= 7 and content.has_point(p):
		return face.call("hit_at", p - content.position)
	return {}


# --- input (engine.ts pointer handlers) ----------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				press(mb.position, Time.get_ticks_msec())
			else:
				release(mb.position, Time.get_ticks_msec())
			accept_event()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_DOWN or mb.button_index == MOUSE_BUTTON_WHEEL_UP):
			_emit("wheel", 1 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			accept_event()
	elif event is InputEventMouseMotion and not _press.is_empty():
		var mm: InputEventMouseMotion = event
		move(mm.position)


func press(p: Vector2, now: int) -> void:
	if model == null or bool(model.get("config_mode")):
		_press = {}
		return
	var node: String = corner_at(p)
	var e: int = -1 if node != "" else edge_at(p)
	var mode: String = ""
	if node == "" and e < 0:
		if bool(model.get("core_mode")):
			mode = "ignore" if not core_at(p).is_empty() or not face_action_at(p).is_empty() else ""
		elif face != null and content.has_point(p):
			mode = String(face.call("swipe_mode", p - content.position))
	_press = {"at": p, "ms": now, "node": node, "edge": e, "mode": mode, "fired": false, "armed": true}
	set_process(true)


## pointermove: more than 10 px cancels the hold.
func move(p: Vector2) -> void:
	if _press.is_empty() or bool(_press["fired"]):
		return
	var d: Vector2 = p - Vector2(_press["at"])
	if maxf(absf(d.x), absf(d.y)) > 10.0 * u:
		_press["armed"] = false


func _process(_dt: float) -> void:
	poll_hold(Time.get_ticks_msec())
	if _press.is_empty():
		set_process(false)


## The 600 ms hold: a corner holds; the face says the state's how (or the
## held element's own line: a 02 tile).
func poll_hold(now: int) -> void:
	if _press.is_empty() or bool(_press["fired"]) or not bool(_press["armed"]) or now - int(_press["ms"]) < HOLD_MS:
		return
	_press["fired"] = true
	if String(_press["node"]) != "":
		_emit("hold_corner", _press["node"])
		return
	if int(_press["edge"]) >= 0:
		return
	var a: Dictionary = face_action_at(_press["at"])
	if a.has("hold"):
		_emit("say_held", a["hold"])
	else:
		_emit("long_press", null)


func release(p: Vector2, now: int) -> void:
	if _press.is_empty():
		return
	poll_hold(now)
	var pr: Dictionary = _press
	_press = {}
	if bool(pr["fired"]):
		if String(pr["node"]) != "":
			_emit("release_corner", pr["node"])
		return
	var d: Vector2 = p - Vector2(pr["at"])
	if maxf(absf(d.x), absf(d.y)) >= MOVE_PX * u:
		var mode: String = String(pr["mode"])
		if mode == "scroll" and absf(d.y) >= absf(d.x):
			_emit("face", {"do": "scroll", "by": 1 if d.y < 0.0 else -1})
			return
		if mode == "ignore":
			return
		var e: int = int(pr["edge"])
		if e >= 0 and _edge_on(e):
			_emit("swipe_edge", [e, d])
			return
		_emit("swipe", d)
		return
	if String(pr["node"]) != "":
		_emit("corner", pr["node"])
		return
	if int(pr["edge"]) >= 0:
		_emit("edge", pr["edge"])
		return
	tap(pr["at"], now)


func _edge_on(i: int) -> bool:
	for e in edges_now():
		if int(e["i"]) == i:
			return bool(e["on"])
	return false


## A tap on the scene: a core anchor / strut (01), a face element, the face
## centre (to 01), else on the content: raise the card; a second tap within
## 300 ms flips reach (not in 01).
func tap(p: Vector2, now: int) -> void:
	var core: Dictionary = core_at(p)
	if not core.is_empty():
		_emit("face", core)
		return
	var a: Dictionary = face_action_at(p)
	if not a.is_empty():
		_emit("face", a)
		return
	var st: int = int(model.get("state"))
	if st >= 2 and st <= 7 and p.distance_to(centre) <= 20.0 * u:
		_emit("centre", null)
		return
	if content.has_point(p):
		if now - _last_tap_ms < DOUBLE_MS and st >= 2 and st <= 7:
			_last_tap_ms = -10000
			_emit("double_tap", null)
		else:
			_last_tap_ms = now
			_emit("raise", null)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


# --- drawing ------------------------------------------------------------------------------

func _draw() -> void:
	if model == null or bool(model.get("config_mode")):
		return
	var rot: Vector2 = model.call("orientation", now_ms)
	var core: bool = bool(model.get("core_mode"))
	var pos: int = int(model.get("pos"))
	var front: Array[bool] = _front(rot)
	var corners: Array[Dictionary] = corners_now()
	var edges: Array[Dictionary] = edges_now()
	var face_a: float = Kit.FAINT if core else 1.0
	# 1. what is behind the faces: seen only through the 0.3 faces of 01.
	if core:
		for e in edges:
			if not bool(e["visible"]):
				_edge(e)
		for c in _by_depth(corners):
			if not bool(c["visible"]):
				_corner(c)
	# 2. the core, inside the cube.
	var ta: float = _core_alpha(now_ms, 400.0)
	if ta > 0.0:
		_tensegrity(rot, ta)
	# 3. the faces that face the viewer.
	for p in range(6):
		if front[p]:
			draw_colored_polygon(face_quad(p, rot), Color(Kit.FACE_ACTIVE if p == pos else Kit.FACE, face_a))



## 4. the active face's content (its own layer: premultiplied alpha).
func _draw_content() -> void:
	if model == null or bool(model.get("config_mode")) or bool(model.get("core_mode")) or face == null:
		return
	var rot: Vector2 = model.call("orientation", now_ms)
	var pos: int = int(model.get("pos"))
	if facing(pos, rot, half, persp()):
		_content(pos, rot)


## 5. edges and corners on the visible faces.
func _draw_top() -> void:
	if model == null or bool(model.get("config_mode")):
		return
	for e in edges_now():
		if bool(e["visible"]):
			_edge(e, top_layer)
	for c in _by_depth(corners_now()):
		if bool(c["visible"]):
			_corner(c, top_layer)


func _by_depth(list: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = list.duplicate()
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["z"]) < float(b["z"]))
	return out


func _edge(e: Dictionary, ci: CanvasItem = null) -> void:
	(self if ci == null else ci).draw_line(e["from"], e["to"], Color(Kit.EDGE, float(e["alpha"])), maxf(1.0, float(e["width"]) * float(e["scale"])), true)


## .node-btn > .node-ico: 28 px disc, #0b1626, 1 px #5aa9d6, icon 16 px;
## .pop scales it 1.2.
func _corner(c: Dictionary, ci: CanvasItem = null) -> void:
	var cv: CanvasItem = self if ci == null else ci
	var s: float = float(c["scale"]) * (1.2 if bool(c["pop"]) else 1.0)
	var a: float = float(c["alpha"])
	var at: Vector2 = c["at"]
	var r: float = 14.0 * u * s
	cv.draw_circle(at, r, Color(Kit.FACE, a))
	cv.draw_arc(at, r - 0.5 * u * s, 0.0, TAU, 40, Color(Kit.EDGE, a), maxf(1.0, 1.0 * u * s), true)
	var fs: int = maxi(6, int(round(16.0 * u * s)))
	Kit.text_centre(cv, at, String(c["icon"]), fs, Color(1, 1, 1, a))


## The content texture on the active face: 1:1 at rest, an 8 x 8 grid of
## textured quads while the cube turns.
func _content(p: int, rot: Vector2) -> void:
	var tex: Texture2D = vp.get_texture()
	if tex == null:
		return
	if not bool(model.call("turning", now_ms)):
		content_layer.draw_texture_rect(tex, Rect2(content.position.round(), content.size), false)
		return
	var inset: float = 0.72
	for j in range(GRID):
		for i in range(GRID):
			var uv0: Vector2 = Vector2(float(i) / GRID, float(j) / GRID)
			var uv1: Vector2 = Vector2(float(i + 1) / GRID, float(j + 1) / GRID)
			var quad: Array[Vector2] = [uv0, Vector2(uv1.x, uv0.y), uv1, Vector2(uv0.x, uv1.y)]
			var pts: PackedVector2Array = PackedVector2Array()
			var uvs: PackedVector2Array = PackedVector2Array()
			for q in quad:
				var fp: Vector3 = face_point(p, (q * 2.0 - Vector2.ONE) * inset)
				var pr: Vector3 = project_unit(fp, rot, half, centre, persp())
				pts.append(Vector2(pr.x, pr.y))
				uvs.append(q)
			content_layer.draw_polygon(pts, PackedColorArray([Color.WHITE]), uvs, tex)


## The core's points on screen: (x, y, scale) of the 12 vertices.
func _tens_points() -> Array[Vector3]:
	var rot: Vector2 = model.call("orientation", now_ms)
	var core: bool = bool(model.get("core_mode"))
	# engine.ts breathe: phase += 0.035 a frame (60 fps) -> 0.0021 / ms.
	var pulse: float = 1.25 + sin(float(now_ms) * 0.0021) * 0.05 if core else 1.0
	var out: Array[Vector3] = []
	for v in ico_verts():
		var t: Vector3 = rot_y(rot_x(v * pulse * u, -rot.x * 0.4), -rot.y * 0.4)
		var q: Vector3 = cube_transform(t, rot, half)
		var pr: Vector3 = perspective(q, centre, persp())
		out.append(Vector3(pr.x, pr.y, pr.z))
	return out


## The tensegrity (engine.ts:160-192, interface.css .strut-3d / .cord-3d /
## .ico-anchor-3d): cords 1.5 px blue (0.3 / 0.8 / 0.3) with an 8 px glow;
## struts 4.5 px #38bdf8 with a 14 px glow -- lit ones pulse (hcstrut),
## dim ones at 0.25, without the brain pack dashed 2 px at 0.35; anchors
## 16 px white-to-blue discs with a white 1.5 px ring and a 14 px glow.
func _tensegrity(rot: Vector2, alpha: float) -> void:
	var pts: Array[Vector3] = _tens_points()
	var blue: Color = Kit.ACCENT
	for c in CORDS:
		var a: Vector3 = pts[int(c[0])]
		var b: Vector3 = pts[int(c[1])]
		var pa: Vector2 = Vector2(a.x, a.y)
		var pb: Vector2 = Vector2(b.x, b.y)
		var w: float = 1.5 * u * (a.z + b.z) / 2.0
		Kit.glow_line(self, pa, pb, Color(blue, 0.35 * alpha), w, 8.0 * u)
		draw_polyline_colors(PackedVector2Array([pa, (pa + pb) / 2.0, pb]),
			PackedColorArray([Color(blue, 0.3 * alpha), Color(blue, 0.8 * alpha), Color(blue, 0.3 * alpha)]), w, true)
	var struts: Array = core_view.get("struts", [])
	for i in range(STRUT_PAIRS.size()):
		var a2: Vector3 = pts[int(STRUT_PAIRS[i][0])]
		var b2: Vector3 = pts[int(STRUT_PAIRS[i][1])]
		var s: Dictionary = struts[i] if i < struts.size() else {"absent": true}
		var sa: Vector2 = Vector2(a2.x, a2.y)
		var sb: Vector2 = Vector2(b2.x, b2.y)
		var sc: float = (a2.z + b2.z) / 2.0
		if bool(s.get("absent", false)):
			Kit.dash_line(self, sa, sb, Color(blue, 0.35 * alpha), 2.0 * u * sc, 6.0 * u * sc, 6.0 * u * sc)
			continue
		var col: Color = blue
		var op: float = 1.0
		if bool(s.get("lit", false)):
			var v: Variant = s.get("value")
			var period: float = 2.4 - 1.8 * (clampf(float(v), 0.0, 1.0) if v != null else 0.0)
			var k: float = 0.5 - 0.5 * cos(TAU * float(now_ms) / (period * 1000.0))
			var br: float = lerpf(0.9, 1.8, k)
			col = Color(minf(1.0, blue.r * br), minf(1.0, blue.g * br), minf(1.0, blue.b * br))
		else:
			op = 0.25
		Kit.glow_line(self, sa, sb, Color(col, op * alpha), 4.5 * u * sc, 14.0 * u)
		draw_line(sa, sb, Color(col, op * alpha), 4.5 * u * sc, true)
	for p in pts:
		var at: Vector2 = Vector2(p.x, p.y)
		var r: float = 8.0 * u * p.z
		Kit.glow_circle(self, at, r, Color(blue, alpha), 14.0 * u)
		draw_circle(at, r, Color(blue, alpha))
		draw_circle(at + Vector2(-0.3, -0.4) * r, r * 0.55, Color(1, 1, 1, 0.85 * alpha))
		draw_arc(at, r - 0.75 * u, 0.0, TAU, 24, Color(1, 1, 1, alpha), 1.5 * u * p.z, true)
