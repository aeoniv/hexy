extends SceneTree

## PORT SPLIT PART (s2 voice) of tests/test_connectome_plugin_compatibility.gd:
## the two checks that read MnnRuntime.REQUIRES. The other two (stale and
## missing plugin) are ported in tests/brain/test_connectome_plugin_compatibility.gd.
## Brain may not load voice, so FlyConnectome.REQUIRED_PLUGIN_VERSION is a
## literal there; these two checks are the guard that keeps it equal to the
## voice runtime's REQUIRES.

const Connectome := preload("res://scripts/logic/brain/fly_connectome.gd")
const Runtime := preload("res://scripts/logic/voice/mnn_runtime.gd")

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
	print("\n--- TEST CONNECTOME PLUGIN COMPATIBILITY (voice part) ---")
	check(Connectome.REQUIRED_PLUGIN_VERSION == Runtime.REQUIRES,
		"FFBrain reads the canonical MnnRuntime requirement")

	var current := VersionedPlugin.new(Runtime.REQUIRES)
	var current_result: Dictionary = Connectome.validate_native_candidate(current)
	check(current_result.get("native") == current and current_result.get("reason") == "",
		"the current IxMnn generation is accepted for FFBrain")

	print("Connectome plugin compatibility: failures=", failures)
	quit(0 if failures == 0 else 1)
