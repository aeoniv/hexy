extends Node3D
## Original joint: 3 axial struts, 14 tips, 24 pole-to-hub cords, hubs at 1/2.
const Geometry = preload("res://scripts/creature/cell_geometry.gd")
const Members = preload("res://scripts/creature/members.gd")
var tips: Array[MeshInstance3D] = []
var struts: Array[MeshInstance3D] = []
var cords: Array[MeshInstance3D] = []


func _init() -> void:
	var cyan: StandardMaterial3D = Members.material(Color("33e6ff"))
	var metal: StandardMaterial3D = Members.material(Color("33a6f2"), true)
	for i in range(14):
		tips.append(Members.tip(self, "Tip%d" % i, Geometry.RD_VERTICES[i] * 0.30, 0.018, cyan))
	for i in range(3):
		var rod: MeshInstance3D = Members.rod(self, "Strut%d" % i, 0.013, metal)
		Members.endpoints(rod, tips[i * 2].position, tips[i * 2 + 1].position)
		struts.append(rod)
	for i in range(24):
		var cord: MeshInstance3D = Members.rod(self, "Cord%d" % i, 0.004, cyan)
		Members.endpoints(cord, tips[Geometry.RD_CORDS[i][0]].position, tips[Geometry.RD_CORDS[i][1]].position)
		cords.append(cord)
