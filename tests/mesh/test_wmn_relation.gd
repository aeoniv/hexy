extends SceneTree
## X3/B7 -- Wmn.relation() delegates to PairRelation.relate: one activity rule,
## canonical order by stable id, identical from both phones. Symbolic.
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")
const DyadScript = preload("res://scripts/logic/q6/dyad.gd")
var _fails := 0
var _checks := 0

func _check(c: bool, w: String) -> void:
	_checks += 1
	if c: print("PASS ", w)
	else:
		_fails += 1
		printerr("FAIL ", w)

func _init() -> void:
	# PORT (s3 mesh): the shell hands Cast, Q6 and PairRelation (q6) to Room and
	# Wmn; the frozen files loaded them directly.
	HandIns.wire()
	var r: Dictionary = WmnScript.relation(21, 21, "a", "b")
	_check(r["status"] == "same_figure" and r["changing_mask"] == 0 and r["distance"] == 0, "identical -> same_figure")
	_check(r["a"] == 21 and r["b"] == 21 and r["index"] == (21 << 6) | 21, "identical fields")
	r = WmnScript.relation(42, 21, "a", "b")
	_check(r["changing_mask"] == 63 and r["changing_lines"] == [0, 1, 2, 3, 4, 5] and r["a"] == 42, "complement, lower id is a")
	r = WmnScript.relation(42, 21, "b", "a")
	_check(r["a"] == 21 and r["b"] == 42, "higher own id -> peer is a")
	r = WmnScript.relation(3, 1, "x", "x")
	_check(r["status"] == "invalid" and r["reason"] != "", "equal ids -> invalid with reason")
	r = WmnScript.relation(3, 1, "", "b")
	_check(r["status"] == "invalid", "empty id -> invalid")
	r = WmnScript.relation(63 + 64, 64, "a", "b")
	_check(r["a"] == 63 and r["b"] == 0 and r["index"] == 63 << 6, "masked to 6 bits")
	r = WmnScript.relation(1, 0, "a", "b")
	_check(r["status"] == "blocked" and String(r["reason"]).contains("capabilities unknown"), "no caps -> blocked")
	var swap_ok := true
	var deleg_ok := true
	var inv_ok := true
	var pairs_id := {}
	var caps := {"motion": true, "camera": true, "haptic": true, "audio": true, "mesh": true}
	for a in 64:
		for b in 64:
			var ab: Dictionary = WmnScript.relation(a, b, "A", "B", caps, caps)
			var ba: Dictionary = WmnScript.relation(b, a, "B", "A", caps, caps)
			if ab != ba:
				swap_ok = false
			if ab != PairRelationScript.relate("A", a, "B", b, caps, caps):
				deleg_ok = false
			if (int(ab["a"]) ^ int(ab["changing_mask"])) != int(ab["b"]) or ab["changing_mask"] != (a ^ b) \
					or ab["distance"] != ab["changing_lines"].size() \
					or ab["index"] != DyadScript.hypergram_index(ab["a"], ab["b"]):
				inv_ok = false
			pairs_id[ab["index"]] = true
	_check(swap_ok, "A-view-of-B == B-view-of-A (whole snapshot), all 4096")
	_check(deleg_ok, "Wmn.relation == PairRelation.relate, all 4096")
	_check(inv_ok, "a ^ mask == b, mask == a^b, index == hypergram_index(a, b)")
	_check(pairs_id.size() == 4096, "with ids index bijective over 4096")
	print("checks=%d fails=%d" % [_checks, _fails])
	print("ALL PASS" if _fails == 0 else "FAILED")
	quit(1 if _fails else 0)
