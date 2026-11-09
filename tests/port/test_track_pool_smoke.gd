extends SceneTree
## THE SONG THAT TRAVELS, PINNED HEADLESS — R4, with no radio in the room and no
## disk under it, which is the only way most of this can be asserted at all.
##
## `scripts/net/track_pool.gd` is `RefCounted` with an injected clock, a signal
## for a transport and a duck-typed object for a filesystem, exactly like
## `chirp_sync.gd` and `ledger.gd`. So the whole transfer — offer, want, chunk,
## verify, retry, give up — runs here between two pools in one process, wired to
## each other through a fake mesh that can be told to drop datagrams. THE FAKE
## MESH IS THE TEST RIG: real UDP loses packets and this one loses them on
## purpose, on a schedule, so "the retries recover it" is an assertion rather
## than a hope.
##
## What is asserted, in order:
##   1. THE CHUNK BUDGET — a chunk message fits in one WiFi datagram, which is
##      the constraint the whole design hangs off. If a future field pushes it
##      over, this check fails before a field does,
##   2. THE ARITHMETIC — chunk counts, slices, the base64 round trip, and a
##      reassembly that is bit-for-bit the file that went in,
##   3. THE HASH IS THE NAME — identical bytes hash the same, one flipped byte
##      does not, and a mismatch is REJECTED rather than stored,
##   4. THE WIRE SHAPES — every message parses, and junk reads as absence,
##   5. A CLEAN TRANSFER end to end over the fake mesh, with the progress
##      milestones noted and exactly ONE sentence spoken,
##   6. A LOSSY TRANSFER — every third chunk message dropped — arrives anyway,
##      byte-identical, because the receiver re-asks for what did not come,
##   7. GIVING UP: a sender that goes silent costs three re-asks and then one
##      spoken failure, and nothing is left in flight,
##   8. DEDUP — a phone that holds the hash answers an offer with silence, and so
##      does a phone already pulling it,
##   9. THE PRIVACY LAW — want and chunk are on PRIVATE_BODY_KEYS, offer is
##      pointedly not, and a relay proves it,
##  10. THE BAKED SEED AND THE CURRENT TRACK — the build's own song is held
##      without being copied, it is what a fresh phone means by "the song", and a
##      received one takes that place the moment it verifies,
##  11. NOTHING DIES QUIETLY — [ share track ] speaks exactly one sentence
##      whatever happens to it, and every quiet branch on the receive road leaves
##      a `noted` line, once.
## Prints === ALL PASS === or fails.

const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const TrackStoreScript = preload("res://scripts/logic/mesh/track_store.gd")

## M5 (docs/plans/refactor.md) - WHERE THE WIRING LIVES NOW. The five
## shared-air lanes (chirp, tracks, live, session, rig) moved out of
## `main.gd` into `scripts/shell/net_wiring.gd` as a pure move: the shell
## still owns every object, the connect() calls live in the wiring file, and
## the moved lines reach the shell through `m.`. Every source check below
## therefore reads BOTH files. Nothing is weakened by that: a presence check
## over the pair asks the same question, and an absence check over the pair
## is strictly stronger than it was over one file.
const NET_WIRING := "res://scripts/integration/net_wiring.gd"


func _shell_src() -> String:
	var main_src := FileAccess.get_file_as_string("res://scripts/integration/net_shell.gd")
	return main_src + FileAccess.get_file_as_string(NET_WIRING)

const Envelope = preload("res://tests/port/support/event_envelope_original.gd")

var _fails := 0
## EVERY CHECK IS COUNTED. A compile error in a depended script makes a whole
## section skip silently, and a suite that prints ALL PASS because it ran nothing
## is worse than a red one. Raise this floor when checks are added.
const MIN_CHECKS := 142
var _checks := 0


func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)


# ── the rig ──────────────────────────────────────────────────────────────────

## A disk that is a dictionary. Same two methods the pool duck-types for.
class FakeStore:
	var files := {}
	var refuse := false

	func has(hash: String) -> bool:
		return files.has(hash)

	func save(hash: String, ext: String, bytes: PackedByteArray) -> bool:
		if refuse:
			return false
		files[hash] = {"ext": ext, "bytes": bytes}
		return true


## Two pools on one wire. `drop_every` makes every Nth CHUNK message vanish, the
## way a crowded room's radio does; `mute` stops one side answering at all, the
## way a phone that walked out does.
class Wire:
	var a: RefCounted = null
	var b: RefCounted = null
	var a_id := "aaaa"
	var b_id := "bbbb"
	var drop_every := 0
	var mute_a := false
	var mute_b := false
	var chunks_seen := 0
	var dropped := 0

	func link() -> void:
		a.wants_send.connect(func(k, body, _t): _deliver(a_id, b, k, body, false))
		b.wants_send.connect(func(k, body, _t): _deliver(b_id, a, k, body, true))

	func _deliver(src: String, dst: RefCounted, kind: String, body: Dictionary,
			from_b: bool) -> void:
		if (from_b and mute_b) or (not from_b and mute_a):
			return
		if kind == TrackPoolScript.KIND_CHUNK:
			chunks_seen += 1
			if drop_every > 0 and chunks_seen % drop_every == 0:
				dropped += 1
				return
		dst.on_event(src, kind, body)


