extends Control
const Style = preload("res://ui/style.gd")
## THE SCENE (face-f): the host of everything between the dials and the chat
## band -- the frame's rings, the face of the state turning as a cube's face,
## the creature on 01. The console's engine.ts (drawFrame, showFaces, animate,
## the pointer handlers) and interface.css (the fixed 6 / 8 / 12 frame, the
## face's clip circle), drawn by projecting the turn ourselves.
##
## GEOMETRY. The screen hands in `ring` (ui/frame_geometry.gd ring_layout of the
## scene, CSS px) and `u`; every radius is ring's x u, centred on the scene:
##   rings     ui/frame_rings.gd under the faces, still: the hours (12), the
##             needs (6), the seats (8) with their twelve links -- the cube's
##             eight corners and twelve edges, on a ring that never turns --
##             and the two election marks on 01. Off on 07 and 08 (the model's
##             frame_view show). Redrawn on a tick, a touch or a pulse, never
##             per frame otherwise.
##   face      01..06: the disc inside the needs ring, radius `inner` (232 /
##             180 across at 412 x 840 / 360 x 740): the face is drawn into
##             its own SubViewport at the disc's square and shown masked to the
##             circle (interface.css .face-content clip-path circle(50%)). 07:
##             a square of side min(388, w - 24), unmasked, the rings off. 08
##             is not a face: the settings panel takes the whole scene (screen).
##   creature  01: the 3D stage handed in by the shell, its camera framing the
##             creature inside the square inscribed in the circle of radius
##             `creature` (so every projected tip lies within it), shown in the
##             disc.
## THE TURN (the model's turn_view: dir, frac, out, inc): the cube is not drawn,
## only the face going out at the front and the one coming in placed upright
## on the side the push brings in (engine.ts showFaces), the pair turned by the
## quarter turn's fraction about the view axis, perspective 1400 at the centre;
## each face masked as at rest.
## MOVING (cb1, D120/D122): the cube has six faces on one ring, in the owner's
## order FACE_RING: Live 02, Connect 05, Learn 03, Teach 04, Share 06, Reflect 07
## (the model's states keep their numbers; 01 is home, 08 the gear's panel).
## A horizontal swipe (40 px or more) on an open face turns the cube to the
## ring's next face (left) or the one before (right), drawn the way the finger
## went; on 01 a swipe left turns in to the ring's last face (Reflect), a swipe
## right to its first (Live). IN: a swipe down that starts in the top EDGE_BAND
## of the scene, on 01, opens the last face used (first run: Connect). OUT: a
## swipe up that starts in the bottom EDGE_BAND, on any face, returns to 01.
## Nothing else returns home (the pinch stays: out on 01 opens 08, in on 08
## returns to 01, once per gesture; ctrl + wheel on a desktop). 08 opens from
## the gear and closes to where it came from; no swipe moves it. Chip jumps and
## the blip tap stay. The wheel pushes a quarter at a time, 700 ms apart
## (desktop only).
## THE RING STANDARD (cb1, D124): on 02..07 the frame's large seats and links
## are not drawn; every face carries the same small ring of the eight parts
## and twelve links at its edge (frame_geometry.face_ring), from the model's
## frame_view seats and links. 01 draws no such ring.
## TOUCH (ui/gestures.gd, no hold, no double tap): a tap on a seat (on 02..07
## its face ring dot) or a link (only where the large frame shows) is the
## frame's; inside the face: its own target, else its card (01: a strut says
## its line, a tip stops the tap, elsewhere the ask); outside the face, not on
## a seat: nothing (cb1). A drag that starts inside a
## face with a `pan(r)` that takes it pans that face; one on a face target is
## ignored; one on a scrolling face scrolls; any other turns the cube.

