class_name RdBuildSheet
extends Control
const Style = preload("res://ui/style.gd")

## RHOMBIC DODECAHEDRON INTERACTIVE 3D ASSEMBLY & EDITING SHEET
##
## Dual-mode 3D inspection and articulation sheet:
## 1. JOINT CHAIN MODE:
##    3-RD in-line configuration: [Limb 1: RD] <──> [Joint: Tensegrity RD] <──> [Limb 2: RD]
##    Features a duplicated tensegrity RD spring structure (without shell) as the central
##    articulated biomorphic joint with real-time sliders for Strut X (extension), Strut Y (pitch),
##    Strut Z (yaw), Torsion (twist), and Cord Tension, plus a dynamic pulse reflex impulse.
## 2. CLUSTER BUILD MODE:
##    Inspect the 3-RD space-filling triad from res://ui/rd_build/3rd.glb, rotate in 3D, and dock Rhombic
##    Cells (RCs) face-by-face via drag-and-drop or auto-assembly into crystal synthesis.

const THIRD_RD_GLB := preload("res://ui/rd_build/3rd.glb")
const RD_TENSEGRITY_JOINT := preload("res://ui/rd_build/rd_build_joint_3d.gd")
const HEXY_CHARACTER_3D := preload("res://ui/rd_build/rd_build_character_3d.gd")

const GROUND := Color(Style.GROUND, 1.0)
const SWIPE_PX: float = 80.0
const SCALE: float = 11.0
const CLUSTER_CENTER := Vector3(-0.01122689, 0.0, 0.0)

enum Mode {
	JOINT_CHAIN = 0,
	CLUSTER = 1,
	CHARACTER = 2
}

signal closed()

# --- CLUSTER MODE DATA (from 3rd.glb) ---
const CELL_TRIS: Array = [
	[2, 3, 4, 5, 12, 14, 20, 21, 24, 25, 32, 33, 34, 35, 44, 45, 48, 49, 55, 57, 64, 65, 66, 67],
	[0, 1, 8, 9, 13, 17, 18, 19, 28, 29, 30, 31, 38, 39, 42, 43, 50, 51, 54, 58, 60, 61, 70, 71],
	[6, 7, 10, 11, 15, 16, 22, 23, 26, 27, 36, 37, 40, 41, 46, 47, 52, 53, 56, 59, 62, 63, 68, 69],
]

const CELL_CENTERS: Array[Vector3] = [
	Vector3(0.2470, 0.0, 0.0),
	Vector3(-0.1235, 0.2139, 0.0),
	Vector3(-0.1235, -0.2139, 0.0)
]

const PORT_FACES: Array = [
	{
		"target_cell": 1,
		"center": Vector3(0.2470, 0.4278, 0.0),
		"normal": Vector3(-0.866, 0.5, 0.0),
		"vertices": [
			Vector3(0.4940, 0.8556, 0.1747),
			Vector3(0.4940, 0.8556, -0.3493),
			Vector3(0.2470, 0.4278, -0.5239),
			Vector3(-0.0000, 0.0000, -0.1747),
			Vector3(-0.0000, 0.0000, 0.3493),
			Vector3(0.2470, 0.4278, 0.5239)
		]
	},
	{
		"target_cell": 2,
		"center": Vector3(0.2470, -0.4278, 0.0),
		"normal": Vector3(-0.866, -0.5, 0.0),
		"vertices": [
			Vector3(0.4940, -0.8556, 0.1747),
			Vector3(0.4940, -0.8556, -0.3493),
			Vector3(0.2470, -0.4278, -0.5239),
			Vector3(-0.0000, 0.0000, -0.1747),
			Vector3(-0.0000, 0.0000, 0.3493),
			Vector3(0.2470, -0.4278, 0.5239)
		]
	}
]

const RC_NAMES: Array[String] = [
	"RC-01 ䷁ Base", "RC-02 ䷗ Left-Up", "RC-03 ䷒ Left-Down"
]

const RC_COLORS: Array[Color] = [
	Color(Style.LINE, 0.85),
	Color(Style.LINE, 0.85),
	Color(Style.BRIGHT, 0.85)
]

# Mode & State
var current_mode: int = Mode.JOINT_CHAIN
var assembled_cells: Array[bool] = [true, false, false]
var targeted_port: int = -1
var is_synthesized: bool = false
var synthesis_time: float = 0.0

# 3D Stage Nodes
var stage_container: SubViewportContainer = null
var viewport_3d: SubViewport = null
var camera_3d: Camera3D = null
var scaffold_root: Node3D = null

# Cluster 3D Group
var cluster_group: Node3D = null
var cell_mesh_nodes: Array[MeshInstance3D] = []
var wire_mesh_inst: MeshInstance3D = null
var port_mesh_inst: MeshInstance3D = null
var port_immediate_mesh: ImmediateMesh = null
var full_3rd_instance: Node3D = null

# Joint Chain 3D Group (3 Connected Tensegrity Joints + Optional Limbs)
var joint_chain_root: Node3D = null
var limb1_root: Node3D = null
var limb1_mesh_inst: MeshInstance3D = null
var limb1_wire_inst: MeshInstance3D = null
var joints: Array[RdBuildJoint3D] = []
var tensegrity_joint: RdBuildJoint3D = null # Primary reference pointing to joints[0]
var limb2_root: Node3D = null
var limb2_mesh_inst: MeshInstance3D = null
var limb2_wire_inst: MeshInstance3D = null

var joint_count: int = 3 # 1 or 3
var show_limbs: bool = true

# Orbit & Viewport Touch State
var rot_euler: Vector2 = Vector2(-0.15, 0.35)
var rot_vel: Vector2 = Vector2(0.002, 0.001)
var is_orbit_dragging: bool = false
var orbit_drag_last: Vector2 = Vector2.ZERO

# 2D UI Nodes
var bg: ColorRect = null
var panel: PanelContainer = null
var lbl_title: Label = null
var lbl_status: Label = null
var btn_close: Button = null
var btn_mode_chain: Button = null
var btn_mode_cluster: Button = null
var btn_mode_character: Button = null

# Character Mode 3D & UI Nodes
var character_group: Node3D = null
var character_inst: RdBuildCharacter3D = null
var character_ui_container: PanelContainer = null
var btn_char_model: Button = null
var btn_char_pulse: Button = null
var btn_char_reset: Button = null
var char_growth_buttons: Array[Button] = []
var btn_char_idle: Button = null
var btn_char_walk: Button = null
var btn_char_squat: Button = null
var btn_char_alert: Button = null
var btn_char_sleep: Button = null
var btn_char_shell: Button = null
var btn_char_core: Button = null
var btn_char_ligaments: Button = null
var btn_char_eye: Button = null
var slider_char_tension: HSlider = null
var lbl_char_tension: Label = null
var slider_char_speed: HSlider = null
## (sh1) the growth preview over the stations
var slider_char_growth: HSlider = null
var lbl_char_growth: Label = null
const GROWTH_WORDS: Array[String] = ["EGG", "HATCH", "PUP", "JUV", "COMP", "ELDER"]
const HUMANOID_GROWTH_WORDS: Array[String] = ["EGG", "HATCHLING", "PUP", "COMPANION", "ELDER"]
var lbl_char_speed: Label = null

# Connection Configuration for Joint Chain
enum ConnectionConfig {
	VERTEX = 0,
	FACE = 1
}
var current_conn_config: int = ConnectionConfig.VERTEX
var conn_switcher_box: HBoxContainer = null
var btn_conn_vertex: Button = null
var btn_conn_face: Button = null
var btn_joint_count: Button = null
var btn_toggle_limbs: Button = null
var hint_lbl: Label = null

# Cluster UI Container
var cluster_ui_container: VBoxContainer = null
var progress_bar: HBoxContainer = null
var progress_pips: Array[ColorRect] = []
var action_bar: HBoxContainer = null
var btn_reset: Button = null
var btn_auto: Button = null
var tray_scroll: ScrollContainer = null
var tray_container: HBoxContainer = null
var tile_buttons: Array[Button] = []

# Joint Chain UI Container (Sliders & Action Controls)
var joint_ui_container: PanelContainer = null
var slider_strut_x: HSlider = null
var lbl_strut_x: Label = null
var slider_strut_y: HSlider = null
var lbl_strut_y: Label = null
var slider_strut_z: HSlider = null
var lbl_strut_z: Label = null
var slider_torsion: HSlider = null
var lbl_torsion: Label = null
var slider_tension: HSlider = null
var lbl_tension: Label = null
var btn_pulse_reflex: Button = null
var btn_reset_joint: Button = null

# Drag-and-drop state for Cluster mode
var active_drag_idx: int = -1
var drag_proxy: PanelContainer = null
var drag_proxy_lbl: Label = null
var drag_start_pos: Vector2 = Vector2.ZERO
var drag_current_pos: Vector2 = Vector2.ZERO

var _is_built: bool = false


func _init() -> void:
	assembled_cells = [true, false, false]


func _ready() -> void:
	if _is_built:
		return
	_is_built = true

	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_STOP

	bg = ColorRect.new()
	bg.name = "Ground"
	bg.color = GROUND
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	_build_3d_stage()
	_build_ui()
	_rebuild_tray()
	_update_progress_display()
	_render_scaffold()

	set_mode(Mode.CHARACTER)

	_fit_to_viewport()
	var vp: Viewport = get_viewport()
	if vp != null and not vp.size_changed.is_connected(_fit_to_viewport):
		vp.size_changed.connect(_fit_to_viewport)

	set_process(true)


func _exit_tree() -> void:
	var vp: Viewport = get_viewport()
	if vp != null and vp.size_changed.is_connected(_fit_to_viewport):
		vp.size_changed.disconnect(_fit_to_viewport)
	if viewport_3d != null:
		viewport_3d.render_target_update_mode = SubViewport.UPDATE_DISABLED
	set_process(false)


# --- 3D STAGE SETUP ---

