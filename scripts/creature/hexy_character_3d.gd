extends Node3D
## THE BODY: the original HexyCharacter3D (D:/GitHub/hexy/scripts/creature/
## hexy_character_3d.gd) on the port's cells: eleven rhombic glass cells, each
## with its tensegrity joint inside (the head holds the icosahedron brain), the
## ten links, and the original's motion carried whole:
##   gaits        IDLE breath, WALK stride, SQUAT, ALERT, SLEEP: per-cell
##                offsets carried down the original's chain (orig 571-733)
##   lean         gravity leans the body and carries the gaze (orig 1229-1235)
##   look         the head turns toward the gaze, clamped (orig 811-829)
##   hesitation   a held breath and a lean back, decaying (orig 1244-1263)
##   tension      the joints' cords pulse with the breath (orig 840-847)
##   ligaments    per link: 4 capsule + 2 cruciate tendons and the two face
##                rims, coloured by strain (orig 928-1172)
##   wire edges   the rhombi's dark outline on each shell (orig 409-464)
## Who drives each is in scripts/creature/drive.gd. What the port keeps of its
## own: the equal FCC cells (K5) and the glass skin (D22), not the original's
## overlapping offsets and opaque crystal shader.
const Geometry = preload("res://scripts/creature/cell_geometry.gd")
const Members = preload("res://scripts/creature/members.gd")
const Joint = preload("res://scripts/creature/rd_tensegrity_joint_3d.gd")
const Ball = preload("res://scripts/creature/creature_ball_3d.gd")
enum Growth { EGG, HATCHLING, PUP, COMPANION, ELDER }
enum State { IDLE, WALK, SQUAT, ALERT, SLEEP }
## FCC: integer triples of even parity. The rhombic cell is its Voronoi
## region: |x|+|y|, |x|+|z|, |y|+|z| <= half_width. A face neighbour differs
## by a permutation of (+/-1,+/-1,0). Spine alternates depth; limbs branch
## down/out. Reflection x -> -x exchanges left/right. No source offsets.
## This is the only position/phase table (name, grid point, first phase).
const CELLS: Array = [
	["head", Vector3i(0,2,0), Growth.EGG],
	["chest_neck", Vector3i(0,1,-1), Growth.HATCHLING],
	["pelvis", Vector3i(0,0,0), Growth.HATCHLING],
	["shoulder_left", Vector3i(-1,0,-1), Growth.PUP],
	["shoulder_right", Vector3i(1,0,-1), Growth.PUP],
	["thigh_left", Vector3i(-1,-1,0), Growth.COMPANION],
	["thigh_right", Vector3i(1,-1,0), Growth.COMPANION],
	["arm_left", Vector3i(-2,-1,-1), Growth.ELDER],
	["arm_right", Vector3i(2,-1,-1), Growth.ELDER],
	["foot_left", Vector3i(-1,-2,1), Growth.ELDER],
	["foot_right", Vector3i(1,-2,1), Growth.ELDER],
]
## [parent, child]: the original's chain (orig 294-355), pelvis the root.
const LINKS: Array = [["pelvis","chest_neck"], ["chest_neck","head"],
	["chest_neck","shoulder_left"], ["chest_neck","shoulder_right"],
	["shoulder_left","arm_left"], ["shoulder_right","arm_right"],
	["pelvis","thigh_left"], ["pelvis","thigh_right"],
	["thigh_left","foot_left"], ["thigh_right","foot_right"]]
