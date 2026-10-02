extends SceneTree
## OWN TEST (s7 fix 5): what remote peers can make the mesh hold is bounded.
## Packets are handed to the facade directly (no socket):
##   - an offer from a peer that is not linked is not taken (nor acknowledged);
##   - at most MAX_OPEN_OFFERS wait, and at most MAX_OPEN_BYTES of records;
##   - an answered offer drops its record; finished exchanges past MAX_EVENTS
##     are pruned while open ones stay;
##   - a received skill with channels outside {1, 6, 7}, a need/line mismatch
##     or a line outside 1..6 is refused by share_keep's validation.

const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const LanMeshScript = preload("res://scripts/logic/mesh/lan_mesh.gd")
const ActionsScript = preload("res://scripts/integration/actions.gd")

var failed: bool = false


func _initialize() -> void:
	var m = MeshScript.new()
	m.lan = LanMeshScript.new()
	m.started = true
	m._on_found("p1", "peer one")
	m._on_event("p1", {"k6": "offer", "to": "", "tid": "t0", "item": "x", "record": {"a": 1}})
	check(m.events().is_empty(), "an offer from an unlinked peer is not taken")
	(m._peers["p1"] as Dictionary).linked = true
	for i in range(12):
		m._on_event("p1", {"k6": "offer", "to": "", "tid": "t%d" % (i + 1), "item": "x", "record": {"a": i}})
	check(m.events().size() == MeshScript.MAX_OPEN_OFFERS, "at most %d offers wait (%d)" % [MeshScript.MAX_OPEN_OFFERS, m.events().size()])
	for e in m.events():
		m.answer(String(e.id), "refused")
	check(m._open_bytes() == 0 and not (m._incoming["t1"] as Dictionary).has("record"), "answered offers drop their records")
	var big: Dictionary = {"blob": "x".repeat(60000)}
	var taken: int = 0
	for i in range(8):
		var before: int = m._open_offers()
		m._on_event("p1", {"k6": "offer", "to": "", "tid": "b%d" % i, "item": "big", "record": big})
		if m._open_offers() > before:
			taken += 1
	check(taken == 4 and m._open_bytes() <= MeshScript.MAX_OPEN_BYTES, "records held stay under %d bytes (%d taken)" % [MeshScript.MAX_OPEN_BYTES, taken])
	for i in range(40):
		m._incoming["f%d" % i] = {"id": "f%d" % i, "from": "p1", "from_name": "x", "item": "x", "state": "kept", "dir": "in"}
		m._order.append("f%d" % i)
	m._prune()
	var open: int = 0
	for e in m.events():
		if e.state == "offered":
			open += 1
	check(m._order.size() <= MeshScript.MAX_EVENTS + 4 and open == 4, "finished exchanges pruned, open ones kept (%d events)" % m._order.size())
	m.stop()

	var good: Dictionary = {"senses": ["body"], "channels": 6, "line": 1, "need": "body", "steps": 2}
	check(ActionsScript._invalid_skill(good) == "", "a body skill of 6 channels is valid")
	var c5: Dictionary = good.duplicate()
	c5.channels = 5
	check(ActionsScript._invalid_skill(c5) != "", "channels 5: refused")
	var mism: Dictionary = good.duplicate()
	mism.line = 3
	check(ActionsScript._invalid_skill(mism) != "", "need body on line 3: refused")
	var l9: Dictionary = good.duplicate()
	l9.line = 9
	check(ActionsScript._invalid_skill(l9) != "", "line 9: refused")
	var odd: Dictionary = good.duplicate()
	odd.senses = ["body", "laser"]
	check(ActionsScript._invalid_skill(odd) != "", "an unknown sense: refused")
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
