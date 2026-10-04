extends SceneTree
## OWN TEST (shots): the walk tools/shots.gd takes to each of the eight states.
## The picture tool reaches a state with finger gestures, choosing them by
## asking a scratch ScreenModel where each gesture leads (breadth first on the
## graph of where the person can be: face position x 01 core mode x 08 config
## mode, 24 places). This is the part of the tool that needs no renderer:
##   - from every one of the 24 places a finger reaches every state 1..8, so
##     no step of the build can leave a state with no way in without this
##     failing (and the picture tool, run on the computer, naming it);
##   - every gesture the tool may use changes where the person is from some
##     place (a gesture whose name the model does not know would change
##     nothing: the control below shows that this check catches it);
##   - the walk it plans, replayed on ONE real model with the turn over
##     between gestures, ends in the wanted state: the scratch model and the
##     real one agree;
##   - controls: a state that does not exist is unreachable, and without the
##     gear 08 is (08 opens only by the gear), so "unreachable" can be told.
## Nothing is drawn, nothing is written.

const Shots = preload("res://tools/shots.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")

var failed: bool = false


func _initialize() -> void:
	var start: Array = Shots.where_of(ScreenModel.new())
	check(int(start[3]) == 1 and bool(start[1]) and not bool(start[2]),
		"the app starts in 01: the core over the front face, no settings")

	var places: Array[Array] = _places()
	check(places.size() == 24, "the graph has 24 places (6 faces x core x settings), got %d" % places.size())
	var dead: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if Shots.hops(w, n) < 0:
				dead.append("%s -> %02d" % [Shots.wkey(w), n])
	check(dead.is_empty(), "from every place a finger reaches every state (%d dead: %s)" % [dead.size(), ", ".join(dead.slice(0, 6))])

	for g: String in Shots.GESTURES:
		check(_changes_something(places, g), "gesture '%s' changes where the person is, from some place" % g)
	check(Shots.predict([1, false, true, 8], "centre") == [1, false, true, 8], "in 08 a tap on the centre changes nothing (the panel covers the scene)")
	check(not _changes_something(places, "no_such_gesture"), "control: a gesture the model does not know changes nothing")

	for n: int in range(1, 9):
		var r: Variant = Shots.route(start, n)
		check(r != null, "state %02d: a walk from the start exists" % n)
		if r == null:
			continue
		var steps: PackedStringArray = r
		check(steps.size() == Shots.hops(start, n), "state %02d: the walk is as long as its hops (%d)" % [n, steps.size()])
		var m: ScreenModel = ScreenModel.new()
		var t: int = 10000
		for g: String in steps:
			Shots.apply(m, g, t)
			t += 1000
		check(m.state == n, "state %02d: the walk (%s) replayed on the real model ends there (model at %02d)" % [n, " > ".join(steps), m.state])

	check(Shots.hops(start, 1) == 0, "01 from the start: no gesture (already there)")

	# 01 means the core over the face the app launches on (the core turns with the
	# cube): from every place a walk leads back there, and replayed on the real
	# model it ends in 01 over that face.
	var home: int = ScreenModel.START_POS
	var lost: PackedStringArray = PackedStringArray()
	for w: Array in places:
		var back: Variant = Shots.route(w, 1, Shots.GESTURES, home)
		if back == null:
			lost.append(Shots.wkey(w))
			continue
		var m1: ScreenModel = ScreenModel.new()
		m1.pos = int(w[0])
		m1.core_mode = bool(w[1])
		m1.config_mode = bool(w[2])
		m1._sync()
		var t1: int = 10000
		for g: String in (back as PackedStringArray):
			Shots.apply(m1, g, t1)
			t1 += 1000
		if m1.state != 1 or m1.pos != home:
			lost.append("%s ends at state %d pos %d" % [Shots.wkey(w), m1.state, m1.pos])
	check(lost.is_empty(), "from every place 01 over the launch face is reached, and the walk replays there (%d lost: %s)" % [lost.size(), ", ".join(lost.slice(0, 4))])
	var live_place: Array = Shots.where_of(_model_at(0, false, false))
	check(Shots.hops(live_place, 1, Shots.GESTURES, home) > Shots.hops(live_place, 1),
		"from 02 the 01 over the launch face takes more gestures than any 01 (the centre tap), so the position is asked for")
	# The shell's own keys 1-8 are the way in when no finger walk leads somewhere.
	var keyless: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if int(Shots.predict(w, "key_%d" % n)[3]) != n:
				keyless.append("%s key_%d" % [Shots.wkey(w), n])
	check(keyless.is_empty(), "from every place the key n lands on state n (%d do not: %s)" % [keyless.size(), ", ".join(keyless.slice(0, 4))])
	check(Shots.hops(start, 8, PackedStringArray(["key_8"])) == 1, "the key 8 alone opens 08 from the start in one gesture")
	var strict: Dictionary = {}
	for w: Array in places:
		strict[Shots.wkey(w) + "centre"] = true
	check(Shots.hops(Shots.where_of(_model_at(0, false, false)), 1, Shots.GESTURES, home, strict) == -1,
		"control: with every centre tap struck from the graph (a button under the centre), no walk of fingers leads to 01 over the launch face")
	check(Shots.hops(Shots.where_of(_model_at(0, false, false)), 1, Shots.GESTURES + Shots.KEYS, home, strict) == 2,
		"and with the keys it takes two gestures: onto the launch face, then the core")
	check(Shots.hops(start, 9) == -1, "control: state 09 does not exist, no walk leads there")
	check(Shots.hops(start, 8, PackedStringArray(["swipe_left", "swipe_right", "swipe_up", "swipe_down", "double_tap"])) == -1,
		"control: without the gear (and the wheel, and the centre) 08 is unreachable")
	check(Shots.hops(start, 8, PackedStringArray(["gear"])) == 1, "the gear alone opens 08 from the start in one gesture")

	quit(1 if failed else 0)


## The 24 places: where_of() of a model put at each position, core and config.
func _places() -> Array[Array]:
	var out: Array[Array] = []
	for pos: int in range(6):
		for core: bool in [false, true]:
			for config: bool in [false, true]:
				var m: ScreenModel = ScreenModel.new()
				m.pos = pos
				m.core_mode = core
				m.config_mode = config
				m._sync()
				out.append(Shots.where_of(m))
	return out


func _model_at(pos: int, core: bool, config: bool) -> ScreenModel:
	var m: ScreenModel = ScreenModel.new()
	m.pos = pos
	m.core_mode = core
	m.config_mode = config
	m._sync()
	return m


func _changes_something(places: Array[Array], g: String) -> bool:
	for w: Array in places:
		if Shots.predict(w, g) != w:
			return true
	return false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
