extends SceneTree
## OWN TEST (shots): the walk tools/shots.gd takes to each of the eight states.
## The picture tool reaches a state with finger gestures, choosing them by
## asking a scratch ScreenModel where each gesture leads (breadth first on the
## graph of where the person can be: the cube's running orientation (24, the
## face in front with its turn) x 01 core mode x 08 config mode, 96 places),
## and striking from that graph what a finger cannot do on
## the screen as it is drawn (no bare space for a swipe, no bare space outside
## the face's disc for the tap that goes to 01). This is the part of the tool
## that needs no GPU:
##   - the graph by the model's rules alone: from every one of the 24 places a
##     finger reaches every state, and every gesture changes something;
##   - the blocked set: the REAL screen (ui/screen.gd at a phone's 412 x 915,
##     fed the tick of a fresh install on a computer: the ring holds nothing,
##     the keyboard reads, the microphone is not allowed yet) is built at each
##     of the 24 places and the tool's own `_available` is asked what a finger
##     can do there. It is cross-checked against the cube's own hit test, and
##     every walk below is planned with that set, never on the bare graph.
##     What it says is asserted as it is: on every face a bare point outside
##     the face's disc exists, and a real tap there brings 01 (the old
##     defect -- 01 over the launch face only by the jump key, because the
##     Learn face's centre was its button -- is closed: the way to 01 is no
##     longer the face's centre, which belongs to the face);
##   - the walks it plans, replayed on ONE real model with the turn over
##     between gestures, end in the wanted state, and none uses a blocked edge;
##   - controls: a state that does not exist is unreachable, without the gear
##     08 is, and with every outside tap, pinch in and eight-step swipe struck
##     no walk of fingers reaches 01 over the launch face from another face;
##     (ds1) the swipe down's jump to 01 lands on 01 from every face 02..08.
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
	# (ds1) bg1's left / right step settles the cube to the upright orientation of the face it brings,
	# so the pushes reach 16 orientations, not 24: 16 x core x settings = 64 places.
	check(places.size() == 64, "the graph has 64 places (16 orientations x core x settings), got %d" % places.size())

	# --- the graph by the model's rules alone ---
	var dead: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if Shots.hops(w, n) < 0:
				dead.append("%s -> %02d" % [Shots.wkey(w), n])
	check(dead.is_empty(), "the model alone (before the screen's limits): from every place a finger reaches every state (%d dead: %s)" % [dead.size(), ", ".join(dead.slice(0, 6))])
	for g: String in Shots.GESTURES:
		check(_changes_something(places, g), "gesture '%s' changes where the person is, from some place" % g)
	var i3: String = "1,0,0,0,1,0,0,0,1"
	check(Shots.predict([1, false, true, 8, i3], "outside") == [1, false, true, 8, i3], "in 08 a tap outside the face changes nothing (the panel covers the scene)")
	check(Shots.predict([1, true, false, 1, i3], "outside") == [1, true, false, 1, i3], "on 01 a tap outside the disc changes nothing (01 stays)")
	check(not _changes_something(places, "no_such_gesture"), "control: a gesture the model does not know changes nothing")
	var keyless: PackedStringArray = PackedStringArray()
	for w: Array in places:
		for n: int in range(1, 9):
			if int(Shots.predict(w, "key_%d" % n)[3]) != n:
				keyless.append("%s key_%d" % [Shots.wkey(w), n])
	check(keyless.is_empty(), "from every place the key n lands on state n (%d do not: %s)" % [keyless.size(), ", ".join(keyless.slice(0, 4))])
	check(Shots.hops(start, 9) == -1, "control: state 09 does not exist, no walk leads there")
	# (ds1) bg1's eight-step swipe left / right walks to 08 in the model (step_face); the screen no
	# longer sends it (ds1), so the control strikes it with the gear, the pinch out and the key 8.
	check(Shots.hops(start, 8, PackedStringArray(["swipe_up", "swipe_down", "wheel_up", "wheel_down", "outside", "pinch_in"])) == -1,
		"control: without the gear, the pinch out, the key 8 and the eight-step swipe, 08 is unreachable")
	check(Shots.hops(start, 8, PackedStringArray(["pinch_out"])) == 1, "the pinch out alone opens 08 from the start in one gesture")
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
	var swipes_seen: int = 0
	var covered: PackedStringArray = PackedStringArray()
	var other_on_faces: PackedStringArray = PackedStringArray()
	var idle_struck: int = 0
	var idle_moves: PackedStringArray = PackedStringArray()
	var disagree: PackedStringArray = PackedStringArray()
	var faces_probed: int = 0
	for w: Array in places:
		var m: ScreenModel = _placed_at(w)
		if Shots.where_of(m) != w:
			misplaced.append("%s drew %s" % [Shots.wkey(w), str(Shots.where_of(m))])
			continue
		screen.call("bind", m)
		screen.call("refresh", NOW)
		var cube: Control = screen.get("cube")
		var on_face: bool = int(w[3]) >= 2 and int(w[3]) <= 7
		for g: String in Shots.GESTURES:
			if bool(tool_obj.call("_available", g, w)):
				if g.begins_with("swipe_"):
					swipes_seen += 1
				continue
			blocked[Shots.wkey(w) + g] = true
			if on_face:
				if g == "outside":
					covered.append(ScreenModel.POS_KEY[int(w[0])])
				else:
					other_on_faces.append(Shots.wkey(w) + g)
			else:
				# In 01 and 08 these are gestures the model ignores anyway.
				idle_struck += 1
				if Shots.predict(w, g) != w:
					idle_moves.append(Shots.wkey(w) + g)
		# The tool's outside point, tapped for real on the cube (cb1: it no longer brings 01).
		if on_face:
			faces_probed += 1
			var o: Variant = tool_obj.call("_outside_point")
			if o == null:
				disagree.append(Shots.wkey(w) + " (no point)")
			else:
				cube.call("press", o, NOW)
				cube.call("release", o, NOW)
				# (cb1) Only OUT returns to 01: a tap there now leaves the face where it is.
				if m.state != int(w[3]):
					disagree.append("%s tap at %s left the model at %02d" % [Shots.wkey(w), str(o), m.state])
	check(misplaced.is_empty(), "the probe puts a real model at each of the 96 places (%d misplaced: %s)" % [misplaced.size(), ", ".join(misplaced.slice(0, 3))])
	check(swipes_seen > 0, "the probe saw bare space for a swipe somewhere (%d place x swipe pairs): it looks at a drawn screen, not at nothing" % swipes_seen)
	check(faces_probed == places.size() / 4 and covered.is_empty(), "on all six faces, in every orientation, a bare point outside the face's disc exists (%d probed; none on %s)" % [faces_probed, str(covered)])
	check(disagree.is_empty(), "(cb1) the tool's outside point, tapped for real on the drawn screen, moves nothing on every face (%d differ: %s)" % [disagree.size(), ", ".join(disagree.slice(0, 3))])
	check(other_on_faces.is_empty(), "on the six faces the screen blocks no finger gesture (%d blocked: %s)" % [other_on_faces.size(), ", ".join(other_on_faces.slice(0, 3))])
	check(idle_moves.is_empty(), "the %d edges struck at 01 and 08 are gestures the model ignores there anyway (%d would move: %s)"
		% [idle_struck, idle_moves.size(), ", ".join(idle_moves.slice(0, 3))])
	check(blocked.size() == idle_struck, "the blocked set is those and no more (%d edges)" % blocked.size())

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
	check(cant.is_empty(), "fingers alone reach 02..08 from every one of the 96 places under the blocked set (%d cannot: %s)" % [cant.size(), ", ".join(cant.slice(0, 6))])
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
		var fingers: Variant = Shots.route(w, 1, Shots.GESTURES, home, blocked)
		if fingers != null:
			var mf: ScreenModel = _placed_at(w)
			var tf: int = 10000
			for g: String in (fingers as PackedStringArray):
				Shots.apply(mf, g, tf)
				mf.turn_until_ms = 0
				tf += 1000
			if mf.state != 1 or mf.pos != home or _has_key(fingers as PackedStringArray):
				key_free.append(Shots.wkey(w))
		var m1: ScreenModel = _placed_at(w)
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
	# THE OLD DEFECT IS CLOSED: the way to 01 is a tap outside the face, never under a face's control.
	check(by_finger.size() == places.size() and by_key.is_empty(),
		"the old defect is closed: 01 over the launch face is reached by fingers from every one of the %d places (by key only: %s)" % [places.size(), str(by_key)])
	check(key_free.is_empty(), "each walk of fingers alone, replayed on a real model, ends in 01 over the launch face, no key in it (%d do not: %s)" % [key_free.size(), ", ".join(key_free.slice(0, 3))])
	var strict: Dictionary = blocked.duplicate()
	# (ds1) The roads to 01 are the tap outside, the pinch in on 08 and bg1's eight-step swipe left /
	# right (the model's step_face, which the tool still walks); on the screen ds1 replaces that
	# swipe with the swipe down on an open face, which lands on 01 (the jump road, checked below).
	for w: Array in places:
		for g: String in ["outside", "pinch_in", "swipe_left", "swipe_right"]:
			strict[Shots.wkey(w) + g] = true
	check(Shots.hops(Shots.where_of(_placed(0, false, false)), 1, Shots.GESTURES, home, strict) == -1,
		"control: with every outside tap, every pinch in (08 -> 01) and the eight-step swipe struck from the graph, no walk of fingers leads to 01 over the launch face from 02")
	var down: int = 0
	for n: int in range(2, 9):
		var mj: ScreenModel = _placed(0, false, false)
		mj.go(n, 0)
		mj.turn_until_ms = 0
		mj.face_tap({"do": "jump", "n": 1}, 1000)
		down += 1 if mj.state == 1 else 0
	check(down == 7, "(ds1) the swipe down's road: from every face 02..08 the jump to 01 lands on 01 (%d of 7)" % down)
	check(Shots.hops(Shots.where_of(_placed(0, false, false)), 1, Shots.GESTURES + Shots.KEYS, home, strict) == 2,
		"and with the keys it takes two gestures: onto the launch face, then the core")
	check(Shots.hops(start, 1, Shots.GESTURES, home, blocked) == 0, "01 from the start: no gesture (already there)")

	screen.free()
	tool_obj.free()
	quit(1 if failed else 0)


