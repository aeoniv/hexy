extends SceneTree

## Delayed inference and a native-style synchronous refusal, without a model.
##
## PORT (s2 voice). TEST EDITS, no assertion changed:
##   - `Clock.now_ms()` -> `Time.get_ticks_msec()`: Clock (scripts/core/clock.gd,
##     senses) is not ported, and its now_ms() is exactly that call.
##   - the "mock" Mnn in _cancelled_stream stands the MockLlm test double in
##     (tests/voice/support/mock_llm.gd); the product Mnn keeps no mock.

const MockLlmScript := preload("res://tests/voice/support/mock_llm.gd")

class DelayedMnn extends Mnn:
	var prompts: Array[String] = []
	var in_flight := false
	var refuse_next := false

	func try_generate(prompt: String, _max_tokens: int = 80) -> bool:
		if in_flight or refuse_next:
			refuse_next = false
			return false
		in_flight = true
		prompts.append(prompt)
		return true

	func complete(text: String) -> void:
		in_flight = false
		done.emit(text)


class RejectingRuntime extends MnnRuntime:
	func available() -> bool:
		return true

	func chat_stream(_prompt: String, _cast_version: int = -1) -> bool:
		return false


class HoldingRuntime extends MnnRuntime:
	func available() -> bool:
		return true

	func chat_stream(_prompt: String, _cast_version: int = -1) -> bool:
		if _streaming:
			return false
		_streaming = true
		return true

	func complete(text: String) -> void:
		_on_plugin_done(text)


class LegacyRuntime extends MnnRuntime:
	func available() -> bool:
		return true

	func chat(_prompt: String, _cast_version: int = -1) -> String:
		return "legacy answer"


class ImmediateRuntime extends MnnRuntime:
	func available() -> bool:
		return true

	func chat_stream(_prompt: String, _cast_version: int = -1) -> bool:
		chat_done.emit("immediate answer")
		return true


class LiveMnn extends Mnn:
	func available() -> bool:
		return true

	func load_tier(_tier_id: String = TIER_FLOOR) -> bool:
		_loaded = true
		return true


var failures := 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS: ", label)
	else:
		failures += 1
		printerr("FAIL: ", label)


func _initialize() -> void:
	await _delayed_thoughts_and_requests()
	await _runtime_refusal()
	await _legacy_synchronous_fallback()
	await _immediate_native_callback()
	await _cancelled_stream()
	quit(0 if failures == 0 else 1)


func _delayed_thoughts_and_requests() -> void:
	var store := HexyStore.new()
	var mnn := DelayedMnn.new()
	var qwen := Qwen.new()
	root.add_child(store)
	root.add_child(mnn)
	root.add_child(qwen)
	qwen.bind(store, mnn)
	var answers: Array[String] = []
	qwen.answer_ready.connect(func(t: String) -> void: answers.append(t))
	store.set_head({"bits": 5, "moving": 0})
	store.set_hexagram({"bits": 5, "moving": 0})
	check(mnn.prompts.size() == 1 and qwen.busy(), "first figure starts one delayed stream")
	var first_prompt: String = mnn.prompts[0]
	qwen._last_thought_ms = Time.get_ticks_msec() - Qwen.COOLDOWN_MS - 1
	store.set_head({"bits": 9, "moving": 0})
	store.set_hexagram({"bits": 9, "moving": 0})
	check(mnn.prompts.size() == 1 and qwen.thoughts_fired() == 1,
		"second figure waits while the first stream is busy")
	qwen._settle()
	check(mnn.prompts.size() == 1, "an owed thought does not enter busy inference")
	mnn.complete("answer to first figure")
	await process_frame
	check(answers.is_empty() and store.answer != "answer to first figure",
		"obsolete automatic answer is not published under the newer figure")
	check(mnn.prompts.size() == 2 and mnn.prompts[1] != first_prompt,
		"latest figure starts after the first completion")
	check(qwen.thoughts_fired() == 2 and qwen.busy(), "only accepted thoughts count")
	mnn.complete("answer to latest figure")
	check(answers == ["answer to latest figure"],
		"only the current automatic answer is published")

	var first_result := qwen.ask("manual A")
	var first_terminal: Array[String] = []
	first_result.connect(func(t: String) -> void: first_terminal.append(t))
	var refused_result := qwen.ask("manual B")
	var refused_terminal: Array[String] = []
	refused_result.connect(func(t: String) -> void: refused_terminal.append(t))
	check(not qwen.last_ask_accepted() and mnn.prompts.size() == 3,
		"busy manual ask is refused without replacing the active prompt")
	await process_frame
	check(refused_terminal == [""], "refused ask gets its own empty terminal result")
	mnn.complete("manual A reply")
	check(first_terminal == ["manual A reply"] and refused_terminal == [""],
		"first completion cannot resolve the refused request again")

	mnn.refuse_next = true
	var rejected := qwen.ask("native refusal")
	var native_terminal: Array[String] = []
	rejected.connect(func(t: String) -> void: native_terminal.append(t))
	check(not qwen.busy() and not qwen.last_ask_accepted(),
		"synchronous native refusal clears Qwen busy state")
	await process_frame
	check(native_terminal == [""], "native refusal resolves only its own request")
	var retry := qwen.ask("after refusal")
	var retry_terminal: Array[String] = []
	retry.connect(func(t: String) -> void: retry_terminal.append(t))
	check(qwen.last_ask_accepted() and qwen.busy(), "request after refusal is accepted")
	mnn.complete("recovered")
	check(retry_terminal == ["recovered"], "recovered request completes")
	store.queue_free()
	mnn.queue_free()
	qwen.queue_free()


