extends Node
class_name MeshFabric
## Store-and-forward event fabric over one or more MeshPeer transports.
##
## A MeshPeer only reaches the peers it can see directly. The fabric turns that
## into a multi-hop mesh: an envelope that arrives for the first time is
## delivered locally AND rebroadcast with ttl-1, so an event from A reaches C
## through B even when A and C never discover each other.
##
## Loop control is the seen-set of eids, not the transport's sequence numbers:
## a relayed event is a *new* transport message with the *same* eid, so every
## node forwards it at most once no matter how many cycles the topology has.
##
## Backend-agnostic by construction: it only ever touches MeshPeer's signals
## and broadcast(), which behave the same over LanMesh and Android IxMesh.

signal fabric_event(src: String, kind: String, body: Dictionary, prov: String)
## Whole envelope, for tests and introspection (ttl, eid). Apps want the above.
signal envelope_received(env: Dictionary)
signal peer_found(id: String, peer_name: String)
## THE NAME CORRECTION (field, m11). A transport beacon names a phone in the
## transport's own id space — Nearby advertises `hexy-` + the first four of
## ANDROID_ID, so the same visitor the door and the radar call `hexy-205c`
## arrived in the workshop's RADIO section as `hexy-1e59`. Two words, one
## person, and no way to tell from the glass that they were the same.
##
## The fabric already holds the only bridge between the two spaces: `_peer_src`,
## learned first-hand from a hops-0 envelope. So the moment that bridge exists
## the fabric re-names the link and says so here, and the name it says is minted
## by `Identity.short_name` off the FABRIC id — the same call presence, the
## radar and the PEERS door make. One source, one word.
signal peer_named(id: String, peer_name: String)
signal peer_lost(id: String)
signal peer_lost_src(id: String)
signal stopping
signal started
## Proximity class for a peer, re-keyed from the transport's id to the FABRIC
## id the app knows them by — the only id presence and the radar ever see.
##
## The translation is the whole difficulty. A transport fact ("this link is
## Bluetooth-grade") describes the phone that handed us the bytes; the fabric id
## in an envelope names whoever originally spoke, and after a relay those are
## two different people. So the map is only ever learned from an envelope with
## `hops == 0`: heard first-hand, therefore the same phone. A peer reachable
## only through a relay gets no class at all rather than the relay's, and the
## radar falls back to its documented default for them.
signal peer_proximity(id: String, cls: String)
## Link facts, forwarded with their TRANSPORT id and deliberately not re-keyed.
## The re-keying above exists because a distance class is drawn on the radar
## next to a name; these two are not drawn anywhere. They describe the wire to
## the phone that handed us the bytes, the probe is aimed at that same wire by
## that same id, and translating them into fabric ids would only invite somebody
## to aim a probe at a peer three hops away that no transport can reach.
signal bandwidth_changed(id: String, quality: String)
signal probe_done(id: String, dir: String, bytes: float, seconds: float)
signal swarm_heading_received(peer_id: String, heading_rad: float, oa: float)

var peer_headings: Dictionary = {}
var peer_respirations: Dictionary = {}
## fabric src id -> the whole last bio payload we heard from them, so a radar
## can draw a peer's heading, breath and habit without a second message kind.
var peer_bio: Dictionary = {}

const Envelope := preload("res://scripts/logic/mesh/event_envelope.gd")
const IdentityScript := preload("res://scripts/logic/mesh/identity.gd")
const SEEN_CAP := 2048
const DEFAULT_TTL := 3
## A relayed (indirect) peer has no transport link to fire `peer_lost` when it
## goes away, so it is aged out by the clock instead: no fresh envelope naming
## it for this long and its bio state is dropped, the same fields a direct
## peer's disconnect already clears in `_on_transport_peer_lost`.
const STALE_PEER_MSEC := 10_000

## Fabric identity: independent of any transport, because after one relay the
## transport id belongs to the relay and only this id still names the origin.
var fabric_id := "%08x%08x" % [randi(), randi()]

