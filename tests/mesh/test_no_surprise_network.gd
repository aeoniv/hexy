extends SceneTree
## NO SURPRISE NETWORK (this repo's own test). (B6, D35, D37, D20) THE RULE,
## restated: the mesh starts with the app, with no tap; its one link is the
## ixmesh plugin, Google Nearby between phones directly (Bluetooth and the
## Wi-Fi radio); nothing goes to the internet and nothing through a router.
## The one internet use in the whole app is the models' download (the voice
## pack, the finder's model), scripts/logic/voice/model_fetch.gd (D40),
## started only by the act download (W-b: scripts/integration/packs.gd; its
## own rule: tests/voice/test_offline.gd). The old rule ("only a tap starts
## the mesh", over a LAN that went through the router) is gone with the LAN.
##
##   (a) no socket of the app's own: a text scan of every .gd under scripts/,
##       ui/, scenes/ and addons/ finds no socket, HTTP, WebSocket, WebRTC,
##       ENet, TLS or name-lookup class and no browser open, in code (outside
##       comments and strings), except in model_fetch.gd -- named here whether
##       or not that file exists in this tree;
##   (b) the mesh's only way out is the plugin: no LAN backend file, MeshPeer
##       has no backend but the handed-in link, and the plugin's Kotlin speaks
##       only Nearby (P2P_CLUSTER), opens no socket and no URL, and asks the
##       OS for no permission itself (the one requester is Allow all);
##   (c) the mesh starts with no tap: the start doors take no user action, and
##       the plugin starts Nearby by itself when Android grants it (the Allow
##       all tap's dialog), on the grant's result or on the resume after it;
##   (d) building and ticking the Ring, and every action of the seam, opens
##       nothing: no socket node, no HTTP request (on a desktop there is no
##       Nearby, so the mesh is absent and says so).
## Negative controls prove the scanner fires before trusting its silence.
## (fix round 1) Every file the rings may write (receipts and their backups,
## skills, practice, leave, needs, the drawer, identity, consents, places, the
## brain pack's copy, the install key) lands in this test's own scratch folder
## (tests/support/scratch.gd), never in the Godot user folder.
##
## BLIND SPOTS: a class reached through ClassDB.instantiate("...") or a string
## built at run time; code outside the scanned folders (tools/, tests/);
## .tscn-embedded scripts; what Google Play services does inside Nearby (the
## phones' router check is the step's gate, not this file's).

const Ring = preload("res://scripts/integration/ring.gd")
const Scratch = preload("res://tests/support/scratch.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")
const ConfigScript = preload("res://scripts/integration/config.gd")
const IdentityScript = preload("res://scripts/logic/mesh/identity.gd")
const FlyConnectomeScript = preload("res://scripts/logic/brain/fly_connectome.gd")
const PacksScript = preload("res://scripts/integration/packs.gd")
const TickTimeScript = preload("res://scripts/integration/tick_time.gd")
const ROOTS: PackedStringArray = ["res://scripts/", "res://ui/", "res://scenes/", "res://addons/"]
## The one file that may reach the internet (D40), whether or not it is here.
const INTERNET_EXCEPTION: String = "res://scripts/logic/voice/model_fetch.gd"
## (b186) the named ways out the owner chose since D40, each opened only by the user's own act:
##   online_llm  - the optional online Gemini, with the user's own key (6a85f84, owner 2026-11-21)
##   cam_deck    - the ported camera deck's phone-to-phone frames (ix64-hexy, port = copy)
##   model/teach - a clip of the user's own opened in the phone's player (a local file, no network)
const NAMED_WAYS: PackedStringArray = ["res://scripts/integration/online_llm.gd", "res://scripts/integration/cam_deck.gd", "res://scripts/integration/model/teach.gd"]
const NET_WORDS: String = "PacketPeerUDP|UDPServer|StreamPeerTCP|TCPServer|HTTPRequest|HTTPClient|WebSocketPeer|WebSocketMultiplayerPeer|WebRTCPeerConnection|WebRTCMultiplayerPeer|WebRTCDataChannel|ENetConnection|ENetMultiplayerPeer|PacketPeerDTLS|DTLSServer|StreamPeerTLS|IP\\.resolve_hostname|IP\\.resolve_hostname_addresses|OS\\.shell_open|JavaScriptBridge"
const IXMESH_KT: String = "res://android_plugin/ixmesh/src/main/kotlin/com/ix64/hexy/mesh/IxMesh.kt"

