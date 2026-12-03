extends Control
const Spine = preload("res://scripts/logic/floor/spine.gd")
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
## order FACE_RING: Live 02, Connect 05, Teach 03, Learn 04, Share 06, Reflect 07
## (the model's states keep their numbers; 01 is home, 08 the gear's panel).
## A horizontal swipe (40 px or more) on an open face turns the cube to the
## ring's next face (left) or the one before (right), drawn the way the finger
## went; 01 is Connect's place on the ring (cr1, phone build 626: Connect left
## Teach, Learn, Share, Reflect, Live, Connect; right the reverse). A vertical
## swipe: down brings Live in, up Reflect; from Live up (from Reflect down)
## returns to the side face (Connect, Teach, Learn, Share) last shown, the other
## way to the one across from it. IN: a swipe down that starts in the top EDGE_BAND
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
## (fx1) by path: the model is built after the first frame, and this script need not drag it in
const SCREEN_MODEL_PATH: String = "res://scripts/integration/screen_model.gd"
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const FrameRings = preload("res://ui/frame_rings.gd")
const Gestures = preload("res://ui/gestures.gd")
## Face canvases are built only after a face is opened or the cube turns.
const FACE_SCRIPTS: Dictionary = {
	2: "res://ui/faces/face_live.gd", 3: "res://ui/faces/face_teach.gd",
	4: "res://ui/faces/face_learn.gd", 5: "res://ui/faces/face_connect.gd",
	6: "res://ui/faces/face_share.gd", 7: "res://ui/faces/face_reflect.gd",
}
const CoreFace = preload("res://ui/faces/face_hexy.gd")
## (gd2) The sense card over the scene on 03 / 04 (scripts/integration/model/sense.gd).
## (gd6) loaded and made on the first card shown, never on the first frame (test_boot_weight)
const SENSE_CARD_PATH: String = "res://ui/sense_card.gd"
## (gd6 connect) the compatibility rows under Connect's disc (the radar stays alone in it)
const CONNECT_ROWS_PATH: String = "res://ui/connect_rows.gd"
const Cube3D = preload("res://ui/cube3d.gd")
## (b205) loaded on first layout, off the first frame's closure (test_boot_weight)
const HEX_RING_PATH: String = "res://ui/hex_ring.gd"
func _hex_ring() -> GDScript:
	return load(HEX_RING_PATH)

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
## (cb1) The six faces' ring, in the owner's order: Live, Connect, Teach, Learn, Share, Reflect.
const FACE_RING: Array[int] = Spine.FACE_RING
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
## (gd2) The sense card: over everything of the scene while open; it takes every tap
## (outside its panel a tap closes it).
var sense_card: Control = null
var connect_rows: Control = null
## (cl1) The creature's share of the disc's radius: Connect (and 01) 0.35.
const CREATURE_CONNECT: float = 0.35
## (gd6 live cleanup) On Live the skeleton owns the disc and Hexy rides its chest: the same
## size as on Connect (one Hexy), moved by creature_offset (live_glass.gd sets it each frame).
const CREATURE_LIVE: float = 0.35
var creature_offset: Vector2 = Vector2.ZERO
## (cb1) The last face (02..07) that was open: where IN goes.
var last_face: int = FIRST_FACE
## (cr1) The side face (SIDE_FACES) last in front: where Live up / Reflect down return.
var last_side: int = FIRST_FACE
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
## (cl2) The real cube (ui/cube3d.gd): the six faces' canvases on a Node3D cube.
var cube3d: SubViewport = null
## The turn the finger holds: {dir} while a drag turns the cube.
var _hold: Dictionary = {}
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
	# (b174, owner: "Hexy is invisible") drawn above the cube, its faces and Connect's rows
	creature_layer.z_index = 4
	add_child(creature_layer)
	face_ring_layer = Control.new()
	face_ring_layer.name = "FaceRing"
	face_ring_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face_ring_layer.draw.connect(_draw_face_ring)
	add_child(face_ring_layer)
	# (b205a2, A22 fps) the shell's ring on its own layer: redrawn only when it changes
	ring_layer = Control.new()
	ring_layer.name = "HexRing"
	ring_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring_layer.draw.connect(_draw_hex_ring)
	add_child(ring_layer)
	cube3d = Cube3D.new()
	add_child(cube3d)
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


## (b173, owner go 2026-11-20) THE YIN-YANG LAYOUT: "the cube must fill the maximum screen
## size on center, hexy must coil around the cube following a toroidal pathway as a yin yang
## from the pure yang to the pure yin passing through the cube doing the S movement:
## [circle(yin)] moon / [cube] / [circle(yang)] sun/earth". No half/half split: the cube's disc
## sits at the scene's centre, as large as the width allows; the Moon's circle in the room above
## it (pure yin), the Sun/Earth's below (pure yang); Hexy rides a figure-eight through the cube's
## centre, one loop round each circle. `hexy_band` is kept (empty) for older callers.
var hexy_band: Rect2 = Rect2()
## (b205 A2) The ring's outer circle (the old disc): the Moon and the Sun keep their places.
var shell_r: float = 0.0


static func hexy_band_h(_sz: Vector2, _uu: float = 1.0) -> float:
	return 0.0


## (b173) Connect's clocks fold into the Moon and Sun circles: no strip any more.
func clock_strip_h() -> float:
	return 0.0


func layout_scene() -> void:
	for l: Control in [rings_layer, content_layer, creature_layer, face_ring_layer, ring_layer]:
		l.position = Vector2.ZERO
		l.size = size
	hexy_band = Rect2()
	centre = size / 2.0
	# (b205 A2, mock v7) the shell: the ring of 42 cells fills the old disc; the cube's disc
	# is what the ring leaves inside it
	shell_r = Style.disc_radius(size, u)
	inner = _hex_ring().disc_for(shell_r, Style.STRUT * u)
	content = face_square(int(model.get("state")) if model != null else 1)


## (b173) The room above (and below) the cube's disc, px.
func sky_gap() -> float:
	return maxf(0.0, size.y / 2.0 - maxf(inner, shell_r))


## (b173) The Moon's and the Sun/Earth's circles: {c, r} in this control's px (r 0: no room).
func sky_r() -> float:
	return clampf(sky_gap() / 2.0 - Style.DISC_MARGIN * u * 0.5, 0.0, size.x * 0.3)


func moon_circle() -> Dictionary:
	return {"c": centre - Vector2(0.0, maxf(inner, shell_r) + sky_gap() / 2.0), "r": sky_r()}


func sun_circle() -> Dictionary:
	return {"c": centre + Vector2(0.0, maxf(inner, shell_r) + sky_gap() / 2.0), "r": sky_r()}


## (b173) THE S PATH: a vertical figure-eight (Gerono's lemniscate) through the cube's centre,
## p(t) = c + (W sin 2t, -L sin t): t = pi/2 the yin tip past the Moon, t = 0 and pi the
## crossing at the cube's centre, t = 3 pi/2 the yang tip past the Sun. L reaches past each
## circle's far rim; W wide enough that each loop rings its circle.
static func eight_point(t: float, c: Vector2, w: float, l: float) -> Vector2:
	return c + Vector2(w * sin(2.0 * t), -l * sin(t))


func eight_wl() -> Vector2:
	var reach: float = maxf(inner, shell_r) + sky_gap() / 2.0 + sky_r() * 1.05
	var l: float = minf(reach, size.y / 2.0 - hexy_r() * 0.2)
	var w: float = minf(size.x / 2.0 - hexy_r() * 0.2, maxf(maxf(inner, shell_r) * 0.8, sky_r() * 1.6))
	return Vector2(maxf(w, 0.0), maxf(l, 0.0))


func path_point(t: float) -> Vector2:
	var wl: Vector2 = eight_wl()
	return eight_point(t, centre, wl.x, wl.y)


## Triple-Loop Caduceus Pathfinder (Moon CCW -> X_top saddle -> Cube Right Bezel CW ->
## X_bot saddle -> Sun CCW -> X_bot saddle -> Cube Left Bezel CW -> X_top saddle -> Moon CCW):
## Cached & sampled by UNIFORM ARC-LENGTH (zero per-frame allocation, constant silky velocity
## across both Moon/Sun circles and the larger Cube bezel rim, never blocking the Cube face!).
var _cad_key: Vector3 = Vector3.ZERO
var _cad_lut: PackedVector2Array = PackedVector2Array()
var _cad_cum: PackedFloat32Array = PackedFloat32Array()
var _cad_total: float = 0.0


