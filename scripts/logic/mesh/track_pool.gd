class_name TrackPool
extends RefCounted
## (port batch 2) the port's registry of wire kinds (tests/test_spine.gd: one home per kind).
const SpineScript = preload("res://scripts/logic/floor/spine.gd")
## THE SONG TRAVELS THE MESH IN PIECES — R4, the protocol half and nothing else.
##
## Phase 18d gave the rave a real track and baked it into the APK
## (`scripts/voice/rave_deck.gd`, `res://assets/audio/eight_steps_of_qi.mp3`).
## That was the right first move: a rave that had to download itself is a rave
## that does not happen in a field with no signal. It is also ONE SONG, forever,
## chosen by whoever built the build. This file is the other half — any phone in
## the room can hand its own file to every other phone, and the rave then plays
## a track that was never in anybody's build.
##
## PURE LOGIC WITH AN INJECTED CLOCK, like every protocol in scripts/net/. It
## opens no file and knows no transport: bytes come in through [offer], chunks go
## out through [wants_send], and the one line of `FileAccess` this feature needs
## lives alone in `scripts/net/track_store.gd`, the way `chirp_cal.gd` holds the
## one line of `ConfigFile` the chirp clock needs. A test drives the whole
## protocol with a dictionary for a disk.
##
## ── THE TRANSPORT, AND WHY THE CHUNK IS 768 BYTES ───────────────────────────
##
## `scripts/net/lan_mesh.gd` is a `PacketPeerUDP`: every fabric envelope is
## `JSON.stringify`d into ONE DATAGRAM and put on the wire. Datagrams are not a
## stream. There is no reliability, no ordering, no back-pressure and no
## reassembly above IP — and the Android IxMesh backend speaks the same shape, so
## nothing here may assume otherwise. Two consequences, and both are designed for
## rather than hoped about:
##
##   * A MESSAGE THAT DOES NOT FIT IS A MESSAGE THAT DOES NOT ARRIVE. A WiFi link
##     carries 1472 bytes of UDP payload before IP fragmentation, and a fragmented
##     datagram is lost if ANY fragment is, which on a crowded room's radio is the
##     difference between a slow transfer and no transfer. So the whole envelope
##     must fit inside 1472 bytes, not the chunk.
##   * BYTES DO NOT SURVIVE JSON, so a chunk rides as base64 — 4 characters per 3
##     bytes, a fixed 4/3 tax that must be paid before the budget is spent.
##
## The arithmetic, all of it:
##
##     768 raw bytes  ->  1024 base64 characters       (768 * 4 / 3, exact)
##     + the envelope: eid, src (16 hex), kind, ttl, prov, hops   ~  110
##     + this body: the 64-hex hash, the index, the key names     ~  120
##     ------------------------------------------------------------------
##                                                        ~ 1254 bytes  < 1472
##
## 1024 would have been the tidier number and it does not fit: 1024 raw is 1368
## base64 characters, which puts the datagram at ~1600 and fragments every single
## chunk. 768 is the largest multiple of 3 (so the base64 has no padding waste)
## that leaves the budget a real margin for a longer name or a fatter future
## envelope. [MAX_WIRE_BYTES] and the estimate in [wire_bytes_for] are asserted in
## `tests/track_pool_smoke.gd` — if a future field is added to the body, that
## check fails before a field does.
##
## ── THE PULL, NOT THE PUSH ──────────────────────────────────────────────────
##
## A holder BROADCASTS one small [KIND_OFFER] and then says nothing. It does not
## push a six-megabyte file at a room that may already have it. A phone that
## hears an offer for something it does not hold ASKS, in windows of
## [WANT_WINDOW] indices at a time, and asks again for whatever did not arrive.
## That is the whole reliability story and it is on the receiver, which is the
## only side that knows what is missing. Datagram loss becomes a re-ask; a dead
## sender becomes [RETRY_LIMIT] silent re-asks and then one spoken failure.
##
## ── THE HASH IS THE NAME ────────────────────────────────────────────────────
##
## A track's identity is the SHA-256 of its bytes, and nothing else. Not the
## filename, which two phones will disagree about; not a peer id, which changes
## every launch. This buys three things at once: dedup is free (a phone that
## holds the hash ignores the offer), a re-offer after a partial transfer resumes
## against the same identity, and — the load-bearing one — THE FILE IS VERIFIED
## BEFORE IT IS BELIEVED. Reassembled bytes are hashed and compared to the
## advertised hash; a mismatch is thrown away with a sentence, never stored and
## never played. A mesh where any phone can hand any phone a file it will then
## play through its own speaker gets exactly one guarantee for free, and this is
## it: what plays is bit-for-bit what was offered.

