extends SceneTree
## Step B9 (pure part): the three distances. AC-P3q (each dial equals the count
## of set bits of a XOR b for its pair; absent without a figure), AC-SIXG3 (the
## marks are equivariant, swapping the figures keeps them), D66 (the triangle
## rule and the even sum, on every one of the 64 x 64 x 64 triples).

const Dials := preload("res://scripts/logic/q6/dials.gd")
const Rel := preload("res://scripts/logic/q6/relation.gd")
const DyadScript := preload("res://scripts/logic/q6/dyad.gd")
const Q6Graph := preload("res://scripts/logic/q6/graph.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST THE THREE DISTANCES (B9) ---")
	_test_figure_rule()
	_test_checks_can_fail()
	_test_every_pair()
	_test_agrees_with_relation_and_dyad()
	_test_every_triple()
	_test_each_dial_reads_its_pair()
	_test_absent()
	_test_symmetries()
	if failures == 0:
		print("--- ALL THREE DISTANCES TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- THREE DISTANCES TESTS FAILED: ", failures, " ---\n")
		quit(1)


## The lines where a and b differ, ascending, counted bit by bit (no XOR, no
## popcount, no call into the port): the independent oracle of this file.
func _differing(a: int, b: int) -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for i in range(6):
		if ((a >> i) & 1) != ((b >> i) & 1):
			out.append(i)
	return out


func _same_lines(x: Array, y: Array[int]) -> bool:
	if x.size() != y.size():
		return false
	for i in range(x.size()):
		if int(x[i]) != y[i]:
			return false
	return true


# --- the figure rule -------------------------------------------------------

func _test_figure_rule() -> void:
	var good: bool = true
	for v in range(64):
		if not Dials.is_figure(v):
			good = false
	check(good, "every int 0..63 is a figure")
	var bad: Array = [null, -1, 64, 65, 1000, -64, 3.0, 0.0, "3", "", true, false, [], {}, Vector2i(1, 2)]
	var rejected: bool = true
	for v: Variant in bad:
		if Dials.is_figure(v):
			rejected = false
			print("  accepted as a figure: ", var_to_str(v))
	check(rejected, "null, -1, 64, floats, strings, bools and containers are not figures")


# --- the checks can fail ---------------------------------------------------

func _test_checks_can_fail() -> void:
	check(not Dials.triangle_holds(6, 0, 0) and not Dials.triangle_holds(1, 1, 3)
			and not Dials.triangle_holds(0, 2, 5) and not Dials.triangle_holds(4, 1, 2),
		"control: triangle_holds fails when one count exceeds the other two")
	check(Dials.triangle_holds(0, 0, 0) and Dials.triangle_holds(2, 2, 2)
			and Dials.triangle_holds(3, 1, 2) and Dials.triangle_holds(6, 6, 0),
		"control: triangle_holds passes on a sum of two (the boundary) and on all zero")
	check(not Dials.sum_is_even(1, 1, 1) and not Dials.sum_is_even(1, 0, 0)
			and not Dials.sum_is_even(6, 6, 1) and Dials.sum_is_even(1, 1, 0)
			and Dials.sum_is_even(0, 0, 0) and Dials.sum_is_even(6, 6, 6),
		"control: sum_is_even fails on an odd sum and passes on an even one")
	check(not Dials.triangle_holds(Dials.ABSENT, 1, 1) and not Dials.sum_is_even(Dials.ABSENT, 1, 1)
			and not Dials.triangle_holds(7, 3, 4) and not Dials.sum_is_even(7, 1, 0)
			and not Dials.triangle_holds(2, Dials.ABSENT, 2) and not Dials.sum_is_even(2, 2, Dials.ABSENT),
		"control: an absent count or a count over 6 is never a pass")

	# a read() with one count bent: the redraw check must flag it
	var d: Dictionary = Dials.read(0b000000, 0b000011, 0b000101)
	var c: Dictionary = Dials.checks(d)
	check(bool(c["applies"]) and bool(c["triangle"]) and bool(c["even_sum"]) and not bool(c["failed"]),
		"control: an honest read passes both checks")
	var bent: Dictionary = Dials.read(0b000000, 0b000011, 0b000101)
	(bent["human"] as Dictionary)["count"] = 6
	c = Dials.checks(bent)
	check(bool(c["applies"]) and not bool(c["triangle"]) and bool(c["failed"]),
		"control: a count above the other two fails the triangle on a redraw")
	var odd: Dictionary = Dials.read(0b000000, 0b000011, 0b000101)
	(odd["world"] as Dictionary)["count"] = 1
	c = Dials.checks(odd)
	check(bool(c["applies"]) and not bool(c["even_sum"]) and bool(c["failed"]),
		"control: an odd sum fails the even-sum check on a redraw")
	check(Dials.checks({}) == Dials.checks(Dials.read(null, null, null)),
		"control: an empty reading is the same as three absent figures")