func _ensure_caduceus_lut() -> void:
	var key := Vector3(size.x, size.y, inner)
	if key.is_equal_approx(_cad_key) and _cad_lut.size() >= 96:
		return
	_cad_key = key
	var mc: Dictionary = moon_circle()
	var sc: Dictionary = sun_circle()
	var pad: float = maxf(10.0, size.x * 0.032)
	var x_c: float = centre.x
	var y_c: float = centre.y
	var y_m: float = Vector2(mc.c).y
	var y_s: float = Vector2(sc.c).y
	var r_m: float = clampf(float(mc.r) * 1.28, 12.0, minf(y_m - pad, size.x * 0.42))
	var r_s: float = clampf(float(sc.r) * 1.28, 12.0, minf(size.y - y_s - pad, size.x * 0.42))
	var r_c: float = minf(maxf(inner, shell_r) * 1.03, size.x * 0.5 - pad)
	var y_xtop: float = (y_m + r_m * 0.78 + y_c - r_c * 0.96) * 0.5
	var y_xbot: float = (y_c + r_c * 0.96 + y_s - r_s * 0.78) * 0.5
	var pts: Array[Vector2] = [
		Vector2(x_c, y_m - r_m),
		Vector2(x_c - r_m * 0.96, y_m - r_m * 0.28),
		Vector2(x_c - r_m * 0.76, y_m + r_m * 0.65),
		Vector2(x_c, y_xtop),
		Vector2(x_c + r_c * 0.469, y_c - r_c * 0.883),
		Vector2(x_c + r_c * 0.857, y_c - r_c * 0.515),
		Vector2(x_c + r_c, y_c),
		Vector2(x_c + r_c * 0.857, y_c + r_c * 0.515),
		Vector2(x_c + r_c * 0.469, y_c + r_c * 0.883),
		Vector2(x_c, y_xbot),
		Vector2(x_c - r_s * 0.76, y_s - r_s * 0.65),
		Vector2(x_c - r_s * 0.96, y_s + r_s * 0.28),
		Vector2(x_c, y_s + r_s),
		Vector2(x_c + r_s * 0.96, y_s + r_s * 0.28),
		Vector2(x_c + r_s * 0.76, y_s - r_s * 0.65),
		Vector2(x_c, y_xbot),
		Vector2(x_c - r_c * 0.469, y_c + r_c * 0.883),
		Vector2(x_c - r_c * 0.857, y_c + r_c * 0.515),
		Vector2(x_c - r_c, y_c),
		Vector2(x_c - r_c * 0.857, y_c - r_c * 0.515),
		Vector2(x_c - r_c * 0.469, y_c - r_c * 0.883),
		Vector2(x_c, y_xtop),
		Vector2(x_c + r_m * 0.76, y_m + r_m * 0.65),
		Vector2(x_c + r_m * 0.96, y_m - r_m * 0.28),
	]
	const SAMPLES: int = 192
	_cad_lut.resize(SAMPLES + 1)
	_cad_cum.resize(SAMPLES + 1)
	var n: int = pts.size()
	var total: float = 0.0
	for k in range(SAMPLES + 1):
		var frac: float = float(k % SAMPLES) / float(SAMPLES)
		var sf: float = frac * float(n)
		var i1: int = int(floor(sf)) % n
		var i0: int = (i1 - 1 + n) % n
		var i2: int = (i1 + 1) % n
		var i3: int = (i1 + 2) % n
		var s: float = sf - floor(sf)
		var s2: float = s * s
		var s3: float = s2 * s
		var p0: Vector2 = pts[i0]
		var p1: Vector2 = pts[i1]
		var p2: Vector2 = pts[i2]
		var p3: Vector2 = pts[i3]
		var q: Vector2 = 0.5 * ((2.0 * p1) + (-p0 + p2) * s + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * s2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * s3)
		_cad_lut[k] = q
		if k > 0:
			total += q.distance_to(_cad_lut[k - 1])
		_cad_cum[k] = total
	_cad_total = maxf(total, 1.0)


func caduceus_point(t: float) -> Vector2:
	_ensure_caduceus_lut()
	var frac: float = fposmod((t - PI * 0.5) / TAU, 1.0)
	var want_d: float = frac * _cad_total
	var lo: int = 0
	var hi: int = _cad_cum.size() - 1
	while lo < hi - 1:
		var mid: int = (lo + hi) >> 1
		if _cad_cum[mid] < want_d:
			lo = mid
		else:
			hi = mid
	var span: float = maxf(_cad_cum[hi] - _cad_cum[lo], 1e-6)
	var f: float = clampf((want_d - _cad_cum[lo]) / span, 0.0, 1.0)
	return _cad_lut[lo].lerp(_cad_lut[hi], f)


## (b173) Where Hexy sits on the S: the yang-line count n of the hexagram now (tick.rhythm.hex,
## rhythm_lines) walks it from the pure yin (n 0, the Moon's tip) through the cube's centre
## (n 3) to the pure yang (n 6, the Sun's tip): t = pi/2 + pi n / 6. Resting keeps it in the
## yin loop (n at most 2), active / finding in the yang loop (n at least 4).
const YIN_STATES: PackedStringArray = ["resting"]
const YANG_STATES: PackedStringArray = ["finding", "thinking"]
static func eight_t(yang: int, state: String) -> float:
	var n: int = clampi(yang, 0, 6)
	if state in YIN_STATES:
		n = mini(n, 2)
	elif state in YANG_STATES:
		n = maxi(n, 4)
	return PI / 2.0 + PI * float(n) / 6.0


func yang_count() -> int:
	var tk: Variant = model.get("tick") if model != null else null
	var r: Variant = (tk as Dictionary).get("rhythm") if tk is Dictionary else null
	var hx: Variant = (r as Dictionary).get("hex") if r is Dictionary else null
	if not (hx is int or hx is float):
		return 3
	var n: int = 0
	for i in range(6):
		n += (int(hx) >> i) & 1
	return n


func hexy_state() -> String:
	if creature_stage == null or not ("mascot" in creature_stage):
		return "idle"
	var m: Variant = creature_stage.get("mascot")
	return String(m.get("state")) if m != null else "idle"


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
		# (cl2) the face in front now; (cr1) the face a quarter brings in is built when the cube
		# moves (_dress: the first frame never waits for six canvases, coordinator 2026-10-08).
		face = _build(face_of(st))
		face_state = face_of(st)
		if st != 1:
			last_face = st
		if face_state in SIDE_FACES:
			last_side = face_state
		# A jump from elsewhere (a chip, a key, the wake) turns the cube to it at once.
		if int(cube3d.call("target_face")) != face_state:
			_hold = {}
			cube3d.call("rest_on", face_state)
		# While it turns, the faces it is dressed with are redrawn for the model now.
		if cube_moving():
			for f: int in (cube3d.get("skin") as Dictionary).values():
				if _hosts.has(f):
					_build(f)
	var sq: Rect2 = face_square(5)
	var k: float = canvas_scale()
	cube3d.size = Vector2i(maxi(2, int(ceil(sq.size.x * k))), maxi(2, int(ceil(sq.size.y * k))))
	core_view = model.call("face_view", 1)
	core_face.position = face_square(1).position
	core_face.size = face_square(1).size
	core_face.set("hour_px", px("hours"))
	core_face.call("show_view", core_view, u)
	core_face.visible = false  # (cut1) home is the radar (05): the old core face is not drawn
	_show_card()
	_show_rows()
	_sync_creature()
	animate(now)


