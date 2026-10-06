extends Node3D
## Original CreatureBall3D icosahedron; no third shape (K7).
const Members = preload("res://scripts/creature/members.gd")
const PHI: float = 1.618033988749895
const SCALE: float = 0.44
const STRUT_PAIRS: Array = [[0, 1], [2, 3], [4, 5], [6, 7], [8, 9], [10, 11]]
const CORDS: Array = [[0, 5], [0, 7], [0, 10], [0, 11], [1, 5], [1, 7], [1, 8], [1, 9],
	[2, 4], [2, 6], [2, 10], [2, 11], [3, 4], [3, 6], [3, 8], [3, 9],
	[4, 9], [4, 11], [5, 9], [5, 11], [6, 8], [6, 10], [7, 8], [7, 10]]
var tips: Array[MeshInstance3D] = []
var struts: Array[MeshInstance3D] = []
var absent_marks: Array[Node3D] = []
var cords: Array[MeshInstance3D] = []
var lines: Array = [null, null, null, null, null, null]
var heading: Variant = null
var yaw: float = 0.0
var corners: Array = []


static func rest_vertices() -> Array[Vector3]:
	return [Vector3(-0.5, PHI * 0.5, 0), Vector3(0.5, PHI * 0.5, 0),
		Vector3(-0.5, -PHI * 0.5, 0), Vector3(0.5, -PHI * 0.5, 0),
		Vector3(0, -0.5, PHI * 0.5), Vector3(0, 0.5, PHI * 0.5),
		Vector3(0, -0.5, -PHI * 0.5), Vector3(0, 0.5, -PHI * 0.5),
		Vector3(PHI * 0.5, 0, -0.5), Vector3(PHI * 0.5, 0, 0.5),
		Vector3(-PHI * 0.5, 0, -0.5), Vector3(-PHI * 0.5, 0, 0.5)]


func _init() -> void:
	var cyan: StandardMaterial3D = Members.material(Color("33e6ff"))
	for i in range(12):
		var tip: MeshInstance3D = Members.tip(self, "Tip%d" % i, Vector3.ZERO, 0.034, cyan)
		tip.material_override = cyan.duplicate()
		tips.append(tip)
	for i in range(6):
		struts.append(Members.rod(self, "Strut%d" % i, 0.024, Members.material(Color("595959"), true)))
		var mark := Node3D.new()
		mark.name = "Absent%d" % i
		add_child(mark)
		for j in range(2):
			Members.rod(mark, "Slash%d" % j, 0.003, Members.material(Color("8b9eae")))
		absent_marks.append(mark)
	for i in range(24):
		cords.append(Members.rod(self, "Cord%d" % i, 0.004, Members.material(Color("33d9ff"))))
	set_lines(lines.duplicate())
	advance(0.0)

func set_corners(lit: Array, tip_corner: Array[int]) -> void:
	corners = lit.duplicate()
	for i in range(mini(tips.size(), tip_corner.size())):
		var on: bool = corners.has(tip_corner[i])
		var mat: StandardMaterial3D = tips[i].material_override
		mat.emission_enabled = true
		mat.emission = Color("33e6ff")
		mat.emission_energy_multiplier = 2.0 if on else 0.35


## null means unknown: a small X at the member centre, with no measured span.
func set_lines(values: Array) -> void:
	var points: Array[Vector3] = rest_vertices()
	for i in range(6):
		var v: Variant = values[i] if i < values.size() else null
		lines[i] = v if v is bool else null
		var a: int = STRUT_PAIRS[i][0]
		var b: int = STRUT_PAIRS[i][1]
		var mid: Vector3 = (points[a] + points[b]) * 0.5
		var delta: Vector3 = (points[b] - points[a]) * 0.5
		var factor: float = 1.0 if lines[i] == null else (1.15 if lines[i] else 0.85)
		points[a] = (mid - delta * factor) * SCALE
		points[b] = (mid + delta * factor) * SCALE
		var mat: StandardMaterial3D = struts[i].material_override
		mat.albedo_color = Color("595959") if lines[i] == null else (Color("f5bd38") if lines[i] else Color("33a6f2"))
		mat.emission_enabled = lines[i] != null
		mat.emission = Color("d9941f") if lines[i] == true else Color("1a73cc")
		mat.emission_energy_multiplier = 1.2 if lines[i] == true else 1.0
		struts[i].set_meta("absent", lines[i] == null)
		struts[i].visible = lines[i] != null
		absent_marks[i].visible = lines[i] == null
		absent_marks[i].position = mid * SCALE
		var slash: float = 0.016
		Members.endpoints(absent_marks[i].get_child(0), Vector3(-slash,-slash,0), Vector3(slash,slash,0))
		Members.endpoints(absent_marks[i].get_child(1), Vector3(-slash,slash,0), Vector3(slash,-slash,0))
	for i in range(12):
		tips[i].position = points[i]
	for i in range(6):
		Members.endpoints(struts[i], points[STRUT_PAIRS[i][0]], points[STRUT_PAIRS[i][1]])
	for i in range(24):
		Members.endpoints(cords[i], points[CORDS[i][0]], points[CORDS[i][1]])


## K4: no per-frame spin or pitch accumulation; only a supplied heading.
func advance(delta: float) -> void:
	if heading != null:
		yaw = lerp_angle(yaw, float(heading), 1.0 - exp(-6.0 * maxf(0.0, delta)))
	rotation = Vector3(-0.25, yaw, 0.0)


func _process(delta: float) -> void:
	advance(delta)
