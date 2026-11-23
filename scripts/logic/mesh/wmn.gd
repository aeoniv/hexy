class_name Wmn
extends Node
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")
const EventEnvelope = preload("res://scripts/logic/mesh/event_envelope.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")

## The Wireless Mesh Network, whose wire word is a hexagram.
##
## This node owns nothing it could borrow. The transport is `MeshFabric` over
## `MeshPeer` over the ixmesh plugin (Google Nearby, P2P_CLUSTER): Bluetooth
## and the Wi-Fi radio directly between phones, never a router and never the
## internet (B6, D35). What is new here is only what the fabric has no opinion
## about: that the payload is a figure, that the room has a clock, that the
## casts are kept, and that six lines is the whole of what a peer must
## understand to join in.
##
## Composition, layer by layer:
##   MeshFabric   signed store-and-forward envelopes, hops, dedup
##   Envelope6    one byte that IS the figure                  (this folder)
##   ChirpClock   the millisecond the room agrees on
##   Room         who is here and what they are all saying
##   Presence     the heartbeat that makes absence observable
##   Ledger       what was cast, and who says they saw it
##
## WHAT EACH HEXY SENDS (B6; interface.json together.sends), on every figure
## and every two-second heartbeat, to three hops: its name ("who"), its figure
## (six lines: byte 0 of the wire word, the body's six bits and six levels
## beside it), the way its phone points (one of 8 wedges, "w", only once a
## caller set it), measured facing ("hd", "ha": degrees and Android accuracy),
## and the names of the skills it can teach ("sk"). NEVER its
## birth figure: nothing here takes one, and _hello_keys() is the whole list of
## what a figure may carry (tests/mesh/test_mesh_line.gd holds it). Facing also
## rides the bio pulse, whose other body readings stay at one hop.
##
## ON LINKING (the hooks, not connected here): `linked(id)` when a Hexy is
## linked to this phone directly; send_history(to, items) and
## send_wallet(to, msg) put the lines' history (step B8) and the wallet's sync
## messages (step B10, Ledger.wallet_*) on that one link, and history_heard /
## wallet_heard hand what such a Hexy sent. The wiring slice connects them.

signal peer_figure(who: String, h: Dictionary)
## N8 step 4 -- a learned skill column arriving from another creature. The
## payload is `hexy/mb-skill-record/1` and nothing in this folder reads inside
## it: the mesh carries the envelope, `SkillLesson` decides whether it may be
## absorbed (pack hash, seed, C/T, KC count) and refuses when it cannot.
signal skill_record(who: String, rec: Dictionary)
signal room_changed(room_dict: Dictionary)
signal clock_synced(offset_ms: int)
signal clock_synced_for(who: String, offset_ms: int)
signal peer_gone(who: String)
## X3/B7 -- the relation between this node's last cast and a peer's figure,
## a relation between two six-bit figures, never a claim about the people.
## `snap` is PairRelation.relate() verbatim (the ONE activity rule): pair_id,
## a/b (figure of the lower/higher stable id), changing_lines, distance,
## status ok|same_figure|blocked|invalid, reason, suggestion, activity_id,
## rule_version (+ index, changing_mask, line). Identical on both phones.
## Emitted when it changes: a peer's figure/caps arrive, or we cast.
signal peer_relation(who: String, snap: Dictionary)
## (B6) A Hexy is linked to this phone directly now (MeshFabric.linked).
signal linked(who: String)
## (B6) What a directly linked Hexy sent for the linking exchange.
signal history_heard(who: String, items: Array)
signal wallet_heard(who: String, msg: Dictionary)
## (mc1) A chat message a directly linked Hexy sent to this phone (unchecked
## here: Mesh.chat_heard is the checked one).
signal chat_heard(who: String, msg: Dictionary)

const IdentityScript := preload("res://scripts/logic/mesh/identity.gd")
const HexyMsgScript := preload("res://scripts/logic/floor/msg.gd")
const HexyTopicScript := preload("res://scripts/logic/mesh/topic.gd")

## PORT CUT (s3 mesh): HANDED IN. The frozen file preloaded
## scripts/core/relation/relation.gd and called Cast.throws_of (both q6 now:
## PairRelation and Cast) and HexyConfig.peek() (scripts/core/config.gd, not
## ported). Mesh may not load q6 or the config, so the shell
## (scripts/integration/hand_ins.gd) hands them in; all three are read at call
## time, never at construction. With nothing handed in:
##   relation_script null -> relation() answers {} and no peer_relation is
##                           emitted (frozen: PairRelation.relate's snapshot);
##   cast_script null     -> a figure whose payload carries no six throws gets
##                           throws [] (frozen: derived by Cast.throws_of);
##   config_peek invalid  -> the frozen config's own defaults: the q6 mass
##                           rides the bio pulse (mesh.q6_on_wire true),
##                           thinned to the Q6_TOPK_DEFAULT = 8 heaviest
##                           corners (mesh.q6_topk 8). (The frozen file read
##                           topk 0 -- all 64 -- only when no HexyConfig
##                           instance existed, i.e. in headless tests.)
## The chirp stamps read Clock.now_ms() (B1: the one clock), which is what the frozen
## Clock.now_ms() (scripts/core/clock.gd, not mesh) returns.
static var relation_script: Script = null
static var cast_script: Script = null
## Answers the config object (get_value(key)) or null, like HexyConfig.peek().
static var config_peek: Callable = Callable()
## The frozen config's default for mesh.q6_topk (scripts/core/config.gd).
const Q6_TOPK_DEFAULT: int = 8
## Figure-payload key for this phone's activity capabilities {name: bool},
## present only once set_own_caps() is called. Absent = unknown = blocked.
const CAPS_KEY := "caps"

## HOW CLOSE TWO CIRCADIAN PHASES HAVE TO BE to be called the same hour: a
## tenth of the day, which is a bit under two and a half hours.
const PHASE_WINDOW: float = 0.1

## Throttle for the pheromone Sense a received figure turns into: one per
## peer per second, so a room full of hexys does not flood the brain bus at
## figure-cast rate. (see _take_figure / _publish_pheromone)
const PHEROMONE_PERIOD_MS := 1000

## The two ways a peer can smell of themselves. A CAST is news -- somebody
## threw a figure. An IDLE is only presence: the heartbeat that goes out every
## Presence.HEARTBEAT_MS carrying the organism's own latest Body, so a phone
## that arrives and says nothing still reaches the room's /sense within about
## two seconds. Both land on the same "pheromone" organ; meta.kind is the only
## difference, and it is there so a device logcat can tell them apart.
const PHEROMONE_IDLE := "idle"
const PHEROMONE_CAST := "cast"
## Payload key that marks a figure as the presence heartbeat rather than a
## cast. Absent on every figure a hexy actually threw.
const WIRE_IDLE_KEY := "idle"

