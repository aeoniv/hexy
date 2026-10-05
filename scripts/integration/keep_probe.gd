extends Node

const KeepAdapter = preload("res://scripts/logic/senses/adapters/ixkeep_adapter.gd")
## One file-gated debug probe. Only the service continues independently of Godot.
var _native: Object = null
var _keep: IxKeepAdapter = null
var _thread := Thread.new()
var _go := false
var _loop_count := 0
var _thread_count := 0
var _poll_count := 0
var _last_loop_ms := 0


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
	_go = true
	_thread.start(_thread_loop)


func _notification(what: int) -> void:
	if _keep == null:
		return
	if what == NOTIFICATION_APPLICATION_PAUSED:
		_keep.start()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		_keep.stop()


func _process(_delta: float) -> void:
	var now: int = Clock.now_ms()
	if now - _last_loop_ms < 1000:
		return
	_last_loop_ms = now
	_loop_count += 1
	_log("loop", _loop_count, "main=true")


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


func _log(kind: String, count: int, detail: String) -> void:
	_native.keep_probe_log(kind, count, Clock.wall_now_ms(), detail)


func _exit_tree() -> void:
	_go = false
	if _thread.is_started():
		_thread.wait_to_finish()
	if _keep != null:
		_keep.stop()
		_keep.close()
