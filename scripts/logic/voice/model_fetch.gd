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
##   2. EACH FILE goes to <name>.part. A file is FINISHED only if this fetcher
##      verified it: after the check and the rename it writes <name>.sha256
##      beside it, holding the digest verified. A final file whose sidecar holds
##      the table's digest is never fetched and never hashed again. One with no
##      sidecar (put there by hand, or damaged) is hashed once: right, it gets
##      its sidecar; wrong, it is removed and fetched again.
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
## A file name that could leave the pack's folder (a separator, "..", a colon) is
## refused before anything is touched (failed "bad_name").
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
## The sidecar beside a finished file: the SHA-256 this fetcher verified it by.
const SIDE := ".sha256"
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

## The voice packs this fetcher knows, by tier (ModelStore.PACKS).
## tests/integration/test_download_packs.gd still reads this table. (pv2) The
## body plugin's finder model is a pack of its own, ModelStore.BODY_PACKS
## (ensure(ModelStore.TIER_FINDER)): ensure() reads any pack through
## ModelStore.pack_for. The wide finder (ixmnn's D-FINE) stays out.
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
var _hashed: int = 0
var _dropped: Array = []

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
var _check_is_final: bool = false
var _hash: HashingContext = null
var _check_left: int = 0


# -- THE CALLS ---------------------------------------------------------------

## Fetch the pack of `tier` (ModelStore.TIER_*): resume what is there, fetch
## what is not, check each file, rename. One download at a time: a call while
## one is filling does nothing. Returns at once; the work is done by step()
## (from _process when this node is in the tree).
##
## WHAT COUNTS AS FINISHED. A file at its final name is finished only if THIS
## fetcher verified it: its sidecar (<name>.sha256, written after the check and
## the rename) holds the table's digest. Then there is no request and no hashing.
## A final file of the right size with no sidecar, or another digest (put there
## by hand, or damaged), is hashed once, here, a slice a frame: right, and it gets
## its sidecar; wrong, and it is removed with its sidecar and fetched again (the
## status lists it in `dropped`). A final file of another size is removed the
## same way. A pack whose files are all finished is full at once (reason
## "present", no request).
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

	for spec: Variant in _pack.get("files", []):
		var d: Dictionary = spec
		var fname: String = String(d.get("name", ""))
		var bytes: int = int(d.get("bytes", -1))
		var sha: String = String(d.get("sha256", "")).to_lower()
		if not _safe_name(fname):
			_file = fname  # a name that could leave the pack's folder: nothing is touched
			_fail("bad_name")
			return
		if bytes <= 0 or sha.length() != 64 or not sha.is_valid_hex_number(false):
			_file = fname
			_fail("unchecked")
			return
		var path: String = _dir.path_join(fname)
		_files.append({"name": fname, "bytes": bytes, "sha256": sha, "path": path,
			"url": ModelStore.file_url(_pack, fname), "done": false, "verify": false})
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
			if _sidecar_digest(path2) == String(fd["sha256"]):
				fd["done"] = true  # verified by this fetcher: not hashed, not asked for
				_had_done += bytes2
			else:
				fd["verify"] = true  # right size, nobody here has checked it: hashed once
			continue
		if final_len >= 0:
			_remove(path2)  # a wrong-sized file is not a finished one
			_dropped.append({"file": String(fd["name"]), "why": "wrong_size"})
		_remove(path2 + SIDE)  # a sidecar with no file (or for a removed one) says nothing
		var part_len: int = _len_of(path2 + PART)
		if part_len > bytes2:
			_remove(path2 + PART)  # longer than the file can be: start again
			_dropped.append({"file": String(fd["name"]), "why": "part_too_long"})

	if _files.all(func(x: Variant) -> bool: return bool((x as Dictionary)["done"])):
		_state = STATE_FULL
		_emit_progress()
		ModelStore.forget_model_check()
		fetched.emit(_tier, true, "present")
		return
	if _room_short():
		return
	if DirAccess.make_dir_recursive_absolute(_dir) != OK and not DirAccess.dir_exists_absolute(_dir):
		_fail("no_dir")
		return
	_state = STATE_FILLING
	_i = -1
	_next()