const Kit = preload("res://ui/kit.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const FrameRings = preload("res://ui/frame_rings.gd")
const Gestures = preload("res://ui/gestures.gd")
const FACE_SCRIPTS: Dictionary = {
	2: preload("res://ui/faces/face_live.gd"), 3: preload("res://ui/faces/face_learn.gd"),
	4: preload("res://ui/faces/face_teach.gd"), 5: preload("res://ui/faces/face_connect.gd"),
	6: preload("res://ui/faces/face_share.gd"), 7: preload("res://ui/faces/face_reflect.gd"),
}
const CoreFace = preload("res://ui/faces/face_hexy.gd")

## interface.css .stage perspective.
const PERSPECTIVE: float = 1400.0
## The disc mesh a face is drawn through: angles x rings of cells.
const DISC_ANGLES: int = 48
const DISC_RINGS: int = 4
## 07's square (CSS px): min(388, w - 24).
const REFLECT_SIDE: float = 388.0
const REFLECT_PAD: float = 24.0
## A wheel turn holds the next off this long (engine.ts wheelUntil).
const WHEEL_HOLD_MS: int = 700
## (cb1) The six faces' ring, in the owner's order: Live, Connect, Learn, Teach, Share, Reflect.
const FACE_RING: Array[int] = [2, 5, 3, 4, 6, 7]
## (cb1) The first face IN opens before any face was used: Connect.
const FIRST_FACE: int = 5
## (cb1) The scene's top / bottom band where IN / OUT start: 15 % of its height.
const EDGE_BAND: float = 0.15
## (cb1) A face ring dot's touch target (CSS px across, the 48 dp rule), centred on the dot.
const FACE_SEAT_TOUCH: float = 48.0

## Handed in by ui/screen.gd: called with (kind: String, arg: Variant).
var on_gesture: Callable = Callable()
var model: Object = null
var u: float = 1.0
## The rings' layout in CSS px, handed in by ui/screen.gd (frame_geometry.ring_layout).
var ring: Dictionary = {}
## The column's width in px (07's square), handed in by ui/screen.gd.
var column_w: float = 412.0
## The rings' centre (px, this control's own coordinates) and the face disc's radius (px).
var centre: Vector2 = Vector2.ZERO
var inner: float = 0.0
## The active face's square at rest (01..06: the disc's square; 07: its square).
var content: Rect2 = Rect2()
var now_ms: int = 0

## The active face (02..07) and 01's (draws nothing: the creature is the stage).
var face: Control = null
var face_state: int = 0
var core_face: Control = null
var core_view: Dictionary = {}
var creature_stage: SubViewport = null
var rings_layer: Control = null
var content_layer: Control = null
## (cb1) The face ring, drawn over the face.
var face_ring_layer: Control = null
## (cl1) The original creature over the face (Connect at the radar's centre, Live filling the disc).
var creature_layer: Control = null
## (cl1) The creature's share of the disc's radius: Connect (and 01) 0.35, Live the whole.
const CREATURE_CONNECT: float = 0.35
## (cb1) The last face (02..07) that was open: where IN goes.
var last_face: int = FIRST_FACE
var gestures: RefCounted = Gestures.new()
## The frame view drawn now (the model's frame_view + layout).
var frame: Dictionary = {}

## Every face drawn so far: state -> {vp, face, stamp}.
var _hosts: Dictionary = {}
var _stamp: int = 0
## The press being read: {mode: turn | pan | scroll | ignore, origin}.
var _press: Dictionary = {}
var _wheel_until: int = 0
## Touches this scene owns (a first touch landed on it).
var _touches: int = 0
## The turn a finger is holding now {dir, frac}, and the spring back after a
## short drag {dir, from, start, ms}.
var _follow: Dictionary = {}
var _spring: Dictionary = {}
## (cl1) The face sliding with the finger: {o: px offset, from: the face beside it (0: the ring's), start, ms}.
var _slide: Dictionary = {}
## engine.ts springBack: 260 ms x the fraction, cubic-bezier(0.3, 0.7, 0.3, 1).
const SPRING_MS: float = 260.0
## (cl1) The slide's snap on release: 150 ms.
const SNAP_MS: float = 150.0
## (cl1) Android's back-gesture strip at each side edge: a swipe starting there is the system's.
const SYSTEM_EDGE_DP: float = 24.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	rings_layer = Control.new()
	rings_layer.name = "Rings"
	rings_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rings_layer.draw.connect(_draw_rings)
	add_child(rings_layer)
	content_layer = Control.new()
	content_layer.name = "Content"
	content_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat: CanvasItemMaterial = CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	content_layer.material = mat
	content_layer.draw.connect(_draw_content)
	add_child(content_layer)
	creature_layer = Control.new()
	creature_layer.name = "Creature"
	creature_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	creature_layer.draw.connect(_draw_creature)
	add_child(creature_layer)
	face_ring_layer = Control.new()
	face_ring_layer.name = "FaceRing"
	face_ring_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face_ring_layer.draw.connect(_draw_face_ring)
	add_child(face_ring_layer)
	core_face = CoreFace.new()
	core_face.name = "Core"
	core_face.visible = false
	add_child(core_face)
	set_process(false)


# --- layout ----------------------------------------------------------------------------

## The ring layout's value `k` in px.
func px(k: String) -> float:
	return float(ring.get(k, 0.0)) * u


## The square a state's face is handed, in this control's px.
func face_square(st: int) -> Rect2:
	# (cl1) every face, Reflect too, is the one disc (Style.disc_radius).
	var side: float = 2.0 * inner
	return Rect2(centre - Vector2(side, side) / 2.0, Vector2(side, side))


## True when the state's face is masked to the disc (01..06).
static func masked(st: int) -> bool:
	return st >= 1 and st <= 7


func layout_scene() -> void:
	for l: Control in [rings_layer, content_layer, creature_layer, face_ring_layer]:
		l.position = Vector2.ZERO
		l.size = size
	centre = size / 2.0
	inner = Style.disc_radius(size, u)
	content = face_square(int(model.get("state")) if model != null else 1)


## Draw the model as it is now; the faces are rebuilt (on a tick or a
## gesture, never per frame).
func show_model(p_model: Object, unit: float, now: int) -> void:
	model = p_model
	u = unit
	now_ms = now
	layout_scene()
	gestures.set("lock_px", Gestures.LOCK_PX * u)
	gestures.set("move_px", Gestures.MOVE_PX * u)
	_stamp += 1
	var st: int = int(model.get("state"))
	if st >= 1 and st <= 7:
		face = _build(face_of(st))
		face_state = face_of(st)
		if st != 1:
			last_face = st
	core_view = model.call("face_view", 1)
	core_face.position = face_square(1).position
	core_face.size = face_square(1).size
	core_face.set("hour_px", px("hours"))
	core_face.call("show_view", core_view, u)
	core_face.visible = false  # (cut1) home is the radar (05): the old core face is not drawn
	_sync_creature()
	animate(now)


## The face of state `st` in its own SubViewport, laid out for the model now.
func _build(st: int) -> Control:
	var h: Dictionary = _hosts.get(st, {})
	if h.is_empty():
		var vp: SubViewport = SubViewport.new()
		vp.name = "Face%02dViewport" % st
		vp.transparent_bg = true
		vp.disable_3d = true
		vp.gui_disable_input = true
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		add_child(vp)
		var f: Control = (FACE_SCRIPTS[st] as Script).new() as Control
		f.name = "Face%02d" % st
		vp.add_child(f)
		h = {"vp": vp, "face": f, "stamp": -1}
		_hosts[st] = h
	if int(h["stamp"]) == _stamp:
		return h["face"]
	var sq: Rect2 = face_square(st)
	var k: float = canvas_scale()
	var vp2: SubViewport = h["vp"]
	vp2.size = Vector2i(maxi(2, int(ceil(sq.size.x * k))), maxi(2, int(ceil(sq.size.y * k))))
	var f2: Control = h["face"]
	f2.position = Vector2.ZERO
	f2.scale = Vector2(k, k)
	f2.size = sq.size
	f2.call("show_view", model.call("face_view", st), u)
	vp2.render_target_update_mode = SubViewport.UPDATE_ONCE
	h["stamp"] = _stamp
	return f2


## The canvas' scale to physical pixels (a face renders at it, sharp).
func canvas_scale() -> float:
	if not is_inside_tree():
		return 1.0
	return maxf(1.0, get_viewport().get_screen_transform().get_scale().x)


## Per frame while something moves (a turn, a pulse, a flash): the redraw.
func animate(now: int) -> void:
	now_ms = now
	if model == null:
		return
	frame = model.call("frame_view", now)
	frame["layout"] = ring
	frame["centre"] = Vector2.ZERO
	frame["u"] = 1.0
	var tv: Dictionary = turn_now()
	for k in ["out", "inc"]:
		var st: int = int(tv.get(k, 0))
		if st >= 1 and st <= 7:
			_build(face_of(st))
	queue_redraw()
	rings_layer.queue_redraw()
	content_layer.queue_redraw()
	creature_layer.queue_redraw()
	face_ring_layer.queue_redraw()


## The turn drawn now: the model's; else the one a finger holds or springs
## back from ({} at rest).
func turn_now() -> Dictionary:
	if model == null:
		return {}
	var tv: Dictionary = model.call("turn_view", now_ms)
	if not tv.is_empty():
		return tv
	var st: int = int(model.get("state"))
	if not _follow.is_empty():
		return {"dir": _follow["dir"], "frac": float(_follow["frac"]), "out": st, "inc": int(model.call("face_at_push", String(_follow["dir"])))}
	if not _spring.is_empty():
		var t: float = clampf(float(now_ms - int(_spring["start"])) / float(_spring["ms"]), 0.0, 1.0)
		if t >= 1.0:
			_spring = {}
			return {}
		var f: float = float(_spring["from"]) * (1.0 - ScreenModel.cubic_bezier(t, 0.3, 0.7, 0.3, 1.0))
		return {"dir": _spring["dir"], "frac": f, "out": st, "inc": int(model.call("face_at_push", String(_spring["dir"])))}
	return {}


# --- what is where (drawing, hits, the tests) ----------------------------------------------

## The seat (0..7) whose touch target holds p, or -1 (only where the ring of 8 shows).
func seat_at(p: Vector2) -> int:
	if ring.is_empty():
		return -1
	# (cb1) On 02..07 a seat is its dot on the face ring, a FACE_SEAT_TOUCH target.
	if model != null and int(model.get("state")) != 7:
		return -1  # (cl1) the ring of 8 parts is on Reflect only
	if model != null and is_face_state(int(model.get("state"))):
		# The face's own target under p wins over a dot's square (both may reach the rim).
		if not face_action_at(p).is_empty():
			return -1
		var fr: float = FrameGeometry.face_ring_radius(inner / u)
		for seat in FrameGeometry.SEAT_ORDER:
			if (p - centre).distance_to(FrameGeometry.seat_point(seat, fr) * u) <= FACE_SEAT_TOUCH / 2.0 * u:
				return seat
		return -1
	if not _shows("parts"):
		return -1
	return FrameGeometry.seat_at((p - centre) / u, ring)


## (ly1) The touch rect (this control's px) of the handle under p: a seat's
## 48 dp square, a face's cell; an empty Rect2 where no handle is.
func handle_rect_at(p: Vector2) -> Rect2:
	var s: int = seat_at(p)
	if s >= 0:
		var on_face: bool = model != null and is_face_state(int(model.get("state")))
		var c: Vector2 = centre + FrameGeometry.seat_point(s, FrameGeometry.face_ring_radius(inner / u) if on_face else float(ring["r"])) * u
		var d: float = (FACE_SEAT_TOUCH if on_face else maxf(float(ring.get("node_px", FrameGeometry.NODE_PX)), float(ring.get("touch", 0.0)))) * u
		return Rect2(c - Vector2(d, d) / 2.0, Vector2(d, d))
	if model != null and face != null and in_face(p):
		var st: int = int(model.get("state"))
		if st >= 1 and st <= 7:
			var r: Rect2 = face.call("hit_rect_at", p - content.position)
			if r.has_area():
				return Rect2(r.position + content.position, r.size)
	return Rect2()


## The link under p, or -1: none on 01 (the console disables them there).
func link_at(p: Vector2) -> int:
	return -1  # (cl1) the large frame is retired: its links are the face ring's on Reflect
	return FrameGeometry.link_at((p - centre) / u, ring)


func _shows(k: String) -> bool:
	# (cb1) On 02..07 the parts are the face ring's small dots, not touch seats.
	if k == "parts" and model != null and is_face_state(int(model.get("state"))):
		return false
	return bool((frame.get("show", {}) as Dictionary).get(k, false))


## (cb1) One of the six faces (02..07).
static func is_face_state(st: int) -> bool:
	return st >= 1 and st <= 7


## (cut1, owner 2026-10-07 "the radar replaces the rings on the default
## screen") 01 the resting face IS Connect: it shows 05's radar, the creature
## at its centre as the brain's icosahedron glyph; Live is one swipe right.
static func face_of(st: int) -> int:
	return 5 if st == 1 else st


## (cb1) The face `by` steps along the ring from face `st` (+1 next, -1 before);
## from 01 (or 08): +1 the ring's last face, -1 its first.
static func ring_step(st: int, by: int) -> int:
	var i: int = FACE_RING.find(face_of(st))
	if st == 1 or i < 0:
		return FACE_RING[FACE_RING.size() - 1] if by > 0 else FACE_RING[0]
	return FACE_RING[posmod(i + by, FACE_RING.size())]


## Inside the face of the state (the disc on 01..06, the square on 07).
func in_face(p: Vector2) -> bool:
	if model == null:
		return false
	var st: int = int(model.get("state"))
	return st >= 1 and st <= 7 and p.distance_to(centre) <= inner


## 01: the stage's strut or tip under p ({} none).
func core_at(p: Vector2) -> Dictionary:
	if model == null or int(model.get("state")) != 1 or creature_stage == null:
		return {}
	return creature_stage.call("hit_at", p, size)


## The face action under p ({} none): 01's struts, a face's own targets.
func face_action_at(p: Vector2) -> Dictionary:
	if model == null:
		return {}
	var st: int = int(model.get("state"))
	if not in_face(p):
		return {}
	# (cl1) on the creature: the original's push, and on Live its strut opens its line.
	if creature_stage != null and creature_stage.has_method("ball_tap") and p.distance_to(centre) <= creature_radius(st):
		var hit: Dictionary = creature_stage.call("ball_tap", p, size)
		if face_of(st) == 2 and not hit.is_empty():
			return hit
	if face != null and st >= 1 and st <= 7:
		return face.call("hit_at", p - content.position)
	return {}


## Every drawn element's rect (the fit tests): the rings' outer circle, each
## seat, the face's square.
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if model == null or ring.is_empty():
		return out
	if model != null and int(model.get("state")) == 7 and not frame.is_empty():
		var fr: float = (FrameGeometry.face_ring_radius(inner / u) + FrameGeometry.FACE_RING_DOT) * u
		out.append(Rect2(centre - Vector2(fr, fr), Vector2(fr, fr) * 2.0))
	if _shows("parts"):
		for seat in range(8):
			var c: Vector2 = centre + FrameGeometry.seat_point(seat, float(ring["r"])) * u
			var d: float = FrameGeometry.NODE_DRAWN * u
			out.append(Rect2(c - Vector2(d, d), Vector2(d, d) * 2.0))
	var st: int = int(model.get("state"))
	if st >= 1 and st <= 7:
		out.append(content)
	return out


# --- input ---------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		_feed(event)
		if event is InputEventMouseButton:
			accept_event()


## Touches (the GUI may not hand them to a Control): a first touch that lands
## on the scene makes the gesture the scene's until every finger is up.
func _input(event: InputEvent) -> void:
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag) or not is_visible_in_tree():
		return
	var local: InputEvent = event.xformed_by(get_global_transform_with_canvas().affine_inverse())
	if event is InputEventScreenTouch:
		var t: InputEventScreenTouch = local as InputEventScreenTouch
		if t.pressed:
			if _touches == 0 and not Rect2(Vector2.ZERO, size).has_point(t.position):
				return
			_touches += 1
		elif _touches > 0:
			_touches -= 1
		else:
			return
	elif _touches == 0:
		return
	_feed(local)


