extends SceneTree
## (game step 4) The meridian clock: the twelve sovereign hexagrams = the twelve double-hours =
## the twelve meridians; your hexagram's lines that differ from the hour's tune the quest; the
## words stay supportive, never diagnostic.
const M := preload("res://scripts/logic/q6/meridian.gd")
const Q := preload("res://scripts/logic/q6/quest.gd")
const Game := preload("res://scripts/integration/hexy_game.gd")
const Scratch := preload("res://tests/support/scratch.gd")
var failures: int = 0
var checks: int = 0
var secs: int = 4 * 3600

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


func _initialize() -> void:
	var want: Dictionary = {23: "Gallbladder", 0: "Gallbladder", 1: "Liver", 3: "Lung", 5: "Large Intestine", 7: "Stomach",
		9: "Spleen", 11: "Heart", 13: "Small Intestine", 15: "Bladder", 17: "Kidney", 19: "Pericardium", 21: "Triple Burner", 22: "Triple Burner"}
	var ok: bool = true
	for h in want:
		ok = ok and String(M.now(int(h) * 3600 + 1800).meridian) == String(want[h])
	check(ok, "the standard organ clock, two hours each from Gallbladder 23-1")
	var lung: Dictionary = M.now(4 * 3600)
	check(int(lung.sovereign) == 0b000111 and int(lung.number) == 11 and int(lung.from) == 3 and int(lung.to) == 5, "Lung 3-5 holds the sovereign 11 (three yang from the bottom)")
	check(int(M.now(10 * 3600).sovereign) == 63 and int(M.now(12 * 3600).sovereign) == 62 and int(M.now(23 * 3600).sovereign) == 1, "Spleen 9-11 = 1 Force, Heart 11-13 = 44 Coupling, Gallbladder 23-1 = 24 Returning")
	check(M.differs(0b000111, 4 * 3600).is_empty() and M.focus_line(0b000111, 4 * 3600) == -1, "matching the hour: no line to tend")
	check(M.differs(0b000101, 4 * 3600) == [1] and M.focus_line(0b100101, 4 * 3600) == 1, "the lowest differing line tunes the quest")
	var ls: Array[String] = M.lines(0b000101, 4 * 3600)
	check(ls[0].contains("Lung") and ls[0].contains("slow breath") and ls[2].contains("knees") and ls[-1].contains("not medical advice"), "plain words: " + " | ".join(ls))
	var bad: bool = false
	for l in M.PRACTICE + M.lines(5, 0) + M.lines(9, 50000):
		for w in ["disease", "illness", "cure", "treat", "diagnos", "symptom", "heal"]:
			bad = bad or String(l).to_lower().contains(w)
	check(not bad, "no medical claim in any line")
	var q: Dictionary = Q.pick_line(0b000101, 1)
	check(q.lens == "place" and int(q.line) == 1 and int(q.to) == 0b000111, "knees: a place to walk to, one step toward the hour")
	check(Q.pick_line(0, 0).text == Q.AREA_MOVES[0] and Q.pick_line(0, 5).lens == "rest" and Q.pick_line(0, 4).lens == "body", "feet: a move for the feet; head: a rest; arms with no one near: the body")

	var dir: String = Scratch.make("meridian")
	var m := FakeModel.new()
	var g: Node = Game.new()
	g.set_journal_dir(dir)
	g.bind(m)
	g.clock_of = func() -> int: return secs
	g.now_of = func() -> int: return 1000
	m.tick = {"rhythm": {"hex": 0b000101}}
	check(g.typed("meridian") and String(m._said[-1].text).contains("Lung meridian") and (m._said[-1].sub as Array).any(func(t): return String(t).contains("knees")), "typed meridian: the hour, the meridian and your body level in chat")
	check(g.typed("quest") and int(g.quest.line) == 1 and String(m._said[-1].sub[0]).contains("Lung meridian"), "the quest is tuned by the hour: " + String(m._said[-1].text))
	g.chip(g.quest_drop, "Skip")
	DirAccess.remove_absolute(dir.path_join("moves.jsonl"))
	DirAccess.remove_absolute(dir)
	g.free()
	m.free()
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
