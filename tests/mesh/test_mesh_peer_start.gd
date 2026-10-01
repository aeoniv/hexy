extends SceneTree
## MESH PEER START (this repo's own test). What tests/mesh/test_mesh_live.gd
## (the frozen smoke, kept verbatim) only prints, asserted: with no adapter
## handed in, MeshPeer.start() comes up on the LAN backend and stop() closes it.
##
## It opens one local UDP socket and beacons with a per-run session token, as
## every LAN test here does; the runner runs files one at a time.

const MeshPeerScript = preload("res://scripts/logic/mesh/mesh_peer.gd")

var failed: bool = false


func _initialize() -> void:
	MeshPeerScript.adapter_script = null
	var peer: Node = MeshPeerScript.new()
	root.add_child(peer)
	check(peer.backend_name() == "lan" and peer.peer_count() == 0,
		"before start: lan backend named, 0 peers, nothing open")
	var err: int = peer.start("hexy-start", "peer-start-%d" % Time.get_ticks_usec())
	check(err == OK, "start() with no adapter handed in returns OK")
	check(peer.backend_name() == "lan", "and the backend is lan")
	var lan: Node = peer.get("_lan")
	check(lan != null and (lan.get("_sock") as PacketPeerUDP).is_bound(),
		"the LAN backend holds a bound socket while started")
	await process_frame
	peer.stop()
	check(not (lan.get("_sock") as PacketPeerUDP).is_bound() and peer.peer_count() == 0
		and not lan.is_processing(), "stop() closes the socket, forgets peers and stops beaconing")
	peer.queue_free()
	await process_frame
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
