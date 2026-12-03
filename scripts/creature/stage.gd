extends SubViewport
## A real 3D world, supplied to the UI by the integration shell.
## (hm1) Home shows the RD build humanoid (ui/rd_build/rd_build_character_3d.gd,
## the 11 cells with their shells, the retired page's camera and lights),
## driven by the port's drive (scripts/creature/drive.gd). Its pose from the
## drive's state (POSE): rest SLEEP -> SLEEP, seeking WALK -> WALK, alert
## ALERT -> ALERT, else IDLE. The growth phases gate each cell's light, not
## its presence (light_gate). The bearing lean (mc1) reaches it as the
## gravity it leans by. A drag on it orbits it (orbit, the retired page's
## 0.006 rad a px). The cr1 creature (`creature`) stays built and driven
## for its tests, hidden and still: home never draws it.
const Creature = preload("res://scripts/creature/creature.gd")
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const Drive = preload("res://scripts/creature/drive.gd")
const RdBody = preload("res://ui/rd_build/rd_build_character_3d.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
## (cl1, owner 2026-10-08 "why did you draw stupid lines instead the original tensegrity
## geometries?") THE CREATURE ON THE FACES: the retired app's CreatureBall3D carried whole
## (scripts/creature/creature_ball_original.gd), mounted as D:/GitHub/hexy glass/app.gd
## mounted it: VECTOR_EQUILIBRIUM after day one, RHOMBIC_DODECAHEDRON on day one (growth EGG or no
## phase), hexagram_bits = the brain's figure (the tick's X, a line not fed is unknown:
## its strut grey through set_strut_fresh), moving_line = the judgement's k - 1. It turns on
## its own (the original's rot_velocity and heading) and a tap pushes it (apply_touch_impulse).
const Ball = preload("res://scripts/creature/creature_ball_original.gd")
## (cl1) The ball's world radius the camera frames: its farthest tip (rest + EXTENSION).
const BALL_R: float = 0.5
## (owner build 159) The dragon stands in the ball's disc on every face.
const DRAGON_HOME: bool = true
## (lv1) The share of the disc's radius the ball's farthest tip reaches at rest: measured 0.99 (egg)
## and 0.96 (vector equilibrium) unframed, over the 0.95 ceiling; framed to 0.69 the farthest tip stays at 0.72 or less at every rotation, clear of the dials (0.75 to 0.97).
const BALL_FILL: float = 0.69
var ball: Node3D = Ball.new()
## (cl1) The disc (stage px) the ball fills; empty: the humanoid's framing.
var ball_disc: Rect2 = Rect2()
var growth_phase: int = -1
## (hm1) The drive's state (the cr1 Character.State) -> the humanoid's pose.
const POSE: Dictionary = {
	Character.State.SLEEP: RdBody.State.SLEEP,
	Character.State.WALK: RdBody.State.WALK,
	Character.State.ALERT: RdBody.State.ALERT,
}
## (hm1) The retired page's orbit: radians a px, and the pitch's bound.
const ORBIT_PER_PX: float = 0.006
const PITCH_MAX: float = PI * 0.35
## (hm1) The body home shows, its orbit pivot, and the gravity it leans by.
var rd_root := Node3D.new()
## (b189, owner: delete the hidden old RD dragon) with the lóng at home the RD dragon was built,
## hidden and still: ~2,100 meshes and ~2,200 nodes never drawn. It is no longer built then;
## RdStub answers the few calls the stage makes. lung_home false (its own tests) builds it.
class RdStub extends Node3D:
	var dragon_phase: int = 0
	var walk_speed: float = 0.0
	var breathing_rate: float = 1.0
	var shell_mesh_instances: Dictionary = {}
	var crystal_material: Variant = null
	var node_head: Variant = null
	var ground_shadow_mesh_inst: Variant = null
	func set_growth(_p: int) -> void:
		pass
	func pose(_s: Variant) -> void:
		pass
	func apply_impulse(_a: float) -> void:
		pass


var rd: Node3D = RdStub.new() if lung_home else RdBody.new()
## (mascot, owner GO) Hexy the mascot: state poses, gaze, blink, tap and drag
## (scripts/creature/mascot.gd), laid on this node and on two eyes on the head cell.
const MascotScript = preload("res://scripts/creature/mascot.gd")
## (owner-approved rig) Hexy the lóng (assets/creature/hexy_lung.glb) stands where the RD
## dragon stood; the RD dragon stays built, hidden and still (lung_home false brings it back).
static var lung_home: bool = true
const LungBodyScript = preload("res://scripts/creature/lung_body.gd")
const LungWireScript = preload("res://scripts/creature/lung_wire.gd")
## (lung_wire) the eight eased wires (lung_wire.gd): dip, stretch, act sway, bond, energy,
## lean, mood per line, chase. Fed by wire_tick(tick), stepped each frame.
var wire = LungWireScript.new()
var _wire_chase: bool = false
## The rig faces +z; turned so its head looks toward the camera, 30 degrees beside it.
const LUNG_FACE: float = 0.45 + deg_to_rad(30.0)
var lung: Node3D = null
var mascot = MascotScript.new()
var rd_mascot := Node3D.new()
var _eyes: Array[MeshInstance3D] = []
var _pupils: Array[MeshInstance3D] = []
var _eye_head: Node3D = null
var _eye_rest: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _eye_r: float = 0.02
var _mascot_t: float = 0.0
var _mascot_logged_t: float = -100.0
var _touched_ms: int = 0
var _drag_px: Vector2 = Vector2.ZERO
var _drag_idle: float = 0.0
var _glow_set: float = -1.0
var _breath_base: float = -1.0
## The pivot that stands the dragon on its legs (see _init).
var rd_upright := Node3D.new()
## (owner build 167) Facing the viewer: the head turned toward the camera (azimuth DRAGON_YAW),
## DRAGON_FACE_OFF beside it so the body and tail still show behind.
const DRAGON_FACE_OFF: float = deg_to_rad(30.0)
const DRAGON_UPRIGHT: Vector3 = Vector3(-PI * 0.5, 0.45 + DRAGON_FACE_OFF + PI, 0.0)
## The contact shadow in the model's frame: under the feet (model -z), not under its tail (-y).
const DRAGON_SHADOW_AT: Vector3 = Vector3(0.0, -0.08, -0.13)
var _rd_gravity: Vector3 = Vector3.ZERO
## Tip0 through Tip11, in construction order, carry corners 1 through 12.
const TIP_CORNER: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
## (game) a tap on Hexy: the coil opened ("casting", line 0) or closed ("torus").
signal hexy_cast_tap(res: Dictionary)
var creature: Node3D = Creature.new()
var camera := Camera3D.new()
var key := DirectionalLight3D.new()
var fill := DirectionalLight3D.new()
var rim := DirectionalLight3D.new()
var world := WorldEnvironment.new()
var field: Rect2 = Rect2(0, 0, 256, 256)
## The moving line of the last drive (-1 none): a change to a line flares.
var last_moving: int = -1
var last_signature: Array = []
## (vs1) The retired framing (D:/GitHub/hexy glass/hud3.gd:96-106, 1351-1365):
## the solid comes out CREATURE_FILL x 0.5704 of the BODY band's short side,
## its rim 0.92 of it (body_dial_2d.gd:59): 0.9 x 0.5704 / 0.92 = 0.558 of
## the dial's diameter; measured on a22-prev.png 275 / 544 px = 0.51. Here the
## dial is the creature circle the field is inscribed in (diameter = the
## field's side x sqrt 2), and the body's larger extent is the solid.
## (hm1 fix) Home: the humanoid at 55% of the disc, measured on the A22 as
## 0.65 of the creature circle (0.558 gave 46%).
const DIAL_FILL: float = 0.65
## (vs1) The Hexy dial's scrub: the figure a finger holds on the creature's
## day (null: the tick's own drive), and the orbit it turns the creature by
## (the retired dial drag, hud3.gd:1203 ball.rotate_y(delta * 2)), easing
## home at the retired dial's rate (body_dial_2d.gd:51) once let go.
var scrub_bits: Variant = null
var orbit_to: float = 0.0
var _last_drive: Dictionary = {}
const ORBIT_GAIN: float = 2.0
const ORBIT_RATE: float = 12.0


func _init() -> void:
	name = "CreatureStage"
	size = Vector2i(256, 256)
	own_world_3d = true
	transparent_bg = false
	gui_disable_input = true
	msaa_3d = Viewport.MSAA_DISABLED
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.background_color = Color("0f1520")
	env.glow_enabled = true
	# (hm1) the retired RD page's glow (ui/rd_build_sheet.gd), enriched for beveled RD facets & VE Jitterbug speculars.
	env.glow_intensity = 1.05
	env.glow_bloom = 0.36
	# (connect refactor, build 114: the creature dark and flat on Connect) a rich azure-sapphire ambient so the
	# side away from the key light catches deep crystalline color, the same on every face
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.46, 0.68, 0.92)
	env.ambient_light_energy = 0.62
	world.environment = env
	add_child(world)
	key.name = "Key"
	# K2: transpose the source's mistaken column basis: upper-right warm solar key light.
	key.transform = Transform3D(Basis(Vector3(0.866025,-0.353553,0.353553),
		Vector3(0,0.707107,0.707107),Vector3(-0.5,-0.612372,0.612372)).transposed(), Vector3(2,4,3))
	key.light_color = Color(1.0, 0.97, 0.90)
	key.light_energy = 1.55
	key.shadow_enabled = false
	add_child(key)
	fill.name = "Fill"
	fill.transform = Transform3D(Basis(Vector3(-0.707107,0,-0.707107),
		Vector3(0,1,0),Vector3(0.707107,0,-0.707107)).transposed(), Vector3(-2,-2,-2))
	fill.light_color = Color(0.26, 0.68, 0.98)
	fill.light_energy = 0.85
	fill.shadow_enabled = false
	add_child(fill)
	rim.name = "Rim"
	rim.transform = Transform3D(Basis.looking_at(Vector3(0.45, 0.35, 0.82).normalized(), Vector3.UP), Vector3(-2.5, -1.8, -3.2))
	rim.light_color = Color(1.0, 0.88, 0.52)
	rim.light_energy = 1.0
	rim.shadow_enabled = false
	add_child(rim)
	ball.name = "Ball"
	add_child(ball)
	ball.set_geometry_mode(Ball.GeometryMode.RHOMBIC_DODECAHEDRON)
	ball.set_strut_fresh(0)
	add_child(creature)
	creature.visible = false
	creature.process_mode = Node.PROCESS_MODE_DISABLED
	rd_root.name = "RdRoot"
	add_child(rd_root)
	RdBody.global_accel_provider = func() -> Vector3:
		var a: Variant = MotionSeam.accelerometer()
		return a if a is Vector3 else Vector3.ZERO
	RdBody.global_gyro_provider = func() -> Vector3:
		var g: Variant = MotionSeam.gyroscope()
		return g if g is Vector3 else Vector3.ZERO
	RdBody.global_gravity_provider = func() -> Vector3:
		var g: Variant = MotionSeam.gravity()
		return g if g is Vector3 else Vector3.ZERO
	RdBody.global_mag_provider = func() -> Vector3:
		var m: Variant = MotionSeam.magnetometer()
		return m if m is Vector3 else Vector3.ZERO

	rd.name = "RdBody"
	rd.scale = Vector3(2.0, 2.0, 2.0)
	rd.position = Vector3(0.0, 0.08, 0.0)
	rd.set("character_model", RdBody.CharacterModel.DRAGON)
	rd.set("stage_gate", false)
	rd.set("accel_provider", func() -> Vector3:
		var a: Variant = MotionSeam.accelerometer()
		if a is Vector3 and (a as Vector3).length_squared() > 0.01:
			return a
		return _rd_gravity)
	rd.set("gyro_provider", RdBody.global_gyro_provider)
	rd.set("gravity_provider", func() -> Vector3:
		var g: Variant = MotionSeam.gravity()
		if g is Vector3 and (g as Vector3).length_squared() > 0.01:
			return g
		return _rd_gravity)
	rd.set("mag_provider", RdBody.global_mag_provider)
	rd.set("crystal_shell_visible", true)
	# (owner build 166) the six growth groups are six whole bodies nested in one another:
	# without the light gate the original draws only the phase's own group (one body).
	rd.set("light_gate", not DRAGON_HOME)
	# (hm1) the breath seen at rest on the A22 (bg1: >= 1 mm), twice the page's 0.022.
	rd.set("breathing_amplitude", 0.044)
	# (owner build 166) the dragon's own reference from dragon_data's tree: the spine runs
	# along the model's y (head +y, tail -y) and both leg chains leave the pelvis toward -z
	# (the feet at z -0.0825). So model +z (away from the feet) is UP and +y is FORWARD:
	# a pivot above the untouched dragon stands it on its legs, the tail behind, level.
	rd_upright.name = "RdUpright"
	if DRAGON_HOME:
		rd_upright.rotation = DRAGON_UPRIGHT
	# (mascot) the pose layer between the orbit and the upright pivot
	rd_mascot.name = "RdMascot"
	rd_root.add_child(rd_mascot)
	rd_mascot.add_child(rd_upright)
	if DRAGON_HOME and lung_home:
		lung = LungBodyScript.new()
		lung.rotation.y = LUNG_FACE
		lung.set("wire", wire)
		rd_mascot.add_child(lung)
		rd_upright.visible = false
	rd_upright.add_child(rd)
	# K3: camera is a sibling, never underneath the breathing creature.
	camera.name = "Eye"
	camera.fov = 44.0
	camera.current = true
	camera.near = 0.001
	add_child(camera)
	frame()


