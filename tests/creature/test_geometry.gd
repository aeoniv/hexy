extends SceneTree
const Ball = preload("res://scripts/creature/creature_ball_3d.gd")
const Body = preload("res://scripts/creature/hexy_character_3d.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func ends(rod: MeshInstance3D) -> Array[Vector3]:
	var half: float = (rod.mesh as CylinderMesh).height * 0.5
	return [rod.transform * Vector3(0,-half,0), rod.transform * Vector3(0,half,0)]


func corners(mesh: Mesh) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for v: Vector3 in mesh.get_mesh_arrays()[Mesh.ARRAY_VERTEX]:
		if not out.any(func(p: Vector3) -> bool: return p.distance_to(v) < 0.000001):
			out.append(v)
	return out


func _initialize() -> void:
	var ball = Ball.new()
	var actual_tips: Array[Vector3] = []
	for child in ball.get_children():
		if child is MeshInstance3D and child.mesh is SphereMesh:
			actual_tips.append(child.position)
	check(actual_tips.size() == 12 and ball.struts.size() == 6 and ball.cords.size() == 24, "built brain: 12 sphere tips, 6 struts, 24 cords")
	var members: Array = ball.struts + ball.cords
	var edge_set: Dictionary = {}
	var degree: Array[int] = []
	degree.resize(12)
	# The vector equilibrium (Ball.rest_vertices, radius 1): 24 cords are its edges, all as long
	# as its radius; 6 struts are the diagonals of its 6 square faces, sqrt(2) times a cord; each
	# tip holds 4 cords and 1 strut (degree 5), every tip in exactly one strut.
	var cord_len: float = ends(ball.cords[0])[0].distance_to(ends(ball.cords[0])[1])
	var length: float = ends(ball.struts[0])[0].distance_to(ends(ball.struts[0])[1])
	var equal: bool = is_equal_approx(cord_len, Ball.SCALE) and is_equal_approx(length, Ball.SCALE * sqrt(2.0))
	var attached: bool = true
	var cord_degree: Array[int] = []
	cord_degree.resize(12)
	for member in members:
		var ab: Array[Vector3] = ends(member)
		var is_strut: bool = ball.struts.has(member)
		equal = equal and is_equal_approx(ab[0].distance_to(ab[1]), length if is_strut else cord_len)
		var ids: Array[int] = []
		for endpoint in ab:
			var found: int = -1
			for i in range(actual_tips.size()):
				if actual_tips[i].distance_to(endpoint) < 0.00001:
					found = i
			attached = attached and found >= 0
			if found >= 0:
				degree[found] += 1
				if not is_strut:
					cord_degree[found] += 1
				ids.append(found)
		ids.sort()
		edge_set[str(ids)] = true
	check(attached and equal and edge_set.size() == 30 and degree.all(func(n: int) -> bool: return n == 5)
		and cord_degree.all(func(n: int) -> bool: return n == 4),
		"built brain (vector equilibrium): 30 unique rest edges, 24 equal cords (4 at each tip) and 6 equal square-face diagonal struts (sqrt 2 x a cord, 1 at each tip)")
	var centre := Vector3.ZERO
	for point in actual_tips:
		centre += point
	check(centre.length() < 0.00001, "brain tips centred")
	for line in range(6):
		var before: Array[Transform3D] = []
		for strut in ball.struts:
			before.append(strut.transform)
		var values: Array = [null,null,null,null,null,null]
		values[line] = true
		ball.set_lines(values)
		var isolated: bool = true
		for i in range(6):
			isolated = isolated and (ball.struts[i].transform.is_equal_approx(before[i]) if i != line else is_equal_approx(ball.struts[i].basis.y.length(), length + Ball.EXTENSION * Ball.SCALE))
		values[line] = false
		ball.set_lines(values)
		isolated = isolated and is_equal_approx(ball.struts[line].basis.y.length(), length - Ball.EXTENSION * Ball.SCALE)
		check(isolated, "line %d alone controls strut %d, +/- EXTENSION (%.2f of a radius)" % [line+1, line+1, Ball.EXTENSION])
		ball.set_lines([])
		var mat: StandardMaterial3D = ball.struts[line].material_override
		var mark: Node3D = ball.absent_marks[line]
		var small_x: bool = mark.visible and mark.get_child_count() == 2
		for slash: MeshInstance3D in mark.get_children():
			small_x = small_x and slash.visible and slash.basis.y.length() < length * 0.2
		check(ball.struts[line].get_meta("absent") and not ball.struts[line].visible and small_x and mark.position.distance_to(ball.struts[line].position) < 0.00001, "absent line %d: hidden measured strut, short X at its centre" % [line+1])
	ball.free()
	var body = Body.new()
	check(body.cells.size() == 11, "eleven original part meshes loaded")
	var joints_ok: bool = true
	for part: String in body.joints:
		if part == "head": continue
		var joint: Node3D = body.joints[part]
		joints_ok = joints_ok and joint.tips.size()==14 and joint.struts.size()==3 and joint.cords.size()==24
		for tip: Transform3D in joint.tips.slice(6):
			joints_ok = joints_ok and tip.origin.abs().is_equal_approx(Vector3.ONE * 0.15)
	check(joints_ok, "ten inner rhombic joints: 14 tips, 3 struts, 24 cords, exact half hubs")
	var distinct: Dictionary = {}
	var mirror: bool = true
	var grid: bool = true
	for cell: Node3D in body.cells.values():
		var p: Vector3 = cell.position / 0.055
		distinct[str(p)] = true
		grid = grid and p.is_equal_approx(p.round()) and posmod(roundi(p.x+p.y+p.z),2) == 0
		mirror = mirror and body.cells.values().any(func(c: Node3D) -> bool: return c.position.is_equal_approx(Vector3(-cell.position.x,cell.position.y,cell.position.z)))
	check(distinct.size() == 11 and grid and mirror, "eleven distinct even-parity FCC points; left/right reflection")
	var regular: bool = true
	for shell: MeshInstance3D in body.shells.values():
		var points: Array[Vector3] = corners(shell.mesh)
		var poles: int = 0
		var hubs: int = 0
		for p in points:
			var q: Vector3 = p / 0.055
			if is_equal_approx(q.length_squared(), 1.0): poles += 1
			if q.abs().is_equal_approx(Vector3.ONE * 0.5): hubs += 1
		var arrays: Array = shell.mesh.get_mesh_arrays()
		var vs: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var ix := PackedInt32Array()
		for i in range(vs.size()): ix.append(i)
		var planes: Dictionary = {}
		for i in range(0, ix.size(), 3):
			var normal: Vector3 = (vs[ix[i+1]]-vs[ix[i]]).cross(vs[ix[i+2]]-vs[ix[i]]).normalized()
			var key: Vector3i = Vector3i((normal * 1000).round())
			planes[key] = int(planes.get(key,0)) + 1
		if points.size()!=14 or poles!=6 or hubs!=8 or planes.size()!=12:
			print("DIAGNOSTIC shell ",shell.get_parent().name," corners ",points.size()," poles ",poles," hubs ",hubs," planes ",planes)
		regular = regular and points.size()==14 and poles==6 and hubs==8 and planes.size()==12
		regular = regular and planes.values().all(func(n: int) -> bool: return n==2)
	check(regular, "K1: every built shell has 6 poles, 8 exact half hubs, 12 planar two-triangle rhombi")
	var sharing: bool = true
	for link: MeshInstance3D in body.links:
		var ab: Array[Vector3] = ends(link)
		var delta: Vector3 = (ab[1]-ab[0]).abs() / 0.055
		sharing = sharing and is_equal_approx(delta.length_squared(),2.0) and is_equal_approx(delta.x+delta.y+delta.z,2.0)
		var common: int = 0
		var shell_a: MeshInstance3D
		var shell_b: MeshInstance3D
		for part: String in body.cells:
			if body.cells[part].position.is_equal_approx(ab[0]): shell_a=body.shells[part]
			if body.cells[part].position.is_equal_approx(ab[1]): shell_b=body.shells[part]
		for a in corners(shell_a.mesh):
			for b in corners(shell_b.mesh):
				if (a+ab[0]).distance_to(b+ab[1]) < 0.00001: common += 1
		sharing = sharing and common==4
	check(body.links.size()==10 and sharing, "all ten original links join four coincident face corners")
	# Separating face planes of the actual oriented meshes (not bounding boxes).
	var separated: bool = true
	var names: Array = body.cells.keys()
	for i in range(names.size()):
		for j in range(i+1,names.size()):
			var a: MeshInstance3D = body.shells[names[i]]
			var b: MeshInstance3D = body.shells[names[j]]
			var verts: PackedVector3Array = a.mesh.get_mesh_arrays()[Mesh.ARRAY_VERTEX]
			var normals := PackedVector3Array()
			for triangle in range(0, verts.size(), 3):
				normals.append((verts[triangle+2]-verts[triangle]).cross(verts[triangle+1]-verts[triangle]).normalized())
			var found: bool = false
			for n in normals:
				var hi: float = -INF
				var lo: float = INF
				for v in corners(a.mesh): hi=maxf(hi,n.dot(v+a.get_parent().position))
				for v in corners(b.mesh): lo=minf(lo,n.dot(v+b.get_parent().position))
				if hi <= lo + 0.000001: found=true
			if not found: print("DIAGNOSTIC overlapping pair ",names[i]," ",names[j])
			separated = separated and found
	check(separated, "no two rendered cells overlap: separating mesh-face plane for every pair")
	body.free()
	quit(1 if failed else 0)
