extends SceneTree
## (h2h, owner 2026-11-10) THE HEAD-TO-HEAD SWITCH and the three resolved conflicts, headless:
##   switch   user://engine.cfg [engine] clock/song/shot; missing file, key or value = native
##   tap      the same one tap goes to the engine the switch names (net_shell.tap for the
##            originals, null = the native path in actions)
##   take     one take road: the native still offer is gone from together.gd; CamHaul pulls each
##            other phone's take once, into the moment's folder
##   lock     one device lock: net_shell's broker IS the mesh's lock (the add-on host's)
##   route    one router: every mesh kind has exactly one handler, each event handled once

const EngineSwitch = preload("res://scripts/integration/engine_switch.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const NetShellScript = preload("res://scripts/integration/net_shell.gd")
const NetShellKinds = preload("res://scripts/integration/net_shell_kinds.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")
const CamSessionScript = preload("res://scripts/logic/mesh/cam_session.gd")
const SessionReelScript = preload("res://scripts/logic/mesh/session_reel.gd")
const CamRoadScript = preload("res://scripts/integration/cam_road.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")

var failed := false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeShell:
	extends Node
	var taps: Array = []
	var events: Array = []

	func tap(feature: String, peer: String = "") -> Dictionary:
		taps.append([feature, peer])
		return {"ok": true, "reason": "original"}

	func _on_fabric_event(_src: String, kind: String, _b: Dictionary, _p: String) -> bool:
		events.append(kind)
		return true


class FakeRing:
	extends RefCounted
	var mesh: Object = null


class FakeMesh:
	extends RefCounted
	var net_shell: Object = null


class FakeWmn:
	extends Node
	var events: Array = []

	func fabric_id() -> String:
		return "me000001"

	func _on_fabric_event(_src: String, kind: String, _b: Dictionary, _p: String) -> void:
		events.append(kind)


class LockMesh:
	extends RefCounted
	var lock: Object = null
	var wmn: Object = null
	var live_stream: RefCounted = null


func _initialize() -> void:
	# ── switch ───────────────────────────────────────────────────────────────
	var none: RefCounted = EngineSwitch.load_from("user://no_such_engine.cfg")
	check(none.clock == "native" and none.song == "native" and none.shot == "native", "no file: native / native / native")
	var path := "user://engine_test.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("engine", "clock", "original")
	cfg.set_value("engine", "song", "original")
	cfg.set_value("engine", "shot", "hexcam")
	cfg.save(path)
	var all: RefCounted = EngineSwitch.load_from(path)
	check(all.clock == "original" and all.song == "original" and all.shot == "hexcam", "clock=original song=original shot=hexcam read")
	cfg = ConfigFile.new()
	cfg.set_value("engine", "shot", "video")
	cfg.set_value("engine", "song", "original")
	cfg.save(path)
	var part: RefCounted = EngineSwitch.load_from(path)
	check(part.clock == "native" and part.song == "original" and part.shot == "native", "a missing key and an unknown value stay native")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	# ── tap: each switch value routes the one tap ────────────────────────────
	var sh := FakeShell.new()
	var fm := FakeMesh.new()
	fm.net_shell = sh
	var fr := FakeRing.new()
	fr.mesh = fm
	EngineSwitch.use(EngineSwitch.make("native", "native", "native"))
	for k: String in [Spine.DOOR_SONG, Spine.DOOR_SHOT, "clock"]:
		check(ActionsScript.original_tap(fr, k, "peer0001") == null, "native: the %s tap stays on the native path" % k)
	check(sh.taps.is_empty(), "native: no original engine was touched")
	EngineSwitch.use(EngineSwitch.make("original", "original", "hexcam"))
	for pair: Array in [[Spine.DOOR_SONG, "song"], [Spine.DOOR_SHOT, "shot"], ["clock", "clock"]]:
		var before: int = sh.taps.size()
		var r: Variant = ActionsScript.original_tap(fr, String(pair[0]), "peer0001")
		check(r is Dictionary and sh.taps.size() == before + 1 and sh.taps[-1] == [pair[1], "peer0001"],
			"%s: the one tap goes to net_shell.tap(%s)" % [pair[0], pair[1]])
	EngineSwitch.use(EngineSwitch.make("native", "original", "native"))
	check(ActionsScript.original_tap(fr, Spine.DOOR_SHOT, "p") == null and ActionsScript.original_tap(fr, Spine.DOOR_SONG, "p") is Dictionary,
		"mixed: song original, shot native, each its own")
	fm.net_shell = null
	EngineSwitch.use(EngineSwitch.make("original", "original", "hexcam"))
	var off: Variant = ActionsScript.original_tap(fr, Spine.DOOR_SONG, "p")
	check(off is Dictionary and not bool((off as Dictionary).ok), "original with no mesh: refused aloud, not silently native")
	EngineSwitch.use(EngineSwitch.make("native", "native", "native"))

	# real net_shell: the original song tap with nobody near is refused; the hexcam tap joins the rig
	var real: Node = NetShellScript.new(null)
	var said: Array = []
	real.spoke.connect(func(l: String): said.append(l))
	var t: Dictionary = real.tap("song")
	check(not bool(t.ok) and not said.is_empty(), "original song, nobody near: refused aloud (%s)" % str(said))
	var ts: Dictionary = real.tap("shot")
	check(bool(ts.ok) and String(real.cam_session.state_name()) == CamSessionScript.S_JOINED and real.running("shot"),
		"hexcam tap: this camera joins and the arm is chained (no extra button)")
	check(not real.cam_session.auto_join, "native shot engine: the rig does not auto-join in the background")

	# ── take: one take road ──────────────────────────────────────────────────
	var tsrc: String = FileAccess.get_file_as_string("res://scripts/integration/together.gd")
	check(tsrc.find("clips.offer(String(frame") < 0, "together.gd no longer offers the still over the native road")
	var dir := "user://moments_test/1234"
	DirAccess.make_dir_recursive_absolute(dir)
	var own := dir.path_join("me000001.mp4")
	var f := FileAccess.open(own, FileAccess.WRITE)
	f.store_buffer(PackedByteArray([1, 2, 3]))
	f.close()
	var mo := {"key": "1234", "me": "me000001", "roster": ["me000001", "peer0002"], "own": own, "dir": dir}
	real.haul_moment(mo)
	var haul: RefCounted = real.swap_haul
	var into: Array = real._swap_fetch.keys()
	check(haul != null and into.size() >= 1 and into.all(func(p: Variant) -> bool: return String(p).begins_with(dir + "/peer0002.")),
		"CamHaul pulls the other phone's take into the moment's folder %s" % str(into))
	check(String(real.cam_road.extra_serve.get("1234|mp4", "")) == own, "this phone's take is served on the mesh road under the moment's key")
	real.haul_moment(mo)
	check(real.swap_haul == haul, "the same moment is hauled once (one send per take)")
	real.free()

	# ── lock: one object ─────────────────────────────────────────────────────
	var lm := LockMesh.new()
	lm.lock = BrokerScript.new()
	var locked: Node = NetShellScript.new(lm)
	check(locked.broker == lm.lock and locked.chirp_sense.broker == lm.lock and locked.world.broker == lm.lock,
		"net_shell, its chirp and its camera ask the mesh's one lock")
	locked.free()
	lm.lock.free()
	var rsrc: String = FileAccess.get_file_as_string("res://scripts/integration/ring.gd")
	check(rsrc.find("mesh.lock = addon_host.broker") >= 0, "the ring hands the add-on host's broker to the mesh as the lock")

	# ── route: one handler per kind, each event once ─────────────────────────
	var protocol: Array = [ChirpSyncScript.KIND_ANNOUNCE, ChirpSyncScript.KIND_READY, ChirpSyncScript.KIND_ARRIVAL,
		ChirpSyncScript.KIND_RAVE, ChirpSyncScript.KIND_CLOCK, ChirpSyncScript.KIND_GRAPH,
		TrackPoolScript.KIND_OFFER, TrackPoolScript.KIND_WANT, TrackPoolScript.KIND_CHUNK,
		LiveStreamScript.KIND_START, LiveStreamScript.KIND_FRAME, LiveStreamScript.KIND_STOP,
		CamSessionScript.KIND_JOIN, CamSessionScript.KIND_SYNC, CamSessionScript.KIND_ARM,
		CamSessionScript.KIND_START, CamSessionScript.KIND_STOP, CamSessionScript.KIND_DONE,
		SessionReelScript.KIND_CMD, SessionReelScript.KIND_ASK, SessionReelScript.KIND_STATE,
		CamRoadScript.KIND_PULL, CamRoadScript.KIND_PIECE,
		load("res://scripts/logic/mesh/peek.gd").KIND_FRAME, load("res://scripts/logic/mesh/peek.gd").KIND_ASK]
	check(protocol.size() == NetShellKinds.ALL.size() and protocol.all(func(k: Variant) -> bool: return NetShellKinds.ALL.has(String(k))),
		"the router's lane kinds are exactly the protocols' own")
	var wmn_kinds: Array = [WmnScript.WIRE_KIND, WmnScript.WIRE_KIND_SKILL, WmnScript.WIRE_KIND_HISTORY,
		WmnScript.WIRE_KIND_WALLET, WmnScript.WIRE_KIND_CHAT]
	var m: RefCounted = MeshScript.new()
	var fsh := FakeShell.new()
	var fw := FakeWmn.new()
	m.net_shell = fsh
	m.wmn = fw
	var kinds: Array = protocol + wmn_kinds + [MeshScript.KIND_PRESENCE, MeshScript.WIRE_KIND]
	var routes: Dictionary = {}
	for k: Variant in kinds:
		routes[String(k)] = MeshScript.route_of(String(k))
	check(routes.values().all(func(r: Variant) -> bool: return String(r) != ""), "every kind has a handler %s" % str(routes))
	check(protocol.all(func(k: Variant) -> bool: return routes[String(k)] == MeshScript.ROUTE_NET), "lane kinds (chirp, track, live, cam, session) -> net_shell")
	check(wmn_kinds.all(func(k: Variant) -> bool: return routes[String(k)] == MeshScript.ROUTE_WMN), "Hexy wire kinds (chat, wallet = native song/shot acts, skill, history, figure) -> wmn")
	check(routes[MeshScript.KIND_PRESENCE] == MeshScript.ROUTE_GEO, "presence -> geo")
	for k: Variant in kinds:
		m._on_fabric_event("peer0001", String(k), {}, "self")
	var counts: Dictionary = {}
	for k: Variant in fw.events:
		counts[k] = int(counts.get(k, 0)) + 1
	check(wmn_kinds.all(func(k: Variant) -> bool: return int(counts.get(k, 0)) == 1) and fw.events.size() == wmn_kinds.size(),
		"wmn handled each of its kinds once and nothing else %s" % str(fw.events))
	check(fsh.events == protocol, "net_shell handled each lane kind once, in order, and nothing else")
	var msrc: String = FileAccess.get_file_as_string("res://scripts/logic/mesh/mesh.gd")
	var at: int = msrc.find("func _on_fabric_event(")
	var body: String = msrc.substr(at, msrc.find("\nfunc ", at + 10) - at)
	check(body.find("live_stream.on_event") < 0, "the mesh's duplicate live branch is gone (live is net_shell's)")
	check(msrc.find("fabric_event.disconnect(wmn._on_fabric_event)") >= 0, "wmn's own listener is taken off: one router")
	m.wmn = null
	m.net_shell = null
	fw.free()
	fsh.free()
	sh.free()


	quit(1 if failed else 0)
