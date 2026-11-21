extends Node3D

## The lóng on the stage: the glb in its Rhombic Dodecahedron (RD) configuration,
## blending Ancient Wisdom (Imperial Jade, Golden Bagua Armillary Pearl, I Ching
## 6-Line Yin/Yang polarity) with Modern Technology (3D Tensegrity Vector Equilibrium
## Brain inside the translucent RD cranium, dual-tone gold/cyan quantum facet shader,
## 3-filament spinal bus, and 60 Hz IMU-coupled 3D Yin-Yang Torus kinematics).
## Nothing allocated per frame.

const LungScript = preload("res://scripts/creature/lung.gd")
const LungWireScript = preload("res://scripts/creature/lung_wire.gd")
const SCENE: String = "res://assets/creature/hexy_lung.glb"
const EASE_S: float = 0.4

## Camera-aligned orthonormal basis in Lung local space (LUNG_FACE = 0.45 + 30 deg,
## DRAGON_YAW = 0.45, DRAGON_PITCH = 0.22): EX = screen right, EY = screen up, EZ = toward camera.
const EX := Vector3(0.866025, 0.0, 0.5)
const EY := Vector3(-0.109109, 0.975897, 0.188982)
const EZ := Vector3(-0.487949, 0.218230, 0.845154)
const TORUS_CENTER := Vector3(0.0, 0.76, 0.0)

const TORUS_ORDER: Array[String] = ["pearl_2", "seg6", "head_2", "seg5", "seg4", "seg3", "seg2", "seg1", "tail1", "tail2"]
const SPINE_CHAIN: Array[String] = ["head_2", "seg6", "seg5", "seg4", "seg3", "seg2", "seg1", "tail1", "tail2"]
const BONE_PARENT: Dictionary = {
	"pearl_2": "root", "seg6": "root", "head_2": "seg6", "seg5": "seg6",
	"seg4": "seg5", "seg3": "seg4", "seg2": "seg3", "seg1": "seg2",
	"tail1": "seg1", "tail2": "tail1",
}
const BONE_MESH: Dictionary = {
	"pearl_2": "pearl", "head_2": "head", "seg6": "seg6_yang", "seg5": "seg5_yang",
	"seg4": "seg4_yang", "seg3": "seg3_yang", "seg2": "seg2_yang", "seg1": "seg1_yang",
	"tail1": "tail", "tail2": "tail_wisp",
}
const WIRE_BONES: Array[String] = [
	"root", "pearl_2", "head_2", "seg6", "seg5", "seg4", "seg3", "seg2", "seg1",
	"tail1", "tail2", "eye.L", "eye.R",
	"whisker.L1", "whisker.L2", "whisker.L3", "whisker.R1", "whisker.R2", "whisker.R3",
]
const WHISKER_L_NAMES: Array[String] = ["whisker.L1", "whisker.L2", "whisker.L3"]
const WHISKER_R_NAMES: Array[String] = ["whisker.R1", "whisker.R2", "whisker.R3"]

## State-specific 3D Yin-Yang Torus morphologies:
const STATE_TORUS: Dictionary = {
	"float_idle": {"r": 0.92, "h": 0.46, "rz": 0.28, "beta": 0.08, "phi": 0.0, "coil": 0.0},
	"rise_active": {"r": 0.94, "h": 0.54, "rz": 0.32, "beta": 0.42, "phi": 0.8, "coil": 0.0},
	"listen": {"r": 0.86, "h": 0.42, "rz": 0.30, "beta": -0.05, "phi": -0.5, "coil": 0.0},
	"think": {"r": 0.90, "h": 0.50, "rz": 0.32, "beta": -0.38, "phi": 1.6, "coil": 0.0},
	"chase_pearl": {"r": 0.92, "h": 0.48, "rz": 0.30, "beta": 0.24, "phi": 1.1, "coil": 0.0},
	"friend_turn": {"r": 0.88, "h": 0.46, "rz": 0.32, "beta": 0.16, "phi": -0.8, "coil": 0.0},
	"happy": {"r": 0.90, "h": 0.50, "rz": 0.32, "beta": 0.28, "phi": 0.6, "coil": 0.0},
	"coil_rest": {"r": 0.62, "h": 0.62, "rz": 0.18, "beta": 0.0, "phi": 0.0, "coil": 1.0},
}

## Ancient Jade x Quantum Gold-Cyan Dihedral Facet Shader for the RD shells:
## Combines deep celadon-obsidian translucency with precision golden-cyan dihedral facet ridges.
const GLASS_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;
uniform vec4 shell_tint : source_color = vec4(0.05, 0.26, 0.38, 0.20);
uniform vec4 cyan_rim : source_color = vec4(0.32, 0.90, 1.0, 0.92);
uniform vec4 gold_ridge : source_color = vec4(0.98, 0.82, 0.32, 0.96);
varying float v_height;
void vertex() {
	v_height = VERTEX.y;
}
void fragment() {
	float ndv = abs(dot(NORMAL, VIEW));
	float fresnel = pow(clamp(1.0 - ndv, 0.0, 1.0), 2.2);
	vec3 dnx = dFdx(NORMAL);
	vec3 dny = dFdy(NORMAL);
	float ridge = clamp((length(dnx) + length(dny)) * 4.5, 0.0, 1.0);
	float crown_blend = clamp(v_height * 2.2 + 0.45, 0.0, 1.0);
	vec3 edge_col = mix(cyan_rim.rgb, gold_ridge.rgb, ridge * 0.55 + crown_blend * 0.28);
	float edge = max(fresnel * 0.88, ridge * 0.92);
	ALBEDO = mix(shell_tint.rgb, edge_col, edge);
	ALPHA = clamp(shell_tint.a + edge * 0.64, 0.0, 0.92);
}
"""

## High-Contrast Cyber-Jade & Golden Limbus Eye Shader (cull_disabled for double-sided face mesh):
const EYE_SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform vec3 eye_core : source_color = vec3(0.03, 0.22, 0.36);
uniform vec3 iris_glow : source_color = vec3(0.16, 0.88, 1.0);
uniform vec3 gold_acc : source_color = vec3(0.98, 0.84, 0.34);
varying vec2 v_face_xy;
void vertex() {
	v_face_xy = VERTEX.xy;
}
void fragment() {
	if (v_face_xy.y < 0.725) {
		ALBEDO = gold_acc;
	} else {
		float side_x = abs(v_face_xy.x) - 0.085;
		float rim_x = clamp(abs(side_x) / 0.044, 0.0, 1.0);
		vec3 col = mix(eye_core, iris_glow * 1.15, smoothstep(0.25, 0.82, rim_x));
		col = mix(col, gold_acc, smoothstep(0.78, 0.98, rim_x) * 0.65);
		ALBEDO = col;
	}
}
"""