## One spoken sentence per completed operation, never per chunk. The law of this
## codebase: a transfer says "it arrived" or "it broke", and nothing else aloud.
signal said(line: String)
## Everything else — progress, re-asks, refusals of a stranger's chunk.
signal noted(line: String)
## Put this on the fabric. Same shape `ChirpSync` uses, so main.gd wires it with
## the same one line.
signal wants_send(kind: String, body: Dictionary, ttl: int)
## A track finished, verified, and is on disk under this hash.
signal arrived(hash: String, name: String, bytes: int)

# ── the wire ─────────────────────────────────────────────────────────────────

## "I hold this." Broadcast, small, and the only message that relays: an
## advertisement loses nothing by being forwarded and gains the phone two hops
## out a song. Same reasoning `cap` is kept off `PRIVATE_BODY_KEYS` for.
const KIND_OFFER: String = SpineScript.RADIO.track_offer  # (port batch 2) the port's one home for wire kinds; same value "track_offer"
## "Send me these indices." Point-to-point in intent, ttl 1, and on
## `PRIVATE_BODY_KEYS`: a want names one holder and is meaningless to anyone else.
const KIND_WANT: String = SpineScript.RADIO.track_want  # (port batch 2) the port's one home for wire kinds; same value "track_want"
## One chunk. ttl 1 and private for the same routing reason, plus a blunter one —
## a relayed chunk is the same kilobyte crossing the room twice.
const KIND_CHUNK: String = SpineScript.RADIO.track_chunk  # (port batch 2) the port's one home for wire kinds; same value "track_chunk"

## Offers relay one hop. Wants and chunks never do.
const OFFER_TTL := 2
const MOVE_TTL := 1

## See the header. 768 raw bytes is 1024 base64 characters, exactly.
const CHUNK_BYTES := 768
## What one datagram must stay under, WiFi's UDP payload before fragmentation.
const MAX_WIRE_BYTES := 1472
## Everything in an envelope that is not the chunk's own base64. Measured
## generously so the budget check has no illusions about it.
const WIRE_OVERHEAD := 320

## How many chunks may be outstanding at once. Eight is 6 KB in flight, which a
## room's radio carries without a burst, and it keeps a re-ask cheap: a lost
## datagram costs one window's wait, not one file's.
const WANT_WINDOW := 8
## How long a window may go unanswered before it is asked for again.
const RETRY_MS := 2500
## Re-asks a window gets before the transfer is given up out loud. Three silent
## retries is about eight seconds of a phone that walked out of the room.
const RETRY_LIMIT := 3
## How long a served file stays cached in RAM after the last chunk was asked for.
## Phones have memory; they do not have it forever, and a track nobody is pulling
## any more is six megabytes of nothing.
const SERVE_IDLE_MS := 60000

## A FILE THIS APP WILL NOT ACCEPT. Not a size judgement — a refusal to let a
## stranger's offer allocate a phone's whole heap out of a number in a datagram.
const MAX_TRACK_BYTES := 32 * 1024 * 1024

## Progress is noted at these fractions and nowhere else.
const MILESTONES := [25, 50, 75]

## Extensions the deck can actually turn into an AudioStream. An offer for
## anything else is refused at the door rather than after six megabytes.
const PLAYABLE := ["mp3", "ogg", "wav"]

