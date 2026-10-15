class_name Room
extends RefCounted
const Spine := preload("res://scripts/logic/floor/spine.gd")

## Who is here, and what the room as a whole is saying.
##
## A peer is a who -> {bits, moving, seen} row, `seen` being a room-clock
## millisecond (ChirpClock.now_ms), never a boot-relative tick — the whole
## point of the clock is that this number is comparable across phones.
##
## The room's figure is Cast.room_cast over every bit set present INCLUDING
## our own: a room of one is that one person's figure, which is the honest
## answer, and a room that quietly excluded itself would make the last peer to
## leave watch the room become a stranger.
##
## Drift is measured in Q6 hops, because that is the only distance the 64
## figures actually have. Two moving lines away is a room still holding one
## conversation; three is somebody talking about something else.

## PORT CUT (s3 mesh): HANDED IN. The frozen file called Cast.room_cast and
## Q6.distance (scripts/core/iching/, q6), which mesh may not load. The shell
## (scripts/integration/hand_ins.gd) hands the two q6 scripts in; they are read
## at call time, never at construction. With nothing handed in the room still
## keeps its rows, names, counts, majority and expiry exactly as frozen, but it
## has no figure of its own: figure() answers {} (the room cast is unavailable),
## as_store_room() carries moving 0, and drifting() lists nobody -- there is
## no centre to drift from.
static var cast_script: Script = null
static var graph_script: Script = null

const SELF_KEY := "_self"
const EXPIRY_MS := 30_000
const DRIFT_HOPS := 2

var peers := {}
## The name the rest of the room knows us by. Set by set_self; without it we
## fall back to SELF_KEY, which is honest for a room of one and harmless,
## since a tie needs two.
var self_id := ""


func clear() -> void:
	peers.clear()


## Our own figure sits in the same map as everyone else's so that `figure()`
## has exactly one code path. `who` is our fabric id: the room is read in id
## order, and a room that called itself "_self" would sort differently on
## every phone, and so cast a different figure on every phone.
func set_self(bits: int, moving: int, seen_ms: int, who: String = "") -> void:
	if who != "":
		self_id = who
	_put(SELF_KEY, bits, moving, seen_ms)


func set_peer(who: String, bits: int, moving: int, seen_ms: int) -> void:
	if who == "" or who == SELF_KEY:
		return
	_put(who, bits, moving, seen_ms)


func _put(key: String, bits: int, moving: int, seen_ms: int) -> void:
	peers[key] = {"bits": bits & 63, "moving": moving & 63, "seen": seen_ms}


func forget(who: String) -> bool:
	return peers.erase(who)


func has(who: String) -> bool:
	return peers.has(who)


## Everyone but us, by name, in a stable order.
func names() -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	for k in peers:
		if String(k) != SELF_KEY:
			out.append(String(k))
	out.sort()
	return out


## Peers only — the number a person would count in the room, not counting
## themselves.
func peer_count() -> int:
	return names().size()


## Everybody, us included, in id order: the one order every phone in the room
## agrees on, and the order Cast.room_cast reads ties in.
func _rows() -> Array:
	var rows: Array = []
	if peers.has(SELF_KEY):
		rows.append([self_id if self_id != "" else SELF_KEY,
			int(peers[SELF_KEY]["bits"]) & 63])
	for k in names():
		rows.append([k, int(peers[k]["bits"]) & 63])
	rows.sort_custom(func(x: Array, y: Array) -> bool: return String(x[0]) < String(y[0]))
	return rows


## Everybody's name, in the same order as all_bits().
func all_ids() -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	for r in _rows():
		out.append(String(r[0]))
	return out


func all_bits() -> Array[int]:
	var out: Array[int] = ([] as Array[int])
	for r in _rows():
		out.append(int(r[1]))
	return out


## {bits, moving, throws} — the room as one figure.
func figure() -> Dictionary:
	if cast_script == null:
		return {}
	return cast_script.room_cast(all_bits(), all_ids())


## THE ROOM'S OWN LINE-BY-LINE VOTE over the HEAD figures, ties to yang.
## Cast.room_cast reads a tie off the id set, which is right for a cast; a
## majority is the plainer question -- how many of us are carrying this line.
func majority() -> int:
	var rows: Array[int] = all_bits()
	if rows.is_empty():
		return 0
	var out: int = 0
	for b in range(6):
		var yang: int = 0
		for bits in rows:
			yang += (bits >> b) & 1
		if yang * 2 >= rows.size():
			out |= 1 << b
	return out


## The shape HexyStore.set_room takes. `bits` is the majority; `moving` stays
## the room cast's, because a line nobody agrees on is the line that moves.
func as_store_room() -> Dictionary:
	var f := figure()
	return {"bits": majority(), "moving": int(f.get("moving", 0)), "peers": peer_count()}


## Peers further than DRIFT_HOPS from the room's figure. Self is never listed:
## a person cannot drift from a room they are half of.
func drifting() -> Array[String]:
	var out: Array[String] = ([] as Array[String])
	var f := figure()
	if f.is_empty() or graph_script == null:
		return out
	var centre := int(f["bits"])
	for k in names():
		if int(graph_script.distance(int(peers[k]["bits"]), centre)) > DRIFT_HOPS:
			out.append(k)
	return out


## Drops peers unheard for EXPIRY_MS and returns their names. Self never
## expires. `now_ms` is room-clock time.
func expire(now_ms: int, window_ms: int = EXPIRY_MS) -> Array[String]:
	var gone: Array[String] = ([] as Array[String])
	for k in names():
		if now_ms - int(peers[k]["seen"]) > window_ms:
			gone.append(k)
	for k in gone:
		peers.erase(k)
	return gone


