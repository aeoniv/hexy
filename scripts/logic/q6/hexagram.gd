class_name Hexagram
extends RefCounted
## THE SIX LINES, COUNTED AS A NUMBER — Phase 13's other half.
##
## `scripts/brain/character.gd` already holds the six needs and hands out a
## six-bit `lines()` and a six-character `hexagram_text_key()`, and it says in
## its own header that NO KING WEN NUMBER IS PRODUCED THERE. This file is that
## number and nothing else: a pure, static, clockless lookup from six bits to
## the King Wen sequence, plus the changed hexagram you get by flipping the one
## line that is in motion. No needs, no decay, no signals, no node.
##
## ── THE LINE ORDER, STATED ONCE AND OWNED ───────────────────────────────────
##
## BOTTOM LINE FIRST, BODY AT THE BOTTOM. Line 1 (bit 0, least significant) is
## BODY; line 6 (bit 5) is CONNECTION, exactly the order `character.gd` writes
## its `_fullness` array in, so the two files never need a translation step.
## The choice is not arbitrary: the I-Ching draws a hexagram from the ground
## up, the lower trigram is the inner/near world and the upper the outer/far
## one, and the six needs read the same way — BODY, FOOD, BREATH are what a
## person is made of, REST, FOCUS, CONNECTION are how a person meets the day.
## An open line is YANG (unbroken, bit set); a closed line is YIN (broken).
##
## ── WHY THE TABLE IS TRIGRAMS AND NOT SIXTY-FOUR MAGIC NUMBERS ──────────────
##
## The King Wen sequence has no closed form; it has to be a table. A flat array
## of 64 numbers indexed by six bits is unreadable and unauditable — one typo
## in it is invisible forever. So it is stored the way the canon is actually
## drawn and the way anyone can check it against a printed chart: an 8x8 grid,
## ROWS ARE THE LOWER TRIGRAM (lines 1-3), COLUMNS ARE THE UPPER TRIGRAM
## (lines 4-6), both in the standard order Qian, Zhen, Kan, Gen, Kun, Xun, Li,
## Dui. `tests/hexagram_smoke.gd` re-derives the whole grid's shape — 64
## distinct numbers, exactly 1..64 — so a typo is a red suite, not a silent lie.
##
## ── THE CANON IS STILL NOT HERE ─────────────────────────────────────────────
##
## A NUMBER, NEVER A TEXT. The huohoutu canon in ix64-core is the authority on
## what a hexagram SAYS, and porting it is a later, parity-locked step. There
## is no judgment, no image, no line text and no ix64-core import anywhere in
## this file or this directory. The number is enough for now, and shipping a
## number we can prove beats shipping a paraphrase we cannot.


## Bits per hexagram, and the number of needs. Six, twice, because they are the
## same six.
const LINE_COUNT := 6

## The eight trigrams as 3-bit values, bottom line least significant, 1 = yang.
## Named so the table below reads as the chart it was copied from.
const T_QIAN := 0b111  # ☰ heaven
const T_ZHEN := 0b001  # ☳ thunder
const T_KAN := 0b010  # ☵ water
const T_GEN := 0b100  # ☶ mountain
const T_KUN := 0b000  # ☷ earth
const T_XUN := 0b110  # ☴ wind
const T_LI := 0b101  # ☲ fire
const T_DUI := 0b011  # ☱ lake

## The standard order the 8x8 chart is printed in, used for BOTH axes.
const TRIGRAM_ORDER := [T_QIAN, T_ZHEN, T_KAN, T_GEN, T_KUN, T_XUN, T_LI, T_DUI]

## THE KING WEN GRID. Row = LOWER trigram (lines 1-3), column = UPPER trigram
## (lines 4-6), both in TRIGRAM_ORDER. Read it against any printed chart:
## row Qian / column Qian is 1 (Qian, the creative, six open lines); row Kun /
## column Kun is 2 (Kun, the receptive, six closed); row Qian / column Kun is
## 11 (Tai, peace — earth above heaven); row Li / column Kan is 63 (Jiji,
## after completion — water above fire).
const KING_WEN := [
	#        upper: Qian Zhen  Kan  Gen  Kun  Xun   Li  Dui
	[1, 34, 5, 26, 11, 9, 14, 43],  # lower Qian
	[25, 51, 3, 27, 24, 42, 21, 17],  # lower Zhen
	[6, 40, 29, 4, 7, 59, 64, 47],  # lower Kan
	[33, 62, 39, 52, 15, 53, 56, 31],  # lower Gen
	[12, 16, 8, 23, 2, 20, 35, 45],  # lower Kun
	[44, 32, 48, 18, 46, 57, 50, 28],  # lower Xun
	[13, 55, 63, 22, 36, 37, 30, 49],  # lower Li
	[10, 54, 60, 41, 19, 61, 38, 58],  # lower Dui
]


## The King Wen number, 1..64, of a six-bit state. `bits` is bottom-to-top,
## bit 0 = line 1 = BODY, a set bit meaning OPEN/yang. Anything outside six
## bits is a caller bug, not a hexagram, and returns 0 rather than an
## invented reading.
static func number(bits: int) -> int:
	if bits < 0 or bits > 0b111111:
		return 0
	var lower := bits & 0b111
	var upper := (bits >> 3) & 0b111
	return KING_WEN[TRIGRAM_ORDER.find(lower)][TRIGRAM_ORDER.find(upper)]


## The state with `line` (1..6) flipped — the CHANGED hexagram's bits. A
## changing line is the whole point of a reading: the number you have and the
## number you are walking toward.
static func flip(bits: int, line: int) -> int:
	if line < 1 or line > LINE_COUNT:
		return bits
	return bits ^ (1 << (line - 1))


## The King Wen number after the changing line flips.
static func changed_number(bits: int, line: int) -> int:
	return number(flip(bits, line))


## The six-character key, bottom-to-top, "1" open and "0" closed — the same
## string `character.gd` builds, produced here from bits so the two agree by
## construction rather than by two people writing the same loop twice.
static func key(bits: int) -> String:
	var s := ""
	for i in LINE_COUNT:
		s += "1" if (bits & (1 << i)) != 0 else "0"
	return s


## Bits from an array of six booleans, bottom-to-top. The inverse of `key`'s
## reading order.
static func bits_from(open_lines: Array) -> int:
	var bits := 0
	for i in mini(LINE_COUNT, open_lines.size()):
		if bool(open_lines[i]):
			bits |= 1 << i
	return bits
