class_name ClockGraph
extends RefCounted
## THE CLOCK ROAD — R3. What a phone knows about clocks it never chirped with.
##
## THE FAULT THIS EXISTS FOR, AND IT IS A SHAPE FAULT, NOT A BUG. Everything
## `chirp_sync.gd` measures is PAIRWISE: two phones in one room trade ten sweeps
## and learn one number about each other. In a room of two that is the whole
## world. In a room of four it is a graph with holes in it, and the field found
## the hole immediately — a phone cued a rave, and the phone across the table
## that had chirped with the middle handset but never with the cue's sender said,
## honestly and uselessly, "we have no clock together". It was standing one hop
## away from the answer.
##
## THE ANSWER IS ARITHMETIC AND IT IS ONE LINE. An offset is a DIFFERENCE OF
## CLOCK READINGS, and differences compose along a path:
##
##     offset(X→Y) := Y's clock − X's clock            [the sign convention]
##     offset(A→C)  = offset(A→B) + offset(B→C)        (1) — they telescope
##     offset(Y→X)  = −offset(X→Y)                     (2) — an edge is undirected
##
## SO A PHONE THAT HEARS ABOUT OTHER PEOPLE'S EDGES CAN REACH ANYONE THE MESH IS
## CONNECTED TO. This file is the graph those edges live in and the shortest-road
## search over it. It holds no protocol: `chirp_sync.gd` decides what to
## advertise and when, and hands the numbers here.
##
## PURE, THE SAME WAY THE INSTRUMENT AND THE PROTOCOL ARE. No disk, no OS, no
## global clock — every instant arrives as an argument. `tests/chirp_sync_smoke.gd`
## runs four fake phones through it with no radio in the room.
##
## ── WHAT MAY TRAVEL, AND WHAT MAY NOT ───────────────────────────────────────
##
## ONLY TWO-WAY-VERIFIED EDGES. A one-leg round measures D + flight + input-lag
## difference (`chirp_sync.gd`'s equation (1)); only the symmetrized pair has the
## flight cancelled out of it. Composing three one-way edges would add three
## uncancelled flights and call the sum a clock, so a half-measured pair is
## simply not advertised at all.
##
## A PHONE ADVERTISES ITS OWN EDGES AND NOBODY ELSE'S. Re-gossiping a learned
## edge would let one stale number circulate the room forever, arriving
## everywhere with a freshly-minted age; every edge on this graph is therefore
## first-hand from the phone that measured it, and its age is that phone's own.
##
## ── THE JITTER, AND WHY IT ADDS IN QUADRATURE ───────────────────────────────
##
## Each edge's jitter is the median absolute deviation of ten independent chirp
## folds — an INDEPENDENT error per edge. Independent errors do not add, their
## VARIANCES add, so a path's jitter is the root of the sum of squares:
##
##     jitter(path) = sqrt( Σ jitter(edge)² )                                (3)
##
## Two 0.2 ms edges compose to 0.28 ms and not 0.4 — which is the whole reason a
## two-hop clock is worth having rather than merely possible.
##
## ── THE BUDGET, AND THE STALENESS BOUND ─────────────────────────────────────
##
## A composed clock is spent on one thing: putting two grilles inside the couple
## of milliseconds a room hears as one sound. [JITTER_BUDGET_MS] is that
## tolerance stated as a refusal — past 5 ms a "shared instant" is a flam, and
## the honest answer is that there is no road, not a road with a bad number on
## it. At the field's 0.2 ms per edge, (3) allows 625 hops; at a noisy 3 ms per
## edge it allows one. The budget therefore never blocks a healthy mesh and
## always blocks a chain built out of guesses.
##
## AND COMPOSED PATHS ARE NOT EXTRAPOLATED. A direct edge is carried forward
## through its own measured drift (`chirp_sync.rave_offset_ms`), because this
## phone measured that drift itself, from its own two-way rounds. A GOSSIPED rate
## would be somebody else's least-squares fit, hearsay-transported, summed along
## a path — three noisy slopes compounding into a number with no error bar
## anybody could state. So a composed path uses the STATIC composition, and the
## whole of an edge's un-modelled drift is therefore its age times the crystal
## difference. [EDGE_STALE_MS] is that fact turned into a bound: it is exactly
## `ChirpSync.RAVE_STALE_MS`, the age at which this build already says a direct
## clock's downbeat has stopped being one downbeat (0.6–3 ms at 10–50 ppm). A
## direct clock that old is NOTED and still played, because extrapolation has
## repaired most of it; a composed edge that old is REFUSED, because nothing
## repaired it. Same number, two verdicts, and the difference between them is
## the extrapolation.

