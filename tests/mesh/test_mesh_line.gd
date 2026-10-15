extends SceneTree
const MeshFabric = preload("res://scripts/logic/mesh/mesh_fabric.gd")
const EventEnvelope = preload("res://scripts/logic/mesh/event_envelope.gd")
## OWN TEST (step B6): the original's mesh -- Wmn over MeshFabric over
## MeshPeer -- with three to six Hexys in one process over the stand-in link
## (tests/mesh/support/air.gd), each signing with a key of its own, on the one
## clock (a fake one: the time is handed in, no system time is read).
##
##   1. a line of five phones, each in reach of its neighbours only: a message
##      crosses the line of four (three hops) and is handled once on each;
##   2. the hop rule (EventEnvelope.HOP_LIMIT = 3): never a fourth hop, whatever
##      ttl the origin asks for; the 2048 remembered ids;
##   3. the key and the signature: one key per Hexy, its id the key's SHA-256,
##      every signature 256 bytes and checked by another phone's engine; a
##      tampered, unsigned or borrowed-name message is dropped aloud and
##      changes nothing; a new key is a stranger, never another Hexy;
##   4. the Hexys linked now and their links (the ring's nodes and edges): a
##      Hexy heard through another joins only through that one's link; the set
##      is the same whatever the order of arrival and under a relabelling;
##   5. age-out at 10 s for a Hexy heard only through another; presence bands
##      here at 3 s, near at 10 s, away at 20 s for a direct one, which stays;
##   6. what each Hexy sends (name, figure with its six lines, wedge, skill
##      names) and never more; the linking hooks; absent with no link;
##   7. the facade the ring calls (mesh.gd) over the same stack.
## Fix round 1:
##   8. the signed links are spelled one by one ([A, B] and ["A,B"] no longer
##      sign alike) and a link that is not a Hexy id is dropped aloud;
##   9. a link is bound to a Hexy only by that Hexy's hello naming the link's
##      own token: a relay that forwards the Hexy's words with hops 0, or its
##      hello, never passes for it;
##  10. a Hexy's links and its being heard come from its newest message only
##      (the signed order [epoch, n]): any arrival order gives one graph, a
##      late old message changes nothing, and after a restart its new claims
##      are taken.

const Air := preload("res://tests/mesh/support/air.gd")
const Keys := preload("res://tests/mesh/support/keys.gd")
const Envelope := preload("res://scripts/logic/mesh/event_envelope.gd")
const WmnScript := preload("res://scripts/logic/mesh/wmn.gd")
const MeshScript := preload("res://scripts/logic/mesh/mesh.gd")
const HexyTopicScript := preload("res://scripts/logic/mesh/topic.gd")
const HexyMsgScript := preload("res://scripts/logic/floor/msg.gd")
const IdentityScript := preload("res://scripts/logic/mesh/identity.gd")

var failed: bool = false
var _clock: Clock = null
var _dir: String = ""


func _initialize() -> void:
	_clock = Clock.fake(1_000_000)
	Clock.use(_clock)
	_dir = Keys.isolate("mesh_line")
	check(_dir != "", "the test's identity and key files live in a scratch folder (%s)" % _dir)
	_keys()
	_line()
	_order_free()
	_newest_claim()
	_wmn_sends()
	_facade()
	Clock.use(null)
	Keys.release(_dir)
	quit(1 if failed else 0)


# -- helpers ----------------------------------------------------------------------

## A line of fabrics over `air`, keys in `order`, started, neighbours in reach.
func _fabrics(air: Air, order: Array) -> Array:
	var out: Array = []
	var links: Array = []
	for i in order:
		var f := MeshFabric.new()
		f.use_key(Keys.key(int(i)))
		var l: Air.Link = air.link()
		f.add_transport(l)
		links.append(l)
		out.append(f)
	air.line(links)
	for f in out:
		f.start()
	return out


## Every fabric says hello twice (first to bind its links, then to announce
## them three hops out); the air is emptied in `order_seed`'s order.
func _settle(air: Air, fabrics: Array, order_seed: int = -1) -> void:
	for f in fabrics:
		(f as MeshFabric).emit_event("hi", {}, 1)
	air.flush(order_seed)
	for f in fabrics:
		(f as MeshFabric).emit_event("hi", {}, 3)
	air.flush(order_seed)


func _free(nodes: Array) -> void:
	for n in nodes:
		if is_instance_valid(n):
			if n.has_method("stop"):
				n.stop()
			(n as Node).free()


