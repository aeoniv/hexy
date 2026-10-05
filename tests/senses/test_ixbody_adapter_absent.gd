extends SceneTree

## N10 step 3 — WITH NO PLUGIN, NOTHING CHANGES.
##
## This is the test the whole seam is written to pass. On every desktop, every
## CI runner and every phone whose aar was not built, `Engine.has_singleton
## ("IxBody")` is false — and the app must behave EXACTLY as it did before
## `scripts/adapters/ixbody_adapter.gd` existed:
##
##   the adapter says `plugin_unavailable` and opens nothing;
##   every reading answers its empty value, not a plausible one;
##   `HexySenses` publishes no compound_eye Sense it would not have published
##   anyway, and the old `ixbody_mock` path still works untouched;
##   a Sense with no thumbnail still reaches the optic lobe as it always did.

## PORT SPLIT (s3 senses): _test_senses_publish_nothing_new and
## _test_the_old_mock_path_is_untouched drive HexySenses (the organ doors of
## scripts/core/senses.gd) onto a real HexyTopic (scripts/core/topic.gd, mesh;
## not ported); with them go the Sink and OldStyleBody stubs. They are the
## deferred part tests/test_ixbody_adapter_absent_bus.gd. The adapter's own
## absence runs here.

const IxBodyAdapterScript := preload("res://scripts/logic/senses/adapters/ixbody_adapter.gd")
## (pv1) The Kotlin is in this tree now (android_plugin/ixbody): the surface is
## read from its @UsedByGodot methods, never restated.
const Plugins := preload("res://tests/android/support/plugin_sources.gd")

var _failures := 0


func _init() -> void:
	_test_adapter_reports_absent()
	_test_readings_are_empty_not_plausible()
	_test_the_declared_surface_is_the_aars()
	quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------- tests
func _test_adapter_reports_absent() -> void:
	## No override and no singleton on this machine: the real absent case.
	var adapter = IxBodyAdapterScript.new()
	adapter.bind_deps(null, func(_key: String) -> bool: return true)
	_check(not Engine.has_singleton("IxBody"), "this machine has no IxBody, as expected")
	_check(adapter.why_unavailable() == "plugin_unavailable",
		"no plugin -> plugin_unavailable (got %s)" % adapter.why_unavailable())
	var state: Dictionary = adapter.availability()
	_check(not bool(state["ok"]) and String(state["reason"]) == "plugin_unavailable",
		"availability says so too")
	_check(adapter.backend_name() == IxBodyAdapterScript.MOCK,
		"a mocked reading is never dressed as a measured one")
	_check(not adapter.arm(), "arming refuses")
	_check(not adapter.is_armed(), "and nothing is armed")
	adapter.disarm()  # must not raise
	_check(true, "disarming a never-armed door is silently nothing")


func _test_readings_are_empty_not_plausible() -> void:
	var adapter = IxBodyAdapterScript.new()
	adapter.bind_deps(null, func(_key: String) -> bool: return true)
	_check(adapter.face_on() == false, "face_on is false, not a guess")
	_check(adapter.upright() == 0.0, "upright is 0.0, not a posture")
	_check(adapter.landmarks().size() == 0, "landmarks are empty, not zeroed")
	_check(adapter.thumbnail().size() == 0, "the thumbnail is empty, not black")
	var seen: Dictionary = adapter.read()
	_check(not bool(seen["ok"]) and String(seen["reason"]) == "plugin_unavailable",
		"one gated read says the same thing")
	## POSE ABSENT IS SAID, NOT IMPLIED. With no plugin there is no pose graph,
	## and `upright == 0.0` alone would read as a person lying flat.
	_check(bool(seen.get("pose_absent", false)),
		"and it flags the pose as ABSENT rather than as a posture of zero")
	_check(adapter.get("sig_prints").is_empty(),
		"no signal ever arrived, so nothing was announced")


## THE LIST, AND NOTHING BUT THE LIST.
##
## `IxBodyAdapter.METHODS` is the only vocabulary the seam may speak, and the
## real `ixbody/2` (android_plugin/ixbody/.../IxBody.kt) is where that
## vocabulary comes from. This pins it against the five names the first draft
## invented — `face_on`, `last_posture`, `last_landmarks`, `last_thumbnail`,
## `camera_start` — which existed nowhere but in that file and flooded a Fold's
## logcat with SCRIPT ERROR on every poll.
func _test_the_declared_surface_is_the_aars() -> void:
	var info: Dictionary = Plugins.describe("ixbody")
	var real: Array = Array(info["methods"] as PackedStringArray)
	var declared: Array = IxBodyAdapterScript.METHODS.keys()
	declared.sort()
	real.sort()
	_check(String(info["version"]) == IxBodyAdapterScript.REQUIRES and real.size() >= 20,
		"(pv1) the Kotlin in the tree is %s with %d @UsedByGodot methods" % [String(info["version"]), real.size()])
	_check(declared == real, "METHODS is exactly ixbody/3's @UsedByGodot surface, read from the Kotlin (%s)" % str(declared))
	for ghost in ["face_on", "last_posture", "last_landmarks", "last_thumbnail",
			"camera_start", "camera_stop"]:
		_check(not IxBodyAdapterScript.METHODS.has(ghost),
			"'%s' is not a door the aar has, and is not declared as one" % ghost)
	## AND THE GUARD HOLDS EVEN WITH NOTHING BEHIND IT: an unknown name is
	## refused at the seam rather than reaching a plugin that is not there.
	var adapter = IxBodyAdapterScript.new()
	adapter.bind_deps(null, func(_key: String) -> bool: return true)
	_check(adapter.call("_call", "last_posture", [], 42.0) == 42.0,
		"an invented method answers the fallback and calls nobody")


# ------------------------------------------------------------------ harness
func _check(ok: bool, label: String) -> void:
	if ok:
		print("  ok   ", label)
	else:
		_failures += 1
		print("  FAIL ", label)
