extends SceneTree
## (cl1, gate 1 on the Fold 4) THE WAKE IS CONNECT, UNCONDITIONALLY: the Fold woke on
## Reflect after a cast card's "Tell" (drop_pressed borrows `state` = the card's owner, 07,
## and an answer that aborts left it there; a refresh in between also recorded 07 as the
## cube's last face). Now: model.wake() (hexy_view's launch path) opens 01 whatever the
## model holds, heal() undoes a borrowed state before any refresh draws it, and a new bind
## forgets the cube's last face. Tested with a stored last face present, at the Fold's size.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


func _initialize() -> void:
	for sz: Vector2 in [Vector2(412, 840), Vector2(904, 2316)]:
		var m = ScreenModel.new()
		m.update(Fakes.nothing(), 0)
		# A previous run: Reflect used last, a panel and a turn half way.
		m.go(7, 0)
		m.turn_until_ms = 0
		var s1: Control = ScreenScript.new()
		root.add_child(s1)
		s1.size = sz
		s1.call("bind", m)
		check(m.state == 7 and int(s1.cube.last_face) == 7, "%s: a stored last face is present (07)" % sz)
		s1.free()
		# A card's borrow that aborted: the state left on the owner.
		m._borrowed = 7
		m.state = 7
		# The launch (hexy_view._ready): wake, then bind.
		m.wake(1000)
		var s: Control = ScreenScript.new()
		root.add_child(s)
		s.size = sz
		s.call("bind", m)
		check(m.state == 1 and int(s.cube.face_state) == 5 and int(s.cube.last_face) == 5, "%s: it wakes on Connect, the last face forgotten" % sz)
		m.go(7, 2000)
		m.turn_until_ms = 0
		m.go(1, 3000)
		m.turn_until_ms = 0
		m._borrowed = 1
		m.state = 7
		s.refresh(4000)
		check(m.state == 1 and int(s.cube.face_state) == 5, "%s: a borrowed state is healed before the screen draws it" % sz)
		s.free()
	# The Fold's road: Android's back gesture, a swipe in from the right edge, is not the cube's.
	var m2 = ScreenModel.new()
	m2.update(Fakes.nothing(), 0)
	var s2: Control = ScreenScript.new()
	root.add_child(s2)
	s2.size = Vector2(904, 2316)
	m2.wake(10)
	s2.call("bind", m2)
	var cube: Control = s2.cube
	var y: float = float(cube.centre.y)
	var from: Vector2 = Vector2(cube.size.x - 6.0, y)
	cube.press(from)
	cube.move(from + Vector2(-20, 0))
	cube.move(from + Vector2(-200, 0))
	cube.release(from + Vector2(-200, 0))
	check(m2.state == 1 and int(cube.face_state) == 5, "the system's back swipe from the right edge leaves Connect (%02d)" % m2.state)
	var mid: Vector2 = cube.centre + Vector2(60, 0)
	cube.press(mid)
	cube.move(mid + Vector2(-20, 0))
	cube.move(mid + Vector2(-200, 0))
	cube.release(mid + Vector2(-200, 0))
	check(m2.state != 1, "a swipe on the disc still turns the cube (%02d)" % m2.state)
	s2.free()
	quit(1 if failed else 0)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
