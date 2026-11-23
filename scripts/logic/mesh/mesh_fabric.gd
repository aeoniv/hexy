class_name MeshFabric
extends Node
const Spine = preload("res://scripts/logic/floor/spine.gd")
## Store-and-forward event fabric over one or more MeshPeer links (the
## original's scripts/net/mesh_fabric.gd, built in step B6).
##
## A MeshPeer only reaches the phones it is linked to directly. The fabric
## turns that into a mesh: an envelope that arrives for the first time is
## delivered here AND sent on with one hop less while it has hops left
## (EventEnvelope.HOP_LIMIT, the settled rule: 3), so a figure from A reaches D
## through B and C when no two of them but neighbours can hear each other.
##
## Each message is handled once: the last SEEN_CAP event ids are remembered and
## a copy of one of them is dropped. Nothing caps the number of phones.
##
## SIGNED (B6). Every envelope this fabric speaks is signed with the install's
## RSA-2048 key, and its src is that key's SHA-256: the Hexy's id. A message
## whose signature is missing or does not hold, or whose src is not its key's,
## is dropped ALOUD (the `dropped` signal and one printed line) and changes
## nothing: it is not delivered, not relayed, not remembered as seen, and it
## moves no Hexy, link or clock. See EventEnvelope for what a forger can and
## cannot do.
##
## THE HEXYS AND THEIR LINKS. Every envelope carries the Hexys its origin is
## linked to directly (signed). So each phone knows, from what it heard:
##   - which Hexys are linked now: the ones it is linked to directly, and the
##     ones heard through another in the last STALE_PEER_MSEC (a Hexy heard
##     only through another ages out after 10 s of silence; a direct one stays
##     while its link is up and only dims, Presence);
##   - which pairs are linked: A and B are linked when each says so (me: when
##     I hold a link to it and it names me), so no link is drawn that one end
##     does not claim;
##   - graph(): the nodes reachable from me over those links, the links among
##     them and each one's hops from me. It depends only on what was heard,
##     never on the order it arrived in (the graph law, AC-P2q).
## Time is the one clock (Clock.now_ms); a test installs a fake one and hands
## the time in.
##
## WHO IS ON A LINK (fix round 1). A link is bound to a Hexy only by what the
## far end proves ON THAT LINK: when a link comes up, each side sends a signed
## hello (kind LINK_KIND, one hop, never relayed) naming the link tokens of
## its links; the transport gives both ends of one link the same token and
## every other link another (Nearby's connection authentication token). A
## hello that arrives over a link and names that link's token binds it to the
## hello's signer. Nothing a relay can write binds a link: the hops counter is
## not signed, and a hello forwarded over another link names the wrong token.
## Until its hello arrives a link carries only relayed traffic, and no
## addressed send (Wmn.send_history, send_wallet) goes to it.
##
## WHICH CLAIM IS NEWEST (fix round 1). Every envelope carries its origin's
## signed order [epoch, n] (EventEnvelope). A Hexy's links (nb) and the time
## it was last heard are taken only from a message newer than the last one
## taken, so a late old message changes nothing and the graph is the same in
## any arrival order. epoch is fixed when this fabric starts: `epoch` when the
## owner set it (Wmn: Identity.next_epoch, wall ms never below the last epoch
## the install kept, so a restart is newer even if the clock went back), else
## the one clock's wall ms, never below this process's last. n counts from 1.

signal fabric_event(src: String, kind: String, body: Dictionary, prov: String)
## Whole envelope, for tests and introspection (EventEnvelope.view: ttl, hops,
## eid, body). Apps want the above.
signal envelope_received(env: Dictionary)
signal peer_found(id: String, peer_name: String)
## THE NAME CORRECTION (field, m11): the moment a link's hello proves the Hexy
## behind it, the link is renamed with Identity.short_name of the Hexy's id,
## the one name every surface says.
signal peer_named(id: String, peer_name: String)
signal peer_lost(id: String)
## A Hexy left the set: its last direct link dropped, or (heard only through
## another) it went silent for STALE_PEER_MSEC.
signal peer_lost_src(id: String)
## A Hexy is linked to this phone directly (the first hello over a link that
## proves it). The hook the wiring hangs the linking exchange on.
signal linked(id: String)
## A message refused, aloud: who it claimed to be ("" when not even that) and why.
signal dropped(src: String, why: String)
## The link's state, from MeshPeer: "off" | "waiting" | "on" | "absent", and why.
signal state_changed(state: String, why: String)
signal stopping
signal started
## Link facts, forwarded with their TRANSPORT id (a fact about the wire, never
## about a Hexy's distance).
signal bandwidth_changed(id: String, quality: String)
signal probe_done(id: String, dir: String, bytes: float, seconds: float)
signal swarm_heading_received(peer_id: String, heading_rad: float, oa: float)
## (ixmesh/7) a Hexy proven on a link is there: its radio heartbeat arrived.
signal peer_alive_src(id: String)

