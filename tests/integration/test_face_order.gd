extends SceneTree
## OWN TEST (bg1): THE EIGHT STATES IN ORDER (scripts/integration/screen_model.gd
## step_face, push, out.gd's map), headless.
##   swipe     eight swipes left from 01 pass 02..08 and return to 01; eight
##             right go back the same way; up / down stay the cube's turn
##   menu      08's map holds the centre (01) and six views 02..07, each its own
##             name; a tap on each lands on its own state, Reflect on 07

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")

var failed: bool = false


func _initialize() -> void:
	_test_swipe()
	_test_menu()
	quit(1 if failed else 0)


func _model() -> Object:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	return m


func _test_swipe() -> void:
	var m = _model()
	m.turn_until_ms = 0
	m.go(1, 0)
	check(m.state == 1, "starts on 01 (%02d)" % m.state)
	var seen: Array = []
	var t: int = 1000
	for i in range(8):
		m.turn_until_ms = 0
		t += 1000
		m.swipe(-100, 0, t, 1.0)
		seen.append(m.state)
	check(seen == [2, 3, 4, 5, 6, 7, 8, 1], "eight swipes left from 01: 02..08 then 01 (%s)" % str(seen))
	var back: Array = []
	for i in range(8):
		m.turn_until_ms = 0
		t += 1000
		m.swipe(100, 0, t, 1.0)
		back.append(m.state)
	check(back == [8, 7, 6, 5, 4, 3, 2, 1], "eight swipes right from 01: 08..02 then 01 (%s)" % str(back))
	var mv = _model()
	mv.turn_until_ms = 0
	mv.go(3, 0)
	mv.turn_until_ms = 0
	mv.swipe(0, -100, 1000, 1.0)
	check(mv.state == 7, "up from 03 is still the cube's: 07 below (%02d)" % mv.state)


func _test_menu() -> void:
	var m = _model()
	m.turn_until_ms = 0
	m.go(8, 0)
	var map: Dictionary = OutModel.map_view(m)
	var names: Dictionary = {}
	for vw in map.get("views", []):
		names[int(vw["n"])] = String(vw["word"])
	check(names == {2: "Live", 3: "Learn", 4: "Teach", 5: "Connect", 6: "Share", 7: "Reflect"},
		"08's map: six views 02..07 by their own names (%s)" % str(names))
	var landed: Dictionary = {}
	var t: int = 1000
	for n in range(1, 8):
		m.turn_until_ms = 0
		t += 1000
		m.go(8, t)
		m.turn_until_ms = 0
		t += 10
		m.face_tap({"do": "view", "n": n}, t)
		landed[n] = m.state
	var want: Dictionary = {1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7}
	check(landed == want, "each menu entry lands on its own state, Reflect on 07 (%s)" % str(landed))
	# The eighth entry: the panel itself, reached from 01 by the pinch and by the swipe.
	m.turn_until_ms = 0
	m.go(1, 90000)
	m.swipe(100, 0, 91000, 1.0)
	check(m.state == 8, "08 one swipe right from 01 (%02d)" % m.state)


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failed = true
