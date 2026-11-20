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
## (owner build 159) The dragon stands in the ball's disc on every face; its
## framing radius (elder: centroids reach 0.31, x2 scale, plus a cell).
const DRAGON_HOME: bool = true
const DRAGON_R: float = 0.85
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
## (owner on 367e2f7) Holds the dragon on its legs (see _init); the orbit turns rd_root.
var rd_upright := Node3D.new()
const DRAGON_UPRIGHT: Vector3 = Vector3(-PI * 0.5, PI * 0.5, 0.0)
## The contact shadow in the model's frame: under the feet (model -z), not under its -y (the tail).
const DRAGON_SHADOW_AT: Vector3 = Vector3(0.0, -0.08, -0.13)
var rd: Node3D = RdBody.new()
var _rd_gravity: Vector3 = Vector3.ZERO
## Tip0 through Tip11, in construction order, carry corners 1 through 12.
const TIP_CORNER: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
var creature: Node3D = Creature.new()
var camera := Camera3D.new()
var key := DirectionalLight3D.new()
var fill := DirectionalLight3D.new()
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
	# (hm1) the retired RD page's glow (ui/rd_build_sheet.gd).
	env.glow_intensity = 0.85
	env.glow_bloom = 0.28
	# (connect refactor, build 114: the creature dark and flat on Connect) a soft ambient so the
	# side away from the key light is never black, the same on every face
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.56, 0.7, 0.85)
	env.ambient_light_energy = 0.55
	world.environment = env
	add_child(world)
	key.name = "Key"
	# K2: transpose the source's mistaken column basis: upper-right light.
	key.transform = Transform3D(Basis(Vector3(0.866025,-0.353553,0.353553),
		Vector3(0,0.707107,0.707107),Vector3(-0.5,-0.612372,0.612372)).transposed(), Vector3(2,4,3))
	key.light_color = Color(0.95, 0.98, 1.0)
	key.light_energy = 1.35
	key.shadow_enabled = false
	add_child(key)
	fill.name = "Fill"
	fill.transform = Transform3D(Basis(Vector3(-0.707107,0,-0.707107),
		Vector3(0,1,0),Vector3(0.707107,0,-0.707107)).transposed(), Vector3(-2,-2,-2))
	fill.light_color = Color(0.35, 0.65, 0.85)
	fill.light_energy = 0.7
	fill.shadow_enabled = false
	add_child(fill)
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
	rd.set("light_gate", true)
	# (hm1) the breath seen at rest on the A22 (bg1: >= 1 mm), twice the page's 0.022.
	rd.set("breathing_amplitude", 0.044)
	# (owner on 367e2f7) THE DRAGON'S OWN REFERENCE, read from dragon_data's tree: the
	# spine runs along the model's y (head +y, tail -y) and both leg chains leave the
	# pelvis toward -z (leg_*_2 at z -0.0825, the feet). So the model's +z is UP
	# (away from the feet) and its +y is FORWARD: a quarter turn about x stands it on
	# its legs, the tail behind, level; a quarter turn about y shows its side.
	rd_upright.name = "RdUpright"
	if DRAGON_HOME:
		rd_upright.rotation = DRAGON_UPRIGHT
	rd_root.add_child(rd_upright)
	rd_upright.add_child(rd)
	# K3: camera is a sibling, never underneath the breathing creature.
	camera.name = "Eye"
	camera.fov = 44.0
	camera.current = true
	camera.near = 0.001
	add_child(camera)
	frame()


func set_growth(phase: int) -> void:
	growth_phase = phase
	# (cl1) the egg (day one, growth EGG = 0, or no phase yet) is the rhombic dodecahedron.
	ball.set_geometry_mode(Ball.GeometryMode.RHOMBIC_DODECAHEDRON if phase <= Character.Growth.EGG else Ball.GeometryMode.VECTOR_EQUILIBRIUM)
	creature.body.set_growth(phase)
	rd.call("set_growth", phase)
	frame()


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
var active_now: bool = false


## The orbit eases toward orbit_to (home is 0); at rest nothing runs but the cost line.
func _process(delta: float) -> void:
	_dragon_camera_step(delta)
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
		rd.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	else:
		ball.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
		rd.process_mode = Node.PROCESS_MODE_DISABLED
		rd_root.visible = false
	active_now = active
	if DRAGON_HOME:
		# the framing is redone only when the disc or the box changes (or the first time)
		var key: Array = [ball_disc, size]
		var sh: Variant = rd.get("ground_shadow_mesh_inst")
		if sh is Node3D and is_instance_valid(sh):
			(sh as Node3D).position = DRAGON_SHADOW_AT
		if not _legible:
			_legible = true
			rd.call("legible_home")
		if key != _dragon_disc_key:
			_frame_dragon(_dragon_framed_phase < 0)
			_dragon_disc_key = key
		set_process(true)
	else:
		_frame_ball()