var peer_headings: Dictionary = {}
var peer_respirations: Dictionary = {}
## fabric src id -> the whole last bio payload we heard from them, so a radar
## can draw a peer's heading, breath and habit without a second message kind.
var peer_bio: Dictionary = {}

const Envelope := preload("res://scripts/logic/mesh/event_envelope.gd")
const IdentityScript := preload("res://scripts/logic/mesh/identity.gd")
const SEEN_CAP := 2048
const DEFAULT_TTL := Envelope.HOP_LIMIT
## A Hexy heard only through another has no link here to drop, so silence
## ages it out: 10 s with no envelope naming it.
const STALE_PEER_MSEC := 10_000
## The hello that proves a link (see the header). Consumed here, never
## delivered to an app and never relayed.
const LINK_KIND := Spine.RADIO.mesh_link
## How many origins' last orders are kept (they outlive the age-out, so a late
## replay of an aged-out Hexy stays old).
const ORDER_CAP := 4096

## This Hexy's id: the SHA-256 (hex) of its public key, set by use_key().
var fabric_id := ""

var _key: CryptoKey = null
var _pk := ""
var _transports: Array[MeshPeer] = []
var _started := false
var _n := 0
## This fabric's epoch (see the header); -1 until start() fixes it. The owner
## may set it before start().
var epoch: int = -1
## The last epoch any fabric of this process took, so two starts in one
## millisecond still order.
static var _last_epoch: int = -1
var _seen := {}
var _seen_order: Array[String] = []
## transport peer id -> Hexy id, learned only from a hello proving that link.
var _peer_src := {}
## Hexy id -> the last order taken from it, [epoch, n].
var _order := {}
## transport peer id -> the ONE word shown for that link. See `peer_named`.
var _peer_names := {}
## Hexy id -> {"ms": Clock.now_ms() last heard, "nb": its direct links as it
## last said them (signed)}, both from its newest message only. Every Hexy
## heard, direct or relayed.
var _heard := {}
var _drops := 0
## (gd6, build 756) transport peer id -> Clock.now_ms() its link came up, kept
## while it is up: the radar draws it dim at once, before any hello proves who.
var _found_ms := {}
## Hexy id -> Clock.now_ms() its link was last proven or its radio said alive.
var _bound_ms := {}


## The install's key. Sets the id this fabric speaks under. Before start().
func use_key(key: CryptoKey) -> void:
	_key = key
	_pk = Ledger.public_key(key) if key != null else ""
	fabric_id = Ledger.hexy_id(key) if key != null else ""


func public_key() -> String:
	return _pk


## Register a link before start(): `link` is a test's stand-in, null takes
## the plugin the shell handed in (MeshPeer.plugin). Two links make this
## phone a bridge between two otherwise separate meshes.
func add_transport(link: Object = null) -> MeshPeer:
	var p := MeshPeer.new()
	p.link = link
	add_child(p)
	p.peer_found.connect(_on_transport_peer_found.bind(p))
	p.peer_lost.connect(_on_transport_peer_lost)
	p.event_received.connect(_on_transport_event.bind(p))
	p.state_changed.connect(func(s: String, w: String) -> void: state_changed.emit(s, w))
	p.bandwidth_changed.connect(func(id: String, q: String) -> void: bandwidth_changed.emit(id, q))
	p.probe_done.connect(func(id: String, d: String, b: float, s: float) -> void: probe_done.emit(id, d, b, s))
	p.peer_alive.connect(_on_transport_alive)
	_transports.append(p)
	return p


