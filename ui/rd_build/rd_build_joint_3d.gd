class_name RdBuildJoint3D
extends Node3D

## RHOMBIC DODECAHEDRON TENSEGRITY JOINT (3D)
##
## Duplicated spring structure from CreatureBall3D (the 3-strut, 8-cubic-hub,
## 24-cord tensegrity skeleton WITHOUT the outer shell).
## Acts as an articulated, compliant biomorphic robotic joint connecting rigid
## Rhombic Dodecahedron limbs.
##
## Coordinate conventions:
## - X-axis: Primary transmission / limb connection axis (Strut 0).
##   Proximal tip (-X) anchors to Limb 1. Distal tip (+X) anchors to Limb 2.
## - Y-axis: Vertical strut (Strut 1) governing pitch articulation.
## - Z-axis: Transverse strut (Strut 2) governing yaw articulation.
## - Torsion: Axial twist around the X transmission axis.

const SCALE: float = 0.44

# 14 base vertices of the Rhombic Dodecahedron
# Indices 0..5: 6 Axial poles (Cartesian coordinate axes)
# Indices 6..13: 8 Cubic Trigram Hubs (anchors for tension cords)
const RD_VERTICES: Array[Vector3] = [
	Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0),   # 0: +X (Distal), 1: -X (Proximal)
	Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0),   # 2: +Y, 3: -Y
	Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),   # 4: +Z, 5: -Z
	Vector3(0.5, 0.5, 0.5),   Vector3(-0.5, 0.5, 0.5),
	Vector3(0.5, -0.5, 0.5),  Vector3(-0.5, -0.5, 0.5),
	Vector3(0.5, 0.5, -0.5),  Vector3(-0.5, 0.5, -0.5),
	Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5)
]

const RD_STRUTS: Array = [
	[0, 1], # Strut 0: X-axis (Transmission & Extension)
	[2, 3], # Strut 1: Y-axis (Vertical / Pitch)
	[4, 5]  # Strut 2: Z-axis (Lateral / Yaw)
]

const RD_CORDS: Array = [
	[0, 6], [0, 8], [0, 10], [0, 12],
	[1, 7], [1, 9], [1, 11], [1, 13],
	[2, 6], [2, 7], [2, 10], [2, 11],
	[3, 8], [3, 9], [3, 12], [3, 13],
	[4, 6], [4, 7], [4, 8], [4, 9],
	[5, 10], [5, 11], [5, 12], [5, 13]
]

# ==============================================================================
# VECTOR EQUILIBRIUM (CUBOCTAHEDRON) TENSEGRITY CORE
# Inscribed Fuller Jitterbug Tensegrity inside each Rhombic Dodecahedron:
# - 12 Vertices at the 12 face centres of the Rhombic Dodecahedron
# - 6 Compression Struts across the 6 Square faces (the 6 lines of the Hexagram)
# - 24 Tension Cords forming 8 Equilateral Triangles + 6 Squares around a 100% Hollow Void Core
# ==============================================================================
const VE_VERTS: Array[Vector3] = [
	Vector3( 0.5,  0.5,  0.0), # 0: (+X, +Y)
	Vector3( 0.5, -0.5,  0.0), # 1: (+X, -Y)
	Vector3(-0.5,  0.5,  0.0), # 2: (-X, +Y)
	Vector3(-0.5, -0.5,  0.0), # 3: (-X, -Y)
	Vector3( 0.5,  0.0,  0.5), # 4: (+X, +Z)
	Vector3( 0.5,  0.0, -0.5), # 5: (+X, -Z)
	Vector3(-0.5,  0.0,  0.5), # 6: (-X, +Z)
	Vector3(-0.5,  0.0, -0.5), # 7: (-X, -Z)
	Vector3( 0.0,  0.5,  0.5), # 8: (+Y, +Z)
	Vector3( 0.0,  0.5, -0.5), # 9: (+Y, -Z)
	Vector3( 0.0, -0.5,  0.5), # 10: (-Y, +Z)
	Vector3( 0.0, -0.5, -0.5)  # 11: (-Y, -Z)
]

const VE_STRUTS: Array = [
	[4, 6],  # Line 0: +Z square diagonal
	[5, 7],  # Line 1: -Z square diagonal
	[0, 1],  # Line 2: +X square diagonal
	[2, 3],  # Line 3: -X square diagonal
	[8, 9],  # Line 4: +Y square diagonal
	[10, 11] # Line 5: -Y square diagonal
]

