class_name Cast
extends RefCounted

## A figure arrives from sensor noise or from the room's peers.
## Both casts are pure and deterministic.
##
## Line values: 6 old yin (yin, moving), 7 young yang, 8 young yin,
##              9 old yang (yang, moving).
## Returned dictionaries: {bits:int, moving:int, throws:Array[int]}


## (B8, D47) THE CAST FROM NOISE: three coins for each line, drawn from bytes
## handed in (on the phone, the motion sensor's noise); three alike and that
## line of the present figure changes -- one chance in four. No random number
## generator of its own: the same bytes give the same cast.
##
## The bits are read in order, bit 0 of byte 0 first (bit n is bit n % 8 of
## byte n / 8). Line i (0 = bottom) reads bits 6i .. 6i + 5; its coin k is the
## parity of bits 6i + 2k and 6i + 2k + 1, so a noise bit that leans by e
## leans the coin by only 2e^2. Six lines read 36 bits: the first
## NOISE_BYTES bytes. Fewer bytes, or bytes all of one value (no noise at
## all): no cast, {}.
## {bits: the present figure, moving: the lines that change, throws,
##  figure: the figure cast, coins: the 18 coins, line 1's three first,
##  1 = heads}
const NOISE_COINS: int = 3
const NOISE_BITS_PER_COIN: int = 2
const NOISE_BYTES: int = 5


static func noise_cast(present: int, noise: PackedByteArray) -> Dictionary:
	if noise.size() < NOISE_BYTES or noise.count(noise[0]) == noise.size():
		return {}
	present &= 63
	var moving: int = 0
	var coins: Array[int] = ([] as Array[int])
	for i in range(6):
		var heads: int = 0
		for k in range(NOISE_COINS):
			var n: int = (i * NOISE_COINS + k) * NOISE_BITS_PER_COIN
			var coin: int = _noise_bit(noise, n) ^ _noise_bit(noise, n + 1)
			coins.append(coin)
			heads += coin
		if heads == 0 or heads == NOISE_COINS:
			moving |= 1 << i
	return {"bits": present, "moving": moving, "throws": throws_of(present, moving),
		"figure": transform(present, moving), "coins": coins}


static func _noise_bit(noise: PackedByteArray, n: int) -> int:
	return (noise[n >> 3] >> (n & 7)) & 1


## Per-line majority across peers, read the same way on every phone.
##
## A tie cannot be broken by "the first peer": each phone lists itself first,
## so first is a different person on every device and the room would disagree
## with itself. The anchor is therefore a property of the SET -- the peer with
## the smallest `who` when ids are passed, otherwise the numerically lowest
## bits value -- which every phone computes identically.
##
## A line whose majority is thin (margin <= 1) is moving. One voice alone has
## no margin to be thin: a room of one is not a room arguing with itself, so
## nothing moves.
static func room_cast(peer_bits: Array[int], ids: Array[String] = ([] as Array[String])) -> Dictionary:
	if peer_bits.is_empty():
		return {"bits": 0, "moving": 0, "throws": throws_of(0, 0)}
	var anchor: int = int(peer_bits[anchor_index(peer_bits, ids)]) & 63
	var alone: bool = peer_bits.size() <= 1
	var bits: int = 0
	var moving: int = 0
	for i in range(6):
		var yang: int = 0
		for p in peer_bits:
			if (int(p) >> i) & 1 == 1:
				yang += 1
		var yin: int = peer_bits.size() - yang
		var line: int = 0
		if yang > yin:
			line = 1
		elif yin > yang:
			line = 0
		else:
			line = (anchor >> i) & 1
		if line == 1:
			bits |= 1 << i
		if not alone and absi(yang - yin) <= 1:
			moving |= 1 << i
	return {"bits": bits, "moving": moving, "throws": throws_of(bits, moving)}