## (debug slider) A phase held over the real one, -1 none: the original's set_growth applies it.
var phase_override: int = -1

func set_phase_override(p: int) -> void:
	phase_override = clampi(p, -1, 5)
	if phase_override >= 0:
		rd.call("set_growth", phase_override)
	elif growth_phase >= 0:
		rd.call("set_growth", growth_phase)
	if lung != null:
		lung.call("set_phase", phase_override if phase_override >= 0 else maxi(growth_phase, 0))
	_frame_dragon_if_moved()


func set_growth(phase: int) -> void:
	if lung != null and growth_phase >= 0 and phase > growth_phase:
		wire.phase_up()
	growth_phase = phase
	if phase_override >= 0:
		phase = phase_override
	# (cl1) the egg (day one, growth EGG = 0, or no phase yet) is the rhombic dodecahedron.
	ball.set_geometry_mode(Ball.GeometryMode.RHOMBIC_DODECAHEDRON if phase <= Character.Growth.EGG else Ball.GeometryMode.VECTOR_EQUILIBRIUM)
	creature.body.set_growth(phase)
	rd.call("set_growth", phase)
	if lung != null:
		lung.call("set_phase", phase)
	if DRAGON_HOME and rd_root.visible:
		_frame_dragon_if_moved()
	elif scene_box.x <= 0.0:
		frame()


