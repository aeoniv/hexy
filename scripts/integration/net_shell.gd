extends Node
## (port batch 2) THE SHELL ix64-hexy's scripts/shell/net_wiring.gd is bound to.
##
## In the original, net_wiring's `m` is main.gd: the members it reads and writes
## (`m.chirp_sense`, `m.chirp_sync`, `m.rave_deck`, `m.track_store`, `m.track_pool`,
## `m.session_reel`, `m.cam_session`, `m.cam_deck`, `m.cam_prefs`, `m.presence`,
## `m.ear`, `m.broker`, `m.mesh`) and the three handlers (`_speak`, `_refuse`,
## `_refresh_workshop`). This file is that `m` for the port and nothing else: it
## declares the members exactly as main.gd does, runs net_wiring's setup_* calls in
## main.gd's order, steps the lanes as main.gd's `_process` does and routes the
## lanes' kinds as main.gd's `_on_fabric_event` does. No lane is re-implemented.
##
## THE PORT'S ROADS. `m.mesh` is the port's P2P mesh (Nearby only, never a router):
## `emit_event` goes to its fabric's `emit_event`, `fabric_id` is its own id.
## `m.presence.visitors` is the port's linked peers (Mesh.peers()). `m.ear` answers
## `speaking()` from the port's voice door. The live lane stays in Mesh (batch 1),
## so `setup_live` is not called here; `m.live_stream` points at Mesh's.

## TranscriptScript.WHO_FAULT in net_wiring reads this (the port has no transcript).
const WHO_FAULT := "fault"
const NetWiringScript = preload("res://scripts/integration/net_wiring.gd")
const ChirpSenseScript = preload("res://scripts/integration/chirp_sense.gd")
const ChirpSyncScript = preload("res://scripts/logic/mesh/chirp_sync.gd")
const RaveDeckScript = preload("res://scripts/integration/rave_deck.gd")
const TrackPoolScript = preload("res://scripts/logic/mesh/track_pool.gd")
const SessionReelScript = preload("res://scripts/logic/mesh/session_reel.gd")
const CamSessionScript = preload("res://scripts/logic/mesh/cam_session.gd")
const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")
const CamDeckScript = preload("res://scripts/integration/cam_deck.gd")
const CamPrefsScript = preload("res://scripts/logic/mesh/cam_prefs.gd")
const CamRoadScript = preload("res://scripts/integration/cam_road.gd")
const BrokerScript = preload("res://scripts/logic/mesh/broker.gd")
const WorldSenseScript = preload("res://scripts/logic/brain/world_sense.gd")
const ConsentsScript = preload("res://scripts/logic/senses/consents.gd")

## One whole sentence for a person (main.gd `_speak`); the port's screen says it.
signal spoke(line: String)


## `m.mesh`: the port's P2P mesh, as the two things net_wiring reads of it.
class MeshRoad:
	extends RefCounted
	var port_mesh: Object = null
	var fabric_id: String = ""
	## (h2h fix) kind -> "" when it may go out, else why not (NetShell._send_gate).
	var gate: Callable = Callable()
	## (h2h fix) what the lanes put on the mesh and what the gate held back (tests read them).
	var sent: int = 0
	var held: int = 0

	func emit_event(kind: String, body: Dictionary, ttl: int = 2) -> Dictionary:
		if gate.is_valid() and String(gate.call(kind)) != "":
			held += 1
			return {}
		if port_mesh == null or port_mesh.get("wmn") == null or port_mesh.wmn.fabric == null:
			return {}
		sent += 1
		return port_mesh.wmn.fabric.emit_event(kind, body, ttl)


## `m.presence`: `visitors` keyed by fabric id, the linked Hexys near.
class PresenceRoad:
	extends RefCounted
	var visitors: Dictionary = {}


## `m.ear`: whether this phone's own mouth is talking (ChirpSync.mouth_busy).
class EarRoad:
	extends RefCounted
	var speaking_now: Callable = Callable()

	func speaking() -> bool:
		return bool(speaking_now.call()) if speaking_now.is_valid() else false