const VE_CORDS: Array = [
	[0, 4], [0, 5], [0, 8], [0, 9],
	[1, 4], [1, 5], [1, 10], [1, 11],
	[2, 6], [2, 7], [2, 8], [2, 9],
	[3, 6], [3, 7], [3, 10], [3, 11],
	[4, 8], [4, 10], [5, 9], [5, 11],
	[6, 8], [6, 10], [7, 9], [7, 11]
]

# Parametric controls
enum ConnectionType {
	VERTEX = 0,
	FACE = 1
}

@export var connection_type: ConnectionType = ConnectionType.VERTEX:
	set(v):
		connection_type = v
		_dirty = true

@export var strut_x_len: float = 1.0: # Multiplier [0.5 .. 2.2]
	set(v):
		strut_x_len = clampf(v, 0.5, 2.2)
		_dirty = true

@export var strut_y_pitch: float = 0.0: # Pitch angle in radians [-PI/4 .. +PI/4]
	set(v):
		strut_y_pitch = clampf(v, -PI * 0.35, PI * 0.35)
		_dirty = true

@export var strut_z_yaw: float = 0.0: # Yaw angle in radians [-PI/4 .. +PI/4]
	set(v):
		strut_z_yaw = clampf(v, -PI * 0.35, PI * 0.35)
		_dirty = true

@export var torsion_roll: float = 0.0: # Axial roll twist in radians [-PI/3 .. +PI/3]
	set(v):
		torsion_roll = clampf(v, -PI * 0.45, PI * 0.45)
		_dirty = true

@export var cord_tension: float = 1.0: # Tension & brightness multiplier [0.2 .. 2.0]
	set(v):
		cord_tension = clampf(v, 0.2, 2.0)
		_dirty = true

@export var joint_scale: float = SCALE:
	set(v):
		joint_scale = maxf(v, 0.05)
		_dirty = true

# Node references
var strut_nodes: Array[MeshInstance3D] = []
var tip_nodes: Array[MeshInstance3D] = []
var cord_mesh_inst: MeshInstance3D = null
var cord_immediate_mesh: ImmediateMesh = null
var face_frame_mesh_inst: MeshInstance3D = null
var face_frame_immediate_mesh: ImmediateMesh = null

# Vector Equilibrium (Cuboctahedron) Tensegrity Core Node references
var ve_root: Node3D = null
var ve_hub_nodes: Array[MeshInstance3D] = []
var ve_strut_nodes: Array[MeshInstance3D] = []
var ve_cord_mesh_inst: MeshInstance3D = null
var ve_cord_immediate_mesh: ImmediateMesh = null
var ve_void_sphere: MeshInstance3D = null
var current_ve_tips: Array[Vector3] = []

# Internal state
var current_tips: Array[Vector3] = []
var external_proximal_verts: Array[Vector3] = []
var external_distal_verts: Array[Vector3] = []
var _dirty: bool = true
var _anim_time: float = 0.0

## Sets external mating vertices from adjacent limbs to draw 4-vertex connection links
func set_limb_interface_vertices(prox_verts: Array, dist_verts: Array) -> void:
	external_proximal_verts.clear()
	for v in prox_verts:
		external_proximal_verts.append(v as Vector3)
	external_distal_verts.clear()
	for v in dist_verts:
		external_distal_verts.append(v as Vector3)
	_dirty = true

# Harmonic spring impulse wobble
var _wobble_rot: Vector3 = Vector3.ZERO
var _wobble_vel: Vector3 = Vector3.ZERO
var _wobble_trans: Vector3 = Vector3.ZERO
var _wobble_tvel: Vector3 = Vector3.ZERO
const SPRING_K: float = 180.0
const DAMPING_C: float = 14.0


func _ready() -> void:
	current_tips.resize(14)
	_build_nodes()
	_update_joint(0.0)