## One kind on the fabric, because the kind that matters is in byte 0 of the
## payload. A fabric that had to learn a new `kind` string for every sort of
## figure would be a fabric this folder had forked rather than reused.
const WIRE_KIND := Spine.RADIO.wmn6
const WIRE_KEY := "e6"
## N8 step 4 -- the ONE new event kind on the fabric, additive: a taught skill
## column, creature to creature. It is deliberately NOT an `Envelope6` figure:
## byte 0 of the wire word is a hexagram and a skill column is not one, so
## rather than steal a meaning from a frozen contract this rides beside it as
## its own fabric kind. A peer that does not know the kind simply relays it.
const WIRE_KIND_SKILL := Spine.RADIO.wmn6skill
const SKILL_KEY := "sr"
## The mesh's own ceiling on a skill record, the same 4 KB the lesson asserts
## before it ever hands one over (N8 step 4).
const SKILL_RECORD_MAX_BYTES := 4096
## (B6) THE HOP RULE: a figure travels three hops (EventEnvelope.HOP_LIMIT),
## the line of four phones, one past the original's 2.
const FIGURE_TTL := EventEnvelope.HOP_LIMIT
## (B6) The linking exchange: one link, never relayed.
const WIRE_KIND_HISTORY := Spine.RADIO.wmn6hist
const WIRE_KIND_WALLET := Spine.RADIO.wmn6wallet
## (mc1) The chat together: one link, never relayed, like the history.
const WIRE_KIND_CHAT := Spine.RADIO.wmn6chat
## The most skill names a figure carries, and the longest name.
const MAX_SKILLS := 16
const MAX_SKILL_NAME := 64
## A chirp is a measurement between two phones and is meaningless anywhere else
## -- the same ruling EventEnvelope makes for `chirp` in PRIVATE_BODY_KEYS.
const CHIRP_TTL := 1
## A chirp's send stamp must sit within this of our own now, or it is not
## a clock sample -- a spoofed src cannot drag the median from far away.
const CHIRP_T3_WINDOW_MS := 3600000
## At most one clock sample per src per this many ms (local receive time).
const CHIRP_MIN_GAP_MS := 1000
## THE ORGANISM'S OWN BEAT, and it is not the room's. A figure is news and goes
## out when it changes; a heading is a continuous fact and goes out on a clock,
## twice a second, which is fast enough for a swarm to turn together and slow
## enough that a pocketful of phones is not a radio.
const BIO_PERIOD_MS := 500
## (b194, b193 phones: a round's request reached the other phone 40-100 s late) the phone's links
## are BLE only (ixmesh/10+): a signed bio beat twice a second queued ahead of every message;
## over BLE the beat goes out once every BIO_PERIOD_BLE_MS.
const BIO_PERIOD_BLE_MS := 4000
var bio_period_ms: int = BIO_PERIOD_BLE_MS if OS.get_name() == "Android" else BIO_PERIOD_MS

var fabric: MeshFabric = null
var clock := WireClock.new()
var ledger := Ledger.new()
var room := Room.new()
var presence := Presence.new()
var identity: Object = null

## (B6) This node's own link, when one is handed in (a test's stand-in from
## tests/mesh/support/air.gd). Null: the plugin the shell handed MeshPeer.
var link: Object = null
## (B6) The key it signs with. Null: the install's (Ledger.load_or_mint_key).
var key: CryptoKey = null
## Keep a record of every figure that crosses this node, our own and the rooms.
var keep_ledger := true

var _who := ""
var _started := false
var _self_h: Dictionary = {}
## fabric src id -> {s: their last send (their clock), r: our recv (our clock)}
var _heard := {}
var _chirp_last_ms := {}
## fabric src id -> their BODY bits, the half of a peer the room does not vote
## with but a glass may still want to draw.
var _peer_body := {}
## who -> last PairRelation snapshot, see peer_relation.
var _peer_rel := {}
## This phone's activity capabilities {name: bool}, or null = never stated.
var _own_caps: Variant = null
## who -> the capabilities that peer put on the wire; missing key = unknown.
var _peer_caps := {}
var _store: Node = null
var _binding := false
## The brain-bus topic, when a caller has one to attach. Out: broadcast() reads
## the latched "/body" msg (HexyMsg.KIND_BODY) to put on the wire instead of
## inventing one from store bits alone. In: each received figure becomes a
## "pheromone" Sense published on this bus, throttled per peer. Optional --
## a wmn with no bus attached still works exactly as before (store-only).
var _bus: Object = null
## fabric src id -> the wire's whole word: a HexyMsg Body reconstructed from
## payload["bw"] (body_from_wire), the fields peers() also exposes.
var _peer_body_msg := {}
## fabric src id -> next ms this node is allowed to publish a pheromone
## Sense for them. See PHEROMONE_PERIOD_MS.
var _pheromone_next_ms := {}
## Whether the bio pulse goes out at all. A test that only wants figures on the
## wire turns it off; the app leaves it on.
var bio_pulse := true
var _bio_next_ms := 0
## WHERE THIS BODY IS IN ITS OWN DAY AND ITS OWN STORY, as somebody else worked
## it out. Wmn computes neither: the phase comes from the entrainment estimator
## and the stage from the journey map, and this node's whole job is to put what
## they say on the wire beside the heading. -1/-1 until a caller speaks, which
## is the wire's word for "this phone does not know".
var _own_phase := -1.0
var _own_stage := -1
## (B6) The way this phone points, one of 8 wedges (0 = north, clockwise), or
## -1 while no compass said; and the names of the skills it can teach.
var _own_wedge := -1
var _own_facing: Dictionary = {}
var _own_skills: Array = []
## (cl2) the 8-hex prefixes of the Hexys I have met: carried in my figure, so the other side meets me at once.
var _own_met: Array = []
## who -> what that Hexy last sent: {"name", "wedge" (-1 unknown), "skills"}.
var _peer_hello := {}
var _absent_why := ""


## The one door for the two facts above. A caller that knows only the phase
## passes the stage it already set, so nothing is blanked by half an answer.
func set_own_phase(phase: float = -1.0, stage: int = -1) -> void:
	_own_phase = phase
	_own_stage = stage


func own_phase() -> float:
	return _own_phase


func own_stage() -> int:
	return _own_stage


func fabric_id() -> String:
	return fabric.fabric_id if fabric != null else ""


func display_name() -> String:
	return _who


## The clock the whole room is on. Every `when` this node writes uses it.
func now_ms() -> int:
	return clock.now_ms()


func offset_ms() -> int:
	return clock.offset_ms()


func started() -> bool:
	return _started


## -- LIFE --------------------------------------------------------------------

## Joins the mesh as `who` (the name it sends). No tap is needed: the mesh
## starts with the app (D37), and on a fresh install the link waits for
## Android's Nearby devices grant and starts by itself when it comes. The id is
## the key's (Ledger.hexy_id): `key` when handed in, else the install's own.
## ERR_UNCONFIGURED with no key, ERR_UNAVAILABLE with no link (no Nearby on
## this device): the mesh is then absent and this node says so (absent_why()).
func start(who: String) -> Error:
	if _started:
		return OK
	if link == null and MeshPeer.plugin == null:
		_absent_why = "no Nearby on this device"
		return ERR_UNAVAILABLE
	var k: CryptoKey = key if key != null else Ledger.load_or_mint_key()
	if k == null:
		_absent_why = "no key: this install could not make or read its key"
		return ERR_UNCONFIGURED
	_who = who
	if fabric == null:
		fabric = MeshFabric.new()
		# (b194) the hello, the clock kinds and the wallet / control wire go ahead of routine beats
		fabric.priority_kinds = PackedStringArray([MeshFabric.LINK_KIND, WIRE_KIND_WALLET, WIRE_KIND_CHAT, "chirp", "ready", "arrival", "clock", "rave"])
		add_child(fabric)
		fabric.add_transport(link)
		fabric.fabric_event.connect(_on_fabric_event)
		fabric.peer_lost.connect(_on_transport_lost)
		fabric.peer_alive_src.connect(_on_peer_alive)
		fabric.linked.connect(func(id: String) -> void: linked.emit(id))
		fabric.state_changed.connect(func(_s: String, w: String) -> void: _absent_why = w)
	fabric.use_key(k)
	identity = IdentityScript.load_or_mint(fabric.fabric_id, who)
	ledger.identity = identity
	# A restart is newer than anything this Hexy said before (Identity.next_epoch).
	fabric.epoch = IdentityScript.next_epoch(Clock.the().wall_ms())
	var err := fabric.start()
	if err != OK:
		return err
	_absent_why = ""
	_started = true
	set_process(true)
	return OK


