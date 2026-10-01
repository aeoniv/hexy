extends SceneTree

const Rel := preload("res://scripts/logic/q6/relation.gd")
const Q6Graph := preload("res://scripts/logic/q6/graph.gd")

const ALL_CAPS: Dictionary = {"motion": true, "camera": true, "haptic": true, "audio": true, "mesh": true}

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)


func _init() -> void:
	print("\n--- TEST PAIR RELATION (B7) ---")
	_test_swap_invariance_all_pairs()
	_test_xor_identity()
	_test_distance_is_graph_path()
	_test_translation_invariance()
	_test_example_53_42()
	_test_same_figure()
	_test_capability_gate()
	_test_invalid_ids()
	if failures == 0:
		print("--- ALL PAIR RELATION TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- PAIR RELATION TESTS FAILED: ", failures, " ---\n")
		quit(1)


## Phone A calls relate(me, peer); phone B calls relate(me, peer) with roles
## reversed. All 64x64 figure pairs, with and without capabilities.
func _test_swap_invariance_all_pairs() -> void:
	var bad: int = 0
	for x in range(64):
		for y in range(64):
			var on_a: Dictionary = Rel.relate("peer-A", x, "peer-B", y, ALL_CAPS, ALL_CAPS)
			var on_b: Dictionary = Rel.relate("peer-B", y, "peer-A", x, ALL_CAPS, ALL_CAPS)
			var raw_a: Dictionary = Rel.relate("peer-A", x, "peer-B", y)
			var raw_b: Dictionary = Rel.relate("peer-B", y, "peer-A", x)
			if on_a != on_b or raw_a != raw_b:
				bad += 1
	check(bad == 0, "swap invariance over 4096 pairs (%d mismatches)" % bad)
	print("PASS: swap invariance 64x64" if bad == 0 else "")


func _test_xor_identity() -> void:
	var bad: int = 0
	for x in range(64):
		for y in range(64):
			var s: Dictionary = Rel.relate("p1", x, "p2", y, ALL_CAPS, ALL_CAPS)
			var m: int = int(s["changing_mask"])
			var rebuilt: int = 0
			for i in s["changing_lines"]:
				rebuilt |= 1 << int(i)
			if m != (x ^ y) or rebuilt != m or (int(s["a"]) ^ m) != int(s["b"]):
				bad += 1
	check(bad == 0, "XOR identity a^m==b, lines==bits(m) (%d bad)" % bad)
	print("PASS: XOR identity" if bad == 0 else "")


func _test_distance_is_graph_path() -> void:
	var bad: int = 0
	for x in range(64):
		for y in range(64):
			var s: Dictionary = Rel.relate("p1", x, "p2", y)
			var a: int = int(s["a"])
			var m: int = int(s["changing_mask"])
			var p: Array[int] = Q6Graph.path(a, m)
			var steps_ok: bool = true
			for k in range(p.size() - 1):
				if Q6Graph.distance(p[k], p[k + 1]) != 1:
					steps_ok = false
			if int(s["distance"]) != p.size() - 1 or p[-1] != int(s["b"]) \
					or int(s["distance"]) != Q6Graph.distance(x, y) or not steps_ok:
				bad += 1
	check(bad == 0, "distance == Q6.path length == Q6.distance (%d bad)" % bad)
	print("PASS: distance equals graph path length" if bad == 0 else "")


## Diagonal Z2^6 action (a^g, b^g) leaves m, and so the suggestion, unchanged.
func _test_translation_invariance() -> void:
	var bad: int = 0
	for x in range(64):
		for y in range(0, 64, 3):
			var base: Dictionary = Rel.relate("p1", x, "p2", y, ALL_CAPS, ALL_CAPS)
			for g in [1, 7, 21, 42, 63]:
				var t: Dictionary = Rel.relate("p1", x ^ g, "p2", y ^ g, ALL_CAPS, ALL_CAPS)
				if t["suggestion"] != base["suggestion"] or t["changing_lines"] != base["changing_lines"]:
					bad += 1
	check(bad == 0, "suggestion invariant under diagonal XOR g (%d bad)" % bad)
	print("PASS: diagonal translation invariance" if bad == 0 else "")


func _test_example_53_42() -> void:
	var on_a: Dictionary = Rel.relate("alice", 53, "bob", 42, ALL_CAPS, ALL_CAPS)
	var on_b: Dictionary = Rel.relate("bob", 42, "alice", 53, ALL_CAPS, ALL_CAPS)
	# 53 = 110101, 42 = 101010, m = 011111 -> lines 0..4, lowest = 0 (Body)
	check(on_a == on_b, "53/42 same snapshot on both phones")
	check(on_a["pair_id"] == "alice|bob" and on_a["a"] == 53 and on_a["b"] == 42, "canonical ordering by id")
	check(on_a["changing_mask"] == 31 and on_a["distance"] == 5, "53^42 = 31, distance 5")
	check(on_a["activity_id"] == "teach_movement" and on_a["status"] == "ok", "lowest changing line 0 -> teach_movement")
	print("PASS: 53/42 example")


func _test_same_figure() -> void:
	var s: Dictionary = Rel.relate("p1", 17, "p2", 17, ALL_CAPS, ALL_CAPS)
	check(s["status"] == "same_figure" and s["distance"] == 0 and s["suggestion"] == ""
		and (s["changing_lines"] as Array).is_empty(), "m == 0 -> explicit same_figure")
	print("PASS: same figure")


func _test_capability_gate() -> void:
	# m = 0b000101 -> lines 0, 2. Peer p2 has no motion -> skip to line 2.
	var no_motion: Dictionary = ALL_CAPS.duplicate()
	no_motion["motion"] = false
	var s: Dictionary = Rel.relate("p1", 0, "p2", 5, ALL_CAPS, no_motion)
	check(s["status"] == "ok" and s["line"] == 2 and s["activity_id"] == "short_rhythm",
		"ineligible lowest line skipped to next changing line")
	var s2: Dictionary = Rel.relate("p2", 5, "p1", 0, no_motion, ALL_CAPS)
	check(s == s2, "gated result still swap-invariant")
	# m = 0b000001, only line 0; nobody eligible -> blocked with prerequisite.
	var s3: Dictionary = Rel.relate("p1", 0, "p2", 1, ALL_CAPS, no_motion)
	check(s3["status"] == "blocked" and s3["suggestion"] == ""
		and String(s3["reason"]).contains("p2 lacks motion"), "blocked names missing capability")
	# Unknown capabilities -> missing prerequisite.
	var s4: Dictionary = Rel.relate("p1", 0, "p2", 1, ALL_CAPS, null)
	check(s4["status"] == "blocked" and String(s4["reason"]).contains("unknown for p2"),
		"unknown capabilities reported as missing prerequisite")
	print("PASS: capability gate")


func _test_invalid_ids() -> void:
	check(Rel.relate("p1", 1, "p1", 2)["status"] == "invalid", "same id -> invalid")
	check(Rel.relate("", 1, "p1", 2)["status"] == "invalid", "empty id -> invalid")
	print("PASS: invalid ids")
