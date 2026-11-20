extends SceneTree
## OWN TEST (bg1, ds1): HOW A FACE OPENS (scripts/integration/screen_model.gd
## face_tap's jump, step_face, out.gd's map), headless.
##   jump      (ds1, D107) the chips' road: {"do": "jump", "n": k} lands on k
##             for 01..08 from 01, and on 01 from every open face (the swipe
##             down's road, ui/cube_view.gd)
##   steps     bg1's eight-step order kept as a road (step_face): +1 from 01
##             passes 02..08 and returns to 01; -1 goes back the same way
##   chips     no chip of chips_now is a jump today (each face 02..07 is
##             reached through the gear's map until one is)
##   menu      08's map holds the centre (01) and six views 02..07, each its own
##             name; a tap on each lands on its own state, Reflect on 07

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const OutModel = preload("res://scripts/integration/model/out.gd")

var failed: bool = false


func _initialize() -> void:
	_test_swipe()
	_test_menu()
	_test_home()
	quit(1 if failed else 0)


func _model() -> Object:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	return m


func _test_swipe() -> void:
	var m = _model()
	var landed: Dictionary = {}
	var back: Dictionary = {}
	var t: int = 1000
	for n in range(1, 9):
		m.turn_until_ms = 0
		m.go(1, t)
		m.turn_until_ms = 0
		t += 1000
		m.face_tap({"do": "jump", "n": n}, t)
		landed[n] = m.state
		m.turn_until_ms = 0
		t += 1000
		m.face_tap({"do": "jump", "n": 1}, t)
		back[n] = m.state
	check(landed == {1: 1, 2: 2, 3: 3, 4: 4, 5: 5, 6: 6, 7: 7, 8: 8}, "(ds1) a chip's jump lands on its own face (%s)" % str(landed))
	check(back.values().all(func(x): return x == 1), "(ds1) the jump to 01 (the swipe down's road) returns from every face (%s)" % str(back))
	var seen: Array = []
	m.turn_until_ms = 0
	m.go(1, t)
	for i in range(8):
		m.turn_until_ms = 0
		t += 1000
		m.step_face(1, t)
		seen.append(m.state)
	check(seen == [2, 3, 4, 5, 6, 7, 8, 1], "the eight-step road kept: +1 from 01 passes 02..08 then 01 (%s)" % str(seen))
	var rev: Array = []
	for i in range(8):
		m.turn_until_ms = 0
		t += 1000
		m.step_face(-1, t)
		rev.append(m.state)
	check(rev == [8, 7, 6, 5, 4, 3, 2, 1], "the eight-step road kept: -1 from 01 goes 08..02 then 01 (%s)" % str(rev))
	var mc = _model()
	var jumps: Array = mc.chips_now().filter(func(c): return String(c.get("act", "")) == "jump")
	check(jumps.is_empty(), "(ds1) no chip of chips_now is a face jump today: the gear's map is the way to 02..07")


func _test_menu() -> void:
	var m = _model()
	m.turn_until_ms = 0
	m.go(8, 0)
	var map: Dictionary = OutModel.map_view(m)
	var names: Dictionary = {}
	for vw in map.get("views", []):
		names[int(vw["n"])] = String(vw["word"])
	check(names == {2: "Live", 3: "Teach", 4: "Learn", 5: "Connect", 6: "Share", 7: "Reflect"},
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
	# The eighth entry: the panel itself, reached from 01 by the pinch.
	m.turn_until_ms = 0
	m.go(1, 90000)
	m.pinch("out", 91000)
	check(m.state == 8, "08 by the pinch out from 01 (%02d)" % m.state)


## (cut1, owner 2026-10-07) the resting face is the radar: 01 shows 05; Live one swipe right, (cr1) Teach one left; the out gesture's 01 is the radar.
func _test_home() -> void:
	var CubeView: Script = load("res://ui/cube_view.gd")
	check(int(CubeView.face_of(1)) == 5, "(cut1) 01 the resting face shows Connect's radar (%d)" % int(CubeView.face_of(1)))
	# (cr1, phone build 626) 01 is Connect's place on the six-face ring: left Teach, right Live.
	check(int(CubeView.ring_step(1, -1)) == 2 and int(CubeView.ring_step(1, 1)) == 3, "(cr1) from the radar a swipe right turns to Live, left to Teach (%d, %d)" % [int(CubeView.ring_step(1, -1)), int(CubeView.ring_step(1, 1))])
	var m = _model()
	var v: Dictionary = m.face_view(5)
	check(v.has("me") and v.has("sweep"), "(cut1) the radar's view carries the creature (me) and the sweep")
	# (gd6 connect, owner 2026-11-17) no sweep: a hair turning on the model's clock read nothing, so the empty radar draws none
	check(v.get("sweep") == null, "(cut1) with no Hexy near the radar draws no sweep (%s)" % str(v.get("sweep")))


func check(ok: bool, what: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + what)
	if not ok:
		failed = true
