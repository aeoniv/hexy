extends SceneTree
## (b184 a) The 64 sign poses, editable: holding your own version 3 times replaces Havata's
## default for you; rename; the area; the camera (a stand-in skeleton) and the forms read your
## version. Scratch folder only.
const S := preload("res://scripts/logic/body/sign_poses.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
const Forms := preload("res://scripts/logic/q6/forms.gd")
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


## A skeleton: all joints seen, a shape set by `k` (a test pose unlike any other).
func skel(k: float) -> PackedFloat32Array:
	var n := PackedFloat32Array()
	for i in range(33):
		var x: float = 0.5 + 0.1 * sin(float(i) * 1.3 + k)
		var y: float = 0.2 + float(i) / 50.0 + 0.05 * cos(float(i) * 0.7 + k * 2.0)
		n.append_array([x, y, 0.0, 1.0])
	# shoulders and hips fixed so the scale stays put
	for p in [[11, 0.45, 0.4], [12, 0.55, 0.4], [23, 0.46, 0.7], [24, 0.54, 0.7]]:
		n[int(p[0]) * 4] = float(p[1])
		n[int(p[0]) * 4 + 1] = float(p[2])
	return n


func _initialize() -> void:
	var dir: String = Scratch.make("signs")
	var path: String = dir.path_join("sign_poses.json")
	var st = S.new(path)
	check(st.card(12).own == false and st.card(0).area == "feet" and st.card(0b001000).area == "chest", "64 defaults, an area each")
	var mine: PackedFloat32Array = skel(3.0)
	var before: int = st.read(mine)
	st.hold(12, mine)
	st.hold(12, skel(3.01))
	check(not st.card(12).own and st.card(12).holds == 2, "two holds: not yet")
	st.hold(12, skel(2.99))
	check(st.card(12).own and st.read(mine) == 12, "the third hold replaces the default: the camera reads your sign 12 (Havata read %d)" % before)
	st.rename(12, "crane")
	check(st.set_area(12, "knees") and not st.set_area(12, "tail"), "the area, from the six")
	var st2 = S.new(path)
	check(st2.card(12).name == "crane" and st2.card(12).area == "knees" and st2.read(mine) == 12, "kept on the phone")
	st2.reset(12)
	check(not st2.card(12).own, "reset back to Havata's")

	# through the game: chat and the camera
	var m := FakeModel.new()
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.now_of = func() -> int: return 1000
	var cam: Array = [skel(5.0)]
	g.pose_of = func() -> PackedFloat32Array: return cam[0]
	check(g.typed("sign 40 teach") and g.teach_sign == 40, "sign N teach")
	for round in range(3):
		for i in range(30):
			g._teach_step(0.1)
		cam[0] = skel(9.0)
		for i in range(3):
			g._teach_step(0.1)
		cam[0] = skel(5.0 + 0.002 * round)
	check(g.teach_sign == -1 and g.signs.card(40).own, "3 holds in the camera save your sign 40: " + String(m._said[-1].text))
	g.typed("sign 40 name tiger")
	check(String(m._said[-1].text).begins_with("tiger") and g.typed("sign 40 area arms") and String(m._said[-1].text).contains("arms"), "rename and area by chat")
	check(g.typed("sign 40 área knees") and String(m._said[-1].text).contains("knees"), "(b190) the keyboard's \"área\" is read as area")
	cam[0] = skel(5.0)
	check(g.sign_now() == 40, "the camera reads your version")
	var q: Dictionary = Forms.quest_of([40], 40, 40, "mine")
	Forms.step(q, g.sign_now(), 5.0)
	check(Forms.done(q), "a body form is checked against your version")
	g.free()
	m.free()
	DirAccess.remove_absolute(path)
	for f in ["moves.jsonl", "goal.json", "forms.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
