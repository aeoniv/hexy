extends RefCounted
## THE AIR: a test double for the ixmesh plugin, so the computer tests can run
## two or more Hexys in one process (step B6). It lives under tests/ and never
## in the app (export_presets.cfg excludes tests/*).
##
## Each link() is one phone's plugin. It answers the plugin's surface exactly
## as MeshPeer calls it -- plugin_version(), start(endpoint_name), stop(),
## broadcast(json), connected_peers(), link_token(endpoint) and the signals peer_found(endpoint,
## name), peer_lost(endpoint), event_received(endpoint, json),
## mesh_state(state, why), bandwidth_changed, probe_done -- and moves the bytes
## the way Nearby does: a started phone is linked to every started phone in its
## reach, both ends hear peer_found, and a broadcast reaches each linked phone
## once, as the same JSON text.
##
## Reach: everybody hears everybody (a room), unless line() or reach() says
## who can hear whom. Delivery is queued: by default the queue empties on the
## next idle frame (call_deferred), like a radio; with auto = false a test
## empties it itself with flush(), optionally in a shuffled order, which is how
## "whatever the order of arrival" is tested.
##
## (b6w) PERMISSIONS, as the plugin has them (ixmesh/3): need is what
## needs() answers (the permissions Nearby needs on the phone the test plays,
## e.g. the Nearby devices group, or precise location on Android 10 and 11);
## granted, when set, is asked at start() and on resume(): with it false the
## link says "waiting" and starts by itself on the next resume() that finds it
## true, as the plugin does on the grant's result. Unset: nothing is withheld.

const REQUIRES := "ixmesh/13"

var auto: bool = true
var _links: Array = []
## "a|b" (endpoint ids, sorted) -> true when the two can hear each other.
## Null: everyone hears everyone.
var _reach: Variant = null
var _queue: Array = []
## "a|b" -> the token of the link between a and b while it is up.
var _tokens: Dictionary = {}
var _flush_pending: bool = false
var delivered: int = 0


## One phone's plugin.
func link() -> Link:
	var l := Link.new()
	l.air = self
	l.endpoint = "ep%02d" % _links.size()
	_links.append(l)
	return l


## Only neighbours in `chain` can hear each other (a line of phones).
func line(chain: Array) -> void:
	_reach = {}
	for i in range(chain.size() - 1):
		reach(chain[i], chain[i + 1], true)
	_relink()


## Whether two phones can hear each other. Changing it links or unlinks them.
func reach(a: Link, b: Link, on: bool) -> void:
	if _reach == null:
		_reach = {}
		for x in _links:
			for y in _links:
				if x != y:
					(_reach as Dictionary)[_pair(x, y)] = true
	if on:
		(_reach as Dictionary)[_pair(a, b)] = true
	else:
		(_reach as Dictionary).erase(_pair(a, b))
	_relink()


func hears(a: Link, b: Link) -> bool:
	if a == b:
		return false
	return _reach == null or (_reach as Dictionary).has(_pair(a, b))


static func _pair(a: Link, b: Link) -> String:
	return "%s|%s" % [a.endpoint, b.endpoint] if a.endpoint < b.endpoint else "%s|%s" % [b.endpoint, a.endpoint]


## Links and unlinks every started pair to match the reach. Both ends of a
## link are set (and given the link's token, the same on both ends, new for
## every link, as Nearby's connection token is) before either end hears of it.
func _relink() -> void:
	var found: Array = []
	var lost: Array = []
	for a in _links:
		for b in _links:
			if a == b:
				continue
			var want: bool = a.running and b.running and hears(a, b)
			if want and not a.peers.has(b.endpoint):
				a.peers[b.endpoint] = b
				var pair: String = _pair(a, b)
				if not _tokens.has(pair):
					_tokens[pair] = Crypto.new().generate_random_bytes(16).hex_encode()
				a.tokens[b.endpoint] = _tokens[pair]
				found.append([a, b])
			elif not want and a.peers.has(b.endpoint):
				a.peers.erase(b.endpoint)
				a.tokens.erase(b.endpoint)
				_tokens.erase(_pair(a, b))
				lost.append([a, b])
	for f in found:
		(f[0] as Link).peer_found.emit((f[1] as Link).endpoint, (f[1] as Link).endpoint_name)
	for l in lost:
		(l[0] as Link).peer_lost.emit((l[1] as Link).endpoint)