## The test seam: a mouse press, move and release at `p` (this control's px).
func press(p: Vector2, _now: int = 0) -> void:
	var e: InputEventMouseButton = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = p
	_feed(e)


func move(p: Vector2) -> void:
	var e: InputEventMouseMotion = InputEventMouseMotion.new()
	e.position = p
	_feed(e)


func release(p: Vector2, _now: int = 0) -> void:
	var e: InputEventMouseButton = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = false
	e.position = p
	_feed(e)


func wheel(down: bool) -> void:
	var e: InputEventMouseButton = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP
	e.pressed = true
	e.position = centre
	_feed(e)


func _feed(event: InputEvent) -> void:
	if model == null:
		return
	_note_press(event)
	var st: int = int(model.get("state"))
	gestures.set("pinch_allowed", PackedStringArray(["out"] if st == 1 else (["in"] if st == 8 else [])))
	# In 08 the panel covers the scene: only a pinch is the scene's there.
	var config: bool = bool(model.get("config_mode"))
	for r: Dictionary in gestures.call("feed", event):
		if not config or String(r["kind"]) == "pinch":
			_result(r)


func _result(r: Dictionary) -> void:
	var now: int = Clock.now_ms()
	match String(r["kind"]):
		"tap":
			tap(r["pos"])
		"drag":
			_drag(r, now)
		"swipe":
			_swipe(r, now)
		"pinch":
			_follow = {}
			_emit("pinch", String(r["dir"]))
		"wheel":
			if now >= _wheel_until and not bool(model.call("turning", now)):
				_wheel_until = now + WHEEL_HOLD_MS
				_emit("wheel", 1 if String(r["dir"]) == "up" else -1)