## Starts every link (a default one when none was added), as `display_name`.
## OK only if all came up. With no key nothing starts: a Hexy speaks signed or
## not at all.
func start(display_name: String = "") -> Error:
	if _key == null or fabric_id == "":
		push_warning("MeshFabric: no key, the mesh does not start")
		return ERR_UNCONFIGURED
	if epoch < 0:
		epoch = maxi(Clock.the().wall_ms(), _last_epoch + 1)
	_last_epoch = maxi(_last_epoch, epoch)
	_n = 0
	if _transports.is_empty():
		add_transport()
	var endpoint: String = display_name if display_name != "" else IdentityScript.NAME_PREFIX + fabric_id.substr(0, 8)
	var result := OK
	for t in _transports:
		var err := t.start(endpoint)
		if err != OK:
			result = err
	_started = result == OK
	if _started:
		started.emit()
	return result


func stop() -> void:
	if _started:
		stopping.emit()
	for p in _transports:
		p.stop()
	_started = false
	# The next start takes a new, later epoch (its counter starts again at 1).
	epoch = -1


func is_started() -> bool:
	return _started


func transport_count() -> int:
	return _transports.size()


## (b6w) The links' state as the plugin says it: "on" while any link is on,
## else the first link's ("waiting", "absent", "off"); "off" with none. And
## why, "" while on.
func link_state() -> Array:
	for p in _transports:
		if String(p.state) == "on":
			return ["on", ""]
	if _transports.is_empty():
		return ["off", ""]
	return [String(_transports[0].state), String(_transports[0].why)]


## Directly linked phones now (links held), across every transport.
func peer_count() -> int:
	var n := 0
	for p in _transports:
		n += p.peer_count()
	return n


func backend_name() -> String:
	if _transports.is_empty():
		return "none"
	var names: Array[String] = []
	for t in _transports:
		var b := t.backend_name()
		if not b in names:
			names.append(b)
	return "+".join(names)


func drop_count() -> int:
	return _drops


## Aim the payload probe at a transport peer id. Tries every transport, since
## only the one holding that link will accept it.
func probe(peer_id: String, total_bytes: int) -> bool:
	for p in _transports:
		if p.probe(peer_id, total_bytes):
			return true
	return false


func probe_chunks(peer_id: String, total_bytes: int, chunk_bytes: int) -> bool:
	for p in _transports:
		if p.probe_chunks(peer_id, total_bytes, chunk_bytes):
			return true
	return false


## Speak in your own voice. Returns the wire envelope sent ({} when nothing
## went out: not started, no key, or too large for one message).
func emit_event(kind: String, body: Dictionary, ttl: int = DEFAULT_TTL) -> Dictionary:
	return _originate(kind, body, ttl, Envelope.PROV_SELF)


## Report what you saw someone else do. Provenance only.
func witness(kind: String, body: Dictionary, ttl: int = DEFAULT_TTL) -> Dictionary:
	return _originate(kind, body, ttl, Envelope.PROV_WITNESSED)


func _originate(kind: String, body: Dictionary, ttl: int, prov: String) -> Dictionary:
	if sign_async and _key != null:
		return _originate_async(kind, body, ttl, prov)
	var env: Dictionary = _envelope(kind, body, ttl, prov)
	if env.is_empty():
		return {}
	if JSON.stringify(env).to_utf8_buffer().size() > Envelope.MAX_WIRE_BYTES:
		_drop(fabric_id, "a %s message is larger than one Nearby message (%d bytes)" % [kind, Envelope.MAX_WIRE_BYTES])
		return {}
	# Mark our own event seen so a neighbour's relay of it bounces off us.
	_mark_seen(String(env["eid"]))
	_send(env)
	return env