## Which peer a tied line is read from: smallest id when ids line up with the
## bits, else the lowest bits value. Never the caller's own position.
static func anchor_index(peer_bits: Array[int], ids: Array[String] = ([] as Array[String])) -> int:
	if peer_bits.is_empty():
		return 0
	var best: int = 0
	var by_id: bool = ids.size() == peer_bits.size()
	for i in range(1, peer_bits.size()):
		if by_id:
			if String(ids[i]) < String(ids[best]):
				best = i
		elif (int(peer_bits[i]) & 63) < (int(peer_bits[best]) & 63):
			best = i
	return best


static func transform(bits: int, moving: int) -> int:
	return (bits ^ moving) & 63


## Line values implied by a (bits, moving) pair, bottom line first.
static func throws_of(bits: int, moving: int) -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for i in range(6):
		var yang: bool = ((bits >> i) & 1) == 1
		var mv: bool = ((moving >> i) & 1) == 1
		if yang:
			out.append(9 if mv else 7)
		else:
			out.append(6 if mv else 8)
	return out


# ── THE ONE CAST: A SHAKE PER LINE, MIXED WITH THE FLY BRAIN ────────────────
#
# The standard three-coin method: heads 3, tails 2, three coins summed per line, line 1 (the
# bottom) first: 6 old yin and 9 old yang move, 7 and 8 hold. The cause of each coin is shown:
# how hard the phone was shaken (the accelerometer's peak above gravity, m/s^2), the fly brain's
# live activity at that instant (0..1), and the shake's own sample noise (salt). The same three
# give the same coins. Six lines and the cast is final: nothing re-throws a line.

const GRAVITY: float = 9.81
## A shake is a peak at least this far above gravity (m/s^2).
const SHAKE_MIN: float = 6.0
## A shake ends when the reading falls back under this (m/s^2 above gravity).
const SHAKE_REST: float = 2.5
const LINE_NAMES: Array[String] = ["old yin", "young yang", "young yin", "old yang"]


## The peak of |a| above gravity over one shake's samples (|a| in m/s^2), never below 0.
static func shake_strength(accel_mags: Array) -> float:
	var peak: float = 0.0
	for a in accel_mags:
		peak = maxf(peak, float(a) - GRAVITY)
	return peak


static func _mix(x: int) -> int:
	x = x ^ (x >> 31)
	x = x * 0x7f51afd7ed558ccd
	x = x ^ (x >> 29)
	x = x * 0x44ceb9fe1a85ec53
	return x ^ (x >> 32)


## Three coins (1 heads, 0 tails) from the shake's strength, the brain value and the salt.
static func coins_of(strength: float, brain: float, salt: int) -> Array[int]:
	var s: int = int(roundf(strength * 1000.0))
	var b: int = int(roundf(clampf(brain, 0.0, 1.0) * 100000.0))
	var h: int = _mix(_mix(s * 1000003 + salt) ^ (b * 7919 + 0x2545f491))
	var out: Array[int] = []
	for k in range(NOISE_COINS):
		out.append((h >> (k * 11 + 5)) & 1)
	return out


## The line of three coins: heads 3, tails 2.
static func line_of(coins: Array) -> int:
	var v: int = 0
	for c in coins:
		v += 3 if int(c) == 1 else 2
	return v


static func line_name(v: int) -> String:
	return LINE_NAMES[clampi(v, 6, 9) - 6]


## {bits, moving, relating, number, name, relating_number, relating_name, moving_lines [1..6],
## reading, line_meanings} of six throws (line 1 first). Fewer than six: {}.
static func result_of(throws: Array) -> Dictionary:
	if throws.size() < 6:
		return {}
	var bits: int = 0
	var moving: int = 0
	var lines: Array[int] = []
	for i in range(6):
		var v: int = int(throws[i])
		if v == 7 or v == 9:
			bits |= 1 << i
		if v == 6 or v == 9:
			moving |= 1 << i
			lines.append(i + 1)
	var KW = load("res://scripts/logic/q6/king_wen.gd")
	var RD = load("res://scripts/logic/q6/readings.gd")
	var rel: int = transform(bits, moving)
	var n: int = KW.number(bits)
	var meanings: Array[String] = []
	for l in lines:
		meanings.append(RD.line_meaning(n, l))
	return {"bits": bits, "moving": moving, "relating": rel, "number": n, "name": KW.name(bits),
		"relating_number": KW.number(rel), "relating_name": KW.name(rel), "moving_lines": lines,
		"reading": RD.reading(n), "line_meanings": meanings}