var failed: bool = false
var _dir: String = ""
var _net_re: RegEx = RegEx.new()
var _string_re: RegEx = RegEx.new()


func _initialize() -> void:
	_isolate()
	_net_re.compile("\\b(" + NET_WORDS + ")\\b")
	_string_re.compile("\"(?:[^\"\\\\\\n]|\\\\.)*\"|'(?:[^'\\\\\\n]|\\\\.)*'")
	_controls()
	_scan()
	_only_the_plugin()
	_starts_with_no_tap()
	_ring_opens_nothing()
	_actions_open_nothing()
	_release()
	quit(1 if failed else 0)


## Every path a ring writes, into the scratch folder.
func _isolate() -> void:
	_dir = Scratch.make("nsn")
	check(_dir != "" and Scratch.outside_user_folder(_dir),
		"the test's files go to a new scratch folder outside the Godot user folder (%s)" % _dir)
	ActionsScript.skills_path = _dir.path_join("skills.json")
	ActionsScript.practice_path = _dir.path_join("practice.json")
	ActionsScript.leave_path = _dir.path_join("leave.json")
	ActionsScript.needs_path = _dir.path_join("needs.json")
	ActionsScript.places_path = _dir.path_join("places.json")
	ConfigScript.save_path = _dir.path_join("hexy.cfg")
	IdentityScript.config_path = _dir.path_join("identity.cfg")
	Consents.use_path(_dir.path_join("consents.json"))
	FlyConnectomeScript.bundled_install_root = _dir.path_join("models")
	Ledger.key_path = _dir.path_join("device_key.pem")
	TickTimeScript.history_path = _dir.path_join("lines_history.json")
	TickTimeScript.birth_path = _dir.path_join("birth.json")


## The defaults back, and the scratch folder gone.
func _release() -> void:
	ActionsScript.skills_path = "user://skills.json"
	ActionsScript.practice_path = "user://practice_log.json"
	ActionsScript.leave_path = "user://leave.json"
	ActionsScript.needs_path = "user://needs.json"
	ActionsScript.places_path = "user://places.json"
	ConfigScript.save_path = ConfigScript.SAVE_PATH
	IdentityScript.config_path = IdentityScript.CONFIG_PATH
	Consents.use_path("")
	FlyConnectomeScript.bundled_install_root = "user://models"
	Ledger.key_path = Ledger.KEY_PATH
	TickTimeScript.history_path = "user://lines_history.json"
	TickTimeScript.birth_path = "user://birth.json"
	check(Scratch.remove(_dir), "the scratch folder is removed again (%s)" % _dir)