## The value a screen draws. {state, tier, file, files_done, file_count, had,
## total, stage, reason, need, free, restarts, hashed, dropped}. Before any
## ensure: absent, 0 of 0. `reason` is "" unless failed; `need` and `free` (bytes)
## are set when the reason is "no_space"; `restarts` counts files a server started
## over by answering 200 to a range request; `hashed` is the bytes read through
## SHA-256 in this ensure (0 for a pack whose files all carry their sidecar);
## `dropped` lists [{file, why}] for what was found wrong on disk and removed:
## "wrong_hash" (a final file of the right size and the wrong content),
## "wrong_size", "part_too_long".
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
		"hashed": _hashed,
		"dropped": _dropped.duplicate(true),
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
## total, files_done, file_count, unverified}. For a cold start (08's words row
## before any download). It reads sidecars and sizes ONLY and never hashes: a file
## is done when it is at its final name, of the exact size, and its sidecar holds
## the table's digest. A file of the right size with no sidecar (or another
## digest) is `unverified`: not yet checked by this fetcher, so never full (the
## next ensure hashes it once). `had` counts verified files and the bytes of
## .part files.
static func disk_state(pack: Dictionary, dir: String) -> Dictionary:
	var had: int = 0
	var total: int = 0
	var done: int = 0
	var unverified: int = 0
	var files: Array = pack.get("files", [])
	for spec: Variant in files:
		var d: Dictionary = spec
		var bytes: int = int(d.get("bytes", 0))
		var path: String = dir.path_join(String(d.get("name", "")))
		total += bytes
		var n: int = _len_of(path)
		if n >= 0 and n == bytes and _sidecar_digest(path) == String(d.get("sha256", "")).to_lower() and bytes > 0:
			done += 1
			had += bytes
		else:
			if n >= 0 and n == bytes:
				unverified += 1
			had += mini(maxi(_len_of(path + PART), 0), bytes)
	return {
		"state": STATE_FULL if (done == files.size() and not files.is_empty()) else STATE_ABSENT,
		"had": had, "total": total, "files_done": done, "file_count": files.size(),
		"unverified": unverified,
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
	_hashed = 0
	_dropped = []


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
		ModelStore.forget_model_check()  # the pack is on disk now: the next ask probes again
		fetched.emit(_tier, true, "ok")
		return
	_begin_file(_files[_i])


## Start the file at _i: check it where it stands if it is there and unchecked,
## check its .part if that already holds all of it, else fetch (resuming).
func _begin_file(f: Dictionary) -> void:
	_file = String(f["name"])
	_got = 0
	if bool(f["verify"]):
		_begin_check(String(f["path"]), true)
		return
	_got = maxi(_len_of(String(f["path"]) + PART), 0)
	_offset = _got
	_redirects = 0
	_range_retried = false
	if _got == int(f["bytes"]):
		_begin_check(String(f["path"]) + PART, false)  # everything is there, only the rename was missed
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
		_begin_check(String(f["path"]) + PART, false)
	else:
		_fail("cut")


## Hash `path` a slice a frame: the .part that was just filled (then renamed), or a
## final file nobody here has checked (then kept or removed).
func _begin_check(path: String, is_final: bool) -> void:
	var f: Dictionary = _files[_i]
	_close_client()
	_stage = STAGE_CHECK
	_check_is_final = is_final
	_check = FileAccess.open(path, FileAccess.READ)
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
	_hashed += n
	_check_left -= n
	if _check_left > 0:
		return
	_check.close()
	_check = null
	var digest: String = _hash.finish().hex_encode()
	_hash = null
	var final_path: String = String(f["path"])
	var part: String = final_path + PART
	if digest != String(f["sha256"]):
		if _check_is_final:
			# a finished-looking file that is not the file: removed with its sidecar,
			# and fetched again (the status says so in `dropped`)
			_remove(final_path)
			_remove(final_path + SIDE)
			_dropped.append({"file": String(f["name"]), "why": "wrong_hash"})
			f["verify"] = false
			if _room_short():
				return
			_begin_file(f)
			return
		_remove(part)
		_got = 0
		_fail("wrong_hash")
		return
	if not _check_is_final:
		_remove(final_path)
		if DirAccess.rename_absolute(part, final_path) != OK:
			_fail("rename_failed")
			return
	if not _write_sidecar(final_path, digest):
		_fail("write_error")  # the file is right and stays; the next ensure checks it again
		return
	f["done"] = true
	f["verify"] = false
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


## The digest in the sidecar of a final file, lowercase; "" when there is none or
## it is not a SHA-256 (a torn write reads as no sidecar: the file is checked again).
static func _sidecar_digest(path: String) -> String:
	if not FileAccess.file_exists(path + SIDE):
		return ""
	var t: String = FileAccess.get_file_as_string(path + SIDE).strip_edges().to_lower()
	if t.length() == 64 and t.is_valid_hex_number(false):
		return t
	return ""


static func _write_sidecar(path: String, digest: String) -> bool:
	var f: FileAccess = FileAccess.open(path + SIDE, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(digest + "\n")
	var err: int = f.get_error()
	f.close()
	return err == OK


## A file name that stays inside the pack's folder: not empty, not "." or "..",
## no separator, no drive colon, nothing that would turn the address into a query.
static func _safe_name(n: String) -> bool:
	if n == "" or n == "." or n == "..":
		return false
	for bad: String in ["/", "\\", ":", "..", "?", "#", "%"]:
		if n.contains(bad):
			return false
	return true


## The bytes still to come: every file not done and not waiting for a check, less
## what its .part already holds.
func _missing_bytes() -> int:
	var missing: int = 0
	for f: Variant in _files:
		var d: Dictionary = f
		if bool(d["done"]) or bool(d["verify"]):
			continue
		missing += int(d["bytes"]) - mini(maxi(_len_of(String(d["path"]) + PART), 0), int(d["bytes"]))
	return missing


## Is there too little room for the bytes still to come (plus the headroom)? If so
## the fetch has failed "no_space" with `need` and `free` set, and nothing more is
## asked for. A phone that will not say (-1) is not refused.
func _room_short() -> bool:
	var missing: int = _missing_bytes()
	var need: int = missing + ModelStore.STORAGE_HEADROOM if missing > 0 else 0
	var room: int = int(free_reader.call(_dir)) if free_reader.is_valid() else free_bytes()
	if room >= 0 and room < need:
		_need = need
		_free = room
		_fail("no_space")
		return true
	return false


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