func _build_3d_stage() -> void:
	stage_container = SubViewportContainer.new()
	stage_container.name = "StageContainer"
	stage_container.stretch = true
	stage_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	stage_container.mouse_filter = Control.MOUSE_FILTER_PASS
	stage_container.gui_input.connect(_on_stage_input)
	add_child(stage_container)

	viewport_3d = SubViewport.new()
	viewport_3d.name = "Viewport3D"
	viewport_3d.transparent_bg = false
	viewport_3d.msaa_3d = Viewport.MSAA_DISABLED
	viewport_3d.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	stage_container.add_child(viewport_3d)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = GROUND
	env.glow_enabled = true
	env.glow_intensity = 0.85
	env.glow_bloom = 0.28
	var world := WorldEnvironment.new()
	world.environment = env
	viewport_3d.add_child(world)

	var key_light := DirectionalLight3D.new()
	key_light.transform = Transform3D(
		Vector3(0.866, -0.353, 0.353),
		Vector3(0.0, 0.707, 0.707),
		Vector3(-0.5, -0.612, 0.612),
		Vector3(2.0, 4.0, 3.0)
	)
	key_light.light_color = Style.BRIGHT
	key_light.light_energy = 1.35
	viewport_3d.add_child(key_light)

	var fill_light := DirectionalLight3D.new()
	fill_light.transform = Transform3D(
		Vector3(-0.707, 0.0, -0.707),
		Vector3(0.0, 1.0, 0.0),
		Vector3(0.707, 0.0, -0.707),
		Vector3(-2.0, -1.0, -2.0)
	)
	fill_light.light_color = Style.LINE
	fill_light.light_energy = 0.7
	viewport_3d.add_child(fill_light)

	camera_3d = Camera3D.new()
	camera_3d.name = "Camera3D"
	camera_3d.position = Vector3(0.0, 0.0, 3.6)
	camera_3d.fov = 44.0
	camera_3d.current = true
	viewport_3d.add_child(camera_3d)

	# Scaffold root shared by both modes for uniform orbit/rotation
	scaffold_root = Node3D.new()
	scaffold_root.name = "ScaffoldRoot"
	viewport_3d.add_child(scaffold_root)

	# 1. Cluster Group
	_build_cluster_group_3d()

	# 2. Joint Chain Group
	_build_joint_chain_3d()

	# 3. Character Group
	_build_character_group_3d()


func _build_character_group_3d() -> void:
	character_group = Node3D.new()
	character_group.name = "CharacterGroup"
	character_group.visible = false
	scaffold_root.add_child(character_group)

	character_inst = HEXY_CHARACTER_3D.new()
	character_inst.name = "RdBuildCharacter3D"
	character_inst.character_model = RdBuildCharacter3D.CharacterModel.DRAGON
	character_inst.internal_tensegrity_visible = true
	character_inst.intercell_ligaments_visible = true
	character_inst.set_growth(6)
	character_inst.stage_gate = false
	character_inst.scale = Vector3(2.0, 2.0, 2.0)
	character_inst.position = Vector3(0.0, 0.08, 0.0)
	character_inst.set_process(false)
	character_group.add_child(character_inst)


func _build_cluster_group_3d() -> void:
	cluster_group = Node3D.new()
	cluster_group.name = "ClusterGroup"
	scaffold_root.add_child(cluster_group)

	var inst: Node = THIRD_RD_GLB.instantiate()
	var mi: MeshInstance3D = null
	for child in inst.get_children():
		if child is MeshInstance3D:
			mi = child
			break

	if mi and mi.mesh:
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var raw_verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var raw_normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var raw_indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]

		var centered_verts := PackedVector3Array()
		centered_verts.resize(raw_verts.size())
		for i in range(raw_verts.size()):
			centered_verts[i] = (raw_verts[i] - CLUSTER_CENTER) * SCALE

		for c in range(3):
			var cell_indices := PackedInt32Array()
			for t in CELL_TRIS[c]:
				cell_indices.append(raw_indices[3 * t])
				cell_indices.append(raw_indices[3 * t + 1])
				cell_indices.append(raw_indices[3 * t + 2])

			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = centered_verts
			arr[Mesh.ARRAY_NORMAL] = raw_normals
			arr[Mesh.ARRAY_INDEX] = cell_indices

			var cell_mesh := ArrayMesh.new()
			cell_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)

			var c_node := MeshInstance3D.new()
			c_node.name = "Cell_%d" % c
			c_node.mesh = cell_mesh

			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = RC_COLORS[c]
			mat.roughness = 0.3
			mat.metallic = 0.1
			mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			c_node.material_override = mat

			cluster_group.add_child(c_node)
			cell_mesh_nodes.append(c_node)

		# Edge Wireframe
		var wire_indices := PackedInt32Array()
		for t in range(raw_indices.size() / 3):
			var i0: int = raw_indices[3 * t]
			var i1: int = raw_indices[3 * t + 1]
			var i2: int = raw_indices[3 * t + 2]
			wire_indices.append(i0); wire_indices.append(i1)
			wire_indices.append(i1); wire_indices.append(i2)
			wire_indices.append(i2); wire_indices.append(i0)

		var wire_arr := []
		wire_arr.resize(Mesh.ARRAY_MAX)
		wire_arr[Mesh.ARRAY_VERTEX] = centered_verts
		wire_arr[Mesh.ARRAY_INDEX] = wire_indices

		var wire_mesh := ArrayMesh.new()
		wire_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, wire_arr)

		wire_mesh_inst = MeshInstance3D.new()
		wire_mesh_inst.name = "Wireframe"
		wire_mesh_inst.mesh = wire_mesh
		var wire_mat := StandardMaterial3D.new()
		wire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		wire_mat.albedo_color = Color(Style.LINE, 0.45)
		wire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		wire_mesh_inst.material_override = wire_mat
		cluster_group.add_child(wire_mesh_inst)

	port_mesh_inst = MeshInstance3D.new()
	port_mesh_inst.name = "DockingPorts"
	port_immediate_mesh = ImmediateMesh.new()
	port_mesh_inst.mesh = port_immediate_mesh
	var port_mat := StandardMaterial3D.new()
	port_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	port_mat.vertex_color_use_as_albedo = true
	port_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	port_mesh_inst.material_override = port_mat
	cluster_group.add_child(port_mesh_inst)

	full_3rd_instance = THIRD_RD_GLB.instantiate() as Node3D
	if full_3rd_instance:
		full_3rd_instance.visible = false
		full_3rd_instance.scale = Vector3.ONE * SCALE
		full_3rd_instance.position = -CLUSTER_CENTER * SCALE
		cluster_group.add_child(full_3rd_instance)


func _build_joint_chain_3d() -> void:
	joint_chain_root = Node3D.new()
	joint_chain_root.name = "JointChainRoot"
	scaffold_root.add_child(joint_chain_root)

	var rd_mesh: ArrayMesh = create_rd_mesh(0.44)
	var rd_wire: ArrayMesh = create_rd_wireframe_mesh(0.44)

	# 1. Limb 1 (Proximal RD Bone - Electric Cyan Crystal)
	limb1_root = Node3D.new()
	limb1_root.name = "Limb1_Root"
	joint_chain_root.add_child(limb1_root)

	limb1_mesh_inst = MeshInstance3D.new()
	limb1_mesh_inst.name = "Limb1_Mesh"
	limb1_mesh_inst.mesh = rd_mesh
	var mat1 := StandardMaterial3D.new()
	mat1.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat1.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat1.albedo_color = Color(Style.LINE, 0.75)
	mat1.metallic = 0.3
	mat1.roughness = 0.2
	mat1.emission_enabled = true
	mat1.emission = Style.DIM * 0.6
	mat1.cull_mode = BaseMaterial3D.CULL_DISABLED
	limb1_mesh_inst.material_override = mat1
	limb1_root.add_child(limb1_mesh_inst)

	limb1_wire_inst = MeshInstance3D.new()
	limb1_wire_inst.name = "Limb1_Wire"
	limb1_wire_inst.mesh = rd_wire
	var wire_mat1 := StandardMaterial3D.new()
	wire_mat1.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire_mat1.albedo_color = Color(Style.BRIGHT, 0.95)
	wire_mat1.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	limb1_wire_inst.material_override = wire_mat1
	limb1_root.add_child(limb1_wire_inst)

	# 2. 3 Connected Tensegrity Joints in Series (3 Struts, 14 Tip Hubs, 24 Cords, NO Shell)
	joints.clear()
	for i in range(3):
		var j := RD_TENSEGRITY_JOINT.new() as RdBuildJoint3D
		j.name = "TensegrityJoint_%d" % i
		j.joint_scale = 0.44
		j.connection_type = current_conn_config as RdBuildJoint3D.ConnectionType
		joint_chain_root.add_child(j)
		joints.append(j)

	tensegrity_joint = joints[0]

	# 3. Limb 2 (Distal RD Bone - Solar Gold Crystal)
	limb2_root = Node3D.new()
	limb2_root.name = "Limb2_Root"
	joint_chain_root.add_child(limb2_root)

	limb2_mesh_inst = MeshInstance3D.new()
	limb2_mesh_inst.name = "Limb2_Mesh"
	limb2_mesh_inst.mesh = rd_mesh
	var mat2 := StandardMaterial3D.new()
	mat2.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat2.albedo_color = Color(Style.BRIGHT, 0.75)
	mat2.metallic = 0.3
	mat2.roughness = 0.2
	mat2.emission_enabled = true
	mat2.emission = Style.LINE * 0.6
	mat2.cull_mode = BaseMaterial3D.CULL_DISABLED
	limb2_mesh_inst.material_override = mat2
	limb2_root.add_child(limb2_mesh_inst)

	limb2_wire_inst = MeshInstance3D.new()
	limb2_wire_inst.name = "Limb2_Wire"
	limb2_wire_inst.mesh = rd_wire
	var wire_mat2 := StandardMaterial3D.new()
	wire_mat2.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire_mat2.albedo_color = Color(Style.BRIGHT, 0.95)
	wire_mat2.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	limb2_wire_inst.material_override = wire_mat2
	limb2_root.add_child(limb2_wire_inst)

	_update_joint_chain_kinematics()


