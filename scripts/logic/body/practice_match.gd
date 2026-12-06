extends RefCounted
## (b205b2, A22: "held it 3 s, nothing happened") TEACH'S PRACTICE MATCH, fair to a phone camera.
## The old match asked the six Havata lines to read the target's mask EXACTLY on one snapshot a
## second (the model's tick), every unseen line read yin, a tie between a lifted and a standing
## leg read yang, and every miss emptied the ring twice as fast as a match filled it: at 3-6 fps
## with 19-25 of 33 joints it never held. Here:
##   FRAME   both skeletons in one frame: the camera's aspect undone (x * ASPECT), mirrored as
##           Live draws (1 - x), centred on the hips' midpoint, scaled by the shoulder-hip span:
##           the figure's own units (hips (0, 0), shoulders (0, -1), y down; sign_board.gd).
##   BRIDGE  a joint the camera loses keeps its last place for bridge_ms (about 2.6 frames of the
##           feed's own rate, 400..1000 ms): Live's gesture frame bridging (body_remote.gd
##           GAP_MS / _feed_dt), per joint.
##   SCORE   per line (havata_sign.gd's joints and corners, angles in 3D with the depth halved):
##           only the lines the camera sees; arms (both drawn) need every seen side, a flexed leg
##           line one side (one knee is lifted, the other stands), a straight one every side.
##           Weighted: the four big joints 1, ankle and wrist (a front camera barely sees a foot
##           or a hand bend) WEAK; a frame scores with USED_MIN weight seen, and passes at PASS:
##           every seen big joint right, so a clearly wrong pose (an arm down, a leg straight)
##           never passes.
##   NEED    (s205b, A22: steps 24 and 2 done at 1.00 on 6 joints, one side) the lines the target
##           SETS, away from the rest stance (standing, arms down and straight): a lifted leg's knee
##           and hip (one side seen, right), and both arms' shoulder and elbow (both sides seen, all
##           right) whenever the arms take part. Unseen, the frame does not count (the hold freezes);
##           seen, every one must be right. need=seen/required on the proof line.
##   REST    after a step finishes, the next one's hold waits until the pose visibly leaves the
##           finished target (MISSES_BREAK usable frames off it) or REST_MS pass with no frame on
##           it; then the new target is matched fresh. rest= on the proof line.
##   HOLD    grows with time while frames pass; one failing frame freezes it, two in a row break
##           it (it empties at twice the rate); no usable frame for gap_ms freezes it, LOST_MS
##           breaks it. Done at HOLD_MS.
## Pure: state is a Dictionary the caller keeps.

const HavataSign = preload("res://scripts/logic/body/havata_sign.gd")

const N: int = 33
const VIS: float = 0.5
## The camera frame's width over its height (portrait; disc_fit.gd FRAME_ASPECT).
const ASPECT: float = 0.75
## MediaPipe's depth is rougher than x and y: it counts half.
const Z_W: float = 0.5
const WEIGHT: PackedFloat32Array = [0.25, 1.0, 1.0, 1.0, 1.0, 0.25]
const USED_MIN: float = 3.0
const PASS: float = 0.85
const HOLD_MS: int = 1500
const LOST_MS: int = 2000
const BRIDGE_MIN_MS: int = 400
const BRIDGE_MAX_MS: int = 1000
const MISSES_BREAK: int = 2
## (A22, step 18: "held it, never finished": 0.94 ok, then one partial frame 0.06, the hold gone)
## Hysteresis and smoothing: the hold STARTS at PASS and CONTINUES while the smoothed score stays
## >= KEEP; only BREAK_MS continuously under KEEP ends it. The smoothed score is the (upper) median
## of the usable frames of the last WIN_MS; a frame whose defining lines are wrong counts at most
## WRONG_CAP. Frames too partial to count (joints below the lines needed) change nothing.
const KEEP: float = 0.70
const BREAK_MS: int = 400
const WIN_MS: int = 300
const WRONG_CAP: float = 0.5
const REST_MS: int = 1500
## The rest stance's lines (ankle, knee, hip, shoulder, elbow, wrist; -1 any): legs straight, arms
## down and straight. A target's leg (knee, hip) or arm (shoulder, elbow) lines away from it define it.
const REST_LINES: Array = [-1, 1, 1, 0, 1, -1]
const L_SH: int = 11
const R_SH: int = 12
const L_HIP: int = 23
const R_HIP: int = 24


