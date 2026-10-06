extends SceneTree
## (cr1) The original's tensegrity carried into 01: the structure counts and
## rest lengths, a bounded physics step, each driven input moving its part,
## and the five growth phases gating cells, joints and ligaments.
const Stage = preload("res://scripts/creature/stage.gd")
const Ball = preload("res://scripts/creature/creature_ball_3d.gd")
const Joint = preload("res://scripts/creature/rd_tensegrity_joint_3d.gd")
const Body = preload("res://scripts/creature/hexy_character_3d.gd")
const Drive = preload("res://scripts/creature/drive.gd")
var failed: bool = false
var fails: Array[String] = []


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
	if not ok:
		fails.append(label)


func length(rod: MeshInstance3D) -> float:
	return rod.basis.y.length()


func snapshot(nodes: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for n: Node3D in nodes:
		out.append(n.position)
	return out


func moved(a: Array[Vector3], b: Array[Vector3]) -> bool:
	for i in range(a.size()):
		if not a[i].is_equal_approx(b[i]):
			return true
	return false


func run_steps(node: Object, seconds: float, dt: float = 1.0 / 30.0) -> void:
	var t: float = 0.0
	while t < seconds:
		node.step(dt)
		t += dt


## A tick as the ring makes it: six levels, all fed, figure X.
func tick(levels: Array, extra: Dictionary = {}) -> Dictionary:
	var x: int = 0
	for i in range(6):
		if float(levels[i]) >= 0.5:
			x |= 1 << i
	var out: Dictionary = {"X": x, "levels": levels, "needs": levels, "fed": [true, true, true, true, true, true], "k": 0}
	out.merge(extra, true)
	return out


func _initialize() -> void:
	# -- structure counts and rest lengths --------------------------------
	var ball = Ball.new()
	check(ball.tips.size() == 12 and ball.struts.size() == 6 and ball.cords.size() == 24,
		"icosahedron: 12 vertices, 6 struts, 24 tendons")
	var rest_equal: bool = true
	for rod: MeshInstance3D in ball.struts + ball.cords:
		rest_equal = rest_equal and is_equal_approx(length(rod), Ball.SCALE)
	ball.set_lines([null, null, null, null, null, null])
	check(rest_equal, "icosahedron rest: all 30 members one length, 0.44")
	var joint = Joint.new()
	var jl: bool = is_equal_approx(length(joint.struts[0]), 0.6) and is_equal_approx(length(joint.struts[1]), 0.6) and is_equal_approx(length(joint.struts[2]), 0.6)
	for cord: MeshInstance3D in joint.cords:
		jl = jl and absf(length(cord) - 0.866025 * 0.30) < 1e-5
	check(joint.tips.size() == 14 and joint.struts.size() == 3 and joint.cords.size() == 24 and jl,
		"rhombic joint: 14 vertices, 3 struts 0.60, 24 tendons 0.866 x 0.30 at rest")
	var body = Body.new()
	var shared: bool = body.ligaments.size() == 10
	for lig: Dictionary in body.ligaments:
		shared = shared and lig.pts_a.size() == 4 and (lig.rest_capsule as Array).all(func(d: float) -> bool: return d < 1e-5)
		shared = shared and lig.rest_cruciate.size() == 2 and float(lig.rest_cruciate[0]) > 0.01 and float(lig.rest_cruciate[1]) > 0.01
	check(body.cells.size() == 11 and body.joints.size() == 11 and shared,
		"body: 11 cells, 10 joints + brain, 10 ligaments on 4 shared corners (capsule rest 0, cruciate across)")
	var edges_ok: bool = true
	for shell: MeshInstance3D in body.shells.values():
		var wire: MeshInstance3D = shell.get_node("WireEdges")
		edges_ok = edges_ok and wire.mesh is ArrayMesh
	check(edges_ok, "each shell carries its rhombic wire edges")

	# -- bounded physics step --------------------------------------------
	for i in range(20):
		ball.apply_touch_impulse(Vector3(1, 2, 3), 5.0)
		joint.apply_impulse(5.0, i)
	var bounded: bool = true
	for i in range(400):
		ball.step(0.5)
		joint.step(0.5)
		for p: Vector3 in ball.points:
			bounded = bounded and p.is_finite() and p.length() < 2.0
		for p: Vector3 in joint.current_tips:
			bounded = bounded and p.is_finite() and p.length() < 2.0
	check(bounded, "a step of any length (clamped to 0.05 s) keeps every tip finite and bounded")
	check(not ball.moving() and not joint.wobbling(), "the springs settle back to rest")
	var at_rest: bool = true
	for rod: MeshInstance3D in ball.struts + ball.cords:
		at_rest = at_rest and absf(length(rod) - Ball.SCALE) < 1e-4
	check(at_rest, "settled: the icosahedron's members are back at rest length")
	joint.free()
	ball.free()
	body.free()

	# -- each driven input moves its part ---------------------------------
	var stage = Stage.new()
	var brain = stage.creature.body.brain
	var b = stage.creature.body
	stage.set_growth(4)
	stage.drive(Drive.of({}, 0))
	check(not brain.moving() and not b.moving() and stage.creature.breath == null and brain.heading == null,
		"an empty tick: nothing moves, nothing made up")
	var idle: Dictionary = Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6]), 0)
	check(idle.state == Body.State.IDLE and idle.octopamine == 0.4 and idle.dopamine == 0.6 and idle.calm == 0.4,
		"drive map: octopamine = arousal, dopamine = reward, calm = serotonin")
	stage.drive(idle)
	check(length(brain.struts[0]) > length(brain.struts[2]), "lines: line 1 on is longer than line 3 off")
	var tips0: Array[Vector3] = snapshot(brain.tips)
	run_steps(brain, 0.4)
	check(moved(tips0, snapshot(brain.tips)), "octopamine: the brain breathes and drifts")
	var cells0: Array[Vector3] = snapshot(b.cells.values())
	run_steps(b, 0.4)
	check(moved(cells0, snapshot(b.cells.values())) and b.state == Body.State.IDLE, "octopamine: the body's idle breath moves its cells")
	var ext_before: float = length(brain.struts[0])
	stage.drive(Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6], {"curl": 1.0}), 0))
	brain.update_geometry()
	check(length(brain.struts[0]) < ext_before and b.state == Body.State.ALERT, "curl: the startle shortens the struts and stands the body up")
	var glass: StandardMaterial3D = b.shells.head.material_override
	b.glass_colour()
	var gold: Color = glass.albedo_color
	stage.drive(Drive.of(tick([1.0, 0.6, 0.4, 0.4, 0.6, 0.6]), 0))
	b.glass_colour()
	var high: float = glass.albedo_color.a
	stage.drive(Drive.of(tick([0.0, 0.6, 0.4, 0.4, 0.6, 0.6]), 0))
	b.glass_colour()
	check(high > glass.albedo_color.a and gold.r > glass.albedo_color.r, "dopamine: the glass thickens; curl: it turns gold")
	stage.drive(Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6], {"k": 2}), 0))
	brain.update_geometry()
	var strut1: StandardMaterial3D = brain.struts[1].material_override
	check(strut1.albedo_color.r > 0.9 and strut1.albedo_color.g > 0.9 and stage.creature.flare == 1.0 and b.joints.pelvis.wobbling(),
		"moving line k=2: strut 2 turns yellow, the body flares, the joints ring")
	stage.drive(Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6], {"k": 2}), 0))
	check(stage.creature.flare == 1.0, "the same moving line again: no new flare beyond the first")
	stage.drive(Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6], {"gravity": Vector3(4.9, -8.0, 0.0)}), 0))
	run_steps(b, 0.5)
	check(b.rotation.z < -0.01, "gravity: the phone's tilt leans the body")
	stage.drive(Drive.of(tick([0.6, 0.6, 0.6, 0.4, 0.6, 0.6], {"steps": {"cadence": 110.0, "last": 900}}), 1000))
	var foot0: Vector3 = b.cells.foot_left.position
	run_steps(b, 0.3)
	check(b.state == Body.State.WALK and is_equal_approx(b.walk_speed, 110.0 / 120.0) and not b.cells.foot_left.position.is_equal_approx(foot0),
		"steps: the cadence walks the body, its feet stride")
	var dwell: Dictionary = Drive.of(tick([0.6, 0.6, 0.6, 0.4, 0.6, 0.6], {"steps": {"cadence": null, "last": 1000}}), 31000)
	check(is_equal_approx(float(dwell.dwell), 0.5) and dwell.state == Body.State.IDLE, "stillness: half a minute since the last step is a half dwell")
	stage.drive(dwell)
	stage.creature._process(0.5)
	check(stage.creature.scale != Vector3.ONE, "dwell: the holder swells")
	check(Drive.of(tick([0.6, 0.6, 0.2, 0.8, 0.6, 0.6]), 0).state == Body.State.SLEEP, "calm over low arousal: SLEEP")
	check(Drive.of(tick([0.1, 0.1, 0.1, 0.1, 0.1, 0.1]), 0).state == Body.State.SQUAT, "the six levels under a quarter: SQUAT")
	stage.drive(Drive.of(tick([0.6, 0.6, 0.4, 0.4, 0.6, 0.6], {"heading": 90.0, "chat": {"answering": true}}), 0))
	check(is_equal_approx(float(brain.heading), PI / 2.0) and brain.is_thinking and b.thinking, "heading turns the brain; the chat answering is thinking")
	var unfed: Dictionary = Drive.of({"X": 63, "levels": [1, 1, 1, 1, 1, 1], "needs": [1, 1, 1, 1, 1, 1], "fed": [false, true, false, false, false, false]}, 0)
	check(unfed.lines == [null, true, null, null, null, null], "an unfed line stays an absent strut")

	# -- the phase gates ------------------------------------------------
	var cells_by: Array = [1, 3, 5, 7, 11]
	var ligs_by: Array = [0, 2, 4, 6, 10]
	for phase in range(5):
		stage.set_growth(phase)
		var shown: int = 0
		var joints_shown: int = 0
		for part: String in b.cells:
			if b.cells[part].visible:
				shown += 1
				if b.joints[part].is_visible_in_tree() or b.joints[part].visible:
					joints_shown += 1
		check(shown == cells_by[phase] and joints_shown == cells_by[phase] and b.ligaments_visible() == ligs_by[phase],
			"phase %d: %d cells and joints, %d ligaments" % [phase + 1, cells_by[phase], ligs_by[phase]])
	stage.free()
	for f in fails:
		print("FAIL (again): " + f)
	quit(1 if failed else 0)
