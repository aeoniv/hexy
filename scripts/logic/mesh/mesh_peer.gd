extends Node
class_name MeshPeer
## The mesh seam: ONE link, the ixmesh plugin (Google Nearby, P2P_CLUSTER:
## Bluetooth and the Wi-Fi radio directly between phones). Events are
## Dictionaries; frames never cross the mesh.
##
## (B6, D35) THE LINK OVER A SHARED NETWORK LEFT THE PHONE. The port's LAN
## backend (UDP beacons through whatever router the phones share)
## is gone, and nothing here falls back to one: with no plugin the mesh is
## absent, and says so. The computer tests run their phones over a stand-in
## link that lives under tests/ (tests/mesh/support/air.gd), never in the app.
##
## THE PLUGIN POINTER (rule R10's fix): the mesh never looks the singleton up.
## The shell (scripts/integration/hand_ins.gd) runs the version handshake and
## hands the handshaken IxMesh singleton in as `plugin`, or null. A test hands
## its stand-in to one peer as `link`. Either way the object answers the same
## surface: plugin_version(), start(endpoint_name), stop(), broadcast(json),
## connected_peers(), link_token(endpoint), and the signals
## peer_found(endpoint, name),
## peer_lost(endpoint), event_received(endpoint, json),
## mesh_state(state, why), bandwidth_changed(endpoint, quality),
## probe_done(endpoint, direction, bytes, seconds).
##
## NO DISTANCE (D2). The original turned Nearby's bandwidth class into a
## distance word ("room" / "far"); that is gone. bandwidth_changed stays as
## what it is, a fact about the link's speed, for the step that sends songs.

signal peer_found(id: String, peer_name: String)
signal peer_lost(id: String)
signal event_received(id: String, data: Dictionary)
## "off" | "waiting" (Nearby devices not granted yet: it starts by itself the
## moment Android grants it) | "on" | "absent" (it cannot run here: why says).
signal state_changed(state: String, why: String)
signal bandwidth_changed(id: String, quality: String)
signal probe_done(id: String, dir: String, bytes: float, seconds: float)
## (ixmesh/7) the radio's own heartbeat of a linked endpoint, every 2 s, the engine paused or not.
signal peer_alive(id: String)

## THE AAR THIS SCRIPT WAS WRITTEN AGAINST, compared with the link's own
## plugin_version() before anything is connected (scripts/logic/voice/seam.gd
## explains why a mismatch is refused aloud rather than half spoken).
const REQUIRES := "ixmesh/12"
const SIGNALS: PackedStringArray = ["peer_found", "peer_lost", "event_received",
	"mesh_state", "bandwidth_changed", "probe_done", "peer_alive"]

## The handshaken IxMesh singleton the shell hands in, or null (desktop,
## headless, every test that does not hand one).
static var plugin: Object = null


## (B13 slice 2) KEEP THE RADIOS while Hexy's keep service runs: on at a run's
## first beat, off when it stops (IxMesh.keep_radios). The plugin answers the
## radios now ("advertising=0|1 discovery=0|1 peers=<n>"); null when there is
## no plugin, and then nothing was asked.
static func keep_radios(on: bool) -> Variant:
	if plugin == null:
		return null
	return String(plugin.call("keep_radios", on))

## This peer's own link, when one is handed to it (a test's stand-in). Null:
## `plugin`.
var link: Object = null

var state: String = "off"
var why: String = ""
var _link: Object = null
var _calls: Dictionary = {}