# ── (b188, A22 fps: every RSA signature took ~18 ms on the main thread, a chirp and a
# presence pulse each two seconds) THE SIGNER THREAD. On the phone an event's envelope is
# made on the main thread (its order, its eid, marked seen) and signed on one worker; it
# goes out on the next frame, in the order it was made. Tests and the desktop sign at once.
var sign_async: bool = OS.get_name() == "Android"
var _sign_thread: Thread = null
var _sign_sem: Semaphore = null
var _sign_lock: Mutex = Mutex.new()
var _key_lock: Mutex = Mutex.new()
var _sign_queue: Array = []
## (b194) kinds signed ahead of the rest: the hello, the clock and chirp kinds, the Hexy wire's
## wallet / control kind (rounds, stops). Set by the mesh; empty keeps the plain order.
var priority_kinds: PackedStringArray = PackedStringArray()
var _sign_quit: bool = false
## The base64 of an RSA-2048 signature: what "sg" adds to the wire.
const SG_CHARS: int = 344


func _originate_async(kind: String, body: Dictionary, ttl: int, prov: String) -> Dictionary:
	var env: Dictionary = _envelope_with(kind, body, ttl, prov, null)
	if env.is_empty():
		return {}
	if JSON.stringify(env).to_utf8_buffer().size() + SG_CHARS > Envelope.MAX_WIRE_BYTES:
		_drop(fabric_id, "a %s message is larger than one Nearby message (%d bytes)" % [kind, Envelope.MAX_WIRE_BYTES])
		return {}
	_mark_seen(String(env["eid"]))
	if _sign_thread == null:
		_sign_sem = Semaphore.new()
		_sign_thread = Thread.new()
		_sign_thread.start(_sign_loop)
	_sign_lock.lock()
	# (b194) a time-critical message (a round's request, the clock, a stop, a hello) is signed and
	# sent ahead of the routine traffic waiting in the queue
	if priority_kinds.has(kind):
		var at: int = 0
		while at < _sign_queue.size() and bool((_sign_queue[at] as Array)[1]):
			at += 1
		_sign_queue.insert(at, [env, true])
	else:
		_sign_queue.append([env, false])
	_sign_lock.unlock()
	_sign_sem.post()
	return env


func _sign_loop() -> void:
	while true:
		_sign_sem.wait()
		_sign_lock.lock()
		if _sign_quit:
			_sign_lock.unlock()
			return
		var env: Dictionary = (_sign_queue.pop_front() as Array)[0] if not _sign_queue.is_empty() else {}
		var key: CryptoKey = _key
		_sign_lock.unlock()
		if env.is_empty() or key == null:
			continue
		var digest: PackedByteArray = Envelope._digest(Envelope.signed_text(env))
		_key_lock.lock()
		env["sg"] = Marshalls.raw_to_base64(Crypto.new().sign(HashingContext.HASH_SHA256, digest, key))
		_key_lock.unlock()
		call_deferred("_send", env)


func _exit_tree() -> void:
	_sign_stop()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_sign_stop()


func _sign_stop() -> void:
	if _sign_thread == null:
		return
	_sign_lock.lock()
	_sign_quit = true
	_sign_lock.unlock()
	_sign_sem.post()
	_sign_thread.wait_to_finish()
	_sign_thread = null


## A signed envelope in this fabric's order ({} with no key).
func _envelope(kind: String, body: Dictionary, ttl: int, prov: String) -> Dictionary:
	if _key == null:
		return {}
	if epoch < 0:
		epoch = maxi(Clock.the().wall_ms(), _last_epoch + 1)
		_last_epoch = maxi(_last_epoch, epoch)
		_n = 0
	return _envelope_with(kind, body, ttl, prov, _key)


func _envelope_with(kind: String, body: Dictionary, ttl: int, prov: String, key: CryptoKey) -> Dictionary:
	if _key == null:
		return {}
	if epoch < 0:
		epoch = maxi(Clock.the().wall_ms(), _last_epoch + 1)
		_last_epoch = maxi(_last_epoch, epoch)
		_n = 0
	_n += 1
	var eid := "%s:%d:%d" % [fabric_id.substr(0, 16), epoch, _n]
	if key == null:
		return Envelope.make(eid, fabric_id, kind, body, ttl, prov, direct_ids(), null, _pk, [epoch, _n])
	_key_lock.lock()  # one signer of the key at a time (the worker signs too)
	var env: Dictionary = Envelope.make(eid, fabric_id, kind, body, ttl, prov, direct_ids(), key, _pk, [epoch, _n])
	_key_lock.unlock()
	return env


