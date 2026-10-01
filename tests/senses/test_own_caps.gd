extends SceneTree
## B7 own caps -- the phone states its REAL capabilities (own_caps.gd):
## a mock senses state maps to the expected caps, a missing/shut door is
## false (never assumed), and two loopback phones whose caps come from
## OwnCaps reach status "ok" with the identical suggestion.

const OwnCapsScript = preload("res://scripts/logic/senses/own_caps.gd")

## PORT SPLIT (s3 senses): _test_needs_cover_relation (reads PairRelation,
## scripts/core/relation/relation.gd), the "wmn not started" check of
## _test_missing_doors and _test_loopback (two Wmn phones on loopback,
## scripts/core/wmn/wmn.gd) need the mesh; not ported. They are the deferred
## part tests/test_own_caps_mesh.gd. The caps read off a phone's own doors
## run here.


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
	print("\n--- TEST OWN CAPS ---")
	_test_mock_state()
	_test_missing_doors()
	print("checks: ", _checks)
	print("=== ALL PASS ===" if _fails == 0 else "=== %d FAILED ===" % _fails)
	quit(1 if _fails else 0)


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