## (gd2) The sense card as the model has it now: on 03 / 04 at rest, never in 08.
func _show_card() -> void:
	var st: int = int(model.get("state"))
	var v: Dictionary = {}
	if (st == 3 or st == 4) and not bool(model.get("config_mode")) and model.has_method("sense_card_view"):
		v = model.call("sense_card_view")
	if sense_card == null:
		if v.is_empty():
			return
		sense_card = (load(SENSE_CARD_PATH) as GDScript).new()
		sense_card.name = "SenseCard"
		add_child(sense_card)
	sense_card.position = Vector2.ZERO
	sense_card.size = size
	var tp: Dictionary = title_plan()
	sense_card.set("top_min", Vector2(tp["at"]).y + float(tp["size"]) if not tp.is_empty() else 0.0)
	sense_card.call("show_card", v, u)


## (gd6 connect) The compatibility rows: on 05 at rest (no person card open), under the disc.
func _show_rows() -> void:
	var st: int = int(model.get("state"))
	var v: Dictionary = {}
	# (gd6 fix) always under Connect's disc (01 rests on it too): hollow rows, never hidden
	if face_of(st) == 5 and not card_open():
		v = model.call("face_view", 5)
	if connect_rows == null:
		if v.is_empty():
			return
		connect_rows = (load(CONNECT_ROWS_PATH) as GDScript).new()
		connect_rows.name = "ConnectRows"
		add_child(connect_rows)
	connect_rows.position = Vector2.ZERO
	connect_rows.size = size
	connect_rows.set("band_top", centre.y + inner)
	connect_rows.set("hexy_bottom", 0.0)
	connect_rows.set("strip", Rect2())
	var mc: Dictionary = moon_circle()
	var sc: Dictionary = sun_circle()
	connect_rows.set("sky_moon", Vector3(Vector2(mc.c).x, Vector2(mc.c).y, float(mc.r)))
	connect_rows.set("sky_sun", Vector3(Vector2(sc.c).x, Vector2(sc.c).y, float(sc.r)))
	connect_rows.set("disc_c", centre)
	connect_rows.set("disc_r", inner)
	# (b175) its clocks are folded into the bodies' rings (sky_rings.gd): not drawn, taps kept
	connect_rows.visible = false
	connect_rows.set_meta("live", not v.is_empty())
	connect_rows.call("show_view", v, u)


## (gd6 connect) The rows' action under p ({} none or hidden).
func rows_action_at(p: Vector2) -> Dictionary:
	if connect_rows == null or not bool(connect_rows.get_meta("live", false)) or in_face(p):
		return {}
	return connect_rows.call("hit_at", p)


## (gd2) The sense card is open (it owns the scene's taps).
func card_open() -> bool:
	return sense_card != null and sense_card.visible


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
		var f: Control = (load(String(FACE_SCRIPTS[st])) as Script).new() as Control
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
	_ring_redraw_if_changed()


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
		var f: float = float(_spring["from"]) * (1.0 - load(SCREEN_MODEL_PATH).cubic_bezier(t, 0.3, 0.7, 0.3, 1.0))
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
	if card_open():
		return sense_card.call("hit_rect_at", p) if sense_card.call("on_panel", p) else Rect2()
	if not rows_action_at(p).is_empty():
		return connect_rows.call("hit_rect_at", p)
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
## at its centre as the brain's vector equilibrium glyph; Live is one swipe right.
static func face_of(st: int) -> int:
	return 5 if st == 1 else st


## (cb1) The face `by` steps along the ring from face `st` (+1 next, -1 before);
## (cr1) 01 is Connect's place; from 08: +1 the ring's last face, -1 its first.
static func ring_step(st: int, by: int) -> int:
	var i: int = FACE_RING.find(face_of(st))
	if i < 0:
		return FACE_RING[FACE_RING.size() - 1] if by > 0 else FACE_RING[0]
	return FACE_RING[posmod(i + by, FACE_RING.size())]


## (cr1) The side faces round the cube's middle, in the order a swipe left meets them.
const SIDE_FACES: Array[int] = [5, 3, 4, 6]


## (cr1) The face a swipe `dir` brings in from state `st` (`side`: the side face last
## shown): left / right one step along the ring; down Live, up Reflect from a side
## face; from Live up (from Reflect down) back to `side`, the other way across from it.
static func target_of(st: int, dir: String, side: int = FIRST_FACE) -> int:
	var f: int = face_of(st)
	if dir == "left" or dir == "right":
		return ring_step(st, 1 if dir == "left" else -1)
	var i: int = maxi(0, SIDE_FACES.find(side))
	var back: int = SIDE_FACES[(i + 2) % SIDE_FACES.size()]
	if f == 2:
		return side if dir == "up" else back
	if f == 7:
		return side if dir == "down" else back
	return 2 if dir == "down" else 7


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
	# (b173) Hexy never captures the cube's taps: inside the disc the face answers.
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
	# (gd6 teach grid) on 03 a pinch either way zooms the face's grid.
	gestures.set("pinch_allowed", PackedStringArray(["out"] if st == 1 else (["in"] if st == 8 else (["in", "out"] if st == 3 else []))))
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
			if face != null and face.has_method("zoom_step") and int(model.get("state")) == 3 and not card_open():
				if bool(face.call("zoom_step", String(r["dir"]))):
					_redraw_face()
					return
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
		if not _holding:
			_hold_from_ms = -1
	var mode: String = String(_press.get("mode", "turn"))
	# The face had the start already (it took the drag by answering it).
	if mode == "pan" and phase != "start":
		_pan(r)
	# (cl2) the cube turns with the finger, about the axis the drag locked to.
	if mode == "turn" and int(model.get("state")) != 8:
		var d: Vector2 = r["delta"]
		var dir: String = _dir_of(d, String(r.get("axis", "")))
		if phase == "start" or phase == "move":
			if bool(cube3d.call("busy")):
				cube3d.call("step", Clock.now_ms() + 100000)
			if dir != "" and _turnable(r):
				if String(_hold.get("dir", "")) != dir:
					_dress(dir)
				_hold = {"dir": dir}
				cube3d.call("hold", dir, absf(d.x if dir in ["left", "right"] else d.y) / maxf(1.0, 2.0 * inner))
				animate(Clock.now_ms())
		elif not _hold.is_empty():
			cube3d.call("release", String(_hold["dir"]), false, Clock.now_ms())
			_hold = {}
			set_process(true)
	if phase == "end" or phase == "cancel":
		_press = {}


## (cl2) The way a drag of `d` locked to `axis` turns the cube: "left" | "right" | "up" | "down".
static func _dir_of(d: Vector2, axis: String) -> String:
	if axis == "x" or (axis == "" and absf(d.x) > absf(d.y)):
		return "left" if d.x < 0.0 else "right"
	if axis == "y" or axis == "":
		return "up" if d.y < 0.0 else "down"
	return ""


## (cl1, gate 1 on the Fold 4) a horizontal drag from the screen's side edge is the system's
## back gesture, not the cube's.
func _turnable(r: Dictionary) -> bool:
	var o: Vector2 = r.get("origin", r["pos"])
	var d: Vector2 = r["delta"]
	if absf(d.x) > absf(d.y):
		var gx: float = get_global_transform_with_canvas().origin.x + o.x if is_inside_tree() else o.x
		var vw: float = get_viewport_rect().size.x if is_inside_tree() else size.x
		if gx < SYSTEM_EDGE_DP * u or gx > vw - SYSTEM_EDGE_DP * u:
			return false
	return true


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
			_cube_swipe(r)


## (cl2) A swipe the cube's: a quarter turn the way the finger went, completed in ~250 ms;
## the face it brings to the front becomes the state when the turn lands (_process).
func _cube_swipe(r: Dictionary) -> void:
	var st: int = int(model.get("state"))
	var d: Vector2 = r["delta"]
	# A flick while the last quarter still runs lands it at once and turns on from there.
	if bool(cube3d.call("busy")):
		cube3d.call("step", Clock.now_ms() + 100000)
	if st == 8 or not _turnable(r):
		if not _hold.is_empty():
			cube3d.call("release", String(_hold["dir"]), false, Clock.now_ms())
			_hold = {}
			set_process(true)
		return
	var dir: String = _dir_of(d, String(r.get("axis", "")))
	# The state follows at the release (the face that will face the camera takes the taps);
	# the cube draws the rest of the quarter. (cr1) The face is the ring's, not the side's.
	var to: int = target_of(st, dir, last_side)
	if not _hold.is_empty() and String(_hold["dir"]) == dir:
		cube3d.call("release", dir, true, Clock.now_ms())
	else:
		_dress(dir)
		cube3d.call("turn", dir, Clock.now_ms())
	_hold = {}
	_emit("cube", 1 if to == 5 else to)
	set_process(true)
	animate(Clock.now_ms())


