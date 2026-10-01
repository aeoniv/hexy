extends SceneTree

## PORT SPLIT PART (s2 voice) of tests/test_core_pacing.gd: the one check of
## _test_pacing_rides_one_cube that reads Q6Embed (scripts/core/mnn/q6_embed.gd
## in the frozen source, scripts/logic/voice/q6_embed.gd here). The rest of that
## function is ported in tests/q6/test_core_pacing.gd; the lines above the
## check are only the setup it stands on, copied unchanged.

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CORE PACING (voice part: Q6Embed.cloud) ---")
	_test_pacing_rides_one_cube()
	if failures == 0:
		print("--- ALL CORE PACING VOICE TESTS PASSED ---\n")
		quit(0)
	else:
		print("--- CORE PACING VOICE TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_pacing_rides_one_cube() -> void:
	var p: Pacing = Pacing.new()
	p.reset(0b010101)
	for i in range(8):
		p.tick(i * 100, 0b101010, 1.0, 0.0, 1.0, 1.0)
	check(Q6Embed.cloud(p.cube).size() == Q6Embed.DIM,
		"and Q6Embed.cloud reads the same cube at the same width")
