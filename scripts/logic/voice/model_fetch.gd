class_name ModelFetch
extends Node

## THE VOICE PACK'S DOWNLOAD (D40): the one size the gate picked (ModelStore),
## once, over any internet, mobile data too. It is Hexy's only use of the
## internet, and it runs ONLY when ensure() is called: nothing in this file, and
## nothing else in this build, calls it by itself (the OFFLINE RULE, the header
## of scripts/integration/hand_ins.gd, held by tests/voice/test_offline.gd).
##
## Ported from the first prototype's scripts/net/http_asset_fetch.gd (resume,
## restart on a 200 answer to a range request) and scripts/net/device_env.gd
## (free space with no plugin), driven by HTTPClient polled from _process so a
## chunk read is bounded and Hexy keeps hopping.
##
## WHAT IT DOES, in the order it does it
##   1. FREE SPACE FIRST. The bytes still missing (the files not yet full, less
##      what a .part already holds) plus ModelStore.STORAGE_HEADROOM are asked of
##      the phone before any request. Too little: failed "no_space", nothing
##      fetched. A phone that will not say (-1) is not refused: the write itself
##      reports a full disk.
##   2. EACH FILE goes to <name>.part. A file already full (its final name, the
##      exact size) is never fetched again.
##   3. A CUT DOWNLOAD RESUMES. A .part holding N bytes is asked for with
##      `Range: bytes=N-`; the server's 206 is appended. A server that answers
##      200 to a range request is sending the whole file again, so the file is
##      STARTED OVER (appending a 200 body to a .part is how a file gets the
##      right size, the wrong bytes and a download that never ends).
##   4. REDIRECTS ARE FOLLOWED (Hugging Face answers a file with a 302 to its
##      content network), the range going to the place it lands, never from
##      https to http.
##   5. THE SHA-256 IS CHECKED BEFORE THE RENAME, a slice a frame (Hexy keeps
##      hopping while a gigabyte is read). A wrong digest removes the file and
##      says so: failed "wrong_hash", status.file names it.
##   6. config.json, which the loader gates on, is the last file of a pack: when
##      it is there every file before it is verified.
##
## A pack whose file has no known size or digest is not fetched (failed
## "unchecked"): a file that cannot be checked before the rename is not renamed.
##
## NO CLOCK OF ITS OWN. step(dt) takes the seconds since the last step; the one
## clock is scripts/logic/senses/clock.gd and nothing here reads system time.
##
## PROGRESS is a plain value (status()): the state (absent, filling, full,
## failed and why), the file in hand, the bytes had and the bytes in all.

## The bytes had and in all, each time they move (the tier is the pack's key).
signal progress(tier: String, had: int, total: int)
## The pack's end: ok, or why not (the reason is the status's).
signal fetched(tier: String, ok: bool, reason: String)

const STATE_ABSENT := "absent"
const STATE_FILLING := "filling"
const STATE_FULL := "full"
const STATE_FAILED := "failed"

## status().stage while filling: bytes coming in, or the file being checked.
const STAGE_FETCH := "fetch"
const STAGE_CHECK := "check"

const PART := ".part"
## HTTPClient.read_chunk_size.
const CHUNK_BYTES := 131072
## At most this many chunk reads in one step: 2 MiB a frame at most.
const STEP_CHUNKS := 16
## Bytes hashed in one step.
const HASH_CHUNK := 2 * 1024 * 1024
## Seconds without a byte before the transfer is declared dead. A phone that
## walks out of range does not close the socket; it stops.
const STALL_S := 20.0
const MAX_REDIRECTS := 5

## The packs this fetcher knows, by tier (ModelStore.PACKS). The old finder
## models (efficientdet_lite2 and the wide finder) are gone: no rule finds
## objects. tests/integration/test_download_packs.gd still reads this table.
const MODELS := ModelStore.PACKS

## Tests point these elsewhere. "" = the real folder (ModelStore's).
var dir_override: String = ""
## tier -> pack, in ModelStore.PACKS's shape, in place of the real ones.
var packs_override: Dictionary = {}
## (dir: String) -> int free bytes; invalid = the phone's own answer (free_bytes).
var free_reader: Callable = Callable()

var _tier: String = ""
var _pack: Dictionary = {}
var _dir: String = ""
var _files: Array = []
var _i: int = -1
var _state: String = STATE_ABSENT
var _reason: String = ""
var _stage: String = ""
var _file: String = ""
var _total: int = 0
var _had_done: int = 0
var _got: int = 0
var _need: int = -1
var _free: int = -1
var _restarts: int = 0
var _last_had: int = -1