# --- all 4096 pairs --------------------------------------------------------

func _test_every_pair() -> void:
	var bad_count: int = 0
	var bad_lines: int = 0
	var bad_order: int = 0
	var bad_mask: int = 0
	var bad_swap: int = 0
	var bad_shape: int = 0
	var zero_pairs: int = 0
	var counts_seen: Dictionary = {}
	for a in range(64):
		for b in range(64):
			var p: Dictionary = Dials.pair(a, b)
			var want_lines: Array[int] = _differing(a, b)
			if not bool(p["present"]) or int(p["a"]) != a or int(p["b"]) != b:
				bad_shape += 1
			if int(p["count"]) != want_lines.size():
				bad_count += 1
			if not _same_lines(p["lines"], want_lines):
				bad_lines += 1
			if int(p["mask"]) != (a ^ b):
				bad_mask += 1
			var lines: Array = p["lines"]
			for k in range(1, lines.size()):
				if int(lines[k]) <= int(lines[k - 1]):
					bad_order += 1
			if not lines.is_empty() and int(lines[0]) != _lowest_differing(a, b):
				bad_order += 1
			var q: Dictionary = Dials.pair(b, a)
			if int(q["count"]) != int(p["count"]) or int(q["mask"]) != int(p["mask"]) \
					or not _same_lines(q["lines"], want_lines):
				bad_swap += 1
			counts_seen[int(p["count"])] = int(counts_seen.get(int(p["count"]), 0)) + 1
			if int(p["count"]) == 0:
				zero_pairs += 1
	check(bad_shape == 0, "all 4096 pairs are present and keep their two figures (%d bad)" % bad_shape)
	check(bad_count == 0, "the count equals the number of differing lines on all 4096 pairs (%d bad)" % bad_count)
	check(bad_lines == 0, "the differing lines are exactly the lines where the bits differ, on all 4096 pairs (%d bad)" % bad_lines)
	check(bad_mask == 0, "the mask is a XOR b on all 4096 pairs (%d bad)" % bad_mask)
	check(bad_order == 0, "the differing lines come lowest first, strictly ascending (%d bad)" % bad_order)
	check(bad_swap == 0, "swapping the two figures keeps count, mask and lines on all 4096 pairs (%d bad)" % bad_swap)
	# the oracle is not vacuous: C(6,k) * 64 pairs at distance k
	var shape_ok: bool = counts_seen.size() == 7 and zero_pairs == 64
	var binom: Array[int] = [1, 6, 15, 20, 15, 6, 1]
	for k in range(7):
		if int(counts_seen.get(k, 0)) != 64 * binom[k]:
			shape_ok = false
	check(shape_ok, "pairs by count are 64 x (1 6 15 20 15 6 1): 0 is in tune on 64 pairs, 6 on 64")


func _lowest_differing(a: int, b: int) -> int:
	for i in range(6):
		if ((a >> i) & 1) != ((b >> i) & 1):
			return i
	return -1


# --- the port's own rule ---------------------------------------------------