func _count(log: Array, fabric_id: String, kind: String) -> int:
	var n: int = 0
	for e in log:
		if String(e[0]) == fabric_id and String(e[1]) == kind:
			n += 1
	return n


# -- 3. keys ------------------------------------------------------------------------

func _keys() -> void:
	print("--- the keys ---")
	var ids: Dictionary = {}
	for i in range(Keys.COUNT):
		var k: CryptoKey = Keys.key(i)
		var id: String = Ledger.hexy_id(k) if k != null else ""
		ids[id] = true
	check(ids.size() == Keys.COUNT and not ids.has(""), "eight test keys, eight ids, each the SHA-256 of its key (64 hex)")
	var f := MeshFabric.new()
	check(f.start() == ERR_UNCONFIGURED, "a fabric with no key does not start: a Hexy speaks signed or not at all")
	f.use_key(Keys.key(0))
	check(f.fabric_id == Ledger.hexy_id(Keys.key(0)) and f.fabric_id.length() == 64,
		"the fabric speaks under its key's id, the one its wallet entries carry")
	f.free()


# -- 1, 2, 3, 4, 5. a line of five ------------------------------------------------------

func _line() -> void:
	print("--- a line of five phones ---")
	var air := Air.new()
	air.auto = false
	var f: Array = _fabrics(air, [0, 1, 2, 3, 4])
	for x in f:
		root.add_child(x)
	_settle(air, f)
	var ids: Array = f.map(func(x: MeshFabric) -> String: return x.fabric_id)
	check((f[0] as MeshFabric).peer_count() == 1 and (f[2] as MeshFabric).peer_count() == 2,
		"each phone holds links to its neighbours only (ends 1, middle 2)")
	var two: Array = [ids[0], ids[2]]
	two.sort()
	check((f[1] as MeshFabric).direct_ids() == two, "the second phone names its two neighbours as linked directly")

	# 1. A message crosses the line of four, handled once on each.
	var log: Array = []
	for x in f:
		var me: String = (x as MeshFabric).fabric_id
		(x as MeshFabric).fabric_event.connect(func(_src: String, kind: String, _b: Dictionary, _p: String) -> void: log.append([me, kind]))
	var hops_at: Dictionary = {}
	for x in f:
		var me2: String = (x as MeshFabric).fabric_id
		(x as MeshFabric).envelope_received.connect(func(env: Dictionary) -> void:
			if String(env.kind) == "fig":
				hops_at[me2] = int(env.hops))
	var env: Dictionary = (f[0] as MeshFabric).emit_event("fig", {"x": 42}, 3)
	air.flush()
	check(_count(log, ids[1], "fig") == 1 and _count(log, ids[2], "fig") == 1 and _count(log, ids[3], "fig") == 1,
		"a figure from one end reaches the far end of a line of four through the two middle phones, handled once on each")
	check(_count(log, ids[0], "fig") == 0, "the origin never handles its own message back")
	check(int(hops_at.get(ids[3], -1)) == 2, "it reached the fourth phone after two relays: three hops (got %s)" % str(hops_at))
	# 2. The hop rule: never a fourth hop.
	check(_count(log, ids[4], "fig") == 0, "it never reaches a fifth phone: a fourth hop is past the rule")
	(f[0] as MeshFabric).emit_event("wide", {}, 8)
	air.flush()
	check(_count(log, ids[3], "wide") == 1 and _count(log, ids[4], "wide") == 0,
		"an origin asking for 8 hops still stops at the third (EventEnvelope.HOP_LIMIT %d)" % Envelope.HOP_LIMIT)
	(f[0] as MeshFabric).emit_event("near", {}, 1)
	air.flush()
	check(_count(log, ids[1], "near") == 1 and _count(log, ids[2], "near") == 0, "a one-hop message stops at the neighbour")
	var relay_stretch: Dictionary = (f[0] as MeshFabric).emit_event("stretch", {}, 2)
	air._queue.clear()
	var lie: Dictionary = relay_stretch.duplicate(true)
	lie["ttl"] = 8
	(f[1] as MeshFabric)._on_transport_event(_endpoint_of(f[1], ids[0]), lie)
	air.flush()
	check(_count(log, ids[2], "stretch") == 1 and _count(log, ids[3], "stretch") == 0,
		"a ttl raised on the way (unsigned) never carries a message past what its origin signed")
	# A copy of a handled message changes nothing.
	var before: int = log.size()
	(f[0] as MeshFabric)._send(env)
	air.flush()
	check(log.size() == before, "a replayed message is handled by nobody: its id is remembered")
	# The 2048 remembered ids.
	var probe := MeshFabric.new()
	for i in range(MeshFabric.SEEN_CAP + 10):
		probe._mark_seen("e%d" % i)
	check(probe.seen_count() == MeshFabric.SEEN_CAP and not probe._seen.has("e0") and probe._seen.has("e%d" % (MeshFabric.SEEN_CAP + 9)),
		"each phone remembers the last 2048 message ids, the oldest forgotten first")
	probe.free()

	# 3. The signature.
	var sig: PackedByteArray = Marshalls.base64_to_raw(String(env.sg))
	check(sig.size() == 256, "every signature is 256 bytes (RSA-2048)")
	check(Envelope.check(env) == "", "and it verifies with the engine's own Crypto on another phone")
	var f1: MeshFabric = f[1]
	var ep0: String = _endpoint_of(f1, ids[0])
	var drops: Array = []
	f1.dropped.connect(func(src: String, why: String) -> void: drops.append([src, why]))
	var g_before: Dictionary = f1.graph()
	var heard_before: Dictionary = f1.heard_ms()
	var seen_before: int = f1.seen_count()
	var handled_before: int = log.size()
	var forged: Array = []
	var tampered: Dictionary = (f[0] as MeshFabric).emit_event("fig", {"x": 1}, 3)
	air._queue.clear()
	tampered = tampered.duplicate(true)
	tampered["b"] = JSON.stringify({"x": 63})
	forged.append(["a body changed on the way", tampered, "bad signature"])
	var unsigned: Dictionary = (f[0] as MeshFabric).emit_event("fig", {"x": 2}, 3)
	air._queue.clear()
	unsigned = unsigned.duplicate(true)
	unsigned["sg"] = ""
	forged.append(["a message with no signature", unsigned, "unsigned"])
	var borrowed: Dictionary = (f[0] as MeshFabric).emit_event("fig", {"x": 3}, 3)
	air._queue.clear()
	borrowed = borrowed.duplicate(true)
	borrowed["src"] = ids[3]
	forged.append(["a message in another Hexy's name", borrowed, "its src is not its key's"])
	var stranger_key: CryptoKey = Keys.key(7)
	var as_other: Dictionary = Envelope.make("x:y:1", ids[2], "fig", {"x": 4}, 3, Envelope.PROV_SELF, [], stranger_key, Ledger.public_key(stranger_key))
	forged.append(["a forger signing with its own key under another's id", as_other, "its src is not its key's"])
	var short_sig: Dictionary = borrowed.duplicate(true)
	short_sig["src"] = ids[0]
	short_sig["sg"] = Marshalls.raw_to_base64(PackedByteArray([1, 2, 3]))
	forged.append(["a signature of the wrong size", short_sig, "not 256"])
	# 8. The links, spelled one by one.
	var pk0: String = Ledger.public_key(Keys.key(0))
	var pair: Dictionary = Envelope.make("%s:9:1" % ids[0].substr(0, 16), ids[0], "fig", {"x": 9}, 3,
		Envelope.PROV_SELF, [ids[1], ids[2]], Keys.key(0), pk0, [9, 1])
	var joined: Dictionary = pair.duplicate(true)
	joined["nb"] = [String(pair["nb"][0]) + "," + String(pair["nb"][1])]
	check(Envelope.signed_text(pair) != Envelope.signed_text(joined),
		"[A, B] and [\"A,B\"] are two different signed texts")
	check(Envelope.signature_error(pair) == "" and Envelope.signature_error(joined) == "bad signature",
		"so the signature of [A, B] does not hold for [\"A,B\"] (%s)" % Envelope.signature_error(joined))
	forged.append(["two links joined into one entry", joined, "not a Hexy id"])
	var odd: Dictionary = Envelope.make("%s:9:2" % ids[0].substr(0, 16), ids[0], "fig", {"x": 9}, 3,
		Envelope.PROV_SELF, ["hexy-friend"], Keys.key(0), pk0, [9, 2])
	forged.append(["a signed link that is not a Hexy id", odd, "not a Hexy id"])
	for row in forged:
		f1._on_transport_event(ep0, row[1])
		check(not drops.is_empty() and String(drops[-1][1]).contains(String(row[2])),
			"%s is dropped aloud (%s)" % [row[0], str(drops[-1]) if not drops.is_empty() else "nothing said"])
	air.flush()
	check(log.size() == handled_before, "no forged message was handled, here or anywhere down the line")
	check(f1.graph() == g_before and f1.heard_ms() == heard_before and f1.seen_count() == seen_before,
		"and none of them moved a Hexy, a link, a time last heard or the remembered ids")
	check(f1.drop_count() == forged.size(), "each drop is counted (%d)" % f1.drop_count())
	var stranger: Dictionary = Envelope.make("s:e:1", Ledger.hexy_id(stranger_key), "fig", {"x": 5}, 3,
		Envelope.PROV_SELF, [], stranger_key, Ledger.public_key(stranger_key))
	f1._on_transport_event(ep0, stranger)
	air.flush()
	check(_count(log, ids[1], "fig") == 2, "a message under a new key is heard, as a stranger: that is all a forger can be")
	check(not f1.graph()["nodes"].has(Ledger.hexy_id(stranger_key)),
		"and a stranger nobody links to is no node of the ring")

	# 9. Who is on a link: only a hello that names the link's own token.
	var f2: MeshFabric = f[2]
	var relay_link: Air.Link = air.link()
	air.reach(relay_link, (f2._transports[0] as MeshPeer).link, true)
	var relay := MeshFabric.new()
	relay.use_key(Keys.key(6))
	relay.add_transport(relay_link)
	relay.start()
	air._queue.clear()  # nothing the relay or f2 said has arrived: the link is unproven
	var relay_ep: String = relay_link.endpoint
	check((f2._transports[0] as MeshPeer).connected_peers().has(relay_ep) and not f2._peer_src.has(relay_ep),
		"a new link is up and proves nobody yet: it carries only relayed traffic")
	var words: Dictionary = (f[0] as MeshFabric).emit_event("solo", {"x": 1}, 1)
	air._queue.clear()
	var as_if_direct: Dictionary = words.duplicate(true)
	as_if_direct["hops"] = 0
	as_if_direct["ttl"] = 1
	f2._on_transport_event(relay_ep, as_if_direct, f2._transports[0])
	check(not f2.direct_ids().has(ids[0]) and _endpoint_of(f2, ids[0]) == "",
		"a relay forwarding the first Hexy's signed words with hops 0 does not become that Hexy on its link")
	var f1_tokens: Array = []
	for ep in (f1._transports[0] as MeshPeer).connected_peers():
		f1_tokens.append((f1._transports[0] as MeshPeer).link_token(ep))
	var their_hello: Dictionary = f1._envelope(MeshFabric.LINK_KIND, {"lt": f1_tokens}, 1, Envelope.PROV_SELF)
	f2._on_transport_event(relay_ep, their_hello, f2._transports[0])
	check(not f2._peer_src.has(relay_ep),
		"nor by forwarding another Hexy's hello: that hello names that Hexy's links, not this one")
	var relay_id: String = relay.fabric_id
	relay._say_hello(relay._transports[0])
	air.flush()
	check(String(f2._peer_src.get(relay_ep, "")) == relay_id and f2.direct_ids().has(relay_id),
		"the relay's own hello binds its link to the relay itself")
	relay.stop()
	check(not f2.direct_ids().has(relay_id) and not f2._peer_src.has(relay_ep), "and its link's loss unbinds it")
	relay.free()

	# 4. The Hexys and their links, seen from one end.
	var g: Dictionary = (f[0] as MeshFabric).graph()
	var want_nodes: Array = [ids[0], ids[1], ids[2], ids[3]]
	want_nodes.sort()
	check(g["nodes"] == want_nodes, "from one end: four Hexys linked now, mine among them; the fifth is past three hops")
	var want_edges: Array = [_edge(ids[0], ids[1]), _edge(ids[1], ids[2]), _edge(ids[2], ids[3])]
	want_edges.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]))
	check(g["edges"] == want_edges, "three links, each claimed by both ends; none drawn that does not exist")
	check(int(g["hops"][ids[1]]) == 1 and int(g["hops"][ids[2]]) == 2 and int(g["hops"][ids[3]]) == 3,
		"hops from me: 1, 2, 3 (the radar's three circles)")
	check(String(g["via"][ids[2]]) == ids[1] and String(g["via"][ids[3]]) == ids[1] and String(g["via"][ids[1]]) == "",
		"a Hexy heard through the middle phone joins only through that phone's link")
	var through_me: bool = false
	for e in g["edges"]:
		if (e as Array).has(ids[0]) and ((e as Array).has(ids[2]) or (e as Array).has(ids[3])):
			through_me = true
	check(not through_me, "no link is drawn from me to a Hexy I only hear through another")

	# 5. Age-out and presence, on the one clock.
	var end: MeshFabric = f[3]
	var lost: Array = []
	end.peer_lost_src.connect(func(id: String) -> void: lost.append(id))
	_clock.advance_ms(9_000)
	end.tick()
	check(end.graph()["nodes"].has(ids[1]), "9 s after it was last heard a Hexy heard only through another is still linked")
	_clock.advance_ms(1_200)
	end.tick()
	check(not end.graph()["nodes"].has(ids[1]) and lost.has(ids[1]),
		"after 10 s of silence it ages out, and peer_lost_src says so")
	check(end.graph()["nodes"].has(ids[2]), "a Hexy linked directly is not aged out by silence (its link's loss is the signal)")
	check(Presence.band(3_000) == "here" and Presence.band(10_000) == "near" and Presence.band(20_000) == "away",
		"presence bands: heard 3 s ago here, 10 s ago near, 20 s ago away")
	check(Presence.band(5_000) == "here" and Presence.band(5_001) == "near" and Presence.band(15_000) == "near" and Presence.band(15_001) == "away",
		"the edges of the bands are 5 s and 15 s")
	# A phone switched off: its link drops, and the ones heard through it age out.
	(f[2] as MeshFabric).stop()
	check(not end.direct_ids().has(ids[2]) and lost.has(ids[2]),
		"a phone switched off loses its link at once, and its node leaves the ring")
	_clock.advance_ms(10_500)
	(f[1] as MeshFabric).tick()
	check(not (f[1] as MeshFabric).graph()["nodes"].has(ids[3]),
		"and a Hexy heard only through it ages out 10 s later")
	_free(f)


