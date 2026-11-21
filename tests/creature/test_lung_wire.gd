extends SceneTree
const W := preload("res://scripts/creature/lung_wire.gd")
const StageScript := preload("res://scripts/creature/stage.gd")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1

func _initialize() -> void:
	call_deferred("run")

func _df(h: int, w: int, y: int) -> Dictionary:
	return {"dials": {"human": {"distance": h}, "world": {"distance": w}, "hexy": {"distance": y}}}

func _run(w, s: float) -> void:
	for i in range(int(s / 0.05)):
		w.step(0.05)

func run() -> void:
	# pure maps
	check(W.restless(0) == 0.0 and W.restless(2) == 0.0 and W.restless(3) == 0.5 and W.restless(4) == 1.0 and W.restless(6) == 1.0, "bond: 0-2 calm, 4-6 restless")
	check(W.restless(-1) == 0.5 and W.energy(-1) == 0.5 and W.lean(-1) == 0.0, "absent dial is neutral")
	check(W.energy(0) == 1.0 and W.energy(6) == 0.0, "energy: in tune with the hour lively")
	check(W.lean(0) == 1.0 and W.lean(3) == 0.0 and W.lean(6) == -1.0, "lean: near in, far back")
	check(W.act_bpm({"phase": "running", "period_ms": 500}) == 120.0 and W.act_bpm({"phase": "idle", "period_ms": 500}) == 0.0, "act tempo only while running")
	check(W.act_bpm({"phase": "counting"}) == 90.0, "an act with no period keeps the shared default")
	check(W.chase_bearing({"deg": null}, null) == null, "no measured bearing: no chase")
	check(is_equal_approx(float(W.chase_bearing({"deg": 90.0}, {"deg": 60.0, "accuracy_level": 3})), deg_to_rad(30.0)), "chase bearing relative to facing")
	var r: Dictionary = W.read({"rhythm": {"levels": [1, 1, 1, 1, 1, 1], "nudge": {"dip": true, "end": 7}},
		"dial_figures": _df(1, 5, 2), "together": {"phase": "running", "period_ms": 600}, "goal": {"deg": 10.0}})
	check(r.dip_end == 7 and r.bond == 1 and r.lean == 5 and r.hour == 2 and r.bpm == 100.0 and r.chase != null, "read() takes every input from the tick")
	var calm: Dictionary = W.blend({"gait": 0.5, "glow": 0.5, "breath": 0.5, "gaze": 0.0, "tail": 0.5, "head": 0.5}, 0.0, 0.5, 0.0)
	var wild: Dictionary = W.blend({"gait": 0.5, "glow": 0.5, "breath": 0.5, "gaze": 0.0, "tail": 0.5, "head": 0.5}, 1.0, 0.5, 0.0)
	check(wild.speed > calm.speed and calm.flicker == 0.0 and wild.flicker > 0.0 and wild.wander == 1.0 and calm.wander == 0.0, "restless: faster, flicker, looks around; calm: steady, eyes on you")
	var lo: Dictionary = W.blend({}, 0.0, 0.0, 0.0)
	var hi: Dictionary = W.blend({}, 0.0, 1.0, 0.0)
	check(hi.speed > lo.speed and hi.float > lo.float, "energy: speed and float height")
	var bright: Dictionary = W.blend({"glow": 1.0}, 0.0, 0.5, 0.0)
	check(bright.glow > lo.glow, "mood line 2: glow")
	var tp_front: Vector3 = W.torus_point(0.0, 0.96, 0.50, 0.34, 0.0)
	var tp_back: Vector3 = W.torus_point(PI, 0.96, 0.50, 0.34, 0.0)
	var tp_sun: Vector3 = W.torus_point(PI * 0.5, 0.96, 0.50, 0.34, 0.0)
	var tp_moon: Vector3 = W.torus_point(-PI * 0.5, 0.96, 0.50, 0.34, 0.0)
	check(tp_front.z > 0.25 and tp_back.z < -0.25 and tp_sun.x > 0.8 and tp_moon.x < -0.8,
		"Yin-Yang Torus Figure-8 orbits around the Sun (+X) and Moon (-X) poles with 3D front/back crossing separation")
	var min_arc: float = 999.0
	var max_arc: float = 0.0
	var prev_arc: Vector3 = W.torus_point_arc(0.0)
	for ai in range(1, 17):
		var pa: Vector3 = W.torus_point_arc(float(ai) / 16.0)
		var da: float = pa.distance_to(prev_arc)
		min_arc = minf(min_arc, da)
		max_arc = maxf(max_arc, da)
		prev_arc = pa
	check(max_arc / maxf(min_arc, 1e-4) < 1.15, "Uniform arc-length sampler keeps constant segment spacing around Sun & Moon poles (ratio=%.2f)" % (max_arc / maxf(min_arc, 1e-4)))
	# the eased instance
	var w = W.new()
	w.tick(W.read({"rhythm": {"nudge": {"dip": true, "end": 3}}}))
	w.step(0.05)
	var s0: float = w.speed
	_run(w, 1.5)
	check(w.dipping() and w.speed < s0 and w.speed < 0.5 and w.lean_x < 0.0, "dip: slows toward 0.3 and pulls back")
	_run(w, 3.0)
	check(not w.dipping() and w.speed > 0.8, "then resumes")
	w.tick(W.read({"rhythm": {"nudge": {"dip": true, "end": 3}}}))
	check(not w.dipping(), "the same dip window fires once")
	w.phase_up()
	_run(w, 0.6)
	check(w.stretch > 0.9, "phase up stretches")
	_run(w, 1.0)
	check(w.stretch == 0.0, "the stretch is one-shot")
	w.tick({"bpm": 120.0})
	_run(w, 3.0)
	check(w.act > 0.9, "a shared act sways")
	w.tick({"chase": 0.8})
	_run(w, 3.0)
	check(absf(w.chase_yaw - 0.8) < 0.02, "turns toward the friend, eased")
	check(w.proof().begins_with("lung_wire dip=1 stretch=1 act_tempo=0") and w.proof_due() != "" and w.proof_due() == "", "proof on change only")
	# 60 Hz IMU whip wave & VOR gaze counter-stabilization mechanics
	w.set_imu(Vector3(4.5, -8.0, 2.0), Vector3(0.5, -1.2, 0.3))
	_run(w, 0.5)
	check(absf(w.imu_roll) > 0.05 and w.imu_surge > 0.05 and w.imu_whip(6).length() > w.imu_whip(1).length() and is_equal_approx(w.vor_offset().x, -w.imu_roll * 0.65),
		"mechanics: 60 Hz IMU drives phase-delayed whip wave along spine and VOR gaze counter-stabilization")
	w.set_imu(null)
	# the stage with the long
	StageScript.lung_home = true
	var st = StageScript.new()
	root.add_child(st)
	await process_frame
	st.show_ball(Vector2(400, 400), Rect2(0, 0, 400, 400), true)
	st._touched_ms = maxi(1, Time.get_ticks_msec())
	st.wire_tick({"dial_figures": _df(6, 6, 0), "goal": {"deg": 40.0}})
	st.mascot_tick({"hex": 45})
	for i in range(30):
		await process_frame
	check(st.lung.wire == st.wire and st.lung.clip == "swim", "a friend goal: the long swims")
	check(st.wire.chase_yaw > 0.0 and st.wire.speed > 1.0, "the wires turn toward the bearing and quicken (the head's steering speed)")
	st.set_growth(2)
	st.set_growth(3)
	check(st.wire.stretching(), "the stage stretches on a phase rise")
	st.queue_free()
	await process_frame
	print("TOTAL: %d failures" % failures)
	quit(1 if failures > 0 else 0)