## (cl2) Lands the cube's turn: true when a quarter completed and the state followed it.
func cube_step(now: int) -> bool:
	if not bool(cube3d.call("step", now)):
		return false
	var f: int = int(cube3d.call("front"))
	if face_of(int(model.get("state"))) != f:
		_emit("cube", 1 if f == 5 else f)
	return true


## (cr1) The cube dressed for a quarter `dir` from rest: the face in front on the front
## side, the face the swipe brings in (target_of) on the side the quarter turns in, each
## built for the model now. Only these two sides are seen during a quarter.
func _dress(dir: String) -> void:
	if model == null:
		return
	var st: int = int(model.get("state"))
	var cur: int = face_of(st)
	_build(cur)
	cube3d.call("dress", 5, cur, (_hosts[cur]["vp"] as SubViewport).get_texture())
	if dir == "":
		return
	var to: int = target_of(st, dir, last_side)
	_build(to)
	cube3d.call("dress", Cube3D.side_in(dir), to, (_hosts[to]["vp"] as SubViewport).get_texture())


## (cl2) The cube is turning (a drag holds it or a turn runs).
func cube_moving() -> bool:
	return not _hold.is_empty() or bool(cube3d.call("busy"))


## (cl2) The wake: Connect at the front, upright.
func rest_cube() -> void:
	_hold = {}
	cube3d.call("rest")


func _process(_dt: float) -> void:
	var now: int = Clock.now_ms()
	if hexy_moving():
		path_step(_dt)
		_send_target()
		creature_layer.queue_redraw()
	cube_step(now)
	cube3d.render_target_update_mode = SubViewport.UPDATE_ALWAYS if cube_moving() else SubViewport.UPDATE_DISABLED
	animate(now)
	hold_step(now)
	if _spring.is_empty() and _follow.is_empty() and not cube_moving() and _hold_from_ms < 0 and not hexy_moving():
		set_process(false)


## Where a drag from r.origin goes: the face's own (pan / ignore / scroll) or the cube's turn.
func _mode_at(r: Dictionary) -> String:
	var o: Vector2 = r.get("origin", r["pos"])
	var st: int = int(model.get("state"))
	if card_open():
		return "turn"  # (gd2) a drag on the card turns the cube as anywhere (the card closes off its face)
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


## (owner 2026-11-14) ONE SHOT BUTTON: a press on Share's shot cell held HOLD_MS is a
## hold (a video while held, its release the stop); shorter, a tap (a photo) as before.
const HOLD_MS: int = 350
var _hold_from_ms: int = -1
var _holding: bool = false
var _swallow_tap: bool = false


## "hold" for a press kept down HOLD_MS or longer, else "tap".
static func press_kind(held_ms: int) -> String:
	return "hold" if held_ms >= HOLD_MS else "tap"


## The Share shot cell's action.
static func is_shot_cell(a: Variant) -> bool:
	return a is Dictionary and String((a as Dictionary).get("do", "")) == "activity_door" and String((a as Dictionary).get("act", "")) == "shot"


## Called every frame while the shot cell is pressed (and by a test): the hold starts
## once the press has lasted HOLD_MS without moving.
func hold_step(now: int) -> void:
	if _hold_from_ms < 0 or _holding:
		return
	if press_kind(now - _hold_from_ms) == "hold":
		_holding = true
		_emit("face", {"do": "shot_hold", "phase": "start"})


## The press let go: a running hold ends, and its release is not a tap.
func hold_release() -> void:
	if _holding:
		_emit("face", {"do": "shot_hold", "phase": "end"})
		_swallow_tap = true
	_holding = false
	_hold_from_ms = -1


## (ly1) The handle a press landed on: a tap released off it cancels.
var press_rect: Rect2 = Rect2()
var _press_key: Variant = null
var _press_known: bool = false


## (ly1) Which handle is under p, by identity (a seat, a link, a face's action):
## a ring band's touch square follows the finger, so taps compare this, not rects.
func handle_key_at(p: Vector2) -> Variant:
	if card_open():
		var ca: Dictionary = sense_card.call("hit_at", p) if sense_card.call("on_panel", p) else {}
		return ["card", ca] if sense_card.call("on_panel", p) else ["card_out"]
	if creature_stage != null and creature_stage.has_method("is_casting") and bool(creature_stage.call("is_casting")):
		return ["hexy_cast"]
	var s: int = seat_at(p)
	if s >= 0:
		return ["seat", s]
	var l: int = link_at(p)
	if l >= 0:
		return ["link", l]
	var ra: Dictionary = rows_action_at(p)
	if not ra.is_empty():
		return ["face", ra]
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
		_swallow_tap = false
		_holding = false
		var on_shot: bool = _press_key is Array and (_press_key as Array).size() == 2 and String((_press_key as Array)[0]) == "face" and is_shot_cell((_press_key as Array)[1])
		_hold_from_ms = Clock.now_ms() if on_shot else -1
		if on_shot:
			set_process(true)
		return
	var up: bool = (event is InputEventMouseButton and not (event as InputEventMouseButton).pressed and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT) or (event is InputEventScreenTouch and not (event as InputEventScreenTouch).pressed and (event as InputEventScreenTouch).index == 0)
	if up:
		hold_release()


## A tap (see the header).
func tap(p: Vector2) -> void:
	if model == null or bool(model.get("config_mode")):
		return
	# (ly1) Released off the handle it was pressed on (or onto one from outside): nothing.
	# A direct call (no press seen) taps as before.
	var known: bool = _press_known
	_press_known = false
	if _swallow_tap:
		_swallow_tap = false
		return
	if known and handle_key_at(p) != _press_key:
		return
	# (gd2) the sense card open: its panel's handles, or outside it, back to the honeycomb.
	if card_open():
		if sense_card.call("on_panel", p):
			var ca: Dictionary = sense_card.call("hit_at", p)
			if not ca.is_empty():
				_emit("face", ca)
		else:
			_emit("face", {"do": "sense_close", "outside": true})
		return
	# (b190, b189 A22: the casting coil swallowed the taps on Teach's cells) while Hexy casts, a
	# face's cell still takes its tap; only a tap on Hexy's own body goes to the cast
	if creature_stage != null and creature_stage.has_method("is_casting") and bool(creature_stage.call("is_casting")):
		# a tap on Hexy's own body throws a line (the owner's cast: tap Hexy); anywhere else a
		# face's cell takes it
		if not creature_stage.has_method("hit_hexy") or bool(creature_stage.call("hit_hexy", p, size)):
			creature_stage.call("cast_tap", p, size)
			return
		if in_face(p) and not face_action_at(p).is_empty():
			_emit("face", face_action_at(p))
			return
	# (b201, b200 A22: six taps on Hexy in Reflect each opened a need, no cast) a tap on Hexy's
	# own body goes to the cast, on every face; (b202, owner) a face's cell comes first: where
	# Hexy lies over a cell, the cell takes the tap
	if creature_stage != null and creature_stage.has_method("hit_hexy") and bool(creature_stage.call("hit_hexy", p, size)) 			and tile_at(p) < 0 and (not in_face(p) or face_action_at(p).is_empty()) and rows_action_at(p).is_empty():
		creature_stage.call("cast_tap", p, size)
		return
	var st: int = int(model.get("state"))
	var rc: int = ring_cell_at(p)
	if rc >= 0:
		var cells: Array = ring_cells()
		if rc < cells.size():
			_emit("face", {"do": "ring_cell", "id": String((cells[rc] as Dictionary).get("id", "")), "i": rc})
		return
	var tf: int = tile_at(p)
	if tf >= 0:
		if tf != face_of(st):
			cube3d.call("rest_on", tf)
			_emit("cube", tf)
		return
	var s: int = seat_at(p)
	if s >= 0:
		_emit("seat", s)
		return
	var l: int = link_at(p)
	if l >= 0:
		_emit("link", l)
		return
	var ra: Dictionary = rows_action_at(p)
	if not ra.is_empty():
		_emit("face", ra)
		return
	# (b185) Hexy's live carriers first (the dragon moves; the rect below is only a fallback)
	if not in_face(p) and creature_stage != null and creature_stage.has_method("hit_hexy") and bool(creature_stage.call("hit_hexy", p, size)):
		creature_stage.call("cast_tap", p, size)
		return
	# (b173) Hexy on its S path, outside the cube's disc: clicking Hexy enters Casting Mandala!
	if not in_face(p) and hexy_rect().has_point(p) and p.distance_to(hexy_rect().get_center()) <= hexy_rect().size.x / 2.0:
		if creature_stage != null and creature_stage.has_method("cast_tap"):
			creature_stage.call("cast_tap", p, size)
		elif creature_stage != null and creature_stage.has_method("ball_tap"):
			var hr: Rect2 = hexy_rect()
			creature_stage.call("ball_tap", p - hr.position, hr.size)
		return
	if not in_face(p) and creature_stage != null and creature_stage.has_method("hit_hexy") and bool(creature_stage.call("hit_hexy", p, size)):
		creature_stage.call("cast_tap", p, size)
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
## of the disc at the radar's centre; (gd6 build 172) Live like every other face, else 0.
## (gd7) Every other face: Hexy in its band on top, above the cube.
## (gd6, phone build 172: "Hexy missing on Live, the skeleton fills its top half") Live is no
## exception now: Hexy sits in its band on top like on every page, the skeleton below it.
func creature_radius(st: int) -> float:
	if st < 1 or st > 7:
		return 0.0
	return hexy_r() * growth_scale()