## A drag: its mode is chosen when it starts (see the header).
func _drag(r: Dictionary, _now: int) -> void:
	var phase: String = String(r.get("phase", ""))
	if phase == "start":
		_press = {"mode": _mode_at(r), "origin": r["origin"]}
	var mode: String = String(_press.get("mode", "turn"))
	# The face had the start already (it took the drag by answering it).
	if mode == "pan" and phase != "start":
		_pan(r)
	# (cl1) the cube follows the finger: a horizontal drag slides the face with it.
	if mode == "turn" and String(r.get("axis", "")) == "x" and int(model.get("state")) != 8:
		if phase == "start" or phase == "move":
			_slide = {"o": clampf((r["delta"] as Vector2).x, -2.0 * inner, 2.0 * inner), "prev": 0}
			_build_neighbour()
			animate(Clock.now_ms())
		elif not _slide.is_empty():
			_snap(float(_slide["o"]), 0, Clock.now_ms())
	# (ds1, D107) A drag no longer turns the cube: faces open from chips, not swipes.
	if phase == "end" or phase == "cancel":
		_press = {}


func _swipe(r: Dictionary, _now: int) -> void:
	var had_start: bool = _press.has("mode")
	var mode: String = String(_press["mode"]) if had_start else _mode_at(r)
	_press = {}
	match mode:
		"pan":
			if had_start:
				_pan(r)
		"ignore":
			pass
		"scroll":
			var d: Vector2 = r["delta"]
			if absf(d.y) >= absf(d.x):
				_emit("face", {"do": "scroll", "by": 1 if d.y < 0.0 else -1})
		_:
			_follow = {}
			var o: float = float(_slide.get("o", 0.0))
			var before: int = int(model.get("state"))
			_ring_swipe(r)
			var after: int = int(model.get("state"))
			var dd: Vector2 = r["delta"]
			if absf(dd.x) > absf(dd.y) and after != before:
				# (cl1) the new face comes in from where the finger brought it: it starts a disc away
				# beside the old one and snaps to the centre in SNAP_MS.
				var D: float = 2.0 * inner
				_snap(o + (D if dd.x < 0.0 else -D), face_of(before), Clock.now_ms())
			elif not _slide.is_empty():
				_snap(o, 0, Clock.now_ms())


