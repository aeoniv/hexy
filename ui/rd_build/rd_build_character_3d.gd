class_name RdBuildCharacter3D
extends Node3D
## (fx112) by path: a class_name resolves only once the editor cache knows the file.
const DragonData = preload("res://ui/rd_build/dragon_data.gd")

## HEXY CHARACTER 3D
##
## A functional, living biped character formed by 11 interconnected Rhombic Dodecahedra,
## with full support for the 51-cell Hexy Dragon across all biological growth phases.
## Features:
## - 11 discrete RD crystal bioskin shells (Head 2x scale, 10 modular body/limb cells 1x scale)
## - 51-cell Rhombic Dodecahedron Hexy Dragon morphology with 5 growth phases
## - Internal active tensegrity cores (RdBuildJoint3D) inside each cell
## - Two-bone procedural leg IK & bipedal walking gait / Quadrupedal dragon prowl
## - Articulated spine breathing, serpentine undulation, and thoracic torsion
## - Dynamic look-at targeting with expressive pupil reticle
## - Crystalline PBR glassmorphism shader with reactive emissive glow

enum CharacterModel {
	HUMANOID,
	DRAGON
}

@export var character_model: CharacterModel = CharacterModel.DRAGON:
	set(v):
		character_model = v
		if is_node_ready() or is_inside_tree() or not shell_mesh_instances.is_empty():
			_rebuild_character()

## N13 section 10 -- TWO STAGES, DECIDED BY ONE FACT: is there an
## accelerometer? Accel needs no Android permission and no prompt, so on a
## phone the creature is bound to it from second zero -- it is alive before
## anything has been taught, read or asked. EGG is not a tutorial or a timer:
## it is simply what is left when there is no accel to be alive with (a
## desktop, a headless run, a phone whose sensor is dead), and there the
## creature holds still and DOORS is the whole of the surface.
enum Stage {
	EGG,
	CREATURE
}

enum State {
	IDLE,
	WALK,
	SQUAT,
	ALERT,
	SLEEP
}

# --- Configuration & Tuning ---
@export var current_state: State = State.IDLE:
	set(v):
		current_state = v
		_state_time = 0.0

@export var look_target: Vector3 = Vector3(0, 0.2, 1.5)

## How far the creature leans per g of sideways accel, and how fast the lean
## follows. Small: this is liveliness, not a physics rig.
const ACCEL_LEAN := 0.16
const ACCEL_FOLLOW := 6.0
const GRAVITY_MSS := 9.80665
## Below this the reading is indistinguishable from "no sensor at all".
const ACCEL_EPSILON := 0.05

## `func() -> Vector3` in m/s^2. Unset: `Input.get_accelerometer()`, which is
## the device accel on Android and Vector3.ZERO everywhere else.
static var global_accel_provider: Callable = Callable()
static var global_gyro_provider: Callable = Callable()
static var global_gravity_provider: Callable = Callable()
static var global_mag_provider: Callable = Callable()

var accel_provider: Callable = Callable()
var gyro_provider: Callable = Callable()
var gravity_provider: Callable = Callable()
var mag_provider: Callable = Callable()

## Filtered sensor signals driving the biomorphic animation
var _smooth_accel := Vector3.ZERO
var _smooth_gyro := Vector3.ZERO
var _smooth_gravity := Vector3(0.0, -GRAVITY_MSS, 0.0)
var _smooth_mag := Vector3.ZERO
var _dyn_accel := Vector3.ZERO
var _motion_energy: float = 0.0
var _jerk: float = 0.0
var _last_accel_sample := Vector3.ZERO
var _stillness_time: float = 0.0
var _has_sensors: bool = false
var _has_mag: bool = false
var _compass_heading: float = 0.0

## Second-order dynamic spring-damper inertia (tensegrity mass momentum)
var _inertial_lag_trans := Vector3.ZERO
var _inertial_lag_tvel := Vector3.ZERO
var _inertial_lag_rot := Vector3.ZERO
var _inertial_lag_rvel := Vector3.ZERO
const INERTIA_K: float = 46.0
const INERTIA_C: float = 9.2

## Vestibulo-Ocular Reflex (VOR) & Expressive Gaze Stabilization
var _vor_yaw: float = 0.0
var _vor_pitch: float = 0.0
var _vor_roll: float = 0.0
var _kinetic_pupil_scale: float = 1.0

## Dynamic aerodynamic gliding & flight banking
var _flight_weight: float = 0.0

## 3-Segment Centrifugal Whip Tail dynamics
var _tail_lag_1: float = 0.0
var _tail_lag_2: float = 0.0
var _tail_lag_3: float = 0.0
var _tail_vel_1: float = 0.0
var _tail_vel_2: float = 0.0
var _tail_vel_3: float = 0.0

## The one escape hatch, for a surface whose whole job is to LOOK at the
## character (the playground sheet, a render test): with the gate off the
## stage is pinned to CREATURE and accel, when there is any, still drives it.
@export var stage_gate: bool = false
var stage: Stage = Stage.CREATURE
var _lean := Vector2.ZERO

## N12 section 4 -- WAKE -> HESITATE. A cast that carries `wake: true` is read
## by the creature's expression and nothing else: a brief lean-back and a held
## breath (the gait clock stops while the hesitation is strong), decaying on
## its own. `hesitation` is 0 at rest and jumps to `strength` on `hesitate()`.
const HESITATE_LEAN := 0.10
const HESITATE_DECAY := 2.2
const HESITATE_PAUSE := 0.35
var hesitation: float = 0.0

## N13 section 6 / faces.md section 5 -- FIVE-STAGE GROWTH. The body IS the
## stage: 1 -> 3 -> 5 -> 7 -> 11 RD cells (hexy5.glb), toggled as cell
## visibility on this one scene. Cells are added from the core outward and
## removed the same way. Orthogonal to `Stage` (accel gate).
enum Growth {
	EGG,
	HATCHLING,
	PUP,
	COMPANION,
	ELDER
}

## Cells visible per growth, cumulative, by hexy5.glb node name.
const CELLS_BY_GROWTH: Dictionary = {
	Growth.EGG: ["hexy_head"],
	Growth.HATCHLING: ["hexy_head", "hexy_chest_neck", "hexy_pelvis"],
	Growth.PUP: ["hexy_head", "hexy_chest_neck", "hexy_pelvis",
		"hexy_shoulder_left", "hexy_shoulder_right"],
	Growth.COMPANION: ["hexy_head", "hexy_chest_neck", "hexy_pelvis",
		"hexy_shoulder_left", "hexy_shoulder_right",
		"hexy_thigh_left", "hexy_thigh_right"],
	Growth.ELDER: ["hexy_head", "hexy_chest_neck", "hexy_pelvis",
		"hexy_shoulder_left", "hexy_shoulder_right",
		"hexy_thigh_left", "hexy_thigh_right",
		"hexy_arm_left", "hexy_arm_right",
		"hexy_foot_left", "hexy_foot_right"],
}

@export var growth: Growth = Growth.ELDER:
	set(v):
		growth = v
		if character_model == CharacterModel.DRAGON:
			dragon_phase = int(v)
		_apply_growth()

@export var walk_speed: float = 2.4
@export var breathing_rate: float = 1.6
@export var breathing_amplitude: float = 0.022
@export var tensegrity_tension: float = 1.0:
	set(v):
		tensegrity_tension = clampf(v, 0.2, 2.5)
		_apply_tension_to_joints()

@export var crystal_shell_visible: bool = true:
	set(v):
		crystal_shell_visible = v
		_update_shell_visibility()

@export var internal_tensegrity_visible: bool = false:
	set(v):
		internal_tensegrity_visible = v
		_update_tensegrity_visibility()

@export var intercell_ligaments_visible: bool = false:
	set(v):
		intercell_ligaments_visible = v
		if ligament_mesh_inst:
			ligament_mesh_inst.visible = v

# --- Screen-Touch Arm Reach IK ---
@export var reach_target: Vector3 = Vector3(0, 0.08, 0.20)
@export var is_reaching: bool = false
var reach_weight_left: float = 0.0
var reach_weight_right: float = 0.0

# Node Hierarchy References
var node_pelvis: Node3D
var node_chest: Node3D
var node_head: Node3D

var node_shoulder_left: Node3D
var node_arm_left: Node3D

var node_shoulder_right: Node3D
var node_arm_right: Node3D

var node_thigh_left: Node3D
var node_foot_left: Node3D

var node_thigh_right: Node3D
var node_foot_right: Node3D

# Visual Elements
var shell_mesh_instances: Dictionary = {}
var model_state: String = "unknown"
@export var parts_root: String = "res://ui/rd_build/parts/"
var tensegrity_joints: Dictionary = {}
var eye_anchor_node: Node3D = null
var eye_pupil_node: MeshInstance3D = null
var eye_iris_node: MeshInstance3D = null
var ligament_mesh_inst: MeshInstance3D = null
var ligament_immediate_mesh: ImmediateMesh = null
var _ligament_joints: Array[Dictionary] = []
var ground_shadow_mesh_inst: MeshInstance3D = null

# Materials
var crystal_material: ShaderMaterial
var wire_material: StandardMaterial3D
var eye_material: StandardMaterial3D
var iris_material: StandardMaterial3D
var ligament_material: StandardMaterial3D

# Internal Animation & Kinematics State
var _anim_time: float = 0.0
var _state_time: float = 0.0
var _gait_phase: float = 0.0

# Base rest offsets relative to parent in neutral pose (exact from hexy.glb)
const REST_OFFSETS: Dictionary = {
	"pelvis":         Vector3( 0.0003, -0.0315,  0.0000),
	"chest_neck":     Vector3(-0.0005,  0.1271,  0.0446),  # relative to pelvis
	"head":           Vector3(-0.0003,  0.0634, -0.0451),  # relative to chest_neck
	"shoulder_left":  Vector3(-0.0386, -0.0637, -0.0223),  # relative to chest_neck
	"arm_left":       Vector3(-0.0614, -0.0015, -0.0004),  # relative to shoulder_left
	"shoulder_right": Vector3( 0.0391, -0.0634, -0.0223),  # relative to chest_neck
	"arm_right":      Vector3( 0.0615, -0.0010, -0.0004),  # relative to shoulder_right
	"thigh_left":     Vector3(-0.0386, -0.0637, -0.0223),  # relative to pelvis
	"foot_left":      Vector3(-0.0386, -0.0637, -0.0223),  # relative to thigh_left
	"thigh_right":    Vector3( 0.0391, -0.0634, -0.0223),  # relative to pelvis
	"foot_right":     Vector3( 0.0391, -0.0634, -0.0223),  # relative to thigh_right
}

# Neutral biomorphic stance for Hexy Dragon: perched proud stance, arched tail, grounded paws
const DRAGON_REST_POSE: Dictionary = {
	"pelvis": Vector3(0.38, 0.0, 0.0),
	"spine": Vector3(-0.04, 0.0, 0.0),
	"chest": Vector3(-0.04, 0.0, 0.0),
	"neck": Vector3(-0.06, 0.0, 0.0),
	"head": Vector3(-0.08, 0.0, 0.0),
	"wing_l_1": Vector3.ZERO,
	"wing_l_2": Vector3.ZERO,
	"wing_r_1": Vector3.ZERO,
	"wing_r_2": Vector3.ZERO,
	"leg_l_1": Vector3(-0.18, 0.0, 0.0),
	"leg_l_2": Vector3(-0.12, 0.0, 0.0),
	"leg_r_1": Vector3(-0.18, 0.0, 0.0),
	"leg_r_2": Vector3(-0.12, 0.0, 0.0),
	"tail_1": Vector3(-0.24, 0.0, 0.0),
	"tail_2": Vector3(-0.16, 0.0, 0.0),
	"tail_3": Vector3(-0.08, 0.0, 0.0),
}

# Foot ground rest positions (in pelvis local space)
var _foot_left_rest: Vector3
var _foot_right_rest: Vector3

# Additional skeletal references for Dragon morphology
var node_spine: Node3D = null
var node_neck: Node3D = null
var node_tail: Node3D = null
var dragon_bones: Dictionary = {}
var _dragon_rest_bone_positions: Dictionary = {}
var dragon_cell_nodes: Dictionary = {}
var _dragon_cell_rest_offsets: Dictionary = {}
var _dragon_cell_roles: Dictionary = {}
var _dragon_cell_cluster: Dictionary = {}
var dragon_phase: int = 5

## (rhythm) THE MOOD LAYER over the reflex layer: six rhythm lines eased over
## minutes (scripts/logic/rhythm/dragon_mood.gd), plus the moments.
const DragonMoodScript := preload("res://scripts/logic/rhythm/dragon_mood.gd")
var mood: Dictionary = DragonMoodScript.neutral()
var _mood_target: Dictionary = DragonMoodScript.neutral()
var _mood_on: bool = false
var _mood_logged_t: float = -1000.0
var _mood_glow_set: float = -1.0
var _mood_prev: Dictionary = {}
var moment_turn: float = 0.0
var moment_stretch: float = 0.0
var _beat_bpm: float = 0.0
var _beat_left: float = 0.0

func _active_dragon_cluster() -> int:
	return int(DragonData.PHASE_TO_CLUSTER.get(dragon_phase, 5))

# Harmonic spring impulse wobble on whole creature body
var _wobble_rot: Vector3 = Vector3.ZERO
var _wobble_vel: Vector3 = Vector3.ZERO
var _wobble_trans: Vector3 = Vector3.ZERO
var _wobble_tvel: Vector3 = Vector3.ZERO
const CHAR_SPRING_K: float = 160.0
const CHAR_DAMPING_C: float = 12.0

func apply_impulse(strength: float = 1.0) -> void:
	var dir := Vector3(randf_range(-1.0, 1.0), randf_range(-0.5, 1.0), randf_range(-1.0, 1.0)).normalized()
	_wobble_vel += dir * strength * 4.5
	_wobble_tvel += Vector3(dir.x * 0.02, dir.y * 0.04, dir.z * 0.02) * strength

func reset_to_neutral() -> void:
	_wobble_rot = Vector3.ZERO
	_wobble_vel = Vector3.ZERO
	_wobble_trans = Vector3.ZERO
	_wobble_tvel = Vector3.ZERO
	_inertial_lag_trans = Vector3.ZERO
	_inertial_lag_tvel = Vector3.ZERO
	_inertial_lag_rot = Vector3.ZERO
	_inertial_lag_rvel = Vector3.ZERO
	_vor_yaw = 0.0
	_vor_pitch = 0.0
	_vor_roll = 0.0
	_tail_lag_1 = 0.0
	_tail_lag_2 = 0.0
	_tail_lag_3 = 0.0
	_tail_vel_1 = 0.0
	_tail_vel_2 = 0.0
	_tail_vel_3 = 0.0
	_flight_weight = 0.0
	_anim_time = 0.0
	_state_time = 0.0
	_gait_phase = 0.0
	if character_model == CharacterModel.DRAGON:
		rotation = Vector3.ZERO
		position = Vector3(0.0, 0.08, 0.0)
		_reset_dragon_limbs_neutral()

func _ready() -> void:
	_init_materials()
	_rebuild_character()

func _clear_character_nodes() -> void:
	for mi in shell_mesh_instances.values():
		if mi is Node: mi.queue_free()
	shell_mesh_instances.clear()
	for j in tensegrity_joints.values():
		if j is Node: j.queue_free()
	tensegrity_joints.clear()
	if ligament_mesh_inst and is_instance_valid(ligament_mesh_inst):
		ligament_mesh_inst.queue_free()
		ligament_mesh_inst = null
		ligament_immediate_mesh = null
	_ligament_joints.clear()
	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.queue_free()
		ground_shadow_mesh_inst = null
	if eye_anchor_node and is_instance_valid(eye_anchor_node):
		eye_anchor_node.queue_free()
		eye_anchor_node = null
		eye_pupil_node = null
		eye_iris_node = null
	for cn in dragon_cell_nodes.values():
		if cn is Node and is_instance_valid(cn) and cn.get_parent() == self:
			cn.queue_free()
	dragon_cell_nodes.clear()
	_dragon_cell_rest_offsets.clear()
	_dragon_cell_roles.clear()
	_dragon_cell_cluster.clear()
	for b in [node_pelvis, node_chest, node_head, node_shoulder_left, node_arm_left,
			  node_shoulder_right, node_arm_right, node_thigh_left, node_foot_left,
			  node_thigh_right, node_foot_right, node_spine, node_neck, node_tail,
			  node_wing_left, node_wing_right, node_leg_left, node_leg_right]:
		if b and is_instance_valid(b) and b.get_parent() == self:
			b.queue_free()
	node_pelvis = null
	node_chest = null
	node_head = null
	node_shoulder_left = null
	node_arm_left = null
	node_shoulder_right = null
	node_arm_right = null
	node_thigh_left = null
	node_foot_left = null
	node_thigh_right = null
	node_foot_right = null
	node_spine = null
	node_neck = null
	node_tail = null
	node_wing_left = null
	node_wing_right = null
	node_leg_left = null
	node_leg_right = null
	dragon_bones.clear()
	_dragon_rest_bone_positions.clear()

func _rebuild_character() -> void:
	_clear_character_nodes()
	if character_model == CharacterModel.HUMANOID:
		_build_skeletal_hierarchy()
		_build_crystal_shells()
		model_state = "present" if shell_mesh_instances.size() == 11 else "absent"
		_build_internal_tensegrity_cores()
		_build_intercell_ligaments()
		_build_eye_aperture()
		_foot_left_rest = REST_OFFSETS["thigh_left"] + REST_OFFSETS["foot_left"]
		_foot_right_rest = REST_OFFSETS["thigh_right"] + REST_OFFSETS["foot_right"]
	else:
		_build_dragon_hierarchy()
		_build_dragon_crystal_shells()
		model_state = "present" if shell_mesh_instances.size() == 51 else "absent"
		_build_dragon_internal_tensegrity_cores()
		_build_dragon_intercell_ligaments()
		_build_dragon_eye_aperture()
		_build_dragon_ground_shadow()
		_reset_dragon_limbs_neutral()
	_apply_growth()
	if ligament_mesh_inst:
		ligament_mesh_inst.visible = intercell_ligaments_visible
	refresh_stage()
	if model_state == "absent":
		for child in get_children():
			if child is Node3D:
				child.hide()
		var label := Label3D.new()
		label.text = "model unavailable"
		label.position.y = 0.3
		add_child(label)