var mesh: MeshRoad = MeshRoad.new()
var presence: PresenceRoad = PresenceRoad.new()
var ear: EarRoad = EarRoad.new()
## (h2h) THE ONE DEVICE LOCK: the port's add-on broker (Mesh.lock, owned by addon_host);
## this shell only asks it. A shell with no port mesh (a test) makes its own.
var broker: Object = null
const EngineSwitchScript = preload("res://scripts/integration/engine_switch.gd")
## (h2h) which engine the one-tap cells drive (user://engine.cfg, read once at boot).
var engine: RefCounted = null
var transcript: Object = null
var _talk_target: String = ""

var chirp_sense: RefCounted = ChirpSenseScript.new()
var chirp_sync: RefCounted = null
var chirp_cal: RefCounted = null
var rave_deck: Node = RaveDeckScript.new()
var track_store: RefCounted = null
var track_pool: RefCounted = null
var live_stream: RefCounted = null
var live_deck: Node = null
var session_reel: RefCounted = null
var cam_session: RefCounted = null
var cam_deck: Node = CamDeckScript.new()
var cam_prefs: RefCounted = CamPrefsScript.new()
## The LOOK lane (ix64-hexy scripts/brain/world_sense.gd), one tap.
var world: Node = WorldSenseScript.new()
## The cam take's road between phones over the P2P mesh (cam_deck's pull road).
var cam_road: RefCounted = CamRoadScript.new()
var net := NetWiringScript.new()
var _last_line: String = ""


func _init(port_mesh: Object = null) -> void:
	name = "NetShell"
	mesh.port_mesh = port_mesh
	broker = port_mesh.lock if port_mesh != null and port_mesh.get("lock") != null else BrokerScript.new()
	engine = EngineSwitchScript.the()
	mesh.gate = _send_gate
	refresh_ids()
	if port_mesh != null and port_mesh.get("live_stream") != null:
		live_stream = port_mesh.live_stream
	net.name = "NetWiring"
	add_child(net)
	net.bind(self)
	# main.gd's order: chirp, tracks, (live: Mesh's own), session, hexcam.
	net.setup_chirp()
	net.setup_tracks()
	net.setup_session()
	cam_deck.road = cam_road
	cam_road.wants_send = func(kind: String, body: Dictionary, ttl: int): mesh.emit_event(kind, body, ttl)
	cam_road.my_id = func() -> String: return mesh.fabric_id
	net.setup_hexcam()
	_wire_h2h()
	# main.gd: the mesh's own arrival and loss, as it wires them.
	if port_mesh != null and port_mesh.get("wmn") != null and port_mesh.wmn != null and port_mesh.wmn.fabric != null:
		var fabric: Object = port_mesh.wmn.fabric
		# R3 — a new phone has none of our clock map, so it goes out once on arrival.
		fabric.peer_found.connect(func(id, _nm):
			if _lane_on("clock"):
				chirp_sync.peer_seen(str(id)))
		fabric.peer_lost.connect(func(id):
			print("mesh: lost ", id)
			chirp_sync.forget_peer(str(id))  # R3 — its graph edges go with its clock
			if cam_session != null:
				cam_session.forget_peer(str(id)))
	world.name = "WorldSense"
	add_child(world)
	# main.gd: the camera's one door, and the vision consent read once at boot.
	world.broker = broker
	world.set_consent(ConsentsScript.resolve(ConsentsScript.VISION,
		WorldSenseScript.default_consent()))
	world.answered.connect(func(_q: String, text: String): _speak(text))
	world.faulted.connect(func(why: String): _speak(why))
	# (original main.gd) the live wire reads the chirp-measured offsets, as setup_live wires it.
	if live_stream != null:
		live_stream.offset_ms_for = func(src: String) -> float:
			return chirp_sync.rave_offset_ms(src, chirp_sense.now_nanos()) if chirp_sync != null else 0.0


func refresh_ids() -> void:
	var pm: Object = mesh.port_mesh
	if pm != null and pm.get("wmn") != null and pm.wmn != null:
		mesh.fabric_id = String(pm.wmn.fabric_id())


## main.gd `_speak`: one whole sentence; the port's screen says the newest.
func _speak(text: String) -> void:
	_last_line = text
	print("net: ", text)
	spoke.emit(text)


func _refuse(why: String, fallback: String = "") -> void:
	_speak(why if why != "" else fallback)