## Orig 43-49, 66-68.
const ACCEL_LEAN: float = 0.16
const ACCEL_FOLLOW: float = 6.0
const GRAVITY_MSS: float = 9.80665
const HESITATE_LEAN: float = 0.10
const HESITATE_DECAY: float = 2.2
const HESITATE_PAUSE: float = 0.35
const BREATHING_AMPLITUDE: float = 0.022
const TENSION: float = 1.0
const STEP_S: float = 1.0 / 30.0
var _due: float = 0.0
var growth: int = Growth.EGG
var cells: Dictionary = {}
var shells: Dictionary = {}
var joints: Dictionary = {}
var links: Array[MeshInstance3D] = []
var brain: Node3D
## The drive: the gait, its breath rate (null: no breath), the stride rate,
## the gravity (null: no lean), the hesitation.
var state: int = State.IDLE
var breathing_rate: Variant = null
var walk_speed: float = 0.0
var gravity: Variant = null
var hesitation: float = 0.0
## The glass (orig creature_ball_3d.gd 612-621): its alpha by dopamine (null:
## the floor, 0.14), gold by the startle curl, a yellow pulse while a line
## turns, a cyan one while thinking.
var dopamine: Variant = null
var curl: float = 0.0
var line_moving: bool = false
var thinking: bool = false
var _displaced: bool = false
var lean: Vector2 = Vector2.ZERO
var look_target: Vector3 = Vector3(0, 0.2, 1.5)
var anim_time: float = 0.0
var gait_phase: float = 0.0
## Each cell's offset from its rest point this step (its own, not the chain's).
var offsets: Dictionary = {}
var ligament_mesh: ImmediateMesh = ImmediateMesh.new()
var ligament_node := MeshInstance3D.new()
## Per link: {a, b, pts_a, pts_b, rest_capsule[4], rest_cruciate[2]}.
var ligaments: Array[Dictionary] = []
var _rest: Dictionary = {}
var _parent: Dictionary = {}


func _init() -> void:
	var glass: StandardMaterial3D = Geometry.glass()
	var wire := StandardMaterial3D.new()
	wire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire.albedo_color = Color(0.20, 0.22, 0.25, 0.95)
	wire.render_priority = 1
	for row in CELLS:
		var part: String = row[0]
		var cell := Node3D.new()
		cell.name = part
		cell.position = Vector3(row[1]) * Geometry.HALF_WIDTH
		_rest[part] = cell.position
		offsets[part] = Vector3.ZERO
		add_child(cell)
		cells[part] = cell
		var shell := MeshInstance3D.new()
		shell.name = "Shell"
		shell.mesh = Geometry.part_mesh(part)
		shell.material_override = glass.duplicate()
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cell.add_child(shell)
		shells[part] = shell
		var edges := MeshInstance3D.new()
		edges.name = "WireEdges"
		edges.mesh = wire_edges(shell.mesh)
		edges.material_override = wire
		edges.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shell.add_child(edges)
		var joint: Node3D = Ball.new() if part == "head" else Joint.new()
		joint.name = "Brain" if part == "head" else "Joint"
		joint.scale = Vector3.ONE * Geometry.HALF_WIDTH
		cell.add_child(joint)
		joints[part] = joint
		if part == "head":
			brain = joint
	for pair in LINKS:
		_parent[pair[1]] = pair[0]
		var rod: MeshInstance3D = Members.rod(self, "%s_%s" % pair, 0.0005, Members.material(Color("33d9ff")))
		Members.endpoints(rod, cells[pair[0]].position, cells[pair[1]].position)
		links.append(rod)
		ligaments.append(_ligament(pair[0], pair[1]))
	var lig_mat := StandardMaterial3D.new()
	lig_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lig_mat.vertex_color_use_as_albedo = true
	lig_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lig_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	lig_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	ligament_node.name = "Ligaments"
	ligament_node.mesh = ligament_mesh
	ligament_node.material_override = lig_mat
	ligament_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ligament_node)
	set_growth(Growth.EGG)


