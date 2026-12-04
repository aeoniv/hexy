extends RefCounted
## (b205b, mock v7) THE PRACTICE IN THE DISC, drawn on a face (face.gd): your white ghost in Live's
## disc fit (disc_fit.gd), the gold target (sign_board.gd figure) anchored on your hips and torso
## in the same frame, the hold ring around the disc, and (Learn) the capture's round ticks.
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


## d: {skeleton: [33*4], sign?, figure?, hold, rounds?, caught?}. The disc: f.size / 2, f.side() / 2.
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
	# the target: anchored on your hips, sized by your torso (else the disc's own place)
	var fig: Array = d.get("figure", []) if d.get("figure") is Array else []
	if not fig.is_empty():
		var hip: Vector2 = c0 + Vector2(0.0, r * 0.18)
		var sc: float = r * 0.36
		if seen.call(11) and seen.call(12) and seen.call(23) and seen.call(24):
			hip = (at.call(23) + at.call(24)) / 2.0
			sc = hip.distance_to((at.call(11) + at.call(12)) / 2.0)
		for pl: PackedVector2Array in fig:
			for k in range(pl.size() - 1):
				var seg: Array = Fit.clip_seg(hip + pl[k] * sc, hip + pl[k + 1] * sc, c0, r)
				if seg.size() == 2:
					f.call("line", seg[0], seg[1], GOLD, f.call("px", Style.HABIT_W))
					out.target += 1
	# your ghost
	if whole:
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
