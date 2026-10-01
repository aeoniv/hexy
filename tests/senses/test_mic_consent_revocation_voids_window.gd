extends SceneTree

## P10 gate: VOICE consent and the Android RECORD_AUDIO permission are checked
## at window OPEN and again at window CLOSE. A revocation of either between the
## two voids the window and drops what was collected under the withdrawn
## consent.

const MicBandAdapter := preload("res://scripts/logic/senses/learning/adapters/mic_band_adapter.gd")
const Consents := preload("res://scripts/logic/senses/consents.gd")

var _failures := 0


func _initialize() -> void:
	_test_open_requires_both()
	_test_consent_revoked_mid_window()
	_test_permission_revoked_mid_window()
	_test_collected_features_dropped()
	_test_consents_voice_key_is_the_gate()
	quit(0 if _failures == 0 else 1)


func _fill(a: MicBandAdapter) -> void:
	a.ingest_bands(0.0, [1.0, 1.0, 1.0, 1.0])
	a.ingest_bands(1.0, [2.0, 2.0, 2.0, 2.0])
	a.ingest_bands(2.0, [3.0, 3.0, 3.0, 3.0])


func _test_open_requires_both() -> void:
	var a := MicBandAdapter.new()
	var r := a.open(false, true)
	_check(not bool(r["ok"]) and String(r["reason"]) == "consent_revoked",
		"no VOICE consent means the window never opens")
	_check(not a.is_open(), "adapter stays closed without consent")
	_check(not bool(a.ingest_bands(0.0, [1.0, 1.0, 1.0, 1.0])["ok"]),
		"a closed adapter collects no band features at all")

	var b := MicBandAdapter.new()
	var r2 := b.open(true, false)
	_check(not bool(r2["ok"]) and String(r2["reason"]) == "permission_denied",
		"no RECORD_AUDIO permission means the window never opens")

	var c := MicBandAdapter.new()
	_check(bool(c.open(true, true)["ok"]), "both granted opens the window")


func _test_consent_revoked_mid_window() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	_fill(a)
	_check(a.sample_count() == 3, "three band observations collected under consent")
	# The user switches VOICE off while the window is still filling.
	var w := a.window(3, 1.0, 2.0, false, true)
	_check(String(w["status"]) == "void", "consent revoked mid-window voids it")
	_check(String(w["status_reason"]) == "consent_revoked", "reason is consent_revoked")
	_check(String(w["revoked_at"]) == "close", "the close-side check is what caught it")
	_check((w["tensor"] as PackedFloat32Array).is_empty(), "no tensor survives the revocation")


func _test_permission_revoked_mid_window() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	_fill(a)
	var w := a.window(3, 1.0, 2.0, true, false)
	_check(String(w["status"]) == "void", "RECORD_AUDIO revoked mid-window voids it")
	_check(String(w["status_reason"]) == "permission_denied", "reason is permission_denied")
	_check(String(w["revoked_at"]) == "close", "caught at close")


func _test_collected_features_dropped() -> void:
	var a := MicBandAdapter.new()
	a.open(true, true)
	_fill(a)
	var w := a.window(3, 1.0, 2.0, false, true)
	_check(int(w["dropped_samples"]) == 3, "the window reports what it discarded")
	_check(a.sample_count() == 0, "the collected features are dropped, not salvaged")
	_check(not a.is_open(), "the adapter closes itself after a revocation")
	# Re-granting consent does not resurrect the old features: a fresh open is
	# required and starts empty.
	var w2 := a.window(3, 1.0, 2.0, true, true)
	_check(String(w2["status"]) == "void" and String(w2["status_reason"]) == "no_sample_yet",
		"re-granting consent does not restore the voided window")


func _test_consents_voice_key_is_the_gate() -> void:
	# The gate this adapter is driven by is the existing VOICE key, unchanged.
	_check(Consents.VOICE == "voice", "the mic consent key is Consents.VOICE")
	_check(Consents.KEYS.has(Consents.VOICE), "VOICE is one of the four stored switches")
	var a := MicBandAdapter.new()
	var granted := Consents.resolve(Consents.VOICE, false)
	# Resolved with fallback false, an unanswered store must not open the mic.
	if not granted:
		_check(not bool(a.open(granted, true)["ok"]),
			"an unanswered VOICE consent never opens the mic window")
	else:
		_check(bool(a.open(granted, true)["ok"]), "a stored VOICE yes opens the mic window")


func _check(condition: bool, label: String) -> void:
	if condition:
		print("PASS ", label)
	else:
		_failures += 1
		printerr("FAIL ", label)
