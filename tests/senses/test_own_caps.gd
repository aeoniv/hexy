extends SceneTree
## B7 own caps -- the phone states its REAL capabilities (own_caps.gd):
## a mock senses state maps to the expected caps, a missing/shut door is
## false (never assumed), and two phones whose caps come from
## OwnCaps reach status "ok" with the identical suggestion (b6w: over the
## stand-in for the Nearby plugin, tests/mesh/support/air.gd).

const OwnCapsScript = preload("res://scripts/logic/senses/own_caps.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const PairRelationScript = preload("res://scripts/logic/q6/relation.gd")
const HandIns = preload("res://scripts/integration/hand_ins.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")

## PORT (s3 senses, s3 mesh): the caps read off a phone's own doors are senses;
## _test_needs_cover_relation (PairRelation, q6), the "wmn not started" check
## and _test_loopback (two Wmn phones, mesh) run here too now that the mesh is
## ported -- the ledger part tests/test_own_caps_mesh.gd. Wmn gets PairRelation
## from the shell's hand-ins, wired first.


class MockOrgans extends RefCounted:
	var ok := {}
	func consented(door: String) -> bool:
		return bool(ok.get(door, false))


class MockDoor extends RefCounted:
	var why := ""
	func _init(p_why: String = "") -> void:
		why = p_why
	func why_unavailable() -> String:
		return why


class MockVoice extends RefCounted:
	var vibrator := false
	func _init(p_vibrator: bool = false) -> void:
		vibrator = p_vibrator
	func _call(method: String, _args: Array = [], fallback: Variant = null) -> Variant:
		return vibrator if method == "pulse_available" else fallback


const FIELDS := ["pair_id", "a", "b", "changing_lines", "distance", "status",
	"reason", "suggestion", "activity_id", "rule_version"]
const FIG_X := 0b010110
const FIG_Y := 0b011111

var _fails := 0
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


func _initialize() -> void:
	HandIns.wire()
	print("\n--- TEST OWN CAPS ---")
	_test_needs_cover_relation()
	_test_mock_state()
	_test_missing_doors()
	await _test_loopback()
	print("checks: ", _checks)
	print("=== ALL PASS ===" if _fails == 0 else "=== %d FAILED ===" % _fails)
	quit(1 if _fails else 0)


func _test_needs_cover_relation() -> void:
	var needs := {}
	for act in PairRelationScript.LINE_ACTIVITIES:
		for n in act["needs"]:
			needs[String(n)] = true
	var caps := OwnCapsScript.from_senses(null, {}, null, null, null, null)
	for n in needs:
		_check(caps.has(n), "caps states need '%s'" % n)
	_check(caps.size() == needs.size(), "caps has exactly the relation's needs")


func _full_organs() -> MockOrgans:
	var o := MockOrgans.new()
	o.ok = {"imu": true}
	return o


func _test_mock_state() -> void:
	var tel := {"accel": Vector3(0, -9.8, 0), "gyro": Vector3(0.01, 0, 0)}
	var caps := OwnCapsScript.from_senses(_full_organs(), tel, MockDoor.new(""),
		MockDoor.new("plugin_busy"), MockVoice.new(true), null)
	_check(caps == {"motion": true, "camera": true, "haptic": true, "audio": true, "mesh": false},
		"mock senses -> expected caps (mesh false: no wmn)")


func _test_missing_doors() -> void:
	var none := OwnCapsScript.from_senses(null, {}, null, null, null, null)
	for k in none:
		_check(none[k] == false, "nothing known -> %s false" % k)
	var tel := {"accel": Vector3(0, -9.8, 0)}
	var no_consent := MockOrgans.new()
	_check(not OwnCapsScript.from_senses(no_consent, tel, null, null, null, null)["motion"],
		"imu consent off -> motion false")
	_check(not OwnCapsScript.from_senses(_full_organs(), {}, null, null, null, null)["motion"],
		"no real imu reading -> motion false")
	var c := OwnCapsScript.from_senses(null, {}, MockDoor.new("plugin_unavailable"),
		MockDoor.new("permission_denied"), MockVoice.new(false), null)
	_check(not c["camera"], "camera plugin absent -> camera false")
	_check(not c["audio"], "mic permission denied -> audio false")
	_check(not c["haptic"], "no vibrator -> haptic false")
	_check(not OwnCapsScript.from_senses(null, {}, MockDoor.new("consent_missing"),
		null, null, null)["camera"], "vision consent off -> camera false")
	var stopped: Node = WmnScript.new()
	_check(not OwnCapsScript.from_senses(null, {}, null, null, null, stopped)["mesh"],
		"wmn not started -> mesh false")
	stopped.free()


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


func _test_loopback() -> void:
	# (b6w) Two phones over the stand-in for the Nearby plugin, a test key each;
	# their install files go to a scratch folder (tests/mesh/support/keys.gd).
	var keys_dir: String = Keys.isolate("own_caps")
	var air = Air.new()
	var alpha: Node = WmnScript.new()
	var beta: Node = WmnScript.new()
	var i: int = 0
	for w in [alpha, beta]:
		w.link = air.link()
		w.key = Keys.key(i)
		i += 1
		w.keep_ledger = false
		w.bio_pulse = false
		root.add_child(w)
	_check(alpha.start("caps-alpha") == OK and beta.start("caps-beta") == OK, "two phones start")
	await _wait(8.0, func(): return alpha.fabric.peer_count() >= 1 and beta.fabric.peer_count() >= 1)
	_check(alpha.fabric.peer_count() >= 1 and beta.fabric.peer_count() >= 1, "phones link over the stand-in")

	var tel := {"accel": Vector3(0, -9.8, 0)}
	# Alpha: every door. Beta: no imu consent, so line 0 (motion) is ineligible.
	var ca := OwnCapsScript.state(alpha, _full_organs(), null, MockDoor.new(""), MockDoor.new(""),
		MockVoice.new(true))
	var cb := OwnCapsScript.from_senses(MockOrgans.new(), tel, MockDoor.new(""), MockDoor.new(""),
		MockVoice.new(true), beta)
	beta.set_own_caps(cb)
	_check(bool(ca["mesh"]) and bool(cb["mesh"]), "started wmn -> mesh true on both")
	_check(alpha.own_caps() == ca, "state() hands the caps to wmn")
	_check(not bool(ca["motion"]), "state() with no Senses node -> motion false (no reading)")
	var ida: String = alpha.fabric_id()
	var idb: String = beta.fabric_id()
	var expect := PairRelationScript.relate(ida, FIG_X, idb, FIG_Y, ca, cb)
	_check(String(expect["status"]) == "ok", "reference relation is ok")

	_cast(alpha, FIG_X)
	_cast(beta, FIG_Y)
	await _wait(6.0, func(): return _same(_snap(alpha, beta), expect) and _same(_snap(beta, alpha), expect))
	var sa := _snap(alpha, beta)
	var sb := _snap(beta, alpha)
	_check(String(sa.get("status", "")) == "ok" and String(sb.get("status", "")) == "ok",
		"both phones reach status ok")
	_check(String(sa.get("suggestion", "")) != "" and sa.get("suggestion") == sb.get("suggestion"),
		"identical, non-empty suggestion on both phones")
	_check(_same(sa, sb) and _same(sa, expect), "identical snapshot == PairRelation.relate")
	_check(String(sa.get("activity_id", "")) == "gentle_cue",
		"motion-less beta skips line 0; both land on gentle_cue")

	# Caps unchanged -> state() does not re-send (no spurious relation churn).
	var before: int = 0
	var heard := [0]
	alpha.peer_relation.connect(func(_w, _s): heard[0] += 1)
	OwnCapsScript.state(alpha, _full_organs(), null, MockDoor.new(""), MockDoor.new(""), MockVoice.new(true))
	_check(heard[0] == before, "unchanged caps: no relation re-emit")

	alpha.stop()
	beta.stop()
	alpha.queue_free()
	beta.queue_free()
	await process_frame
	Keys.release(keys_dir)