## (cb1) A swipe that is the cube's (see MOVING in the header).
func _ring_swipe(r: Dictionary) -> void:
	var st: int = int(model.get("state"))
	var dd: Vector2 = r["delta"]
	var o: Vector2 = r.get("origin", r["pos"])
	var least: float = ScreenModel.SWIPE_PX * u
	if st == 8 or bool(model.call("turning", Clock.now_ms())):
		return
	if absf(dd.x) > absf(dd.y):
		if absf(dd.x) < least:
			return
		# (cl1, gate 1 on the Fold 4) a horizontal swipe from the screen's side edge is the
		# system's back gesture, not the cube's: it turned 01 to Reflect on the Fold.
		var gx: float = get_global_transform_with_canvas().origin.x + o.x if is_inside_tree() else o.x
		var vw: float = get_viewport_rect().size.x if is_inside_tree() else size.x
		if gx < SYSTEM_EDGE_DP * u or gx > vw - SYSTEM_EDGE_DP * u:
			return
		var dir: String = "left" if dd.x < 0.0 else "right"
		_emit("ring", [ring_step(st, 1 if dir == "left" else -1), dir, 1.0])  # (cl1) the slide is the turn: the model's quarter starts done
		return
	if absf(dd.y) < least:
		return
	if st == 1 and dd.y > 0.0 and o.y <= size.y * EDGE_BAND:
		_emit("face", {"do": "jump", "n": last_face})
	elif is_face_state(st) and dd.y < 0.0 and o.y >= size.y * (1.0 - EDGE_BAND):
		_emit("face", {"do": "jump", "n": 1})


## A drag let go short of a quarter: it springs back from where it was.
func _spring_back(now: int) -> void:
	if _follow.is_empty():
		return
	var f: float = float(_follow["frac"])
	_spring = {"dir": _follow["dir"], "from": f, "start": now, "ms": maxf(90.0, SPRING_MS * f)}
	_follow = {}
	set_process(true)
	animate(now)


## (cl1) The slide eases from offset `from_o` to 0 in SNAP_MS; `prev` the face beside it (0: the ring's).
func _snap(from_o: float, prev: int, now: int) -> void:
	_slide = {"o": from_o, "from_o": from_o, "prev": prev, "start": now}
	_build_neighbour()
	set_process(true)
	animate(now)


## (cl1) The slide now: its offset eased toward 0, {} once home.
func _slide_step(now: int) -> void:
	if _slide.is_empty() or not _slide.has("start"):
		return
	var t: float = clampf(float(now - int(_slide["start"])) / SNAP_MS, 0.0, 1.0)
	if t >= 1.0:
		_slide = {}
		return
	_slide["o"] = float(_slide["from_o"]) * (1.0 - ScreenModel.cubic_bezier(t, 0.25, 0.7, 0.3, 1.0))


## (cl1) The face beside the sliding one: `prev` after a turn, else the ring's on the open side.
func neighbour_face() -> int:
	if _slide.is_empty():
		return 0
	if int(_slide.get("prev", 0)) > 0:
		return int(_slide["prev"])
	return face_of(ring_step(int(model.get("state")), 1 if float(_slide["o"]) < 0.0 else -1))


func _build_neighbour() -> void:
	var n: int = neighbour_face()
	if n >= 2 and n <= 7:
		_build(n)


func _process(_dt: float) -> void:
	_slide_step(Clock.now_ms())
	animate(Clock.now_ms())
	if _spring.is_empty() and _follow.is_empty() and (_slide.is_empty() or not _slide.has("start")):
		set_process(false)


## Where a drag from r.origin goes: the face's own (pan / ignore / scroll) or the cube's turn.
func _mode_at(r: Dictionary) -> String:
	var o: Vector2 = r.get("origin", r["pos"])
	var st: int = int(model.get("state"))
	if face == null or st < 1 or st > 7 or not in_face(o):
		return "turn"
	var local: Vector2 = o - content.position
	var m: String = String(face.call("swipe_mode", local))
	if m == "ignore":
		return "ignore"
	if face.has_method("pan") and face.call("pan", _local(r)) == true:
		_redraw_face()
		return "pan"
	return m if m == "scroll" else "turn"


