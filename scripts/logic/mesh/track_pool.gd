class_name TrackPool
extends RefCounted

## Port of D:/GitHub/ix64-hexy/scripts/net/track_pool.gd (lines 20 to 74 numbers)

const CHUNK_BYTES := 768
const MAX_WIRE_BYTES := 1472
const WIRE_OVERHEAD := 320

const WANT_WINDOW := 8
const RETRY_MS := 2500
const RETRY_LIMIT := 3
const SERVE_IDLE_MS := 60000
const MAX_TRACK_BYTES := 32 * 1024 * 1024
const OFFER_TTL_MS := 60000
const WANT_TTL_MS := 10000

const KIND_OFFER := "track_offer"
const KIND_WANT := "track_want"
const KIND_CHUNK := "track_chunk"

signal wants_send(kind: String, body: Dictionary)
signal arrived(hash: String, name: String, bytes: PackedByteArray)

var _serving := {}
var _getting := {}
var _held := {}
var _now_ms := 0

func tick(now_ms: int) -> void:
	_now_ms = now_ms
	for h in _getting.keys():
		var g: Dictionary = _getting[h]
		if (g["asked"] as Array).is_empty() or _now_ms < int(g["due_ms"]):
			continue
		g["retries"] = int(g["retries"]) + 1
		if int(g["retries"]) > RETRY_LIMIT:
			_getting.erase(h)
			continue
		_send_want(h, g, g["asked"] as Array, _now_ms)
		
	for h in _serving.keys():
		if _held.has(h) and _now_ms - int((_serving[h] as Dictionary)["last_ms"]) > SERVE_IDLE_MS:
			_serving.erase(h)

static func chunk_count_for(size: int) -> int:
	if size <= 0: return 0
	return (size + CHUNK_BYTES - 1) / CHUNK_BYTES

static func slice_of(bytes: PackedByteArray, index: int) -> PackedByteArray:
	var from := index * CHUNK_BYTES
	if index < 0 or from >= bytes.size():
		return PackedByteArray()
	return bytes.slice(from, mini(from + CHUNK_BYTES, bytes.size()))

static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

static func make_offer(hash: String, name: String, size: int) -> Dictionary:
	return {"hash": hash, "name": name, "size": size, "chunks": chunk_count_for(size)}

static func make_want(hash: String, indices: Array) -> Dictionary:
	return {"hash": hash, "chunks": indices}

static func make_chunk(hash: String, index: int, data: PackedByteArray) -> Dictionary:
	return {"hash": hash, "index": index, "data": data}

func offer(name: String, bytes: PackedByteArray) -> bool:
	if bytes.is_empty() or bytes.size() > MAX_TRACK_BYTES or not _playable_name(name):
		return false
	var h := hash_bytes(bytes)
	_serving[h] = {"name": name, "bytes": bytes, "size": bytes.size(), "last_ms": _now_ms}
	_held[h] = name
	wants_send.emit(KIND_OFFER, make_offer(h, name, bytes.size()))
	return true

func on_event(src: String, kind: String, body: Dictionary, joined_phones: Array) -> Array:
	var out: Array = []
	if not joined_phones.has(src):
		return out
		
	match kind:
		KIND_OFFER:
			_on_offer(src, body)
		KIND_WANT:
			_on_want(src, body)
		KIND_CHUNK:
			_on_chunk(src, body)
	return out

func _on_offer(src: String, o: Dictionary) -> void:
	if not o.has("hash") or not o.has("name") or not o.has("size") or not o.has("chunks"):
		return
	var h := String(o["hash"])
	if not _valid_hash(h) or not _playable_name(String(o["name"])):
		return
	if _held.has(h) or _getting.has(h):
		return
	var size := int(o["size"])
	var count := int(o["chunks"])
	if size <= 0 or size > MAX_TRACK_BYTES or count != chunk_count_for(size):
		return
	_getting[h] = {"src": src, "name": String(o["name"]), "size": size, "count": count, "expires": _now_ms + OFFER_TTL_MS,
		"chunks": {}, "asked": [], "due_ms": 0, "retries": 0}
	_ask_next(h)

func _on_want(src: String, w: Dictionary) -> void:
	if not w.has("hash") or not w.has("chunks"):
		return
	var h := String(w["hash"])
	if not _serving.has(h):
		return
	var request: Dictionary = _getting.get(h, {})
	if not request.is_empty() and String(request["src"]) != src:
		return
	var s: Dictionary = _serving[h]
	s["last_ms"] = _now_ms
	var idx: Variant = w["chunks"]
	if not (idx is Array):
		return
	for raw: Variant in (idx as Array):
		var i := int(raw)
		var piece := slice_of(s["bytes"], i)
		if piece.is_empty():
			continue
		wants_send.emit(KIND_CHUNK, make_chunk(h, i, piece))

func _on_chunk(src: String, c: Dictionary) -> void:
	if not c.has("hash") or not c.has("index") or not c.has("data"):
		return
	var h := String(c["hash"])
	if not _getting.has(h):
		return
	var g: Dictionary = _getting[h]
	if String(g["src"]) != src:
		return
	var i := int(c["index"])
	if i < 0 or i >= int(g["count"]):
		return
	var data: PackedByteArray = c["data"]
	var expected_len := CHUNK_BYTES
	if i == int(g["count"]) - 1:
		expected_len = int(g["size"]) - (i * CHUNK_BYTES)
	if data.size() != expected_len:
		return
	var chunks: Dictionary = g["chunks"]
	if chunks.has(i):
		return
	chunks[i] = data
	(g["asked"] as Array).erase(i)
	if chunks.size() >= int(g["count"]):
		_finish(h, g)
	elif (g["asked"] as Array).is_empty():
		_ask_next(h)

func _finish(h: String, g: Dictionary) -> void:
	_getting.erase(h)
	var out := PackedByteArray()
	for i in int(g["count"]):
		out.append_array(g["chunks"][i] as PackedByteArray)
	if out.size() != int(g["size"]) or hash_bytes(out) != h:
		wants_send.emit("track_error", {"hash": h, "reason": "sha256 mismatch"})
		return
	var name := String(g["name"])
	_held[h] = name
	_serving[h] = {"name": name, "bytes": out, "size": out.size(), "last_ms": _now_ms}
	arrived.emit(h, name, out)

func _ask_next(h: String) -> void:
	var g: Dictionary = _getting[h]
	var chunks: Dictionary = g["chunks"]
	var want := []
	for i in int(g["count"]):
		if want.size() >= WANT_WINDOW:
			break
		if not chunks.has(i):
			want.append(i)
	if want.is_empty():
		return
	g["retries"] = 0
	_send_want(h, g, want, _now_ms)

func _send_want(_h: String, g: Dictionary, indices: Array, now: int) -> void:
	g["asked"] = indices.duplicate()
	g["due_ms"] = now + RETRY_MS
	wants_send.emit(KIND_WANT, make_want(_h, indices))

static func _valid_hash(value: String) -> bool:
	if value.length() != 64 or value != value.to_lower(): return false
	for c in value:
		if not "0123456789abcdef".contains(c): return false
	return true

static func _playable_name(value: String) -> bool:
	var ext := value.get_extension().to_lower()
	return ext in ["mp3", "ogg", "wav", "m4a", "flac"] and not value.get_file().is_empty()
