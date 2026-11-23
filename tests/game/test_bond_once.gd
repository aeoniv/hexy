extends SceneTree
## (b190, b189 A22: "Meet hexy-65d8 ... Done, and I felt it. +25 XP." every few seconds) a bond
## quest with a peer is offered and paid once a day, and never finishes in the tick it starts.
const Game := preload("res://scripts/integration/hexy_game.gd")
const Moves := preload("res://scripts/logic/journal/moves.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class FakeModel extends Object:
	signal chat_changed()
	var _said: Array = []
	var _drop_serial: int = 0
	var tick: Dictionary = {}
	func _append_drop(d: Dictionary, _now: int) -> void:
		_drop_serial += 1
		d["id"] = "said:%d" % _drop_serial
		_said.append(d)


class FakeMesh extends Object:
	signal wallet_heard(peer: String, msg: Dictionary)
	var sent: Array = []
	func my_id() -> String:
		return "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	func send_wallet(to: String, msg: Dictionary) -> bool:
		sent.append([to, msg])
		return true


var now: int = 100000


func _initialize() -> void:
	var dir: String = Scratch.make("bond_once")
	var m := FakeModel.new()
	var peer: String = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	m.tick = {"rhythm": {"hex": 5}, "peers": [{"id": peer, "name": "River", "direct": true, "linked": true}]}
	var mesh := FakeMesh.new()
	var g: Node = Game.new()
	g.moves = Moves.new(dir.path_join("moves.jsonl"))
	g.bond_paid_path = dir.path_join("bond_paid.json")
	g.bind(m)
	g.mesh_of = func() -> Object: return mesh
	g.now_of = func() -> int: return now
	g.accel_of = func() -> Vector3: return Vector3(0, 9.81, 0)
	g.has_motion = func() -> bool: return true
	var xp_lines: Callable = func() -> int: return m._said.filter(func(d): return String(d.text).contains("XP")).size()
	g.bond_hear(peer, {"m": Game.BOND_M, "hex": 5})
	check(String(g.quest.get("lens", "")) == "bond", "a near peer's hexagram offers the bond quest")
	g._process(0.0)
	check(not bool(g.quest.get("mine_done", false)), "the step does not finish in the tick it starts")
	now += 50
	g._process(0.05)
	g.bond_hear(peer, {"m": Game.BOND_DONE_M, "pair": String(g.quest.get("pair", ""))})
	check(g.quest.is_empty() and xp_lines.call() == 1, "both phones done: the quest pays once (%d)" % xp_lines.call())
	for i in range(5):
		now += 6000
		g.bond_hear(peer, {"m": Game.BOND_M, "hex": 5})
		g._process(0.05)
	check(g.quest.is_empty() and xp_lines.call() == 1, "the same peer the same day: no new bond quest, no more XP (%d)" % xp_lines.call())
	# (b191) a restart the same day: the paid record is read back, no new quest
	var g2: Node = Game.new()
	g2.moves = Moves.new(dir.path_join("moves.jsonl"))
	g2.bond_paid_path = dir.path_join("bond_paid.json")
	g2.bind(m)
	g2.mesh_of = func() -> Object: return mesh
	g2.now_of = func() -> int: return now
	g2.accel_of = func() -> Vector3: return Vector3(0, 9.81, 0)
	g2.has_motion = func() -> bool: return true
	g2.bond_hear(peer, {"m": Game.BOND_M, "hex": 5})
	check(g2.quest.is_empty(), "after a restart the same day: no new bond quest for the paid peer")
	g2.free()
	g.free()
	quit(1 if failed else 0)
