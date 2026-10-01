extends SceneTree

const Connectome := preload("res://scripts/logic/brain/fly_connectome.gd")
## PORT SPLIT (s1 brain): the two checks that read MnnRuntime.REQUIRES
## (scripts/logic/voice/mnn_runtime.gd) -- "FFBrain reads the canonical
## MnnRuntime requirement" and "the current IxMnn generation is accepted" --
## are the part tests/voice/test_connectome_plugin_compatibility_voice.gd
## (ported s2 voice).

class VersionedPlugin extends RefCounted:
	var version: String

	func _init(value: String) -> void:
		version = value

	func plugin_version() -> String:
		return version


var failures := 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CONNECTOME PLUGIN COMPATIBILITY ---")

	var stale := VersionedPlugin.new("ixmnn/7")
	var stale_result: Dictionary = Connectome.validate_native_candidate(stale)
	check(stale_result.get("native") == null and stale_result.get("reason") == "version:ixmnn/7",
		"a stale IxMnn generation is rejected with its observed version")

	var missing_result: Dictionary = Connectome.validate_native_candidate(null)
	check(missing_result.get("native") == null and missing_result.get("reason") == "no-method",
		"a missing native object still fails closed")

	print("Connectome plugin compatibility: failures=", failures)
	quit(0 if failures == 0 else 1)