func _frame_dragon_if_moved() -> void:
	if scene_box.x > 0.0:
		return
	var key: Array = [ball_disc, size, int(rd.get("dragon_phase")), int(lung.get("phase")) if lung != null else -1]
	if key != _dragon_key:
		_dragon_key = key
		_frame_original()


func set_evidence(evidence: Dictionary) -> void:
	set_growth(Character.growth_from_evidence(evidence))

func set_corners(lit: Array) -> void:
	creature.body.brain.set_corners(lit, TIP_CORNER)


## One tick's drive (scripts/creature/drive.gd) handed to the parts.
func drive(tick_drive: Dictionary) -> void:
	_last_drive = tick_drive
	var d: Dictionary = Drive.scrubbed(tick_drive, scrub_bits)
	_drive_ball(d)
	var brain: Node3D = creature.body.brain
	brain.set_drive(d.get("octopamine"), float(d.get("curl", 0.0)), int(d.get("moving", -1)), bool(d.get("thinking", false)))
	brain.set_lines(d.get("lines", []) as Array)
	brain.heading = d.get("heading")
	var body: Node3D = creature.body
	body.state = int(d.get("state", Character.State.IDLE))
	body.walk_speed = float(d.get("walk_speed", 0.0))
	body.breathing_rate = d.get("breathing_rate")
	body.gravity = d.get("gravity")
	body.dopamine = d.get("dopamine")
	body.curl = float(d.get("curl", 0.0))
	body.line_moving = int(d.get("moving", -1)) >= 0
	body.thinking = bool(d.get("thinking", false))
	creature.breath = d.get("dwell")
	# (hm1) the humanoid: its pose, gait, breath and lean.
	rd.call("pose", POSE.get(int(d.get("state", Character.State.IDLE)), RdBody.State.IDLE))
	rd.set("walk_speed", float(d.get("walk_speed", 0.0)) if float(d.get("walk_speed", 0.0)) > 0.0 else 2.4)
	if d.get("breathing_rate") is float:
		rd.set("breathing_rate", float(d.get("breathing_rate")))
	_rd_gravity = d.get("gravity") if d.get("gravity") is Vector3 else Vector3.ZERO
	var moving: int = int(d.get("moving", -1))
	if moving >= 0 and moving != last_moving:
		creature.pulse()
	last_moving = moving
	var sig: Array = signature(d)
	if sig != last_signature:
		last_signature = sig
		brain.wake()
		body.wake()
		creature.wake()