## THE WIRE KIND. Its own body key, exactly as the other five are — see
## `chirp_sync.gd`'s [THE FIVE WIRE KINDS].
const KIND_GRAPH := "graph"

## ttl=2, AND IT IS NOT ON `PRIVATE_BODY_KEYS`. Every other chirp kind is a
## statement about one room's air and stops there. THIS ONE IS A MAP, and a map
## that cannot cross the room it describes is useless: in a line A—B—C—D, D's
## only road to A runs through edges B measured, and B is two hops from D. It
## carries no coordinates, no heading, no text and no body — it carries "these
## two ids are this far apart in time", which is the same ruling `track_offer`
## got in `event_envelope.gd` and for the same reason: a thing whose whole
## purpose is to be findable loses nothing by being forwarded.
const GRAPH_TTL := 2

## ── THE DATAGRAM BUDGET, SIZED RATHER THAN HOPED ────────────────────────────
##
## WiFi carries [MAX_WIRE_BYTES] of UDP payload before it fragments, and a
## fragmented advert is one that a busy room drops whole. One edge on the wire is
## a flat array, NOT a dictionary — the keys would be two thirds of the bytes:
##
##     ["abcdef01:9abcdef","abcdef01:9abcdef",-152434382.0,0.2,60000,203.0,246.0]
##      ^ 18 + 18 chars      ^ up to 15        ^4   ^5     ^6      ^6
##                                                            ≈ 82 bytes, commas in
##
## [MAX_EDGES] × 82 = 820, plus an id and the envelope's own ~320 bytes of
## routing, is about 1160 — a real margin under 1472 for a longer mesh id or a
## fatter future envelope. TEN EDGES IS ALSO ENOUGH GRAPH: a phone that has
## two-way clocks with ten others is the hub of a room nobody has ever built, and
## an eleventh edge would buy a hop that the budget above cannot pay for.
## `tests/chirp_sync_smoke.gd` builds a REAL full advert, JSONs it and measures
## it, exactly as `track_pool_smoke` does for a chunk.
const MAX_WIRE_BYTES := 1472
const MAX_EDGES := 10
## Measured generously, so the estimate has no illusions about the envelope.
const WIRE_OVERHEAD := 320
const WIRE_PER_EDGE := 82

## THE COMPOSED JITTER A ROAD MAY CARRY, in milliseconds. See the header: it is
## the tolerance a room hears as one sound, stated as a refusal.
const JITTER_BUDGET_MS := 5.0
## HOW OLD AN EDGE MAY BE, in milliseconds. Mirrors `ChirpSync.RAVE_STALE_MS`
## exactly, and the suite asserts the two are the same number — see the header
## for why the same age is noted on a direct clock and refused on a composed one.
const EDGE_STALE_MS := 60000


## ONE ADVERT. `edges` is already-packed rows from [pack_edge]; the caller caps
## the count, and [MAX_EDGES] is what it caps it at.
static func make_graph(id: String, edges: Array) -> Dictionary:
	return {KIND_GRAPH: {"id": id, "edges": edges}}


## Junk reads as absence, the way every optional field on this wire does. Same
## shape as `chirp_sync._sub`, kept here so this file has no dependency on that
## one — the arrow between them points only the other way.
static func graph_of(body: Variant) -> Dictionary:
	if not (body is Dictionary):
		return {}
	var d: Variant = (body as Dictionary).get(KIND_GRAPH, null)
	if not (d is Dictionary):
		return {}
	var g := d as Dictionary
	if String(g.get("id", "")) == "":
		return {}
	if not (g.get("edges", null) is Array):
		return {}
	return g


## ONE EDGE, FLAT. See the sizing block: the field names would cost more than the
## numbers. `age_ms` is how long ago the ADVERTISER measured it, never an
## instant — two phones on two boot clocks cannot compare instants, which is the
## entire problem this file is downstream of.
static func pack_edge(x: String, y: String, off_ms: float, jit_ms: float,
		age_ms: int, loop_x: float, loop_y: float) -> Array:
	return [x, y, off_ms, jit_ms, age_ms, loop_x, loop_y]


## The other way, defensively: a row of the wrong length or with an empty id is
## not an edge, and the reader drops it rather than composing through a hole.
static func unpack_edge(row: Variant) -> Dictionary:
	if not (row is Array) or (row as Array).size() != 7:
		return {}
	var r := row as Array
	var x := String(r[0])
	var y := String(r[1])
	if x == "" or y == "" or x == y:
		return {}
	return {"x": x, "y": y, "off_ms": float(r[2]), "jit_ms": float(r[3]),
		"age_ms": maxi(0, int(r[4])), "loop_x": maxf(0.0, float(r[5])),
		"loop_y": maxf(0.0, float(r[6]))}


