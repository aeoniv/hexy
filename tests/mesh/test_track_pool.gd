extends SceneTree

const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")

var _fails := 0
var _checks := 0

func _check(cond: bool, what: String) -> void:
	_checks += 1
	if cond:
		print("PASS ", what)
	else:
		_fails += 1
		printerr("FAIL ", what)

func _initialize() -> void:
	var pool1 = TrackPoolScript.new()
	var pool2 = TrackPoolScript.new()
	
	var file = PackedByteArray()
	file.resize(3000)
	for i in 3000: file[i] = i % 256
	var h = TrackPoolScript.hash_bytes(file)
	
	pool1.offer("song.mp3", file)
	_check(pool1._serving.has(h), "pool1 serves the file")
	
	var offer_msg = TrackPoolScript.make_offer(h, "song.mp3", 3000)
	pool2.on_event("pool1", TrackPoolScript.KIND_OFFER, offer_msg, ["pool1"])
	_check(pool2._getting.has(h), "pool2 accepts offer from joined pool1")
	
	pool2.on_event("unjoined", TrackPoolScript.KIND_OFFER, offer_msg, ["pool1"])
	_check(not pool2._getting.has(h) or (pool2._getting.has(h) and pool2._getting[h]["src"] == "pool1"), "unjoined phone offer ignored")

	# short piece
	pool2.on_event("pool1", TrackPoolScript.KIND_CHUNK, TrackPoolScript.make_chunk(h, 0, PackedByteArray([1, 2, 3])), ["pool1"])
	_check(not pool2._getting[h]["chunks"].has(0), "pool2 refuses short piece")

	# wrong hash
	var wrong_h = "f".repeat(64)
	pool2.on_event("pool1", TrackPoolScript.KIND_CHUNK, TrackPoolScript.make_chunk(wrong_h, 1, PackedByteArray()), ["pool1"])
	_check(not pool2._getting.has(wrong_h), "wrong hash refused")
	
	# index out of range
	pool2.on_event("pool1", TrackPoolScript.KIND_CHUNK, TrackPoolScript.make_chunk(h, 99, PackedByteArray()), ["pool1"])
	_check(not pool2._getting[h]["chunks"].has(99), "index out of range refused")
	
	# oversize offer
	var giant_offer = TrackPoolScript.make_offer(h, "giant.mp3", 100 * 1024 * 1024)
	pool2.on_event("pool1", TrackPoolScript.KIND_OFFER, giant_offer, ["pool1"])
	_check(not pool2._getting.has("giant.mp3"), "oversize offer refused")
	
	# half file ready?
	pool2._getting[h]["chunks"][1] = TrackPoolScript.slice_of(file, 1)
	_check(not pool2._held.has(h), "nothing ready from half a file")
	
	pool2._getting[h]["chunks"][2] = TrackPoolScript.slice_of(file, 2)
	pool2._getting[h]["chunks"][3] = TrackPoolScript.slice_of(file, 3)
	
	# Need 4 pieces for 3000 bytes (768 * 4 = 3072)
	pool2._getting[h]["chunks"][0] = TrackPoolScript.slice_of(file, 0)
	pool2._finish(h, pool2._getting[h])
	_check(pool2._held.has(h), "file passes its hash when complete")
	
	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	quit(1 if _fails > 0 else 0)
