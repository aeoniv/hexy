extends SceneTree
## OWN TEST (mc1): THE BEARING LEAN (scripts/creature/drive.gd leaned()).
##   toward   a Hexy asked about or chatted with at the glance's bearing: the
##            gravity the body reads leans that way (top = -z, right = +x)
##   add      the phone's tilt and the bearing lean add
##   bound    the sum is bounded to one g across the screen
##   none     no Hexy (or no bearing): the tilt alone, or null with no tilt

const Drive = preload("res://scripts/creature/drive.gd")

var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok


func _initialize() -> void:
	var tc: Dictionary = {"peer": "a Hexy near", "since_ms": null, "asking": true, "bearing": 90.0, "lines": []}
	var d: Dictionary = Drive.of({"together_chat": tc}, 0)
	var g: Vector3 = d.gravity
	check(d.lean_bearing == 90.0 and g.x > 3.0 and absf(g.z) < 0.01, "a Hexy to the right: the body leans right (%s)" % str(g))
	tc.bearing = 0.0
	g = Drive.of({"together_chat": tc}, 0).gravity
	check(g.z < -3.0 and absf(g.x) < 0.01, "a Hexy at the top: the body leans toward the top")
	var tilt: Vector3 = Vector3(2.0, -9.0, 1.0)
	g = Drive.of({"together_chat": tc, "gravity": tilt}, 0).gravity
	check(is_equal_approx(g.x, 2.0) and is_equal_approx(g.z, 1.0 - Drive.BEARING_LEAN * Drive.G) and g.y == -9.0, "the tilt and the lean add")
	g = Drive.of({"together_chat": tc, "gravity": Vector3(0.0, 0.0, -9.81)}, 0).gravity
	check(Vector2(g.x, g.z).length() <= Drive.G + 1e-4, "bounded to one g")
	tc.asking = false
	check(Drive.of({"together_chat": tc}, 0).gravity == null, "neither asked nor chatting: no lean")
	tc.since_ms = 100
	tc.bearing = null
	check(Drive.of({"together_chat": tc, "gravity": tilt}, 0).gravity == tilt, "no bearing: the tilt alone")
	check(Drive.of({}, 0).gravity == null and Drive.of({}, 0).lean_bearing == null, "nothing held: null")
	quit(1 if failed else 0)