func _send(env: Dictionary) -> void:
	for p in _transports:
		p.broadcast(env)


## (b194) A relay: on its arriving transport to every link but the one it came in on.
func _send_relay(env: Dictionary, via: Variant, from_link: String) -> void:
	for p in _transports:
		if p == via and from_link != "" and p.has_method("broadcast_except"):
			p.broadcast_except(env, from_link)
		else:
			p.broadcast(env)


## THE HELLO: a signed message, one hop, on one transport, naming the tokens of
## every link that transport holds now. Sent whenever a link comes up there.
func _say_hello(p: MeshPeer) -> void:
	if _key == null or p == null:
		return
	var tokens: Array = []
	for id in p.connected_peers():
		var t: String = p.link_token(id)
		if t != "":
			tokens.append(t)
	if tokens.is_empty():
		return
	tokens.sort()
	p.broadcast(_envelope(LINK_KIND, {"lt": tokens}, 1, Envelope.PROV_SELF))


## A hello heard over `peer_id` on `via`: it binds that link to its signer only
## when it names that link's own token.
func _take_hello(peer_id: String, src_id: String, body: Dictionary, via: MeshPeer) -> void:
	if via == null:
		return
	var mine: String = via.link_token(peer_id)
	var named: Variant = body.get("lt", [])
	if mine == "" or not (named is Array) or not (named as Array).has(mine):
		return
	var bound: String = String(_peer_src.get(peer_id, ""))
	if bound == src_id:
		return
	if bound != "":
		_drop(src_id, "a hello naming a link already proven by another Hexy")
		return
	_learn_peer_src(peer_id, src_id)


## The Hexys this phone is linked to directly now, sorted.
func direct_ids() -> Array:
	var out: Array = []
	for tid in _peer_src:
		var id := String(_peer_src[tid])
		if not out.has(id):
			out.append(id)
	out.sort()
	return out


## A LINK CAME UP. Its beacon word is the transport's, not a name anything
## else says; until its hello proves the Hexy behind it, `hexy-?` is the
## honest placeholder. This side says its own hello at once.
func _on_transport_peer_found(id: String, _beacon_name: String, via: MeshPeer = null) -> void:
	if not _peer_names.has(id):
		_peer_names[id] = peer_name_of(id)
	if not _found_ms.has(id):
		_found_ms[id] = Clock.now_ms()
	peer_found.emit(id, String(_peer_names[id]))
	_say_hello(via)


## The one word for a transport link: Identity.short_name of the Hexy behind it.
func peer_name_of(transport_id: String) -> String:
	return IdentityScript.short_name(String(_peer_src.get(transport_id, "")))


func _learn_peer_src(peer_id: String, src_id: String) -> void:
	var was_direct: bool = direct_ids().has(src_id)
	_peer_src[peer_id] = src_id
	_bound_ms[src_id] = Clock.now_ms()
	if _found_ms.has(peer_id):
		print("hexy proof: mesh_identified %s after_link_ms=%d" % [src_id.left(8), Clock.now_ms() - int(_found_ms[peer_id])])
	var named := peer_name_of(peer_id)
	if String(_peer_names.get(peer_id, "")) != named:
		_peer_names[peer_id] = named
		peer_named.emit(peer_id, named)
	if not was_direct:
		linked.emit(src_id)


func _on_transport_peer_lost(id: String) -> void:
	# READ THE BRIDGE BEFORE BURNING IT: the Hexy id behind this link.
	var fid: String = String(_peer_src.get(id, ""))
	_peer_src.erase(id)
	_peer_names.erase(id)
	_found_ms.erase(id)
	if fid != "" and not _peer_src.values().has(fid):
		_bound_ms.erase(fid)
	if fid != "" and not _peer_src.values().has(fid):
		# Its last direct link is gone. It stays a Hexy heard through others
		# while they relay it, and ages out after STALE_PEER_MSEC otherwise.
		_forget_body(fid)
		peer_lost_src.emit(fid)
	peer_lost.emit(id)


func _forget_body(fid: String) -> void:
	peer_headings.erase(fid)
	peer_respirations.erase(fid)
	peer_bio.erase(fid)