static func _same_floats(got: Variant, want: Array) -> bool:
	if not (got is Array) or (got as Array).size() != want.size():
		return false
	for i in range(want.size()):
		if not is_equal_approx(float(got[i]), float(want[i])):
			return false
	return true


static func _edge(a: String, b: String) -> Array:
	return [a, b] if a < b else [b, a]


## The endpoint id under which `f` holds a link to the Hexy `id`.
func _endpoint_of(f: MeshFabric, id: String) -> String:
	for tid in f._peer_src:
		if String(f._peer_src[tid]) == id:
			return String(tid)
	return ""


# -- 4. order of arrival, relabelling ------------------------------------------------

func _order_free() -> void:
	print("--- the same Hexys, whatever the order of arrival ---")
	var shapes: Array = []
	for order_seed in [1, 2, 3]:
		var air := Air.new()
		air.auto = false
		var f: Array = _fabrics(air, [0, 1, 2, 3])
		_settle(air, f, order_seed)
		_settle(air, f, order_seed + 10)
		shapes.append((f[1] as MeshFabric).graph())
		_free(f)
	check(shapes[0] == shapes[1] and shapes[1] == shapes[2],
		"three arrival orders, one set of Hexys, links and hops (%d nodes, %d links)" % [(shapes[0]["nodes"] as Array).size(), (shapes[0]["edges"] as Array).size()])
	# Relabel: the same line with the keys in another order. Read by position,
	# the ring is the same.
	var by_pos: Array = []
	for order in [[0, 1, 2, 3], [5, 3, 6, 2]]:
		var air2 := Air.new()
		air2.auto = false
		var f2: Array = _fabrics(air2, order)
		_settle(air2, f2)
		_settle(air2, f2)
		var pos: Dictionary = {}
		for i in range(f2.size()):
			pos[(f2[i] as MeshFabric).fabric_id] = i
		var g: Dictionary = (f2[0] as MeshFabric).graph()
		var edges: Array = []
		for e in g["edges"]:
			var a: int = pos[e[0]]
			var b: int = pos[e[1]]
			edges.append("%d-%d" % [mini(a, b), maxi(a, b)])
		edges.sort()
		var hops: Array = []
		for id in g["nodes"]:
			hops.append("%d:%d" % [int(pos[id]), int(g["hops"][id])])
		hops.sort()
		by_pos.append([edges, hops])
		_free(f2)
	check(by_pos[0] == by_pos[1], "relabelling the Hexys draws the same ring (by position: %s)" % str(by_pos[0]))