func stop() -> void:
	if not _started:
		return
	set_process(false)
	if fabric != null:
		fabric.stop()
	_started = false


## Why the mesh is not running here ("" while it runs or was never started).
func absent_why() -> String:
	return _absent_why


## -- SPEAKING ----------------------------------------------------------------

## Send both figures. BYTE 0 OF THE WIRE IS THE HEAD -- the oracle a person
## threw is the one thing a room is entitled to read at a glance, and it is the
## head the room votes over. The body rides in the payload beside it.
## THE ROOM VOTES ON HEADS, and on heads only: byte 0 of the wire word is this
## hexy's HEAD and nothing else may be put there. `earth` is the altar, an
## optional passenger -- it rides in the payload under its own name so a peer
## that cares can read it and the vote never sees it.
func broadcast(head: Dictionary, body: Dictionary, earth: Dictionary = {}) -> Dictionary:
	if not _started:
		return {}
	var bits := int(head.get("bits", 0)) & 63
	var moving := int(head.get("moving", 0)) & 63
	var when := int(body.get("when", 0))
	if when <= 0:
		when = now_ms()
	var payload := {
		"moving": moving,
		"body": int(body.get("bits", 0)) & 63,
		"body_moving": int(body.get("moving", 0)) & 63,
		"throws": _throws_of(body, bits, moving),
		"when": when,
		"who": String(body.get("who", _who)),
		"source": String(body.get("source", "tap")),
		"sig": String(body.get("sig", "")),
	}
	if not earth.is_empty():
		payload["earth"] = int(earth.get("bits", 0)) & 63
		payload["earth_moving"] = int(earth.get("moving", 0)) & 63
	## THE ONE BODY SHAPE ON THE WIRE, ALONGSIDE THE LEGACY ENVELOPE.
	## "bw" (body-wire) is HexyMsg.body_to_wire() of the organism's own Body:
	## the latched "/body" topic message when a bus is attached, or -- no
	## bus, or nothing latched yet -- a Body minted from the store bits this
	## same payload already carries under "body" (the legacy trigram byte).
	## See the class doc comment for the legacy-vs-Body key table.
	var msg_body: Dictionary = _own_body()
	if msg_body.is_empty():
		msg_body = HexyMsgScript.body_from_bits(int(body.get("bits", 0)) & 63)
	if msg_body.get("bits") != null:
		payload["bw"] = HexyMsgScript.body_to_wire(msg_body)
	_put_caps(payload)
	_put_hello(payload)
	_self_h = _figure_from(fabric.fabric_id, bits, payload)
	room.set_self(bits, moving, now_ms(), fabric.fabric_id)
	_relate_all()
	if keep_ledger:
		ledger.append(_self_h, [])
	presence.force_due()
	presence.due(now_ms())
	## ONE LINE PER PULSE ON THE WIRE, for a device pass to grep out of logcat.
	print("hexy.wire tx head=%d body=%s" % [bits, str(payload.get("body"))])
	fabric.emit_event(WIRE_KIND,
		{WIRE_KEY: Envelope6.to_wire(Envelope6.KIND_FIGURE, bits, payload)},
		FIGURE_TTL)
	_publish_room()
	return _self_h


## The old name: "the body changed". The head is taken from the bound store,
## because the head is not this call's to invent.
func broadcast_figure(h: Dictionary) -> Dictionary:
	var head: Dictionary = {"bits": 0, "moving": 0}
	if _store != null:
		head = {"bits": _store.head_bits(), "moving": int(_store.head.get("moving", 0))}
	return broadcast(head, h)


## Vouch for a figure somebody else cast. Provenance, never a score.
func witness_figure(h: Dictionary) -> String:
	var id := Ledger.id_of(h)
	if keep_ledger:
		ledger.append(h, [fabric_id()])
	if _started:
		fabric.witness(WIRE_KIND,
			{WIRE_KEY: Envelope6.to_wire(Envelope6.KIND_WITNESS,
				int(h.get("bits", 0)) & 63, {"id": id, "who": fabric.fabric_id})},
			CHIRP_TTL)
	return id


func request_clock(who: String) -> bool:
	if not _started or who == "":
		return false
	for peer in peers():
		if String(peer.get("who", "")) == who and now_ms() - int(peer.get("last_seen_ms", 0)) <= 30000:
			send_chirp()
			return true
	return false


# B11 room-clock block: all new wire handling stays beside send_chirp.
const RoomClockScript := preload("res://scripts/logic/mesh/room_clock.gd")
var room_clock = RoomClockScript.new(true)
var _clock_session: int = -1
var _room_clock_proof_next: int = -1
## (gd6) room-clock beacons taken in: 0 on a phone means they never arrive.
var _room_clock_heard_n: int = 0
var _gathering: Dictionary = {}
var _gathering_events: Array = []

func send_chirp() -> void:
	if not _started:
		return
	var echo := {}
	for src in _heard:
		echo[src] = [int(_heard[src]["s"]), int(_heard[src]["r"])]
	fabric.emit_event(WIRE_KIND,
		{WIRE_KEY: Envelope6.to_wire(Envelope6.KIND_CHIRP,
			int(_self_h.get("bits", 0)),
			{"s": Clock.now_ms(), "e": echo})},
		CHIRP_TTL)


func room_clock_tick() -> void:
	if not _started or fabric == null:
		return
	if _clock_session != fabric.epoch:
		_clock_session = fabric.epoch
		_room_clock_proof_next = -1
		room_clock.reset(fabric_id())
		_gathering.clear()
		_gathering_events.clear()
	for transport in fabric._transports:
		if not transport.event_received.is_connected(_room_clock_arrived):
			transport.event_received.connect(_room_clock_arrived)
	if not fabric.peer_lost_src.is_connected(_room_clock_lost):
		fabric.peer_lost_src.connect(_room_clock_lost)
	var now: int = Clock.now_ms()
	var nodes: Array = hexys()
	var edges: Array = links()
	_gathering = Room.gather(nodes, edges, fabric_id(), now, _gathering)
	_gathering_events.append_array(_gathering.events)
	room_clock.prune(fabric.direct_ids(), now)
	# Time uses the current clique, never the gathering's link-loss grace.
	room_clock.discipline(Room.members(nodes, edges, fabric_id()), now)
	if room_clock._epoch == fabric_id() and room_clock.wall_offset == null:
		room_clock.wall_offset = float(Clock.the().wall_ms()) - (float(now) + room_clock._bias)
	if OS.is_debug_build() and OS.get_name() == "Android" and not fabric.direct_ids().is_empty() \
			and (_room_clock_proof_next < 0 or now >= _room_clock_proof_next):
		_room_clock_proof_next = now + 2000
		var state: Dictionary = room_clock.status(now)
		var epoch8: String = "none" if String(state.epoch) == "" else String(state.epoch).substr(0, 8)
		var err: String = "none" if state.err_ms == null else "%.1f" % float(state.err_ms)
		var gap: String = "none" if state.gap_ms == null else "%.1f" % float(state.gap_ms)
		print("hexy proof: room_clock ready=%s members=%d epoch=%s why=%s err=%s gap=%s epoch_why=%s heard=%d" % [
			str(state.ready), int(state.members), epoch8, String(state.why), err, gap,
			String(state.get("epoch_why", "")), _room_clock_heard_n])
	var stamp: Dictionary = room_clock.beacon(now, fabric.direct_ids())
	if not stamp.is_empty():
		fabric.emit_event(HexyMsgScript.KIND_ROOM_CLOCK, {"chirp": stamp}, 1)