## The port's screen redraws every frame; there is no workshop panel to refresh.
func _refresh_workshop(_force := false) -> void:
	pass


func last_line() -> String:
	return _last_line


## (h2h fix) true while a native song's bytes are on the road (Mesh.hush): every lane waits.
var hushed: bool = false
## (b176) Share's camera acts, phone to phone (scripts/logic/mesh/peek.gd): share sends this
## phone's camera picture, look shows a near Hexy's. `peek_source` gives the newest camera JPEG.
const PeekScript = preload("res://scripts/logic/mesh/peek.gd")
var peek: RefCounted = PeekScript.new()
var peek_source: Callable = Callable()
var _gate_said: Dictionary = {}


## (h2h fix) which engine a mesh kind belongs to: clock | song | shot | live | road | "".
static func lane_of(kind: String) -> String:
	if kind in ["chirp", "ready", "arrival", "rave", "clock", "graph"]:
		return "clock"
	if kind.begins_with("track_") or kind.begins_with("session_"):
		return "song"
	if kind in ["cam_join", "cam_sync", "cam_arm", "cam_start", "cam_stop", "cam_done"]:
		return "shot"
	if kind.begins_with("live_"):
		return "live"
	if kind == CamRoadScript.KIND_PULL or kind == CamRoadScript.KIND_PIECE:
		return "road"
	return ""


## A lane runs only on its original engine (clock=original, song=original, shot=hexcam), and
## (with `quiet`) not while a native song moves.
func _lane_on(lane: String, quiet: bool = true) -> bool:
	if quiet and hushed:
		return false
	match lane:
		"clock", "song", "shot":
			return _engine_of(lane) != "native"
	return true


## MeshRoad's gate: "" when the kind may go out.
func _send_gate(kind: String) -> String:
	var lane: String = lane_of(kind)
	var why: String = ""
	if hushed:
		why = "a song is moving"
	elif lane in ["clock", "song", "shot"] and not _lane_on(lane, false):
		why = "engine %s=native" % lane
	if why != "" and not _gate_said.has(kind + why):
		_gate_said[kind + why] = true
		print("hexy proof: net_shell hold kind=%s why=%s" % [kind, why])
	return why


## main.gd `_process`, the five lanes' part: same clocks, same order.
func tick(peers: Variant) -> void:
	refresh_ids()
	presence.visitors.clear()
	if peers is Array:
		for p: Variant in peers:
			if p is Dictionary and bool((p as Dictionary).get("linked", false)):
				presence.visitors[String(p["id"])] = {"name": String(p.get("name", ""))}
	# (h2h fix, phone round 1) a lane whose engine is native is not stepped: no rounds, no re-asks,
	# no device takes; while a native song moves (hushed) nothing of these lanes steps at all.
	if chirp_sync != null and _lane_on("clock"):
		chirp_sync.fabric_id = mesh.fabric_id
		chirp_sync.tick(chirp_sense.now_nanos())
	if track_pool != null and _lane_on("song"):
		track_pool.fabric_id = mesh.fabric_id
		track_pool.tick(Clock.now_ms())
	if session_reel != null and _lane_on("song"):
		session_reel.fabric_id = mesh.fabric_id
		session_reel.tick(chirp_sense.now_nanos())
	if cam_session != null and _lane_on("shot"):
		cam_session.fabric_id = mesh.fabric_id
		cam_session.tick(chirp_sense.now_nanos())
	if not hushed:
		cam_road.tick(Clock.now_ms())
	_swap_retry_tick(Clock.now_ms())
	world.tick(Clock.now_ms())
	_chain_tick(Clock.now_ms())
	_peek_tick(Clock.now_ms())


## (b176) While sharing: the camera kept open, one small picture to the near Hexys every PEEK_MS.
func _peek_tick(now: int) -> void:
	if not bool(peek.sending):
		return
	if world.has_method("camera_only_on") and not bool(world.call("camera_only_on")):
		world.call("camera_only", true)
	if not peek.due(now) or not peek_source.is_valid():
		return
	var jpg: Variant = peek_source.call()
	if not (jpg is PackedByteArray) or (jpg as PackedByteArray).is_empty():
		return
	var body: Dictionary = peek.frame_body(mesh.fabric_id, jpg, now)
	if not body.is_empty():
		mesh.emit_event(PeekScript.KIND_FRAME, body, 1)