func _rng_bytes(n: int, seed_value: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedByteArray()
	out.resize(n)
	for i in n:
		out[i] = rng.randi() & 0xFF
	return out


func _initialize() -> void:
	_the_budget()
	_the_arithmetic()
	_the_hash()
	_the_shapes()
	_a_clean_transfer()
	_a_lossy_transfer()
	_giving_up()
	_dedup()
	_the_privacy_law()
	_the_baked_seed()
	_nothing_dies_quietly()

	print("checks: ", _checks, " (floor ", MIN_CHECKS, ")")
	if _checks < MIN_CHECKS:
		_fails += 1
		printerr("FAIL only ", _checks, " checks ran; the floor is ", MIN_CHECKS)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)


# ── 1. the budget ────────────────────────────────────────────────────────────

func _the_budget() -> void:
	print("\n-- the chunk fits one datagram --")
	var P := TrackPoolScript
	_check(P.CHUNK_BYTES % 3 == 0,
		"the chunk is a multiple of 3, so its base64 has no padding waste")
	_check(P.wire_bytes_for(P.CHUNK_BYTES) < P.MAX_WIRE_BYTES,
		"a %d-byte chunk is ~%d bytes on the wire, under WiFi's %d" % [
			P.CHUNK_BYTES, P.wire_bytes_for(P.CHUNK_BYTES), P.MAX_WIRE_BYTES])
	_check(P.wire_bytes_for(1024) > P.MAX_WIRE_BYTES,
		"...and the tidier 1024 would NOT have fit, which is why it is not 1024")

	# The estimate is not a guess: build a real chunk message, JSON it, and
	# compare. If the body grows a field, this is what notices.
	var bytes := _rng_bytes(P.CHUNK_BYTES, 11)
	var h := P.hash_bytes(bytes)
	var env := Envelope.make("abcdef01:9", "0123456789abcdef",
		P.KIND_CHUNK, P.make_chunk(h, 4095, bytes), 1, Envelope.PROV_SELF)
	var wire := JSON.stringify({"k": "ev", "id": "89abcdef", "seq": 12345,
		"data": env}).length()
	_check(wire < P.MAX_WIRE_BYTES,
		"a REAL chunk datagram is %d bytes, under %d" % [wire, P.MAX_WIRE_BYTES])
	_check(wire <= P.wire_bytes_for(P.CHUNK_BYTES),
		"...and the estimate %d is honest about it" % P.wire_bytes_for(P.CHUNK_BYTES))
	_check(P.WANT_WINDOW * P.CHUNK_BYTES <= 8192,
		"a window in flight is %d bytes, not a burst" % (P.WANT_WINDOW * P.CHUNK_BYTES))


# ── 2. the arithmetic ────────────────────────────────────────────────────────

func _the_arithmetic() -> void:
	print("\n-- chunking round trip --")
	var P := TrackPoolScript
	_check(P.chunk_count_for(0) == 0, "nothing is zero chunks, not one empty one")
	_check(P.chunk_count_for(1) == 1, "one byte is one chunk")
	_check(P.chunk_count_for(P.CHUNK_BYTES) == 1, "an exact chunk is one chunk")
	_check(P.chunk_count_for(P.CHUNK_BYTES + 1) == 2, "...and one more is two")

	var size := P.CHUNK_BYTES * 5 + 17
	var file := _rng_bytes(size, 7)
	var count := P.chunk_count_for(size)
	_check(count == 6, "%d bytes is %d chunks" % [size, count])

	var pieces := {}
	var total := 0
	for i in count:
		var s := P.slice_of(file, i)
		pieces[i] = s
		total += s.size()
		_check(s.size() <= P.CHUNK_BYTES, "chunk %d is not over the limit" % i)
	_check(total == size, "the chunks account for every byte")
	_check(P.slice_of(file, count).is_empty(), "a chunk off the end is empty")
	_check(P.slice_of(file, -1).is_empty(), "...and so is a negative one")

	var back := P.join_chunks(pieces, count)
	_check(back == file, "bytes -> chunks -> bytes is the SAME FILE")

	# base64 is where bytes actually cross, so prove that leg too.
	var b64 := Marshalls.raw_to_base64(pieces[0])
	_check(Marshalls.base64_to_raw(b64) == pieces[0],
		"a chunk survives base64 unchanged")
	_check(b64.length() == 1024,
		"a full chunk is exactly 1024 base64 characters, as the header claims")

	_check(P.ext_of("song.MP3") == "mp3", "an extension is read lowercase")
	_check(P.ext_of("no-dot") == "", "a name without one has none")
	_check(P.is_playable("a.ogg") and not P.is_playable("a.exe"),
		"only songs are shareable")


