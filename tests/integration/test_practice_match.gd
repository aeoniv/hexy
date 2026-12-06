extends SceneTree
## OWN TEST (b205b2, A22: "held step 17 for 3 s, nothing happened"): Teach's practice match is fair
## to a phone camera and still honest.
##   1. recorded-style frames at 4 fps (noise, joints dropping out, whole limbs lost, one long gap)
##      near the target pose complete the step, the hold ring filling on the way; a proof line;
##   2. a clearly wrong pose (standing, arms down) and a near miss (one arm line wrong) never
##      complete; a broken match empties the ring;
##   3. drawn, the white ghost lies on the gold target when the poses match, and does not when not.
##   4. (s205b, A22 d3: steps 24 and 2 done at 1.00 on 6 joints right after 27) the d3 sequence
##      replayed: 27 held, then the same pose kept: 24 and 2 never finish; a 6-joint view missing a
##      defining limb never counts; a real change (stand, then 24's pose) after 27 finishes 24.

const PR = preload("res://scripts/integration/model/practice_ring.gd")
const PM = preload("res://scripts/logic/body/practice_match.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const KingWen = preload("res://scripts/logic/q6/king_wen.gd")
const SignBoard = preload("res://scripts/logic/body/sign_board.gd")
const SignPoses = preload("res://scripts/logic/body/sign_poses.gd")
const Commands = preload("res://scripts/logic/body/commands.gd")
const RemoteMap = preload("res://scripts/logic/body/remote_map.gd")
const ProofScript = preload("res://scripts/logic/floor/proof.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Draw = preload("res://ui/faces/practice_draw.gd")

const HALF := Vector2(0.3, 0.2)
const HIP_RAW := Vector2(0.375, 0.55)
const SPAN: float = 0.22

var failed: bool = false
var rng := RandomNumberGenerator.new()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


## A face that records its lines (practice_draw.gd draws through line / arc / px / side).
class FakeFace:
	extends Control
	var lines: Array = []

	func side() -> float:
		return 400.0

	func px(x: float) -> float:
		return x

	func line(a: Vector2, b: Vector2, c: Color, _w: float) -> void:
		lines.append([a, b, c])

	func arc(_c: Vector2, _r: float, _a0: float, _a1: float, _col: Color, _w: float) -> void:
		pass


## A body standing in the camera as the sign's figure (placed on HALF), in MediaPipe's normalized
## image space (mirrored back, the aspect put back). noise: sigma in image units; drop: the chance
## a joint reads under visibility; lose: joints lost on this frame.
func body(sign: int, noise: float = 0.0, drop: float = 0.0, lose: Array = [], hip_raw: Vector2 = HIP_RAW, span: float = SPAN) -> PackedFloat32Array:
	var fig: Array = PM.placed(SignBoard.figure(sign), HALF)
	var q: Dictionary = {}
	q[11] = Vector2(-HALF.x, -1.0)
	q[12] = Vector2(HALF.x, -1.0)
	q[23] = Vector2(-HALF.y, 0.0)
	q[24] = Vector2(HALF.y, 0.0)
	var leg: PackedVector2Array = fig[2]
	q[26] = leg[1]
	q[28] = leg[2]
	q[30] = leg[2] + Vector2(-0.05, 0.05)
	q[32] = leg[3]
	q[25] = Vector2(-HALF.y, 0.95)
	q[27] = Vector2(-HALF.y, 1.85)
	q[29] = Vector2(-HALF.y + 0.03, 1.9)
	q[31] = Vector2(-HALF.y - 0.08, 1.95)
	for side in [[3, 13, 15, 19, 17, 21], [4, 14, 16, 20, 18, 22]]:
		var arm: PackedVector2Array = fig[int(side[0])]
		q[int(side[1])] = arm[1]
		q[int(side[2])] = arm[2]
		q[int(side[3])] = arm[3]
		q[int(side[4])] = arm[3] + Vector2(0.0, 0.04)
		q[int(side[5])] = arm[2].lerp(arm[3], 0.5)
	q[0] = Vector2(0.0, -1.32)
	for j in range(1, 11):
		q[j] = Vector2((float(j % 3) - 1.0) * 0.08, -1.36)
	var n := PackedFloat32Array()
	n.resize(132)
	for j in range(33):
		var raw: Vector2 = hip_raw + (q[j] as Vector2) * span
		n[j * 4] = 1.0 - raw.x / PM.ASPECT + rng.randfn(0.0, noise)
		n[j * 4 + 1] = raw.y + rng.randfn(0.0, noise)
		n[j * 4 + 2] = rng.randfn(0.0, noise * 3.0)
		var v: float = 0.95
		if lose.has(j) or (drop > 0.0 and rng.randf() < drop):
			v = 0.2
		n[j * 4 + 3] = v
	return n


func model(dir: String, pick: String) -> Object:
	var m = Model.new()
	m.ring = Fakes.FakeBackend.new()
	m.set_meta("learn_board_signs", SignPoses.new(dir.path_join("signs.json")))
	m.set_meta("journey_hour", 3)
	m.state = 3
	m.set_meta("teach7_pick", pick)
	return m


## Runs `secs` of a 4 fps camera with 20 Hz ticks; frame_of(k) the k-th frame ([] = none came).
## {done, max_hold, holds (one per frame), t}.
func run(m: Object, secs: float, frame_of: Callable, t0: int = 10000) -> Dictionary:
	var t: int = t0
	var frame := PackedFloat32Array()
	var fms: int = -1
	var k: int = 0
	var holds: Array = []
	var mx: float = 0.0
	var hex: int = -1
	var pick: String = PR.teach_pick(m)
	while t < t0 + int(secs * 1000.0):
		t += 50
		m.set("_now_ms", t)
		if (t - t0) % 250 == 0:
			var f: PackedFloat32Array = frame_of.call(k)
			k += 1
			if f.size() == 132:
				frame = f
				fms = t
		var h: Dictionary = PR.teach_feed(m, frame, 0.05, t, fms)
		if PR.teach_pick(m) != pick:
			hex = int(PR.done_hexes(m)[-1]) if not PR.done_hexes(m).is_empty() else -1
			return {"done": true, "max_hold": mx, "holds": holds, "t": t - t0, "hex": hex}
		mx = maxf(mx, float(h.get("hold", 0.0)))
		if (t - t0) % 250 == 0:
			holds.append(float(h.get("hold", 0.0)))
	return {"done": false, "max_hold": mx, "holds": holds, "t": t - t0, "hex": hex}


## Like run(), across steps: the camera keeps going when a step finishes. {done (hexes), at (ms each)}.
func run_on(m: Object, secs: float, frame_of: Callable, t0: int = 10000) -> Dictionary:
	var t: int = t0
	var frame := PackedFloat32Array()
	var fms: int = -1
	var k: int = 0
	var at: Array = []
	var n0: int = PR.done_hexes(m).size()
	while t < t0 + int(secs * 1000.0):
		t += 50
		m.set("_now_ms", t)
		if (t - t0) % 250 == 0:
			var f: PackedFloat32Array = frame_of.call(k)
			k += 1
			if f.size() == 132:
				frame = f
				fms = t
		PR.teach_feed(m, frame, 0.05, t, fms)
		if PR.done_hexes(m).size() > n0 + at.size():
			at.append(t - t0)
	return {"done": PR.done_hexes(m).slice(n0), "at": at, "t": t}


## Length-weighted share of the gold limbs and shoulders within tol of a white bone (the gold spine
## and head are no landmarks: left out). The disc of FakeFace: c0 (200, 200), r 180, the figure's
## hips at c0 + (0, 0.18 r), its unit 0.36 r (practice_draw.gd).
static func overlap(lines: Array, tol: float) -> float:
	var hip := Vector2(200.0, 200.0 + 0.18 * 180.0)
	var sc: float = 0.36 * 180.0
	var head: Vector2 = hip + Vector2(0.0, -1.32) * sc
	var gold: Array = lines.filter(func(l): return (l[2] as Color).is_equal_approx(Draw.GOLD))
	var white: Array = lines.filter(func(l): return (l[2] as Color).is_equal_approx(Draw.GHOST))
	var total: float = 0.0
	var near: float = 0.0
	for g: Array in gold:
		var a: Vector2 = g[0]
		var b: Vector2 = g[1]
		var L: float = a.distance_to(b)
		if L < 1e-3 or ((a + b) / 2.0).distance_to(head) < 0.3 * sc or (absf(a.x - hip.x) < 0.5 and absf(b.x - hip.x) < 0.5):
			continue
		for s in range(11):
			var p: Vector2 = a.lerp(b, float(s) / 10.0)
			var best: float = INF
			for w: Array in white:
				best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, w[0], w[1])))
			total += L / 11.0
			near += L / 11.0 if best <= tol else 0.0
	return near / total if total > 0.0 else 0.0