func _build_nodes() -> void:
	# 1. 14 Tip Spheres (6 Axial tips + 8 Cubic Trigram Hubs)
	while tip_nodes.size() < 14:
		var i: int = tip_nodes.size()
		var mi := MeshInstance3D.new()
		mi.name = "Tip_%d" % i
		var sp := SphereMesh.new()
		sp.radial_segments = 12
		sp.rings = 6
		mi.mesh = sp

		var mat := StandardMaterial3D.new()
		mat.roughness = 0.25
		mat.metallic = 0.85
		mat.emission_enabled = true

		if i < 6:
			# Axial Poles
			sp.radius = 0.038
			sp.height = 0.076
			if i == 0:
				mat.albedo_color = Color(0.2, 0.95, 1.0) # Distal tip (+X)
				mat.emission = Color(0.1, 0.6, 0.9) * 2.0
			elif i == 1:
				mat.albedo_color = Color(0.3, 0.7, 1.0) # Proximal tip (-X)
				mat.emission = Color(0.1, 0.4, 0.8) * 1.5
			else:
				mat.albedo_color = Color(0.2, 0.88, 1.0)
				mat.emission = Color(0.1, 0.5, 0.8) * 1.5
		else:
			# 8 Cubic Trigram Hubs
			sp.radius = 0.026
			sp.height = 0.052
			mat.albedo_color = Color(0.96, 0.76, 0.22)
			mat.emission = Color(0.85, 0.58, 0.12) * 1.8

		mi.material_override = mat
		add_child(mi)
		tip_nodes.append(mi)

	# 2. 3 Strut Cylinders
	while strut_nodes.size() < 3:
		var s: int = strut_nodes.size()
		var mi := MeshInstance3D.new()
		mi.name = "Strut_%d" % s
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.024
		cyl.bottom_radius = 0.024
		cyl.height = 1.0
		cyl.radial_segments = 16
		mi.mesh = cyl

		var mat := StandardMaterial3D.new()
		mat.roughness = 0.25
		mat.metallic = 0.90
		mat.emission_enabled = true
		if s == 0:
			# Primary Transmission Strut
			mat.albedo_color = Color(0.35, 0.85, 1.0)
			mat.emission = Color(0.15, 0.55, 0.9) * 1.8
		elif s == 1:
			# Vertical Pitch Strut
			mat.albedo_color = Color(0.96, 0.74, 0.22)
			mat.emission = Color(0.85, 0.55, 0.15) * 1.6
		else:
			# Lateral Yaw Strut
			mat.albedo_color = Color(0.30, 0.88, 0.75)
			mat.emission = Color(0.18, 0.70, 0.60) * 1.6

		mi.material_override = mat
		add_child(mi)
		strut_nodes.append(mi)

	# 3. 24 ImmediateMesh Cords
	if cord_mesh_inst == null:
		cord_mesh_inst = MeshInstance3D.new()
		cord_mesh_inst.name = "Cords"
		cord_immediate_mesh = ImmediateMesh.new()
		cord_mesh_inst.mesh = cord_immediate_mesh

		var cord_mat := StandardMaterial3D.new()
		cord_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cord_mat.vertex_color_use_as_albedo = true
		cord_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cord_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		cord_mesh_inst.material_override = cord_mat
		add_child(cord_mesh_inst)

	# 4. ImmediateMesh Face Frames (for Face Connection Mode)
	if face_frame_mesh_inst == null:
		face_frame_mesh_inst = MeshInstance3D.new()
		face_frame_mesh_inst.name = "ConnectionFrames"
		face_frame_immediate_mesh = ImmediateMesh.new()
		face_frame_mesh_inst.mesh = face_frame_immediate_mesh

		var frame_mat := StandardMaterial3D.new()
		frame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		frame_mat.vertex_color_use_as_albedo = true
		frame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		frame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		face_frame_mesh_inst.material_override = frame_mat
		add_child(face_frame_mesh_inst)

	# 5. Vector Equilibrium (Cuboctahedron) Tensegrity Core (Inscribed Jitterbug Core inside the RD)
	if ve_root == null:
		ve_root = Node3D.new()
		ve_root.name = "VectorEquilibriumCore"
		add_child(ve_root)

		# 12 VE Hub Spheres (at the 12 face centres of the RD)
		var hub_mat := StandardMaterial3D.new()
		hub_mat.roughness = 0.2
		hub_mat.metallic = 0.8
		hub_mat.emission_enabled = true
		hub_mat.albedo_color = Color(0.2, 0.95, 1.0)
		hub_mat.emission = Color(0.15, 0.6, 1.0) * 1.8

		for i in range(12):
			var mi := MeshInstance3D.new()
			mi.name = "VE_Hub_%d" % i
			var sp := SphereMesh.new()
			sp.radius = 0.022
			sp.height = 0.044
			sp.radial_segments = 12
			sp.rings = 6
			mi.mesh = sp
			mi.material_override = hub_mat
			ve_root.add_child(mi)
			ve_hub_nodes.append(mi)

		# 6 VE Struts (6 Hexagram lines across the 6 square faces)
		for s in range(6):
			var mi := MeshInstance3D.new()
			mi.name = "VE_Strut_%d" % s
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.014
			cyl.bottom_radius = 0.014
			cyl.height = 1.0
			cyl.radial_segments = 12
			mi.mesh = cyl

			var mat := StandardMaterial3D.new()
			mat.roughness = 0.25
			mat.metallic = 0.85
			mat.emission_enabled = true
			if s % 2 == 0:
				mat.albedo_color = Color(0.96, 0.76, 0.22)
				mat.emission = Color(0.85, 0.58, 0.12) * 1.6
			else:
				mat.albedo_color = Color(0.25, 0.85, 1.0)
				mat.emission = Color(0.15, 0.55, 0.9) * 1.6
			mi.material_override = mat
			ve_root.add_child(mi)
			ve_strut_nodes.append(mi)

		# 24 VE Cords ImmediateMesh (8 Triangles + 6 Squares)
		ve_cord_mesh_inst = MeshInstance3D.new()
		ve_cord_mesh_inst.name = "VE_Cords"
		ve_cord_immediate_mesh = ImmediateMesh.new()
		ve_cord_mesh_inst.mesh = ve_cord_immediate_mesh

		var ve_c_mat := StandardMaterial3D.new()
		ve_c_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		ve_c_mat.vertex_color_use_as_albedo = true
		ve_c_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ve_c_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ve_cord_mesh_inst.material_override = ve_c_mat
		ve_root.add_child(ve_cord_mesh_inst)

		# 100% Hollow Void Core Sphere
		ve_void_sphere = MeshInstance3D.new()
		ve_void_sphere.name = "VE_VoidCore"
		var void_sp := SphereMesh.new()
		void_sp.radius = 0.032
		void_sp.height = 0.064
		void_sp.radial_segments = 16
		void_sp.rings = 8
		ve_void_sphere.mesh = void_sp

		var void_mat := StandardMaterial3D.new()
		void_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		void_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		void_mat.albedo_color = Color(0.1, 0.8, 1.0, 0.35)
		void_mat.emission_enabled = true
		void_mat.emission = Color(0.1, 0.65, 0.95) * 1.2
		ve_void_sphere.material_override = void_mat
		ve_root.add_child(ve_void_sphere)

		current_ve_tips.resize(12)


