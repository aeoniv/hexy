extends SceneTree

const Adapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const Plugins = preload("res://tests/android/support/plugin_sources.gd")
var failed := false

class FakeKeep extends RefCounted:
	signal keep_beat(count: int)
	var live := false
	var beats := 0
	func plugin_version() -> String:
		return "ixmnn/9"
	func keep_start() -> bool:
		live = true
		return true
	func keep_stop() -> void:
		live = false
	func keep_running() -> bool:
		return live
	func keep_count() -> int:
		return beats


func _initialize() -> void:
	var absent = Adapter.new()
	check(not absent.open() and absent.running() == null and absent.count() == null,
		"missing plugin is absent and safe to read")
	check(not absent.start(), "missing plugin does not start")
	absent.stop()
	absent.close()
	var fake := FakeKeep.new()
	var keep = Adapter.new(fake)
	var received: Array = []
	keep.beat.connect(func(n: int) -> void: received.append(n))
	check(keep.open(), "fake plugin opens")
	check(keep.start() and keep.running() == true, "start and running pass through")
	fake.beats = 7
	check(keep.count() == 7, "count passes through")
	fake.keep_beat.emit(7)
	check(received == [7], "beat carries its native count")
	keep.stop()
	check(keep.running() == false, "stop passes through")
	keep.close()
	fake.keep_beat.emit(8)
	check(received == [7] and keep.count() == null, "close disconnects and reads absent")
	var src: Dictionary = Plugins.describe("ixmnn")
	for method in ["keep_start", "keep_stop", "keep_running", "keep_count"]:
		check((src.methods as PackedStringArray).has(method), "native door %s is exported" % method)
	check(FileAccess.get_file_as_string("res://android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt")
		.contains("SignalInfo(\"keep_beat\""), "native beat signal is declared")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