func _init_materials() -> void:
	# Architectural Rhombic Dodecahedral Shell Shader with dark accent bands
	var shader = Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(0.72, 0.76, 0.80, 1.0);
uniform vec4 accent_color : source_color = vec4(0.32, 0.32, 0.36, 1.0);
uniform float band_cutoff = -100.0;
uniform bool has_accent_band = false;
uniform float roughness : hint_range(0.0, 1.0) = 0.28;
uniform float metallic : hint_range(0.0, 1.0) = 0.10;
uniform float clearcoat : hint_range(0.0, 1.0) = 0.5;
uniform float rim : hint_range(0.0, 1.0) = 0.35;
// (legible home) a per-cell inner glow, brightest where the cell faces the eye (its core)
instance uniform float glow = 0.0;
uniform vec4 glow_color : source_color = vec4(0.45, 0.80, 1.0, 1.0);

varying vec3 local_pos;

void vertex() {
	local_pos = VERTEX;
}

void fragment() {
	vec4 col = base_color;
	if (has_accent_band && local_pos.y < band_cutoff) {
		col = accent_color;
	}
	ALBEDO = col.rgb;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	SPECULAR = 0.5;
	RIM = rim;
	CLEARCOAT = clearcoat;
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	EMISSION = glow_color.rgb * glow * (0.25 + 0.75 * facing * facing * facing);
}
"""
	crystal_material = ShaderMaterial.new()
	crystal_material.shader = shader
	crystal_material.set_shader_parameter("base_color", Color(0.72, 0.76, 0.80, 1.0))
	crystal_material.set_shader_parameter("accent_color", Color(0.32, 0.32, 0.36, 1.0))
	crystal_material.set_shader_parameter("has_accent_band", false)

	# Wireframe CAD Edge Material (crisp dark outlines separating planar facets)
	wire_material = StandardMaterial3D.new()
	wire_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire_material.albedo_color = Color(0.20, 0.22, 0.25, 0.95)
	wire_material.render_priority = 1

	# Inter-cell Elastic Ligament Material (Additive luminous neon glow)
	ligament_material = StandardMaterial3D.new()
	ligament_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ligament_material.vertex_color_use_as_albedo = true
	ligament_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ligament_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	ligament_material.cull_mode = BaseMaterial3D.CULL_DISABLED

	# Eye Pupil (black reflective center)
	eye_material = StandardMaterial3D.new()
	eye_material.albedo_color = Color(0.04, 0.05, 0.08, 1.0)
	eye_material.roughness = 0.1
	eye_material.metallic = 0.9

	# Eye Iris (glowing cyan / amber ring)
	iris_material = StandardMaterial3D.new()
	iris_material.albedo_color = Color(0.12, 0.88, 1.0, 1.0)
	iris_material.emission_enabled = true
	iris_material.emission = Color(0.15, 0.90, 1.0)
	iris_material.emission_energy_multiplier = 2.2

func _build_skeletal_hierarchy() -> void:
	# Root: Pelvis
	node_pelvis = Node3D.new()
	node_pelvis.name = "Pelvis"
	node_pelvis.position = REST_OFFSETS["pelvis"]
	add_child(node_pelvis)

	# Spine / Chest
	node_chest = Node3D.new()
	node_chest.name = "ChestNeck"
	node_chest.position = REST_OFFSETS["chest_neck"]
	node_pelvis.add_child(node_chest)

	# Head (Scale 2.0x)
	node_head = Node3D.new()
	node_head.name = "Head"
	node_head.position = REST_OFFSETS["head"]
	node_chest.add_child(node_head)

	# Left Arm Chain
	node_shoulder_left = Node3D.new()
	node_shoulder_left.name = "ShoulderLeft"
	node_shoulder_left.position = REST_OFFSETS["shoulder_left"]
	node_chest.add_child(node_shoulder_left)

	node_arm_left = Node3D.new()
	node_arm_left.name = "ArmLeft"
	node_arm_left.position = REST_OFFSETS["arm_left"]
	node_shoulder_left.add_child(node_arm_left)

	# Right Arm Chain
	node_shoulder_right = Node3D.new()
	node_shoulder_right.name = "ShoulderRight"
	node_shoulder_right.position = REST_OFFSETS["shoulder_right"]
	node_chest.add_child(node_shoulder_right)

	node_arm_right = Node3D.new()
	node_arm_right.name = "ArmRight"
	node_arm_right.position = REST_OFFSETS["arm_right"]
	node_shoulder_right.add_child(node_arm_right)

	# Left Leg Chain
	node_thigh_left = Node3D.new()
	node_thigh_left.name = "ThighLeft"
	node_thigh_left.position = REST_OFFSETS["thigh_left"]
	node_pelvis.add_child(node_thigh_left)

	node_foot_left = Node3D.new()
	node_foot_left.name = "FootLeft"
	node_foot_left.position = REST_OFFSETS["foot_left"]
	node_thigh_left.add_child(node_foot_left)

	# Right Leg Chain
	node_thigh_right = Node3D.new()
	node_thigh_right.name = "ThighRight"
	node_thigh_right.position = REST_OFFSETS["thigh_right"]
	node_pelvis.add_child(node_thigh_right)

	node_foot_right = Node3D.new()
	node_foot_right.name = "FootRight"
	node_foot_right.position = REST_OFFSETS["foot_right"]
	node_thigh_right.add_child(node_foot_right)

func _build_crystal_shells() -> void:
	var part_map = {
		"head": node_head,
		"chest_neck": node_chest,
		"shoulder_left": node_shoulder_left,
		"arm_left": node_arm_left,
		"shoulder_right": node_shoulder_right,
		"arm_right": node_arm_right,
		"pelvis": node_pelvis,
		"thigh_left": node_thigh_left,
		"foot_left": node_foot_left,
		"thigh_right": node_thigh_right,
		"foot_right": node_foot_right
	}

	var accent_cutoffs = {
		"head": -0.048,
		"arm_left": -0.022,
		"arm_right": -0.022,
		"foot_left": -0.024,
		"foot_right": -0.024,
	}

	for part_name in part_map.keys():
		var parent_node: Node3D = part_map[part_name]
		var mesh_path = parts_root + part_name + ".tres"
		var mesh_res = load(mesh_path) if ResourceLoader.exists(mesh_path) else null
		if mesh_res:
			var mi = MeshInstance3D.new()
			mi.name = "ShellMesh_" + part_name
			mi.mesh = mesh_res
			
			if accent_cutoffs.has(part_name):
				var mat: ShaderMaterial = crystal_material.duplicate()
				mat.set_shader_parameter("has_accent_band", true)
				mat.set_shader_parameter("band_cutoff", accent_cutoffs[part_name])
				mi.material_override = mat
			else:
				mi.material_override = crystal_material
			
			# Wireframe edge lines for crisp CAD facet outline
			var wire_mesh = _create_wireframe_mesh_from_array_mesh(mesh_res as ArrayMesh)
			if wire_mesh:
				var wire_inst = MeshInstance3D.new()
				wire_inst.name = "WireEdges"
				wire_inst.mesh = wire_mesh
				wire_inst.material_override = wire_material
				mi.add_child(wire_inst)

			parent_node.add_child(mi)
			shell_mesh_instances[part_name] = mi

func _create_wireframe_mesh_from_array_mesh(arr_mesh: ArrayMesh) -> ArrayMesh:
	if not arr_mesh or arr_mesh.get_surface_count() == 0:
		return null
	var surface_arrays = arr_mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = surface_arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = surface_arrays[Mesh.ARRAY_INDEX]
	if verts.is_empty():
		return null
	
	# Group triangles and find feature edges (dihedral angle > ~18 degrees, dot < 0.95)
	var edge_map := {} # key: [Vector3, Vector3] -> Array of face normals
	var tri_count = (indices.size() if not indices.is_empty() else verts.size()) / 3
	
	for t in range(tri_count):
		var i0: int = indices[3 * t] if not indices.is_empty() else 3 * t
		var i1: int = indices[3 * t + 1] if not indices.is_empty() else 3 * t + 1
		var i2: int = indices[3 * t + 2] if not indices.is_empty() else 3 * t + 2
		
		var p0 = verts[i0]
		var p1 = verts[i1]
		var p2 = verts[i2]
		var fn = (p1 - p0).cross(p2 - p0).normalized()
		
		_record_edge(edge_map, p0, p1, fn)
		_record_edge(edge_map, p1, p2, fn)
		_record_edge(edge_map, p2, p0, fn)
	
	var line_verts := PackedVector3Array()
	for edge_key in edge_map.keys():
		var fn_list: Array = edge_map[edge_key]
		var is_feature = false
		if fn_list.size() == 1:
			is_feature = true
		elif fn_list.size() >= 2:
			var dot = (fn_list[0] as Vector3).dot(fn_list[1] as Vector3)
			if dot < 0.95: # Real sharp Rhombic facet boundary!
				is_feature = true
		if is_feature:
			line_verts.append(edge_key[0])
			line_verts.append(edge_key[1])
	
	var wire_arrays := []
	wire_arrays.resize(Mesh.ARRAY_MAX)
	wire_arrays[Mesh.ARRAY_VERTEX] = line_verts
	
	var wire_mesh = ArrayMesh.new()
	wire_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, wire_arrays)
	return wire_mesh

func _record_edge(edge_map: Dictionary, p_a: Vector3, p_b: Vector3, fn: Vector3) -> void:
	var q_a = p_a.snapped(Vector3.ONE * 0.0001)
	var q_b = p_b.snapped(Vector3.ONE * 0.0001)
	var edge = [q_a, q_b] if (q_a < q_b) else [q_b, q_a]
	if not edge_map.has(edge):
		edge_map[edge] = []
	edge_map[edge].append(fn)

func _build_internal_tensegrity_cores() -> void:
	var part_map = {
		"head": {"node": node_head, "scale": 0.12},
		"chest_neck": {"node": node_chest, "scale": 0.06},
		"pelvis": {"node": node_pelvis, "scale": 0.06},
		"shoulder_left": {"node": node_shoulder_left, "scale": 0.055},
		"arm_left": {"node": node_arm_left, "scale": 0.055},
		"shoulder_right": {"node": node_shoulder_right, "scale": 0.055},
		"arm_right": {"node": node_arm_right, "scale": 0.055},
		"thigh_left": {"node": node_thigh_left, "scale": 0.055},
		"foot_left": {"node": node_foot_left, "scale": 0.055},
		"thigh_right": {"node": node_thigh_right, "scale": 0.055},
		"foot_right": {"node": node_foot_right, "scale": 0.055},
	}

	var RdTensegrityJointClass = load("res://ui/rd_build/rd_build_joint_3d.gd")
	if not RdTensegrityJointClass:
		return

	for part_name in part_map.keys():
		var info = part_map[part_name]
		var parent_node: Node3D = info["node"]
		var j_scale: float = info["scale"]

		var joint: RdBuildJoint3D = RdTensegrityJointClass.new()
		joint.name = "TensegrityCore_" + part_name
		joint.joint_scale = j_scale
		joint.cord_tension = tensegrity_tension
		joint.visible = internal_tensegrity_visible
		parent_node.add_child(joint)
		tensegrity_joints[part_name] = joint

func _build_eye_aperture() -> void:
	# Dedicated eye aperture node (hidden by default to preserve the clean geometric drawing)
	eye_anchor_node = Node3D.new()
	eye_anchor_node.name = "EyeAnchor"
	eye_anchor_node.position = Vector3(0.0, 0.02, 0.088)
	eye_anchor_node.visible = false
	node_head.add_child(eye_anchor_node)

	# Outer glowing iris ring
	var iris_mesh = TorusMesh.new()
	iris_mesh.inner_radius = 0.016
	iris_mesh.outer_radius = 0.028
	iris_mesh.rings = 24
	iris_mesh.ring_segments = 12

	eye_iris_node = MeshInstance3D.new()
	eye_iris_node.name = "EyeIris"
	eye_iris_node.mesh = iris_mesh
	eye_iris_node.material_override = iris_material
	eye_iris_node.rotation_degrees = Vector3(90, 0, 0)
	eye_iris_node.visible = false
	eye_anchor_node.add_child(eye_iris_node)

	# Central pupil sphere
	var pupil_mesh = SphereMesh.new()
	pupil_mesh.radius = 0.014
	pupil_mesh.height = 0.028
	pupil_mesh.radial_segments = 16
	pupil_mesh.rings = 8

	eye_pupil_node = MeshInstance3D.new()
	eye_pupil_node.name = "EyePupil"
	eye_pupil_node.mesh = pupil_mesh
	eye_pupil_node.material_override = eye_material
	eye_pupil_node.visible = false
	eye_anchor_node.add_child(eye_pupil_node)


# --------------------------------------------------------------------------
# HEXY DRAGON: MORPHOLOGY, SKELETAL RIG & DUAL-TENSEGRITY DYNAMICS
# --------------------------------------------------------------------------

var node_wing_left: Node3D = null
var node_wing_right: Node3D = null
var node_leg_left: Node3D = null
var node_leg_right: Node3D = null

func _dragon_rest_bone_global_pos(bone_name: String) -> Vector3:
	match bone_name:
		"Head": return Vector3(0.0, 0.0275, 0.2333)
		"Neck": return Vector3(0.0, 0.0275, 0.1556)
		"Chest": return Vector3(0.0, 0.0275, 0.0778)
		"Spine": return Vector3(0.0, 0.0275, 0.0)
		"Pelvis": return Vector3(0.0, 0.0275, -0.0778)
		"Tail": return Vector3(0.0, 0.0275, -0.1556)
		"WingLeft": return Vector3(0.0778, 0.0275, 0.0778)
		"WingRight": return Vector3(-0.0778, 0.0275, 0.0778)
		"LegLeft": return Vector3(0.0389, -0.0275, -0.1167)
		"LegRight": return Vector3(-0.0389, -0.0275, -0.1167)
	return Vector3.ZERO

func _build_dragon_hierarchy() -> void:
	dragon_cell_nodes.clear()
	_dragon_cell_rest_offsets.clear()
	_dragon_cell_roles.clear()
	_dragon_cell_cluster.clear()
	dragon_bones.clear()
	_dragon_rest_bone_positions.clear()

	var cell_by_name: Dictionary = {}
	for cell in DragonData.CELLS:
		var c_name: String = cell["name"]
		cell_by_name[c_name] = cell
		_dragon_cell_cluster[c_name] = int(cell["cluster_idx"])
		var tree_info: Dictionary = DragonData.CELL_TREE.get(c_name, {"parent": "", "role": "pelvis"})
		_dragon_cell_roles[c_name] = String(tree_info.get("role", "pelvis"))
		var cn := Node3D.new()
		cn.name = "CellNode_" + c_name
		dragon_cell_nodes[c_name] = cn

	for cell in DragonData.CELLS:
		var c_name: String = cell["name"]
		var cn: Node3D = dragon_cell_nodes[c_name]
		var tree_info: Dictionary = DragonData.CELL_TREE.get(c_name, {"parent": "", "role": "pelvis"})
		var p_name: String = String(tree_info.get("parent", ""))
		if p_name != "" and dragon_cell_nodes.has(p_name):
			var p_node: Node3D = dragon_cell_nodes[p_name]
			var p_cell: Dictionary = cell_by_name[p_name]
			var rel_offset: Vector3 = (cell["centroid"] as Vector3) - (p_cell["centroid"] as Vector3)
			cn.position = rel_offset
			_dragon_cell_rest_offsets[c_name] = rel_offset
			p_node.add_child(cn)
		else:
			var root_offset: Vector3 = cell["centroid"]
			cn.position = root_offset
			_dragon_cell_rest_offsets[c_name] = root_offset
			add_child(cn)

	_sync_dragon_active_cluster_nodes()

func _sync_dragon_active_cluster_nodes() -> void:
	var act_cluster: int = _active_dragon_cluster()
	node_pelvis = null
	node_spine = null
	node_chest = null
	node_neck = null
	node_head = null
	node_tail = null
	node_wing_left = null
	node_wing_right = null
	node_leg_left = null
	node_leg_right = null
	dragon_bones.clear()
	_dragon_rest_bone_positions.clear()

	for c_name in dragon_cell_nodes.keys():
		if _dragon_cell_cluster.get(c_name, -1) != act_cluster:
			continue
		var cn: Node3D = dragon_cell_nodes[c_name]
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				node_pelvis = cn
				dragon_bones["Pelvis"] = cn
			"spine":
				node_spine = cn
				dragon_bones["Spine"] = cn
			"chest":
				node_chest = cn
				dragon_bones["Chest"] = cn
			"neck":
				node_neck = cn
				dragon_bones["Neck"] = cn
			"head":
				node_head = cn
				dragon_bones["Head"] = cn
			"tail_1":
				node_tail = cn
				dragon_bones["Tail"] = cn
			"wing_l_1":
				node_wing_left = cn
				dragon_bones["WingLeft"] = cn
			"wing_r_1":
				node_wing_right = cn
				dragon_bones["WingRight"] = cn
			"leg_l_1":
				node_leg_left = cn
				dragon_bones["LegLeft"] = cn
			"leg_r_1":
				node_leg_right = cn
				dragon_bones["LegRight"] = cn

	if not node_pelvis and node_head:
		node_pelvis = node_head
		dragon_bones["Pelvis"] = node_head
	if not node_chest:
		node_chest = node_spine if node_spine else node_pelvis
		if node_chest:
			dragon_bones["Chest"] = node_chest

	for b_name in dragon_bones.keys():
		_dragon_rest_bone_positions[b_name] = dragon_bones[b_name].position

	if eye_anchor_node and is_instance_valid(eye_anchor_node) and node_head and is_instance_valid(node_head):
		if eye_anchor_node.get_parent() != node_head:
			if eye_anchor_node.get_parent():
				eye_anchor_node.get_parent().remove_child(eye_anchor_node)
			node_head.add_child(eye_anchor_node)

func _build_dragon_crystal_shells() -> void:
	for cell in DragonData.CELLS:
		var c_name: String = cell["name"]
		var cell_node: Node3D = dragon_cell_nodes.get(c_name)
		if not cell_node:
			continue

		var mesh: ArrayMesh = DragonData.create_cell_mesh(cell)
		var mi := MeshInstance3D.new()
		mi.name = "ShellMesh_" + c_name
		mi.mesh = mesh
		mi.material_override = crystal_material

		var wire_mesh = _create_wireframe_mesh_from_array_mesh(mesh)
		if wire_mesh:
			var wire_inst := MeshInstance3D.new()
			wire_inst.name = "WireEdges"
			wire_inst.mesh = wire_mesh
			wire_inst.material_override = wire_material
			# (build 164 glitch) the edges sit just outside the faces: no z-fighting on mobile GPUs
			wire_inst.scale = Vector3.ONE * 1.006
			mi.add_child(wire_inst)

		mi.position = Vector3.ZERO
		cell_node.add_child(mi)
		shell_mesh_instances[c_name] = mi

func _build_dragon_internal_tensegrity_cores() -> void:
	var RdTensegrityJointClass = load("res://ui/rd_build/rd_build_joint_3d.gd")
	if not RdTensegrityJointClass:
		return
	for cell in DragonData.CELLS:
		var c_name: String = cell["name"]
		var cell_node: Node3D = dragon_cell_nodes.get(c_name)
		if not cell_node:
			continue
		var joint: RdBuildJoint3D = RdTensegrityJointClass.new()
		joint.name = "TensegrityCore_" + c_name
		joint.connection_type = RdBuildJoint3D.ConnectionType.FACE
		joint.joint_scale = 0.08 if cell["is_large"] else 0.04
		joint.cord_tension = tensegrity_tension
		joint.visible = internal_tensegrity_visible
		cell_node.add_child(joint)
		tensegrity_joints[c_name] = joint

func _build_dragon_intercell_ligaments() -> void:
	_ligament_joints.clear()

	var cell_by_name: Dictionary = {}
	var mesh_faces_cache: Dictionary = {}
	for cell in DragonData.CELLS:
		var c_name: String = cell["name"]
		cell_by_name[c_name] = cell
		var mi: MeshInstance3D = shell_mesh_instances.get(c_name)
		if mi and mi.mesh:
			mesh_faces_cache[c_name] = _extract_mesh_faces(mi.mesh)

	for lig in DragonData.LIGAMENTS:
		var p_a: String = lig["part_a"]
		var p_b: String = lig["part_b"]
		var node_a: Node3D = dragon_cell_nodes.get(p_a)
		var node_b: Node3D = dragon_cell_nodes.get(p_b)
		if not node_a or not node_b:
			continue
		if not cell_by_name.has(p_a) or not cell_by_name.has(p_b):
			continue
		if not mesh_faces_cache.has(p_a) or not mesh_faces_cache.has(p_b):
			continue

		var cent_a: Vector3 = cell_by_name[p_a]["centroid"]
		var cent_b: Vector3 = cell_by_name[p_b]["centroid"]
		var offset: Vector3 = cent_b - cent_a
		var dir_to_b: Vector3 = offset.normalized()
		if dir_to_b.is_zero_approx():
			dir_to_b = Vector3.UP
		var dir_to_a: Vector3 = -dir_to_b

		var best_face_a: Dictionary = {}
		var best_dot_a: float = -999.0
		for f in mesh_faces_cache[p_a]:
			var d: float = (f["center"] as Vector3).normalized().dot(dir_to_b)
			if d > best_dot_a:
				best_dot_a = d
				best_face_a = f

		var best_face_b: Dictionary = {}
		var best_dot_b: float = -999.0
		for f in mesh_faces_cache[p_b]:
			var d: float = (f["center"] as Vector3).normalized().dot(dir_to_a)
			if d > best_dot_b:
				best_dot_b = d
				best_face_b = f

		var pts_a_raw: Array = best_face_a.get("pts", [])
		var pts_b_raw: Array = best_face_b.get("pts", [])
		if pts_a_raw.size() < 4 or pts_b_raw.size() < 4:
			continue

		var pts_a: Array[Vector3] = [pts_a_raw[0], pts_a_raw[1], pts_a_raw[2], pts_a_raw[3]]
		var pts_b: Array[Vector3] = []
		var rest_cap: Array[float] = []
		var used_b: Array[int] = []

		for pa in pts_a:
			var best_d: float = 999.0
			var best_idx: int = 0
			for j in range(4):
				if used_b.has(j):
					continue
				var pb: Vector3 = pts_b_raw[j]
				var d: float = pa.distance_to(pb + offset)
				if d < best_d:
					best_d = d
					best_idx = j
			used_b.append(best_idx)
			var chosen_pb: Vector3 = pts_b_raw[best_idx]
			pts_b.append(chosen_pb)
			rest_cap.append(maxf(pa.distance_to(chosen_pb + offset), 0.012))

		var rest_cruc: Array[float] = [
			maxf(pts_a[0].distance_to(pts_b[2] + offset), 0.015),
			maxf(pts_a[1].distance_to(pts_b[3] + offset), 0.015)
		]

		_ligament_joints.append({
			"cluster_idx": lig["cluster_idx"],
			"part_a": p_a,
			"part_b": p_b,
			"node_a": node_a,
			"node_b": node_b,
			"pts_a": pts_a,
			"pts_b": pts_b,
			"rest_capsule": rest_cap,
			"rest_cruciate": rest_cruc,
			"rest_dist": lig["dist"],
			"strain": 0.0
		})

	if not ligament_mesh_inst:
		ligament_immediate_mesh = ImmediateMesh.new()
		ligament_mesh_inst = MeshInstance3D.new()
		ligament_mesh_inst.name = "IntercellLigaments"
		ligament_mesh_inst.mesh = ligament_immediate_mesh
		ligament_mesh_inst.material_override = ligament_material
		add_child(ligament_mesh_inst)
	ligament_mesh_inst.visible = intercell_ligaments_visible

func _build_dragon_eye_aperture() -> void:
	eye_anchor_node = Node3D.new()
	eye_anchor_node.name = "EyeAnchor"
	eye_anchor_node.position = Vector3(0.0, 0.02, 0.055)
	eye_anchor_node.visible = false
	if node_head:
		node_head.add_child(eye_anchor_node)

	var iris_mesh := TorusMesh.new()
	iris_mesh.inner_radius = 0.012
	iris_mesh.outer_radius = 0.022
	iris_mesh.rings = 24
	iris_mesh.ring_segments = 12

	eye_iris_node = MeshInstance3D.new()
	eye_iris_node.name = "EyeIris"
	eye_iris_node.mesh = iris_mesh
	eye_iris_node.material_override = iris_material
	eye_iris_node.rotation_degrees = Vector3(90, 0, 0)
	eye_iris_node.visible = false
	eye_anchor_node.add_child(eye_iris_node)

	var pupil_mesh := SphereMesh.new()
	pupil_mesh.radius = 0.010
	pupil_mesh.height = 0.020
	pupil_mesh.radial_segments = 16
	pupil_mesh.rings = 8

	eye_pupil_node = MeshInstance3D.new()
	eye_pupil_node.name = "EyePupil"
	eye_pupil_node.mesh = pupil_mesh
	eye_pupil_node.material_override = eye_material
	eye_pupil_node.visible = false
	eye_anchor_node.add_child(eye_pupil_node)

func _build_dragon_ground_shadow() -> void:
	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.queue_free()
		ground_shadow_mesh_inst = null

	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 0.30
	disc_mesh.bottom_radius = 0.30
	disc_mesh.height = 0.002
	disc_mesh.radial_segments = 48
	disc_mesh.rings = 1

	var shadow_mat := StandardMaterial3D.new()
	shadow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shadow_mat.albedo_color = Color(0.04, 0.07, 0.12, 0.55)

	ground_shadow_mesh_inst = MeshInstance3D.new()
	ground_shadow_mesh_inst.name = "DragonGroundShadow"
	ground_shadow_mesh_inst.mesh = disc_mesh
	ground_shadow_mesh_inst.material_override = shadow_mat
	ground_shadow_mesh_inst.position = Vector3(0.0, -0.366, 0.0)
	ground_shadow_mesh_inst.visible = crystal_shell_visible
	add_child(ground_shadow_mesh_inst)

var _dragon_look_yaw: float = 0.0
var _dragon_look_pitch: float = 0.0

func _reset_dragon_limbs_neutral() -> void:
	_dragon_look_yaw = 0.0
	_dragon_look_pitch = 0.0
	_inertial_lag_trans = Vector3.ZERO
	_inertial_lag_tvel = Vector3.ZERO
	_inertial_lag_rot = Vector3.ZERO
	_inertial_lag_rvel = Vector3.ZERO
	_vor_yaw = 0.0
	_vor_pitch = 0.0
	_vor_roll = 0.0
	_tail_lag_1 = 0.0
	_tail_lag_2 = 0.0
	_tail_lag_3 = 0.0
	_tail_vel_1 = 0.0
	_tail_vel_2 = 0.0
	_tail_vel_3 = 0.0
	_flight_weight = 0.0
	for c_name in dragon_cell_nodes.keys():
		var role: String = _dragon_cell_roles.get(c_name, "")
		var r_rot: Vector3 = DRAGON_REST_POSE.get(role, Vector3.ZERO)
		_apply_dragon_face_joint(c_name, r_rot.x, r_rot.y, r_rot.z, 0.0, 1.0, Vector3.ZERO)
		var j = tensegrity_joints.get(c_name)
		if j is RdBuildJoint3D:
			j.reset_to_neutral()
			j.cord_tension = tensegrity_tension

func _update_harmonic_wobble(delta: float) -> void:
	var k := CHAR_SPRING_K
	var c := CHAR_DAMPING_C
	var f_rot := -k * _wobble_rot - c * _wobble_vel
	_wobble_vel += f_rot * delta
	_wobble_rot += _wobble_vel * delta

	var f_trans := -k * _wobble_trans - c * _wobble_tvel
	_wobble_tvel += f_trans * delta
	_wobble_trans += _wobble_tvel * delta

	if character_model != CharacterModel.DRAGON:
		rotation = _wobble_rot
		position = _wobble_trans

func _apply_dragon_face_joint(
	c_name: String,
	pitch_rad: float = 0.0,
	yaw_rad: float = 0.0,
	roll_rad: float = 0.0,
	ext: float = 0.0,
	tension_mult: float = 1.0,
	root_offset: Vector3 = Vector3.ZERO
) -> void:
	var cn: Node3D = dragon_cell_nodes.get(c_name)
	if not cn:
		return

	var tree_info: Dictionary = DragonData.CELL_TREE.get(c_name, {})
	var parent_name: String = String(tree_info.get("parent", ""))

	# Biomorphic angular limits preventing mesh self-inversion
	var max_pitch := deg_to_rad(72.0) if c_name.begins_with("tail_") else deg_to_rad(48.0)
	pitch_rad = clampf(pitch_rad, -max_pitch, max_pitch)
	yaw_rad = clampf(yaw_rad, deg_to_rad(-55.0), deg_to_rad(55.0))
	roll_rad = clampf(roll_rad, deg_to_rad(-50.0), deg_to_rad(50.0))
	ext = clampf(ext, -0.3, 0.45)

	var rot_basis := Basis.from_euler(Vector3(pitch_rad, yaw_rad, roll_rad))
	cn.basis = rot_basis

	if parent_name == "":
		var rest_root: Vector3 = _dragon_cell_rest_offsets.get(c_name, Vector3.ZERO)
		cn.position = rest_root + root_offset
	else:
		var face_in_p: Vector3 = tree_info.get("face_in_p", Vector3.ZERO)
		var face_in_c: Vector3 = tree_info.get("face_in_c", Vector3.ZERO)
		var face_norm: Vector3 = face_in_p.normalized() if face_in_p.length() > 0.001 else Vector3.UP
		var elastic_separation: float = ext * 0.0035
		cn.position = face_in_p + face_norm * elastic_separation - rot_basis * face_in_c

	# Internal active tensegrity core (RdBuildJoint3D inside each cell)
	var joint = tensegrity_joints.get(c_name)
	if joint is RdBuildJoint3D:
		joint.strut_x_len = clampf(1.0 + ext * 0.8, 0.55, 1.85)
		joint.strut_y_pitch = pitch_rad
		joint.strut_z_yaw = yaw_rad
		joint.torsion_roll = roll_rad
		joint.cord_tension = clampf(tensegrity_tension * tension_mult, 0.2, 2.5)

func _update_dragon_idle_gait(delta: float) -> void:
	var act_cluster: int = _active_dragon_cluster()
	var breath_phase := _anim_time * breathing_rate * 2.0 * PI
	var b_sin := sin(breath_phase)
	var b_cos := cos(breath_phase)

	var tilt_p: float = 0.0
	var tilt_r: float = 0.0
	var lin_p: float = 0.0
	var lin_r: float = 0.0
	var lin_y: float = 0.0
	var gyro_p: float = 0.0
	var gyro_y: float = 0.0
	var gyro_r: float = 0.0
	var flap: float = 0.0

	if sensors_active():
		var g_norm := _smooth_gravity / GRAVITY_MSS
		tilt_p = clampf(-g_norm.z, -1.0, 1.0)
		tilt_r = clampf(g_norm.x, -1.0, 1.0)
		lin_p = clampf(-_dyn_accel.z / GRAVITY_MSS, -1.0, 1.0)
		lin_r = clampf(_dyn_accel.x / GRAVITY_MSS, -1.0, 1.0)
		lin_y = clampf((_smooth_accel.y - _smooth_gravity.y) / GRAVITY_MSS, -0.8, 0.8)
		gyro_p = clampf(_smooth_gyro.x, -4.0, 4.0)
		gyro_y = clampf(_smooth_gyro.y, -4.0, 4.0)
		gyro_r = clampf(_smooth_gyro.z, -4.0, 4.0)
		flap = clampf(_dyn_accel.length() * 0.25 + absf(gyro_r) * 0.2, 0.0, 0.8)

	for c_name in dragon_cell_nodes.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				var root_sway := Vector3(tilt_r * 0.008 + lin_r * 0.004 + _inertial_lag_trans.x * 0.4, -b_sin * 0.003 - lin_y * 0.015 + _inertial_lag_trans.y * 0.4, tilt_p * 0.006 + lin_p * 0.004 + _inertial_lag_trans.z * 0.4)
				_apply_dragon_face_joint(c_name, 0.38 - b_sin * 0.02 + tilt_p * 0.12 + lin_p * 0.08 + _inertial_lag_rot.x * 0.2, tilt_r * 0.06 + gyro_y * 0.06 + _inertial_lag_rot.y * 0.2, tilt_r * 0.12 + lin_r * 0.08 + _inertial_lag_rot.z * 0.2, -b_sin * 0.08 - lin_y * 0.20, 1.0 - b_sin * 0.1 + absf(lin_y) * 0.3, root_sway)
			"spine":
				_apply_dragon_face_joint(c_name, -0.04 + b_sin * 0.04 + tilt_p * 0.15 + lin_p * 0.10 - gyro_p * 0.08 + _inertial_lag_rot.x * 0.3, b_cos * 0.03 + gyro_y * 0.10 + _inertial_lag_rot.y * 0.3, b_sin * 0.02 + tilt_r * 0.12 + gyro_r * 0.06 + _inertial_lag_rot.z * 0.3, b_sin * 0.15 - lin_y * 0.15, 1.0 + b_sin * 0.12 + _motion_energy * 0.2)
			"chest":
				_apply_dragon_face_joint(c_name, -0.04 + b_sin * 0.05 + tilt_p * 0.15 + lin_p * 0.12 - gyro_p * 0.10 + _inertial_lag_rot.x * 0.3, gyro_y * 0.12 + _inertial_lag_rot.y * 0.3, -b_cos * 0.02 - tilt_r * 0.10 + _inertial_lag_rot.z * 0.3, b_sin * 0.20 - lin_y * 0.12, 1.0 + b_sin * 0.15 + _motion_energy * 0.25)
			"neck":
				var n_pitch := -0.06 - b_sin * 0.04 - tilt_p * 0.20 - gyro_p * 0.15 + _dragon_look_pitch * 0.3 + _inertial_lag_rot.x * 0.3
				var n_yaw := sin(breath_phase * 0.5) * 0.05 + gyro_y * 0.18 - tilt_r * 0.10 + _dragon_look_yaw * 0.3 + _inertial_lag_rot.y * 0.3
				_apply_dragon_face_joint(c_name, n_pitch, n_yaw, -tilt_r * 0.10 + _inertial_lag_rot.z * 0.2, b_cos * 0.10 - lin_y * 0.08, 1.0 + b_cos * 0.10)
			"head":
				var h_pitch := -0.08 + b_sin * 0.03 - tilt_p * 0.20 - gyro_p * 0.18 + _dragon_look_pitch * 0.7 + _inertial_lag_rot.x * 0.4
				var h_yaw := sin(breath_phase * 0.3) * 0.08 + gyro_y * 0.22 - tilt_r * 0.12 + _dragon_look_yaw * 0.7 + _inertial_lag_rot.y * 0.4
				_apply_dragon_face_joint(c_name, h_pitch, h_yaw, -tilt_r * 0.12 + _inertial_lag_rot.z * 0.2, b_sin * 0.08, 1.0 + b_sin * 0.08)
			"wing_l_1":
				var reach_p := -deg_to_rad(20.0) * reach_weight_left
				var reach_y := -deg_to_rad(28.0) * reach_weight_left
				var reach_r := deg_to_rad(24.0) * reach_weight_left
				var reach_e := 0.30 * reach_weight_left
				var bank_l := (tilt_r * 0.35 + gyro_r * 0.25) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := deg_to_rad(18.0) * _flight_weight
				var flap_l := flap * sin(_anim_time * (9.0 + absf(lin_y) * 10.0)) + (sin(_anim_time * 6.0) * 0.22 * _flight_weight)
				_apply_dragon_face_joint(c_name, -b_sin * 0.12 + reach_p - tilt_p * 0.15, -b_sin * 0.14 + reach_y + bank_l, b_sin * 0.16 + reach_r + bank_l * 1.2 + flight_span_r, b_sin * 0.25 + reach_e + flap_l * 0.2 + _flight_weight * 0.15, 1.0 + absf(b_sin) * 0.20 + flap * 0.5 + _flight_weight * 0.3)
			"wing_l_2":
				var reach_p := -deg_to_rad(15.0) * reach_weight_left
				var reach_y := -deg_to_rad(20.0) * reach_weight_left
				var reach_r := deg_to_rad(30.0) * reach_weight_left
				var reach_e := 0.35 * reach_weight_left
				var bank_l := (tilt_r * 0.40 + gyro_r * 0.30) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := deg_to_rad(22.0) * _flight_weight
				var flap_l := flap * sin(_anim_time * (9.0 + absf(lin_y) * 10.0)) + (sin(_anim_time * 6.0) * 0.25 * _flight_weight)
				_apply_dragon_face_joint(c_name, -b_sin * 0.16 + reach_p - tilt_p * 0.20, -b_sin * 0.18 + reach_y + bank_l, b_sin * 0.20 + reach_r + bank_l * 1.3 + flight_span_r, b_sin * 0.30 + reach_e + flap_l * 0.3 + _flight_weight * 0.18, 1.0 + absf(b_sin) * 0.25 + flap * 0.6 + _flight_weight * 0.35)
			"wing_r_1":
				var reach_p := -deg_to_rad(20.0) * reach_weight_right
				var reach_y := deg_to_rad(28.0) * reach_weight_right
				var reach_r := -deg_to_rad(24.0) * reach_weight_right
				var reach_e := 0.30 * reach_weight_right
				var bank_r := (-tilt_r * 0.35 - gyro_r * 0.25) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := -deg_to_rad(18.0) * _flight_weight
				var flap_r := flap * sin(_anim_time * (9.0 + absf(lin_y) * 10.0)) + (sin(_anim_time * 6.0) * 0.22 * _flight_weight)
				_apply_dragon_face_joint(c_name, -b_sin * 0.12 + reach_p - tilt_p * 0.15, b_sin * 0.14 + reach_y + bank_r, -b_sin * 0.16 + reach_r + bank_r * 1.2 + flight_span_r, b_sin * 0.25 + reach_e + flap_r * 0.2 + _flight_weight * 0.15, 1.0 + absf(b_sin) * 0.20 + flap * 0.5 + _flight_weight * 0.3)
			"wing_r_2":
				var reach_p := -deg_to_rad(15.0) * reach_weight_right
				var reach_y := deg_to_rad(20.0) * reach_weight_right
				var reach_r := -deg_to_rad(30.0) * reach_weight_right
				var reach_e := 0.35 * reach_weight_right
				var bank_r := (-tilt_r * 0.40 - gyro_r * 0.30) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := -deg_to_rad(22.0) * _flight_weight
				var flap_r := flap * sin(_anim_time * (9.0 + absf(lin_y) * 10.0)) + (sin(_anim_time * 6.0) * 0.25 * _flight_weight)
				_apply_dragon_face_joint(c_name, -b_sin * 0.16 + reach_p - tilt_p * 0.20, b_sin * 0.18 + reach_y + bank_r, -b_sin * 0.20 + reach_r + bank_r * 1.3 + flight_span_r, b_sin * 0.30 + reach_e + flap_r * 0.3 + _flight_weight * 0.18, 1.0 + absf(b_sin) * 0.25 + flap * 0.6 + _flight_weight * 0.35)
			"leg_l_1":
				_apply_dragon_face_joint(c_name, -0.18 - b_sin * 0.03 + tilt_p * 0.10, 0.0, -tilt_r * 0.10, -absf(b_sin) * 0.04 - lin_y * 0.15 - tilt_r * 0.18, 1.0 + absf(b_sin) * 0.08)
			"leg_l_2":
				_apply_dragon_face_joint(c_name, -0.12 + b_sin * 0.03 - tilt_p * 0.08, 0.0, tilt_r * 0.08, -absf(b_sin) * 0.04 - lin_y * 0.15 - tilt_r * 0.18, 1.0 + absf(b_sin) * 0.08)
			"leg_r_1":
				_apply_dragon_face_joint(c_name, -0.18 - b_sin * 0.03 + tilt_p * 0.10, 0.0, tilt_r * 0.10, -absf(b_sin) * 0.04 - lin_y * 0.15 + tilt_r * 0.18, 1.0 + absf(b_sin) * 0.08)
			"leg_r_2":
				_apply_dragon_face_joint(c_name, -0.12 + b_sin * 0.03 - tilt_p * 0.08, 0.0, -tilt_r * 0.08, -absf(b_sin) * 0.04 - lin_y * 0.15 + tilt_r * 0.18, 1.0 + absf(b_sin) * 0.08)
			"tail_1":
				var t1 := sin(breath_phase * 0.75 - 0.4)
				_apply_dragon_face_joint(c_name, -0.24 + cos(breath_phase * 0.75 - 0.4) * 0.04 + tilt_p * 0.15, t1 * 0.14 + _tail_lag_1, 0.0, 0.04, 1.0 + absf(t1) * 0.12)
			"tail_2":
				var t2 := sin(breath_phase * 0.75 - 1.1)
				_apply_dragon_face_joint(c_name, -0.16 + cos(breath_phase * 0.75 - 1.1) * 0.06 + tilt_p * 0.20, t2 * 0.22 + _tail_lag_2, 0.0, 0.06, 1.0 + absf(t2) * 0.15)
			"tail_3":
				var t3 := sin(breath_phase * 0.75 - 1.8)
				_apply_dragon_face_joint(c_name, -0.08 + cos(breath_phase * 0.75 - 1.8) * 0.08 + tilt_p * 0.25, t3 * 0.30 + _tail_lag_3, 0.0, 0.08, 1.0 + absf(t3) * 0.18)

	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		var shadow_scale := 1.0 + b_sin * 0.03 - lin_y * 0.10
		ground_shadow_mesh_inst.scale = Vector3(shadow_scale, 1.0, shadow_scale)

func _update_dragon_walk_gait(delta: float) -> void:
	if sensors_active():
		var motion_step: float = clampf(_motion_energy * 2.4 + absf(_smooth_accel.z / GRAVITY_MSS) * 1.5, 0.0, 5.0)
		_gait_phase = fmod(_gait_phase + delta * motion_step, 2.0 * PI)
	else:
		_gait_phase = fmod(_gait_phase + delta * walk_speed * 2.2, 2.0 * PI)
	var phi := _gait_phase
	var p_sin := sin(phi)
	var p_cos := cos(phi)
	var act_cluster: int = _active_dragon_cluster()

	var tilt_p: float = 0.0
	var tilt_r: float = 0.0
	var lin_p: float = 0.0
	var lin_r: float = 0.0
	var lin_y: float = 0.0
	var gyro_p: float = 0.0
	var gyro_y: float = 0.0
	var gyro_r: float = 0.0
	var flap: float = 0.0

	if sensors_active():
		var g_norm := _smooth_gravity / GRAVITY_MSS
		tilt_p = clampf(-g_norm.z, -1.0, 1.0)
		tilt_r = clampf(g_norm.x, -1.0, 1.0)
		lin_p = clampf(-_dyn_accel.z / GRAVITY_MSS, -1.0, 1.0)
		lin_r = clampf(_dyn_accel.x / GRAVITY_MSS, -1.0, 1.0)
		lin_y = clampf((_smooth_accel.y - _smooth_gravity.y) / GRAVITY_MSS, -0.8, 0.8)
		gyro_p = clampf(_smooth_gyro.x, -4.0, 4.0)
		gyro_y = clampf(_smooth_gyro.y, -4.0, 4.0)
		gyro_r = clampf(_smooth_gyro.z, -4.0, 4.0)
		flap = clampf(_dyn_accel.length() * 0.25 + absf(gyro_r) * 0.2, 0.0, 0.8)

	for c_name in dragon_cell_nodes.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				var root_sway := Vector3(p_sin * 0.008 + tilt_r * 0.006 + _inertial_lag_trans.x * 0.4, absf(p_sin) * 0.004 - 0.002 - lin_y * 0.012 + _inertial_lag_trans.y * 0.4, -p_cos * 0.004 + tilt_p * 0.006 + _inertial_lag_trans.z * 0.4)
				_apply_dragon_face_joint(c_name, 0.38 + absf(p_sin) * 0.04 + tilt_p * 0.15 + _inertial_lag_rot.x * 0.2, p_sin * 0.12 + gyro_y * 0.08 + _inertial_lag_rot.y * 0.2, p_sin * 0.08 + tilt_r * 0.12 + _inertial_lag_rot.z * 0.2, absf(p_sin) * 0.10 - lin_y * 0.15, 1.15 + absf(p_sin) * 0.20 + _motion_energy * 0.25, root_sway)
			"spine":
				_apply_dragon_face_joint(c_name, -0.04 + p_cos * 0.05 + tilt_p * 0.15 - gyro_p * 0.08 + _inertial_lag_rot.x * 0.3, -p_sin * 0.18 + gyro_y * 0.12 + _inertial_lag_rot.y * 0.3, -p_sin * 0.08 + tilt_r * 0.15 + _inertial_lag_rot.z * 0.3, p_cos * 0.14 - lin_y * 0.12, 1.18 + absf(p_cos) * 0.20 + _motion_energy * 0.25)
			"chest":
				var ch_s := sin(phi - 0.6)
				_apply_dragon_face_joint(c_name, -0.04 - cos(phi - 0.6) * 0.04 + tilt_p * 0.15 - gyro_p * 0.10 + _inertial_lag_rot.x * 0.3, ch_s * 0.14 + gyro_y * 0.14 + _inertial_lag_rot.y * 0.3, ch_s * 0.08 - tilt_r * 0.12 + _inertial_lag_rot.z * 0.3, -cos(phi - 0.6) * 0.12 - lin_y * 0.10, 1.20 + absf(ch_s) * 0.20 + _motion_energy * 0.30)
			"neck":
				var nk_s := sin(phi - 1.0)
				var n_pitch := -0.06 + sin(phi * 2.0) * 0.05 - tilt_p * 0.18 - gyro_p * 0.15 + _dragon_look_pitch * 0.3 + _inertial_lag_rot.x * 0.3
				var n_yaw := -nk_s * 0.12 + gyro_y * 0.20 - tilt_r * 0.12 + _dragon_look_yaw * 0.3 + _inertial_lag_rot.y * 0.3
				_apply_dragon_face_joint(c_name, n_pitch, n_yaw, -tilt_r * 0.10 + _inertial_lag_rot.z * 0.2, nk_s * 0.10, 1.15 + absf(nk_s) * 0.18)
			"head":
				var h_pitch := -0.08 + cos(phi * 2.0) * 0.04 - tilt_p * 0.18 - gyro_p * 0.18 + _dragon_look_pitch * 0.7 + _inertial_lag_rot.x * 0.4
				var h_yaw := -sin(phi - 1.4) * 0.06 + gyro_y * 0.24 - tilt_r * 0.15 + _dragon_look_yaw * 0.7 + _inertial_lag_rot.y * 0.4
				_apply_dragon_face_joint(c_name, h_pitch, h_yaw, -tilt_r * 0.12 + _inertial_lag_rot.z * 0.2, p_cos * 0.10, 1.12 + absf(p_sin) * 0.15)
			"wing_l_1":
				var wl1 := sin(phi)
				var reach_p := -deg_to_rad(20.0) * reach_weight_left
				var reach_y := -deg_to_rad(28.0) * reach_weight_left
				var reach_r := deg_to_rad(24.0) * reach_weight_left
				var bank_l := (tilt_r * 0.30 + gyro_r * 0.20) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := deg_to_rad(18.0) * _flight_weight
				_apply_dragon_face_joint(c_name, -wl1 * 0.16 + reach_p - tilt_p * 0.15, -p_cos * 0.14 + reach_y + bank_l, wl1 * 0.15 + reach_r + bank_l + flight_span_r, absf(wl1) * 0.22 + _flight_weight * 0.12, 1.20 + absf(wl1) * 0.30 + flap * 0.4 + _flight_weight * 0.25)
			"wing_l_2":
				var wl2 := sin(phi - 0.6)
				var reach_p := -deg_to_rad(15.0) * reach_weight_left
				var reach_y := -deg_to_rad(20.0) * reach_weight_left
				var reach_r := deg_to_rad(30.0) * reach_weight_left
				var bank_l := (tilt_r * 0.35 + gyro_r * 0.25) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := deg_to_rad(22.0) * _flight_weight
				_apply_dragon_face_joint(c_name, -wl2 * 0.20 + reach_p - tilt_p * 0.18, -wl2 * 0.16 + reach_y + bank_l, wl2 * 0.18 + reach_r + bank_l + flight_span_r, absf(wl2) * 0.28 + _flight_weight * 0.15, 1.25 + absf(wl2) * 0.35 + flap * 0.5 + _flight_weight * 0.30)
			"wing_r_1":
				var wr1 := -sin(phi)
				var reach_p := -deg_to_rad(20.0) * reach_weight_right
				var reach_y := deg_to_rad(28.0) * reach_weight_right
				var reach_r := -deg_to_rad(24.0) * reach_weight_right
				var bank_r := (-tilt_r * 0.30 - gyro_r * 0.20) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := -deg_to_rad(18.0) * _flight_weight
				_apply_dragon_face_joint(c_name, -wr1 * 0.16 + reach_p - tilt_p * 0.15, p_cos * 0.14 + reach_y + bank_r, -wr1 * 0.15 + reach_r + bank_r + flight_span_r, absf(wr1) * 0.22 + _flight_weight * 0.12, 1.20 + absf(wr1) * 0.30 + flap * 0.4 + _flight_weight * 0.25)
			"wing_r_2":
				var wr2 := -sin(phi - 0.6)
				var reach_p := -deg_to_rad(15.0) * reach_weight_right
				var reach_y := deg_to_rad(20.0) * reach_weight_right
				var reach_r := -deg_to_rad(30.0) * reach_weight_right
				var bank_r := (-tilt_r * 0.35 - gyro_r * 0.25) * (1.0 + _flight_weight * 0.8)
				var flight_span_r := -deg_to_rad(22.0) * _flight_weight
				_apply_dragon_face_joint(c_name, -wr2 * 0.20 + reach_p - tilt_p * 0.18, wr2 * 0.16 + reach_y + bank_r, -wr2 * 0.18 + reach_r + bank_r + flight_span_r, absf(wr2) * 0.28 + _flight_weight * 0.15, 1.25 + absf(wr2) * 0.35 + flap * 0.5 + _flight_weight * 0.30)
			"leg_l_1":
				_apply_dragon_face_joint(c_name, -0.18 + p_sin * 0.24 + tilt_p * 0.10, 0.0, -absf(p_sin) * 0.06 - tilt_r * 0.12, maxf(0.0, p_sin) * 0.12 - lin_y * 0.15 - tilt_r * 0.10, 1.25 + absf(p_sin) * 0.25)
			"leg_l_2":
				_apply_dragon_face_joint(c_name, -0.12 - p_sin * 0.20 - tilt_p * 0.08, 0.0, absf(p_sin) * 0.06 + tilt_r * 0.08, maxf(0.0, -p_sin) * 0.12 - lin_y * 0.15 - tilt_r * 0.10, 1.28 + absf(p_sin) * 0.28)
			"leg_r_1":
				var r_sin := -p_sin
				_apply_dragon_face_joint(c_name, -0.18 + r_sin * 0.24 + tilt_p * 0.10, 0.0, absf(r_sin) * 0.06 + tilt_r * 0.12, maxf(0.0, r_sin) * 0.12 - lin_y * 0.15 + tilt_r * 0.10, 1.25 + absf(r_sin) * 0.25)
			"leg_r_2":
				var r_sin := -p_sin
				_apply_dragon_face_joint(c_name, -0.12 - r_sin * 0.20 - tilt_p * 0.08, 0.0, -absf(r_sin) * 0.06 - tilt_r * 0.08, maxf(0.0, -r_sin) * 0.12 - lin_y * 0.15 + tilt_r * 0.10, 1.28 + absf(r_sin) * 0.28)
			"tail_1":
				var tw1 := -sin(phi - 0.6)
				_apply_dragon_face_joint(c_name, -0.24 + cos(phi - 0.6) * 0.06 + tilt_p * 0.15, tw1 * 0.22 + _tail_lag_1, 0.0, 0.05, 1.18 + absf(tw1) * 0.20)
			"tail_2":
				var tw2 := -sin(phi - 1.3)
				_apply_dragon_face_joint(c_name, -0.16 + cos(phi - 1.3) * 0.08 + tilt_p * 0.20, tw2 * 0.32 + _tail_lag_2, 0.0, 0.06, 1.22 + absf(tw2) * 0.25)
			"tail_3":
				var tw3 := -sin(phi - 2.0)
				_apply_dragon_face_joint(c_name, -0.08 + cos(phi - 2.0) * 0.10 + tilt_p * 0.25, tw3 * 0.42 + _tail_lag_3, 0.0, 0.08, 1.25 + absf(tw3) * 0.30)

	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		var shadow_scale := 1.0 + absf(p_sin) * 0.04 - lin_y * 0.10
		ground_shadow_mesh_inst.scale = Vector3(shadow_scale, 1.0, shadow_scale)

func _update_dragon_squat_gait(delta: float) -> void:
	var act_cluster: int = _active_dragon_cluster()
	var pulse := sin(_anim_time * 2.2) * 0.05

	for c_name in dragon_cell_nodes.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				var root_sway := Vector3(0.0, -0.025 + pulse * 0.015, -0.005)
				_apply_dragon_face_joint(c_name, 0.20, 0.0, 0.0, -0.16, 1.35, root_sway)
			"spine":
				_apply_dragon_face_joint(c_name, -0.02, 0.0, 0.0, -0.14, 1.40)
			"chest":
				_apply_dragon_face_joint(c_name, -0.02, 0.0, 0.0, -0.12, 1.38)
			"neck":
				var n_pitch := -0.04 + _dragon_look_pitch * 0.3
				var n_yaw := _dragon_look_yaw * 0.3
				_apply_dragon_face_joint(c_name, n_pitch, n_yaw, 0.0, 0.08, 1.30)
			"head":
				var h_pitch := -0.06 + _dragon_look_pitch * 0.7
				var h_yaw := _dragon_look_yaw * 0.7
				_apply_dragon_face_joint(c_name, h_pitch, h_yaw, 0.0, 0.06, 1.25)
			"wing_l_1":
				_apply_dragon_face_joint(c_name, 0.18, -0.16, -0.20, -0.15, 1.35)
			"wing_l_2":
				_apply_dragon_face_joint(c_name, 0.14, -0.12, -0.24, -0.20, 1.40)
			"wing_r_1":
				_apply_dragon_face_joint(c_name, 0.18, 0.16, 0.20, -0.15, 1.35)
			"wing_r_2":
				_apply_dragon_face_joint(c_name, 0.14, 0.12, 0.24, -0.20, 1.40)
			"leg_l_1", "leg_r_1":
				_apply_dragon_face_joint(c_name, 0.04, 0.0, 0.0, -0.20, 1.45)
			"leg_l_2", "leg_r_2":
				_apply_dragon_face_joint(c_name, -0.28, 0.0, 0.0, -0.22, 1.50)
			"tail_1":
				_apply_dragon_face_joint(c_name, -0.35, 0.0, 0.0, -0.05, 1.30)
			"tail_2":
				_apply_dragon_face_joint(c_name, -0.26, sin(_anim_time * 3.5) * 0.10, 0.0, -0.05, 1.30)
			"tail_3":
				_apply_dragon_face_joint(c_name, -0.18, sin(_anim_time * 3.5 - 0.7) * 0.18, 0.0, -0.05, 1.30)

	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.scale = Vector3(1.12, 1.0, 1.12)

func _update_dragon_alert_gait(delta: float) -> void:
	var act_cluster: int = _active_dragon_cluster()
	var pulse := sin(_anim_time * 4.5) * 0.08

	for c_name in dragon_cell_nodes.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				var root_sway := Vector3(0.0, 0.012 + pulse * 0.015, 0.0)
				_apply_dragon_face_joint(c_name, 0.45 + pulse * 0.03, 0.0, 0.0, 0.15 + pulse * 0.08, 1.45, root_sway)
			"spine":
				_apply_dragon_face_joint(c_name, -0.06 + pulse * 0.03, 0.0, 0.0, 0.20 + pulse * 0.08, 1.55)
			"chest":
				_apply_dragon_face_joint(c_name, -0.04 + pulse * 0.04, 0.0, 0.0, 0.22 + pulse * 0.10, 1.65)
			"neck":
				var n_pitch := 0.02 + pulse * 0.05 + _dragon_look_pitch * 0.3
				var n_yaw := _dragon_look_yaw * 0.3
				_apply_dragon_face_joint(c_name, n_pitch, n_yaw, 0.0, 0.18 + pulse * 0.06, 1.60)
			"head":
				var h_pitch := -0.02 + _dragon_look_pitch * 0.7
				var h_yaw := sin(_anim_time * 2.5) * 0.12 + _dragon_look_yaw * 0.7
				_apply_dragon_face_joint(c_name, h_pitch, h_yaw, 0.0, 0.15 + pulse * 0.05, 1.55)
			"wing_l_1":
				_apply_dragon_face_joint(c_name, -0.22, -0.32, 0.42 + pulse * 0.08, 0.30, 1.65)
			"wing_l_2":
				_apply_dragon_face_joint(c_name, -0.15, -0.24, 0.48 + pulse * 0.10, 0.35, 1.75)
			"wing_r_1":
				_apply_dragon_face_joint(c_name, -0.22, 0.32, -0.42 - pulse * 0.08, 0.30, 1.65)
			"wing_r_2":
				_apply_dragon_face_joint(c_name, -0.15, 0.24, -0.48 - pulse * 0.10, 0.35, 1.75)
			"leg_l_1", "leg_r_1":
				_apply_dragon_face_joint(c_name, -0.20, 0.0, 0.0, 0.12, 1.50)
			"leg_l_2", "leg_r_2":
				_apply_dragon_face_joint(c_name, -0.10, 0.0, 0.0, 0.12, 1.50)
			"tail_1":
				_apply_dragon_face_joint(c_name, -0.18, sin(_anim_time * 4.5) * 0.14, 0.0, 0.12, 1.50)
			"tail_2":
				_apply_dragon_face_joint(c_name, -0.12, sin(_anim_time * 4.5 - 0.7) * 0.22, 0.0, 0.15, 1.55)
			"tail_3":
				_apply_dragon_face_joint(c_name, -0.06, sin(_anim_time * 4.5 - 1.4) * 0.32, 0.0, 0.18, 1.60)

	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.scale = Vector3(0.95, 1.0, 0.95)

func _update_dragon_sleep_gait(delta: float) -> void:
	var act_cluster: int = _active_dragon_cluster()
	var slow_b := sin(_anim_time * breathing_rate * 0.45 * 2.0 * PI)

	for c_name in dragon_cell_nodes.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var role: String = _dragon_cell_roles.get(c_name, "")
		match role:
			"pelvis":
				var root_sway := Vector3(0.0, -0.020 + slow_b * 0.003, 0.0)
				_apply_dragon_face_joint(c_name, 0.10, 0.0, 0.0, -0.12 + slow_b * 0.04, 0.65, root_sway)
			"spine":
				_apply_dragon_face_joint(c_name, 0.02, 0.14, 0.0, -0.10 + slow_b * 0.05, 0.65)
			"chest":
				_apply_dragon_face_joint(c_name, 0.0, 0.16, 0.0, -0.08 + slow_b * 0.05, 0.65)
			"neck":
				_apply_dragon_face_joint(c_name, 0.04, 0.22, 0.0, -0.06, 0.60)
			"head":
				_apply_dragon_face_joint(c_name, -0.04, 0.14, 0.0, -0.04, 0.60)
			"wing_l_1":
				_apply_dragon_face_joint(c_name, 0.22, 0.10, -0.38, -0.18, 0.60)
			"wing_l_2":
				_apply_dragon_face_joint(c_name, 0.18, 0.08, -0.32, -0.22, 0.60)
			"wing_r_1":
				_apply_dragon_face_joint(c_name, 0.22, -0.10, 0.38, -0.18, 0.60)
			"wing_r_2":
				_apply_dragon_face_joint(c_name, 0.18, -0.08, 0.32, -0.22, 0.60)
			"leg_l_1", "leg_r_1":
				_apply_dragon_face_joint(c_name, 0.0, 0.0, 0.0, -0.16, 0.60)
			"leg_l_2", "leg_r_2":
				_apply_dragon_face_joint(c_name, -0.20, 0.0, 0.0, -0.18, 0.60)
			"tail_1":
				_apply_dragon_face_joint(c_name, -0.38, 0.24, 0.0, -0.08, 0.60)
			"tail_2":
				_apply_dragon_face_joint(c_name, -0.28, 0.32, 0.0, -0.10, 0.60)
			"tail_3":
				_apply_dragon_face_joint(c_name, -0.18, 0.40, 0.0, -0.12, 0.60)

	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.scale = Vector3(1.08, 1.0, 1.08)

func _update_dragon_reach_ik(delta: float) -> void:
	var target_weight_l := 0.0
	var target_weight_r := 0.0

	if is_reaching and current_state != State.SLEEP:
		var ref_node: Node3D = node_chest if node_chest else (node_pelvis if node_pelvis else self)
		var ref_inv: Transform3D = ref_node.global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
		var target_local: Vector3 = ref_inv * reach_target if is_inside_tree() else reach_target
		if target_local.x < -0.015:
			target_weight_l = 1.0
			target_weight_r = 0.2
		elif target_local.x > 0.015:
			target_weight_r = 1.0
			target_weight_l = 0.2
		else:
			target_weight_l = 1.0
			target_weight_r = 1.0

	reach_weight_left = lerpf(reach_weight_left, target_weight_l, delta * 7.0)
	reach_weight_right = lerpf(reach_weight_right, target_weight_r, delta * 7.0)

func _update_dragon_head_look_at(delta: float) -> void:
	if not node_head or current_state == State.SLEEP:
		_dragon_look_yaw = lerpf(_dragon_look_yaw, 0.0, delta * 4.0)
		_dragon_look_pitch = lerpf(_dragon_look_pitch, 0.0, delta * 4.0)
		if eye_pupil_node:
			_kinetic_pupil_scale = lerpf(_kinetic_pupil_scale, 0.65, delta * 4.0)
			eye_pupil_node.scale = Vector3.ONE * _kinetic_pupil_scale
		return
	var head_global_pos: Vector3 = node_head.global_position if is_inside_tree() else node_head.position
	var to_target := (look_target - head_global_pos).normalized()
	var target_yaw := clampf(atan2(to_target.x, to_target.z) + _vor_yaw, deg_to_rad(-50.0), deg_to_rad(50.0))
	var target_pitch := clampf(-asin(clampf(to_target.y, -1.0, 1.0)) + _vor_pitch, deg_to_rad(-35.0), deg_to_rad(35.0))
	_dragon_look_yaw = lerp_angle(_dragon_look_yaw, target_yaw, delta * 6.0)
	_dragon_look_pitch = lerp_angle(_dragon_look_pitch, target_pitch, delta * 6.0)

	if eye_pupil_node:
		var target_pupil_scale: float = 1.0
		match current_state:
			State.ALERT: target_pupil_scale = 1.40
			State.IDLE:  target_pupil_scale = 1.0 + sin(_anim_time * 2.5) * 0.08
			State.SQUAT: target_pupil_scale = 0.85
			State.WALK:  target_pupil_scale = 1.15
		var dynamic_dilation: float = clampf(_dyn_accel.length() * 0.04 + _jerk * 0.004, 0.0, 0.35)
		target_pupil_scale += dynamic_dilation
		_kinetic_pupil_scale = lerpf(_kinetic_pupil_scale, target_pupil_scale, delta * 8.0)
		eye_pupil_node.scale = Vector3.ONE * _kinetic_pupil_scale

func _update_dragon_tensegrity_pulse(delta: float) -> void:
	var act_cluster: int = _active_dragon_cluster()
	var g_load: Vector3 = _smooth_gravity / GRAVITY_MSS
	var dyn_load: Vector3 = _dyn_accel / GRAVITY_MSS
	var stress_factor: float = clampf(_dyn_accel.length() * 0.15 + _smooth_gyro.length() * 0.10 + (_jerk / 30.0) * 0.25, 0.0, 1.2)
	var breath_pulse: float = (sin(_anim_time * breathing_rate * 2.0 * PI) * 0.5 + 0.5) * 0.25

	for c_name in tensegrity_joints.keys():
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act_cluster):
			continue
		var joint = tensegrity_joints[c_name]
		if joint is RdBuildJoint3D:
			var base_strut_x: float = 1.0 + dyn_load.z * 0.15 + breath_pulse * 0.1
			var base_pitch: float = -g_load.z * 0.18 + dyn_load.y * 0.12
			var base_yaw: float = dyn_load.x * 0.15 - _smooth_gyro.y * 0.08
			var base_roll: float = g_load.x * 0.12

			joint.strut_x_len = clampf(base_strut_x, 0.65, 1.65)
			joint.strut_y_pitch = clampf(base_pitch, -PI * 0.25, PI * 0.25)
			joint.strut_z_yaw = clampf(base_yaw, -PI * 0.25, PI * 0.25)
			joint.torsion_roll = clampf(base_roll, -PI * 0.25, PI * 0.25)
			joint.cord_tension = clampf(tensegrity_tension * (1.0 + breath_pulse + stress_factor), 0.2, 2.5)
			joint._update_joint(delta)

func _process(delta: float) -> void:
	if model_state == "absent":
		_lean = Vector2.ZERO
		rotation = Vector3.ZERO
		return
	## (rhythm) Animate only while drawn: a hidden creature costs nothing.
	if character_model == CharacterModel.DRAGON and is_inside_tree() and not is_visible_in_tree():
		return
	## EGG: no skills, nothing taught, nothing said -- and nothing moving.
	## The stage is re-read every frame because an accelerometer that starts
	## answering mid-run should hatch the creature there and then, without a
	## restart and without anyone being asked for anything.
	if stage_gate:
		refresh_stage()
		if stage == Stage.EGG:
			return

	_update_sensor_telemetry(delta)

	## Held breath: the animation clock slows while the hesitation is strong.
	var clock: float = delta * (1.0 - clampf(hesitation, 0.0, 1.0) * (1.0 - HESITATE_PAUSE))
	var mood_pose: Dictionary = _mood_step(delta) if character_model == CharacterModel.DRAGON else {}
	if not mood_pose.is_empty():
		clock *= float(mood_pose.clock)
	_anim_time += clock
	_state_time += clock
	_update_harmonic_wobble(delta)
	_update_accel_lean(delta)
	_update_hesitation(delta)
	if not mood_pose.is_empty():
		look_target.x += sin(_anim_time * 0.23) * 0.25 * float(mood_pose.wander) + moment_turn * 0.6

	if character_model == CharacterModel.HUMANOID:
		match current_state:
			State.IDLE:
				_update_idle_gait(delta)
			State.WALK:
				_update_walk_gait(delta)
			State.SQUAT:
				_update_squat_gait(delta)
			State.ALERT:
				_update_alert_gait(delta)
			State.SLEEP:
				_update_sleep_gait(delta)

		_update_arm_ik(delta)
		_update_head_look_at(delta)
		_update_tensegrity_pulse(delta)
		_update_intercell_ligaments(delta)
	else:
		match current_state:
			State.IDLE:
				_update_dragon_idle_gait(delta)
			State.WALK:
				_update_dragon_walk_gait(delta)
			State.SQUAT:
				_update_dragon_squat_gait(delta)
			State.ALERT:
				_update_dragon_alert_gait(delta)
			State.SLEEP:
				_update_dragon_sleep_gait(delta)

		if not mood_pose.is_empty() and current_state == State.WALK:
			_gait_phase += clock * walk_speed * PI * 2.0 * (float(mood_pose.gait) - 1.0)
		_update_dragon_reach_ik(delta)
		_update_dragon_head_look_at(delta)
		_update_dragon_tensegrity_pulse(delta)
		_update_intercell_ligaments(delta)
		if not mood_pose.is_empty():
			_mood_apply(mood_pose)

		if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst) and is_inside_tree():
			# Ensure ground contact shadow remains strictly horizontal in world space
			var sc: Vector3 = ground_shadow_mesh_inst.global_transform.basis.get_scale()
			var cur_gpos: Vector3 = ground_shadow_mesh_inst.global_position
			ground_shadow_mesh_inst.global_basis = Basis.from_scale(sc)
			ground_shadow_mesh_inst.global_position = cur_gpos

func _update_idle_gait(delta: float) -> void:
	# 1. Breathing pulse across tensegrity facet interfaces (face-to-face expansion)
	var breath = sin(_anim_time * breathing_rate) * breathing_amplitude
	if sensors_active():
		var lin_y = clampf((_smooth_accel.y - _smooth_gravity.y) / GRAVITY_MSS, -0.5, 0.5)
		breath += lin_y * 0.015

	var tilt_r = clampf(_smooth_gravity.x / GRAVITY_MSS, -1.0, 1.0) if sensors_active() else 0.0
	node_chest.position = REST_OFFSETS["chest_neck"] + Vector3(tilt_r * 0.004, breath, 0)
	node_chest.rotation = Vector3.ZERO

	# 2. Pelvis tensegrity counter-strain
	var pelvis_bob = -breath * 0.35
	node_pelvis.position = REST_OFFSETS["pelvis"] + Vector3(-tilt_r * 0.003, pelvis_bob, 0)
	node_pelvis.rotation = Vector3.ZERO

	# 3. Symmetrical facet expansion on shoulders and arms
	node_shoulder_left.position = REST_OFFSETS["shoulder_left"] + Vector3(-breath * 0.25 - tilt_r * 0.003, 0, 0)
	node_shoulder_right.position = REST_OFFSETS["shoulder_right"] + Vector3(breath * 0.25 - tilt_r * 0.003, 0, 0)
	node_shoulder_left.rotation = Vector3.ZERO
	node_shoulder_right.rotation = Vector3.ZERO

	node_arm_left.position = REST_OFFSETS["arm_left"] + Vector3(-breath * 0.15, 0, 0)
	node_arm_right.position = REST_OFFSETS["arm_right"] + Vector3(breath * 0.15, 0, 0)
	node_arm_left.rotation = Vector3.ZERO
	node_arm_right.rotation = Vector3.ZERO

	# 4. Legs remain flush in face-to-face neutral pose
	node_thigh_left.position = REST_OFFSETS["thigh_left"]
	node_foot_left.position = REST_OFFSETS["foot_left"]
	node_thigh_right.position = REST_OFFSETS["thigh_right"]
	node_foot_right.position = REST_OFFSETS["foot_right"]
	node_thigh_left.rotation = Vector3.ZERO
	node_foot_left.rotation = Vector3.ZERO
	node_thigh_right.rotation = Vector3.ZERO
	node_foot_right.rotation = Vector3.ZERO

func _update_walk_gait(delta: float) -> void:
	if sensors_active():
		var motion_step: float = clampf(_motion_energy * 2.2 + absf(_smooth_accel.z / GRAVITY_MSS) * 1.5, 0.0, 4.5)
		_gait_phase = fmod(_gait_phase + delta * motion_step, 2.0 * PI)
	else:
		_gait_phase += delta * walk_speed * PI * 2.0
	var phi = _gait_phase

	var tilt_r = clampf(_smooth_gravity.x / GRAVITY_MSS, -1.0, 1.0) if sensors_active() else 0.0
	var gyro_y = clampf(_smooth_gyro.y, -3.0, 3.0) if sensors_active() else 0.0

	# Pelvis: Vertical bounce and lateral sway via tensegrity translation
	var pelvis_y = REST_OFFSETS["pelvis"].y + abs(sin(phi)) * 0.010 - 0.004
	var pelvis_x = sin(phi) * 0.006 + tilt_r * 0.004
	node_pelvis.position = Vector3(pelvis_x, pelvis_y, REST_OFFSETS["pelvis"].z)
	node_pelvis.rotation = Vector3.ZERO

	# Chest counter-translation
	node_chest.position = REST_OFFSETS["chest_neck"] + Vector3(-pelvis_x * 0.35, 0.002, 0)
	node_chest.rotation = Vector3.ZERO

	# Leg Stride Trajectory via Face-to-Face Tensegrity IK
	var stride_len = 0.040
	var step_h = 0.024

	# Left foot phase: phi
	var l_foot_z = _foot_left_rest.z + sin(phi) * stride_len
	var l_foot_y = _foot_left_rest.y + maxf(0.0, -cos(phi)) * step_h
	var l_foot_target = Vector3(_foot_left_rest.x, l_foot_y, l_foot_z)

	# Right foot phase: phi + PI (opposite phase)
	var r_foot_z = _foot_right_rest.z + sin(phi + PI) * stride_len
	var r_foot_y = _foot_right_rest.y + maxf(0.0, -cos(phi + PI)) * step_h
	var r_foot_target = Vector3(_foot_right_rest.x, r_foot_y, r_foot_z)

	# Solve leg kinematics via Face-to-Face Tensegrity IK (pure facet translation, no rotation)
	_solve_two_bone_leg_ik(node_thigh_left, node_foot_left, REST_OFFSETS["thigh_left"], l_foot_target)
	_solve_two_bone_leg_ik(node_thigh_right, node_foot_right, REST_OFFSETS["thigh_right"], r_foot_target)

	# Arm Swing: Tensegrity facet glide opposite to leg stride + gyro momentum
	var arm_swing_z = -sin(phi) * 0.022 + gyro_y * 0.008
	node_shoulder_left.position = REST_OFFSETS["shoulder_left"] + Vector3(0, 0, arm_swing_z * 0.45)
	node_arm_left.position = REST_OFFSETS["arm_left"] + Vector3(0, 0, arm_swing_z * 0.55)
	node_shoulder_right.position = REST_OFFSETS["shoulder_right"] + Vector3(0, 0, -arm_swing_z * 0.45)
	node_arm_right.position = REST_OFFSETS["arm_right"] + Vector3(0, 0, -arm_swing_z * 0.55)
	node_shoulder_left.rotation = Vector3.ZERO
	node_arm_left.rotation = Vector3.ZERO
	node_shoulder_right.rotation = Vector3.ZERO
	node_arm_right.rotation = Vector3.ZERO

func _update_squat_gait(delta: float) -> void:
	# Lower pelvis down
	var squat_y = -0.026 + sin(_anim_time * 2.0) * 0.003
	node_pelvis.position = REST_OFFSETS["pelvis"] + Vector3(0, squat_y, 0)
	node_pelvis.rotation = Vector3.ZERO
	node_chest.position = REST_OFFSETS["chest_neck"] + Vector3(0, -0.008, 0.005)
	node_chest.rotation = Vector3.ZERO

	# Leg compression along face-to-face contact facets
	node_thigh_left.position = REST_OFFSETS["thigh_left"] + Vector3(-0.008, 0.013, 0)
	node_foot_left.position = REST_OFFSETS["foot_left"] + Vector3(0.008, 0.013, 0)
	node_thigh_right.position = REST_OFFSETS["thigh_right"] + Vector3(0.008, 0.013, 0)
	node_foot_right.position = REST_OFFSETS["foot_right"] + Vector3(-0.008, 0.013, 0)
	node_thigh_left.rotation = Vector3.ZERO
	node_foot_left.rotation = Vector3.ZERO
	node_thigh_right.rotation = Vector3.ZERO
	node_foot_right.rotation = Vector3.ZERO

	# Arms rest forward along contact facets
	node_shoulder_left.position = REST_OFFSETS["shoulder_left"] + Vector3(0, 0, 0.012)
	node_arm_left.position = REST_OFFSETS["arm_left"] + Vector3(0, 0, 0.012)
	node_shoulder_right.position = REST_OFFSETS["shoulder_right"] + Vector3(0, 0, 0.012)
	node_arm_right.position = REST_OFFSETS["arm_right"] + Vector3(0, 0, 0.012)
	node_shoulder_left.rotation = Vector3.ZERO
	node_arm_left.rotation = Vector3.ZERO
	node_shoulder_right.rotation = Vector3.ZERO
	node_arm_right.rotation = Vector3.ZERO

func _update_alert_gait(delta: float) -> void:
	# Stand tall, upright tensegrity posture
	var breath = sin(_anim_time * 4.2) * 0.006
	node_pelvis.position = REST_OFFSETS["pelvis"] + Vector3(0, 0.010 + breath, 0)
	node_pelvis.rotation = Vector3.ZERO
	node_chest.position = REST_OFFSETS["chest_neck"] + Vector3(0, 0.016 + breath, 0)
	node_chest.rotation = Vector3.ZERO
	node_head.position = REST_OFFSETS["head"] + Vector3(0, 0.005, 0)

	node_thigh_left.position = REST_OFFSETS["thigh_left"]
	node_foot_left.position = REST_OFFSETS["foot_left"]
	node_thigh_right.position = REST_OFFSETS["thigh_right"]
	node_foot_right.position = REST_OFFSETS["foot_right"]
	node_thigh_left.rotation = Vector3.ZERO
	node_foot_left.rotation = Vector3.ZERO
	node_thigh_right.rotation = Vector3.ZERO
	node_foot_right.rotation = Vector3.ZERO

	node_shoulder_left.position = REST_OFFSETS["shoulder_left"] + Vector3(-0.004, 0.004, 0)
	node_arm_left.position = REST_OFFSETS["arm_left"] + Vector3(-0.004, 0.004, 0)
	node_shoulder_right.position = REST_OFFSETS["shoulder_right"] + Vector3(0.004, 0.004, 0)
	node_arm_right.position = REST_OFFSETS["arm_right"] + Vector3(0.004, 0.004, 0)
	node_shoulder_left.rotation = Vector3.ZERO
	node_arm_left.rotation = Vector3.ZERO
	node_shoulder_right.rotation = Vector3.ZERO
	node_arm_right.rotation = Vector3.ZERO

func _update_sleep_gait(delta: float) -> void:
	# Collapsed resting tensegrity state
	var breath = sin(_anim_time * 0.8) * 0.008
	node_pelvis.position = REST_OFFSETS["pelvis"] + Vector3(0, -0.020 + breath, 0)
	node_pelvis.rotation = Vector3.ZERO
	node_chest.position = REST_OFFSETS["chest_neck"] + Vector3(0, -0.012 + breath, 0)
	node_chest.rotation = Vector3.ZERO
	node_head.position = REST_OFFSETS["head"] + Vector3(0, -0.006, 0)

	node_thigh_left.position = REST_OFFSETS["thigh_left"] + Vector3(-0.005, 0.008, 0)
	node_foot_left.position = REST_OFFSETS["foot_left"] + Vector3(0.005, 0.008, 0)
	node_thigh_right.position = REST_OFFSETS["thigh_right"] + Vector3(0.005, 0.008, 0)
	node_foot_right.position = REST_OFFSETS["foot_right"] + Vector3(-0.005, 0.008, 0)
	node_thigh_left.rotation = Vector3.ZERO
	node_foot_left.rotation = Vector3.ZERO
	node_thigh_right.rotation = Vector3.ZERO
	node_foot_right.rotation = Vector3.ZERO

func _solve_two_bone_leg_ik(thigh_node: Node3D, foot_node: Node3D, thigh_hip_rest: Vector3, target_foot_pos: Vector3) -> void:
	# Face-to-Face Tensegrity Leg IK:
	# Instead of revolving joints (which rips shared rhombic faces apart),
	# motion is distributed as tensegrity facet translation across the shared hip and knee contact facets.
	var rest_foot = thigh_hip_rest + (REST_OFFSETS["foot_left"] if thigh_hip_rest.x < 0 else REST_OFFSETS["foot_right"])
	var delta_p = target_foot_pos - rest_foot

	var d_hip = delta_p * 0.5
	var d_knee = delta_p * 0.5

	thigh_node.position = thigh_hip_rest + d_hip
	foot_node.position = (REST_OFFSETS["foot_left"] if thigh_hip_rest.x < 0 else REST_OFFSETS["foot_right"]) + d_knee
	thigh_node.rotation = Vector3.ZERO
	foot_node.rotation = Vector3.ZERO

func set_reach_target(target: Vector3, active: bool = true) -> void:
	reach_target = target
	is_reaching = active

func _update_arm_ik(delta: float) -> void:
	var target_weight_l = 0.0
	var target_weight_r = 0.0

	if is_reaching and current_state != State.SLEEP:
		var chest_global_inv = node_chest.global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
		var target_in_chest = chest_global_inv * reach_target if is_inside_tree() else (reach_target - REST_OFFSETS["pelvis"] - REST_OFFSETS["chest_neck"])
		
		# If touch on left (x < -0.015), left reaches; if right (x > 0.015), right reaches; if center, both reach
		if target_in_chest.x < -0.015:
			target_weight_l = 1.0
			target_weight_r = 0.0
		elif target_in_chest.x > 0.015:
			target_weight_r = 1.0
			target_weight_l = 0.0
		else:
			target_weight_l = 1.0
			target_weight_r = 1.0

	reach_weight_left = lerpf(reach_weight_left, target_weight_l, delta * 7.0)
	reach_weight_right = lerpf(reach_weight_right, target_weight_r, delta * 7.0)

	var chest_inv = node_chest.global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
	var target_chest = chest_inv * reach_target if is_inside_tree() else (reach_target - REST_OFFSETS["pelvis"] - REST_OFFSETS["chest_neck"])

	# Face-to-Face Tensegrity Arm IK (Left Arm)
	if reach_weight_left > 0.001:
		var rest_arm_l = REST_OFFSETS["shoulder_left"] + REST_OFFSETS["arm_left"]
		var to_target_l = target_chest - rest_arm_l
		var dist_l = clampf(to_target_l.length(), 0.0, 0.048)
		var dir_l = to_target_l.normalized() if to_target_l.length() > 0.001 else Vector3.ZERO
		var d_vec_l = dir_l * dist_l * reach_weight_left

		# Tensegrity facet shear & extension distributed across shoulder and arm
		node_shoulder_left.position = REST_OFFSETS["shoulder_left"] + d_vec_l * 0.40
		node_arm_left.position = REST_OFFSETS["arm_left"] + d_vec_l * 0.60
		node_shoulder_left.rotation = Vector3.ZERO
		node_arm_left.rotation = Vector3.ZERO

		if tensegrity_joints.has("shoulder_left") and tensegrity_joints["shoulder_left"] is RdBuildJoint3D:
			tensegrity_joints["shoulder_left"].cord_tension = tensegrity_tension * (1.0 + reach_weight_left * 0.6)
		if tensegrity_joints.has("arm_left") and tensegrity_joints["arm_left"] is RdBuildJoint3D:
			tensegrity_joints["arm_left"].cord_tension = tensegrity_tension * (1.0 + reach_weight_left * 0.9)
	else:
		node_shoulder_left.position = REST_OFFSETS["shoulder_left"]
		node_arm_left.position = REST_OFFSETS["arm_left"]
		node_shoulder_left.rotation = Vector3.ZERO
		node_arm_left.rotation = Vector3.ZERO

	# Face-to-Face Tensegrity Arm IK (Right Arm)
	if reach_weight_right > 0.001:
		var rest_arm_r = REST_OFFSETS["shoulder_right"] + REST_OFFSETS["arm_right"]
		var to_target_r = target_chest - rest_arm_r
		var dist_r = clampf(to_target_r.length(), 0.0, 0.048)
		var dir_r = to_target_r.normalized() if to_target_r.length() > 0.001 else Vector3.ZERO
		var d_vec_r = dir_r * dist_r * reach_weight_right

		# Tensegrity facet shear & extension distributed across shoulder and arm
		node_shoulder_right.position = REST_OFFSETS["shoulder_right"] + d_vec_r * 0.40
		node_arm_right.position = REST_OFFSETS["arm_right"] + d_vec_r * 0.60
		node_shoulder_right.rotation = Vector3.ZERO
		node_arm_right.rotation = Vector3.ZERO

		if tensegrity_joints.has("shoulder_right") and tensegrity_joints["shoulder_right"] is RdBuildJoint3D:
			tensegrity_joints["shoulder_right"].cord_tension = tensegrity_tension * (1.0 + reach_weight_right * 0.6)
		if tensegrity_joints.has("arm_right") and tensegrity_joints["arm_right"] is RdBuildJoint3D:
			tensegrity_joints["arm_right"].cord_tension = tensegrity_tension * (1.0 + reach_weight_right * 0.9)
	else:
		node_shoulder_right.position = REST_OFFSETS["shoulder_right"]
		node_arm_right.position = REST_OFFSETS["arm_right"]
		node_shoulder_right.rotation = Vector3.ZERO
		node_arm_right.rotation = Vector3.ZERO

func _update_head_look_at(delta: float) -> void:
	if current_state == State.SLEEP:
		return

	var head_pos = node_head.global_position if is_inside_tree() else node_head.position
	var to_target_world = look_target - head_pos
	
	var chest_basis = node_chest.global_basis if is_inside_tree() else node_chest.basis
	var local_dir = chest_basis.inverse() * to_target_world.normalized()

	# Yaw (horizontal rotation around Y) clamped to [-55, +55] degrees
	var target_yaw = clampf(atan2(-local_dir.x, local_dir.z), -deg_to_rad(55.0), deg_to_rad(55.0))
	# Pitch (vertical rotation around X) clamped to [-35, +35] degrees
	var target_pitch = clampf(atan2(local_dir.y, local_dir.z), -deg_to_rad(35.0), deg_to_rad(35.0))

	# Smooth slerp/lerp
	var cur_rot = node_head.rotation
	node_head.rotation.y = lerpf(cur_rot.y, target_yaw, delta * 5.0)
	node_head.rotation.x = lerpf(cur_rot.x, -target_pitch, delta * 5.0)

	# Eye pupil micro-dilation based on state
	if eye_pupil_node:
		var target_pupil_scale = 1.0
		match current_state:
			State.ALERT: target_pupil_scale = 1.35
			State.IDLE:  target_pupil_scale = 1.0 + sin(_anim_time * 2.5) * 0.1
			State.SQUAT: target_pupil_scale = 0.85
		eye_pupil_node.scale = Vector3.ONE * lerpf(eye_pupil_node.scale.x, target_pupil_scale, delta * 6.0)

func _update_tensegrity_pulse(delta: float) -> void:
	if not internal_tensegrity_visible:
		return

	var pulse = (sin(_anim_time * breathing_rate * 2.0) * 0.5 + 0.5) * 0.35 + 0.85
	for joint in tensegrity_joints.values():
		if joint is RdBuildJoint3D:
			joint.cord_tension = tensegrity_tension * pulse

func _apply_tension_to_joints() -> void:
	for joint in tensegrity_joints.values():
		if joint is RdBuildJoint3D:
			joint.cord_tension = tensegrity_tension

func _update_shell_visibility() -> void:
	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.visible = crystal_shell_visible
	for part_name in shell_mesh_instances.keys():
		var mi = shell_mesh_instances[part_name]
		if mi is MeshInstance3D:
			if light_gate and character_model != CharacterModel.DRAGON:
				# (hm1) every cell present; one not grown yet is dimmed.
				mi.visible = crystal_shell_visible
				var fade: float = 0.0 if is_cell_grown(part_name) else UNGROWN_FADE
				(mi as MeshInstance3D).transparency = fade
				for edge in (mi as Node).get_children():
					if edge is GeometryInstance3D:
						(edge as GeometryInstance3D).transparency = fade
			else:
				mi.visible = crystal_shell_visible and is_cell_grown(part_name)
				(mi as MeshInstance3D).transparency = 0.52 if internal_tensegrity_visible else 0.0


# --- (hm1) entry points for home (scripts/creature/stage.gd); the sheet never sets them ---

## (hm1) On: the growth gates each cell's light, never its presence (home's body).
var light_gate: bool = false:
	set(v):
		light_gate = v
		_update_shell_visibility()
## (hm1) How faded a cell not yet grown is under the light gate.
const UNGROWN_FADE: float = 0.7


## (hm1) The pose the drive asks for; the same pose again keeps its time.
func pose(s: State) -> void:
	if s != current_state:
		current_state = s


## (hm1) The cells lit now (under the light gate) and drawn now.
func cells_lit() -> int:
	var n: int = 0
	for part_name in shell_mesh_instances.keys():
		if is_cell_grown(part_name):
			n += 1
	return n


func cells_drawn() -> int:
	var n: int = 0
	for mi in shell_mesh_instances.values():
		if mi is MeshInstance3D and (mi as MeshInstance3D).visible:
			n += 1
	return n

func _update_tensegrity_visibility() -> void:
	for part_name in tensegrity_joints.keys():
		var joint = tensegrity_joints[part_name]
		if joint is Node3D:
			joint.visible = internal_tensegrity_visible and is_cell_grown(part_name)
	_update_shell_visibility()


# --------------------------------------------------------------------------
# GROWTH (N13 section 6): the body is the stage
# --------------------------------------------------------------------------

## hexy5.glb node name -> this script's part key ("hexy_head" -> "head").
static func _part_of(cell_name: String) -> String:
	return cell_name.trim_prefix("hexy_")

## Is this cell part of the body at the current growth? Accepts either the
## glb name ("hexy_head") or the part key ("head").
func is_cell_grown(cell_name: String) -> bool:
	if character_model == CharacterModel.DRAGON:
		var act_cluster: int = _active_dragon_cluster()
		var excluded: Array = DragonData.PHASE_EXCLUDED_CELLS.get(dragon_phase, [])
		if excluded.has(cell_name):
			return false
		if _dragon_cell_cluster.has(cell_name):
			return _cluster_drawn(int(_dragon_cell_cluster[cell_name]), act_cluster)
		for c in DragonData.CELLS:
			if c["name"] == cell_name:
				return _cluster_drawn(int(c["cluster_idx"]), act_cluster)
		return false
	var part: String = _part_of(cell_name)
	for c in CELLS_BY_GROWTH[growth]:
		if _part_of(c) == part:
			return true
	return false

## (debug) A phase held over the real rhythm phase: -1 none (auto).
var phase_override: int = -1
var _real_phase: int = -1

## (debug) Holds the dragon at phase `p` (0..5; only its cells drawn) with a
## stretch, or -1 to return to the real rhythm phase.
func set_phase_override(p: int) -> void:
	phase_override = clampi(p, -1, 5)
	if character_model != CharacterModel.DRAGON:
		return
	if phase_override >= 0:
		growth = phase_override as Growth
		dragon_phase = phase_override
		_apply_growth()
		phase_up()
	elif _real_phase >= 0:
		growth = _real_phase as Growth
		dragon_phase = _real_phase
		_apply_growth()

## (owner build 159) The dragon grows CUMULATIVELY: phase p draws every cell of
## the clusters 0..p (egg 1, hatch 5, pup 14, juv 24, comp 35, elder all 51).
## (owner build 163) The six clusters are six whole bodies nested in one
## another (each phase's dragon at its own size); drawn together they read as
## cubes inside cubes. CUMULATIVE false draws the phase's own body only.
const CUMULATIVE: bool = false

static func _cluster_drawn(cluster: int, act: int) -> bool:
	return cluster <= act if CUMULATIVE else cluster == act

static func dragon_cells_grown(p: int) -> int:
	var n: int = 0
	for c: Dictionary in DragonData.CELLS:
		if _cluster_drawn(int(c["cluster_idx"]), clampi(p, 0, 5)):
			n += 1
	return n

func set_growth(g: int) -> void:
	_real_phase = clampi(g, 0, 5)
	if phase_override >= 0:
		return
	if character_model == CharacterModel.DRAGON:
		if _mood_on and clampi(g, 0, 5) > dragon_phase:
			phase_up()
		growth = clampi(g, Growth.EGG, Growth.ELDER) as Growth
		dragon_phase = clampi(g, 0, 5)
		_apply_growth()
	else:
		growth = clampi(g, Growth.EGG, Growth.ELDER) as Growth

func cells_visible() -> int:
	if character_model == CharacterModel.DRAGON:
		return dragon_cells_grown(dragon_phase)
	return CELLS_BY_GROWTH[growth].size()

## Inter-cell ligaments whose both cells are grown (0/2/4/6/10 of 10).
func ligaments_visible() -> int:
	var n: int = 0
	for joint in _ligament_joints:
		if is_cell_grown(joint["part_a"]) and is_cell_grown(joint["part_b"]):
			n += 1
	return n

## Re-derive every per-cell visibility from `growth`. Shells, internal
## tensegrity cores and the inter-cell ligaments touching a hidden cell all
## follow. Skeleton nodes stay so IK keeps its chain.
func _apply_growth() -> void:
	if character_model == CharacterModel.DRAGON and not dragon_cell_nodes.is_empty():
		_sync_dragon_active_cluster_nodes()
	_update_shell_visibility()
	_update_tensegrity_visibility()
	if ground_shadow_mesh_inst and is_instance_valid(ground_shadow_mesh_inst):
		ground_shadow_mesh_inst.visible = crystal_shell_visible
	if ligament_immediate_mesh:
		ligament_immediate_mesh.clear_surfaces()

## Journey stage alone contributes nothing; explicitly marked mock evidence
## is rejected outright rather than laundered through the stats gate.
static func growth_from_evidence(stats: Dictionary) -> int:
	if bool(stats.get("mock", false)):
		return Growth.EGG
	return growth_from_stats(int(stats.get("skills", 0)), int(stats.get("tendency_days", 0)),
		float(stats.get("reply_rate", 0.0)), int(stats.get("surprise_falling_weeks", 0)))

## N13 section 6 progression table. Each row needs the previous ones (no
## companion without a skill), so the highest satisfied row wins.
static func growth_from_stats(skills: int, tendency_days: int, reply_rate: float, surprise_falling_weeks: int) -> int:
	if skills <= 0:
		return Growth.EGG
	if tendency_days >= 7 and surprise_falling_weeks >= 4 and reply_rate >= 0.5:
		return Growth.ELDER
	if tendency_days >= 7 and reply_rate >= 0.5:
		return Growth.COMPANION
	if tendency_days >= 7:
		return Growth.PUP
	return Growth.HATCHLING

func _build_intercell_ligaments() -> void:
	ligament_immediate_mesh = ImmediateMesh.new()
	ligament_mesh_inst = MeshInstance3D.new()
	ligament_mesh_inst.name = "IntercellLigaments"
	ligament_mesh_inst.mesh = ligament_immediate_mesh
	ligament_mesh_inst.material_override = ligament_material
	ligament_mesh_inst.visible = intercell_ligaments_visible
	add_child(ligament_mesh_inst)

	_init_ligament_data()

func _extract_mesh_faces(mesh: Mesh) -> Array[Dictionary]:
	var arr = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	var faces: Array[Dictionary] = []
	var num_tris = idx.size() / 3
	for t in range(num_tris):
		var v0 = verts[idx[t * 3 + 0]]
		var v1 = verts[idx[t * 3 + 1]]
		var v2 = verts[idx[t * 3 + 2]]
		var norm = (v1 - v0).cross(v2 - v0).normalized()
		if norm.dot(v0) < 0.0:
			norm = -norm
		var d_val = norm.dot(v0)

		var matched_face: Dictionary = {}
		for f in faces:
			if f["normal"].dot(norm) > 0.98 and abs(f["d"] - d_val) < 0.005:
				matched_face = f
				break
		if matched_face.is_empty():
			faces.append({
				"normal": norm,
				"d": d_val,
				"pts": [v0, v1, v2]
			})
		else:
			for v in [v0, v1, v2]:
				var has_pt = false
				for p in matched_face["pts"]:
					if p.distance_to(v) < 0.0005:
						has_pt = true
						break
				if not has_pt:
					matched_face["pts"].append(v)

	for f in faces:
		var center = Vector3.ZERO
		for pt in f["pts"]:
			center += pt
		center /= float(f["pts"].size())
		f["center"] = center

	return faces

func _init_ligament_data() -> void:
	_ligament_joints.clear()

	var joint_pairs = [
		{"name": "spine",          "a": "pelvis",         "b": "chest_neck"},
		{"name": "neck",           "a": "chest_neck",     "b": "head"},
		{"name": "shoulder_left",  "a": "chest_neck",     "b": "shoulder_left"},
		{"name": "elbow_left",     "a": "shoulder_left",  "b": "arm_left"},
		{"name": "shoulder_right", "a": "chest_neck",     "b": "shoulder_right"},
		{"name": "elbow_right",    "a": "shoulder_right", "b": "arm_right"},
		{"name": "hip_left",       "a": "pelvis",         "b": "thigh_left"},
		{"name": "knee_left",      "a": "thigh_left",     "b": "foot_left"},
		{"name": "hip_right",      "a": "pelvis",         "b": "thigh_right"},
		{"name": "knee_right",     "a": "thigh_right",    "b": "foot_right"}
	]

	var mesh_faces_cache: Dictionary = {}
	for part_name in shell_mesh_instances.keys():
		var mi: MeshInstance3D = shell_mesh_instances[part_name]
		if mi and mi.mesh:
			mesh_faces_cache[part_name] = _extract_mesh_faces(mi.mesh)

	for pair in joint_pairs:
		var name_a: String = pair["a"]
		var name_b: String = pair["b"]
		var node_a: Node3D = _get_part_node(name_a)
		var node_b: Node3D = _get_part_node(name_b)

		if not node_a or not node_b:
			continue
		if not mesh_faces_cache.has(name_a) or not mesh_faces_cache.has(name_b):
			continue

		var offset: Vector3 = REST_OFFSETS[name_b]
		var dir_to_b = offset.normalized()
		var dir_to_a = -dir_to_b

		var best_face_a: Dictionary = {}
		var best_dot_a: float = -999.0
		for f in mesh_faces_cache[name_a]:
			var d = f["center"].normalized().dot(dir_to_b)
			if d > best_dot_a:
				best_dot_a = d
				best_face_a = f

		var best_face_b: Dictionary = {}
		var best_dot_b: float = -999.0
		for f in mesh_faces_cache[name_b]:
			var d = f["center"].normalized().dot(dir_to_a)
			if d > best_dot_b:
				best_dot_b = d
				best_face_b = f

		var pts_a: Array = best_face_a.get("pts", [])
		var pts_b_raw: Array = best_face_b.get("pts", [])
		if pts_a.size() != 4 or pts_b_raw.size() != 4:
			continue

		var pts_b: Array[Vector3] = []
		var rest_capsule: Array[float] = []
		for pa in pts_a:
			var best_d = 999.0
			var best_pb = Vector3.ZERO
			for pb in pts_b_raw:
				var d = pa.distance_to(pb + offset)
				if d < best_d:
					best_d = d
					best_pb = pb
			pts_b.append(best_pb)
			rest_capsule.append(best_d)

		var rest_cruciate: Array[float] = [
			pts_a[0].distance_to(pts_b[2] + offset),
			pts_a[1].distance_to(pts_b[3] + offset)
		]

		var pts_a_v3: Array[Vector3] = []
		for p in pts_a:
			pts_a_v3.append(p)

		_ligament_joints.append({
			"name": pair["name"],
			"part_a": name_a,
			"part_b": name_b,
			"node_a": node_a,
			"node_b": node_b,
			"pts_a": pts_a_v3,
			"pts_b": pts_b,
			"rest_capsule": rest_capsule,
			"rest_cruciate": rest_cruciate
		})

func _update_intercell_ligaments(delta: float) -> void:
	if not is_inside_tree() or not intercell_ligaments_visible or ligament_immediate_mesh == null:
		return

	ligament_immediate_mesh.clear_surfaces()
	if _ligament_joints.is_empty():
		return

	# Only ligaments whose both cells are grown are drawn; an egg draws none.
	if ligaments_visible() == 0:
		return

	ligament_immediate_mesh.surface_begin(Mesh.PRIMITIVE_LINES)

	var root_inv = global_transform.affine_inverse()
	var base_col = Color(0.2, 0.88, 1.0, 0.85 * tensegrity_tension)

	for joint in _ligament_joints:
		# A ligament touching a not-yet-grown cell is not drawn.
		if not is_cell_grown(joint["part_a"]) or not is_cell_grown(joint["part_b"]):
			continue
		var node_a: Node3D = joint["node_a"]
		var node_b: Node3D = joint["node_b"]

		var trans_a = root_inv * node_a.global_transform
		var trans_b = root_inv * node_b.global_transform

		var world_pts_a: Array[Vector3] = []
		var world_pts_b: Array[Vector3] = []

		for pa in joint["pts_a"]:
			world_pts_a.append(trans_a * pa)
		for pb in joint["pts_b"]:
			world_pts_b.append(trans_b * pb)

		# 1. 4 Capsule / Longitudinal Elastic Ligaments
		var rest_cap: Array = joint["rest_capsule"]
		for i in range(4):
			var p1 = world_pts_a[i]
			var p2 = world_pts_b[i]
			var cur_d = p1.distance_to(p2)
			var rest_d = rest_cap[i]
			var strain = (cur_d - rest_d) / maxf(rest_d, 0.015)
			var col = _get_strain_color(strain, base_col)

			ligament_immediate_mesh.surface_set_color(col)
			ligament_immediate_mesh.surface_add_vertex(p1)
			ligament_immediate_mesh.surface_set_color(col)
			ligament_immediate_mesh.surface_add_vertex(p2)

		# 2. 2 Cruciate / Diagonal Stabilizing Ligaments (0 to 2, 1 to 3)
		var rest_cruc: Array = joint["rest_cruciate"]
		var diag_indices = [[0, 2], [1, 3]]
		for idx in range(2):
			var i_a = diag_indices[idx][0]
			var i_b = diag_indices[idx][1]
			var p1 = world_pts_a[i_a]
			var p2 = world_pts_b[i_b]
			var cur_d = p1.distance_to(p2)
			var rest_d = rest_cruc[idx]
			var strain = (cur_d - rest_d) / maxf(rest_d, 0.015)
			var col = _get_strain_color(strain, base_col)

			ligament_immediate_mesh.surface_set_color(col)
			ligament_immediate_mesh.surface_add_vertex(p1)
			ligament_immediate_mesh.surface_set_color(col)
			ligament_immediate_mesh.surface_add_vertex(p2)

		# 3. Rhombic Facet Boundary Outline Rings
		var rim_col = Color(0.2, 0.9, 1.0, 0.35 * tensegrity_tension)
		for i in range(4):
			var next_i = (i + 1) % 4
			# Face A Rim
			ligament_immediate_mesh.surface_set_color(rim_col)
			ligament_immediate_mesh.surface_add_vertex(world_pts_a[i])
			ligament_immediate_mesh.surface_set_color(rim_col)
			ligament_immediate_mesh.surface_add_vertex(world_pts_a[next_i])
			# Face B Rim
			ligament_immediate_mesh.surface_set_color(rim_col)
			ligament_immediate_mesh.surface_add_vertex(world_pts_b[i])
			ligament_immediate_mesh.surface_set_color(rim_col)
			ligament_immediate_mesh.surface_add_vertex(world_pts_b[next_i])

	ligament_immediate_mesh.surface_end()

func _get_strain_color(strain: float, base_col: Color) -> Color:
	var col: Color
	if strain > 0.05:
		var t = clampf((strain - 0.05) * 2.5, 0.0, 1.0)
		col = base_col.lerp(Color(1.0, 0.35, 0.65, 0.95), t)
	elif strain < -0.05:
		var t = clampf((-strain - 0.05) * 2.0, 0.0, 0.6)
		col = base_col.lerp(Color(0.1, 0.45, 0.85, 0.4), t)
	else:
		col = base_col
	col.a = clampf(col.a * tensegrity_tension, 0.15, 1.0)
	return col

func _get_part_node(part_name: String) -> Node3D:
	match part_name:
		"pelvis": return node_pelvis
		"chest_neck": return node_chest
		"head": return node_head
		"shoulder_left": return node_shoulder_left
		"arm_left": return node_arm_left
		"shoulder_right": return node_shoulder_right
		"arm_right": return node_arm_right
		"thigh_left": return node_thigh_left
		"foot_left": return node_foot_left
		"thigh_right": return node_thigh_right
		"foot_right": return node_foot_right
	return null


# --------------------------------------------------------------------------
# N13 section 10 -- accel from first launch
# --------------------------------------------------------------------------

## The live accelerometer in m/s^2. No permission is involved: Android hands
## `Input.get_accelerometer()` out to anybody.
## The live accelerometer in m/s^2. No permission is involved: Android hands
## `Input.get_accelerometer()` out to anybody.
func accel() -> Vector3:
	if accel_provider.is_valid():
		var reading: Variant = accel_provider.call()
		if reading is Vector3:
			return reading
	if global_accel_provider.is_valid():
		var reading: Variant = global_accel_provider.call()
		if reading is Vector3:
			return reading
	return Vector3.ZERO


func gyro() -> Vector3:
	if gyro_provider.is_valid():
		var reading: Variant = gyro_provider.call()
		if reading is Vector3:
			return reading
	if global_gyro_provider.is_valid():
		var reading: Variant = global_gyro_provider.call()
		if reading is Vector3:
			return reading
	return Vector3.ZERO


func gravity() -> Vector3:
	if gravity_provider.is_valid():
		var reading: Variant = gravity_provider.call()
		if reading is Vector3:
			return reading
	if global_gravity_provider.is_valid():
		var reading: Variant = global_gravity_provider.call()
		if reading is Vector3:
			return reading
	return Vector3.ZERO


func mag() -> Vector3:
	if mag_provider.is_valid():
		var reading: Variant = mag_provider.call()
		if reading is Vector3:
			return reading
	if global_mag_provider.is_valid():
		var reading: Variant = global_mag_provider.call()
		if reading is Vector3:
			return reading
	return Vector3.ZERO


func sensors_active() -> bool:
	return _has_sensors


func mag_available() -> bool:
	return _has_mag


func compass_heading() -> float:
	return _compass_heading


func _update_sensor_telemetry(delta: float) -> void:
	var raw_a: Vector3 = accel()
	var raw_w: Vector3 = gyro()
	var raw_g: Vector3 = gravity()
	var raw_m: Vector3 = mag()

	_has_sensors = raw_a.length_squared() > (ACCEL_EPSILON * ACCEL_EPSILON) or raw_w.length_squared() > 0.0001 or raw_g.length_squared() > 0.01
	_has_mag = raw_m.length_squared() > 0.25

	if raw_g.length_squared() < 0.01 and raw_a.length_squared() > 0.01:
		raw_g = _smooth_gravity.lerp(raw_a, clampf(delta * 2.0, 0.0, 1.0))
	elif raw_g.length_squared() < 0.01:
		raw_g = Vector3(0.0, -GRAVITY_MSS, 0.0)

	# Adaptive deadband suppressing table resting jitter
	const DEADBAND_A: float = 0.040
	const DEADBAND_W: float = 0.025
	var a_diff: float = (raw_a - _last_accel_sample).length()
	var is_still: bool = raw_w.length() < DEADBAND_W and a_diff < DEADBAND_A and absf(raw_a.length() - GRAVITY_MSS) < 0.35

	var filter_follow: float = clampf(14.0 * delta, 0.0, 1.0)
	if is_still:
		filter_follow = clampf(3.5 * delta, 0.0, 1.0)

	_smooth_accel = _smooth_accel.lerp(raw_a, filter_follow)
	_smooth_gyro = _smooth_gyro.lerp(raw_w, filter_follow)
	_smooth_gravity = _smooth_gravity.lerp(raw_g, filter_follow)

	if _has_mag:
		_smooth_mag = _smooth_mag.lerp(raw_m, clampf(delta * 6.0, 0.0, 1.0))
		# Tilt-compensated compass heading:
		var d_vec := _smooth_gravity.normalized()
		var m_vec := _smooth_mag
		var east := d_vec.cross(m_vec)
		if east.length_squared() > 0.0001:
			east = east.normalized()
			var north := east.cross(d_vec).normalized()
			var dev_forward := Vector3(0.0, 1.0, 0.0)
			var h_x: float = dev_forward.dot(east)
			var h_y: float = dev_forward.dot(north)
			var target_heading: float = atan2(h_x, h_y)
			_compass_heading = lerp_angle(_compass_heading, target_heading, clampf(delta * 5.0, 0.0, 1.0))

	# Dynamic acceleration: linear motion without static gravity
	_dyn_accel = _smooth_accel - _smooth_gravity
	if is_still and _dyn_accel.length() < 0.08:
		_dyn_accel = Vector3.ZERO
		_smooth_gyro = _smooth_gyro.lerp(Vector3.ZERO, clampf(delta * 5.0, 0.0, 1.0))

	# Jerk detection (m/s^3) for sudden impacts / startle
	var dt_safe: float = maxf(delta, 0.001)
	var jerk_vec: Vector3 = (_smooth_accel - _last_accel_sample) / dt_safe
	_jerk = jerk_vec.length()
	_last_accel_sample = _smooth_accel

	# Motion energy (linear displacement rate + rotational angular momentum)
	var lin_energy: float = _dyn_accel.length()
	var rot_energy: float = _smooth_gyro.length() * 1.5
	var cur_energy: float = lin_energy + rot_energy
	_motion_energy = lerpf(_motion_energy, cur_energy, clampf(delta * 8.0, 0.0, 1.0))

	# Stillness tracking
	if _motion_energy < 0.08:
		_stillness_time += delta
	else:
		_stillness_time = 0.0

	# 2nd-order dynamic spring-damper inertia (mass momentum)
	var f_itrans := -INERTIA_K * _inertial_lag_trans - INERTIA_C * _inertial_lag_tvel - _dyn_accel * 0.003
	_inertial_lag_tvel += f_itrans * delta
	_inertial_lag_trans += _inertial_lag_tvel * delta
	_inertial_lag_trans.x = clampf(_inertial_lag_trans.x, -0.04, 0.04)
	_inertial_lag_trans.y = clampf(_inertial_lag_trans.y, -0.04, 0.04)
	_inertial_lag_trans.z = clampf(_inertial_lag_trans.z, -0.04, 0.04)

	var f_irot := -INERTIA_K * _inertial_lag_rot - INERTIA_C * _inertial_lag_rvel - _smooth_gyro * 0.08
	_inertial_lag_rvel += f_irot * delta
	_inertial_lag_rot += _inertial_lag_rvel * delta
	_inertial_lag_rot.x = clampf(_inertial_lag_rot.x, -0.35, 0.35)
	_inertial_lag_rot.y = clampf(_inertial_lag_rot.y, -0.45, 0.45)
	_inertial_lag_rot.z = clampf(_inertial_lag_rot.z, -0.35, 0.35)

	# Vestibulo-Ocular Reflex (VOR) counter-rotation
	_vor_yaw = lerpf(_vor_yaw, -_smooth_gyro.y * 0.18, clampf(delta * 14.0, 0.0, 1.0))
	_vor_pitch = lerpf(_vor_pitch, -_smooth_gyro.x * 0.16, clampf(delta * 14.0, 0.0, 1.0))
	_vor_roll = lerpf(_vor_roll, -_smooth_gyro.z * 0.12, clampf(delta * 14.0, 0.0, 1.0))

	# Flight attitude detection
	var g_norm := _smooth_gravity / GRAVITY_MSS
	var tilt_p := clampf(-g_norm.z, -1.0, 1.0)
	var is_flight: bool = (tilt_p > 0.45) or (_dyn_accel.length() > 2.5 and absf(g_norm.y) < 0.7)
	var target_flight: float = 1.0 if is_flight else 0.0
	_flight_weight = lerpf(_flight_weight, target_flight, clampf(delta * 3.5, 0.0, 1.0))

	# 3-Segment Centrifugal Whip Tail dynamics
	var target_tail_1 := -_smooth_gyro.y * 0.15 - g_norm.x * 0.10
	var target_tail_2 := -_smooth_gyro.y * 0.32 - g_norm.x * 0.18 - signf(_smooth_gyro.y) * minf(_smooth_gyro.y * _smooth_gyro.y * 0.06, 0.20)
	var target_tail_3 := -_smooth_gyro.y * 0.52 - g_norm.x * 0.25 - signf(_smooth_gyro.y) * minf(_smooth_gyro.y * _smooth_gyro.y * 0.12, 0.38)

	var f_tail_1 := -38.0 * (_tail_lag_1 - target_tail_1) - 7.5 * _tail_vel_1
	var f_tail_2 := -24.0 * (_tail_lag_2 - target_tail_2) - 5.0 * _tail_vel_2
	var f_tail_3 := -14.0 * (_tail_lag_3 - target_tail_3) - 3.2 * _tail_vel_3
	_tail_vel_1 += f_tail_1 * delta
	_tail_vel_2 += f_tail_2 * delta
	_tail_vel_3 += f_tail_3 * delta
	_tail_lag_1 += _tail_vel_1 * delta
	_tail_lag_2 += _tail_vel_2 * delta
	_tail_lag_3 += _tail_vel_3 * delta

	# Sensor-driven reflexes:
	if _has_sensors:
		var is_shock: bool = false
		if current_state == State.WALK:
			is_shock = (_jerk > 60.0 and lin_energy > 15.0) or lin_energy > 30.0
		else:
			is_shock = _jerk > 28.0 or lin_energy > 18.0

		if is_shock:
			# Sudden shock / tap: startle reflex!
			hesitate(clampf(_jerk / 35.0, 0.5, 1.0))
			apply_impulse(clampf(_jerk / 30.0, 0.3, 1.2))
			if current_state != State.ALERT:
				current_state = State.ALERT
		elif _stillness_time > 4.5 and current_state == State.WALK:
			current_state = State.IDLE
		elif _smooth_gravity.z > 7.5 and current_state != State.SLEEP:
			# Device placed face down: sleep / curl into ball reflex
			current_state = State.SLEEP
		elif _motion_energy > 0.45 and current_state == State.IDLE and _stillness_time < 0.2:
			# Sustained movement triggers walking / prowling gait
			current_state = State.WALK


## True when there is an accelerometer answering. A device without one (and a
## headless run) reads exactly Vector3.ZERO forever, which no real sensor does
## -- even face up and perfectly still it reads one g.
func accel_available() -> bool:
	return accel().length() > ACCEL_EPSILON


## Re-reads the one fact the stage depends on. Returns the stage it settled on.
func refresh_stage() -> Stage:
	var hatched: bool = (not stage_gate) or accel_available()
	var next: Stage = Stage.CREATURE if hatched else Stage.EGG
	if next == stage:
		return stage
	stage = next
	## An egg is not a half-drawn creature: it shows nothing and holds still.
	visible = hatched
	if not hatched:
		_lean = Vector2.ZERO
	return stage


## IT'S ALIVE BEFORE IT IS TAUGHT. The phone's own tilt leans the body and
## carries the gaze, so the first thing a person sees at launch is a creature
## answering their hand -- no reading, no skill, no prompt in between.
func _update_accel_lean(delta: float) -> void:
	var a: Vector3 = (_smooth_gravity if _smooth_gravity.length_squared() > 0.1 else accel()) / GRAVITY_MSS
	var follow: float = clampf(ACCEL_FOLLOW * delta, 0.0, 1.0)
	_lean = _lean.lerp(Vector2(clampf(a.x, -1.0, 1.0), clampf(a.z, -1.0, 1.0)), follow)
	if character_model == CharacterModel.DRAGON:
		# Hexy Dragon is grounded on its paws on the ground plane with contact shadow.
		# Root stays stable and upright in world space; all lean, bumps, gyro, and
		# inertial dynamics are expressed through internal suspension (legs, spine, neck, tail).
		rotation = Vector3.ZERO
		position = Vector3(0.0, 0.08, 0.0)
	else:
		rotation.z = -_lean.x * ACCEL_LEAN + _wobble_rot.z + _inertial_lag_rot.z
		rotation.x = _lean.y * ACCEL_LEAN + _wobble_rot.x + _inertial_lag_rot.x
		rotation.y = _wobble_rot.y + _inertial_lag_rot.y
		position = Vector3(0.0, 0.08, 0.0) + _wobble_trans + _inertial_lag_trans
	var mag_gaze_x: float = sin(_compass_heading) * 0.15 if _has_mag else 0.0
	look_target = Vector3(_lean.x * 0.6 - _smooth_gyro.y * 0.12 + _vor_yaw * 1.5 + mag_gaze_x, 0.2 + _lean.y * 0.3 - _smooth_gyro.x * 0.08 + _vor_pitch * 1.2, 1.5)


# --------------------------------------------------------------------------
# N12 section 4 -- wake -> hesitate
# --------------------------------------------------------------------------

# -- (rhythm) the mood layer and the moments ------------------------------------

## The six rhythm levels (the tick's rhythm.levels): the slow target.
func set_mood(levels: Variant) -> void:
	_mood_target = DragonMoodScript.targets(levels)
	if not _mood_on:
		_mood_on = true
		mood = _mood_target.duplicate()
		print("hexy proof: " + DragonMoodScript.proof(mood))


## A ring tick: its rhythm levels set the mood target; its moments (a friend
## in tune near, a forecast dip, a shared act going) play once each.
var _dip_end: int = -1
var _friend_was: bool = false

func rhythm_tick(tick: Variant) -> void:
	if not (tick is Dictionary):
		return
	var r: Variant = (tick as Dictionary).get("rhythm")
	if r is Dictionary:
		set_mood((r as Dictionary).get("levels"))
	var m: Dictionary = DragonMoodScript.moments(tick)
	var near: bool = float(m.friend) > 0.0
	if near and not _friend_was:
		friend_near(1.0)
		print("hexy proof: dragon_mood moment=friend")
	_friend_was = near
	if int(m.dip) >= 0 and int(m.dip) != _dip_end:
		_dip_end = int(m.dip)
		hesitate(0.8)
		print("hexy proof: dragon_mood moment=dip end=%d" % _dip_end)
	if float(m.bpm) > 0.0:
		shared_act(float(m.bpm), 2.0)


## A friend in tune came near: turn toward them and glow.
func friend_near(strength: float = 1.0) -> void:
	moment_turn = maxf(moment_turn, clampf(strength, 0.0, 1.0))


## The growth phase rose: a stretch.
func phase_up() -> void:
	moment_stretch = 1.0
	print("hexy proof: dragon_mood moment=stretch phase=%d" % dragon_phase)


## A shared act: move in time at `bpm` for `seconds`.
func shared_act(bpm: float, seconds: float = 8.0) -> void:
	if bpm > 0.0 and is_finite(bpm):
		_beat_bpm = clampf(bpm, 30.0, 200.0)
		_beat_left = maxf(seconds, 0.0)


## One frame of the slow layer: eases the mood, takes the last frame's offsets
## off the cells (the gait then lays its own pose), decays the moments.
func _mood_step(delta: float) -> Dictionary:
	if not _mood_on:
		return {}
	mood = DragonMoodScript.step(mood, _mood_target, delta)
	if _anim_time - _mood_logged_t > 600.0:
		_mood_logged_t = _anim_time
		print("hexy proof: " + DragonMoodScript.proof(mood))
	for c_name: Variant in _mood_prev:
		var cn: Node3D = dragon_cell_nodes.get(c_name)
		if cn != null:
			cn.basis = cn.basis * Basis.from_euler(_mood_prev[c_name]).inverse()
	_mood_prev.clear()
	moment_turn *= exp(-0.5 * delta)
	moment_stretch *= exp(-0.8 * delta)
	_beat_left = maxf(_beat_left - delta, 0.0)
	var p: Dictionary = DragonMoodScript.pose(mood)
	return p


## Lays the mood's offsets on the active cells after the gait, and the glow.
func _mood_apply(p: Dictionary) -> void:
	var act: int = _active_dragon_cluster()
	var beat: float = sin(_anim_time * TAU * _beat_bpm / 60.0) * 0.06 if _beat_left > 0.0 else 0.0
	for c_name: Variant in dragon_cell_nodes:
		if not _cluster_drawn(int(_dragon_cell_cluster.get(c_name, 99)), act):
			continue
		var role: String = String(_dragon_cell_roles.get(c_name, ""))
		var off := Vector3.ZERO
		if role == "head" or role == "neck":
			off.x = float(p.head) - moment_stretch * 0.18
		elif role.begins_with("tail_"):
			off.x = float(p.tail)
		elif role == "spine":
			off.x = -moment_stretch * 0.08
		elif role == "pelvis":
			off.z = beat
		if off == Vector3.ZERO:
			continue
		var cn: Node3D = dragon_cell_nodes[c_name]
		cn.basis = cn.basis * Basis.from_euler(off)
		_mood_prev[c_name] = off
	var glow: float = clampf(float(p.glow) + moment_turn * 0.3, 0.0, 1.0)
	if crystal_material != null and absf(glow - _mood_glow_set) > 0.01:
		_mood_glow_set = glow
		crystal_material.set_shader_parameter("rim", glow)


# -- (owner, RD legibility) home's read of the dragon, RD geometry only ------------

## Per role: the shell's scale (a uniform gap between neighbours, the head the
## largest, the tail shrinking to its tip) and its inner glow (brightest at the
## head, fading along the tail). Set once per shell: nothing per frame.
const LEGIBLE: Dictionary = {
	"head": [0.95, 1.0], "neck": [0.88, 0.8], "chest": [0.88, 0.65], "spine": [0.88, 0.55],
	"pelvis": [0.88, 0.45], "leg_l_1": [0.84, 0.4], "leg_r_1": [0.84, 0.4], "leg_l_2": [0.78, 0.32],
	"leg_r_2": [0.78, 0.32], "wing_l_1": [0.84, 0.4], "wing_r_1": [0.84, 0.4], "wing_l_2": [0.78, 0.3],
	"wing_r_2": [0.78, 0.3], "tail_1": [0.80, 0.3], "tail_2": [0.70, 0.2], "tail_3": [0.60, 0.12],
}
const LEGIBLE_GLOW: float = 1.6

func legible_home() -> void:
	if character_model != CharacterModel.DRAGON:
		return
	for c_name: Variant in shell_mesh_instances:
		var mi: Variant = shell_mesh_instances[c_name]
		if not (mi is MeshInstance3D):
			continue
		var r: Array = LEGIBLE.get(String(_dragon_cell_roles.get(c_name, "")), [0.88, 0.4])
		(mi as MeshInstance3D).scale = Vector3.ONE * float(r[0])
		(mi as MeshInstance3D).set_instance_shader_parameter("glow", float(r[1]) * LEGIBLE_GLOW)


## A brief pause and lean-back. Re-triggering while already hesitating keeps
## the stronger of the two; the state decays exponentially in `_process`.
func hesitate(strength: float = 1.0) -> void:
	hesitation = maxf(hesitation, clampf(strength, 0.0, 1.0))


## The creature's ear on the oracle: `oracle_cast` payloads with `wake: true`
## make it hesitate; every other cast leaves it be. Connect from app.gd.
func on_oracle_cast(result: Dictionary) -> void:
	if result.get("wake", false):
		hesitate(clampf(float(result.get("wake_strength", 1.0)), 0.0, 1.0))


## Layered over the accel lean (which owns rotation.x each frame): lean back,
## gaze lifts a little, then it all lets go.
func _update_hesitation(delta: float) -> void:
	if hesitation <= 0.0005:
		hesitation = 0.0
		return
	if character_model != CharacterModel.DRAGON:
		rotation.x -= hesitation * HESITATE_LEAN
	look_target.y += hesitation * 0.15
	hesitation *= exp(-HESITATE_DECAY * delta)
