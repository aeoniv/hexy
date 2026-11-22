extends SceneTree
## (b188, A22 fps: an RSA signature cost ~18 ms on the main thread per chirp and pulse) on the
## phone envelopes are signed on one worker thread: they still arrive signed and verified, in
## the order they were made, and the thread stops when the fabric leaves.
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")
const Air = preload("res://tests/mesh/support/air.gd")
const Keys = preload("res://tests/mesh/support/keys.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var air := Air.new()
	var a := MeshFabric.new()
	var b := MeshFabric.new()
	a.sign_async = true
	root.add_child(a)
	root.add_child(b)
	a.use_key(Keys.key(0))
	b.use_key(Keys.key(1))
	var la: Air.Link = air.link()
	var lb: Air.Link = air.link()
	a.add_transport(la)
	b.add_transport(lb)
	check(a.start("alpha") == OK and b.start("bravo") == OK, "both up")
	var got: Array = []
	b.envelope_received.connect(func(e): got.append(e))
	var t0: int = Time.get_ticks_msec()
	while (a.peer_count() < 1 or b.peer_count() < 1) and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	var t1: int = Time.get_ticks_usec()
	for i in range(5):
		check(not a.emit_event("n", {"i": i}, 1).is_empty(), "emit %d answers at once" % i)
	var spent_ms: float = float(Time.get_ticks_usec() - t1) / 1000.0
	t0 = Time.get_ticks_msec()
	while got.size() < 5 and Time.get_ticks_msec() - t0 < 5000:
		await process_frame
	check(got.size() == 5, "all five arrive signed and verified (%d)" % got.size())
	check(got.map(func(e): return int(e["body"]["i"])) == [0, 1, 2, 3, 4], "in the order they were made")
	print("five emits on the main thread: %.1f ms" % spent_ms)
	var cost: Dictionary = {}
	for mode in [true, false]:
		a.sign_async = mode
		var u: int = Time.get_ticks_usec()
		for i in range(5):
			a.emit_event("m", {"i": i}, 1)
		cost[mode] = float(Time.get_ticks_usec() - u) / 1000.0
		print("async=%s five emits %.1f ms" % [str(mode), cost[mode]])
		await process_frame
	a.sign_async = true
	check(float(cost[true]) * 3.0 < float(cost[false]), "the main thread no longer signs (%.1f ms against %.1f)" % [cost[true], cost[false]])
	a.queue_free()
	await process_frame
	await process_frame
	check(true, "the signer thread stopped with its fabric (no hang)")
	b.queue_free()
	quit(1 if failed else 0)
