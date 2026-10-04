extends Node3D
const Geometry = preload("res://scripts/creature/cell_geometry.gd")
const Members = preload("res://scripts/creature/members.gd")
const Joint = preload("res://scripts/creature/rd_tensegrity_joint_3d.gd")
const Ball = preload("res://scripts/creature/creature_ball_3d.gd")
enum Growth { EGG, HATCHLING, PUP, COMPANION, ELDER }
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
const LINKS: Array = [["pelvis","chest_neck"], ["chest_neck","head"],
	["chest_neck","shoulder_left"], ["chest_neck","shoulder_right"],
	["shoulder_left","arm_left"], ["shoulder_right","arm_right"],
	["pelvis","thigh_left"], ["pelvis","thigh_right"],
	["thigh_left","foot_left"], ["thigh_right","foot_right"]]
var growth: int = Growth.EGG
var cells: Dictionary = {}
var shells: Dictionary = {}
var joints: Dictionary = {}
var links: Array[MeshInstance3D] = []
var brain: Node3D


func _init() -> void:
	var glass: StandardMaterial3D = Geometry.glass()
	for row in CELLS:
		var part: String = row[0]
		var cell := Node3D.new()
		cell.name = part
		cell.position = Vector3(row[1]) * Geometry.HALF_WIDTH
		add_child(cell)
		cells[part] = cell
		var shell := MeshInstance3D.new()
		shell.name = "Shell"
		shell.mesh = Geometry.part_mesh(part)
		shell.material_override = glass
		shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cell.add_child(shell)
		shells[part] = shell
		var joint: Node3D = Ball.new() if part == "head" else Joint.new()
		joint.name = "Brain" if part == "head" else "Joint"
		joint.scale = Vector3.ONE * Geometry.HALF_WIDTH
		cell.add_child(joint)
		joints[part] = joint
		if part == "head":
			brain = joint
	for pair in LINKS:
		var rod: MeshInstance3D = Members.rod(self, "%s_%s" % pair, 0.0005, Members.material(Color("33d9ff")))
		Members.endpoints(rod, cells[pair[0]].position, cells[pair[1]].position)
		links.append(rod)
	set_growth(Growth.EGG)


func set_growth(g: int) -> void:
	growth = clampi(g, Growth.EGG, Growth.ELDER)
	for row in CELLS:
		cells[row[0]].visible = int(row[2]) <= growth
	for i in range(LINKS.size()):
		links[i].visible = cells[LINKS[i][0]].visible and cells[LINKS[i][1]].visible


func visible_bounds() -> AABB:
	var out: AABB = AABB(cells.head.position, Vector3.ZERO)
	for cell: Node3D in cells.values():
		if cell.visible:
			out = out.expand(cell.position - Vector3.ONE * Geometry.HALF_WIDTH)
			out = out.expand(cell.position + Vector3.ONE * Geometry.HALF_WIDTH)
	return out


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