var _client: HTTPClient = null
var _out: FileAccess = null
var _url: String = ""
var _host: String = ""
var _path: String = ""
var _port: int = 443
var _tls: bool = true
var _offset: int = 0
var _redirects: int = 0
var _range_retried: bool = false
var _requested: bool = false
var _head: bool = false
var _since: float = 0.0

var _check: FileAccess = null
var _hash: HashingContext = null
var _check_left: int = 0


# -- THE CALLS ---------------------------------------------------------------

## Fetch the pack of `tier` (ModelStore.TIER_*): resume what is there, fetch
## what is not, check each file, rename. One download at a time: a call while
## one is filling does nothing. A finished pack is never fetched again (state
## full at once, reason "present", no request). Returns at once; the work is done
## by step() (from _process when this node is in the tree).
func ensure(tier: String) -> void:
	if _state == STATE_FILLING:
		return
	_reset()
	_tier = tier
	_pack = packs_override[tier] if packs_override.has(tier) else ModelStore.pack_for(tier)
	if _pack.is_empty():
		_fail("unknown_tier")
		return
	var root: String = dir_override if dir_override != "" else ModelStore.get_external_storage_dir()
	_dir = root.path_join(String(_pack.get("dir", "")))

	var remaining: int = 0
	for spec: Variant in _pack.get("files", []):
		var d: Dictionary = spec
		var fname: String = String(d.get("name", ""))
		var bytes: int = int(d.get("bytes", -1))
		var sha: String = String(d.get("sha256", "")).to_lower()
		if fname == "" or fname.contains("/") or fname.contains("\\") or fname.contains(".."):
			_file = fname
			_fail("unchecked")
			return
		if bytes <= 0 or sha.length() != 64 or not sha.is_valid_hex_number(false):
			_file = fname
			_fail("unchecked")
			return
		var path: String = _dir.path_join(fname)
		_files.append({"name": fname, "bytes": bytes, "sha256": sha, "path": path,
			"url": ModelStore.file_url(_pack, fname), "done": false})
		_total += bytes
	if _files.is_empty():
		_fail("unchecked")
		return
	for f: Variant in _files:
		var fd: Dictionary = f
		var bytes2: int = int(fd["bytes"])
		var path2: String = String(fd["path"])
		var final_len: int = _len_of(path2)
		if final_len == bytes2:
			fd["done"] = true
			_had_done += bytes2
			continue
		if final_len >= 0:
			_remove(path2)  # a wrong-sized file is not a finished one
		var part_len: int = _len_of(path2 + PART)
		if part_len > bytes2:
			_remove(path2 + PART)
			part_len = -1
		remaining += bytes2 - maxi(part_len, 0)

	if remaining == 0 and _files.all(func(x: Variant) -> bool: return bool((x as Dictionary)["done"])):
		_state = STATE_FULL
		_emit_progress()
		fetched.emit(_tier, true, "present")
		return

	var need: int = remaining + ModelStore.STORAGE_HEADROOM if remaining > 0 else 0
	var room: int = int(free_reader.call(_dir)) if free_reader.is_valid() else free_bytes()
	if room >= 0 and room < need:
		_need = need
		_free = room
		_fail("no_space")
		return
	if DirAccess.make_dir_recursive_absolute(_dir) != OK and not DirAccess.dir_exists_absolute(_dir):
		_fail("no_dir")
		return
	_state = STATE_FILLING
	_i = -1
	_next()


## The value a screen draws. {state, tier, file, files_done, file_count, had,
## total, stage, reason, need, free, restarts}. Before any ensure: absent, 0 of 0.
## `reason` is "" unless failed; `need` and `free` (bytes) are set when the
## reason is "no_space"; `restarts` counts files a server started over by
## answering 200 to a range request.
func status() -> Dictionary:
	var done: int = 0
	for f: Variant in _files:
		if bool((f as Dictionary)["done"]):
			done += 1
	return {
		"state": _state,
		"tier": _tier,
		"file": _file,
		"files_done": done,
		"file_count": _files.size(),
		"had": _had(),
		"total": _total,
		"stage": _stage,
		"reason": _reason,
		"need": _need,
		"free": _free,
		"restarts": _restarts,
	}


func is_busy() -> bool:
	return _state == STATE_FILLING


## Stop now. What is on disk stays (a .part resumes at the next ensure).
func cancel() -> void:
	if _state != STATE_FILLING:
		return
	_close_io()
	_state = STATE_ABSENT
	_stage = ""


func _process(dt: float) -> void:
	if _state == STATE_FILLING:
		step(dt)