var model: Node3D = null
var anim: AnimationPlayer = null
var face: MeshInstance3D = null
var phase: int = 5
var bits: int = 63
var moving_line: int = -1
var fresh_bits: int = 63
var clip: String = ""
var _base_clip: String = "float_idle"
var _parts: Dictionary = {}
var _keys: Dictionary = {}
## (lung_wire) the eased wires (lung_wire.gd instance) laid on each frame, after the
## AnimationPlayer (process_priority): bones on the Yin-Yang Torus, model pose, speed, emission.
var wire = null
var friend_glow: float = 0.0
var gaze_x: float = 0.0
var height: float = 1.0
var skel: Skeleton3D = null
var _bone: Dictionary = {}
var _bone_base: Dictionary = {}
var _bone_set: Dictionary = {}
var _bone_g_rest: Dictionary = {}
var _mesh_c_rest: Dictionary = {}
var _g_pose: Dictionary = {}
var _node_pos: Array[Vector3] = []
var _pearl_pos: Vector3 = TORUS_CENTER
var _glow_mats: Array[StandardMaterial3D] = []
var _glow_base: Array[float] = []
var _glow_last: float = -1.0
var _yang_mats: Array[StandardMaterial3D] = []
var _yin_mats: Array[StandardMaterial3D] = []
## Canonical Tensegrity Vector Equilibrium (VE / Cuboctahedron Jitterbug) Brain inside the RD Head:
## - 12 VE Vertices pointing at the 12 rhombic face centres of the outer Rhombic Dodecahedron (RD) head
## - 6 Floating Compression Struts across the 6 square faces (100% Hollow Void Core: NO struts cross (0,0,0)!)
## - 24 Tension Cords forming the 8 equilateral triangles + 6 squares of the Vector Equilibrium
const Members = preload("res://scripts/creature/members.gd")
const VE_A: float = 0.7071067811865475 # 1.0 / sqrt(2.0)
const VE_R: float = 0.205
const VE_EXT: float = 0.14
const VE_REST_VERTS: Array[Vector3] = [
	Vector3( VE_A,  VE_A, 0.0), # 0: (+X, +Y)
	Vector3( VE_A, -VE_A, 0.0), # 1: (+X, -Y)
	Vector3(-VE_A,  VE_A, 0.0), # 2: (-X, +Y)
	Vector3(-VE_A, -VE_A, 0.0), # 3: (-X, -Y)
	Vector3( VE_A, 0.0,  VE_A), # 4: (+X, +Z)
	Vector3( VE_A, 0.0, -VE_A), # 5: (+X, -Z)
	Vector3(-VE_A, 0.0,  VE_A), # 6: (-X, +Z)
	Vector3(-VE_A, 0.0, -VE_A), # 7: (-X, -Z)
	Vector3(0.0,  VE_A,  VE_A), # 8: (+Y, +Z)
	Vector3(0.0,  VE_A, -VE_A), # 9: (+Y, -Z)
	Vector3(0.0, -VE_A,  VE_A), # 10: (-Y, +Z)
	Vector3(0.0, -VE_A, -VE_A), # 11: (-Y, -Z)
]
const VE_STRUT_PAIRS: Array = [
	[4, 6],  # Line 0 (L1): +Z square diagonal (from (+A, 0, +A) to (-A, 0, +A))
	[5, 7],  # Line 1 (L2): -Z square diagonal (from (+A, 0, -A) to (-A, 0, -A))
	[0, 1],  # Line 2 (L3): +X square diagonal (from (+A, +A, 0) to (+A, -A, 0))
	[2, 3],  # Line 3 (L4): -X square diagonal (from (-A, +A, 0) to (-A, -A, 0))
	[8, 9],  # Line 4 (L5): +Y square diagonal (from (0, +A, +A) to (0, +A, -A))
	[10, 11] # Line 5 (L6): -Y square diagonal (from (0, -A, +A) to (0, -A, -A))
]
const VE_CORDS: Array = [
	[0, 4], [0, 5], [0, 8], [0, 9],
	[1, 4], [1, 5], [1, 10], [1, 11],
	[2, 6], [2, 7], [2, 8], [2, 9],
	[3, 6], [3, 7], [3, 10], [3, 11],
	[4, 8], [4, 10], [5, 9], [5, 11],
	[6, 8], [6, 10], [7, 9], [7, 11]
]
var _head_ve: Node3D = null
var _head_struts: Array[MeshInstance3D] = []
var _head_strut_mats: Array[StandardMaterial3D] = []
var _head_cords: Array[MeshInstance3D] = []
var _head_cord_mats: Array[StandardMaterial3D] = []
var _head_tips: Array[MeshInstance3D] = []
var _head_ve_pts: Array[Vector3] = []
## Armillary / Bagua Astrolabe Rings on the Sacred Pearl:
var _pearl_ve: MeshInstance3D = null
## Four Articulated RD Dragon Limbs with 4-Talon Golden Claws (FL, FR on seg5; BL, BR on seg2):
var _limb_roots: Array[Node3D] = []
var _limb_elbows: Array[Node3D] = []
var _limb_paws: Array[Node3D] = []
var _meridian_mi: MeshInstance3D = null
var _meridian_mesh: ImmediateMesh = null
var _glass_mat: ShaderMaterial = null
var _eye_mat: ShaderMaterial = null
var _torus_r: float = 0.92
var _torus_h: float = 0.46
var _torus_rz: float = 0.28
var _torus_beta: float = 0.08
var _torus_phi: float = 0.0
var _torus_coil: float = 0.0
var _torus_ds: float = 0.785398
var _local_phase: float = 0.0


func _init() -> void:
	name = "Lung"
	_node_pos.resize(SPINE_CHAIN.size())
	for k in range(SPINE_CHAIN.size()):
		_node_pos[k] = TORUS_CENTER
	var ps: PackedScene = load(SCENE) as PackedScene
	if ps == null:
		return
	model = ps.instantiate() as Node3D
	add_child(model)
	for n: Node in model.find_children("*", "MeshInstance3D", true, false):
		_parts[String(n.name)] = n
	face = _parts.get("face")
	if face != null and face.mesh != null:
		for k in range(face.mesh.get_blend_shape_count()):
			_keys[String(face.mesh.get_blend_shape_name(k))] = k
	for a: Node in model.find_children("*", "AnimationPlayer", true, false):
		anim = a
		break
	if anim != null:
		anim.animation_finished.connect(_on_finished)
	for k: Node in model.find_children("*", "Skeleton3D", true, false):
		skel = k
		break
	if skel != null:
		for b: String in WIRE_BONES:
			var i: int = skel.find_bone(b)
			if i >= 0:
				_bone[b] = i
				_bone_g_rest[b] = skel.get_bone_global_rest(i)
		for b: String in TORUS_ORDER:
			if _bone.has(b) and _parts.has(BONE_MESH[b]):
				var mi: Node3D = _parts[BONE_MESH[b]] as Node3D
				var m_rest: Transform3D = (_bone_g_rest[b] as Transform3D) * mi.transform
				_mesh_c_rest[b] = m_rest.origin
	_rd_shells()
	_setup_materials()
	_build_head_ve_and_astrolabe()
	_build_dragon_limbs()
	var box: AABB = AABB()
	var first: bool = true
	for n: MeshInstance3D in _parts.values():
		var bb: AABB = n.get_aabb()
		box = bb if first else box.merge(bb)
		first = false
		if n.mesh == null:
			continue
		for si in range(n.mesh.get_surface_count()):
			var m: Material = n.get_active_material(si)
			if m is StandardMaterial3D and (m as StandardMaterial3D).emission_enabled and not _glow_mats.has(m):
				_glow_mats.append(m)
				_glow_base.append((m as StandardMaterial3D).emission_energy_multiplier)
	height = maxf(box.get_longest_axis_size(), 0.001)
	process_priority = 100
	apply()


## (b173, owner: "hexy has the RD as head and body") the brain's activity 0..1 (wire glow).
var brain_glow: float = 0.0


## (b173) THE RHOMBIC DODECAHEDRON: 14 vertices (the cube's 8 at (+-1,+-1,+-1), the
## octahedron's 6 at +-2 on an axis) and 12 rhombic faces, one per normal (+-1,+-1,0)
## and its permutations. Each face: {n, quad: [octa a, cube, octa b, cube]} at half-extent 1.
static func rd_faces() -> Array:
	var out: Array = []
	for ax: Array in [[0, 1, 2], [0, 2, 1], [1, 2, 0]]:
		for sa: float in [-1.0, 1.0]:
			for sb: float in [-1.0, 1.0]:
				var n := Vector3.ZERO
				n[ax[0]] = sa
				n[ax[1]] = sb
				var oa := Vector3.ZERO
				oa[ax[0]] = 2.0 * sa
				var ob := Vector3.ZERO
				ob[ax[1]] = 2.0 * sb
				var c1: Vector3 = n
				c1[ax[2]] = 1.0
				var c2: Vector3 = n
				c2[ax[2]] = -1.0
				out.append({"n": n.normalized(), "quad": [oa * 0.5, c1 * 0.5, ob * 0.5, c2 * 0.5]})
	return out


## (b173) One RD surface's arrays fitted to the box `box` (scaled by `k` about its centre):
## yang = 12 solid rhombic plates (two triangles each); yin = each rhombus split along its short
## diagonal (cube to cube) into two triangles drawn apart, a gap down the middle.
static func rd_arrays(box: AABB, k: float, yin: bool) -> Array:
	var c: Vector3 = box.get_center()
	var h: Vector3 = box.size * 0.5 * k
	var vs := PackedVector3Array()
	var ns := PackedVector3Array()
	for f: Dictionary in rd_faces():
		var q: Array = f["quad"]
		var n: Vector3 = f["n"]
		var tris: Array = [[q[0], q[1], q[3]], [q[2], q[3], q[1]]]
		for t: Array in tris:
			var g: Vector3 = (t[0] + t[1] + t[2]) / 3.0
			var pts: Array = []
			for v: Vector3 in t:
				pts.append(g + (v - g) * 0.86 if yin else v)
			var a: Vector3 = pts[0] * h + c
			var b: Vector3 = pts[1] * h + c
			var d: Vector3 = pts[2] * h + c
			var wn: Vector3 = (n / h.max(Vector3.ONE * 0.0001)).normalized()
			# Godot's front faces wind clockwise seen from outside
			if (b - a).cross(d - a).dot(wn) > 0.0:
				var tmp: Vector3 = b
				b = d
				d = tmp
			for v2: Vector3 in [a, b, d]:
				vs.append(v2)
				ns.append(wn)
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = vs
	arr[Mesh.ARRAY_NORMAL] = ns
	return arr