## (b176) share (the "live" cell) and look, each one tap on and one tap off.
func peek_share(on: bool) -> void:
	peek.sending = on
	world.call("camera_only", on)
	print("hexy proof: peek_share on=%s" % str(on))


func peek_look(on: bool) -> void:
	peek.watching = on
	if on:
		mesh.emit_event(PeekScript.KIND_ASK, PeekScript.ask_body(mesh.fabric_id), 1)
	print("hexy proof: peek_look on=%s" % str(on))


## main.gd `_on_fabric_event`, the lanes' part. True when a lane took the kind.
func _on_fabric_event(src: String, kind: String, body: Dictionary, _prov: String) -> bool:
	if kind == PeekScript.KIND_FRAME or kind == PeekScript.KIND_ASK:
		peek.on_event(src, kind, body, Clock.now_ms())
		if kind == PeekScript.KIND_ASK and not bool(peek.sending):
			spoke.emit("A Hexy near wants to look: tap share to send your camera.")
		return true
	# (h2h fix) a lane whose engine is native hears nothing: a peer's clock share would arm a
	# chirp_sync leg back (the mic and speaker taken under the native round).
	var lane: String = lane_of(kind)
	if lane != "" and lane != "road" and lane != "live" and not _lane_on(lane, false):
		return true
	if kind == ChirpSyncScript.KIND_ANNOUNCE \
			or kind == ChirpSyncScript.KIND_READY \
			or kind == ChirpSyncScript.KIND_ARRIVAL \
			or kind == ChirpSyncScript.KIND_RAVE \
			or kind == ChirpSyncScript.KIND_CLOCK \
			or kind == ChirpSyncScript.KIND_GRAPH:
		var line := String(chirp_sync.on_event(src, kind, body))
		if line != "":
			print("chirp: ", line)
		return true
	if kind == TrackPoolScript.KIND_OFFER or kind == TrackPoolScript.KIND_WANT \
			or kind == TrackPoolScript.KIND_CHUNK:
		if track_pool != null:
			var tline := String(track_pool.on_event(src, kind, body))
			if tline != "":
				print("track: ", tline)
		return true
	if kind == LiveStreamScript.KIND_START or kind == LiveStreamScript.KIND_FRAME \
			or kind == LiveStreamScript.KIND_STOP:
		if live_stream != null:
			var lline := String(live_stream.on_event(src, kind, body))
			if lline != "":
				print("live: ", lline)
		return true
	if kind == CamSessionScript.KIND_JOIN or kind == CamSessionScript.KIND_SYNC \
			or kind == CamSessionScript.KIND_ARM or kind == CamSessionScript.KIND_START \
			or kind == CamSessionScript.KIND_STOP or kind == CamSessionScript.KIND_DONE:
		if cam_session != null:
			var cline := String(cam_session.on_event(src, kind, body))
			if cline != "":
				print("cam: ", cline)
			if kind == CamSessionScript.KIND_DONE and String(engine.shot) != "hexcam" \
					and cam_session.generation_src() == mesh.fabric_id \
					and cam_session.upload_url() == "" \
					and int(cam_session.reports().size()) > cam_session.peer_ids().size():
				cam_deck.collect()
		return true
	if kind == SessionReelScript.KIND_CMD or kind == SessionReelScript.KIND_ASK \
			or kind == SessionReelScript.KIND_STATE:
		if session_reel != null:
			var sline := String(session_reel.on_event(src, kind, body))
			if sline != "":
				print("session: ", sline)
		return true
	if kind == CamRoadScript.KIND_PULL or kind == CamRoadScript.KIND_PIECE:
		cam_road.on_event(src, kind, body)
		return true
	return false


