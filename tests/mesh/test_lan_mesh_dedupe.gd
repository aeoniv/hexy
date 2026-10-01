extends SceneTree
## Deterministic packet fixtures for LanMesh replay filtering. No sockets or
## broadcast traffic are used; JSON round-tripping mirrors the UDP boundary.

const LanMesh = preload("res://scripts/logic/mesh/lan_mesh.gd")

var _checks := 0
var _fails := 0


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("PASS ", label)
	else:
		_fails += 1
		printerr("FAIL ", label)


func _initialize() -> void:
	var mesh := LanMesh.new()
	var received: Array[Dictionary] = []
	var lost: Array[String] = []
	mesh.event_received.connect(func(peer: String, data: Dictionary) -> void:
		received.append({"peer": peer, "data": data.duplicate(true)}))
	mesh.peer_lost.connect(func(peer: String) -> void: lost.append(peer))

	_beacon(mesh, "peer-a")
	var first := _event_wire("peer-a", 1, {"label": "a-first"})
	_packet(mesh, first)
	_check(received.size() == 1 and received[0]["data"].get("label") == "a-first",
		"positive integral JSON sequence crosses the wire parser")
	_packet(mesh, _event_wire("peer-a", 1, {"label": "duplicate"}))
	_check(received.size() == 1, "duplicate from one peer is suppressed")

	_beacon(mesh, "peer-b")
	_packet(mesh, _event_wire("peer-b", 1, {"label": "b-first"}))
	_check(received.size() == 2 and received[1]["peer"] == "peer-b",
		"same sequence from a different peer is accepted")

	mesh._peers["peer-a"]["last_seen"] = 0.0
	mesh._expire_peers(LanMesh.PEER_TIMEOUT + 0.1)
	_check(not mesh._peers.has("peer-a") and lost.has("peer-a"),
		"peer timeout removes the live peer")
	_beacon(mesh, "peer-a")
	_packet(mesh, first)
	_check(received.size() == 2, "reconnect retains a cached replay identity")
	_packet(mesh, _event_wire("peer-a", 2, {"label": "after-reconnect"}))
	_check(received.size() == 3 and received[2]["data"].get("label") == "after-reconnect",
		"new sequence after reconnect is delivered")

	var before_invalid := received.size()
	_packet(mesh, {"k": "ev", "id": "peer-a", "seq": 1.5, "data": {"x": 1}})
	_packet(mesh, {"k": "ev", "id": "peer-a", "seq": 3})
	_check(received.size() == before_invalid, "fractional or missing-payload packets are ignored")

	for seq in range(3, LanMesh.SEEN_EVENT_CAP + 3):
		_packet(mesh, _event_wire("peer-a", seq, {"label": "bulk-%d" % seq}))
	_check(mesh._seen.size() == LanMesh.SEEN_EVENT_CAP
		and mesh._seen_order.size() == LanMesh.SEEN_EVENT_CAP,
		"replay cache and insertion order stay at the hard cap")
	var before_evicted_replay := received.size()
	_packet(mesh, first)
	_check(received.size() == before_evicted_replay + 1,
		"an evicted old identity may be delivered again by design")

	print("checks: ", _checks)
	if _fails == 0:
		print("=== ALL PASS ===")
	else:
		printerr("=== ", _fails, " FAILED ===")
	mesh.free()
	quit(0 if _fails == 0 else 1)


func _beacon(mesh: LanMesh, peer: String) -> void:
	mesh._handle({"k": "hi", "id": peer, "name": peer, "port": 46464, "tok": ""}, "127.0.0.1")


func _event_wire(peer: String, seq: int, data: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify({"k": "ev", "id": peer, "seq": seq, "data": data}))


func _packet(mesh: LanMesh, packet: Dictionary) -> void:
	mesh._handle(JSON.parse_string(JSON.stringify(packet)), "127.0.0.1")
