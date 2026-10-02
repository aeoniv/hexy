extends RefCounted
## THE MESH FACADE the ring calls: share. (s7 actions, slice 6) Built on the
## ported LAN backend, LanMesh (scripts/logic/mesh/lan_mesh.gd: UDP beacons +
## JSON event datagrams; no native plugin -- the ixmesh AAR is not in this
## build, addons/ixmesh/bin holds only its VERSION).
##
## NOTHING STARTS IT BUT A PERSON. start() opens a UDP socket and beacons to
## the LAN; the shell calls it only from the mesh_start action (the offline
## rule, hand_ins.gd header; tests/mesh/test_no_surprise_network.gd). Until
## then share() reports absent and peers() is null.
##
## PEERS (contracts Mesh.peers() -> [{id, bearing, ring, hexagram}], NEW):
##   id, name    the peer's install id as its beacon claims it: each install
##               beacons its persistent id (Identity.stable_fabric_id, minted
##               once, kept in user://identity.cfg). CLAIMED, NOT PROVEN: no
##               signature scheme is ported, so nothing here is attested
##   ring        what the LAN can honestly say: "touch" for a peer on this very
##               machine, "room" for anyone else on the LAN; no RSSI exists
##   bearing     null: needs heading + ecoloc, not in this build
##   hexagram    the peer's X as it beacons it ("fig" every FIG_PERIOD_MS), or
##               null until heard; d = Hamming(own X, peer X) or null
##   linked      AUTO-LINK (AC-S06, states[n=5]: "two Hexys within the room
##               ring for 10 s link by themselves"): a peer heard without a
##               break (LanMesh drops one silent for 4 s) for link_after_ms
## pump() returns the links made on this call, for the shell to commit the
## connection act (the mesh add-on sensed another Hexy near).
##
## EXCHANGE (states[n=6]; AC-S08 "pending stays pending; delivered means
## received"; design review C06). send_offer(peer, item, record) to a LINKED
## peer only, with a transfer id:
##   pending    sent, no acknowledgement yet; re-sent with the SAME id every
##              RESEND_MS (the receiver dedupes by id) -- never flips on a timer
##   delivered  the recipient's mesh acknowledged the datagram ("ack")
##   kept / refused  the recipient's person chose (Keep / Refuse)
##   failed     no acknowledgement within GIVE_UP_MS: not delivered
## The receiver acknowledges every offer it takes in and holds it as an
## incoming event (state "offered") until its person keeps or refuses it;
## keep()/refuse() send the outcome back. A transport acknowledgement is only
## a transfer outcome: it proves no act and mints no receipt.
## BOUNDS (remote peers drive this state): offers are taken only from a
## LINKED peer, at most MAX_OPEN_OFFERS waiting and MAX_OPEN_BYTES of records
## held; past that an offer is not acknowledged (the sender sees no
## delivery). Offers, acks and outcomes go to the addressed peer only
## (LanMesh.send_to), never to everyone heard. A sent payload is dropped once
## delivered or failed; finished exchanges past MAX_EVENTS are pruned.

const LanMeshScript = preload("res://scripts/logic/mesh/lan_mesh.gd")

const FIG_PERIOD_MS: int = 2000
const RESEND_MS: int = 5000
const GIVE_UP_MS: int = 60000
## One offer must fit in one UDP datagram (65507 bytes); kept well under it.
const MAX_OFFER_BYTES: int = 60000
const MAX_OPEN_OFFERS: int = 8
const MAX_OPEN_BYTES: int = 262144
const MAX_EVENTS: int = 32

var lan: Node = null
var started: bool = false
var link_after_ms: int = 10000
## A session token: only peers beaconing the same one are heard (tests set
## one to keep their meshes apart; the product's is "").
var token: String = ""

var _peers: Dictionary = {}       # id -> {name, ring, first_ms, x, linked}
var _transfers: Dictionary = {}   # tid -> {id, peer, item, state, sent_ms, first_ms, payload}
var _incoming: Dictionary = {}    # tid -> {id, from, from_name, item, record, state}
var _order: Array = []            # event ids, newest last
var _now_ms: int = 0
var _last_pump_ms: int = -1
var _last_fig_ms: int = -1
var _own_x: Variant = null
var _seq: int = 0


## Open the LAN mesh as install `fabric_id`. Only the person's mesh_start
## may call this.
func start(display_name: String, fabric_id: String) -> Dictionary:
	if started:
		return {"ok": true, "reason": "already started"}
	if fabric_id == "":
		return {"ok": false, "reason": "no install id"}
	lan = LanMeshScript.new()
	lan.my_id = fabric_id
	var err: int = int(lan.start(display_name, token))
	if err != OK:
		lan.free()
		lan = null
		return {"ok": false, "reason": "the LAN mesh could not open a UDP port (46464-46467 busy or no network)"}
	lan.peer_found.connect(_on_found)
	lan.peer_lost.connect(_on_lost)
	lan.peer_proximity.connect(_on_proximity)
	lan.event_received.connect(_on_event)
	started = true
	return {"ok": true, "reason": "listening on the LAN as '%s'" % display_name}


