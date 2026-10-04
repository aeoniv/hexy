extends SceneTree
## B7 live -- the peer path (MeshFabric -> Wmn.ingest -> _take_figure) uses the
## ONE activity rule, PairRelation.relate. Two real Wmn phones on loopback UDP:
## both must hold the identical snapshot (status, suggestion, activity_id,
## pair_id, a, b) with roles reversed, and unknown capabilities must be
## "blocked" with a reason, never a guessed suggestion.

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")

const FIELDS := ["pair_id", "a", "b", "changing_lines", "distance", "status",
	"reason", "suggestion", "activity_id", "rule_version"]
const ALL_CAPS := {"motion": true, "camera": true, "haptic": true, "audio": true, "mesh": true}
## Lines 0 and 3 change; line 0 needs motion, which beta lacks, so the rule
## must walk up to line 3 (gentle_cue, haptic) on BOTH phones.
const FIG_X := 0b010110
const FIG_Y := 0b011111
const BETA_CAPS := {"motion": false, "camera": true, "haptic": true, "audio": true, "mesh": true}

var _air = Air.new()
var _key_i := 0
var _fails := 0
var _checks := 0
const MIN_CHECKS := 20


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	# PORT (s3 mesh): the shell hands Cast, Q6 and PairRelation (q6) to Room and
	# Wmn; the frozen files loaded them directly.
	HandIns.wire()
	print("\n--- TEST RELATION LIVE ---")
	await _test_live()
	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran")
	print("=== ALL PASS ===" if _fails == 0 else "=== %d FAILED ===" % _fails)
	quit(1 if _fails else 0)


func _wait(seconds: float, done: Callable) -> void:
	var t := 0.0
	while t < seconds and not done.call():
		await process_frame
		t += 1.0 / 60.0


func _snap(w: Node, other: Node) -> Dictionary:
	return w.peer_relations().get(other.fabric_id(), {})


func _same(s1: Dictionary, s2: Dictionary) -> bool:
	for f in FIELDS:
		if not s1.has(f) or not s2.has(f) or s1[f] != s2[f]:
			return false
	return true


func _cast(w: Node, bits: int) -> void:
	w.broadcast({"bits": bits, "moving": 0}, {"bits": bits, "moving": 0, "source": "tap"})


