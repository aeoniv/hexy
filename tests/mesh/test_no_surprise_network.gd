extends SceneTree
## NO SURPRISE NETWORK (this repo's own test). The owner's offline rule: the
## product opens no socket and sends no broadcast unless the person asked.
## The mesh is the only tech that does either (Wmn / MeshFabric / MeshPeer /
## LanMesh .start() bind a UDP port and beacon to the LAN), so:
##   (a) building the Ring and ticking it starts no mesh: Mesh.share reports
##       absent and no mesh network node exists anywhere in the tree;
##   (b) a text scan of every .gd under res://scripts/, res://ui/ and
##       res://scenes/ OUTSIDE res://scripts/logic/mesh/ fails on any `.start(`
##       called on a mesh network object outside a function whose name marks a
##       user action (USER_ACTION below).
## The mesh's own folder may start its own parts (Wmn starts its fabric, the
## fabric its transports); whoever starts Wmn is the one this guards.
##
## BLIND SPOTS (what this cannot see):
##   - dynamic calls: call("start"), callv, Callable(x, "start"), a start
##     wired to a signal and fired from boot;
##   - a receiver whose name and declaration hide what it is (an untyped var
##     handed a Wmn from elsewhere and named, say, `thing`);
##   - a user-action-named function that boot code calls anyway: the name is
##     trusted, not the call graph;
##   - sockets opened by anything other than the four mesh starts
##     (PacketPeerUDP, HTTPRequest, ...) and code outside the scanned folders
##     (addons/, tools/, tests/);
##   - .tscn-embedded scripts.
## Negative controls prove the scanner fires before trusting its silence.

const Ring = preload("res://scripts/integration/ring.gd")
const ROOTS: PackedStringArray = ["res://scripts/", "res://ui/", "res://scenes/"]
const MESH_ROOT: String = "res://scripts/logic/mesh/"
const NET_SCRIPTS: PackedStringArray = [
	"res://scripts/logic/mesh/wmn.gd", "res://scripts/logic/mesh/mesh_fabric.gd",
	"res://scripts/logic/mesh/mesh_peer.gd", "res://scripts/logic/mesh/lan_mesh.gd",
]
const NET_CLASSES: String = "Wmn|MeshFabric|MeshPeer|LanMesh"
## A function name that says a person did something.
const USER_ACTION: String = "^(_on_\\w*_(pressed|tapped|toggled|confirmed|accepted)|user_\\w+)$"

const Isolate = preload("res://tests/integration/support/isolate.gd")

var failed: bool = false
var _iso: Array = []
var _func_re: RegEx = RegEx.new()
var _start_re: RegEx = RegEx.new()
var _user_re: RegEx = RegEx.new()
var _const_re: RegEx = RegEx.new()
var _new_re: RegEx = RegEx.new()
var _typed_re: RegEx = RegEx.new()
var _name_re: RegEx = RegEx.new()


func _initialize() -> void:
	_iso = Isolate.paths("nsn")
	_func_re.compile("^(?:static\\s+)?func\\s+(\\w+)")
	_start_re.compile("([A-Za-z_][\\w\\.]*)\\s*\\.\\s*start\\s*\\(")
	_user_re.compile(USER_ACTION)
	_const_re.compile("(?:const|var)\\s+(\\w+)\\s*:?=\\s*(?:pre)?load\\(\\s*\"res://scripts/logic/mesh/(?:wmn|mesh_fabric|mesh_peer|lan_mesh)\\.gd\"")
	_typed_re.compile("var\\s+(\\w+)\\s*:\\s*(?:" + NET_CLASSES + ")\\b")
	_name_re.compile("(?i)(wmn|fabric|mesh|lan|peer|transport)")

	_controls()
	_ring_starts_nothing()
	_actions_start_nothing()
	_scan()
	Isolate.clean(_iso)
	quit(1 if failed else 0)


## (a) The Ring, built and ticked.
func _ring_starts_nothing() -> void:
	var ring = Ring.new()
	var out: Dictionary = ring.tick(1_700_000_000_000)
	var share: Dictionary = ring.mesh.share({})
	check(not bool(share.get("available", true)) and not bool(share.get("sent", true))
		and share.get("peers", 0) == null, "a ticked Ring's mesh reports absent and sends nothing")
	check(out.has("receipt"), "and the tick still ran end to end")
	var found: PackedStringArray = PackedStringArray()
	_find_net_nodes(root, found)
	check(found.is_empty(), "no Wmn/MeshFabric/MeshPeer/LanMesh node exists after the tick %s" % str(found))
	if ring.senses is Node:
		(ring.senses as Node).free()