func _process(delta: float) -> void:
	_anim_time += delta

	# Damped harmonic oscillation on impulse wobble
	var has_wobble := false
	if _wobble_rot.length_squared() > 0.00001 or _wobble_vel.length_squared() > 0.00001:
		var accel_rot := -SPRING_K * _wobble_rot - DAMPING_C * _wobble_vel
		_wobble_vel += accel_rot * delta
		_wobble_rot += _wobble_vel * delta
		has_wobble = true

	if _wobble_trans.length_squared() > 0.00001 or _wobble_tvel.length_squared() > 0.00001:
		var accel_t := -SPRING_K * _wobble_trans - DAMPING_C * _wobble_tvel
		_wobble_tvel += accel_t * delta
		_wobble_trans += _wobble_tvel * delta
		has_wobble = true

	if _dirty or has_wobble:
		_update_joint(delta)
		_dirty = false


func _update_joint(_delta: float) -> void:
	if current_tips.size() < 14:
		current_tips.resize(14)

	var sc: float = joint_scale

	# Joint articulation Euler:
	# X: Torsion (roll), Y: Yaw (horizontal swing), Z: Pitch (vertical bend)
	var euler := Vector3(torsion_roll, strut_z_yaw, strut_y_pitch) + _wobble_rot
	var rot_basis := Basis.from_euler(euler)
	var half_basis := Basis.from_euler(euler * 0.5)

	if connection_type == ConnectionType.VERTEX:
		# Configuration 1: 1-VERTEX TIP TRANSMISSION
		# Strut 0 (X-axis transmission)
		# Proximal tip (Tip 1 at -X) anchors to proximal limb
		# Distal tip (Tip 0 at +X) translates by strut_x_len and articulates with rot_basis
		var x_half: float = strut_x_len * sc
		var tip1_pos := Vector3(-x_half, 0.0, 0.0)
		var tip0_pos := (rot_basis * Vector3(x_half, 0.0, 0.0)) + _wobble_trans

		current_tips[1] = tip1_pos
		current_tips[0] = tip0_pos

		var mid_center := (tip0_pos + tip1_pos) * 0.5

		# Strut 1 (Y-axis: vertical pitch)
		var poisson_y: float = 1.0 - (strut_x_len - 1.0) * 0.22
		var y_half: float = sc * maxf(poisson_y, 0.4)
		current_tips[2] = mid_center + half_basis * Vector3(0.0, y_half, 0.0)
		current_tips[3] = mid_center + half_basis * Vector3(0.0, -y_half, 0.0)

		# Strut 2 (Z-axis: lateral yaw)
		var poisson_z: float = 1.0 - (strut_x_len - 1.0) * 0.22
		var z_half: float = sc * maxf(poisson_z, 0.4)
		current_tips[4] = mid_center + half_basis * Vector3(0.0, 0.0, z_half)
		current_tips[5] = mid_center + half_basis * Vector3(0.0, 0.0, -z_half)

		# 8 Cubic Trigram Hubs (Indices 6..13)
		for c in range(8):
			var raw_hub: Vector3 = RD_VERTICES[6 + c]
			var h_scaled := raw_hub * sc
			var h_rot := half_basis * h_scaled
			var poisson_off := Vector3(
				-signf(raw_hub.x) * (strut_x_len - 1.0) * 0.12 * sc,
				0.0,
				0.0
			)
			current_tips[6 + c] = mid_center + h_rot + poisson_off

	else:
		# Configuration 2: 4-VERTEX FACE TRANSMISSION
		# The connection is made across Face 0 [0, 6, 2, 10] (distal) and Face 3 [1, 9, 3, 13] (proximal).
		# Face 0 normal is (1, 1, 0) / sqrt(2). All 4 vertices articulate synchronously.
		var d_f: float = sc * 0.5
		var dist_face_center: Vector3 = (rot_basis * Vector3(d_f * strut_x_len, d_f * strut_x_len, 0.0)) + _wobble_trans
		var prox_face_center: Vector3 = Vector3(-d_f, -d_f, 0.0)

		# 4 Distal Face Vertices (Rhombus in rotated frame)
		current_tips[0] = dist_face_center + rot_basis * Vector3(0.5 * sc, -0.5 * sc, 0.0)
		current_tips[2] = dist_face_center + rot_basis * Vector3(-0.5 * sc, 0.5 * sc, 0.0)
		current_tips[6] = dist_face_center + rot_basis * Vector3(0.0, 0.0, 0.5 * sc)
		current_tips[10] = dist_face_center + rot_basis * Vector3(0.0, 0.0, -0.5 * sc)

		# 4 Proximal Face Vertices (Rhombus fixed at proximal interface)
		current_tips[1] = prox_face_center + Vector3(-0.5 * sc, 0.5 * sc, 0.0)
		current_tips[3] = prox_face_center + Vector3(0.5 * sc, -0.5 * sc, 0.0)
		current_tips[9] = prox_face_center + Vector3(0.0, 0.0, 0.5 * sc)
		current_tips[13] = prox_face_center + Vector3(0.0, 0.0, -0.5 * sc)

		# Remaining 6 vertices (lateral Z tips and equatorial trigram hubs)
		var mid_center := (dist_face_center + prox_face_center) * 0.5
		current_tips[4] = mid_center + half_basis * Vector3(0.0, 0.0, sc)
		current_tips[5] = mid_center + half_basis * Vector3(0.0, 0.0, -sc)
		current_tips[7] = mid_center + half_basis * Vector3(-0.5 * sc, 0.5 * sc, 0.5 * sc)
		current_tips[8] = mid_center + half_basis * Vector3(0.5 * sc, -0.5 * sc, 0.5 * sc)
		current_tips[11] = mid_center + half_basis * Vector3(-0.5 * sc, 0.5 * sc, -0.5 * sc)
		current_tips[12] = mid_center + half_basis * Vector3(0.5 * sc, -0.5 * sc, -0.5 * sc)

	# Update Tip Sphere Positions
	for i in range(14):
		if i < tip_nodes.size():
			tip_nodes[i].position = current_tips[i]

	# Update Strut Cylinders
	for s in range(3):
		if s >= strut_nodes.size():
			break
		var idx1: int = RD_STRUTS[s][0]
		var idx2: int = RD_STRUTS[s][1]
		var p1: Vector3 = current_tips[idx1]
		var p2: Vector3 = current_tips[idx2]
		var mid: Vector3 = (p1 + p2) * 0.5
		var strut_len: float = p1.distance_to(p2)
		var dir: Vector3 = (p2 - p1).normalized()

		var node: MeshInstance3D = strut_nodes[s]
		node.position = mid

		if abs(dir.y) < 0.999:
			node.basis = Basis().looking_at(dir.cross(Vector3.UP).normalized(), dir)
		else:
			node.basis = Basis().looking_at(Vector3.RIGHT, dir)
		node.scale = Vector3(1.0, maxf(strut_len, 0.01), 1.0)

	# Update 24 Cords via ImmediateMesh
	_draw_cords()

	# Update Face Connection Frames if in FACE mode
	_draw_face_frames()

	# Update Inscribed Vector Equilibrium (Cuboctahedron) Tensegrity Core
	_update_ve_core(half_basis)