# --- PROCEDURAL RHOMBIC DODECAHEDRON MESH GENERATORS ---

static func create_rd_mesh(scale: float = 0.44) -> ArrayMesh:
	var base_v: Array[Vector3] = [
		Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0),
		Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
		Vector3(0.5, 0.5, 0.5),   Vector3(-0.5, 0.5, 0.5),
		Vector3(0.5, -0.5, 0.5),  Vector3(-0.5, -0.5, 0.5),
		Vector3(0.5, 0.5, -0.5),  Vector3(-0.5, 0.5, -0.5),
		Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5)
	]
	var faces: Array = [
		[0, 6, 2, 10],  [0, 8, 3, 12],  [1, 7, 2, 11],  [1, 9, 3, 13],
		[0, 6, 4, 8],   [0, 10, 5, 12], [1, 7, 4, 9],   [1, 11, 5, 13],
		[2, 6, 4, 7],   [2, 10, 5, 11], [3, 8, 4, 9],   [3, 12, 5, 13]
	]

	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var indices := PackedInt32Array()

	for f in faces:
		var p0: Vector3 = base_v[f[0]] * scale
		var p1: Vector3 = base_v[f[1]] * scale
		var p2: Vector3 = base_v[f[2]] * scale
		var p3: Vector3 = base_v[f[3]] * scale
		var n1: Vector3 = (p1 - p0).cross(p2 - p0).normalized()
		var n2: Vector3 = (p2 - p0).cross(p3 - p0).normalized()

		var s_idx: int = verts.size()
		verts.append(p0); norms.append(n1); indices.append(s_idx)
		verts.append(p1); norms.append(n1); indices.append(s_idx + 1)
		verts.append(p2); norms.append(n1); indices.append(s_idx + 2)

		s_idx = verts.size()
		verts.append(p0); norms.append(n2); indices.append(s_idx)
		verts.append(p2); norms.append(n2); indices.append(s_idx + 1)
		verts.append(p3); norms.append(n2); indices.append(s_idx + 2)

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return mesh


static func create_rd_wireframe_mesh(scale: float = 0.44) -> ArrayMesh:
	var base_v: Array[Vector3] = [
		Vector3(1.0, 0.0, 0.0), Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 1.0, 0.0), Vector3(0.0, -1.0, 0.0),
		Vector3(0.0, 0.0, 1.0), Vector3(0.0, 0.0, -1.0),
		Vector3(0.5, 0.5, 0.5),   Vector3(-0.5, 0.5, 0.5),
		Vector3(0.5, -0.5, 0.5),  Vector3(-0.5, -0.5, 0.5),
		Vector3(0.5, 0.5, -0.5),  Vector3(-0.5, 0.5, -0.5),
		Vector3(0.5, -0.5, -0.5), Vector3(-0.5, -0.5, -0.5)
	]
	var faces: Array = [
		[0, 6, 2, 10],  [0, 8, 3, 12],  [1, 7, 2, 11],  [1, 9, 3, 13],
		[0, 6, 4, 8],   [0, 10, 5, 12], [1, 7, 4, 9],   [1, 11, 5, 13],
		[2, 6, 4, 7],   [2, 10, 5, 11], [3, 8, 4, 9],   [3, 12, 5, 13]
	]

	var edges_map := {}
	for f in faces:
		for i in range(4):
			var u: int = f[i]
			var v: int = f[(i + 1) % 4]
			var key: String = "%d_%d" % [mini(u, v), maxi(u, v)]
			edges_map[key] = [u, v]

	var verts := PackedVector3Array()
	for key in edges_map:
		var pair: Array = edges_map[key]
		verts.append(base_v[pair[0]] * scale)
		verts.append(base_v[pair[1]] * scale)

	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arr)
	return mesh


# --- 2D USER INTERFACE ---

func _build_ui() -> void:
	panel = PanelContainer.new()
	panel.name = "UIPanel"
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.set_anchors_preset(Control.PRESET_FULL_RECT)
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(main_vbox)

	# 1. Top Navigation & Status Bar
	var top_bar := HBoxContainer.new()
	top_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	top_bar.gui_input.connect(_on_top_bar_gui_input)
	main_vbox.add_child(top_bar)

	var title_box := VBoxContainer.new()
	title_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(title_box)

	lbl_title = Label.new()
	lbl_title.text = "11-CELL RHOMBIC TENSEGRITY CREATURE"
	lbl_title.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_title.add_theme_color_override("font_color", Style.LINE)
	title_box.add_child(lbl_title)

	lbl_status = Label.new()
	lbl_status.text = "11 CELLS • SCREEN-TOUCH ARM IK • 10 ELASTIC LIGAMENTS"
	lbl_status.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_status.add_theme_color_override("font_color", Style.BRIGHT)
	title_box.add_child(lbl_status)

	btn_close = Button.new()
	btn_close.text = " ✕ CLOSE "
	btn_close.flat = true
	btn_close.add_theme_font_size_override("font_size", Style.SMALL)
	btn_close.add_theme_color_override("font_color", Style.BRIGHT)
	btn_close.pressed.connect(_on_close_pressed)
	top_bar.add_child(btn_close)

	# Dedicated Mode Tabs Bar (Full width, mobile responsive)
	var mode_bar := HBoxContainer.new()
	mode_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	mode_bar.add_theme_constant_override("separation", 6)
	main_vbox.add_child(mode_bar)

	btn_mode_character = Button.new()
	btn_mode_character.name = "BtnModeCharacter"
	btn_mode_character.text = "[ 🐾 HEXY DRAGON ]"
	btn_mode_character.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_mode_character.flat = true
	btn_mode_character.add_theme_font_size_override("font_size", Style.SMALL)
	btn_mode_character.pressed.connect(func(): set_mode(Mode.CHARACTER))
	mode_bar.add_child(btn_mode_character)

	btn_mode_chain = Button.new()
	btn_mode_chain.text = "[ ☍ JOINTS ]"
	btn_mode_chain.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_mode_chain.flat = true
	btn_mode_chain.add_theme_font_size_override("font_size", Style.SMALL)
	btn_mode_chain.pressed.connect(func(): set_mode(Mode.JOINT_CHAIN))
	mode_bar.add_child(btn_mode_chain)

	btn_mode_cluster = Button.new()
	btn_mode_cluster.text = "[ ⬡ CLUSTER ]"
	btn_mode_cluster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_mode_cluster.flat = true
	btn_mode_cluster.add_theme_font_size_override("font_size", Style.SMALL)
	btn_mode_cluster.pressed.connect(func(): set_mode(Mode.CLUSTER))
	mode_bar.add_child(btn_mode_cluster)

	# Segmented 3-cell progress bar (Cluster mode)
	progress_bar = HBoxContainer.new()
	progress_bar.custom_minimum_size = Vector2(0.0, 5.0)
	progress_bar.add_theme_constant_override("separation", 4)
	main_vbox.add_child(progress_bar)

	for i in range(3):
		var pip := ColorRect.new()
		pip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pip.color = RC_COLORS[i] if assembled_cells[i] else Color(Style.DIM, 0.4)
		progress_bar.add_child(pip)
		progress_pips.append(pip)

	# Viewport Spacer (3D stage touch area)
	var mid_spacer := Control.new()
	mid_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(mid_spacer)

	# 2. Cluster Mode UI Container
	cluster_ui_container = VBoxContainer.new()
	cluster_ui_container.mouse_filter = Control.MOUSE_FILTER_PASS
	cluster_ui_container.add_theme_constant_override("separation", 8)
	main_vbox.add_child(cluster_ui_container)

	action_bar = HBoxContainer.new()
	action_bar.mouse_filter = Control.MOUSE_FILTER_PASS
	cluster_ui_container.add_child(action_bar)

	btn_reset = Button.new()
	btn_reset.text = "RESET ALL"
	btn_reset.custom_minimum_size = Vector2(110, 36)
	btn_reset.mouse_filter = Control.MOUSE_FILTER_STOP
	btn_reset.add_theme_font_size_override("font_size", Style.SMALL)
	btn_reset.add_theme_color_override("font_color", Style.LINE)
	btn_reset.pressed.connect(reset_assembly)
	action_bar.add_child(btn_reset)

	var action_spacer := Control.new()
	action_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action_bar.add_child(action_spacer)

	btn_auto = Button.new()
	btn_auto.text = "AUTO-ASSEMBLE"
	btn_auto.custom_minimum_size = Vector2(140, 36)
	btn_auto.mouse_filter = Control.MOUSE_FILTER_STOP
	btn_auto.add_theme_font_size_override("font_size", Style.SMALL)
	btn_auto.add_theme_color_override("font_color", Style.LINE)
	btn_auto.pressed.connect(auto_assemble_all)
	action_bar.add_child(btn_auto)

	tray_scroll = ScrollContainer.new()
	tray_scroll.custom_minimum_size = Vector2(0.0, 70.0)
	tray_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	tray_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cluster_ui_container.add_child(tray_scroll)

	tray_container = HBoxContainer.new()
	tray_container.add_theme_constant_override("separation", 8)
	tray_scroll.add_child(tray_container)

	# 3. Joint Chain Mode UI Container (Sliders & Pulse)
	joint_ui_container = _build_joint_ui()
	main_vbox.add_child(joint_ui_container)

	# 4. Character Mode UI Container
	character_ui_container = _build_character_ui()
	main_vbox.add_child(character_ui_container)

	# Floating drag proxy for Cluster mode
	drag_proxy = PanelContainer.new()
	drag_proxy.visible = false
	drag_proxy.mouse_filter = Control.MOUSE_FILTER_IGNORE
	drag_proxy.add_theme_stylebox_override("panel", _skin())
	drag_proxy.custom_minimum_size = Vector2(80, 44)
	drag_proxy_lbl = Label.new()
	drag_proxy_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	drag_proxy_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	drag_proxy.add_child(drag_proxy_lbl)
	add_child(drag_proxy)