## The rhombi's outline: an edge whose two triangles are not coplanar (orig
## 409-456, dot < 0.95).
static func wire_edges(mesh: Mesh) -> ArrayMesh:
	var verts: PackedVector3Array = mesh.get_mesh_arrays()[Mesh.ARRAY_VERTEX]
	var normals: Dictionary = {}
	for t in range(0, verts.size() - 2, 3):
		var n: Vector3 = (verts[t + 1] - verts[t]).cross(verts[t + 2] - verts[t]).normalized()
		for e in [[verts[t], verts[t + 1]], [verts[t + 1], verts[t + 2]], [verts[t + 2], verts[t]]]:
			var a: Vector3 = (e[0] as Vector3).snapped(Vector3.ONE * 0.0001)
			var b: Vector3 = (e[1] as Vector3).snapped(Vector3.ONE * 0.0001)
			var key: Array = [a, b] if a < b else [b, a]
			if not normals.has(key):
				normals[key] = []
			normals[key].append(n)
	var lines := PackedVector3Array()
	for key: Array in normals:
		var ns: Array = normals[key]
		if ns.size() == 1 or (ns[0] as Vector3).dot(ns[1]) < 0.95:
			lines.append(key[0])
			lines.append(key[1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = lines
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	return out


static func _corners(mesh: Mesh) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for v: Vector3 in mesh.get_mesh_arrays()[Mesh.ARRAY_VERTEX]:
		if not out.any(func(p: Vector3) -> bool: return p.distance_to(v) < 0.000001):
			out.append(v)
	return out


## The shared face of a link (orig 984-1074): the four corners of `a` that
## coincide with four of `b` at rest, paired, and their rest lengths.
func _ligament(a: String, b: String) -> Dictionary:
	var pa: Array[Vector3] = []
	var pb: Array[Vector3] = []
	var offset: Vector3 = _rest[b] - _rest[a]
	for ca in _corners(shells[a].mesh):
		for cb in _corners(shells[b].mesh):
			if ca.distance_to(cb + offset) < 0.00001:
				pa.append(ca)
				pb.append(cb)
	# Around the rhombus, so 0-2 and 1-3 are its diagonals.
	if pa.size() == 4:
		var centre: Vector3 = (pa[0] + pa[1] + pa[2] + pa[3]) * 0.25
		var normal: Vector3 = centre.normalized()
		var ref: Vector3 = (pa[0] - centre).normalized()
		var order: Array = [0, 1, 2, 3]
		order.sort_custom(func(i: int, j: int) -> bool:
			return ref.signed_angle_to(pa[i] - centre, normal) < ref.signed_angle_to(pa[j] - centre, normal))
		var sa: Array[Vector3] = []
		var sb: Array[Vector3] = []
		for i: int in order:
			sa.append(pa[i])
			sb.append(pb[i])
		pa = sa
		pb = sb
	var rest_capsule: Array[float] = []
	for i in range(pa.size()):
		rest_capsule.append((pa[i] + _rest[a]).distance_to(pb[i] + _rest[b]))
	var rest_cruciate: Array[float] = []
	if pa.size() == 4:
		rest_cruciate = [(pa[0] + _rest[a]).distance_to(pb[2] + _rest[b]), (pa[1] + _rest[a]).distance_to(pb[3] + _rest[b])]
	return {"a": a, "b": b, "pts_a": pa, "pts_b": pb, "rest_capsule": rest_capsule, "rest_cruciate": rest_cruciate}


func set_growth(g: int) -> void:
	growth = clampi(g, Growth.EGG, Growth.ELDER)
	for row in CELLS:
		cells[row[0]].visible = int(row[2]) <= growth
	for i in range(LINKS.size()):
		links[i].visible = cells[LINKS[i][0]].visible and cells[LINKS[i][1]].visible
	draw_ligaments()


func is_cell_grown(part: String) -> bool:
	return cells.has(part) and cells[part].visible


## Ligaments whose both cells are grown (0/2/4/6/10 of 10, orig 891-896).
func ligaments_visible() -> int:
	var n: int = 0
	for lig in ligaments:
		if is_cell_grown(lig.a) and is_cell_grown(lig.b):
			n += 1
	return n


func visible_bounds() -> AABB:
	var out: AABB = AABB(_rest.head, Vector3.ZERO)
	for part: String in cells:
		if cells[part].visible:
			out = out.expand(_rest[part] - Vector3.ONE * Geometry.HALF_WIDTH)
			out = out.expand(_rest[part] + Vector3.ONE * Geometry.HALF_WIDTH)
	return out


## Orig 1244: a held breath; the stronger of two holds.
func hesitate(strength: float = 1.0) -> void:
	hesitation = maxf(hesitation, clampf(strength, 0.0, 1.0))


## Something moves: the step has work to do.
func moving() -> bool:
	return breathing_rate != null or state != State.IDLE or gravity != null or hesitation > 0.0 \
		or lean.length_squared() > 1e-8


## One physics step (orig _process 535-569), the step bounded.
func step(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	var clock: float = dt * (1.0 - clampf(hesitation, 0.0, 1.0) * (1.0 - HESITATE_PAUSE))
	anim_time = fmod(anim_time + clock, 3600.0)
	_lean(dt)
	_hesitation(dt)
	for part: String in offsets:
		offsets[part] = Vector3.ZERO
	match state:
		State.WALK: _walk(clock)
		State.SQUAT: _squat()
		State.ALERT: _alert()
		State.SLEEP: _sleep()
		_: _idle()
	_displaced = false
	for part: String in cells:
		cells[part].position = _rest[part] + chain_offset(part)
		_displaced = _displaced or not cells[part].position.is_equal_approx(_rest[part])
	for i in range(LINKS.size()):
		Members.endpoints(links[i], cells[LINKS[i][0]].position, cells[LINKS[i][1]].position)
	_look(dt)
	_displaced = _displaced or absf(cells.head.rotation.y) > 1e-4 or lean != Vector2.ZERO
	_tension()
	glass_colour()
	draw_ligaments()


## Orig creature_ball_3d.gd 612-621 on every cell's glass.
func glass_colour() -> void:
	var alpha: float = lerpf(0.14, 0.28, clampf(float(dopamine), 0.0, 1.0)) if dopamine != null else 0.14
	var col: Color = Color(0.15, 0.72, 0.88, alpha).lerp(Color(0.96, 0.75, 0.22, alpha + 0.12), curl)
	if line_moving:
		col = col.lerp(Color(1.0, 0.95, 0.40, alpha + 0.18), (sin(anim_time * 8.0) * 0.5 + 0.5) * 0.45)
	elif thinking:
		col = col.lerp(Color(0.3, 0.9, 1.0, alpha + 0.15), (sin(anim_time * 5.0) * 0.5 + 0.5) * 0.4)
	for shell: MeshInstance3D in shells.values():
		(shell.material_override as StandardMaterial3D).albedo_color = col


## A cell's offset with its ancestors' (the original's nodes are nested).
func chain_offset(part: String) -> Vector3:
	var out: Vector3 = offsets[part]
	var p: String = part
	while _parent.has(p):
		p = _parent[p]
		out += offsets[p]
	return out


## The breath this instant (orig 573); none without a rate.
func _breath(rate: Variant, amplitude: float) -> float:
	return sin(anim_time * float(rate)) * amplitude if rate != null else 0.0


func _idle() -> void:
	var b: float = _breath(breathing_rate, BREATHING_AMPLITUDE)
	offsets.chest_neck = Vector3(0, b, 0)
	offsets.pelvis = Vector3(0, -b * 0.35, 0)
	# The chest carries the shoulders up with it in the original's chain.
	offsets.shoulder_left = Vector3(-b * 0.25, 0, 0)
	offsets.shoulder_right = Vector3(b * 0.25, 0, 0)
	offsets.arm_left = Vector3(-b * 0.15, 0, 0)
	offsets.arm_right = Vector3(b * 0.15, 0, 0)


func _walk(clock: float) -> void:
	gait_phase = fmod(gait_phase + clock * walk_speed * TAU, TAU)
	var phi: float = gait_phase
	var px: float = sin(phi) * 0.006
	offsets.pelvis = Vector3(px, absf(sin(phi)) * 0.010 - 0.004, 0)
	offsets.chest_neck = Vector3(-px * 0.35, 0.002, 0)
	for side in [["left", 0.0], ["right", PI]]:
		var p: float = phi + float(side[1])
		var d := Vector3(0, maxf(0.0, -cos(p)) * 0.024, sin(p) * 0.040)
		offsets["thigh_" + side[0]] = d * 0.5
		offsets["foot_" + side[0]] = d * 0.5
	var swing: float = -sin(phi) * 0.022
	offsets.shoulder_left = Vector3(0, 0, swing * 0.45)
	offsets.arm_left = Vector3(0, 0, swing * 0.55)
	offsets.shoulder_right = Vector3(0, 0, -swing * 0.45)
	offsets.arm_right = Vector3(0, 0, -swing * 0.55)


func _squat() -> void:
	offsets.pelvis = Vector3(0, -0.026 + sin(anim_time * 2.0) * 0.003, 0)
	offsets.chest_neck = Vector3(0, -0.008, 0.005)
	offsets.thigh_left = Vector3(-0.008, 0.013, 0)
	offsets.foot_left = Vector3(0.008, 0.013, 0)
	offsets.thigh_right = Vector3(0.008, 0.013, 0)
	offsets.foot_right = Vector3(-0.008, 0.013, 0)
	for part in ["shoulder_left", "arm_left", "shoulder_right", "arm_right"]:
		offsets[part] = Vector3(0, 0, 0.012)


func _alert() -> void:
	var b: float = sin(anim_time * 4.2) * 0.006
	offsets.pelvis = Vector3(0, 0.010 + b, 0)
	offsets.chest_neck = Vector3(0, 0.016 + b, 0)
	offsets.head = Vector3(0, 0.005, 0)
	offsets.shoulder_left = Vector3(-0.004, 0.004, 0)
	offsets.arm_left = Vector3(-0.004, 0.004, 0)
	offsets.shoulder_right = Vector3(0.004, 0.004, 0)
	offsets.arm_right = Vector3(0.004, 0.004, 0)


func _sleep() -> void:
	var b: float = sin(anim_time * 0.8) * 0.008
	offsets.pelvis = Vector3(0, -0.020 + b, 0)
	offsets.chest_neck = Vector3(0, -0.012 + b, 0)
	offsets.head = Vector3(0, -0.006, 0)
	offsets.thigh_left = Vector3(-0.005, 0.008, 0)
	offsets.foot_left = Vector3(0.005, 0.008, 0)
	offsets.thigh_right = Vector3(0.005, 0.008, 0)
	offsets.foot_right = Vector3(-0.005, 0.008, 0)


## Orig 1229-1235: the phone's tilt leans the body and carries the gaze; no
## gravity, the lean lets go.
func _lean(dt: float) -> void:
	var g: Vector3 = (gravity as Vector3) / GRAVITY_MSS if gravity is Vector3 else Vector3.ZERO
	var follow: float = clampf(ACCEL_FOLLOW * dt, 0.0, 1.0)
	lean = lean.lerp(Vector2(clampf(g.x, -1.0, 1.0), clampf(g.z, -1.0, 1.0)), follow)
	if lean.length_squared() < 1e-8:
		lean = Vector2.ZERO
	rotation.z = -lean.x * ACCEL_LEAN
	rotation.x = lean.y * ACCEL_LEAN
	look_target = Vector3(lean.x * 0.6, 0.2 + lean.y * 0.3, 1.5)


## Orig 1257-1263: lean back, the gaze lifts, then it lets go.
func _hesitation(dt: float) -> void:
	if hesitation <= 0.0005:
		hesitation = 0.0
		return
	rotation.x -= hesitation * HESITATE_LEAN
	look_target.y += hesitation * 0.15
	hesitation *= exp(-HESITATE_DECAY * dt)


## Orig 811-829: the head turns toward the gaze (yaw 55, pitch 35 degrees).
func _look(dt: float) -> void:
	var head: Node3D = cells.head
	if state == State.SLEEP:
		return
	var to: Vector3 = (look_target - head.position).normalized()
	var yaw: float = clampf(atan2(-to.x, to.z), -deg_to_rad(55.0), deg_to_rad(55.0))
	var pitch: float = clampf(atan2(to.y, to.z), -deg_to_rad(35.0), deg_to_rad(35.0))
	var k: float = clampf(dt * 5.0, 0.0, 1.0)
	head.rotation.y = lerpf(head.rotation.y, yaw, k)
	head.rotation.x = lerpf(head.rotation.x, -pitch, k)


## Orig 840-847: the joints' cords pulse with the breath; no breath, rest.
func _tension() -> void:
	var pulse: float = 1.0
	if breathing_rate != null:
		pulse = (sin(anim_time * float(breathing_rate) * 2.0) * 0.5 + 0.5) * 0.35 + 0.85
	for part: String in joints:
		if part != "head":
			joints[part].cord_tension = TENSION * pulse


## Orig 1076-1159: per grown link, 4 capsule and 2 cruciate tendons and both
## face rims, each coloured by its strain against its rest length.
func draw_ligaments() -> void:
	ligament_mesh.clear_surfaces()
	if ligaments_visible() == 0:
		return
	ligament_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var base := Color(0.2, 0.88, 1.0, 0.85 * TENSION)
	var rim := Color(0.2, 0.9, 1.0, 0.35 * TENSION)
	for lig in ligaments:
		if lig.pts_a.size() != 4 or not is_cell_grown(lig.a) or not is_cell_grown(lig.b):
			continue
		var ta: Transform3D = cells[lig.a].transform
		var tb: Transform3D = cells[lig.b].transform
		var wa: Array[Vector3] = []
		var wb: Array[Vector3] = []
		for i in range(4):
			wa.append(ta * (lig.pts_a[i] as Vector3))
			wb.append(tb * (lig.pts_b[i] as Vector3))
		for i in range(4):
			_segment(wa[i], wb[i], strain_colour(wa[i].distance_to(wb[i]), lig.rest_capsule[i], base))
		for d in range(2):
			_segment(wa[d], wb[d + 2], strain_colour(wa[d].distance_to(wb[d + 2]), lig.rest_cruciate[d], base))
		for i in range(4):
			_segment(wa[i], wa[(i + 1) % 4], rim)
			_segment(wb[i], wb[(i + 1) % 4], rim)
	ligament_mesh.surface_end()


func _segment(a: Vector3, b: Vector3, c: Color) -> void:
	ligament_mesh.surface_set_color(c)
	ligament_mesh.surface_add_vertex(a)
	ligament_mesh.surface_set_color(c)
	ligament_mesh.surface_add_vertex(b)


## Orig 1118 and 1161-1172; the rest floor 0.015 is the original's in its
## units, scaled to the port's cell (0.055 / 0.078).
static func strain_colour(length: float, rest: float, base: Color) -> Color:
	var strain: float = (length - rest) / maxf(rest, 0.015 * Geometry.HALF_WIDTH / 0.078)
	var col: Color = base
	if strain > 0.05:
		col = base.lerp(Color(1.0, 0.35, 0.65, 0.95), clampf((strain - 0.05) * 2.5, 0.0, 1.0))
	elif strain < -0.05:
		col = base.lerp(Color(0.1, 0.45, 0.85, 0.4), clampf((-strain - 0.05) * 2.0, 0.0, 0.6))
	col.a = clampf(col.a * TENSION, 0.15, 1.0)
	return col


## At most 30 steps a second, whatever the frame rate (the A22's budget).
func _process(delta: float) -> void:
	_due += delta
	if _due < STEP_S:
		return
	if moving():
		step(_due)
	_due = 0.0


static func growth_from_evidence(stats: Dictionary) -> int:
	if bool(stats.get("mock", false)):
		return Growth.EGG
	return growth_from_stats(int(stats.get("skills", 0)), int(stats.get("tendency_days", 0)),
		float(stats.get("reply_rate", 0.0)), int(stats.get("surprise_falling_weeks", 0)))


static func growth_from_stats(skills: int, tendency_days: int, reply_rate: float, surprise_falling_weeks: int) -> int:
	if skills <= 0:
		return Growth.EGG
	if tendency_days >= 7 and reply_rate >= 0.5 and surprise_falling_weeks >= 4:
		return Growth.ELDER
	if tendency_days >= 7 and reply_rate >= 0.5:
		return Growth.COMPANION
	if tendency_days >= 7:
		return Growth.PUP
	return Growth.HATCHLING