func _update_ve_core(half_basis: Basis) -> void:
	if ve_root == null or current_ve_tips.size() < 12:
		return

	var r_ve: float = joint_scale * 0.95
	var jitter_pulse: float = 1.0 + (strut_x_len - 1.0) * 0.15
	var r_actual: float = r_ve * jitter_pulse

	# 1. Update 12 VE Hubs (sitting at the 12 face centres of the RD cell)
	for i in range(12):
		var raw: Vector3 = VE_VERTS[i]
		# Scaled directly to the 12 face centres
		var hub_pos: Vector3 = half_basis * (raw * (r_actual * 2.0))
		current_ve_tips[i] = hub_pos
		if i < ve_hub_nodes.size():
			ve_hub_nodes[i].position = hub_pos

	# 2. Update 6 VE Compression Struts (The 6 Lines of the Hexagram)
	for s in range(6):
		if s >= ve_strut_nodes.size():
			break
		var idx1: int = VE_STRUTS[s][0]
		var idx2: int = VE_STRUTS[s][1]
		var p1: Vector3 = current_ve_tips[idx1]
		var p2: Vector3 = current_ve_tips[idx2]
		var mid: Vector3 = (p1 + p2) * 0.5
		var strut_len: float = p1.distance_to(p2)
		var dir: Vector3 = (p2 - p1).normalized()

		var node: MeshInstance3D = ve_strut_nodes[s]
		node.position = mid
		if absf(dir.y) < 0.999:
			node.basis = Basis().looking_at(dir.cross(Vector3.UP).normalized(), dir)
		else:
			node.basis = Basis().looking_at(Vector3.RIGHT, dir)
		node.scale = Vector3(1.0, maxf(strut_len, 0.005), 1.0)

	# 3. Draw 24 VE Tension Cords (8 Equilateral Triangles + 6 Squares)
	if ve_cord_immediate_mesh != null:
		ve_cord_immediate_mesh.clear_surfaces()
		ve_cord_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		var c_col := Color(0.2, 0.95, 1.0, clampf(0.70 * cord_tension, 0.2, 1.0))
		for cord in VE_CORDS:
			var p1: Vector3 = current_ve_tips[cord[0]]
			var p2: Vector3 = current_ve_tips[cord[1]]
			ve_cord_immediate_mesh.surface_set_color(c_col)
			ve_cord_immediate_mesh.surface_add_vertex(p1)
			ve_cord_immediate_mesh.surface_set_color(c_col)
			ve_cord_immediate_mesh.surface_add_vertex(p2)
		ve_cord_immediate_mesh.surface_end()

	# 4. 100% Hollow Void Core (breathing / pulsing core at center)
	if ve_void_sphere != null:
		var pulse: float = 1.0 + sin(_anim_time * 3.5) * 0.08
		ve_void_sphere.scale = Vector3.ONE * (pulse * joint_scale * 1.5)