func _build_joint_ui() -> PanelContainer:
	var cont := PanelContainer.new()
	cont.name = "JointUIContainer"
	cont.add_theme_stylebox_override("panel", _skin())
	cont.custom_minimum_size = Vector2(0.0, 185.0)
	cont.mouse_filter = Control.MOUSE_FILTER_STOP

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	cont.add_child(m)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	m.add_child(vb)

	# Top action buttons row
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 6)
	vb.add_child(act_row)

	btn_pulse_reflex = Button.new()
	btn_pulse_reflex.text = "⚡ PULSE"
	btn_pulse_reflex.custom_minimum_size = Vector2(85, 32)
	btn_pulse_reflex.add_theme_font_size_override("font_size", Style.SMALL)
	btn_pulse_reflex.add_theme_color_override("font_color", Style.LINE)
	btn_pulse_reflex.pressed.connect(_on_pulse_reflex_pressed)
	act_row.add_child(btn_pulse_reflex)

	btn_reset_joint = Button.new()
	btn_reset_joint.text = "↺ RESET"
	btn_reset_joint.custom_minimum_size = Vector2(75, 32)
	btn_reset_joint.add_theme_font_size_override("font_size", Style.SMALL)
	btn_reset_joint.add_theme_color_override("font_color", Style.BRIGHT)
	btn_reset_joint.pressed.connect(_on_reset_joint_pressed)
	act_row.add_child(btn_reset_joint)

	# Joint Count Toggle (3 JOINTS vs 1 JOINT)
	btn_joint_count = Button.new()
	btn_joint_count.name = "BtnJointCount"
	btn_joint_count.text = "[ 3 JOINTS ]"
	btn_joint_count.custom_minimum_size = Vector2(90, 32)
	btn_joint_count.add_theme_font_size_override("font_size", Style.SMALL)
	btn_joint_count.add_theme_color_override("font_color", Style.BRIGHT)
	btn_joint_count.pressed.connect(func():
		set_joint_count(1 if joint_count == 3 else 3)
	)
	act_row.add_child(btn_joint_count)

	# Connection Mode Toggle (Vertex vs Face)
	btn_conn_vertex = Button.new()
	btn_conn_vertex.name = "BtnConnVertex"
	btn_conn_vertex.text = "☍ VERTEX"
	btn_conn_vertex.custom_minimum_size = Vector2(85, 32)
	btn_conn_vertex.add_theme_font_size_override("font_size", Style.SMALL)
	btn_conn_vertex.add_theme_color_override("font_color", Style.LINE)
	btn_conn_vertex.pressed.connect(func(): set_connection_config(ConnectionConfig.VERTEX))
	act_row.add_child(btn_conn_vertex)

	btn_conn_face = Button.new()
	btn_conn_face.name = "BtnConnFace"
	btn_conn_face.text = "⬡ FACE"
	btn_conn_face.custom_minimum_size = Vector2(75, 32)
	btn_conn_face.add_theme_font_size_override("font_size", Style.SMALL)
	btn_conn_face.add_theme_color_override("font_color", Style.LINE)
	btn_conn_face.pressed.connect(func(): set_connection_config(ConnectionConfig.FACE))
	act_row.add_child(btn_conn_face)

	# Limb Toggle Button
	btn_toggle_limbs = Button.new()
	btn_toggle_limbs.name = "BtnToggleLimbs"
	btn_toggle_limbs.text = "🦴 LIMBS: ON"
	btn_toggle_limbs.custom_minimum_size = Vector2(95, 32)
	btn_toggle_limbs.add_theme_font_size_override("font_size", Style.SMALL)
	btn_toggle_limbs.add_theme_color_override("font_color", Style.LINE)
	btn_toggle_limbs.pressed.connect(toggle_limbs)
	act_row.add_child(btn_toggle_limbs)

	hint_lbl = Label.new()
	hint_lbl.text = "[L1] <─ [J0] ─ [J1] ─ [J2] ─> [L2]"
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint_lbl.add_theme_font_size_override("font_size", Style.SMALL)
	hint_lbl.add_theme_color_override("font_color", Style.LINE)
	act_row.add_child(hint_lbl)

	# 5 Sliders for Strut controls
	slider_strut_x = _create_slider_row(vb, "STRUT X (EXTENSION)", "1.00x", 0.5, 2.0, 0.01, 1.0, func(lbl): lbl_strut_x = lbl)
	slider_strut_x.value_changed.connect(_on_slider_strut_x_changed)

	slider_strut_y = _create_slider_row(vb, "STRUT Y (PITCH)", "0°", -45.0, 45.0, 1.0, 0.0, func(lbl): lbl_strut_y = lbl)
	slider_strut_y.value_changed.connect(_on_slider_strut_y_changed)

	slider_strut_z = _create_slider_row(vb, "STRUT Z (YAW)", "0°", -45.0, 45.0, 1.0, 0.0, func(lbl): lbl_strut_z = lbl)
	slider_strut_z.value_changed.connect(_on_slider_strut_z_changed)

	slider_torsion = _create_slider_row(vb, "TORSION (TWIST)", "0°", -60.0, 60.0, 1.0, 0.0, func(lbl): lbl_torsion = lbl)
	slider_torsion.value_changed.connect(_on_slider_torsion_changed)

	slider_tension = _create_slider_row(vb, "CORD TENSION", "1.00x", 0.2, 2.0, 0.05, 1.0, func(lbl): lbl_tension = lbl)
	slider_tension.value_changed.connect(_on_slider_tension_changed)

	return cont