## One slice of work: some bytes in, or some bytes checked. `dt` is the seconds
## since the last step (the stall timeout counts them). Called by _process; a
## test calls it by hand.
func step(dt: float) -> void:
	if _state != STATE_FILLING:
		return
	if _stage == STAGE_CHECK:
		_step_check()
	else:
		_step_fetch(dt)
	_emit_progress()


## What a pack is on disk, with nothing running: {state: full|absent, had,
## total, files_done, file_count}. Full only when every file is at its final
## name and exact size. For a cold start (08's words row before any download).
static func disk_state(pack: Dictionary, dir: String) -> Dictionary:
	var had: int = 0
	var total: int = 0
	var done: int = 0
	var files: Array = pack.get("files", [])
	for spec: Variant in files:
		var d: Dictionary = spec
		var bytes: int = int(d.get("bytes", 0))
		var path: String = dir.path_join(String(d.get("name", "")))
		total += bytes
		var n: int = _len_of(path)
		if n >= 0 and n == bytes:
			done += 1
			had += bytes
		else:
			had += mini(maxi(_len_of(path + PART), 0), bytes)
	return {
		"state": STATE_FULL if (done == files.size() and not files.is_empty()) else STATE_ABSENT,
		"had": had, "total": total, "files_done": done, "file_count": files.size(),
	}


## disk_state of a tier's real pack in the real folder.
static func tier_disk_state(tier: String) -> Dictionary:
	var pack: Dictionary = ModelStore.pack_for(tier)
	return disk_state(pack, ModelStore.get_external_storage_dir().path_join(String(pack.get("dir", ""))))


## Free bytes where the models land, with no plugin (device_env.gd of the first
## prototype): on Android the application context's own storage, by reflection;
## elsewhere the one door ModelStore has (df). -1 when nothing will say.
static func free_bytes() -> int:
	if OS.get_name() == "Android":
		return _android_free()
	return ModelStore.free_storage_bytes()


# -- THE WORK ----------------------------------------------------------------

func _reset() -> void:
	_close_io()
	_tier = ""
	_pack = {}
	_dir = ""
	_files = []
	_i = -1
	_state = STATE_ABSENT
	_reason = ""
	_stage = ""
	_file = ""
	_total = 0
	_had_done = 0
	_got = 0
	_need = -1
	_free = -1
	_restarts = 0
	_last_had = -1


## The next file not yet full, or the end.
func _next() -> void:
	_close_io()
	_i += 1
	while _i < _files.size() and bool((_files[_i] as Dictionary)["done"]):
		_i += 1
	if _i >= _files.size():
		_state = STATE_FULL
		_stage = ""
		_file = ""
		_emit_progress()
		fetched.emit(_tier, true, "ok")
		return
	var f: Dictionary = _files[_i]
	_file = String(f["name"])
	_got = maxi(_len_of(String(f["path"]) + PART), 0)
	_offset = _got
	_redirects = 0
	_range_retried = false
	if _got == int(f["bytes"]):
		_begin_check()  # everything is there, only the rename was missed
		return
	_stage = STAGE_FETCH
	_connect(String(f["url"]))


func _connect(url: String) -> void:
	_close_client()
	_url = url
	if not _split(url):
		_fail("bad_url")
		return
	_client = HTTPClient.new()
	_client.read_chunk_size = CHUNK_BYTES
	var err: int = _client.connect_to_host(_host, _port, TLSOptions.client() if _tls else null)
	if err != OK:
		_fail("transport")
		return
	_requested = false
	_head = false
	_since = 0.0


## http(s) URL -> host, port, path (the query stays on the path).
func _split(url: String) -> bool:
	var rest: String = ""
	if url.begins_with("https://"):
		rest = url.substr(8)
		_tls = true
		_port = 443
	elif url.begins_with("http://"):
		rest = url.substr(7)
		_tls = false
		_port = 80
	else:
		return false
	var slash: int = rest.find("/")
	var authority: String = rest if slash == -1 else rest.substr(0, slash)
	_path = "/" if slash == -1 else rest.substr(slash)
	if authority.is_empty():
		return false
	var colon: int = authority.rfind(":")
	if colon > 0:
		_port = int(authority.substr(colon + 1))
		authority = authority.substr(0, colon)
	_host = authority
	return not _host.is_empty()


func _step_fetch(dt: float) -> void:
	if _client == null:
		return
	if _client.poll() != OK:
		_broke()
		return
	match _client.get_status():
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_REQUESTING:
			_tick(dt)
		HTTPClient.STATUS_CONNECTED:
			if not _requested:
				_send()
			else:
				# connected with a request answered: the response is over
				if not _head:
					_read_head()
				if _head and _state == STATE_FILLING:
					_body_ended()
		HTTPClient.STATUS_BODY:
			_read_body(dt)
		_:
			_broke()


