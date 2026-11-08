extends Node3D
## THE BODY: the original HexyCharacter3D (D:/GitHub/hexy/scripts/creature/
## hexy_character_3d.gd) on the port's cells: eleven rhombic glass cells, each
## with its tensegrity joint inside (the head holds the vector equilibrium brain), the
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
## (vs1) The whole body shows from the first phase, as the retired version
## shows its creature (D:/GitHub/hexy glass/hud3.gd:1351-1365 frames the whole
## solid at once); the five phases gate each cell's LIGHT, not its presence: a
## cell not grown yet is drawn at UNGROWN_LIGHT (its glass, its outline, its
## links, its ligaments and its joint's cords dim; its joint's poles, hubs and
## struts stay unlit until it grows). is_cell_grown() is the gate, unchanged.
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
## (vs1) A cell not grown yet keeps this share of its light.
const UNGROWN_LIGHT: float = 0.3
## Per cell: grown at the current phase (the gate).
var grown: Dictionary = {}
var glass_mat: StandardMaterial3D
var dim_glass: StandardMaterial3D
var wire_mat: StandardMaterial3D
var dim_wire: StandardMaterial3D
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
## Liveliness (port, A22): 1 when the drive changes (Stage.drive -> wake),
## falling to 0 over SETTLE_S; the breath, the gait and the pulses are scaled
## by it, so constant drives settle the body to its rest pose and the steps
## stop. A part steps only while lively, hesitating, a joint rings, or the
## last step still moved something (settling).
const SETTLE_S: float = 4.0
const REST_EPS: float = 1e-5
var liveliness: float = 0.0
var _settling: bool = false
## Steps taken (the rest test counts them).
var steps_done: int = 0
## MultiMesh instances written and ligament redraws (the cost report).
var instances_written: int = 0
var ligament_draws: int = 0
var _cells_dirty: bool = true
var _joint_versions: Dictionary = {}
## The joints' members drawn as MultiMeshes: poles, hubs, three strut axes, cords.
var mm_poles := MultiMeshInstance3D.new()
var mm_hubs := MultiMeshInstance3D.new()
var mm_struts: Array[MultiMeshInstance3D] = []
var mm_cords := MultiMeshInstance3D.new()
var _joint_parts: Array[String] = []
## Per joint, whether its members were last uploaded shown (a hidden cell's collapse).
var members_shown: Dictionary = {}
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
	glass_mat = glass
	wire_mat = wire
	dim_glass = glass.duplicate() as StandardMaterial3D
	dim_glass.albedo_color.a *= UNGROWN_LIGHT
	dim_glass.rim *= UNGROWN_LIGHT
	dim_wire = wire.duplicate() as StandardMaterial3D
	dim_wire.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dim_wire.albedo_color.a *= UNGROWN_LIGHT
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
		shell.material_override = glass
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
	for part: String in joints:
		if part != "head":
			_joint_parts.append(part)
	_build_multimeshes()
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


func _multimesh(node: MultiMeshInstance3D, label: String, mesh: Mesh, count: int, mat: Material, colours: bool) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colours
	mm.mesh = mesh
	mm.instance_count = count
	node.name = label
	node.multimesh = mm
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


## Orig joint materials (rd_tensegrity_joint_3d.gd 129-229) on 6 MultiMeshes
## for all ten joints: 6 draw calls instead of 410 nodes.
func _build_multimeshes() -> void:
	var n: int = _joint_parts.size()
	var pole := SphereMesh.new()
	pole.radius = 0.018
	pole.height = 0.036
	pole.radial_segments = 12
	pole.rings = 6
	var hub := SphereMesh.new()
	hub.radius = 0.013
	hub.height = 0.026
	hub.radial_segments = 12
	hub.rings = 6
	_multimesh(mm_poles, "JointPoles", pole, n * 6, _metal(Joint.TIP_POLE, Joint.TIP_POLE_GLOW), false)
	_multimesh(mm_hubs, "JointHubs", hub, n * 8, _metal(Joint.TIP_HUB, Joint.TIP_HUB_GLOW), false)
	for axis in range(3):
		var rod := CylinderMesh.new()
		rod.top_radius = 0.013
		rod.bottom_radius = 0.013
		rod.height = 1.0
		rod.radial_segments = 8
		rod.rings = 1
		var node := MultiMeshInstance3D.new()
		var m: StandardMaterial3D = _metal(Joint.STRUT_COLOURS[axis][0], Joint.STRUT_COLOURS[axis][1])
		m.metallic = 0.90
		_multimesh(node, "JointStruts%d" % axis, rod, n, m, false)
		mm_struts.append(node)
	var cord := CylinderMesh.new()
	cord.top_radius = 0.004
	cord.bottom_radius = 0.004
	cord.height = 1.0
	cord.radial_segments = 6
	cord.rings = 1
	var cm := StandardMaterial3D.new()
	cm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cm.vertex_color_use_as_albedo = true
	cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_multimesh(mm_cords, "JointCords", cord, n * 24, cm, true)
	refresh_joints()