func _create_slider_row(parent: Control, label_text: String, initial_val_text: String, min_val: float, max_val: float, step_val: float, default_val: float, assign_cb: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)

	var title_lbl := Label.new()
	title_lbl.text = label_text
	title_lbl.custom_minimum_size = Vector2(136, 0)
	title_lbl.add_theme_font_size_override("font_size", Style.SMALL)
	title_lbl.add_theme_color_override("font_color", Style.BRIGHT)
	row.add_child(title_lbl)

	var slider := HSlider.new()
	slider.min_value = min_val
	slider.max_value = max_val
	slider.step = step_val
	slider.value = default_val
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(0, 20)
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(slider)

	var val_lbl := Label.new()
	val_lbl.text = initial_val_text
	val_lbl.custom_minimum_size = Vector2(48, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.add_theme_font_size_override("font_size", Style.SMALL)
	val_lbl.add_theme_color_override("font_color", Style.BRIGHT)
	row.add_child(val_lbl)

	assign_cb.call(val_lbl)
	return slider


func _build_character_ui() -> PanelContainer:
	var cont := PanelContainer.new()
	cont.name = "CharacterUIContainer"
	cont.add_theme_stylebox_override("panel", _skin())
	cont.custom_minimum_size = Vector2(0.0, 215.0)
	cont.mouse_filter = Control.MOUSE_FILTER_STOP
	cont.visible = false

	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 12)
	m.add_theme_constant_override("margin_right", 12)
	m.add_theme_constant_override("margin_top", 8)
	m.add_theme_constant_override("margin_bottom", 8)
	cont.add_child(m)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	m.add_child(vb)

	# 1. Model & Actions Row
	var model_row := HBoxContainer.new()
	model_row.add_theme_constant_override("separation", 8)
	vb.add_child(model_row)

	btn_char_model = Button.new()
	btn_char_model.name = "BtnCharModel"
	btn_char_model.text = "[ 🐾 HEXY DRAGON ]" if (character_inst and character_inst.character_model == RdBuildCharacter3D.CharacterModel.DRAGON) else "[ 🧍 HUMANOID HEXY ]"
	btn_char_model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_char_model.flat = true
	btn_char_model.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_model.add_theme_color_override("font_color", Style.BRIGHT)
	btn_char_model.pressed.connect(_on_char_toggle_model)
	model_row.add_child(btn_char_model)

	btn_char_pulse = Button.new()
	btn_char_pulse.name = "BtnCharPulse"
	btn_char_pulse.text = "⚡ PULSE"
	btn_char_pulse.flat = true
	btn_char_pulse.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_pulse.add_theme_color_override("font_color", Style.LINE)
	btn_char_pulse.pressed.connect(func():
		if character_inst:
			character_inst.apply_impulse(1.0)
	)
	model_row.add_child(btn_char_pulse)

	btn_char_reset = Button.new()
	btn_char_reset.name = "BtnCharReset"
	btn_char_reset.text = "↺ RESET"
	btn_char_reset.flat = true
	btn_char_reset.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_reset.add_theme_color_override("font_color", Style.LINE)
	btn_char_reset.pressed.connect(func():
		if character_inst:
			character_inst.reset_to_neutral()
	)
	model_row.add_child(btn_char_reset)

	# 2. State Buttons Row
	var states_row := HBoxContainer.new()
	states_row.add_theme_constant_override("separation", 6)
	vb.add_child(states_row)

	btn_char_idle = _create_char_state_btn("IDLE", RdBuildCharacter3D.State.IDLE)
	states_row.add_child(btn_char_idle)

	btn_char_walk = _create_char_state_btn("WALK", RdBuildCharacter3D.State.WALK)
	states_row.add_child(btn_char_walk)

	btn_char_squat = _create_char_state_btn("SQUAT", RdBuildCharacter3D.State.SQUAT)
	states_row.add_child(btn_char_squat)

	btn_char_alert = _create_char_state_btn("ALERT", RdBuildCharacter3D.State.ALERT)
	states_row.add_child(btn_char_alert)

	btn_char_sleep = _create_char_state_btn("SLEEP", RdBuildCharacter3D.State.SLEEP)
	states_row.add_child(btn_char_sleep)

	_update_char_state_buttons(RdBuildCharacter3D.State.IDLE)

	# 3. Growth Station Buttons Row
	var growth_station_row := HBoxContainer.new()
	growth_station_row.add_theme_constant_override("separation", 6)
	vb.add_child(growth_station_row)

	var lbl_g_title := Label.new()
	lbl_g_title.text = "Phase:"
	lbl_g_title.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_g_title.add_theme_color_override("font_color", Style.BRIGHT)
	growth_station_row.add_child(lbl_g_title)

	char_growth_buttons.clear()
	for g_idx in range(GROWTH_WORDS.size()):
		var btn_g := Button.new()
		btn_g.text = GROWTH_WORDS[g_idx]
		btn_g.flat = true
		btn_g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn_g.add_theme_font_size_override("font_size", Style.SMALL)
		btn_g.pressed.connect(_on_quick_growth_pressed.bind(g_idx))
		growth_station_row.add_child(btn_g)
		char_growth_buttons.append(btn_g)

	# 4. Sliders Row (Tension, Speed, Growth)
	var sliders_row := HBoxContainer.new()
	sliders_row.add_theme_constant_override("separation", 12)
	vb.add_child(sliders_row)

	var tension_box := HBoxContainer.new()
	tension_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl_t_title := Label.new()
	lbl_t_title.text = "Tension:"
	lbl_t_title.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_t_title.add_theme_color_override("font_color", Style.BRIGHT)
	tension_box.add_child(lbl_t_title)

	slider_char_tension = HSlider.new()
	slider_char_tension.min_value = 0.5
	slider_char_tension.max_value = 2.5
	slider_char_tension.step = 0.05
	slider_char_tension.value = 1.0
	slider_char_tension.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_char_tension.value_changed.connect(_on_char_tension_changed)
	tension_box.add_child(slider_char_tension)

	lbl_char_tension = Label.new()
	lbl_char_tension.text = "1.00x"
	lbl_char_tension.custom_minimum_size = Vector2(40, 0)
	lbl_char_tension.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_char_tension.add_theme_color_override("font_color", Style.LINE)
	tension_box.add_child(lbl_char_tension)
	sliders_row.add_child(tension_box)

	var speed_box := HBoxContainer.new()
	speed_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lbl_s_title := Label.new()
	lbl_s_title.text = "Speed:"
	lbl_s_title.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_s_title.add_theme_color_override("font_color", Style.BRIGHT)
	speed_box.add_child(lbl_s_title)

	slider_char_speed = HSlider.new()
	slider_char_speed.min_value = 0.5
	slider_char_speed.max_value = 5.0
	slider_char_speed.step = 0.1
	slider_char_speed.value = 2.4
	slider_char_speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_char_speed.value_changed.connect(_on_char_speed_changed)
	speed_box.add_child(slider_char_speed)

	lbl_char_speed = Label.new()
	lbl_char_speed.text = "2.40"
	lbl_char_speed.custom_minimum_size = Vector2(35, 0)
	lbl_char_speed.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_char_speed.add_theme_color_override("font_color", Style.LINE)
	speed_box.add_child(lbl_char_speed)
	sliders_row.add_child(speed_box)

	var growth_box := HBoxContainer.new()
	growth_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_char_growth = HSlider.new()
	slider_char_growth.min_value = 0
	slider_char_growth.max_value = 5
	slider_char_growth.step = 1
	slider_char_growth.tick_count = 6
	slider_char_growth.ticks_on_borders = true
	slider_char_growth.value = int(character_inst.dragon_phase) if (character_inst and character_inst.character_model == RdBuildCharacter3D.CharacterModel.DRAGON) else (int(character_inst.growth) if character_inst else 5)
	slider_char_growth.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider_char_growth.value_changed.connect(_on_char_growth_changed)
	growth_box.add_child(slider_char_growth)
	lbl_char_growth = Label.new()
	lbl_char_growth.text = GROWTH_WORDS[clampi(int(slider_char_growth.value), 0, GROWTH_WORDS.size() - 1)]
	lbl_char_growth.custom_minimum_size = Vector2(70, 0)
	lbl_char_growth.add_theme_font_size_override("font_size", Style.SMALL)
	lbl_char_growth.add_theme_color_override("font_color", Style.LINE)
	growth_box.add_child(lbl_char_growth)
	sliders_row.add_child(growth_box)

	# 5. Layer Toggles Row
	var toggles_row := HBoxContainer.new()
	toggles_row.alignment = BoxContainer.ALIGNMENT_CENTER
	toggles_row.add_theme_constant_override("separation", 6)
	vb.add_child(toggles_row)

	btn_char_shell = Button.new()
	btn_char_shell.text = "💎 SHELL: ON"
	btn_char_shell.flat = true
	btn_char_shell.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_shell.add_theme_color_override("font_color", Style.LINE)
	btn_char_shell.pressed.connect(_on_char_toggle_shell)
	toggles_row.add_child(btn_char_shell)

	btn_char_core = Button.new()
	btn_char_core.text = "⚡ CORE: " + ("ON" if (character_inst and character_inst.internal_tensegrity_visible) else "OFF")
	btn_char_core.flat = true
	btn_char_core.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_core.add_theme_color_override("font_color", Style.BRIGHT)
	btn_char_core.pressed.connect(_on_char_toggle_core)
	toggles_row.add_child(btn_char_core)

	btn_char_ligaments = Button.new()
	btn_char_ligaments.text = "🔗 LIGAMENTS: " + ("ON" if (character_inst and character_inst.intercell_ligaments_visible) else "OFF")
	btn_char_ligaments.flat = true
	btn_char_ligaments.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_ligaments.add_theme_color_override("font_color", Style.LINE)
	btn_char_ligaments.pressed.connect(_on_char_toggle_ligaments)
	toggles_row.add_child(btn_char_ligaments)

	btn_char_eye = Button.new()
	btn_char_eye.text = "👁 EYE: OFF"
	btn_char_eye.flat = true
	btn_char_eye.add_theme_font_size_override("font_size", Style.SMALL)
	btn_char_eye.add_theme_color_override("font_color", Style.BRIGHT)
	btn_char_eye.pressed.connect(_on_char_toggle_eye)
	toggles_row.add_child(btn_char_eye)

	# 6. Touch hint
	var hint := Label.new()
	hint.text = "Touch & Drag to aim Screen-Touch IK & Head Look-At • Harmonic Spring Tensegrity"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", Style.SMALL)
	hint.add_theme_color_override("font_color", Color(Style.LINE, 0.8))
	vb.add_child(hint)

	_update_growth_station_buttons(int(slider_char_growth.value))
	return cont


func _create_char_state_btn(title: String, state: RdBuildCharacter3D.State) -> Button:
	var btn := Button.new()
	btn.text = title
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", Style.SMALL)
	btn.pressed.connect(func(): _on_char_state_selected(state))
	return btn


func _on_char_state_selected(state: RdBuildCharacter3D.State) -> void:
	if character_inst:
		character_inst.current_state = state
	_update_char_state_buttons(state)


func _update_char_state_buttons(active_state: RdBuildCharacter3D.State) -> void:
	var active_color := Style.LINE
	var idle_color := Style.LINE
	if btn_char_idle:
		btn_char_idle.modulate = active_color if active_state == RdBuildCharacter3D.State.IDLE else idle_color
	if btn_char_walk:
		btn_char_walk.modulate = active_color if active_state == RdBuildCharacter3D.State.WALK else idle_color
	if btn_char_squat:
		btn_char_squat.modulate = active_color if active_state == RdBuildCharacter3D.State.SQUAT else idle_color
	if btn_char_alert:
		btn_char_alert.modulate = active_color if active_state == RdBuildCharacter3D.State.ALERT else idle_color
	if btn_char_sleep:
		btn_char_sleep.modulate = active_color if active_state == RdBuildCharacter3D.State.SLEEP else idle_color


func _on_char_tension_changed(val: float) -> void:
	if lbl_char_tension:
		lbl_char_tension.text = "%.2fx" % val
	if character_inst:
		character_inst.tensegrity_tension = val


func _on_char_growth_changed(val: float) -> void:
	var is_dragon: bool = character_inst != null and character_inst.character_model == RdBuildCharacter3D.CharacterModel.DRAGON
	var max_g: int = 5 if is_dragon else 4
	var g: int = clampi(int(val), 0, max_g)
	if lbl_char_growth:
		lbl_char_growth.text = GROWTH_WORDS[g] if is_dragon else HUMANOID_GROWTH_WORDS[clampi(g, 0, 4)]
	if character_inst:
		character_inst.set_growth(g)
	_update_growth_station_buttons(g)
	_update_status_labels()


func _update_growth_station_buttons(active_g: int) -> void:
	for i in range(char_growth_buttons.size()):
		var b = char_growth_buttons[i]
		if b:
			b.add_theme_color_override("font_color", Style.BRIGHT if i == active_g else Style.LINE)


func _on_char_toggle_model() -> void:
	if not character_inst:
		return
	character_inst.character_model = RdBuildCharacter3D.CharacterModel.DRAGON
	character_inst.apply_impulse(0.8)
	_update_char_model_button()
	_update_status_labels()


func _update_char_model_button() -> void:
	if not btn_char_model or not character_inst:
		return
	btn_char_model.text = "[ 🐾 HEXY DRAGON ]"
	btn_char_model.add_theme_color_override("font_color", Style.BRIGHT)


func _on_quick_growth_pressed(g_idx: int) -> void:
	if slider_char_growth:
		slider_char_growth.value = g_idx
	_on_char_growth_changed(float(g_idx))


func _on_char_speed_changed(val: float) -> void:
	if lbl_char_speed:
		lbl_char_speed.text = "%.2f" % val
	if character_inst:
		character_inst.walk_speed = val
		character_inst.breathing_rate = val * 0.65


func _on_char_toggle_shell() -> void:
	if not character_inst:
		return
	character_inst.crystal_shell_visible = not character_inst.crystal_shell_visible
	if btn_char_shell:
		btn_char_shell.text = "💎 SHELL: " + ("ON" if character_inst.crystal_shell_visible else "OFF")


