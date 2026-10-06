extends SceneTree
## OWN TEST (ws3): mesh.gd room_offsets(ids), the room clock's reading of each
## phone in order, as ShotGate.own_quality reads it: {} for a phone the clock
## holds none of, nothing while the mesh is not started.

const MeshScript = preload("res://scripts/logic/mesh/mesh.gd")
const ShotGate = preload("res://scripts/logic/mesh/shot_gate.gd")

var failed: bool = false


## The Wmn's one reader room_offsets goes through: clock_for(id).
class Clocks:
	extends Node
	var held: Dictionary = {}

	func clock_for(id: String) -> Dictionary:
		return (held.get(id, {}) as Dictionary).duplicate()


func _initialize() -> void:
	var m = MeshScript.new()
	check(m.room_offsets(["p1", "p2"]) == [{}, {}], "not started: no reading for anyone")
	var w := Clocks.new()
	w.held = {"p1": {"ready": true, "offset_ms": 12, "spread_ms": 1, "age_ms": 2000}}
	m.wmn = w
	m.started = true
	var got: Array = m.room_offsets(["p1", "p2"])
	check(got == [w.held["p1"], {}], "each id's reading in order, {} for one not held (%s)" % str(got))
	check(m.room_offsets([]) == [], "no ids: no readings")
	check(ShotGate.own_quality(true, got) == {"ok": false}, "one reading missing: own_quality holds no clock")
	check(ShotGate.own_quality(true, m.room_offsets(["p1"])) == {"ok": true, "jitter_ms": 1.0, "age_ms": 2000.0}, "the readings are what own_quality reads")
	m.wmn = null
	m.started = false
	w.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
