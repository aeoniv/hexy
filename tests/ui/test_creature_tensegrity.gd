extends SceneTree
## (cr1) The original's tensegrity carried into 01: the structure counts and
## rest lengths, a bounded physics step, rest detection (constant drives settle
## to zero steps), each driven input moving its part, and the five growth
## phases gating cells, joints and ligaments. Prints the cost at phase 5.
const Stage = preload("res://scripts/creature/stage.gd")
const Ball = preload("res://scripts/creature/creature_ball_3d.gd")
const Joint = preload("res://scripts/creature/rd_tensegrity_joint_3d.gd")
const Body = preload("res://scripts/creature/hexy_character_3d.gd")
const Drive = preload("res://scripts/creature/drive.gd")
const FRAME: float = 1.0 / 60.0
var failed: bool = false
var fails: Array[String] = []
var notes: Array[String] = []


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	failed = failed or not ok
	if not ok:
		fails.append(label)


func span(t: Transform3D) -> float:
	return t.basis.y.length()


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


## The stage's parts as the engine runs them: 60 frames a second.
func frames(stage: Object, seconds: float) -> void:
	for i in range(roundi(seconds / FRAME)):
		stage.creature._process(FRAME)
		stage.creature.body._process(FRAME)
		stage.creature.body.brain._process(FRAME)


func max_radius(points: Array) -> float:
	var r: float = 0.0
	for p: Vector3 in points:
		r = maxf(r, p.length())
	return r


func count_nodes(n: Node) -> int:
	var c: int = 1
	for k in n.get_children():
		c += count_nodes(k)
	return c


## A tick as the ring makes it: six levels, all fed, figure X. Calm (line 4)
## stays off (under 0.5) unless a test asks.
func tick(levels: Array, extra: Dictionary = {}) -> Dictionary:
	var x: int = 0
	for i in range(6):
		if float(levels[i]) >= 0.5:
			x |= 1 << i
	var out: Dictionary = {"X": x, "levels": levels, "needs": levels, "fed": [true, true, true, true, true, true], "k": 0}
	out.merge(extra, true)
	return out


const LV: Array = [0.6, 0.6, 0.4, 0.3, 0.6, 0.6]


