extends SceneTree

## (st2) NO TICK CALL WAITS ON QWEN. The plugin's one chat worker is held for
## seconds by a load (chat_start) and by a stream; a read that queued behind it
## (embed, tokenize, get_perf, ...) held the frame. Pinned headless through a
## stand-in plugin attached the way the real one is:
##   - chat_start is accepted at once and the runtime says "loading" until the
##     plugin's chat_ready (or its chat_loaded signal) says it is up;
##   - while loading or streaming, no read reaches the plugin at all;
##   - Mnn refuses a generate while loading ("loading"), and speaks after;
##   - the actions' voice state is "loading", then "loaded", never waiting.

const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")


class FakePlugin extends RefCounted:
	signal chat_token(text: String)
	signal chat_done(text: String)
	signal chat_loaded(ok: bool)
	var calls: Array[String] = []
	var ready_now: bool = false
	var loading_now: bool = false
	func plugin_version() -> String:
		return MnnRuntimeScript.REQUIRES
	func runtime_ready() -> bool:
		return true
	func chat_start(_dir: String) -> bool:
		calls.append("chat_start")
		loading_now = true
		return true
	func chat_ready() -> bool:
		return ready_now
	func chat_loading() -> bool:
		return loading_now
	func chat_stream_at(_p: String, _v: int) -> bool:
		calls.append("chat_stream_at")
		return ready_now
	func embed(_t: String) -> PackedFloat32Array:
		calls.append("embed")
		return PackedFloat32Array([1.0])
	func embed_start(_m: String) -> int:
		calls.append("embed_start")
		return 1
	func tokenize(_t: String) -> PackedInt32Array:
		calls.append("tokenize")
		return PackedInt32Array([1])
	func detokenize(_i: int) -> String:
		calls.append("detokenize")
		return "x"
	func get_perf() -> String:
		calls.append("get_perf")
		return "{}"
	func get_history_count() -> int:
		calls.append("get_history_count")
		return 3
	func apply_template(_p: String) -> String:
		calls.append("apply_template")
		return "t"


var passes := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


func _reads(rt: Object) -> void:
	rt.embed("a")
	rt.embed_start()
	rt.tokenize("a b")
	rt.detokenize(1)
	rt.get_perf()
	rt.get_history_count()
	rt.apply_template("a")


func _initialize() -> void:
	var fake := FakePlugin.new()
	var rt = MnnRuntimeScript.new()
	check(rt._attach_plugin_for_test(fake), "the stand-in plugin passes the handshake")

	# -- the load
	check(rt.chat_start("qwen3-0.6b-mnn") and not rt.chat_ready(), "chat_start is accepted at once, not ready yet")
	check(rt.chat_loading() and rt.worker_busy(), "the runtime says loading: the worker is busy")
	fake.calls.clear()
	_reads(rt)
	check(fake.calls.is_empty(), "while loading no read reaches the plugin (%s)" % str(fake.calls))
	fake.ready_now = true
	fake.loading_now = false
	check(not rt.chat_loading() and rt.chat_ready(), "the plugin's chat_ready ends the load")
	fake.calls.clear()
	_reads(rt)
	check(fake.calls.size() == 7, "idle again: every read reaches the plugin (%s)" % str(fake.calls))

	# -- a failed load, said by the signal
	var rt2 = MnnRuntimeScript.new()
	var fake2 := FakePlugin.new()
	rt2._attach_plugin_for_test(fake2)
	rt2.chat_start("qwen3-0.6b-mnn")
	fake2.chat_loaded.emit(false)
	check(not rt2.chat_loading() and not rt2.chat_ready(), "chat_loaded(false): not loading, not ready")

	# -- the stream
	check(rt.chat_stream("hello"), "a stream starts")
	fake.calls.clear()
	_reads(rt)
	check(fake.calls.is_empty(), "while streaming no read reaches the plugin (%s)" % str(fake.calls))
	check(rt.get_history_count() == 3, "the history count answers its last value while streaming")
	fake.chat_done.emit("ok")
	check(not rt.streaming(), "chat_done ends the stream")
	fake.calls.clear()
	rt.embed("a")
	check(fake.calls == ["embed"], "after the stream a read reaches the plugin again")

	# -- Mnn: refuses while loading, speaks after
	var MnnScript: Script = load("res://scripts/logic/voice/mnn.gd")
	var m: Node = MnnScript.new()
	var fake3 := FakePlugin.new()
	var rt3 = m.runtime()
	rt3._attach_plugin_for_test(fake3)
	var why: Array = []
	m.generation_rejected.connect(func(w): why.append(w))
	rt3.chat_start("qwen3-0.6b-mnn")
	m.set("_loaded", true)
	check(m.loading() and not m.speaks(), "Mnn: loading, not speaking yet")
	check(not m.try_generate("hi") and why.has("loading") and not fake3.calls.has("chat_stream_at"),
		"a generate while loading is refused 'loading', nothing streamed (%s)" % str(why))
	fake3.ready_now = true
	fake3.loading_now = false
	check(m.speaks() and m.try_generate("hi") and fake3.calls.has("chat_stream_at"), "loaded: it speaks")
	m.free()

	print("Passed: %d, Failed: %d" % [passes, failures])
	quit(0 if failures == 0 else 1)