## What a full advert costs on the wire, for the budget check and for a panel.
static func wire_bytes_for(edges: int) -> int:
	return WIRE_OVERHEAD + edges * WIRE_PER_EDGE


## THE ONE KEY AN EDGE IS FILED UNDER, and it is UNORDERED. A—B and B—A are the
## same physical fact read from two ends; filing them separately would let a
## phone hold two contradictory numbers about one pair and pick by accident.
static func pair_key(x: String, y: String) -> String:
	return ("%s|%s" % [x, y]) if x < y else ("%s|%s" % [y, x])


## unordered pair key -> {x, y, off_ms (in the STORED x→y sense), jit_ms, at_ns}
var _edges: Dictionary = {}
## node id -> its self-loopback lag in ms. A per-NODE fact, so it is kept per
## node and not per edge, even though the wire carries it per edge (where it
## costs twelve bytes and saves a whole second table crossing the room).
var _loops: Dictionary = {}


## LEARN ONE EDGE. `at_ns` is when it was measured ON THIS PHONE'S CLOCK — the
## reader converts the wire's `age_ms` against its own now, which is the only
## conversion two unshared clocks permit.
##
## FRESHEST WINS, and nothing else does. An edge relearned with an older stamp is
## a straggler that took two hops to arrive; taking it would walk the graph
## backwards. Returns whether the table changed.
func learn(x: String, y: String, off_ms: float, jit_ms: float, at_ns: int,
		loop_x: float = 0.0, loop_y: float = 0.0) -> bool:
	if x == "" or y == "" or x == y or is_nan(off_ms):
		return false
	if loop_x > 0.0:
		_loops[x] = loop_x
	if loop_y > 0.0:
		_loops[y] = loop_y
	var k := pair_key(x, y)
	var old: Variant = _edges.get(k, null)
	if old is Dictionary and int((old as Dictionary)["at_ns"]) >= at_ns:
		return false
	_edges[k] = {"x": x, "y": y, "off_ms": off_ms, "jit_ms": maxf(0.0, jit_ms),
		"at_ns": at_ns}
	return true


## THE EDGE, READ IN THE DIRECTION ASKED FOR. `{ok, off_ms, jit_ms, at_ns}`, with
## `off_ms` negated when the caller asks for the end it was not stored in — that
## is (2), and it is applied in exactly this one place.
func edge(x: String, y: String) -> Dictionary:
	var e: Variant = _edges.get(pair_key(x, y), null)
	if not (e is Dictionary):
		return {"ok": false, "off_ms": NAN, "jit_ms": 0.0, "at_ns": 0}
	var d := e as Dictionary
	var off := float(d["off_ms"]) if String(d["x"]) == x else -float(d["off_ms"])
	return {"ok": true, "off_ms": off, "jit_ms": float(d["jit_ms"]),
		"at_ns": int(d["at_ns"])}


## A NODE'S OWN SELF-LOOPBACK LAG, in ms, or 0.0 for one that never said. The
## rave's speaker correction needs the CUE SENDER's loop, and a phone reached
## through two hops has never handed us its clock share — so it arrives here,
## alongside the edge that made it reachable at all.
func loop_ms(node: String) -> float:
	return float(_loops.get(node, 0.0))


func nodes() -> Array:
	var seen := {}
	for e: Dictionary in _edges.values():
		seen[String(e["x"])] = true
		seen[String(e["y"])] = true
	return seen.keys()


func edge_count() -> int:
	return _edges.size()


## A PEER THAT LEFT TAKES ITS EDGES WITH IT. Same ruling `ChirpClock.forget` gets
## in `main.gd`: a dead id's clock can never be updated or compared again, and a
## road composed THROUGH it is a road through a phone that is not in the room.
func forget(node: String) -> void:
	for k: String in _edges.keys():
		var e: Dictionary = _edges[k]
		if String(e["x"]) == node or String(e["y"]) == node:
			_edges.erase(k)
	_loops.erase(node)


