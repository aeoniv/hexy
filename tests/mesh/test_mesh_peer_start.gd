extends SceneTree
## MESH PEER START (this repo's own test). What tests/mesh/test_mesh_live.gd
## (the frozen smoke, kept verbatim) only prints, asserted. (B6) There is no
## LAN backend any more: with no plugin MeshPeer.start() opens nothing and
## says the mesh is absent; over a link (here the test's stand-in) it starts,
## two peers find each other, an event crosses, and stop() lets go of the link.

const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")
const Air = preload("res://tests/mesh/support/air.gd")

var failed: bool = false


func _initialize() -> void:
	MeshPeerScript.plugin = null
	var peer: Node = MeshPeerScript.new()
	root.add_child(peer)
	check(peer.backend_name() == "none" and peer.peer_count() == 0, "before start: no backend, 0 peers, nothing open")
	var said: Array = []
	peer.state_changed.connect(func(s: String, w: String) -> void: said.append([s, w]))
	check(peer.start("hexy-start") == ERR_UNAVAILABLE, "start() with no plugin handed in refuses")
	check(said.size() == 1 and said[0][0] == "absent" and String(said[0][1]).contains("no Nearby"),
		"and says the mesh is absent and why (%s)" % str(said))
	check(peer.get_children().is_empty() and peer.backend_name() == "none", "no backend node, no socket: nothing to fall back on")

	var air := Air.new()
	air.auto = false
	var b: Node = MeshPeerScript.new()
	root.add_child(b)
	peer.link = air.link()
	b.link = air.link()
	var found: Array = []
	var got: Array = []
	b.peer_found.connect(func(id: String, n: String) -> void: found.append(n))
	b.event_received.connect(func(id: String, d: Dictionary) -> void: got.append(d))
	check(peer.start("hexy-one") == OK and b.start("hexy-two") == OK, "over a link both start")
	check(peer.backend_name() == "nearby" and peer.peer_count() == 1 and found == ["hexy-one"],
		"and find each other by the names they advertise (%s)" % str(found))
	peer.broadcast({"hello": 1})
	air.flush()
	check(got.size() == 1 and int(got[0].get("hello", 0)) == 1, "an event crosses as a Dictionary")
	var lost: Array = []
	b.peer_lost.connect(func(id: String) -> void: lost.append(id))
	peer.stop()
	check(peer.backend_name() == "none" and peer.peer_count() == 0 and lost.size() == 1,
		"stop() lets go of the link, and the other end loses it")
	peer.queue_free()
	b.queue_free()
	await process_frame
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