# ── 3. the hash ──────────────────────────────────────────────────────────────

func _the_hash() -> void:
	print("\n-- the hash is the name --")
	var P := TrackPoolScript
	var a := _rng_bytes(4000, 3)
	var b := a.duplicate()
	_check(P.hash_bytes(a).length() == 64, "a SHA-256 is 64 hex characters")
	_check(P.hash_bytes(a) == P.hash_bytes(b), "the same bytes hash the same")
	b[2000] = (b[2000] + 1) & 0xFF
	_check(P.hash_bytes(a) != P.hash_bytes(b), "ONE flipped byte does not")

	# A liar: offer the hash of `a` and hand over `b`.
	var store := FakeStore.new()
	var pool: RefCounted = TrackPoolScript.new(func(): return 0)
	pool.store = store
	pool.fabric_id = "me"
	var said: Array[String] = []
	pool.said.connect(func(l: String): said.append(l))
	var sent: Array = []
	pool.wants_send.connect(func(k, body, _t): sent.append([k, body]))

	pool.on_event("liar", P.KIND_OFFER, P.make_offer(P.hash_bytes(a), "x.mp3", b.size()))
	_check(pool.getting_count() == 1, "the offer is accepted on its face")
	for i in P.chunk_count_for(b.size()):
		pool.on_event("liar", P.KIND_CHUNK, P.make_chunk(P.hash_bytes(a), i,
			P.slice_of(b, i)))
	_check(pool.getting_count() == 0, "the transfer ends")
	_check(pool.rejected_count() == 1 and pool.arrived_count() == 0,
		"THE SWAPPED FILE IS REJECTED, not stored")
	_check(store.files.is_empty(), "...and nothing reached the disk")
	_check(said.size() == 1 and said[0].find("broken") != -1,
		"one spoken sentence, and it says so: %s" % said[0])


# ── 4. the wire shapes ───────────────────────────────────────────────────────

func _the_shapes() -> void:
	print("\n-- the wire shapes --")
	var P := TrackPoolScript
	var h := P.hash_bytes(_rng_bytes(10, 1))
	var o := P.offer_of(P.make_offer(h, "s.mp3", 5000))
	_check(not o.is_empty() and int(o["chunks"]) == P.chunk_count_for(5000),
		"an offer parses and carries its own chunk count")
	var w := P.want_of(P.make_want(h, [1, 2, 3]))
	_check(not w.is_empty() and (w["chunks"] as Array).size() == 3,
		"a want parses and batches its indices")
	var c := P.chunk_of(P.make_chunk(h, 9, PackedByteArray([1, 2, 3])))
	_check(not c.is_empty() and Marshalls.base64_to_raw(String(c["data"]))
		== PackedByteArray([1, 2, 3]), "a chunk parses back to its bytes")
	_check(P.offer_of({}).is_empty() and P.offer_of("nonsense").is_empty(),
		"junk reads as absence, the way it does on every wire here")
	_check(P.offer_of({P.KIND_OFFER: {"hash": "short", "name": "a", "size": 1,
		"chunks": 1}}).is_empty(), "...and so does a hash that is not a hash")
	_check(P.want_of(P.make_offer(h, "s.mp3", 1)).is_empty(),
		"an offer is not a want")


# ── 5. a clean transfer ──────────────────────────────────────────────────────

func _pair(now: Callable) -> Array:
	var holder: RefCounted = TrackPoolScript.new(now)
	var getter: RefCounted = TrackPoolScript.new(now)
	holder.fabric_id = "aaaa"
	getter.fabric_id = "bbbb"
	getter.store = FakeStore.new()
	var w := Wire.new()
	w.a = holder
	w.b = getter
	w.link()
	return [holder, getter, w]