func _test_agrees_with_relation_and_dyad() -> void:
	var bad_rel: int = 0
	var bad_dyad: int = 0
	var bad_graph: int = 0
	for a in range(64):
		for b in range(64):
			var p: Dictionary = Dials.pair(a, b)
			# relation.gd: the snapshot both phones agree on (a canonical order by id)
			var s: Dictionary = Rel.relate("peer-1", a, "peer-2", b)
			if not _same_lines(s["changing_lines"], _as_ints(p["lines"])) \
					or int(s["changing_mask"]) != int(p["mask"]) \
					or int(s["distance"]) != int(p["count"]) \
					or String(s["status"]) == Rel.STATUS_INVALID:
				bad_rel += 1
			# dyad.gd: a line differs exactly when it is a donor or a recipient
			var differs: Dictionary = {}
			for i in range(6):
				var st: String = DyadScript.line_state(a, b, i)
				if st == DyadScript.DONOR_A_TO_B or st == DyadScript.RECIPIENT_B_TO_A:
					differs[i] = true
			var from_dyad: Array[int] = ([] as Array[int])
			for i in range(6):
				if differs.has(i):
					from_dyad.append(i)
			if not _same_lines(p["lines"], from_dyad):
				bad_dyad += 1
			# the geodesic on Q6
			if int(p["count"]) != Q6Graph.distance(a, b) \
					or int(p["count"]) != Q6Graph.path(a, int(p["mask"])).size() - 1:
				bad_graph += 1
	check(bad_rel == 0, "agrees with PairRelation.relate (lines, mask, distance) on all 4096 pairs (%d bad)" % bad_rel)
	check(bad_dyad == 0, "agrees with Dyad.line_state (donor or recipient = differs) on all 4096 pairs (%d bad)" % bad_dyad)
	check(bad_graph == 0, "the count is the Q6 geodesic: Q6.distance and the length of Q6.path (%d bad)" % bad_graph)


func _as_ints(x: Array) -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for v: Variant in x:
		out.append(int(v))
	return out


# --- all 262,144 triples ---------------------------------------------------