static func fresh(id: String, prev: int = -1, now_ms: int = 0) -> Dictionary:
	var seen := PackedFloat64Array()
	seen.resize(N)
	seen.fill(-1.0e12)
	return {"id": id, "hold_ms": 0.0, "hold": 0.0, "ok": false, "miss": 0, "good_ms": -1, "usable_ms": -1,
		"frame_ms": -1, "feed_dt": 250.0, "win": [], "low_ms": -1, "pose": PackedFloat32Array(), "seen": seen, "torso": [],
		"score": 0.0, "used": 0.0, "joints": 0, "lines": [-1, -1, -1, -1, -1, -1], "frames": 0,
		"need": 0, "need_of": 0, "prev": prev, "rest": prev < 0, "rest_ms": now_ms, "prev_ms": -1, "prev_miss": 0}


## The lines a target sets: [leg lines], [arm lines] ([] when that limb stays at rest).
static func defining(sign: int) -> Array:
	var legs: bool = false
	var arms: bool = false
	for i in range(1, 5):
		if int(REST_LINES[i]) != (sign >> i) & 1:
			if i < 3:
				legs = true
			else:
				arms = true
	return [[1, 2] if legs else [], [3, 4] if arms else []]


## [defining lines seen, required, all seen ones right] on a score() result.
static func need(r: Dictionary, sign: int) -> Array:
	var d: Array = defining(sign)
	var req: int = 0
	var seen: int = 0
	var right: bool = true
	for g in range(2):
		for i: int in d[g]:
			req += 1
			# a leg: one side seen (the lifted one); an arm: both sides
			if int((r.sides as Array)[i]) >= (1 if g == 0 else 2):
				seen += 1
				right = right and int((r.lines as Array)[i]) == 1
	return [seen, req, right]


static func bridge_ms(st: Dictionary) -> int:
	return clampi(int(2.6 * float(st.feed_dt)), BRIDGE_MIN_MS, BRIDGE_MAX_MS)


## A new camera frame into the bridged pose; its score against `sign`. own_ok: the person's own
## version of the sign read it (sign_poses.gd), which passes the frame too.
## own_prev: it read the finished step's target (REST).
static func frame(st: Dictionary, n: PackedFloat32Array, frame_ms: int, sign: int, now_ms: int, own_ok: bool = false, own_prev: bool = false) -> void:
	if n.size() != N * 4:
		return
	if int(st.frame_ms) >= 0 and frame_ms > int(st.frame_ms):
		var dt: float = float(frame_ms - int(st.frame_ms))
		st["feed_dt"] = lerpf(float(st.feed_dt), clampf(dt, 30.0, 1500.0), 0.3)
	st["frame_ms"] = frame_ms
	st["frames"] = int(st.frames) + 1
	var pose: PackedFloat32Array = st.pose
	if pose.size() != N * 4:
		pose = PackedFloat32Array()
		pose.resize(N * 4)
	var seen: PackedFloat64Array = st.seen
	var br: int = bridge_ms(st)
	for j in range(N):
		if n[j * 4 + 3] >= VIS:
			for k in range(4):
				pose[j * 4 + k] = n[j * 4 + k]
			seen[j] = float(frame_ms)
		elif float(frame_ms) - seen[j] > float(br):
			pose[j * 4 + 3] = 0.0
	st["pose"] = pose
	st["seen"] = seen
	var t: Array = torso(pose)
	if not t.is_empty():
		st["torso"] = t
	var r: Dictionary = score(pose, sign)
	st["score"] = float(r.score)
	st["used"] = float(r.used)
	st["joints"] = int(r.joints)
	st["lines"] = r.lines
	var nd: Array = need(r, sign)
	st["need"] = int(nd[0])
	st["need_of"] = int(nd[1])
	if not bool(st.rest):
		var pr: Dictionary = score(pose, int(st.prev))
		if float(pr.used) >= USED_MIN:
			if float(pr.score) >= PASS or own_prev:
				st["prev_ms"] = now_ms
				st["prev_miss"] = 0
			else:
				st["prev_miss"] = int(st.prev_miss) + 1
				if int(st.prev_miss) >= MISSES_BREAK:
					st["rest"] = true
		if not bool(st.rest):
			st["ok"] = false
			return
	if float(r.used) < USED_MIN or int(nd[0]) < int(nd[1]):
		return
	st["usable_ms"] = now_ms
	var val: float = 1.0 if own_ok else float(r.score)
	if not bool(nd[2]) and not own_ok:
		val = minf(val, WRONG_CAP)
	var sm: float = _smooth(st, now_ms, val)
	st["smooth"] = sm
	if sm >= PASS:
		st["ok"] = true
		st["miss"] = 0
		st["low_ms"] = -1
		st["good_ms"] = now_ms
	elif bool(st.ok) and sm >= KEEP:
		st["miss"] = 0
		st["low_ms"] = -1
		st["good_ms"] = now_ms
	elif bool(st.ok):
		# under KEEP: the hold freezes; BREAK_MS continuously under it ends it
		st["miss"] = int(st.miss) + 1
		if int(st.low_ms) < 0:
			st["low_ms"] = now_ms
		if now_ms - int(st.low_ms) >= BREAK_MS:
			_break(st)