func _initialize() -> void:
	# -- structure counts and rest lengths --------------------------------
	var ball = Ball.new()
	check(ball.tips.size() == 12 and ball.struts.size() == 6 and ball.cords.size() == 24,
		"vector equilibrium: 12 vertices, 6 struts, 24 tendons")
	var rest_equal: bool = true
	for rod: MeshInstance3D in ball.cords:
		rest_equal = rest_equal and is_equal_approx(length(rod), Ball.SCALE)
	for rod: MeshInstance3D in ball.struts:
		rest_equal = rest_equal and is_equal_approx(length(rod), Ball.SCALE * sqrt(2.0))
	check(rest_equal, "vector equilibrium rest: 24 cords 0.44, 6 struts 0.44 x sqrt(2)")
	var ball_rest_r: float = max_radius(ball.points)
	var joint = Joint.new()
	var jl: bool = true
	for t: Transform3D in joint.struts:
		jl = jl and is_equal_approx(span(t), 0.6)
	for t: Transform3D in joint.cords:
		jl = jl and absf(span(t) - 0.866025 * 0.30) < 1e-5
	check(joint.tips.size() == 14 and joint.struts.size() == 3 and joint.cords.size() == 24 and jl and joint.get_child_count() == 0,
		"rhombic joint: 14 vertices, 3 struts 0.60, 24 tendons 0.866 x 0.30 at rest, as data (no child node)")
	var joint_rest_r: float = max_radius(joint.current_tips)
	var body = Body.new()
	var shared: bool = body.ligaments.size() == 10
	for lig: Dictionary in body.ligaments:
		shared = shared and lig.pts_a.size() == 4 and (lig.rest_capsule as Array).all(func(d: float) -> bool: return d < 1e-5)
		shared = shared and lig.rest_cruciate.size() == 2 and float(lig.rest_cruciate[0]) > 0.01 and float(lig.rest_cruciate[1]) > 0.01
	check(body.cells.size() == 11 and body.joints.size() == 11 and shared,
		"body: 11 cells, 10 joints + brain, 10 ligaments on 4 shared corners (capsule rest 0, cruciate across)")
	check(body.mm_poles.multimesh.instance_count == 60 and body.mm_hubs.multimesh.instance_count == 80
		and body.mm_cords.multimesh.instance_count == 240 and body.mm_struts.size() == 3,
		"the ten joints draw through 6 MultiMeshes: 60 poles, 80 hubs, 30 struts, 240 cords")
	var edges_ok: bool = true
	for shell: MeshInstance3D in body.shells.values():
		edges_ok = edges_ok and (shell.get_node("WireEdges") as MeshInstance3D).mesh is ArrayMesh
	check(edges_ok, "each shell carries its rhombic wire edges")

	# -- bounded physics step --------------------------------------------
	for i in range(20):
		ball.apply_touch_impulse(Vector3(1, 2, 3), 5.0)
		joint.apply_impulse(5.0, i)
	var ball_peak: float = 0.0
	var joint_peak: float = 0.0
	var finite: bool = true
	for i in range(400):
		ball.step(0.5)
		joint.step(0.5)
		ball_peak = maxf(ball_peak, max_radius(ball.points))
		joint_peak = maxf(joint_peak, max_radius(joint.current_tips))
		for p: Vector3 in ball.points + joint.current_tips:
			finite = finite and p.is_finite()
	notes.append("bounded: ball peak %.3f of rest %.3f, joint peak %.3f of rest %.3f" % [ball_peak, ball_rest_r, joint_peak, joint_rest_r])
	check(finite and ball_peak < ball_rest_r * 2.0 and joint_peak < joint_rest_r * 2.0,
		"twenty strongest throws at once, steps of 0.5 s (clamped): every tip finite, within 2x the rest radius")
	check(not ball.moving() and not joint.wobbling(), "the springs settle back to rest")
	check(max_radius(ball.points) < ball_rest_r * 1.2 and absf(max_radius(ball.points) - ball_rest_r) < 1e-4
		and absf(max_radius(joint.current_tips) - joint_rest_r) < 1e-4,
		"settled: within 1.2x of the rest radius, in fact back on it")
	joint.free()
	ball.free()
	body.free()

	# -- rest detection and cost ----------------------------------------
	var stage = Stage.new()
	var brain = stage.creature.body.brain
	var b = stage.creature.body
	stage.set_growth(4)
	notes.append("nodes at phase 5: %d in the creature (was ~500 before the MultiMeshes)" % count_nodes(stage.creature))
	var calm_tick: Dictionary = Drive.of(tick(LV, {"gravity": Vector3(2.0, -9.0, 1.0)}), 0)
	stage.drive(calm_tick)
	frames(stage, 1.0)
	check(b.steps_done > 0 and brain.steps_done > 0, "a changed drive wakes the body and the brain")
	frames(stage, 6.0)
	var bs: int = b.steps_done
	var rs: int = brain.steps_done
	var iw: int = b.instances_written
	var ld: int = b.ligament_draws
	stage.drive(calm_tick)
	frames(stage, 1.0)
	notes.append("at rest, phase 5: body %d steps/s, brain %d steps/s, %d instances/s, %d ligament redraws/s" % [b.steps_done - bs, brain.steps_done - rs, b.instances_written - iw, b.ligament_draws - ld])
	check(b.steps_done == bs and brain.steps_done == rs and b.instances_written == iw and b.ligament_draws == ld,
		"rest: after 6 s of the same drive, zero steps, uploads and ligament redraws a second")
	bs = b.steps_done
	rs = brain.steps_done
	iw = b.instances_written
	ld = b.ligament_draws
	for second in range(2):
		stage.drive(Drive.of(tick(LV, {"steps": {"cadence": 110.0 + second * 4.0, "last": 900}}), 1000))
		frames(stage, 1.0)
	notes.append("walking, phase 5: body %d steps/s, brain %d steps/s, %d instances/s, %d ligament redraws/s" % [(b.steps_done - bs) / 2, (brain.steps_done - rs) / 2, (b.instances_written - iw) / 2, (b.ligament_draws - ld) / 2])
	check(b.steps_done - bs <= 62 and brain.steps_done - rs <= 62, "walking: at most 30 steps a second each")

	# -- each driven input moves its part ---------------------------------
	stage.drive(Drive.of({}, 0))
	frames(stage, 6.0)
	check(not brain.moving() and not b.moving() and stage.creature.breath == null and brain.heading == null,
		"an empty tick: nothing moves, nothing made up")
	var idle: Dictionary = Drive.of(tick(LV), 0)
	check(idle.state == Body.State.IDLE and idle.octopamine == 0.4 and idle.dopamine == 0.6 and idle.calm == 0.3,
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
	stage.drive(Drive.of(tick(LV, {"curl": 1.0}), 0))
	brain.update_geometry()
	check(length(brain.struts[0]) < ext_before and b.state == Body.State.ALERT, "curl: the startle shortens the struts and stands the body up")
	var glass: StandardMaterial3D = b.shells.head.material_override
	b.glass_colour()
	var gold: Color = glass.albedo_color
	stage.drive(Drive.of(tick([1.0, 0.6, 0.4, 0.3, 0.6, 0.6]), 0))
	b.glass_colour()
	var high: float = glass.albedo_color.a
	stage.drive(Drive.of(tick([0.0, 0.6, 0.4, 0.3, 0.6, 0.6]), 0))
	b.glass_colour()
	check(high > glass.albedo_color.a and gold.r > glass.albedo_color.r, "dopamine: the glass thickens; curl: it turns gold")
	stage.drive(Drive.of(tick(LV, {"k": 2}), 0))
	brain.update_geometry()
	var strut1: StandardMaterial3D = brain.struts[1].material_override
	check(strut1.albedo_color.r > 0.9 and strut1.albedo_color.g > 0.9 and stage.creature.flare == 1.0 and b.joints.pelvis.wobbling(),
		"moving line k=2: strut 2 turns yellow, the body flares, the joints ring")
	frames(stage, 0.1)
	var decayed: float = stage.creature.flare
	stage.drive(Drive.of(tick(LV, {"k": 2}), 0))
	check(decayed < 1.0 and stage.creature.flare == decayed, "the same moving line again: the flare keeps decaying from its baseline, no new flare")
	stage.drive(Drive.of(tick(LV, {"k": 3}), 0))
	check(stage.creature.flare == 1.0, "another line turning: a new flare")
	var leans: Array[float] = []
	for gx in [2.0, 6.0]:
		var fresh = Body.new()
		fresh.gravity = Vector3(gx, -8.0, 0.0)
		fresh.wake()
		run_steps(fresh, 3.0)
		leans.append(-fresh.rotation.z)
		fresh.free()
	notes.append("lean: %.4f at 2 m/s^2, %.4f at 6 m/s^2" % leans)
	check(absf(leans[0] - 2.0 / 9.80665 * 0.16) < 1e-3 and absf(leans[1] - 6.0 / 9.80665 * 0.16) < 1e-3 and leans[1] > leans[0],
		"gravity: the lean is the original's 0.16 per g of sideways gravity, ordered with the input")
	var walk: Dictionary = Drive.of(tick(LV, {"steps": {"cadence": 288.0, "last": 900}}), 1000)
	check(walk.state == Body.State.WALK and is_equal_approx(float(walk.walk_speed), 2.4)
		and is_equal_approx(float(Drive.of(tick(LV, {"steps": {"cadence": 110.0, "last": 900}}), 1000).walk_speed), 2.4 * 110.0 / 288.0),
		"steps: 288 a minute walks at the original's 2.4 cycles a second, 110 at 2.4 x 110/288")
	stage.drive(walk)
	var foot0: Vector3 = b.cells.foot_left.position
	run_steps(b, 0.3)
	check(not b.cells.foot_left.position.is_equal_approx(foot0), "steps: the feet stride")
	var dwell: Dictionary = Drive.of(tick(LV, {"steps": {"cadence": null, "last": 1000}}), 2250)
	check(is_equal_approx(float(dwell.dwell), 0.5) and dwell.state == Body.State.IDLE, "stillness: 1.25 s since the last step (ms, one clock) is half the original's 2.5 s span")
	stage.drive(dwell)
	stage.creature._process(0.5)
	check(stage.creature.scale != Vector3.ONE, "dwell: the holder swells")
	check(Drive.of(tick([0.6, 0.6, 0.6, 0.6, 0.6, 0.6]), 0).state == Body.State.IDLE
		and Drive.of(tick([0.6, 0.6, 0.2, 0.6, 0.6, 0.6]), 0).state == Body.State.SLEEP
		and Drive.of(tick([0.6, 0.6, 0.2, 0.6, 0.6, 0.6], {"steps": {"cadence": 100.0, "last": 900}}), 1000).state == Body.State.WALK
		and Drive.of(tick([0.6, 0.6, 0.2, 0.4, 0.6, 0.6]), 0).state == Body.State.IDLE,
		"SLEEP only with calm on, arousal off, no cadence: calm 0.6 + arousal 0.6 IDLE, + arousal 0.2 SLEEP")
	check(Drive.of(tick(LV, {"curl": 0.002}), 0).state == Body.State.ALERT and Drive.of(tick(LV, {"curl": 0.0005}), 0).state == Body.State.IDLE,
		"curl over the original's 0.001 startle cut: ALERT")
	stage.drive(Drive.of(tick(LV, {"heading": 90.0, "chat": {"answering": true}}), 0))
	check(is_equal_approx(float(brain.heading), PI / 2.0) and brain.is_thinking and b.thinking, "heading turns the brain; the chat answering is thinking")
	var unfed: Dictionary = Drive.of({"X": 63, "levels": [1, 1, 1, 1, 1, 1], "needs": [1, 1, 1, 1, 1, 1], "fed": [false, true, false, false, false, false]}, 0)
	check(unfed.lines == [null, true, null, null, null, null], "an unfed line stays an absent strut")

	# -- the phase gates ------------------------------------------------
	var cells_by: Array = [1, 3, 5, 7, 11]
	var ligs_by: Array = [0, 2, 4, 6, 10]
	for phase in range(5):
		stage.set_growth(phase)
		var shown: int = 0
		var present: int = 0
		var members: int = 0
		for part: String in b.cells:
			if b.is_cell_grown(part):
				shown += 1
			if b.cells[part].visible:
				present += 1
		# The upload's own record (headless MultiMeshes do not read back).
		for part: String in b.members_shown:
			if b.members_shown[part]:
				members += 24
		check(shown == cells_by[phase] and members == (cells_by[phase] - 1) * 24 and b.ligaments_visible() == ligs_by[phase],
			"phase %d: %d cells, %d joints' cords drawn, %d ligaments" % [phase + 1, cells_by[phase], cells_by[phase] - 1, ligs_by[phase]])
		# (vs1) The whole body present, the cells not grown dim.
		var dim_ok: bool = present == 11
		for part: String in b.cells:
			var want: Material = b.glass_mat if b.is_cell_grown(part) else b.dim_glass
			dim_ok = dim_ok and b.shells[part].material_override == want
		check(dim_ok and b.dim_glass.albedo_color.a < b.glass_mat.albedo_color.a,
			"vs1: phase %d draws all 11 cells, the %d not grown in the dim glass" % [phase + 1, 11 - cells_by[phase]])

	# -- vs1: the retired size, the scrub and the orbit -------------------
	var field := Rect2(100, 100, 400, 400)
	stage.show_in(Vector2(600, 600), field, true)
	var bounds: AABB = stage.rd_bounds()  # (hm1) home's body is the RD humanoid
	var z: float = stage.camera.position.z - bounds.end.z  # the framing's near plane (stage.frame)
	var px_per_m: float = 600.0 / (2.0 * tan(deg_to_rad(stage.camera.fov) * 0.5) * z)
	var extent: float = maxf(bounds.size.x, bounds.size.y) * px_per_m
	var disc: float = 400.0 * sqrt(2.0)
	notes.append("size: the body's larger extent %.0f px of the creature circle %.0f px (%.3f; retired 0.558)" % [extent, disc, extent / disc])
	check(absf(extent / disc - Stage.DIAL_FILL) < 0.06, "vs1: the body fills the retired 0.558 of the dial's diameter (%.3f)" % (extent / disc))
	stage.drive(Drive.of(tick(LV), 0))
	stage.scrub(0b101010, 0.5)
	var lines_now: Array = []
	for rod: MeshInstance3D in brain.struts:
		lines_now.append(rod.visible)
	check(stage.scrub_bits == 0b101010 and is_equal_approx(stage.orbit_to, 1.0), "vs1: the Hexy scrub holds a figure of the day and turns the orbit (2 x the wheel)")
	check(Drive.scrubbed({"lines": [null, null, null, null, null, null]}, 0b000011).lines == [true, true, false, false, false, false]
		and Drive.scrubbed({"lines": [true]}, null).lines == [true], "vs1: the scrub's figure stands in for the six struts; null keeps the tick's")
	for i in range(60):
		stage._process(FRAME)
	var turned: float = stage.creature.rotation.y
	stage.scrub(null, 0.0)
	for i in range(120):
		stage._process(FRAME)
	check(turned > 0.9 and is_equal_approx(stage.creature.rotation.y, 0.0) and stage.scrub_bits == null, "vs1: the orbit follows the finger (%.2f rad) and eases home on release" % turned)
	stage.free()
	print("COST: " + " || ".join(notes))
	print("FAILS: " + " || ".join(fails))
	quit(1 if failed else 0)