## The fabric's envelope signal omits the arrival endpoint. Read its existing
## transport signal and proven endpoint->signer binding instead; verify again
## here because that signal also carries rejected frames. No fabric API changed.
func _room_clock_arrived(endpoint: String, wire: Dictionary) -> void:
	if String(wire.get("kind", "")) != HexyMsgScript.KIND_ROOM_CLOCK:
		return
	if String(fabric._peer_src.get(endpoint, "")) != String(wire.get("src", "")):
		return
	if EventEnvelope.check(wire) != "":
		return
	_room_clock_heard(EventEnvelope.view(wire, EventEnvelope.body_of(wire)))


func _room_clock_heard(envelope: Dictionary) -> void:
	if String(envelope.kind) != HexyMsgScript.KIND_ROOM_CLOCK:
		return
	var who: String = String(envelope.src)
	if int(envelope.hops) != 0 or int(envelope.t0) != 1 or not fabric.direct_ids().has(who):
		return
	if not HexyMsgScript.room_clock_valid(envelope.body):
		room_clock.forget(who)
		return
	_room_clock_heard_n += 1
	room_clock.receive(who, envelope.body.chirp, Clock.now_ms())


func _room_clock_lost(who: String) -> void:
	room_clock.forget(who)


func clock_for(who: String) -> Dictionary:
	if not _started or fabric == null or not fabric.direct_ids().has(who):
		return {}
	return room_clock.offset(who, Clock.now_ms())


func room_time() -> Dictionary:
	return room_clock.status(Clock.now_ms()) if _started else {"ready": false, "instant_ms": null}


## (ck1) This phone's own stamps of a pair round with a direct neighbour
## (room_clock.gd air_heard); they ride in the next room-clock beacon.
func air_heard(who: String, round_id: String, self_us: Array, other_us: Array, read_ms: float) -> bool:
	if not _started or fabric == null or not fabric.direct_ids().has(who):
		return false
	return room_clock.air_heard(who, round_id, self_us, other_us, read_ms, Clock.now_ms())


func air_status(who: String) -> Dictionary:
	if not _started or fabric == null:
		return {}
	return room_clock.air_status(who, Clock.now_ms())


func gathering() -> Dictionary:
	return {"clock_base": Clock.BASE, "clock_id": fabric_id(),
		"gathered": bool(_gathering.get("gathered", false)) if _started else false,
		"who": _gathering.get("who", []).duplicate() if _started else [],
		"count": int(_gathering.get("count", 0)) if _started else 0,
		"since_ms": _gathering.get("since_ms") if _started else null,
		"figure": _gathering.get("figure") if _started else null}


func take_gatherings() -> Array:
	var events: Array = _gathering_events.duplicate(true)
	_gathering_events.clear()
	return events
# End B11 room-clock block.

## -- HEARING -----------------------------------------------------------------

func _on_fabric_event(src: String, kind: String, body: Dictionary, _prov: String) -> void:
	if src == fabric.fabric_id:
		return
	if kind == WIRE_KIND_SKILL:
		ingest_skill(src, body)
		return
	if kind == WIRE_KIND_HISTORY or kind == WIRE_KIND_WALLET or kind == WIRE_KIND_CHAT:
		_take_linking(src, kind, body)
		return
	if kind != WIRE_KIND:
		return
	ingest(src, body)


## N8 step 4 -- put a taught skill column on the air. The record is opaque
## here; the only thing this node judges is that it is small enough to be a
## mesh message at all. Returns false (and sends nothing) when it is not.
func send_skill_record(rec: Dictionary) -> bool:
	if not _started or fabric == null or rec.is_empty():
		return false
	if JSON.stringify(rec).to_utf8_buffer().size() > SKILL_RECORD_MAX_BYTES:
		return false
	print("hexy.wire tx skill=%s" % String(rec.get("skill_id", "")))
	fabric.emit_event(WIRE_KIND_SKILL, {SKILL_KEY: rec}, FIGURE_TTL)
	return true


## The one door for an incoming skill record, network or not -- the same
## bargain `ingest()` strikes for figures, so a test proves the real path.
func ingest_skill(src: String, body: Dictionary) -> void:
	if not body.has(SKILL_KEY) or typeof(body[SKILL_KEY]) != TYPE_DICTIONARY:
		return
	var rec: Dictionary = body[SKILL_KEY]
	if JSON.stringify(rec).to_utf8_buffer().size() > SKILL_RECORD_MAX_BYTES:
		return
	print("hexy.wire rx %s skill=%s" % [src, String(rec.get("skill_id", ""))])
	skill_record.emit(src, rec)


## The one door for an incoming body, network or not. Tests inject through it;
## so does the fabric. Same path, so a test proves the real one.
func ingest(src: String, body: Dictionary) -> void:
	if not body.has(WIRE_KEY):
		return
	var e := Envelope6.from_wire(String(body[WIRE_KEY]))
	var payload: Dictionary = e["payload"]
	match int(e["kind"]):
		Envelope6.KIND_FIGURE:
			_take_figure(src, int(e["bits"]), payload)
		Envelope6.KIND_CHIRP:
			_take_chirp(src, payload)
		Envelope6.KIND_WITNESS:
			var id := String(payload.get("id", ""))
			if id != "" and ledger.has(id):
				ledger.witness(id, String(payload.get("who", src)), "")
		_:
			pass


## (ixmesh/7, gd6 build 754) A linked Hexy's radio heartbeat: it is there, its engine paused
## or not. The presence it already holds (the room row, the advert's age) is refreshed; no
## figure, no body, nothing else is taken from it.
func _on_peer_alive(src: String) -> void:
	if room.peers.has(src):
		(room.peers[src] as Dictionary)["seen"] = now_ms()
	if _peer_hello.has(src):
		(_peer_hello[src] as Dictionary)["figure_at_ms"] = Clock.now_ms()
		_publish_room()


