class_name PiecePool
extends RefCounted
const Spine = preload("res://scripts/logic/floor/spine.gd")
## Pure song exchange. Caller supplies verified senders, joined peers and time.
## Results: {ok, reason, send: [{to, msg}]}; completion additionally carries
## verified bytes for the shell to store. No partial file is exposed as ready.
## Source: ix64-hexy/scripts/net/track_pool.gd:101-135,220-249,441-629.
## JSON transport (event_envelope.gd:80): keep source kind-keyed bodies/base64,
## with m for dispatch and ttl for the shell's hop budget (not milliseconds).

const Songs = preload("res://scripts/logic/journal/song_store.gd")

const CHUNK_BYTES := 768
const MAX_WIRE_BYTES := 1472
const WIRE_OVERHEAD := 320
const WANT_WINDOW := 8
const RETRY_MS := 2500
const RETRY_LIMIT := 3
const SERVE_IDLE_MS := 60000
## ClipPool retains its 32 MB transport ceiling; songs use Songs.MAX_BYTES.
const MAX_TRACK_BYTES := 32 * 1024 * 1024
const OFFER_TTL := 2
const MOVE_TTL := 1
## (gd6, build 714: a 6.8 MB song failed after 3 re-asks) a holder may widen the
## window, slide it (re-ask as pieces land, never wait for a whole window) and
## keep re-asking longer; the defaults are the source's.
var window: int = WANT_WINDOW
var retry_limit: int = RETRY_LIMIT
var slide: bool = false
## (gd6, build 780) the song's pool runs RETRY_MS from the last piece received, not the ask.
var timer_from_last: bool = false
## (gd6, build 716: 6.8 MB went 9 % in 24 s) a holder may send bigger pieces; the offer
## names the size ("piece") so the receiver checks against it. Envelopes carry 32 KB.
var chunk_bytes: int = CHUNK_BYTES
const MAX_PIECE_BYTES := 16384
const MAX_BIG_WIRE_BYTES := 30000
const KIND_OFFER := Spine.RADIO.track_offer
const KIND_WANT := Spine.RADIO.track_want
const KIND_CHUNK := Spine.RADIO.track_chunk

var _serving: Dictionary = {}
var _getting: Dictionary = {}
var _held: Dictionary = {}

static func chunk_count_for(size: int, piece: int = CHUNK_BYTES) -> int:
	return 0 if size <= 0 or piece <= 0 else (size + piece - 1) / piece

static func wire_bytes_for(size: int) -> int:
	return ((size + 2) / 3) * 4 + WIRE_OVERHEAD

static func slice_of(bytes: PackedByteArray, index: int, piece: int = CHUNK_BYTES) -> PackedByteArray:
	if index < 0 or index >= chunk_count_for(bytes.size(), piece):
		return PackedByteArray()
	return bytes.slice(index * piece, mini((index + 1) * piece, bytes.size()))

static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()

static func make_offer(hash: String, name: String, size: int, piece: int = CHUNK_BYTES) -> Dictionary:
	var body: Dictionary = {"hash": hash, "name": name, "size": size, "chunks": chunk_count_for(size, piece)}
	if piece != CHUNK_BYTES:
		body["piece"] = piece
	return {"m": KIND_OFFER, "ttl": OFFER_TTL, KIND_OFFER: body}

static func make_want(hash: String, indices: Array) -> Dictionary:
	return {"m": KIND_WANT, "ttl": MOVE_TTL, KIND_WANT: {"hash": hash, "chunks": indices.duplicate()}}

static func make_chunk(hash: String, index: int, bytes: PackedByteArray) -> Dictionary:
	return {"m": KIND_CHUNK, "ttl": MOVE_TTL,
		KIND_CHUNK: {"hash": hash, "index": index, "data": Marshalls.raw_to_base64(bytes)}}

func ready(hash: String) -> bool:
	return _held.has(hash)

## A track this phone already holds outside the pool (the baked song): an offer of it
## moves no bytes (ix64-hexy track_pool.gd hold()).
func hold(hash: String, name: String) -> void:
	if _valid_hash(hash):
		_held[hash] = name

## Keep only the track in the current act after a new selection or completion.
func evict_except(hash: String) -> void:
	for h: String in _serving.keys():
		if h != hash:
			_serving.erase(h)
	for h: String in _getting.keys():
		if h != hash:
			_getting.erase(h)
	for h: String in _held.keys():
		if h != hash:
			_held.erase(h)

## Snapshot only; no private state or partial bytes escape.
func status(hash: String) -> Dictionary:
	var g: Dictionary = _getting.get(hash, {})
	return {"ready": ready(hash), "receiving": not g.is_empty(), "serving": _serving.has(hash),
		"received": (g.get("chunks", {}) as Dictionary).size(), "total": int(g.get("count", 0)),
		"asked": (g.get("asked", []) as Array).duplicate(), "retries": g.get("retries", 0)}

