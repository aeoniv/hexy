extends SceneTree
const R = preload("res://scripts/logic/mesh/room.gd")
const Spine = preload("res://scripts/logic/floor/spine.gd")
var failures: int = 0

func check(ok: bool, what: String) -> void:
	if not ok:
		failures += 1
	print(("PASS: " if ok else "FAIL: ") + what)

func _initialize() -> void:
	var pair_nodes: Array = [{"id": "a", "me": true}, {"id": "b", "direct": true}]
	var pair_links: Array = [["a", "b"]]
	var pair: Dictionary = R.gather(pair_nodes, pair_links, "a", 0)
	check(not pair.gathered and pair.count == 2, "two direct phones wait through the gather hold")
	pair = R.gather(pair_nodes, pair_links, "a", R.GATHER_HOLD_MS, pair)
	check(not pair.gathered and pair.count == 2 and pair.who == ["a", "b"],
		"two direct phones remain a link after the hold")
	check(Spine.ROOM_MIN_MEMBERS == 2 and Spine.GATHER_MIN_MEMBERS == 3,
		"a pair shares room time while a company gathering needs three phones")
	var alone: Dictionary = R.gather([{"id": "a", "me": true}], [], "a", 0)
	for at in range(1, 5):
		alone = R.gather([{"id": "a", "me": true}], [], "a", at * R.GATHER_HOLD_MS, alone)
	check(not alone.gathered and alone.count == 1, "one phone never gathers")
	var nodes: Array = [{"id": "a", "me": true, "figure": 63},
		{"id": "b", "direct": true, "figure": 3}, {"id": "c", "direct": true, "figure": 1},
		{"id": "d", "direct": false, "figure": 63}]
	var links: Array = [["a", "b"], ["a", "c"], ["b", "c"], ["c", "d"]]
	check(R.members(nodes, links, "a") == ["a", "b", "c"], "relay-only fourth phone is not in the room")
	check(R.members(nodes, [["a", "b"], ["a", "c"]], "a") == ["a", "b"],
		"two spokes without the third edge form a pair, not a three-phone room")
	var reversed: Array = nodes.duplicate(true)
	reversed.reverse()
	var edges: Array = links.duplicate(true)
	edges.reverse()
	check(R.members(reversed, edges, "a") == R.members(nodes, links, "a"), "graph input order changes nothing")
	check(R.others_figure(nodes, ["a", "b", "c"], "a") == 1, "room figure excludes me and requires strictly more than half")
	var unknown: Array = nodes.duplicate(true)
	unknown[1].erase("figure")
	check(R.others_figure(unknown, ["a", "b", "c"], "a") == null, "an unknown member figure stays absent")
	unknown[1]["figure"] = -1
	check(R.others_figure(unknown, ["a", "b", "c"], "a") == null, "mesh's -1 unknown figure never becomes all six open lines")
	var state: Dictionary = R.gather(nodes, links, "a", 0)
	check(not state.gathered and state.count == 3 and state.who == ["a", "b", "c"] and state.events.is_empty(),
		"a room reports its members while waiting for two seconds of evidence")
	var saved: Dictionary = state.duplicate(true)
	state = R.gather(nodes, links, "a", 1999, state)
	check(not state.gathered and saved.pending_since == 0, "hold is strict and reducer does not mutate its input")
	state = R.gather(nodes, links, "a", 2000, state)
	check(state.gathered and state.since_ms == 0 and state.count == 3 and state.events.size() == 1,
		"gathering opens once with members, count and evidence start")
	check(state.get("clock_base") == Clock.BASE and state.get("clock_id") == "a",
		"gathering result names this phone's engine clock")
	check(state.events[0].get("clock_base") == Clock.BASE and state.events[0].get("clock_id") == "a",
		"start record names this phone's engine clock")
	var relayed: Array = nodes.duplicate(true)
	relayed[2]["direct"] = false
	var left: Dictionary = R.gather(relayed, [["a", "b"], ["b", "c"]], "a", 2001, state)
	check(not left.gathered and left.who == ["a", "b"] and left.events.size() == 1
		and left.events[0].kind == "end" and left.events[0].count == 3,
		"a relay-only third member ends the gathering, leaving a pair link")
	check(left.get("clock_base") == Clock.BASE and left.get("clock_id") == "a",
		"relay removal still names this phone's engine clock")
	state = R.gather(nodes, links, "a", 3000, state)
	check(state.events.is_empty(), "steady gathering does not repeat its start")
	var blink: Array = [["b", "c"]]
	state = R.gather(nodes, blink, "a", 7000, state)
	check(state.gathered and state.events.is_empty(), "four-second link blink keeps the same gathering")
	state = R.gather(nodes, links, "a", 7500, state)
	check(state.gathered and state.events.is_empty() and state.since_ms == 0, "recovered link does not restart company or journal")
	state = R.gather(nodes, blink, "a", 12499, state)
	check(state.gathered, "last millisecond of link grace still gathered")
	state = R.gather(nodes, blink, "a", 12500, state)
	check(not state.gathered and state.events.size() == 1 and state.events[0].kind == "end"
		and state.events[0].count == 3 and state.events[0].since_ms == 0, "five seconds without the link ends once with the original record")
	check(state.events.size() == 1 and state.events[0].get("clock_base") == Clock.BASE
		and state.events[0].get("clock_id") == "a", "end record names this phone's engine clock")
	state = R.gather(nodes, blink, "a", 20000, state)
	check(state.events.is_empty(), "ended gathering does not repeat its end")
	state = R.gather(nodes, links, "a", 21000, state)
	state = R.gather(nodes, links, "a", 23000, state)
	check(state.gathered and state.since_ms == 21000 and state.events.size() == 1, "a later gathering has its own start")
	var warming: Dictionary = R.gather(nodes, links, "a", 0)
	warming = R.gather(nodes, blink, "a", 1000, warming)
	warming = R.gather(nodes, links, "a", 2000, warming)
	warming = R.gather(nodes, links, "a", 3000, warming)
	check(not warming.gathered, "grace cannot turn a broken initial hold into a gathering")
	var many: Array = []
	var complete: Array = []
	for i in range(9):
		many.append({"id": str(i), "direct": i != 0, "figure": i})
		for j in range(i):
			complete.append([str(j), str(i)])
	check(R.members(many, complete, "0").size() == 9, "room has no two-, three- or eight-phone cap")
	quit(1 if failures else 0)
