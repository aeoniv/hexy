extends SceneTree

## B9 -- THE HABITS -> Q6 EDGE. Character.to_q6_bias (needs + mushroom-body
## habits) enters Pacing's Gibbs potential as `habit_bias`.
##   1. the habits CHANGE the walk: same beats, different mass, and a thin
##      election is tipped toward the corner the habits lean at;
##   2. XOR-equivariance survives: relabel the body and target by g and move
##      habit_bias by Lattice.xor_bias(h, g), and every beat's mass is the
##      original relabelled by g and every flip lands on bits ^ g.

const PacingScript = preload("res://scripts/logic/q6/pacing.gd")
const LatticeScript = preload("res://scripts/logic/q6/q6_lattice.gd")
const CharacterScript = preload("res://scripts/logic/brain/character.gd")

const T0_MS: int = 1_000_000
const BEAT_MS: int = 500

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST HABITS -> Q6 (B9) ---")
	_test_habits_change_walk()
	_test_character_bias_reaches_pacing()
	for g in [0, 1, 0b100000, 0b010101, 0b110011, 63]:
		_test_xor_equivariance(g)
	print("\n%s: %d failure(s)" % ["PASSED" if failures == 0 else "FAILED", failures])
	quit(1 if failures > 0 else 0)


func _pacing(bits: int) -> Pacing:
	var p: Pacing = PacingScript.new()
	p.cube = Q6Core.new(false)  # the GDScript cube, never the native lease
	p.reset(bits)
	return p


func _l1(a: PackedFloat64Array, b: PackedFloat64Array) -> float:
	var s := 0.0
	for i in a.size():
		s += absf(a[i] - b[i])
	return s


func _test_habits_change_walk() -> void:
	var body: int = 0b000000
	var target: int = 0b000011  # two lines apart: lines 1 and 2 both call
	var plain: Pacing = _pacing(body)
	var lean: Pacing = _pacing(body)
	# Habits: line 2 strongly yang, line 1 strongly yin.
	lean.habit_bias = PackedFloat64Array([-1.0, 1.0, 0.0, 0.0, 0.0, 0.0])
	for k in 6:
		var now: int = T0_MS + k * BEAT_MS
		# A hair-thin machine election; stillness low so nothing flips.
		plain.tick(now, target, 0.3, 0.0, 0.05, 0.05)
		lean.tick(now, target, 0.3, 0.0, 0.05, 0.05)
	var d: float = _l1(plain.cube.state(), lean.cube.state())
	check(d > 1e-3, "habit_bias moves the Q6 mass (L1 %.4f)" % d)
	var m_plain: PackedFloat64Array = plain.cube.state()
	var m_lean: PackedFloat64Array = lean.cube.state()
	check(m_lean[0b000010] > m_plain[0b000010],
		"habits push mass onto the corner they lean at (line 2)")
	check(m_lean[0b000001] < m_plain[0b000001],
		"habits pull mass off the corner they lean against (line 1)")
	check(lean.best_neighbour() == 1,
		"thin election tipped: best neighbour is line 2 (got %d, plain %d)"
			% [lean.best_neighbour(), plain.best_neighbour()])
	var off: Pacing = _pacing(body)
	off.habit_bias = lean.habit_bias
	off.habit_weight = 0.0
	for k in 6:
		off.tick(T0_MS + k * BEAT_MS, target, 0.3, 0.0, 0.05, 0.05)
	check(_l1(plain.cube.state(), off.cube.state()) < 1e-12,
		"habit_weight 0 is the old walk exactly")


func _test_character_bias_reaches_pacing() -> void:
	var ch: Character = CharacterScript.new()
	var b: PackedFloat64Array = ch.to_q6_bias(true)
	check(b.size() == 6, "Character.to_q6_bias hands six lines")
	var nonzero := false
	for v in b:
		nonzero = nonzero or absf(v) > 1e-6
	if not nonzero:
		# A resting homeostat at 0.5 has no lean; give it one to carry.
		b = PackedFloat64Array([0.8, -0.8, 0.0, 0.0, 0.0, 0.0])
	var plain: Pacing = _pacing(0)
	var fed: Pacing = _pacing(0)
	fed.habit_bias = b
	plain.tick(T0_MS, 0b000011, 0.3, 0.0, 0.05, 0.05)
	fed.tick(T0_MS, 0b000011, 0.3, 0.0, 0.05, 0.05)
	check(_l1(plain.cube.state(), fed.cube.state()) > 1e-4,
		"a Character's to_q6_bias, handed to Pacing, moves the walk")


func _test_xor_equivariance(g: int) -> void:
	var body: int = 0b001010
	var h := PackedFloat64Array([0.6, -0.9, 0.3, -0.2, 0.8, -0.5])
	var a: Pacing = _pacing(body)
	var b: Pacing = _pacing(body ^ g)
	a.habit_bias = h
	b.habit_bias = LatticeScript.xor_bias(h, g)
	var targets: Array[int] = [0b110101, 0b110101, 0b000111, 0b000111, 0b101000,
		0b101000, 0b101000, 0b011110, 0b011110, 0b011110]
	var ok_mass := true
	var ok_bits := true
	var ok_flip := true
	var worst := 0.0
	var flips := 0
	for k in targets.size():
		var now: int = T0_MS + k * 1200
		var t: int = targets[k]
		# Alternate calm and surge so both civil and martial branches run.
		var exc: float = 0.95 if k % 3 == 2 else 0.1
		var ra: Dictionary = a.tick(now, t, 0.9, exc, 0.7, 0.4)
		var rb: Dictionary = b.tick(now, t ^ g, 0.9, exc, 0.7, 0.4)
		var sa: PackedFloat64Array = a.cube.state()
		var sb: PackedFloat64Array = b.cube.state()
		for x in 64:
			var e: float = absf(sb[x ^ g] - sa[x])
			worst = maxf(worst, e)
			if e > 1e-9:
				ok_mass = false
		if not ra.is_empty():
			flips += 1
		if b.bits != (a.bits ^ g):
			ok_bits = false
		if ra.is_empty() != rb.is_empty() or (not ra.is_empty() and int(ra["line"]) != int(rb["line"])):
			ok_flip = false
	check(ok_mass, "g=%d: mass with habits is the original relabelled (max err %s)" % [g, str(worst)])
	check(ok_bits, "g=%d: body bits walk to bits ^ g" % g)
	check(ok_flip and flips > 0, "g=%d: same %d flips on the same lines" % [g, flips])
	var hh: PackedFloat64Array = LatticeScript.xor_bias(LatticeScript.xor_bias(h, g), g)
	check(_l1(hh, h) == 0.0, "g=%d: xor_bias is an involution" % g)
