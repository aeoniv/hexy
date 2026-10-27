extends SceneTree
const Pool := preload("res://scripts/logic/mesh/track_pool.gd")
var checks := 0
var failures := 0
var phones: Dictionary = {}
var members: Dictionary = {}
var queue: Array = []
var capture: Array = []
var answers: Array = []

func check(ok: bool, label: String) -> void:
	checks += 1
	if ok:
		print("PASS: ", label)
	if not ok:
		failures += 1
		printerr("FAIL: ", label)

func reset() -> void:
	phones = {"a": Pool.new(), "b": Pool.new(), "c": Pool.new()}
	members = {"a": ["b"], "b": ["a", "c"], "c": ["a", "b"]}
	queue.clear()
	capture.clear()
	answers.clear()

func put(src: String, result: Dictionary) -> Dictionary:
	answers.append(result)
	for row: Dictionary in result.send:
		check(members[src].has(row.to), "every destination is joined")
		var packet := {"src": src, "to": row.to, "msg": JSON.parse_string(JSON.stringify(row.msg))}
		capture.append(packet.duplicate(true))
		queue.append(packet)
	return result

## Pick any packet, drop it or deliver later. Every hop crosses JSON.
func deliver(now: int, index: int = 0, drop: bool = false) -> Dictionary:
	var packet: Dictionary = queue[index]
	queue.remove_at(index)
	if drop:
		return {}
	return put(packet.to, phones[packet.to].on_event(packet.src, packet.msg, members[packet.to], now))

# JSON represents numeric fields as floats; compare integer piece indices.
func wanted_indices() -> Array:
	var indices: Array = []
	for value: Variant in queue[0].msg.track_want.chunks:
		indices.append(int(value))
	return indices

func drain(now: int) -> void:
	var limit := 1000
	while not queue.is_empty() and limit > 0:
		deliver(now, queue.size() - 1)
		limit -= 1
	check(limit > 0, "exchange terminates")