# -- 10. the newest claim -------------------------------------------------------------

func _newest_claim() -> void:
	print("--- a Hexy's links come from its newest message ---")
	var kx: CryptoKey = Keys.key(4)
	var x: String = Ledger.hexy_id(kx)
	var pkx: String = Ledger.public_key(kx)
	var a: String = Ledger.hexy_id(Keys.key(0))
	var b: String = Ledger.hexy_id(Keys.key(1))
	var ab: Array = [a, b]
	ab.sort()
	var tag: String = x.substr(0, 16)
	var m1: Dictionary = Envelope.make(tag + ":100:1", x, "hi", {}, 3, Envelope.PROV_SELF, [a], kx, pkx, [100, 1])
	var m2: Dictionary = Envelope.make(tag + ":100:2", x, "hi", {}, 3, Envelope.PROV_SELF, [a, b], kx, pkx, [100, 2])
	var r1 := MeshFabric.new()
	var r2 := MeshFabric.new()
	r1.use_key(Keys.key(5))
	r2.use_key(Keys.key(5))
	r1._on_transport_event("e1", m1)
	r1._on_transport_event("e1", m2)
	r2._on_transport_event("e1", m2)
	r2._on_transport_event("e1", m1)
	check(r1.claims().get(x) == ab and r2.claims().get(x) == ab,
		"two arrival orders, one claim: the newer message's links (%s / %s)" % [str(r1.claims().get(x)), str(r2.claims().get(x))])
	var heard: int = int(r2.heard_ms()[x])
	_clock.advance_ms(4_000)
	var late: Dictionary = Envelope.make(tag + ":100:0", x, "hi", {}, 3, Envelope.PROV_SELF, [], kx, pkx, [100, 0])
	r2._on_transport_event("e1", late)
	check(r2.claims().get(x) == ab and int(r2.heard_ms()[x]) == heard,
		"a late old message moves neither the links nor the time it was last heard")
	# The origin restarts: a later epoch, its counter at 1 again.
	var m3: Dictionary = Envelope.make(tag + ":200:1", x, "hi", {}, 3, Envelope.PROV_SELF, [b], kx, pkx, [200, 1])
	r2._on_transport_event("e1", m3)
	check(r2.claims().get(x) == [b] and int(r2.heard_ms()[x]) > heard,
		"after a restart its first claim is taken, though its counter started again")
	var stale: Dictionary = Envelope.make(tag + ":100:9", x, "hi", {}, 3, Envelope.PROV_SELF, [a], kx, pkx, [100, 9])
	r2._on_transport_event("e1", stale)
	check(r2.claims().get(x) == [b], "and nothing from before the restart undoes it")
	r1.free()
	r2.free()
	# The epoch a Hexy restarts with: never at or below the last one it kept.
	var e1: int = IdentityScript.next_epoch(5_000)
	var e2: int = IdentityScript.next_epoch(5_000)
	var e3: int = IdentityScript.next_epoch(1_000)
	var e4: int = IdentityScript.next_epoch(9_000_000)
	check(e2 > e1 and e3 > e2 and e4 == 9_000_000,
		"each start's epoch is later than the last, even with the clock unchanged or set back (%d, %d, %d, %d)" % [e1, e2, e3, e4])
	var bare := MeshFabric.new()
	bare.use_key(Keys.key(7))
	var first: Dictionary = bare.emit_event("x", {}, 1)
	bare.stop()
	var second: Dictionary = bare.emit_event("x", {}, 1)
	check(Envelope.newer(Envelope.order_of(second), Envelope.order_of(first)) and String(second.eid) != String(first.eid),
		"a fabric started again in the same millisecond still speaks newer, under a new event id")
	bare.free()