## (b173) The distinct face planes of a mesh surface (12 for an RD shell).
static func face_count(mesh: Mesh, surface: int = 0) -> int:
	if mesh == null or surface >= mesh.get_surface_count():
		return 0
	var a: Array = mesh.surface_get_arrays(surface)
	var vs: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: Array[Vector3] = []
	for i in range(0, vs.size() - 2, 3):
		var n: Vector3 = (vs[i + 1] - vs[i]).cross(vs[i + 2] - vs[i]).normalized()
		var seen: bool = false
		for m: Vector3 in normals:
			if m.distance_to(n) < 0.01:
				seen = true
				break
		if not seen:
			normals.append(n)
	return normals.size()


## (b173, owner) the head and every segment's glb hex prisms become RD shells built here,
## each on its own bone attachment: surface 0 the shell, surface 1 (when the glb has one) the
## core at 0.55; the yang form solid plates, the yin form split faces at the yang's size.
const RD_CORE: float = 0.55
func _rd_shells() -> void:
	var names: Array[String] = ["head", "tail"]
	for k in range(1, 7):
		names.append("seg%d_yang" % k)
		names.append("seg%d_yin" % k)
	for nm: String in names:
		var mi: MeshInstance3D = _parts.get(nm)
		if mi == null or mi.mesh == null:
			continue
		var yin: bool = nm.ends_with("_yin")
		var box: AABB = mi.get_aabb()
		if yin:
			var twin: MeshInstance3D = _parts.get(nm.replace("_yin", "_yang"))
			if twin != null and twin.mesh != null:
				box = twin.get_aabb()
		var rd := ArrayMesh.new()
		for si in range(mi.mesh.get_surface_count()):
			rd.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, rd_arrays(box, 1.0 if si == 0 else RD_CORE, yin))
			rd.surface_set_material(si, mi.mesh.surface_get_material(si))
		mi.mesh = rd
		mi.set_meta("rd", true)


func _setup_materials() -> void:
	# 1. Ancient Jade x Quantum Gold-Cyan Dihedral Facet Shader on all RD shells
	var g_sh := Shader.new()
	g_sh.code = GLASS_SHADER_CODE
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = g_sh
	for n_name: String in _parts:
		if n_name == "head" or n_name == "face" or n_name == "pearl" or n_name == "whiskers" or n_name == "tail_wisp":
			continue
		var mi: MeshInstance3D = _parts[n_name]
		if mi != null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
			mi.set_surface_override_material(0, _glass_mat)

	# 2. Keep the Head's outer Rhombic Dodecahedron (RD) shell (surface 0) intact so Hexy has
	#    RD for BOTH Head and Body, and strip surface 1 (the old solid white RD core inside the head)
	#    so ONLY the hollow-core Tensegrity Vector Equilibrium (VE) Brain lives inside the RD Head!
	var head_mi: MeshInstance3D = _parts.get("head")
	if head_mi != null and head_mi.mesh != null and head_mi.mesh.get_surface_count() > 0:
		if head_mi.mesh is ArrayMesh and head_mi.mesh.get_surface_count() > 1:
			var rd_head_shell := ArrayMesh.new()
			rd_head_shell.add_surface_from_arrays(
				Mesh.PRIMITIVE_TRIANGLES,
				(head_mi.mesh as ArrayMesh).surface_get_arrays(0)
			)
			head_mi.mesh = rd_head_shell
		var head_glass := ShaderMaterial.new()
		head_glass.shader = g_sh
		head_glass.set_shader_parameter("shell_tint", Color(0.03, 0.14, 0.24, 0.08))
		head_glass.set_shader_parameter("cyan_rim", Color(0.38, 0.94, 1.0, 0.88))
		head_glass.set_shader_parameter("gold_ridge", Color(1.0, 0.86, 0.34, 0.94))
		head_mi.set_surface_override_material(0, head_glass)

	# 3. High-Contrast Luminous Iris Ring + Deep Pupil Shader on HexyEye (face surface 0)
	if face != null and face.mesh != null and face.mesh.get_surface_count() > 0:
		var e_sh := Shader.new()
		e_sh.code = EYE_SHADER_CODE
		_eye_mat = ShaderMaterial.new()
		_eye_mat.shader = e_sh
		face.set_surface_override_material(0, _eye_mat)

	# 4. Golden-Jade Sacred Pearl core
	var pearl_mi: MeshInstance3D = _parts.get("pearl")
	if pearl_mi != null and pearl_mi.mesh != null and pearl_mi.mesh.get_surface_count() > 0:
		var pmat: Material = pearl_mi.get_active_material(0)
		if pmat is StandardMaterial3D:
			var pm: StandardMaterial3D = (pmat as StandardMaterial3D).duplicate() as StandardMaterial3D
			pm.albedo_color = Color(1.0, 0.95, 0.76)
			pm.emission = Color(0.98, 0.80, 0.30)
			pm.emission_energy_multiplier = 2.0
			pearl_mi.set_surface_override_material(0, pm)

	# 5. Pure RD Segment Cores (seg1..seg6): Celadon-Cyan Yang diamonds vs Sapphire-Jade Yin twin crystals
	_yang_mats.clear()
	_yin_mats.clear()
	for idx in range(1, 7):
		var yang_mi: MeshInstance3D = _parts.get("seg%d_yang" % idx)
		var yin_mi: MeshInstance3D = _parts.get("seg%d_yin" % idx)
		if yang_mi != null and yang_mi.mesh != null and yang_mi.mesh.get_surface_count() > 1:
			var base_m: StandardMaterial3D = yang_mi.get_active_material(1) as StandardMaterial3D
			if base_m != null:
				var ym: StandardMaterial3D = base_m.duplicate() as StandardMaterial3D
				ym.albedo_color = Color(0.20, 0.94, 0.98)
				ym.emission = Color(0.14, 0.86, 0.96)
				ym.emission_energy_multiplier = 1.40
				yang_mi.set_surface_override_material(1, ym)
				_yang_mats.append(ym)
		if yin_mi != null and yin_mi.mesh != null and yin_mi.mesh.get_surface_count() > 1:
			var base_n: StandardMaterial3D = yin_mi.get_active_material(1) as StandardMaterial3D
			if base_n != null:
				var nm: StandardMaterial3D = base_n.duplicate() as StandardMaterial3D
				nm.albedo_color = Color(0.26, 0.58, 1.0)
				nm.emission = Color(0.20, 0.50, 0.98)
				nm.emission_energy_multiplier = 1.25
				yin_mi.set_surface_override_material(1, nm)
				_yin_mats.append(nm)