## Net classes used in code in `text` (comments and strings stripped).
func _violations(text: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for raw: String in text.split("\n"):
		var code: String = _string_re.sub(raw, "\"\"", true)
		var hash_at: int = code.find("#")
		if hash_at >= 0:
			code = code.substr(0, hash_at)
		for m: RegExMatch in _net_re.search_all(code):
			out.append(m.get_string(1))
	return out


func _controls() -> void:
	check(not _violations("var r := HTTPRequest.new()").is_empty(), "control: an HTTPRequest is caught")
	check(not _violations("var u = PacketPeerUDP.new()\nu.set_broadcast_enabled(true)").is_empty(), "control: a UDP socket is caught")
	check(not _violations("func f():\n\tOS.shell_open(\"https://x\")").is_empty(), "control: opening a browser is caught")
	check(not _violations("var ws: WebSocketPeer = null").is_empty(), "control: a typed WebSocket is caught")
	check(_violations("# HTTPRequest is never used here\nvar s := \"PacketPeerUDP\"").is_empty(),
		"control: a name in a comment or a string is not a use")


## (a) The scan.
func _scan() -> void:
	var files: PackedStringArray = PackedStringArray()
	for r: String in ROOTS:
		_walk(r, files)
	check(files.size() > 100, "scanned %d .gd files under scripts/, ui/, scenes/ and addons/" % files.size())
	var bad: PackedStringArray = PackedStringArray()
	var exception_hits: int = 0
	for f: String in files:
		var hits: PackedStringArray = _violations(FileAccess.get_file_as_string(f))
		if hits.is_empty():
			continue
		if f == INTERNET_EXCEPTION:
			exception_hits += 1
			continue
		if NAMED_WAYS.has(f):
			continue
		bad.append("%s: %s" % [f, ", ".join(hits)])
	for b: String in bad:
		check(false, "a socket or a way out outside the one exception: " + b)
	check(bad.is_empty(), "no file opens a socket, an HTTP request or a URL but %s (D40)" % INTERNET_EXCEPTION)
	print("INFO: %s %s here%s" % [INTERNET_EXCEPTION, "is" if FileAccess.file_exists(INTERNET_EXCEPTION) else "is not",
		" and uses the network" if exception_hits > 0 else ""])


func _walk(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		_walk(dir_path.path_join(sub), found)
	for file: String in dir.get_files():
		if file.ends_with(".gd"):
			found.append(dir_path.path_join(file))


## (b) The only way out is the plugin.
func _only_the_plugin() -> void:
	check(not FileAccess.file_exists("res://scripts/logic/mesh/lan_mesh.gd"),
		"the LAN backend (UDP through whatever router the phones share) is gone from the app")
	var peer: Node = MeshPeer.new()
	MeshPeer.plugin = null
	check(peer.start("hexy-nsn") == ERR_UNAVAILABLE and peer.get_child_count() == 0 and peer.backend_name() == "none",
		"with no plugin MeshPeer opens nothing and falls back on nothing")
	peer.free()
	var kt: String = FileAccess.get_file_as_string(IXMESH_KT)
	check(kt.length() > 0, "the ixmesh plugin's Kotlin is in the tree")
	check(kt.contains("Strategy.P2P_CLUSTER") and kt.contains("Nearby.getConnectionsClient"),
		"it speaks Google Nearby, strategy P2P_CLUSTER (phones directly)")
	var kt_code: String = _kotlin_code(kt)
	var outs: PackedStringArray = PackedStringArray()
	for w: String in ["java.net", "HttpURLConnection", "URL(", "Socket(", "DatagramSocket", "okhttp", "WebView", "Intent.ACTION_VIEW"]:
		if kt_code.contains(w):
			outs.append(w)
	check(outs.is_empty(), "and opens no socket and no URL of its own %s" % str(outs))
	check(not kt_code.contains("requestPermissions("),
		"and asks the OS for no permission itself: the one requester is Allow all")


## Kotlin with comments taken out (// lines and /* */ blocks).
static func _kotlin_code(kt: String) -> String:
	var out: String = ""
	var in_block: bool = false
	for raw: String in kt.split("\n"):
		var line: String = raw
		if in_block:
			var end: int = line.find("*/")
			if end < 0:
				continue
			line = line.substr(end + 2)
			in_block = false
		var start: int = line.find("/*")
		if start >= 0:
			var end2: int = line.find("*/", start)
			if end2 < 0:
				in_block = true
				line = line.substr(0, start)
			else:
				line = line.substr(0, start) + line.substr(end2 + 2)
		var sl: int = line.find("//")
		if sl >= 0:
			line = line.substr(0, sl)
		out += line + "\n"
	return out


## (c) No tap: the doors take none, and the plugin starts when Android grants.
func _starts_with_no_tap() -> void:
	var src: String = FileAccess.get_file_as_string("res://scripts/logic/mesh/mesh.gd") \
		+ FileAccess.get_file_as_string("res://scripts/logic/mesh/wmn.gd")
	check(src.contains("func start(") and not src.contains("user_action") and not src.contains("tapped"),
		"the mesh's start doors take no user action")
	var kt: String = _kotlin_code(FileAccess.get_file_as_string(IXMESH_KT))
	var granted_starts: bool = false
	var at: int = kt.find("override fun onMainRequestPermissionsResult")
	if at >= 0:
		var body: String = kt.substr(at, 900)
		granted_starts = body.contains("startNearby()") and not body.contains("PERMISSION_REQUEST_CODE")
	check(granted_starts, "the plugin starts Nearby on any grant's result (the Allow all dialog), not only on its own request")
	var res_at: int = kt.find("override fun onMainResume")
	check(res_at >= 0 and kt.substr(res_at, 600).contains("startNearby()"),
		"and on the resume after the dialog, when the grant is there")


## (d) The Ring, built and ticked.
func _ring_opens_nothing() -> void:
	var ring = Ring.new(_dir.path_join("receipts_a.json"))
	var out: Dictionary = ring.tick(1_700_000_000_000)
	var share: Dictionary = ring.mesh.share({})
	check(not bool(share.get("available", true)) and not bool(share.get("sent", true)),
		"on a desktop there is no Nearby: the ring's mesh reports absent and sends nothing")
	check(out.has("receipt"), "and the tick still ran end to end")
	var found: PackedStringArray = PackedStringArray()
	_find_net_nodes(root, found)
	check(found.is_empty(), "no socket or HTTP node exists after the tick %s" % str(found))
	if ring.senses is Node:
		(ring.senses as Node).free()


## Every action of the seam, tapped on a ticked ring, opens no socket and makes
## no HTTP request (the model's download has its own test and its own tap).
func _actions_open_nothing() -> void:
	var ring = Ring.new(_dir.path_join("receipts_b.json"))
	ring.tick(1_700_000_001_000)
	var ids: PackedStringArray = ring.actions.IDS
	var tapped: int = 0
	for id in ids:
		if id == "map_close" or id == "chat_leave" or id == "allow_all" or id == "model_fetch" or id == "download":
			continue
		ring.act(id, {"need": "body", "skill": "x", "peer": "x", "record": "x", "event": "x", "pack": "voice",
			"key": "acts.feed_strength", "value": 0.25, "name": "x", "text": "hi"})
		ring.tick(1_700_000_002_000)
		tapped += 1
	var found: PackedStringArray = PackedStringArray()
	_find_net_nodes(root, found)
	check(found.is_empty(), "%d actions tapped: no socket and no HTTP request %s" % [tapped, str(found)])
	check(not ring.actions.live.mic_open(), "and none of them opened the microphone (only allow_all may)")
	# (W-b) The download act with no size to fetch (the memory not known, the
	# brain pack that ships inside the app) builds no fetch either.
	PacksScript.ram_reader = func() -> int: return -1
	ring.act("download", {"pack": "voice"})
	ring.act("download", {"pack": "brain"})
	PacksScript.ram_reader = Callable()
	found = PackedStringArray()
	_find_net_nodes(root, found)
	check(found.is_empty() and ring.pack_fetch.fetch == null,
		"the download with nothing to fetch builds no fetch and no HTTP request %s" % str(found))
	ring.close()


func _find_net_nodes(n: Node, found: PackedStringArray) -> void:
	var sc: Script = n.get_script() as Script
	if n is HTTPRequest or (sc != null and sc.resource_path == INTERNET_EXCEPTION):
		found.append(str(n.get_path()))
	for c: Node in n.get_children():
		_find_net_nodes(c, found)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