## What Share draws of the lanes: readings only.
func view() -> Dictionary:
	var rig: Dictionary = net.cam_snapshot() if cam_session != null else {}
	return {
		"song": {"current": String(track_pool.current_name()) if track_pool != null else "",
			"peer": net.clock_peer(), "deck_busy": bool(rave_deck.busy()),
			"offset_ms": chirp_sync.rave_offset_ms(net.clock_peer(), chirp_sense.now_nanos()) if chirp_sync != null and net.clock_peer() != "" else NAN,
			"chirp": chirp_sense.backend_name(), "reel": session_reel.state() if session_reel != null else {}},
		"shot": rig,
		"look": {"available": true, "looking": bool(peek.watching),
			"note": ("seeing a Hexy's camera" if not peek.newest(Clock.now_ms()).is_empty() else "waiting for a Hexy to share") if bool(peek.watching) else ""},
		"live": {"sending": bool(peek.sending)},
		"takes": takes(),
		"said": _last_line,
	}


# ── the Share cells (owner-approved honeycomb) ───────────────────────────────
## Each handle calls the seam the original's bar called for it (bar_modes.gd WIRING):
## SONG m.net.on_share_track_asked, SYNC m.net.on_sync_clock_asked, BEAT
## m.net.on_rave_asked, CALIBRATE m.net.on_calibrate_asked, JOIN m.cam_session.join,
## AIM m.cam_session.arm, CUT (bar_wiring ACT_CUT) m.cam_session.stop, SAY (one look)
## world.look, TONE m.net.on_live_set. Nothing here decides anything else.
func press(handle: String) -> void:
	match handle:
		"song_share":
			net.on_share_track_asked()
		"song_sync":
			net.on_sync_clock_asked()
		"song_beat":
			net.on_rave_asked()
		"song_calibrate":
			net.on_calibrate_asked()
		"song_pause":
			if session_reel != null:
				session_reel.pause()
		"song_resume":
			if session_reel != null:
				session_reel.resume()
		"shot_join":
			if cam_session != null:
				cam_session.join()
		"shot_arm":
			if cam_session != null:
				cam_session.arm(net._cam_url)
		"shot_cut":
			if cam_session != null:
				cam_session.stop()
		"look":
			# (b176) look shows a near Hexy's camera (it was this phone's own camera's caption)
			peek_look(not bool(peek.watching))
		"live":
			# (b176) share sends this phone's camera (it was a 440 Hz test tone on the live wire)
			peek_share(not bool(peek.sending))


## (one tap per feature, owner 2026-11-10) THE TAKE SWAP AFTER A NATIVE SHOT. The shot is the
## port's one tap (together.gd); once this phone's take is in the moment's folder, it is served on
## cam_deck's pull road over the mesh (cam_road, P2P, never a router) under the moment's key, and
## the ORIGINAL CamHaul pulls every other phone's take of that moment (pull road, its retries and
## fatal rule) into the gallery folder. Once per moment key; the gallery lists both takes.
const CamHaulScript = preload("res://scripts/logic/mesh/cam_haul.gd")
## (owner 2026-11-14) the clip, its photo and its sidecar (tools/hexcam_take.py reads it)
const SWAP_EXTS: Array[String] = ["mp4", "jpg", "json"]
var swap_haul: RefCounted = null
var _swapped_key: String = ""
var _own_takes: Array[String] = []
## into_path -> true while CamHaul's fetch is on the road
var _swap_fetch: Dictionary = {}
## (gd6, phone test: the Fold, the starter, said "take_swap 0 files went and 3 would not")
## a haul that ends with files missing is begun again for those files, every
## SWAP_RETRY_MS, until SWAP_RETRY_FOR_MS after the first haul of the key.
const SWAP_RETRY_MS: int = 700
const SWAP_RETRY_FOR_MS: int = 30000
var _swap_files: Array = []
var _swap_t0_ms: int = -1
var _swap_again_ms: int = -1