## Builds the canonical 3D Tensegrity Vector Equilibrium (VE / Cuboctahedron Jitterbug) Brain
## INSIDE Hexy's Rhombic Dodecahedron (RD) Head shell:
## - 12 tips at the 12 face centres of the outer RD head shell
## - 6 non-intersecting compression struts across the 6 square faces (100% hollow void core: no strut crosses (0,0,0)!)
## - 24 cylindrical tension cords forming the 8 equilateral triangles + 6 squares of the VE
func _build_head_ve_and_astrolabe() -> void:
	_head_ve = Node3D.new()
	_head_ve.name = "HeadTensegrityVE"
	_head_ve.position = Vector3.ZERO
	var head_mi: MeshInstance3D = _parts.get("head")
	if head_mi != null:
		head_mi.add_child(_head_ve)
	else:
		model.add_child(_head_ve)

	# 1. Twelve Cyan/Gold Neural Synapse Tips at the 12 VE Vertices (pointing at the 12 RD face centres)
	_head_tips.clear()
	_head_ve_pts.resize(12)
	var tip_mat: StandardMaterial3D = Members.material(Color(0.22, 0.92, 1.0))
	for i in range(12):
		var p0: Vector3 = VE_REST_VERTS[i] * VE_R
		_head_ve_pts[i] = p0
		var tip: MeshInstance3D = Members.tip(_head_ve, "VETip_%d" % i, p0, 0.017, tip_mat.duplicate())
		_head_tips.append(tip)

	# 2. Six Floating Tensegrity Compression Struts across the 6 Square Faces (VE_STRUT_PAIRS)
	#    Each strut sits at distance VE_A * VE_R from (0,0,0), leaving a 100% hollow void core!
	_head_struts.clear()
	_head_strut_mats.clear()
	for i in range(6):
		var sm: StandardMaterial3D = Members.material(Color(0.96, 0.76, 0.22))
		var rod: MeshInstance3D = Members.rod(_head_ve, "VEStrut_%d" % (i + 1), 0.012, sm)
		var a: int = VE_STRUT_PAIRS[i][0]
		var b: int = VE_STRUT_PAIRS[i][1]
		Members.endpoints(rod, _head_ve_pts[a], _head_ve_pts[b])
		_head_struts.append(rod)
		_head_strut_mats.append(sm)

	# 3. Twenty-Four 3D Cylindrical Tension Cords of the Vector Equilibrium (8 triangles + 6 squares)
	_head_cords.clear()
	_head_cord_mats.clear()
	for c in range(VE_CORDS.size()):
		var cm: StandardMaterial3D = Members.material(Color(0.22, 0.88, 1.0, 0.85))
		cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var c_rod: MeshInstance3D = Members.rod(_head_ve, "VECord_%d" % c, 0.0038, cm)
		var ca: int = VE_CORDS[c][0]
		var cb: int = VE_CORDS[c][1]
		Members.endpoints(c_rod, _head_ve_pts[ca], _head_ve_pts[cb])
		_head_cords.append(c_rod)
		_head_cord_mats.append(cm)

	_update_head_ve_geometry(0.0, "float_idle")

	# 4. Ancient Bagua Armillary / Astrolabe Rings around the Sacred Pearl
	var cord_mat := StandardMaterial3D.new()
	cord_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cord_mat.vertex_color_use_as_albedo = true
	cord_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var st_pearl := SurfaceTool.new()
	st_pearl.begin(Mesh.PRIMITIVE_LINES)
	for ring_idx in range(3):
		var col: Color = Color(1.0, 0.84, 0.32, 0.90) if ring_idx < 2 else Color(0.35, 0.92, 1.0, 0.80)
		var segs: int = 8 if ring_idx == 0 else 12
		var rad: float = 0.088 + float(ring_idx) * 0.012
		for s in range(segs):
			var a0: float = float(s) * TAU / float(segs)
			var a1: float = float(s + 1) * TAU / float(segs)
			var p0: Vector3
			var p1: Vector3
			if ring_idx == 0:
				p0 = Vector3(cos(a0) * rad, sin(a0) * rad, 0.0)
				p1 = Vector3(cos(a1) * rad, sin(a1) * rad, 0.0)
			elif ring_idx == 1:
				p0 = Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
				p1 = Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
			else:
				p0 = Vector3(0.0, cos(a0) * rad, sin(a0) * rad)
				p1 = Vector3(0.0, cos(a1) * rad, sin(a1) * rad)
			st_pearl.set_color(col)
			st_pearl.add_vertex(p0)
			st_pearl.add_vertex(p1)
	var astrolabe_mesh: ArrayMesh = st_pearl.commit()
	astrolabe_mesh.surface_set_material(0, cord_mat)
	var pearl_mi: MeshInstance3D = _parts.get("pearl")
	if pearl_mi != null:
		_pearl_ve = MeshInstance3D.new()
		_pearl_ve.name = "PearlAstrolabe"
		_pearl_ve.mesh = astrolabe_mesh
		pearl_mi.add_child(_pearl_ve)

	# 5. Ancient Gold x Quantum Cyan Spinal Bus & Head-to-Pearl Neural Tether
	_meridian_mesh = ImmediateMesh.new()
	_meridian_mi = MeshInstance3D.new()
	_meridian_mi.name = "YinYangMeridian"
	_meridian_mi.mesh = _meridian_mesh
	var m_mat := StandardMaterial3D.new()
	m_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m_mat.vertex_color_use_as_albedo = true
	m_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_meridian_mi.material_override = m_mat
	if skel != null:
		skel.add_child(_meridian_mi)
	else:
		model.add_child(_meridian_mi)


## Updates the 12 tips, 6 non-intersecting square-face struts, and 24 tension cords of the
## Tensegrity Vector Equilibrium (VE / Cuboctahedron Jitterbug) Brain inside Hexy's RD Head.
func _update_head_ve_geometry(flow_s: float, st_key: String) -> void:
	if _head_ve == null or _head_struts.size() < 6 or _head_tips.size() < 12:
		return
	# (b173) the brain breathes with the wires' activity (the fly brain's glow, the skill lit)
	var breath: float = 0.025 * (1.0 + 1.5 * brain_glow) * sin(flow_s * 2.4)
	var ext: float = VE_EXT + breath
	var fold: float = 0.035 * sin(flow_s * 1.5) + (0.16 if st_key == "coil_rest" else 0.0)
	_head_ve_pts.resize(12)
	for i in range(6):
		var a: int = VE_STRUT_PAIRS[i][0]
		var b: int = VE_STRUT_PAIRS[i][1]
		var centre: Vector3 = (VE_REST_VERTS[a] + VE_REST_VERTS[b]) * 0.5
		var dir: Vector3 = (VE_REST_VERTS[b] - VE_REST_VERTS[a]).normalized()
		var base_len: float = VE_REST_VERTS[a].distance_to(VE_REST_VERTS[b])
		var is_fed: bool = ((fresh_bits >> i) & 1) == 1
		var is_yang: bool = ((bits >> i) & 1) == 1
		var delta_len: float = 0.0 if not is_fed else (ext if is_yang else -ext)
		var half: float = (base_len + delta_len) * VE_R * 0.5
		var axis: Vector3 = centre.normalized() if centre.length_squared() > 0.001 else Vector3.UP
		var turned: Vector3 = dir.rotated(axis, fold * PI * 0.25) if fold != 0.0 else dir
		_head_ve_pts[a] = centre * VE_R - turned * half
		_head_ve_pts[b] = centre * VE_R + turned * half

	for k in range(12):
		_head_tips[k].position = _head_ve_pts[k]

	var pulse_mov: float = 0.5 + 0.5 * sin(flow_s * 8.0)
	for i in range(6):
		var a: int = VE_STRUT_PAIRS[i][0]
		var b: int = VE_STRUT_PAIRS[i][1]
		Members.endpoints(_head_struts[i], _head_ve_pts[a], _head_ve_pts[b])
		var is_mov: bool = (moving_line == i)
		var is_fed: bool = ((fresh_bits >> i) & 1) == 1
		var is_yang: bool = ((bits >> i) & 1) == 1
		var sm: StandardMaterial3D = _head_strut_mats[i]
		if not is_fed:
			sm.albedo_color = Color(0.42, 0.50, 0.58)
		elif is_mov:
			sm.albedo_color = Color(1.0, 0.94, 0.28).lerp(Color.WHITE, pulse_mov * 0.55)
		elif is_yang:
			sm.albedo_color = Color(0.96, 0.76, 0.22)
		else:
			sm.albedo_color = Color(0.20, 0.68, 0.96)

	var cord_base := Color(0.22, 0.88, 1.0, 0.84)
	var cord_stretch := Color(1.0, 0.28, 0.75, 0.95)
	var cord_mov := Color(1.0, 0.95, 0.35, 0.98)
	for c in range(_head_cords.size()):
		var ca: int = VE_CORDS[c][0]
		var cb: int = VE_CORDS[c][1]
		var pa: Vector3 = _head_ve_pts[ca]
		var pb: Vector3 = _head_ve_pts[cb]
		Members.endpoints(_head_cords[c], pa, pb)
		var strain: float = clampf((pa.distance_to(pb) - VE_R) / (0.25 * VE_R), 0.0, 1.0)
		var col: Color = cord_base.lerp(cord_stretch, strain)
		if moving_line >= 0 and moving_line < 6:
			var m_pair: Array = VE_STRUT_PAIRS[moving_line]
			if ca == m_pair[0] or ca == m_pair[1] or cb == m_pair[0] or cb == m_pair[1]:
				col = col.lerp(cord_mov, 0.72)
		_head_cord_mats[c].albedo_color = col