var _transports: Array[MeshPeer] = []
var _tokens: Array[String] = []
var _started := false
var _n := 0
## fabric_id survives app launches; the sequence does not. Give each fabric
## instance a fresh event namespace so a surviving neighbour's seen-set does
## not discard new events after our counter restarts. The eid stays opaque to
## receivers and relays, preserving dedup and compatibility with older peers.
var _event_epoch := Crypto.new().generate_random_bytes(16).hex_encode()
var _seen := {}
var _seen_order: Array[String] = []
## transport peer id -> fabric id, learned only from first-hand envelopes.
var _peer_src := {}
## transport peer id -> last class it reported, held until we can name them.
var _peer_cls := {}
## transport peer id -> the ONE word shown for that link. See `peer_named`.
var _peer_names := {}
## fabric src id -> Time.get_ticks_msec() of the last envelope heard naming
## it, direct or relayed. Used to age out indirect peers; see STALE_PEER_MSEC.
var _peer_last_seen := {}


## Register an extra transport before start(). Each gets its own session token
## so a single node can straddle two otherwise disjoint meshes — that is what
## makes it a relay. Returns the MeshPeer for callers that want its backend.
func add_transport(session_token: String = "") -> MeshPeer:
	var p := MeshPeer.new()
	add_child(p)
	p.peer_found.connect(_on_transport_peer_found)
	p.peer_lost.connect(_on_transport_peer_lost)
	p.peer_proximity.connect(_on_transport_proximity)
	p.event_received.connect(_on_transport_event)
	p.bandwidth_changed.connect(func(id, q): bandwidth_changed.emit(id, q))
	p.probe_done.connect(func(id, d, b, s): probe_done.emit(id, d, b, s))
	_transports.append(p)
	_tokens.append(session_token)
	return p


## Starts every registered transport; registers a default one if none were
## added. Returns OK only if all transports came up.
func start(display_name: String, session_token: String = "") -> Error:
	if _transports.is_empty():
		add_transport(session_token)
	var result := OK
	for i in _transports.size():
		var err := _transports[i].start(display_name, _tokens[i])
		if err != OK:
			result = err
	_started = true
	started.emit()
	return result


func stop() -> void:
	if _started:
		stopping.emit()
	for p in _transports:
		p.stop()
	_started = false


func transport_count() -> int:
	return _transports.size()


func peer_count() -> int:
	var n := 0
	for p in _transports:
		n += maxi(0, p.peer_count())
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


## How far away a fabric id is, in hops, or -1 for "not known". Only 0 is ever
## returned as a positive answer, and that is the honest limit of what this node
## learns: `_peer_src` is built exclusively from `hops == 0` envelopes, so a
## fabric id in it is provably on the other end of a transport link we hold. A
## peer reached only through a relay is genuinely unplaced here — the envelope
## carries its own hop count, but nothing keeps a per-source tally, and inventing
## one would be a distance we cannot stand behind. Read-only, no traffic; the
## workshop panel is the only caller.
func hops_of_peer(fabric_peer_id: String) -> int:
	for tid in _peer_src:
		if String(_peer_src[tid]) == fabric_peer_id:
			return 0
	return -1


## Aim the payload probe at a transport peer id. Tries every transport, since
## only the one holding that link will accept it. False = nobody could.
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


## Speak in your own voice.
func emit_event(kind: String, body: Dictionary, ttl: int = DEFAULT_TTL) -> Dictionary:
	return _originate(kind, body, ttl, Envelope.PROV_SELF)


## Report what you saw someone else do. Provenance only: the fabric records
## that this node witnessed it and never turns that into a score.
func witness(kind: String, body: Dictionary, ttl: int = DEFAULT_TTL) -> Dictionary:
	return _originate(kind, body, ttl, Envelope.PROV_WITNESSED)