func stop() -> void:
	if lan != null and is_instance_valid(lan):
		lan.stop()
		lan.free()
	lan = null
	started = false
	_peers.clear()


func my_id() -> String:
	return String(lan.my_id) if lan != null else ""


## One beat of the mesh on the ring's clock: read the socket, beacon our X,
## re-send what is pending, link who has been near long enough. Returns the
## links made now: [{id, name, ring}].
func pump(now_ms: int, own_x: Variant) -> Array:
	_now_ms = now_ms
	_own_x = own_x
	if not started or lan == null:
		return []
	var dt: float = 0.0 if _last_pump_ms < 0 else float(now_ms - _last_pump_ms) / 1000.0
	_last_pump_ms = now_ms
	lan.call("_process", maxf(dt, 0.0))
	if own_x is int and (_last_fig_ms < 0 or now_ms - _last_fig_ms >= FIG_PERIOD_MS):
		_last_fig_ms = now_ms
		lan.broadcast({"k6": "fig", "x": int(own_x)})
	for tid in _transfers:
		var t: Dictionary = _transfers[tid]
		if String(t.state) != "pending":
			continue
		if now_ms - int(t.first_ms) >= GIVE_UP_MS:
			t.state = "failed"
			t.why = "no acknowledgement in %d s" % (GIVE_UP_MS / 1000)
			t.erase("payload")
		elif now_ms - int(t.sent_ms) >= RESEND_MS:
			t.sent_ms = now_ms
			t.attempts = int(t.attempts) + 1
			lan.send_to(String(t.peer), t.payload)
	_prune()
	var links: Array = []
	for id in _peers:
		var p: Dictionary = _peers[id]
		if not bool(p.linked) and now_ms - int(p.first_ms) >= link_after_ms:
			p.linked = true
			links.append({"id": String(id), "name": String(p.name), "ring": String(p.ring)})
	return links


# -- what the LAN told us ----------------------------------------------------------

func _on_found(id: String, peer_name: String) -> void:
	_peers[id] = {"name": peer_name, "ring": "room", "first_ms": _now_ms, "x": null, "linked": false}


func _on_lost(id: String) -> void:
	_peers.erase(id)


func _on_proximity(id: String, cls: String) -> void:
	if _peers.has(id):
		(_peers[id] as Dictionary).ring = cls


func _on_event(src: String, data: Dictionary) -> void:
	var to: String = String(data.get("to", ""))
	if to != "" and to != my_id():
		return
	match String(data.get("k6", "")):
		"fig":
			var x: Variant = data.get("x")
			if _peers.has(src) and (x is int or x is float) and int(x) >= 0 and int(x) <= 63:
				(_peers[src] as Dictionary).x = int(x)
		"offer":
			var tid: String = String(data.get("tid", ""))
			if tid == "" or not is_linked(src):
				return  # only a linked peer may offer
			if _incoming.has(tid):
				lan.send_to(src, {"k6": "ack", "to": src, "tid": tid})
				return  # a re-send: acknowledged again, held once
			var rec: Variant = data.get("record", {})
			var size: int = JSON.stringify(rec).length()
			if not (rec is Dictionary) or _open_offers() >= MAX_OPEN_OFFERS or _open_bytes() + size > MAX_OPEN_BYTES:
				return  # full: not taken, not acknowledged
			lan.send_to(src, {"k6": "ack", "to": src, "tid": tid})
			var from_name: String = String((_peers.get(src, {}) as Dictionary).get("name", "?"))
			_incoming[tid] = {"id": tid, "from": src, "from_name": from_name, "item": String(data.get("item", "")),
				"record": rec, "bytes": size, "state": "offered", "dir": "in"}
			_order.append(tid)
		"ack":
			var t: Dictionary = _transfers.get(String(data.get("tid", "")), {}) as Dictionary
			if not t.is_empty() and String(t.peer) == src and String(t.state) in ["pending", "failed"]:
				t.state = "delivered"
				t.erase("payload")
		"outcome":
			var t2: Dictionary = _transfers.get(String(data.get("tid", "")), {}) as Dictionary
			var o: String = String(data.get("outcome", ""))
			if not t2.is_empty() and String(t2.peer) == src and o in ["kept", "refused"]:
				t2.state = o


# -- the facade --------------------------------------------------------------------