func _take_figure(src: String, bits: int, payload: Dictionary) -> void:
	var h := _figure_from(src, bits, payload)
	# The room is a room of HEADS: byte 0 is what everyone votes with.
	room.set_peer(src, bits, int(h["moving"]), now_ms())
	if keep_ledger:
		ledger.append(h, [fabric_id()])
	## A legacy Head-only figure is presence, not an all-yin Body receipt.
	## Clear the cached Body on an omitted field so renewed presence cannot
	## make an older Body appear fresh under the new room timestamp.
	if payload.get("body") is int or payload.get("body") is float:
		_peer_body[src] = int(h["body"])
	else:
		_peer_body.erase(src)
		_peer_body_msg.erase(src)
	var msg_body: Dictionary = {}
	## An idle heartbeat and a cast carry the same Body shape; only this flag
	## says which mouth it came out of. See _presence_pulse().
	var kind := PHEROMONE_IDLE if bool(payload.get(WIRE_IDLE_KEY, false)) else PHEROMONE_CAST
	if payload.has("bw") and typeof(payload["bw"]) == TYPE_DICTIONARY:
		msg_body = HexyMsgScript.body_from_wire(payload["bw"], now_ms() * 1000000)
		_peer_body_msg[src] = msg_body
	## ONE LINE PER FIGURE HEARD, same grep, the other direction.
	print("hexy.wire rx %s bits=%d" % [src, bits & 63])
	peer_figure.emit(src, h)
	if payload.get(CAPS_KEY) is Dictionary:
		_peer_caps[src] = _clean_caps(payload[CAPS_KEY])
	else:
		_peer_caps.erase(src)
	_peer_hello[src] = hello_of(payload)
	# Only a received FIGURE refreshes the advert, never other signed traffic.
	_peer_hello[src]["figure_at_ms"] = Clock.now_ms()
	_relate_peer(src)
	_publish_room()
	if not msg_body.is_empty():
		_publish_pheromone(src, msg_body, kind)


## "wmn shows the body to peers, and brings peers in as a sense": every
## received Body becomes a "pheromone" Sense on the brain bus, throttled to
## once a second per peer -- see PHEROMONE_PERIOD_MS. value is the peer's
## Body as heard; meta names who it was, how close (band), and whether their
## circadian phase agrees with ours closely enough to call it "in phase".
func _publish_pheromone(src: String, msg_body: Dictionary,
		kind: String = PHEROMONE_CAST) -> void:
	if _bus == null or not _bus.has_method("publish"):
		return
	var now := now_ms()
	if now < int(_pheromone_next_ms.get(src, 0)):
		return
	_pheromone_next_ms[src] = now + PHEROMONE_PERIOD_MS
	var their_phase: Variant = peer_phase().get(src, null)
	var in_phase := false
	if their_phase != null and _own_phase >= 0.0:
		in_phase = phase_gap(float(their_phase), _own_phase) < PHASE_WINDOW
	print("hexy.pheromone %s kind=%s in_phase=%s" % [src, kind, str(in_phase)])
	var meta := {
		"who": src,
		"kind": kind,
		"band": Presence.band(room.age_of(src, now)) if room.has(src) else Presence.BAND_AWAY,
		"in_phase": in_phase,
		"phase": their_phase,
		"stage": peer_stage().get(src, null),
	}
	_bus.publish(HexyTopicScript.TOPIC_SENSE,
		HexyMsgScript.sense("pheromone", "radio", now * 1000000, msg_body, meta))


## HOW FAR APART TWO PHASES ARE, ROUND THE DAY. A phase is a point on a CIRCLE
## and 0.0 and 1.0 are the same midnight, so the distance between them is the
## short way round -- never the straight subtraction, which said two phones a
## few minutes either side of midnight (0.99 and 0.01) were nearly a whole day
## apart and refused to call them in phase. Always in 0..0.5.
static func phase_gap(a: float, b: float) -> float:
	var d: float = fposmod(a - b, 1.0)
	return minf(d, 1.0 - d)


func _take_chirp(src: String, payload: Dictionary) -> void:
	var t3 := int(payload.get("s", 0))
	var t4 := Clock.now_ms()
	if absi(t3 - t4) > CHIRP_T3_WINDOW_MS:
		return
	if _chirp_last_ms.has(src) and t4 - int(_chirp_last_ms[src]) < CHIRP_MIN_GAP_MS:
		return
	_chirp_last_ms[src] = t4
	var echo = payload.get("e", {})
	var before := clock.offset_ms()
	var did_pair := false
	var paired_proof := false
	if echo is Dictionary and (echo as Dictionary).has(fabric.fabric_id):
		var pair = (echo as Dictionary)[fabric.fabric_id]
		if pair is Array and (pair as Array).size() == 2:
			# pair[0] is the send stamp WE wrote (our clock, t1); pair[1] is
			# the instant they heard it (their clock, t2).
			clock.note(t3, t4, int((pair as Array)[1]), int((pair as Array)[0]))
			did_pair = true
			paired_proof = t3 >= 0 and int((pair as Array)[0]) >= 0 and int((pair as Array)[1]) >= 0
	if not did_pair:
		clock.note(t3, t4)
	_heard[src] = {"s": t3, "r": t4}
	var after := clock.offset_ms()
	if after != before:
		clock_synced.emit(after)
	if paired_proof:
		clock_synced_for.emit(src, after)


func _on_transport_lost(_transport_id: String) -> void:
	# A lost LINK is not a lost PERSON -- they may still be two hops away
	# through somebody else. Only silence expires a peer, and that is
	# Presence job, in _process below.
	pass


## -- THE ROOM ----------------------------------------------------------------

func peers() -> Array:
	var now := now_ms()
	var headings: Dictionary = peer_headings()
	var phases: Dictionary = peer_phase()
	var stages: Dictionary = peer_stage()
	var out: Array = []
	for who in room.names():
		var p: Dictionary = room.peers[who]
		# The Body last heard on a wmn6 figure's "bw" key (see broadcast()),
		# when this peer has ever sent one. Falls back to {} -- the bio-pulse
		# fields below (headings/phases/stages) still carry heading/phase/
		# stage even for a peer whose figures never included a Body.
		var bm: Dictionary = _peer_body_msg.get(who, {})
		var hello: Dictionary = _peer_hello.get(who, {})
		out.append({
			"who": who,
			"name": String(hello.get("name", IdentityScript.short_name(who))),
			"bits": int(p["bits"]),
			"moving": int(p["moving"]),
			"body": int(_peer_body.get(who, 0)) & 63,
			"body_seen": _peer_body.has(who),
			"last_seen_ms": int(p["seen"]),
			# How lately, never metres and never a signal strength (D2).
			"band": Presence.band(now - int(p["seen"])),
			# One of 8 wedges the way ITS phone points, or -1 unsaid.
			"wedge": int(hello.get("wedge", -1)),
			"skills": (hello.get("skills", []) as Array).duplicate(),
			"social": (hello.get("social", []) as Array).duplicate(),
			# radians: the Body's heading when one arrived, else the bio
			# pulse's, else null when neither has ever been heard.
			"heading_rad": bm.get("heading_rad", headings.get(who, null)),
			# 0..1 of their internal day, or null when that phone runs no
			# estimator yet -- never a guessed midnight.
			"phase": phases.get(who, null),
			# Which chapter of the journey they are in, or null when unsaid.
			"stage": stages.get(who, null),
			# The Body's six needs, as last received, or [] when this peer
			# has never sent one -- see HexyMsg.body_to_wire/body_from_wire.
			"lines": bm.get("lines", []),
		})
	return out


func peer_count() -> int:
	return room.peer_count()


func drifting() -> Array[String]:
	return room.drifting()


func room_figure() -> Dictionary:
	return room.figure()


## The live pair relation. Delegates WHOLLY to PairRelation.relate (B7): the
## canonical order (a = lower stable id's figure), the changing lines a^b and
## the one activity rule live there, so every caller gets one answer. Ids must
## be two distinct stable fabric ids (else status "invalid"); a null caps
## side is unknown and yields "blocked" with a reason.
static func relation(own: int, peer: int, own_id: String, peer_id: String,
		own_caps: Variant = null, peer_caps: Variant = null) -> Dictionary:
	if relation_script == null:
		return {}
	return relation_script.relate(own_id, own, peer_id, peer, own_caps, peer_caps)


