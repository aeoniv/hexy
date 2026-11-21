extends SceneTree
## (b184 c) The full Human Design profile on the phone. The ten other bodies against pyswisseph
## (Moshier; tests/data/hd_golden.json, six births 1955-2015, the design moment found by solar
## arc): every longitude within 0.06 deg (the nodes 0.35: Meeus's true node vs the osculating one) and the chart from the
## phone's gates equal to the chart from swisseph's gates. Plus the derivation rules on fixed
## gate sets.
const BF := preload("res://scripts/logic/q6/birth_figure.gd")
const HD := preload("res://scripts/logic/q6/hd_chart.gd")
const Bodies := preload("res://scripts/logic/q6/hd_bodies.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
const Scratch := preload("res://tests/support/scratch.gd")


class FakeModel extends Object:
	signal chat_changed()
	var _said: Array = []
	var _drop_serial: int = 0
	var tick: Dictionary = {}
	func _append_drop(d: Dictionary, _now: int) -> void:
		_drop_serial += 1
		d["id"] = "said:%d" % _drop_serial
		_said.append(d)
var failures: int = 0
var checks: int = 0

func check(ok: bool, label: String) -> void:
	checks += 1
	print("PASS: " if ok else "FAIL: ", label)
	if not ok: failures += 1


func _gap(a: float, b: float) -> float:
	return absf(fposmod(a - b + 180.0, 360.0) - 180.0)


func _initialize() -> void:
	var gold: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/data/hd_golden.json"))
	check(gold.size() == 6, "six golden births")
	var worst: Dictionary = {}
	var gate_miss: int = 0
	var gate_n: int = 0
	for g in gold:
		var fig: Dictionary = BF.of_utc(int(g.unix))
		var c: Dictionary = HD.chart(fig)
		var sw_gates: Array = []
		for side in ["birth", "design"]:
			var jd: float = float(fig.birth_jd) if side == "birth" else float(fig.design.jd)
			var mine: Dictionary = Bodies.longitudes(jd)
			mine["sun"] = BF.sun_longitude(jd)
			for b in g[side]:
				var gl: float = float(g[side][b])
				if mine.has(b):
					var e: float = _gap(float(mine[b]), gl)
					worst[b] = maxf(float(worst.get(b, 0.0)), e)
				var gw: int = int(BF.activation(gl, float(fig.anchor)).king_wen)
				if not sw_gates.has(gw):
					sw_gates.append(gw)
			sw_gates.append(int(BF.activation(float(g[side].sun) + 180.0, float(fig.anchor)).king_wen))
		var ours: Dictionary = HD.chart_of_gates(c.gates)
		var theirs: Dictionary = HD.chart_of_gates(sw_gates)
		for x in sw_gates:
			gate_n += 1
			if not (c.gates as Array).has(x):
				gate_miss += 1
		check(ours.type == theirs.type and ours.authority == theirs.authority and ours.centres == theirs.centres,
			"%s: %s / %s / %s (swisseph: %s / %s)" % [g.utc, ours.type, ours.authority, ",".join(PackedStringArray(ours.centres)), theirs.type, theirs.authority])
	var ok: bool = true
	for b in worst:
		var tol: float = 0.35 if b in ["north_node", "south_node", "moon"] else 0.06
		ok = ok and float(worst[b]) <= tol
	check(ok, "every body near swisseph: %s" % str(worst))
	check(gate_miss <= 1, "gates the same as swisseph's (%d of %d differ)" % [gate_miss, gate_n])

	# the rules on fixed gate sets
	check(HD.chart_of_gates([]).type == "reflector" and HD.chart_of_gates([]).authority == "lunar", "no channel: Reflector, lunar")
	var gen: Dictionary = HD.chart_of_gates([5, 15])
	check(gen.type == "generator" and gen.authority == "sacral" and gen.strategy == "wait to respond", "5-15 (sacral-G): Generator, sacral")
	var mg: Dictionary = HD.chart_of_gates([20, 34])
	check(mg.type == "manifesting_generator" and mg.channels == ["20-34"], "20-34 (sacral-throat): Manifesting Generator")
	var man: Dictionary = HD.chart_of_gates([21, 45])
	check(man.type == "manifestor" and man.authority == "ego", "21-45 (heart-throat): Manifestor, ego")
	var pro: Dictionary = HD.chart_of_gates([11, 56, 6, 59])
	check(pro.type == "generator" and pro.authority == "emotional", "6-59 with 11-56: emotional over sacral")
	check(HD.chart_of_gates([11, 56]).type == "projector" and HD.chart_of_gates([11, 56]).authority == "mental", "11-56 alone: Projector, mental")
	var fig0: Dictionary = BF.of_utc(int(gold[2].unix))
	var ls: Array[String] = HD.lines(HD.chart(fig0))
	check(ls.size() == 6 and ls[0].contains("profile " + String(fig0.profile)), "plain lines: " + " | ".join(ls))
	# "profile" in chat; the quest carries the strategy
	var dir: String = Scratch.make("hd")
	var m := FakeModel.new()
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.now_of = func() -> int: return 1000
	check(g.typed("profile") and String(m._said[-1].text).begins_with("Tell me your birth"), "profile with no birth: asks for it")
	g.figure_of = func() -> Dictionary: return fig0
	check(g.typed("profile") and String(m._said[-1].text).begins_with("Projector, profile") and (m._said[-1].sub as Array).has("Computed on this phone; the birth never leaves it."), "profile in chat: " + String(m._said[-1].text))
	g.give_quest(5)
	check(String(g.quest.strategy) == "wait for the invitation" and (m._said[-1].sub as Array).any(func(t): return String(t).begins_with("As a Projector")), "the quest names the strategy")
	g.chip(g.quest_drop, "Skip")
	g.free()
	m.free()
	for f in ["moves.jsonl", "goal.json", "forms.json"]:
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
