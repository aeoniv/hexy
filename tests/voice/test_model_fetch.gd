extends SceneTree

## ModelFetch against a user:// dir and an unreachable localhost port.

const MF := preload("res://scripts/logic/voice/model_fetch.gd")
const DIR := "user://test_model_fetch"

var _failures := 0


func _check(c: bool, msg: String) -> void:
	if c:
		print("PASS ", msg)
	else:
		_failures += 1
		print("FAIL ", msg)


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d != null:
		for f in d.get_files():
			d.remove(f)


func _write(key: String, n: int) -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var f := FileAccess.open(MF.path_of(key), FileAccess.WRITE)
	var b := PackedByteArray()
	b.resize(n)
	f.store_buffer(b)
	f.close()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	MF.dir_override = DIR
	# a second fake key so the queue can be pinned
	var models: Dictionary = MF.MODELS
	_wipe()
	_check(not MF.present("finder"), "present false on empty dir")
	_write("finder", int(models["finder"]["bytes"]))
	_check(MF.present("finder"), "present true at exact size")
	_write("finder", 10)
	_check(not MF.present("finder"), "present false at wrong size")

	# ensure on present key: no HTTPRequest
	_write("finder", int(models["finder"]["bytes"]))
	var mf := MF.new()
	root.add_child(mf)
	var got: Array = []
	mf.fetched.connect(func(k, ok, r): got.append([k, ok, r]))
	mf.ensure("finder")
	var has_http := false
	for c in mf.get_children():
		if c is HTTPRequest:
			has_http = true
	_check(got.size() == 1 and got[0][1] == true and got[0][2] == "present", "ensure present -> fetched(ok, present)")
	_check(not has_http, "no HTTPRequest child when present")

	# unreachable port
	_wipe()
	got.clear()
	mf.timeout_s = 3.0
	mf.url_override = {"finder": "http://127.0.0.1:1/x.tflite"}
	mf.ensure("finder")
	_check(mf.status("finder")["busy"], "status busy while fetching")
	# second ensure while busy does not double-queue
	mf.ensure("finder")
	var t0 := Time.get_ticks_msec()
	while got.is_empty() and Time.get_ticks_msec() - t0 < 20000:
		await process_frame
	_check(got.size() == 1 and got[0][1] == false and String(got[0][2]) != "", "unreachable -> fetched(false, %s)" % [got[0][2] if got.size() > 0 else "timeout"])
	_check(not FileAccess.file_exists(MF.path_of("finder") + ".part"), "no .part left behind")
	_check(not mf.status("finder")["busy"], "not busy after failure")

	# queue: two ensures of different keys run one at a time. Only one real
	# key exists, so pin the queue via _pump order on a second instance.
	got.clear()
	var mf2 := MF.new()
	root.add_child(mf2)
	mf2.timeout_s = 3.0
	mf2.url_override = {"finder": "http://127.0.0.1:1/x.tflite"}
	var seen: Array = []
	mf2.fetched.connect(func(k, ok, r): seen.append(k))
	mf2._queue.append("finder")
	mf2._queue.append("finder")
	mf2._pump()
	var http_count := 0
	for c in mf2.get_children():
		if c is HTTPRequest:
			http_count += 1
	_check(http_count == 1 and mf2._queue.size() == 1, "one download at a time, rest queued")
	t0 = Time.get_ticks_msec()
	while seen.size() < 2 and Time.get_ticks_msec() - t0 < 30000:
		await process_frame
	_check(seen.size() == 2, "queued item ran after the first")

	_wipe()
	print("DONE failures=%d" % _failures)
	quit(0 if _failures == 0 else 1)