## A local selection is read by the one directory owner, then offered whole.
func offer_track(songs: Songs, name: String, joined: Array, now_ms: int) -> Dictionary:
	var bytes: PackedByteArray = songs.read_track(name)
	if bytes.is_empty():
		return _result(false, songs.last_error)
	return offer(name, bytes, joined, now_ms)

func offer(name: String, bytes: PackedByteArray, joined: Array, now_ms: int) -> Dictionary:
	if bytes.is_empty() or bytes.size() > Songs.MAX_BYTES:
		return _result(false, "invalid track size")
	if not _playable(name):
		return _result(false, "not a playable sound file")
	var h := hash_bytes(bytes)
	var recipients: Array = []
	var out := _result(true)
	for peer: Variant in joined:
		if peer is String and peer != "" and not recipients.has(peer):
			recipients.append(peer)
			out.send.append({"to": peer, "msg": make_offer(h, name, bytes.size(), chunk_bytes)})
	# A fresh offer refreshes the cache and authorizes only its recipients.
	_serving[h] = {"name": name, "bytes": bytes.duplicate(), "last_ms": now_ms, "offered": recipients, "piece": chunk_bytes}
	_held[h] = name
	out["hash"] = h
	return out

func on_event(src: String, msg: Dictionary, joined: Array, now_ms: int) -> Dictionary:
	if not joined.has(src):
		return _result(false, "phone not joined")
	var kind: Variant = msg.get("m")
	if not kind is String or kind not in [KIND_OFFER, KIND_WANT, KIND_CHUNK]:
		return _result(false, "unknown track message")
	var ttl: Variant = msg.get("ttl")
	if not _whole(ttl) or ttl < 1 or ttl > (OFFER_TTL if kind == KIND_OFFER else MOVE_TTL):
		return _result(false, "hop budget exhausted or invalid")
	var body: Variant = msg.get(kind)
	if not body is Dictionary or not _valid_hash(body.get("hash")):
		return _result(false, "invalid sha256")
	match kind:
		KIND_OFFER: return _on_offer(src, body, now_ms)
		KIND_WANT: return _on_want(src, body, now_ms)
		KIND_CHUNK: return _on_chunk(src, body, now_ms)
	return _result(false, "unknown track message")

func tick(now_ms: int, joined: Array) -> Dictionary:
	var out := _result(true)
	out["failed"] = []
	for h: String in _getting.keys():
		var g: Dictionary = _getting[h]
		var reason := ""
		if not joined.has(g.src):
			reason = "offering phone left"
		elif now_ms >= int(g.due_ms):
			if int(g.retries) >= retry_limit:
				reason = "retry limit exhausted after %d re-asks" % retry_limit
			else:
				g.retries = int(g.retries) + 1
				out.send.append(_want(h, g, g.asked, now_ms))
		if reason != "":
			_getting.erase(h)
			out.failed.append({"hash": h, "reason": reason})
			out.ok = false
			out.reason = reason
	for h: String in _serving.keys():
		var s: Dictionary = _serving[h]
		# Source:601-606. Shell keeps completed bytes; this is only serving RAM.
		if now_ms - int(s.last_ms) > SERVE_IDLE_MS:
			_serving.erase(h)
		else:
			for peer: Variant in (s.offered as Array).duplicate():
				if not joined.has(peer):
					s.offered.erase(peer)
	return out

func _on_offer(src: String, o: Dictionary, now: int) -> Dictionary:
	if not o.get("name") is String or not _playable(o.name):
		return _result(false, "not a playable sound file")
	if not _whole(o.get("size")) or o["size"] <= 0 or o["size"] > Songs.MAX_BYTES:
		return _result(false, "invalid track size")
	var piece: Variant = o.get("piece", CHUNK_BYTES)
	if not _whole(piece) or int(piece) < 1 or int(piece) > MAX_PIECE_BYTES or int(piece) % 3 != 0:
		return _result(false, "invalid piece size")
	if not _whole(o.get("chunks")) or int(o.chunks) != chunk_count_for(int(o["size"]), int(piece)):
		return _result(false, "invalid chunk count")
	var h: String = o.hash
	if ready(h) or _getting.has(h):
		return _result(true, "already held or receiving")
	var g := {"src": src, "name": o.name, "size": int(o["size"]), "count": int(o.chunks),
		"chunks": {}, "asked": [], "due_ms": 0, "retries": 0, "piece": int(piece)}
	_getting[h] = g
	var out := _result(true)
	out.send.append(_next(h, g, now))
	return out