func _on_char_toggle_core() -> void:
	if not character_inst:
		return
	character_inst.internal_tensegrity_visible = not character_inst.internal_tensegrity_visible
	if btn_char_core:
		btn_char_core.text = "⚡ CORE: " + ("ON" if character_inst.internal_tensegrity_visible else "OFF")


func _on_char_toggle_ligaments() -> void:
	if not character_inst:
		return
	character_inst.intercell_ligaments_visible = not character_inst.intercell_ligaments_visible
	if btn_char_ligaments:
		btn_char_ligaments.text = "🔗 LIGAMENTS: " + ("ON" if character_inst.intercell_ligaments_visible else "OFF")


func _on_char_toggle_eye() -> void:
	if not character_inst:
		return
	if character_inst.eye_pupil_node and character_inst.eye_iris_node:
		var vis: bool = not character_inst.eye_pupil_node.visible
		character_inst.eye_pupil_node.visible = vis
		character_inst.eye_iris_node.visible = vis
		if btn_char_eye:
			btn_char_eye.text = "👁 EYE: " + ("ON" if vis else "OFF")


# --- MODE SWITCHING ---

func set_mode(m: int) -> void:
	current_mode = m

	if cluster_group != null:
		cluster_group.visible = (current_mode == Mode.CLUSTER)
	if joint_chain_root != null:
		joint_chain_root.visible = (current_mode == Mode.JOINT_CHAIN)
	if character_group != null:
		character_group.visible = (current_mode == Mode.CHARACTER)
	if character_inst != null:
		character_inst.set_process(current_mode == Mode.CHARACTER)

	if cluster_ui_container != null:
		cluster_ui_container.visible = (current_mode == Mode.CLUSTER)
	if joint_ui_container != null:
		joint_ui_container.visible = (current_mode == Mode.JOINT_CHAIN)
	if character_ui_container != null:
		character_ui_container.visible = (current_mode == Mode.CHARACTER)
	if progress_bar != null:
		progress_bar.visible = (current_mode == Mode.CLUSTER)

	if btn_mode_chain != null and btn_mode_cluster != null:
		btn_mode_chain.add_theme_color_override("font_color", Style.LINE if current_mode == Mode.JOINT_CHAIN else Style.LINE)
		btn_mode_cluster.add_theme_color_override("font_color", Style.BRIGHT if current_mode == Mode.CLUSTER else Style.LINE)
		if btn_mode_character != null:
			btn_mode_character.add_theme_color_override("font_color", Style.LINE if current_mode == Mode.CHARACTER else Style.LINE)

		if current_mode == Mode.JOINT_CHAIN:
			_update_status_labels()
			rot_euler = Vector2(0.22, -0.12)
			rot_vel = Vector2.ZERO
			if camera_3d != null:
				camera_3d.rotation = Vector3.ZERO
				camera_3d.position = Vector3(0.0, 0.0, 4.6 if joint_count == 3 else 3.6)
		elif current_mode == Mode.CLUSTER:
			if camera_3d != null:
				camera_3d.rotation = Vector3.ZERO
				camera_3d.position = Vector3(0.0, 0.0, 3.2)
			_update_progress_display()
		elif current_mode == Mode.CHARACTER:
			rot_euler = Vector2(deg_to_rad(20.0), 0.0)
			rot_vel = Vector2.ZERO
			if camera_3d != null:
				var base_pitch: float = deg_to_rad(8.0)
				var cam_dist: float = 3.0
				var target_y: float = -0.05
				camera_3d.position = Vector3(0.0, target_y + cam_dist * sin(base_pitch), cam_dist * cos(base_pitch))
				camera_3d.rotation = Vector3(-base_pitch, 0.0, 0.0)
			_update_status_labels()


# --- CONNECTION CONFIGURATION & JOINT CHAIN CONTROLS ---

func set_joint_count(count: int) -> void:
	joint_count = clampi(count, 1, 3)
	for i in range(joints.size()):
		joints[i].visible = (i < joint_count)

	if btn_joint_count != null:
		btn_joint_count.text = "[ %d JOINTS ]" % joint_count

	if camera_3d != null:
		camera_3d.position.z = 4.6 if joint_count == 3 else 3.6

	_update_status_labels()
	_update_joint_chain_kinematics()


func toggle_limbs() -> void:
	show_limbs = not show_limbs
	if limb1_root != null:
		limb1_root.visible = show_limbs
	if limb2_root != null:
		limb2_root.visible = show_limbs
	if btn_toggle_limbs != null:
		btn_toggle_limbs.text = "🦴 LIMBS: %s" % ("ON" if show_limbs else "OFF")
		btn_toggle_limbs.add_theme_color_override("font_color", Style.LINE if show_limbs else Style.LINE)
	_update_status_labels()


func _update_status_labels() -> void:
	if lbl_title == null or lbl_status == null:
		return
	if current_mode == Mode.JOINT_CHAIN:
		var j_str := "%d CONNECTED TENSEGRITY JOINTS" % joint_count if joint_count > 1 else "TENSEGRITY JOINT"
		lbl_title.text = "%s • Multi-Segment Spine" % j_str
		lbl_title.add_theme_color_override("font_color", Style.LINE)

		var conn_str := "Vertex (Axial Poles)" if current_conn_config == ConnectionConfig.VERTEX else "Face (4 Connected Vertices)"
		var limb_str := "2 Rigid Limbs" if show_limbs else "Limbs Hidden"
		lbl_status.text = "%d SPRING JOINTS • %s • %s" % [joint_count, limb_str, conn_str]
		lbl_status.add_theme_color_override("font_color", Style.BRIGHT)

		if hint_lbl != null:
			if joint_count == 3:
				hint_lbl.text = "[L1] <─ [J0] ─ [J1] ─ [J2] ─> [L2]" if show_limbs else "[J0] <─── [J1] ───> [J2]"
			else:
				hint_lbl.text = "[L1] <─ [JOINT] ─> [L2]" if show_limbs else "[JOINT]"
	elif current_mode == Mode.CHARACTER:
		lbl_title.text = "51-CELL HEXY DRAGON TENSEGRITY"
		lbl_title.add_theme_color_override("font_color", Style.LINE)
		var n_cells: int = character_inst.cells_visible() if character_inst else 16
		var n_ligs: int = character_inst.ligaments_visible() if character_inst else 22
		var d_phase: int = character_inst.dragon_phase if character_inst else 5
		lbl_status.text = "%d / 51 CELLS • PHASE %d / 6 (%s) • %d ELASTIC LIGAMENTS" % [n_cells, d_phase + 1, GROWTH_WORDS[clampi(d_phase, 0, 5)], n_ligs]
		lbl_status.add_theme_color_override("font_color", Style.BRIGHT)
		if hint_lbl != null:
			hint_lbl.text = "Hexy Dragon • Touch stage to aim gaze & reach • 6 Growth Phases"


func set_connection_config(cfg: int) -> void:
	current_conn_config = cfg
	for j in joints:
		j.connection_type = cfg as RdBuildJoint3D.ConnectionType

	if btn_conn_vertex != null and btn_conn_face != null:
		if current_conn_config == ConnectionConfig.VERTEX:
			btn_conn_vertex.add_theme_color_override("font_color", Style.LINE)
			btn_conn_face.add_theme_color_override("font_color", Style.LINE)
		else:
			btn_conn_vertex.add_theme_color_override("font_color", Style.LINE)
			btn_conn_face.add_theme_color_override("font_color", Style.BRIGHT)

	_update_status_labels()
	_update_joint_chain_kinematics()


# --- SLIDER EVENT HANDLERS ---

func _on_slider_strut_x_changed(val: float) -> void:
	for j in joints:
		j.strut_x_len = val
	if lbl_strut_x != null:
		lbl_strut_x.text = "%.2fx" % val
	_update_joint_chain_kinematics()


func _on_slider_strut_y_changed(val: float) -> void:
	for j in joints:
		j.strut_y_pitch = deg_to_rad(val)
	if lbl_strut_y != null:
		lbl_strut_y.text = "%+d°" % int(val)
	_update_joint_chain_kinematics()


func _on_slider_strut_z_changed(val: float) -> void:
	for j in joints:
		j.strut_z_yaw = deg_to_rad(val)
	if lbl_strut_z != null:
		lbl_strut_z.text = "%+d°" % int(val)
	_update_joint_chain_kinematics()


func _on_slider_torsion_changed(val: float) -> void:
	for j in joints:
		j.torsion_roll = deg_to_rad(val)
	if lbl_torsion != null:
		lbl_torsion.text = "%+d°" % int(val)
	_update_joint_chain_kinematics()


func _on_slider_tension_changed(val: float) -> void:
	for j in joints:
		j.cord_tension = val
	if lbl_tension != null:
		lbl_tension.text = "%.2fx" % val


func _on_pulse_reflex_pressed() -> void:
	for j in joints:
		j.apply_impulse(1.3)
	Input.vibrate_handheld(40)


func _on_reset_joint_pressed() -> void:
	if slider_strut_x != null: slider_strut_x.value = 1.0
	if slider_strut_y != null: slider_strut_y.value = 0.0
	if slider_strut_z != null: slider_strut_z.value = 0.0
	if slider_torsion != null: slider_torsion.value = 0.0
	if slider_tension != null: slider_tension.value = 1.0
	for j in joints:
		j.reset_to_neutral()
	_update_joint_chain_kinematics()
	Input.vibrate_handheld(20)