## (ixmesh/7) The radio heartbeat of `from`, as the plugin sends it every 2 s whatever its
## engine does: each linked phone hears peer_alive(from's endpoint).
func alive(from: Link) -> void:
	for ep in from.peers:
		(from.peers[ep] as Link).peer_alive.emit(from.endpoint)


func _send(from: Link, json: String, except_ep: String = "") -> void:
	for ep in from.peers:
		if String(ep) == except_ep:
			continue
		_queue.append([from.peers[ep], from.endpoint, json])
	if auto and not _flush_pending and not _queue.is_empty():
		_flush_pending = true
		call_deferred("_auto_flush")


func _auto_flush() -> void:
	_flush_pending = false
	flush()


## Delivers everything queued, and what that sets off, until the air is quiet
## (at most `rounds` passes). order_seed >= 0 shuffles each pass's order
## with that seed. Returns how many messages were delivered.
func flush(order_seed: int = -1, rounds: int = 64) -> int:
	var n: int = 0
	var rng := RandomNumberGenerator.new()
	if order_seed >= 0:
		rng.seed = order_seed
	for _r in range(rounds):
		if _queue.is_empty():
			break
		var batch: Array = _queue
		_queue = []
		if order_seed >= 0:
			for i in range(batch.size() - 1, 0, -1):
				var j: int = rng.randi_range(0, i)
				var t: Variant = batch[i]
				batch[i] = batch[j]
				batch[j] = t
		for m in batch:
			var to: Link = m[0]
			if to.running and to.peers.has(String(m[1])):
				to.event_received.emit(String(m[1]), String(m[2]))
				n += 1
	delivered += n
	return n


## Tampers with what is in the air: every queued message passes through `f`
## (a Callable taking and returning the JSON text) before it is delivered.
func tamper(f: Callable) -> void:
	for m in _queue:
		m[2] = f.call(String(m[2]))


## Puts a message into the air as if `from` had sent it (a forger's radio).
func inject(from: Link, json: String) -> void:
	_send(from, json)


class Link:
	extends RefCounted
	signal peer_found(endpoint: String, peer_name: String)
	signal peer_lost(endpoint: String)
	signal event_received(endpoint: String, json: String)
	signal mesh_state(state: String, why: String)
	signal bandwidth_changed(endpoint: String, quality: String)
	signal probe_done(endpoint: String, dir: String, bytes: float, seconds: float)
	signal peer_alive(endpoint: String)

	var air = null
	var endpoint: String = ""
	var endpoint_name: String = ""
	var running: bool = false
	var version: String = REQUIRES
	## endpoint -> Link, the phones linked to this one now.
	var peers: Dictionary = {}
	## endpoint -> the token of the link to it (the same on both ends).
	var tokens: Dictionary = {}
	var sent: int = 0
	var need: PackedStringArray = PackedStringArray()
	var granted: Callable = Callable()
	var pending: bool = false

	func plugin_version() -> String:
		return version

	func needs() -> String:
		return ",".join(need)

	func start(name: String) -> void:
		endpoint_name = name
		if granted.is_valid() and not bool(granted.call()):
			pending = true
			mesh_state.emit("waiting", "Nearby devices is not granted yet")
			return
		pending = false
		running = true
		mesh_state.emit("on", "")
		air._relink()

	## The grant's result or the resume after it (IxMesh.kt): a start that
	## waited goes on now if the grant came.
	func resume() -> void:
		if pending and (not granted.is_valid() or bool(granted.call())):
			start(endpoint_name)

	func stop() -> void:
		pending = false
		running = false
		air._relink()
		mesh_state.emit("off", "")

	func broadcast(json: String) -> void:
		if not running:
			return
		sent += 1
		air._send(self, json)

	## (ixmesh/13) every link but one (a relay never goes back on its own link)
	var excepted: int = 0
	func broadcast_except(json: String, except_ep: String) -> void:
		if not running:
			return
		sent += 1
		excepted += 1
		air._send(self, json, except_ep)

	func link_token(endpoint: String) -> String:
		return String(tokens.get(endpoint, ""))

	func connected_peers() -> String:
		var ids: Array = peers.keys()
		ids.sort()
		return ",".join(PackedStringArray(ids))

	func probe_send(_endpoint: String, _bytes: int) -> bool:
		return false

	func probe_send_chunks(_endpoint: String, _bytes: int, _chunk: int) -> bool:
		return false