## Every triple, on counts: the 4096 pair readings are made once with
## Dials.pair, and each of the 262,144 triples is then the three counts of its
## three pairs (a dial's count is that of its pair, see below), put to the
## triangle rule and the even sum. Then the whole reading, read() and checks(),
## on a spread of worlds for every (me, Hexy): the dictionaries are slow in the
## engine, so not on all 262,144.
func _test_every_triple() -> void:
	var table: PackedInt32Array = PackedInt32Array()
	table.resize(4096)
	var bad_table: int = 0
	for a in range(64):
		for b in range(64):
			var got: int = int(Dials.pair(a, b)["count"])
			table[a * 64 + b] = got
			if got != _differing(a, b).size():
				bad_table += 1
	check(bad_table == 0, "the 4096 counts the triples are made of are the differing lines (%d bad)" % bad_table)

	var n: int = 0
	var bad_tri: int = 0
	var bad_even: int = 0
	var bad_direct: int = 0
	var tight: int = 0   # one count equals the sum of the other two
	var min_sum: int = 99
	var max_sum: int = -1
	for me in range(64):
		for hexy in range(64):
			var h: int = table[me * 64 + hexy]
			for world in range(64):
				var w: int = table[world * 64 + me]
				var y: int = table[hexy * 64 + world]
				n += 1
				# the rule, written out in this file, not through the functions under test
				if h > w + y or w > h + y or y > h + w:
					bad_tri += 1
				if (h + w + y) % 2 != 0:
					bad_even += 1
				# the functions under test, on the same counts
				if not Dials.triangle_holds(h, w, y) or not Dials.sum_is_even(h, w, y):
					bad_direct += 1
				if h == w + y or w == h + y or y == h + w:
					tight += 1
				min_sum = mini(min_sum, h + w + y)
				max_sum = maxi(max_sum, h + w + y)
	check(n == 262144, "64 x 64 x 64 = %d triples were checked" % n)
	check(bad_tri == 0, "every triple: each count is at most the sum of the other two (%d bad)" % bad_tri)
	check(bad_even == 0, "every triple: the three counts add up to an even number (%d bad)" % bad_even)
	check(bad_direct == 0, "every triple: triangle_holds and sum_is_even agree (%d bad)" % bad_direct)
	# the exhaustive run reaches the edges of both rules, so it is not vacuous
	check(min_sum == 0 and max_sum == 12 and tight > 0,
		"the triples reach sum 0 and sum 12 and the triangle boundary (%d tight, sums %d..%d)" % [tight, min_sum, max_sum])

	# the whole reading: read() and checks(), 8 worlds for each of the 4096 (me, Hexy)
	var reads: int = 0
	var bad_value: int = 0
	var bad_applies: int = 0
	var bad_failed: int = 0
	for me in range(64):
		for hexy in range(64):
			var worlds: Array[int] = [0, 63, me, hexy, me ^ hexy, 63 ^ me, 63 ^ hexy, (me * 7 + hexy * 13) & 63]
			for world in worlds:
				var d: Dictionary = Dials.read(me, hexy, world)
				reads += 1
				if int((d["human"] as Dictionary)["count"]) != table[me * 64 + hexy] 						or int((d["world"] as Dictionary)["count"]) != table[world * 64 + me] 						or int((d["hexy"] as Dictionary)["count"]) != table[hexy * 64 + world]:
					bad_value += 1
				var c: Dictionary = Dials.checks(d)
				if not bool(c["applies"]):
					bad_applies += 1
				if not bool(c["triangle"]) or not bool(c["even_sum"]) or bool(c["failed"]):
					bad_failed += 1
	check(reads == 32768, "read() on %d triples: me, Hexy and 8 worlds each, among them 0, 63, me, Hexy, their XOR" % reads)
	check(bad_value == 0, "read(): each dial's count is that of its pair (%d bad)" % bad_value)
	check(bad_applies == 0 and bad_failed == 0,
		"checks() on each read: applies, passes both, does not fail (%d, %d bad)" % [bad_applies, bad_failed])


# --- which pair each dial reads --------------------------------------------

func _test_each_dial_reads_its_pair() -> void:
	var bad: int = 0
	var keys_ok: bool = true
	for me in range(0, 64, 5):
		for hexy in range(1, 64, 7):
			for world in range(2, 64, 3):
				var d: Dictionary = Dials.read(me, hexy, world)
				var hu: Dictionary = d["human"]
				var wo: Dictionary = d["world"]
				var he: Dictionary = d["hexy"]
				if int(hu["a"]) != me or int(hu["b"]) != hexy \
						or int(wo["a"]) != world or int(wo["b"]) != me \
						or int(he["a"]) != hexy or int(he["b"]) != world:
					bad += 1
				if d.size() != 3 or not (d.has("human") and d.has("world") and d.has("hexy")):
					keys_ok = false
	check(bad == 0, "human = me and Hexy, world = the world and me, hexy = Hexy and the world (%d bad)" % bad)
	check(keys_ok and Dials.DIALS == ["human", "world", "hexy"], "a reading holds exactly the dials human, world, hexy")
	# the worked example the owner can read by eye: me 0b000000, hexy 0b000011, world 0b000101
	var d: Dictionary = Dials.read(0b000000, 0b000011, 0b000101)
	var hu: Dictionary = d["human"]
	var wo: Dictionary = d["world"]
	var he: Dictionary = d["hexy"]
	check(int(hu["count"]) == 2 and _same_lines(hu["lines"], [0, 1] as Array[int])
			and int(wo["count"]) == 2 and _same_lines(wo["lines"], [0, 2] as Array[int])
			and int(he["count"]) == 2 and _same_lines(he["lines"], [1, 2] as Array[int]),
		"worked example me 000000, Hexy 000011, world 000101: 2 apart at lines {1,2}, {1,3}, {2,3}")
	# 0 in tune is present, not absent
	var same: Dictionary = Dials.read(37, 37, 37)
	var all_zero: bool = true
	for k: String in Dials.DIALS:
		var x: Dictionary = same[k]
		if not bool(x["present"]) or int(x["count"]) != 0 or int(x["mask"]) != 0 or not (x["lines"] as Array).is_empty():
			all_zero = false
	check(all_zero, "three equal figures: every dial is present and in tune (count 0, no line)")
	# 0 and 63 are figures
	var edge: Dictionary = Dials.read(0, 63, 0)
	check(int((edge["human"] as Dictionary)["count"]) == 6 and int((edge["hexy"] as Dictionary)["count"]) == 6
			and int((edge["world"] as Dictionary)["count"]) == 0 and bool((edge["world"] as Dictionary)["present"]),
		"figure 0 and figure 63 are figures, not absent: 6, 6 and 0")