static func _break(st: Dictionary) -> void:
	st["ok"] = false
	st["low_ms"] = -1
	st["win"] = []


## The (upper) median of the usable values of the last WIN_MS, this one included.
static func _smooth(st: Dictionary, now_ms: int, val: float) -> float:
	var w: Array = []
	for e: Array in st.win:
		if now_ms - int(e[0]) <= WIN_MS:
			w.append(e)
	w.append([now_ms, val])
	st["win"] = w
	var v: Array = w.map(func(e): return float(e[1]))
	v.sort()
	return float(v[v.size() / 2])


## The hold moved on by dt seconds at now_ms. True when it is full.
static func advance(st: Dictionary, now_ms: int, dt: float) -> bool:
	var gap: int = bridge_ms(st)
	if not bool(st.rest) and now_ms - maxi(int(st.rest_ms), int(st.prev_ms)) >= REST_MS:
		st["rest"] = true
	if bool(st.ok) and int(st.usable_ms) >= 0 and now_ms - int(st.usable_ms) > LOST_MS:
		_break(st)
	if bool(st.ok) and int(st.low_ms) >= 0 and now_ms - int(st.low_ms) >= BREAK_MS:
		_break(st)
	var h: float = float(st.hold_ms)
	if bool(st.ok):
		if int(st.miss) == 0 and now_ms - int(st.good_ms) <= gap:
			h += dt * 1000.0
	else:
		h -= dt * 2000.0
	st["hold_ms"] = clampf(h, 0.0, float(HOLD_MS))
	st["hold"] = float(st.hold_ms) / float(HOLD_MS)
	return float(st.hold_ms) >= float(HOLD_MS)


## One landmark in the shared frame's raw space: aspect undone, mirrored as Live draws.
static func _raw(n: PackedFloat32Array, j: int) -> Vector2:
	return Vector2((1.0 - n[j * 4]) * ASPECT, n[j * 4 + 1])


static func _p3(n: PackedFloat32Array, j: int) -> Vector3:
	return Vector3(n[j * 4] * ASPECT, n[j * 4 + 1], n[j * 4 + 2] * ASPECT * Z_W)


## [hips' midpoint, shoulder-hip span] in raw space, [] without both shoulders and both hips.
static func torso(n: PackedFloat32Array) -> Array:
	if n.size() != N * 4:
		return []
	for j: int in [L_SH, R_SH, L_HIP, R_HIP]:
		if n[j * 4 + 3] < VIS:
			return []
	var hip: Vector2 = (_raw(n, L_HIP) + _raw(n, R_HIP)) / 2.0
	var sh: Vector2 = (_raw(n, L_SH) + _raw(n, R_SH)) / 2.0
	var s: float = hip.distance_to(sh)
	return [] if s < 0.02 else [hip, s]


## The skeleton in the figure's units (33 entries: Vector2, or null when not seen), [] with no torso.
static func points(n: PackedFloat32Array, t: Array) -> Array:
	if n.size() != N * 4 or t.size() != 2:
		return []
	var out: Array = []
	for j in range(N):
		out.append((_raw(n, j) - Vector2(t[0])) / float(t[1]) if n[j * 4 + 3] >= VIS else null)
	return out


