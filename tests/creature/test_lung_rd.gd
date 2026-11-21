extends SceneTree
## (b173, owner: "ensure hexy has the RD as head and body and the tensegrity VE as the brain")
## the head and every body segment are rhombic dodecahedron shells (12 rhombic faces; yang solid
## plates, yin split faces); the brain inside the head is a vector equilibrium (12 vertices,
## 24 edges, 6 struts) wired to the hexagram and the wires' glow.

const Body := preload("res://scripts/creature/lung_body.gd")
var failures: int = 0


func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var faces: Array = Body.rd_faces()
	check(faces.size() == 12, "the RD has 12 faces")
	var rhombic: bool = true
	var verts: Dictionary = {}
	for f: Dictionary in faces:
		var q: Array = f["quad"]
		var s: float = (q[0] as Vector3).distance_to(q[1])
		for i in range(4):
			verts[(q[i] as Vector3).snapped(Vector3.ONE * 0.001)] = true
			rhombic = rhombic and absf((q[i] as Vector3).distance_to(q[(i + 1) % 4]) - s) < 0.0001
			rhombic = rhombic and absf(((q[i] as Vector3) - (q[0] as Vector3)).dot(f["n"])) < 0.0001
		var d1: float = (q[0] as Vector3).distance_to(q[2])
		var d2: float = (q[1] as Vector3).distance_to(q[3])
		rhombic = rhombic and absf(d1 / d2 - sqrt(2.0)) < 0.001
	check(rhombic, "each face a planar rhombus, equal sides, diagonals in ratio sqrt 2")
	check(verts.size() == 14, "14 vertices (cube 8 + octahedron 6): %d" % verts.size())

	var b = Body.new()
	root.add_child(b)
	var names: Array[String] = ["head"]
	for k in range(1, 7):
		names.append("seg%d_yang" % k)
		names.append("seg%d_yin" % k)
	for nm: String in names:
		var mi: MeshInstance3D = b._parts.get(nm)
		check(mi != null and mi.has_meta("rd") and Body.face_count(mi.mesh, 0) == 12, "%s is an RD shell with 12 faces (%d)" % [nm, Body.face_count(mi.mesh, 0) if mi != null else -1])
	var yang: MeshInstance3D = b._parts["seg3_yang"]
	var yin: MeshInstance3D = b._parts["seg3_yin"]
	var va: PackedVector3Array = yang.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var vb: PackedVector3Array = yin.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	# yang: the two triangles of a face share their diagonal; yin: they are drawn apart
	var shared_a: int = 0
	var shared_b: int = 0
	for i in range(3):
		for j in range(3, 6):
			if va[i].distance_to(va[j]) < 0.0001:
				shared_a += 1
			if vb[i].distance_to(vb[j]) < 0.0001:
				shared_b += 1
	check(shared_a == 2 and shared_b == 0, "yang plates solid (diagonal shared), yin faces split (%d, %d)" % [shared_a, shared_b])

	# the brain: VE inside the head
	check(b._head_ve != null and b._head_ve.get_parent() == b._parts["head"], "the brain lives inside the head's RD")
	check(b._head_tips.size() == 12 and Body.VE_REST_VERTS.size() == 12, "the VE: 12 vertices")
	check(b._head_cords.size() == 24 and Body.VE_CORDS.size() == 24, "the VE: 24 edges")
	var unique: Dictionary = {}
	var unit: bool = true
	for e: Array in Body.VE_CORDS:
		unique[Vector2i(mini(e[0], e[1]), maxi(e[0], e[1]))] = true
		unit = unit and absf(Body.VE_REST_VERTS[e[0]].distance_to(Body.VE_REST_VERTS[e[1]]) - 1.0) < 0.001
	check(unique.size() == 24 and unit, "24 distinct edges, all one length (the cuboctahedron)")
	var deg: Array = []
	deg.resize(12)
	deg.fill(0)
	for e: Array in Body.VE_CORDS:
		deg[e[0]] += 1
		deg[e[1]] += 1
	check(deg.all(func(x: int) -> bool: return x == 4), "every vertex meets 4 edges")
	check(b._head_struts.size() == 6, "6 tensegrity struts")
	# wired: the moving line lights its strut
	b.set_bits(63)
	b.set_moving(2)
	var lit: Color = (b._head_strut_mats[2] as StandardMaterial3D).albedo_color
	var other: Color = (b._head_strut_mats[0] as StandardMaterial3D).albedo_color
	check(lit != other, "the moving line's strut brightens")
	var p0: Vector3 = b._head_ve_pts[0]
	b.brain_glow = 1.0
	b._update_head_ve_geometry(PI / 4.8, "float_idle")
	var p1: Vector3 = b._head_ve_pts[0]
	b.brain_glow = 0.0
	b._update_head_ve_geometry(PI / 4.8, "float_idle")
	check(p1.distance_to(b._head_ve_pts[0]) > 0.0001, "the brain breathes deeper with the wires' glow")
	b.queue_free()
	await process_frame
	quit(1 if failures else 0)