func _originate(kind: String, body: Dictionary, ttl: int, prov: String) -> Dictionary:
	_n += 1
	var eid := "%s:%s:%d" % [fabric_id, _event_epoch, _n]
	var env := Envelope.make(eid, fabric_id, kind, body, ttl, prov)
	# Mark our own event seen so a neighbour's relay of it bounces off us.
	_mark_seen(eid)
	_send(env)
	return env


func _send(env: Dictionary) -> void:
	for p in _transports:
		p.broadcast(env)


## A LINK CAME UP. Its beacon word is dropped on the floor on purpose: it was
## minted in the transport's id space and is not the name anything else in the
## app says. Until the first hops-0 envelope names the fabric id behind this
## link there is no name to give, and `short_name("")` — `hexy-?` — is the
## honest placeholder rather than a wrong word that reads as right.
func _on_transport_peer_found(id: String, _beacon_name: String) -> void:
	if not _peer_names.has(id):
		_peer_names[id] = peer_name_of(id)
	peer_found.emit(id, String(_peer_names[id]))


## The one word for a transport link: `Identity.short_name` of the fabric id
## behind it, or `hexy-?` while that is still unknown. Every screen that names a
## link reads through here.
func peer_name_of(transport_id: String) -> String:
	return IdentityScript.short_name(String(_peer_src.get(transport_id, "")))


## Files the fabric id behind a link and, if that changed the word a person
## reads, announces the correction. Called only from a hops-0 envelope.
func _learn_peer_src(peer_id: String, src_id: String) -> void:
	_peer_src[peer_id] = src_id
	if _peer_cls.has(peer_id):
		peer_proximity.emit(src_id, String(_peer_cls[peer_id]))
	var named := peer_name_of(peer_id)
	if String(_peer_names.get(peer_id, "")) != named:
		_peer_names[peer_id] = named
		peer_named.emit(peer_id, named)


func _on_transport_peer_lost(id: String) -> void:
	# READ THE BRIDGE BEFORE BURNING IT. `_peer_src` is the only map from this
	# transport id to the fabric id a heading/bio pulse was ever filed under;
	# erase it first and `fid` is always "", which used to leave a gone peer's
	# heading sitting in peer_headings forever -- exactly the stale entry
	# `peer_proximity_by_src` must never resurrect on the cls side either, so
	# both erasures happen off the same captured id.
	var fid: String = String(_peer_src.get(id, ""))
	_peer_src.erase(id)
	if fid != "" and not _peer_src.values().has(fid):
		peer_lost_src.emit(fid)
	_peer_cls.erase(id)
	_peer_names.erase(id)
	if fid != "":
		peer_headings.erase(fid)
		peer_respirations.erase(fid)
		peer_bio.erase(fid)
	peer_headings.erase(id)
	peer_respirations.erase(id)
	peer_bio.erase(id)
	peer_lost.emit(id)


## The class lands before we know the peer's fabric id (a connection comes up
## before its first heartbeat), so it is held and re-emitted the moment the
## first-hand envelope names them. Nothing is dropped for arriving early.
## fabric src id -> proximity class, for a radar that polls once a frame. Only
## peers whose fabric id we have learnt appear; the rest wait in _peer_cls.
func peer_proximity_by_src() -> Dictionary:
	var out := {}
	for tid in _peer_cls:
		if _peer_src.has(tid):
			out[String(_peer_src[tid])] = String(_peer_cls[tid])
	return out


## fabric src id -> where in their own day that peer is, 0..1. A peer whose last
## pulse said -1 -- no estimator on that phone yet -- is simply absent, the same
## bargain `peer_proximity_by_src` strikes for an unplaced link: a radar draws
## nobody it was told nothing about.
func peer_phase_by_src() -> Dictionary:
	var out := {}
	for src in peer_bio:
		var p := float((peer_bio[src] as Dictionary).get("phase", -1.0))
		if p >= 0.0:
			out[String(src)] = p
	return out