## (b175, owner: "growth shows as Hexy's overall SIZE") tick.growth.phase 1 (egg) .. 6 (auto):
## 0.8 of the full size at the egg, the full size at the last phase; no phase: full.
func growth_scale() -> float:
	var tk: Variant = model.get("tick") if model != null else null
	var g: Variant = (tk as Dictionary).get("growth") if tk is Dictionary else null
	var p: Variant = (g as Dictionary).get("phase") if g is Dictionary else null
	if not (p is int or p is float):
		return 1.0
	return 0.8 + 0.2 * clampf((float(p) - 1.0) / 5.0, 0.0, 1.0)


## (b174, owner: "a size where it reads") Hexy's radius: half the room above the cube, between
## 0.2 and 0.28 of the width.
func hexy_r() -> float:
	if size.x <= 0.0:
		return 0.0
	# (b175, Fold screenshot: the lóng a small curl) the lóng's orbit box is wide: its disc larger
	return clampf(sky_gap() * 0.8, size.x * 0.3, size.x * 0.42)


## (b174, owner: "Hexy isn't hovering between the Moon and the Sun yet") HEXY DRIFTS ON THE S:
## its parameter t walks the whole figure-eight (t 0..pi the Moon's loop, pi..2 pi the Sun's),
## never stopping, slowest at its rest point eight_t(yang count, state): there it lingers.
## Speed (rad/s) = DRIFT_W * (DRIFT_MIN + (1 - DRIFT_MIN) * (1 - cos(t - rest)) / 2).
## (b178) a lap of the eight in about 23 s: 2 pi / (W sqrt(MIN)); never near still.
const DRIFT_W: float = 0.5
const DRIFT_MIN: float = 0.3
var _path_t: float = NAN


func rest_t() -> float:
	# (b175) on Reflect a cast leads Hexy: it rests where the cast's figure's yang count puts it
	var cf: Variant = _cast_now()
	if cf is Dictionary and ((cf as Dictionary).get("figure") is int or (cf as Dictionary).get("figure") is float):
		var n: int = 0
		for i in range(6):
			n += (int(cf["figure"]) >> i) & 1
		return eight_t(n, hexy_state())
	return eight_t(yang_count(), hexy_state())


## (b175) The divination cast, on Reflect only (owner: no other page shows it); null elsewhere.
func _cast_now() -> Variant:
	if model == null or int(model.get("state")) != 7:
		return null
	var tk: Variant = model.get("tick")
	var c: Variant = (tk as Dictionary).get("cast") if tk is Dictionary else null
	return c if c is Dictionary else null


func hexy_t() -> float:
	return rest_t() if is_nan(_path_t) else _path_t


static func drift_speed(t: float, rest: float) -> float:
	return DRIFT_W * (DRIFT_MIN + (1.0 - DRIFT_MIN) * (1.0 - cos(t - rest)) * 0.5)


func path_step(dt: float) -> void:
	var rest: float = rest_t()
	var t: float = rest if is_nan(_path_t) else _path_t
	# (b178, A22: frames of 100 to 1200 ms while the ring ticks) the real time passes, capped at
	# half a second, so Hexy keeps its lap time on a slow phone instead of nearly stopping
	_path_t = fposmod(t + drift_speed(t, rest) * clampf(dt, 0.0, 0.5), TAU)


func hexy_moving() -> bool:
	return model != null and creature_stage != null and hexy_r() > 0.0 and not bool(model.get("config_mode"))


## (b173) Where the stage renders Hexy: its point on the S path now (b174: drifting).
func creature_centre(_st: int) -> Vector2:
	return path_point(hexy_t())


func fs_room() -> float:
	return float(Style.type_px(Style.SMALL, u)) * 1.8


## (cl1) The creature now: its radius and opacity, faded with the turn (out: 1 - frac,
## in: frac), with the slide (1 - |offset| / disc) and on entering a state.
func creature_now() -> Dictionary:
	if model == null:
		return {"r": 0.0, "a": 0.0}
	var st: int = int(model.get("state"))
	var tv: Dictionary = turn_now()
	if not tv.is_empty() and not cube_moving():
		var ro: float = creature_radius(int(tv.get("out", 0)))
		var ri: float = creature_radius(int(tv.get("inc", 0)))
		var f: float = float(tv["frac"])
		# (gd7) between two faces with Hexy on top it stays put, fully drawn
		if ro > 0.0 and ri > 0.0:
			return {"r": creature_radius(st), "a": 1.0}
		return {"r": ri if f >= 0.5 else ro, "a": absf(1.0 - 2.0 * f) if (f >= 0.5 and ri > 0.0) or (f < 0.5 and ro > 0.0) else 0.0}
	var r: float = creature_radius(st)
	var a: float = 1.0 if r > 0.0 else 0.0
	return {"r": r, "a": a}


## (b179) The head leads a little ahead on the Triple-Loop Caduceus path; the stage steers to it
## while respecting the Cube's circular keep-out disc so Hexy never blocks the Cube face.
const HEAD_LEAD: float = 0.22
func _send_target() -> void:
	if creature_stage != null and creature_stage.has_method("set_body_len"):
		creature_stage.call("set_body_len", hexy_len())
	if _send_live_target():
		return
	if creature_stage != null and creature_stage.has_method("set_cube_keepout"):
		creature_stage.call("set_cube_keepout", centre, hexy_keep_r())
	if creature_stage != null and creature_stage.has_method("set_target"):
		creature_stage.call("set_target", caduceus_point(hexy_t() + HEAD_LEAD))


func _draw_creature() -> void:
	if model == null or bool(model.get("config_mode")) or creature_stage == null:
		return
	var cn: Dictionary = creature_now()
	if float(cn["r"]) <= 0.0 or float(cn["a"]) <= 0.0:
		return
	var tex: Texture2D = creature_stage.get_texture()
	if creature_stage.has_method("show_scene"):
		# (b179) the whole scene's render over the cube (z_index 4), Hexy wherever it swims
		creature_layer.draw_texture_rect(tex, Rect2(Vector2.ZERO, size), false, Color(Style.TINT, float(cn["a"])))
		return
	var pts: PackedVector2Array = PackedVector2Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	# (gd6) the stage renders the ball at the centre; on Live it is drawn at the chest
	var st: int = int(model.get("state"))
	var off: Vector2 = Vector2.ZERO
	var cc: Vector2 = creature_centre(st)
	# (b174) the stage renders Hexy alone in its own square (_sync_creature): the disc maps onto it
	for i in range(DISC_ANGLES):
		var d: Vector2 = Vector2.from_angle(TAU * float(i) / DISC_ANGLES)
		pts.append(cc + d * float(cn["r"]) + off)
		uvs.append(d * 0.5 + Vector2(0.5, 0.5))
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
## (b176, owner "move the tiles to the top") THE PAGE ROW: the six page marks in one row at
## the top of the screen (no longer on the disc's bottom rim), the face in front BRIGHT; a tap
## on one turns the cube to that page. "c" stays relative to the disc's centre.
const TILE_GAP: float = 26.0
func tiles_y() -> float:
	return maxf(SYSTEM_EDGE_DP, Style.DISC_MARGIN * 0.5) * u + Style.STRUT * u * 2.0