static func _metal(albedo: Color, glow: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.roughness = 0.25
	m.metallic = 0.85
	m.emission_enabled = true
	m.emission = glow
	return m


## Upload the joints' members where they changed (a joint redrew, a cell
## moved, the growth changed); a hidden cell's members collapse to nothing.
## Returns the instances written.
func refresh_joints() -> int:
	var written: int = 0
	var gone := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)
	for j in range(_joint_parts.size()):
		var part: String = _joint_parts[j]
		var joint: Node3D = joints[part]
		if not _cells_dirty and int(_joint_versions.get(part, -1)) == int(joint.version):
			continue
		_joint_versions[part] = joint.version
		var shown: bool = is_cell_grown(part)
		members_shown[part] = shown
		var base: Transform3D = cells[part].transform * joint.transform
		for i in range(14):
			var t: Transform3D = base * joint.tips[i] if shown else gone
			if i < 6:
				mm_poles.multimesh.set_instance_transform(j * 6 + i, t)
			else:
				mm_hubs.multimesh.set_instance_transform(j * 8 + i - 6, t)
		for a in range(3):
			mm_struts[a].multimesh.set_instance_transform(j, base * joint.struts[a] if shown else gone)
		for i in range(24):
			# (vs1) The cords of a cell not grown yet stay, at its dim light.
			mm_cords.multimesh.set_instance_transform(j * 24 + i, base * joint.cords[i])
			var cc: Color = joint.cord_colours[i]
			if not shown:
				cc.a *= UNGROWN_LIGHT
			mm_cords.multimesh.set_instance_color(j * 24 + i, cc)
		written += 41
	_cells_dirty = false
	instances_written += written
	return written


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
	# (vs1) Every cell present; the phase gates its light (see the header).
	for row in CELLS:
		var part: String = row[0]
		grown[part] = int(row[2]) <= growth
		cells[part].visible = true
		shells[part].material_override = glass_mat if grown[part] else dim_glass
		(shells[part].get_node("WireEdges") as MeshInstance3D).material_override = wire_mat if grown[part] else dim_wire
	for i in range(LINKS.size()):
		links[i].visible = true
		links[i].transparency = 0.0 if link_lit(i) else 1.0 - UNGROWN_LIGHT
	_cells_dirty = true
	if mm_cords.multimesh != null:
		refresh_joints()
	draw_ligaments()


func is_cell_grown(part: String) -> bool:
	return bool(grown.get(part, false))


## Link i lit: both its cells grown.
func link_lit(i: int) -> bool:
	return is_cell_grown(LINKS[i][0]) and is_cell_grown(LINKS[i][1])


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


## The drive changed: lively again.
func wake() -> void:
	liveliness = 1.0


## Something moves: the step has work to do (see SETTLE_S).
func moving() -> bool:
	if liveliness > 0.0 or hesitation > 0.0 or _settling:
		return true
	for part: String in _joint_parts:
		if joints[part].busy():
			return true
	return false


## One physics step (orig _process 535-569), the step bounded.
func step(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.05)
	steps_done += 1
	liveliness = maxf(0.0, liveliness - dt / SETTLE_S)
	var clock: float = dt * (1.0 - clampf(hesitation, 0.0, 1.0) * (1.0 - HESITATE_PAUSE))
	anim_time = fmod(anim_time + clock, 3600.0)
	var lean_before: Vector2 = lean
	var head_before: Vector3 = cells.head.rotation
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
	var moved: bool = false
	for part: String in cells:
		var to: Vector3 = _rest[part] + chain_offset(part) * liveliness
		moved = moved or cells[part].position.distance_squared_to(to) > REST_EPS * REST_EPS
		cells[part].position = to
	if moved:
		for i in range(LINKS.size()):
			Members.endpoints(links[i], cells[LINKS[i][0]].position, cells[LINKS[i][1]].position)
	_look(dt)
	moved = moved or cells.head.rotation.distance_squared_to(head_before) > REST_EPS * REST_EPS
	_settling = moved or lean.distance_squared_to(lean_before) > REST_EPS * REST_EPS
	_tension()
	for part: String in _joint_parts:
		if joints[part].busy():
			joints[part].step(dt)
	_cells_dirty = _cells_dirty or moved
	refresh_joints()
	glass_colour()
	if moved:
		draw_ligaments()


## Orig creature_ball_3d.gd 612-621 on every cell's glass.
func glass_colour() -> void:
	var alpha: float = lerpf(0.14, 0.28, clampf(float(dopamine), 0.0, 1.0)) if dopamine != null else 0.14
	var col: Color = Color(0.15, 0.72, 0.88, alpha).lerp(Color(0.96, 0.75, 0.22, alpha + 0.12), curl)
	if line_moving:
		col = col.lerp(Color(1.0, 0.95, 0.40, alpha + 0.18), (sin(anim_time * 8.0) * 0.5 + 0.5) * 0.45 * liveliness)
	elif thinking:
		col = col.lerp(Color(0.3, 0.9, 1.0, alpha + 0.15), (sin(anim_time * 5.0) * 0.5 + 0.5) * 0.4 * liveliness)
	# One glass shared by the eleven cells: one write.
	glass_mat.albedo_color = col
	dim_glass.albedo_color = Color(col, col.a * UNGROWN_LIGHT)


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
		pulse = 1.0 + ((sin(anim_time * float(breathing_rate) * 2.0) * 0.5 + 0.5) * 0.35 - 0.15) * liveliness
	for part: String in joints:
		if part != "head":
			joints[part].cord_tension = TENSION * pulse


## Orig 1076-1159: per grown link, 4 capsule and 2 cruciate tendons and both
## face rims, each coloured by its strain against its rest length.
func draw_ligaments() -> void:
	ligament_draws += 1
	ligament_mesh.clear_surfaces()
	ligament_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for lig in ligaments:
		if lig.pts_a.size() != 4:
			continue
		# (vs1) A ligament of a cell not grown yet stays, at its dim light.
		var light: float = 1.0 if is_cell_grown(lig.a) and is_cell_grown(lig.b) else UNGROWN_LIGHT
		var base := Color(0.2, 0.88, 1.0, 0.85 * TENSION * light)
		var rim := Color(0.2, 0.9, 1.0, 0.35 * TENSION * light)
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


## At most 30 steps a second, whatever the frame rate, and none at rest.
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