var _now_ms: Callable = Callable()
## Set by main.gd, so our own broadcast is not answered by us.
var fabric_id := ""
## Duck-typed disk. Needs `has(hash) -> bool` and `save(hash, ext, bytes) -> bool`.
## Null means "hold it in memory only", which is what the suite does.
var store: Object = null

## hash -> {name, ext, bytes, size, last_ms}. What this phone is serving.
var _serving := {}
## hash -> the whole receive state. See [_fresh].
var _getting := {}
## Verified hashes this phone holds, mirrored from the store so an offer can be
## refused without touching a disk.
var _held := {}
## THE SONG THIS PHONE WOULD PLAY AND HAND AROUND — the newest one it holds.
##
## R4 LEFT THIS DELIBERATELY UNANSWERED and the field found the hole: a set of
## verified hashes has no "latest", so `_on_rave_asked` named nothing and every
## rave fell back to the generated beat even on a phone holding a song, and
## [ share track ] had nothing to offer either. The rule is one line and it is
## the only rule that could be right without a chooser on the screen: THE MOST
## RECENTLY ACQUIRED TRACK IS THE CURRENT ONE. A received track becomes current
## the moment it verifies, a shared one the moment it is offered, and the build's
## own baked track is what a phone starts with rather than nothing.
var _current := ""
var _last_line := ""
var _last_note := ""
## Reasons already noted, so a quiet branch says itself once — see [_note_once].
var _noted_keys := {}
var _arrived := 0
var _rejected := 0
var _served_chunks := 0


func _init(now_ms: Callable = Callable()) -> void:
	_now_ms = now_ms


func _now() -> int:
	return Clock.ms(_now_ms)


# ── the arithmetic, pure ─────────────────────────────────────────────────────

## How many chunks a file of this size becomes. Zero bytes is zero chunks, and a
## zero-chunk offer is refused rather than "completed" instantly.
static func chunk_count_for(size: int) -> int:
	if size <= 0:
		return 0
	return (size + CHUNK_BYTES - 1) / CHUNK_BYTES


## Chunk `index` of `bytes`, or an empty buffer when the index is off the end.
static func slice_of(bytes: PackedByteArray, index: int) -> PackedByteArray:
	var from := index * CHUNK_BYTES
	if index < 0 or from >= bytes.size():
		return PackedByteArray()
	return bytes.slice(from, mini(from + CHUNK_BYTES, bytes.size()))


## The identity. SHA-256 over the whole file, hex, lowercase.
static func hash_bytes(bytes: PackedByteArray) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().hex_encode()


## Chunks back into a file. Missing or out-of-order pieces are the caller's
## problem — this asserts nothing, it concatenates, and the HASH is what decides
## whether the result is the file.
static func join_chunks(chunks: Dictionary, count: int) -> PackedByteArray:
	var out := PackedByteArray()
	for i in count:
		var c: Variant = chunks.get(i, null)
		if c is PackedByteArray:
			out.append_array(c as PackedByteArray)
	return out


## What one chunk message costs on the wire, near enough to hold a budget to.
## The base64 of n bytes is ceil(n/3)*4 characters, and every character is one
## byte of JSON.
static func wire_bytes_for(chunk_bytes: int) -> int:
	return ((chunk_bytes + 2) / 3) * 4 + WIRE_OVERHEAD


## A lowercase extension from a filename, or "" when there is not one.
static func ext_of(name: String) -> String:
	var dot := name.rfind(".")
	if dot < 0 or dot == name.length() - 1:
		return ""
	return name.substr(dot + 1).to_lower()


static func is_playable(name: String) -> bool:
	return PLAYABLE.has(ext_of(name))


# ── the wire shapes, pure ────────────────────────────────────────────────────

static func make_offer(hash: String, name: String, size: int) -> Dictionary:
	return {KIND_OFFER: {"hash": hash, "name": name, "size": size,
		"chunks": chunk_count_for(size)}}