## What counts as a change of drive (wakes the parts): the lines, the moving
## line, the gait, thinking, the levels and curl to a fiftieth, the gravity to
## half a m/s^2, the dwell to a tenth. The heading is not in it (the brain
## turns to it on its own) .
## (vs1) The Hexy dial's scrub: hold `bits` (a figure of the creature's day;
## null lets go) and turn the creature by `turn` radians of the wheel; the
## drive is applied again at once so the pose follows the finger live.
func scrub(bits: Variant, turn: float) -> void:
	scrub_bits = bits
	orbit_to = turn * ORBIT_GAIN if bits != null or turn != 0.0 else 0.0
	if not _last_drive.is_empty() or bits != null:
		drive(_last_drive)
	set_process(true)


## (hm1) The frame cost while home shows the body: every COST_S seconds the
## log says the frame rate and the process time (the A22's number, logcat).
const COST_S: float = 10.0
## Off by default: on only to read the frame cost on a phone.
const COST_LOG: bool = false
var _cost_t: float = 0.0
var _px_t: float = 0.0
var active_now: bool = false


## The orbit eases toward orbit_to (home is 0); at rest nothing runs but the cost line.
func _process(delta: float) -> void:
	if DRAGON_HOME and active_now:
		_mascot_frame(delta)
	# (b203) where Hexy's head is on screen now, twice a second while the stage is shown: the
	# phone harness taps it there (a stale layout line missed it), and the log shows the target
	_px_t += delta
	if active_now and _px_t >= 0.5:
		_px_t = 0.0
		var cps: Array = carrier_px()
		if not cps.is_empty():
			print("hexy proof: hexy_px x=%d y=%d box=%dx%d" % [int((cps[0] as Vector2).x), int((cps[0] as Vector2).y), int(scene_box.x), int(scene_box.y)])
	if COST_LOG and active_now:
		_cost_t += delta
		if _cost_t >= COST_S:
			_cost_t = 0.0
			print("hexy stage cost: %d fps, process %.1f ms, %d draw calls" % [Engine.get_frames_per_second(),
				Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
	var y: float = creature.rotation.y
	if is_equal_approx(y, orbit_to):
		if not active_now:
			set_process(false)
		return
	creature.rotation.y = orbit_to if absf(y - orbit_to) < 0.001 else lerpf(y, orbit_to, minf(1.0, delta * ORBIT_RATE))


## (cl1) The original ball from the drive: the figure's fed lines, the moving line, the brain.
func _drive_ball(d: Dictionary) -> void:
	var lines: Array = d.get("lines", []) as Array
	var bits: int = 0
	var fresh: int = 0
	for i in range(mini(6, lines.size())):
		if lines[i] is bool:
			fresh |= 1 << i
			if lines[i]:
				bits |= 1 << i
	ball.set_strut_fresh(fresh)
	ball.set_hexagram(bits, int(d.get("moving", -1)))
	if lung != null:
		lung.call("set_fresh", fresh if fresh > 0 else 63)
		lung.call("set_moving", int(d.get("moving", -1)))
	var hd: Variant = d.get("heading")
	var oa: Variant = d.get("octopamine")
	var da: Variant = d.get("dopamine")
	if hd is float or hd is int:
		_yaw_base = deg_to_rad(float(hd))
	elif is_nan(_yaw_base):
		_yaw_base = float(ball.get("target_heading_yaw"))
	ball.set_fly_brain_state(_yaw_base + _look.x * GLANCE_YAW,
		float(oa) if (oa is float or oa is int) else 0.0, float(da) if (da is float or da is int) else 0.0, 0.0, float(d.get("curl", 0.0)))
	ball.set_thinking(bool(d.get("thinking", false)))


## (port batch 3) THE BODY DRIVES HEXY, the original's two answers (ix64-hexy
## scripts/shell/sense_wiring.gd _on_body_state / _on_body_expression, on hexy.gd's glance
## and cheer), carried onto the ball Live shows:
##   glance(to)    hexy.gd glance: `_look = (at - position).limit_length(200) / 200`, a unit
##                 offset toward what it looks at; on the ball the look turns its heading by
##                 look.x x GLANCE_YAW (the ball eases to it, its own 2.2/s lerp). Zero: home.
##   cheer()       hexy.gd cheer, the hop a smile is answered with: the ball's own touch
##                 impulse, upward.
const GLANCE_YAW: float = 0.8
var _look: Vector2 = Vector2.ZERO
var _yaw_base: float = NAN


func glance(to: Vector2) -> void:
	_look = to.limit_length(1.0)
	if is_nan(_yaw_base):
		_yaw_base = float(ball.get("target_heading_yaw"))
	ball.set("target_heading_yaw", _yaw_base + _look.x * GLANCE_YAW)


func looking() -> Vector2:
	return _look


func cheer() -> void:
	ball.apply_touch_impulse(Vector3.UP, 1.0)


static func signature(d: Dictionary) -> Array:
	var q: Callable = func(v: Variant, step: float) -> Variant:
		return roundi(float(v) / step) if (v is float or v is int) else null
	var g: Variant = d.get("gravity")
	return [d.get("lines"), d.get("moving"), d.get("state"), d.get("thinking"),
		q.call(d.get("octopamine"), 0.02), q.call(d.get("dopamine"), 0.02), q.call(d.get("calm"), 0.02),
		q.call(d.get("curl"), 0.02), q.call(d.get("dwell"), 0.1), q.call(d.get("walk_speed"), 0.02),
		(g as Vector3).snapped(Vector3.ONE * 0.5) if g is Vector3 else null]


## (cl1) The ball filling the disc `disc` (box px), the stage rendering only while it shows.
func show_ball(box: Vector2, disc: Rect2, active: bool, pixel_scale: float = 1.0) -> void:
	var pixels: Vector2 = box * pixel_scale
	size = Vector2i(maxi(2, int(pixels.x)), maxi(2, int(pixels.y)))
	ball_disc = Rect2(disc.position * pixel_scale, disc.size * pixel_scale)
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	# (owner build 159) Hexy everywhere is the 51-cell dragon (rd, CharacterModel.DRAGON):
	# it takes the ball's disc; the ball stays built but hidden and still.
	if DRAGON_HOME:
		ball.visible = false
		ball.process_mode = Node.PROCESS_MODE_DISABLED
		rd_root.visible = true
		rd.process_mode = Node.PROCESS_MODE_INHERIT if active and lung == null else Node.PROCESS_MODE_DISABLED
		if lung != null:
			lung.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	else:
		ball.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
		rd.process_mode = Node.PROCESS_MODE_DISABLED
		rd_root.visible = false
	active_now = active
	if DRAGON_HOME:
		# (owner build 165) the original dragon, framed as port/skeleton frames it
		_frame_dragon_if_moved()
		if active:
			set_process(true)
	else:
		_frame_ball()


# -- (mascot) ------------------------------------------------------------------

## (b179) THE WHOLE SCENE: the stage renders the cube view's full area (box, its px), the
## camera orthographic and straight on, 100 px to a world unit; the lóng lives in that plane
## (its head steering, its body following) so no framing ever shrinks it.
const SCENE_PX: float = 100.0
var scene_box: Vector2 = Vector2.ZERO


func show_scene(box: Vector2, active: bool, pixel_scale: float = 1.0) -> void:
	var box_changed: bool = not scene_box.is_equal_approx(box)
	scene_box = box
	var pixels: Vector2 = box * pixel_scale
	var want_sz := Vector2i(maxi(2, int(pixels.x)), maxi(2, int(pixels.y)))
	if size != want_sz:
		size = want_sz
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	ball.visible = false
	ball.process_mode = Node.PROCESS_MODE_DISABLED
	rd.process_mode = Node.PROCESS_MODE_DISABLED
	rd_root.visible = false
	active_now = active
	if lung == null:
		return
	var reparented: bool = lung.get_parent() != self
	if reparented:
		lung.reparent(self, false)
	lung.transform = Transform3D.IDENTITY
	lung.visible = true
	lung.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	if box_changed or reparented:
		lung.call("set_scene", box / SCENE_PX)
		_body_base = [float(lung.get("spacing")), float(lung.get("_part_scale"))]
		_apply_body_len()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = box.y / SCENE_PX
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	camera.near = 0.1
	camera.far = 100.0
	camera.transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 20.0))
	if active:
		set_process(true)