func bytes_of(size: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(size)
	for i in size:
		bytes[i] = (i * 17 + i / 251) % 256
	return bytes

func offered(size: int = 9001) -> String:
	var result: Dictionary = phones.a.offer("room.OGG", bytes_of(size), members.a, 0)
	put("a", result)
	return result.hash

func bad(msg: Dictionary, reason: String) -> void:
	var result: Dictionary = phones.b.on_event("a", JSON.parse_string(JSON.stringify(msg)), members.b, 0)
	check(not result.ok and reason in result.reason and result.send.is_empty(), reason)

func _initialize() -> void:
	test_exchange()
	test_retries()
	test_validation()
	test_corrupt()
	test_authorization_and_idle()
	check(Pool.wire_bytes_for(768) == 1344 and Pool.wire_bytes_for(768) <= 1472, "768 bytes fit source wire budget")
	check(Pool.wire_bytes_for(1024) == 1688 and Pool.wire_bytes_for(1024) > 1472, "1024 exceeds source budget")
	check(Pool.wire_bytes_for(1) == 324 and Pool.wire_bytes_for(4) == 328, "base64 sizing rounds up")
	print("TOTAL track_pool: %d checks, %d failed" % [checks, failures])
	quit(1 if failures else 0)

func test_exchange() -> void:
	reset()
	var h := offered() # 12 pieces, including a short final piece.
	check(capture[0].msg.ttl == 2, "offer TTL is two hops")
	deliver(0) # offer -> window
	check(wanted_indices() == [0, 1, 2, 3, 4, 5, 6, 7], "first window is eight")
	check(queue[0].msg.ttl == 1, "want TTL is one hop")
	deliver(0) # window -> eight pieces
	check(queue[0].msg.ttl == 1 and queue[0].msg.track_chunk.data is String, "piece TTL one and base64 text")
	# Deliver six of twelve in reverse order; the remaining two in this window
	# are lost. Readiness is queried after actual reception, never by insertion.
	for i in 6:
		deliver(10 + i, queue.size() - 1)
	check(phones.b.status(h).received == 6 and not phones.b.ready(h), "half a file is not ready")
	deliver(20, 0, true)
	deliver(20, 0, true)
	check(phones.b.tick(2499, members.b).send.is_empty(), "no retry before 2500")
	put("b", phones.b.tick(2500, members.b))
	check(queue.size() == 1 and wanted_indices() == [0, 1], "retry asks only lost pieces")
	drain(2501)
	check(phones.b.ready(h) and not phones.b.status(h).receiving, "shuffled lost delayed transfer completes")
	var completed: Dictionary = {}
	for r: Dictionary in answers:
		if r.has("completed"):
			completed = r.completed
	check(not completed.is_empty() and completed.bytes == bytes_of(9001), "verified bytes equal original file")
	check(Pool.hash_bytes(completed.bytes) == h, "assembled sha256 equals offer")
	# Duplicates neither restart the transfer nor expose a partial completion.
	bad(Pool.make_chunk(h, 0, Pool.slice_of(bytes_of(9001), 0)), "no transfer")
	check(phones.b.on_event("a", Pool.make_offer(h, "room.ogg", 9001), members.b, 2600).send.is_empty(), "held offer deduplicates")

func test_retries() -> void:
	reset()
	var h := offered()
	deliver(0)
	deliver(0, 0, true) # lose the original want
	for n in range(1, 4):
		put("b", phones.b.tick(n * 2500, members.b))
		check(queue.size() == 1 and phones.b.status(h).retries == n, "exactly three re-asks")
		deliver(n * 2500, 0, true)
	check(phones.b.tick(9999, members.b).failed.is_empty(), "third re-ask has a full deadline")
	var ended: Dictionary = phones.b.tick(10000, members.b)
	check(not ended.ok and ended.failed.size() == 1 and "3 re-asks" in ended.reason, "fourth deadline states exhaustion")
	check(not phones.b.ready(h) and not phones.b.status(h).receiving and phones.b.status(h).received == 0, "exhaustion removes partial transfer")
	check(phones.b.tick(20000, members.b).failed.is_empty(), "failure reported only once")
	put("a", phones.a.offer("room.ogg", bytes_of(9001), members.a, 20001))
	drain(20001)
	check(phones.b.ready(h), "fresh offer after exhaustion succeeds")

func test_validation() -> void:
	reset()
	var fresh := Pool.hash_bytes(bytes_of(29))
	bad(Pool.make_offer(fresh, "large.mp3", Pool.MAX_TRACK_BYTES + 1), "invalid track size")
	check(not phones.b.status(fresh).receiving, "oversize uses fresh hash and starts no transfer")
	bad(Pool.make_offer(fresh, "empty.wav", 0), "invalid track size")
	for hash in ["f".repeat(63), "A".repeat(64), "g".repeat(64)]:
		bad(Pool.make_offer(hash, "song.wav", 29), "invalid sha256")
	for name in ["song.flac", "song.m4a", "song.txt", "song", "song."]:
		bad(Pool.make_offer(fresh, name, 29), "not a playable")
	var wrong_count := Pool.make_offer(fresh, "song.wav", 29)
	wrong_count.track_offer.chunks = 2
	bad(wrong_count, "invalid chunk count")
	var expired := Pool.make_offer(fresh, "song.wav", 29)
	expired.ttl = 0
	bad(expired, "hop budget")
	for name in ["song.mp3", "song.OGG", "song.wav"]:
		var p := Pool.new()
		check(p.offer(name, bytes_of(29), [], 0).ok, "source sound format accepted")
	var h := offered()
	deliver(0)
	bad(Pool.make_chunk(h, 0, PackedByteArray([1, 2])), "wrong piece length")
	bad(Pool.make_chunk(h, 12, PackedByteArray()), "index out of range")
	bad(Pool.make_chunk(h, -1, PackedByteArray()), "index out of range")
	bad(Pool.make_chunk(h, 8, Pool.slice_of(bytes_of(9001), 8)), "piece not requested")
	check(phones.b.status(h).received == 0, "refusals keep zero received pieces")
	var spoof: Dictionary = phones.b.on_event("c", Pool.make_chunk(h, 0, Pool.slice_of(bytes_of(9001), 0)), members.b, 0)
	check(not spoof.ok and "offering phone" in spoof.reason, "joined wrong sender refused")
	deliver(1) # want -> pieces
	var first: Dictionary = queue[0].duplicate(true)
	deliver(2)
	var duplicate: Dictionary = phones.b.on_event("a", first.msg, members.b, 3)
	check(duplicate.ok and "already held" in duplicate.reason and duplicate.send.is_empty() and phones.b.status(h).received == 1, "(gd6) a duplicate piece is harmless: kept once, nothing sent")
	drain(4)
	check(phones.b.ready(h), "invalid pieces do not poison valid transfer")

func test_corrupt() -> void:
	reset()
	var h := offered(2000)
	deliver(0)
	deliver(0)
	# Corrupt actual routed bytes, preserving length and the offered hash.
	var payload: Dictionary = queue[0].msg.track_chunk
	var damaged := Marshalls.base64_to_raw(payload.data)
	damaged[0] ^= 1
	payload.data = Marshalls.raw_to_base64(damaged)
	drain(10)
	var last: Dictionary = answers.back()
	check(not last.ok and "sha256 mismatch" in last.reason, "complete corrupt file refusal returned by on_event")
	check(not phones.b.ready(h) and not phones.b.status(h).receiving and not phones.b.status(h).serving and phones.b.status(h).received == 0, "corrupt file retains nothing")
	put("a", phones.a.offer("room.ogg", bytes_of(2000), members.a, 11))
	drain(11)
	check(phones.b.ready(h), "same hash can be received afresh after corruption")

func test_authorization_and_idle() -> void:
	reset()
	var h := offered(2000)
	var want := Pool.make_want(h, [0])
	check(phones.a.on_event("c", want, members.a, 0).send.is_empty(), "unjoined want ignored")
	members.a.append("c") # Now joined, but was never offered the hash.
	check(phones.a.on_event("c", want, members.a, 0).send.is_empty(), "joined unoffered want ignored")
	check(phones.b.on_event("outsider", queue[0].msg, members.b, 0).send.is_empty(), "unjoined offer ignored")
	check(phones.a.on_event("b", Pool.make_want(h, [99]), members.a, 0).send.is_empty(), "bad want index ignored")
	var no_hops := want.duplicate(true)
	no_hops.ttl = 0
	check(phones.a.on_event("b", no_hops, members.a, 0).send.is_empty(), "want with no hop left ignored")
	check(phones.a.tick(60000, members.a).send.is_empty() and phones.a.status(h).serving, "serving survives exactly 60000 idle ms")
	phones.a.tick(60001, members.a)
	check(not phones.a.status(h).serving and phones.a.ready(h), "idle cache drops bytes but keeps held identity")
	check(phones.a.on_event("b", want, members.a, 60001).send.is_empty(), "idle cache cannot serve")
	reset()
	h = offered()
	deliver(0)
	queue.clear()
	members.b = ["c"]
	var left: Dictionary = phones.b.tick(2500, members.b)
	check(left.send.is_empty() and not left.ok and not phones.b.status(h).receiving, "departed holder gets no retry")
	phones.a.tick(1, [])
	check(phones.a.on_event("b", Pool.make_want(h, [0]), ["b"], 2).send.is_empty(), "departed recipient needs a new offer on rejoin")