func rim_marks() -> Array:
	var out: Array = []
	if model == null or bool(model.get("config_mode")) or inner <= 0.0:
		return out
	var cur: int = face_of(int(model.get("state")))
	var r: float = Style.STRUT * u * 1.3
	var n: int = FACE_RING.size()
	for i in range(n):
		var x: float = size.x / 2.0 + (float(i) - float(n - 1) / 2.0) * TILE_GAP * u
		out.append({"c": Vector2(x, tiles_y()) - centre, "r": r,
			"face": FACE_RING[i], "color": Style.BRIGHT if FACE_RING[i] == cur else Style.DIM})
	return out


## The page tile under p (its face), or -1.
func tile_at(p: Vector2) -> int:
	for m: Dictionary in rim_marks():
		if (centre + Vector2(m["c"])).distance_to(p) <= TILE_GAP * u / 2.0:
			return int(m["face"])
	return -1


## (b176, owner) THE SUN AND THE MOON LABELLED on Reflect: a small sun mark (a disc ring and
## eight rays) beside the Sun's circle and a crescent beside the Moon's, geometry only, in the
## rings' native line. [{kind sun|moon, c, r, w, color, pts (moon: the crescent's outline)}].
func body_glyphs() -> Array:
	if model == null or int(model.get("state")) != 7 or bool(model.get("config_mode")):
		return []
	var out: Array = []
	var gr: float = 6.0 * u
	var w: float = Style.LINE_W * u
	for b: Array in [["sun", sun_circle(), Kit.GOLD], ["moon", moon_circle(), Style.BRIGHT]]:
		var cr: Dictionary = b[1]
		if float(cr.r) <= 0.0:
			continue
		var c: Vector2 = Vector2(cr.c) + Vector2(float(cr.r) + gr * 3.0, -float(cr.r) * 0.7)
		var g: Dictionary = {"kind": b[0], "c": c, "r": gr, "w": w, "color": b[2]}
		if b[0] == "moon":
			# the crescent: the outer arc of the disc and the inner arc of a disc shifted right
			var pts: PackedVector2Array = PackedVector2Array()
			for k in range(17):
				pts.append(c + Vector2.from_angle(deg_to_rad(90.0 + 180.0 * float(k) / 16.0)) * gr * 1.6)
			var off: Vector2 = Vector2(gr * 0.9, 0.0)
			var rr: float = gr * 1.6 * 0.86
			var top: Vector2 = pts[pts.size() - 1]
			var bot: Vector2 = pts[0]
			for k in range(17):
				var t: float = float(k) / 16.0
				var a: float = lerp_angle((top - c - off).angle(), (bot - c - off).angle(), t)
				var q: Vector2 = c + off + Vector2.from_angle(a) * rr
				pts.append(q)
			pts.append(pts[0])
			g["pts"] = pts
		out.append(g)
	return out


## (b190, owner: "I didn't approve that ... Remove.") the cast handle beside the Sun is gone: a cast
## starts by tapping Hexy.


## (gd2) THE SCREEN'S NAME, small and quiet above the disc on every face (01 shows
## Connect's radar: Connect): {text, at (centre of the words), size}; {} in 08.
func title_plan() -> Dictionary:
	# (b205 A2, mock v7) the shell's ring holds the room above the disc: the face's name is the
	# menu cube's (top right) only
	if true:
		return {}
	if model == null or bool(model.get("config_mode")) or inner <= 0.0:
		return {}
	var f: int = face_of(int(model.get("state")))
	if f < 2 or f > 7:
		return {}
	var fs: int = Style.type_px(Style.SMALL, u)
	var y: float = centre.y - inner - Style.DISC_MARGIN * u / 2.0
	if y < float(fs) * 0.7:
		y = centre.y - inner + float(fs) * 1.2  # no room above the disc: just inside its top
	# (gd4) Hexy quiet: one plain mark, the word beside the screen's name
	var q: Variant = (model.get("tick") as Dictionary).get("quiet") if model.get("tick") is Dictionary else null
	var quiet: bool = q is Dictionary and bool((q as Dictionary).get("on", false))
	return {"text": String(Spine.STATE_FACE_NAMES[f - 2]) + (" · quiet" if quiet else ""), "at": Vector2(centre.x, y), "size": fs}


## (gd6 live cleanup) THE BIRTH GATES ON LIVE: the personality and the design Sun's hexagrams
## (tick.birth: figure / design.figure, scripts/logic/q6/birth_figure.gd) as two six-line
## figures in the band above the disc, left and right of the screen's name: outside Live's
## square, where the skeleton is drawn. Lines bottom-up (bit i = line i + 1, yang one bar, yin
## two), the activated line (birth.line / design.line) BRIGHT, the rest LINE. No words. [] when
## the birth is not entered, its design not computed (that figure only), or no room above the disc.
## Each: {king_wen, line, bars: [{a, b, color, w}]} in this control's px.
const BIRTH_W: float = 16.0
const BIRTH_PITCH: float = 3.0
func birth_plan() -> Array:
	var out: Array = []
	# (b175, owner) Live's two title hexagrams move into the Sun (now) and the Moon (next)
	if true:
		return out
	if model == null or bool(model.get("config_mode")) or inner <= 0.0 or face_of(int(model.get("state"))) != 2:
		return out
	var tk: Variant = model.get("tick")
	var b: Variant = (tk as Dictionary).get("birth") if tk is Dictionary else null
	if not (b is Dictionary):
		return out
	var figs: Array = [b]
	if (b as Dictionary).get("design") is Dictionary:
		figs.append((b as Dictionary)["design"])
	var top: float = centre.y - inner
	var pitch: float = BIRTH_PITCH * u
	var h: float = 5.0 * pitch
	var bottom: float = top - 2.0 * u
	if bottom - h < 0.0:
		return out
	var w: float = BIRTH_W * u
	for k in range(figs.size()):
		var f: Dictionary = figs[k]
		if not (f.get("figure") is int or f.get("figure") is float):
			continue
		var bits: int = int(f["figure"])
		var lit: int = int(f.get("line", 0)) if (f.get("line") is int or f.get("line") is float) else 0
		var cx: float = centre.x + (-1.0 if k == 0 else 1.0) * inner * 0.55
		var bars: Array = []
		for i in range(6):
			var y: float = bottom - float(i) * pitch
			var col: Color = Style.BRIGHT if i + 1 == lit else Style.LINE
			var lw: float = Style.LINE_W * u
			if (bits >> i) & 1 == 1:
				bars.append({"a": Vector2(cx - w / 2.0, y), "b": Vector2(cx + w / 2.0, y), "color": col, "w": lw})
			else:
				bars.append({"a": Vector2(cx - w / 2.0, y), "b": Vector2(cx - w / 8.0, y), "color": col, "w": lw})
				bars.append({"a": Vector2(cx + w / 8.0, y), "b": Vector2(cx + w / 2.0, y), "color": col, "w": lw})
		out.append({"king_wen": int(f.get("king_wen", 0)), "line": lit, "bars": bars})
	return out


## (gd6) Whether the Live face drew or hit-tests a dial now (the live_layout proof).
func live_dials_drawn() -> bool:
	var hh: Dictionary = _hosts.get(2, {})
	if hh.is_empty() or not is_instance_valid(hh["face"]) or not (hh["face"] as Control).has_method("dials_drawn"):
		return false
	return bool((hh["face"] as Control).call("dials_drawn"))