## ═══ THE ROAD. `me` to `target`, over direct and gossiped edges alike. ══════
##
## Returns, always:
##   ok         bool    whether the answer may be used at all
##   offset_ms  float   offset(me→target) — target's clock minus ours, per (1)
##   jitter_ms  float   the quadrature sum (3) along the road
##   hops       int     how many edges it walked; 1 is a direct edge
##   path       Array   every node from `me` to `target`, both ends included
##   why        String  empty when ok, the refusal otherwise
##
## DIJKSTRA, WITH JITTER² AS THE EDGE COST. Minimizing Σ jitter² is exactly
## minimizing the composed jitter (3), which is the monotone root of it — so the
## cheapest road IS the most trustworthy one, and no second pass is needed to
## check that. Ties go to the road with fewer hops, because two edges that
## measured identically are still two chances for a phone to have left the room.
## At a party's scale — ten phones, ten edges — the O(V²) form below is a
## microsecond, and a priority queue would be more code than arithmetic.
##
## A DIRECT EDGE ALWAYS WINS, AND IT IS DECIDED BEFORE THE SEARCH RUNS. A road
## this phone measured with its own microphone is not merely cheaper than a
## composed one, it is a DIFFERENT KIND OF THING: no hearsay, no third party's
## age, and a drift this phone can extrapolate along. Even a noisy direct edge
## beats a pristine two-hop one, so the search never gets the chance to prefer.
##
## STALE EDGES ARE NOT EDGES. See [EDGE_STALE_MS]: a composed road carries no
## extrapolation, so an old edge on it is silently wrong rather than noisily old,
## and it is dropped from the graph the search walks.
func via_offset_ms(me: String, target: String, now_ns: int) -> Dictionary:
	var out := {"ok": false, "offset_ms": NAN, "jitter_ms": 0.0, "hops": 0,
		"path": [], "why": "", "age_ms": -1, "stale": false}
	if me == "" or target == "" or me == target:
		out["why"] = "there is no road from a phone to itself"
		return out

	# THE DIRECT EDGE, FIRST AND WITHOUT A SEARCH. See the header block above.
	var direct: Dictionary = edge(me, target)
	var have_direct := bool(direct["ok"])
	if have_direct and _is_fresh(int(direct["at_ns"]), now_ns):
		return _direct_verdict(direct, me, target, now_ns, out)

	var fresh := _fresh_adjacency(now_ns)
	if not fresh.has(me) or not fresh.has(target):
		return _no_fresh_road(direct, have_direct, me, target, now_ns, out)

	# ── Dijkstra over jitter² ────────────────────────────────────────────────
	var cost: Dictionary = {}       # node -> Σ jitter² so far
	var hops: Dictionary = {}       # node -> edges walked
	var prev: Dictionary = {}       # node -> the node we came from
	var done: Dictionary = {}
	for n: String in fresh.keys():
		cost[n] = INF
		hops[n] = 0
	cost[me] = 0.0
	while true:
		var best := ""
		var best_c := INF
		for n: String in fresh.keys():
			if done.has(n):
				continue
			var c := float(cost[n])
			if c < best_c or (c == best_c and best != "" and int(hops[n]) < int(hops[best])):
				best = n
				best_c = c
		if best == "" or best_c == INF:
			break
		if best == target:
			break
		done[best] = true
		for nb: String in (fresh[best] as Dictionary).keys():
			if done.has(nb):
				continue
			var e: Dictionary = (fresh[best] as Dictionary)[nb]
			var j := float(e["jit_ms"])
			var c2 := best_c + j * j
			var h2 := int(hops[best]) + 1
			if c2 < float(cost[nb]) or (c2 == float(cost[nb]) and h2 < int(hops[nb])):
				cost[nb] = c2
				hops[nb] = h2
				prev[nb] = best
	if float(cost.get(target, INF)) == INF:
		return _no_fresh_road(direct, have_direct, me, target, now_ns, out)

	# WALK IT BACK AND SUM THE OFFSETS ALONG IT. Every term is read through
	# [edge], so (2) is applied in exactly one place and never here.
	var path: Array = [target]
	var cur := target
	while cur != me:
		cur = String(prev[cur])
		path.push_front(cur)
	var total := 0.0
	var var_sum := 0.0
	for i in path.size() - 1:
		var e: Dictionary = edge(String(path[i]), String(path[i + 1]))
		total += float(e["off_ms"])
		var_sum += float(e["jit_ms"]) * float(e["jit_ms"])
	return _verdict(total, sqrt(var_sum), path, out)


