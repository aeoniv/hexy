extends SceneTree

	## N11 step 2 — `IxCapAdapter` against a fake with exactly the `ixcap/7`
## surface and a fake shared clock. Pins: the version gate, the room -> local
## conversion, a shutter that never fires early and never fires late, one name
## per room instant, the busy gate, `cap_started` stamped on both clocks, and
## every recorded call on the allow-list.

const AdapterScript := preload("res://scripts/logic/senses/adapters/ixcap_adapter.gd")

var _failures := 0


class FakeCap extends RefCounted:
	signal cap_ready()
	signal cap_started(path: String, t_first_ns: int)
	signal cap_done(path: String, bytes: int, duration_ms: int, t_first_ns: int)
	signal cap_exported(take: String, where: String)
	signal cap_frame_exported(sid: String, path: String, presentation_ms: int, ok: bool)
	signal cap_fault(why: String)
	signal cap_trimmed(sid: String, path: String, cut_start_ms: int, cut_stop_ms: int, ok: bool)

	var version := "ixcap/7"
	var calls: Array = []
	var permission := true
	var lens := ""
	var sids: Array = []
	var rolling := false

	func plugin_version() -> String:
		calls.append("plugin_version")
		return version
	func available() -> bool:
		calls.append("available")
		return true
	func has_permission() -> bool:
		calls.append("has_permission")
		return permission
	func prepare_lens(l: String) -> void:
		calls.append("prepare_lens")
		lens = l
	func record(sid: String) -> void:
		calls.append("record")
		sids.append(sid)
		rolling = true
	func stop_record() -> void:
		calls.append("stop_record")
		rolling = false
	func release() -> void:
		calls.append("release")
	func recording() -> bool:
		calls.append("recording")
		return rolling
	func take_dir() -> String:
		calls.append("take_dir")
		return "/takes"
	func export_take(_t: String, _p: String) -> void:
		calls.append("export_take")
	func trim_take(_t: String, _s: String, _a: int, _b: int, _o: String) -> bool:
		calls.append("trim_take")
		return true
	func export_frame(_t: String, _at: int, _p: String) -> bool:
		calls.append("export_frame")
		return true


## The shared clock: `room_ms == local_ms + offset`.
class FakeClock extends RefCounted:
	var offset := 5000
	func offset_ms() -> int:
		return offset


var _fake: FakeCap = null
var _clock: FakeClock = null
var _adapter: Object = null
var _now := 100_000
var _consent := true