## contracts Mesh.peers(): null until started; [] = nobody near.
func peers() -> Variant:
	if not started:
		return null
	var out: Array = []
	for id in _peers:
		var p: Dictionary = _peers[id]
		var d: Variant = null
		if p.x != null and _own_x is int:
			d = _popcount(int(p.x) ^ int(_own_x))
		out.append({"id": String(id), "name": String(p.name), "ring": String(p.ring), "bearing": null,
			"hexagram": p.x, "d": d, "linked": bool(p.linked),
			"near_s": float(_now_ms - int(p.first_ms)) / 1000.0})
	return out


func peer_count() -> int:
	return _peers.size() if started else 0


func is_linked(peer: String) -> bool:
	return _peers.has(peer) and bool((_peers[peer] as Dictionary).linked)


## Offer `record` (named `item`) to a linked peer. {ok, reason, event?}.
func send_offer(peer: String, item: String, record: Dictionary) -> Dictionary:
	if not started:
		return {"ok": false, "reason": "the mesh is not started (Connect)"}
	if not _peers.has(peer):
		return {"ok": false, "reason": "no Hexy '%s' near" % peer}
	if not is_linked(peer):
		return {"ok": false, "reason": "not linked with %s yet: a link needs %d s near" % [
			String((_peers[peer] as Dictionary).name), link_after_ms / 1000]}
	_seq += 1
	var tid: String = "%s-%d-%d" % [my_id(), _now_ms, _seq]
	var payload: Dictionary = {"k6": "offer", "to": peer, "tid": tid, "item": item, "record": record}
	if JSON.stringify(payload).to_utf8_buffer().size() > MAX_OFFER_BYTES:
		return {"ok": false, "reason": "%s is too large for one datagram" % item}
	_transfers[tid] = {"id": tid, "peer": peer, "peer_name": String((_peers[peer] as Dictionary).name), "item": item,
		"state": "pending", "sent_ms": _now_ms, "first_ms": _now_ms, "attempts": 1, "payload": payload, "dir": "out"}
	_order.append(tid)
	lan.send_to(peer, payload)
	return {"ok": true, "reason": "sent %s to %s: pending" % [item, String((_peers[peer] as Dictionary).name)],
		"event": event(tid)}


## The incoming offer `tid`, for the shell to keep (it imports the record).
func incoming(tid: String) -> Dictionary:
	return _incoming.get(tid, {}) as Dictionary


## The person's answer to an incoming offer: "kept" or "refused", sent back.
func answer(tid: String, outcome: String) -> Dictionary:
	var e: Dictionary = _incoming.get(tid, {}) as Dictionary
	if e.is_empty():
		return {"ok": false, "reason": "no such incoming item"}
	if String(e.state) != "offered":
		return {"ok": false, "reason": "already %s" % String(e.state)}
	e.state = outcome
	e.erase("record")
	e.bytes = 0
	if lan != null:
		lan.send_to(String(e.from), {"k6": "outcome", "to": String(e.from), "tid": tid, "outcome": outcome})
	return {"ok": true, "reason": "%s %s" % [outcome, String(e.item)]}


func _open_offers() -> int:
	var n: int = 0
	for tid in _incoming:
		if String((_incoming[tid] as Dictionary).state) == "offered":
			n += 1
	return n


func _open_bytes() -> int:
	var n: int = 0
	for tid in _incoming:
		n += int((_incoming[tid] as Dictionary).get("bytes", 0))
	return n


## Drop the oldest finished exchanges past MAX_EVENTS (open ones are kept).
func _prune() -> void:
	var i: int = 0
	while _order.size() > MAX_EVENTS and i < _order.size():
		var tid: String = String(_order[i])
		var st: String = String(event(tid).get("state", ""))
		if st in ["pending", "offered"]:
			i += 1
			continue
		_transfers.erase(tid)
		_incoming.erase(tid)
		_order.remove_at(i)


func event(tid: String) -> Dictionary:
	if _transfers.has(tid):
		var t: Dictionary = _transfers[tid]
		return {"id": tid, "dir": "out", "item": String(t.item), "peer": String(t.peer), "peer_name": String(t.peer_name),
			"state": String(t.state), "attempts": int(t.attempts), "why": t.get("why")}
	if _incoming.has(tid):
		var e: Dictionary = _incoming[tid]
		return {"id": tid, "dir": "in", "item": String(e.item), "peer": String(e.from), "peer_name": String(e.from_name),
			"state": String(e.state)}
	return {}


## Every exchange, oldest first.
func events() -> Array:
	var out: Array = []
	for tid in _order:
		out.append(event(String(tid)))
	return out


func share(_event: Dictionary) -> Dictionary:
	if not started:
		return {"available": false, "sent": false, "peers": null, "reason": "mesh unavailable"}
	return {"available": true, "sent": false, "peers": _peers.size(), "reason": "LAN mesh"}


## A facade released without stop() still frees its socket's Node.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and lan != null and is_instance_valid(lan):
		lan.stop()
		lan.free()


static func _popcount(v: int) -> int:
	var n: int = 0
	while v != 0:
		n += v & 1
		v >>= 1
	return n
