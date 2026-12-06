extends RefCounted
## (b204, owner) THE 64 SIGN POSES ON ONE BOARD: 8 x 8, the rows the upper trigram, the columns the
## lower, both in the King Wen table's trigram order (Heaven, Thunder, Water, Mountain, Earth, Wind,
## Fire, Lake; the codes of q6/king_wen.gd TRIGRAM_NAMES). Cell (r, c) holds the sign
## lower | upper << 3 (bit i = line i + 1, bottom up: ankle, knee, hip, shoulder, elbow, wrist; the
## same six bits havata_sign.gd reads off a body), its King Wen number from q6.
## figure(sign): the pose as a stick figure, from Havata's two corners per joint (havata_sign.gd
## CORNER_DEG: the yang corner when the line is set, else the yin one): two legs from the front (ankle, knee,
## hip flexion; a flexed hip or knee lifts one), arms in front (shoulder abduction, elbow and wrist flexion). Unit coordinates:
## the hips at (0, 0), the shoulders at (0, -1), y down.
## limbs(lines, sign): per line 1 match, 0 off, -1 unseen, for the live skeleton's colours.
## Pure.

const KingWen := preload("res://scripts/logic/q6/king_wen.gd")
const HavataSign := preload("res://scripts/logic/body/havata_sign.gd")

## Trigram codes (bit 0 = the bottom line) in the King Wen table's order.
## The legs' start either side of the hips' midpoint.
const HIP_X: float = 0.08
const ORDER: PackedInt32Array = [7, 1, 2, 4, 0, 6, 5, 3]


static func sign_at(row: int, col: int) -> int:
	return int(ORDER[col & 7]) | (int(ORDER[row & 7]) << 3)


static func cell_of(sign: int) -> Vector2i:
	return Vector2i(ORDER.find(sign & 7), ORDER.find((sign >> 3) & 7))


## The 64 cells, row by row: {row, col, sign, kw}.
static func cells() -> Array:
	var out: Array = []
	for r in range(8):
		for c in range(8):
			var s: int = sign_at(r, c)
			out.append({"row": r, "col": c, "sign": s, "kw": KingWen.number(s)})
	return out


static func _deg(sign: int, line: int) -> float:
	var c: Array = HavataSign.CORNER_DEG[HavataSign.JOINT_OF_LINE[line]]
	return float(c[1]) if (sign >> line) & 1 == 1 else float(c[0])


## One leg from the front: hip flexion hd, knee flexion kd, ankle ankd (degrees); side -1 / +1.
static func _leg(side: float, hd: float, kd: float, ankd: float) -> PackedVector2Array:
	var hip := Vector2(side * HIP_X, 0.0)
	var hip_a: float = deg_to_rad(hd)
	var out_a: float = deg_to_rad(4.0 + 8.0 * clampf(hd / 100.0, 0.0, 1.0))
	var thigh := Vector2(side * sin(out_a) * 0.95, cos(hip_a) * 0.95)
	var k: Vector2 = hip + thigh
	var knee_a: float = hip_a - deg_to_rad(kd)
	var sy: float = maxf(cos(knee_a) * 0.9, 0.25)  # the shin hangs from the knee
	var shin := Vector2(0.0, sy)
	var a: Vector2 = k + shin
	var up: Vector2 = (-shin).normalized()
	var foot: Vector2 = up.rotated(side * deg_to_rad(90.0 - ankd)) * 0.3
	return PackedVector2Array([hip, k, a, a + foot])


## The stick figure: polylines in unit coordinates: torso, left leg, right leg, left arm, right arm, head.
static func figure(sign: int) -> Array:
	var hip := Vector2.ZERO
	var sh := Vector2(0, -1)
	var head := Vector2(0, -1.32)
	var out: Array = []
	out.append(PackedVector2Array([hip, sh]))
	# legs from the FRONT like the arms (owner 2026-12-06: one profile leg read as "standing on one
	# leg"): two legs [left, right], slightly apart; a flexed hip or knee (line off) lifts the RIGHT
	# one (+x): the thigh foreshortened and angled out, the shin hanging from the knee, the foot by
	# the ankle line. The other leg stands straight.
	var lifted: bool = (sign >> 1) & 1 == 0 or (sign >> 2) & 1 == 0
	for side in [-1.0, 1.0]:
		var up: bool = lifted and side > 0.0
		var hd: float = _deg(sign, 2) if (up or not lifted) else float(HavataSign.CORNER_DEG["hip"][1])
		var kd: float = _deg(sign, 1) if (up or not lifted) else float(HavataSign.CORNER_DEG["knee"][1])
		out.append(_leg(side, hd, kd, _deg(sign, 0)))
	# arms in front, both sides: abducted from the torso by the shoulder angle
	for side in [-1.0, 1.0]:
		var sa: float = deg_to_rad(_deg(sign, 3))
		var upper := Vector2(side * sin(sa), cos(sa)) * 0.62
		var ea: float = sa + deg_to_rad(_deg(sign, 4))
		var fore := Vector2(side * sin(ea), cos(ea)) * 0.55
		var wa: float = ea + deg_to_rad(_deg(sign, 5))
		var hand := Vector2(side * sin(wa), cos(wa)) * 0.18
		var e: Vector2 = sh + upper
		var w: Vector2 = e + fore
		out.append(PackedVector2Array([sh, e, w, w + hand]))
	# the head: a small hexagon
	var hx := PackedVector2Array()
	for i in range(7):
		hx.append(head + Vector2.from_angle(TAU * float(i) / 6.0) * 0.18)
	out.append(hx)
	return out


## Per line: 1 the body's line matches the sign's, 0 it does not, -1 the joint is not seen.
static func limbs(lines: Array, sign: int) -> Array:
	var out: Array = []
	for i in range(6):
		var l: int = int(lines[i]) if i < lines.size() else -1
		out.append(-1 if l < 0 else (1 if l == ((sign >> i) & 1) else 0))
	return out
