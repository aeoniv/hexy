extends SceneTree
## (port batch 5) ix64-hexy tests/hexagram_smoke.gd, paths only. hexagram.gd is at
## scripts/logic/q6/hexagram.gd. Not carried: every section that builds the original creature.gd /
## character.gd (one changing line, the line in motion, hour-scale decay, vitality, replay, the two
## files agree, no red words): the port has its own creature and character, not those two.
## THE CREATURE AS A HEXAGRAM, PINNED HEADLESS — the rest of Phase 13's
## Done-when, the half `character_smoke.gd` deliberately does not cover.
##
## `character_smoke.gd` proves the six needs and their decay. This suite proves
## the READING: that six lines resolve to exactly one King Wen hexagram with
## exactly one changing line, that the number is the real King Wen sequence and
## not a plausible-looking table, that vitality never enters a red state no
## matter how long the creature is neglected, and that a reading is a pure
## function of (events, now).
##
## What is asserted, in order:
##   1. THE TABLE IS THE SEQUENCE — all 64 cells are distinct and are exactly
##      1..64, so a single typo in the grid is a red suite rather than a lie
##      nobody notices,
##   2. SPOT CHECKS BY HAND — 1 Qian (all open), 2 Kun (all closed), 11 Tai,
##      12 Pi, 63 Jiji, 64 Weiji, and the two classic changing-line walks
##      (Qian's bottom line moving gives 44 Gou; Kun's bottom line moving gives
##      24 Fu), each cited where it is asserted,
##   3. EXACTLY ONE HEXAGRAM, EXACTLY ONE CHANGING LINE, over a sweep of all
##      64 line states, and the changed hexagram is always a DIFFERENT one,
##   4. THE CHANGING LINE IS THE ONE IN MOTION — the need nearest its
##      threshold wins, ties to the lowest line,
##   5. HOUR-SCALE DECAY on synthetic time — food fed full is half gone at its
##      half-life, and the creature never reads its own clock,
##   6. VITALITY NEVER ENTERS A RED STATE — every need starved for a month and
##      the number still stands on the floor, above zero,
##   7. DETERMINISTIC REPLAY — the same events and the same `now` give the same
##      reading, and a live creature agrees with a replay of its own history,
##   8. THE TWO FILES AGREE — need names and line order are identical to
##      `character.gd`'s, and the weights sum to one,
##   9. NO RED WORDS anywhere in `scripts/creature/`.
## Prints === ALL PASS === or fails.

const Hex = preload("res://scripts/logic/q6/hexagram.gd")

const HOUR_MS := 3600 * 1000
const DAY_MS := 24 * HOUR_MS

var _fails := 0
## EVERY CHECK IS COUNTED — a suite that prints ALL PASS because a preload
## failed and a whole section skipped is worse than a red one.
const MIN_CHECKS := 64
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	_table_is_the_sequence()
	_spot_checks_by_hand()
	pass  # (port batch 5) not carried: _one_hexagram_one_changing_line()
	pass  # (port batch 5) not carried: _changing_line_is_the_one_in_motion()
	pass  # (port batch 5) not carried: _hour_scale_decay()
	pass  # (port batch 5) not carried: _vitality_never_red()
	pass  # (port batch 5) not carried: _deterministic_replay()
	pass  # (port batch 5) not carried: _the_two_files_agree()
	pass  # (port batch 5) not carried: _no_red_words()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


# ── 1. the table is the sequence ────────────────────────────────────────────