## who -> age in ms, for presence banding.
func age_of(who: String, now_ms: int) -> int:
	if not peers.has(who):
		return -1
	return now_ms - int(peers[who]["seen"])


func to_dict() -> Dictionary:
	return peers.duplicate(true)


# B11: gathering is a pure reduction of the mesh graph, never the figure cache.
const GATHER_HOLD_MS := 2000
const LINK_GRACE_MS := 5000

## Largest complete direct group containing me; lexicographic tie break for
## overlapping cliques. A star is not a room. Input order has no meaning.
static func members(nodes: Array, links: Array, me: String) -> Array:
	var ids: Array = []
	for node in nodes:
		if node is Dictionary and (String(node.get("id", "")) == me or bool(node.get("direct", false))):
			var who: String = String(node.get("id", ""))
			if who != "" and not ids.has(who):
				ids.append(who)
	if not ids.has(me):
		return []
	ids.sort()
	var adj: Dictionary = {}
	for who in ids:
		adj[who] = []
	for edge in links:
		if edge is Array and edge.size() == 2 and adj.has(edge[0]) and adj.has(edge[1]) and edge[0] != edge[1]:
			if not adj[edge[0]].has(edge[1]):
				adj[edge[0]].append(edge[1])
				adj[edge[1]].append(edge[0])
	var candidates: Array = adj[me].duplicate()
	candidates.sort()
	var best: Array = _largest_clique([me], candidates, adj, [me])
	best.sort()
	return best


static func _largest_clique(chosen: Array, candidates: Array, adj: Dictionary, best: Array) -> Array:
	if chosen.size() > best.size():
		best = chosen.duplicate()
	while not candidates.is_empty():
		if chosen.size() + candidates.size() <= best.size():
			break
		var who: String = String(candidates.pop_front())
		var next: Array = []
		for other in candidates:
			if adj[who].has(other):
				next.append(other)
		best = _largest_clique(chosen + [who], next, adj, best)
	return best


## State in, detached state out. Local Clock milliseconds measure durations;
## since_ms marks first continuous evidence (published only after the hold).
## Edges already seen survive one short blink; new relay nodes never enter.
static func gather(nodes: Array, links: Array, me: String, now: int, previous: Dictionary = {}) -> Dictionary:
	var state: Dictionary = previous.duplicate(true)
	if state.is_empty():
		state = {"gathered": false, "who": [], "count": 0, "since_ms": null, "figure": null}
	state["clock_base"] = Clock.BASE
	state["clock_id"] = me
	state["events"] = []
	var edges: Dictionary = state.get("edges", {})
	var rows: Dictionary = state.get("rows", {})
	var current: Dictionary = {}
	for node in nodes:
		if node is Dictionary and (String(node.get("id", "")) == me or bool(node.get("direct", false))):
			current[String(node.id)] = true
			rows[String(node.id)] = node.duplicate(true)
	for edge in links:
		if edge is Array and edge.size() == 2 and current.has(edge[0]) and current.has(edge[1]):
			var ordered: Array = edge.duplicate()
			ordered.sort()
			edges[JSON.stringify(ordered)] = {"pair": ordered, "seen": now}
	var kept: Array = []
	var used: Dictionary = {me: true}
	for key in edges.keys():
		if not current.has(edges[key].pair[0]) or not current.has(edges[key].pair[1]) or now - int(edges[key].seen) >= LINK_GRACE_MS:
			edges.erase(key)
		else:
			kept.append(edges[key].pair)
			for who in edges[key].pair:
				used[who] = true
	for who in rows.keys():
		if not used.has(who):
			rows.erase(who)
	var group: Array = members(rows.values(), kept, me)
	var active: bool = bool(state.get("gathered", false))
	if not active:
		group = members(nodes, links, me)
	if group.size() >= Spine.GATHER_MIN_MEMBERS:
		if not active:
			if state.get("pending", []) != group:
				state["pending"] = group.duplicate()
				state["pending_since"] = now
			if now - int(state.pending_since) >= GATHER_HOLD_MS:
				active = true
				state["since_ms"] = int(state.pending_since)
				state.events.append({"kind": "start", "clock_base": Clock.BASE, "clock_id": me, "since_ms": state.since_ms, "at_ms": now,
					"who": group.duplicate(), "count": group.size(), "figure": others_figure(rows.values(), group, me)})
		if active:
			state["who"] = group.duplicate()
			state["count"] = group.size()
			state["figure"] = others_figure(rows.values(), group, me)
	else:
		state["pending"] = []
		if active:
			state.events.append({"kind": "end", "clock_base": Clock.BASE, "clock_id": me, "since_ms": state.since_ms, "at_ms": now,
				"who": state.who.duplicate(), "count": state.count, "figure": state.get("figure")})
		active = false
		state["since_ms"] = null
		state["who"] = []
		state["count"] = 0
		state["figure"] = null
	if not active:
		state["who"] = group.duplicate()
		state["count"] = group.size()
	state["gathered"] = active
	state["edges"] = edges
	state["rows"] = rows
	return state


## B9's strict majority of OTHER members; unknown figures stay absent.
static func others_figure(nodes: Array, group: Array, me: String) -> Variant:
	var figures: Array = []
	for node in nodes:
		if group.has(node.id) and String(node.id) != me:
			if not (node.get("figure") is int or node.get("figure") is float):
				return null
			if float(node.figure) < 0.0 or float(node.figure) > 63.0 or float(node.figure) != floorf(float(node.figure)):
				return null
			figures.append(int(node.figure))
	if figures.is_empty() or figures.size() != group.size() - 1:
		return null
	var bits: int = 0
	for bit in range(6):
		var open: int = 0
		for figure in figures:
			open += (figure >> bit) & 1
		if open * 2 > figures.size():
			bits |= 1 << bit
	return bits