# -- 6. what each Hexy sends; the hooks; absent -----------------------------------------

func _wmn(air: Air, k: int, name: String) -> Node:
	var w: Node = WmnScript.new()
	w.link = air.link()
	w.key = Keys.key(k)
	w.keep_ledger = false
	w.bio_pulse = false
	check(w.start(name) == OK, "%s joins the mesh with no tap" % name)
	return w


func _wmn_sends() -> void:
	print("--- what each Hexy sends ---")
	var air := Air.new()
	air.auto = false
	var a: Node = _wmn(air, 0, "alpha")
	var b: Node = _wmn(air, 1, "bravo")
	var c: Node = _wmn(air, 2, "charlie")
	air.line([a.fabric._transports[0].link, b.fabric._transports[0].link, c.fabric._transports[0].link])
	var linked_at_b: Array = []
	b.linked.connect(func(id: String) -> void: linked_at_b.append(id))
	var topic := HexyTopicScript.new()
	a.attach_bus(topic)
	topic.publish(HexyTopicScript.TOPIC_BODY, HexyMsgScript.body(1, 0b101101,
		[0.1, 0.2, 0.3, 0.4, 0.5, 0.6], 0.5, [], 0.4, "", ""))
	a.set_own_wedge(3)
	a.set_own_skills(["stretch", "juggle", "juggle", ""])
	var wire: Array = []
	for i in range(3):
		for w in [a, b, c]:
			w.broadcast({"bits": [0b101101, 0b000111, 0b111000][[a, b, c].find(w)], "moving": 0},
				{"bits": 0b101101, "moving": 0})
		for m in air._queue:
			wire.append(String(m[2]))
		air.flush()
	check(linked_at_b.has(a.fabric_id()) and linked_at_b.has(c.fabric_id()),
		"a Hexy linked directly is announced once on each side (linked)")
	var rows: Array = c.hexys()
	var arow: Dictionary = {}
	var crow: Dictionary = {}
	for r in rows:
		if String(r.id) == a.fabric_id():
			arow = r
		if bool(r.me):
			crow = r
	check(rows.size() == 3 and bool(crow.get("me", false)), "charlie's ring: three Hexys linked now, its own among them")
	check(String(arow.get("name", "")) == "alpha" and int(arow.get("figure", -1)) == 0b101101,
		"alpha's node carries its name and its figure, heard two hops away")
	check(int(arow.get("wedge", -1)) == 3 and arow.get("skills", []) == ["juggle", "stretch"],
		"and the way its phone points (wedge 3 of 8) and the names of the skills it can teach")
	check(int(arow.get("hops", 0)) == 2 and not bool(arow.get("direct", true)) and String(arow.get("via", "")) == b.fabric_id(),
		"it is heard through bravo, two hops out, and joins only through bravo's link")
	check(c.links().size() == 2, "two links on charlie's ring: alpha-bravo and bravo-charlie")
	var peer_a: Array = c.peers().filter(func(p: Dictionary) -> bool: return String(p.who) == a.fabric_id())
	check(peer_a.size() == 1 and _same_floats(peer_a[0].lines, [0.1, 0.2, 0.3, 0.4, 0.5, 0.6]),
		"a received figure carries its six lines (got %s)" % str(peer_a[0].lines if peer_a.size() == 1 else []))
	var figures: int = 0
	var allowed: PackedStringArray = WmnScript._hello_keys()
	var extra: Array = []
	for json in wire:
		var env: Variant = JSON.parse_string(json)
		if not (env is Dictionary) or String(env.kind) != WmnScript.WIRE_KIND:
			continue
		var e6: Dictionary = Envelope6.from_wire(String(Envelope.body_of(env).get(WmnScript.WIRE_KEY, "")))
		figures += 1
		for k in (e6.payload as Dictionary):
			if not allowed.has(String(k)) and not extra.has(k):
				extra.append(k)
	check(figures >= 9 and extra.is_empty(),
		"every figure on the wire (%d read) carries only the listed keys, so no birth figure (extra: %s)" % [figures, str(extra)])
	var listed: String = ",".join(allowed).to_lower()
	check(not listed.contains("birth") and not listed.contains("born"), "and the list itself names no birth figure")
	for w in [a, b, c]:
		check(not (w as Object).has_method("set_birth") and not (w as Object).has_method("set_own_birth"),
			"%s takes no birth figure to send" % w.display_name())

	# Bands on the one clock: bravo is linked to charlie directly.
	var band_of := func(id: String) -> String:
		for r in c.hexys():
			if String(r.id) == id:
				return String(r.band)
		return "gone"
	_clock.advance_ms(3_000)
	c.fabric.tick()
	check(band_of.call(b.fabric_id()) == "here", "bravo heard 3 s ago is lit as here")
	_clock.advance_ms(7_000)
	c.fabric.tick()
	check(band_of.call(b.fabric_id()) == "near", "10 s ago, near")
	_clock.advance_ms(10_000)
	c.fabric.tick()
	check(band_of.call(b.fabric_id()) == "away" and band_of.call(a.fabric_id()) == "gone",
		"20 s ago bravo is away, dim but still linked; alpha, heard only through it, has aged out")

	# The linking hooks: plain calls, one link, never relayed.
	var hist: Array = []
	var wallet: Array = []
	b.history_heard.connect(func(who: String, items: Array) -> void: hist.append([who, items]))
	b.wallet_heard.connect(func(who: String, msg: Dictionary) -> void: wallet.append([who, msg]))
	var c_hist: Array = []
	c.history_heard.connect(func(who: String, items: Array) -> void: c_hist.append(who))
	check(a.send_history(b.fabric_id(), [{"h": 1, "x": 5}]), "send_history goes to a Hexy linked directly")
	check(a.send_wallet(b.fabric_id(), Ledger.wallet_summary(preload("res://scripts/logic/journal/tangle.gd").new())),
		"send_wallet carries a wallet summary to it")
	check(not a.send_history(c.fabric_id(), []), "and refuses a Hexy that is not linked directly")
	air.flush()
	check(hist.size() == 1 and String(hist[0][0]) == a.fabric_id() and int(hist[0][1][0].x) == 5,
		"history_heard hands bravo what alpha sent")
	check(wallet.size() == 1 and String(wallet[0][1].get("m", "")) == "wallet_sum", "wallet_heard hands bravo the summary")
	check(c_hist.is_empty(), "nobody else is handed it")
	_free([a, b, c])

	print("--- absent, aloud ---")
	var none: Node = WmnScript.new()
	none.key = Keys.key(0)
	check(none.start("lonely") == ERR_UNAVAILABLE and String(none.absent_why()).contains("no Nearby"),
		"with no plugin and no link the mesh is absent and says why (%s)" % none.absent_why())
	var stale_air := Air.new()
	var old: Node = WmnScript.new()
	old.key = Keys.key(1)
	old.link = stale_air.link()
	old.link.version = "ixmesh/1"
	check(old.start("old") == ERR_UNAVAILABLE and String(old.absent_why()).contains("ixmesh/1"),
		"a stale plugin is refused aloud, never half spoken (%s)" % old.absent_why())
	_free([none, old])


