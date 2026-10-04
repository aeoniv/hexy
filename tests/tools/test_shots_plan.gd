extends SceneTree
## OWN TEST (shots): the walk tools/shots.gd takes to each of the eight states.
## The picture tool reaches a state with finger gestures, choosing them by
## asking a scratch ScreenModel where each gesture leads (breadth first on the
## graph of where the person can be: face position x 01 core mode x 08 config
## mode, 24 places), and striking from that graph what a finger cannot do on
## the screen as it is drawn (no bare space for a swipe, a centre tap that
## lands under a button). This is the part of the tool that needs no GPU:
##   - the graph by the model's rules alone: from every one of the 24 places a
##     finger reaches every state, and every gesture changes something;
##   - the blocked set: the REAL screen (ui/screen.gd at a phone's 412 x 915,
##     fed the tick of a fresh install on a computer: the ring holds nothing,
##     the keyboard reads, the microphone is not allowed yet) is built at each
##     of the 24 places and the tool's own `_available` is asked what a finger
##     can do there. It is cross-checked against the cube's own hit test, and
##     every walk below is planned with that set, never on the bare graph.
##     What it says is asserted as it is:
##       02..08 are reached by fingers from every place;
##       01 over the launch face is NOT: the launch face (Learn) has its own
##       button on its centre, so a finger's centre tap there is the button's.
##       Only the shell's jump key 1-8 leads there from 22 of the 24 places.
##     That is a KNOWN DEFECT OF THE SCREEN, named below, for the screen slice
##     to close (the check that names it then fails and must say the opposite);
##     the tool reports it in its route (`double_tap > key_1`);
##   - the walks it plans, replayed on ONE real model with the turn over
##     between gestures, end in the wanted state, and none uses a blocked edge;
##   - controls: a state that does not exist is unreachable, without the gear
##     08 is, with an empty blocked set the defect check fails (tried), and
##     with the Learn centre tap freed the defect is gone.
## Nothing is drawn on a screen (no GPU needed); nothing is written.

const Shots = preload("res://tools/shots.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")

const PHONE: Vector2 = Vector2(412, 915)
const NOW: int = 1_000_000

var failed: bool = false