## "Line 2: shake 14.2, brain 0.37 -> coins 3 2 3 -> 8 young yin" of one cause.
static func cause_text(c: Dictionary) -> String:
	var cs: PackedStringArray = []
	for k in c.get("coins", []):
		cs.append("3" if int(k) == 1 else "2")
	if c.has("tap_ms"):
		# (b190, owner: "Cast by clicking on Hexy, shake isn't practical") a line is a tap on Hexy
		return "Line %d: tap after %d ms, brain %.2f -> coins %s -> %d %s" % [int(c.line), int(c.tap_ms),
			float(c.brain), " ".join(cs), int(c.value), line_name(int(c.value))]
	return "Line %d: shake %.1f, brain %.2f -> coins %s -> %d %s" % [int(c.line), float(c.strength),
		float(c.brain), " ".join(cs), int(c.value), line_name(int(c.value))]


## The cast's chat lines: the names and numbers, the moving lines, the reading.
static func result_lines(r: Dictionary) -> Array[String]:
	var out: Array[String] = []
	if r.is_empty():
		return out
	if (r.moving_lines as Array).is_empty():
		out.append("%d %s. No moving line: it holds." % [int(r.number), String(r.name)])
	else:
		var ls: PackedStringArray = []
		for l in r.moving_lines:
			ls.append(str(l))
		out.append("%d %s -> %d %s. Moving: %s." % [int(r.number), String(r.name), int(r.relating_number),
			String(r.relating_name), ", ".join(ls)])
	out.append(String(r.reading))
	for m in r.line_meanings:
		out.append(String(m))
	return out


## ONE CAST IN PROGRESS. How it started (source: tap | question | dip | explore), the question,
## the six throws as they land and their causes. Final after six.
class Session:
	extends RefCounted
	var source: String = "tap"
	var question: String = ""
	var throws: Array[int] = []
	var causes: Array = []

	func _init(p_source: String = "tap", p_question: String = "") -> void:
		source = p_source
		question = p_question

	func done() -> bool:
		return throws.size() >= 6

	## One shake: its cause {line, strength, brain, salt, coins, value}, or {} when too weak or final.
	func shake(strength: float, brain: float, salt: int) -> Dictionary:
		if done() or strength < SHAKE_MIN:
			return {}
		var coins: Array[int] = Cast.coins_of(strength, brain, salt)
		var v: int = Cast.line_of(coins)
		throws.append(v)
		var c: Dictionary = {"line": throws.size(), "strength": strength, "brain": brain, "salt": salt,
			"coins": coins, "value": v}
		causes.append(c)
		return c

	## (b190) One tap on Hexy: its cause {line, tap_ms, brain, salt, coins, value}, or {} when final.
	## The coins are the tap's timing (ms since the last tap or the start) and the brain now.
	func tap(tap_ms: int, brain: float, salt: int) -> Dictionary:
		if done():
			return {}
		var coins: Array[int] = Cast.coins_of(float(maxi(1, tap_ms)) / 7.0 + SHAKE_MIN, brain, salt ^ tap_ms)
		var v: int = Cast.line_of(coins)
		throws.append(v)
		var c: Dictionary = {"line": throws.size(), "tap_ms": tap_ms, "strength": float(tap_ms), "brain": brain, "salt": salt,
			"coins": coins, "value": v}
		causes.append(c)
		return c

	func result() -> Dictionary:
		return Cast.result_of(throws)