# -- 7. the facade ----------------------------------------------------------------------

func _facade() -> void:
	print("--- the facade the ring calls ---")
	var none = MeshScript.new()
	var r0: Dictionary = none.start("hexy-none", "x")
	check(not bool(r0.ok) and none.peers() == null and not bool(none.share({}).available),
		"with no Nearby the facade reports absent (%s), peers null" % String(r0.reason))
	var air := Air.new()
	air.auto = false
	var m: Array = []
	for i in range(3):
		var f = MeshScript.new()
		f.link = air.link()
		f.key = Keys.key(i + 3)
		f.link_after_ms = 3000
		f.set_wedge(i + 4)
		f.set_skills(["skill-%d" % i])
		check(bool(f.start("hexy-%d" % i, "").ok), "facade %d starts with no tap" % i)
		m.append(f)
	var t: int = 50_000
	var made: Array = [[], [], []]
	for step in range(10):
		for i in range(3):
			made[i].append_array(m[i].pump(t, [5, 6, 63][i]))
		air.flush()
		_clock.advance_ms(1000)
		t += 1000
	var p0: Array = m[0].peers()
	check(p0.size() == 2, "three phones in one room: each lists the other two (%d)" % p0.size())
	var row: Dictionary = {}
	for p in p0:
		if String(p.id) == m[1].my_id():
			row = p
	check(int(row.get("hexagram", -1)) == 6 and int(row.get("d", -1)) == 2 and row.get("bearing", 0) == null,
		"a peer row carries its figure and the lines that differ, and no bearing")
	check(String(row.get("ring", "")) == "here" and int(row.get("hops", 0)) == 1 and bool(row.get("direct", false)),
		"heard just now, linked directly")
	check(int(row.get("wedge", -1)) == 5 and row.get("skills", []) == ["skill-1"] and String(row.get("name", "")) == "hexy-1",
		"its name, the wedge its phone points to and its skill names, set before start, came with its figure")
	var hooked: Array = []
	m[1].history_heard.connect(func(id: String, items: Array) -> void: hooked.append([id, items.size()]))
	check(m[0].send_history(m[1].my_id(), [{"h": 1}, {"h": 2}]), "the facade's send_history goes to a Hexy linked directly")
	air.flush()
	check(hooked.size() == 1 and String(hooked[0][0]) == m[0].my_id() and int(hooked[0][1]) == 2,
		"and the other facade's history_heard hands it over (%s)" % str(hooked))
	check(made[0].size() == 2 and bool(row.get("linked", false)), "each link is made once, after link_after_ms near")
	check(m[0].nodes().size() == 3 and m[0].links().size() == 3, "the ring: three nodes, three links in a room of three")
	var sent: Dictionary = m[0].send_offer(m[1].my_id(), "skill", {"name": "stretch"})
	check(bool(sent.ok) and String(sent.event.state) == "pending", "an offer to a linked Hexy is pending")
	air.flush()
	var inbox: Array = m[1].events()
	check(inbox.size() == 1 and String(inbox[0].state) == "offered", "and it arrives, signed and addressed")
	m[0].pump(t, 5)
	air.flush()
	m[1].pump(t, 6)
	air.flush()
	check(String(m[0].event(String(sent.event.id)).state) == "delivered", "delivered only on the recipient's acknowledgement")
	check(m[2].events().is_empty(), "a third Hexy is not handed another's offer")
	for f in m:
		f.stop()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