## A drag result handed to a face's pan, in the face's own coordinates.
func _pan(r: Dictionary) -> void:
	if face != null and face.has_method("pan"):
		face.call("pan", _local(r))
		_redraw_face()


func _redraw_face() -> void:
	var h: Dictionary = _hosts.get(face_state, {})
	if not h.is_empty():
		(h["vp"] as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE
	content_layer.queue_redraw()


func _local(r: Dictionary) -> Dictionary:
	var out: Dictionary = r.duplicate()
	for k in ["pos", "origin"]:
		if out.get(k) is Vector2:
			out[k] = Vector2(out[k]) - content.position
	return out


## (ly1) The handle a press landed on: a tap released off it cancels.
var press_rect: Rect2 = Rect2()
var _press_key: Variant = null
var _press_known: bool = false


## (ly1) Which handle is under p, by identity (a seat, a link, a face's action):
## a ring band's touch square follows the finger, so taps compare this, not rects.
func handle_key_at(p: Vector2) -> Variant:
	var s: int = seat_at(p)
	if s >= 0:
		return ["seat", s]
	var l: int = link_at(p)
	if l >= 0:
		return ["link", l]
	var a: Dictionary = face_action_at(p)
	return null if a.is_empty() else ["face", a]


func _note_press(event: InputEvent) -> void:
	var down: bool = (event is InputEventMouseButton and (event as InputEventMouseButton).pressed
		and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT)
	var touch: bool = event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed and (event as InputEventScreenTouch).index == 0
	if down or touch:
		_press_known = true
		var at: Vector2 = (event as InputEventMouse).position if down else (event as InputEventScreenTouch).position
		press_rect = handle_rect_at(at)
		_press_key = handle_key_at(at)


## A tap (see the header).
func tap(p: Vector2) -> void:
	if model == null or bool(model.get("config_mode")):
		return
	# (ly1) Released off the handle it was pressed on (or onto one from outside): nothing.
	# A direct call (no press seen) taps as before.
	var known: bool = _press_known
	_press_known = false
	if known and handle_key_at(p) != _press_key:
		return
	var st: int = int(model.get("state"))
	var s: int = seat_at(p)
	if s >= 0:
		_emit("seat", s)
		return
	var l: int = link_at(p)
	if l >= 0:
		_emit("link", l)
		return
	if in_face(p):
		var a: Dictionary = face_action_at(p)
		if not a.is_empty():
			_emit("face", a)
		else:
			_emit("raise", null)
		return
	if st == 1:
		var blip: Dictionary = face_action_at(p)
		if not blip.is_empty():
			_emit("face", blip)
		return
	# (cb1) Outside a face's disc, on no seat: nothing (only OUT returns to 01).


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


# --- the turn's projection (pure; tests/ui/test_scene_host.gd) ------------------------------

## A 3 x 3 (row-major, view frame: x right, y up, z to the eye) times a vector.
static func m3(m: Array, v: Vector3) -> Vector3:
	return Vector3(float(m[0]) * v.x + float(m[1]) * v.y + float(m[2]) * v.z,
		float(m[3]) * v.x + float(m[4]) * v.y + float(m[5]) * v.z,
		float(m[6]) * v.x + float(m[7]) * v.y + float(m[8]) * v.z)


## Where a point of a face (`local`: px from the face's middle, y down) lands on
## the screen: the face at the front (`place` empty) or placed upright on a
## side (`place` = the model's place_incoming), the whole turned by `turn`,
## the cube's half edge `h`, perspective `persp` at `c`. (x, y, scale).
static func project(local: Vector2, place: Array, turn: Array, h: float, c: Vector2, persp: float) -> Vector3:
	var p: Vector3 = Vector3(local.x, -local.y, h)
	if not place.is_empty():
		p = m3(place, p)
	p = m3(turn, p)
	p.z -= h
	var s: float = persp / maxf(1.0, persp - p.z)
	return Vector3(c.x + p.x * s, c.y - p.y * s, s)


## The face (placed by `place`, turned by `turn`) faces the viewer.
static func facing(place: Array, turn: Array, h: float, persp: float) -> bool:
	var n: Vector3 = Vector3(0, 0, 1)
	var q: Vector3 = Vector3(0, 0, h)
	if not place.is_empty():
		n = m3(place, n)
		q = m3(place, q)
	n = m3(turn, n)
	q = m3(turn, q)
	q.z -= h
	return n.dot(Vector3(0, 0, persp) - q) > 0.0


## The cells a face is drawn through, in the face's own px from its middle:
## a disc (masked faces) as rings of cells, else the square as a grid.
## Each cell: [points, uvs].
static func cells(side: float, disc: bool) -> Array:
	var out: Array = []
	var half: float = side / 2.0
	if disc:
		for ri in range(DISC_RINGS):
			var r0: float = half * float(ri) / DISC_RINGS
			var r1: float = half * float(ri + 1) / DISC_RINGS
			for ai in range(DISC_ANGLES):
				var a0: float = TAU * float(ai) / DISC_ANGLES
				var a1: float = TAU * float(ai + 1) / DISC_ANGLES
				var pts: PackedVector2Array = PackedVector2Array()
				if ri == 0:
					pts.append(Vector2.ZERO)
				else:
					pts.append(Vector2.from_angle(a0) * r0)
				pts.append(Vector2.from_angle(a0) * r1)
				pts.append(Vector2.from_angle(a1) * r1)
				if ri > 0:
					pts.append(Vector2.from_angle(a1) * r0)
				out.append([pts, _uvs(pts, side)])
		return out
	var n: int = 8
	for j in range(n):
		for i in range(n):
			var x0: float = -half + side * float(i) / n
			var y0: float = -half + side * float(j) / n
			var x1: float = -half + side * float(i + 1) / n
			var y1: float = -half + side * float(j + 1) / n
			var q: PackedVector2Array = PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])
			out.append([q, _uvs(q, side)])
	return out