# --- absent ----------------------------------------------------------------

func _is_absent(d: Dictionary) -> bool:
	return not bool(d["present"]) and int(d["count"]) == Dials.ABSENT and int(d["mask"]) == Dials.ABSENT \
		and (d["lines"] as Array).is_empty() and int(d["count"]) != 0


func _test_absent() -> void:
	var bad_me: int = 0
	var bad_hexy: int = 0
	var bad_world: int = 0
	var bad_checks: int = 0
	for x in range(64):
		for y in range(64):
			# me absent: human and world absent, hexy counts
			var d: Dictionary = Dials.read(null, x, y)
			if not (_is_absent(d["human"]) and _is_absent(d["world"])) \
					or not bool((d["hexy"] as Dictionary)["present"]) \
					or int((d["hexy"] as Dictionary)["count"]) != _differing(x, y).size():
				bad_me += 1
			# Hexy absent: human and hexy absent, world counts
			d = Dials.read(x, null, y)
			if not (_is_absent(d["human"]) and _is_absent(d["hexy"])) \
					or not bool((d["world"] as Dictionary)["present"]) \
					or int((d["world"] as Dictionary)["count"]) != _differing(y, x).size():
				bad_hexy += 1
			# the world absent: hexy and world absent, human counts
			d = Dials.read(x, y, null)
			if not (_is_absent(d["hexy"]) and _is_absent(d["world"])) \
					or not bool((d["human"] as Dictionary)["present"]) \
					or int((d["human"] as Dictionary)["count"]) != _differing(x, y).size():
				bad_world += 1
			var c: Dictionary = Dials.checks(d)
			if bool(c["applies"]) or bool(c["triangle"]) or bool(c["even_sum"]) or bool(c["failed"]):
				bad_checks += 1
	check(bad_me == 0, "no birth figure: the human and world dials are absent, hexy counts, on all 4096 (%d bad)" % bad_me)
	check(bad_hexy == 0, "no Hexy figure: the human and hexy dials are absent, world counts, on all 4096 (%d bad)" % bad_hexy)
	check(bad_world == 0, "no world figure: the hexy and world dials are absent, human counts, on all 4096 (%d bad)" % bad_world)
	check(bad_checks == 0, "with a figure absent the checks do not apply, verify nothing and do not fail (%d bad)" % bad_checks)

	# two or three absent: nothing is left to count
	var two: bool = true
	for pair_absent: Array in [[null, null, 5], [null, 5, null], [5, null, null], [null, null, null]]:
		var d: Dictionary = Dials.read(pair_absent[0], pair_absent[1], pair_absent[2])
		for k: String in Dials.DIALS:
			if not _is_absent(d[k]):
				two = false
	check(two, "two or three figures absent: all three dials are absent")

	# anything that is not a figure reads absent, never masked into range, never 0
	var junk_ok: bool = true
	for junk: Variant in [-1, 64, 128, 6 + 64, -64, 3.0, "7", true, [], Vector2i(2, 3)]:
		var d: Dictionary = Dials.read(junk, 9, 21)
		if not (_is_absent(d["human"]) and _is_absent(d["world"])) or not bool((d["hexy"] as Dictionary)["present"]):
			junk_ok = false
			print("  junk read as a figure: ", var_to_str(junk))
	check(junk_ok, "-1, 64, 128, 70, floats, strings, bools and containers read absent, not masked and not 0")

	# the figures as given are kept; an absent one reads ABSENT, a valid one stays
	var d2: Dictionary = Dials.read(null, 12, 40)
	check(int((d2["human"] as Dictionary)["a"]) == Dials.ABSENT and int((d2["human"] as Dictionary)["b"]) == 12
			and int((d2["world"] as Dictionary)["a"]) == 40 and int((d2["world"] as Dictionary)["b"]) == Dials.ABSENT,
		"an absent dial still names the figure it has and ABSENT for the one it lacks")

	# a made-up count is impossible: no absent dial ever holds a count in 0..6
	var never: bool = true
	for a: Variant in [null, -1, 64, "x"]:
		for b in range(64):
			for p: Dictionary in [Dials.pair(a, b), Dials.pair(b, a)]:
				var cnt: int = int(p["count"])
				if bool(p["present"]) or (cnt >= 0 and cnt <= 6):
					never = false
	check(never, "a pair with a figure that is not given never holds a count 0..6")


