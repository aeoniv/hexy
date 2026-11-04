extends SceneTree

const Adapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const Plugins = preload("res://tests/android/support/plugin_sources.gd")
var failed := false

class FakeKeep extends RefCounted:
	signal keep_beat(run: int, count: int)
	var live := false
	var beats := 0
	var run := 0
	func plugin_version() -> String:
		return "ixmnn/12"
	func keep_start() -> int:
		if live:
			return run
		run += 1
		live = true
		return run
	func keep_stop() -> void:
		live = false
	func keep_running() -> bool:
		return live
	func keep_count() -> int:
		return beats
	func queued_beat(number: int, count: int) -> void:
		call_deferred("_deliver_beat", number, count)
	func _deliver_beat(number: int, count: int) -> void:
		keep_beat.emit(number, count)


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
	fake.keep_beat.emit(1, 7)
	check(received == [7], "beat carries its native count")
	fake.queued_beat(1, 8)
	keep.stop()
	await process_frame
	await process_frame
	check(received == [7], "queued beat delivered after stop is dropped")
	check(keep.running() == false, "stop passes through")
	check(keep.start(), "new run starts")
	fake.keep_beat.emit(1, 9)
	check(received == [7], "older run's beat is dropped")
	fake.keep_beat.emit(2, 10)
	check(received == [7, 10], "present run's beat passes")
	_drain(fake, keep)
	keep.close()
	fake.keep_beat.emit(2, 11)
	check(received == [7, 10] and keep.count() == null, "close disconnects and reads absent")
	var src: Dictionary = Plugins.describe("ixmnn")
	for method in ["keep_start", "keep_stop", "keep_running", "keep_count", "keep_sensors", "keep_drain", "keep_rows", "keep_anchor"]:
		check((src.methods as PackedStringArray).has(method), "native door %s is exported" % method)
	check(FileAccess.get_file_as_string("res://android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/IxMnn.kt")
		.contains("SignalInfo(\"keep_beat\", Integer::class.java, Integer::class.java)"),
		"native beat signal declares run and count")
	var mesh_src: String = FileAccess.get_file_as_string("res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt")
	check(mesh_src.contains("fun keep_inbox_drain(): String") and mesh_src.contains("if (keepRadios && paused)"),
		"the mesh keeps payloads while away and drains them")
	var svc_src: String = FileAccess.get_file_as_string("res://android_plugin/ixmnn/src/main/kotlin/com/ix64/hexy/mnn/HexyKeepService.kt")
	check(svc_src.contains("const val ROWS_CAP = 28_800") and svc_src.contains("appendRow(run.number, count)")
		and svc_src.contains("const val DRAIN_MAX = 3_600"),
		"the service keeps one row per beat, bounded at 8 h")
	quit(1 if failed else 0)


## (cu1) The drain: the ended run's rows, in order, each with its instant on
## the caller's clock (now - age_ms); another run's or an out-of-order row is
## dropped; cleared on read; no door reads [].
func _drain(fake: FakeKeep, keep) -> void:
	Adapter.drain_source = Callable()
	check(keep.drain(5000).is_empty(), "no drain door: no rows")
	var run: int = fake.run
	var held: Array = [
		{"run": run, "count": 4, "mono_ms": 1, "age_ms": 3000, "sensors": {"gravity": {"x": 0, "y": 0, "z": 9.8, "age_ms": 5}}},
		{"run": run - 1, "count": 5, "mono_ms": 2, "age_ms": 2000, "sensors": {}},
		{"run": run, "count": 6, "mono_ms": 3, "age_ms": 2000},
		{"run": run, "count": 5, "mono_ms": 4, "age_ms": 1500, "sensors": {}},
		{"run": run, "count": 7, "mono_ms": 5, "age_ms": 1000, "sensors": {}},
		"not a row"]
	Adapter.drain_source = func() -> Variant:
		var out: String = JSON.stringify(held)
		held.clear()
		return out
	keep.stop()
	var rows: Array = keep.drain(10_000)
	check(rows.size() == 3 and int(rows[0]["count"]) == 4 and int(rows[1]["count"]) == 6 and int(rows[2]["count"]) == 7,
		"the ended run's rows in order; another run's and an out-of-order row dropped (%s)" % str(rows))
	check(rows.size() == 3 and int(rows[0]["ms"]) == 7000 and int(rows[2]["ms"]) == 9000,
		"a row's instant is now minus its age")
	check(rows.size() == 3 and (rows[0]["sensors"] as Dictionary).has("gravity") and (rows[1]["sensors"] as Dictionary).is_empty(),
		"each row carries its sample ({} when none)")
	check(keep.drain(10_000).is_empty(), "cleared on read")
	Adapter.inbox_source = func() -> Variant: return '[{"endpoint":"e","text":"x","age_ms":100},{"endpoint":"e","text":"y","age_ms":900},{"text":"bad"}]'
	var items: Array = Adapter.inbox(1000)
	check(items.size() == 2 and items[0]["text"] == "y" and int(items[0]["ms"]) == 100 and int(items[1]["ms"]) == 900,
		"the mesh's kept payloads by instant, malformed dropped (%s)" % str(items))
	Adapter.drain_source = Callable()
	Adapter.inbox_source = Callable()
	check(keep.start(), "a new run after the drain")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