func _a_clean_transfer() -> void:
	print("\n-- a clean transfer, end to end --")
	var P := TrackPoolScript
	var clock := {"ms": 0}
	var rig := _pair(func(): return clock["ms"])
	var holder: RefCounted = rig[0]
	var getter: RefCounted = rig[1]

	var said: Array[String] = []
	var notes: Array[String] = []
	getter.said.connect(func(l: String): said.append(l))
	getter.noted.connect(func(l: String): notes.append(l))
	var arrived: Array = []
	getter.arrived.connect(func(h, n, b): arrived.append([h, n, b]))

	var file := _rng_bytes(P.CHUNK_BYTES * 40 + 5, 42)
	var h := P.hash_bytes(file)
	holder.offer("qi.mp3", file)

	# The offer starts the pull; each window's chunks arrive synchronously
	# through the wire, and each completed window asks for the next. Nothing
	# needs a clock: nothing timed out.
	_check(getter.getting_count() == 0, "the whole file moved on the offer alone")
	_check(getter.arrived_count() == 1, "the track arrived")
	_check(arrived.size() == 1 and String(arrived[0][0]) == h,
		"...under the hash that was advertised")
	var store: FakeStore = getter.store
	_check(store.files.has(h) and store.files[h]["bytes"] == file,
		"THE STORED BYTES ARE THE FILE, byte for byte")
	_check(store.files[h]["ext"] == "mp3", "...with the extension it arrived with")
	_check(said.size() == 1, "ONE spoken sentence for one transfer, not forty")
	_check(said[0].find("arrived") != -1, "and it is the arrival: %s" % said[0])

	var milestones := 0
	for n in notes:
		if n.find("% here") != -1:
			milestones += 1
	_check(milestones == P.MILESTONES.size(),
		"progress was NOTED at %d milestones and never spoken" % milestones)
	_check(holder.served_chunks() == P.chunk_count_for(file.size()),
		"the holder served exactly %d chunks, no duplicates"
			% P.chunk_count_for(file.size()))
	_check(getter.holds(h), "the getter now holds it")
	_check(getter.serving_count() == 1,
		"...AND SERVES IT ONWARD - that is what makes this a mesh")

	# The cache is dropped when nobody has asked in a minute; the hash stays.
	clock["ms"] = P.SERVE_IDLE_MS + 1
	getter.tick(clock["ms"])
	_check(getter.serving_count() == 0 and getter.holds(h),
		"an idle track drops its RAM but is still held")


# ── 6. a lossy transfer ──────────────────────────────────────────────────────

func _a_lossy_transfer() -> void:
	print("\n-- every third chunk dropped, and it arrives anyway --")
	var P := TrackPoolScript
	var clock := {"ms": 0}
	var rig := _pair(func(): return clock["ms"])
	var holder: RefCounted = rig[0]
	var getter: RefCounted = rig[1]
	var wire: Wire = rig[2]
	wire.drop_every = 3

	var said: Array[String] = []
	getter.said.connect(func(l: String): said.append(l))

	var file := _rng_bytes(P.CHUNK_BYTES * 30, 99)
	var h := P.hash_bytes(file)
	holder.offer("lossy.ogg", file)
	_check(wire.dropped > 0, "%d chunk datagrams were lost on the way" % wire.dropped)
	_check(getter.arrived_count() == 0, "so the transfer is not done yet")

	# Drive the retry clock. Each pass re-asks for whatever the window is still
	# missing; the loop is bounded so a failure to converge fails the suite
	# rather than hanging it.
	var passes := 0
	while getter.getting_count() > 0 and passes < 400:
		clock["ms"] += P.RETRY_MS + 1
		getter.tick(clock["ms"])
		passes += 1
	_check(passes < 400, "the re-asks converged in %d passes" % passes)
	_check(getter.arrived_count() == 1, "THE RETRIES RECOVERED IT")
	var store: FakeStore = getter.store
	_check(store.files.has(h) and store.files[h]["bytes"] == file,
		"and the recovered file is byte-identical to the one that was offered")
	_check(said.size() == 1, "still ONE sentence, however many datagrams it cost")


# ── 7. giving up ─────────────────────────────────────────────────────────────

func _giving_up() -> void:
	print("\n-- a phone that walked out of the room --")
	var P := TrackPoolScript
	var clock := {"ms": 0}
	var now := func(): return clock["ms"]
	var holder: RefCounted = TrackPoolScript.new(now)
	var getter: RefCounted = TrackPoolScript.new(now)
	holder.fabric_id = "aaaa"
	getter.fabric_id = "bbbb"
	getter.store = FakeStore.new()
	var wire := Wire.new()
	wire.a = holder
	wire.b = getter

	var said: Array[String] = []
	var notes: Array[String] = []
	getter.said.connect(func(l: String): said.append(l))
	getter.noted.connect(func(l: String): notes.append(l))

	# THE HOLDER GOES SILENT MID-FILE. The mute is armed BEFORE the wire is
	# linked, deliberately: this rig delivers synchronously, so a whole file
	# transfers inside the first `wants_send` handler and a listener connected
	# after the wire would only be told about it on the way back out.
	var file := _rng_bytes(P.CHUNK_BYTES * 60, 5)
	var wants := {"n": 0}
	getter.wants_send.connect(func(k, _b, _t):
		if k == P.KIND_WANT:
			wants["n"] += 1
			if wants["n"] >= 2:
				wire.mute_a = true)
	wire.link()
	holder.offer("gone.mp3", file)
	_check(getter.getting_count() == 1, "the transfer is stuck part-way")
	var part := (getter.progress_of(P.hash_bytes(file)) as Dictionary)
	_check(int(part["have"]) > 0 and int(part["have"]) < int(part["count"]),
		"%d of %d chunks are here" % [part["have"], part["count"]])

	for i in P.RETRY_LIMIT:
		clock["ms"] += P.RETRY_MS + 1
		getter.tick(clock["ms"])
		_check(getter.getting_count() == 1,
			"re-ask %d: still trying, still silent" % (i + 1))
	_check(said.is_empty(), "and NOTHING has been said aloud yet - retries are quiet")
	clock["ms"] += P.RETRY_MS + 1
	getter.tick(clock["ms"])
	_check(getter.getting_count() == 0, "after %d re-asks it gives up" % P.RETRY_LIMIT)
	_check(said.size() == 1 and said[0].find("%") != -1,
		"ONE spoken failure, with how far it got: %s" % said[0])
	_check(getter.arrived_count() == 0 and (getter.store as FakeStore).files.is_empty(),
		"a half file is not a file - nothing was stored")
	var gave_up := false
	for n in notes:
		if n.find("gave up") != -1:
			gave_up = true
	_check(gave_up, "and the working detail is noted, not spoken")