## Last relation snapshot per peer (copy). Not published into store.room, whose
## shape the store owns; read it here or listen to peer_relation.
func peer_relations() -> Dictionary:
	return _peer_rel.duplicate(true)


## This phone's activity capabilities, {name: bool} over PairRelation's needs
## (motion, camera, haptic, audio, mesh), or null to withdraw them. They ride
## on the next figure/heartbeat; until both sides state them, relations stay
## "blocked" rather than guess.
func set_own_caps(caps: Variant) -> void:
	_own_caps = _clean_caps(caps) if caps is Dictionary else null
	_relate_all()


func own_caps() -> Variant:
	return _own_caps.duplicate() if _own_caps is Dictionary else null


static func _clean_caps(raw: Dictionary) -> Dictionary:
	var out := {}
	for k in raw:
		if out.size() >= 16:
			break
		out[String(k)] = bool(raw[k])
	return out


func _put_caps(payload: Dictionary) -> void:
	if _own_caps is Dictionary:
		payload[CAPS_KEY] = (_own_caps as Dictionary).duplicate()


## Recompute one peer's relation from our last cast and their last head; emit
## only on change, so a heartbeat repeating the same figure stays quiet.
func _relate_peer(who: String) -> void:
	if _self_h.is_empty() or not room.peers.has(who) or who == Room.SELF_KEY:
		return
	var snap := relation(int(_self_h["bits"]), int(room.peers[who]["bits"]),
		fabric_id(), who, _own_caps, _peer_caps.get(who, null))
	if _peer_rel.get(who, {}) == snap:
		return
	_peer_rel[who] = snap
	peer_relation.emit(who, snap.duplicate(true))


func _relate_all() -> void:
	for who in room.peers.keys():
		_relate_peer(String(who))


func _publish_room() -> void:
	var r := room.as_store_room()
	if _store != null:
		_binding = true
		_store.set_room(r)
		_binding = false
	room_changed.emit(r)


## -- THE STORE ---------------------------------------------------------------

## Wire this mesh to the one piece of shared state the app has. Out: every
## local cast goes on the air. In: the room figure becomes store.room.
## The store own `room` is never fed back as a cast, so there is no loop --
## `set_room` emits `room_changed`, not `hexagram_changed`.
func bind(store: Node) -> void:
	_store = store
	if store == null:
		return
	if not store.hexagram_changed.is_connected(_on_store_hexagram):
		store.hexagram_changed.connect(_on_store_hexagram)
	if store.has_signal("head_changed") and not store.head_changed.is_connected(_on_store_head):
		store.head_changed.connect(_on_store_head)
	## W10c REMOVED hud3's OWN BROADCAST OF THE ALTAR: the store is the one
	## writer of `earth` now, so the mesh must hear it directly or a peer
	## never learns a station changed.
	if store.has_signal("earth_changed") and not store.earth_changed.is_connected(_on_store_earth):
		store.earth_changed.connect(_on_store_earth)
	var h: Dictionary = store.hexagram
	if int(h.get("bits", 0)) != 0 or int(h.get("moving", 0)) != 0 or store.head_bits() != 0:
		broadcast_figure(h)


## Wire this mesh to the brain-bus topic (HexyTopic), if the caller has one.
## Optional and separate from bind(store): a wmn with a store but no bus still
## broadcasts and receives, just without the Body wire shape or pheromone
## Senses. Pass null to detach.
func attach_bus(topic: Object) -> void:
	_bus = topic


## Whether a bus has been latched via attach_bus(). Lets a boot-wiring test
## assert the wire actually happened without reaching into _bus directly.
func has_bus() -> bool:
	return _bus != null


func unbind() -> void:
	if _store != null and _store.hexagram_changed.is_connected(_on_store_hexagram):
		_store.hexagram_changed.disconnect(_on_store_hexagram)
	if _store != null and _store.head_changed.is_connected(_on_store_head):
		_store.head_changed.disconnect(_on_store_head)
	if _store != null and _store.has_signal("earth_changed") \
			and _store.earth_changed.is_connected(_on_store_earth):
		_store.earth_changed.disconnect(_on_store_earth)
	_store = null


func _on_store_hexagram(h: Dictionary) -> void:
	if _binding:
		return
	broadcast_figure(h)


## The head moved, so the byte the room votes with moved. The body goes out
## beside it unchanged.
func _on_store_head(h: Dictionary) -> void:
	if _binding or _store == null:
		return
	broadcast(h, _store.body)


## THE ALTAR MOVED. The head and body go out unchanged beside it; W10c made
## the store the earth's one writer, so this is the only path a peer's copy
## of the earth can move on.
func _on_store_earth(e: Dictionary) -> void:
	if _binding or _store == null:
		return
	broadcast(_store.head, _store.body, e)


## -- THE BEAT ----------------------------------------------------------------

func _process(_delta: float) -> void:
	room_clock_tick() # B11 hook; independent of the figure heartbeat.
	if not _started:
		return
	var now := now_ms()
	var gone := room.expire(now)
	for who in gone:
		_heard.erase(who)
		_chirp_last_ms.erase(who)
		_peer_body.erase(who)
		_peer_rel.erase(who)
		_peer_caps.erase(who)
		_peer_body_msg.erase(who)
		_pheromone_next_ms.erase(who)
		peer_gone.emit(who)
	if not gone.is_empty():
		_publish_room()
	_bio_beat(now)
	if presence.due(now):
		send_chirp()
		_presence_pulse()


## THE HEARTBEAT IS A PHEROMONE TOO. Every Presence.HEARTBEAT_MS (two seconds)
## the local figure goes out again, and it now goes out with the same slim "bw"
## body-wire a cast carries: bits, heading, phase, stage, glow. Before this a
## peer only became a pheromone Sense when it CAST, so a phone that walked in
## and stood there was, to every nose in the room, not there at all.
##
## Two rules keep the wire honest. NOTHING GOES OUT WITH NOTHING TO SAY: no
## figure ever cast and no Body latched means no packet. AND NO INVENTED BODY:
## "bw" rides only when the organism actually has one, never a zero Body minted
## to fill the key. The receiver throttles per peer (PHEROMONE_PERIOD_MS), so a
## two-second heartbeat can never outrun one Sense a second.
func _presence_pulse() -> void:
	if fabric == null:
		return
	var msg_body: Dictionary = _own_body()
	if _self_h.is_empty() and msg_body.is_empty():
		return
	var bits := 0
	var payload: Dictionary = {}
	if not _self_h.is_empty():
		bits = int(_self_h["bits"]) & 63
		payload = _payload_of(_self_h)
	else:
		# Never cast: the head is whatever the store holds (zero is a fine
		# answer), and the figure is presence rather than news -- "room".
		if _store != null:
			bits = _store.head_bits() & 63
		payload = {
			"moving": 0,
			"body": HexyMsgScript.body_bits(msg_body),
			"body_moving": 0,
			"throws": [],
			"when": now_ms(),
			"who": _who,
			"source": "room",
			"sig": "",
		}
	if msg_body.get("bits") != null:
		payload["bw"] = HexyMsgScript.body_to_wire(msg_body)
	else:
		payload.erase("body")
	_put_caps(payload)
	_put_hello(payload)
	payload[WIRE_IDLE_KEY] = true
	fabric.emit_event(WIRE_KIND,
		{WIRE_KEY: Envelope6.to_wire(Envelope6.KIND_FIGURE, bits, payload)},
		FIGURE_TTL)