func _draw_cords() -> void:
	if cord_immediate_mesh == null:
		return

	cord_immediate_mesh.clear_surfaces()
	cord_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var rest_len: float = 0.866 * joint_scale
	var base_col := Color(0.2, 0.85, 1.0, 0.75 * cord_tension)

	for cord in RD_CORDS:
		var a: int = cord[0]
		var b: int = cord[1]
		if a >= current_tips.size() or b >= current_tips.size():
			continue
		var p1: Vector3 = current_tips[a]
		var p2: Vector3 = current_tips[b]
		var dist: float = p1.distance_to(p2)

		# Strain metric: stretched cords heat up towards magenta/amber
		var strain: float = clampf((dist - rest_len) / (0.35 * joint_scale), -0.6, 1.2)
		var cord_col: Color
		if strain > 0.0:
			cord_col = base_col.lerp(Color(1.0, 0.28, 0.72, 0.95), clampf(strain * 1.2, 0.0, 1.0))
		else:
			cord_col = base_col.lerp(Color(0.2, 0.55, 0.95, 0.45), clampf(-strain * 1.2, 0.0, 0.7))

		cord_col.a = clampf(cord_col.a * cord_tension, 0.15, 1.0)

		cord_immediate_mesh.surface_set_color(cord_col)
		cord_immediate_mesh.surface_add_vertex(p1)
		cord_immediate_mesh.surface_set_color(cord_col)
		cord_immediate_mesh.surface_add_vertex(p2)

	cord_immediate_mesh.surface_end()