## (b173) THE SKY CIRCLES, geometry only (Native Share's strokes): the Moon above the cube
## (yin, LINE), the Sun/Earth below (yang, BRIGHT), each with a mark at its body's real place on
## the rave wheel now (RaveWheel.at_unix, clockwise from 12). On Connect its own Moon and cross
## clocks take these same circles (connect_rows sky_moon / sky_sun): none drawn here.
var _sky_min: int = -1
var _sky_deg: Vector2 = Vector2.ZERO
func sky_plan() -> Array:
	if model == null or bool(model.get("config_mode")) or sky_r() <= 0.0:
		return []
	var mn: int = int(Clock.wall_now_ms() / 60000)
	if mn != _sky_min:
		_sky_min = mn
		# loaded on the first draw, off the first frame's closure (test_boot_weight)
		var at: Dictionary = model.call("sky_wheel_at", float(mn) * 60.0)
		_sky_deg = Vector2(float(at.moon.wheel_index), float(at.sun.wheel_index)) * (360.0 / 64.0)
	var out: Array = []
	var w: float = Style.LINE_W * u
	for k: Array in [[moon_circle(), Style.LINE, _sky_deg.x], [sun_circle(), Style.BRIGHT, _sky_deg.y]]:
		var c: Dictionary = k[0]
		var a: float = deg_to_rad(float(k[2]))
		out.append({"c": c.c, "r": c.r, "color": k[1], "w": w,
			"mark": Vector2(c.c) + Vector2(sin(a), -cos(a)) * float(c.r)})
	return out


## (b175) THE BODIES' RINGS (ui/sky_rings.gd): what each of the Moon, the Earth (the cube) and
## the Sun carries now, from the tick. Connect's own Moon and cross clocks are folded in here.
const SKY_RINGS: String = "res://ui/sky_rings.gd"
var _rings_said: String = ""
func sky_data() -> Dictionary:
	var tk: Dictionary = model.get("tick") if model != null and model.get("tick") is Dictionary else {}
	var rd: Dictionary = tk.get("rhythm") if tk.get("rhythm") is Dictionary else {}
	var ft: Dictionary = tk.get("forecast_today") if tk.get("forecast_today") is Dictionary else {}
	var st: Dictionary = rd.get("steady") if rd.get("steady") is Dictionary else {}
	var r: Array = model.call("sky_readings", tk) if model != null and model.has_method("sky_readings") else []
	var hist: Variant = model.get("_dial_hist") if model != null else null
	var dials: Array = []
	var needles: Array = []
	for i in range(3):
		var vals: Array = []
		var any: bool = false
		for k in range(6):
			var rv: Variant = r[i][k]["value"] if r.size() > i else null
			vals.append(rv)
			any = any or rv != null
		dials.append(vals)
		needles.append(model.call("sky_live_arc", hist, i) if any and hist is Array and not (hist as Array).is_empty() else null)
	var mp: Dictionary = {}
	if model != null and model.get("tick") is Dictionary and model.has_method("sky_moon_pair"):
		mp = model.call("sky_moon_pair")
	# (b205 A3) a stance held on Live sets the Sun's hexagram
	var sb: Variant = model.call("stance_sun") if model != null and model.has_method("stance_sun") else null
	return {"now": sb if sb != null else rd.get("hex"), "next": ft.get("figure"), "next_from": ft.get("now"),
		"dials": dials, "needles": needles, "steady": st.get("lines"),
		"cast": _cast_now(), "match": mp if mp.get("theirs") is Dictionary else null,
		"dip": _dip_near(rd.get("nudge")), "radar": _radar_goal(tk)}


## (b175) The rhythm dip ahead: 0 when just forecast .. 1 at its hour (AHEAD hours later); null none.
func _dip_near(n: Variant) -> Variant:
	if not (n is Dictionary) or not bool((n as Dictionary).get("dip", false)):
		return null
	var at: Variant = (n as Dictionary).get("at_ms")
	if not (at is int or at is float):
		return 0.0
	return clampf(float(Clock.now_ms() - int(at)) / (6.0 * 3_600_000.0), 0.0, 1.0)


## (b175) The friend near: GoalBearing.goal {deg, m}; null with no peer or no bearing.
## (game: explore) with no friend's bearing, the ring's goal (tick.goal: the explore walk).
func _radar_goal(tk: Dictionary) -> Variant:
	var tg: Variant = tk.get("goal")
	if tg is Dictionary and String((tg as Dictionary).get("src", "")) == "explore" and (tg as Dictionary).get("deg") != null:
		return tg
	var g: Dictionary = model.call("sky_goal", tk) if model != null and model.has_method("sky_goal") else {}
	return g if String(g.get("id", "")) != "" and g.get("deg") != null else null


## The ring ops of the three bodies in this control's px: [{op...}].
func rings_ops() -> Array:
	if model == null or bool(model.get("config_mode")) or sky_r() <= 0.0:
		return []
	var SR: GDScript = load(SKY_RINGS)
	var l: Dictionary = SR.call("layers", sky_data())
	var said: String = SR.call("proof", l)
	if said != _rings_said:
		_rings_said = said
		print("hexy drawn: sky_rings " + said)
	var core: float = sky_r() * 0.5
	var gap: float = maxf(5.0 * u, sky_r() * 0.1)
	var out: Array = []
	out.append_array(SR.call("ops", l["moon"], Vector2(moon_circle().c), core, gap, u))
	out.append_array(SR.call("ops", l["sun"], Vector2(sun_circle().c), core, gap, u))
	out.append_array(SR.call("ops", l["earth"], centre, inner, 5.0 * u, u))
	return out


func rings_layers() -> Dictionary:
	return (load(SKY_RINGS) as GDScript).call("layers", sky_data())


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
	for sk: Dictionary in sky_plan():
		face_ring_layer.draw_arc(Vector2(sk.c), float(sk.r), 0.0, TAU, 96, sk.color, float(sk.w), true)
		face_ring_layer.draw_circle(Vector2(sk.mark), float(sk.w) * 2.0, Style.BRIGHT)
	for op: Dictionary in rings_ops():
		if String(op["op"]) == "line":
			face_ring_layer.draw_line(op["a"], op["b"], op["color"], float(op["w"]), true)
		elif bool(op["dash"]):
			var n: int = 4
			var span: float = (float(op["a1"]) - float(op["a0"])) / float(2 * n - 1)
			for j in range(n):
				var b0: float = float(op["a0"]) + span * float(2 * j)
				face_ring_layer.draw_arc(op["c"], float(op["r"]), b0, b0 + span, 4, op["color"], float(op["w"]), true)
		else:
			face_ring_layer.draw_arc(op["c"], float(op["r"]), float(op["a0"]), float(op["a1"]), 16, op["color"], float(op["w"]), true)
	var tp: Dictionary = title_plan()
	if not tp.is_empty():
		Kit.text_centre(face_ring_layer, Vector2(tp["at"]), String(tp["text"]), int(tp["size"]), Kit.MUTED, Kit.sans())
	for m: Dictionary in rim_marks():
		face_ring_layer.draw_circle(centre + Vector2(m["c"]), float(m["r"]), m["color"])
	for fig: Dictionary in birth_plan():
		for bar: Dictionary in fig["bars"]:
			face_ring_layer.draw_line(bar["a"], bar["b"], bar["color"], float(bar["w"]), true)
	for g: Dictionary in body_glyphs():
		if String(g.kind) == "sun":
			face_ring_layer.draw_arc(g.c, float(g.r), 0.0, TAU, 24, g.color, float(g.w), true)
			for k in range(8):
				var d: Vector2 = Vector2.from_angle(TAU * float(k) / 8.0)
				face_ring_layer.draw_line(Vector2(g.c) + d * float(g.r) * 1.45, Vector2(g.c) + d * float(g.r) * 1.95, g.color, float(g.w), true)
		else:
			face_ring_layer.draw_polyline(g.pts, g.color, float(g.w), true)
	# (gd6 Reflect redesign, build 156) on Reflect the ring of 8 stays behind the wheel: no
	# links across it, the ring and its dots faint
	var reflect: bool = int(model.get("state")) == 7
	for op: Dictionary in face_ring_plan():
		var c: Color = Color(Kit.EDGE, float(op["alpha"]) * (0.3 if reflect else 1.0))
		if reflect and String(op["op"]) == "line":
			continue
		match String(op["op"]):
			"circle":
				face_ring_layer.draw_arc(centre + Vector2(op["c"]), float(op["r"]), 0.0, TAU, 96, c, float(op["width"]), true)
			"line":
				face_ring_layer.draw_line(centre + Vector2(op["a"]), centre + Vector2(op["b"]), c, float(op["width"]), true)
			"disc":
				face_ring_layer.draw_circle(centre + Vector2(op["c"]), float(op["r"]), c)


