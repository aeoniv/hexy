class_name ModelFetch
extends Node

## On-device downloader for model files the APK does not carry. One download
## at a time, the rest queue. One attempt per ensure(); the caller retries.
## Files land in ModelStore.get_external_storage_dir()/models, the same dir
## IxFinder.kt reads (getExternalFilesDir(null)/models).

signal fetched(key: String, ok: bool, reason: String)
signal progress(key: String, got_bytes: int, total_bytes: int)

const MODELS := {
	"finder": {"file": "efficientdet_lite2.tflite", "bytes": 7515971,
		"url": "https://storage.googleapis.com/mediapipe-models/object_detector/efficientdet_lite2/int8/1/efficientdet_lite2.tflite",
		"addon": "hexy_things"},
	# N11 Step 2b: the wide finder (D-FINE-S, Objects365, 365 classes) for the
	# ixmnn `find` lane. Lazy: ensure_all() skips it on first launch (22 MB);
	# only the DOORS sheet [fetch wide] or a setting asks for it.
	"finder_wide": {"file": "dfine_s_o365.mnn", "bytes": 21868392,
		"url": "https://huggingface.co/Aeonicc/hexy-models/resolve/main/dfine_s_o365.mnn",
		"addon": "hexy_things", "lazy": true},
	"finder_wide_labels": {"file": "labels_o365.txt", "bytes": 3255,
		"url": "https://huggingface.co/Aeonicc/hexy-models/resolve/main/labels.txt",
		"addon": "hexy_things", "lazy": true},
}

## Tests point this at user://... ; "" = the real dir.
static var dir_override: String = ""
## key -> url, for tests (unreachable host etc.).
var url_override: Dictionary = {}
## HTTPRequest.timeout (s). A refused connect can hang on Windows; this ends it.
var timeout_s: float = 180.0

var _queue: Array[String] = []
var _busy_key: String = ""
var _http: HTTPRequest = null
var _reason: Dictionary = {}
var _got: Dictionary = {}


static func dir() -> String:
	if dir_override != "":
		return dir_override
	return ModelStore.get_external_storage_dir().path_join("models")


static func path_of(key: String) -> String:
	if not MODELS.has(key):
		return ""
	return dir().path_join(String(MODELS[key]["file"]))


static func present(key: String) -> bool:
	var p := path_of(key)
	if p == "" or not FileAccess.file_exists(p):
		return false
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return false
	var n := f.get_length()
	f.close()
	return n == int(MODELS[key]["bytes"])


func ensure(key: String) -> void:
	if not MODELS.has(key):
		fetched.emit(key, false, "unknown_key")
		return
	if present(key):
		_reason[key] = "present"
		fetched.emit(key, true, "present")
		return
	if key == _busy_key or _queue.has(key):
		return
	_queue.append(key)
	_pump()


func ensure_all() -> void:
	for k in MODELS:
		if not bool(MODELS[k].get("lazy", false)):
			ensure(k)


func status(key: String) -> Dictionary:
	return {
		"present": present(key),
		"busy": key == _busy_key,
		"bytes": int(MODELS.get(key, {}).get("bytes", 0)),
		"got": int(_got.get(key, 0)),
		"reason": String(_reason.get(key, "")),
	}


func is_busy() -> bool:
	return _busy_key != ""


func _pump() -> void:
	if _busy_key != "" or _queue.is_empty():
		return
	var key: String = _queue.pop_front()
	DirAccess.make_dir_recursive_absolute(dir())
	var part := path_of(key) + ".part"
	if FileAccess.file_exists(part):
		DirAccess.remove_absolute(part)
	_busy_key = key
	_got[key] = 0
	_http = HTTPRequest.new()
	_http.use_threads = true
	_http.timeout = timeout_s
	_http.download_file = part
	add_child(_http)
	_http.request_completed.connect(_on_done.bind(key, part))
	var url: String = url_override.get(key, MODELS[key]["url"])
	var err := _http.request(url)
	if err != OK:
		_finish(key, part, false, "request_error_%d" % err)


func _process(_dt: float) -> void:
	if _busy_key == "" or _http == null:
		return
	var got := _http.get_downloaded_bytes()
	if got != int(_got.get(_busy_key, 0)):
		_got[_busy_key] = got
		progress.emit(_busy_key, got, int(MODELS[_busy_key]["bytes"]))


func _on_done(result: int, code: int, _headers: PackedStringArray, _body: PackedByteArray, key: String, part: String) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_finish(key, part, false, "result_%d" % result)
	elif code != 200:
		_finish(key, part, false, "http_%d" % code)
	else:
		var n := 0
		var f := FileAccess.open(part, FileAccess.READ)
		if f != null:
			n = f.get_length()
			f.close()
		if n != int(MODELS[key]["bytes"]):
			_finish(key, part, false, "size_%d" % n)
		else:
			var final := path_of(key)
			if FileAccess.file_exists(final):
				DirAccess.remove_absolute(final)
			var err := DirAccess.rename_absolute(part, final)
			_finish(key, part, err == OK, "ok" if err == OK else "rename_%d" % err)


func _finish(key: String, part: String, ok: bool, reason: String) -> void:
	if not ok and FileAccess.file_exists(part):
		DirAccess.remove_absolute(part)
	if _http != null:
		_http.queue_free()
		_http = null
	_busy_key = ""
	_reason[key] = reason
	fetched.emit(key, ok, reason)
	_pump.call_deferred()