## fabric src id -> where in their own day that peer is, 0..1. A peer whose last
## pulse said -1 is simply absent.
func peer_phase_by_src() -> Dictionary:
	var out := {}
	for src in peer_bio:
		var p := float((peer_bio[src] as Dictionary).get("phase", -1.0))
		if p >= 0.0:
			out[String(src)] = p
	return out


## fabric src id -> which chapter of the journey that peer is in.
func peer_stage_by_src() -> Dictionary:
	var out := {}
	for src in peer_bio:
		var s := int((peer_bio[src] as Dictionary).get("stage", -1))
		if s >= 0:
			out[String(src)] = s
	return out


## One beat on the one clock: a Hexy heard only through another and silent for
## STALE_PEER_MSEC leaves the set. A Hexy with a link here is never aged out by
## the clock (its link's loss is the signal); it only dims.
func tick(now_ms: int = -1) -> void:
	var now: int = now_ms if now_ms >= 0 else Clock.now_ms()
	var direct: Array = direct_ids()
	var stale: Array[String] = []
	for src in _heard:
		if direct.has(src):
			continue
		if now - int((_heard[src] as Dictionary)["ms"]) > STALE_PEER_MSEC:
			stale.append(String(src))
	for src in stale:
		_heard.erase(src)
		_forget_body(src)
		peer_lost_src.emit(src)


func _process(_delta: float) -> void:
	if _started:
		tick()


## `via` is the transport it came over (null when a test hands an envelope in
## by hand: then no hello can bind anything).
func _on_transport_event(peer_id: String, data: Dictionary, via: MeshPeer = null) -> void:
	var shape: String = Envelope.shape_error(data)
	if shape != "":
		_drop(String(data.get("src", "")) if data.get("src") is String else "", shape)
		return
	var src_id: String = data["src"]
	if src_id == fabric_id:
		return  # our own words coming back
	var eid: String = data["eid"]
	if String(data["kind"]) == LINK_KIND:
		# A hello is checked on every arrival (never through the seen-set: a
		# copy raced in over another link must not block the real one).
		var hello_why: String = Envelope.check(data)
		if hello_why != "":
			_drop(src_id, hello_why)
			return
		_take_hello(peer_id, src_id, Envelope.body_of(data), via)
		return
	if _seen.has(eid):
		return  # handled once already: a copy changes nothing
	var why: String = Envelope.check(data)
	if why != "":
		_drop(src_id, why)
		return
	_mark_seen(eid)
	var body: Dictionary = Envelope.body_of(data)
	var order: Array = Envelope.order_of(data)
	# Only the newest message from a Hexy says where its links are and when it
	# was last heard: a late old one (or a replay past the seen-set) moves
	# neither.
	if not _order.has(src_id) or Envelope.newer(order, _order[src_id]):
		_order[src_id] = order
		_heard[src_id] = {"ms": Clock.now_ms(), "nb": Envelope._strings(data["nb"])}
		if _order.size() > ORDER_CAP:
			for old in _order.keys():
				if not _heard.has(old):
					_order.erase(old)
					break
	envelope_received.emit(Envelope.view(data, body))
	var kind_str: String = data["kind"]
	if kind_str == "fly_bio_pulse":
		var h_val: float = float(body.get("heading", 0.0))
		var oa_val: float = float(body.get("oa", 0.5))
		peer_headings[src_id] = h_val
		peer_respirations[src_id] = oa_val
		peer_bio[src_id] = body.duplicate(true)
		swarm_heading_received.emit(src_id, h_val, oa_val)
	fabric_event.emit(src_id, kind_str, body, String(data["prov"]))
	if Envelope.may_relay(data, body):
		# (b194) sent on every transport, but never back over the link it came in on (that phone
		# has it); the other links of the same transport still get it
		_send_relay(Envelope.relayed(data), via, peer_id)
	tick()


## (ixmesh/7) The radio heartbeat of a link: it refreshes only a Hexy this fabric already proved
## on that link (its hello), never names one.
func _on_transport_alive(peer_id: String) -> void:
	var src: String = String(_peer_src.get(peer_id, ""))
	if src == "":
		return
	if _heard.has(src):
		(_heard[src] as Dictionary)["ms"] = Clock.now_ms()
	_bound_ms[src] = Clock.now_ms()
	peer_alive_src.emit(src)