## Opens the link as `endpoint_name` (the name Nearby advertises; the phone
## whose name sorts lower asks to connect, IxMesh.kt). OK when the link took
## the start (it may still be waiting for the grant); ERR_UNAVAILABLE when
## there is no link or it is the wrong version, said aloud.
func start(endpoint_name: String) -> Error:
	if _link != null:
		return OK
	var l: Object = link if link != null else plugin
	if l == null:
		_say("absent", "no Nearby on this device")
		return ERR_UNAVAILABLE
	# Bare call, no has_method guard: a JNISingleton answers has_method false
	# for every method it owns (scripts/logic/voice/seam.gd).
	var got: Variant = l.call("plugin_version")
	if typeof(got) != TYPE_STRING or String(got) != REQUIRES:
		_say("absent", "the mesh plugin answers %s, this script needs %s" % [str(got), REQUIRES])
		return ERR_UNAVAILABLE
	_link = l
	_calls = {
		"peer_found": func(id: String, n: String) -> void: peer_found.emit(id, n),
		"peer_lost": func(id: String) -> void: peer_lost.emit(id),
		"event_received": _on_json,
		"mesh_state": func(s: String, w: String) -> void: _say(s, w),
		"bandwidth_changed": func(id: String, q: String) -> void: bandwidth_changed.emit(id, q),
		"probe_done": func(id: String, d: String, b: float, s: float) -> void: probe_done.emit(id, d, b, s),
		"peer_alive": func(id: String) -> void: peer_alive.emit(id),
	}
	for s: String in SIGNALS:
		_link.connect(s, _calls[s])
	# start() re-announces the links it already holds, so it is called LAST,
	# after every connect above.
	_link.call("start", endpoint_name)
	return OK


func stop() -> void:
	if _link == null:
		return
	var l: Object = _link
	_link = null
	l.call("stop")
	for s: String in SIGNALS:
		if l.is_connected(s, _calls[s]):
			l.disconnect(s, _calls[s])
	_calls = {}
	_say("off", "")


## A peer freed without stop() still puts the radios down: the plugin outlives
## this node, and a link left advertising is a Hexy the others still hear.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _link != null:
		var l: Object = _link
		_link = null
		for s: String in SIGNALS:
			if _calls.has(s) and l.is_connected(s, _calls[s]):
				l.disconnect(s, _calls[s])
		l.call("stop")


func broadcast(data: Dictionary) -> void:
	if _link != null:
		_link.call("broadcast", JSON.stringify(data))


## (b194) To every link but `except_id` (the one a relayed message came in on).
func broadcast_except(data: Dictionary, except_id: String) -> void:
	if _link == null:
		return
	if Engine.has_singleton("IxMesh") or _link.has_method("broadcast_except"):
		_link.call("broadcast_except", JSON.stringify(data), except_id)
	else:
		_link.call("broadcast", JSON.stringify(data))


## Links held now (Nearby endpoint ids). Empty with no link.
func connected_peers() -> PackedStringArray:
	if _link == null:
		return PackedStringArray()
	var s := String(_link.call("connected_peers"))
	return PackedStringArray() if s.is_empty() else s.split(",")


## The token of the link to `id`: the same bytes on both ends of one link and
## different on every other link (Nearby's authentication token for that
## connection), "" when unknown. A hello that signs it proves who is on the
## other end of THIS link (MeshFabric); nothing a relay writes can.
func link_token(id: String) -> String:
	if _link == null:
		return ""
	var t: Variant = _link.call("link_token", id)
	return String(t) if typeof(t) == TYPE_STRING else ""


## Directly linked phones now.
func peer_count() -> int:
	return connected_peers().size()


func backend_name() -> String:
	return "nearby" if _link != null else "none"


## Fire a bulk payload at one link and time it (the Wi-Fi-upgrade probe of the
## original, kept for the step that sends songs). False with no link.
func probe(id: String, total_bytes: int) -> bool:
	if _link == null:
		return false
	return bool(_link.call("probe_send", id, total_bytes))


func probe_chunks(id: String, total_bytes: int, chunk_bytes: int) -> bool:
	if _link == null:
		return false
	return bool(_link.call("probe_send_chunks", id, total_bytes, chunk_bytes))


func _on_json(id: String, json: String) -> void:
	var p := JSON.new()
	if p.parse(json) != OK or not (p.data is Dictionary):
		return  # not a message of ours; the fabric never sees it
	event_received.emit(id, p.data)


func _say(s: String, w: String) -> void:
	if s == state and w == why:
		return
	state = s
	why = w
	if w != "":
		print("hexy.mesh %s: %s" % [s, w])
	state_changed.emit(s, w)
