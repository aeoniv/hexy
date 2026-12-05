extends RefCounted
## (b205b, mock v7) THE PRACTICE IN THE DISC, drawn on a face (face.gd): Teach's gold target
## (sign_board.gd figure) and your white ghost in one frame (practice_match.gd), Learn's mirror in
## Live's disc fit (disc_fit.gd), the hold ring around the disc, and (Learn) the capture's round ticks.
## Loaded lazily by face_teach.gd / face_learn.gd.

const DISC_FIT: String = "res://ui/disc_fit.gd"
const Style = preload("res://ui/style.gd")
const BONES: Array = [
	[11, 12], [11, 13], [13, 15], [12, 14], [14, 16], [11, 23], [12, 24], [23, 24],
	[23, 25], [25, 27], [27, 31], [24, 26], [26, 28], [28, 32], [0, 11], [0, 12]]
const VIS: float = 0.5
const GHOST: Color = Color(Style.BRIGHT, 0.8)
const GOLD: Color = Style.AMBER
const TRACK: Color = Color(Style.DIM, 0.6)


## d: {skeleton: [33*4], sign?, figure?, ghost?: [33 Vector2 | null], hold, rounds?, caught?}. The disc: f.size / 2, f.side() / 2.
static func draw(f: Control, d: Dictionary, ticks: bool) -> Dictionary:
	var Fit: GDScript = load(DISC_FIT)
	var c0: Vector2 = f.size / 2.0
	var R: float = float(f.call("side")) / 2.0
	var r: float = R * 0.9
	var sk: Array = d.get("skeleton", []) if d.get("skeleton") is Array else []
	var whole: bool = sk.size() == 33 * 4
	var at := func(j: int) -> Vector2: return Fit.fit_norm(float(sk[j * 4]), float(sk[j * 4 + 1]), c0, r, true)
	var seen := func(j: int) -> bool: return whole and float(sk[j * 4 + 3]) >= VIS
	var out: Dictionary = {"ghost": 0, "target": 0}
	# (b205b2) Teach: the target and your ghost in ONE frame (practice_match.gd points: hips at
	# (0, 0), the shoulder-hip span 1), anchored at the disc's own place: a pose that matches
	# lies on the target. Learn (no figure): your mirror in Live's disc fit.
	var fig: Array = d.get("figure", []) if d.get("figure") is Array else []
	var pts: Array = d.get("ghost", []) if d.get("ghost") is Array else []
	var hip: Vector2 = c0 + Vector2(0.0, r * 0.18)
	var sc: float = r * 0.36
	for pl: PackedVector2Array in fig:
		for k in range(pl.size() - 1):
			var seg: Array = Fit.clip_seg(hip + pl[k] * sc, hip + pl[k + 1] * sc, c0, r)
			if seg.size() == 2:
				f.call("line", seg[0], seg[1], GOLD, f.call("px", Style.HABIT_W))
				out.target += 1
	# your ghost
	if not fig.is_empty() and pts.size() == 33:
		for b: Array in BONES:
			var pa: Variant = pts[int(b[0])]
			var pb: Variant = pts[int(b[1])]
			if pa == null or pb == null:
				continue
			var seg3: Array = Fit.clip_seg(hip + (pa as Vector2) * sc, hip + (pb as Vector2) * sc, c0, r)
			if seg3.size() == 2:
				f.call("line", seg3[0], seg3[1], GHOST, f.call("px", Style.W_MID))
				out.ghost += 1
	elif whole:
		for b: Array in BONES:
			if not (seen.call(int(b[0])) and seen.call(int(b[1]))):
				continue
			var seg2: Array = Fit.clip_seg(at.call(int(b[0])), at.call(int(b[1])), c0, r)
			if seg2.size() == 2:
				f.call("line", seg2[0], seg2[1], GHOST, f.call("px", Style.W_MID))
				out.ghost += 1
	# the hold ring around the disc
	var hold: float = clampf(float(d.get("hold", 0.0)), 0.0, 1.0)
	f.call("arc", c0, R * 0.95, 0.0, TAU, TRACK, f.call("px", Style.STRUT))
	if hold > 0.0:
		f.call("arc", c0, R * 0.95, -PI / 2.0, -PI / 2.0 + TAU * hold, GOLD, f.call("px", Style.HABIT_W))
	out["hold"] = hold
	# the capture's ticks at the top of the ring
	if ticks:
		var n: int = int(d.get("rounds", 3))
		for k in range(n):
			var ang: float = -PI / 2.0 + (float(k) - float(n - 1) / 2.0) * 0.16
			var p0: Vector2 = c0 + Vector2.from_angle(ang) * R * 0.84
			var p1: Vector2 = c0 + Vector2.from_angle(ang) * R * 0.92
			f.call("line", p0, p1, GOLD if k < int(d.get("caught", 0)) else TRACK, f.call("px", Style.W_HEAVY))
		out["ticks"] = n
	return out