## The organism's own latest Body, or {} when it has never had one. The bus is
## the only source: wmn does not mint a Body, it only carries one.
func _own_body() -> Dictionary:
	if _bus == null or not _bus.has_method("last"):
		return {}
	return _bus.last(HexyTopicScript.TOPIC_BODY) as Dictionary


## -- THE ORGANISM ON THE WIRE ------------------------------------------------

## Twice a second: the body's heading and breath and the six-line habit go out
## to the room, and the room's answer comes back as one number -- the Kuramoto
## coupling, written into the store as `swarm_yaw`. That is the whole feedback
## loop, and it is the reason the coupling exists: the sensor oracle adds
## `store.swarm_yaw` to the gyro yaw rate it samples, so a phone standing in a
## room of hexys is turned, a little, by the ones around it.
func _bio_beat(now: int) -> void:
	if not bio_pulse or fabric == null or _store == null:
		return
	if now < _bio_next_ms:
		return
	_bio_next_ms = now + bio_period_ms
	var fly: Dictionary = _fly_state()
	if fly.is_empty():
		return
	var heading := float(fly.get("heading_rad", 0.0))
	# THE DRAWER DECIDES WHAT THE CUBE COSTS ON THE WIRE: whether it rides at
	# all, and how many corners of it. No config: the config's own defaults.
	var mass: PackedFloat32Array = _q6_mass()
	var topk: int = Q6_TOPK_DEFAULT
	var cfg: Object = config_peek.call() if config_peek.is_valid() else null
	if cfg != null:
		if not bool(cfg.get_value("mesh.q6_on_wire")):
			mass = PackedFloat32Array()
		topk = int(cfg.get_value("mesh.q6_topk"))
	fabric.broadcast_bio_state(
		heading,
		float(fly.get("octopamine", 0.5)),
		(fly.get("habit_bias", []) as Array),
		mass, topk, _own_phase, _own_stage)
	if _store.has_method("set_swarm_yaw"):
		_store.set_swarm_yaw(fabric.compute_kuramoto_coupling(heading))


## The character's state, duck-typed. A store too old to have one is silent.
func _fly_state() -> Dictionary:
	if _store == null or not _store.has_method("get_character"):
		return {}
	var ch: Variant = _store.get_character()
	if ch == null or not ch.has_method("get_fly_state"):
		return {}
	return ch.get_fly_state() as Dictionary


## The 64-corner Q6 mass, IF the store has learned to publish one. It does not
## today -- the cloud lives in Alchemy's Pacing, not in the store -- so this is
## the seam rather than the feature, and the payload simply carries no `q6`.
func _q6_mass() -> PackedFloat32Array:
	if _store != null and _store.has_method("q6_mass"):
		var raw: Variant = _store.q6_mass()
		if raw is PackedFloat32Array:
			return raw
		if raw is Array or raw is PackedFloat64Array:
			var out := PackedFloat32Array()
			for v in raw:
				out.append(float(v))
			return out
	return PackedFloat32Array()


## What the swarm is saying, for a glass that wants to draw it: peer id ->
## heading in radians, and peer id -> their last whole bio payload.
func peer_headings() -> Dictionary:
	return fabric.peer_headings if fabric != null else {}


func peer_bio() -> Dictionary:
	return fabric.peer_bio if fabric != null else {}


## peer id -> 0..1 of their own day, and peer id -> their journey chapter. Only
## peers who actually said; see MeshFabric.peer_phase_by_src.
func peer_phase() -> Dictionary:
	return fabric.peer_phase_by_src() if fabric != null else {}


func peer_stage() -> Dictionary:
	return fabric.peer_stage_by_src() if fabric != null else {}




## -- WHAT EACH HEXY SENDS (B6) ------------------------------------------------

## The way this phone points: one of the 8 wedges (0 = north, clockwise), or
## -1 for "no compass said". It rides the next figure and every heartbeat.
func set_own_wedge(wedge: int) -> void:
	_own_wedge = wedge if wedge >= 0 and wedge < 8 else -1


## Facing is a measurement about this phone, never a bearing to it.
func set_own_facing(reading: Dictionary) -> void:
	_own_facing = facing_of(reading.get("deg"), reading.get("accuracy_level"))


static func facing_of(deg: Variant, accuracy: Variant) -> Dictionary:
	if not (deg is float or deg is int) or not is_finite(float(deg)):
		return {}
	if not (accuracy is int or accuracy is float) or not is_finite(float(accuracy)):
		return {}
	if float(accuracy) != floorf(float(accuracy)) or int(accuracy) < 1 or int(accuracy) > 3:
		return {}
	return {"deg": fposmod(float(deg), 360.0), "accuracy_level": int(accuracy), "accuracy_deg": null}


## The names of the skills this Hexy can teach (names only, never a record).
func set_own_met(ids: Array) -> void:
	var out: Array = []
	for i in ids:
		var k: String = String(i).left(8)
		if k != "" and not out.has(k) and out.size() < 8:
			out.append(k)
	out.sort()
	_own_met = out


func set_own_skills(names: Array) -> void:
	_own_skills = _clean_skills(names)


## (gd6, owner GO 2026-10-29) what this Hexy's social skills say of themselves to the
## Hexys near ("then|hand|lat,lon", social_skill.gd advert): never their WHO.
var _own_social: Array = []
func set_own_social(adverts: Array) -> void:
	_own_social = _clean_skills(adverts)


## (gd6, owner 2026-11-17) the Moon at birth, [king_wen, line], carried by the hello so the
## friend's Moon renders on Connect before any match; [] while no birth is held.
var _own_moon: Array = []
func set_own_moon(moon: Array) -> void:
	_own_moon = moon_of(moon)


static func moon_of(v: Variant) -> Array:
	if not (v is Array) or (v as Array).size() != 2:
		return []
	var kw: int = int((v as Array)[0])
	var ln: int = int((v as Array)[1])
	return [kw, ln] if kw >= 1 and kw <= 64 and ln >= 1 and ln <= 6 else []


func own_wedge() -> int:
	return _own_wedge


func own_skills() -> Array:
	return _own_skills.duplicate()


## Every key a figure may carry: the original's figure, the Body beside it,
## the activity capabilities, the wedge, measured facing and the skill names. Nothing
## else goes on the wire with a figure; a birth figure has no key here.
static func _hello_keys() -> PackedStringArray:
	return PackedStringArray(["moving", "body", "body_moving", "throws", "when", "who",
		"source", "sig", "earth", "earth_moving", "bw", CAPS_KEY, WIRE_IDLE_KEY, "w", "sk", "mt", "hd", "ha", "ss", "mo"])


func _put_hello(payload: Dictionary) -> void:
	if String(payload.get("who", "")) == "":
		payload["who"] = _who
	if _own_wedge >= 0:
		payload["w"] = _own_wedge
	if not _own_facing.is_empty():
		payload["hd"] = _own_facing.deg
		payload["ha"] = _own_facing.accuracy_level
	if not _own_skills.is_empty():
		payload["sk"] = _own_skills.duplicate()
	if not _own_social.is_empty():
		payload["ss"] = _own_social.duplicate()
	if not _own_met.is_empty():
		payload["mt"] = _own_met.duplicate()
	if not _own_moon.is_empty():
		payload["mo"] = _own_moon.duplicate()


