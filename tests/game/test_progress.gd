extends SceneTree
## (game steps 6-9) The journal of moves, XP and levels, the friend shared quest over a
## (stand-in) direct link, and the best-self goal. Scratch folders only, never the real profile.
const P := preload("res://scripts/logic/q6/progress.gd")
const KW := preload("res://scripts/logic/q6/king_wen.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1


class FakeModel extends Object:
	signal chat_changed()
	var _said: Array = []
	var _drop_serial: int = 0
	var tick: Dictionary = {}
	func _append_drop(d: Dictionary, _now: int) -> void:
		_drop_serial += 1
		d["id"] = "said:%d" % _drop_serial
		_said.append(d)


## Two of these joined: send_wallet hands the message to the other's wallet_heard.
class FakeMesh extends Object:
	signal wallet_heard(id: String, msg: Dictionary)
	var id: String = ""
	var other: FakeMesh = null
	var sent: Array = []
	func my_id() -> String: return id
	func send_wallet(to: String, msg: Dictionary) -> bool:
		if other == null or to != other.id:
			return false
		sent.append(msg)
		other.wallet_heard.emit(id, msg.duplicate(true))
		return true


func _clean(dir: String) -> void:
	for f in ["moves.jsonl", "forms.json", "goal.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


func _game(dir: String, m: FakeModel) -> Node:
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.now_of = func() -> int: return 1000
	g.clock_of = func() -> int: return 4 * 3600
	g.has_motion = func() -> bool: return true
	g.accel_of = func() -> Vector3: return Vector3.ZERO
	return g


func _initialize() -> void:
	# --- pure
	check(P.xp_of({"kind": "quest", "result": "done", "sensed": true, "lens": "body"}) == 10 and
		P.xp_of({"kind": "quest", "result": "done", "sensed": true, "lens": "place"}) == 20 and
		P.xp_of({"kind": "quest", "result": "done", "sensed": true, "lens": "person"}) == 25 and
		P.xp_of({"kind": "quest", "result": "done", "sensed": true, "lens": "form"}) == 30 and
		P.xp_of({"kind": "quest", "result": "skip", "sensed": false, "lens": "form"}) == 0 and
		P.xp_of({"kind": "quest", "result": "done", "sensed": false, "lens": "form"}) == 0, "xp: body/rest 10, place 20, person 25, form 30, skip or unsensed 0")
	check(P.level(0) == 0 and P.level(49) == 0 and P.level(50) == 1 and P.level(800) == 5, "levels from xp")
	check(P.growth(160, 1) == 2 and P.growth(0, 3) == 3, "growth = the higher of the xp level and steady days")
	check(P.goal_line(0b000101, 0b100111) == 1 and P.goal_line(9, 9) == -1 and P.goal_distance(0b000101, 0b100111) == 2, "goal: lowest differing line, Hamming distance")
	check(P.parse_goal("11") == KW.bits_of(11) and P.parse_goal(KW.name(KW.bits_of(11))) == KW.bits_of(11) and P.parse_goal("zzz") == -1 and P.parse_goal("65") == -1, "goal from a number or a name")
	var bq: Dictionary = P.bond_quest(0b000001, "Ana")
	check(bq.bond == "walk" and P.bond_quest(0b000100, "Ana").bond == "mirror" and P.bond_quest(0b010000, "Ana").bond == "meet" and P.bond_quest(0, "Ana").bond == "meet", "bond quest by the lowest changing line")

	# --- journal, xp, goal through the game
	var dir: String = Scratch.make("progress")
	check(dir != "" and Scratch.outside_user_folder(dir), "scratch folder outside the user folder")
	var m := FakeModel.new()
	var g: Node = _game(dir, m)
	m.tick = {"rhythm": {"hex": 0b000101}}
	check(g.typed("path") and String(m._said[-1].text).contains("empty"), "path with no moves: says so")
	for i in range(5):
		g.give_quest(0b000101)
		g._quest_end("done", true)
	check(g.xp_now() == 5 * int(P.XP[String(g.moves.rows("quest")[0].lens)]), "xp summed from sensed quests: %d" % g.xp_now())
	g.give_quest(0b000101)
	g._quest_end("skip", false)
	check(g.typed("journal") and (m._said[-1].sub as Array).size() == 6 and String(m._said[-1].sub[0]).ends_with("skipped") and String(m._said[-1].sub[1]).ends_with("done"), "journal: newest first, done/skipped: " + String(m._said[-1].sub[0]))
	check(g.typed("today") and String(m._said[-1].text).contains("quests done") and String(m._said[-1].text).contains("1 skipped"), "today: " + String(m._said[-1].text))
	# a level-up line
	var said_n: int = m._said.size()
	var before: int = P.level(g.xp_now())
	var ups: int = 0
	for i in range(10):
		g.quest = {"lens": "form", "text": "f", "hex": 5}
		g._quest_end("done", true)
	for d in m._said.slice(said_n):
		if String(d.text).begins_with("Level "):
			ups += 1
	check(ups == P.level(g.xp_now()) - before and ups >= 1, "one chat line per level-up (%d)" % ups)
	check(g.growth_phase(0) == P.level(g.xp_now()), "the shown growth follows the xp level")
	# goal
	check(g.typed("goal") and String(m._said[-1].text).contains("No goal"), "goal with none: how to pick")
	g.typed("goal %d" % KW.number(0b100111))
	check(g.goal == 0b100111 and (m._said[-1].sub as Array).any(func(t): return String(t).begins_with("2 lines from your goal")), "goal set by number; 2 lines away")
	g.typed("quest")
	check(int(g.quest.line) == 1 and (m._said[-1].sub as Array).any(func(t): return String(t).contains("lines from your goal")), "the quest steps along the shortest path to the goal")
	g.chip(g.quest_drop, "Skip")
	var g2: Node = _game(dir, FakeModel.new())
	check(g2.goal == 0b100111, "the goal is kept on the phone")
	g2.free()
	g.typed("goal cast")
	for i in range(6):
		g.shake(30.0, 100 + i)
	check(g.goal >= 0 and String(m._said[-1].text).begins_with("Your goal"), "goal cast: the cast picks the goal")
	g.free()
	m.free()
	_clean(dir)

	# --- the friend shared quest, both phones
	var da: String = Scratch.make("bond-a")
	var db: String = Scratch.make("bond-b")
	var ma := FakeModel.new()
	var mb := FakeModel.new()
	var a: Node = _game(da, ma)
	var b: Node = _game(db, mb)
	var xa := FakeMesh.new()
	var xb := FakeMesh.new()
	xa.id = "aaa"
	xb.id = "bbb"
	xa.other = xb
	xb.other = xa
	a.mesh_of = func() -> Object: return xa
	b.mesh_of = func() -> Object: return xb
	ma.tick = {"rhythm": {"hex": 0b000101}, "peers": [{"id": "bbb", "name": "B", "direct": true, "linked": true}]}
	mb.tick = {"rhythm": {"hex": 0b000001}, "peers": [{"id": "aaa", "name": "A", "direct": true, "linked": true}]}
	b._process(0.016)  # binds b's mesh
	a._process(0.016)
	check(a.quest.get("lens") == "bond" and b.quest.get("lens") == "bond" and a.quest.bond == b.quest.bond and a.quest.pair == b.quest.pair, "both phones offer the same shared quest (%s)" % str(a.quest.get("bond")))
	check(a.quest.bond == "mirror", "the bond 000101 XOR 000001 = line 3: mirror a pose")
	a._sense["peer_near"] = true
	a._sense["moving_s"] = 20.0
	a.chip(a.quest_drop, "Done")
	check(not a.quest.is_empty() and bool(a.quest.mine_done), "one phone done: waits for the other")
	b._sense["peer_near"] = true
	b._sense["moving_s"] = 20.0
	b.chip(b.quest_drop, "Done")
	check(a.quest.is_empty() and b.quest.is_empty() and a.xp_now() == 25 and b.xp_now() == 25, "confirmed on both phones: +25 XP each (%d, %d)" % [a.xp_now(), b.xp_now()])
	a.free(); b.free(); xa.free(); xb.free(); ma.free(); mb.free()
	_clean(da)
	_clean(db)
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