## Half the shoulders' and the hips' width in the figure's units (defaults when unseen).
static func halves(pts: Array) -> Vector2:
	var sh: float = 0.3
	var hp: float = 0.2
	if pts.size() == N and pts[L_SH] != null and pts[R_SH] != null:
		sh = clampf(absf((pts[R_SH] as Vector2).x - (pts[L_SH] as Vector2).x) / 2.0, 0.1, 0.5)
	if pts.size() == N and pts[L_HIP] != null and pts[R_HIP] != null:
		hp = clampf(absf((pts[R_HIP] as Vector2).x - (pts[L_HIP] as Vector2).x) / 2.0, 0.05, 0.4)
	return Vector2(sh, hp)


## The target figure (sign_board.gd figure: polylines torso, left leg, right leg, left arm, right arm,
## head) with its arms on the shoulders and its legs on the hips where the person's are.
static func placed(fig: Array, half: Vector2) -> Array:
	var out: Array = []
	for i in range(fig.size()):
		var pl: PackedVector2Array = (fig[i] as PackedVector2Array).duplicate()
		var off := Vector2.ZERO
		if i == 1 or i == 2:
			# the legs start SignBoard.HIP_X off the midline; put them on the hips' half width
			off = Vector2((half.y - 0.08) * (-1.0 if i == 1 else 1.0), 0.0)
		elif i == 3 or i == 4:
			off = Vector2(-half.x if i == 3 else half.x, 0.0)
		for k in range(pl.size()):
			pl[k] += off
		out.append(pl)
	if out.size() >= 5:
		# the shoulders' line, so the arms hang off one body
		out.append(PackedVector2Array([Vector2(-half.x, -1), Vector2(half.x, -1)]))
	return out


static func _deg(joint: String, n: PackedFloat32Array, t: Array) -> float:
	var a: Vector3 = _p3(n, int(t[0])) - _p3(n, int(t[1]))
	var b: Vector3 = _p3(n, int(t[2])) - _p3(n, int(t[1]))
	if a.length() < 1e-5 or b.length() < 1e-5:
		return NAN
	var inner: float = rad_to_deg(a.angle_to(b))
	match joint:
		"shoulder":
			return inner
		"ankle":
			return 90.0 - inner
	return 180.0 - inner


## {score 0..1, used weight, joints used, lines: per line 1 right / 0 wrong / -1 unseen}.
static func score(n: PackedFloat32Array, sign: int) -> Dictionary:
	var lines: Array = [-1, -1, -1, -1, -1, -1]
	var sides: Array = [0, 0, 0, 0, 0, 0]
	if n.size() != N * 4 or sign < 0:
		return {"score": 0.0, "used": 0.0, "joints": 0, "lines": lines, "sides": sides}
	var used: float = 0.0
	var got: float = 0.0
	var joints: Dictionary = {}
	for i in range(6):
		var j: String = HavataSign.JOINT_OF_LINE[i]
		var c: Array = HavataSign.CORNER_DEG[j]
		var mid: float = (float(c[0]) + float(c[1])) / 2.0
		var yang_up: bool = float(c[1]) > float(c[0])
		var want: bool = (sign >> i) & 1 == 1
		var n_seen: int = 0
		var n_ok: int = 0
		for t: Array in HavataSign.TRIPLES[j]:
			var vis: bool = true
			for k: int in t:
				vis = vis and n[k * 4 + 3] >= VIS
			if not vis:
				continue
			var d: float = _deg(j, n, t)
			if is_nan(d):
				continue
			n_seen += 1
			for k: int in t:
				joints[k] = true
			if ((d > mid) == yang_up) == want:
				n_ok += 1
		sides[i] = n_seen
		if n_seen == 0:
			continue
		var right: bool = n_ok >= 1 if (i < 3 and not want) else n_ok == n_seen
		lines[i] = 1 if right else 0
		used += WEIGHT[i]
		got += WEIGHT[i] if right else 0.0
	return {"score": got / used if used > 0.0 else 0.0, "used": used, "joints": joints.size(), "lines": lines, "sides": sides}


## The proof line's words.
static func proof(st: Dictionary) -> String:
	return "practice_match id=%s score=%.2f/%.2f used=%.2f/%.2f joints=%d need=%d/%d rest=%s hold=%d/%dms ok=%s fps=%.1f" % [
		String(st.id), float(st.score), PASS, float(st.used), USED_MIN, int(st.joints), int(st.get("need", 0)), int(st.get("need_of", 0)),
		str(bool(st.get("rest", true))).to_lower(), int(st.hold_ms), HOLD_MS,
		str(bool(st.ok)).to_lower(), 1000.0 / maxf(1.0, float(st.feed_dt))]