## (b205a2, mock v7) HEXY'S LENGTH in the cube view's px (head to tail): on Live it rides the
## chest inside the disc, elsewhere it swims the S between the Moon and the Sun without hiding
## the ring. The lóng's own spacing (set_scene: 0.56 of the scene's width) is scaled down to it;
## <= 0 keeps the lóng's own length.
var body_len_px: float = 0.0
var _body_base: Array = []


func set_body_len(px: float) -> void:
	if is_equal_approx(px, body_len_px):
		return
	body_len_px = px
	_apply_body_len()


func _apply_body_len() -> void:
	if lung == null or _body_base.size() != 2 or float(_body_base[0]) <= 0.0:
		return
	var parts: float = 6.0
	var k: float = 1.0 if body_len_px <= 0.0 else clampf(body_len_px / (parts * float(_body_base[0]) * SCENE_PX), 0.05, 1.0)
	lung.set("spacing", float(_body_base[0]) * k)
	lung.set("_part_scale", float(_body_base[1]) * k)


## (b179) The head's target: a point of the cube view (px).
func set_target(px: Vector2) -> void:
	if lung != null and scene_box.x > 0.0:
		lung.call("set_target", Vector2(px.x - scene_box.x * 0.5, scene_box.y * 0.5 - px.y) / SCENE_PX)


## Sets the Cube disc's circular keep-out barrier (in cube view px) so Hexy hugs its outer bezel
## along the Triple-Loop Caduceus path instead of crossing over the Cube face.
func set_cube_keepout(centre_px: Vector2, radius_px: float) -> void:
	if lung != null and scene_box.x > 0.0:
		var cw := Vector2(centre_px.x - scene_box.x * 0.5, scene_box.y * 0.5 - centre_px.y) / SCENE_PX
		lung.call("set_cube_keepout", cw, radius_px / SCENE_PX)


## (b179) The head now, in the cube view's px.
func head_px() -> Vector2:
	if lung == null or scene_box.x <= 0.0:
		return Vector2.ZERO
	var w: Vector2 = lung.call("head_world") * SCENE_PX
	return Vector2(w.x + scene_box.x * 0.5, scene_box.y * 0.5 - w.y)


## True while Hexy is in the screen-filling casting coil.
func is_casting() -> bool:
	return lung != null and bool(lung.get("cast_mode"))


## True when screen point `px` lands on any of Hexy's 7 live 3D carriers (head or seg6..seg1).
## (b185) Against the carriers' LIVE screen positions (the camera's projection of each one's
## global position, the elevated orbit camera included), radius >= HIT_MIN_PX.
func hit_hexy(px: Vector2, box: Vector2) -> bool:
	if lung == null or box.x <= 0.0 or scene_box.x <= 0.0:
		return false
	var r: float = maxf(HIT_MIN_PX, float(lung.get("spacing")) * SCENE_PX * 0.6)
	for sp in carrier_px():
		if px.distance_to(sp) <= r:
			return true
	return false


const HIT_MIN_PX: float = 48.0

