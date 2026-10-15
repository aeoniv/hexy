extends SceneTree

## Headless checks for scripts/core/mnn: the figure vector, the tiny predictor,
## and the promise that generate() always speaks.
##
## PORT (s2 voice). _test_figure_net (8 checks, FigureNet) is the dropped part
## tests/test_core_mnn_figure_net.gd: port-map drops figure_net.gd ("edge
## predictor, used nowhere"). TEST EDIT for the mock removal: the product Mnn
## keeps no MockLlm, so _test_mnn stands the test double in itself (one added
## line, `m.use_stand_in(...)`); every assertion is unchanged.

const MockLlmScript := preload("res://tests/voice/support/mock_llm.gd")

var failures: int = 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		print("FAIL: ", label)


func _initialize() -> void:
	print("\n--- TEST CORE MNN ---")
	await _test_mnn()
	if failures == 0:
		print("--- ALL CORE MNN TESTS PASSED PERFECTLY ---\n")
		quit(0)
	else:
		print("--- CORE MNN TESTS FAILED: ", failures, " ---\n")
		quit(1)


func _test_mnn() -> void:
	var m: Mnn = Mnn.new()
	m.use_stand_in(MockLlmScript.new())
	root.add_child(m)
	await process_frame
	check(not m.available(), "headless has no IxMnn, so available() is false")
	check(m.backend_name() == "mock", "backend falls back to mock")
	var t: Array[Dictionary] = m.tiers()
	check(t.size() == 4, "four tiers")
	check(String(t[0]["id"]) == "floor" and String(t[0]["params"]) == "0.6B", "floor is 0.6B")
	check(String(t[3]["id"]) == "embed" and String(t[3]["params"]) == "gte", "embed lane is gte")
	check(not m.load_tier("floor"), "load_tier reports no weights in headless")

	var prompt: String = "figure 1 Creative; machine: the room is still; human: the breath is slow"
	m.generate(prompt, 40)
	var text: String = await m.done
	check(text.length() > 0, "generate still returns text through MockLlm")
	check(text.begins_with("Creative."), "mock speaks the judgement of the figure asked for")
	check(text.contains("the breath is slow"), "mock echoes the human sentence")
	m.queue_free()