func _draw_face_frames() -> void:
	if face_frame_immediate_mesh == null:
		return

	face_frame_immediate_mesh.clear_surfaces()
	if connection_type != ConnectionType.FACE or current_tips.size() < 14:
		return

	face_frame_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var d_pts: Array[Vector3] = get_distal_face_vertices()
	var p_pts: Array[Vector3] = get_proximal_face_vertices()

	# 1. Distal Face Rhombus Frame (spanned by 0 -> 6 -> 2 -> 10 -> 0)
	var d_col := Color(1.0, 0.88, 0.35, 0.95)
	for i in range(4):
		face_frame_immediate_mesh.surface_set_color(d_col)
		face_frame_immediate_mesh.surface_add_vertex(d_pts[i])
		face_frame_immediate_mesh.surface_set_color(d_col)
		face_frame_immediate_mesh.surface_add_vertex(d_pts[(i + 1) % 4])

	# 2. Proximal Face Rhombus Frame (spanned by 1 -> 9 -> 3 -> 13 -> 1)
	var p_col := Color(0.2, 0.95, 1.0, 0.95)
	for i in range(4):
		face_frame_immediate_mesh.surface_set_color(p_col)
		face_frame_immediate_mesh.surface_add_vertex(p_pts[i])
		face_frame_immediate_mesh.surface_set_color(p_col)
		face_frame_immediate_mesh.surface_add_vertex(p_pts[(i + 1) % 4])

	# 3. 4 Dynamic Connection Cords at Distal Interface (connecting joint's 4 vertices to Limb 2's 4 vertices)
	if external_distal_verts.size() == 4:
		var cord_col_d := Color(1.0, 0.85, 0.25, 0.95)
		for i in range(4):
			face_frame_immediate_mesh.surface_set_color(cord_col_d)
			face_frame_immediate_mesh.surface_add_vertex(d_pts[i])
			face_frame_immediate_mesh.surface_set_color(cord_col_d)
			face_frame_immediate_mesh.surface_add_vertex(external_distal_verts[i])
			# Rhombic frame on Limb 2 face
			face_frame_immediate_mesh.surface_set_color(d_col * 0.75)
			face_frame_immediate_mesh.surface_add_vertex(external_distal_verts[i])
			face_frame_immediate_mesh.surface_set_color(d_col * 0.75)
			face_frame_immediate_mesh.surface_add_vertex(external_distal_verts[(i + 1) % 4])

	# 4. 4 Dynamic Connection Cords at Proximal Interface (connecting joint's 4 vertices to Limb 1's 4 vertices)
	if external_proximal_verts.size() == 4:
		var cord_col_p := Color(0.2, 0.92, 1.0, 0.95)
		for i in range(4):
			face_frame_immediate_mesh.surface_set_color(cord_col_p)
			face_frame_immediate_mesh.surface_add_vertex(p_pts[i])
			face_frame_immediate_mesh.surface_set_color(cord_col_p)
			face_frame_immediate_mesh.surface_add_vertex(external_proximal_verts[i])
			# Rhombic frame on Limb 1 face
			face_frame_immediate_mesh.surface_set_color(p_col * 0.75)
			face_frame_immediate_mesh.surface_add_vertex(external_proximal_verts[i])
			face_frame_immediate_mesh.surface_set_color(p_col * 0.75)
			face_frame_immediate_mesh.surface_add_vertex(external_proximal_verts[(i + 1) % 4])

	face_frame_immediate_mesh.surface_end()