func _drop(src: String, why: String) -> void:
	_drops += 1
	print("hexy.mesh drop %s: %s" % [src if src != "" else "?", why])
	dropped.emit(src, why)


func _mark_seen(eid: String) -> void:
	_seen[eid] = true
	_seen_order.append(eid)
	while _seen_order.size() > SEEN_CAP:
		_seen.erase(_seen_order.pop_front())


func seen_count() -> int:
	return _seen.size()


## What each Hexy heard last said its direct links are (from its newest
## message), Hexy id -> [ids].
func claims() -> Dictionary:
	var out := {}
	for src in _heard:
		out[src] = ((_heard[src] as Dictionary)["nb"] as Array).duplicate()
	return out


## When each Hexy heard was last heard (Clock.now_ms), Hexy id -> ms.
func heard_ms() -> Dictionary:
	var out := {}
	for src in _heard:
		out[src] = int((_heard[src] as Dictionary)["ms"])
	# (gd6, build 756) a proven link is heard when it was proven or said alive.
	for src in _bound_ms:
		out[src] = maxi(int(out.get(src, 0)), int(_bound_ms[src]))
	return out


## (gd6, build 756) Every link up now, proven or not, sorted by transport id:
## [{tid, src ("" until its hello proves the Hexy behind it), found_ms}].
func found_links() -> Array:
	var out: Array = []
	var ids: Array = _found_ms.keys()
	ids.sort()
	for tid in ids:
		out.append({"tid": String(tid), "src": String(_peer_src.get(tid, "")), "found_ms": int(_found_ms[tid])})
	return out


## THE HEXYS LINKED NOW AND THEIR LINKS, from what was heard (see the header).
##   nodes  ids reachable from me over the links, mine among them, sorted
##   edges  [a, b] with a < b, both nodes, each end naming the other; sorted
##   hops   id -> links from me on a shortest path (mine 0)
##   via    id -> the neighbour of mine on its shortest path with the smallest
##          id ("" for mine and for the ones linked to me directly)
## Order-free: built from sets, read in sorted order.
func graph() -> Dictionary:
	var says := {fabric_id: direct_ids()}
	for src in _heard:
		says[src] = (_heard[src] as Dictionary)["nb"]
	# (gd6, build 756) A hello that named this link's token is that Hexy's
	# signed word that it holds the link: it says me from that moment, not
	# from its next message (up to a heartbeat later, and never while it has
	# nothing to cast).
	for src in direct_ids():
		var nb: Array = (says.get(src, []) as Array).duplicate()
		if not nb.has(fabric_id):
			nb.append(fabric_id)
		says[src] = nb
	var adj := {}
	for a in says:
		for b in (says[a] as Array):
			if b != a and says.has(b) and (says[b] as Array).has(a):
				if not adj.has(a):
					adj[a] = []
				if not (adj[a] as Array).has(b):
					(adj[a] as Array).append(b)
	var hops := {fabric_id: 0}
	var via := {fabric_id: ""}
	var frontier: Array = [fabric_id]
	while not frontier.is_empty():
		var next: Array = []
		frontier.sort()
		for a in frontier:
			var around: Array = (adj.get(a, []) as Array).duplicate()
			around.sort()
			for b in around:
				if hops.has(b):
					continue
				hops[b] = int(hops[a]) + 1
				if a == fabric_id:
					via[b] = ""
				elif int(hops[a]) == 1:
					via[b] = String(a)
				else:
					via[b] = String(via[a])
				next.append(b)
		frontier = next
	var nodes: Array = hops.keys()
	nodes.sort()
	var edges: Array = []
	for a in nodes:
		for b in (adj.get(a, []) as Array):
			if String(a) < String(b) and hops.has(b):
				edges.append([String(a), String(b)])
	edges.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	return {"nodes": nodes, "edges": edges, "hops": hops, "via": via}


