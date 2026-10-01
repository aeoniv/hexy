extends SceneTree

## PORT SPLIT PART (s2 voice) of tests/test_model_store.gd: Test 6, a
## Fold-sized meminfo page resolves the Fold, not the fallback slab. DeviceProfile
## lives in senses (scripts/logic/senses/device_profile.gd) and takes ModelStore
## as a hand-in, so this part calls HandIns.wire() first (TEST EDIT: one added
## line). The page and the parse are Test 5's setup, copied unchanged; the two
## asserts are the frozen ones.

const HandIns := preload("res://scripts/integration/hand_ins.gd")


func _init() -> void:
	print("--- TEST MODEL STORE RAM GATES (device part) ---")
	HandIns.wire()

	var page := "MemTotal:       11522060 kB
MemFree:         1234 kB
"
	var parsed := ModelStore.parse_meminfo(page)

	# Test 6: a Fold-sized page resolves the Fold, not the fallback slab.
	var fold := DeviceProfile.resolve(parsed, Vector2i(904, 2316), "Android")
	print("Test 6 (Fold cover): profile=%s layout=%s lane=%s" % [
		fold["id"], fold["layout"], fold["chat_lane"]])
	assert(fold["id"] == "galaxy_z_fold4", "11 GiB at 2.562:1 is the Fold, not a generic slab")
	assert(fold["layout"] == "tall_slab", "the cover screen is a tall slab")

	print("--- ALL MODEL STORE TESTS PASSED PERFECTLY ---")
	quit(0)
