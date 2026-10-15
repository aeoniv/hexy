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