func _initialize() -> void:
	var start: Array = Shots.where_of(ScreenModel.new())
	check(int(start[3]) == 1 and bool(start[1]) and not bool(start[2]),
		"the app starts in 01: the core over the front face, no settings")

	var places: Array[Array] = _places()
	check(places.size() == 24, "the graph has 24 places (6 faces x core x settings), got %d" % places.size())

	# --- the graph by the model's rules alone ---
	var dead: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if Shots.hops(w, n) < 0:
				dead.append("%s -> %02d" % [Shots.wkey(w), n])
	check(dead.is_empty(), "the model alone (before the screen's limits): from every place a finger reaches every state (%d dead: %s)" % [dead.size(), ", ".join(dead.slice(0, 6))])
	for g: String in Shots.GESTURES:
		check(_changes_something(places, g), "gesture '%s' changes where the person is, from some place" % g)
	check(Shots.predict([1, false, true, 8], "centre") == [1, false, true, 8], "in 08 a tap on the centre changes nothing (the panel covers the scene)")
	check(not _changes_something(places, "no_such_gesture"), "control: a gesture the model does not know changes nothing")
	var keyless: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if int(Shots.predict(w, "key_%d" % n)[3]) != n:
				keyless.append("%s key_%d" % [Shots.wkey(w), n])
	check(keyless.is_empty(), "from every place the key n lands on state n (%d do not: %s)" % [keyless.size(), ", ".join(keyless.slice(0, 4))])
	check(Shots.hops(start, 9) == -1, "control: state 09 does not exist, no walk leads there")
	check(Shots.hops(start, 8, PackedStringArray(["swipe_left", "swipe_right", "swipe_up", "swipe_down", "double_tap"])) == -1,
		"control: without the gear (and the wheel, and the centre) 08 is unreachable")
	check(Shots.hops(start, 8, PackedStringArray(["gear"])) == 1, "the gear alone opens 08 from the start in one gesture")
	check(Shots.hops(start, 8, PackedStringArray(["key_8"])) == 1, "the key 8 alone opens 08 from the start in one gesture")

	# --- what the real screen blocks ---
	var tool_obj: Object = Shots.new()
	var screen: Control = ScreenScript.new()
	root.add_child(screen)
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.position = Vector2.ZERO
	screen.size = PHONE
	tool_obj.set("_screen", screen)
	tool_obj.set("_cube", screen.get("cube"))
	var blocked: Dictionary = {}
	var misplaced: PackedStringArray = PackedStringArray()
	var centre_hit: Dictionary = {}
	var swipes_seen: int = 0
	var covered: PackedStringArray = PackedStringArray()
	var other_on_faces: PackedStringArray = PackedStringArray()
	var idle_struck: int = 0
	var idle_moves: PackedStringArray = PackedStringArray()
	var disagree: PackedStringArray = PackedStringArray()
	for w: Array in places:
		var m: ScreenModel = _placed(int(w[0]), bool(w[1]), bool(w[2]))
		if Shots.where_of(m) != w:
			misplaced.append("%s drew %s" % [Shots.wkey(w), str(Shots.where_of(m))])
			continue
		screen.call("bind", m)
		screen.call("refresh", NOW)
		var cube: Control = screen.get("cube")
		var on_face: bool = int(w[3]) >= 2 and int(w[3]) <= 7
		if on_face:
			centre_hit[int(w[0])] = cube.call("face_action_at", cube.get("centre"))
		for g: String in Shots.GESTURES:
			if bool(tool_obj.call("_available", g, w)):
				if g.begins_with("swipe_"):
					swipes_seen += 1
				continue
			blocked[Shots.wkey(w) + g] = true
			if on_face:
				if g == "centre":
					covered.append(ScreenModel.POS_KEY[int(w[0])])
				else:
					other_on_faces.append(Shots.wkey(w) + g)
			else:
				# In 01 and 08 these are gestures the model ignores anyway.
				idle_struck += 1
				if Shots.predict(w, g) != w:
					idle_moves.append(Shots.wkey(w) + g)
		# The tool's `_available` and the cube's own hit test must say the same about the centre.
		if on_face and bool(tool_obj.call("_available", "centre", w)) != (cube.call("face_action_at", cube.get("centre")) as Dictionary).is_empty():
			disagree.append(Shots.wkey(w))
	check(misplaced.is_empty(), "the probe puts a real model at each of the 24 places (%d misplaced: %s)" % [misplaced.size(), ", ".join(misplaced.slice(0, 3))])
	check(swipes_seen > 0, "the probe saw bare space for a swipe somewhere (%d place x swipe pairs): it looks at a drawn screen, not at nothing" % swipes_seen)
	check(centre_hit.size() == 6 and (centre_hit.get(0, {}) as Dictionary).is_empty(),
		"the screen is the fresh computer's: all six face centres were probed, and Live's centre has no action (%s)" % str(centre_hit.get(0, {})))
	var due_live: ScreenModel = _placed(0, false, false)
	var due_tick: Dictionary = _fresh_computer()
	due_tick["allow_all"] = {"due": true}
	due_live.update(due_tick, NOW)
	screen.call("bind", due_live)
	screen.call("refresh", NOW)
	var due_cube: Control = screen.get("cube")
	var due_hit: Dictionary = due_cube.call("face_action_at", due_cube.get("centre"))
	check(String(due_live.face_view()["button"]) == "01 Hexy" and String(due_hit.get("do", "")) == "jump" and int(due_hit.get("n", -1)) == 1,
		"when Allow all is due, Live's centre says 01 Hexy and jumps to 01, not Allow all (%s)" % str(due_hit))
	check(disagree.is_empty(), "the tool's `_available` for the centre tap and the cube's own hit test agree on all six faces (%d differ: %s)" % [disagree.size(), ", ".join(disagree)])
	var learn: Array = [ScreenModel.START_POS, false, false, 3]
	var learn_centre: String = Shots.wkey(learn) + "centre"
	var learn_hit: Dictionary = centre_hit.get(ScreenModel.START_POS, {})
	check(not learn_hit.is_empty(),
		"the Learn face (the launch face) has a control on its centre: %s" % str(learn_hit))
	check(blocked.has(learn_centre), "so the centre tap on the Learn face is struck from the graph (it is the button's)")
	check(other_on_faces.is_empty(), "on the six faces the screen blocks only the centre tap, here under a control on %s (%d other edges blocked: %s)"
		% [covered, other_on_faces.size(), ", ".join(other_on_faces.slice(0, 3))])
	check(idle_moves.is_empty(), "the %d edges struck at 01 and 08 are gestures the model ignores there anyway (%d would move: %s)"
		% [idle_struck, idle_moves.size(), ", ".join(idle_moves.slice(0, 3))])
	check(blocked.size() == covered.size() + idle_struck, "the blocked set is those and no more (%d edges)" % blocked.size())

	# --- walks from the launch place, planned with the blocked set ---
	for n: int in range(1, 9):
		var r: Variant = Shots.route(start, n, Shots.GESTURES, -1, blocked)
		check(r != null, "state %02d: a walk of fingers from the start exists under the blocked set" % n)
		if r == null:
			continue
		var steps: PackedStringArray = r
		check(steps.size() == Shots.hops(start, n, Shots.GESTURES, -1, blocked), "state %02d: the walk is as long as its hops (%d)" % [n, steps.size()])
		check(not _uses_blocked(start, steps, blocked), "state %02d: the walk (%s) takes no blocked edge" % [n, " > ".join(steps)])
		var m: ScreenModel = ScreenModel.new()
		var t: int = 10000
		for g: String in steps:
			Shots.apply(m, g, t)
			t += 1000
		check(m.state == n, "state %02d: the walk replayed on the real model ends there (model at %02d)" % [n, m.state])

	# --- by fingers, under the blocked set, from every place ---
	var cant: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(2, 9):
			if Shots.hops(w, n, Shots.GESTURES, -1, blocked) < 0:
				cant.append("%s -> %02d" % [Shots.wkey(w), n])
	check(cant.is_empty(), "fingers alone reach 02..08 from every one of the 24 places under the blocked set (%d cannot: %s)" % [cant.size(), ", ".join(cant.slice(0, 6))])
	var cant1: PackedStringArray = PackedStringArray()
	for w: Array in places:
		if Shots.hops(w, 1, Shots.GESTURES, -1, blocked) < 0:
			cant1.append(Shots.wkey(w))
	check(cant1.is_empty(), "fingers alone reach 01 (over any face) from every place under the blocked set (%d cannot: %s)" % [cant1.size(), ", ".join(cant1.slice(0, 6))])

	# --- 01 over the launch face (the core turns with the cube: the picture of a fresh launch) ---
	var home: int = ScreenModel.START_POS
	var by_finger: PackedStringArray = PackedStringArray()
	var by_key: PackedStringArray = PackedStringArray()
	var unreached: PackedStringArray = PackedStringArray()
	var wrong_len: PackedStringArray = PackedStringArray()
	var not_replayed: PackedStringArray = PackedStringArray()
	var key_free: PackedStringArray = PackedStringArray()
	var all: PackedStringArray = Shots.GESTURES + Shots.KEYS
	for w: Array in places:
		if Shots.hops(w, 1, Shots.GESTURES, home, blocked) >= 0:
			by_finger.append(Shots.wkey(w))
		else:
			by_key.append(Shots.wkey(w))
		var back: Variant = Shots.route(w, 1, all, home, blocked)
		if back == null:
			unreached.append(Shots.wkey(w))
			continue
		var steps_back: PackedStringArray = back
		# 0 at the launch place, 1 from anywhere over the launch face (key_1, or the gear
		# off the settings over the core), 2 from another face (onto the launch face, then 01).
		var want: int = 0 if int(w[0]) == home and bool(w[1]) and not bool(w[2]) else (1 if int(w[0]) == home else 2)
		if steps_back.size() != want:
			wrong_len.append("%s takes %d, not %d" % [Shots.wkey(w), steps_back.size(), want])
		if Shots.hops(w, 1, Shots.GESTURES, home, blocked) < 0 and not steps_back.is_empty() and not _has_key(steps_back):
			key_free.append(Shots.wkey(w))
		var m1: ScreenModel = _placed(int(w[0]), bool(w[1]), bool(w[2]))
		var t1: int = 10000
		for g: String in steps_back:
			Shots.apply(m1, g, t1)
			m1.turn_until_ms = 0
			t1 += 1000
		if m1.state != 1 or m1.pos != home:
			not_replayed.append("%s ends at state %d pos %d" % [Shots.wkey(w), m1.state, m1.pos])
	check(unreached.is_empty(), "with the jump keys added, 01 over the launch face is reached from every place (%d not: %s)" % [unreached.size(), ", ".join(unreached.slice(0, 4))])
	check(wrong_len.is_empty(), "and in 0 / 1 / 2 gestures (at the launch place / over the launch face / from another face) (%d differ: %s)" % [wrong_len.size(), ", ".join(wrong_len.slice(0, 3))])
	check(not_replayed.is_empty(), "each of those walks, replayed on a real model, ends in 01 over the launch face (%d do not: %s)" % [not_replayed.size(), ", ".join(not_replayed.slice(0, 3))])
	# KNOWN DEFECT OF THE SCREEN. This check states the truth as the screen is today; when the
	# screen slice frees the Learn face's centre it fails, and must then assert the opposite.
	check(by_finger == PackedStringArray(["1|1|0", "1|1|1"]) and by_key.size() == 22,
		"KNOWN DEFECT OF THE SCREEN (for the screen slice to close): 01 over the launch face is reached by fingers only from the launch place itself and its settings twin (got %s); from the other %d of 24 places only the jump key leads there, because the Learn face's centre tap is the Teach button's" % [str(by_finger), by_key.size()])
	check(key_free.is_empty(), "the walks from those %d places each use a jump key, since no walk of fingers exists (%d key-free: %s)" % [by_key.size(), key_free.size(), ", ".join(key_free.slice(0, 3))])
	# Control: free the one edge and the defect goes.
	var freed: Dictionary = blocked.duplicate()
	freed.erase(learn_centre)
	var still: PackedStringArray = PackedStringArray()
	for w: Array in places:
		if Shots.hops(w, 1, Shots.GESTURES, home, freed) < 0:
			still.append(Shots.wkey(w))
	check(still.is_empty(), "control: with the Learn face's centre tap freed, fingers reach 01 over the launch face from every place (%d still cannot: %s)" % [still.size(), ", ".join(still.slice(0, 4))])
	var strict: Dictionary = {}
	for w: Array in places:
		strict[Shots.wkey(w) + "centre"] = true
	check(Shots.hops(Shots.where_of(_placed(0, false, false)), 1, Shots.GESTURES, home, strict) == -1,
		"control: with every centre tap struck from the graph, no walk of fingers leads to 01 over the launch face from 02")
	check(Shots.hops(Shots.where_of(_placed(0, false, false)), 1, Shots.GESTURES + Shots.KEYS, home, strict) == 2,
		"and with the keys it takes two gestures: onto the launch face, then the core")
	check(Shots.hops(start, 1, Shots.GESTURES, home, blocked) == 0, "01 from the start: no gesture (already there)")

	screen.free()
	tool_obj.free()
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