## THE ORGANISM ON THE WIRE. One pulse: which way the central complex is
## pointing, how hard the body is breathing, and the six-line habit the
## mushroom body has learned. It rides at ttl 1 on purpose -- a heading is a
## fact about a body in a room and stops in that room.
## Returns the envelope so a caller (and a test) can read what went out.
func broadcast_bio_state(heading_rad: float, oa: float, habit_bias: Array = [],
		q6: PackedFloat32Array = PackedFloat32Array(), q6_topk: int = 0,
		phase: float = -1.0, stage: int = -1) -> Dictionary:
	return emit_event("fly_bio_pulse",
		bio_payload(heading_rad, oa, habit_bias, q6, q6_topk, phase, stage), 1)


## The payload builder, pure and testable on its own. Floats are rounded to
## three decimals because nothing downstream draws finer than that.
##
## WHERE IN THE DAY, AND WHERE IN THE STORY. `phase` is the fraction of the
## internal day, 0..1, snapped to a hundredth; `stage` is the journey chapter.
## Both default to -1, the ONE word for "unknown".
static func bio_payload(heading_rad: float, oa: float, habit_bias: Array = [],
		q6: PackedFloat32Array = PackedFloat32Array(), q6_topk: int = 0,
		phase: float = -1.0, stage: int = -1) -> Dictionary:
	var habit := PackedFloat32Array()
	for h in habit_bias:
		habit.append(snappedf(float(h), 0.001))
	var body := {
		"heading": snappedf(heading_rad, 0.001),
		"oa": snappedf(oa, 0.001),
		"habit_bias": habit,
		"t": Clock.now_ms(),
		"phase": _wire_phase(phase),
		"stage": stage if stage >= 0 else -1,
	}
	if q6.size() > 0:
		if q6_topk > 0:
			body["q6k"] = _topk_pairs(q6, q6_topk)
		else:
			var mass := PackedFloat32Array()
			for v in q6:
				mass.append(snappedf(float(v), 0.001))
			body["q6"] = mass
	return body


## A phase as the wire carries it: -1.0 for unknown, otherwise a hundredth of a
## day in [0, 1). A phase that snapped up to a full turn comes back round to 0.
static func _wire_phase(phase: float) -> float:
	if not is_finite(phase) or phase < 0.0:
		return -1.0
	var p := snappedf(fposmod(phase, 1.0), 0.01)
	return 0.0 if p >= 1.0 else p


## THE CUBE, THINNED FOR THE WIRE: the k heaviest corners as flat (index, mass)
## pairs in descending mass.
static func _topk_pairs(q6: PackedFloat32Array, k: int) -> PackedFloat32Array:
	var order: Array[int] = []
	for i in range(q6.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool: return q6[a] > q6[b])
	var out := PackedFloat32Array()
	for n in range(mini(k, order.size())):
		out.append(float(order[n]))
		out.append(snappedf(float(q6[order[n]]), 0.001))
	return out


## READ EITHER SHAPE: the full `q6` or the thinned `q6k`; neither answers an
## empty array.
static func q6_of(body: Dictionary, states: int = 64) -> PackedFloat32Array:
	if body.has("q6"):
		return _as_floats(body["q6"])
	if not body.has("q6k"):
		return PackedFloat32Array()
	var pairs: PackedFloat32Array = _as_floats(body["q6k"])
	var out := PackedFloat32Array()
	out.resize(states)
	var i: int = 0
	while i + 1 < pairs.size():
		var idx: int = int(pairs[i])
		if idx >= 0 and idx < states:
			out[idx] = pairs[i + 1]
		i += 2
	return out


static func _as_floats(raw: Variant) -> PackedFloat32Array:
	if raw is PackedFloat32Array:
		return raw
	var out := PackedFloat32Array()
	if raw is Array or raw is PackedFloat64Array:
		for v in raw:
			out.append(float(v))
	return out


## KURAMOTO: an extra yaw rate, in radians per second, that pulls this body
## toward the swarm consensus.
func compute_kuramoto_coupling(current_heading: float, coupling_gain: float = 0.15) -> float:
	if peer_headings.is_empty():
		return 0.0
	var sum_sin := 0.0
	for pid in peer_headings:
		var target_angle: float = float(peer_headings[pid])
		sum_sin += sin(target_angle - current_heading)
	var n: float = float(peer_headings.size())
	return (coupling_gain / n) * sum_sin
