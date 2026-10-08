extends SceneTree

## (st3) A JNI PLUGIN MAY ANSWER A BOOLEAN AS AN INT. On the Fold 4 (build 524)
## ffbrain_load_async came back as an int and `== true` raised "Invalid
## operands 'int' and 'bool'", so the real brain never loaded. Every plugin
## answer on the boot path is read through truthy(): pinned here with a fake
## plugin that answers ints (and null, and strings).

const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const MnnRuntimeScript = preload("res://scripts/logic/voice/mnn_runtime.gd")


class IntBrain extends RefCounted:
	var started: Variant = 1
	var state: Variant = "loading"
	func ffbrain_load_async(_dir: String) -> Variant:
		return started
	func ffbrain_load_state() -> Variant:
		return state


class IntChat extends RefCounted:
	signal chat_token(text: String)
	signal chat_done(text: String)
	signal chat_loaded(ok: Variant)
	var ready_now: Variant = 0
	var loading_now: Variant = 1
	func plugin_version() -> String:
		return MnnRuntimeScript.REQUIRES
	func runtime_ready() -> Variant:
		return 1
	func chat_start(_dir: String) -> Variant:
		return 1
	func chat_ready() -> Variant:
		return ready_now
	func chat_loading() -> Variant:
		return loading_now


var passes := 0
var failures := 0


func check(ok: bool, msg: String) -> void:
	if ok:
		passes += 1
		print("PASS: %s" % msg)
	else:
		failures += 1
		print("FAIL: %s" % msg)


func _initialize() -> void:
	for pair in [[true, true], [false, false], [1, true], [0, false], [2.0, true], [0.0, false],
			[null, false], ["true", true], ["1", true], ["false", false], ["", false]]:
		check(FlyConnectomeScript.truthy(pair[0]) == pair[1] and MnnRuntimeScript.truthy(pair[0]) == pair[1],
			"truthy(%s) is %s" % [var_to_str(pair[0]), str(pair[1])])

	var b := IntBrain.new()
	check(FlyConnectomeScript.native_load_begin_on(b, "/x"), "ffbrain_load_async answering 1: the load started")
	b.started = 0
	check(not FlyConnectomeScript.native_load_begin_on(b, "/x"), "answering 0: not started")
	b.started = null
	check(not FlyConnectomeScript.native_load_begin_on(b, "/x"), "answering null (no such method): not started")
	check(FlyConnectomeScript.native_load_pending_on(b), "state 'loading': pending")
	b.state = 1
	check(not FlyConnectomeScript.native_load_pending_on(b), "state as an int: not pending, no error")
	b.state = null
	check(not FlyConnectomeScript.native_load_pending_on(b), "state null: not pending")

	var c := IntChat.new()
	var rt = MnnRuntimeScript.new()
	check(rt._attach_plugin_for_test(c), "the int-answering chat plugin attaches")
	check(rt.chat_start("qwen3-0.6b-mnn") and rt.chat_loading() and not rt.chat_ready(),
		"chat_start 1, chat_ready 0, chat_loading 1: loading")
	c.ready_now = 1
	check(rt.chat_ready() and not rt.chat_loading(), "chat_ready 1: ready")
	var rt2 = MnnRuntimeScript.new()
	var c2 := IntChat.new()
	rt2._attach_plugin_for_test(c2)
	rt2.chat_start("qwen3-0.6b-mnn")
	c2.chat_loaded.emit(1)
	check(rt2.chat_ready(), "chat_loaded(1) as an int: ready")
	var rt3 = MnnRuntimeScript.new()
	var c3 := IntChat.new()
	rt3._attach_plugin_for_test(c3)
	rt3.chat_start("qwen3-0.6b-mnn")
	c3.loading_now = 0
	check(not rt3.chat_loading() and not rt3.chat_ready(), "chat_loading 0 with chat_ready 0: the load failed")

	print("Passed: %d, Failed: %d" % [passes, failures])
	quit(0 if failures == 0 else 1)
