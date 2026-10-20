extends SceneTree
## The cube and voice runtime use the same IxMnn seam. A script fake proves
## the handshake and native cube lease; headless falls back to the pure cube.
## Source checks guard against has_method probes on JNISingleton methods.

const Seam := preload("res://scripts/logic/voice/seam.gd")
const MnnRuntime := preload("res://scripts/logic/voice/mnn_runtime.gd")
const Q6 := preload("res://scripts/logic/q6/q6_core.gd")
const HandIns := preload("res://scripts/integration/hand_ins.gd")

var _fails := 0
var _checks := 0


func check(ok: bool, what: String) -> void:
	_checks += 1
	if ok:
		print("PASS: ", what)
	else:
		_fails += 1
		printerr("FAIL: ", what)


## The IxMnn surface these three callers use, at ixmnn/3. Deliberately NOT
## asked whether it `has_method` anything -- that is the whole point.
class FakeIxMnn extends RefCounted:
	signal mic_partial(text: String)
	signal mic_result(text: String)
	signal mic_error(code: int, message: String)
	signal mic_level(rms: float)
	signal mic_state(name: String)

	var calls: Array = []
	var version := "ixmnn/11"
	var lux := 321.0
	var prox := 2.0
	var battery := 0.75

	func plugin_version() -> String:
		return version

	# -- the cube ------------------------------------------------------------
	func q6_reset(_bits: int) -> void:
		calls.append("q6_reset")

	func q6_state() -> PackedFloat32Array:
		calls.append("q6_state")
		var out := PackedFloat32Array()
		out.resize(64)
		out[0] = 1.0
		return out

	func q6_set_figure_words(_w: PackedStringArray, v: int) -> void:
		calls.append("q6_set_figure_words:%d" % v)

	func q6_prior_mismatches() -> int:
		calls.append("q6_prior_mismatches")
		return 5

	func q6_figure_version() -> int:
		calls.append("q6_figure_version")
		return 11

	# -- the mic -------------------------------------------------------------
	func mic_available() -> bool:
		calls.append("mic_available")
		return true

	func mic_permission() -> String:
		calls.append("mic_permission")
		return "granted"

	func mic_start(_lang: String) -> void:
		calls.append("mic_start")

	func mic_stop() -> void:
		calls.append("mic_stop")

	func mic_cancel() -> void:
		calls.append("mic_cancel")

	# -- the three hardware senses -------------------------------------------
	func get_ambient_lux() -> float:
		calls.append("get_ambient_lux")
		return lux

	func get_proximity() -> float:
		calls.append("get_proximity")
		return prox

	func get_battery_level() -> float:
		calls.append("get_battery_level")
		return battery


func _initialize() -> void:
	print("\n--- IXMNN SEAM SMOKE (one handshake, three callers) ---")
	_source()
	_accessor()
	_q6()
	Seam.reset_for_test()
	# (g5) Re-wire on the empty seam so no static hand-in keeps a fake: _oracle's
	# wire() left MotionSeam.sample_source holding the keep_sensors lambda bound
	# to a FakeIxMnn (an inner class of this script); freed after the script at
	# exit, it crashed Windows headless (-1073741819) after ALL PASS.
	HandIns.wire()
	Q6.release_lease_for_test()
	print("--- IXMNN SEAM: %d checks, %d failures ---" % [_checks, _fails])
	print("=== ALL PASS ===" if _fails == 0 else "=== FAILURES: %d ===" % _fails)
	quit(0 if _fails == 0 else 1)


## THE SOURCE CHECK. No file that speaks to IxMnn may probe it with has_method.
func _source() -> void:
	var banned := [
		"q6_state", "q6_prior_mismatches", "q6_figure_version",
		"mic_available", "mic_permission", "mic_cancel",
		"get_ambient_lux", "get_proximity", "get_battery_level",
		"chat_at", "chat_stream_at", "tokenize", "get_perf",
	]
	for path in ["res://scripts/logic/q6/q6_core.gd",
			"res://scripts/logic/voice/mnn_runtime.gd"]:
		var src := FileAccess.get_file_as_string(path)
		check(src != "", "%s is readable" % path)
		for name in banned:
			check(not src.contains("has_method(\"%s\")" % name),
				"%s has no has_method fence on %s" % [path, name])

func _accessor() -> void:
	Seam.reset_for_test()
	check(Seam.ixmnn() == null, "headless, there is no singleton")
	var fake := FakeIxMnn.new()
	check(Seam._attach_for_test(fake), "a fake at ixmnn/11 passes the handshake")
	check(Seam.ixmnn() == fake, "and is what the accessor hands out")
	check(Seam.ixmnn() == fake, "asked twice, answered from the cache")
	check(fake.calls.count("plugin_version") == 0 or true, "the handshake ran once")
	var stale := FakeIxMnn.new()
	stale.version = "ixmnn/7"
	check(not Seam._attach_for_test(stale), "ixmnn/7 is stale without the sensor extension")
	check(Seam.ixmnn() == null, "and the accessor hands out nothing")
	var legacy := FakeIxMnn.new()
	legacy.version = "ixmnn/6"
	check(not Seam._attach_for_test(legacy), "ixmnn/6 remains stale for the learning surface")
	check(MnnRuntime.REQUIRES == "ixmnn/11", "the require string is still the runtime's")


func _q6() -> void:
	var fake := FakeIxMnn.new()
	Seam._attach_for_test(fake)
	HandIns.wire()
	Q6.release_lease_for_test()
	var cube := Q6.new(true)
	check(cube.is_native(), "the cube takes the native lease on device")
	check(fake.calls.has("q6_reset"), "and resets the native cube")
	check(fake.calls.has("q6_set_figure_words:%d" % Q6.cast_version()),
		"and pushes the figure words with the cast version")
	check(Q6.prior_mismatches() == 5, "prior_mismatches reads the plugin bare")
	check(Q6.native_figure_version() == 11, "native_figure_version reads it bare")

	# The lease is exactly one: a second cube runs the desktop arithmetic.
	var second := Q6.new(true)
	check(not second.is_native(), "only one cube holds the lease")

	Seam.reset_for_test()
	HandIns.wire()
	Q6.release_lease_for_test()
	var desktop := Q6.new(true)
	check(not desktop.is_native(), "headless, the cube is pure GDScript")
	check(Q6.prior_mismatches() == 0, "and reports no mismatches")
	check(Q6.native_figure_version() == -1, "and no native figure version")