## (b185) The 7 carriers on screen, in the cube view's px (the scene box).
func carrier_px() -> Array:
	var out: Array = []
	if lung == null or scene_box.x <= 0.0 or size.x <= 0:
		return out
	var k: Vector2 = scene_box / Vector2(size)
	for c in lung.get("carriers"):
		if c is Node3D and (c as Node3D).is_inside_tree() and not camera.is_position_behind((c as Node3D).global_position):
			out.append(camera.unproject_position((c as Node3D).global_position) * k)
	return out


## Handles a click/tap on Hexy for the torus <-> casting coil.
func cast_tap(px: Vector2, box: Vector2) -> Dictionary:
	if lung == null or box.x <= 0.0:
		return {}
	var w_pt: Variant = null
	if scene_box.x > 0.0:
		w_pt = Vector2(px.x - scene_box.x * 0.5, scene_box.y * 0.5 - px.y) / SCENE_PX
	mascot.tap()
	_touched_ms = Clock.now_ms()
	var res: Dictionary = lung.call("on_user_click", w_pt, _touched_ms)
	print("hexy cast_tap: ", res)
	hexy_cast_tap.emit(res)
	return res


## (lung_wire) One tick's data for the wires (hexy_view hands the ring's tick).
func wire_tick(tick: Dictionary) -> void:
	wire.tick(LungWireScript.read(tick))
	# (b180) the fly brain's outputs steer the lóng's head
	if lung != null:
		lung.call("set_drive", tick.get("fly_drive"))


## One tick's state: hexy_view hands in {turn, chat_open, find, find_bearing,
## peers, night}. The idle clock is the last touch.
func mascot_tick(i: Dictionary) -> void:
	var fr: Dictionary = MascotScript.friend_of(i.get("peers"))
	i["friend"] = fr.near
	i["idle_s"] = float(Clock.now_ms() - _touched_ms) / 1000.0 if _touched_ms > 0 else MascotScript.REST_S
	var s: String = MascotScript.select(i)
	var bearing: float = float(fr.bearing) if s == "friend" else float(i.get("find_bearing", 0.6)) if s == "finding" else 0.0
	if lung != null:
		var hx: Variant = i.get("hex")
		if hx is int or hx is float:
			lung.call("set_bits", int(hx))
		var mv: Variant = i.get("moving")
		if mv is int or mv is float:
			lung.call("set_moving", int(mv))
		# (lung_wire 8) a friend goal with a bearing: chase the pearl toward it (idle/resting/friend only)
		_wire_chase = wire.chase != null and s in ["idle", "resting", "friend"]
		lung.call("play_state", "finding" if _wire_chase else s)
	if mascot.set_state(s, bearing):
		if _breath_base < 0.0:
			_breath_base = float(rd.get("breathing_rate"))
		rd.set("breathing_rate", _breath_base * (0.55 if s == "resting" else 1.0))
		print("hexy proof: " + mascot.proof(_mascot_t))


func _mascot_frame(delta: float) -> void:
	_mascot_t += delta
	if mascot.dragging():
		_drag_idle += delta
		if _drag_idle > 0.25:
			mascot.release()
			_drag_px = Vector2.ZERO
	mascot.step(delta)
	var sw: float = sin(_mascot_t * 0.9) * mascot.sway
	if lung != null:
		# Lóng aerial glide, surging float and turn banking
		var drag_pitch: float = -mascot.pitch
		var drag_yaw: float = mascot.yaw + sw
		var drag_tilt: float = mascot.tilt + wire.imu_roll * 0.22
		rd_mascot.rotation = Vector3(drag_pitch, drag_yaw, drag_tilt)
		rd_mascot.position.y = wire.float_y * 0.05 + mascot.bounce * 0.015
		var lid: float = MascotScript.lid(_mascot_t)
		var wide: float = clampf((mascot.eye_scale - 1.0) / 0.35, 0.0, 1.0)
		wire.step(delta)
		lung.set("friend_glow", mascot.glow)
		var half: float = maxf(1.0 - mascot.lid_cap, 0.6 * wire.dip)
		lung.call("face_keys", lid, half, wide, maxf(wide, wire.stretch))
		var wl: String = wire.proof_due()
		if wl != "":
			print("hexy proof: " + wl)
	else:
		rd_mascot.rotation = Vector3(-mascot.pitch, mascot.yaw + sw, mascot.tilt)
		rd_mascot.position.y = mascot.bounce * 0.05
		_eyes_frame()
	var g: float = snappedf(mascot.glow, 0.02)
	if g != _glow_set:
		_glow_set = g
		var mat: Variant = rd.get("crystal_material")
		if mat is ShaderMaterial:
			(mat as ShaderMaterial).set_shader_parameter("rim", 0.35 + 0.4 * g)
	if _mascot_t - _mascot_logged_t > 30.0:
		_mascot_logged_t = _mascot_t
		print("hexy proof: " + mascot.proof(_mascot_t))


## Two dark inset eyes with a highlight on the head cell (the phase's own head):
## built once, moved to the new head when the phase changes.
func _eyes_frame() -> void:
	var head: Variant = rd.get("node_head")
	if not (head is Node3D) or not is_instance_valid(head):
		return
	if head != _eye_head:
		_eyes_on(head as Node3D)
	var lid: float = MascotScript.lid(_mascot_t) * mascot.lid_cap
	for k in range(_eyes.size()):
		var e: MeshInstance3D = _eyes[k]
		e.scale = Vector3(mascot.eye_scale, mascot.eye_scale, maxf(0.08, lid) * mascot.eye_scale)
		var p: MeshInstance3D = _pupils[k]
		p.visible = lid > 0.3
		p.position = _eye_rest[k] + Vector3(mascot.gaze.x * _eye_r * 0.35, _eye_r * 0.6, (0.35 + mascot.gaze.y * 0.3 + mascot.eyes_up * 0.3) * _eye_r)