func _update_joint_chain_kinematics() -> void:
	if joints.is_empty():
		return

	var r: float = 0.44
	var active_count: int = joint_count

	# Update visibility of joints
	for i in range(joints.size()):
		joints[i].visible = (i < active_count)

	if current_conn_config == ConnectionConfig.VERTEX:
		# Configuration 1: BY VERTICES (Axial Tip-to-Tip)
		for j in joints:
			j.set_limb_interface_vertices([], [])

		var sx0: float = joints[0].strut_x_len
		var init_x: float = -2.0 * r * sx0 if active_count == 3 else 0.0

		for i in range(active_count):
			var j: RdBuildJoint3D = joints[i]
			if i == 0:
				j.transform = Transform3D(Basis.IDENTITY, Vector3(init_x, 0.0, 0.0))
			else:
				var prev_j: RdBuildJoint3D = joints[i - 1]
				var d_prev: Transform3D = prev_j.get_distal_vertex_anchor_transform()
				var prev_distal_world_pos: Vector3 = prev_j.transform * d_prev.origin
				var prev_distal_world_basis: Basis = prev_j.transform.basis * d_prev.basis

				var p_curr: Transform3D = j.get_proximal_vertex_anchor_transform()
				var j_basis: Basis = prev_distal_world_basis
				var j_origin: Vector3 = prev_distal_world_pos - j_basis * p_curr.origin
				j.transform = Transform3D(j_basis, j_origin)

		if limb1_root != null:
			var j0: RdBuildJoint3D = joints[0]
			var p0: Transform3D = j0.get_proximal_vertex_anchor_transform()
			var p0_world: Vector3 = j0.transform * p0.origin
			limb1_root.transform = Transform3D(j0.transform.basis, p0_world - j0.transform.basis * Vector3(r, 0.0, 0.0))

		if limb2_root != null:
			var j_last: RdBuildJoint3D = joints[active_count - 1]
			var d_last: Transform3D = j_last.get_distal_vertex_anchor_transform()
			var d_last_world_pos: Vector3 = j_last.transform * d_last.origin
			var d_last_world_basis: Basis = j_last.transform.basis * d_last.basis
			var distal_offset: Vector3 = d_last_world_basis * Vector3(r, 0.0, 0.0)
			limb2_root.transform = Transform3D(d_last_world_basis, d_last_world_pos + distal_offset)

	else:
		# Configuration 2: BY FACES (Planar Rhombic Facet-to-Facet Connected by 4 Vertices)
		var face_align_basis := Basis(Vector3.BACK, -PI * 0.25)
		var sx0: float = joints[0].strut_x_len
		var init_x: float = -sqrt(2.0) * r * sx0 if active_count == 3 else 0.0

		for i in range(active_count):
			var j: RdBuildJoint3D = joints[i]
			if i == 0:
				j.transform = Transform3D(face_align_basis, Vector3(init_x, 0.0, 0.0))
			else:
				var prev_j: RdBuildJoint3D = joints[i - 1]
				var d_prev: Transform3D = prev_j.get_distal_face_anchor_transform()
				var prev_distal_world_pos: Vector3 = prev_j.transform * d_prev.origin
				var prev_distal_world_basis: Basis = prev_j.transform.basis * d_prev.basis

				var p_curr: Transform3D = j.get_proximal_face_anchor_transform()
				var j_basis: Basis = prev_distal_world_basis
				var j_origin: Vector3 = prev_distal_world_pos - j_basis * p_curr.origin
				j.transform = Transform3D(j_basis, j_origin)

		var j0: RdBuildJoint3D = joints[0]
		var p0_face: Transform3D = j0.get_proximal_face_anchor_transform()
		var p0_world_pos: Vector3 = j0.transform * p0_face.origin
		var limb1_world_basis: Basis = j0.transform.basis
		var limb1_world_pos: Vector3 = p0_world_pos - limb1_world_basis * (Vector3(0.5, 0.5, 0.0) * r)
		if limb1_root != null:
			limb1_root.transform = Transform3D(limb1_world_basis, limb1_world_pos)

		var j_last: RdBuildJoint3D = joints[active_count - 1]
		var d_last_face: Transform3D = j_last.get_distal_face_anchor_transform()
		var d_last_world_pos: Vector3 = j_last.transform * d_last_face.origin
		var d_last_world_basis: Basis = j_last.transform.basis * d_last_face.basis
		var limb2_world_basis: Basis = d_last_world_basis
		var limb2_world_pos: Vector3 = d_last_world_pos + limb2_world_basis * (Vector3(0.5, 0.5, 0.0) * r)
		if limb2_root != null:
			limb2_root.transform = Transform3D(limb2_world_basis, limb2_world_pos)

		# 4 Mating Vertices across all interfaces
		var limb1_local_verts: Array[Vector3] = [
			Vector3(0.0, r, 0.0),
			Vector3(0.5 * r, 0.5 * r, 0.5 * r),
			Vector3(r, 0.0, 0.0),
			Vector3(0.5 * r, 0.5 * r, -0.5 * r)
		]
		var limb2_local_verts: Array[Vector3] = [
			Vector3(0.0, -r, 0.0),
			Vector3(-0.5 * r, -0.5 * r, 0.5 * r),
			Vector3(-r, 0.0, 0.0),
			Vector3(-0.5 * r, -0.5 * r, -0.5 * r)
		]

		for i in range(active_count):
			var j: RdBuildJoint3D = joints[i]
			var prox_verts: Array[Vector3] = []
			var dist_verts: Array[Vector3] = []

			# Proximal interface:
			if i == 0:
				for v in limb1_local_verts:
					var world_v: Vector3 = limb1_root.transform * v
					prox_verts.append(j.transform.affine_inverse() * world_v)

			# Distal interface:
			if i == active_count - 1:
				for v in limb2_local_verts:
					var world_v: Vector3 = limb2_root.transform * v
					dist_verts.append(j.transform.affine_inverse() * world_v)
			else:
				var next_j: RdBuildJoint3D = joints[i + 1]
				var next_prox_pts: Array[Vector3] = next_j.get_proximal_face_vertices()
				if next_prox_pts.size() == 4:
					var paired_next_pts: Array[Vector3] = [
						next_prox_pts[2], next_prox_pts[1], next_prox_pts[0], next_prox_pts[3]
					]
					for v in paired_next_pts:
						var world_v: Vector3 = next_j.transform * v
						dist_verts.append(j.transform.affine_inverse() * world_v)

			j.set_limb_interface_vertices(prox_verts, dist_verts)


# --- CLUSTER TRAY & DOCKING LOGIC ---

func _rebuild_tray() -> void:
	for child in tray_container.get_children():
		child.queue_free()
	tile_buttons.clear()

	for i in range(3):
		if not assembled_cells[i]:
			var btn := Button.new()
			btn.name = "RC_Tile_%d" % i
			btn.text = RC_NAMES[i]
			btn.custom_minimum_size = Vector2(116, 52)
			btn.add_theme_font_size_override("font_size", Style.SMALL)
			btn.add_theme_color_override("font_color", RC_COLORS[i])
			btn.add_theme_stylebox_override("normal", _skin())

			var idx := i
			btn.pressed.connect(func(): _on_tile_clicked(idx))
			btn.gui_input.connect(func(event: InputEvent): _on_tile_gui_input(event, idx))
			tray_container.add_child(btn)
			tile_buttons.append(btn)


func _on_tile_clicked(cell_idx: int) -> void:
	if active_drag_idx >= 0:
		return
	snap_cell(cell_idx)


