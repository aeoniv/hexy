extends SceneTree
## (game step 3) Body forms: the six lines are Havata's six joints, feet to hands; a form is a
## short Q6 path of poses toward the cast's next hexagram; the camera checks each pose held;
## a user's own form of learned poses is saved, named and played.
const F := preload("res://scripts/logic/q6/forms.gd")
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


var now: int = 1000
var sign: int = -1


func one_step(path: Array) -> bool:
	for i in range(1, path.size()):
		if F.Q6Graph.distance(int(path[i - 1]), int(path[i])) != 1:
			return false
	return true


func _initialize() -> void:
	var p: Array[int] = F.form(0b000000, 0b000111)
	check(p == [0, 1, 3, 7], "a form walks one joint at a time, feet first: %s" % str(p))
	var far: Array[int] = F.form(0, 63)
	check(far.size() == F.MAX_POSES and one_step(far), "six lines apart: capped at %d poses" % F.MAX_POSES)
	var near: Array[int] = F.form(5, 4)
	check(near.size() >= F.MIN_POSES and near[0] == 5 and near[-1] == 4 and one_step(near), "one line apart: a detour keeps 3+ poses, still one step each: %s" % str(near))
	var same: Array[int] = F.form(9, 9)
	check(same.size() == 3 and same[0] == 9 and same[-1] == 9 and one_step(same), "no change: out and back")
	check(F.cue(0, 2) == "Straighten your knees." and F.cue(63, 61) == "Bend your knees.", "the cue names the joint: %s" % F.cue(0, 2))
	var q: Dictionary = F.quest(0, 7)
	check(q.lens == "form" and q.check == "pose" and (q.poses as Array).size() == 4 and String(q.text).contains("Hold each pose"), "the form quest: " + String(q.text))
	F.step(q, 0, 1.0)
	check(int(q.at) == 0, "held too short: not yet")
	F.step(q, 0, 2.1)
	check(int(q.at) == 1 and F.next_cue(q).begins_with("Pose 2 of 4: Rise onto your toes"), "held 2 s: the next pose cued: " + F.next_cue(q))
	F.step(q, 5, 9.0)
	check(int(q.at) == 1, "the wrong pose does not count")
	var named: Dictionary = F.from_names(["Tree", " arms up "], {"tree": 12, "arms up": 40})
	check(bool(named.ok) and named.poses == [12, 40], "an own form from learned pose names")
	check(not bool(F.from_names(["tree", "fly"], {"tree": 12}).ok), "an unknown pose name is refused")

	# end to end in the game
	var dir: String = Scratch.make("forms")
	check(dir != "", "scratch folder outside the real profile")
	var m := FakeModel.new()
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.now_of = func() -> int: return now
	g.accel_of = func() -> Vector3: return Vector3.ZERO
	g.sign_of = func() -> int: return sign
	g.learned_of = func() -> Dictionary: return {"tree": 12, "arms up": 40}
	m.tick = {"rhythm": {"hex": 0}}
	g.last_cast = {"bits": 0, "relating": 7, "moving": 7}
	check(g.typed("form") and String(g.quest.check) == "pose" and g.quest.poses == [0, 1, 3, 7], "typed form: a walk from your hexagram toward the cast's next")
	for target in [0, 1, 3, 7]:
		sign = target
		for i in range(30):
			now += 100
			g._process(0.1)
	check(g.quest.is_empty() and String(g.moves.rows("quest")[-1].lens) == "form" and bool(g.moves.rows("quest")[-1].sensed), "four poses held: the form is done, sensed by the camera")
	check(g.typed("my form morning: tree, arms up") and g.forms.all().has("morning"), "an own form saved and named")
	check(g.typed("form morning") and g.quest.poses == [12, 40] and String(g.quest.name) == "morning", "an own form played by its name")
	g.chip(g.quest_drop, "Skip")
	check(g.quest.is_empty(), "skip closes it")
	for f in ["moves.jsonl", "forms.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	g.free()
	m.free()
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
