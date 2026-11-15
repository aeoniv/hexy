extends RefCounted
## (port batch 2) CAM_DECK'S PULL ROAD OVER THE PORT'S P2P MESH.
##
## In ix64-hexy the pull road is a tiny HTTP server on the LAN (cam_deck.gd
## `_serve` / `_on_wants_fetch`, CamHaul.PORT): the phone that armed the rig GETs
## `/take/<sid>/<device>.<ext>` from each phone's private Wi-Fi address. The port's
## standing rule is that phones link directly (Nearby), never through a router, so
## this is the same request and the same answer carried over the mesh fabric instead:
##   cam_pull  {to, sid, device, ext, i}       the collector asks piece i of one file
##   cam_piece {to, sid, device, ext, i, n, size, b}   the source answers it (b = base64)
## Addressed by fabric id inside the body (the fabric broadcasts; only `to` acts),
## one hop (ttl 1), a window of WINDOW pieces in flight. The address a phone reports
## in its cam_done (`host`) is its fabric id; CamHaul's url and `serve_of` are kept as
## they are, so the request is still validated by the original's own parser.
## Nothing here chooses what is served: cam_deck's `serve_path` answers the one path
## it wrote for the sid, exactly as its `_answer` built it from what it wrote.

const KIND_PULL := "cam_pull"
const KIND_PIECE := "cam_piece"
## Raw bytes a piece carries (base64 makes it ~16 KB, inside the fabric's envelope).
const PIECE_BYTES := 12000
const WINDOW := 4
## No piece for this long and the fetch is failed (CamHaul retries it, RETRIES).
const STALL_MS := 6000
const TTL := 1
## (owner 2026-11-14, Fold build: "take_swap 0 files went and 2 would not") THE FASTER PHONE
## ASKED BEFORE THE SLOWER ONE HAD ITS TAKE. Each phone begins its haul as soon as its OWN take
## is in the moment's folder; the Fold's was in ~2 s before the A22's (the A22's camera opened
## 1.9 s late), so the A22 had nothing under that key yet and answered "no such file" (i = -1),
## which CamHaul counts as fatal and never retries: both files lost on the Fold, while the A22,
## asking later, got the Fold's. A source that does not hold a file YET answers i = NOT_YET;
## the collector asks again every NOT_YET_RETRY_MS, for NOT_YET_MS at most (then a plain,
## retryable failure). Only an old source's i = -1 stays fatal.
const NOT_YET := -2
const NOT_YET_RETRY_MS := 700
const NOT_YET_MS := 30000

## func(kind, body, ttl): the port mesh's emit_event.
var wants_send: Callable = Callable()
## func() -> String: this phone's fabric id.
var my_id: Callable = Callable()
## func(sid, device, ext) -> String: the local file to serve, or "" (cam_deck).
var serve_path: Callable = Callable()

## into_path -> {host, sid, device, ext, n, size, got: {i: bytes}, asked, next, last_ms, done: Callable}
var _fetching: Dictionary = {}
## (one tap per feature) "sid|ext" -> local path: a native shot's own take, served on the same
## road (net_shell.haul_moment), looked up before serve_path.
var extra_serve: Dictionary = {}
## path -> bytes, while serving
var _cache: Dictionary = {}
var _now_ms: int = 0


func _me() -> String:
	return String(my_id.call()) if my_id.is_valid() else ""


func _send(kind: String, body: Dictionary) -> void:
	if wants_send.is_valid():
		wants_send.call(kind, body, TTL)


## Pull one file from `host` (a fabric id) into `into_path`; `done(ok, fatal)` once.
func fetch(host: String, sid: String, device: String, ext: String, into_path: String, done: Callable) -> void:
	if host == "" or sid == "":
		done.call(false, true)
		return
	_fetching[into_path] = {"host": host, "sid": sid, "device": device, "ext": ext, "n": -1, "size": -1,
		"got": {}, "asked": {}, "next": 0, "last_ms": _now_ms, "done": done, "since_ms": _now_ms, "wait_until": -1}
	_ask(into_path)


func _ask(into_path: String) -> void:
	var f: Dictionary = _fetching[into_path]
	var limit: int = int(f["n"]) if int(f["n"]) >= 0 else 1
	while (f["asked"] as Dictionary).size() < WINDOW and int(f["next"]) < limit:
		var i: int = int(f["next"])
		f["next"] = i + 1
		(f["asked"] as Dictionary)[i] = true
		_send(KIND_PULL, {"to": String(f["host"]), "sid": String(f["sid"]), "device": String(f["device"]),
			"ext": String(f["ext"]), "i": i})


