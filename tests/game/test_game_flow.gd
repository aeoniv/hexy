extends SceneTree
## (game steps 1, 2, 5) The game end to end with stand-ins: a tap on Hexy opens the coil,
## six shakes on the accelerometer land six lines in the coil and the chat, the result is
## said, a quest is given and checked by motion, a typed "explore" walks to a place.
## The journal is written in a scratch folder, never the real profile.
const Game := preload("res://scripts/integration/hexy_game.gd")
const Moves := preload("res://scripts/logic/journal/moves.gd")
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


class FakeLung extends Object:
	var brain_glow: float = 0.42
	var landed: Array = []
	var open: bool = false
	func cast_begin() -> void:
		open = true
		landed = []
	func cast_land(i: int, v: int) -> void:
		landed.append([i, v])


class FakeStage extends Object:
	signal hexy_cast_tap(res: Dictionary)
	var lung: Object = null


class FakeSenses extends Object:
	var steps: Array[int] = []
	func step_instants_since(ms: int) -> Array[int]:
		return steps.filter(func(t): return t >= ms)


class FakeRing extends Object:
	signal rhythm_dip(n: Dictionary)
	var senses: Object = FakeSenses.new()
	var explore_goal: Dictionary = {}


var now: int = 1000
var accel: Vector3 = Vector3(0, 9.81, 0)


func frame(g: Node, a: Vector3, ms: int = 20) -> void:
	accel = a
	now += ms
	g._process(float(ms) / 1000.0)


## (b190, owner: cast by tapping Hexy) one tap on Hexy while the coil is up.
func tap_hexy(g: Node, st: Object, gap_ms: int) -> void:
	now += gap_ms
	st.hexy_cast_tap.emit({"mode": "casting", "line": 1})


func shake_once(g: Node, peak: float) -> void:
	frame(g, Vector3(0, peak, 0))
	frame(g, Vector3(0, peak * 0.8, 0))
	for i in range(10):
		frame(g, Vector3(0, 9.81, 0))


func texts(m: FakeModel) -> Array:
	return m._said.map(func(d): return String(d.text))