## Helper: builds a flat-shaded faceted Rhombic-Octahedral crystal limb segment mesh along -Y (0 .. -seg_len).
func _make_rd_limb_mesh(seg_len: float, r_w: float) -> ArrayMesh:
	var rings_y: Array[float] = [0.0, -0.22 * seg_len, -0.52 * seg_len, -0.80 * seg_len, -seg_len]
	var rings_r: Array[float] = [r_w * 0.35, r_w * 0.95, r_w * 1.18, r_w * 0.85, r_w * 0.32]
	var rings_rot: Array[float] = [0.0, 0.0, PI * 0.166667, 0.0, PI * 0.166667]
	var sides: int = 6
	var ring_pts: Array = []
	for r_idx in range(rings_y.size()):
		var pts: Array[Vector3] = []
		var y: float = rings_y[r_idx]
		var rad: float = rings_r[r_idx]
		var rot0: float = rings_rot[r_idx]
		for s in range(sides):
			var a: float = rot0 + float(s) * TAU / float(sides)
			pts.append(Vector3(cos(a) * rad, y, sin(a) * rad * 1.12))
		ring_pts.append(pts)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r_idx in range(rings_y.size() - 1):
		var cur_r: Array[Vector3] = ring_pts[r_idx]
		var nxt_r: Array[Vector3] = ring_pts[r_idx + 1]
		for s in range(sides):
			var s_next: int = (s + 1) % sides
			var v00: Vector3 = cur_r[s]
			var v01: Vector3 = cur_r[s_next]
			var v10: Vector3 = nxt_r[s]
			var v11: Vector3 = nxt_r[s_next]
			var n1: Vector3 = (v10 - v00).cross(v01 - v00).normalized()
			st.set_normal(n1)
			st.add_vertex(v00)
			st.add_vertex(v10)
			st.add_vertex(v01)
			var n2: Vector3 = (v10 - v01).cross(v11 - v01).normalized()
			st.set_normal(n2)
			st.add_vertex(v01)
			st.add_vertex(v10)
			st.add_vertex(v11)
	return st.commit()