## (owner builds 163-164) THE DRAGON'S FRAMING. The body keeps its own
## authored pose, upright on the floor; only the CAMERA moves: an elevated 3/4
## orbit (DRAGON_YAW around, DRAGON_PITCH down) looking at the phase body.
## The framing is computed ONCE per phase from the body's rest box (the phase
## change, never each frame: breathing and mood never move the camera), its
## largest half-extent DRAGON_FILL of the disc; a phase change eases the camera
## there (DRAGON_ZOOM_RATE a second) and then it stands still.
const DRAGON_FILL: float = 0.85
const DRAGON_ZOOM_RATE: float = 3.0
const DRAGON_YAW: float = 0.45
const DRAGON_PITCH: float = 0.22
var _dragon_cam_to: Transform3D = Transform3D.IDENTITY
var _dragon_h_to: Vector2 = Vector2.ZERO
var _dragon_framed_phase: int = -1
var _dragon_settled: bool = false
var _dragon_disc_key: Array = []
var _legible: bool = false


func _frame_dragon(instant: bool) -> void:
	if not ball_disc.has_area():
		return
	var bounds: AABB = rd_bounds(true)
	var c: Vector3 = bounds.get_center()
	var radius: float = maxf(maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z)) * 0.5, 0.01)
	var half: float = deg_to_rad(camera.fov) * 0.5
	var want_px: float = DRAGON_FILL * minf(ball_disc.size.x, ball_disc.size.y) * 0.5
	# the sphere's radius spans want_px of the viewport's height
	var dist: float = radius * size.y / (2.0 * tan(half) * want_px)
	var dir := Vector3(sin(DRAGON_YAW) * cos(DRAGON_PITCH), sin(DRAGON_PITCH), cos(DRAGON_YAW) * cos(DRAGON_PITCH))
	var eye: Vector3 = c + dir * dist
	_dragon_cam_to = Transform3D(Basis.looking_at(c - eye, Vector3.UP), eye)
	var wpp: float = 2.0 * tan(half) * dist / size.y
	var mid: Vector2 = ball_disc.get_center()
	_dragon_h_to = Vector2((size.x * 0.5 - mid.x) * wpp, (mid.y - size.y * 0.5) * wpp)
	_dragon_framed_phase = int(rd.get("dragon_phase"))
	_dragon_settled = false
	if instant:
		_dragon_place(1.0)


func _dragon_place(a: float) -> void:
	camera.transform = camera.transform.interpolate_with(_dragon_cam_to, a)
	camera.h_offset = lerpf(camera.h_offset, _dragon_h_to.x, a)
	camera.v_offset = lerpf(camera.v_offset, _dragon_h_to.y, a)
	if camera.transform.origin.distance_to(_dragon_cam_to.origin) < 0.0005:
		camera.transform = _dragon_cam_to
		camera.h_offset = _dragon_h_to.x
		camera.v_offset = _dragon_h_to.y
		_dragon_settled = true


func _dragon_camera_step(delta: float) -> void:
	if not DRAGON_HOME or not rd_root.visible or _dragon_framed_phase < 0:
		return
	if int(rd.get("dragon_phase")) != _dragon_framed_phase:
		_frame_dragon(false)
	if not _dragon_settled:
		_dragon_place(minf(1.0, delta * DRAGON_ZOOM_RATE))


## (cl1) The camera puts the ball's BALL_R at the disc's radius, centred on the disc.
func _frame_ball() -> void:
	if not ball_disc.has_area():
		return
	var tangent: float = tan(deg_to_rad(camera.fov) * 0.5)
	var radius_px: float = ball_disc.size.x / 2.0 * BALL_FILL
	var z: float = (DRAGON_R if DRAGON_HOME else BALL_R) * size.y / (2.0 * tangent * radius_px)
	var world_per_px: float = 2.0 * tangent * z / size.y
	var mid: Vector2 = ball_disc.get_center()
	camera.position = Vector3((size.x * 0.5 - mid.x) * world_per_px, (mid.y - size.y * 0.5) * world_per_px, z)


## (cl1) A tap at p (box px): the original's push away from the finger when it lands on the
## ball's disc, and the strut under it ({"do": "source", "i": line} when the strut stands
## for one line, the vector equilibrium's six) or {}.
func ball_tap(p: Vector2, box: Vector2) -> Dictionary:
	var point: Vector2 = p * Vector2(size) / box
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
func rd_bounds(drawn_only: bool = false) -> AABB:
	var out: AABB = AABB()
	var any: bool = false
	for mi in (rd.get("shell_mesh_instances") as Dictionary).values():
		if not (mi is MeshInstance3D) or (mi as MeshInstance3D).mesh == null:
			continue
		if drawn_only and not (mi as MeshInstance3D).visible:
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
	rd_root.rotation.y += delta.x * ORBIT_PER_PX
	rd_root.rotation.x = clampf(rd_root.rotation.x + delta.y * ORBIT_PER_PX, -PITCH_MAX, PITCH_MAX)


func frame() -> void:
	# the dragon's orbit camera leaves a turn and offsets: this framing looks straight down -z
	camera.basis = Basis.IDENTITY
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	_dragon_disc_key = []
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
