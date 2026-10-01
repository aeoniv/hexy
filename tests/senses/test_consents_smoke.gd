extends SceneTree

## CONSENTS SMOKE — scripts/core/consents.gd. Driven through a suite-local
## path so it never touches the profile of whoever runs the suite.
## Prints === ALL PASS === or fails.

## PORT SPLIT (s3 senses): _remember_round_trips, _no_timestamps_no_device_id_no_history
## and _clear_forgets need a durable store; Consents.store is the journal's
## scripts/core/safe_write.gd (SafeWrite), handed in by the shell and not
## ported. They are the deferred part tests/consents_smoke_store.gd. What runs
## here holds with no store handed in.

const SUITE_PATH := "user://consents_smoke_test.json"

var _fails := 0
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		printerr("FAIL ", what)
		_fails += 1


func _initialize() -> void:
	Consents.set_path(SUITE_PATH)
	Consents.clear()

	_never_asked_is_null()
	_resolve_falls_back()
	_unknown_key_is_ignored()

	Consents.clear()
	Consents.set_path("")
	_check(Consents.path() == Consents.PATH, "set_path('') restores the default path")

	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	quit(0 if _fails == 0 else 1)


func _never_asked_is_null() -> void:
	_check(Consents.saved(Consents.VOICE) == null,
		"a switch never written to is null, not false")
	_check(Consents.load_all().is_empty(),
		"a fresh path has no saved consents at all")


func _resolve_falls_back() -> void:
	_check(Consents.resolve(Consents.VISION, true) == true,
		"resolve() falls back to the caller's default when unsaved")
	_check(Consents.resolve(Consents.VISION, false) == false,
		"resolve() honours whichever default the caller passes")


func _unknown_key_is_ignored() -> void:
	_check(Consents.remember("not_a_real_switch", true) == false,
		"remember() refuses a key outside KEYS")
	_check(Consents.saved("not_a_real_switch") == null,
		"an unknown key never appears as saved")