## Helper: builds a curved 4-sided pyramid dragon talon mesh starting at (0,0,0) and hooking forward/down.
func _make_talon_mesh(t_len: float, r_base: float, curve_down: float) -> ArrayMesh:
	var p0 := Vector3.ZERO
	var p1 := Vector3(0.0, -curve_down * 0.25, t_len * 0.48)
	var p2 := Vector3(0.0, -curve_down, t_len)
	var dirs: Array[Vector3] = [
		Vector3(0.0, r_base, 0.0),
		Vector3(r_base * 0.85, 0.0, 0.0),
		Vector3(0.0, -r_base * 0.75, 0.0),
		Vector3(-r_base * 0.85, 0.0, 0.0),
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(4):
		var ni: int = (i + 1) % 4
		var b0: Vector3 = p0 + dirs[i]
		var b1: Vector3 = p0 + dirs[ni]
		var m0: Vector3 = p1 + dirs[i] * 0.55
		var m1: Vector3 = p1 + dirs[ni] * 0.55
		var n_prox: Vector3 = (m0 - b0).cross(b1 - b0).normalized()
		st.set_normal(n_prox)
		st.add_vertex(b0)
		st.add_vertex(m0)
		st.add_vertex(b1)
		st.set_normal(n_prox)
		st.add_vertex(b1)
		st.add_vertex(m0)
		st.add_vertex(m1)
		var n_dist: Vector3 = (p2 - m0).cross(m1 - m0).normalized()
		st.set_normal(n_dist)
		st.add_vertex(m0)
		st.add_vertex(p2)
		st.add_vertex(m1)
	return st.commit()


## Builds the 4 Articulated RD Dragon Limbs (Upper Limb + Elbow Spur + Forearm + Paw with 4 Curved
## Imperial Golden Talons) attached to clawFL, clawFR (seg5) and clawBL, clawBR (seg2).
func _build_dragon_limbs() -> void:
	_limb_roots.clear()
	_limb_elbows.clear()
	_limb_paws.clear()

	var upper_mesh: ArrayMesh = _make_rd_limb_mesh(0.165, 0.046)
	var lower_mesh: ArrayMesh = _make_rd_limb_mesh(0.155, 0.038)
	var spur_mesh: ArrayMesh = _make_talon_mesh(0.095, 0.022, 0.025)
	var talon_main_mesh: ArrayMesh = _make_talon_mesh(0.115, 0.017, 0.055)
	var talon_dew_mesh: ArrayMesh = _make_talon_mesh(0.075, 0.014, 0.040)

	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.albedo_color = Color(0.20, 0.92, 0.98)

	var gold_mat := StandardMaterial3D.new()
	gold_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gold_mat.albedo_color = Color(1.0, 0.85, 0.30)

	var joint_sphere := SphereMesh.new()
	joint_sphere.radius = 0.024
	joint_sphere.height = 0.048
	joint_sphere.radial_segments = 8
	joint_sphere.rings = 4

	var specs: Array = [
		{"part": "clawFL", "side": 1.0, "fore": true},
		{"part": "clawFR", "side": -1.0, "fore": true},
		{"part": "clawBL", "side": 1.0, "fore": false},
		{"part": "clawBR", "side": -1.0, "fore": false},
	]

	for sp: Dictionary in specs:
		var anchor: MeshInstance3D = _parts.get(String(sp["part"]))
		if anchor == null:
			continue
		var side: float = float(sp["side"])
		var is_fore: bool = bool(sp["fore"])

		# 1. Shoulder / Hip Root Pivot
		var root_piv := Node3D.new()
		root_piv.name = "DragonLimbRoot"
		root_piv.position = Vector3(side * 0.04, -0.02, 0.0)
		root_piv.rotation = Vector3(0.22 if is_fore else -0.15, 0.0, side * 0.52)
		anchor.add_child(root_piv)
		_limb_roots.append(root_piv)

		var shoulder_hub := MeshInstance3D.new()
		shoulder_hub.mesh = joint_sphere
		shoulder_hub.material_override = gold_mat
		root_piv.add_child(shoulder_hub)

		# 2. Upper RD Limb Segment (Outer Jade-Quantum RD Shell + Inner Cyan Crystal Core)
		var upper_shell := MeshInstance3D.new()
		upper_shell.mesh = upper_mesh
		upper_shell.material_override = _glass_mat
		root_piv.add_child(upper_shell)

		var upper_core := MeshInstance3D.new()
		upper_core.mesh = upper_mesh
		upper_core.material_override = core_mat
		upper_core.scale = Vector3(0.55, 0.78, 0.55)
		upper_core.position = Vector3(0.0, -0.018, 0.0)
		root_piv.add_child(upper_core)

		# 3. Elbow / Knee Pivot + Golden Tensegrity Hub + Swept-Back Crystal Fin Spur
		var elbow_piv := Node3D.new()
		elbow_piv.name = "DragonElbow"
		elbow_piv.position = Vector3(0.0, -0.165, 0.0)
		elbow_piv.rotation = Vector3(-0.58 if is_fore else -0.45, side * 0.15, -side * 0.24)
		root_piv.add_child(elbow_piv)
		_limb_elbows.append(elbow_piv)

		var elbow_hub := MeshInstance3D.new()
		elbow_hub.mesh = joint_sphere
		elbow_hub.material_override = gold_mat
		elbow_hub.scale = Vector3.ONE * 0.85
		elbow_piv.add_child(elbow_hub)

		var spur_mi := MeshInstance3D.new()
		spur_mi.mesh = spur_mesh
		spur_mi.material_override = _glass_mat
		spur_mi.rotation = Vector3(0.25, PI, 0.0)
		elbow_piv.add_child(spur_mi)

		# 4. Forearm / Shin RD Limb Segment (Outer Jade-Quantum RD Shell + Inner Cyan Core)
		var lower_shell := MeshInstance3D.new()
		lower_shell.mesh = lower_mesh
		lower_shell.material_override = _glass_mat
		elbow_piv.add_child(lower_shell)

		var lower_core := MeshInstance3D.new()
		lower_core.mesh = lower_mesh
		lower_core.material_override = core_mat
		lower_core.scale = Vector3(0.52, 0.76, 0.52)
		lower_core.position = Vector3(0.0, -0.016, 0.0)
		elbow_piv.add_child(lower_core)

		# 5. Wrist / Paw Pivot + 4 Curved Imperial Golden-Jade Dragon Talons (3 Forward + 1 Dewclaw)
		var paw_piv := Node3D.new()
		paw_piv.name = "DragonPaw"
		paw_piv.position = Vector3(0.0, -0.155, 0.0)
		paw_piv.rotation = Vector3(0.35, 0.0, 0.0)
		elbow_piv.add_child(paw_piv)
		_limb_paws.append(paw_piv)

		var paw_hub := MeshInstance3D.new()
		paw_hub.mesh = joint_sphere
		paw_hub.material_override = gold_mat
		paw_hub.scale = Vector3(1.1, 0.75, 1.1)
		paw_piv.add_child(paw_hub)

		var toe_yaws: Array[float] = [-0.48, 0.0, 0.48]
		for t_idx in range(3):
			var ty: float = toe_yaws[t_idx]
			var talon := MeshInstance3D.new()
			talon.name = "Talon_%d" % t_idx
			talon.mesh = talon_main_mesh
			talon.material_override = gold_mat
			talon.position = Vector3(sin(ty) * 0.022, -0.008, cos(ty) * 0.018)
			talon.rotation = Vector3(0.12, ty, 0.0)
			paw_piv.add_child(talon)

		var dewclaw := MeshInstance3D.new()
		dewclaw.name = "Dewclaw"
		dewclaw.mesh = talon_dew_mesh
		dewclaw.material_override = gold_mat
		dewclaw.position = Vector3(-side * 0.018, -0.005, -0.018)
		dewclaw.rotation = Vector3(0.20, PI - side * 0.35, 0.0)
		paw_piv.add_child(dewclaw)


## Shows the phase's parts, each segment in its line's form; every _yin hidden
## unless its line is yin, updates the Head VE Brain struts, and positions the skeleton on the Yin-Yang Torus.
func apply() -> void:
	var on: PackedStringArray = LungScript.visible_nodes(phase, bits)
	for n: String in _parts:
		(_parts[n] as Node3D).visible = on.has(n)
	if _head_ve != null:
		_head_ve.visible = phase >= 1
	_apply_moving_tint()
	_apply_torus_pose(true)


## (b175) the growth phase is kept but the body is always the full seven-part form (phase 5's
## pose); growth is drawn as size by the cube view.
var growth: int = 5
func set_phase(p: int) -> void:
	growth = clampi(p, 0, 5)
	if phase != 5:
		phase = 5
		apply()


func set_bits(b: int) -> void:
	if b != bits:
		bits = b
		apply()


func set_moving(k: int) -> void:
	if k != moving_line:
		moving_line = k
		_apply_moving_tint()


func set_fresh(mask: int) -> void:
	if mask != fresh_bits:
		fresh_bits = mask
		_apply_moving_tint()


func _apply_moving_tint() -> void:
	# 1. Update the 6 RD body segments (seg1..seg6)
	for i in range(mini(_yang_mats.size(), 6)):
		var is_mov: bool = (moving_line == i)
		var is_fed: bool = ((fresh_bits >> i) & 1) == 1
		var ym: StandardMaterial3D = _yang_mats[i]
		if is_mov:
			ym.albedo_color = Color(1.0, 0.86, 0.30)
			ym.emission = Color(1.0, 0.78, 0.18)
		elif not is_fed:
			ym.albedo_color = Color(0.36, 0.46, 0.56)
			ym.emission = Color(0.10, 0.20, 0.30)
		else:
			ym.albedo_color = Color(0.20, 0.94, 0.98)
			ym.emission = Color(0.14, 0.86, 0.96)
	for i in range(mini(_yin_mats.size(), 6)):
		var is_mov: bool = (moving_line == i)
		var is_fed: bool = ((fresh_bits >> i) & 1) == 1
		var nm: StandardMaterial3D = _yin_mats[i]
		if is_mov:
			nm.albedo_color = Color(1.0, 0.82, 0.28)
			nm.emission = Color(0.98, 0.72, 0.16)
		elif not is_fed:
			nm.albedo_color = Color(0.32, 0.40, 0.52)
			nm.emission = Color(0.08, 0.16, 0.26)
		else:
			nm.albedo_color = Color(0.26, 0.58, 1.0)
			nm.emission = Color(0.20, 0.50, 0.98)

	# 2. Synchronize the 6 Tensegrity VE Brain Struts & 24 Cords inside Hexy's RD Head!
	var flow_now: float = (wire.torus_phase if wire != null else _local_phase) + _torus_phi
	var st_now: String = clip if STATE_TORUS.has(clip) else _base_clip
	_update_head_ve_geometry(flow_now, st_now)


func shown() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for n: String in _parts:
		if (_parts[n] as Node3D).visible:
			out.append(n)
	out.sort()
	return out


## Symmetric bounding box of the phase's Yin-Yang Torus orbit in Lung local space.
func drawn_bounds() -> AABB:
	if phase <= 0:
		return AABB(TORUS_CENTER - Vector3.ONE * 0.14, Vector3.ONE * 0.28)
	var r_bound: float = lerpf(0.55, 1.08, float(clampi(phase, 1, 5) - 1) / 4.0)
	return AABB(TORUS_CENTER - Vector3.ONE * r_bound, Vector3.ONE * (r_bound * 2.0))


## The state's looping clip (a one-shot playing finishes first).
func play_state(state: String) -> void:
	_base_clip = LungScript.clip_for(state, bits)
	if state == "friend":
		play_once("friend_turn")
		return
	if not LungScript.ONE_SHOT.has(clip):
		_play(_base_clip)


func play_once(c: String) -> void:
	_play(c)


func _play(c: String) -> void:
	if anim == null or not anim.has_animation(c) or c == clip:
		return
	clip = c
	var a: Animation = anim.get_animation(c)
	a.loop_mode = Animation.LOOP_NONE if LungScript.ONE_SHOT.has(c) else Animation.LOOP_LINEAR
	anim.play(c, EASE_S)
	var st: Dictionary = STATE_TORUS.get(c, STATE_TORUS["float_idle"])
	_torus_r = float(st["r"])
	_torus_h = float(st["h"])
	_torus_rz = float(st["rz"])
	_torus_beta = float(st["beta"])
	_torus_phi = float(st["phi"])
	_torus_coil = float(st["coil"])
	_apply_torus_pose(false)


func _on_finished(c: StringName) -> void:
	if LungScript.ONE_SHOT.has(String(c)):
		clip = ""
		_play(_base_clip)


## The face each frame: lid 0..1 (1 open), half (resting), wide (surprise), happy, smile, open.
func face_keys(lid: float, half: float, wide: float, happy: float, smile: float = -1.0, open: float = -1.0) -> void:
	if face == null:
		return
	if _keys.has("Blink"):
		face.set_blend_shape_value(int(_keys["Blink"]), 1.0 - clampf(lid, 0.0, 1.0))
	if _keys.has("Half"):
		face.set_blend_shape_value(int(_keys["Half"]), clampf(half, 0.0, 1.0))
	if _keys.has("Wide"):
		face.set_blend_shape_value(int(_keys["Wide"]), clampf(wide, 0.0, 1.0))
	if _keys.has("Happy"):
		face.set_blend_shape_value(int(_keys["Happy"]), clampf(happy, 0.0, 1.0))
	if _keys.has("Smile"):
		var sm: float = smile if smile >= 0.0 else clampf(happy * 0.85 + (1.0 - half) * 0.2, 0.0, 1.0)
		face.set_blend_shape_value(int(_keys["Smile"]), clampf(sm, 0.0, 1.0))
	if _keys.has("Open"):
		var op: float = open if open >= 0.0 else clampf(wide * 0.7, 0.0, 1.0)
		face.set_blend_shape_value(int(_keys["Open"]), clampf(op, 0.0, 1.0))


## Evaluates a 3D point on the Yin-Yang Torus S-meridian in Skeleton3D space for arc coordinate s in [-PI, PI].
func torus_world_point(s: float) -> Vector3:
	var flow_s: float = (wire.torus_phase if wire != null else _local_phase) + _torus_phi
	var beta_eff: float = _torus_beta + 0.10 * sin(flow_s * 0.5) + (wire.imu_roll if wire != null else 0.0)
	var h_eff: float = _torus_h * (1.0 + 0.18 * (wire.imu_pitch if wire != null else 0.0))
	var uvw: Vector3 = LungWireScript.torus_point(s, _torus_r, h_eff, _torus_rz, beta_eff, flow_s)
	var p_swave: Vector3 = TORUS_CENTER + EX * uvw.x + EY * uvw.y + EZ * uvw.z
	if _torus_coil <= 0.001:
		return p_swave
	# Resting Sanctuary Coil: circular Taijitu ring in the screen plane around the central Pearl
	var u_norm: float = clampf(s / PI, -1.2, 1.2)
	var ang: float = u_norm * 2.05 + 0.35 + flow_s * 0.15
	var r_c: float = _torus_r
	var p_coil: Vector3 = TORUS_CENTER + EX * (r_c * cos(ang)) + EY * (r_c * sin(ang) * 0.82) + EZ * (0.16 * sin(ang * 2.0))
	return p_swave.lerp(p_coil, _torus_coil)


## Lays the 3D Yin-Yang Torus S-meridian pose onto Skeleton3D so every RD segment (head, seg6..seg1, tail)
## traces a non-overlapping Taijitu S-wave in 2D and a 3D toroidal helix around the Sacred Pearl.
func _apply_torus_pose(sync_attachments: bool = false) -> void:
	if skel == null or _mesh_c_rest.is_empty():
		return
	var st_key: String = clip if STATE_TORUS.has(clip) else _base_clip
	var st: Dictionary = STATE_TORUS.get(st_key, STATE_TORUS["float_idle"])
	_torus_r = lerpf(_torus_r, float(st["r"]), 0.22)
	_torus_h = lerpf(_torus_h, float(st["h"]), 0.22)
	_torus_rz = lerpf(_torus_rz, float(st["rz"]), 0.22)
	_torus_beta = lerpf(_torus_beta, float(st["beta"]), 0.22)
	_torus_phi = lerpf(_torus_phi, float(st["phi"]), 0.22)
	_torus_coil = lerpf(_torus_coil, float(st["coil"]), 0.22)

	if _bone.has("root"):
		var ri: int = int(_bone["root"])
		skel.set_bone_pose_position(ri, Vector3.ZERO)
		skel.set_bone_pose_rotation(ri, Quaternion.IDENTITY)
		skel.set_bone_pose_scale(ri, Vector3.ONE)
	_g_pose["root"] = Transform3D.IDENTITY

	var flow_s: float = (wire.torus_phase if wire != null else _local_phase) + _torus_phi
	var w_tail: float = wire.tail if wire != null else 0.0
	var surge: float = (wire.surge if wire != null else 0.32 * sin(flow_s * 2.2))
	var is_rest_pose: bool = sync_attachments or flow_s == 0.0
	var u_dorsal: Vector3 = (EY * 0.78 + EZ * 0.62).normalized()

	if is_rest_pose:
		for k in range(SPINE_CHAIN.size()):
			var sk: float = PI - float(k) * _torus_ds
			if k >= 7:
				sk += w_tail * 0.15
			var base_p: Vector3 = torus_world_point(sk)
			if wire != null:
				var whip: Vector2 = wire.imu_whip(k)
				base_p += EX * (whip.x * 0.22) + EY * (whip.y * 0.22)
			_node_pos[k] = base_p
	else:
		# 1. Follow-the-leader spine: each segment trails the head's exact path at a fixed arc-length delay
		for k in range(SPINE_CHAIN.size()):
			var delay: float = float(k) * _torus_ds
			var sk: float = wrapf(PI - delay + flow_s * 0.75, -PI, PI)
			if k >= 7:
				sk += w_tail * 0.15
			_node_pos[k] = torus_world_point(sk)

		# 2. Travelling sine undulation head to tail + tail lag and whip
		for k in range(SPINE_CHAIN.size()):
			var p_prev: Vector3 = _node_pos[maxi(0, k - 1)]
			var p_next: Vector3 = _node_pos[mini(SPINE_CHAIN.size() - 1, k + 1)]
			var tang: Vector3 = (p_prev - p_next).normalized()
			if tang.length_squared() < 0.001:
				tang = EX
			var norm_lat: Vector3 = u_dorsal.cross(tang).normalized()
			if norm_lat.length_squared() < 0.001:
				norm_lat = EX
			var binorm: Vector3 = tang.cross(norm_lat).normalized()

			# Serpentine travelling wave: wave moves backwards from head to tail (- float(k) * 0.75)
			var wave_phase: float = flow_s * 3.4 - float(k) * 0.75
			var a_lat: float = 0.012 if k == 0 else (0.024 + 0.024 * float(k) if k < 7 else 0.18 + 0.05 * float(k - 6))
			var d_lat: float = a_lat * sin(wave_phase)
			var d_vert: float = a_lat * 0.38 * cos(wave_phase)

			# Tail lag and dynamic whip on tail1 (k=7) and tail2 (k=8)
			var tail_extra: float = 0.0
			if k >= 7:
				tail_extra = sin(flow_s * 2.8 - float(k) * 0.9 + 0.4) * (0.08 if k == 7 else 0.16) * (1.0 + 0.4 * surge)

			var whip: Vector2 = wire.imu_whip(k) if wire != null else Vector2.ZERO
			_node_pos[k] += norm_lat * (d_lat + tail_extra) + binorm * d_vert + EX * (whip.x * 0.22) + EY * (whip.y * 0.22)

	# Compute Pearl position inside the concave Yang Focal Eye above the right scoop (seg3..head)
	var p_pearl: Vector3 = TORUS_CENTER
	if phase > 0:
		var beta_eff: float = _torus_beta + 0.10 * sin(flow_s * 0.5) + (wire.imu_roll if wire != null else 0.0)
		var cb: float = cos(beta_eff)
		var sb: float = sin(beta_eff)
		if _torus_coil > 0.5:
			p_pearl = TORUS_CENTER + EZ * 0.05
		elif st_key == "chase_pearl":
			var a_p: float = _torus_r * 1.12
			var b_p: float = _torus_h * 0.42
			p_pearl = TORUS_CENTER + EX * (a_p * cb - b_p * sb) + EY * (a_p * sb + b_p * cb) + EZ * 0.12
		elif phase == 1:
			p_pearl = _node_pos[0] + EX * (-0.36 * cb - 0.22 * sb) + EY * (-0.36 * sb + 0.22 * cb) + EZ * 0.08
		else:
			var a_eye: float = _torus_r * 0.48
			var b_eye: float = _torus_h * 0.36
			p_pearl = TORUS_CENTER + EX * (a_eye * cb - b_eye * sb) + EY * (a_eye * sb + b_eye * cb) + EZ * 0.08

	# Center the active visible parts of the current growth phase around TORUS_CENTER
	var vis_count: int = 0
	if phase == 1:
		vis_count = 2
	elif phase == 2:
		vis_count = 3
	elif phase == 3:
		vis_count = 4
	elif phase == 4:
		vis_count = 5
	elif phase >= 5:
		vis_count = SPINE_CHAIN.size()

	if vis_count > 0:
		var centroid: Vector3 = p_pearl
		for k in range(vis_count):
			centroid += _node_pos[k]
		centroid /= float(vis_count + 1)
		var shift: Vector3 = TORUS_CENTER - centroid
		p_pearl += shift
		for k in range(SPINE_CHAIN.size()):
			_node_pos[k] += shift

	_pearl_pos = p_pearl
	_set_torus_bone("pearl_2", p_pearl, Basis.IDENTITY)

	# Update and rotate the Head Tensegrity VE Brain & Pearl Bagua Astrolabe (Jitterbug pulse in think / moving_line)
	if _head_ve != null:
		_update_head_ve_geometry(flow_s, st_key)
		_head_ve.rotation = Vector3(flow_s * 0.45, flow_s * 0.75, sin(flow_s * 0.6) * 0.25)
	if _pearl_ve != null:
		_pearl_ve.rotation = Vector3(flow_s * 0.7, -flow_s * 1.1, flow_s * 0.5)

	var w_head: float = wire.head if wire != null else 0.0
	var g_x: float = (wire.gaze_now().x if wire != null else gaze_x)
	var vor: Vector2 = wire.vor_offset() if wire != null else Vector2.ZERO

	for k in range(SPINE_CHAIN.size()):
		var b_name: String = SPINE_CHAIN[k]
		if not _bone.has(b_name) or not _mesh_c_rest.has(b_name):
			continue
		var p_k: Vector3 = _node_pos[k]
		var p_prev: Vector3 = _node_pos[maxi(0, k - 1)]
		var p_next: Vector3 = _node_pos[mini(SPINE_CHAIN.size() - 1, k + 1)]
		var tang: Vector3 = (p_prev - p_next).normalized()
		if tang.length_squared() < 0.001:
			tang = EX
		var b_target: Basis
		if b_name == "head_2":
			var f_head: Vector3 = (tang * 0.72 + EZ * 0.35 + EX * (0.22 * g_x + vor.x * 0.35) + EY * (0.18 * w_head + vor.y * 0.35)).normalized()
			var bank_head: float = tang.dot(EX) * 0.20 + (0.18 if st_key == "listen" else 0.0) + vor.x * 0.25
			var u_ref: Vector3 = (EY + EX * bank_head).normalized()
			var x_h: Vector3 = u_ref.cross(f_head).normalized()
			var y_h: Vector3 = f_head.cross(x_h).normalized()
			b_target = Basis(x_h, y_h, f_head)
		else:
			var bank_k: float = clampf(-tang.x * 0.38 + (wire.imu_roll * 0.45 if wire != null else 0.0), -0.65, 0.65)
			var u_banked: Vector3 = (u_dorsal + EX * bank_k).normalized()
			var x_s: Vector3 = u_banked.cross(tang).normalized()
			if x_s.length_squared() < 0.001:
				x_s = EX
			var y_s: Vector3 = tang.cross(x_s).normalized()
			b_target = Basis(x_s, y_s, tang)
		var seg_num: int = 7 - k
		var breath_sc: float = 1.0 + 0.035 * sin(flow_s * 2.2 - float(k) * 0.65)
		if seg_num >= 1 and seg_num <= 6 and moving_line == (seg_num - 1):
			breath_sc *= 1.08 + 0.05 * sin(flow_s * 6.0)
		_set_torus_bone(b_name, p_k, b_target, breath_sc)

	_draw_meridian(vis_count, flow_s)
	_animate_dragon_limbs(flow_s, st_key)
	if sync_attachments:
		skel.force_update_all_bone_transforms()


## Animates the 4 articulated RD Dragon Limbs and 4-Talon Claws in a diagonal swimming/stepping gait.
func _animate_dragon_limbs(flow_s: float, st_key: String) -> void:
	var is_rest: bool = (st_key == "coil_rest")
	var is_chase: bool = (st_key == "chase_pearl" or st_key == "rise_active")
	for i in range(_limb_roots.size()):
		var side: float = 1.0 if (i % 2) == 0 else -1.0
		var is_fore: bool = i < 2
		# Diagonal pair phase: FL(0) & BR(3) in phase, FR(1) & BL(2) in counter-phase
		var diag_phase: float = 0.0 if (i == 0 or i == 3) else PI
		var swing: float = sin(flow_s * 2.2 + diag_phase) * (0.08 if is_rest else 0.24)
		var reach: float = (-0.35 if (is_chase and is_fore) else (0.28 if is_rest else 0.12))
		var splay: float = (0.32 if is_rest else 0.56) * side
		_limb_roots[i].rotation = Vector3(reach + swing, side * 0.12 * cos(flow_s * 2.2 + diag_phase), splay)
		if i < _limb_elbows.size():
			var flex: float = -0.55 + 0.18 * cos(flow_s * 2.2 + diag_phase) - (0.25 if is_rest else 0.0)
			_limb_elbows[i].rotation = Vector3(flex, side * 0.15, -side * 0.22)
		if i < _limb_paws.size():
			var grasp: float = 0.28 + 0.20 * sin(flow_s * 2.2 + diag_phase) + (0.25 if is_chase else 0.0)
			_limb_paws[i].rotation = Vector3(grasp, 0.0, 0.0)


## Draws the Ancient Gold x Quantum Cyan Spinal Bus connecting the Head VE Brain through seg6..seg1
## and the neural tether to the Bagua Astrolabe Pearl.
func _draw_meridian(vis_count: int, flow_s: float) -> void:
	if _meridian_mesh == null:
		return
	_meridian_mesh.clear_surfaces()
	if vis_count <= 1:
		return
	_meridian_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var up_off: Vector3 = EY * 0.032
	for k in range(vis_count - 1):
		var seg_num: int = 6 - k
		var is_mov: bool = (seg_num >= 1 and seg_num <= 6 and moving_line == (seg_num - 1))
		# Central quantum cyan neural bus
		var c_main: Color = Color(1.0, 0.88, 0.34, 0.90) if is_mov else Color(0.28, 0.92, 1.0, 0.65)
		_meridian_mesh.surface_set_color(c_main)
		_meridian_mesh.surface_add_vertex(_node_pos[k])
		_meridian_mesh.surface_add_vertex(_node_pos[k + 1])
		# Flanking ancient gold tensegrity cables
		var c_gold := Color(0.96, 0.78, 0.28, 0.42)
		_meridian_mesh.surface_set_color(c_gold)
		_meridian_mesh.surface_add_vertex(_node_pos[k] + up_off)
		_meridian_mesh.surface_add_vertex(_node_pos[k + 1] + up_off)
		_meridian_mesh.surface_add_vertex(_node_pos[k] - up_off)
		_meridian_mesh.surface_add_vertex(_node_pos[k + 1] - up_off)
	# Neural tether from the Head VE Brain & Yang Arch to the Sacred Pearl
	var pulse_a: float = 0.36 + 0.16 * sin(flow_s * 3.0)
	_meridian_mesh.surface_set_color(Color(0.98, 0.84, 0.34, pulse_a))
	_meridian_mesh.surface_add_vertex(_node_pos[0])
	_meridian_mesh.surface_add_vertex(_pearl_pos)
	if vis_count >= 3:
		_meridian_mesh.surface_set_color(Color(0.32, 0.92, 1.0, pulse_a * 0.8))
		_meridian_mesh.surface_add_vertex(_node_pos[2])
		_meridian_mesh.surface_add_vertex(_pearl_pos)
	_meridian_mesh.surface_end()


func _set_torus_bone(b: String, p_target: Vector3, b_target: Basis, sc: float = 1.0) -> void:
	if not _bone.has(b) or not _mesh_c_rest.has(b):
		return
	var c_rest: Vector3 = _mesh_c_rest[b]
	var g_rest: Transform3D = _bone_g_rest[b]
	var b_scaled: Basis = b_target.scaled(Vector3.ONE * sc)
	var s_world := Transform3D(b_scaled, p_target - b_scaled * c_rest)
	var g_pose: Transform3D = s_world * g_rest
	_g_pose[b] = g_pose
	var p_name: String = String(BONE_PARENT.get(b, "root"))
	var g_parent: Transform3D = _g_pose.get(p_name, Transform3D.IDENTITY)
	var l_pose: Transform3D = g_parent.affine_inverse() * g_pose
	var bi: int = int(_bone[b])
	skel.set_bone_pose_position(bi, l_pose.origin)
	skel.set_bone_pose_rotation(bi, l_pose.basis.get_rotation_quaternion())
	skel.set_bone_pose_scale(bi, l_pose.basis.get_scale())


## Each frame, after the clip: the wires and Yin-Yang Torus flow on the model (no allocation).
func _process(delta: float) -> void:
	if model == null:
		return
	if wire == null:
		_local_phase = wrapf(_local_phase + delta * 0.65, 0.0, TAU)
		_apply_torus_pose(false)
		return
	var w = wire
	if anim != null:
		anim.speed_scale = w.speed
	var s: float = w.stretch
	model.scale = Vector3(1.0 - 0.04 * s, 1.0 - 0.04 * s, 1.0 + 0.12 * s)
	model.position = Vector3(0.0, w.float_y * height, w.nudge * 0.06 * height - w.dip * 0.03 * height)
	model.rotation = Vector3(w.lean_x, w.sway + w.chase_yaw, 0.0)
	_apply_torus_pose(false)
	var g: Vector2 = w.gaze_now() + w.vor_offset() * 0.5
	_bone_add("eye.L", Vector3(g.y * 0.3, g.x * 0.4, 0.0))
	_bone_add("eye.R", Vector3(g.y * 0.3, g.x * 0.4, 0.0))
	# 3-joint phase-delayed travelling spline wave on both whiskers + gyro lag
	var flow_w: float = w.torus_phase * 3.0
	for j in range(3):
		var w_wave: float = w.whisker + 0.18 * sin(flow_w - float(j) * 0.85) - w.imu_roll * 0.25 * float(j + 1)
		var w_pitch: float = 0.10 * cos(flow_w - float(j) * 0.85) - w.imu_pitch * 0.20 * float(j + 1)
		_bone_add(WHISKER_L_NAMES[j], Vector3(w_pitch, w_wave, 0.0))
		_bone_add(WHISKER_R_NAMES[j], Vector3(w_pitch, -w_wave, 0.0))
	brain_glow = clampf(w.glow_now(), 0.0, 1.0)
	var e: float = snappedf(0.5 + w.glow_now() + 0.4 * friend_glow, 0.02)
	if e != _glow_last or moving_line >= 0:
		_glow_last = e
		for i in range(_glow_mats.size()):
			_glow_mats[i].emission_energy_multiplier = _glow_base[i] * e
		var mov_pulse: float = 1.65 + 0.45 * sin(w.torus_phase * 5.0)
		for idx in range(6):
			var is_mov: bool = (moving_line == idx)
			var is_fed: bool = ((fresh_bits >> idx) & 1) == 1
			var mult: float = (mov_pulse if is_mov else (0.30 if not is_fed else 1.0)) * e
			if idx < _yang_mats.size():
				_yang_mats[idx].emission_energy_multiplier = 1.40 * mult
			if idx < _yin_mats.size():
				_yin_mats[idx].emission_energy_multiplier = 1.25 * mult


## A rotation laid over the bone's clip pose; a bone the clip does not rewrite keeps
## its own base (never accumulates).
func _bone_add(b: String, euler: Vector3) -> void:
	if skel == null or not _bone.has(b):
		return
	var i: int = int(_bone[b])
	var cur: Quaternion = skel.get_bone_pose_rotation(i)
	if not (_bone_set.has(b) and cur.is_equal_approx(_bone_set[b])):
		_bone_base[b] = cur
	var q: Quaternion = (_bone_base[b] as Quaternion) * Quaternion.from_euler(euler)
	_bone_set[b] = q
	skel.set_bone_pose_rotation(i, q)