func _test_live() -> void:
	var air := Air.new()
	var alpha: Node = WmnScript.new()
	var beta: Node = WmnScript.new()
	for w in [alpha, beta]:
		w.link = air.link()
		w.key = Keys.key(_key_i)
		_key_i += 1
		w.keep_ledger = false
		w.bio_pulse = false
		root.add_child(w)
	_check(alpha.start("rel-alpha") == OK and beta.start("rel-beta") == OK, "two phones start")
	var ida: String = alpha.fabric_id()
	var idb: String = beta.fabric_id()
	_check(ida != "" and idb != "" and ida != idb, "two distinct stable fabric ids")
	var heard := {ida: [], idb: []}
	alpha.peer_relation.connect(func(_who, s): heard[ida].append(s))
	beta.peer_relation.connect(func(_who, s): heard[idb].append(s))

	await _wait(8.0, func(): return alpha.fabric.peer_count() >= 1 and beta.fabric.peer_count() >= 1)
	_check(alpha.fabric.peer_count() >= 1 and beta.fabric.peer_count() >= 1, "phones link on loopback")

	alpha.set_own_caps(ALL_CAPS)
	beta.set_own_caps(BETA_CAPS)
	var lo_is_alpha := ida < idb
	var expect := PairRelationScript.relate(ida, FIG_X, idb, FIG_Y, ALL_CAPS, BETA_CAPS)
	_check(String(expect["status"]) == "ok" and String(expect["activity_id"]) == "gentle_cue",
		"reference: lowest ELIGIBLE changing line is gentle_cue")

	# Round 1: alpha casts X first, beta casts Y.
	_cast(alpha, FIG_X)
	_cast(beta, FIG_Y)
	await _wait(6.0, func(): return _same(_snap(alpha, beta), expect) and _same(_snap(beta, alpha), expect))
	var sa := _snap(alpha, beta)
	var sb := _snap(beta, alpha)
	_check(_same(sa, expect), "alpha's live snapshot == PairRelation.relate")
	_check(_same(sb, expect), "beta's live snapshot == PairRelation.relate")
	_check(_same(sa, sb), "round 1: both phones hold the identical snapshot")
	_check(String(sa.get("status", "")) == "ok" and String(sa.get("suggestion", "")) != "",
		"round 1: status ok with a suggestion")
	_check(int(sa.get("a", -1)) == (FIG_X if lo_is_alpha else FIG_Y), "a is the lower id's figure")
	_check(not heard[ida].is_empty() and not heard[idb].is_empty(), "peer_relation fired on both phones")
	var last_a: Dictionary = heard[ida].back() if not heard[ida].is_empty() else {}
	_check(_same(last_a, sa), "signal payload is the stored snapshot")

	# Round 2: roles reversed -- beta casts first, and the figures swap hands.
	var expect2 := PairRelationScript.relate(ida, FIG_Y, idb, FIG_X, ALL_CAPS, BETA_CAPS)
	_cast(beta, FIG_X)
	_cast(alpha, FIG_Y)
	await _wait(6.0, func(): return _same(_snap(alpha, beta), expect2) and _same(_snap(beta, alpha), expect2))
	var ra := _snap(alpha, beta)
	var rb := _snap(beta, alpha)
	_check(_same(ra, rb) and _same(ra, expect2), "round 2 (reversed): identical on both phones")
	_check(int(ra.get("a", -1)) == int(sa.get("b", -2)) and int(ra.get("b", -1)) == int(sa.get("a", -2)),
		"round 2: a and b swapped with the figures")
	_check(ra.get("suggestion") == sa.get("suggestion") and ra.get("activity_id") == sa.get("activity_id")
		and ra.get("status") == sa.get("status"), "reversal keeps the same suggestion/status")
	_check(ra.get("pair_id") == sa.get("pair_id")
		and String(ra.get("pair_id", "")) == PairRelationScript.pair_id(ida, idb), "one canonical pair_id")

	# Unknown capabilities: beta withdraws its caps and re-casts (no "caps" on
	# the wire). Both phones must say blocked, identically, with a reason.
	beta.set_own_caps(null)
	_cast(beta, FIG_X)
	await _wait(6.0, func():
		return String(_snap(alpha, beta).get("status", "")) == "blocked" \
			and String(_snap(beta, alpha).get("status", "")) == "blocked")
	var ua := _snap(alpha, beta)
	var ub := _snap(beta, alpha)
	_check(String(ua.get("status", "")) == "blocked", "unknown caps: alpha blocked")
	_check(String(ub.get("status", "")) == "blocked", "unknown caps: beta blocked")
	_check(_same(ua, ub), "unknown caps: identical on both phones")
	_check(String(ua.get("suggestion", "x")) == "", "blocked carries no suggestion")
	_check(String(ua.get("reason", "")).contains("capabilities unknown") and String(ua.get("reason", "")).contains(idb),
		"blocked reason names the phone whose caps are unknown")
	_check(String(ua.get("activity_id", "")) != "", "blocked still names the would-be activity")

	# Never stated at all (legacy peer): a figure with no caps key -> blocked.
	alpha.ingest("legacy-peer", {WmnScript.WIRE_KEY: Envelope6.to_wire(Envelope6.KIND_FIGURE, 0,
		{"moving": 0, "body": 0, "body_moving": 0, "throws": [7, 7, 7, 7, 7, 7],
		"when": 1, "who": "legacy", "source": "room", "sig": ""})})
	var lg: Dictionary = alpha.peer_relations().get("legacy-peer", {})
	_check(String(lg.get("status", "")) == "blocked" and String(lg.get("reason", "")).contains("legacy-peer"),
		"a peer that never sent caps is blocked, reason names it")

	# Same figure is not an activity.
	_cast(alpha, FIG_X)
	await _wait(4.0, func(): return String(_snap(beta, alpha).get("status", "")) == "same_figure")
	_check(String(_snap(alpha, beta).get("status", "")) == "same_figure"
		and String(_snap(beta, alpha).get("status", "")) == "same_figure", "same figure on both phones")

	alpha.stop()
	beta.stop()
	alpha.queue_free()
	beta.queue_free()
	await process_frame