func haul_moment(mo: Dictionary) -> void:
	var key: String = String(mo.get("key", ""))
	var own: String = String(mo.get("own", ""))
	if key == "" or own == "":
		return
	# (h2h) served again each call: the still is exported after the clip, so it joins later.
	var base: String = own.get_basename()
	for ext: String in SWAP_EXTS:
		if FileAccess.file_exists(base + "." + ext):
			cam_road.extra_serve[key + "|" + ext] = base + "." + ext
			# (owner 2026-11-14) the gallery shows this phone's own photo and clip too
			if ext != "json" and not _own_takes.has(base + "." + ext):
				_own_takes.append(base + "." + ext)
	if key == _swapped_key:
		return
	_swapped_key = key
	if not _own_takes.has(own):
		_own_takes.append(own)
	var me: String = String(mo.get("me", ""))
	# (h2h) THE ONE TAKE ROAD: CamHaul writes each other phone's take straight into the moment's
	# folder (<dir>/<peer>.<ext>), where the shot's journal entry and the result read it; the
	# native still offer is gone. No folder given: the gallery's fallback folder.
	var dir: String = String(mo.get("dir", ""))
	var files: Array = []
	for id: Variant in mo.get("roster", []):
		var peer: String = String(id)
		if peer == "" or peer == me or peer == mesh.fabric_id:
			continue
		for ext: String in SWAP_EXTS:
			var into: String = dir.path_join(peer + "." + ext) if dir != "" \
				else "%s/%s.%s" % [CamDeckScript.FALLBACK_DIR, CamHaulScript.stem(key, peer), ext]
			files.append({"path": into, "ext": ext, "device": peer, "host": peer})
	if files.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(dir if dir != "" else CamDeckScript.FALLBACK_DIR)
	_swap_files = files
	_swap_t0_ms = Clock.now_ms()
	_swap_again_ms = -1
	_swap_begin(key, files)


func _swap_begin(key: String, files: Array) -> void:
	swap_haul = CamHaulScript.new()
	swap_haul.said.connect(func(l: String): print("hexy proof: take_swap " + l))
	swap_haul.wants_fetch.connect(_on_swap_fetch)
	swap_haul.haul_done.connect(func(_sent: int, failed: int): _swap_done(key, failed))
	print("hexy proof: take_swap key=%s files=%d" % [key, files.size()])
	swap_haul.begin(key, "", files)


## (gd6) Files that would not come are asked again, the joiner's not-yet patience on both sides.
func _swap_done(key: String, failed: int) -> void:
	if failed <= 0 or key != _swapped_key:
		return
	if Clock.now_ms() - _swap_t0_ms >= SWAP_RETRY_FOR_MS:
		print("hexy proof: take_swap gave_up key=%s missing=%d" % [key, failed])
		return
	_swap_again_ms = Clock.now_ms() + SWAP_RETRY_MS


func _swap_retry_tick(now_ms: int) -> void:
	if _swap_again_ms < 0 or now_ms < _swap_again_ms or _swapped_key == "":
		return
	_swap_again_ms = -1
	var missing: Array = []
	for f: Variant in _swap_files:
		if not FileAccess.file_exists(String((f as Dictionary)["path"])):
			missing.append(f)
	if missing.is_empty():
		return
	print("hexy proof: take_swap retry key=%s files=%d" % [_swapped_key, missing.size()])
	_swap_begin(_swapped_key, missing)


## CamHaul's wants_fetch on the pull road: the url's host is the peer's fabric id, its path
## /take/<sid>/<device>.<ext>; the bytes come over cam_road (the mesh), never a socket.
func _on_swap_fetch(url: String, into_path: String) -> void:
	var rest := url.trim_prefix("http://")
	var host := rest.substr(0, rest.find(":"))
	var path := rest.substr(rest.find("/"))
	var parts := path.trim_prefix("/take/").split("/")
	if host == "" or parts.size() != 2 or parts[1].rfind(".") <= 0:
		swap_haul.on_result(into_path, false, true)
		return
	var file: String = parts[1]
	var haul: RefCounted = swap_haul
	_swap_fetch[into_path] = true
	cam_road.fetch(host, parts[0], file.substr(0, file.rfind(".")), file.get_extension(), into_path,
		func(ok: bool, fatal: bool):
			_swap_fetch.erase(into_path)
			if ok and into_path.get_extension() != "json" and not _own_takes.has(into_path):
				_own_takes.append(into_path)
			if haul != null:
				haul.on_result(into_path, ok, fatal))


## The takes on this phone, newest first: what the gallery opened from the shot cell
## shows. cam_deck exports each take to Movies/Hexy through MediaStore (IxCap
## export_take); its own copies stay in its take folder, which is what can be listed.
## (b188, A22 fps: listing the take folders cost 30-58 ms every tick) the listing is read again
## only TAKES_MS after the last read or when this phone made a take; the paths kept in a set.
const TAKES_MS: int = 10000
var _takes_cache: Array = []
var _takes_ms: int = -1000000
var _takes_own_n: int = -1