## fabric src id -> which chapter of the journey that peer is in. Absent for a
## peer who has not said, for the same reason as above.
func peer_stage_by_src() -> Dictionary:
	var out := {}
	for src in peer_bio:
		var s := int((peer_bio[src] as Dictionary).get("stage", -1))
		if s >= 0:
			out[String(src)] = s
	return out


## Ages out a relayed (indirect) peer's bio state once nothing has named it
## for STALE_PEER_MSEC. A direct peer is cleared by `_on_transport_peer_lost`
## the moment its link drops; a peer we only ever hear about through a relay
## holds no link here to drop, so the clock is the only signal that it is
## gone. Peers with a live direct link are skipped — their own disconnect
## handles cleanup and a clock should never race that.
func _prune_stale_relayed_peers() -> void:
	var now := Time.get_ticks_msec()
	var direct_srcs := {}
	for tid in _peer_src:
		direct_srcs[String(_peer_src[tid])] = true
	var stale: Array[String] = []
	for src in _peer_last_seen:
		if direct_srcs.has(src):
			continue
		if now - int(_peer_last_seen[src]) > STALE_PEER_MSEC:
			stale.append(String(src))
	for src in stale:
		_peer_last_seen.erase(src)
		peer_headings.erase(src)
		peer_respirations.erase(src)
		peer_bio.erase(src)
		peer_lost_src.emit(src)


func _on_transport_proximity(peer_id: String, cls: String) -> void:
	_peer_cls[peer_id] = cls
	if _peer_src.has(peer_id):
		peer_proximity.emit(String(_peer_src[peer_id]), cls)


func _on_transport_event(peer_id: String, data: Dictionary) -> void:
	if not Envelope.is_valid(data):
		return  # not ours (or malformed); the fabric shares the wire with nothing else yet
	# hops 0 means this envelope came straight from the phone that wrote it —
	# the only case in which a link-level fact about the sending phone may be
	# filed under this fabric id. See the peer_proximity signal above.
	if Envelope.hops_of(data) == 0 and String(data["src"]) != fabric_id:
		var src_id := String(data["src"])
		var bound := String(_peer_src.get(peer_id, ""))
		# First hops-0 envelope binds this transport peer to a fabric id
		# (trust on first use); a later hops-0 claiming another src is a
		# spoof and is dropped. Not a signature: relayed srcs stay unverified.
		if bound != "" and bound != src_id:
			return
		if bound == "":
			_learn_peer_src(peer_id, src_id)
	var eid: String = data["eid"]
	if _seen.has(eid):
		return
	_mark_seen(eid)
	envelope_received.emit(data)
	var src_id: String = str(data["src"])
	var kind_str: String = str(data["kind"])
	var body_dict: Dictionary = data.get("body", {})
	
	if kind_str == "fly_bio_pulse":
		var h_val: float = float(body_dict.get("heading", 0.0))
		var oa_val: float = float(body_dict.get("oa", 0.5))
		peer_headings[src_id] = h_val
		peer_respirations[src_id] = oa_val
		peer_bio[src_id] = body_dict.duplicate(true)
		_peer_last_seen[src_id] = Time.get_ticks_msec()
		swarm_heading_received.emit(src_id, h_val, oa_val)
		_prune_stale_relayed_peers()

	fabric_event.emit(src_id, kind_str, body_dict, str(data["prov"]))
	# ttl counts hops the event may still travel, so an envelope that arrived
	# with ttl 1 has spent its last hop: deliver it, do not pass it on.
	if Envelope.ttl_of(data) > 1:
		# Rebroadcast on every transport, including the one it arrived on:
		# links are not one broadcast domain, and the receiver's seen-set
		# makes the redundant copy free.
		_send(Envelope.relayed(data))


func _mark_seen(eid: String) -> void:
	_seen[eid] = true
	_seen_order.append(eid)
	while _seen_order.size() > SEEN_CAP:
		_seen.erase(_seen_order.pop_front())


func seen_count() -> int:
	return _seen.size()


