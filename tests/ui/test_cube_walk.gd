extends SceneTree
## (cl2, phone gate on build 524: "from Teach, a further swipe does not reach the back face")
## THE WALK: all six faces reached by finger drags fed as real mouse events through the
## scene (press, moves, release), each drag starting on one of the face's own touch
## targets when it has one (a cell of Teach's comb, a door of Connect): Connect -> left Teach
## -> left Learn -> left Share -> left Connect -> down Live -> up Connect -> up Reflect.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false
var s: Control
var m: Object
var cube: Control
var touch: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for t: bool in [false, true]:
		touch = t
		for phone: Vector2 in [Vector2(412, 840), Vector2(1080.0 / 2.625, 2408.0 / 2.625)]:
			await _walk(phone)
	quit(1 if failed else 0)


func _walk(phone: Vector2) -> void:
	m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	s = ScreenScript.new()
	root.add_child(s)
	s.size = phone
	m.wake(0)
	s.call("bind", m)
	cube = s.get("cube")
	await process_frame
	var walk: Array = [["left", 3], ["left", 4], ["left", 6], ["left", 1], ["down", 2], ["up", 1], ["up", 7]]
	for step: Array in walk:
		var before: int = m.state
		await _drag(String(step[0]))
		check(m.state == int(step[1]), "%s %s: from %02d a drag %s reaches %02d (%02d)" % ["touch" if touch else "mouse", phone, before, step[0], step[1], m.state])
	s.free()


## A drag the way `dir` went, from a touch target of the face in front when it has one.
func _drag(dir: String) -> void:
	var c: Vector2 = cube.centre
	var d: Vector2 = {"left": Vector2(-1, 0), "right": Vector2(1, 0), "down": Vector2(0, 1), "up": Vector2(0, -1)}[dir] * float(cube.inner) * 0.6
	var start: Vector2 = c - d * 0.5
	var f: Control = cube.get("face")
	if f != null and not (f.get("hits") as Array).is_empty():
		var h: Dictionary = (f.get("hits") as Array)[0]
		var at: Vector2 = Rect2(h["rect"]).get_center() + Vector2(cube.content.position)
		if at.distance_to(c) < float(cube.inner) * 0.7:
			start = at
	_mouse(start, true)
	for k in range(1, 6):
		_motion(start + d * float(k) / 5.0)
	_mouse(start + d, false)
	for i in range(30):
		await process_frame
	cube.cube_step(Clock.now_ms() + 10000)
	s.refresh(Clock.now_ms())
	await process_frame


func _mouse(at: Vector2, down: bool) -> void:
	if touch:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = down
		cube._input(t)
		return
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = at
	e.pressed = down
	cube._gui_input(e)


func _motion(at: Vector2) -> void:
	if touch:
		var t := InputEventScreenDrag.new()
		t.index = 0
		t.position = at
		cube._input(t)
		return
	var e := InputEventMouseMotion.new()
	e.position = at
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	cube._gui_input(e)


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