## A DIRECT EDGE, ANSWERED — with its age on it, whatever that age is.
##
## ── THE FIELD FAULT THIS EXISTS FOR ──────────────────────────────────────────
##
## Two phones measured their clocks both ways, cleanly: ±166536947 ms, jitter 0.1
## and 0.2 ms, one minute apart, and both handsets said so out loud. The HexCam
## row then sat ORANGE and the rig could not arm, because this function said
## "NO CLOCK ROAD" about a pair of phones that had just chirped at each other.
##
## Nothing was stale-checked wrongly. The edge really was past [EDGE_STALE_MS] —
## rounds are pressed by hand, nothing re-chirps on its own, and 60 s is shorter
## than the gap between two presses. What was wrong is that a DIRECT edge was
## being held to the COMPOSED rule, which is the one distinction this file's own
## header draws and then did not implement:
##
##   "A direct clock that old is NOTED and still played, because extrapolation
##    has repaired most of it; a composed edge that old is REFUSED, because
##    nothing repaired it. Same number, two verdicts, and the difference between
##    them is the extrapolation."
##
## `chirp_sync` had it right for the rave — it notes the age and plays. This
## function computed `_fresh_adjacency` BEFORE looking at the direct edge, so an
## old direct edge did not merely lose its freshness, IT LEFT THE GRAPH, and the
## answer became a flat falsehood: not "the clock with X is four minutes old",
## which a person can act on by chirping again, but "there is no road to X",
## which sends them looking for a fault that is not there.
##
## So the age travels with the answer and the caller decides. `CamSession` holds
## it to [CamSession.MAX_CLOCK_AGE_MS] and says which of the two things is wrong.
func _direct_verdict(direct: Dictionary, me: String, target: String,
		now_ns: int, out: Dictionary) -> Dictionary:
	out["age_ms"] = maxi(0, (now_ns - int(direct["at_ns"])) / 1_000_000)
	out["stale"] = not _is_fresh(int(direct["at_ns"]), now_ns)
	return _verdict(float(direct["off_ms"]), float(direct["jit_ms"]),
		[me, target], out)


## NO ROAD THE SEARCH COULD WALK — so the honest answer is the direct edge if
## there is one, and only then the refusal.
##
## THE ORDER MATTERS AND IT IS THIS WAY ROUND ON PURPOSE. A FRESH composed road
## beats a stale direct one: it is the newer measurement, and this is the only
## place in the file where a direct edge does not simply win. But a stale direct
## edge beats NOTHING, and "nothing" is what this used to return.
func _no_fresh_road(direct: Dictionary, have_direct: bool, me: String,
		target: String, now_ns: int, out: Dictionary) -> Dictionary:
	if have_direct:
		return _direct_verdict(direct, me, target, now_ns, out)
	out["why"] = "no clock road to %s" % target
	return out


## THE ONE PLACE A ROAD IS ACCEPTED OR REFUSED ON ITS JITTER, so a direct edge
## and a five-hop chain are held to the same stated tolerance.
func _verdict(off_ms: float, jit_ms: float, path: Array, out: Dictionary) -> Dictionary:
	out["offset_ms"] = off_ms
	out["jitter_ms"] = jit_ms
	out["hops"] = path.size() - 1
	out["path"] = path
	if jit_ms > JITTER_BUDGET_MS:
		out["ok"] = false
		out["offset_ms"] = NAN
		out["why"] = ("the road to %s through %d hop%s is worth %.1f ms of jitter, "
			+ "and I only trust %.1f") % [String(path[path.size() - 1]),
			path.size() - 1, "" if path.size() == 2 else "s", jit_ms, JITTER_BUDGET_MS]
		return out
	out["ok"] = true
	return out


func _is_fresh(at_ns: int, now_ns: int) -> bool:
	return (now_ns - at_ns) <= EDGE_STALE_MS * 1_000_000


## The graph the search may actually walk: node -> {neighbour -> edge}, with
## every edge older than [EDGE_STALE_MS] left out of it entirely.
func _fresh_adjacency(now_ns: int) -> Dictionary:
	var adj := {}
	for e: Dictionary in _edges.values():
		if not _is_fresh(int(e["at_ns"]), now_ns):
			continue
		var x := String(e["x"])
		var y := String(e["y"])
		if not adj.has(x):
			adj[x] = {}
		if not adj.has(y):
			adj[y] = {}
		(adj[x] as Dictionary)[y] = e
		(adj[y] as Dictionary)[x] = e
	return adj


## Everything a panel would print, and what `chirp_sync.state()` folds into its
## own line. Ages are in milliseconds against the instant handed in, because an
## instant on this phone's boot clock means nothing to a reader.
func state(now_ns: int) -> Dictionary:
	var rows: Array = []
	for e: Dictionary in _edges.values():
		rows.append({"x": String(e["x"]), "y": String(e["y"]),
			"offset_ms": float(e["off_ms"]), "jitter_ms": float(e["jit_ms"]),
			"age_ms": maxi(0, (now_ns - int(e["at_ns"])) / 1_000_000),
			"fresh": _is_fresh(int(e["at_ns"]), now_ns)})
	return {"edges": rows, "loops": _loops.duplicate(), "nodes": nodes().size()}
