extends SubViewport
## A real 3D world, supplied to the UI by the integration shell.
const Creature = preload("res://scripts/creature/creature.gd")
const Character = preload("res://scripts/creature/hexy_character_3d.gd")
const Drive = preload("res://scripts/creature/drive.gd")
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
const DIAL_FILL: float = 0.9 * 0.5704 / 0.92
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
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("0f1520")
	env.glow_enabled = true
	env.glow_intensity = 0.6
	env.glow_bloom = 0.25
	world.environment = env
	add_child(world)
	key.name = "Key"
	# K2: transpose the source's mistaken column basis: upper-right light.
	key.transform = Transform3D(Basis(Vector3(0.866025,-0.353553,0.353553),
		Vector3(0,0.707107,0.707107),Vector3(-0.5,-0.612372,0.612372)).transposed(), Vector3(2,4,3))
	key.light_color = Color(0.9,0.95,1)
	key.light_energy = 1.2
	key.shadow_enabled = false
	add_child(key)
	fill.name = "Fill"
	fill.transform = Transform3D(Basis(Vector3(-0.707107,0,-0.707107),
		Vector3(0,1,0),Vector3(0.707107,0,-0.707107)).transposed(), Vector3(-2,-2,-2))
	fill.light_color = Color(0.2,0.6,1)
	fill.light_energy = 0.6
	fill.shadow_enabled = false
	add_child(fill)
	add_child(creature)
	# K3: camera is a sibling, never underneath the breathing creature.
	camera.name = "Eye"
	camera.fov = 52.0
	camera.current = true
	camera.near = 0.001
	add_child(camera)
	frame()


func set_growth(phase: int) -> void:
	creature.body.set_growth(phase)
	frame()


func set_evidence(evidence: Dictionary) -> void:
	set_growth(Character.growth_from_evidence(evidence))

func set_corners(lit: Array) -> void:
	creature.body.brain.set_corners(lit, TIP_CORNER)


## One tick's drive (scripts/creature/drive.gd) handed to the parts.
func drive(tick_drive: Dictionary) -> void:
	_last_drive = tick_drive
	var d: Dictionary = Drive.scrubbed(tick_drive, scrub_bits)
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


## The orbit eases toward orbit_to (home is 0); at rest nothing runs.
func _process(delta: float) -> void:
	var y: float = creature.rotation.y
	if is_equal_approx(y, orbit_to):
		set_process(false)
		return
	creature.rotation.y = orbit_to if absf(y - orbit_to) < 0.001 else lerpf(y, orbit_to, minf(1.0, delta * ORBIT_RATE))


static func signature(d: Dictionary) -> Array:
	var q: Callable = func(v: Variant, step: float) -> Variant:
		return roundi(float(v) / step) if (v is float or v is int) else null
	var g: Variant = d.get("gravity")
	return [d.get("lines"), d.get("moving"), d.get("state"), d.get("thinking"),
		q.call(d.get("octopamine"), 0.02), q.call(d.get("dopamine"), 0.02), q.call(d.get("calm"), 0.02),
		q.call(d.get("curl"), 0.02), q.call(d.get("dwell"), 0.1), q.call(d.get("walk_speed"), 0.02),
		(g as Vector3).snapped(Vector3.ONE * 0.5) if g is Vector3 else null]


func show_in(box: Vector2, target: Rect2, active: bool, pixel_scale: float = 1.0) -> void:
	var pixels: Vector2 = box * pixel_scale
	size = Vector2i(maxi(2, int(pixels.x)), maxi(2, int(pixels.y)))
	field = Rect2(target.position * pixel_scale, target.size * pixel_scale)
	render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	creature.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	frame()


func frame() -> void:
	var bounds: AABB = creature.body.visible_bounds()
	var mid: Vector3 = bounds.get_center()
	var tangent: float = tan(deg_to_rad(camera.fov) * 0.5)
	# (vs1) The retired framing: the solid's larger extent is DIAL_FILL of the
	# creature circle's diameter (field side x sqrt 2), never past the field.
	var want: float = minf(DIAL_FILL * minf(field.size.x, field.size.y) * sqrt(2.0), 0.9 * minf(field.size.x, field.size.y))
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