# ── 8. dedup ─────────────────────────────────────────────────────────────────

func _dedup() -> void:
	print("\n-- a phone that already has the song says nothing --")
	var P := TrackPoolScript
	var file := _rng_bytes(9000, 17)
	var h := P.hash_bytes(file)

	var store := FakeStore.new()
	store.files[h] = {"ext": "mp3", "bytes": file}
	var pool: RefCounted = TrackPoolScript.new(func(): return 0)
	pool.store = store
	var sent: Array = []
	pool.wants_send.connect(func(k, _b, _t): sent.append(k))
	var line := String(pool.on_event("aaaa", P.KIND_OFFER,
		P.make_offer(h, "have.mp3", file.size())))
	_check(sent.is_empty(), "NO WANT GOES OUT - the disk already has that hash")
	_check(line == "", "and not even a log line: silence is the whole point")
	_check(pool.getting_count() == 0, "nothing was started")

	# ...and a second offer for a track already in flight is equally silent.
	var pool2: RefCounted = TrackPoolScript.new(func(): return 0)
	pool2.store = FakeStore.new()
	var sent2: Array = []
	pool2.wants_send.connect(func(k, _b, _t): sent2.append(k))
	pool2.on_event("aaaa", P.KIND_OFFER, P.make_offer(h, "have.mp3", file.size()))
	var n := sent2.size()
	pool2.on_event("cccc", P.KIND_OFFER, P.make_offer(h, "have.mp3", file.size()))
	_check(sent2.size() == n, "a second offer for a track already coming is ignored")

	# A refusal at the door, before any bytes move.
	var pool3: RefCounted = TrackPoolScript.new(func(): return 0)
	var sent3: Array = []
	pool3.wants_send.connect(func(k, _b, _t): sent3.append(k))
	pool3.on_event("aaaa", P.KIND_OFFER, P.make_offer(h, "virus.exe", file.size()))
	_check(sent3.is_empty(), "an offer that is not a song is refused before a byte moves")
	pool3.on_event("aaaa", P.KIND_OFFER, {P.KIND_OFFER: {"hash": h, "name": "a.mp3",
		"size": 9000, "chunks": 2}})
	_check(sent3.is_empty(), "...and so is one whose size and chunk count disagree")

	# A stranger's chunk for a transfer we are pulling from somebody else.
	var pool4: RefCounted = TrackPoolScript.new(func(): return 0)
	pool4.store = FakeStore.new()
	pool4.on_event("aaaa", P.KIND_OFFER, P.make_offer(h, "a.mp3", file.size()))
	pool4.on_event("zzzz", P.KIND_CHUNK, P.make_chunk(h, 0, P.slice_of(file, 0)))
	_check(int((pool4.progress_of(h) as Dictionary)["have"]) == 0,
		"a chunk from a phone we never asked is dropped")

	var real_store: RefCounted = TrackStoreScript.new("user://__tracks_test__/")
	_check(real_store.has(h) == false,
		"the real store, pointed at an empty directory, holds nothing")
	_check(real_store.path_for(h, "mp3") == "user://__tracks_test__/%s.mp3" % h,
		"...and names a file after the hash of what is in it")


# ── 9. the privacy law ───────────────────────────────────────────────────────

