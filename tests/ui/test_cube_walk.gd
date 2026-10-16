extends SceneTree
## (cl2, phone gate on build 524: "from Teach, a further swipe does not reach the back face")
## THE WALK: all six faces reached by finger drags fed as real mouse events through the
## scene (press, moves, release), each drag starting on one of the face's own touch
## targets when it has one (a cell of Teach's comb, a door of Connect).
## (cr1, phone build 626: the ring went Connect, Teach, Learn, Share only) the SIX-FACE RING:
## Connect -left-> Teach -> Learn -> Share -> Reflect -> Live -> Connect, right the reverse,
## then down Live, up Connect, up Reflect, down Connect. And the phone's own gesture: on a
## 1080 x 2408 window, a 432 px drag in 350 ms (756 -> 324 at y 1035, and back) fed through
## the engine's input (Input.parse_input_event: touch plus the emulated mouse), six left then
## six right, every one a single step; Live and Reflect publish their "hexy hit:" lines.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const HitTable = preload("res://ui/hit_table.gd")
## The ring a swipe left walks from Connect (01), and the one a swipe right walks.
const RING_LEFT: Array = [3, 4, 6, 7, 2, 1]
const RING_RIGHT: Array = [2, 7, 6, 4, 3, 1]
const KEYS: Dictionary = {1: "connect", 2: "live", 3: "teach", 4: "learn", 6: "share", 7: "reflect"}
var failed: bool = false
var fails: PackedStringArray = PackedStringArray()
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
	await _phone_swipes()
	# The runner keeps the tail: the failures again, last.
	for f in fails:
		print("FAIL: " + f)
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
	var walk: Array = []
	for st in RING_LEFT:
		walk.append(["left", st])
	for st in RING_RIGHT:
		walk.append(["right", st])
	walk.append_array([["down", 2], ["up", 1], ["up", 7], ["down", 1]])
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


## (cr1) The phone's swipe through the engine: the window 1080 x 2408 (stretched from the
## project's 720 x 1280, as on the A22), `input swipe 756 1035 324 1035 350` and its reverse.
func _phone_swipes() -> void:
	var was: Vector2i = root.size
	root.size = Vector2i(1080, 2408)
	m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	s = ScreenScript.new()
	root.add_child(s)
	s.size = root.get_visible_rect().size
	m.wake(0)
	s.call("bind", m)
	cube = s.get("cube")
	await process_frame
	check(m.state == 1, "phone: wakes on Connect (%02d)" % m.state)
	for dir: String in ["left", "right"]:
		for want: int in (RING_LEFT if dir == "left" else RING_RIGHT):
			var before: int = m.state
			var a: Vector2 = Vector2(756, 1035) if dir == "left" else Vector2(324, 1035)
			var b: Vector2 = Vector2(324, 1035) if dir == "left" else Vector2(756, 1035)
			await _adb_swipe(a, b, 350)
			check(m.state == want, "phone: from %02d a swipe %s steps one face to %02d (%02d)" % [before, dir, want, m.state])
			var lines: PackedStringArray = HitTable.lines_of(HitTable.collect(s, s._face_name()), s.size)
			var named: bool = false
			for l in lines:
				named = named or l.begins_with(HitTable.PREFIX + String(KEYS[want]) + " ")
			if want == 2 or want == 7:
				check(named and s._hit_hash == hash("\n".join(lines)), "phone: %s shown publishes its hit table (%d lines)" % [KEYS[want], lines.size()])
	s.free()
	root.size = was


## adb's `input swipe`: a touch down at `a`, moves every ~16 ms to `b` over `ms`, up at `b`
## (window px), through Input as the device delivers it.
func _adb_swipe(a: Vector2, b: Vector2, ms: int) -> void:
	var t := InputEventScreenTouch.new()
	t.index = 0
	t.position = a
	t.pressed = true
	Input.parse_input_event(t)
	Input.flush_buffered_events()
	var n: int = maxi(1, ms / 16)
	var last: Vector2 = a
	for k in range(1, n + 1):
		await create_timer(float(ms) / 1000.0 / float(n)).timeout
		var d := InputEventScreenDrag.new()
		d.index = 0
		d.position = a.lerp(b, float(k) / float(n))
		d.relative = d.position - last
		last = d.position
		Input.parse_input_event(d)
		Input.flush_buffered_events()
	var u := InputEventScreenTouch.new()
	u.index = 0
	u.position = b
	u.pressed = false
	Input.parse_input_event(u)
	Input.flush_buffered_events()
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
		fails.append(label)
