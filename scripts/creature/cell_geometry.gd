extends RefCounted
## Original part topology, expressed in equal FCC cell units instead of the
## source's unequal sizes and overlapping, baked rotations/translations.
const HALF_WIDTH: float = 0.055
const RD_VERTICES: Array[Vector3] = [Vector3(1,0,0), Vector3(-1,0,0), Vector3(0,1,0), Vector3(0,-1,0),
	Vector3(0,0,1), Vector3(0,0,-1), Vector3(0.5,0.5,0.5), Vector3(-0.5,0.5,0.5),
	Vector3(0.5,-0.5,0.5), Vector3(-0.5,-0.5,0.5), Vector3(0.5,0.5,-0.5), Vector3(-0.5,0.5,-0.5),
	Vector3(0.5,-0.5,-0.5), Vector3(-0.5,-0.5,-0.5)]
const RD_CORDS: Array = [[0,6],[0,8],[0,10],[0,12],[1,7],[1,9],[1,11],[1,13],
	[2,6],[2,7],[2,10],[2,11],[3,8],[3,9],[3,12],[3,13],
	[4,6],[4,7],[4,8],[4,9],[5,10],[5,11],[5,12],[5,13]]


static func part_mesh(part: String) -> PrimitiveMesh:
	# These Resources are losslessly decoded from the original compact parts
	# by the external creature-import tool. ResourceLoader works after Android .res remapping.
	var source: Resource = load("res://assets/creature/parts/%s.tres" % part)
	var unique: PackedVector3Array = source.vertices.duplicate()
	var indices: PackedInt32Array = source.indices
	var centre := Vector3.ZERO
	for v in unique:
		centre += v
	centre /= unique.size()
	var poles: Array[Vector3] = []
	var radius: float = 0.0
	for v in unique:
		radius = maxf(radius, v.distance_to(centre))
	for v in unique:
		if v.distance_to(centre) > radius * 0.95:
			poles.append((v - centre).normalized())
	assert(poles.size() == 6, "Original cell must have six poles")
	var x: Vector3 = poles[0]
	var y := Vector3.ZERO
	for p in poles:
		if absf(x.dot(p)) < 0.01:
			y = (p - x * x.dot(p)).normalized()
			break
	var inverse: Basis = Basis(x, y, x.cross(y)).transposed()
	for i in range(unique.size()):
		var v: Vector3 = inverse * (unique[i] - centre) / radius
		# Remove import quantization; K1: cubic hubs are exactly 1/2.
		unique[i] = v.snapped(Vector3.ONE * 0.5) * HALF_WIDTH
	var out = preload("res://scripts/creature/cell_mesh.gd").new()
	for i in range(0, indices.size(), 3):
		var a: Vector3 = unique[indices[i]]
		var b: Vector3 = unique[indices[i+1]]
		var c: Vector3 = unique[indices[i+2]]
		var normal: Vector3 = (c-a).cross(b-a).normalized()
		# The original right arm has one reversed triangle in its shadow mesh.
		if normal.dot((a+b+c)/3.0) < 0.0:
			var swap: Vector3 = b
			b = c
			c = swap
			normal = -normal
		out.vertices.append_array(PackedVector3Array([a,b,c]))
		out.normals.append_array(PackedVector3Array([normal,normal,normal]))
	return out


static func glass() -> StandardMaterial3D:
	# Recreated source glass material on the face-sharing character shells.
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.15, 0.72, 0.88, 0.16)
	mat.roughness = 0.22
	mat.metallic = 0.08
	mat.clearcoat_enabled = true
	mat.clearcoat = 1.0
	mat.clearcoat_roughness = 0.08
	mat.rim_enabled = true
	mat.rim = 0.70
	mat.rim_tint = 0.45
	return mat
