extends SceneTree
## OWN TEST (port batch 2). The port's `m` for ix64-hexy's net_wiring.gd
## (scripts/integration/net_shell.gd) and the cam pull road over the P2P mesh
## (scripts/integration/cam_road.gd), headless, no plugin:
##   shell   net_wiring's setup_chirp / setup_tracks / setup_session / setup_hexcam ran in
##           main.gd's order: the lanes exist, the baked song is held under its .mp3 name,
##           the deck's road is the mesh road; every lane kind is routed, others are not
##   road    one phone pulls the other's take file piece by piece over emitted events,
##           byte for byte; a missing file is a fatal refusal; a silent peer is a stall

const NetShellScript = preload("res://scripts/integration/net_shell.gd")
const CamRoadScript = preload("res://scripts/integration/cam_road.gd")
const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const CamSessionScript = preload("res://scripts/logic/mesh/cam_session.gd")
const SessionReelScript = preload("res://scripts/logic/mesh/session_reel.gd")
const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")


## The two things the geo lane reads of Wmn: its fabric id and its fabric's emit_event.
class FakeFabric:
	extends RefCounted
	var sent: Array = []

	func emit_event(kind: String, body: Dictionary, ttl: int) -> Dictionary:
		sent.append([kind, body, ttl])
		return {}


class FakeWmn:
	extends Node
	var fabric := FakeFabric.new()

	func fabric_id() -> String:
		return "me000001"

var failed := false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


func _initialize() -> void:
	var sh: Node = NetShellScript.new(null)
	check(sh.chirp_sync != null and sh.chirp_cal != null and sh.track_store != null and sh.track_pool != null
		and sh.session_reel != null and sh.cam_session != null, "the shell holds every lane net_wiring builds")
	check(sh.cam_deck.road == sh.cam_road, "the cam deck's pull road is the mesh road")
	check(String(sh.track_pool.current_name()) == "eight_steps_of_qi.mp3", "the baked song is the current track, under its .mp3 name (%s)" % String(sh.track_pool.current_name()))
	check(sh.rave_deck.track_source.is_valid() and sh.chirp_sync.mouth_busy.is_valid() and sh.chirp_sync.deck_busy.is_valid(),
		"the deck reads the store and the chirp asks the mouth and the deck, as net_wiring wires them")
	for k: String in [ChirpSyncScript.KIND_ANNOUNCE, ChirpSyncScript.KIND_RAVE, ChirpSyncScript.KIND_GRAPH,
			TrackPoolScript.KIND_OFFER, CamSessionScript.KIND_JOIN, CamSessionScript.KIND_DONE,
			SessionReelScript.KIND_CMD, LiveStreamScript.KIND_FRAME, CamRoadScript.KIND_PULL]:
		check(bool(sh._on_fabric_event("peer0001", k, {}, "self")), "lane kind %s is routed" % k)
	check(not bool(sh._on_fabric_event("peer0001", "presence", {}, "self")), "a kind no lane owns is left to the mesh")
	var v: Dictionary = sh.view()
	check(v.has("song") and v.has("shot") and v.has("look") and v.has("live") and v.has("takes"), "the view carries song, shot, look, live and the takes")
	sh.free()

	# THE ROAD: phone A (collector) pulls B's take over emitted events.
	var a := CamRoadScript.new()
	var b := CamRoadScript.new()
	var air: Array = []
	a.my_id = func() -> String: return "aaaa"
	b.my_id = func() -> String: return "bbbb"
	a.wants_send = func(kind: String, body: Dictionary, _ttl: int): air.append(["aaaa", kind, body])
	b.wants_send = func(kind: String, body: Dictionary, _ttl: int): air.append(["bbbb", kind, body])
	DirAccess.make_dir_recursive_absolute("user://road_test")
	var src := "user://road_test/src.mp4"
	var bytes := PackedByteArray()
	for i in 40000:
		bytes.append(i % 251)
	var w := FileAccess.open(src, FileAccess.WRITE)
	w.store_buffer(bytes)
	w.close()
	b.serve_path = func(sid: String, _d: String, ext: String) -> String: return src if sid == "t1" and ext == "mp4" else ""
	var result: Array = []
	a.fetch("bbbb", "t1", "bbbb", "mp4", "user://road_test/got.mp4", func(ok: bool, fatal: bool): result.append([ok, fatal]))
	var rounds := 0
	while not air.is_empty() and rounds < 500:
		rounds += 1
		var e: Array = air.pop_front()
		for p: RefCounted in [a, b]:
			p.on_event(String(e[0]), String(e[1]), e[2])
	check(result == [[true, false]], "the take arrives whole (%s)" % str(result))
	check(FileAccess.get_file_as_bytes("user://road_test/got.mp4") == bytes, "byte for byte, %d pieces" % int(ceil(40000.0 / CamRoadScript.PIECE_BYTES)))
	result.clear()
	a.fetch("bbbb", "t1", "bbbb", "json", "user://road_test/none.json", func(ok: bool, fatal: bool): result.append([ok, fatal]))
	while not air.is_empty():
		var e: Array = air.pop_front()
		for p: RefCounted in [a, b]:
			p.on_event(String(e[0]), String(e[1]), e[2])
	# (owner 2026-11-14, cam_road NOT_YET) a file the source does not hold yet is asked again, never fatal
	check(result.is_empty() and a.fetching() == 1, "a file the source does not hold yet: asked again, no fatal refusal (%s)" % str(result))
	result.clear()
	a.fetch("cccc", "t1", "cccc", "mp4", "user://road_test/x.mp4", func(ok: bool, fatal: bool): result.append([ok, fatal]))
	air.clear()
	a.tick(CamRoadScript.STALL_MS + 1)
	check(result == [[false, false]], "a peer that never answers is a stall, retried by the haul (%s)" % str(result))
	for f: String in ["src.mp4", "got.mp4"]:
		DirAccess.remove_absolute("user://road_test/" + f)
	_geo()
	quit(1 if failed else 0)


## THE GEO LANE (presence.gd announce / _note, its geo part), owner yes 2026-11-09.
func _geo() -> void:
	var m = MeshScript.new()
	var w := FakeWmn.new()
	m.wmn = w
	m.started = true
	m.announce_geo()
	check(w.fabric.sent.is_empty(), "no fix (no location grant): nothing is sent")
	m.local_geo = {"lat": -23.55, "lon": -46.63, "acc": 12.0}
	m.announce_geo()
	var e: Array = w.fabric.sent[-1] if not w.fabric.sent.is_empty() else []
	check(not e.is_empty() and e[0] == "presence" and int(e[2]) == 1 and (e[1] as Dictionary).geo == {"lat": -23.55, "lon": -46.63, "acc": 12.0},
		"a fix goes out in a presence event capped at one hop %s" % str(e))
	m._note_geo("peer0002", {"id": "peer0002", "geo": {"lat": -23.5501, "lon": -46.6301, "acc": 8.0}})
	check(m._peer_geo.get("peer0002", {}) == {"lat": -23.5501, "lon": -46.6301, "acc": 8.0}, "a peer's fix is kept")
	m._note_geo("peer0002", {"id": "peer0002", "geo": {"lat": "x"}})
	check(not m._peer_geo.has("peer0002"), "a malformed fix is dropped, never guessed")
	m._note_geo("relay", {"id": "me000001", "geo": {"lat": 1.0, "lon": 2.0, "acc": 1.0}})
	check(not m._peer_geo.has("relay"), "my own fix come back through a relay is not a peer")
	m.wmn = null
	w.free()