static func make_want(hash: String, indices: Array) -> Dictionary:
	return {KIND_WANT: {"hash": hash, "chunks": indices}}


static func make_chunk(hash: String, index: int, data: PackedByteArray) -> Dictionary:
	return {KIND_CHUNK: {"hash": hash, "index": index,
		"data": Marshalls.raw_to_base64(data)}}


## Junk reads as absence, exactly the way it does on the chirp wire. A body
## without a hash is not a track message, whatever else it has in it.
static func _sub(body: Variant, key: String, fields: Array) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(key, null)
	if not (d is Dictionary):
		return {}
	for f: String in fields:
		if not (d as Dictionary).has(f):
			return {}
	if String((d as Dictionary).get("hash", "")).length() != 64:
		return {}
	return d as Dictionary


static func offer_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_OFFER, ["hash", "name", "size", "chunks"])


static func want_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_WANT, ["hash", "chunks"])


static func chunk_of(body: Variant) -> Dictionary:
	return _sub(body, KIND_CHUNK, ["hash", "index", "data"])


# ── holding, and telling the room ────────────────────────────────────────────

## Remember that this phone holds a track, without offering it. Called once at
## boot with whatever the store already has on disk, so an offer that arrives
## before anybody presses anything is still refused for free.
func hold(hash: String, name: String = "") -> void:
	_held[hash] = name
	# THE FIRST THING HELD IS THE CURRENT THING, and nothing later demotes it by
	# accident: a boot that reads six files off the disk should not leave the rave
	# pointed at whichever one the directory listing happened to end on. Anything
	# that really is newer — an arrival, an offer, the baked seed — says so with
	# [set_current].
	if _current == "":
		_current = hash


## THE SONG THE RAVE NAMES AND [ share track ] OFFERS. "" on a phone that holds
## nothing at all, which is the only state the honest refusal is true in.
func current_hash() -> String:
	return _current


func current_name() -> String:
	return String(_held.get(_current, ""))


## MAKE THIS THE ONE. Ignores a hash this phone does not hold, because a current
## track nobody can read is a rave that falls back to the beat with no sentence.
func set_current(hash: String) -> void:
	if hash != "" and _held.has(hash):
		_current = hash


func holds(hash: String) -> bool:
	if _held.has(hash):
		return true
	if store != null and store.has_method("has") and store.has(hash):
		_held[hash] = ""
		return true
	return false