## Triggers dynamic harmonic reflex oscillation through the tensegrity springs
func apply_impulse(strength: float = 1.0) -> void:
	_wobble_vel += Vector3(
		randf_range(-4.0, 4.0),
		randf_range(-6.0, 6.0),
		randf_range(-6.0, 6.0)
	) * strength
	_wobble_tvel += Vector3(
		randf_range(-0.15, 0.15),
		randf_range(-0.35, 0.35),
		randf_range(-0.35, 0.35)
	) * (joint_scale * strength)
	_dirty = true


## Returns the distal anchor transform based on active connection_type
func get_distal_anchor_transform() -> Transform3D:
	if connection_type == ConnectionType.FACE:
		return get_distal_face_anchor_transform()
	return get_distal_vertex_anchor_transform()


## Returns the proximal anchor transform based on active connection_type
func get_proximal_anchor_transform() -> Transform3D:
	if connection_type == ConnectionType.FACE:
		return get_proximal_face_anchor_transform()
	return get_proximal_vertex_anchor_transform()


## Returns the local transform at the distal tip (+X, index 0) for vertex connection
func get_distal_vertex_anchor_transform() -> Transform3D:
	var euler := Vector3(torsion_roll, strut_z_yaw, strut_y_pitch) + _wobble_rot
	var rot_basis := Basis.from_euler(euler)
	var origin: Vector3 = current_tips[0] if current_tips.size() > 0 else Vector3(strut_x_len * joint_scale, 0.0, 0.0)
	return Transform3D(rot_basis, origin)


## Returns the local transform at the proximal tip (-X, index 1) for vertex connection
func get_proximal_vertex_anchor_transform() -> Transform3D:
	var origin: Vector3 = current_tips[1] if current_tips.size() > 1 else Vector3(-strut_x_len * joint_scale, 0.0, 0.0)
	return Transform3D(Basis.IDENTITY, origin)


## Returns the 4 distal face vertices in local space [Tip 0, Hub 6, Tip 2, Hub 10]
func get_distal_face_vertices() -> Array[Vector3]:
	if current_tips.size() < 14:
		return []
	return [current_tips[0], current_tips[6], current_tips[2], current_tips[10]]


## Returns the 4 proximal face vertices in local space [Tip 1, Hub 9, Tip 3, Hub 13]
func get_proximal_face_vertices() -> Array[Vector3]:
	if current_tips.size() < 14:
		return []
	return [current_tips[1], current_tips[9], current_tips[3], current_tips[13]]


## Returns the local transform at the distal face center for face-to-face connection
func get_distal_face_anchor_transform() -> Transform3D:
	var pts: Array[Vector3] = get_distal_face_vertices()
	if pts.size() < 4:
		var def_center := Vector3(0.5, 0.5, 0.0) * joint_scale
		return Transform3D(Basis.IDENTITY, def_center)
	var face_center: Vector3 = (pts[0] + pts[1] + pts[2] + pts[3]) * 0.25
	var euler := Vector3(torsion_roll, strut_z_yaw, strut_y_pitch) + _wobble_rot
	var rot_basis := Basis.from_euler(euler)
	return Transform3D(rot_basis, face_center)


## Returns the local transform at the proximal face center for face-to-face connection
func get_proximal_face_anchor_transform() -> Transform3D:
	var pts: Array[Vector3] = get_proximal_face_vertices()
	if pts.size() < 4:
		var def_center := Vector3(-0.5, -0.5, 0.0) * joint_scale
		return Transform3D(Basis.IDENTITY, def_center)
	var face_center: Vector3 = (pts[0] + pts[1] + pts[2] + pts[3]) * 0.25
	return Transform3D(Basis.IDENTITY, face_center)


## Resets all struts and parameters to default neutral posture
func reset_to_neutral() -> void:
	strut_x_len = 1.0
	strut_y_pitch = 0.0
	strut_z_yaw = 0.0
	torsion_roll = 0.0
	cord_tension = 1.0
	_wobble_rot = Vector3.ZERO
	_wobble_vel = Vector3.ZERO
	_wobble_trans = Vector3.ZERO
	_wobble_tvel = Vector3.ZERO
	_dirty = true
