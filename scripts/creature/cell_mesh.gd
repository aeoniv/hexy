extends PrimitiveMesh
## Keep the source-derived surface readable with Godot's dummy/headless driver.
## PrimitiveMesh owns the same arrays it sends to the real renderer.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()


func _create_mesh_array() -> Array:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	return arrays