func _on_tile_gui_input(event: InputEvent, tile_idx: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start_drag(tile_idx, event.global_position)
		else:
			_end_drag(event.global_position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_start_drag(tile_idx, event.position)
		else:
			_end_drag(event.position)
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and active_drag_idx >= 0:
		_update_drag(event.position if event is InputEventScreenDrag else event.global_position)


func _start_drag(tile_idx: int, pos: Vector2) -> void:
	active_drag_idx = tile_idx
	drag_start_pos = pos
	drag_current_pos = pos

	drag_proxy.visible = true
	drag_proxy.position = pos - Vector2(40, 22)
	drag_proxy_lbl.text = RC_NAMES[tile_idx]
	drag_proxy_lbl.add_theme_color_override("font_color", RC_COLORS[tile_idx])
	targeted_port = -1


func _update_drag(pos: Vector2) -> void:
	drag_current_pos = pos
	drag_proxy.position = pos - Vector2(40, 22)
	targeted_port = _find_nearest_dock_port(pos)
	_render_scaffold()


func _end_drag(pos: Vector2) -> void:
	if active_drag_idx < 0:
		return

	var drop_port: int = _find_nearest_dock_port(pos)
	var drag_dist: float = pos.distance_to(drag_start_pos)

	if drop_port >= 0:
		var port: Dictionary = PORT_FACES[drop_port]
		snap_cell(port["target_cell"])
	elif drag_dist < 20.0:
		snap_cell(active_drag_idx)

	active_drag_idx = -1
	targeted_port = -1
	drag_proxy.visible = false
	_render_scaffold()


func _find_nearest_dock_port(screen_pos: Vector2) -> int:
	if camera_3d == null or scaffold_root == null:
		return -1

	var best_port: int = -1
	var min_dist: float = 140.0

	for p_idx in range(PORT_FACES.size()):
		var port: Dictionary = PORT_FACES[p_idx]
		var t_cell: int = port["target_cell"]
		if assembled_cells[t_cell]:
			continue

		var fc: Vector3 = port["center"]
		var world_fc: Vector3 = scaffold_root.global_transform * fc
		var proj_pos: Vector2 = camera_3d.unproject_position(world_fc)
		var d: float = proj_pos.distance_to(screen_pos)
		if d < min_dist:
			min_dist = d
			best_port = p_idx

	return best_port


func snap_cell(cell_idx: int) -> void:
	if cell_idx < 0 or cell_idx >= 3 or assembled_cells[cell_idx]:
		return

	assembled_cells[cell_idx] = true
	Input.vibrate_handheld(30)

	_rebuild_tray()
	_update_progress_display()
	_render_scaffold()

	if get_assembled_count() == 3:
		_trigger_synthesis()


func get_assembled_count() -> int:
	var count: int = 0
	for c in assembled_cells:
		if c: count += 1
	return count


func _update_progress_display() -> void:
	var count: int = get_assembled_count()
	for i in range(3):
		if i < progress_pips.size():
			if assembled_cells[i]:
				progress_pips[i].color = RC_COLORS[i]
			else:
				progress_pips[i].color = Color(Style.DIM, 0.4)

	if current_mode == Mode.CLUSTER:
		if count == 3:
			lbl_title.text = "✦ 3-RD CLUSTER SYNTHESIZED ✦"
			lbl_title.add_theme_color_override("font_color", Style.BRIGHT)
			lbl_status.text = "3 / 3 RHOMBIC CELLS ASSEMBLED • Space-Filling Triad Complete"
			lbl_status.add_theme_color_override("font_color", Style.BRIGHT)
		else:
			lbl_title.text = "RHOMBIC DODECAHEDRON SYNTHESIS"
			lbl_title.add_theme_color_override("font_color", Style.BRIGHT)
			lbl_status.text = "%d / 3 RHOMBIC CELLS • Drag RC to dock face-by-face" % count
			lbl_status.add_theme_color_override("font_color", Color(Style.BRIGHT, 0.85))


func _trigger_synthesis() -> void:
	is_synthesized = true
	synthesis_time = 0.0
	if full_3rd_instance:
		full_3rd_instance.visible = true
	Input.vibrate_handheld(60)


func reset_assembly() -> void:
	assembled_cells[0] = true
	assembled_cells[1] = false
	assembled_cells[2] = false
	is_synthesized = false
	if full_3rd_instance:
		full_3rd_instance.visible = false
	_rebuild_tray()
	_update_progress_display()
	_render_scaffold()


func auto_assemble_all() -> void:
	assembled_cells[0] = true
	assembled_cells[1] = true
	assembled_cells[2] = true
	_rebuild_tray()
	_update_progress_display()
	_trigger_synthesis()
	_render_scaffold()


func _render_scaffold() -> void:
	for i in range(3):
		if i < cell_mesh_nodes.size():
			cell_mesh_nodes[i].visible = assembled_cells[i]

	if port_immediate_mesh:
		port_immediate_mesh.clear_surfaces()
		var has_ports := false
		for p_idx in range(PORT_FACES.size()):
			var port: Dictionary = PORT_FACES[p_idx]
			var t_cell: int = port["target_cell"]
			if not assembled_cells[t_cell]:
				has_ports = true
				break
		if has_ports:
			port_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
			for p_idx in range(PORT_FACES.size()):
				var port: Dictionary = PORT_FACES[p_idx]
				var t_cell: int = port["target_cell"]
				if not assembled_cells[t_cell]:
					var is_hovered: bool = (p_idx == targeted_port)
					var port_col: Color = Color(Style.BRIGHT, 0.95) if is_hovered else Color(Style.LINE, 0.5)
					var pts: Array = port["vertices"]
					var pt_count: int = pts.size()
					for j in range(pt_count):
						var p1: Vector3 = pts[j]
						var p2: Vector3 = pts[(j + 1) % pt_count]
						port_immediate_mesh.surface_set_color(port_col)
						port_immediate_mesh.surface_add_vertex(p1)
						port_immediate_mesh.surface_set_color(port_col)
						port_immediate_mesh.surface_add_vertex(p2)
			port_immediate_mesh.surface_end()


# --- TOUCH ORBIT & PROCESS LOOP ---

func _on_stage_input(event: InputEvent) -> void:
	if active_drag_idx >= 0:
		return

	if current_mode == Mode.CHARACTER:
		_handle_character_stage_input(event)
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		is_orbit_dragging = event.pressed
		orbit_drag_last = event.position
	elif event is InputEventScreenTouch:
		is_orbit_dragging = event.pressed
		orbit_drag_last = event.position
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and is_orbit_dragging:
		var pos: Vector2 = event.position if event is InputEventScreenDrag else event.position
		var delta: Vector2 = pos - orbit_drag_last
		orbit_drag_last = pos
		rot_euler.x += delta.x * 0.008
		rot_euler.y = clampf(rot_euler.y + delta.y * 0.008, -PI * 0.45, PI * 0.45)
		rot_vel = Vector2(delta.x * 0.0004, delta.y * 0.0002)


func _handle_character_stage_input(event: InputEvent) -> void:
	if not character_inst or not camera_3d:
		return

	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		is_orbit_dragging = event.pressed
		orbit_drag_last = event.position
		_handle_character_reach(event.position, event.pressed)
	elif event is InputEventScreenTouch:
		is_orbit_dragging = event.pressed
		orbit_drag_last = event.position
		_handle_character_reach(event.position, event.pressed)
	elif (event is InputEventMouseMotion or event is InputEventScreenDrag) and is_orbit_dragging:
		var pos: Vector2 = event.position
		var delta: Vector2 = pos - orbit_drag_last
		orbit_drag_last = pos
		rot_euler.x += delta.x * 0.006
		rot_euler.y = clampf(rot_euler.y + delta.y * 0.006, -PI * 0.35, PI * 0.35)
		rot_vel = Vector2(delta.x * 0.0003, delta.y * 0.00015)


func _handle_character_reach(screen_pos: Vector2, active: bool) -> void:
	if not character_inst:
		return
	if not active:
		character_inst.set_reach_target(Vector3.ZERO, false)
		return

	if not camera_3d or not camera_3d.is_inside_tree():
		var fallback_target := Vector3((screen_pos.x - 200.0) * 0.001, (300.0 - screen_pos.y) * 0.001, 0.25)
		character_inst.look_target = fallback_target
		character_inst.set_reach_target(fallback_target, true)
		return

	var ray_origin := camera_3d.project_ray_origin(screen_pos)
	var ray_normal := camera_3d.project_ray_normal(screen_pos)

	# Raycast onto interaction plane in front of character (facing camera)
	var cam_fwd := -camera_3d.global_transform.basis.z.normalized()
	var char_center: Vector3 = character_inst.node_chest.global_position if character_inst.node_chest else character_inst.global_position
	var plane := Plane(cam_fwd, char_center + cam_fwd * 0.05)
	var hit: Variant = plane.intersects_ray(ray_origin, ray_normal)
	if hit == null:
		hit = Plane(-cam_fwd, char_center + cam_fwd * 0.05).intersects_ray(ray_origin, ray_normal)
	if hit != null:
		character_inst.look_target = hit as Vector3
		character_inst.set_reach_target(hit as Vector3, true)
	else:
		character_inst.set_reach_target(char_center + cam_fwd * 0.1, true)


func _process(delta: float) -> void:
	if not is_orbit_dragging:
		if current_mode == Mode.CLUSTER:
			rot_euler += rot_vel
			rot_vel = rot_vel.lerp(Vector2(0.002, 0.001), delta * 2.0)
		else:
			rot_vel = rot_vel.lerp(Vector2.ZERO, delta * 4.0)
			rot_euler += rot_vel

	rot_euler.x = fmod(rot_euler.x, TAU)
	if scaffold_root:
		if current_mode == Mode.CHARACTER:
			# In character mode, the ground plane must remain strictly horizontal (normal +Y).
			# Dragging horizontally applies turntable yaw around the Y-axis.
			scaffold_root.transform.basis = Basis.from_euler(Vector3(0.0, rot_euler.x, 0.0))

			# Dragging vertically smoothly adjusts camera elevation looking down at Hexy
			if camera_3d != null:
				var base_pitch: float = deg_to_rad(8.0)
				var cam_pitch: float = clampf(base_pitch + rot_euler.y * 0.35, deg_to_rad(2.0), deg_to_rad(28.0))
				var cam_dist: float = 3.0
				var target_y: float = -0.05
				camera_3d.position = Vector3(0.0, target_y + cam_dist * sin(cam_pitch), cam_dist * cos(cam_pitch))
				camera_3d.rotation = Vector3(-cam_pitch, 0.0, 0.0)
		else:
			scaffold_root.transform.basis = Basis.from_euler(Vector3(rot_euler.y, rot_euler.x, 0.0))

	if current_mode == Mode.JOINT_CHAIN:
		_update_joint_chain_kinematics()
	elif current_mode == Mode.CLUSTER:
		if is_synthesized:
			synthesis_time += delta
			if full_3rd_instance:
				full_3rd_instance.rotate_y(delta * 0.5)


func _on_close_pressed() -> void:
	closed.emit()


var _drag_from_y: float = INF

func _on_top_bar_gui_input(event: InputEvent) -> void:
	var press: Variant = _press_at(event)
	if press != null:
		_drag_from_y = (press as Vector2).y
		return
	var at: Variant = _release_at(event)
	if at == null:
		return
	var travel: float = (at as Vector2).y - _drag_from_y
	_drag_from_y = INF
	if travel >= SWIPE_PX:
		closed.emit()


static func _release_at(event: InputEvent) -> Variant:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			return mb.position
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if not st.pressed:
			return st.position
	return null


static func _press_at(event: InputEvent) -> Variant:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			return mb.position
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		if st.pressed:
			return st.position
	return null


func _fit_to_viewport() -> void:
	var vp: Viewport = get_viewport()
	if vp == null:
		return
	var r: Rect2 = vp.get_visible_rect()
	if r.size.x < 8.0 or r.size.y < 8.0:
		return
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2.ZERO
	size = r.size
	if bg != null:
		bg.position = Vector2.ZERO
		bg.size = r.size
	if stage_container != null:
		stage_container.position = Vector2.ZERO
		stage_container.size = r.size
	if panel != null:
		panel.position = Vector2.ZERO
		panel.size = r.size


## The retired bubble.gd skin (its one used constant set): the panel box of the sheet.
static func _skin() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color(Style.GROUND, 0.8)
	box.border_width_left = 1
	box.border_width_top = 1
	box.border_width_right = 1
	box.border_width_bottom = 1
	box.border_color = Color(Style.LINE, 0.35)
	box.corner_radius_top_left = 12
	box.corner_radius_top_right = 12
	box.corner_radius_bottom_right = 12
	box.corner_radius_bottom_left = 12
	return box
