extends Node

const KeepAdapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
const MotionSeam = preload("res://scripts/logic/senses/motion_seam.gd")
const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")
## (B13 slice 2) Also logs, once a second off screen (on each beat): tick (the
## view's off-screen ring ticks and the clock's instant), sense (each native
## sample present or absent, its age, changed since the beat before) and mesh
## (the radios and linked Hexys); and once a second on screen: axes (per
## sensor the largest component difference of the engine's and the native
## value). For axes the probe keeps the service running on screen too.
const SENSORS: Array[String] = ["accelerometer", "gyroscope", "magnetometer", "gravity"]
## One file-gated debug probe. Only the service continues independently of Godot.
var _native: Object = null
var _keep: IxKeepAdapter = null
var _thread := Thread.new()
var _go := false
var _loop_count := 0
var _thread_count := 0
var _poll_count := 0
var _last_loop_ms := 0
var _view: Node = null
var _sense_count := 0
var _mesh_count := 0
var _axes_count := 0
var _tick_count := 0
var _prev: Dictionary = {}


func _ready() -> void:
	if not OS.has_feature("debug") or not FileAccess.file_exists("user://keep_probe"):
		queue_free()
		return
	if not Engine.has_singleton("IxMnn"):
		queue_free()
		return
	_native = Engine.get_singleton("IxMnn")
	_keep = KeepAdapter.new()
	if not _keep.open():
		queue_free()
		return
	_keep.beat.connect(_beat)
	_view = get_parent()
	if _view != null and _view.has_signal("replayed"):
		_view.connect("replayed", _replayed)
	_keep.start()
	_go = true
	_thread.start(_thread_loop)


func _notification(what: int) -> void:
	if _keep == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_keep.start()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_keep.stop()
		# After the view's own stop (deferred past every resume notification):
		# the service runs on screen again so axes has a native value.
		_keep.call_deferred("start")


func _process(_delta: float) -> void:
	var now: int = Clock.now_ms()
	if now - _last_loop_ms < 1000:
		return
	_last_loop_ms = now
	_loop_count += 1
	_log("loop", _loop_count, "main=true")
	_axes()


func _thread_loop() -> void:
	while _go:
		OS.delay_msec(1000)
		if not _go:
			break
		_thread_count += 1
		_log("thread", _thread_count, "main=false")
		_poll_count += 1
		var service_count: int = int(_native.keep_count())
		_log("poll", _poll_count, "service_count=%d main=false" % service_count)


func _beat(count: int) -> void:
	_log("signal", count, "main=%s" % str(Thread.is_main_thread()))
	if not MotionSeam.off_screen:
		return
	var driver: Variant = _view.get("driver") if _view != null else null
	var ticks: int = int(_view.get("off_ticks")) if _view != null and _view.get("off_ticks") != null else 0
	if ticks != _tick_count:
		_tick_count = ticks
		_log("tick", ticks, "clock_ms=%d" % (int(driver.last_ms) if driver != null else -1))
	var samples: Dictionary = MotionSeam.native_samples()
	var parts: PackedStringArray = PackedStringArray()
	for name in SENSORS:
		var s: Variant = samples.get(name)
		if not (s is Dictionary):
			parts.append("%s=absent" % name)
			continue
		var v := Vector3(float(s.get("x", 0.0)), float(s.get("y", 0.0)), float(s.get("z", 0.0)))
		var changed: bool = not _prev.has(name) or not (_prev[name] as Vector3).is_equal_approx(v)
		_prev[name] = v
		parts.append("%s=present:age=%d:changed=%d" % [name, int(s.get("age_ms", -1)), 1 if changed else 0])
	_sense_count += 1
	_log("sense", _sense_count, " ".join(parts))
	# Called with the value the view holds: the door changes nothing then.
	var radios: Variant = MeshPeerScript.keep_radios(bool(driver.kept)) if driver != null and bool(driver.kept) else null
	_mesh_count += 1
	_log("mesh", _mesh_count, String(radios) if radios != null else "radios=absent")


## (cu1) At each return: the catch-up's rows (n close to the seconds away),
## their first and last instants on the one clock, the widest gap between two
## rows (about 1000) and the mesh payloads handed over.
var _replay_count := 0
func _replayed(summary: Dictionary) -> void:
	_replay_count += 1
	_log("replay", _replay_count, "rows=%d first_ms=%d last_ms=%d gap_max_ms=%d mesh_in=%d clamped=%d" % [
		int(summary.get("rows", 0)), int(summary.get("first_ms", -1)), int(summary.get("last_ms", -1)),
		int(summary.get("gap_max_ms", 0)), int(summary.get("mesh_in", 0)), int(summary.get("clamped", 0))])


## On screen: the engine's value and the native one, per sensor, the largest
## component difference ("absent" when either is missing).
func _axes() -> void:
	if MotionSeam.off_screen:
		return
	var samples: Dictionary = MotionSeam.native_samples()
	var engine: Array = [MotionSeam.accelerometer(), MotionSeam.gyroscope(), MotionSeam.magnetometer(), MotionSeam.gravity()]
	var parts: PackedStringArray = PackedStringArray()
	for i in range(SENSORS.size()):
		var s: Variant = samples.get(SENSORS[i])
		var e: Variant = engine[i]
		if not (s is Dictionary) or not (e is Vector3) or (e as Vector3).is_zero_approx():
			parts.append("%s=absent" % SENSORS[i])
			continue
		var d: Vector3 = ((e as Vector3) - Vector3(float(s.get("x", 0.0)), float(s.get("y", 0.0)), float(s.get("z", 0.0)))).abs()
		parts.append("%s=%.4f" % [SENSORS[i], maxf(d.x, maxf(d.y, d.z))])
	_axes_count += 1
	_log("axes", _axes_count, " ".join(parts))


func _log(kind: String, count: int, detail: String) -> void:
	_native.keep_probe_log(kind, count, Clock.wall_now_ms(), detail)


func _exit_tree() -> void:
	_go = false
	if _thread.is_started():
		_thread.wait_to_finish()
	if _keep != null:
		_keep.stop()
		_keep.close()