static func _uvs(pts: PackedVector2Array, side: float) -> PackedVector2Array:
	var uvs: PackedVector2Array = PackedVector2Array()
	for p in pts:
		uvs.append(p / side + Vector2(0.5, 0.5))
	return uvs


# --- drawing ------------------------------------------------------------------------------

## (cl1) The creature's radius (px) on state `st` at rest: Connect (and 01) CREATURE_CONNECT
## of the disc at the radar's centre, Live the whole disc, else 0.
func creature_radius(st: int) -> float:
	match face_of(st):
		5:
			return inner * CREATURE_CONNECT
		2:
			return inner
	return 0.0


## (cl1) The creature now: its radius and opacity, faded with the turn (out: 1 - frac,
## in: frac), with the slide (1 - |offset| / disc) and on entering a state.
func creature_now() -> Dictionary:
	if model == null:
		return {"r": 0.0, "a": 0.0}
	var st: int = int(model.get("state"))
	var tv: Dictionary = turn_now()
	if not tv.is_empty() and _slide.is_empty():
		var ro: float = creature_radius(int(tv.get("out", 0)))
		var ri: float = creature_radius(int(tv.get("inc", 0)))
		var f: float = float(tv["frac"])
		return {"r": ri if f >= 0.5 else ro, "a": absf(1.0 - 2.0 * f) if (f >= 0.5 and ri > 0.0) or (f < 0.5 and ro > 0.0) else 0.0}
	var r: float = creature_radius(st)
	var a: float = 1.0 if r > 0.0 else 0.0
	if not _slide.is_empty():
		a *= clampf(1.0 - absf(float(_slide["o"])) / maxf(1.0, inner), 0.0, 1.0)
	return {"r": r, "a": a}


func _draw_creature() -> void:
	if model == null or bool(model.get("config_mode")) or creature_stage == null:
		return
	var cn: Dictionary = creature_now()
	if float(cn["r"]) <= 0.0 or float(cn["a"]) <= 0.0:
		return
	var tex: Texture2D = creature_stage.get_texture()
	var pts: PackedVector2Array = PackedVector2Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	for i in range(DISC_ANGLES):
		var p: Vector2 = centre + Vector2.from_angle(TAU * float(i) / DISC_ANGLES) * float(cn["r"])
		pts.append(p)
		uvs.append(p / size)
	creature_layer.draw_polygon(pts, PackedColorArray([Color(Style.TINT, float(cn["a"]))]), uvs, tex)


func _draw_rings() -> void:
	# (cl1, owner 2026-10-08 "lines crossing everywhere") the frame's rings of 12, 6 and 8
	# lay outside the disc and under every face: no longer drawn. The ring of 8 parts and
	# 12 links is the face ring, on Reflect only (_draw_face_ring).
	if true:
		return
	rings_layer.draw_set_transform(centre, 0.0, Vector2(u, u))
	var fv: Dictionary = frame
	if is_face_state(int(model.get("state"))):
		# (cb1) The large seats and links give way to the face ring.
		fv = frame.duplicate()
		var sh: Dictionary = (frame.get("show", {}) as Dictionary).duplicate()
		sh["parts"] = false
		fv["show"] = sh
	FrameRings.draw(rings_layer, fv)
	rings_layer.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## (cl1) The cube's six faces as six marks on the disc's rim, in the ring's order along the
## lower arc (Live first), the current face BRIGHT, the others DIM; none in 08.
const MARK_STEP_DEG: float = 6.0
func rim_marks() -> Array:
	var out: Array = []
	if model == null or bool(model.get("config_mode")) or inner <= 0.0:
		return out
	var cur: int = face_of(int(model.get("state")))
	var r: float = Style.STRUT * u
	for i in range(FACE_RING.size()):
		var deg: float = 90.0 + (float(FACE_RING.size() - 1) / 2.0 - float(i)) * MARK_STEP_DEG
		out.append({"c": Vector2.from_angle(deg_to_rad(deg)) * (inner - r - Style.LINE_W * u), "r": r,
			"face": FACE_RING[i], "color": Style.BRIGHT if FACE_RING[i] == cur else Style.DIM})
	return out


## (cl1) What the frame's rings layer draws: nothing, on every state.
func rings_plan() -> Array:
	return []


## (cl1) The ring of 8 parts and 12 links, relative to the centre: on Reflect only.
func face_ring_plan() -> Array:
	if model == null or frame.is_empty() or int(model.get("state")) != 7:
		return []
	return FrameGeometry.face_ring(inner / u, frame.get("seats"), frame.get("links"), u)


## (cb1) The one ring standard over the face; (cl1) on Reflect only.
func _draw_face_ring() -> void:
	if model == null or frame.is_empty() or bool(model.get("config_mode")):
		return
	for m: Dictionary in rim_marks():
		face_ring_layer.draw_circle(centre + Vector2(m["c"]), float(m["r"]), m["color"])
	for op: Dictionary in face_ring_plan():
		var c: Color = Color(Kit.EDGE, float(op["alpha"]))
		match String(op["op"]):
			"circle":
				face_ring_layer.draw_arc(centre + Vector2(op["c"]), float(op["r"]), 0.0, TAU, 96, c, float(op["width"]), true)
			"line":
				face_ring_layer.draw_line(centre + Vector2(op["a"]), centre + Vector2(op["b"]), c, float(op["width"]), true)
			"disc":
				face_ring_layer.draw_circle(centre + Vector2(op["c"]), float(op["r"]), c)