# --- laws: the group of line symmetries ------------------------------------

## All 720 permutations of the six lines; perm[i] = where line i goes.
func _permutations() -> Array:
	var out: Array = []
	_permute([0, 1, 2, 3, 4, 5], 0, out)
	return out


func _permute(a: Array, k: int, out: Array) -> void:
	if k == a.size():
		out.append(a.duplicate())
		return
	for i in range(k, a.size()):
		var t: Variant = a[k]
		a[k] = a[i]
		a[i] = t
		_permute(a, k + 1, out)
		t = a[k]
		a[k] = a[i]
		a[i] = t


func _apply(perm: Array, flip: int, x: int) -> int:
	var out: int = 0
	for i in range(6):
		if ((x >> i) & 1) == 1:
			out |= 1 << int(perm[i])
	return out ^ flip


func _test_symmetries() -> void:
	var perms: Array = _permutations()
	check(perms.size() == 720, "720 permutations of the six lines")
	# two triples, fixed: a generic one, and one whose world equals me (an empty mark)
	var triples: Array = [[37, 11, 50], [37, 11, 37]]
	var symmetries: int = 0
	var bad_marks: int = 0
	var bad_count: int = 0
	var bad_checks: int = 0
	for t: Array in triples:
		var base: Dictionary = Dials.read(int(t[0]), int(t[1]), int(t[2]))
		for perm: Array in perms:
			for flip in range(64):
				symmetries += 1
				var d: Dictionary = Dials.read(_apply(perm, flip, int(t[0])), _apply(perm, flip, int(t[1])), _apply(perm, flip, int(t[2])))
				for k: String in Dials.DIALS:
					var was: Dictionary = base[k]
					var now: Dictionary = d[k]
					# marks on g.A, g.B = g applied to the marks on A, B (the flip moves neither)
					var moved: Array[int] = ([] as Array[int])
					for line: Variant in was["lines"]:
						moved.append(int(perm[int(line)]))
					moved.sort()
					if not _same_lines(now["lines"], moved):
						bad_marks += 1
					if int(now["count"]) != int(was["count"]):
						bad_count += 1
				if bool(Dials.checks(d)["failed"]):
					bad_checks += 1
	check(symmetries == 2 * 46080, "all 46,080 symmetries (720 permutations x 64 flips) on 2 triples: %d" % symmetries)
	check(bad_marks == 0, "the marks of g.A, g.B are g applied to the marks of A, B, for every symmetry (%d bad)" % bad_marks)
	check(bad_count == 0, "every dial's count does not change under any symmetry (%d bad)" % bad_count)
	check(bad_checks == 0, "the triangle and even sum hold under every symmetry (%d bad)" % bad_checks)
