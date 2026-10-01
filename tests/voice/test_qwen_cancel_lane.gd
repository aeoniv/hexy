extends SceneTree

## A cancelled native stream holds the lane until its terminal callback.
## Meanwhile Qwen reports busy (refusal), the front never says "Could not
## send", and the lane frees on the terminal (cancelled or done).

## PORT SPLIT (s2 voice): the front half -- the composer refused while the
## lane is held, the draft kept, no "Could not send", the busy wording, the
## composer accepted after the terminal, the ask it starts and "fresh answer
## completes" (7 checks) -- loads scripts/glass/front.gd (shell UI); it is the
## deferred part tests/test_qwen_cancel_lane_front.gd. The lane checks around
## it run here unchanged.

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

	## A runtime that finishes without honouring cancel (chat_done, not
	## chat_cancelled) is still the old stream's terminal.
	func finish_ignoring_cancel(text: String) -> void:
		_cancelled = false
		_on_plugin_done(text)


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
		push_error("FAIL: " + label)

func _initialize() -> void:
	await _run()
	quit(1 if failures else 0)

func _live_pair() -> Array:
	var mnn := LiveMnn.new()
	root.add_child(mnn)
	var runtime := HoldingRuntime.new()
	mnn._runtime = runtime
	runtime.chat_token.connect(mnn._on_runtime_token)
	runtime.chat_done.connect(mnn._on_runtime_done)
	runtime.chat_cancelled.connect(mnn._on_runtime_cancelled)
	mnn._loaded = true
	var qwen := Qwen.new()
	root.add_child(qwen)
	qwen.bind(null, mnn)
	return [mnn, runtime, qwen]

func _run() -> void:
	var pair := _live_pair()
	var mnn: Mnn = pair[0]
	var runtime: HoldingRuntime = pair[1]
	var qwen: Qwen = pair[2]
	var first := qwen.ask("first")
	var first_terminal: Array[String] = []
	first.connect(func(t: String) -> void: first_terminal.append(t))
	check(qwen.last_ask_accepted() and qwen.busy(), "first ask holds the lane")
	var idles := [0]
	mnn.generation_idle.connect(func() -> void: idles[0] += 1)
	var seen_tokens: Array[String] = []
	mnn.token.connect(func(t: String) -> void: seen_tokens.append(t))
	runtime.chat_token.emit("live ")
	check(seen_tokens == ["live "] and qwen._stream == "live ", "live tokens reach listeners and the stream")
	mnn.cancel()
	await process_frame
	check(first_terminal == [""], "cancelled ask resolves empty")
	check(mnn.busy() and qwen.busy(), "cancel-pending lane still reports busy through Qwen")
	# #49: a late token from the cancelled stream (runtime did not gate it).
	runtime.chat_token.emit("leftover")
	check(seen_tokens == ["live "], "late token after cancel is not forwarded (no thinking flicker)")
	check(qwen._stream == "", "late token after cancel appends nothing to the stream")
	check(not qwen._busy and mnn.busy(), "late token does not revive the ask; lane still held until terminal")
	# Qwen-side guard alone: a stray token with no ask in flight is ignored.
	qwen._on_token("stray")
	check(qwen._stream == "", "qwen ignores tokens when not busy")

	runtime.complete("late old answer")
	check(not mnn.busy() and not qwen.busy() and idles[0] == 1, "native terminal frees the lane once")

	# Terminal delivered as chat_done instead of chat_cancelled also frees.
	var q2 := qwen.ask("second")
	check(qwen.last_ask_accepted(), "second ask accepted")
	mnn.cancel()
	runtime.finish_ignoring_cancel("stale text")
	check(not mnn.busy() and idles[0] == 2, "a done-terminal on a cancelled stream frees the lane")
	var answers: Array[String] = []
	qwen.answer_ready.connect(func(a: String) -> void: answers.append(a))
	await process_frame
	check(answers.is_empty(), "the stale text is never delivered as an answer")

	qwen.queue_free()
	mnn.queue_free()
	await process_frame