## THE ORGANISM ON THE WIRE. One pulse: which way the central complex is
## pointing, how hard the body is breathing, and the six-line habit the
## mushroom body has learned. It rides at ttl 1 on purpose -- a heading is a
## fact about a body in a room and stops in that room (EventEnvelope's privacy
## law, which also strips `head` from anything a relay touches).
## Returns the envelope so a caller (and a test) can read what went out.
func broadcast_bio_state(heading_rad: float, oa: float, habit_bias: Array = [],
		q6: PackedFloat32Array = PackedFloat32Array(), q6_topk: int = 0,
		phase: float = -1.0, stage: int = -1) -> Dictionary:
	return emit_event("fly_bio_pulse",
		bio_payload(heading_rad, oa, habit_bias, q6, q6_topk, phase, stage), 1)


## The payload builder, pure and testable on its own. Floats are rounded to
## three decimals because nothing downstream draws finer than that and a phone
## should not pay for digits nobody reads.
##
## WHERE IN THE DAY, AND WHERE IN THE STORY. `phase` is the fraction of the
## internal day, 0..1, snapped to a hundredth -- about a quarter hour, which is
## finer than any glass draws a circadian arc and two bytes on the wire rather
## than five. `stage` is the journey chapter as a plain int. Both default to -1,
## the ONE word for "unknown": the estimator that computes a phase and the map
## that names a stage live elsewhere, and a pulse from a body that has neither
## must say so rather than claim midnight and chapter zero.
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
		# PORT CUT (s3 mesh): was Clock.now_ms() (scripts/core/clock.gd, not
		# mesh), which is exactly Time.get_ticks_msec().
		"t": Time.get_ticks_msec(),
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
## day in [0, 1). The day is a circle, so a phase that snapped up to a full turn
## comes back round to 0 rather than becoming a second midnight nothing else
## would compare equal to.
static func _wire_phase(phase: float) -> float:
	if not is_finite(phase) or phase < 0.0:
		return -1.0
	var p := snappedf(fposmod(phase, 1.0), 0.01)
	return 0.0 if p >= 1.0 else p


## THE CUBE, THINNED FOR THE WIRE. A 64-float mass is 256 bytes in a pulse that
## goes out twice a second to every hexy in the room, and almost all of those
## floats are noise around zero: the shape of the cloud is in its few heaviest
## corners. `q6k` carries those as flat (index, mass) pairs -- [i0, m0, i1, m1,
## ...] -- in descending mass, which is a third the size at k=8 and reconstructs
## to a mass a reader can use.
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


## READ EITHER SHAPE. A pulse from a peer may carry the full `q6` or the
## thinned `q6k`, depending on how that peer's drawer is set, and neither end
## negotiates: the reader simply understands both and answers 64 floats. A
## pulse carrying neither answers an empty array, which is the third legal
## thing a pulse may say about the cube.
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


## JSON hands numbers back as an untyped Array; the local path hands the packed
## one straight through. Both become the same 32-bit floats here.
static func _as_floats(raw: Variant) -> PackedFloat32Array:
	if raw is PackedFloat32Array:
		return raw
	var out := PackedFloat32Array()
	if raw is Array or raw is PackedFloat64Array:
		for v in raw:
			out.append(float(v))
	return out


## KURAMOTO, AND SOMEBODY LISTENS NOW. The value is an extra yaw rate, in
## radians per second, that pulls this body toward the swarm consensus; Wmn
## ticks it into HexyStore.swarm_yaw twice a second and the oracle adds it to
## the gyro sample. Two peers at +0.5 and -0.5 cancel; one peer at +1.0 pulls.
func compute_kuramoto_coupling(current_heading: float, coupling_gain: float = 0.15) -> float:
	if peer_headings.is_empty():
		return 0.0
	var sum_sin := 0.0
	for pid in peer_headings:
		var target_angle: float = float(peer_headings[pid])
		sum_sin += sin(target_angle - current_heading)
	var n: float = float(peer_headings.size())
	return (coupling_gain / n) * sum_sin