func _initialize() -> void:
	var dir: String = Scratch.make("game_flow")
	check(dir != "", "scratch folder outside the real profile")
	var m := FakeModel.new()
	var lung := FakeLung.new()
	var st := FakeStage.new()
	st.lung = lung
	var ring := FakeRing.new()
	var g: Node = Game.new()
	g.moves = Moves.new(dir.path_join("moves.jsonl"))
	g.bind(m)
	g.ring_of = func() -> Object: return ring
	g.stage_of = func() -> Object: return st
	g.accel_of = func() -> Vector3: return accel
	g.now_of = func() -> int: return now
	g.has_motion = func() -> bool: return true
	check(m.get_meta("hexy_game") == g, "the game is bound to the model the chat reaches")
	frame(g, accel)
	# start: a tap on Hexy
	st.hexy_cast_tap.emit({"mode": "casting", "line": 0})
	check(g.casting() and String(g.session.source) == "tap" and g.session.throws.size() == 1
		and texts(m).any(func(t): return String(t).begins_with("Tap Hexy once for each line")), "the first tap on Hexy starts the cast and throws the first line")
	shake_once(g, 25.0)
	check(g.session.throws.size() == 1, "a shake throws nothing: casting is by taps")
	for i in range(5):
		tap_hexy(g, st, 300 + i * 90)
	check(not g.casting() and g.session.throws.size() == 6 and lung.landed.size() == 6, "six taps land six lines in the coil")
	check(not texts(m).any(func(t): return String(t).contains("Shake the phone")), "no shake prompt")
	var cause_lines: Array = texts(m).filter(func(t): return String(t).begins_with("Line "))
	check(cause_lines.size() == 6 and String(cause_lines[0]).contains("brain 0.42") and String(cause_lines[0]).contains("tap after") and String(cause_lines[0]).contains("coins"), "each line's cause in chat: " + String(cause_lines[0]))
	var r: Dictionary = g.session.result()
	var res_drop: Dictionary = m._said.filter(func(d): return String(d.text).begins_with("%d %s" % [int(r.number), r.name]))[0]
	check(not res_drop.is_empty() and (res_drop.sub as Array)[0] == String(r.reading) and res_drop.buttons == ["Explore"], "the result: names, numbers, moving lines, reading")
	check(String(m._said[-1].text).begins_with("Next step: ") and m._said[-1].buttons == ["Done", "Skip"], "a quest follows the cast with Done / Skip")
	var q: Dictionary = g.quest.duplicate()
	# Done tapped before anything was sensed: not yet
	var qid: String = String(m._said[-1].id)
	g.chip(qid, "Done")
	if String(q.check) == "motion" or String(q.check) == "still":
		check(not g.quest.is_empty() and texts(m)[-1].begins_with("Not sensed yet"), "Done before the sense: Hexy keeps the quest")
		# the sense arrives: motion or stillness
		for i in range(2000):
			frame(g, Vector3(0, 13.0 if q.check == "motion" else 9.81, 0), 20)
			if g.quest.is_empty():
				break
		check(g.quest.is_empty() and texts(m).any(func(t): return String(t).begins_with("Done, and I felt it.")), "the quest is done when the sense felt it (%s)" % q.check)
	else:
		g.chip(qid, "Skip")
		check(g.quest.is_empty(), "skip closes the quest")
	var rows: Array = g.moves.rows()
	check(rows.size() == 2 and rows[0].kind == "cast" and (rows[0].throws as Array).size() == 6 and rows[1].kind == "quest", "the journal holds the cast and the quest")
	# a typed question starts a cast; Skip records a skip
	check(g.typed("Should I call her?") and g.casting() and String(g.session.question) == "Should I call her?", "a question typed in chat starts the cast")
	for i in range(6):
		tap_hexy(g, st, 250 + i * 50)
	g.chip(String(m._said[-1].id), "Skip")
	check(g.quest.is_empty() and String(g.moves.rows("quest")[-1].result) == "skip", "Skip is journaled")
	# the rhythm's dip: Hexy offers a cast
	ring.rhythm_dip.emit({"dip": true})
	var offer: Dictionary = m._said[-1]
	check(String(offer.text).begins_with("A dip in your rhythm") and offer.buttons == ["Cast", "Later"], "a rhythm dip ahead: Hexy offers a cast")
	g.chip(String(offer.id), "Cast")
	check(g.casting() and String(g.session.source) == "dip", "Cast on the offer starts the cast")
	g.session = null
	# explore
	check(g.typed("explore") and String(g.session.source) == "explore", "Explore asks for a toss")
	check(texts(m)[-1].begins_with("Explore: tap Hexy 6 times"), "explore asks for taps, not shakes")
	for i in range(6):
		tap_hexy(g, st, 400 + i * 30)
	var e: Dictionary = g.explore.duplicate()
	check(not e.is_empty() and ring.explore_goal.get("deg") == float(e.deg) and String(ring.explore_goal.src) == "explore", "the goal goes to the ring: the radar's heading ring points %d deg" % int(e.deg))
	m.tick = {"compass": float(e.deg) + 10.0}
	for i in range(int(e.steps)):
		(ring.senses as FakeSenses).steps.append(now)
		frame(g, Vector3(0, 10.5, 0), 500)
		if g.explore.is_empty():
			break
	check(g.explore.is_empty() and ring.explore_goal.is_empty() and texts(m).has("You are there. Look around: what is here for you?"), "arrived by steps on course")
	check(texts(m).any(func(t): return String(t).begins_with("Straight on.")), "guided on the way")
	var places: Array = g.moves.rows("place")
	check(places.size() == 1 and bool(places[0].arrived) and int(places[0].deg) == int(e.deg), "the place is in the journal")
	DirAccess.remove_absolute(dir.path_join("moves.jsonl"))
	DirAccess.remove_absolute(dir)
	g.free()
	print("PASS %d/%d" % [checks - failures, checks])
	quit(1 if failures > 0 else 0)
