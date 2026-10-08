extends SceneTree
## (cl1) THE CUBE BEHAVES AS A CUBE: it wakes on Connect (no last face on launch); six
## marks on the disc's rim, the current face bright; a horizontal drag slides the face
## with the finger, the next face beside it, both inside the disc; let go short, it snaps
## back in 150 ms; a swipe turns to the ring's face, which slides in from the finger's
## side and snaps home in 150 ms; the bottom-up OUT returns to Connect.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


func _initialize() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.size = Vector2(412, 840)
	s.call("bind", m)
	var cube: Control = s.get("cube")
	check(m.state == 1 and int(cube.face_state) == 5, "the app wakes on Connect (01 is the radar, no last face)")
	var dials: Control = s.get("dials")
	check(not dials.dials_on and dials.target_at(dials.centre(0)) == -1 and dials.target_at(dials.gear_centre()) == 3, "(cl1 item 5) on Connect the band holds the gear only, no dial")
	m.go(2, 0)
	m.turn_until_ms = 0
	s.refresh(10)
	check(dials.dials_on and dials.target_at(dials.centre(0)) == 0, "(cl1 item 5) on Live the dials show and answer")
	m.go(1, 20)
	m.turn_until_ms = 0
	s.refresh(30)
	var marks: Array = cube.rim_marks()
	var bright: Array = marks.filter(func(k): return k.color == Style.BRIGHT)
	var inside: bool = marks.all(func(k): return Vector2(k.c).length() + float(k.r) <= float(cube.inner) + 0.01)
	check(marks.size() == 6 and bright.size() == 1 and int(bright[0].face) == 5 and inside, "six marks on the rim inside the disc, Connect's bright")
	var c: Vector2 = cube.centre
	var p: Vector2 = c + Vector2(0, float(cube.inner) * 0.4)
	# A short drag: the face follows the finger, the neighbour beside it; let go, it snaps back.
	cube.press(p)
	cube.move(p + Vector2(-12, 0))
	cube.move(p + Vector2(-30, 0))
	var plan: Array = cube.slide_plan()
	check(plan.size() == 2 and int(plan[0][0]) == 5 and is_equal_approx(float(plan[0][1]), -30.0)
		and is_equal_approx(float(plan[1][1]), -30.0 + 2.0 * float(cube.inner)), "a horizontal drag slides the face with the finger, the next face a disc beside it (%s)" % str(plan))
	cube.release(p + Vector2(-30, 0))
	var t0: int = int(cube._slide.get("start", -1))
	check(m.state == 1 and t0 >= 0, "let go short: no turn, the snap starts")
	cube._slide_step(t0 + 75)
	var mid: float = float(cube._slide.get("o", 0.0))
	cube._slide_step(t0 + 151)
	check(mid < 0.0 and mid > -30.0 and cube.slide_plan().is_empty(), "it snaps back within 150 ms (%.1f at 75 ms)" % mid)
	# A swipe: the ring's face slides in from the finger's side and snaps home.
	cube.press(p)
	cube.move(p + Vector2(-20, 0))
	cube.move(p + Vector2(-90, 0))
	cube.release(p + Vector2(-90, 0))
	plan = cube.slide_plan()
	var cur: int = int(cube.face_of(m.state))
	check(m.state == 7 and plan.size() == 2 and int(plan[0][0]) == cur and float(plan[0][1]) > 0.0 and int(plan[1][0]) == 5,
		"a swipe left from 01 turns to Reflect, coming in from the right beside Connect (%s)" % str(plan))
	cube._slide_step(int(cube._slide["start"]) + 151)
	check(cube.slide_plan().is_empty() and m.state == 7, "the new face is home after 150 ms")
	m.turn_until_ms = 0
	var marks7: Array = cube.rim_marks().filter(func(k): return k.color == Style.BRIGHT)
	check(int(marks7[0].face) == 7, "the bright mark follows the face")
	# OUT: bottom-up returns to Connect.
	var bottom: Vector2 = Vector2(c.x, cube.size.y - 4.0)
	cube.press(bottom)
	cube.move(bottom + Vector2(0, -20))
	cube.move(bottom + Vector2(0, -90))
	cube.release(bottom + Vector2(0, -90))
	check(m.state == 1 and int(cube.face_of(m.state)) == 5, "bottom-up returns to Connect (%02d)" % m.state)
	s.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
