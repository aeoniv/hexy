extends SceneTree
## OWN TEST (h2h fix, phone round 1 on wt/batch1: engine.cfg absent = all native, the song moved at
## 9 KB/s instead of build 784's ~500 KB/s and the chirp round never landed). With every engine
## native the original lanes keep off the mesh and off the devices:
##   quiet    no chirp_sync step or round, no graph share on a new peer, no lane send on the mesh
##   deaf     a peer's chirp_sync / track / rig kinds are not handed to the original lanes
##   lock     the one device lock stays free for the native chirp
##   hush     while a native song moves (PiecePool.moving -> together.song_moving -> Mesh.hush)
##            even an original lane sends nothing, and the geo fix waits
##   wait     the start waits for the joiner: test_song_cue_wait (run with this one)

const EngineSwitch = preload("res://scripts/integration/engine_switch.gd")
const NetShellScript = preload("res://scripts/integration/net_shell.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const PiecePool = preload("res://scripts/logic/mesh/piece_pool.gd")

var failed := false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeFabric:
	extends RefCounted
	signal peer_found(id: String, nm: String)
	signal peer_lost(id: String)
	var sent: Array = []

	func emit_event(kind: String, _body: Dictionary, _ttl: int = 2) -> Dictionary:
		sent.append(kind)
		return {"eid": str(sent.size())}


class FakeWmn:
	extends RefCounted
	var fabric: FakeFabric = FakeFabric.new()

	func fabric_id() -> String:
		return "me000001"


class FakeMesh:
	extends RefCounted
	var lock: Object = null
	var wmn: Object = FakeWmn.new()
	var live_stream: RefCounted = null


class FakeSync:
	extends RefCounted
	var fabric_id: String = ""
	var ticks: int = 0
	var heard: int = 0

	func tick(_n: int) -> void:
		ticks += 1

	func on_event(_s: String, _k: String, _b: Dictionary) -> String:
		heard += 1
		return ""

	func peer_seen(_p: String) -> void:
		heard += 1

	func forget_peer(_p: String) -> void:
		pass


func _initialize() -> void:
	# ── quiet / deaf / lock: all native ──────────────────────────────────────
	EngineSwitch.use(EngineSwitch.make("native", "native", "native"))
	var fm := FakeMesh.new()
	fm.lock = BrokerScript.new()
	var shell: Node = NetShellScript.new(fm)
	var real_sync: RefCounted = shell.chirp_sync
	var fab: FakeFabric = fm.wmn.fabric
	fab.sent.clear()
	fab.peer_found.emit("peer0002", "B")
	check(fab.sent.is_empty(), "native clock: a new peer gets no chirp_sync graph share (%s)" % str(fab.sent))
	shell.mesh.emit_event("graph", {"edges": []}, 2)
	shell.mesh.emit_event("track_want", {}, 1)
	shell.mesh.emit_event("cam_arm", {}, 1)
	check(fab.sent.is_empty() and int(shell.mesh.held) >= 1, "native engines: graph / track_want / cam_arm sends are held at the lanes' one gate (held=%d)" % int(shell.mesh.held))
	var fake := FakeSync.new()
	shell.chirp_sync = fake
	var peers: Array = [{"id": "peer0002", "name": "B", "linked": true}]
	for i in range(60):
		shell.tick(peers)
	check(fake.ticks == 0, "native clock: chirp_sync is never stepped (no rounds, no leg back)")
	for kind: String in ["clock", "graph", "chirp", "rave", "track_offer", "track_chunk", "cam_arm", "session_cmd"]:
		shell._on_fabric_event("peer0002", kind, {}, "")
	check(fake.heard == 0, "native engines: the original lanes hear none of the peer's clock/track/rig kinds")
	check(fab.sent.is_empty(), "all native: 60 steps put nothing on the mesh from net_shell (%s)" % str(fab.sent))
	check(String(fm.lock.holder_of(BrokerScript.MIC)) == "" and String(fm.lock.holder_of(BrokerScript.SPEAKER)) == "",
		"the one lock: mic and speaker free for the native chirp")
	shell.chirp_sync = real_sync
	shell.free()

	# ── hush: an original lane during a native transfer ──────────────────────
	EngineSwitch.use(EngineSwitch.make("original", "native", "native"))
	var fm2 := FakeMesh.new()
	fm2.lock = BrokerScript.new()
	var orig: Node = NetShellScript.new(fm2)
	var fab2: FakeFabric = fm2.wmn.fabric
	fab2.sent.clear()
	orig.hushed = true
	orig.mesh.emit_event("graph", {"edges": []}, 2)
	orig.mesh.emit_event("cam_pull", {}, 1)
	check(fab2.sent.is_empty(), "clock original, a song moving: the graph share waits")
	orig.hushed = false
	orig.mesh.emit_event("graph", {"edges": []}, 2)
	check(fab2.sent.has("graph"), "clock original, nothing moving: the graph share goes (%s)" % str(fab2.sent))
	orig.free()
	fm.lock.free()
	fm2.lock.free()
	EngineSwitch.use(EngineSwitch.make("native", "native", "native"))

	# ── moving: PiecePool says when bytes are on the road ────────────────────
	var pool := PiecePool.new()
	pool.chunk_bytes = 15360
	check(not pool.moving(0), "an idle pool is not moving")
	var bytes := PackedByteArray()
	bytes.resize(40000)
	var off: Dictionary = pool.offer("a.wav", bytes, ["peer0002"], 1000)
	check(bool(off.ok) and pool.moving(1500), "an offered song is moving")
	check(not pool.moving(1000 + PiecePool.MOVING_MS + 1), "a song nobody asks for stops moving after %d ms" % PiecePool.MOVING_MS)
	var getter := PiecePool.new()
	getter.on_event("peer0002", (off.send[0] as Dictionary).msg, ["peer0002"], 2000)
	check(getter.moving(99999), "a song being fetched is moving until it lands or fails")

	# ── wiring: ring -> mesh.hush -> net_shell + geo ─────────────────────────
	var msrc: String = FileAccess.get_file_as_string("res://scripts/logic/mesh/mesh.gd")
	check(msrc.find("net_shell.hushed = hushed") >= 0 and msrc.find("if not hushed and now_ms - _geo_sent_ms >= GEO_EVERY_MS") >= 0,
		"the mesh hushes net_shell and the geo fix while a song moves")
	check(int(load("res://scripts/logic/mesh/mesh.gd").get_script_constant_map()["GEO_EVERY_MS"]) >= 10000, "geo at most one tiny fix per 10 s")
	var rsrc: String = FileAccess.get_file_as_string("res://scripts/integration/ring.gd")
	check(rsrc.find("mesh.hush = ") >= 0 and rsrc.find("song_moving") >= 0, "the ring hands together.song_moving to the mesh")
	quit(1 if failed else 0)