func _init() -> void:
	_test_port_contract()
	_test_wrong_version_refused()
	_test_gates_and_arm()
	_test_ready_handshake()
	_test_clock_conversion()
	_test_shutter_schedule()
	_test_busy_and_done()
	_test_allow_list()
	print("DONE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	if ok:
		print("PASS  ", what)
	else:
		_failures += 1
		print("FAIL  ", what)


func _fresh() -> void:
	_fake = FakeCap.new()
	_clock = FakeClock.new()
	_adapter = AdapterScript.new(_fake)
	_now = 100_000
	_consent = true
	_adapter.bind_deps(func(_k: String) -> bool: return _consent, _clock,
		func() -> int: return _now)


func _test_wrong_version_refused() -> void:
	_fresh()
	_fake.version = "ixcap/1"
	_check(_adapter.plugin() == null, "ixcap/1 under an ixcap/5 script -> null")
	_check(not _adapter.arm(), "stale never arms")
	_check(not _fake.calls.has("prepare_lens"), "stale never calls prepare_lens")
	_check(_adapter.shutter_at(0) == "", "stale books no shutter")


func _test_gates_and_arm() -> void:
	_fresh()
	_consent = false
	_check(_adapter.why_unavailable() == "consent_missing", "consent gate")
	_consent = true
	_fake.permission = false
	_check(_adapter.why_unavailable() == "permission_denied", "permission gate")
	_fake.permission = true
	_check(_adapter.shutter_at(_now + 5000) == "", "unarmed books nothing")
	_check(not _adapter.arm() and not _adapter.is_armed(), "arm waits for camera")
	_fake.cap_ready.emit()
	_check(_adapter.is_armed(), "ready arms camera")
	_check(_fake.lens == "main" and _fake.calls.has("prepare_lens"), "arm -> explicit prepare_lens(main)")
	_check(not _fake.calls.has("record"), "arm never records")


func _test_ready_handshake() -> void:
	_fresh()
	var faults: Array = []
	_adapter.fault.connect(func(why: String) -> void: faults.append(why))
	_check(not _adapter.arm() and _adapter.last_fault == "camera_preparing", "late ready keeps arm pending with reason")
	_check(_adapter.shutter_now() == "" and not _adapter.tick() and _fake.sids.is_empty(),
		"take before ready is refused and never queued")
	_fake.cap_ready.emit()
	_check(_adapter.is_armed() and _adapter.last_fault == "" and _fake.sids.is_empty(),
		"late ready arms without replaying the refused take")
	_check(_adapter.shutter_now() == "take_105000" and _adapter.tick()
		and _fake.sids == ["take_105000"], "take after ready records")
	_adapter.disarm()
	_fresh()
	_adapter.fault.connect(func(why: String) -> void: faults.append(why))
	_adapter.arm()
	_fake.cap_fault.emit("could not open the camera")
	_check(not _adapter.is_armed() and _adapter.last_fault == "could not open the camera"
		and _fake.calls.has("release") and faults == ["could not open the camera"],
		"preparation failure releases camera and names reason")
	_fake.cap_ready.emit()
	_check(not _adapter.is_armed() and _adapter.shutter_now() == "", "late ready after failure cannot arm")
	_fresh()
	_adapter.arm()
	_now += AdapterScript.PREPARE_TIMEOUT_MS
	_check(not _adapter.is_armed() and _adapter.last_fault == "camera_prepare_timeout"
		and _fake.calls.has("release"), "unanswered preparation times out and releases camera")
	_fake.cap_ready.emit()
	_check(not _adapter.is_armed() and _adapter.shutter_now() == "" and _fake.sids.is_empty(),
		"late ready after timeout cannot record")


func _test_clock_conversion() -> void:
	_fresh()
	_check(_adapter.local_of_room_ms(105_000) == 100_000, "room 105000 - offset 5000 = local 100000")
	_check(_adapter.room_of_local_ms(100_000) == 105_000, "local -> room")
	_check(AdapterScript.sid_for(105_000) == "take_105000", "sid from the room instant")
	_adapter.bind_deps(Callable(), null, func() -> int: return _now)
	_check(_adapter.clock_offset_ms() == 0, "no clock -> offset 0")


func _test_shutter_schedule() -> void:
	_fresh()
	_adapter.arm()
	_fake.cap_ready.emit()
	var opened: Array = []
	_adapter.shutter_opened.connect(func(sid, t_ns, room): opened.append([sid, t_ns, room]))
	# Room instant 2 s ahead: local due = 107000 - 5000 = 102000.
	var sid: String = _adapter.shutter_at(107_000)
	_check(sid == "take_107000", "booked under the room name (%s)" % sid)
	_check(_adapter.shutter_at(108_000) == "", "a second booking is refused while one is pending")
	_check(not _adapter.tick(), "tick before the instant fires nothing")
	_check(_fake.sids.is_empty(), "lens still shut at 100000")
	_now = 101_999
	_check(not _adapter.tick(), "one ms early is still early")
	_now = 102_000
	_check(_adapter.tick(), "tick at the instant fires")
	_check(_fake.sids == ["take_107000"], "record(sid) with the room's name")
	_check(_adapter.is_rolling(), "rolling")
	# The plugin admits to its first frame at local 102.010 s.
	_fake.cap_started.emit("/private/hexcam/take_107000.mp4", 102_010 * 1_000_000)
	_check(opened.size() == 1 and opened[0][2] == 107_010, "cap_started stamped on the room clock (%s)" % [opened])
	_adapter.close_shutter()
	_check(_fake.calls.has("stop_record"), "close_shutter -> stop_record")
	_fake.cap_done.emit("/private/hexcam/take_107000.mp4", 0, 0, 30)
	_check(not _adapter.is_rolling(), "cap_done clears rolling")
	_check(not _adapter.is_armed(), "native finalization requires another explicit prepare")
	_adapter.arm()
	_fake.cap_ready.emit()
	# Late: a room instant 1.5 s in the past is missed, not opened late.
	_check(_adapter.shutter_at(_adapter.room_of_local_ms(_now) - 1500) == "", "1.5 s late -> refused")
	_check(_adapter.shutter_at(_adapter.room_of_local_ms(_now) - 500) != "", "0.5 s late -> still opens")
	_adapter.pending = {}
	# shutter_now books the current room instant and fires on the same tick.
	_check(_adapter.shutter_now() == "take_%d" % (_now + 5000), "shutter_now names the current room ms")
	_check(_adapter.tick(), "shutter_now fires at once")
	_adapter.close_shutter()
	_fake.cap_done.emit("/private/hexcam/" + _fake.sids.back() + ".mp4", 0, 0, 1)


func _test_busy_and_done() -> void:
	_fresh()
	_adapter.arm()
	_fake.cap_ready.emit()
	_adapter.shutter_now()
	_adapter.tick()
	_check(_adapter.why_unavailable() == "plugin_busy", "rolling -> plugin_busy")
	_check(_adapter.shutter_at(_now + 6000) == "", "busy books nothing")
	var faults: Array = []
	_adapter.fault.connect(func(w): faults.append(w))
	_fake.cap_fault.emit("encoder_died")
	_check(faults == ["encoder_died"] and not _adapter.is_rolling(), "cap_fault -> fault, clears rolling")
	_adapter.disarm()
	_check(_fake.calls.has("release") and _fake.cap_started.get_connections().is_empty(), "disarm -> release, disconnects")


func _test_allow_list() -> void:
	_fresh()
	_adapter.arm()
	_fake.cap_ready.emit()
	_adapter.shutter_now()
	_adapter.tick()
	_adapter.take_dir()
	_adapter.export_take("take_1", "/out")
	_adapter.export_take("", "/out")
	_check(_adapter.trim_take("take_1", "/in.mp4", 2000, 5000, "/out.mp4") and not _adapter.trim_take("take_1", "/in.mp4", 5000, 2000, "/out.mp4"), "trim_take reaches the plugin; an empty span never does")
	_adapter.disarm()
	var before := _fake.calls.size()
	_adapter._call("prepare_video", [], null)
	_adapter._call("record", [], null)
	_check(_fake.calls.size() == before, "unknown method / wrong arity refused at the seam")
	var ok := true
	for c in _fake.calls:
		if not AdapterScript.METHODS.has(c):
			ok = false
	_check(ok, "every call on the allow-list (%d)" % _fake.calls.size())


# (pv3) A silent or unhanded adapter cannot pass on the absent-plugin road.
func _test_port_contract() -> void:
	var plugins = load("res://tests/android/support/plugin_sources.gd")
	var info: Dictionary = plugins.describe("ixcap")
	var real: Array = Array(info["methods"] as PackedStringArray)
	var declared: Array = AdapterScript.METHODS.keys()
	real.sort()
	declared.sort()
	_check(info["version"] == AdapterScript.REQUIRES and real.size() == 17, "native ixcap/7 surface found (trim_take included)")
	_check(info["version"] == load("res://scripts/logic/journal/song_store.gd").REQUIRES and real.has("pick_audio"),
		"song store requires the native version that exposes the picker")
	real.erase("pick_audio")
	_check(real == declared, "camera allow-list equals Kotlin surface except the song picker")
	AdapterScript.native = null
	var absent = AdapterScript.new()
	_check(absent.plugin() == null and absent.why_unavailable() == "plugin_unavailable", "absent plugin names its absence")
	_check(not absent.arm() and absent.shutter_now() == "" and not absent.tick(), "absent plugin cannot prepare or record")
	_check(absent.take_dir() == "", "absent take directory stays absent")
	var fake := FakeCap.new()
	AdapterScript.native = fake
	var handed = AdapterScript.new()
	_check(handed.plugin() == fake, "shell pointer reaches the adapter")
	_check(not fake.calls.has("prepare_lens") and not fake.calls.has("record"), "constructing and attaching open nothing")
	var hand_ins = load("res://scripts/integration/hand_ins.gd")
	hand_ins.wire()
	_check(AdapterScript.native == null, "full shell wire replaces stale pointer with absent native")
	var src: String = FileAccess.get_file_as_string("res://android_plugin/ixcap/src/main/kotlin/com/ix64/hexy/cap/IxCap.kt")
	_check(not src.contains("godot.requestPermission") and not src.contains("onMainRequestPermissionsResult"), "native neither requests permission nor opens on its answer")
	_check(not src.contains("Manifest.permission.RECORD_AUDIO") and not src.contains(".withAudioEnabled("), "silent video needs CAMERA only")
	_check(src.contains("File(act.filesDir, DIR)") and src.contains('DIR = "hexcam"'), "take lives in private files/hexcam")
	_check(src.contains("MediaStore") and src.contains("IS_PENDING") and src.contains("/Hexy"), "(gd6) a kept take is copied into the gallery (Movies/Hexy, Pictures/Hexy)")
	_fresh()
	_adapter.arm()
	_fake.cap_ready.emit()
	var done: Array = []
	_adapter.take_done.connect(func(path, bytes, duration, first): done.append([path, bytes, duration, first]))
	_adapter.shutter_now()
	_adapter.tick()
	_fake.cap_done.emit("/private/hexcam/take_105000.mp4", 10, 20, 3)
	_check(done == [["/private/hexcam/take_105000.mp4", 10, 20, 3]] and not _adapter.is_rolling(), "finished take emits all four original fields")
	_adapter.disarm()