func on_event(src: String, kind: String, body: Dictionary) -> void:
	if String(body.get("to", "")) != _me():
		return
	if kind == KIND_PULL:
		_serve_piece(src, body)
	elif kind == KIND_PIECE:
		_take_piece(src, body)


func _serve_piece(src: String, body: Dictionary) -> void:
	var sid := String(body.get("sid", ""))
	var device := String(body.get("device", ""))
	var ext := String(body.get("ext", ""))
	var path: String = String(extra_serve.get(sid + "|" + ext, ""))
	if path == "":
		path = String(serve_path.call(sid, device, ext)) if serve_path.is_valid() else ""
	if path == "" or not FileAccess.file_exists(path):
		_send(KIND_PIECE, {"to": src, "sid": sid, "device": device, "ext": ext, "i": NOT_YET, "n": 0, "size": 0, "b": ""})
		return
	if not _cache.has(path):
		_cache[path] = FileAccess.get_file_as_bytes(path)
	var bytes: PackedByteArray = _cache[path]
	var n: int = maxi(1, int(ceil(float(bytes.size()) / float(PIECE_BYTES))))
	var i := int(body.get("i", 0))
	if i < 0 or i >= n:
		return
	var piece := bytes.slice(i * PIECE_BYTES, mini(bytes.size(), (i + 1) * PIECE_BYTES))
	_send(KIND_PIECE, {"to": src, "sid": sid, "device": device, "ext": ext, "i": i, "n": n,
		"size": bytes.size(), "b": Marshalls.raw_to_base64(piece)})


func _take_piece(src: String, body: Dictionary) -> void:
	for into_path: String in _fetching.keys():
		var f: Dictionary = _fetching[into_path]
		if String(f["host"]) != src or String(f["sid"]) != String(body.get("sid", "")) \
				or String(f["device"]) != String(body.get("device", "")) or String(f["ext"]) != String(body.get("ext", "")):
			continue
		var i := int(body.get("i", -1))
		if i == NOT_YET:
			if _now_ms - int(f["since_ms"]) >= NOT_YET_MS:
				_end(into_path, false, false)
			else:
				f["asked"] = {}
				f["next"] = 0
				f["last_ms"] = _now_ms
				f["wait_until"] = _now_ms + NOT_YET_RETRY_MS
			return
		if i < 0:
			_end(into_path, false, true)  # the source has no such file: fatal, as a 404
			return
		f["n"] = int(body.get("n", 0))
		f["size"] = int(body.get("size", 0))
		(f["asked"] as Dictionary).erase(i)
		(f["got"] as Dictionary)[i] = Marshalls.base64_to_raw(String(body.get("b", "")))
		f["last_ms"] = _now_ms
		if (f["got"] as Dictionary).size() >= int(f["n"]):
			var out := PackedByteArray()
			for k in int(f["n"]):
				out.append_array((f["got"] as Dictionary)[k])
			var ok := out.size() == int(f["size"])
			if ok:
				DirAccess.make_dir_recursive_absolute(into_path.get_base_dir())
				var w := FileAccess.open(into_path, FileAccess.WRITE)
				ok = w != null
				if ok:
					w.store_buffer(out)
					w.close()
			_end(into_path, ok, false)
		else:
			_ask(into_path)
		return


func _end(into_path: String, ok: bool, fatal: bool) -> void:
	var f: Dictionary = _fetching[into_path]
	_fetching.erase(into_path)
	(f["done"] as Callable).call(ok, fatal)


## One step: a fetch with no piece for STALL_MS is failed (not fatal: CamHaul retries).
func tick(now_ms: int) -> void:
	_now_ms = now_ms
	for into_path: String in _fetching.keys():
		var f: Dictionary = _fetching[into_path]
		if int(f.get("wait_until", -1)) >= 0 and now_ms >= int(f["wait_until"]):
			f["wait_until"] = -1
			f["last_ms"] = now_ms
			_ask(into_path)
		elif int(f.get("wait_until", -1)) < 0 and now_ms - int(f["last_ms"]) > STALL_MS:
			_end(into_path, false, false)


func stop_serving() -> void:
	_cache.clear()


func fetching() -> int:
	return _fetching.size()