## The face of the state at rest; (cl2) while the cube turns, the cube, masked to the disc.
func _draw_content() -> void:
	if model == null or bool(model.get("config_mode")):
		return
	if cube_moving():
		var tex: Texture2D = cube3d.get_texture()
		var side: float = 2.0 * inner
		for cell in cells(side, true):
			var pts: PackedVector2Array = PackedVector2Array()
			for p in (cell[0] as PackedVector2Array):
				pts.append(centre + p)
			content_layer.draw_polygon(pts, PackedColorArray([Style.TINT]), cell[1], tex)
		return
	var st: int = int(model.get("state"))
	if st >= 1 and st <= 7:
		_face(face_of(st), [], [], true)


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
	var st: int = int(model.get("state")) if model != null else 1
	var side: float = sqrt(2.0) * creature_radius(st)
	return Rect2(creature_centre(st) - Vector2(side, side) / 2.0, Vector2(side, side))


## (gd7) Hexy's drawn disc now (this control's px): {} when not drawn.
func hexy_rect() -> Rect2:
	var st: int = int(model.get("state")) if model != null else 1
	var r: float = creature_radius(st)
	if r <= 0.0:
		return Rect2()
	var off: Vector2 = Vector2.ZERO
	return Rect2(creature_centre(st) + off - Vector2(r, r), Vector2(r, r) * 2.0)


func _sync_creature() -> void:
	if creature_stage == null or ring.is_empty():
		return
	# (cl1) the original ball, at the radius of the state (the RD humanoid stays on the Build page).
	var st: int = int(model.get("state")) if model != null else 1
	var r: float = creature_radius(st)
	if not creature_stage.has_method("show_ball"):
		creature_stage.call("show_in", size, creature_square(), false, canvas_scale())
		return
	# (b179) the stage renders the whole scene: Hexy's head steers toward its point on the
	# eight and the body follows it there (scripts/creature/lung_body.gd); rendered at 0.6 of
	# the canvas scale (the A22 runs slow)
	if creature_stage.has_method("show_scene"):
		creature_stage.call("show_scene", size, r > 0.0 and not bool(model.get("config_mode")), canvas_scale() * 0.6)
		_send_target()
		if hexy_moving():
			set_process(true)
		return
	var rr: float = maxf(r, 1.0)
	# (b174) its own square, 2r a side: Hexy moves on the S without the camera re-framing
	var box: Vector2 = Vector2(rr, rr) * 2.0
	creature_stage.call("show_ball", box, Rect2(Vector2.ZERO, box), r > 0.0 and not bool(model.get("config_mode")), canvas_scale())
	if hexy_moving():
		set_process(true)


# --- (b205 A2) the shell's ring ------------------------------------------------------------

## What fills the ring now, from the model (screen_model.ring_cells): [{id, word, gold}], in
## fill order (cell 0 at the top, clockwise). [] off the faces.
func ring_cells() -> Array:
	if model == null or bool(model.get("config_mode")) or not model.has_method("ring_cells"):
		return []
	if not is_face_state(int(model.get("state"))):
		return []
	return model.call("ring_cells")


func ring_side() -> float:
	return _hex_ring().side_for(shell_r)


## The ring's cell under `p` (this control's px), -1 none (or the ring is not drawn).
func ring_cell_at(p: Vector2) -> int:
	if model == null or bool(model.get("config_mode")) or not is_face_state(int(model.get("state"))):
		return -1
	return _hex_ring().cell_at(p - centre, ring_side())


## {outline: [PackedVector2Array], cells: [{pts, at, word, gold}]} in this control's px.
func ring_plan() -> Dictionary:
	var out: Dictionary = {"outline": [], "cells": []}
	if model == null or bool(model.get("config_mode")) or not is_face_state(int(model.get("state"))):
		return out
	var side: float = ring_side()
	if side <= 0.0:
		return out
	var cs: Array[Vector2] = _ring_centres(side)
	var fill: Array = ring_cells()
	for i in range(cs.size()):
		var pts: PackedVector2Array = _hex_ring().hexagon(centre + cs[i], side)
		if i < fill.size():
			var f: Dictionary = fill[i]
			out.cells.append({"pts": pts, "at": centre + cs[i], "word": String(f.get("word", "")), "gold": bool(f.get("gold", false))})
		else:
			out.outline.append(pts)
	return out


func _draw_hex_ring() -> void:
	ring_draws += 1
	var plan: Dictionary = ring_plan()
	var w: float = Style.HAIR * u
	for pts: PackedVector2Array in plan.outline:
		var loop: PackedVector2Array = pts.duplicate()
		loop.append(pts[0])
		ring_layer.draw_polyline(loop, Color(Style.DIM, 0.5), w, true)
	var fs: int = Style.type_px(Style.TINY, u) - 1
	for c: Dictionary in plan.cells:
		var col: Color = Style.AMBER if bool(c.gold) else Style.LINE
		ring_layer.draw_colored_polygon(c.pts, Color(col, 0.18))
		var loop2: PackedVector2Array = (c.pts as PackedVector2Array).duplicate()
		loop2.append(loop2[0])
		ring_layer.draw_polyline(loop2, col, (Style.STRUT if bool(c.gold) else Style.LINE_W) * u, true)
		if String(c.word) != "":
			Kit.text_centre(ring_layer, Vector2(c.at), String(c.word), maxi(1, fs), Style.AMBER if bool(c.gold) else Style.BRIGHT, Kit.sans())


# --- (b205a2) the ring redrawn on change only; Hexy's size and place by mock v7 ---------------

var ring_layer: Control = null
var _ring_sig: String = ""
var _ring_geo_side: float = -1.0
var _ring_geo: Array[Vector2] = []
## How many times the ring was drawn (a test reads it: no redraw without a change).
var ring_draws: int = 0


func _ring_centres(side: float) -> Array[Vector2]:
	if not is_equal_approx(side, _ring_geo_side):
		_ring_geo_side = side
		_ring_geo = _hex_ring().centres(side)
	return _ring_geo


## What the ring shows, as one string: the layout and the cells (the model caches them per tick).
func ring_signature() -> String:
	if model == null or bool(model.get("config_mode")) or not is_face_state(int(model.get("state"))):
		return "off"
	return "%d|%.1f|%.1f,%.1f|%s" % [int(model.get("state")), shell_r, centre.x, centre.y, str(ring_cells())]


func _ring_redraw_if_changed() -> void:
	if ring_layer == null:
		return
	var sig: String = ring_signature()
	if sig != _ring_sig:
		_ring_sig = sig
		ring_layer.queue_redraw()


## Hexy's length (head to tail, px): riding the chest on Live, a short swimmer on the S elsewhere.
func hexy_len() -> float:
	if model != null and int(model.get("state")) == 2:
		return inner * 0.55
	return clampf(sky_r() * 1.6, inner * 0.5, inner * 0.8)


## The keep-out Hexy swims around off Live: the ring's outer edge, so no cell is covered.
func hexy_keep_r() -> float:
	return maxf(inner, shell_r) + 2.0 * u


## On Live Hexy rides the chest (live_glass.gd hands creature_offset: the chest, else the disc's
## centre) inside the disc; true when it did.
func _send_live_target() -> bool:
	if model == null or int(model.get("state")) != 2 or creature_stage == null:
		return false
	if creature_stage.has_method("set_cube_keepout"):
		creature_stage.call("set_cube_keepout", centre, 0.0)
	if creature_stage.has_method("set_target"):
		var at: Vector2 = centre + creature_offset
		var lim: float = maxf(0.0, inner - hexy_len() * 0.5)
		if at.distance_to(centre) > lim:
			at = centre + (at - centre).normalized() * lim
		creature_stage.call("set_target", at)
	return true