## The face of the state at rest, or the two faces of a turn.
func _draw_content() -> void:
	if model == null or bool(model.get("config_mode")):
		return
	var tv: Dictionary = turn_now()
	if not _slide.is_empty():
		_draw_slide()
		return
	if tv.is_empty():
		var st: int = int(model.get("state"))
		if st >= 1 and st <= 7:
			_face(face_of(st), [], [], true)
		return
	var turn: Array = Array(ScreenModel.turn_basis(String(tv["dir"]), float(tv["frac"])))
	var place: Array = ScreenModel.place_incoming(String(tv["dir"]))
	var h: float = inner
	var draws: Array = []
	for pair in [[int(tv.get("out", 0)), []], [int(tv.get("inc", 0)), place]]:
		var st2: int = face_of(int(pair[0]))
		if st2 < 2 or st2 > 7 or not facing(pair[1], turn, h, PERSPECTIVE * u):
			continue
		var q: Vector3 = Vector3(0, 0, h)
		if not (pair[1] as Array).is_empty():
			q = m3(pair[1], q)
		draws.append([m3(turn, q).z, st2, pair[1]])
	draws.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
	for d in draws:
		_face(int(d[1]), d[2], turn, false)


## (cl1) The sliding face at its offset and its neighbour a disc beside it, both clipped to the disc.
func _draw_slide() -> void:
	var o: float = float(_slide["o"])
	var D: float = 2.0 * inner
	var st: int = int(model.get("state"))
	_face_at(face_of(st), o)
	var n: int = neighbour_face()
	if n >= 2 and n <= 7 and absf(o) > 0.5:
		_face_at(n, o + (-D if o > 0.0 else D))


## (cl1) Where the slide draws now: [face, offset] pairs (the tests).
func slide_plan() -> Array:
	if _slide.is_empty():
		return []
	var o: float = float(_slide["o"])
	var out: Array = [[face_of(int(model.get("state"))), o]]
	var n: int = neighbour_face()
	if n >= 2 and n <= 7 and absf(o) > 0.5:
		out.append([n, o + (-2.0 * inner if o > 0.0 else 2.0 * inner)])
	return out


## (cl1) Face `st`'s texture shifted by `dx`, each disc cell clipped to the disc.
func _face_at(st: int, dx: float) -> void:
	var h: Dictionary = _hosts.get(st, {})
	if h.is_empty():
		return
	var tex: Texture2D = (h["vp"] as SubViewport).get_texture()
	if tex == null:
		return
	var side: float = 2.0 * inner
	var disc: PackedVector2Array = PackedVector2Array()
	for i in range(DISC_ANGLES):
		disc.append(centre + Vector2.from_angle(TAU * float(i) / DISC_ANGLES) * inner)
	var off: Vector2 = Vector2(dx, 0.0)
	for cell in cells(side, true):
		var pts: PackedVector2Array = PackedVector2Array()
		for p in (cell[0] as PackedVector2Array):
			pts.append(centre + p + off)
		for clip: PackedVector2Array in Geometry2D.intersect_polygons(pts, disc):
			var uvs: PackedVector2Array = PackedVector2Array()
			for q in clip:
				uvs.append((q - centre - off) / side + Vector2(0.5, 0.5))
			content_layer.draw_polygon(clip, PackedColorArray([Style.TINT]), uvs, tex)


## One face's texture through its cells (masked to the disc on 01..06).
func _face(st: int, place: Array, turn: Array, at_rest: bool) -> void:
	var h: Dictionary = _hosts.get(st, {})
	if h.is_empty():
		return
	var tex: Texture2D = (h["vp"] as SubViewport).get_texture()
	if tex == null:
		return
	var side: float = face_square(st).size.x
	for cell in cells(side, masked(st)):
		var pts: PackedVector2Array = PackedVector2Array()
		for p in (cell[0] as PackedVector2Array):
			if at_rest:
				pts.append(centre + p)
			else:
				var pr: Vector3 = project(p, place, turn, inner, centre, PERSPECTIVE * u)
				pts.append(Vector2(pr.x, pr.y))
		content_layer.draw_polygon(pts, PackedColorArray([Style.TINT]), cell[1], tex)


## Only the shell constructs the stage: the UI has no access to app state.
func set_creature_stage(stage: SubViewport) -> void:
	creature_stage = stage
	add_child(stage)
	_sync_creature()


## The creature's square: the one inscribed in the circle of radius `creature`.
func creature_square() -> Rect2:
	var side: float = sqrt(2.0) * px("creature")
	return Rect2(centre - Vector2(side, side) / 2.0, Vector2(side, side))


func _sync_creature() -> void:
	if creature_stage == null or ring.is_empty():
		return
	# (cl1) the original ball, at the radius of the state (the RD humanoid stays on the Build page).
	var st: int = int(model.get("state")) if model != null else 1
	var r: float = creature_radius(st)
	if not creature_stage.has_method("show_ball"):
		creature_stage.call("show_in", size, creature_square(), false, canvas_scale())
		return
	var rr: float = maxf(r, 1.0)
	creature_stage.call("show_ball", size, Rect2(centre - Vector2(rr, rr), Vector2(rr, rr) * 2.0), r > 0.0 and not bool(model.get("config_mode")), canvas_scale())