## OFFER A FILE TO THE ROOM. `bytes` is the whole track, read once by the caller;
## it is cached here so the chunks that come back for it are served from memory
## rather than from a re-read per datagram. One spoken line, because a person
## pressed something.
func offer(name: String, bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return _refuse("there is nothing in that file to share")
	if bytes.size() > MAX_TRACK_BYTES:
		return _refuse("that track is too big to hand around")
	if not is_playable(name):
		return _refuse("I can only share songs, and %s is not one" % name)
	var h := hash_bytes(bytes)
	_serving[h] = {"name": name, "ext": ext_of(name), "bytes": bytes,
		"size": bytes.size(), "last_ms": _now()}
	_held[h] = name
	# A SONG A THUMB CHOSE TO SHARE IS THE SONG THIS PHONE MEANS — see [_current].
	_current = h
	wants_send.emit(KIND_OFFER, make_offer(h, name, bytes.size()), OFFER_TTL)
	return _say("sharing %s with the room - %d kilobytes of it"
		% [name, bytes.size() / 1024])


## THE THUMB'S ROAD, AND IT ALWAYS ANSWERS OUT LOUD.
##
## THE FIELD FAULT: [ share track ] was pressed on a phone and NOTHING happened —
## no sentence, and not one line in `adb logcat` matching track, song, share,
## offer or chunk on either handset. The press had four ways to die without a
## word: a pool that holds nothing returned before speaking, a store that read no
## bytes returned before speaking, the verdict `offer` does speak was never
## printed, and a receiver that already holds the same baked track answers a
## correct offer with silence by design. Every one of them is a `noted` line now,
## and this function is the single door the button goes through so that the LAW —
## one spoken verdict per operation — is enforced in one place instead of in the
## caller's good intentions.
##
## Returns the spoken line, always non-empty.
func share(name: String, bytes: PackedByteArray) -> String:
	_note("share asked - current %s, called '%s', %d bytes in hand"
		% [_short(_current) if _current != "" else "nothing", name, bytes.size()])
	if _current == "":
		return _refuse("I have no song to hand around")
	if bytes.is_empty():
		# THE HONEST HALF OF THE OLD REFUSAL. "no song" and "the bytes would not
		# read" are different faults with different fixes, and a phone that holds a
		# hash it cannot read must not claim it holds nothing.
		return _refuse("the song's bytes are missing")
	return offer(name, bytes)


func serving_count() -> int:
	return _serving.size()


func getting_count() -> int:
	return _getting.size()


func arrived_count() -> int:
	return _arrived


func rejected_count() -> int:
	return _rejected


func served_chunks() -> int:
	return _served_chunks


func last_line() -> String:
	return _last_line


func last_note() -> String:
	return _last_note


## What a panel would print about one in-flight transfer, or {} for none.
func progress_of(hash: String) -> Dictionary:
	if not _getting.has(hash):
		return {}
	var g: Dictionary = _getting[hash]
	return {"name": g["name"], "have": (g["chunks"] as Dictionary).size(),
		"count": g["count"], "percent": _percent(g), "retries": g["retries"]}


func state() -> Dictionary:
	var moving := []
	for h in _getting:
		moving.append(progress_of(h))
	return {"serving": _serving.size(), "held": _held.size(),
		"current": _current, "current_name": current_name(),
		"getting": moving, "arrived": _arrived, "rejected": _rejected,
		"served_chunks": _served_chunks, "line": _last_line, "note": _last_note}


# ── the mesh's other end ─────────────────────────────────────────────────────

## EVERY TRACK EVENT ARRIVES HERE and the phone answers by itself. There is no
## approval sheet on this road and there is one thing that makes that safe: the
## bytes are hashed before they are believed, so the worst a stranger can do is
## spend a phone's radio and be thrown away with a sentence. Returns a short
## line for the log, or "" when the event was not ours.
func on_event(src: String, kind: String, body: Dictionary) -> String:
	if src == fabric_id and fabric_id != "":
		return ""
	match kind:
		KIND_OFFER:
			return _on_offer(src, offer_of(body))
		KIND_WANT:
			return _on_want(src, want_of(body))
		KIND_CHUNK:
			return _on_chunk(src, chunk_of(body))
	return ""


## THE DEDUP, and it is the reason the hash is the name. A phone that already
## holds these bytes says nothing at all — not a refusal, not a want, nothing.
## A room of six phones that all have the song is a room with no traffic in it.
func _on_offer(src: String, o: Dictionary) -> String:
	if o.is_empty():
		_note_once("junk-offer:%s" % src, "%s sent something shaped like an offer "
			% src + "and it was not one")
		return ""
	var h := String(o["hash"])
	# THE QUIET CORRECT CASE, AND IT IS WHY THE FIELD LOG WAS EMPTY ON THE OTHER
	# PHONE. Two handsets off the same build hold the same baked song under the
	# same hash, so a perfectly delivered offer is deduped — the right answer, and
	# indistinguishable in a log from an offer that never arrived. It is a `noted`
	# line, never a spoken one: a room of six phones must still be silent.
	if holds(h):
		_note_once("held:%s" % h, "%s offered %s, which I already hold - saying nothing"
			% [_short(src), _short(h)])
		return ""
	if _getting.has(h):
		_note_once("getting:%s" % h, "%s offered %s, which is already on its way here"
			% [_short(src), _short(h)])
		return ""
	var size := int(o["size"])
	var count := int(o["chunks"])
	var name := String(o["name"])
	if size <= 0 or size > MAX_TRACK_BYTES or count != chunk_count_for(size):
		_note("%s offered a track whose size and chunk count disagree" % src)
		return "offer refused - the numbers do not add up"
	if not is_playable(name):
		_note("%s offered %s, which is not a song" % [src, name])
		return "offer refused - not a song"
	_getting[h] = _fresh(src, name, size, count)
	_ask_next(h)
	return "pulling %s from %s" % [name, src]


func _fresh(src: String, name: String, size: int, count: int) -> Dictionary:
	return {"src": src, "name": name, "size": size, "count": count,
		"chunks": {}, "asked": [], "due_ms": 0, "retries": 0, "milestone": 0}


## SERVE WHAT WAS ASKED FOR, and only that. A want for a track this phone is not
## serving is not an error and gets no answer: the asker heard somebody else's
## offer relayed through here.
func _on_want(_src: String, w: Dictionary) -> String:
	if w.is_empty():
		return ""
	var h := String(w["hash"])
	if not _serving.has(h):
		_note_once("notserving:%s" % h,
			"somebody wants %s and I am not serving it" % _short(h))
		return ""
	var s: Dictionary = _serving[h]
	s["last_ms"] = _now()
	var idx: Variant = w["chunks"]
	if not (idx is Array):
		return ""
	var sent := 0
	for raw: Variant in (idx as Array):
		var i := int(raw)
		var piece := slice_of(s["bytes"], i)
		if piece.is_empty():
			continue
		wants_send.emit(KIND_CHUNK, make_chunk(h, i, piece), MOVE_TTL)
		sent += 1
		_served_chunks += 1
	return "" if sent == 0 else "sent %d chunks of %s" % [sent, s["name"]]


func _on_chunk(src: String, c: Dictionary) -> String:
	if c.is_empty():
		return ""
	var h := String(c["hash"])
	if not _getting.has(h):
		_note_once("stray:%s" % h,
			"chunks for %s are arriving and I am not pulling it" % _short(h))
		return ""
	var g: Dictionary = _getting[h]
	# ONE HOLDER PER TRANSFER. A second phone answering the same want would
	# double every byte for no gain, and a chunk from a phone we never asked is
	# a chunk we have no reason to trust the index of.
	if String(g["src"]) != src:
		return ""
	var i := int(c["index"])
	if i < 0 or i >= int(g["count"]):
		return ""
	var data := Marshalls.base64_to_raw(String(c["data"]))
	if data.is_empty():
		return ""
	var chunks: Dictionary = g["chunks"]
	if chunks.has(i):
		return ""
	chunks[i] = data
	(g["asked"] as Array).erase(i)
	_maybe_milestone(h, g)
	if chunks.size() >= int(g["count"]):
		return _finish(h, g)
	# The window slides only when it has emptied: a partly-answered window that
	# re-asked on every chunk would ask for the same index three times.
	if (g["asked"] as Array).is_empty():
		_ask_next(h)
	return ""


## THE VERIFICATION, and it is the whole safety of this feature. Reassembled
## bytes are hashed and compared to the hash the offer advertised. A mismatch is
## not repaired and not retried — a wrong file is a wrong file — it is thrown
## away and said out loud.
func _finish(h: String, g: Dictionary) -> String:
	_getting.erase(h)
	var bytes := join_chunks(g["chunks"], int(g["count"]))
	if bytes.size() != int(g["size"]) or hash_bytes(bytes) != h:
		_rejected += 1
		_note("%s's %s hashed wrong - %d bytes thrown away"
			% [g["src"], g["name"], bytes.size()])
		_say("that song came through broken - I threw it away")
		return "track rejected - hash mismatch"
	var name := String(g["name"])
	if store != null and store.has_method("save"):
		if not store.save(h, ext_of(name), bytes):
			_rejected += 1
			_say("the song arrived but I could not keep it")
			return "track verified but not stored"
	_held[h] = name
	# A VERIFIED ARRIVAL IS THE NEWEST THING THIS PHONE HOLDS, so it becomes what
	# the next rave names — see [_current]. Only here, and only after the hash
	# matched: a song that came through broken never becomes anybody's current one.
	_current = h
	# Serve it onward. A phone that received a song is a phone that can hand it
	# to the next one through the door, which is what makes this a mesh rather
	# than a download.
	_serving[h] = {"name": name, "ext": ext_of(name), "bytes": bytes,
		"size": bytes.size(), "last_ms": _now()}
	_arrived += 1
	arrived.emit(h, name, bytes.size())
	_say("the song arrived - %d kilobytes of it" % (bytes.size() / 1024))
	return "track %s complete" % name


# ── the clock's half: windows, re-asks, and giving up ────────────────────────

## Called every frame by main.gd with the same monotonic milliseconds everything
## else reads. Takes the time rather than asking for it, exactly as
## `ChirpSync.tick` does, so the suite drives a whole timeout by hand.
func tick(now: int) -> void:
	for h in _getting.keys():
		var g: Dictionary = _getting[h]
		if (g["asked"] as Array).is_empty() or now < int(g["due_ms"]):
			continue
		g["retries"] = int(g["retries"]) + 1
		if int(g["retries"]) > RETRY_LIMIT:
			var name := String(g["name"])
			var pct := _percent(g)
			_getting.erase(h)
			_note("gave up on %s after %d re-asks at %d%%"
				% [name, RETRY_LIMIT, pct])
			_say("%s stopped sending - I only got %d%% of the song"
				% [_short(String(g["src"])), pct])
			continue
		_note("re-asking %s for %d chunks of %s"
			% [_short(String(g["src"])), (g["asked"] as Array).size(), g["name"]])
		_send_want(h, g, g["asked"] as Array, now)
	for h in _serving.keys():
		if _held.has(h) and now - int((_serving[h] as Dictionary)["last_ms"]) > SERVE_IDLE_MS:
			# The bytes go, the hash stays: this phone still HOLDS the track (it
			# is on disk), it has just stopped keeping six megabytes warm for a
			# room that stopped asking.
			_serving.erase(h)


## The next window of missing indices, in order. Order matters only for a human
## reading a log — the receiver does not care — but a transfer that asks for
## chunk 3 before chunk 900 is a transfer somebody can follow.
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
	_send_want(h, g, want, _now())


func _send_want(_h: String, g: Dictionary, indices: Array, now: int) -> void:
	g["asked"] = indices.duplicate()
	g["due_ms"] = now + RETRY_MS
	wants_send.emit(KIND_WANT, make_want(_h, indices), MOVE_TTL)


func _percent(g: Dictionary) -> int:
	var count := int(g["count"])
	if count <= 0:
		return 0
	return int(float((g["chunks"] as Dictionary).size()) * 100.0 / float(count))


## PROGRESS IS NOTED, NEVER SPOKEN. Four sentences out of a phone's mouth for one
## song is not honesty, it is a phone talking over the party it is preparing for.
func _maybe_milestone(_h: String, g: Dictionary) -> void:
	var pct := _percent(g)
	var done := int(g["milestone"])
	for m: int in MILESTONES:
		if pct >= m and done < m:
			g["milestone"] = m
			done = m
			_note("%s is %d%% here" % [g["name"], m])


func _short(id: String) -> String:
	return id.substr(0, 6) if id.length() > 6 else id


func _say(line: String) -> String:
	_last_line = line
	said.emit(line)
	return line


func _note(line: String) -> void:
	_last_note = line
	noted.emit(line)


## A NOTE THAT MAY NOT REPEAT. The quiet branches on the receive road are the
## ones a field log needed and they are also the ones a chunk storm would print
## nine hundred times; keyed once per reason per hash, a transfer costs one line
## and a log stays readable.
func _note_once(key: String, line: String) -> void:
	if _noted_keys.has(key):
		return
	_noted_keys[key] = true
	_note(line)


func _refuse(line: String) -> String:
	_say(line)
	return line
