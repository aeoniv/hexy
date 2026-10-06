extends RefCounted
## Cylinder local Y endpoints are the actual rendered members.
static func material(color: Color, lit: bool = false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
	if lit:
		m.metallic = 0.85
		m.roughness = 0.25
	return m


static func rod(parent: Node3D, label: String, radius: float, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.name = label
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = 1.0
	mesh.radial_segments = 8
	mesh.rings = 1
	n.mesh = mesh
	n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)
	return n


static func endpoints(n: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	n.transform = span(a, b)


## A unit cylinder (local Y, height 1) stretched from a to b.
static func span(a: Vector3, b: Vector3) -> Transform3D:
	var y: Vector3 = (b - a).normalized()
	var x: Vector3 = y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.UP).normalized()
	return Transform3D(Basis(x, y * a.distance_to(b), x.cross(y)), (a + b) * 0.5)


static func tip(parent: Node3D, label: String, at: Vector3, radius: float, mat: Material) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	n.name = label
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	n.mesh = mesh
	n.material_override = mat
	n.position = at
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(n)
	return n