## The connection is gone or broken. After the head that is the body's end (all
## there goes to the check, less is a cut: the .part stays and the next ensure
## resumes it); before it, a request that failed.
func _broke() -> void:
	if _requested and _head:
		_body_ended()
	else:
		_fail("transport")


func _send() -> void:
	_requested = true
	var headers: PackedStringArray = PackedStringArray([
		"User-Agent: hexy", "Accept: */*", "Accept-Encoding: identity"])
	if _offset > 0:
		headers.append("Range: bytes=%d-" % _offset)
	if _client.request(HTTPClient.METHOD_GET, _path, headers) != OK:
		_fail("transport")


func _tick(dt: float) -> void:
	_since += dt
	if _since > STALL_S:
		_fail("stalled")


## The status line and lengths, once. Sets _head when the body may be taken;
## otherwise it has already followed, restarted or failed.
func _read_head() -> void:
	if _head or not _client.has_response():
		return
	var code: int = _client.get_response_code()
	var h: Dictionary = {}
	var raw: Dictionary = _client.get_response_headers_as_dictionary()
	for k: Variant in raw:
		h[String(k).to_lower()] = String(raw[k])
	if code == 301 or code == 302 or code == 303 or code == 307 or code == 308:
		_redirect(String(h.get("location", "")))
		return
	var f: Dictionary = _files[_i]
	var part: String = String(f["path"]) + PART
	if code == 416 and _offset > 0 and not _range_retried:
		# the .part claims more than the server has: start the file over once
		_range_retried = true
		_restarts += 1
		_remove(part)
		_offset = 0
		_got = 0
		_connect(_url)
		return
	if code != 200 and code != 206:
		_fail("http_%d" % code)
		return
	var total: int = -1
	var start: int = 0
	if code == 206:
		start = _offset
		var cr: String = String(h.get("content-range", "")).strip_edges()
		if cr.begins_with("bytes "):
			var spec: String = cr.substr(6)
			var slash: int = spec.find("/")
			if slash > 0:
				start = int(spec.substr(0, slash).get_slice("-", 0))
				var t: String = spec.substr(slash + 1)
				if t != "*" and t.is_valid_int():
					total = t.to_int()
		elif h.has("content-length") and String(h["content-length"]).is_valid_int():
			total = _offset + String(h["content-length"]).to_int()
		if start != _offset:
			_fail("bad_range")
			return
	elif h.has("content-length") and String(h["content-length"]).is_valid_int():
		total = String(h["content-length"]).to_int()
	if total >= 0 and total != int(f["bytes"]):
		_remove(part)  # the server's file is not the one this table names
		_got = 0
		_fail("size_mismatch")
		return
	if code == 200 and _offset > 0:
		# the server ignored the range: it is sending the whole file again
		_restarts += 1
		_offset = 0
		_got = 0
	if _offset > 0:
		_out = FileAccess.open(part, FileAccess.READ_WRITE)
		if _out != null:
			_out.seek(_offset)
	else:
		_out = FileAccess.open(part, FileAccess.WRITE)
	if _out == null:
		_fail("write_error")
		return
	_head = true


func _redirect(location: String) -> void:
	_redirects += 1
	if _redirects > MAX_REDIRECTS:
		_fail("redirects")
		return
	var target: String = _resolve(location)
	if target == "" or (_tls and target.begins_with("http://")):
		_fail("bad_redirect")
		return
	_connect(target)


## A Location header as an absolute URL, from the address just asked.
func _resolve(location: String) -> String:
	var l: String = location.strip_edges()
	if l == "":
		return ""
	if l.begins_with("http://") or l.begins_with("https://"):
		return l
	var origin: String = ("https://" if _tls else "http://") + _host
	if _port != (443 if _tls else 80):
		origin += ":%d" % _port
	if l.begins_with("/"):
		return origin + l
	var base: String = _path.get_slice("?", 0)
	var cut: int = base.rfind("/")
	return origin + (base.substr(0, cut + 1) if cut >= 0 else "/") + l