func _initialize() -> void:
	rng.seed = 205
	var dir: String = Scratch.make("practice_match")
	var keep_c: String = Commands.path
	var keep_r: String = RemoteMap.path
	Commands.path = dir.path_join("commands.json")
	RemoteMap.path = dir.path_join("remote.json")
	Commands.reset_cache()
	RemoteMap.reset_cache()
	var sign: int = KingWen.bits_of(17)
	var clean: Dictionary = PM.score(body(sign), sign)
	check(float(clean.score) >= PM.PASS and float(clean.used) >= PM.USED_MIN,
		"the test body scores on step 17's lines (%.2f, used %.2f, lines %s)" % [float(clean.score), float(clean.used), str(clean.lines)])

	# 1. noisy 4 fps frames with dropouts near the target complete the step
	var m: Object = model(dir, "step:17")
	var arm_l: Array = [13, 15, 17, 19, 21]
	var legs: Array = [25, 26, 27, 28, 29, 30, 31, 32]
	var near := func(k: int) -> PackedFloat32Array:
		if k == 3 or k == 4:
			return PackedFloat32Array()  # the camera gave nothing for 500 ms
		var lose: Array = arm_l if k % 3 == 1 else (legs if k % 5 == 2 else [])
		return body(sign, 0.006, 0.15, lose)
	ProofScript.tail.clear()
	var r: Dictionary = run(m, 8.0, near)
	check(bool(r.done) and int(r.hex) == 17, "noisy 4 fps frames, joints and limbs dropping out, complete step 17 (in %d ms)" % int(r.t))
	check(int(r.t) <= 4000, "the hold is reachable: done within 4 s at 4 fps (%d ms)" % int(r.t))
	var holds: Array = r.holds
	var rising: bool = holds.size() >= 4
	for i in range(1, holds.size()):
		rising = rising and float(holds[i]) >= float(holds[i - 1]) - 1e-4
	check(rising and float(r.max_hold) > 0.6, "the hold ring fills while the match holds (%s)" % str(holds.map(func(x): return snappedf(x, 0.01))))
	var proofs: Array = Array(ProofScript.tail).filter(func(l): return String(l).contains("practice_match id=step:17"))
	check(not proofs.is_empty() and String(proofs[0]).contains("score=") and String(proofs[0]).contains("/%.2f" % PM.PASS)
		and String(proofs[0]).contains("joints=") and String(proofs[0]).contains("/%dms" % PM.HOLD_MS),
		"a practice_match proof line: step, score against threshold, joints, hold against target (%s)" % (String(proofs[0]) if not proofs.is_empty() else "none"))
	check(proofs.size() >= 2 and proofs.size() <= int(r.t) / 1000 + 1, "about one proof line a second (%d in %d ms)" % [proofs.size(), int(r.t)])

	# 2. a wrong pose never completes; a broken match empties the ring
	var wrong: int = sign ^ (2 | 4 | 8)  # knee and hip straight, arms down: standing
	var m2: Object = model(dir, "step:17")
	var r2: Dictionary = run(m2, 8.0, func(_k): return body(wrong, 0.006, 0.15))
	check(not bool(r2.done) and float(r2.max_hold) == 0.0, "standing with the arms down never completes step 17 (max hold %.2f)" % float(r2.max_hold))
	var m3: Object = model(dir, "step:17")
	var r3: Dictionary = run(m3, 8.0, func(_k): return body(sign ^ 8, 0.006, 0.15))
	check(not bool(r3.done) and float(r3.max_hold) < 0.2, "the knee lifted but the arms down never completes it (max hold %.2f)" % float(r3.max_hold))
	var m4: Object = model(dir, "step:17")
	var r4: Dictionary = run(m4, 0.75, func(_k): return body(sign, 0.004, 0.0))
	var mid: float = float(PR._holder(m4).get("hold", 0.0))
	var r5: Dictionary = run(m4, 1.5, func(_k): return body(wrong, 0.004, 0.0), 10750)
	check(not bool(r4.done) and mid > 0.2 and not bool(r5.done) and float(PR._holder(m4).get("hold", 1.0)) == 0.0,
		"the match broken: the hold ring empties (%.2f -> %.2f)" % [mid, float(PR._holder(m4).get("hold", 1.0))])

	# 3. drawn: the ghost lies on the target when the poses match
	var m6: Object = model(dir, "step:17")
	run(m6, 0.5, func(_k): return body(sign, 0.0, 0.0))
	var f := FakeFace.new()
	f.size = Vector2(400, 400)
	var v: Dictionary = PR.view(m6)
	var told: Dictionary = Draw.draw(f, v, false)
	var ov: float = overlap(f.lines, 9.0)
	check(int(told.ghost) >= 10 and int(told.target) >= 10, "both skeletons drawn (ghost %d, target %d)" % [int(told.ghost), int(told.target)])
	check(ov >= 0.85, "matching poses: the white ghost lies on the gold target (%.2f of it)" % ov)
	var m7: Object = model(dir, "step:17")
	run(m7, 0.5, func(_k): return body(wrong, 0.0, 0.0))
	var f2 := FakeFace.new()
	f2.size = Vector2(400, 400)
	Draw.draw(f2, PR.view(m7), false)
	var ov2: float = overlap(f2.lines, 9.0)
	check(ov2 < 0.6, "a wrong pose: the ghost leaves the target (%.2f of it)" % ov2)
	# far from the phone and off to one side (c1: "a narrow torso, half the target's width")
	var m8: Object = model(dir, "step:17")
	run(m8, 0.5, func(_k): return body(sign, 0.0, 0.0, [], Vector2(0.22, 0.62), 0.11))
	var f3 := FakeFace.new()
	f3.size = Vector2(400, 400)
	Draw.draw(f3, PR.view(m8), false)
	var ov3: float = overlap(f3.lines, 9.0)
	check(ov3 >= 0.85, "small and off-centre in the camera, the ghost still lies on the target (%.2f of it)" % ov3)
	f.free()
	f2.free()
	f3.free()

	# 4. the d3 sequence: 27 then 24, 2 (phase 4: 27 24 2 23 ...), each a wrist or an ankle apart
	var s27: int = KingWen.bits_of(27)
	var s24: int = KingWen.bits_of(24)
	check(PM.score(body(s27), s24).score >= PM.PASS, "27's pose scores on 24 too (why the gate is needed: %.2f)" % float(PM.score(body(s27), s24).score))
	var m9: Object = model(dir, "")
	m9.set_meta("journey_hour", 9)
	check(PR.teach_pick(m9) == "step:27", "phase 4 opens on step 27 (%s)" % PR.teach_pick(m9))
	ProofScript.tail.clear()
	var r9: Dictionary = run_on(m9, 10.0, func(_k): return body(s27, 0.006, 0.15))
	check(r9.done == [27], "27 held, then the same pose kept 8 s more: 24 and 2 never finish (done %s at %s)" % [str(r9.done), str(r9.at)])
	var d3: Array = []
	for j in range(33):
		if not [11, 13, 23, 25, 27, 31].has(j):
			d3.append(j)
	var r9b: Dictionary = run_on(m9, 6.0, func(_k): return body(s27, 0.004, 0.0, d3), int(r9.t))
	check((r9b.done as Array).is_empty(), "nor on d3's 6-joint view, one side only (done %s)" % str(r9b.done))
	var p9: Array = Array(ProofScript.tail).filter(func(l): return String(l).contains("practice_match id=step:24"))
	check(not p9.is_empty() and String(p9[-1]).contains("need=2/4") and String(p9[-1]).contains("rest="),
		"the proof line shows need= (defining lines seen of required) and rest= (%s)" % (String(p9[-1]) if not p9.is_empty() else "none"))
	# a 6-joint view missing a defining limb never counts, even fresh
	var m10: Object = model(dir, "step:24")
	var r10: Dictionary = run(m10, 6.0, func(_k): return body(s24, 0.004, 0.0, d3))
	var h10: Dictionary = PR._holder(m10)
	check(not bool(r10.done) and float(r10.max_hold) == 0.0 and int(h10.need) < int(h10.need_of),
		"a 6-joint view (no right side, no forearm) never counts for 24 (max hold %.2f, need %d/%d)" % [float(r10.max_hold), int(h10.need), int(h10.need_of)])
	# a real change: stand, then 24's pose, after 27
	var m11: Object = model(dir, "")
	m11.set_meta("journey_hour", 9)
	var stand: int = s27 | 2 | 4 | 16
	var seq := func(k: int) -> PackedFloat32Array:
		if k < 16:
			return body(s27, 0.006, 0.15)
		if k < 20:
			return body(stand, 0.006, 0.15)
		return body(s24, 0.006, 0.15)
	var r11: Dictionary = run_on(m11, 12.0, seq)
	check((r11.done as Array).slice(0, 2) == [27, 24] and int(r11.at[1]) >= 5000,
		"27 held, a stand, then 24's pose: 24 finishes fresh (done %s at %s)" % [str(r11.done), str(r11.at)])

	# 5. (A22, step 18: "held it, never finished") hysteresis: one bad or partial frame does not reset
	var s18: int = KingWen.bits_of(18)
	var good18: PackedFloat32Array = body(s18, 0.0, 0.0)
	var stand18: int = s18 ^ (2 | 4 | 8 | 16)
	var part: Array = []
	for j in range(33):
		if not [11, 12, 23, 24, 25, 26, 27, 28].has(j):
			part.append(j)
	# ~8 fps, the log's shape: good, a partial frame, one wrong frame, three wobbling, wrong, wrong, good
	var pat: Array = ["g", "g", "g", "g", "g", "p", "g", "g", "w", "g", "g", "g", "w", "w", "g", "g", "g", "g",
		"p", "p", "g", "g", "w", "g", "g", "g", "g", "g", "g", "g", "g", "g", "g", "g"]
	var st: Dictionary = PM.fresh("step:18", -1, 0)
	var t5: int = 0
	var started: bool = false
	var floor_hold: float = 0.0
	var done5: int = -1
	var dropped: bool = false
	for k in range(pat.size() * 2):
		t5 += 125
		var kind: String = pat[k % pat.size()] if k < pat.size() else "g"
		var n5: PackedFloat32Array = body(s18, 0.004, 0.0) if kind == "g" else (body(stand18, 0.004, 0.0) if kind == "w" else body(s18, 0.004, 0.0, part))
		PM.frame(st, n5, t5, s18, t5)
		var full: bool = PM.advance(st, t5, 0.125)
		started = started or float(st.hold_ms) > 0.0
		if started and float(st.hold_ms) < floor_hold - 1.0:
			dropped = true
		floor_hold = float(st.hold_ms)
		if full and done5 < 0:
			done5 = t5
	check(done5 > 0 and not dropped, "step 18 replayed at 8 fps with partial and dipping frames: the hold never falls and finishes (at %d ms, dropped %s)" % [done5, str(dropped)])
	# a frame with too few joints alone changes nothing
	var st2: Dictionary = PM.fresh("step:18", -1, 0)
	var t6: int = 0
	for k in range(8):
		t6 += 125
		PM.frame(st2, good18, t6, s18, t6)
		PM.advance(st2, t6, 0.125)
	var h6: float = float(st2.hold_ms)
	t6 += 125
	PM.frame(st2, body(s18, 0.0, 0.0, part), t6, s18, t6)
	PM.advance(st2, t6, 0.125)
	check(bool(st2.ok) and float(st2.hold_ms) >= h6, "a partial frame alone keeps the hold (%.0f -> %.0f)" % [h6, float(st2.hold_ms)])
	# 400 ms continuously wrong does end it
	for k in range(8):
		t6 += 125
		PM.frame(st2, body(stand18, 0.0, 0.0), t6, s18, t6)
		PM.advance(st2, t6, 0.125)
	check(not bool(st2.ok), "about 400 ms continuously wrong ends the hold")
	# held truly wrong: score ~0.3, never starts, never finishes
	var sc: float = float(PM.score(body(stand18), s18).score)
	var st3: Dictionary = PM.fresh("step:18", -1, 0)
	var fin3: bool = false
	var t7: int = 0
	for k in range(160):
		t7 += 125
		PM.frame(st3, body(stand18, 0.004, 0.0), t7, s18, t7)
		fin3 = fin3 or PM.advance(st3, t7, 0.125)
	check(sc < 0.5 and not fin3 and float(st3.hold_ms) == 0.0, "a pose held wrong (score %.2f) for 20 s never finishes" % sc)
	# wrong most of the time with a good frame now and then: never finishes
	var st4: Dictionary = PM.fresh("step:18", -1, 0)
	var fin4: bool = false
	var t8: int = 0
	for k in range(200):
		t8 += 125
		PM.frame(st4, good18 if k % 4 == 0 else body(stand18, 0.004, 0.0), t8, s18, t8)
		fin4 = fin4 or PM.advance(st4, t8, 0.125)
	check(not fin4, "mostly wrong with a good frame in four never finishes")

	Commands.path = keep_c
	RemoteMap.path = keep_r
	Commands.reset_cache()
	RemoteMap.reset_cache()
	Scratch.remove(dir)
	quit(1 if failed else 0)