## A model the way a person puts it at a place: by the shell's own moves, the
## cube turned to the face, no turn running (the screen draws from the turn).
func _placed(pos: int, core: bool, config: bool) -> ScreenModel:
	var m: ScreenModel = ScreenModel.new()
	m.update(_fresh_computer(), 0)
	m.go(pos + 2, 0)
	m.turn_until_ms = 0
	if core:
		m.go(1, 0)
	if config:
		m.toggle_config(0)
	m.turn_until_ms = 0
	return m


## The tick of a fresh install on a computer, as the base pictures show it: the
## ring holds nothing (every field absent), only the keyboard reads (0.0) and
## the microphone is not allowed yet (its tile says "allow"; 02's centre has
## no button until Allow all is due). No sight, place, body or people reader exists here.
func _fresh_computer() -> Dictionary:
	return {"X": null, "H": null, "d": null, "k": null, "moving": null, "becoming": null, "geodesic": null,
		"name_X": null, "number_X": null, "name_H": null, "number_H": null,
		"needs": [null, null, null, null, null, null], "fed": [null, null, null, null, null, null], "tier": null,
		"human_lines": [null, null, null, null, null, null],
		"human_signals": [null, null, null, null, null, {"value": 0.0, "source": "prompt", "at_ms": 0}],
		"human_why": [null, "the microphone is not allowed yet (Allow all)", null, null, null, null],
		"grants": {"sound": false},
		"human_theta": 0.5, "line": "Hexy · no voice yet — download the pack", "card": null, "voice_available": false,
		"voice_why": "no runtime", "voice_tier": null, "mesh_available": false, "receipts_count": 0}


func _changes_something(places: Array[Array], g: String) -> bool:
	for w: Array in places:
		if Shots.predict(w, g) != w:
			return true
	return false


## Does a walk from w take a gesture the screen blocks at the place it is taken from?
func _uses_blocked(w: Array, steps: PackedStringArray, blocked: Dictionary) -> bool:
	var at: Array = w
	for g: String in steps:
		if blocked.has(Shots.wkey(at) + g):
			return true
		at = Shots.predict(at, g)
	return false


func _has_key(steps: PackedStringArray) -> bool:
	for g: String in steps:
		if Shots.KEYS.has(g):
			return true
	return false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
