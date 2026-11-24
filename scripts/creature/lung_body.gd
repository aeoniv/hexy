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
const TORUS_CENTER := Vector3(0.0, 0.76, 0.0)  # the rig's body height (rest)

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

## Ancient Sapphire-Jade x Quantum Kintsugi-Gold Crystal Facet Shader for the exploding RD plates:
## Procedural crystalline micro-facet lattice texture + Dual-Key Blinn-Phong diamond speculars
## (warm golden Sun key + cool silver-cyan Moon rim) + sharp gold/cyan dihedral facet ridges.
const GLASS_SHADER_CODE: String = """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, unshaded;
uniform vec4 shell_tint : source_color = vec4(0.04, 0.22, 0.38, 0.22);
uniform vec4 cyan_rim : source_color = vec4(0.32, 0.92, 1.0, 0.94);
uniform vec4 gold_ridge : source_color = vec4(1.0, 0.85, 0.34, 0.98);
varying vec3 v_pos;
void vertex() {
	v_pos = VERTEX;
}
void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndv = abs(dot(n, v));
	float fresnel = pow(clamp(1.0 - ndv, 0.0, 1.0), 2.0);
	vec3 dnx = dFdx(n);
	vec3 dny = dFdy(n);
	float ridge = clamp((length(dnx) + length(dny)) * 5.4, 0.0, 1.0);
	float grain = sin(v_pos.x * 46.0 + v_pos.y * 34.0) * sin(v_pos.y * 42.0 - v_pos.z * 38.0) * sin(v_pos.z * 48.0 + v_pos.x * 30.0);
	float facet_tex = 0.5 + 0.5 * grain;
	float micro_shimmer = smoothstep(0.58, 0.96, facet_tex) * 0.20;
	vec3 l_sun = normalize(vec3(0.54, 0.72, 0.44));
	vec3 l_moon = normalize(vec3(-0.66, -0.34, 0.67));
	float spec_sun = pow(max(dot(n, normalize(l_sun + v)), 0.0), 40.0);
	float spec_moon = pow(max(dot(n, normalize(l_moon + v)), 0.0), 26.0);
	float crown_blend = clamp(v_pos.y * 2.2 + 0.45, 0.0, 1.0);
	vec3 edge_col = mix(cyan_rim.rgb, gold_ridge.rgb, clamp(ridge * 0.62 + crown_blend * 0.26, 0.0, 1.0));
	float edge = max(fresnel * 0.90, ridge * 0.95);
	vec3 body_col = shell_tint.rgb + cyan_rim.rgb * micro_shimmer * (0.45 + 0.55 * ndv);
	vec3 col = mix(body_col, edge_col, edge);
	col += gold_ridge.rgb * spec_sun * 0.95 + cyan_rim.rgb * spec_moon * 0.62;
	ALBEDO = col;
	ALPHA = clamp(shell_tint.a + edge * 0.66 + (spec_sun + spec_moon) * 0.42 + micro_shimmer * 0.14, 0.0, 0.96);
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
## Option 1 — Radial Piston Dual-Drive (Exploding 12-Face Outer RD Shell x Exact 8-Tri Inner VE Jitterbug):
## Every cell (Head + seg6..seg1) pairs 12 beveled outer RD rhombic plates sliding radially along their
## exact dual normals VE_REST_VERTS[0..11] on 12 telescoping dual pins with an exact Buckminster Fuller
## 8-triangle / 6-strut VE Jitterbug twisting inside (0 deg Cuboctahedron <-> 22.2 deg Icosahedron <-> 56 deg Octahedron)!
const VE_OCT_TRI_SPECS: Array = [
	{"ids": [0, 4, 8],  "oct": Vector3( 1.0,  1.0,  1.0)},
	{"ids": [0, 9, 5],  "oct": Vector3( 1.0,  1.0, -1.0)},
	{"ids": [1, 10, 4], "oct": Vector3( 1.0, -1.0,  1.0)},
	{"ids": [1, 5, 11], "oct": Vector3( 1.0, -1.0, -1.0)},
	{"ids": [2, 8, 6],  "oct": Vector3(-1.0,  1.0,  1.0)},
	{"ids": [2, 7, 9],  "oct": Vector3(-1.0,  1.0, -1.0)},
	{"ids": [3, 6, 10], "oct": Vector3(-1.0, -1.0,  1.0)},
	{"ids": [3, 11, 7], "oct": Vector3(-1.0, -1.0, -1.0)},
]
const BODY_TAPER: Array[float] = [0.94, 1.08, 0.98, 0.90, 0.84, 0.76] # seg6 (neck) -> seg5 (chest) -> seg1 (tail)
var _rd_plate_mesh: ArrayMesh = null
var _ve_tri_mesh: ArrayMesh = null
var _pin_mesh: CylinderMesh = null
var _strut_mesh_body: CylinderMesh = null
var _glass_mat_gold: ShaderMaterial = null
var _glass_mat_head: ShaderMaterial = null
var _pin_mat_calm: StandardMaterial3D = null
var _pin_mat_mov: StandardMaterial3D = null
var _rd_face_bases: Array[Basis] = []
var _ve_oct_frames: Array[Dictionary] = []
var _head_rd_plates: Array[MeshInstance3D] = []
var _head_rd_pins: Array[MeshInstance3D] = []
var _head_ve_tris: Array[MeshInstance3D] = []
var _head_ve_tri_mat: StandardMaterial3D = null
var _body_cells: Array[Dictionary] = [] # 6 body cells indexed by line_idx 0..5 (seg1..seg6)
var _head_ve: Node3D = null
var _head_struts: Array[MeshInstance3D] = []
var _head_strut_mats: Array[StandardMaterial3D] = []
var _head_cords: Array[MeshInstance3D] = []
var _head_cord_mats: Array[StandardMaterial3D] = []
var _head_tips: Array[MeshInstance3D] = []
var _head_ve_pts: Array[Vector3] = []
## Armillary / Bagua Astrolabe Rings on the Sun Pole (Pearl), Carved 3D Crescent Moon Pole & Qi Bead:
var _pearl_ve: MeshInstance3D = null
var _sun_pole: Node3D = null
var _moon_pole: Node3D = null
var _qi_bead: MeshInstance3D = null
## Sculpted Lóng Anatomy (Crystal Stag Antlers, Dorsal Spine Fins on seg6..seg1, 3-Frond Lotus Tail Fan):
var _dorsal_fins: Array[MeshInstance3D] = []
var _dorsal_fin_mats: Array[StandardMaterial3D] = []
var _tail_fan: Node3D = null
var _tap_ripple: float = 0.0
## Bi-Modal Yin-Yang Torus <-> casting coil:
## - Outer Ring (60 deg Ouroboros Hexagon around Head): Body RD seg6..seg1 = Primary Hexagram H_A (64)
## - Center (0,0): Enlarged RD Head + Hollow-Core 6-Strut VE Brain = Relating Hexagram H_B (64)
## - 6 radial spokes: the moving lines M = H_A XOR H_B
const CAST_HEX_DEG: Array[float] = [90.0, 30.0, -30.0, -90.0, -150.0, 150.0]
const SPOKE_BEADS_PER_LINE: int = 3
var cast_mode: bool = false
var cast_morph: float = 0.0
var cast_throws: Array[int] = [0, 0, 0, 0, 0, 0]
var cast_count: int = 0
var cast_focus_line: int = -1
var cast_phase: float = 0.0
var _cast_pulse_line: int = -1
var _cast_pulse_amt: float = 0.0
var _cast_spokes: Array[MeshInstance3D] = []
var _cast_spoke_mats: Array[StandardMaterial3D] = []
var _cast_spoke_beads: Array[MeshInstance3D] = []
var _cast_spoke_bead_mats: Array[StandardMaterial3D] = []
var _head_ve_q: Quaternion = Quaternion.IDENTITY  # (b188 restore)
var _cast_glyph_rings: Array[MeshInstance3D] = []
var _cast_glyph_ring_mats: Array[StandardMaterial3D] = []
var _cast_glyph_crosses: Array[MeshInstance3D] = []
var _cast_glyph_cross_mats: Array[StandardMaterial3D] = []
## Four Articulated RD Dragon Limbs with 4-Talon Golden Claws (FL, FR on seg5; BL, BR on seg2):
var _limb_roots: Array[Node3D] = []
var _limb_elbows: Array[Node3D] = []
var _limb_paws: Array[Node3D] = []
var _meridian_mi: MeshInstance3D = null
var _meridian_mesh: ImmediateMesh = null
var _glass_mat: ShaderMaterial = null
var _eye_mat: ShaderMaterial = null
var _flow: float = 0.0
var _cast_clock: float = 0.0
var _head_cur_alpha: float = 0.14
var _head_cur_explode: float = 0.12
var _head_kin_init: bool = false
var _c_pos: Array[Vector3] = []
var _c_rot: Array[Quaternion] = []
var _c_sc: Array[float] = []
var _c_init: bool = false
var _limb_cur_sh: Array[Vector3] = []
var _limb_cur_el: Array[Vector3] = []
var _limb_cur_pw: Array[Vector3] = []
var _surge_left: float = 0.0
var _bone_c_local: Dictionary = {}
var _model_off: Vector3 = Vector3.ZERO
var _body_half: float = 1.0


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
				_bone_c_local[b] = (_bone_g_rest[b] as Transform3D).affine_inverse() * m_rest.origin
		_centre_body()
	_rd_shells()
	_setup_materials()
	_build_head_ve_and_astrolabe()
	_setup_trail_body()
	_build_dragon_limbs()
	_build_long_anatomy()
	_build_rdve_dual_cells()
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


## (b178) The model's rest body centred on the Lung's origin (its framing cube's centre) and
## its half-length (the farthest segment centre from it, plus the head's reach).
func _centre_body() -> void:
	var x := Transform3D.IDENTITY
	var n: Node = skel
	while n != null and n != model:
		if n is Node3D:
			x = (n as Node3D).transform * x
		n = n.get_parent()
	var c := Vector3.ZERO
	for v: Vector3 in _mesh_c_rest.values():
		c += x * v
	c /= float(maxi(_mesh_c_rest.size(), 1))
	var far: float = 0.0
	for v: Vector3 in _mesh_c_rest.values():
		far = maxf(far, (x * v).distance_to(c))
	_model_off = -c
	_body_half = far + 0.18
	if model != null:
		model.position = _model_off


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
	# 1. Ancient Jade x Quantum Gold-Cyan Dihedral Facet Shaders for the exploding RD plates
	var g_sh := Shader.new()
	g_sh.code = GLASS_SHADER_CODE
	_glass_mat = ShaderMaterial.new()
	_glass_mat.shader = g_sh
	_glass_mat_gold = ShaderMaterial.new()
	_glass_mat_gold.shader = g_sh
	_glass_mat_gold.set_shader_parameter("shell_tint", Color(0.22, 0.16, 0.04, 0.24))
	_glass_mat_gold.set_shader_parameter("cyan_rim", Color(1.0, 0.88, 0.34, 0.96))
	_glass_mat_gold.set_shader_parameter("gold_ridge", Color(1.0, 0.96, 0.62, 0.98))
	_glass_mat_head = ShaderMaterial.new()
	_glass_mat_head.shader = g_sh
	_glass_mat_head.set_shader_parameter("shell_tint", Color(0.03, 0.14, 0.26, 0.14))
	_glass_mat_head.set_shader_parameter("cyan_rim", Color(0.38, 0.94, 1.0, 0.92))
	_glass_mat_head.set_shader_parameter("gold_ridge", Color(1.0, 0.86, 0.34, 0.96))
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
		head_mi.set_surface_override_material(0, _glass_mat_head)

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

	# 1. Twelve PBR Metallic-Crystal Cyan/Gold Neural Synapse Tips at the 12 VE Vertices
	_head_tips.clear()
	_head_ve_pts.resize(12)
	var tip_mat: StandardMaterial3D = Members.material(Color(0.26, 0.94, 1.0), true)
	tip_mat.metallic = 0.78
	tip_mat.roughness = 0.16
	tip_mat.emission_enabled = true
	tip_mat.emission = Color(0.20, 0.86, 1.0)
	tip_mat.emission_energy_multiplier = 1.15
	for i in range(12):
		var p0: Vector3 = VE_REST_VERTS[i] * VE_R
		_head_ve_pts[i] = p0
		var tip: MeshInstance3D = Members.tip(_head_ve, "VETip_%d" % i, p0, 0.017, tip_mat.duplicate())
		_head_tips.append(tip)

	# 2. Six Floating PBR Burnished-Gold Tensegrity Compression Struts across the 6 Square Faces (VE_STRUT_PAIRS)
	#    Each strut sits at distance VE_A * VE_R from (0,0,0), leaving a 100% hollow void core!
	_head_struts.clear()
	_head_strut_mats.clear()
	for i in range(6):
		var sm: StandardMaterial3D = Members.material(Color(0.98, 0.80, 0.26), true)
		sm.metallic = 0.88
		sm.roughness = 0.18
		sm.emission_enabled = true
		sm.emission = Color(0.95, 0.74, 0.20)
		sm.emission_energy_multiplier = 1.0
		var rod: MeshInstance3D = Members.rod(_head_ve, "VEStrut_%d" % (i + 1), 0.0125, sm)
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

	# 5. Distinct 3D Sun Armillary Pole (8-Ray Solar Crown + Bagua Rings) & Carved 3D Crescent Moon Pole
	_sun_pole = Node3D.new()
	_sun_pole.name = "SunPole"
	_sun_pole.position = TORUS_CENTER
	var sun_orb_mat: StandardMaterial3D = Members.material(Color(1.0, 0.95, 0.76))
	sun_orb_mat.emission_enabled = true
	sun_orb_mat.emission = Color(1.0, 0.78, 0.22)
	sun_orb_mat.emission_energy_multiplier = 2.0
	Members.tip(_sun_pole, "SunCore", Vector3.ZERO, 0.068, sun_orb_mat)
	var st_sun := SurfaceTool.new()
	st_sun.begin(Mesh.PRIMITIVE_LINES)
	for ray in range(8):
		var ra: float = float(ray) * TAU / 8.0
		st_sun.set_color(Color(1.0, 0.88, 0.34, 0.92))
		st_sun.add_vertex(Vector3(cos(ra) * 0.078, sin(ra) * 0.078, 0.0))
		st_sun.set_color(Color(1.0, 0.76, 0.22, 0.65))
		st_sun.add_vertex(Vector3(cos(ra) * 0.132, sin(ra) * 0.132, 0.0))
	var sun_crown_mesh: ArrayMesh = st_sun.commit()
	sun_crown_mesh.surface_set_material(0, cord_mat)
	var sun_crown := MeshInstance3D.new()
	sun_crown.name = "SunCrown"
	sun_crown.mesh = sun_crown_mesh
	_sun_pole.add_child(sun_crown)
	var sun_rings := MeshInstance3D.new()
	sun_rings.name = "SunRings"
	sun_rings.mesh = astrolabe_mesh
	_sun_pole.add_child(sun_rings)
	if skel != null:
		skel.add_child(_sun_pole)
	else:
		model.add_child(_sun_pole)

	_moon_pole = Node3D.new()
	_moon_pole.name = "MoonPole"
	_moon_pole.position = TORUS_CENTER
	var moon_orb_mat: StandardMaterial3D = Members.material(Color(0.84, 0.94, 1.0))
	moon_orb_mat.emission_enabled = true
	moon_orb_mat.emission = Color(0.42, 0.76, 1.0)
	moon_orb_mat.emission_energy_multiplier = 1.75
	var moon_crescent := MeshInstance3D.new()
	moon_crescent.name = "MoonCrescent"
	moon_crescent.mesh = _make_crescent_mesh(0.080, 0.022)
	moon_crescent.material_override = moon_orb_mat
	_moon_pole.add_child(moon_crescent)
	var st_moon := SurfaceTool.new()
	st_moon.begin(Mesh.PRIMITIVE_LINES)
	for ring_idx in range(2):
		var col: Color = Color(0.78, 0.92, 1.0, 0.90) if ring_idx == 0 else Color(0.35, 0.78, 1.0, 0.75)
		var rad: float = 0.098 + float(ring_idx) * 0.015
		for s in range(16):
			var a0: float = float(s) * TAU / 16.0
			var a1: float = float(s + 1) * TAU / 16.0
			var p0: Vector3 = Vector3(cos(a0) * rad, sin(a0) * rad, 0.0) if ring_idx == 0 else Vector3(cos(a0) * rad, 0.0, sin(a0) * rad)
			var p1: Vector3 = Vector3(cos(a1) * rad, sin(a1) * rad, 0.0) if ring_idx == 0 else Vector3(cos(a1) * rad, 0.0, sin(a1) * rad)
			st_moon.set_color(col)
			st_moon.add_vertex(p0)
			st_moon.add_vertex(p1)
	var moon_rings := MeshInstance3D.new()
	moon_rings.name = "MoonRings"
	var mr_mesh: ArrayMesh = st_moon.commit()
	mr_mesh.surface_set_material(0, cord_mat)
	moon_rings.mesh = mr_mesh
	_moon_pole.add_child(moon_rings)
	if skel != null:
		skel.add_child(_moon_pole)
	else:
		model.add_child(_moon_pole)

	# 6. Travelling Golden Qi Pulse Bead along the Tensegrity Spine (child of Lung, always visible!)
	var qi_mat: StandardMaterial3D = Members.material(Color(1.0, 0.94, 0.45))
	qi_mat.emission_enabled = true
	qi_mat.emission = Color(1.0, 0.80, 0.24)
	qi_mat.emission_energy_multiplier = 2.2
	_qi_bead = Members.tip(self, "QiPulseBead", Vector3.ZERO, 0.024, qi_mat)

	# 7. Ancient Gold x Quantum Cyan Inter-Vertebral Tensegrity Spine Collars (child of Lung, always visible!)
	_meridian_mesh = ImmediateMesh.new()
	_meridian_mi = MeshInstance3D.new()
	_meridian_mi.name = "YinYangMeridian"
	_meridian_mi.mesh = _meridian_mesh
	var m_mat := StandardMaterial3D.new()
	m_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m_mat.vertex_color_use_as_albedo = true
	m_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_meridian_mi.material_override = m_mat
	add_child(_meridian_mi)

	# 8. Six 3D Cylindrical Radial Qi Resonance Spokes + 3 Directional Streaming Beads per Spoke
	_cast_spokes.clear()
	_cast_spoke_mats.clear()
	_cast_spoke_beads.clear()
	_cast_spoke_bead_mats.clear()
	for si in range(6):
		var sp_mat: StandardMaterial3D = Members.material(Color(0.24, 0.90, 1.0, 0.72))
		sp_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sp_mat.emission_enabled = true
		sp_mat.emission = Color(0.20, 0.84, 1.0)
		sp_mat.emission_energy_multiplier = 0.90
		var sp_rod: MeshInstance3D = Members.rod(self, "CastSpoke_%d" % (si + 1), 0.014, sp_mat)
		sp_rod.visible = false
		_cast_spokes.append(sp_rod)
		_cast_spoke_mats.append(sp_mat)
		for bi in range(SPOKE_BEADS_PER_LINE):
			var bd_mat: StandardMaterial3D = Members.material(Color(1.0, 0.92, 0.38))
			bd_mat.emission_enabled = true
			bd_mat.emission = Color(1.0, 0.80, 0.22)
			bd_mat.emission_energy_multiplier = 2.2
			var bd: MeshInstance3D = Members.tip(self, "CastSpokeBead_%d_%d" % [si + 1, bi], Vector3.ZERO, 0.025, bd_mat)
			bd.visible = false
			_cast_spoke_beads.append(bd)
			_cast_spoke_bead_mats.append(bd_mat)


## Updates the 12 tips, 6 non-intersecting square-face struts, and 24 tension cords of the
## Tensegrity Vector Equilibrium (VE / Cuboctahedron Jitterbug) Brain inside Hexy's RD Head.
func _update_head_ve_geometry(flow_s: float, st_key: String, dt: float = 0.0) -> void:
	if _head_ve == null or _head_struts.size() < 6 or _head_tips.size() < 12:
		return
	# (b173) the brain breathes with the wires' activity (the fly brain's glow, the skill lit)
	var in_cast: bool = cast_mode or cast_morph > 0.08
	var breath: float = 0.025 * (1.0 + 1.5 * brain_glow) * sin(flow_s * 2.4) + _tap_ripple * 0.10
	var ext: float = VE_EXT * (1.28 if in_cast else 1.0) + breath
	var fold: float = 0.035 * sin(flow_s * 1.5) + (0.16 if st_key == "coil" else 0.0) + _tap_ripple * 0.22
	_head_ve_pts.resize(12)
	for i in range(6):
		var a: int = VE_STRUT_PAIRS[i][0]
		var b: int = VE_STRUT_PAIRS[i][1]
		var centre: Vector3 = (VE_REST_VERTS[a] + VE_REST_VERTS[b]) * 0.5
		var dir: Vector3 = (VE_REST_VERTS[b] - VE_REST_VERTS[a]).normalized()
		var base_len: float = VE_REST_VERTS[a].distance_to(VE_REST_VERTS[b])
		var delta_len: float = 0.0
		if in_cast:
			var tv: int = cast_throws[i]
			if tv != 0:
				var fut_yang: bool = (tv == 6 or tv == 7) # Head VE Strut encodes Relating Hexagram H_B (64)!
				delta_len = ext if fut_yang else -ext
		else:
			var is_fed: bool = ((fresh_bits >> i) & 1) == 1
			var is_yang: bool = ((bits >> i) & 1) == 1
			delta_len = 0.0 if not is_fed else (ext if is_yang else -ext)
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
		var sm: StandardMaterial3D = _head_strut_mats[i]
		if in_cast:
			var tv: int = cast_throws[i]
			var is_mov_c: bool = (tv == 6 or tv == 9)
			var fut_yang: bool = (tv == 6 or tv == 7)
			var is_just: bool = (_cast_pulse_line == i and _cast_pulse_amt > 0.1)
			var has_focus: bool = (cast_focus_line >= 0)
			var is_foc: bool = (cast_focus_line == i)
			var is_ying_p: bool = (has_focus and i == ((cast_focus_line + 3) % 6))
			var col_s: Color
			var em_e: float = 0.35
			if tv == 0:
				col_s = Color(0.36, 0.46, 0.58)
				em_e = 0.16
			elif is_just or is_foc:
				col_s = Color(0.96, 0.88, 0.48) if is_mov_c else Color(0.68, 0.90, 0.98)
				em_e = 0.68
			elif is_mov_c:
				col_s = Color(0.94, 0.80, 0.34).lerp(Color(0.98, 0.92, 0.64), pulse_mov * 0.45)
				em_e = 0.52 + 0.18 * pulse_mov
			elif fut_yang:
				col_s = Color(0.88, 0.74, 0.32)
				em_e = 0.38
			else:
				col_s = Color(0.30, 0.70, 0.92)
				em_e = 0.34
			if has_focus and not is_foc and not is_ying_p:
				col_s = col_s.darkened(0.42)
				em_e *= 0.35
			elif is_ying_p:
				em_e *= 1.25
			sm.albedo_color = col_s
			sm.emission = col_s
			sm.emission_energy_multiplier = em_e
		else:
			var is_mov: bool = (moving_line == i)
			var is_fed: bool = ((fresh_bits >> i) & 1) == 1
			var is_yang: bool = ((bits >> i) & 1) == 1
			if not is_fed:
				sm.albedo_color = Color(0.42, 0.50, 0.58)
				sm.emission = Color(0.20, 0.28, 0.38)
				sm.emission_energy_multiplier = 0.18
			elif is_mov:
				var mc: Color = Color(0.96, 0.86, 0.38).lerp(Color(1.0, 0.96, 0.78), pulse_mov * 0.45)
				sm.albedo_color = mc
				sm.emission = mc
				sm.emission_energy_multiplier = 0.65
			elif is_yang:
				sm.albedo_color = Color(0.90, 0.74, 0.30)
				sm.emission = Color(0.88, 0.70, 0.24)
				sm.emission_energy_multiplier = 0.40
			else:
				sm.albedo_color = Color(0.28, 0.68, 0.92)
				sm.emission = Color(0.22, 0.60, 0.88)
				sm.emission_energy_multiplier = 0.36

	var cord_base := Color(0.28, 0.78, 0.94, 0.72)
	var cord_stretch := Color(0.76, 0.58, 0.86, 0.82)
	var cord_mov := Color(0.94, 0.84, 0.42, 0.88)
	var mv_mask: int = cast_moving_bits() if in_cast else ((1 << moving_line) if (moving_line >= 0 and moving_line < 6) else 0)
	for c in range(_head_cords.size()):
		var ca: int = VE_CORDS[c][0]
		var cb: int = VE_CORDS[c][1]
		var pa: Vector3 = _head_ve_pts[ca]
		var pb: Vector3 = _head_ve_pts[cb]
		Members.endpoints(_head_cords[c], pa, pb)
		var strain: float = clampf((pa.distance_to(pb) - VE_R) / (0.25 * VE_R), 0.0, 1.0)
		var col: Color = cord_base.lerp(cord_stretch, strain)
		for li in range(6):
			if ((mv_mask >> li) & 1) == 1:
				var m_pair: Array = VE_STRUT_PAIRS[li]
				if ca == m_pair[0] or ca == m_pair[1] or cb == m_pair[0] or cb == m_pair[1]:
					col = col.lerp(cord_mov, 0.72)
					break
		_head_cord_mats[c].albedo_color = col

	# Option 1 — Radial Piston Dual-Drive on the Head (8 Inner Fuller VE Jitterbug Tris + 12 Exploding Outer RD Plates + 12 Dual Pins):
	if _head_ve_tris.size() == 8 and _head_rd_plates.size() == 12 and _head_rd_pins.size() == 12 and _ve_oct_frames.size() == 8:
		var mv_cnt: int = 0
		for li in range(6):
			if ((mv_mask >> li) & 1) == 1:
				mv_cnt += 1
		var head_breath: float = 0.5 - 0.5 * cos(flow_s * 0.95)
		# Gentle Fuller Jitterbug twist across Cuboctahedron (0 deg) <-> Golden Icosahedron (22.2 deg), C1 damped
		var target_h_alpha: float = deg_to_rad(6.0 + 16.2 * head_breath + float(mv_cnt) * 1.4 + _tap_ripple * 10.0)
		var target_h_explode: float = clampf(0.08 + 0.16 * head_breath + (0.04 * float(mv_cnt) if in_cast else 0.0) + _tap_ripple * 0.28 + _cast_pulse_amt * 0.22, 0.0, 0.72)
		var kh: float = (1.0 - exp(-dt * 6.5)) if (dt > 0.0 and _head_kin_init) else 1.0
		_head_cur_alpha = lerpf(_head_cur_alpha, target_h_alpha, kh)
		_head_cur_explode = lerpf(_head_cur_explode, target_h_explode, kh)
		_head_kin_init = true
		var head_alpha: float = _head_cur_alpha
		var head_explode: float = _head_cur_explode
		var r_ve_h: float = VE_R * 0.88
		var r_rd_h: float = VE_R / VE_A # exact dual radius: inradius = VE_R (kisses VE vertices at e=0!)
		var d_oct: float = sqrt(2.0 / 3.0) * cos(head_alpha)
		for fi in range(8):
			var fr: Dictionary = _ve_oct_frames[fi]
			var u: Vector3 = fr["u"] as Vector3
			var b0: Basis = fr["basis"] as Basis
			var par: float = float(fr["parity"])
			var rot_b: Basis = b0.rotated(u, par * head_alpha)
			_head_ve_tris[fi].transform = Transform3D(rot_b.scaled(Vector3.ONE * r_ve_h), u * (d_oct * r_ve_h))
		if _head_ve_tri_mat != null:
			var h_col: Color = Color(0.18, 0.68, 0.90, 0.34).lerp(Color(0.92, 0.80, 0.38, 0.44), clampf(float(mv_cnt) / 3.0 * 0.48 + _tap_ripple * 0.40, 0.0, 1.0))
			_head_ve_tri_mat.albedo_color = h_col
			_head_ve_tri_mat.emission = Color(h_col.r, h_col.g, h_col.b)
			_head_ve_tri_mat.emission_energy_multiplier = 0.28
		var plate_sc: float = r_rd_h * (1.0 - head_explode * 0.08)
		var plate_dist: float = r_rd_h * (VE_A + head_explode * 0.34)
		for f in range(12):
			var n_f: Vector3 = VE_REST_VERTS[f]
			var c_rd: Vector3 = n_f * plate_dist
			_head_rd_plates[f].transform = Transform3D(_rd_face_bases[f].scaled(Vector3.ONE * plate_sc), c_rd)
			var p_ve: Vector3 = _head_ve_pts[f]
			if p_ve.distance_to(c_rd) > 0.004:
				_head_rd_pins[f].visible = true
				Members.endpoints(_head_rd_pins[f], p_ve, c_rd)
			else:
				_head_rd_pins[f].visible = false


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
		{"carrier": 2, "side": 1.0, "fore": true},
		{"carrier": 2, "side": -1.0, "fore": true},
		{"carrier": 5, "side": 1.0, "fore": false},
		{"carrier": 5, "side": -1.0, "fore": false},
	]

	for sp: Dictionary in specs:
		var c_idx: int = int(sp["carrier"])
		if c_idx >= carriers.size():
			continue
		var side: float = float(sp["side"])
		var is_fore: bool = bool(sp["fore"])

		# 1. Shoulder / Hip Root Pivot attached directly to carriers[2] (seg5) & carriers[5] (seg2)
		#    so all 4 articulated Blue & Gold RD Dragon Limbs move & bank seamlessly with the trail!
		var root_piv := Node3D.new()
		root_piv.name = "DragonLimbRoot"
		root_piv.position = Vector3(side * 0.145, -0.055, 0.02 if is_fore else -0.02)
		root_piv.rotation = Vector3(0.22 if is_fore else -0.15, 0.0, side * 0.56)
		carriers[c_idx].add_child(root_piv)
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


## Helper: builds a carved 3D Crescent Moon mesh in XY plane extruded along Z.
func _make_crescent_mesh(rad: float, half_t: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 16
	var outer_pts: Array[Vector2] = []
	var inner_pts: Array[Vector2] = []
	for i in range(segs + 1):
		var frac: float = float(i) / float(segs)
		var a_out: float = lerpf(0.45, TAU - 0.45, frac)
		outer_pts.append(Vector2(cos(a_out) * rad, sin(a_out) * rad))
		var a_in: float = lerpf(0.75, TAU - 0.75, frac)
		inner_pts.append(Vector2(rad * 0.40 + cos(a_in) * rad * 0.72, sin(a_in) * rad * 0.72))
	for i in range(segs):
		var o0: Vector2 = outer_pts[i]
		var o1: Vector2 = outer_pts[i + 1]
		var i0: Vector2 = inner_pts[i]
		var i1: Vector2 = inner_pts[i + 1]
		for z_sign in [-1.0, 1.0]:
			var z: float = z_sign * half_t
			var n := Vector3(0.0, 0.0, z_sign)
			st.set_normal(n)
			if z_sign > 0.0:
				st.add_vertex(Vector3(o0.x, o0.y, z))
				st.add_vertex(Vector3(o1.x, o1.y, z))
				st.add_vertex(Vector3(i1.x, i1.y, z))
				st.set_normal(n)
				st.add_vertex(Vector3(o0.x, o0.y, z))
				st.add_vertex(Vector3(i1.x, i1.y, z))
				st.add_vertex(Vector3(i0.x, i0.y, z))
			else:
				st.add_vertex(Vector3(o0.x, o0.y, z))
				st.add_vertex(Vector3(i1.x, i1.y, z))
				st.add_vertex(Vector3(o1.x, o1.y, z))
				st.set_normal(n)
				st.add_vertex(Vector3(o0.x, o0.y, z))
				st.add_vertex(Vector3(i0.x, i0.y, z))
				st.add_vertex(Vector3(i1.x, i1.y, z))
	return st.commit()


## Helper: builds a sculpted triangular dorsal/mane/tail crystal fin mesh sweeping along +Y and -Z.
func _make_fin_mesh(fin_len: float, fin_h: float, fin_w: float) -> ArrayMesh:
	var p_front := Vector3(0.0, 0.0, fin_len * 0.35)
	var p_back := Vector3(0.0, 0.0, -fin_len * 0.65)
	var p_tip := Vector3(0.0, fin_h, -fin_len * 0.95)
	var p_l := Vector3(-fin_w, fin_h * 0.22, -fin_len * 0.15)
	var p_r := Vector3(fin_w, fin_h * 0.22, -fin_len * 0.15)
	var tris: Array = [
		[p_front, p_tip, p_l], [p_front, p_r, p_tip],
		[p_l, p_tip, p_back], [p_tip, p_r, p_back],
		[p_front, p_l, p_back], [p_front, p_back, p_r],
	]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for tri in tris:
		var a: Vector3 = tri[0]
		var b: Vector3 = tri[1]
		var c: Vector3 = tri[2]
		var n: Vector3 = (b - a).cross(c - a).normalized()
		st.set_normal(n)
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)
	return st.commit()


## Helper: builds a 3D Golden Converging Cross-Star (`x` for Old Yin 6) in the XY plane
## with 4 beveled diamond rods framing the RD cell without obscuring its fusing crystal core.
func _make_cross_star_mesh(r_inner: float, r_outer: float, arm_w: float, half_z: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ai in range(4):
		var ang: float = PI * 0.25 + float(ai) * PI * 0.5
		var d := Vector3(cos(ang), sin(ang), 0.0)
		var p := Vector3(-sin(ang), cos(ang), 0.0)
		var v_in: Vector3 = d * r_inner
		var v_out: Vector3 = d * r_outer
		var v_mid: Vector3 = d * ((r_inner + r_outer) * 0.52)
		var v_l: Vector3 = v_mid + p * arm_w
		var v_r: Vector3 = v_mid - p * arm_w
		var v_f: Vector3 = v_mid + Vector3(0.0, 0.0, half_z)
		var v_b: Vector3 = v_mid + Vector3(0.0, 0.0, -half_z)
		var tris: Array = [
			[v_in, v_l, v_f], [v_in, v_f, v_r], [v_out, v_f, v_l], [v_out, v_r, v_f],
			[v_in, v_b, v_l], [v_in, v_r, v_b], [v_out, v_l, v_b], [v_out, v_b, v_r],
		]
		for tri in tris:
			var a: Vector3 = tri[0]
			var b: Vector3 = tri[1]
			var c: Vector3 = tri[2]
			var n: Vector3 = (b - a).cross(c - a).normalized()
			st.set_normal(n)
			st.add_vertex(a)
			st.add_vertex(b)
			st.add_vertex(c)
	return st.commit()


## Builds the Sculpted Blue & Gold Lóng Silhouette Anatomy:
## - Branching Golden-Rimmed Crystal Stag Antlers & Sapphire Mane Fins on the RD Head
## - Dorsal Crystal Spine Ridge Fins along seg6..seg1
## - 3-Frond Layered Imperial Lotus / Phoenix Crystal Tail Fan on tail1
## - 3D Traditional I Ching Changing-Line Halos (o Ring for Old Yang 9, x Cross-Star for Old Yin 6)
func _build_long_anatomy() -> void:
	_dorsal_fins.clear()
	_dorsal_fin_mats.clear()
	var gold_mat: StandardMaterial3D = Members.material(Color(1.0, 0.86, 0.32))
	gold_mat.emission_enabled = true
	gold_mat.emission = Color(0.96, 0.74, 0.20)
	gold_mat.emission_energy_multiplier = 1.15

	# 1. Branching Crystal Stag Antlers & Sapphire Mane Fins on the RD Head
	var head_mi: MeshInstance3D = _parts.get("head")
	if head_mi != null:
		var antler_root := Node3D.new()
		antler_root.name = "LongHeadCrown"
		head_mi.add_child(antler_root)
		var mane_mesh: ArrayMesh = _make_fin_mesh(0.18, 0.11, 0.018)
		for side in [-1.0, 1.0]:
			var base_p := Vector3(side * 0.115, 0.135, -0.04)
			var mid_p := Vector3(side * 0.185, 0.235, -0.175)
			var tip_p := Vector3(side * 0.215, 0.295, -0.325)
			var tine_p := Vector3(side * 0.245, 0.315, -0.135)
			var r1: MeshInstance3D = Members.rod(antler_root, "AntlerStem_%d" % int(side), 0.0095, gold_mat)
			Members.endpoints(r1, base_p, mid_p)
			var r2: MeshInstance3D = Members.rod(antler_root, "AntlerBeam_%d" % int(side), 0.0072, gold_mat)
			Members.endpoints(r2, mid_p, tip_p)
			var r3: MeshInstance3D = Members.rod(antler_root, "AntlerTine_%d" % int(side), 0.0058, gold_mat)
			Members.endpoints(r3, mid_p, tine_p)
			Members.tip(antler_root, "AntlerGem_%d" % int(side), tip_p, 0.011, Members.material(Color(0.32, 0.94, 1.0)))
			var mane := MeshInstance3D.new()
			mane.name = "ManeFin_%d" % int(side)
			mane.mesh = mane_mesh
			mane.material_override = _glass_mat
			mane.position = Vector3(side * 0.155, 0.02, -0.08)
			mane.rotation = Vector3(-0.25, side * 0.35, -side * 1.15)
			mane.scale = Vector3.ONE * 0.82
			antler_root.add_child(mane)

	# 2. Dorsal Crystal Spine Ridge Fins directly on carriers[1..6] (seg6..seg1)
	for ci in range(1, mini(carriers.size(), 7)):
		var seg_num: int = 7 - ci # 6 down to 1
		var sc: float = lerpf(0.68, 1.05, float(seg_num - 1) / 5.0)
		var f_mat := StandardMaterial3D.new()
		f_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		f_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		f_mat.albedo_color = Color(0.24, 0.88, 1.0, 0.65)
		var fin := MeshInstance3D.new()
		fin.name = "DorsalFin_%d" % seg_num
		fin.mesh = _make_fin_mesh(0.16 * sc, 0.115 * sc, 0.013 * sc)
		fin.material_override = f_mat
		fin.position = Vector3(0.0, 0.145 * sc, 0.0)
		carriers[ci].add_child(fin)
		var f_rib: MeshInstance3D = Members.rod(fin, "FinGoldEdge", 0.0045 * sc, gold_mat)
		Members.endpoints(f_rib, Vector3(0.0, 0.0, 0.056 * sc), Vector3(0.0, 0.115 * sc, -0.152 * sc))
		_dorsal_fins.append(fin)
		_dorsal_fin_mats.append(f_mat)

	# 3. 3-Frond Imperial Lotus / Phoenix Crystal Tail Fan on carriers[6] (seg1 tail end)
	if carriers.size() >= 7:
		_tail_fan = Node3D.new()
		_tail_fan.name = "LotusTailFan"
		_tail_fan.position = Vector3(0.0, 0.0, -0.16)
		carriers[6].add_child(_tail_fan)
		var fan_mat := StandardMaterial3D.new()
		fan_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fan_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fan_mat.albedo_color = Color(0.28, 0.92, 1.0, 0.78)
		var frond_mesh: ArrayMesh = _make_fin_mesh(0.38, 0.11, 0.016)
		var yaws: Array[float] = [-0.42, 0.0, 0.42]
		for fi in range(3):
			var fr := MeshInstance3D.new()
			fr.name = "TailFrond_%d" % fi
			fr.mesh = frond_mesh
			fr.material_override = fan_mat if fi == 1 else _glass_mat
			fr.rotation = Vector3(-0.30, yaws[fi], 0.0)
			fr.scale = Vector3.ONE * (1.15 if fi == 1 else 0.88)
			_tail_fan.add_child(fr)
		var t_rib: MeshInstance3D = Members.rod(_tail_fan, "TailGoldSpine", 0.0085, gold_mat)
		Members.endpoints(t_rib, Vector3.ZERO, Vector3(0.0, 0.05, -0.35))

	# 4. 3D Traditional I Ching Changing-Line Halos on carriers[1..6] (indexed by line_idx 0..5):
	#    - Old Yang (9): 3D Golden Open Solar Ring (o) pulsing outward
	#    - Old Yin (6):  3D Golden Converging Cross-Star (x) drawing inward
	_cast_glyph_rings.clear()
	_cast_glyph_ring_mats.clear()
	_cast_glyph_crosses.clear()
	_cast_glyph_cross_mats.clear()
	if carriers.size() >= 7:
		var ring_mesh := TorusMesh.new()
		ring_mesh.inner_radius = 0.215
		ring_mesh.outer_radius = 0.252
		ring_mesh.rings = 28
		ring_mesh.ring_segments = 10
		var cross_mesh: ArrayMesh = _make_cross_star_mesh(0.185, 0.285, 0.022, 0.018)
		for line_idx in range(6):
			var ci: int = 6 - line_idx # line 0 -> carriers[6] (seg1) .. line 5 -> carriers[1] (seg6)
			var r_mat: StandardMaterial3D = Members.material(Color(1.0, 0.88, 0.30))
			r_mat.emission_enabled = true
			r_mat.emission = Color(1.0, 0.80, 0.20)
			r_mat.emission_energy_multiplier = 1.9
			var r_mi := MeshInstance3D.new()
			r_mi.name = "CastGlyphRing_%d" % (line_idx + 1)
			r_mi.mesh = ring_mesh
			r_mi.material_override = r_mat
			r_mi.visible = false
			carriers[ci].add_child(r_mi)
			_cast_glyph_rings.append(r_mi)
			_cast_glyph_ring_mats.append(r_mat)

			var x_mat: StandardMaterial3D = Members.material(Color(1.0, 0.86, 0.28))
			x_mat.emission_enabled = true
			x_mat.emission = Color(1.0, 0.78, 0.22)
			x_mat.emission_energy_multiplier = 1.9
			var x_mi := MeshInstance3D.new()
			x_mi.name = "CastGlyphCross_%d" % (line_idx + 1)
			x_mi.mesh = cross_mesh
			x_mi.material_override = x_mat
			x_mi.visible = false
			carriers[ci].add_child(x_mi)
			_cast_glyph_crosses.append(x_mi)
			_cast_glyph_cross_mats.append(x_mat)


## Helper: appends one flat-shaded triangle with guaranteed Godot clockwise front-face winding.
static func _push_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward_hint: Vector3) -> void:
	var n: Vector3 = (b - a).cross(c - a)
	if n.length_squared() < 1e-10:
		return
	var wn: Vector3 = n.normalized()
	if wn.dot(outward_hint) < 0.0:
		wn = -wn
	# Godot front faces wind clockwise when seen from outside ((b - a).cross(c - a).dot(wn) < 0)
	if (b - a).cross(c - a).dot(wn) > 0.0:
		var tmp: Vector3 = b
		b = c
		c = tmp
	st.set_normal(wn)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


## Builds ONE shared beveled 3D Rhombic Crystal Plate mesh (XY plane, outward +Z) matching a unit RD face:
## long half-diagonal X = 1/sqrt(2), short half-diagonal Y = 0.5 -> seals with zero gap at explode = 0!
static func _make_rd_plate_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var a_long: float = VE_A * 0.985
	var a_short: float = 0.5 * 0.985
	var z_f: float = 0.042
	var z_b: float = -0.028
	var rim: Array[Vector3] = [
		Vector3( a_long, 0.0, 0.0),
		Vector3(0.0,  a_short, 0.0),
		Vector3(-a_long, 0.0, 0.0),
		Vector3(0.0, -a_short, 0.0),
	]
	var front: Array[Vector3] = []
	var back: Array[Vector3] = []
	for p: Vector3 in rim:
		front.append(Vector3(p.x * 0.84, p.y * 0.84, z_f))
		back.append(Vector3(p.x * 0.88, p.y * 0.88, z_b))
	# Front & back flat rhombic caps
	_push_tri(st, front[0], front[1], front[2], Vector3.BACK)
	_push_tri(st, front[0], front[2], front[3], Vector3.BACK)
	_push_tri(st, back[0], back[2], back[1], Vector3.FORWARD)
	_push_tri(st, back[0], back[3], back[2], Vector3.FORWARD)
	# 4 beveled front & back chamfer facets catching Kintsugi-gold dihedral glints
	for i in range(4):
		var j: int = (i + 1) % 4
		var mid_r: Vector3 = (rim[i] + rim[j]) * 0.5
		var f_hint: Vector3 = (mid_r + Vector3(0.0, 0.0, 0.35)).normalized()
		var b_hint: Vector3 = (mid_r + Vector3(0.0, 0.0, -0.35)).normalized()
		_push_tri(st, rim[i], rim[j], front[j], f_hint)
		_push_tri(st, rim[i], front[j], front[i], f_hint)
		_push_tri(st, rim[i], back[j], rim[j], b_hint)
		_push_tri(st, rim[i], back[i], back[j], b_hint)
	return st.commit()


## Builds ONE shared beveled 3D Equilateral Triangle Plate mesh (XY plane, outward +Z) for the exact
## Buckminster Fuller VE Jitterbug (unit-edge Cuboctahedron/Octahedron circumradius r_tri = 1/sqrt(3)).
static func _make_ve_tri_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r_tri: float = (1.0 / sqrt(3.0)) * 0.96
	var z_f: float = 0.044
	var z_b: float = -0.030
	var rim: Array[Vector3] = [
		Vector3(r_tri, 0.0, 0.0),
		Vector3(-0.5 * r_tri, 0.8660254 * r_tri, 0.0),
		Vector3(-0.5 * r_tri, -0.8660254 * r_tri, 0.0),
	]
	var front: Array[Vector3] = []
	var back: Array[Vector3] = []
	for p: Vector3 in rim:
		front.append(Vector3(p.x * 0.80, p.y * 0.80, z_f))
		back.append(Vector3(p.x * 0.84, p.y * 0.84, z_b))
	_push_tri(st, front[0], front[1], front[2], Vector3.BACK)
	_push_tri(st, back[0], back[2], back[1], Vector3.FORWARD)
	for i in range(3):
		var j: int = (i + 1) % 3
		var mid_r: Vector3 = (rim[i] + rim[j]) * 0.5
		var f_hint: Vector3 = (mid_r + Vector3(0.0, 0.0, 0.35)).normalized()
		var b_hint: Vector3 = (mid_r + Vector3(0.0, 0.0, -0.35)).normalized()
		_push_tri(st, rim[i], rim[j], front[j], f_hint)
		_push_tri(st, rim[i], front[j], front[i], f_hint)
		_push_tri(st, rim[i], back[j], rim[j], b_hint)
		_push_tri(st, rim[i], back[i], back[j], b_hint)
	return st.commit()


## Builds Option 1 — Radial Piston Dual-Drive across BOTH the Head and all 6 Body Vertebrae (seg1..seg6):
## - Outer Shell: 12 beveled RD rhombic crystal plates exploding radially along exact dual normals
## - Inner Core:  Exact Buckminster Fuller 8-triangle / 6-strut VE Jitterbug twisting 0 deg <-> 56 deg
## - Dual Links:  12 telescoping cylindrical piston pins connecting every live VE vertex to its RD face center
func _build_rdve_dual_cells() -> void:
	# 1. Precompute exact orthonormal bases for the 12 RD faces (matching VE_REST_VERTS[0..11] 1-to-1)
	_rd_face_bases.clear()
	for f in range(12):
		var n: Vector3 = VE_REST_VERTS[f]
		var x_long := Vector3.ZERO
		if absf(n.z) < 0.1:
			x_long = Vector3(n.x, -n.y, 0.0).normalized()
		elif absf(n.y) < 0.1:
			x_long = Vector3(n.x, 0.0, -n.z).normalized()
		else:
			x_long = Vector3(0.0, n.y, -n.z).normalized()
		var y_short: Vector3 = n.cross(x_long).normalized()
		_rd_face_bases.append(Basis(x_long, y_short, n))

	# 2. Precompute exact Fuller Jitterbug octant frames for the 8 equilateral triangles
	_ve_oct_frames.clear()
	for sp: Dictionary in VE_OCT_TRI_SPECS:
		var raw_ids: Array = sp["ids"]
		var i0: int = int(raw_ids[0])
		var i1: int = int(raw_ids[1])
		var i2: int = int(raw_ids[2])
		var oct: Vector3 = sp["oct"] as Vector3
		var u: Vector3 = oct.normalized()
		var par: float = oct.x * oct.y * oct.z
		var c0: Vector3 = (VE_REST_VERTS[i0] + VE_REST_VERTS[i1] + VE_REST_VERTS[i2]) / 3.0
		var bx: Vector3 = (VE_REST_VERTS[i0] - c0).normalized()
		var by: Vector3 = u.cross(bx).normalized()
		if (VE_REST_VERTS[i1] - c0).dot(by) < 0.0:
			var tmp_i: int = i1
			i1 = i2
			i2 = tmp_i
		_ve_oct_frames.append({
			"ids": [i0, i1, i2],
			"u": u,
			"parity": par,
			"basis": Basis(bx, by, u),
		})

	# 3. Build shared unit meshes & materials ONCE (zero per-frame allocations!)
	_rd_plate_mesh = _make_rd_plate_mesh()
	_ve_tri_mesh = _make_ve_tri_mesh()
	_pin_mesh = CylinderMesh.new()
	_pin_mesh.top_radius = 0.0040
	_pin_mesh.bottom_radius = 0.0040
	_pin_mesh.height = 1.0
	_pin_mesh.radial_segments = 6
	_pin_mesh.rings = 1
	_strut_mesh_body = CylinderMesh.new()
	_strut_mesh_body.top_radius = 0.0068
	_strut_mesh_body.bottom_radius = 0.0068
	_strut_mesh_body.height = 1.0
	_strut_mesh_body.radial_segments = 6
	_strut_mesh_body.rings = 1

	_pin_mat_calm = Members.material(Color(0.54, 0.84, 0.94), true)
	_pin_mat_calm.metallic = 0.88
	_pin_mat_calm.roughness = 0.22
	_pin_mat_calm.emission_enabled = true
	_pin_mat_calm.emission = Color(0.26, 0.72, 0.88)
	_pin_mat_calm.emission_energy_multiplier = 0.38

	_pin_mat_mov = Members.material(Color(0.95, 0.84, 0.46), true)
	_pin_mat_mov.metallic = 0.92
	_pin_mat_mov.roughness = 0.18
	_pin_mat_mov.emission_enabled = true
	_pin_mat_mov.emission = Color(0.90, 0.74, 0.30)
	_pin_mat_mov.emission_energy_multiplier = 0.68

	# 4. Upgrade Head (_head_ve) with 8 translucent VE Jitterbug triangles + 12 Exploding Outer RD Plates + 12 Dual Pins
	_head_ve_tris.clear()
	_head_rd_plates.clear()
	_head_rd_pins.clear()
	if _head_ve != null:
		_head_ve_tri_mat = Members.material(Color(0.18, 0.80, 0.98, 0.36), true)
		_head_ve_tri_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_head_ve_tri_mat.metallic = 0.45
		_head_ve_tri_mat.roughness = 0.16
		_head_ve_tri_mat.emission_enabled = true
		_head_ve_tri_mat.emission = Color(0.14, 0.72, 0.98)
		_head_ve_tri_mat.emission_energy_multiplier = 0.72
		for ti in range(8):
			var tm := MeshInstance3D.new()
			tm.name = "HeadVETri_%d" % ti
			tm.mesh = _ve_tri_mesh
			tm.material_override = _head_ve_tri_mat
			tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_head_ve.add_child(tm)
			_head_ve_tris.append(tm)
		for f in range(12):
			var pm := MeshInstance3D.new()
			pm.name = "HeadRDPlate_%d" % f
			pm.mesh = _rd_plate_mesh
			pm.material_override = _glass_mat_head
			pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_head_ve.add_child(pm)
			_head_rd_plates.append(pm)
			var pin := MeshInstance3D.new()
			pin.name = "HeadDualPin_%d" % f
			pin.mesh = _pin_mesh
			pin.material_override = _pin_mat_calm
			pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_head_ve.add_child(pin)
			_head_rd_pins.append(pin)
		var head_mi: MeshInstance3D = _parts.get("head")
		if head_mi != null:
			# Hide old static single-mesh shell from rendering (layers=0) while keeping head_mi.visible & mesh intact!
			head_mi.layers = 0

	# 5. Build 6 Coupled RD-Explode x VE-Jitterbug Body Cells on carriers[1..6] (indexed by line_idx 0..5 = seg1..seg6)
	_body_cells.clear()
	if carriers.size() < 7:
		return
	for line_idx in range(6):
		var seg_num: int = line_idx + 1 # 1..6
		var ci: int = 6 - line_idx      # carriers[6]=seg1 .. carriers[1]=seg6
		var yang_mi: MeshInstance3D = _parts.get("seg%d_yang" % seg_num)
		var yin_mi: MeshInstance3D = _parts.get("seg%d_yin" % seg_num)
		var base_r: float = 0.175
		if yang_mi != null and yang_mi.mesh != null:
			var sz: Vector3 = yang_mi.get_aabb().size
			base_r = maxf(0.135, maxf(sz.x, maxf(sz.y, sz.z)) * 0.50)
			yang_mi.layers = 0
		if yin_mi != null:
			yin_mi.layers = 0
		var taper: float = BODY_TAPER[ci - 1]
		var r_rd: float = base_r * taper
		var r_ve: float = r_rd * VE_A * 0.94 # exact kissing fit inside the RD faces at e=0, alpha=0!

		var cell_root := Node3D.new()
		cell_root.name = "RDVECell_%d" % seg_num
		carriers[ci].add_child(cell_root)

		var ve_mat: StandardMaterial3D = Members.material(Color(0.22, 0.95, 1.0), true)
		ve_mat.metallic = 0.44
		ve_mat.roughness = 0.16
		ve_mat.clearcoat_enabled = true
		ve_mat.clearcoat = 0.85
		ve_mat.clearcoat_roughness = 0.12
		ve_mat.emission_enabled = true
		ve_mat.emission = Color(0.14, 0.86, 0.98)
		ve_mat.emission_energy_multiplier = 1.40

		var strut_mat: StandardMaterial3D = Members.material(Color(0.98, 0.82, 0.28), true)
		strut_mat.metallic = 0.88
		strut_mat.roughness = 0.18
		strut_mat.emission_enabled = true
		strut_mat.emission = Color(0.96, 0.76, 0.20)
		strut_mat.emission_energy_multiplier = 1.15

		var rd_plates: Array[MeshInstance3D] = []
		var pins: Array[MeshInstance3D] = []
		for f in range(12):
			var pl := MeshInstance3D.new()
			pl.name = "RDPlate_%d" % f
			pl.mesh = _rd_plate_mesh
			pl.material_override = _glass_mat
			pl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cell_root.add_child(pl)
			rd_plates.append(pl)

			var pin := MeshInstance3D.new()
			pin.name = "DualPin_%d" % f
			pin.mesh = _pin_mesh
			pin.material_override = _pin_mat_calm
			pin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cell_root.add_child(pin)
			pins.append(pin)

		var ve_tris: Array[MeshInstance3D] = []
		for ti in range(8):
			var tm := MeshInstance3D.new()
			tm.name = "VETri_%d" % ti
			tm.mesh = _ve_tri_mesh
			tm.material_override = ve_mat
			tm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cell_root.add_child(tm)
			ve_tris.append(tm)

		var struts: Array[MeshInstance3D] = []
		for si in range(6):
			var st_mi := MeshInstance3D.new()
			st_mi.name = "VEStrut_%d" % si
			st_mi.mesh = _strut_mesh_body
			st_mi.material_override = strut_mat
			st_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cell_root.add_child(st_mi)
			struts.append(st_mi)

		var pts: Array[Vector3] = []
		pts.resize(12)
		_body_cells.append({
			"root": cell_root,
			"r_rd": r_rd,
			"r_ve": r_ve,
			"rd_plates": rd_plates,
			"ve_tris": ve_tris,
			"pins": pins,
			"struts": struts,
			"ve_mat": ve_mat,
			"strut_mat": strut_mat,
			"pts": pts,
			"explode": 0.0,
			"alpha": 0.0,
		})
	_update_rdve_dual_cells()


## Updates all 6 Body RD-Explode x VE-Jitterbug cells every frame (zero allocation, C1 damped!):
## - 7 (Yang):       RD sealed (e=0.0)   + VE Cuboctahedron (0 deg)   -> solid cyan crystal
## - 8 (Yin):        RD exploded (e=1.0) + VE Octahedron (56 deg)     -> floating radial crown + coiled sapphire core
## - x6 (Yin->Yang): RD implodes (1->0)  + VE untwists (56->22.2->0)  -> champagne-gold fusion
## - o9 (Yang->Yin): RD explodes (0->1)  + VE coils (0->22.2->56)     -> champagne-gold burst
func _update_rdve_dual_cells(dt: float = 0.0) -> void:
	if _body_cells.size() < 6 or _ve_oct_frames.size() < 8 or _rd_face_bases.size() < 12:
		return
	var in_cast: bool = cast_mode or cast_morph > 0.25
	var has_focus: bool = in_cast and cast_focus_line >= 0
	var ying_line: int = (cast_focus_line + 3) % 6 if has_focus else -1
	var mid_flare: float = 1.0 - absf(cast_phase * 2.0 - 1.0)
	var r_tri_unit: float = 1.0 / sqrt(3.0)
	var c120: float = -0.5
	var s120: float = 0.8660254
	var k_kin: float = (1.0 - exp(-dt * 6.5)) if dt > 0.0 else 1.0

	for line_idx in range(6):
		var cell: Dictionary = _body_cells[line_idx]
		var r_rd: float = float(cell["r_rd"])
		var r_ve: float = float(cell["r_ve"])
		var target_explode: float = 0.0
		var target_twist: float = 0.0
		var is_mov: bool = false
		var is_ghost: bool = false
		var is_yang_now: bool = true
		var tv: int = 0

		if in_cast:
			tv = cast_throws[line_idx]
			if tv == 7:
				target_explode = 0.0
				target_twist = 0.0
				is_yang_now = true
			elif tv == 8:
				target_explode = 1.0
				target_twist = 1.0
				is_yang_now = false
			elif tv == 6:
				target_explode = 1.0 - cast_phase
				target_twist = 1.0 - cast_phase
				is_mov = true
				is_yang_now = cast_phase >= 0.50
			elif tv == 9:
				target_explode = cast_phase
				target_twist = cast_phase
				is_mov = true
				is_yang_now = cast_phase < 0.50
			else:
				target_explode = 0.28
				target_twist = 0.40
				is_ghost = true
		else:
			var is_fed: bool = ((fresh_bits >> line_idx) & 1) == 1
			var is_yang_b: bool = ((bits >> line_idx) & 1) == 1
			is_mov = (moving_line == line_idx)
			is_ghost = not is_fed
			is_yang_now = is_yang_b
			if is_mov:
				var p_mov: float = 0.5 - 0.5 * cos(_flow * 1.15)
				target_explode = p_mov
				target_twist = p_mov
			elif not is_fed:
				target_explode = 0.24
				target_twist = 0.38
			elif is_yang_b:
				target_explode = 0.02 + 0.02 * sin(_flow * 1.4 + float(line_idx))
				target_twist = 0.0
			else:
				target_explode = 0.88 + 0.05 * sin(_flow * 1.4 + float(line_idx))
				target_twist = 0.94

		var target_alpha: float = target_twist * deg_to_rad(56.0)
		var eff_k: float = 1.0 if (not bool(cell.get("inited", false)) or dt <= 0.0) else k_kin
		var explode: float = lerpf(float(cell["explode"]), target_explode, eff_k)
		var alpha: float = lerpf(float(cell["alpha"]), target_alpha, eff_k)
		cell["explode"] = explode
		cell["alpha"] = alpha
		cell["inited"] = true
		var twist_norm: float = clampf(alpha / deg_to_rad(56.0), 0.0, 1.0)

		var is_foc: bool = in_cast and (cast_focus_line == line_idx)
		var is_ying_p: bool = has_focus and (line_idx == ying_line)
		var focus_e: float = 1.45 if is_foc else (1.15 if is_ying_p else (0.38 if has_focus else 1.0))

		# 1. Exact Buckminster Fuller VE Jitterbug (8 beveled triangles + 12 live hinge vertices)
		var d_oct: float = sqrt(2.0 / 3.0) * cos(alpha)
		var ve_tris: Array = cell["ve_tris"]
		var pts: Array = cell["pts"]
		for fi in range(8):
			var fr: Dictionary = _ve_oct_frames[fi]
			var u: Vector3 = fr["u"] as Vector3
			var b0: Basis = fr["basis"] as Basis
			var par: float = float(fr["parity"])
			var rot_b: Basis = b0.rotated(u, par * alpha)
			var cen: Vector3 = u * (d_oct * r_ve)
			(ve_tris[fi] as MeshInstance3D).transform = Transform3D(rot_b.scaled(Vector3.ONE * r_ve), cen)
			var ids: Array = fr["ids"]
			var ax_x: Vector3 = rot_b.x * (r_tri_unit * r_ve)
			var ax_y: Vector3 = rot_b.y * (r_tri_unit * r_ve)
			pts[int(ids[0])] = cen + ax_x
			pts[int(ids[1])] = cen + ax_x * c120 + ax_y * s120
			pts[int(ids[2])] = cen + ax_x * c120 - ax_y * s120

		# 2. Six Floating Hollow-Core VE Struts inside the Jitterbug core
		var struts: Array = cell["struts"]
		for si in range(6):
			var pa: Vector3 = pts[int(VE_STRUT_PAIRS[si][0])] as Vector3
			var pb: Vector3 = pts[int(VE_STRUT_PAIRS[si][1])] as Vector3
			Members.endpoints(struts[si] as MeshInstance3D, pa, pb)

		# 3. Twelve Exploding Outer RD Crystal Plates + 12 Telescoping Dual Piston Pins
		var rd_plates: Array = cell["rd_plates"]
		var pins: Array = cell["pins"]
		var plate_sc: float = r_rd * (1.0 - explode * 0.08)
		var plate_dist: float = r_rd * (VE_A + explode * 0.38)
		var want_glass: ShaderMaterial = _glass_mat_gold if (is_mov or is_foc) else _glass_mat
		var want_pin: StandardMaterial3D = _pin_mat_mov if (is_mov or is_foc) else _pin_mat_calm
		for f in range(12):
			var n_f: Vector3 = VE_REST_VERTS[f]
			var c_rd: Vector3 = n_f * plate_dist
			var pl: MeshInstance3D = rd_plates[f] as MeshInstance3D
			pl.transform = Transform3D(_rd_face_bases[f].scaled(Vector3.ONE * plate_sc), c_rd)
			if pl.material_override != want_glass:
				pl.material_override = want_glass
			var pin: MeshInstance3D = pins[f] as MeshInstance3D
			var p_ve: Vector3 = pts[f] as Vector3
			if p_ve.distance_to(c_rd) > 0.005:
				pin.visible = true
				Members.endpoints(pin, p_ve, c_rd)
				if pin.material_override != want_pin:
					pin.material_override = want_pin
			else:
				pin.visible = false

		# 4. Update PBR Jewel Core & Golden Strut Illumination (restrained geometry-first shading + C1 damping)
		var ve_mat: StandardMaterial3D = cell["ve_mat"] as StandardMaterial3D
		var strut_mat: StandardMaterial3D = cell["strut_mat"] as StandardMaterial3D
		var tgt_ve_col: Color
		var tgt_ve_emi: Color
		var tgt_ve_e: float
		var tgt_st_col: Color
		var tgt_st_emi: Color
		var tgt_st_e: float
		if is_ghost:
			tgt_ve_col = Color(0.34, 0.44, 0.56)
			tgt_ve_emi = Color(0.14, 0.22, 0.32)
			tgt_ve_e = 0.14 * focus_e
			tgt_st_col = Color(0.46, 0.54, 0.64)
			tgt_st_emi = Color(0.20, 0.28, 0.38)
			tgt_st_e = 0.12 * focus_e
		elif is_mov:
			var gold_a := Color(0.92, 0.80, 0.40)
			var gold_b := Color(0.56, 0.82, 0.94)
			var gold_hi := Color(0.98, 0.92, 0.66)
			var base_m: Color = gold_a.lerp(gold_b, 0.24 * twist_norm if tv == 9 else 0.12 * twist_norm)
			tgt_ve_col = base_m.lerp(gold_hi, mid_flare * 0.42)
			tgt_ve_emi = Color(0.88, 0.74, 0.32).lerp(gold_hi, mid_flare * 0.32)
			tgt_ve_e = (0.38 + 0.18 * mid_flare) * focus_e
			tgt_st_col = Color(0.94, 0.84, 0.48)
			tgt_st_emi = Color(0.88, 0.76, 0.36)
			tgt_st_e = (0.42 + 0.14 * mid_flare) * focus_e
		elif is_yang_now:
			tgt_ve_col = Color(0.30, 0.82, 0.94)
			tgt_ve_emi = Color(0.18, 0.68, 0.84)
			tgt_ve_e = 0.26 * focus_e
			tgt_st_col = Color(0.90, 0.76, 0.38)
			tgt_st_emi = Color(0.84, 0.68, 0.30)
			tgt_st_e = 0.32 * focus_e
		else:
			tgt_ve_col = Color(0.24, 0.52, 0.88)
			tgt_ve_emi = Color(0.16, 0.42, 0.78)
			tgt_ve_e = 0.22 * focus_e
			tgt_st_col = Color(0.78, 0.70, 0.42)
			tgt_st_emi = Color(0.68, 0.58, 0.30)
			tgt_st_e = 0.28 * focus_e
		var k_col: float = (1.0 - exp(-dt * 6.0)) if (dt > 0.0 and cell.has("cur_ve_col")) else 1.0
		var cur_vc: Color = (cell.get("cur_ve_col", tgt_ve_col) as Color).lerp(tgt_ve_col, k_col)
		var cur_ve: Color = (cell.get("cur_ve_emi", tgt_ve_emi) as Color).lerp(tgt_ve_emi, k_col)
		var cur_ve_e: float = lerpf(float(cell.get("cur_ve_e", tgt_ve_e)), tgt_ve_e, k_col)
		var cur_sc: Color = (cell.get("cur_st_col", tgt_st_col) as Color).lerp(tgt_st_col, k_col)
		var cur_se: Color = (cell.get("cur_st_emi", tgt_st_emi) as Color).lerp(tgt_st_emi, k_col)
		var cur_st_e: float = lerpf(float(cell.get("cur_st_e", tgt_st_e)), tgt_st_e, k_col)
		cell["cur_ve_col"] = cur_vc
		cell["cur_ve_emi"] = cur_ve
		cell["cur_ve_e"] = cur_ve_e
		cell["cur_st_col"] = cur_sc
		cell["cur_st_emi"] = cur_se
		cell["cur_st_e"] = cur_st_e
		ve_mat.albedo_color = cur_vc
		ve_mat.emission = cur_ve
		ve_mat.emission_energy_multiplier = cur_ve_e
		strut_mat.albedo_color = cur_sc
		strut_mat.emission = cur_se
		strut_mat.emission_energy_multiplier = cur_st_e


## Shows the phase's parts, each segment in its line's form; every _yin hidden
## unless its line is yin, updates the Head VE Brain struts, and positions the skeleton on the Yin-Yang Torus.
func apply() -> void:
	var on: PackedStringArray = LungScript.visible_nodes(phase, bits)
	for n: String in _parts:
		(_parts[n] as Node3D).visible = on.has(n)
	if _head_ve != null:
		_head_ve.visible = phase >= 1
	_apply_moving_tint()
	place_body()
	_update_rdve_dual_cells()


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
	_update_head_ve_geometry(_flow, clip)


func shown() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for n: String in _parts:
		# (b179) the pearl leads the lóng: not one of its seven parts
		if n == "pearl":
			continue
		if (_parts[n] as Node3D).visible:
			out.append(n)
	out.sort()
	return out


## (b178) The framing box in Lung local space: a cube around the body's centre (the model is
## centred on the Lung's origin), so turning Hexy along its path never re-frames the camera.
func drawn_bounds() -> AABB:
	# the body swings inside it; the disc clips only a whipping tail tip
	var h: float = _body_half * 0.5
	return AABB(-Vector3.ONE * h, Vector3.ONE * (h * 2.0))


## The state's clip mode (a one-shot surge playing finishes first).
func play_state(state: String) -> void:
	_base_clip = LungScript.clip_for(state, bits)
	if state == "friend":
		play_once("surge")
		return
	if not LungScript.ONE_SHOT.has(clip):
		_play(_base_clip)


func play_once(c: String) -> void:
	_play(String(LungScript.ONE_SHOT_OF.get(c, c)))


## (b179) The clip names the mood (swim, coil, idle_hover); surge is the head's burst.
func _play(c: String) -> void:
	if c == clip:
		return
	clip = c
	if c == "surge":
		_surge_left = 0.9
		startle(0.6)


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


## (b179, owner: "it must behave like a dragon, head drives the movement, body follows!")
## THE HEAD DRIVES: only the head has a target (a point on the figure-eight, from the cube
## view); it steers toward it with a capped turn rate, a gliding speed with surges and a slight
## weave, so its trail is a smooth curve. THE BODY FOLLOWS: the head's past positions are a
## trail; part k (0 the head, 1..6 the line segments seg6..seg1) sits on it k * spacing behind
## the head, along the trail's tangent, banked by its curvature, with a small lateral wave that
## grows toward the tail and a flick on sharp turns. The seven RD parts ride Node3D carriers
## directly on those points (not the skeleton). All in the stage's plane (x right, y up, the
## camera looking down -z), in world units of 100 screen px.
const TRAIL_PARTS: Array[String] = ["head", "seg6", "seg5", "seg4", "seg3", "seg2", "seg1"]
## The whole body spans about this share of the screen width.
const BODY_SPAN_W: float = 0.5
## Parts overlap: the spacing is this share of a segment's size.
const OVERLAP: float = 0.62
const TURN_RATE: float = 2.4
const TRAIL_CAP: int = 600
var carriers: Array[Node3D] = []
var _carrier_size: float = 0.5
var _part_scale: float = 1.0
var scene_size: Vector2 = Vector2(4.12, 8.4)
var spacing: float = 0.3
var head_p: Vector2 = Vector2.ZERO
var head_ang: float = 0.0
var head_speed: float = 0.0
var target: Vector2 = Vector2.ZERO
var cube_keepout_c: Vector2 = Vector2.ZERO
var cube_keepout_r: float = 0.0
var _turn_now: float = 0.0
var _trail: PackedVector2Array = PackedVector2Array()
var _trail_head: int = 0
var _trail_n: int = 0
var _t: float = 0.0
var part_pos: Array[Vector2] = []
var part_tan: Array[Vector2] = []
var _pearl_mi: Node3D = null


## Each of the seven parts gets a carrier; its meshes (both line forms, the head with its face
## and VE brain) move onto it, keeping their rest look. The rest of the glb stays hidden.
func _setup_trail_body() -> void:
	if skel == null:
		return
	var sx := Transform3D.IDENTITY
	var n: Node = skel
	while n != null and n != model:
		if n is Node3D:
			sx = (n as Node3D).transform * sx
		n = n.get_parent()
	var groups: Array = [["head", "face"]]
	for i in range(6, 0, -1):
		groups.append(["seg%d_yang" % i, "seg%d_yin" % i])
	var sizes: float = 0.0
	for k in range(groups.size()):
		var c := Node3D.new()
		c.name = "Part%d" % k
		add_child(c)
		carriers.append(c)
		var anchor: Vector3 = Vector3.ZERO
		var first: bool = true
		for nm: String in groups[k]:
			var mi: MeshInstance3D = _parts.get(nm)
			if mi == null:
				continue
			var rest: Transform3D = sx * _rest_of(mi)
			if first:
				anchor = rest.origin
				first = false
				if k > 0:
					sizes += mi.get_aabb().get_longest_axis_size()
			mi.owner = null
			mi.reparent(c, false)
			mi.transform = Transform3D(rest.basis.orthonormalized(), rest.origin - anchor)
	_carrier_size = maxf(sizes / 6.0, 0.01)
	model.visible = false
	# (b179, owner: keep Gemini's design) the Sun pearl with its astrolabe leads ahead of the head
	# (the lóng chases it); the Moon pole follows behind the tail: both ride the trail too
	_pearl_mi = _parts.get("pearl")
	if _pearl_mi != null:
		_pearl_mi.owner = null
		_pearl_mi.reparent(self, false)
	if _moon_pole != null:
		_moon_pole.reparent(self, false)
	part_pos.resize(TRAIL_PARTS.size())
	part_tan.resize(TRAIL_PARTS.size())
	set_scene(scene_size)


## A part's rest transform in the skeleton's space (its bone's rest times its own offset).
func _rest_of(mi: Node3D) -> Transform3D:
	var p: Node = mi.get_parent()
	if p is BoneAttachment3D and skel != null:
		var bi: int = skel.find_bone((p as BoneAttachment3D).bone_name)
		if bi >= 0:
			return skel.get_bone_global_rest(bi) * mi.transform
	return mi.transform


## The stage's plane in world units; the body's spacing follows its width.
## Never resets an active curved trail so periodic tick refreshes / layout syncs never teleport the body!
func set_scene(world: Vector2) -> void:
	scene_size = world
	spacing = world.x * BODY_SPAN_W * 1.12 / float(TRAIL_PARTS.size() - 1) / 1.0
	_part_scale = spacing / OVERLAP / _carrier_size
	if _trail_n == 0:
		_reset_trail()


func set_target(world: Vector2) -> void:
	target = world


func set_cube_keepout(centre_world: Vector2, radius_world: float) -> void:
	cube_keepout_c = centre_world
	cube_keepout_r = maxf(0.0, radius_world)
	# On initial spawn (before swimming starts), place Hexy cleanly outside the Cube disc at the Moon saddle
	# instead of snapping outward from (0,0) on frame 1!
	if _t < 0.05 and cube_keepout_r > 0.01 and head_p.distance_to(cube_keepout_c) < cube_keepout_r:
		head_p = cube_keepout_c + Vector2(0.0, minf(cube_keepout_r + spacing * 0.75, scene_size.y * 0.44))
		head_ang = PI
		_reset_trail()
		_c_init = false


func _reset_trail() -> void:
	_trail.resize(TRAIL_CAP)
	_trail_n = 0
	_trail_head = 0
	var back := Vector2.from_angle(head_ang + PI)
	var steps: int = 40
	for i in range(steps, -1, -1):
		_trail_push(head_p + back * (spacing * float(TRAIL_PARTS.size()) * float(i) / float(steps)))


func _trail_push(p: Vector2) -> void:
	_trail_head = (_trail_head + 1) % TRAIL_CAP
	_trail[_trail_head] = p
	_trail_n = mini(_trail_n + 1, TRAIL_CAP)


## The head's steering step: turn toward the target at most TURN_RATE rad/s, a slight weave,
## glide with surges, never leaving the plane (the body stays on screen).
func steer(dt: float) -> void:
	_t += dt
	# the brain's latest command, eased at frame rate (a spring toward each beat's reading)
	var k: float = 1.0 - exp(-dt * 2.5)
	bias_now = lerpf(bias_now, drive_bias, k)
	arousal_now = lerpf(arousal_now, drive_arousal, k)
	gain_now = lerpf(gain_now, drive_gain, k)
	var to: Vector2 = target - head_p
	if cube_keepout_r > 0.01 and cast_morph < 0.25:
		# Triple-Loop Caduceus Cube-Exclusion Shield: deflects head smoothly along the Cube's outer bezel rim
		# so the dragon NEVER cuts chords across the inner Cube face!
		var rel_c: Vector2 = head_p - cube_keepout_c
		var d_c: float = rel_c.length()
		var guard_r: float = cube_keepout_r + spacing * 0.32
		if d_c < guard_r:
			var n_out: Vector2 = rel_c / maxf(d_c, 0.001) if d_c > 0.001 else Vector2.RIGHT
			var t_cw := Vector2(n_out.y, -n_out.x)
			if t_cw.dot(to) < 0.0:
				t_cw = -t_cw
			var push: float = clampf((guard_r - d_c) / maxf(spacing * 0.35, 0.05), 0.0, 1.0)
			to = to.lerp((t_cw * 0.85 + n_out * 0.55).normalized() * maxf(to.length(), spacing), push)
	else:
		# (b185) the whole lóng stays on screen: within a body length of an edge, the head turns
		# back toward the middle (the tail follows the head's trail, so the head keeps it in)
		var body_l: float = spacing * float(TRAIL_PARTS.size() - 1)
		var inner: Vector2 = (scene_size * 0.5 - Vector2.ONE * body_l).max(Vector2.ZERO)
		var over: Vector2 = Vector2(maxf(0.0, absf(head_p.x) - inner.x) * signf(head_p.x), maxf(0.0, absf(head_p.y) - inner.y) * signf(head_p.y))
		if over != Vector2.ZERO:
			to = to.lerp(-head_p, clampf(over.length() / maxf(body_l, 0.001), 0.0, 1.0))
	var dist: float = to.length()
	var turn: float = 0.0
	var rate: float = (TURN_RATE * 1.65 if cube_keepout_r > 0.01 else TURN_RATE) * gain_now
	if dist > 0.001:
		var diff: float = wrapf(to.angle() - head_ang, -PI, PI)
		turn = clampf(diff, -rate * dt, rate * dt)
	# the central complex's bump, left or right of its centre, bends the head's path
	turn += BIAS_TURN * bias_now * dt
	# a startle: the head flinches away (once per startle) and the body surges
	if _flinch_left > 0.0:
		var f: float = minf(_flinch_left, dt)
		_flinch_left -= f
		turn += _flinch_dir * FLINCH_RATE * f
	head_ang = wrapf(head_ang + turn, -PI, PI)
	_turn_now = lerpf(_turn_now, turn / maxf(dt, 0.001), 1.0 - exp(-dt * 6.0))
	var w: float = scene_size.x
	var want: float = clampf(dist * (1.35 if cube_keepout_r > 0.01 else 1.1), w * 0.12, w * 0.54) * (0.75 + 0.8 * arousal_now)
	head_speed = lerpf(head_speed, want, 1.0 - exp(-dt * 2.6))
	head_p += Vector2.from_angle(head_ang) * head_speed * dt
	if cube_keepout_r > 0.01 and cast_morph < 0.25:
		var rel_p: Vector2 = head_p - cube_keepout_c
		var dp: float = rel_p.length()
		if dp < cube_keepout_r:
			var np: Vector2 = rel_p / maxf(dp, 0.001) if dp > 0.001 else Vector2.RIGHT
			head_p = cube_keepout_c + np * cube_keepout_r
	var m: Vector2 = scene_size * 0.5 - Vector2.ONE * (spacing * 0.42 if cube_keepout_r > 0.01 else spacing * 0.8)
	head_p = head_p.clamp(-m, m)
	if head_p.distance_to(_trail[_trail_head]) > spacing * 0.06:
		_trail_push(head_p)


## (b180, owner: "use the fly brain to drive the animation") THE BRAIN DRIVES THE HEAD. Each
## ring beat hands the fly brain's own outputs (ring.gd fly_drive): the central complex's
## 8-sector bump and its coherence, the giant fibre's startle and the optic lobe's looming.
## The bump's left-right asymmetry bends the head's path, the coherence sets how firmly it
## turns, arousal (startle, looming, coherence) its speed; a new startle is a flinch and a
## surge. steer() eases toward these at frame rate; nothing here simulates a brain again.
const BIAS_TURN: float = 1.1
const FLINCH_RATE: float = 6.0
var drive_bias: float = 0.0
var drive_arousal: float = 0.3
var drive_gain: float = 1.0
var bias_now: float = 0.0
var arousal_now: float = 0.3
var gain_now: float = 1.0
var _flinch_left: float = 0.0
var _flinch_dir: float = 1.0
var _was_startled: bool = false


func set_drive(d: Variant) -> void:
	if not (d is Dictionary):
		return
	# (b201, b200 A22: six taps on a wandering Hexy missed it) while casting, Hexy holds still:
	# the fly brain's steering waits until the cast is over
	if cast_mode:
		drive_bias = 0.0
		drive_arousal = 0.0
		return
	var cx: Variant = (d as Dictionary).get("cx")
	if cx is Array and (cx as Array).size() == 8:
		var sx: float = 0.0
		var tot: float = 0.0
		for i in range(8):
			var a: float = maxf(float(cx[i]), 0.0) if (cx[i] is float or cx[i] is int) else 0.0
			sx += a * sin(TAU * float(i) / 8.0)
			tot += a
		drive_bias = clampf(sx / tot, -1.0, 1.0) if tot > 1e-6 else 0.0
	var coh: float = _num(d.get("coherence"), 0.5)
	var st: float = _num(d.get("startle"), 0.0)
	var loom: float = _num(d.get("looming"), 0.0)
	drive_gain = 0.6 + 0.8 * clampf(coh, 0.0, 1.0)
	drive_arousal = clampf(0.2 + 0.3 * coh + st + 0.5 * loom, 0.0, 1.5)
	var startled: bool = bool(d.get("is_startled", false)) or st > 0.5
	if startled and not _was_startled:
		startle(st)
	_was_startled = startled


## A startle: the head flinches away from its heading and the body surges.
func startle(intensity: float = 1.0) -> void:
	_flinch_dir = -signf(bias_now) if absf(bias_now) > 0.05 else (1.0 if randf() < 0.5 else -1.0)
	_flinch_left = 0.12 + 0.12 * clampf(intensity, 0.0, 1.0)
	head_speed = scene_size.x * (0.6 + 0.4 * clampf(intensity, 0.0, 1.0))


static func _num(v: Variant, dflt: float) -> float:
	return float(v) if (v is float or v is int) and is_finite(float(v)) else dflt


## ── THE CASTING COIL API ────────────────────────────────────────────────────

## Primary Hexagram H_A (64 states, bit i = line i+1), displayed by the 6 outer Body RD Cells seg1..seg6.
func cast_primary_bits() -> int:
	var ha: int = 0
	for i in range(6):
		var v: int = cast_throws[i]
		if v == 7 or v == 9:
			ha |= 1 << i
	return ha


## Relating / Future Hexagram H_B (64 states), displayed by the 6 inner Head Tensegrity VE Brain Struts.
func cast_relating_bits() -> int:
	var hb: int = 0
	for i in range(6):
		var v: int = cast_throws[i]
		if v == 6 or v == 7:
			hb |= 1 << i
	return hb


## Moving / Changing Line Mask M = H_A XOR H_B (64 states), displayed by the 6 Radial Qi Resonance Spokes.
func cast_moving_bits() -> int:
	var mv: int = 0
	for i in range(6):
		var v: int = cast_throws[i]
		if v == 6 or v == 9:
			mv |= 1 << i
	return mv




## Tap on Hexy: the torus opens into the casting coil (empty: the lines land from the cast
## engine through cast_land, one per shake), a tap on a landed segment focuses that line and
## its opposite partner, a tap on the head clears the focus, then returns to the torus.
func on_user_click(world_pt: Variant = null, _seed_ms: int = -1) -> Dictionary:
	_tap_ripple = 1.0
	if not cast_mode:
		cast_begin()
		return {"mode": "casting", "line": 0}
	if cast_count < 6:
		return {"mode": "casting", "line": cast_count}
	if world_pt is Vector2 and carriers.size() >= 7:
		var pt: Vector2 = world_pt as Vector2
		var hit_r: float = maxf(0.35, minf(scene_size.x, scene_size.y) * 0.14)
		for ci in range(1, 7):
			var cpos := Vector2(carriers[ci].position.x, carriers[ci].position.y)
			if pt.distance_to(cpos) <= hit_r:
				var line_idx: int = 6 - ci # carriers[1]=seg6 (line 5) .. carriers[6]=seg1 (line 0)
				if cast_focus_line != line_idx:
					cast_focus_line = line_idx
					_cast_pulse_line = line_idx
					_cast_pulse_amt = 1.0
					_sync_cast_to_body()
					return {"mode": "casting", "focused_line": line_idx + 1,
						"ying_partner": ((line_idx + 3) % 6) + 1, "throw": cast_throws[line_idx]}
				return {"mode": "casting", "focused_line": line_idx + 1, "throw": cast_throws[line_idx]}
	if cast_focus_line >= 0:
		cast_focus_line = -1
		_sync_cast_to_body()
		return {"mode": "casting", "focused_line": 0}
	cast_end()
	return {"mode": "torus"}


## The coil opens with no line yet.
func cast_begin() -> void:
	cast_mode = true
	cast_throws = [0, 0, 0, 0, 0, 0]
	cast_count = 0
	cast_focus_line = -1
	_sync_cast_to_body()


## One line lands (0 = bottom), its value 6/7/8/9 from the cast engine.
func cast_land(line_idx: int, value: int) -> void:
	if not cast_mode:
		cast_begin()
	if line_idx < 0 or line_idx > 5 or not (value in [6, 7, 8, 9]):
		return
	cast_throws[line_idx] = value
	cast_count = maxi(cast_count, line_idx + 1)
	_cast_pulse_line = line_idx
	_cast_pulse_amt = 1.0
	_sync_cast_to_body()


## Back to the torus, the cast kept on the body.
func cast_end() -> void:
	cast_mode = false
	cast_focus_line = -1
	_sync_cast_to_body()


func _sync_cast_to_body() -> void:
	var ha: int = cast_primary_bits()
	var mv: int = cast_moving_bits()
	var first_mov: int = -1
	for i in range(6):
		if ((mv >> i) & 1) == 1:
			first_mov = i
			break
	if bits != ha:
		bits = ha
	var on: PackedStringArray = LungScript.visible_nodes(phase, bits)
	for n: String in _parts:
		(_parts[n] as Node3D).visible = on.has(n)
	moving_line = first_mov
	_apply_moving_tint()


## Drives live directional 3D core metamorphosis in Casting Mode:
## - x6 (Old Yin -> Yang): twin Yin crystal breathes toward center and fuses into solid golden Yang at cast_phase >= 0.50!
## - o9 (Old Yang -> Yin): solid golden Yang crystal splits into twin golden-sapphire Yin plates at cast_phase >= 0.50!
## - 7 / 8 (Static lines): remain completely calm and invariant.
func _update_cast_metamorphosis() -> void:
	var in_cast: bool = cast_mode or cast_morph > 0.25
	if not in_cast:
		var on: PackedStringArray = LungScript.visible_nodes(phase, bits)
		for idx in range(1, 7):
			var yang_mi: MeshInstance3D = _parts.get("seg%d_yang" % idx)
			var yin_mi: MeshInstance3D = _parts.get("seg%d_yin" % idx)
			if yang_mi != null:
				yang_mi.visible = on.has("seg%d_yang" % idx)
			if yin_mi != null:
				yin_mi.visible = on.has("seg%d_yin" % idx)
		return
	var has_focus: bool = (cast_focus_line >= 0)
	var ying_line: int = (cast_focus_line + 3) % 6 if has_focus else -1
	var mid_flare: float = 1.0 - absf(cast_phase * 2.0 - 1.0) # peaks 1.0 right at the 0.50 polarity flip!
	for line_idx in range(6):
		var seg_num: int = line_idx + 1
		var tv: int = cast_throws[line_idx]
		var yang_mi: MeshInstance3D = _parts.get("seg%d_yang" % seg_num)
		var yin_mi: MeshInstance3D = _parts.get("seg%d_yin" % seg_num)
		var show_yang: bool = true
		if tv == 7:
			show_yang = true
		elif tv == 8:
			show_yang = false
		elif tv == 6:
			# x6 Fusing: Yin (0) -> Yang (1)
			show_yang = (cast_phase >= 0.50)
		elif tv == 9:
			# o9 Splitting: Yang (1) -> Yin (0)
			show_yang = (cast_phase < 0.50)
		else:
			show_yang = ((bits >> line_idx) & 1) == 1
		if yang_mi != null:
			yang_mi.visible = show_yang
		if yin_mi != null:
			yin_mi.visible = not show_yang
		var is_mov_c: bool = (tv == 6 or tv == 9)
		var is_foc: bool = (cast_focus_line == line_idx)
		var is_ying_p: bool = (has_focus and line_idx == ying_line)
		var focus_e: float = 1.45 if is_foc else (1.15 if is_ying_p else (0.38 if has_focus else 1.0))
		if line_idx < _yang_mats.size():
			var ym: StandardMaterial3D = _yang_mats[line_idx]
			if tv == 0:
				ym.albedo_color = Color(0.32, 0.42, 0.54)
				ym.emission = Color(0.10, 0.18, 0.28)
				ym.emission_energy_multiplier = 0.45 * focus_e
			elif is_mov_c:
				var gold_a := Color(1.0, 0.86, 0.26)
				var gold_hi := Color(1.0, 0.98, 0.72)
				ym.albedo_color = gold_a.lerp(gold_hi, mid_flare * 0.75)
				ym.emission = Color(1.0, 0.78, 0.18).lerp(gold_hi, mid_flare * 0.55)
				ym.emission_energy_multiplier = (1.85 + 0.95 * mid_flare) * focus_e
			else:
				ym.albedo_color = Color(0.22, 0.95, 1.0)
				ym.emission = Color(0.14, 0.86, 0.98)
				ym.emission_energy_multiplier = 1.35 * focus_e
		if line_idx < _yin_mats.size():
			var nm: StandardMaterial3D = _yin_mats[line_idx]
			if tv == 0:
				nm.albedo_color = Color(0.28, 0.36, 0.48)
				nm.emission = Color(0.08, 0.14, 0.24)
				nm.emission_energy_multiplier = 0.40 * focus_e
			elif is_mov_c:
				var col_m: Color = Color(1.0, 0.80, 0.28).lerp(Color(0.36, 0.82, 1.0), 0.30 if tv == 9 else 0.18)
				nm.albedo_color = col_m.lerp(Color(1.0, 0.96, 0.68), mid_flare * 0.65)
				nm.emission = Color(1.0, 0.74, 0.20).lerp(Color(0.30, 0.76, 1.0), 0.22 if tv == 9 else 0.08)
				nm.emission_energy_multiplier = (1.75 + 0.90 * mid_flare) * focus_e
			else:
				nm.albedo_color = Color(0.24, 0.56, 1.0)
				nm.emission = Color(0.18, 0.48, 0.98)
				nm.emission_energy_multiplier = 1.25 * focus_e


## Places the seven parts on the trail, smoothly morphing into the screen-filling Head-Centered
## 60-degree casting coil when cast_morph > 0 (C1 central-diff tangents, shortest-arc slerp, damped carriers).
func place_body(dt: float = 0.0) -> void:
	if carriers.is_empty():
		return
	var idx: int = _trail_head
	var prev: Vector2 = head_p
	var acc: float = 0.0
	var k: int = 0
	var n_parts: int = TRAIL_PARTS.size()
	part_pos[0] = head_p
	part_tan[0] = Vector2.from_angle(head_ang)
	k = 1
	var walked: int = 0
	while k < n_parts and walked < _trail_n - 1:
		var p: Vector2 = _trail[idx]
		var d: float = prev.distance_to(p)
		while k < n_parts and acc + d >= spacing * float(k):
			var f: float = (spacing * float(k) - acc) / maxf(d, 1e-6)
			part_pos[k] = prev.lerp(p, f)
			part_tan[k] = (prev - p).normalized() if d > 1e-6 else part_tan[k - 1]
			k += 1
		acc += d
		prev = p
		idx = (idx - 1 + TRAIL_CAP) % TRAIL_CAP
		walked += 1
	while k < n_parts:
		part_tan[k] = part_tan[k - 1]
		part_pos[k] = part_pos[k - 1] - part_tan[k] * spacing
		k += 1
	# (b185) the trail clamped: no carrier past the screen's edge, and keep trailing body segments
	# strictly outside the Cube's circular keep-out disc so they hug its outer bezel channel!
	var edge: Vector2 = scene_size * 0.5 - Vector2.ONE * (spacing * 0.36 if cube_keepout_r > 0.01 else spacing * 0.5)
	for j in range(1, n_parts):
		part_pos[j] = part_pos[j].clamp(-edge, edge)
		if cube_keepout_r > 0.01 and cast_morph < 0.25:
			var rel_j: Vector2 = part_pos[j] - cube_keepout_c
			var dj: float = rel_j.length()
			if dj < cube_keepout_r * 0.96:
				var nj: Vector2 = rel_j / maxf(dj, 0.001) if dj > 0.001 else Vector2.RIGHT
				part_pos[j] = (cube_keepout_c + nj * (cube_keepout_r * 0.96)).clamp(-edge, edge)
	# Smooth central-difference tangents computed AFTER clamping: zero chord-crossing jitter or roll twitch!
	for j in range(1, n_parts):
		var d_tan: Vector2 = (part_pos[j - 1] - part_pos[j + 1]) if j < n_parts - 1 else (part_pos[j - 1] - part_pos[j])
		if d_tan.length_squared() > 1e-6:
			part_tan[j] = d_tan.normalized()
	if _c_pos.size() != n_parts:
		_c_pos.resize(n_parts)
		_c_rot.resize(n_parts)
		_c_sc.resize(n_parts)
		_c_init = false
	var kp: float = (1.0 - exp(-dt * 18.0)) if (dt > 0.0 and _c_init) else 1.0
	var kr: float = (1.0 - exp(-dt * 14.0)) if (dt > 0.0 and _c_init) else 1.0
	var m_s: float = cast_morph * cast_morph * (3.0 - 2.0 * cast_morph)
	var cast_span: float = minf(scene_size.x, scene_size.y)
	var r_cast: float = cast_span * 0.365
	var head_cast_sc: float = maxf(_part_scale * 2.15, (cast_span * 0.32) / maxf(_carrier_size, 0.01))
	var body_cast_sc: float = maxf(_part_scale * 1.48, (cast_span * 0.175) / maxf(_carrier_size, 0.01))
	var n_last: float = float(n_parts - 1)
	for i in range(n_parts):
		var tan: Vector2 = part_tan[i]
		var lat := Vector2(-tan.y, tan.x)
		var g: float = float(i) / n_last
		var near_bezel: bool = (cube_keepout_r > 0.01 and absf(part_pos[i].y - cube_keepout_c.y) < cube_keepout_r * 0.85)
		var wave: float = spacing * (0.12 if near_bezel else 0.24) * g * sin(_flow * 1.9 - float(i) * 0.85)
		var flick: float = (spacing * (0.04 if near_bezel else 0.08) * clampf(_turn_now, -3.0, 3.0) * g * g) if i >= 4 else 0.0
		var p2: Vector2 = part_pos[i] + lat * (wave - flick)
		if cube_keepout_r > 0.01 and cast_morph < 0.25:
			var rel_w: Vector2 = p2 - cube_keepout_c
			var dw: float = rel_w.length()
			if dw < cube_keepout_r * 0.95:
				p2 = cube_keepout_c + (rel_w / maxf(dw, 0.001)) * (cube_keepout_r * 0.95)
		var t_next: Vector2 = part_tan[mini(i + 1, n_parts - 1)]
		var curv: float = tan.angle_to(part_tan[maxi(i - 1, 0)]) + t_next.angle_to(tan)
		var roll: float = clampf(curv * 1.05, -0.65, 0.65) + 0.20 * sin(_flow * 0.85 - float(i) * 0.5)
		var fwd := Vector3(tan.x, tan.y, 0.0)
		var up: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(fwd, roll)
		var x: Vector3 = up.cross(fwd).normalized()
		var breath: float = 1.0 + 0.035 * sin(_flow * 1.25 - float(i) * 0.65)
		if i >= 1 and moving_line == 6 - i:
			breath *= 1.06
		var torus_pos := Vector3(p2.x, p2.y, -0.02 * float(i))
		var torus_q: Quaternion = Basis(x, fwd.cross(x).normalized(), fwd).get_rotation_quaternion().normalized()
		var torus_sc: float = _part_scale * breath

		var target_pos: Vector3 = torus_pos
		var target_q: Quaternion = torus_q
		var target_sc: float = torus_sc
		if m_s > 0.001:
			var cast_pos: Vector3
			var cast_q: Quaternion
			var cast_sc: float
			if i == 0:
				cast_pos = Vector3(0.0, 0.0, 0.35)
				cast_q = Quaternion.from_euler(Vector3(0.18 + sin(_flow * 0.45) * 0.04, 0.12 + cos(_flow * 0.38) * 0.04, 0.0)).normalized()
				cast_sc = head_cast_sc * (1.0 + 0.025 * sin(_flow * 1.2) + _tap_ripple * 0.06)
			else:
				var line_idx: int = 6 - i
				var ang: float = deg_to_rad(CAST_HEX_DEG[i - 1]) + sin(_flow * 0.35) * 0.020
				var tv: int = cast_throws[line_idx]
				var is_ghost: bool = (tv == 0)
				var is_mov_c: bool = (tv == 6 or tv == 9)
				var is_next: bool = (cast_count == line_idx and cast_count < 6)
				var has_focus: bool = (cast_focus_line >= 0)
				var is_foc: bool = (cast_focus_line == line_idx)
				var is_ying_p: bool = (has_focus and line_idx == ((cast_focus_line + 3) % 6))
				var z_pop: float = 0.16 if is_foc else (0.06 if is_ying_p else (-0.06 if has_focus else 0.0))
				cast_pos = Vector3(cos(ang) * r_cast, sin(ang) * r_cast, 0.06 * sin(ang * 3.0 + _flow * 0.55) + z_pop)
				var tang_ring := Vector3(sin(ang), -cos(ang), 0.0)
				var out_rad := Vector3(cos(ang), sin(ang), 0.45).normalized()
				var side_ring: Vector3 = out_rad.cross(tang_ring).normalized()
				cast_q = Basis(side_ring, tang_ring.cross(side_ring).normalized(), tang_ring).get_rotation_quaternion().normalized()
				var mult_c: float = 0.68 if is_ghost else (1.08 + 0.03 * sin(_flow * 2.4) if is_mov_c else 1.0)
				if is_next:
					mult_c = 0.78 + 0.05 * sin(_flow * 2.6)
				if is_foc:
					mult_c *= 1.20
				elif is_ying_p:
					mult_c *= 1.08
				elif has_focus:
					mult_c *= 0.80
				cast_sc = body_cast_sc * mult_c
			if torus_q.dot(cast_q) < 0.0:
				cast_q = -cast_q
			target_pos = torus_pos.lerp(cast_pos, m_s)
			target_q = torus_q.slerp(cast_q, m_s).normalized()
			target_sc = lerpf(torus_sc, cast_sc, m_s)

		if kp >= 0.999:
			_c_pos[i] = target_pos
			_c_rot[i] = target_q
			_c_sc[i] = target_sc
		else:
			var cur_q: Quaternion = _c_rot[i]
			if cur_q.dot(target_q) < 0.0:
				target_q = -target_q
			_c_pos[i] = _c_pos[i].lerp(target_pos, kp)
			_c_rot[i] = cur_q.slerp(target_q, kr).normalized()
			_c_sc[i] = lerpf(_c_sc[i], target_sc, kr)
		carriers[i].transform = Transform3D(Basis(_c_rot[i]).scaled(Vector3.ONE * _c_sc[i]), _c_pos[i])
	_c_init = true

	# Geometry-first Casting Mode: keep external o/x halo rings & crosses hidden
	if _cast_glyph_rings.size() == 6 and _cast_glyph_crosses.size() == 6:
		for line_idx in range(6):
			_cast_glyph_rings[line_idx].visible = false
			_cast_glyph_crosses[line_idx].visible = false

	var lead: Vector2 = head_p + Vector2.from_angle(head_ang) * spacing * 1.6
	var bob: Vector2 = Vector2(0.0, spacing * 0.14 * sin(_flow * 1.55))
	var pole_fade: float = clampf(1.0 - m_s * 1.85, 0.0, 1.0)
	if _pearl_mi != null:
		_pearl_mi.visible = phase >= 0 and pole_fade > 0.01
		var pp_torus := Vector3(lead.x + bob.x, lead.y + bob.y, 0.05)
		var pp_cast := Vector3(r_cast * 1.05, r_cast * 1.05, 0.10)
		var pp_fin: Vector3 = pp_torus.lerp(pp_cast, m_s)
		var sc_p: float = lerpf(_part_scale, body_cast_sc * 0.72, m_s) * pole_fade
		_pearl_mi.transform = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * maxf(sc_p, 0.001)), pp_fin)
	if _moon_pole != null:
		var tail: Vector2 = part_pos[part_pos.size() - 1] - part_tan[part_tan.size() - 1] * spacing * 1.4 - bob
		_moon_pole.visible = phase >= 1 and pole_fade > 0.01
		var mp_torus := Vector3(tail.x, tail.y, -0.2)
		var mp_cast := Vector3(-r_cast * 1.05, -r_cast * 1.05, -0.10)
		var mp_fin: Vector3 = mp_torus.lerp(mp_cast, m_s)
		var sc_m: float = lerpf(_part_scale, body_cast_sc * 0.72, m_s) * pole_fade
		_moon_pole.transform = Transform3D(Basis.from_euler(Vector3(-_flow * 0.35, _flow * 0.55, _flow * 0.22)).scaled(Vector3.ONE * maxf(sc_m, 0.001)), mp_fin)

	# Sleek architectural Radial Spokes (restrained thin struts + single subtle directional dot on changing lines)
	if _cast_spokes.size() == 6 and _cast_spoke_beads.size() == 6 * SPOKE_BEADS_PER_LINE and carriers.size() >= 7:
		var hc: Vector3 = carriers[0].position
		var has_focus_s: bool = (cast_focus_line >= 0)
		var ying_s: int = (cast_focus_line + 3) % 6 if has_focus_s else -1
		for ci in range(1, 7):
			var line_idx: int = 6 - ci
			var sp_rod: MeshInstance3D = _cast_spokes[line_idx]
			var sp_mat: StandardMaterial3D = _cast_spoke_mats[line_idx]
			var bead_base: int = line_idx * SPOKE_BEADS_PER_LINE
			if m_s <= 0.06:
				sp_rod.visible = false
				for bi in range(SPOKE_BEADS_PER_LINE):
					_cast_spoke_beads[bead_base + bi].visible = false
				continue
			sp_rod.visible = true
			var bp: Vector3 = carriers[ci].position
			var dir_r: Vector3 = (bp - hc).normalized()
			var p_start: Vector3 = hc + dir_r * (cast_span * 0.165)
			var p_end: Vector3 = bp - dir_r * (cast_span * 0.115)
			if p_start.distance_to(p_end) < 0.02:
				sp_rod.visible = false
				for bi in range(SPOKE_BEADS_PER_LINE):
					_cast_spoke_beads[bead_base + bi].visible = false
				continue
			Members.endpoints(sp_rod, p_start, p_end)
			var tv: int = cast_throws[line_idx]
			var is_mov_c: bool = (tv == 6 or tv == 9)
			var is_foc_s: bool = (cast_focus_line == line_idx)
			var is_ying_s: bool = (has_focus_s and line_idx == ying_s)
			var dim_a: float = 1.0 if (not has_focus_s or is_foc_s or is_ying_s) else 0.22
			var rad_mult: float = 0.92 if (is_mov_c or is_foc_s) else (0.65 if is_ying_s else (0.52 if tv != 0 else 0.30))
			sp_rod.scale = Vector3(sp_rod.scale.x * rad_mult, sp_rod.scale.y, sp_rod.scale.z * rad_mult)
			for bi in range(SPOKE_BEADS_PER_LINE):
				_cast_spoke_beads[bead_base + bi].visible = false
			if tv == 0:
				sp_mat.albedo_color = Color(0.42, 0.52, 0.64, 0.20 * m_s * dim_a)
				sp_mat.emission = Color(0.24, 0.34, 0.46)
				sp_mat.emission_energy_multiplier = 0.15
			elif is_mov_c:
				var is_old_yin: bool = (tv == 6)
				sp_mat.albedo_color = Color(0.88, 0.78, 0.46, 0.72 * m_s * dim_a)
				sp_mat.emission = Color(0.82, 0.70, 0.36)
				sp_mat.emission_energy_multiplier = (0.48 if is_foc_s else 0.35) * dim_a
				var bd: MeshInstance3D = _cast_spoke_beads[bead_base]
				var bd_mat: StandardMaterial3D = _cast_spoke_bead_mats[bead_base]
				bd.visible = dim_a > 0.3
				var t_raw: float = fmod(_flow * 0.48 + float(line_idx) * 0.17, 1.0)
				var prog: float = t_raw if is_old_yin else (1.0 - t_raw)
				bd.position = p_start.lerp(p_end, prog)
				bd.scale = Vector3.ONE * 0.62 * m_s
				bd_mat.albedo_color = Color(0.94, 0.84, 0.50) if is_old_yin else Color(0.68, 0.86, 0.96)
				bd_mat.emission = bd_mat.albedo_color
				bd_mat.emission_energy_multiplier = 0.65 * dim_a
			else:
				sp_mat.albedo_color = Color(0.46, 0.68, 0.84, 0.42 * m_s * dim_a)
				sp_mat.emission = Color(0.32, 0.56, 0.74)
				sp_mat.emission_energy_multiplier = 0.24 * dim_a


## The head's place in the stage's plane, for the cube view's taps.
func head_world() -> Vector2:
	if carriers.size() > 0:
		return Vector2(carriers[0].position.x, carriers[0].position.y)
	return head_p


## Animates the 4 articulated RD Dragon Limbs and 4-Talon Claws with C1 damped swimming gait
## plus dynamic Pole-Reaching IK blend on the inner foreclaw as Hexy rounds the Sun/Moon poles.
func _animate_dragon_limbs(flow_s: float, st_key: String, dt: float = 0.0) -> void:
	var n_l: int = _limb_roots.size()
	if _limb_cur_sh.size() != n_l:
		_limb_cur_sh.resize(n_l)
		_limb_cur_el.resize(n_l)
		_limb_cur_pw.resize(n_l)
	var is_rest: bool = (st_key == "coil")
	var is_chase: bool = (st_key == "swim" or st_key == "surge")
	var kl: float = (1.0 - exp(-dt * 7.5)) if dt > 0.0 else 1.0
	for i in range(n_l):
		var side: float = 1.0 if (i % 2) == 0 else -1.0
		var is_fore: bool = i < 2
		var diag_phase: float = 0.0 if (i == 0 or i == 3) else PI
		var swing: float = sin(flow_s * 2.1 + diag_phase) * (0.06 if (is_rest or cast_morph > 0.5) else 0.24)
		var pole_reach: float = 0.0
		if is_fore and not is_rest and cast_morph < 0.5:
			var inward: float = clampf(-_turn_now * 0.6 * side, 0.0, 1.0)
			pole_reach = (-0.42 * inward - 0.30 * _tap_ripple) * (1.0 - cast_morph * 2.0)
		var reach: float = (-0.26 if (is_chase and is_fore) else (0.26 if is_rest else 0.10)) + pole_reach
		var splay: float = lerpf(0.32 if is_rest else 0.56, 0.38, cast_morph) * side
		var t_sh := Vector3(reach + swing, side * 0.14 * cos(flow_s * 2.1 + diag_phase), splay)
		var t_el := Vector3(-0.55 + 0.16 * cos(flow_s * 2.1 + diag_phase) - (0.22 if is_rest else 0.0) - pole_reach * 0.32, side * 0.15, -side * 0.22)
		var t_pw := Vector3(0.28 + 0.18 * sin(flow_s * 2.1 + diag_phase) + (0.22 if is_chase else 0.0) - pole_reach * 0.40, 0.0, 0.0)
		_limb_cur_sh[i] = _limb_cur_sh[i].lerp(t_sh, kl)
		_limb_cur_el[i] = _limb_cur_el[i].lerp(t_el, kl)
		_limb_cur_pw[i] = _limb_cur_pw[i].lerp(t_pw, kl)
		_limb_roots[i].rotation = _limb_cur_sh[i]
		if i < _limb_elbows.size():
			_limb_elbows[i].rotation = _limb_cur_el[i]
		if i < _limb_paws.size():
			_limb_paws[i].rotation = _limb_cur_pw[i]


## Draws the Inter-Vertebral Tensegrity Spine Collars in Torus mode and ONLY a clean minimalist
## hexagon perimeter (+ subtle focused Ying chord) in Casting Mode so geometry stays uncluttered.
func _draw_meridian(vis_count: int, flow_s: float) -> void:
	if _meridian_mesh == null:
		return
	_meridian_mesh.clear_surfaces()
	if vis_count <= 1:
		return
	_meridian_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	if cast_morph < 0.25:
		var t_alpha: float = 1.0 - cast_morph * 4.0
		for k in range(vis_count - 1):
			var pa: Vector3 = _node_pos[k]
			var pb: Vector3 = _node_pos[k + 1]
			var tang: Vector3 = (pb - pa).normalized()
			if tang.length_squared() < 1e-5:
				continue
			var ref_u: Vector3 = Vector3.RIGHT if absf(tang.dot(Vector3.UP)) > 0.9 else Vector3.UP
			var lat: Vector3 = tang.cross(ref_u).normalized()
			var up_v: Vector3 = lat.cross(tang).normalized()
			var r_col: float = spacing * (0.19 if k < 5 else 0.11)
			var seg_num: int = 6 - k
			var is_mov: bool = (seg_num >= 1 and seg_num <= 6 and moving_line == (seg_num - 1))
			var c_main: Color = Color(0.92, 0.80, 0.44, 0.82 * t_alpha) if is_mov else Color(0.45, 0.78, 0.94, 0.65 * t_alpha)
			_meridian_mesh.surface_set_color(c_main)
			_meridian_mesh.surface_add_vertex(pa)
			_meridian_mesh.surface_add_vertex(pb)
			var offs: Array[Vector3] = [up_v * r_col, -up_v * r_col, lat * r_col, -lat * r_col]
			var c_gold := Color(0.88, 0.78, 0.46, 0.48 * t_alpha)
			var c_x := Color(0.42, 0.76, 0.92, 0.42 * t_alpha)
			for oi in range(4):
				var o_cur: Vector3 = offs[oi]
				var o_opp: Vector3 = offs[oi ^ 1]
				_meridian_mesh.surface_set_color(c_gold)
				_meridian_mesh.surface_add_vertex(pa + o_cur)
				_meridian_mesh.surface_add_vertex(pb + o_cur)
				_meridian_mesh.surface_set_color(c_x)
				_meridian_mesh.surface_add_vertex(pa + o_cur * 0.78)
				_meridian_mesh.surface_add_vertex(pb + o_opp * 0.78)
	if cast_morph > 0.15 and vis_count >= 7:
		var c_hex := Color(0.68, 0.80, 0.90, 0.34 * cast_morph)
		for hi in range(6):
			var a_i: int = 1 + hi
			var b_i: int = 1 + ((hi + 1) % 6)
			_meridian_mesh.surface_set_color(c_hex)
			_meridian_mesh.surface_add_vertex(_node_pos[a_i])
			_meridian_mesh.surface_add_vertex(_node_pos[b_i])
		if cast_focus_line >= 0:
			var pair_i: int = (5 - cast_focus_line) % 3
			var c_ying := Color(0.92, 0.82, 0.48, 0.72 * cast_morph)
			_meridian_mesh.surface_set_color(c_ying)
			_meridian_mesh.surface_add_vertex(_node_pos[1 + pair_i])
			_meridian_mesh.surface_add_vertex(_node_pos[4 + pair_i])
	var pulse_a: float = 0.32 + 0.12 * sin(flow_s * 3.0)
	var target_3d := Vector3(target.x, target.y, 0.0)
	var d_target: float = _node_pos[0].distance_to(target_3d)
	if cast_morph < 0.25 and d_target > spacing * 0.65 and d_target < spacing * 3.2:
		var arc_col: Color = Color(0.92, 0.80, 0.44, pulse_a) if target.x >= 0.0 else Color(0.46, 0.78, 0.94, pulse_a)
		var mid_arc: Vector3 = (_node_pos[0] + target_3d) * 0.5 + Vector3(0.0, 0.0, 0.08)
		_meridian_mesh.surface_set_color(arc_col)
		_meridian_mesh.surface_add_vertex(_node_pos[0])
		_meridian_mesh.surface_add_vertex(mid_arc)
		_meridian_mesh.surface_set_color(arc_col)
		_meridian_mesh.surface_add_vertex(mid_arc)
		_meridian_mesh.surface_add_vertex(target_3d)
	_meridian_mesh.surface_end()


## Each frame: fluid continuous monotonic phase, C1 damped kinematics & shortest-arc quaternions.
func _process(delta: float) -> void:
	if model == null:
		return
	var w = wire
	var spd: float = w.speed if w != null else 1.0
	var dt: float = clampf(delta, 0.0, 0.10)
	# (b188 restore) monotonic continuous clocks: zero wrapf snap ever
	_flow += dt * clampf(spd, 0.4, 2.0) * 1.45
	_cast_clock += dt * 1.15
	_tap_ripple = maxf(0.0, _tap_ripple - dt * 1.4)
	_cast_pulse_amt = maxf(0.0, _cast_pulse_amt - dt * 1.6)
	var target_m: float = 1.0 if cast_mode else 0.0
	cast_morph = lerpf(cast_morph, target_m, 1.0 - exp(-dt * 5.8))
	if absf(cast_morph - target_m) < 0.001:
		cast_morph = target_m
	cast_phase = 0.5 - 0.5 * cos(_cast_clock)
	if _surge_left > 0.0:
		_surge_left -= dt
		if _surge_left <= 0.0:
			_on_finished(&"surge")
	# (b202, owner: cast taps missed a gliding Hexy) once a cast starts Hexy stops at once, no glide
	var swim_gate: float = 0.0 if cast_mode else clampf(1.0 - cast_morph * 1.15, 0.0, 1.0)
	if swim_gate > 0.001:
		var sub: int = 1 + int(dt / 0.033)
		var eff_dt: float = dt * (1.0 if clip != "coil" else 0.55) * clampf(spd, 0.5, 1.6) * swim_gate / float(sub)
		for i in range(sub):
			steer(eff_dt)
	place_body(dt)
	_update_cast_metamorphosis()
	_update_rdve_dual_cells(dt)
	# Sync inter-vertebral tensegrity spine collars, Qi bead, dorsal fins, tail fan, and reaching limbs
	for ci in range(mini(carriers.size(), _node_pos.size())):
		_node_pos[ci] = carriers[ci].position
	_draw_meridian(carriers.size(), _flow)
	_animate_dragon_limbs(_flow, clip, dt)
	if _qi_bead != null and carriers.size() >= 2:
		var qi_fade: float = clampf(1.0 - cast_morph * 2.2, 0.0, 1.0)
		_qi_bead.visible = qi_fade > 0.01
		var qt: float = fmod(_flow * 1.20, float(carriers.size() - 1))
		var qi: int = clampi(int(floor(qt)), 0, carriers.size() - 2)
		var qf: float = qt - float(qi)
		_qi_bead.position = carriers[qi].position.lerp(carriers[qi + 1].position, qf)
		_qi_bead.scale = Vector3.ONE * _part_scale * qi_fade
	if _tail_fan != null:
		_tail_fan.rotation = Vector3(0.0, sin(_flow * 2.8) * 0.22 + clampf(_turn_now * 0.16, -0.32, 0.32), cos(_flow * 1.8) * 0.10)
	for fi in range(_dorsal_fin_mats.size()):
		var seg_line_idx: int = 5 - fi
		var is_mov: bool = (((cast_moving_bits() >> seg_line_idx) & 1) == 1) if (cast_mode or cast_morph > 0.2) else (moving_line == seg_line_idx)
		var ripple_boost: float = _tap_ripple * maxf(0.0, sin(_flow * 10.0 - float(fi) * 0.9))
		var base_c: Color = Color(0.90, 0.78, 0.44, 0.72) if is_mov else Color(0.46, 0.76, 0.92, 0.58)
		var fin_c: Color = base_c.lerp(Color(0.96, 0.88, 0.56, 0.85), clampf(ripple_boost, 0.0, 1.0))
		_dorsal_fin_mats[fi].albedo_color = fin_c
		_dorsal_fin_mats[fi].emission = Color(fin_c.r, fin_c.g, fin_c.b)
		_dorsal_fin_mats[fi].emission_energy_multiplier = 0.42 if is_mov else 0.22
	if _pearl_ve != null:
		_pearl_ve.rotation = Vector3(_flow * 0.55, -_flow * 0.85, _flow * 0.38)
	if _head_ve != null:
		_update_head_ve_geometry(_flow, clip, dt)
		# (b188 restore) the head turns by integrated unit quaternions: no Euler spin-back when
		# casting starts or ends, at any flow
		var free_k: float = 1.0 - cast_morph
		var dq := Quaternion.from_euler(Vector3(0.32 * dt * free_k, 0.58 * dt * free_k, 0.14 * cos(_flow * 0.5) * dt * free_k))
		_head_ve_q = (_head_ve_q * dq).normalized()
		if cast_morph > 0.01:
			# canonical (1,1,1) isometric hexagonal Cuboctahedron view in Casting Mode
			var q_cast := Quaternion.from_euler(Vector3(0.615 + sin(_flow * 0.38) * 0.06, PI * 0.25 + cos(_flow * 0.32) * 0.06, 0.0)).normalized()
			if _head_ve_q.dot(q_cast) < 0.0:
				q_cast = -q_cast
			_head_ve_q = _head_ve_q.slerp(q_cast, (1.0 - exp(-dt * 5.5)) * cast_morph).normalized()
		_head_ve.quaternion = _head_ve_q
	if w == null:
		return
	brain_glow = clampf(w.glow_now(), 0.0, 1.0)
	if cast_mode or cast_morph > 0.25:
		return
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
				_yang_mats[idx].emission_energy_multiplier = 1.45 * mult
			if idx < _yin_mats.size():
				_yin_mats[idx].emission_energy_multiplier = 1.30 * mult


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