func _read_body(dt: float) -> void:
	if not _head:
		_read_head()
		if not _head or _state != STATE_FILLING:
			if _state == STATE_FILLING:
				_tick(dt)
			return
	var f: Dictionary = _files[_i]
	var want: int = int(f["bytes"])
	var moved: bool = false
	for n: int in range(STEP_CHUNKS):
		var chunk: PackedByteArray = _client.read_response_body_chunk()
		if chunk.size() > 0:
			if _got + chunk.size() > want:
				_close_io()  # the handle first: a file that is open cannot be removed
				_remove(String(f["path"]) + PART)
				_got = 0
				_fail("too_long")
				return
			_out.store_buffer(chunk)
			if _out.get_error() != OK:
				_fail("write_error")
				return
			_got += chunk.size()
			moved = true
		if _client.get_status() != HTTPClient.STATUS_BODY:
			break
		if chunk.is_empty():
			break
		_client.poll()
	if moved:
		_since = 0.0
	else:
		_tick(dt)
	if _state != STATE_FILLING:
		return
	if _client.get_status() != HTTPClient.STATUS_BODY:
		_body_ended()


## The body is over: all there goes to the check, less is a cut download (the
## .part stays, the next ensure resumes it).
func _body_ended() -> void:
	var f: Dictionary = _files[_i]
	if _out != null:
		_out.close()
		_out = null
	if _got == int(f["bytes"]):
		_begin_check()
	else:
		_fail("cut")


func _begin_check() -> void:
	var f: Dictionary = _files[_i]
	_close_client()
	_stage = STAGE_CHECK
	_check = FileAccess.open(String(f["path"]) + PART, FileAccess.READ)
	if _check == null:
		_fail("read_error")
		return
	_check_left = int(f["bytes"])
	_hash = HashingContext.new()
	_hash.start(HashingContext.HASH_SHA256)


func _step_check() -> void:
	var f: Dictionary = _files[_i]
	var n: int = mini(HASH_CHUNK, _check_left)
	var buf: PackedByteArray = _check.get_buffer(n)
	if buf.size() != n:
		_fail("read_error")
		return
	_hash.update(buf)
	_check_left -= n
	if _check_left > 0:
		return
	_check.close()
	_check = null
	var digest: String = _hash.finish().hex_encode()
	_hash = null
	var part: String = String(f["path"]) + PART
	if digest != String(f["sha256"]):
		_remove(part)
		_got = 0
		_fail("wrong_hash")
		return
	var final_path: String = String(f["path"])
	if FileAccess.file_exists(final_path):
		_remove(final_path)
	if DirAccess.rename_absolute(part, final_path) != OK:
		_fail("rename_failed")
		return
	f["done"] = true
	_had_done += int(f["bytes"])
	_got = 0
	_next()


func _fail(reason: String) -> void:
	_close_io()
	_state = STATE_FAILED
	_stage = ""
	_reason = reason
	_emit_progress()
	fetched.emit(_tier, false, reason)


func _close_client() -> void:
	if _client != null:
		_client.close()
		_client = null


func _close_io() -> void:
	_close_client()
	if _out != null:
		_out.close()
		_out = null
	if _check != null:
		_check.close()
		_check = null
	_hash = null


func _had() -> int:
	if _state == STATE_FULL:
		return _total
	return _had_done + _got


func _emit_progress() -> void:
	var h: int = _had()
	if h != _last_had:
		_last_had = h
		progress.emit(_tier, h, _total)


static func _remove(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


## Length of a file in bytes, -1 when there is no such file.
static func _len_of(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var n: int = f.get_length()
	f.close()
	return n


# -- FREE SPACE ON ANDROID, WITH NO PLUGIN (device_env.gd) --------------------
##
## The application's own storage, asked of Android through JavaClassWrapper (no
## new IxMnn method: that means rebuilding an AAR to learn one integer). Two
## traps the prototype met on a phone, kept here: `new java.io.File(path)` does
## not work (a JavaClass cannot be constructed; the error aborts and reads as
## ZERO BYTES FREE), and getExternalFilesDir(null) cannot be called (Nil does
## not marshal to a String), so getFilesDir() is asked: /data and
## /storage/emulated/0 are one partition on every phone without an SD card.
## getUsableSpace, not getFreeSpace (the latter counts blocks reserved for root).
## Any hop missing: -1, "I do not know", never "full".

static var _app: Object = null
static var _app_tried: bool = false


static func _application() -> Object:
	if _app_tried:
		return _app
	_app_tried = true
	if OS.get_name() != "Android":
		return null
	var thread_class: Object = JavaClassWrapper.wrap("android.app.ActivityThread")
	if thread_class == null:
		push_warning("ModelFetch: no android.app.ActivityThread: free space reads as unknown")
		return null
	_app = thread_class.currentApplication()
	if _app == null:
		push_warning("ModelFetch: ActivityThread.currentApplication() was null")
	return _app


static func _android_free() -> int:
	var app: Object = _application()
	if app == null:
		return -1
	var dir: Object = app.getFilesDir()
	if dir == null:
		return -1
	var n: int = int(dir.getUsableSpace())
	return n if n > 0 else -1