func _cancelled_stream() -> void:
	var mnn := LiveMnn.new()
	root.add_child(mnn)
	var runtime := HoldingRuntime.new()
	mnn._runtime = runtime
	runtime.chat_done.connect(mnn._on_runtime_done)
	runtime.chat_cancelled.connect(mnn._on_runtime_cancelled)
	mnn._loaded = true
	var old := mnn.generate("old")
	var old_terminal: Array[String] = []
	old.connect(func(t: String) -> void: old_terminal.append(t))
	check(mnn.last_generate_accepted() and mnn._generating, "old native stream accepted")
	mnn.cancel()
	check(mnn._cancel_pending and not mnn.try_generate("too soon"),
		"cancel holds native lane until old terminal callback")
	await process_frame
	check(old_terminal == [""], "cancelled request resolves without an answer")
	runtime.complete("late old answer")
	check(not mnn._generating and not mnn._cancel_pending,
		"late native terminal clears the cancelled lane")
	var current := mnn.generate("current")
	var current_terminal: Array[String] = []
	current.connect(func(t: String) -> void: current_terminal.append(t))
	check(mnn.last_generate_accepted(), "new stream accepted after old terminal")
	runtime.complete("current answer")
	check(current_terminal == ["current answer"], "old answer cannot finish new request")
	mnn.queue_free()

	var mock := Mnn.new()
	mock.use_stand_in(MockLlmScript.new())
	var qwen := Qwen.new()
	root.add_child(mock)
	root.add_child(qwen)
	qwen.bind(null, mock)
	var request := qwen.ask("before cancel")
	var terminal: Array[String] = []
	request.connect(func(t: String) -> void: terminal.append(t))
	mock.cancel()
	await process_frame
	check(terminal == [""] and not qwen.busy(),
		"mock cancellation clears Qwen and resolves only its request")
	var next := qwen.ask("after cancel")
	var next_terminal: Array[String] = []
	next.connect(func(t: String) -> void: next_terminal.append(t))
	await qwen.answer_ready
	await process_frame
	check(not next_terminal.is_empty() and next_terminal[0] != "",
		"mock generation recovers after cancellation")
	mock.queue_free()
	qwen.queue_free()


func _legacy_synchronous_fallback() -> void:
	var mnn := LiveMnn.new()
	var qwen := Qwen.new()
	root.add_child(mnn)
	root.add_child(qwen)
	var runtime := LegacyRuntime.new()
	mnn._runtime = runtime
	runtime.chat_done.connect(mnn._on_runtime_done)
	runtime.chat_cancelled.connect(mnn._on_runtime_cancelled)
	mnn._loaded = true
	qwen.bind(null, mnn)
	var terminal: Array[String] = []
	var request := qwen.ask("legacy")
	request.connect(func(t: String) -> void: terminal.append(t))
	check(qwen.last_ask_accepted() and qwen.busy() and terminal.is_empty(),
		"legacy synchronous runtime leaves a connectable request signal")
	await process_frame
	check(terminal == ["legacy answer"] and not qwen.busy(),
		"legacy completion resolves on the next idle frame")
	mnn.queue_free()
	qwen.queue_free()


func _immediate_native_callback() -> void:
	var mnn := LiveMnn.new()
	var qwen := Qwen.new()
	root.add_child(mnn)
	root.add_child(qwen)
	var runtime := ImmediateRuntime.new()
	mnn._runtime = runtime
	runtime.chat_done.connect(mnn._on_runtime_done)
	mnn._loaded = true
	qwen.bind(null, mnn)
	var terminal: Array[String] = []
	var request := qwen.ask("fast native")
	request.connect(func(t: String) -> void: terminal.append(t))
	check(qwen.last_ask_accepted() and terminal.is_empty(),
		"immediate native callback cannot outrun the returned signal")
	await process_frame
	check(terminal == ["immediate answer"], "immediate callback resolves the right request")
	mnn.queue_free()
	qwen.queue_free()


func _runtime_refusal() -> void:
	var mnn := LiveMnn.new()
	root.add_child(mnn)
	mnn._runtime = RejectingRuntime.new()
	mnn._loaded = true
	var reasons: Array[String] = []
	mnn.generation_rejected.connect(func(reason: String) -> void: reasons.append(reason))
	check(not mnn.try_generate("rejected"), "native-style false is an explicit rejection")
	check(not mnn._generating and not mnn._live and not mnn.last_generate_accepted(),
		"Mnn clears its busy/live state after rejection")
	check(reasons == ["runtime_busy"], "Mnn publishes the rejection reason")
	var rejected := mnn.generate("rejected again")
	var terminal: Array[String] = []
	rejected.connect(func(t: String) -> void: terminal.append(t))
	await process_frame
	check(terminal == [""], "Mnn.generate returns a request-scoped terminal refusal")
	mnn.queue_free()