## What a figure's payload says about its Hexy: {"name", "wedge", "skills"}.
static func hello_of(payload: Dictionary) -> Dictionary:
	var w: Variant = payload.get("w", -1)
	var wedge: int = int(w) if (w is int or w is float) and int(w) >= 0 and int(w) < 8 else -1
	var mt: Array = []
	if payload.get("mt") is Array:
		for i in (payload["mt"] as Array):
			if mt.size() < 8:
				mt.append(String(i).left(8))
	return {"name": String(payload.get("who", "")).left(64), "wedge": wedge, "met": mt,
		"facing": facing_of(payload.get("hd"), payload.get("ha")),
		"skills": _clean_skills(payload.get("sk", []) if payload.get("sk") is Array else []),
		"social": _clean_skills(payload.get("ss", []) if payload.get("ss") is Array else []),
		"moon": moon_of(payload.get("mo"))}


static func _clean_skills(raw: Array) -> Array:
	var out: Array = []
	for n in raw:
		var s := String(n).strip_edges().left(MAX_SKILL_NAME)
		if s != "" and not out.has(s):
			out.append(s)
		if out.size() >= MAX_SKILLS:
			break
	out.sort()
	return out


## THE HEXYS LINKED NOW, mine among them (MeshFabric.graph()), each as the
## plain values the ring draws: [{id, me, name, figure (0..63 or -1 unheard),
## wedge (-1 unsaid), skills, hops (0 mine, 1 direct ...), direct, via ("" or
## the neighbour of mine it is heard through), band (here/near/away, how lately;
## "here" for mine)}], sorted by id. No metres, no signal strength, no
## direction to a Hexy (D2).
func hexys() -> Array:
	if fabric == null or fabric.fabric_id == "":
		return []
	var g: Dictionary = fabric.graph()
	var heard: Dictionary = fabric.heard_ms()
	var now: int = Clock.now_ms()
	var out: Array = []
	for id in (g["nodes"] as Array):
		var me: bool = id == fabric.fabric_id
		var hello: Dictionary = _peer_hello.get(id, {})
		var hops: int = int((g["hops"] as Dictionary)[id])
		out.append({
			"id": String(id), "me": me,
			"name": _who if me else String(hello.get("name", IdentityScript.short_name(id))),
			"figure": _own_figure() if me else (int(room.peers[id]["bits"]) if room.has(id) else -1),
			"wedge": _own_wedge if me else int(hello.get("wedge", -1)),
			"facing": _own_facing.duplicate() if me else (hello.get("facing", {}) if now - int(hello.get("figure_at_ms", -5001)) <= 5000 else {}),
			# (gd6, build 756) no figure yet: when it was last heard (its hello, its radio)
			"last_seen_ms": now if me else (hello.get("figure_at_ms") if hello.get("figure_at_ms") is int else heard.get(id)),
			"skills": (_own_skills if me else (hello.get("skills", []) as Array)).duplicate(),
			"social": (_own_social if me else (hello.get("social", []) as Array)).duplicate(),
			"moon": (_own_moon if me else (hello.get("moon", []) as Array)).duplicate(),
			"hops": hops, "direct": hops == 1,
			"met_me": (not me) and (hello.get("met", []) as Array).has(fabric.fabric_id.left(8)),
			"via": String((g["via"] as Dictionary).get(id, "")),
			"band": Presence.BAND_HERE if me else Presence.band(now - int(heard.get(id, now - Presence.NEAR_MS - 1))),
		})
	return out


## The links between the Hexys linked now: [[a, b]], a < b, sorted.
func links() -> Array:
	if fabric == null or fabric.fabric_id == "":
		return []
	return (fabric.graph()["edges"] as Array).duplicate(true)


func _own_figure() -> int:
	return int(_self_h["bits"]) & 63 if not _self_h.is_empty() else -1


## -- ON LINKING: the hooks (B6; the wiring slice connects them) --------------

## The lines' history (step B8) for one Hexy linked directly. One hop, never
## relayed. False when not started or `to` is not linked directly.
func send_history(to: String, items: Array) -> bool:
	return _send_linking(to, WIRE_KIND_HISTORY, {"to": to, "items": items})


## A wallet sync message (Ledger.wallet_summary/want/give) for one Hexy
## linked directly. One hop, never relayed.
func send_wallet(to: String, msg: Dictionary) -> bool:
	return _send_linking(to, WIRE_KIND_WALLET, {"to": to, "msg": msg})


## (mc1) One chat message ({"text"} or {"op"}) for one Hexy linked directly.
func send_chat(to: String, msg: Dictionary) -> bool:
	return _send_linking(to, WIRE_KIND_CHAT, {"to": to, "msg": msg})


func _send_linking(to: String, kind: String, body: Dictionary) -> bool:
	if not _started or fabric == null or not fabric.direct_ids().has(to):
		return false
	return not fabric.emit_event(kind, body, 1).is_empty()


func _take_linking(src: String, kind: String, body: Dictionary) -> void:
	if String(body.get("to", "")) != fabric_id():
		return
	if kind == WIRE_KIND_HISTORY and body.get("items") is Array:
		history_heard.emit(src, (body["items"] as Array).duplicate(true))
	elif kind == WIRE_KIND_WALLET and body.get("msg") is Dictionary:
		wallet_heard.emit(src, (body["msg"] as Dictionary).duplicate(true))
	elif kind == WIRE_KIND_CHAT and body.get("msg") is Dictionary:
		chat_heard.emit(src, (body["msg"] as Dictionary).duplicate(true))


## -- SHAPES ------------------------------------------------------------------

static func _throws_of(h: Dictionary, bits: int, moving: int) -> Array:
	var raw = h.get("throws", [])
	if raw is Array and (raw as Array).size() == 6:
		var out: Array = []
		for v in (raw as Array):
			out.append(int(v))
		return out
	var derived: Array = []
	if cast_script == null:
		return derived
	for v in cast_script.throws_of(bits, moving):
		derived.append(int(v))
	return derived


## A wire figure as a HexyStore.hexagram.
static func _figure_from(who_src: String, bits: int, payload: Dictionary) -> Dictionary:
	var moving := int(payload.get("moving", 0)) & 63
	var throws: Array = []
	var raw = payload.get("throws", [])
	if raw is Array and (raw as Array).size() == 6:
		for v in (raw as Array):
			throws.append(int(v))
	elif cast_script != null:
		for v in cast_script.throws_of(bits, moving):
			throws.append(int(v))
	var src := String(payload.get("source", "tap"))
	if not (src in ["tap", "senses", "room", "wheel", "restore", "brain"]):
		src = "tap"
	return {
		"bits": bits & 63,
		"moving": moving,
		"body": (int(payload["body"]) & 63) if payload.get("body") != null else null,
		"body_moving": int(payload.get("body_moving", 0)) & 63,
		"throws": throws,
		"when": int(payload.get("when", 0)),
		"who": String(payload.get("who", who_src)),
		"source": src,
		"sig": String(payload.get("sig", "")),
	}


static func _payload_of(h: Dictionary) -> Dictionary:
	return {
		"moving": int(h.get("moving", 0)) & 63,
		"body": (int(h["body"]) & 63) if h.get("body") != null else null,
		"body_moving": int(h.get("body_moving", 0)) & 63,
		"throws": h.get("throws", []),
		"when": int(h.get("when", 0)),
		"who": String(h.get("who", "")),
		"source": String(h.get("source", "tap")),
		"sig": String(h.get("sig", "")),
	}