func _eyes_on(head: Node3D) -> void:
	_eye_head = head
	var box: AABB = AABB(Vector3(-0.04, -0.04, -0.04), Vector3(0.08, 0.08, 0.08))
	for c: Node in head.get_children():
		if c is MeshInstance3D and String(c.name).begins_with("ShellMesh_") and (c as MeshInstance3D).mesh != null:
			box = (c as MeshInstance3D).mesh.get_aabb()
			break
	var h: Vector3 = box.size * 0.5
	var cen: Vector3 = box.get_center()
	_eye_r = maxf(h.x, h.y) * 0.2
	if _eyes.is_empty():
		var dark := StandardMaterial3D.new()
		dark.albedo_color = Color(0.03, 0.05, 0.09)
		dark.roughness = 0.2
		var shine := StandardMaterial3D.new()
		shine.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		shine.albedo_color = Color(0.9, 0.97, 1.0)
		for k in range(2):
			var e := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radial_segments = 12
			sm.rings = 6
			e.mesh = sm
			e.material_override = dark
			var p := MeshInstance3D.new()
			var pm := SphereMesh.new()
			pm.radial_segments = 8
			pm.rings = 4
			p.mesh = pm
			p.material_override = shine
			_eyes.append(e)
			_pupils.append(p)
	for k in range(2):
		var e: MeshInstance3D = _eyes[k]
		var p: MeshInstance3D = _pupils[k]
		if e.get_parent() != null:
			e.get_parent().remove_child(e)
			p.get_parent().remove_child(p)
		(e.mesh as SphereMesh).radius = _eye_r
		(e.mesh as SphereMesh).height = _eye_r * 2.0
		(p.mesh as SphereMesh).radius = _eye_r * 0.32
		(p.mesh as SphereMesh).height = _eye_r * 0.64
		# the snout end (model +y), a little up (model +z), apart in x
		_eye_rest[k] = cen + Vector3((-1.0 if k == 0 else 1.0) * h.x * 0.42, h.y * 0.72, h.z * 0.3)
		e.position = _eye_rest[k]
		head.add_child(e)
		head.add_child(p)


## (owner build 166) THE DRAGON'S VIEW: only the camera moves. An elevated 3/4
## side view (DRAGON_YAW around, DRAGON_PITCH down) looking at the phase's drawn
## body, its largest half-extent DRAGON_FILL of the disc. Framed once per phase
## (and per disc size), never per frame.
const DRAGON_FILL: float = 0.85
const DRAGON_YAW: float = 0.45
const DRAGON_PITCH: float = 0.22
var _dragon_key: Array = []


func _frame_original() -> void:
	if not ball_disc.has_area():
		return
	var sh: Variant = rd.get("ground_shadow_mesh_inst")
	if sh is Node3D and is_instance_valid(sh):
		(sh as Node3D).position = DRAGON_SHADOW_AT
	var bounds: AABB = _drawn_bounds()
	var c: Vector3 = bounds.get_center()
	var radius: float = maxf(maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * 0.5, 0.01)
	var half: float = deg_to_rad(camera.fov) * 0.5
	var want_px: float = DRAGON_FILL * minf(ball_disc.size.x, ball_disc.size.y) * 0.5
	var dist: float = radius * size.y / (2.0 * tan(half) * want_px)
	var dir := Vector3(sin(DRAGON_YAW) * cos(DRAGON_PITCH), sin(DRAGON_PITCH), cos(DRAGON_YAW) * cos(DRAGON_PITCH))
	var eye: Vector3 = c + dir * dist
	camera.transform = Transform3D(Basis.looking_at(c - eye, Vector3.UP), eye)
	var wpp: float = 2.0 * tan(half) * dist / size.y
	var mid: Vector2 = ball_disc.get_center()
	camera.h_offset = (size.x * 0.5 - mid.x) * wpp
	camera.v_offset = (mid.y - size.y * 0.5) * wpp


## The drawn shells' box in the stage's space (the phase's own body).
func _drawn_bounds() -> AABB:
	if lung != null and lung.has_method("drawn_bounds"):
		var x: Transform3D = Transform3D.IDENTITY
		var n: Node = lung
		while n != null and n != self:
			if n is Node3D:
				x = (n as Node3D).transform * x
			n = n.get_parent()
		return x * (lung.call("drawn_bounds") as AABB)
	var out: AABB = AABB()
	var any: bool = false
	var meshes: Array = (lung.get("_parts") as Dictionary).values() if lung != null else (rd.get("shell_mesh_instances") as Dictionary).values()
	for mi in meshes:
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null or not (mi as MeshInstance3D).visible:
			continue
		var x: Transform3D = Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != self:
			if n is Node3D:
				x = (n as Node3D).transform * x
			n = n.get_parent()
		var box: AABB = x * (mi as MeshInstance3D).mesh.get_aabb()
		out = box if not any else out.merge(box)
		any = true
	return out if any else rd_bounds()


## (cl1) The camera puts the ball's BALL_R at the disc's radius, centred on the disc.
func _frame_ball() -> void:
	if not ball_disc.has_area():
		return
	var tangent: float = tan(deg_to_rad(camera.fov) * 0.5)
	var radius_px: float = ball_disc.size.x / 2.0 * BALL_FILL
	var z: float = BALL_R * size.y / (2.0 * tangent * radius_px)
	var world_per_px: float = 2.0 * tangent * z / size.y
	var mid: Vector2 = ball_disc.get_center()
	camera.position = Vector3((size.x * 0.5 - mid.x) * world_per_px, (mid.y - size.y * 0.5) * world_per_px, z)