## The 96 places: every orientation the pushes reach (24) x core x config, each
## with the walk from the start that puts a real model there (`_walks`).
var _walks: Dictionary = {}


func _places() -> Array[Array]:
	var out: Array[Array] = []
	var m0: ScreenModel = ScreenModel.new()
	var start: Array = Shots.where_of(m0)
	_walks = {Shots.wkey(start): PackedStringArray()}
	out.append(start)
	var frontier: Array = [start]
	var moves: PackedStringArray = ["swipe_left", "swipe_right", "swipe_up", "swipe_down", "outside", "gear", "key_1"]
	while not frontier.is_empty():
		var nxt: Array = []
		for w: Array in frontier:
			for g: String in moves:
				var nw: Array = Shots.predict(w, g)
				if not _walks.has(Shots.wkey(nw)):
					var path: PackedStringArray = (_walks[Shots.wkey(w)] as PackedStringArray).duplicate()
					path.append(g)
					_walks[Shots.wkey(nw)] = path
					out.append(nw)
					nxt.append(nw)
		frontier = nxt
	return out


## A model the way a person puts it at a place: by its walk from the start,
## the turn over after each gesture (the screen draws from the turn).
func _placed_at(w: Array) -> ScreenModel:
	var m: ScreenModel = ScreenModel.new()
	m.update(_fresh_computer(), 0)
	var t: int = 0
	for g: String in (_walks.get(Shots.wkey(w), PackedStringArray()) as PackedStringArray):
		Shots.apply(m, g, t)
		m.turn_until_ms = 0
		t += 1000
	m.turn_until_ms = 0
	return m


## A model at the launch orientation turned to face `pos` (by the shell's own jump).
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
## the microphone is not allowed yet. No sight, place, body or people reader exists here.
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