## (b188) on the phone the folders are listed on a worker (30-60 ms there): the last listing
## answers meanwhile; tests and the desktop list at once.
var takes_async: bool = OS.get_name() == "Android"
var _takes_task: int = -1
var _takes_new: Array = []
var _takes_lock: Mutex = Mutex.new()


func takes() -> Array:
	var now: int = Clock.now_ms()
	if _takes_task >= 0 and WorkerThreadPool.is_task_completed(_takes_task):
		WorkerThreadPool.wait_for_task_completion(_takes_task)
		_takes_task = -1
		_takes_lock.lock()
		_takes_cache = _takes_new
		_takes_lock.unlock()
	if _takes_own_n == _own_takes.size() and now - _takes_ms < TAKES_MS and now >= _takes_ms:
		return _takes_cache.duplicate(true)
	_takes_ms = now
	_takes_own_n = _own_takes.size()
	if not takes_async:
		_takes_cache = _takes_read()
	elif _takes_task < 0:
		var dirs: Array = [cam_deck.take_folder(), CamDeckScript.FALLBACK_DIR]
		var own: Array = _own_takes.duplicate()
		_takes_task = WorkerThreadPool.add_task(func() -> void:
			var got: Array = _takes_list(dirs, own)
			_takes_lock.lock()
			_takes_new = got
			_takes_lock.unlock())
	return _takes_cache.duplicate(true)


func _exit_tree() -> void:
	if _takes_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_takes_task)
		_takes_task = -1


func _takes_read() -> Array:
	return _takes_list([cam_deck.take_folder(), CamDeckScript.FALLBACK_DIR], _own_takes)


static func _takes_list(dirs: Array, own_takes: Array) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for dir_path: String in dirs:
		var d := DirAccess.open(dir_path)
		if d == null:
			continue
		for f: String in d.get_files():
			if f.get_extension().to_lower() in ["mp4", "jpg"]:
				var p := dir_path.path_join(f)
				if not seen.has(p):
					seen[p] = true
					out.append({"path": p, "name": f.get_basename(),
						"t": FileAccess.get_modified_time(p)})
	for p: String in own_takes:
		if not seen.has(p) and FileAccess.file_exists(p):
			seen[p] = true
			out.append({"path": p, "name": p.get_file().get_basename(), "t": FileAccess.get_modified_time(p)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["t"]) > int(b["t"]))
	return out


# ── (h2h) THE HEAD-TO-HEAD ENGINES, driven by the same one-tap cells ─────────────────────
## The one tap of a feature on its ORIGINAL engine (EngineSwitch): "song" (share -> sync ->
## play, chained as net_wiring's handlers chain them; a tap while it plays stops it), "shot"
## (hexcam: tap = join + arm once the clock gate opens, tap again = cut; takes stay on each
## phone, the sync manifest is in each sidecar), "clock" (one chirp_sync round with `peer`).
## Answers {ok, reason}; every sentence is also spoken (spoke).
const CHAIN_WAIT_MS := 30000
var _chain: String = ""        # "" | song_sync | song_play | shot_arm
var _chain_since: int = 0
var _chain_sync_asked: bool = false
var _h2h_said: Dictionary = {}


func tap(feature: String, peer: String = "") -> Dictionary:
	if peer != "":
		_talk_target = peer
	print("hexy proof: h2h tap %s engine=%s" % [feature, _engine_of(feature)])
	match feature:
		"clock":
			if net.clock_peer() == "":
				_refuse("", "no Hexy near to time")
				return {"ok": false, "reason": "no Hexy near to time"}
			net.on_sync_clock_asked()
			return {"ok": true, "reason": ""}
		"song":
			if running("song"):
				_chain = ""
				rave_deck.stop()
				_speak("the song stopped")
				return {"ok": true, "reason": "stopped"}
			if net.clock_peer() == "":
				_refuse("", "no Hexy near to play with")
				return {"ok": false, "reason": "no Hexy near to play with"}
			net.on_share_track_asked()
			_chain_go("song_sync")
			net.on_sync_clock_asked()
			return {"ok": true, "reason": ""}
		"shot":
			if cam_session == null:
				return {"ok": false, "reason": "no rig"}
			var st: String = String(cam_session.state_name())
			if st == CamSessionScript.S_ARMED or st == CamSessionScript.S_RECORDING:
				_chain = ""
				cam_session.stop()
				return {"ok": true, "reason": "stopped"}
			cam_session.join()
			_chain_go("shot_arm")
			_chain_sync_asked = false
			_chain_tick(Clock.now_ms())
			return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "no such feature"}