## (s7 actions) Every action of the seam but mesh_start, tapped on a ticked
## ring, opens no socket: only the person's mesh_start starts the mesh.
func _actions_start_nothing() -> void:
	var ring = Ring.new("user://test_nsn_receipts.json")
	ring.tick(1_700_000_001_000)
	var ids: PackedStringArray = ring.actions.IDS
	for id in ids:
		if id == "mesh_start" or id == "leave" or id == "allow_all":
			continue
		ring.act(id, {"need": "body", "skill": "x", "peer": "x", "record": "x", "event": "x", "pack": "voice",
			"key": "acts.feed_strength", "value": 0.25, "name": "x", "text": "hi"})
		ring.tick(1_700_000_002_000)
	check(not bool(ring.mesh.started) and ring.mesh.lan == null,
		"every action but mesh_start leaves the mesh closed (%d actions tapped)" % (ids.size() - 3))
	check(ring.tick(1_700_000_003_000).peers == null, "and the tick's peers stay absent")
	check(not ring.actions.live.mic_open(), "and none of them opened the microphone (only allow_all may)")
	var http: Array = []
	_find_http(root, http)
	check(http.is_empty(), "and none of them made an HTTP request or a fetcher %s" % str(http))
	ring.close()
	for f in ["user://test_nsn_receipts.json", "user://test_nsn_receipts.json.bak"]:
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func _find_http(n: Node, found: Array) -> void:
	var sc: Script = n.get_script() as Script
	if n is HTTPRequest or (sc != null and sc.resource_path == "res://scripts/logic/voice/model_fetch.gd"):
		found.append(str(n.get_path()))
	for c: Node in n.get_children():
		_find_http(c, found)


func _find_net_nodes(n: Node, found: PackedStringArray) -> void:
	var s: Script = n.get_script() as Script
	if s != null and NET_SCRIPTS.has(s.resource_path):
		found.append(str(n.get_path()))
	for c: Node in n.get_children():
		_find_net_nodes(c, found)


## (b) The text scan.
func _scan() -> void:
	var files: PackedStringArray = PackedStringArray()
	for r: String in ROOTS:
		_walk(r, files)
	check(files.size() > 0, "scanned %d .gd files outside the mesh folder" % files.size())
	var bad: PackedStringArray = PackedStringArray()
	for f: String in files:
		for hit: String in _violations(FileAccess.get_file_as_string(f)):
			bad.append("%s: %s" % [f, hit])
	for b: String in bad:
		check(false, "mesh started outside a user action: " + b)
	check(bad.is_empty(), "nothing outside scripts/logic/mesh/ starts the mesh except from a user action")


## Each `.start(` on a mesh network receiver outside a user-action function.
func _violations(text: String) -> PackedStringArray:
	var lines: PackedStringArray = text.split("\n")
	var net_names: Dictionary = {}
	var aliases: PackedStringArray = PackedStringArray()
	for raw: String in lines:
		var m: RegExMatch = _const_re.search(raw)
		if m != null:
			aliases.append(m.get_string(1))
		m = _typed_re.search(raw)
		if m != null:
			net_names[m.get_string(1)] = true
	var new_pat: String = NET_CLASSES
	for a: String in aliases:
		new_pat += "|" + a
	_new_re.compile("(?:var\\s+)?(\\w+)\\s*(?::\\s*\\w+\\s*)?:?=\\s*(?:" + new_pat + ")\\.new\\(")
	for raw: String in lines:
		var m: RegExMatch = _new_re.search(raw)
		if m != null:
			net_names[m.get_string(1)] = true
	var out: PackedStringArray = PackedStringArray()
	var fn: String = ""
	for raw: String in lines:
		var code: String = raw
		var hash_at: int = code.find("#")
		if hash_at >= 0:
			code = code.substr(0, hash_at)
		var fm: RegExMatch = _func_re.search(code)
		if fm != null:
			fn = fm.get_string(1)
			continue
		for sm: RegExMatch in _start_re.search_all(code):
			var recv: String = sm.get_string(1)
			var last: String = recv.get_slice(".", recv.get_slice_count(".") - 1)
			var is_net: bool = net_names.has(last) or net_names.has(recv) \
				or _name_re.search(last) != null or NET_CLASSES.split("|").has(last)
			if is_net and _user_re.search(fn) == null:
				out.append("%s.start( in func %s" % [recv, fn if fn != "" else "<top level>"])
	return out


func _walk(dir_path: String, found: PackedStringArray) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for sub: String in dir.get_directories():
		_walk(dir_path.path_join(sub), found)
	for file: String in dir.get_files():
		var full: String = dir_path.path_join(file)
		if file.ends_with(".gd") and not full.begins_with(MESH_ROOT):
			found.append(full)


func _controls() -> void:
	check(not _violations("var wmn = null\nfunc _ready() -> void:\n\twmn.start(\"me\")\n").is_empty(),
		"control: wmn.start in _ready is caught")
	check(not _violations("const W = preload(\"res://scripts/logic/mesh/wmn.gd\")\nvar x = W.new()\nfunc boot():\n\tx.start(\"me\")\n").is_empty(),
		"control: a preload alias's instance started at boot is caught")
	check(not _violations("var x: MeshFabric = null\nfunc tick():\n\tx.start(\"me\")\n").is_empty(),
		"control: a typed MeshFabric started in tick is caught")
	check(_violations("var wmn = null\nfunc _on_join_pressed() -> void:\n\twmn.start(\"me\")\n").is_empty(),
		"control: wmn.start in a button handler passes")
	check(_violations("var timer = null\nfunc _ready() -> void:\n\ttimer.start(1.0)\n").is_empty(),
		"control: a Timer's start is not a mesh start")
	check(_violations("func _ready() -> void:\n\tpass # wmn.start(\"me\")\n").is_empty(),
		"control: a start in a comment is not a call")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