## (cl1) A tap at p (box px): the original's push away from the finger when it lands on the
## ball's disc, and the strut under it ({"do": "source", "i": line} when the strut stands
## for one line, the vector equilibrium's six) or {}.
func ball_tap(p: Vector2, box: Vector2) -> Dictionary:
	var point: Vector2 = p * Vector2(size) / box
	if DRAGON_HOME and ball_disc.has_point(point):
		# (mascot) look at you and switch between torus and the casting coil!
		mascot.tap()
		if lung != null:
			lung.call("play_once", "happy")
			hexy_cast_tap.emit(lung.call("on_user_click", null, Clock.now_ms()))
		rd.call("apply_impulse", 1.0)
		_touched_ms = Clock.now_ms()
		print("hexy proof: " + mascot.proof(_mascot_t))
		return {}
	if not ball_disc.has_point(point):
		return {}
	var v: Vector2 = (point - ball_disc.get_center()) / maxf(1.0, ball_disc.size.x * 0.5)
	ball.apply_touch_impulse(Vector3(v.x, -v.y, 0.6), 1.3)
	if not is_inside_tree() or int(ball.get("geometry_mode")) != Ball.GeometryMode.VECTOR_EQUILIBRIUM:
		return {}
	var struts: Array = ball.get("strut_nodes")
	for i in range(struts.size()):
		var rod: MeshInstance3D = struts[i]
		var a: Vector2 = camera.unproject_position(rod.to_global(Vector3(0, -0.5, 0)))
		var b: Vector2 = camera.unproject_position(rod.to_global(Vector3(0, 0.5, 0)))
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point, a, b)) <= 10.0:
			return {"do": "source", "i": i}
	return {}


func show_in(box: Vector2, target: Rect2, active: bool, pixel_scale: float = 1.0) -> void:
	var pixels: Vector2 = box * pixel_scale
	size = Vector2i(maxi(2, int(pixels.x)), maxi(2, int(pixels.y)))
	field = Rect2(target.position * pixel_scale, target.size * pixel_scale)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	rd.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	active_now = active
	set_process(active or not is_equal_approx(creature.rotation.y, orbit_to))
	frame()


## (hm1) The humanoid's bounds in the stage's space: its shells' boxes through
## their transforms up to the stage (works before the stage is in a tree);
## before its shells are built, a standing body of 1.2 x 1.9 x 0.6.
func rd_bounds() -> AABB:
	var out: AABB = AABB()
	var any: bool = false
	for mi in (rd.get("shell_mesh_instances") as Dictionary).values():
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		var x: Transform3D = Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != self:
			if n is Node3D:
				x = (n as Node3D).transform * x
			n = n.get_parent()
		var box: AABB = x * (mi as MeshInstance3D).mesh.get_aabb()
		out = box if not any else out.merge(box)
		any = true
	return out if any else AABB(Vector3(-0.6, -0.95, -0.3), Vector3(1.2, 1.9, 0.6))


## (hm1) A drag on the body orbits it (the retired page's drag): px moved.
func orbit(delta: Vector2) -> void:
	if DRAGON_HOME:
		# (mascot) a drag turns Hexy toward the finger, clamped; release eases back
		_drag_px += delta
		_drag_idle = 0.0
		mascot.drag(_drag_px, maxf(ball_disc.size.x, 1.0))
		_touched_ms = Clock.now_ms()
		return
	rd_root.rotation.y += delta.x * ORBIT_PER_PX
	rd_root.rotation.x = clampf(rd_root.rotation.x + delta.y * ORBIT_PER_PX, -PITCH_MAX, PITCH_MAX)


func frame() -> void:
	camera.basis = Basis.IDENTITY
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	_dragon_key = []
	var bounds: AABB = rd_bounds()
	var mid: Vector3 = bounds.get_center()
	var tangent: float = tan(deg_to_rad(camera.fov) * 0.5)
	# (vs1) The retired framing: the solid's larger extent is DIAL_FILL of the
	# creature circle's diameter (field side x sqrt 2), never past the field.
	var want: float = minf(DIAL_FILL * minf(field.size.x, field.size.y) * sqrt(2.0), 0.95 * minf(field.size.x, field.size.y))
	var per_pixel: float = maxf(bounds.size.x, bounds.size.y) / maxf(1.0, want)
	var z: float = per_pixel * size.y / (2.0 * tangent) + bounds.size.z * 0.5
	var world_per_px: float = 2.0 * tangent * z / size.y
	var screen_mid: Vector2 = field.get_center()
	camera.position = mid + Vector3((size.x * 0.5 - screen_mid.x) * world_per_px,
		(screen_mid.y - size.y * 0.5) * world_per_px, z)


## Hit the real projected tips and struts, not a second 2D geometry.
func hit_at(p: Vector2, box: Vector2) -> Dictionary:
	if not is_inside_tree():
		return {}
	var point: Vector2 = p * Vector2(size) / box
	var brain: Node3D = creature.body.brain
	# Orig creature_ball_3d.gd 893-902: a touch on the body throws it away
	# from the finger.
	if field.has_point(point):
		var v: Vector2 = (point - field.get_center()) / maxf(1.0, field.size.x * 0.5)
		brain.apply_touch_impulse(Vector3(v.x, -v.y, 0.6), 1.3)
	# Scale the tip target to the projected body, so it cannot swallow the struts.
	var span: float = 0.0
	for tip: MeshInstance3D in brain.tips:
		span = maxf(span, camera.unproject_position(tip.global_position).distance_to(camera.unproject_position(brain.global_position)))
	var tip_radius: float = minf(14.0, span * 0.12)
	for tip: MeshInstance3D in brain.tips:
		if point.distance_to(camera.unproject_position(tip.global_position)) <= tip_radius:
			return {"do": "anchor"}
	for i in range(brain.struts.size()):
		var rod: MeshInstance3D = brain.struts[i]
		if not rod.visible:
			continue
		var a: Vector2 = camera.unproject_position(rod.to_global(Vector3(0,-0.5,0)))
		var b: Vector2 = camera.unproject_position(rod.to_global(Vector3(0,0.5,0)))
		if point.distance_to(Geometry2D.get_closest_point_to_segment(point,a,b)) <= 10.0:
			return {"do": "strut", "i": i}
	return {}