func _on_want(src: String, w: Dictionary, now: int) -> Dictionary:
	var h: String = w.hash
	if not _serving.has(h) or not (_serving[h].offered as Array).has(src):
		return _result(false, "hash not offered to this phone")
	var s: Dictionary = _serving[h]
	if now - int(s.last_ms) > SERVE_IDLE_MS:
		_serving.erase(h)
		return _result(false, "serving cache idle")
	if not w.get("chunks") is Array or w.chunks.is_empty() or w.chunks.size() > maxi(window, 64):
		return _result(false, "invalid want window")
	var piece: int = int(s.get("piece", CHUNK_BYTES))
	for i: Variant in w.chunks:
		if not _whole(i) or i < 0 or i >= chunk_count_for(s.bytes.size(), piece):
			return _result(false, "piece index out of range")
	var out := _result(true)
	for i: Variant in w.chunks:
		var bytes := slice_of(s.bytes, int(i), piece)
		if wire_bytes_for(bytes.size()) > (MAX_WIRE_BYTES if piece <= CHUNK_BYTES else MAX_BIG_WIRE_BYTES):
			return _result(false, "piece exceeds wire budget")
		out.send.append({"to": src, "msg": make_chunk(h, int(i), bytes)})
	s.last_ms = now
	return out

func _on_chunk(src: String, c: Dictionary, now: int) -> Dictionary:
	var h: String = c.hash
	if not _getting.has(h):
		return _result(false, "no transfer requested")
	var g: Dictionary = _getting[h]
	if g.src != src:
		return _result(false, "not the offering phone")
	if not _whole(c.get("index")) or c.index < 0 or c.index >= g.count:
		return _result(false, "piece index out of range")
	var i := int(c.index)
	if g.chunks.has(i):
		return _result(true, "piece already held")  # a re-ask's late duplicate: harmless
	if not (g.asked as Array).has(i):
		return _result(false, "piece not requested")
	var pc: int = int(g.get("piece", CHUNK_BYTES))
	var expected := mini(pc, int(g["size"]) - i * pc)
	if not c.get("data") is String or c.data.length() != ((expected + 2) / 3) * 4:
		return _result(false, "wrong piece length")
	var bytes := Marshalls.base64_to_raw(c.data)
	if bytes.size() != expected or Marshalls.raw_to_base64(bytes) != c.data:
		return _result(false, "wrong piece length or base64")
	g.chunks[i] = bytes
	g.asked.erase(i)
	if timer_from_last:
		# (gd6, build 780) a window still being answered is not unanswered: the re-ask timer
		# counts from the last piece that came, so a slow piece is never asked for twice
		g.due_ms = now + RETRY_MS
	if g.chunks.size() == int(g.count):
		return _finish(h, g, now)
	var out := _result(true)
	if g.asked.is_empty():
		out.send.append(_next(h, g, now))
	elif slide and (g.asked as Array).size() <= window / 2:
		# keep the window full: ask the next pieces now, re-ask timers restart
		var more: Array = []
		for k in int(g.count):
			if not g.chunks.has(k) and not (g.asked as Array).has(k):
				more.append(k)
			if more.size() + (g.asked as Array).size() >= window:
				break
		if not more.is_empty():
			g.retries = 0
			g.due_ms = now + RETRY_MS
			(g.asked as Array).append_array(more)
			out.send.append({"to": g.src, "msg": make_want(h, more)})
	return out

func _finish(h: String, g: Dictionary, now: int) -> Dictionary:
	_getting.erase(h)
	var bytes := PackedByteArray()
	for i in int(g.count):
		bytes.append_array(g.chunks[i])
	g.chunks.clear()
	if bytes.size() != int(g["size"]) or hash_bytes(bytes) != h:
		return _result(false, "sha256 mismatch; file discarded")
	_held[h] = g.name
	var out := _result(true)
	out["completed"] = {"hash": h, "name": g.name, "bytes": bytes}
	return out

func _next(h: String, g: Dictionary, now: int) -> Dictionary:
	var indices: Array = []
	for i in int(g.count):
		if not g.chunks.has(i):
			indices.append(i)
		if indices.size() == window:
			break
	g.retries = 0
	return _want(h, g, indices, now)

func _want(h: String, g: Dictionary, indices: Array, now: int) -> Dictionary:
	g.asked = indices.duplicate()
	g.due_ms = now + RETRY_MS
	# a want carries at most `window` pieces (a re-ask of a slid window is cut to it)
	return {"to": g.src, "msg": make_want(h, indices.slice(0, maxi(1, window)))}

## How much of a transfer has arrived: 0..1, or -1 when none is in progress.
## (h2h) True while bytes move: a piece still wanted here, or one served within MOVING_MS.
const MOVING_MS := 5000
func moving(now_ms: int) -> bool:
	if not _getting.is_empty():
		return true
	for h: String in _serving:
		if now_ms - int((_serving[h] as Dictionary).last_ms) <= MOVING_MS:
			return true
	return false

func progress(h: String) -> float:
	if not _getting.has(h):
		return -1.0
	var g: Dictionary = _getting[h]
	return float((g.chunks as Dictionary).size()) / float(maxi(1, int(g.count)))

static func _result(ok: bool, reason: String = "") -> Dictionary:
	return {"ok": ok, "reason": reason, "send": []}

static func _whole(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v)) and float(v) == floor(float(v))

static func _valid_hash(v: Variant) -> bool:
	if not v is String or v.length() != 64:
		return false
	for c: String in v:
		if not "0123456789abcdef".contains(c):
			return false
	return true

static func _playable(name: String) -> bool:
	return Songs.accepts(name)