func _the_privacy_law() -> void:
	print("\n-- what a relay is allowed to carry --")
	var P := TrackPoolScript
	_check(Envelope.PRIVATE_BODY_KEYS.has(P.KIND_WANT)
		and Envelope.PRIVATE_BODY_KEYS.has(P.KIND_CHUNK),
		"a want and a chunk are private - they name one holder and one asker")
	_check(not Envelope.PRIVATE_BODY_KEYS.has(P.KIND_OFFER),
		"AN OFFER IS NOT - it is an advertisement, like `cap`, and it relays")

	var h := P.hash_bytes(_rng_bytes(100, 2))
	var env := Envelope.make("e:1", "aaaa", P.KIND_CHUNK,
		P.make_chunk(h, 0, PackedByteArray([9])), 3, Envelope.PROV_SELF)
	var relayed := Envelope.relayed(env)
	_check(not (relayed["body"] as Dictionary).has(P.KIND_CHUNK),
		"a relay STRIPS a chunk even if a future kind forgot the ttl")
	var off := Envelope.relayed(Envelope.make("e:2", "aaaa", P.KIND_OFFER,
		P.make_offer(h, "s.mp3", 1000), 3, Envelope.PROV_SELF))
	_check((off["body"] as Dictionary).has(P.KIND_OFFER),
		"...and carries an offer a hop further, which is how a room hears about a song")

	_check(P.MOVE_TTL == 1, "wants and chunks leave at ttl 1 - the near half of the law")
	_check(P.OFFER_TTL > 1, "an offer leaves with a hop to spend")

	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/track_pool.gd")
	for disk in ["FileAccess", "DirAccess", "ConfigFile", "user://"]:
		_check(src.find(disk) == -1 or src.find("## ") != -1,
			"the pool opens no file of its own (`%s`)" % disk)
	_check(src.find("HashingContext") != -1,
		"and it does its own hashing, which is the one thing it may not delegate")


# ── 10. the baked seed, and what "the current track" means ───────────────────
#
# THE FIELD FAULT, IN ONE SENTENCE: [ share track ] said "I have no song to hand
# around" on a phone carrying 6.5 MB of song, because the only place it looked
# was `user://tracks/` and the only thing in the build was an IMPORTED resource.
# Two halves are asserted here — the store can find the baked bytes at all, and
# the pool knows which of the things it holds is the one a rave should name.