## True while this feature's original engine is running (so the cell's second tap stops it).
func running(feature: String) -> bool:
	match feature:
		"song":
			return bool(rave_deck.busy()) or _chain.begins_with("song")
		"shot":
			if cam_session == null:
				return false
			var st: String = String(cam_session.state_name())
			return _chain == "shot_arm" or st == CamSessionScript.S_ARMED or st == CamSessionScript.S_RECORDING
	return false


func _engine_of(feature: String) -> String:
	return String(engine.get(feature)) if engine != null and engine.get(feature) != null else "native"


func _chain_go(step: String) -> void:
	_chain = step
	_chain_since = Clock.now_ms()


## The chain's next step, once a frame: no extra buttons between share, sync and play, or
## between join and arm.
func _chain_tick(now_ms: int) -> void:
	if _chain == "":
		return
	if now_ms - _chain_since > CHAIN_WAIT_MS:
		var why: String = ""
		if _chain == "shot_arm" and cam_session != null:
			why = String(cam_session.sync_report().get("why", ""))
		_chain = ""
		_refuse("", ("cannot record yet - " + why) if why != "" else "the round did not finish in time")
		return
	match _chain:
		"song_play":
			# the track is on the other phone (or no longer moving) -> one rave, the room's instant
			if track_pool == null or int(track_pool.serving_count()) == 0:
				_chain = ""
				net.on_rave_asked()
		"shot_arm":
			var st: String = String(cam_session.state_name())
			if st == CamSessionScript.S_ARMED or st == CamSessionScript.S_RECORDING:
				_chain = ""
				return
			if cam_session.peer_ids().is_empty():
				return
			if bool(cam_session.sync_report().get("ready", false)):
				_chain = ""
				cam_session.arm(net._cam_url)
			elif not _chain_sync_asked and chirp_sync != null and not bool(chirp_sync.running()):
				_chain_sync_asked = true
				_talk_target = String(cam_session.peer_ids()[0])
				net.on_sync_clock_asked()


## The comparable measurement lines (the same names the native engines print):
##   hexy proof: h2h clock engine=original peer=<id8> err_ms=<jitter of the round>
##   hexy proof: h2h song engine=original start_err_ms=<deck start vs the shared instant>
##   hexy proof: h2h shot engine=hexcam spread_ms=<first frame vs the shared start>
func _wire_h2h() -> void:
	if String(engine.shot) != "hexcam":
		cam_session.auto_join = false  # the native shot: no rig traffic in the background
	chirp_sync.round_done.connect(func(peer: String, _off: float, jitter: float, good: int, _d: int, _r: int):
		if good > 0:
			print("hexy proof: h2h clock engine=original peer=%s err_ms=%.2f" % [peer.left(8), jitter])
		if _chain == "song_sync":
			_chain_go("song_play"))
	rave_deck.started.connect(func(late_ms: int):
		print("hexy proof: h2h song engine=original start_err_ms=%d" % late_ms))
	cam_session.state_changed.connect(func(_from: String, to: String):
		if to != CamSessionScript.S_DONE:
			return
		var mine: Variant = cam_session.reports().get(mesh.fabric_id)
		var sid: String = String(cam_session.take_id())
		if mine is Dictionary and not _h2h_said.has(sid) and int(cam_session.start_shared_ns()) != 0:
			_h2h_said[sid] = true
			print("hexy proof: h2h shot engine=hexcam spread_ms=%.1f" % (
				float(int((mine as Dictionary).get("t_first", 0)) - int(cam_session.start_shared_ns())) / 1e6)))