func _table_is_the_sequence() -> void:
	var seen := {}
	for row in Hex.KING_WEN:
		_check(row.size() == 8, "grid row has eight columns")
		for n in row:
			seen[n] = true
	_check(Hex.KING_WEN.size() == 8, "grid has eight rows")
	_check(seen.size() == 64, "grid holds 64 distinct numbers (got %d)" % seen.size())
	var missing := []
	for n in range(1, 65):
		if not seen.has(n):
			missing.append(n)
	_check(missing.is_empty(), "grid is exactly 1..64, missing: %s" % str(missing))
	# And the same claim read through the public door: every six-bit state
	# gives a number in range, and no two states give the same one.
	var by_bits := {}
	for bits in 64:
		var n := Hex.number(bits)
		_check_quiet(n >= 1 and n <= 64, "number(%d) in 1..64" % bits)
		by_bits[n] = true
	_check(by_bits.size() == 64, "the 64 states map onto 64 distinct hexagrams")
	# Out of range is a caller bug, not an invented reading.
	_check(Hex.number(64) == 0, "seven bits is not a hexagram, and says 0")
	_check(Hex.number(-1) == 0, "a negative state is not a hexagram, and says 0")


## A quieter check for the inside of a 64-long loop — counted, but only
## printed when it fails, so the suite's output stays readable.
func _check_quiet(cond: bool, what: String) -> void:
	_checks += 1
	if not cond:
		_fails += 1
		printerr("FAIL ", what)


# ── 2. spot checks, verified by hand ────────────────────────────────────────


func _spot_checks_by_hand() -> void:
	# Six open lines is 1, Qian, the creative. Six closed is 2, Kun, the
	# receptive. These two are the Done-when's own examples.
	_check(Hex.number(0b111111) == 1, "all six lines open is 1, Qian")
	_check(Hex.number(0b000000) == 2, "all six lines closed is 2, Kun")
	# 11 Tai (peace) is earth ABOVE heaven: lower trigram Qian (lines 1-3
	# open, bits 000111 read bottom-first), upper trigram Kun (lines 4-6
	# closed). 12 Pi (standstill) is its mirror.
	_check(Hex.number(0b000111) == 11, "body/food/breath open, the rest closed, is 11 Tai")
	_check(Hex.number(0b111000) == 12, "body/food/breath closed, the rest open, is 12 Pi")
	# 63 Jiji (after completion) is water above fire: lower Li (yang-yin-yang,
	# bits 101), upper Kan (yin-yang-yin, bits 010) — bottom-first that is
	# 010101. 64 Weiji (before completion) is its mirror, 101010.
	_check(Hex.number(0b010101) == 63, "fire below water is 63 Jiji")
	_check(Hex.number(0b101010) == 64, "water below fire is 64 Weiji")
	# THE CHANGING LINE WALKS. Qian with its BOTTOM line moving is the
	# canonical 1 → 44 Gou; Kun with its bottom line moving is 2 → 24 Fu, the
	# return. Both are textbook readings, checkable against any edition.
	_check(Hex.changed_number(0b111111, 1) == 44, "1 Qian with line 1 moving becomes 44 Gou")
	_check(Hex.changed_number(0b000000, 1) == 24, "2 Kun with line 1 moving becomes 24 Fu")
	# Flipping is its own inverse, on every line of every state.
	for bits in 64:
		for line in range(1, 7):
			_check_quiet(
				Hex.flip(Hex.flip(bits, line), line) == bits,
				"flip twice is identity (%d, line %d)" % [bits, line]
			)
	_check(true, "flipping any line of any state twice returns the state")
	_check(Hex.flip(0b101010, 0) == 0b101010, "a line outside 1..6 flips nothing")
	_check(Hex.flip(0b101010, 7) == 0b101010, "a line above six flips nothing")
	# The key reads bottom-to-top, body first, and round-trips through bits.
	_check(Hex.key(0b000001) == "100000", "the key reads bottom-first: body open alone")
	_check(
		Hex.bits_from([true, false, false, false, false, false]) == 0b000001,
		"bits_from reads body first too"
	)


# ── 3. one hexagram, one changing line, over every state ────────────────────


# ── 4. the changing line is the one nearest its threshold ───────────────────


# ── 5. hour-scale decay on synthetic time ───────────────────────────────────


# ── 6. vitality never enters a red state ────────────────────────────────────


# ── 7. deterministic replay ─────────────────────────────────────────────────


# ── 8. the two files agree ──────────────────────────────────────────────────


# ── 9. no red words ─────────────────────────────────────────────────────────