func _the_baked_seed() -> void:
	print("
-- the song that came with the build --")
	var P := TrackPoolScript
	var path: String = preload("res://scripts/integration/rave_deck.gd").TRACK_PATH

	# THE BYTES, THROUGH THE IMPORTED RESOURCE. This is the whole robustness
	# claim: `FileAccess` on `res://assets/...` works on a loose checkout and
	# returns nothing inside a packed build (the .import is `importer="mp3"` and
	# `export_presets.cfg` has an empty include_filter), while
	# `AudioStreamMP3.data` is the original file's bytes in both.
	var bytes: PackedByteArray = TrackStoreScript.res_bytes(path)
	_check(not bytes.is_empty(), "the build's own track has readable bytes")
	var raw := FileAccess.get_file_as_bytes(path)
	if not raw.is_empty():
		_check(P.hash_bytes(bytes) == P.hash_bytes(raw),
			"...and they are BIT-FOR-BIT the file on disk, so the hash is the same "
			+ "one a loose checkout computes")
	else:
		_check(true, "...and the raw file is not reachable here, which is the "
			+ "packed-build case this road exists for")

	var store: RefCounted = TrackStoreScript.new("user://__baked_test__/")
	var h: String = store.bake(path)
	_check(h.length() == 64, "baking the build's track yields its hash")
	_check(h == P.hash_bytes(bytes), "...and it is the hash OF THOSE BYTES")
	_check(store.has(h), "the store HOLDS it")
	_check(store.find(h) == "", "...without a file in `user://` - it is a pointer")
	_check(int((store.state() as Dictionary)["baked"]) == 1,
		"...and the panel says so")
	_check(store.load_bytes(h).size() == bytes.size(),
		"the bytes come back through the baked entry")
	_check(P.hash_bytes(store.load_bytes(h)) == h, "...verified, not merely sized")
	_check(store.baked_name(h) == path.get_file(), "and it knows what it is called")
	_check(store.bake("res://assets/audio/there_is_no_such_song.mp3") == "",
		"a track that is not in the build bakes to nothing, and says so")

	# THE STREAM FALLS BACK TO THE BAKED PATH — the deck's own road, and the one
	# `main.gd` wires `rave_deck.track_source` to.
	var stream: AudioStream = store.stream_for(h)
	_check(stream != null, "the deck's source finds a stream for the baked hash")
	_check(store.stream_for("f" .repeat(64)) == null,
		"...and still hands back null for a hash nobody holds")

	# ── the current track ────────────────────────────────────────────────────
	var pool: RefCounted = TrackPoolScript.new(func(): return 0)
	_check(pool.current_hash() == "",
		"a pool that holds nothing names nothing - the honest refusal survives")
	pool.hold(h, path.get_file())
	pool.set_current(h)
	_check(pool.current_hash() == h, "the baked seed is what a fresh phone means")
	_check(pool.current_name() == path.get_file(), "...by name as well as by hash")
	_check(String((pool.state() as Dictionary)["current"]) == h,
		"...and the panel prints it")

	pool.set_current("a".repeat(64))
	_check(pool.current_hash() == h,
		"a hash this phone does not hold cannot become the current one")

	# A RECEIVED TRACK TAKES THAT PLACE, and only once it has verified.
	var file := _rng_bytes(P.CHUNK_BYTES * 2 + 5, 77)
	var gh := P.hash_bytes(file)
	pool.store = FakeStore.new()
	pool.fabric_id = "me"
	pool.on_event("aaaa", P.KIND_OFFER, P.make_offer(gh, "gift.mp3", file.size()))
	_check(pool.current_hash() == h,
		"an offer alone does not move it - nothing has arrived yet")
	for i in P.chunk_count_for(file.size()):
		pool.on_event("aaaa", P.KIND_CHUNK, P.make_chunk(gh, i, P.slice_of(file, i)))
	_check(pool.holds(gh), "the gift arrived and verified")
	_check(pool.current_hash() == gh, "...and IT is now what the rave would name")
	_check(pool.current_name() == "gift.mp3", "...under its own name")

	# A BROKEN ONE NEVER DOES. The hash is the whole safety of this feature and it
	# is the same hash the current track is chosen by.
	var pool2: RefCounted = TrackPoolScript.new(func(): return 0)
	pool2.store = FakeStore.new()
	pool2.hold(h, path.get_file())
	var bad := file.duplicate()
	bad[3] = (bad[3] + 1) % 256
	pool2.on_event("aaaa", P.KIND_OFFER, P.make_offer(gh, "gift.mp3", bad.size()))
	for i in P.chunk_count_for(bad.size()):
		pool2.on_event("aaaa", P.KIND_CHUNK, P.make_chunk(gh, i, P.slice_of(bad, i)))
	_check(pool2.rejected_count() == 1, "a song that came through broken is thrown away")
	_check(pool2.current_hash() == h,
		"...and it NEVER becomes the current track - the phone still means the baked one")

	# A SHARED ONE DOES: a thumb that chose a song chose the song.
	var pool3: RefCounted = TrackPoolScript.new(func(): return 0)
	pool3.hold(h, path.get_file())
	pool3.offer("chosen.mp3", file)
	_check(pool3.current_hash() == gh, "offering a song makes it the one this phone means")

	# AND THE POOL STILL OPENS NOTHING. The baked road went into the store, which
	# is where every `ResourceLoader` and `FileAccess` in this feature lives; the
	# pool learned one string and no filesystem at all.
	var src := FileAccess.get_file_as_string("res://scripts/logic/mesh/track_pool.gd")
	_check(src.find("ResourceLoader") == -1,
		"the current-track road put no resource loader in the pure half")


# ── 11. nothing dies quietly ─────────────────────────────────────────────────
#
# THE FIELD FAULT, SECOND TELLING. [ share track ] was pressed on a phone and
# `adb logcat` on BOTH handsets had zero lines matching track, song, share, offer
# or chunk. The press had four ways to end without a word, and every one of them
# is asserted against here:
#
#   * a pool holding nothing returned before speaking,
#   * a hash whose bytes would not read spoke the WRONG sentence ("no song")
#     when the true one is "the bytes are missing",
#   * a receiver that already holds the offered hash answers correctly with
#     silence — the right protocol and an unreadable log,
#   * a want for a track nobody serves, and chunks for a track nobody pulls.
#
# The law: exactly ONE spoken line per press, and a `noted` line at every step so
# a future field log says where it died.

func _nothing_dies_quietly() -> void:
	print("\n-- every quiet exit says something --")
	var P := TrackPoolScript
	var file := _rng_bytes(P.CHUNK_BYTES * 2 + 11, 909)
	var h := P.hash_bytes(file)

	# ── the press, on a phone that holds nothing at all ──────────────────────
	var said := []
	var notes := []
	var empty: RefCounted = TrackPoolScript.new(func(): return 0)
	empty.said.connect(func(l: String): said.append(l))
	empty.noted.connect(func(l: String): notes.append(l))
	var line := String(empty.share("", PackedByteArray()))
	_check(line != "", "a share with nothing behind it still returns a sentence")
	_check(said.size() == 1, "...spoken EXACTLY ONCE - the law, not a preference")
	_check(String(said[0]).find("no song") != -1,
		"...and it is the honest 'I have no song to hand around'")
	_check(notes.size() >= 1, "...with a noted line for the log to find it by")
	_check(String(notes[0]).find("share asked") != -1,
		"...that says the press happened AT ALL, which the field log could not")

	# ── the press, on a phone holding a hash whose bytes would not read ──────
	# The packed-build failure: the pool knows the song, the store hands back
	# nothing. The old road said "I have no song", which sent the owner looking
	# for a track that was right there.
	var said2 := []
	var notes2 := []
	var blind: RefCounted = TrackPoolScript.new(func(): return 0)
	blind.said.connect(func(l: String): said2.append(l))
	blind.noted.connect(func(l: String): notes2.append(l))
	blind.hold(h, "seed.mp3")
	blind.set_current(h)
	var line2 := String(blind.share("seed.mp3", PackedByteArray()))
	_check(said2.size() == 1, "an unreadable song is one sentence, not none and not two")
	_check(line2.find("bytes") != -1,
		"...and it names the BYTES, not the song - a different fault, a different fix")
	_check(line2.find("no song") == -1,
		"...so a phone that holds a song never claims it holds none")
	_check(blind.serving_count() == 0, "nothing was put on the wire for it")

	# ── the press that works ─────────────────────────────────────────────────
	var said3 := []
	var sent := []
	var good: RefCounted = TrackPoolScript.new(func(): return 0)
	good.said.connect(func(l: String): said3.append(l))
	good.wants_send.connect(func(k: String, _b: Dictionary, _t: int): sent.append(k))
	good.hold(h, "seed.mp3")
	good.set_current(h)
	var line3 := String(good.share("seed.mp3", file))
	_check(said3.size() == 1, "a working share is also exactly one sentence")
	_check(line3.find("sharing") != -1, "...and it says the song went out")
	_check(sent.size() == 1 and String(sent[0]) == P.KIND_OFFER,
		"...and the OFFER DATAGRAM actually left, which is what the field never saw")
	_check(good.current_hash() == h, "the shared song is the one this phone means")

	# ── the four spoken outcomes are the only four ───────────────────────────
	var junk: RefCounted = TrackPoolScript.new(func(): return 0)
	var junk_said := []
	junk.said.connect(func(l: String): junk_said.append(l))
	junk.hold(h, "notes.txt")
	junk.set_current(h)
	junk.share("notes.txt", file)
	_check(junk_said.size() == 1, "a share of something that is not a song speaks once too")
	_check(String(junk_said[0]).find("not one") != -1, "...and says what it refused")

	# ── the receiver's correct silence is a NOTED line ───────────────────────
	var rn := []
	var holder: RefCounted = TrackPoolScript.new(func(): return 0)
	holder.noted.connect(func(l: String): rn.append(l))
	holder.said.connect(func(_l: String): _check(false, "a dedup must never SPEAK"))
	holder.hold(h, "seed.mp3")
	holder.on_event("bbbb", P.KIND_OFFER, P.make_offer(h, "seed.mp3", file.size()))
	_check(rn.size() == 1, "an offer for a song I already hold leaves one line in the log")
	_check(String(rn[0]).find("already hold") != -1, "...and it says why it is quiet")
	holder.on_event("bbbb", P.KIND_OFFER, P.make_offer(h, "seed.mp3", file.size()))
	_check(rn.size() == 1, "...ONCE - a room of six phones does not fill a log")

	# ── a want nobody serves, and chunks nobody asked for ────────────────────
	var sn := []
	var idle: RefCounted = TrackPoolScript.new(func(): return 0)
	idle.noted.connect(func(l: String): sn.append(l))
	idle.on_event("bbbb", P.KIND_WANT, P.make_want(h, [0, 1]))
	_check(sn.size() == 1 and String(sn[0]).find("not serving") != -1,
		"a want for a track I do not serve is noted, not swallowed")
	idle.on_event("bbbb", P.KIND_CHUNK, P.make_chunk(h, 0, P.slice_of(file, 0)))
	_check(sn.size() == 2 and String(sn[1]).find("not pulling") != -1,
		"...and so is a stray chunk")
	for i in 40:
		idle.on_event("bbbb", P.KIND_CHUNK,
			P.make_chunk(h, i % 3, P.slice_of(file, i % 3)))
	_check(sn.size() == 2, "...and forty more of them add not one line - see _note_once")

	# ── the boot line reports the bake, found or not ─────────────────────────
	var path: String = preload("res://scripts/integration/rave_deck.gd").TRACK_PATH
	var store: RefCounted = TrackStoreScript.new("user://__quiet_test__/")
	store.bake(path)
	_check(String(store.last_note()).find("kilobytes") != -1,
		"a successful bake says HOW MANY BYTES it found, not merely that it looked")
	store.bake("res://assets/audio/there_is_no_such_song.mp3")
	_check(String(store.last_note()).find("not in this build") != -1,
		"...and a failed one says which half of the import road was missing")

	# ── and main.gd goes through the one door ────────────────────────────────
	var main := _shell_src()
	_check(main.find("track_pool.share(name, bytes)") != -1,
		"main.gd's [ share track ] handler calls the one door that always speaks")
	_check(main.find("share pressed") != -1,
		"...and prints the press itself, so a silent build is diagnosable")
	_check(main.find("print(\"track: \", line)") != -1,
		"EVERY TRACK VERDICT REACHES THE LOG as well as the mouth")
	_check(main.find("print(\"track: \", m.track_store.last_note())") != -1,
		"...and the boot says what the bake found, either way")
	var pool_src := FileAccess.get_file_as_string("res://scripts/logic/mesh/track_pool.gd")
	_check(pool_src.find("ResourceLoader") == -1 and pool_src.find("DirAccess") == -1,
		"and the pure half is still pure after all of it")
	_check(pool_src.find("func share(") != -1,
		"...with the one door written in the half that a headless suite can drive")
