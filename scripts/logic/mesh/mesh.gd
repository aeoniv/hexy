extends RefCounted
const EventEnvelope = preload("res://scripts/logic/mesh/event_envelope.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
## THE MESH FACADE the ring calls: share. (B6) Built on the original's stack:
## Wmn over MeshFabric over MeshPeer over the ixmesh plugin (Google Nearby,
## P2P_CLUSTER: Bluetooth and the Wi-Fi radio directly between phones). No
## link goes over a shared network (D35): nothing here goes through a router
## or to the internet.
##
## IT STARTS WITH THE APP (D37). start() needs no tap: the shell calls it at
## launch, and on a fresh install the link waits for Android's Nearby devices
## grant (the Allow all tap) and starts by itself when it comes. With no Nearby
## on the device (a desktop, a test with no stand-in) start() says the mesh is
## absent and why, and peers() stays null. (b6w) The shell (actions.gd) calls
## start() once the permissions Nearby needs here (needs()) are on record, and
## once more right after an Allow all tap; never in a loop. state() and why()
## say what the link says: on, waiting for a grant, absent and why.
##
## PEERS (contracts Mesh.peers() -> [{id, bearing, ring, hexagram}], NEW): every
## Hexy linked now but mine, from Wmn.hexys():
##   id          the Hexy's id: the SHA-256 of the key it signs with (the same
##               id its wallet entries carry); PROVEN: every message is signed
##   name        the name it sends
##   ring, band  how lately it was heard: here / near / away (Presence), never
##               metres, never a signal strength (D2)
##   bearing     null: Hexy never knows where another Hexy is (D2)
##   wedge       the way ITS phone points, one of 8 wedges, -1 unsaid
##   facing      its measured degrees and Android accuracy, {} unsaid or stale
##   last_seen_ms  when a checked FIGURE advert was heard, on this phone's clock
##   hexagram    its figure (0..63) or null until heard; d = Hamming(own, its)
##   hops        links from me (1 = linked directly); via = the Hexy of mine
##               it is heard through ("" when direct)
##   skills      the names of the skills it can teach
##   linked      AUTO-LINK (AC-S06): linked directly and heard for
##               link_after_ms; pump() returns the links made on that call,
##               for the shell to commit the connection act
## nodes() and links() are the ring's (D69): the Hexys linked now, mine among
## them, and the links between them.
##
## EXCHANGE (states[n=6]; AC-S08 "pending stays pending; delivered means
## received"). send_offer(peer, item, record) to a LINKED peer only, with a
## transfer id, as a signed message addressed to it:
##   pending    sent, no acknowledgement yet; re-sent with the SAME id every
##              RESEND_MS (the receiver dedupes by id) -- never flips on a timer
##   delivered  the recipient acknowledged it ("ack")
##   kept / refused  the recipient's person chose (Keep / Refuse)
##   failed     no acknowledgement within GIVE_UP_MS: not delivered
## BOUNDS (remote peers drive this state): offers are taken only from a
## LINKED peer, at most MAX_OPEN_OFFERS waiting and MAX_OPEN_BYTES of records
## held; past that an offer is not acknowledged. A sent payload is dropped once
## delivered or failed; finished exchanges past MAX_EVENTS are pruned.

const WmnScript = preload("res://scripts/logic/mesh/wmn.gd")
const CleanScript = preload("res://scripts/logic/mesh/clean.gd")

# B11 room-clock and gathering facade block. pump() already ticks Wmn.
func clock_for(id: String) -> Dictionary:
	return wmn.clock_for(id) if started and wmn != null else {}

## (ws3) The room clock's reading of each of `ids`, in order, as room_clock.gd
## offset() gives it ({offset_ms, spread_ms, age_ms, ready, ...}; {} for a phone it
## holds none of): what ShotGate.own_quality reads as this phone's own clock.
func room_offsets(ids: Array) -> Array:
	var out: Array = []
	for id: Variant in ids:
		out.append(clock_for(String(id)))
	return out

## (gd6, build 706: room_clock ready=false epoch=none for minutes, song and shot
## refused "the room's clock is not ready") an act never waits for the room's
## clock: while it is not ready the room's time is the PHONE clock, the wall
## (unix ms, which the phones' own network time keeps within tens of ms), so a
## start instant sent by one phone means the same moment on the other with no
## mapping. clock: "room" | "phone".
const PHONE_ERR_MS := 40.0

func _room_ready() -> bool:
	return started and wmn != null and bool(wmn.room_time().get("ready", false)) and wmn.room_clock.wall_offset != null

## (gd6, build 714) both clocks on one base: the room's instant plus the epoch phone's
## wall offset, so a phone on the room clock and one on the phone clock agree.
func _wo() -> float:
	return float(wmn.room_clock.wall_offset)

static func phone_bias() -> float:
	return float(Clock.the().wall_ms()) - float(Clock.now_ms())

## The room clock itself, as Wmn reads it (no phone fallback, no wall base): what the
## room clock's own tests read.
func room_clock_time() -> Dictionary:
	return wmn.room_time() if started and wmn != null else {"ready": false, "instant_ms": null}

func room_clock_to_local(instant_ms: float) -> Variant:
	return wmn.room_clock.to_local(instant_ms, Clock.now_ms()) if started and wmn != null else null

func room_clock_to_room(instant_ms: float) -> Variant:
	return wmn.room_clock.to_room(instant_ms, Clock.now_ms()) if started and wmn != null else null

func room_time() -> Dictionary:
	var st: Dictionary = wmn.room_time() if started and wmn != null else {"ready": false, "instant_ms": null}
	if _room_ready():
		st["clock"] = "room"
		st["instant_ms"] = float(st["instant_ms"]) + _wo()
		return st
	var out: Dictionary = st.duplicate()
	out["ready"] = true
	out["clock"] = "phone"
	out["room_why"] = String(st.get("why", "off"))
	out["instant_ms"] = float(Clock.now_ms()) + phone_bias()
	out["error_bound_ms"] = PHONE_ERR_MS
	return out

func room_to_local(instant_ms: float) -> Variant:
	if _room_ready():
		return wmn.room_clock.to_local(instant_ms - _wo(), Clock.now_ms())
	return instant_ms - phone_bias()

func local_to_room(instant_ms: float) -> Variant:
	if _room_ready():
		var r: Variant = wmn.room_clock.to_room(instant_ms, Clock.now_ms())
		return float(r) + _wo() if r != null else null
	return instant_ms + phone_bias()

## (ck1) The pair round's own microphone stamps, and the air's state with a peer.
func air_heard(peer: String, round_id: String, self_us: Array, other_us: Array, read_ms: float) -> bool:
	return wmn.air_heard(peer, round_id, self_us, other_us, read_ms) if started and wmn != null else false

func air_status(peer: String) -> Dictionary:
	return wmn.air_status(peer) if started and wmn != null else {}

## Ring: read each tick. Journal: drain once. Company: a level with its start
## key, so the wiring feeds once per gathering rather than once per frame.
func gathering() -> Dictionary:
	return wmn.gathering() if started and wmn != null else {"gathered": false, "who": [], "count": 0, "since_ms": null, "figure": null, "clock_base": Clock.BASE, "clock_id": ""}

func take_gatherings() -> Array:
	return wmn.take_gatherings() if started and wmn != null else []

func gathering_company() -> Dictionary:
	var g := gathering()
	return {"active": g.gathered, "since_ms": g.since_ms, "clock_base": g.clock_base, "clock_id": g.clock_id}
# End B11 facade block.

## ON LINKING (the hooks; this slice connects nothing to them): a Hexy linked
## to this phone directly, and what such a Hexy sent for the linking exchange
## (send_history / send_wallet below).
signal linked(id: String)
signal history_heard(id: String, items: Array)
signal wallet_heard(id: String, msg: Dictionary)
## (mc1) THE CHAT TOGETHER: one checked chat message from a Hexy linked
## directly ({"text"} of 1..280 characters, or {"op": "open" | "leave"}).
## Both ways a message that is not text only (Clean.allowance("chat", ...)),
## or that comes less than CHAT_GAP_MS after the last one on that link, is
## dropped: one log line, nothing heard, nothing sent.
signal chat_heard(id: String, msg: Dictionary)
## (gd6) A body-remote command from a Hexy linked directly (scripts/logic/mesh/remote_cmd.gd):
## shape-checked here, peer/seq/rate-checked by the listener. Never reaches chat_heard.
signal remote_heard(id: String, msg: Dictionary)
## (gd6) The name this phone joined as (the body remote's "from").
var joined_name: String = ""
const CHAT_GAP_MS: int = 1000
var _chat_sent_ms: Dictionary = {}   # peer -> the ring's ms of the last line sent
var _chat_heard_ms: Dictionary = {}  # peer -> the ring's ms of the last line heard
## The end of one pump(), on the ring's clock: the wallet exchange's retry rides on it.
signal pumped(now_ms: int)
## (gd6, build 756) A link came up, was proven or went: the screen redraws now,
## not at its next one-second tick.
signal found_changed

const FIG_PERIOD_MS: int = 2000
const RESEND_MS: int = 5000
const GIVE_UP_MS: int = 60000
## One offer must fit in one Nearby message with its envelope around it.
const MAX_OFFER_BYTES: int = 24000
const MAX_OPEN_OFFERS: int = 8
const MAX_OPEN_BYTES: int = 262144
const MAX_EVENTS: int = 32
const WIRE_KIND: String = Spine.RADIO.k6
## (port batch 1) R5, THE LIVE WIRE (ix64-hexy scripts/net/live_stream.gd), wired as its
## scripts/shell/net_wiring.gd setup_live / push_live_audio / on_live_set and scripts/main.gd's
## live lane do it; it reaches the phones near through this mesh's fabric (emit_event), P2P only.
const LiveStreamScript = preload("res://scripts/logic/mesh/live_stream.gd")
var live_stream: RefCounted = null
## (port batch 2) THE ROOM'S SHARED AIR: ix64-hexy's net_wiring lanes (chirp clock,
## track pool, rave deck, session reel, hexcam rig) bound to their shell
## (scripts/integration/net_shell.gd), built at start like the live lane and stepped
## each pump. Loaded at start, not with this script: off the first frame's path.
const NET_SHELL_PATH: String = "res://scripts/integration/net_shell.gd"
var net_shell: Node = null
## (h2h) THE ONE DEVICE LOCK (camera, mic, speaker): the add-on host's broker, set by the ring
## before start; net_shell's lanes take and free through it. Null (a test): net_shell makes one.
var lock: Object = null
## (port batch 2, owner yes 2026-11-09: GPS to nearby Hexys over the P2P link only)
## THE GEO LANE of ix64-hexy scripts/social/presence.gd: `announce` puts this phone's
## fix in a "presence" event capped at one hop (GEO_TTL, its privacy law; relays
## strip `geo` anyway, EventEnvelope.PRIVATE_BODY_KEYS) every broadcast_interval;
## `_note` keeps a peer's fix only when Geo.is_fix holds. No fix (no permission):
## nothing is sent, nothing is invented.
const GeoScript = preload("res://scripts/logic/senses/geo_original.gd")
const KIND_PRESENCE := "presence"
const GEO_TTL := 1
## (h2h fix, phone round 1: a song moved at 9 KB/s) one tiny fix every 10 s, none while a song moves.
const GEO_EVERY_MS := 10000
## (h2h fix) true while a native transfer is on the road (ring: together.song_moving): geo and the
## original lanes (net_shell) send nothing then.
var hush: Callable = Callable()
## This phone's fix {lat, lon, acc}; set from the place door's last fix (actions).
var local_geo: Dictionary = {}
var _peer_geo: Dictionary = {}
var _geo_sent_ms: int = -1000000
var _live_tone_phase := 0.0
var _live_last_ms: int = -1

var wmn: Node = null
var started: bool = false
var link_after_ms: int = 10000
## (ixmesh/8, build 768: a dropped link waited out link_after_ms again, on both phones) A Hexy
## that was linked and left is linked again at once when it is heard directly again within
## RELINK_KEEP_MS: it was met already. The link back is said once:
## "hexy proof: mesh_relink_ms=<ms since it left> peer=<id8>".
const RELINK_KEEP_MS: int = 600000
var _left_ms: Dictionary = {}     # id -> the ring's ms when a linked Hexy left
## A test's stand-in link (tests/mesh/support/air.gd) and key; the product
## leaves both null: the plugin the shell handed in, the install's key.
var link: Object = null
var key: CryptoKey = null

var _peers: Dictionary = {}       # id -> {name, ring, first_ms, x, linked}
var _transfers: Dictionary = {}   # tid -> {id, peer, item, state, sent_ms, first_ms, payload}
var _incoming: Dictionary = {}    # tid -> {id, from, from_name, item, record, state}
var _order: Array = []            # event ids, newest last
var _now_ms: int = 0
var _sent_x: int = -1
var _seq: int = 0
var _why: String = "the mesh is not started"
var _tried: bool = false
var _wedge: int = -1
var _facing: Dictionary = {}
var _skills: Array = []
var _social: Array = []


## Join the mesh as `display_name`. `fabric_id` is the caller's install id; the
## id the mesh speaks under is the key's (Ledger.hexy_id), which every message
## proves. {ok, reason}.
func start(display_name: String, _fabric_id: String = "") -> Dictionary:
	joined_name = display_name
	if started:
		return {"ok": true, "reason": "already started"}
	_tried = true
	if wmn == null:
		wmn = WmnScript.new()
		wmn.link = link
		wmn.key = key
		wmn.keep_ledger = false
		wmn.bio_pulse = false
	wmn.set_own_wedge(_wedge)
	wmn.set_own_facing(_facing)
	wmn.set_own_skills(_skills)
	wmn.set_own_social(_social)
	var err: int = int(wmn.start(display_name))
	if err != OK:
		_why = String(wmn.absent_why()) if String(wmn.absent_why()) != "" else "the mesh could not start (%d)" % err
		return {"ok": false, "reason": _why}
	# (h2h) ONE ROUTER: every fabric event comes here once; Wmn's own listener is taken off and
	# its kinds are handed to it from _on_fabric_event (route table: route_of).
	if wmn.fabric.fabric_event.is_connected(wmn._on_fabric_event):
		wmn.fabric.fabric_event.disconnect(wmn._on_fabric_event)
	wmn.fabric.fabric_event.connect(_on_fabric_event)
	setup_live()
	net_shell = (load(NET_SHELL_PATH) as GDScript).new(self)
	wmn.fabric.peer_found.connect(func(_i: String, _n: String) -> void: found_changed.emit())
	wmn.fabric.peer_lost.connect(func(_i: String) -> void: found_changed.emit())
	wmn.fabric.linked.connect(func(_i: String) -> void: found_changed.emit())
	wmn.linked.connect(func(id: String) -> void: linked.emit(id))
	wmn.history_heard.connect(func(id: String, items: Array) -> void: history_heard.emit(id, items))
	wmn.wallet_heard.connect(func(id: String, msg: Dictionary) -> void: wallet_heard.emit(id, msg))
	wmn.chat_heard.connect(_chat_take)
	started = true
	_why = ""
	return {"ok": true, "reason": "in the mesh as '%s'" % display_name}


func stop() -> void:
	if net_shell != null and is_instance_valid(net_shell):
		if net_shell.is_inside_tree():
			net_shell.queue_free()
		else:
			net_shell.free()
	net_shell = null
	if wmn != null and is_instance_valid(wmn):
		wmn.stop()
		wmn.free()
	wmn = null
	started = false
	_peers.clear()
	_sent_x = -1


## The mesh's id; before start, the key's own (Ledger.hexy_id) when a key is on hand.
func my_id() -> String:
	if wmn != null:
		return String(wmn.fabric_id())
	return Ledger.hexy_id(key) if key != null else ""


## Why the mesh is not running ("" while it runs): the start's refusal, or
## the link's own word once started (a grant still missing).
func why() -> String:
	if started and wmn != null and wmn.fabric != null:
		return String(wmn.fabric.link_state()[1])
	return _why


## (b6w) "on" | "waiting" (started, a grant still missing: the plugin starts
## by itself when it comes) | "absent" (a start was refused: why()) | "off"
## (never started).
func state() -> String:
	if started and wmn != null and wmn.fabric != null:
		return String(wmn.fabric.link_state()[0])
	return "absent" if _tried else "off"


## (b6w) Whether there is a link to start at all: a test's stand-in or the
## plugin the shell handed in (MeshPeer.plugin). False on a desktop.
func has_link() -> bool:
	return link != null or MeshPeer.plugin != null


## (b6w) The Android permissions Nearby needs on this phone (the plugin's
## needs(), IxMesh.kt requiredPermissions): the Nearby devices group from
## Android 12, precise location on Android 10 and 11. Empty with no link or a
## link of another version.
func needs() -> PackedStringArray:
	var l: Object = link if link != null else MeshPeer.plugin
	if l == null:
		return PackedStringArray()
	var v: Variant = l.call("plugin_version")
	if typeof(v) != TYPE_STRING or String(v) != MeshPeer.REQUIRES:
		return PackedStringArray()
	var got: Variant = l.call("needs")
	if typeof(got) != TYPE_STRING or String(got) == "":
		return PackedStringArray()
	return String(got).split(",", false)


## What this Hexy sends besides its name and figure: the way its phone points
## (one of 8 wedges, -1 unknown) and the names of the skills it can teach.
## Kept here too, so a value set before start() goes out from the first figure.
func set_wedge(wedge: int) -> void:
	_wedge = wedge
	if wmn != null:
		wmn.set_own_wedge(wedge)


## This phone's measured facing, carried by the existing signed figure advert.
func set_facing(reading: Dictionary) -> void:
	_facing = reading.duplicate()
	if wmn != null:
		wmn.set_own_facing(_facing)


func set_social(adverts: Array) -> void:
	_social = adverts.duplicate()
	if wmn != null:
		wmn.set_own_social(adverts)


func set_moon(moon: Array) -> void:
	if wmn != null and wmn.has_method("set_own_moon"):
		wmn.set_own_moon(moon)


func set_skills(names: Array) -> void:
	_skills = names.duplicate()
	if wmn != null:
		wmn.set_own_skills(names)


## Send the current signed figure now, including the latest skill names.
func publish_skills() -> bool:
	if not started or wmn == null:
		return false
	return not wmn.broadcast_figure({}).is_empty()


## The linking exchange, to one Hexy linked directly (Wmn.send_history and
## Wmn.send_wallet): false when the mesh is not running or `to` is not linked.
func send_history(to: String, items: Array) -> bool:
	return wmn != null and started and bool(wmn.send_history(to, items))


func send_wallet(to: String, msg: Dictionary) -> bool:
	return wmn != null and started and bool(wmn.send_wallet(to, msg))


## (mc1) One chat message to one Hexy linked directly: "" when sent, else why
## not (not text only, too long, too soon, no link). An op ("open", "leave")
## is not counted against the one-a-second bound: it is not a line.
func send_chat(to: String, msg: Dictionary) -> String:
	if wmn == null or not started:
		return "the mesh is not running"
	var why: String = CleanScript.refusal(msg, to, CleanScript.allowance(CleanScript.KIND_CHAT, [to]))
	if why != "":
		return why
	var line: bool = msg.has("text")
	if line and _chat_sent_ms.has(to) and _now_ms - int(_chat_sent_ms[to]) < CHAT_GAP_MS:
		return "one line a second"
	if not bool(wmn.send_chat(to, msg)):
		return "not linked"
	if line:
		_chat_sent_ms[to] = _now_ms
	return ""


## (gd6) One body-remote command to one Hexy linked directly: "" when sent, else why not.
## Rate and seq live in RemoteCmd; this only checks the shape and the link.
func send_remote(to: String, msg: Dictionary) -> String:
	if wmn == null or not started:
		return "the mesh is not running"
	# (Fold, 63ce972) the link the wire sends on (the fabric's direct ids) is the truth, even
	# before the peer's row has counted itself linked
	if not is_linked(to) and not (wmn.fabric != null and (wmn.fabric.direct_ids() as Array).has(to)):
		return "not linked"
	var why: String = CleanScript.refusal(msg, to, CleanScript.allowance(CleanScript.KIND_CHAT, [to]))
	if why != "":
		return why
	return "" if bool(wmn.send_chat(to, msg)) else "not linked"


func _chat_take(id: String, msg: Dictionary) -> void:
	var why: String = CleanScript.refusal(msg, my_id(), CleanScript.allowance(CleanScript.KIND_CHAT, [my_id()]))
	if why == "" and String(msg.get("op", "")) == CleanScript.RemoteCmdScript.OP:
		remote_heard.emit(id, msg)
		return
	if why == "" and msg.has("text") and _chat_heard_ms.has(id) and _now_ms - int(_chat_heard_ms[id]) < CHAT_GAP_MS:
		why = "more than one line a second"
	if why != "":
		print("chat from a Hexy near dropped: ", why)
		return
	if msg.has("text"):
		_chat_heard_ms[id] = _now_ms
	chat_heard.emit(id, msg)


## One beat of the mesh on the ring's clock: hear what came, put our figure on
## the wire when it changed (the heartbeat repeats it every two seconds),
## re-send what is pending, link who has been near long enough. Returns the
## links made now: [{id, name, ring}].
func pump(now_ms: int, own_x: Variant) -> Array:
	_now_ms = now_ms
	if not started or wmn == null:
		return []
	if own_x is int and int(own_x) != _sent_x:
		_sent_x = int(own_x) & 63
		wmn.broadcast({"bits": _sent_x, "moving": 0}, {"bits": _sent_x, "moving": 0, "source": "brain"})
	wmn.fabric.tick()
	wmn._process(0.0)
	# R5 - THE PLAY HEAD. This can only hand booked frames (or silence) to the
	# deck; nothing here starts a stream. A phone that is itself streaming also
	# feeds the wire here.
	if live_stream != null:
		live_stream.fabric_id = String(wmn.fabric_id())
		live_stream.drain(Clock.the().ticks_ns())
		if live_stream.sending():
			push_live_audio(0.0 if _live_last_ms < 0 else float(now_ms - _live_last_ms) / 1000.0)
	_live_last_ms = now_ms
	var hushed: bool = hush.is_valid() and bool(hush.call())
	if net_shell != null:
		net_shell.hushed = hushed
		net_shell.tick(peers())
	if not hushed and now_ms - _geo_sent_ms >= GEO_EVERY_MS:
		_geo_sent_ms = now_ms
		announce_geo()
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
			_send_to(String(t.peer), t.payload)
	_prune()
	_refresh()
	var links: Array = []
	for id in _peers:
		var p: Dictionary = _peers[id]
		# (cl2) Symmetric: a Hexy that says it has met me, and that I hear directly, is met at once.
		var back: bool = _left_ms.has(id) and now_ms - int(_left_ms[id]) <= RELINK_KEEP_MS
		if not bool(p.linked) and bool(p.direct) and (back or bool(p.get("met_me", false)) or now_ms - int(p.first_ms) >= link_after_ms):
			p.linked = true
			if _left_ms.has(id):
				print("hexy proof: mesh_relink_ms=%d peer=%s" % [now_ms - int(_left_ms[id]), String(id).left(8)])
				_left_ms.erase(id)
			links.append({"id": String(id), "name": String(p.name), "ring": String(p.ring)})
	var met_ids: Array = []
	for id in _peers:
		if bool((_peers[id] as Dictionary).linked):
			met_ids.append(String(id))
	# A Hexy that left lately is still one I met: told so, its phone links me back at once too.
	for id in _left_ms.keys():
		if now_ms - int(_left_ms[id]) > RELINK_KEEP_MS:
			_left_ms.erase(id)
		elif not met_ids.has(String(id)):
			met_ids.append(String(id))
	wmn.set_own_met(met_ids)
	pumped.emit(now_ms)
	return links


## The Hexys linked now, mine excluded, kept across beats so a link's first
## sighting is remembered on the ring's clock.
func _refresh() -> void:
	var now_ids: Dictionary = {}
	for h in wmn.hexys():
		var row: Dictionary = h
		if bool(row.me):
			continue
		var id: String = row.id
		now_ids[id] = true
		if not _peers.has(id):
			_on_found(id, String(row.name))
		var p: Dictionary = _peers[id]
		p.name = String(row.name)
		p.ring = String(row.band)
		p.x = row.figure if int(row.figure) >= 0 else null
		p.hops = int(row.hops)
		p.direct = bool(row.direct)
		p.via = String(row.via)
		p.met_me = bool(row.get("met_me", false))
		p.wedge = int(row.wedge)
		p.skills = row.skills
		p.social = row.get("social", [])
		p.moon = row.get("moon", [])
		p.last_seen_ms = row.get("last_seen_ms")
		p.facing = row.get("facing", {})
		if not p.direct:
			p.first_ms = _now_ms  # a link starts its count when it is direct
	for id in _peers.keys():
		if not now_ids.has(id):
			_on_lost(String(id))


# -- what the mesh told us -----------------------------------------------------------

func _on_found(id: String, peer_name: String) -> void:
	_peers[id] = {"name": peer_name, "ring": "here", "first_ms": _now_ms, "x": null, "linked": false,
		"hops": 1, "direct": true, "via": "", "wedge": -1, "skills": [], "social": []}


func _on_lost(id: String) -> void:
	if _peers.has(id) and bool((_peers[id] as Dictionary).get("linked", false)):
		_left_ms[id] = _now_ms
	_peers.erase(id)


## (h2h) THE ONE ROUTER of mesh events: each kind has exactly one handler —
##   presence -> geo (this file), the original lanes' kinds (chirp clock, tracks, live, hexcam,
##   session reel, cam road) -> net_shell, the Hexy wire (figures, skills, histories, wallet =
##   the native song/shot acts, chat) -> wmn, the offer wire -> mesh. Said once per kind:
##   "hexy proof: route <kind> -> <handler>".
const ROUTE_GEO := "geo"
const ROUTE_NET := "net_shell"
const ROUTE_WMN := "wmn"
const ROUTE_MESH := "mesh"
const NetShellKinds = preload("res://scripts/integration/net_shell_kinds.gd")
var _routed: Dictionary = {}


static func route_of(kind: String) -> String:
	if kind == KIND_PRESENCE:
		return ROUTE_GEO
	if NetShellKinds.ALL.has(kind):
		return ROUTE_NET
	if kind == WIRE_KIND:
		return ROUTE_MESH
	if kind in [WmnScript.WIRE_KIND, WmnScript.WIRE_KIND_SKILL, WmnScript.WIRE_KIND_HISTORY,
			WmnScript.WIRE_KIND_WALLET, WmnScript.WIRE_KIND_CHAT]:
		return ROUTE_WMN
	return ""


func _on_fabric_event(src: String, kind: String, body: Dictionary, _prov: String) -> void:
	var route: String = route_of(kind)
	if route != "" and not _routed.has(kind):
		_routed[kind] = true
		print("hexy proof: route %s -> %s" % [kind, route])
	match route:
		ROUTE_GEO:
			_note_geo(src, body)
		ROUTE_NET:
			if net_shell != null:
				net_shell._on_fabric_event(src, kind, body, _prov)
		ROUTE_WMN:
			if wmn != null:
				wmn._on_fabric_event(src, kind, body, _prov)
		ROUTE_MESH:
			_on_event(src, body)


func _on_event(src: String, data: Dictionary) -> void:
	var to: String = String(data.get("to", ""))
	if to != "" and to != my_id():
		return
	match String(data.get("k6", "")):
		"offer":
			var tid: String = String(data.get("tid", ""))
			if tid == "" or not is_linked(src):
				return  # only a linked peer may offer
			if _incoming.has(tid):
				_send_to(src, {"k6": "ack", "to": src, "tid": tid})
				return  # a re-send: acknowledged again, held once
			var rec: Variant = data.get("record", {})
			var size: int = JSON.stringify(rec).length()
			if not (rec is Dictionary) or _open_offers() >= MAX_OPEN_OFFERS or _open_bytes() + size > MAX_OPEN_BYTES:
				return  # full: not taken, not acknowledged
			_send_to(src, {"k6": "ack", "to": src, "tid": tid})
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


## A message for one Hexy: signed, addressed, sent as far as it is (its hops).
func _send_to(peer: String, payload: Dictionary) -> void:
	if wmn == null or not started:
		return
	var hops: int = int((_peers.get(peer, {}) as Dictionary).get("hops", 1))
	wmn.fabric.emit_event(WIRE_KIND, payload, clampi(hops, 1, EventEnvelope.HOP_LIMIT))


# -- the facade --------------------------------------------------------------------

## R5 - THE LIVE WIRE. Same bargain as the chirp lane and the track pool: the
## protocol is pure and opens nothing, `live_deck` is the one place the
## generator lives, and both wires reach the mesh through `fabric.emit_event`.
func setup_live() -> void:
	live_stream = LiveStreamScript.new(func(): return Clock.the().ticks_ns())
	live_stream.fabric_id = String(wmn.fabric_id())
	live_stream.offset_ms_for = func(src: String) -> float:
		return float(clock_for(src).get("offset_ms", 0.0))
	live_stream.wants_send.connect(func(kind: String, body: Dictionary, ttl: int):
		if wmn != null and wmn.fabric != null:
			wmn.fabric.emit_event(kind, body, ttl))
	live_stream.said.connect(func(line: String):
		print("live: ", line))
	live_stream.noted.connect(func(line: String):
		print("live: ", line))


## R5 - WHAT GOES OUT WHILE THIS PHONE IS LIVE. No microphone tap is wired yet,
## so the source is a small generated tone - honest and small, the same shape
## the pre-R4 rave fell back to when it had no file. `push` chops it into
## frames itself; this only ever hands over whatever one frame's worth
## of wall time is.
func push_live_audio(delta: float) -> void:
	var n := int(round(delta * float(LiveStreamScript.RATE_HZ)))
	if n <= 0 or live_stream == null:
		return
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in n:
		pcm.encode_s16(i * 2, int(sin(_live_tone_phase) * 8000.0))
		_live_tone_phase += TAU * 440.0 / float(LiveStreamScript.RATE_HZ)
	live_stream.push(pcm)


## THE TOGGLE. `on` is the request, not a report - a second press while already
## streaming (or already stopped) is refused OUT LOUD by [LiveStream] itself.
func on_live_set(on: bool) -> String:
	if live_stream == null:
		return "I have no live wire to open"
	if on:
		live_stream.start()
	else:
		live_stream.stop()
	return ""


## (port batch 2) presence.gd `announce`, its geo part: the fix, one hop, only when there is one.
func announce_geo() -> void:
	if not started or wmn == null or wmn.fabric == null:
		return
	if not GeoScript.is_fix(local_geo):
		return
	var body := {"id": String(wmn.fabric_id())}
	body["geo"] = {
		"lat": float(local_geo["lat"]),
		"lon": float(local_geo["lon"]),
		"acc": float(local_geo.get("acc", 0.0)),
	}
	wmn.fabric.emit_event(KIND_PRESENCE, body, GEO_TTL)


## (port batch 2) presence.gd `_note`, its geo part: kept when Geo.is_fix holds, else dropped.
func _note_geo(src: String, body: Dictionary) -> void:
	if src == "" or src == String(wmn.fabric_id()) or String(body.get("id", "")) == String(wmn.fabric_id()):
		return
	var raw: Variant = body.get("geo", null)
	if GeoScript.is_fix(raw):
		_peer_geo[src] = {
			"lat": float(raw["lat"]),
			"lon": float(raw["lon"]),
			"acc": float(raw.get("acc", 0.0)),
		}
	else:
		_peer_geo.erase(src)


## contracts Mesh.peers(): null until started; [] = nobody linked.
func peers() -> Variant:
	if not started:
		return null
	var own: Variant = _sent_x if _sent_x >= 0 else null
	var out: Array = []
	for id in _peers:
		var p: Dictionary = _peers[id]
		var d: Variant = null
		if p.x != null and own != null:
			d = _popcount(int(p.x) ^ int(own))
		out.append({"id": String(id), "name": String(p.name), "ring": String(p.ring), "band": String(p.ring),
			"bearing": null, "wedge": int(p.wedge), "hexagram": p.x, "d": d, "linked": bool(p.linked),
			"last_seen_ms": p.get("last_seen_ms"), "facing": p.get("facing", {}),
			"hops": int(p.hops), "direct": bool(p.direct), "via": String(p.via), "skills": (p.skills as Array).duplicate(),
			"social": (p.get("social", []) as Array).duplicate(),
			"moon": (p.get("moon", []) as Array).duplicate(),
			"near_s": float(_now_ms - int(p.first_ms)) / 1000.0,
			"geo": (_peer_geo[String(id)] as Dictionary).duplicate() if _peer_geo.has(String(id)) else null})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	return out


## (gd6, build 756) The links up now: [{id ("link:" + the transport's id), hexy
## (the Hexy proven behind it, "" until its hello), found_ms}]; null until started.
func found() -> Variant:
	if not started or wmn == null or wmn.fabric == null:
		return null
	var out: Array = []
	for f: Dictionary in wmn.fabric.found_links():
		out.append({"id": "link:" + String(f.tid), "hexy": String(f.src), "found_ms": int(f.found_ms)})
	return out


## The ring's nodes (D69): the Hexys linked now, mine among them (Wmn.hexys()).
## [] until started.
func nodes() -> Array:
	return wmn.hexys() if started and wmn != null else []


## The ring's edges: [[a, b]] between Hexys linked now. [] until started.
func links() -> Array:
	return wmn.links() if started and wmn != null else []


func peer_count() -> int:
	return _peers.size() if started else 0


func is_linked(peer: String) -> bool:
	return _peers.has(peer) and bool((_peers[peer] as Dictionary).linked)


## (gd6, build 782) A Hexy heard directly now, linked or still within link_after_ms.
func is_direct(peer: String) -> bool:
	return _peers.has(peer) and bool((_peers[peer] as Dictionary).get("direct", false))


## Offer `record` (named `item`) to a linked peer. {ok, reason, event?}.
func send_offer(peer: String, item: String, record: Dictionary) -> Dictionary:
	if not started:
		return {"ok": false, "reason": "the mesh is not started"}
	if not _peers.has(peer):
		return {"ok": false, "reason": "no Hexy '%s' linked" % peer}
	if not is_linked(peer):
		return {"ok": false, "reason": "not linked with %s yet: a link needs %d s near" % [
			String((_peers[peer] as Dictionary).name), link_after_ms / 1000]}
	_seq += 1
	var tid: String = "%s-%d-%d" % [my_id().substr(0, 16), _now_ms, _seq]
	var payload: Dictionary = {"k6": "offer", "to": peer, "tid": tid, "item": item, "record": record}
	if JSON.stringify(payload).to_utf8_buffer().size() > MAX_OFFER_BYTES:
		return {"ok": false, "reason": "%s is too large for one mesh message" % item}
	_transfers[tid] = {"id": tid, "peer": peer, "peer_name": String((_peers[peer] as Dictionary).name), "item": item,
		"state": "pending", "sent_ms": _now_ms, "first_ms": _now_ms, "attempts": 1, "payload": payload, "dir": "out"}
	_order.append(tid)
	_send_to(peer, payload)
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
	_send_to(String(e.from), {"k6": "outcome", "to": String(e.from), "tid": tid, "outcome": outcome})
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
		return {"available": false, "sent": false, "peers": null, "reason": "mesh absent: " + _why}
	return {"available": true, "sent": false, "peers": _peers.size(), "reason": "the mesh"}


## A facade released without stop() still frees its node.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and wmn != null and is_instance_valid(wmn):
		wmn.stop()
		wmn.free()


static func _popcount(v: int) -> int:
	var n: int = 0
	while v != 0:
		n += v & 1
		v >>= 1
	return n
