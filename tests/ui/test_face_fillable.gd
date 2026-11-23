extends SceneTree
## (b194, b187: 3,125 "Invalid polygon data, triangulation failed" from face.gd) a degenerate
## polygon is never filled; a real one is.
const FaceScript = preload("res://ui/face.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	check(FaceScript.fillable(PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(0, 10)])), "a triangle fills")
	check(not FaceScript.fillable(PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])), "two points do not")
	check(not FaceScript.fillable(PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(10, 0)])), "a line of points (no area) does not")
	check(not FaceScript.fillable(PackedVector2Array([Vector2(0, 0), Vector2(NAN, 0), Vector2(0, 10)])), "a NaN point does not")
	check(not FaceScript.fillable(PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])), "a self-crossing bow does not")
	quit(1 if failed else 0)
