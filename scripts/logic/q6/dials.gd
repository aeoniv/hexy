class_name DialDistances
extends RefCounted
## THE THREE DISTANCES (step B9, D68; AC-P3q) -- pure part.
##
## Three figures, each one of the 64 (a number 0..63) or ABSENT:
##   me     my birth figure
##   hexy   the six lines now (line i open when its level is 0.5 or more)
##   world  the hour's figure, or the room's while Hexys are gathered
## Three dials, each the lines that differ between two of them (Claude's
## proposal, interface.json dials[].distance):
##   human  me and Hexy
##   world  the world and me
##   hexy   Hexy and the world
## A dial's two figures are listed starting from the figure it is named for.
##
## Geometry: figures are vertices of Q6 = (Z2)^6; the pair rule is the port's
## own (relation.gd): m = a XOR b, the lines that differ are the set bits of m
## (PairRelation.changing_lines, lowest line first), the count is popcount(m)
## = the Hamming geodesic on Q6 (Q6.distance). Nothing here is a second rule: a
## test pins this file to PairRelation.relate and Dyad on all 4096 pairs.
##   - swapping the two figures keeps the marks (m is S2-invariant);
##   - a line permutation permutes the marks the same way (equivariant);
##   - flipping lines of both figures (XOR with g) changes neither marks nor count.
## Lines are counted from 0 at the BOTTOM (line 1 on the screen is index 0).
##
## From the numbers (D66), the three counts are the sides of a triangle on Q6:
## each is at most the sum of the other two, and their sum is even (a line
## differs in none of the three pairs or in exactly two). triangle_holds,
## sum_is_even and checks() are what the screen step calls on every redraw.
##
## ABSENT: a figure that is not given reads absent -- null, or anything that is
## not an int 0..63 (-1 included; relation.gd answers -1 for an unknown figure).
## It is never masked into range and never read as 0. Each figure feeds two
## dials, so an absent figure leaves exactly those two dials absent and the
## third counting. An absent dial has present == false, count == ABSENT,
## mask == ABSENT and no lines: never a 0 count, which means "in tune".
## Pure: no clock, no file, no network, no state.

const Q6Graph := preload("res://scripts/logic/q6/graph.gd")
const Rel := preload("res://scripts/logic/q6/relation.gd")

## The value of count and mask on an absent dial, and of a figure not given.
const ABSENT: int = -1
const LINES: int = 6
## The dials in the order interface.json lists them.
const DIALS: Array[String] = ["human", "world", "hexy"]


## True for a figure: an int 0..63. null, a float, a string, a bool, -1 and 64 are not.
static func is_figure(v: Variant) -> bool:
	return typeof(v) == TYPE_INT and int(v) >= 0 and int(v) < Q6Graph.N


## One dial: the reading of the pair (a, b).
## {present, a, b, count, mask, lines}; a and b are the figures as given (ABSENT
## when not a figure), count 0..6, mask = a XOR b (bit i = line i), lines =
## ascending line indices where the figures differ. Absent: see the header.
static func pair(a: Variant, b: Variant) -> Dictionary:
	var out: Dictionary = {
		"present": false,
		"a": int(a) if is_figure(a) else ABSENT,
		"b": int(b) if is_figure(b) else ABSENT,
		"count": ABSENT,
		"mask": ABSENT,
		"lines": ([] as Array[int]),
	}
	if not (is_figure(a) and is_figure(b)):
		return out
	var m: int = int(a) ^ int(b)
	out["present"] = true
	out["mask"] = m
	out["lines"] = Rel.changing_lines(m)
	out["count"] = Q6Graph.distance(int(a), int(b))
	return out


## The three dials: {"human": pair(me, hexy), "world": pair(world, me),
## "hexy": pair(hexy, world)}. Any figure may be absent.
static func read(me: Variant, hexy: Variant, world: Variant) -> Dictionary:
	return {
		"human": pair(me, hexy),
		"world": pair(world, me),
		"hexy": pair(hexy, world),
	}


## Each count is at most the sum of the other two. False for anything that is
## not a count 0..6 (an absent dial's ABSENT is never a pass).
static func triangle_holds(h: int, w: int, y: int) -> bool:
	if not (_is_count(h) and _is_count(w) and _is_count(y)):
		return false
	return h <= w + y and w <= h + y and y <= h + w


## The three counts add up to an even number. False for anything that is not a
## count 0..6.
static func sum_is_even(h: int, w: int, y: int) -> bool:
	if not (_is_count(h) and _is_count(w) and _is_count(y)):
		return false
	return (h + w + y) % 2 == 0


## Both checks on a read(): {applies, triangle, even_sum, failed}.
## applies is true only when all three dials count; when one is absent nothing
## is checked, triangle and even_sum are false (not verified, never a vacuous
## pass) and failed is false. failed is true when the checks apply and either
## one does not hold: the screen asserts `not failed` on every redraw.
static func checks(dials: Dictionary) -> Dictionary:
	var h: int = _count_of(dials, "human")
	var w: int = _count_of(dials, "world")
	var y: int = _count_of(dials, "hexy")
	var applies: bool = _is_count(h) and _is_count(w) and _is_count(y)
	var tri: bool = triangle_holds(h, w, y)
	var even: bool = sum_is_even(h, w, y)
	return {
		"applies": applies,
		"triangle": tri,
		"even_sum": even,
		"failed": applies and not (tri and even),
	}


static func _is_count(c: int) -> bool:
	return c >= 0 and c <= LINES


## The count of one dial of a read(), ABSENT when the dial is missing or absent.
static func _count_of(dials: Dictionary, dial: String) -> int:
	var d: Variant = dials.get(dial)
	if not (d is Dictionary and bool(d.get("present", false))):
		return ABSENT
	var c: Variant = d.get("count")
	return int(c) if typeof(c) == TYPE_INT else ABSENT
