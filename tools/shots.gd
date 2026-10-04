extends SceneTree
## THE PICTURES (tools/shots.sh runs this): one picture of each of the eight
## states, the gate every step that draws on the screen has to pass. The app
## has no tool for them; this is it, and it changes nothing the app draws.
##
## Run (the wrapper tools/shots.sh does all of this, and redirects the Godot
## profile to a scratch folder so the pictures are of a fresh install):
##   godot --path <root> --resolution 206x458 -s res://tools/shots.gd -- <out> [--after-allow]
##         [--size=WxH] [--limit=<seconds>] [--without=<gesture,...>]
## NOT --headless: the headless renderer draws nothing (and this refuses it).
##
## WHAT IT DOES
##   the real app scene (scenes/hexy.tscn, the real ring) is put in a
##   SubViewport of exactly --size (default 412 x 915, a phone's portrait in
##   logical px, whatever the desktop's own size is) and drawn by the real
##   renderer; the window shows it small and does not take the keyboard focus;
##   each state is reached with FINGERS, never by setting a field: real mouse
##   events pushed into the app (a tap, a swipe, a wheel step, a double tap)
##   at a point of bare space, the way cube_view.gd / dials_band.gd read
##   them. The route is a walk on the graph of states: each finger gesture is
##   tried on a scratch ScreenModel to see where it leads, and the shortest
##   way (breadth first) to the wanted state is taken one gesture at a time,
##   looking at where the person really is after each. Nothing is assumed
##   about the cube's rules that the model does not itself answer. What a
##   finger cannot do on the screen as drawn (no bare space to start a swipe,
##   a centre tap that lands under a button) is struck from the graph. Only
##   when no walk of fingers leads to a state is the shell's own jump key
##   (1-8, interface.keys) pressed: 01 over the launch face is that case after
##   Allow all, since the launch face's centre lies under its own button.
##   Then it waits until the turn, the fade and the flash are over, checks
##   that what the SCREEN drew is the state (title, the face's own drawing,
##   the settings panel) and saves the viewport as state-01.png .. state-08.png.
##
## A state it could not reach is named on stderr, no file is written for it
## (never a picture of the wrong state under a state's name) and the exit code
## is 1. A time limit (--limit, default 120 s) closes the window whatever
## happens. Exit 0 only when all eight are saved. --without=gear,key_8 takes
## those gestures away (a control for the failure path: without the gear and
## the key 8, 08 cannot be reached, is named, and the exit code is 1).
##
## --after-allow: first the Allow all control is pressed through the shell's
## own action (the permission card's Allow all when the ring raised one, else
## 02's own Allow all button; on a computer no Android dialog exists), then
## the same eight pictures are taken, so the fresh screen and the screen
## after the tap can be set side by side. If no Allow all control can be
## pressed it says so and takes nothing.
##
## No file of the app is touched; nothing is written but the pictures.

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const CubeView = preload("res://ui/cube_view.gd")
const DialsBand = preload("res://ui/dials_band.gd")

const APP_SCENE: String = "res://scenes/hexy.tscn"
const DEFAULT_SIZE: Vector2i = Vector2i(412, 915)
const DEFAULT_LIMIT_S: float = 120.0
## The app runs this long before the first picture (the ring ticks once a second).
const WARM_MS: int = 1500
const SETTLE_FRAMES: int = 8
const STABLE_TRIES: int = 8
const MAX_STEPS: int = 8
## A swipe is this many CSS px long (the model's threshold is 40).
const SWIPE_U: float = 64.0
## The finger gestures, simplest first: a tie in length is won by the earlier.
const GESTURES: PackedStringArray = ["gear", "swipe_down", "swipe_up", "swipe_right", "swipe_left",
	"double_tap", "wheel_up", "wheel_down", "centre"]
## The shell's own jump keys 1-8 (interface.keys): the way in when no walk of
## fingers leads to the state asked for (01 over the launch face, when the
## launch face's centre lies under one of its own buttons).
const KEYS: PackedStringArray = ["key_1", "key_2", "key_3", "key_4", "key_5", "key_6", "key_7", "key_8"]
const STATE_NAMES: PackedStringArray = ["hexy", "live", "learn", "teach", "connect", "share", "reflect", "out"]

static var _memo: Dictionary = {}

var _out: String = ""
var _after_allow: bool = false
var _size: Vector2i = DEFAULT_SIZE
var _limit_s: float = DEFAULT_LIMIT_S
var _fingers: PackedStringArray = GESTURES
var _keys: PackedStringArray = KEYS
var _t0_ms: int = -1
var _sub: SubViewport = null
var _app: Control = null
var _model: ScreenModel = null
var _screen: ScreenScript = null
var _cube: CubeView = null
var _dials: DialsBand = null
var _saved: Dictionary = {}
var _why: Dictionary = {}
var _routes: Dictionary = {}
var _done: bool = false


func _initialize() -> void:
	if not _parse(OS.get_cmdline_user_args()):
		quit(2)
		return
	if DisplayServer.get_name() == "headless":
		_bad("the headless renderer draws nothing; run without --headless (tools/shots.sh)")
		quit(1)
		return
	if DirAccess.make_dir_recursive_absolute(_out) != OK:
		_bad("cannot make the out folder %s" % _out)
		quit(1)
		return
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	_sub = SubViewport.new()
	_sub.name = "Phone"
	_sub.size = _size
	_sub.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_sub)
	# What is being drawn, small, so the person at the desk sees what the window is.
	var view: TextureRect = TextureRect.new()
	view.texture = _sub.get_texture()
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(view)
	_app = (load(APP_SCENE) as PackedScene).instantiate() as Control
	_sub.add_child(_app)
	_t0_ms = Clock.now_ms()
	_run()


## The time limit, on the clock and not on a SceneTree timer (the app's own
## frames may run slow: a timer counts frame deltas and was seen to fire late).
func _process(_delta: float) -> bool:
	if not _done and _t0_ms >= 0 and Clock.now_ms() - _t0_ms > int(_limit_s * 1000.0):
		_on_limit()
	return false


func _parse(args: PackedStringArray) -> bool:
	for a: String in args:
		if a == "--after-allow":
			_after_allow = true
		elif a.begins_with("--size="):
			var wh: PackedStringArray = a.substr(7).split("x")
			if wh.size() != 2 or not wh[0].is_valid_int() or not wh[1].is_valid_int() or int(wh[0]) < 200 or int(wh[1]) < 300:
				_bad("--size=WxH wants two whole numbers, at least 200x300, got %s" % a)
				return false
			_size = Vector2i(int(wh[0]), int(wh[1]))
		elif a.begins_with("--limit="):
			if not a.substr(8).is_valid_float() or float(a.substr(8)) < 5.0:
				_bad("--limit=<seconds> wants a number, at least 5, got %s" % a)
				return false
			_limit_s = float(a.substr(8))
		elif a.begins_with("--without="):
			var gone: PackedStringArray = a.substr(10).split(",", false)
			for g: String in gone:
				if not GESTURES.has(g) and not KEYS.has(g):
					_bad("--without=%s: not a gesture (%s, %s)" % [g, ", ".join(GESTURES), ", ".join(KEYS)])
					return false
			_fingers = PackedStringArray()
			_keys = PackedStringArray()
			for g: String in GESTURES:
				if not gone.has(g):
					_fingers.append(g)
			for g: String in KEYS:
				if not gone.has(g):
					_keys.append(g)
		elif a.begins_with("--"):
			_bad("unknown flag %s" % a)
			return false
		elif _out == "":
			_out = a
		else:
			_bad("one out folder, got %s and %s" % [_out, a])
			return false
	if _out == "":
		_bad("usage: -s res://tools/shots.gd -- <out folder> [--after-allow] [--size=WxH] [--limit=<s>] [--without=<gesture,...>]")
		return false
	return true


# --- the walk -------------------------------------------------------------------------------

func _run() -> void:
	await _wait_ms(WARM_MS)
	_model = _app.get("model") as ScreenModel
	_screen = _app.get("screen") as ScreenScript
	if _model == null or _screen == null:
		_all_failed("the app did not build its shell (model %s, screen %s)" % [_model, _screen])
		_finish()
		return
	_cube = _screen.cube as CubeView
	_dials = _screen.dials as DialsBand
	if _after_allow:
		var why: String = await _press_allow()
		if why != "":
			_all_failed("--after-allow: Allow all could not be pressed: " + why)
			_finish()
			return
	for n: int in range(1, 9):
		await _take(n)
	_finish()


## One state: walk to it, settle, check what the screen drew, save.
func _take(n: int) -> void:
	var why: String = await _reach(n)
	if why != "":
		_why[n] = why
		return
	await _settle()
	why = _drawn(n)
	if why != "":
		_why[n] = why
		return
	var img: Image = await _grab(n)
	if img == null or img.is_empty():
		_why[n] = "the renderer gave no image"
		return
	if img.get_size() != _size:
		_why[n] = "the picture is %s, not %s" % [img.get_size(), _size]
		return
	if not _is_drawn(img):
		_why[n] = "the picture is blank (no real renderer?)"
		return
	var path: String = _out.path_join("state-%02d.png" % n)
	if img.save_png(path) != OK or not FileAccess.file_exists(path):
		_why[n] = "cannot write %s" % path
		return
	_saved[n] = path
	var route: PackedStringArray = _routes.get(n, PackedStringArray())
	print("shots: state-%02d.png  %s  by %s  (%.1f s)" % [n, STATE_NAMES[n - 1], " > ".join(route) if not route.is_empty() else "(already there)",
		float(Clock.now_ms() - _t0_ms) / 1000.0])


## Fingers until the model says state n (the keys 1-8 when no walk of fingers
## leads there). "" when there, else why not.
func _reach(n: int) -> String:
	var tried: Dictionary = {}
	# The edges of the graph a gesture could not take on this screen: place + gesture.
	var blocked: Dictionary = {}
	var route: PackedStringArray = PackedStringArray()
	# 01 is the core over the face the cube sits at: the same face as at launch, so
	# the picture is the one a fresh launch draws (the core turns with the cube).
	var want_pos: int = ScreenModel.START_POS if n == 1 else -1
	for _i in range(MAX_STEPS + 1):
		var w: Array = where_of(_model)
		if _is_there(w, n, want_pos):
			_routes[n] = route
			return ""
		if _i == MAX_STEPS:
			break
		var g: String = _next(n, w, blocked, want_pos)
		if g == "":
			return "no gesture from state %02d leads on to it (route so far: %s)" % [int(w[3]), " > ".join(route) if not route.is_empty() else "no gesture made"]
		route.append(g)
		await _gesture(g)
		await _settle()
		if where_of(_model) == w:
			var k: String = wkey(w) + g
			tried[k] = int(tried.get(k, 0)) + 1
			if int(tried[k]) >= 2:
				blocked[k] = true
	return "not reached in %d gestures (%s); the model is at state %02d" % [MAX_STEPS, " > ".join(route), int(where_of(_model)[3])]


## The gesture that shortens the walk to n the most from where w is: a finger's
## when any walk of fingers leads there, else a key's. What a finger cannot do on
## the screen as drawn here (a swipe with no bare space, a centre tap under a
## button) is struck from the graph first, and stays struck. "" when none.
func _next(n: int, w: Array, blocked: Dictionary, want_pos: int) -> String:
	for g: String in GESTURES:
		if not _available(g, w):
			blocked[wkey(w) + g] = true
	var best: String = _best(n, w, blocked, want_pos, _fingers)
	if best == "":
		best = _best(n, w, blocked, want_pos, _fingers + _keys)
	return best


func _best(n: int, w: Array, blocked: Dictionary, want_pos: int, list: PackedStringArray) -> String:
	var best: String = ""
	var best_len: int = 1 << 30
	for g: String in list:
		if blocked.has(wkey(w) + g):
			continue
		var nx: Array = predict(w, g)
		if nx == w:
			continue
		var h: int = hops(nx, n, list, want_pos, blocked)
		if h >= 0 and h + 1 < best_len:
			best = g
			best_len = h + 1
	return best


# --- the graph of states (pure; tests/tools/test_shots_plan.gd) -----------------------------------

## Where the person is on the cube: [position, core mode, config mode, state].
static func where_of(m: Object) -> Array:
	return [int(m.get("pos")), bool(m.get("core_mode")), bool(m.get("config_mode")), int(m.get("state"))]


static func wkey(w: Array) -> String:
	return "%d|%d|%d" % [int(w[0]), int(w[1]), int(w[2])]


## Where finger gesture g leads from w, on a scratch model with the app's own
## rules (the real model answers; nothing here repeats them).
static func predict(w: Array, g: String) -> Array:
	var key: String = wkey(w) + g
	if _memo.has(key):
		return _memo[key]
	var m: ScreenModel = ScreenModel.new()
	m.pos = int(w[0])
	m.core_mode = bool(w[1])
	m.config_mode = bool(w[2])
	m._sync()
	apply(m, g, 1000000)
	var out: Array = where_of(m)
	_memo[key] = out
	return out


## Finger gesture g, as the gear and the scene send it to the model at `t` ms.
## A gesture it does not know changes nothing.
static func apply(m: ScreenModel, g: String, t: int) -> void:
	match g:
		"gear":
			m.gear(t)
		"swipe_down":
			m.swipe(0.0, 100.0, t)
		"swipe_up":
			m.swipe(0.0, -100.0, t)
		"swipe_right":
			m.swipe(100.0, 0.0, t)
		"swipe_left":
			m.swipe(-100.0, 0.0, t)
		"double_tap":
			m.double_tap(t)
		"wheel_up":
			m.wheel(-1, t)
		"wheel_down":
			m.wheel(1, t)
		"centre":
			# In 08 the settings panel covers the scene: the cube takes no press there
			# (cube_view.gd press), so a tap on the centre is not the cube's to answer.
			if not m.config_mode:
				m.centre_tap(t)
		_:
			if g.begins_with("key_"):
				m.key(int(g.substr(4)), t)


## The fewest finger gestures from w to state `target`; -1 when none leads there.
static func hops(w: Array, target: int, gestures: PackedStringArray = GESTURES, want_pos: int = -1, blocked: Dictionary = {}) -> int:
	var r: Variant = route(w, target, gestures, want_pos, blocked)
	return -1 if r == null else (r as PackedStringArray).size()


## The shortest walk of gestures from w to state `target` (breadth first on the
## graph of where the person can be; empty when already there), or null when no
## walk leads there. want_pos >= 0 also asks for that face position: 01 is the
## core over the face the cube sits at, and the app starts over the front face.
## `blocked` (place key + gesture) strikes the edges the screen would not let a
## finger take.
static func route(w: Array, target: int, gestures: PackedStringArray = GESTURES, want_pos: int = -1, blocked: Dictionary = {}) -> Variant:
	if _is_there(w, target, want_pos):
		return PackedStringArray()
	var seen: Dictionary = {wkey(w): true}
	var frontier: Array = [[w, PackedStringArray()]]
	while not frontier.is_empty():
		var next: Array = []
		for item: Array in frontier:
			for g: String in gestures:
				if blocked.has(wkey(item[0]) + g):
					continue
				var nx: Array = predict(item[0], g)
				var path: PackedStringArray = (item[1] as PackedStringArray).duplicate()
				path.append(g)
				if _is_there(nx, target, want_pos):
					return path
				if not seen.has(wkey(nx)):
					seen[wkey(nx)] = true
					next.append([nx, path])
		frontier = next
	return null


static func _is_there(w: Array, target: int, want_pos: int) -> bool:
	return int(w[3]) == target and (want_pos < 0 or int(w[0]) == want_pos)


# --- fingers --------------------------------------------------------------------------------------

## Can a finger make g on the screen as it is drawn now?
func _available(g: String, w: Array) -> bool:
	var face: bool = int(w[3]) >= 2 and int(w[3]) <= 7
	match g:
		"swipe_down", "swipe_up", "swipe_right", "swipe_left":
			return _swipe_start(_dir(g)) != null
		"double_tap":
			return face and _content_point() != null
		"centre":
			return face and _centre_free()
	return true


static func _dir(g: String) -> Vector2:
	match g:
		"swipe_down":
			return Vector2(0, 1)
		"swipe_up":
			return Vector2(0, -1)
		"swipe_right":
			return Vector2(1, 0)
	return Vector2(-1, 0)


func _gesture(g: String) -> void:
	if g.begins_with("key_"):
		await _key(int(g.substr(4)))
		return
	var at: Vector2 = _cube.get_global_rect().position
	match g:
		"gear":
			await _tap(_dials.get_global_rect().position + _dials.gear_centre())
		"swipe_down", "swipe_up", "swipe_right", "swipe_left":
			var d: Vector2 = _dir(g)
			var p: Variant = _swipe_start(d)
			if p != null:
				await _drag(at + (p as Vector2), d * SWIPE_U * _screen.u)
		"double_tap":
			var q: Variant = _content_point()
			if q != null:
				await _tap(at + (q as Vector2))
				await process_frame
				await _tap(at + (q as Vector2))
		"wheel_up":
			_wheel(at + _cube.size / 2.0, MOUSE_BUTTON_WHEEL_UP)
		"wheel_down":
			_wheel(at + _cube.size / 2.0, MOUSE_BUTTON_WHEEL_DOWN)
		"centre":
			await _tap(at + _cube.centre)


## Bare space on the scene for a swipe to start from: no corner, no edge, no
## core anchor or strut, no face control, not inside the face's content (a
## scrolling face would take it), and the swipe stays inside the scene. The
## free point nearest the scene's middle, or null.
func _swipe_start(dir: Vector2) -> Variant:
	var rect: Rect2 = Rect2(Vector2.ZERO, _cube.size).grow(-6.0)
	var reach: Vector2 = dir * SWIPE_U * _screen.u
	var pts: Array[Vector2] = []
	var step: float = 14.0 * _screen.u
	var y: float = rect.position.y
	while y <= rect.end.y:
		var x: float = rect.position.x
		while x <= rect.end.x:
			var p: Vector2 = Vector2(x, y)
			if rect.has_point(p + reach):
				pts.append(p)
			x += step
		y += step
	var c: Vector2 = rect.get_center()
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(c) < b.distance_squared_to(c))
	for p: Vector2 in pts:
		if _bare(p) and not _cube.content.has_point(p):
			return p
	return null


## A point inside the face's content where a tap hits nothing, off the centre
## (a tap on the centre goes to 01), nearest the centre; or null.
func _content_point() -> Variant:
	var r: Rect2 = _cube.content.grow(-8.0)
	var step: float = 10.0 * _screen.u
	var pts: Array[Vector2] = []
	var y: float = r.position.y
	while y <= r.end.y:
		var x: float = r.position.x
		while x <= r.end.x:
			pts.append(Vector2(x, y))
			x += step
		y += step
	var c: Vector2 = _cube.centre
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(c) < b.distance_squared_to(c))
	for p: Vector2 in pts:
		if p.distance_to(c) > 26.0 * _screen.u and _bare(p):
			return p
	return null


## Nothing but the face's centre answers a tap on the centre.
func _centre_free() -> bool:
	return _cube.face_action_at(_cube.centre).is_empty() and _cube.core_at(_cube.centre).is_empty()


func _bare(p: Vector2) -> bool:
	return _cube.corner_at(p) == "" and _cube.edge_at(p) < 0 and _cube.core_at(p).is_empty() and _cube.face_action_at(p).is_empty()


## A finger down and up in one frame.
func _tap(at: Vector2) -> void:
	_mouse(at, true)
	_mouse(at, false)
	await process_frame


## A finger down, one frame, and up `by` away.
func _drag(from: Vector2, by: Vector2) -> void:
	_mouse(from, true)
	await process_frame
	_mouse(from + by, false)
	await process_frame


## A key 1-8 down and up (screen.gd _unhandled_input: interface.keys).
func _key(n: int) -> void:
	for down: bool in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = (KEY_1 + n - 1) as Key
		ev.physical_keycode = ev.keycode
		ev.pressed = down
		_sub.push_input(ev, true)
	await process_frame


func _wheel(at: Vector2, button: MouseButton) -> void:
	_mouse(at, true, button)
	_mouse(at, false, button)


func _mouse(at: Vector2, down: bool, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = down
	ev.position = at
	ev.global_position = at
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if down and button == MOUSE_BUTTON_LEFT else 0
	_sub.push_input(ev, true)


# --- Allow all ------------------------------------------------------------------------------------

## Press the Allow all control through the shell's own action. "" when pressed
## and the model answered, else why not.
func _press_allow() -> String:
	var why: String = await _reach(2)
	if why != "":
		return "02 not reached: " + why
	await _settle()
	var card: Dictionary = _model.card_view()
	if bool(card["visible"]) and String(card["kind"]) == "permission":
		_screen.gesture("card_accept", null)
		await _wait_ms(1300)
		if not bool(_model.folded.get(_model.state, false)):
			return "the permission card's Allow all was pressed and the card did not answer"
		print("shots: --after-allow: the permission card's Allow all pressed")
		return ""
	var p: Variant = _allow_button()
	if p == null:
		return "02 draws no Allow all button and the ring raised no permission card"
	var before: String = String(_model.chat_line(Clock.now_ms())["text"])
	await _tap(_cube.get_global_rect().position + (p as Vector2))
	await _wait_ms(1300)
	var said: String = String(_model.chat_line(Clock.now_ms())["text"])
	if said == before or said == _model.frame_text():
		return "the tap on 02's Allow all button changed nothing the model says (line: %s)" % said
	print("shots: --after-allow: 02's Allow all button pressed; the model says: %s" % said)
	return ""


## Where 02's own Allow all button is, in scene coordinates, or null.
func _allow_button() -> Variant:
	var face: Control = _cube.face
	if face == null or _cube.face_state != 2:
		return null
	for h: Dictionary in face.get("hits"):
		var a: Dictionary = h["action"]
		if String(a.get("do", "")) == "allow":
			var p: Vector2 = _cube.content.position + (h["rect"] as Rect2).get_center()
			if String(_cube.face_action_at(p).get("do", "")) == "allow":
				return p
	return null


# --- waiting, checking, saving ----------------------------------------------------------------------

func _wait_ms(ms: int) -> void:
	var t0: int = Clock.now_ms()
	while Clock.now_ms() < t0 + ms:
		await process_frame


func _frames(n: int) -> void:
	for _i in range(n):
		await process_frame


## The turn, the fade into or out of 01, the corner's pop and the edge's flash
## are over, and a few frames have drawn the rest (the face's own viewport is
## updated once, after the change).
func _settle() -> void:
	await _frames(2)
	var guard: int = 0
	while not _quiet() and guard < 600:
		await process_frame
		guard += 1
	await _frames(SETTLE_FRAMES)


func _quiet() -> bool:
	var now: int = Clock.now_ms()
	return not _model.turning(now) and now >= _model.mode_ms + 500 and now >= _model.pop_until_ms \
		and now >= _model.flash_until_ms and not _model.saving_now()


## What the SCREEN drew is state n, or why not. "" when it is.
func _drawn(n: int) -> String:
	var w: Array = where_of(_model)
	if int(w[3]) != n:
		return "the model is at state %02d" % int(w[3])
	if _model.turning(Clock.now_ms()):
		return "the cube is still turning"
	var want: String = _model.title()
	var title: String = _screen.title_label.text
	if title != want:
		return "the screen's title reads \"%s\", the state's is \"%s\"" % [title, want]
	if n >= 2 and n <= 7 and (_cube.face_state != n or _cube.face == null):
		return "the cube draws face %02d, not %02d" % [_cube.face_state, n]
	if _screen.out.visible != (n == 8):
		return "the settings panel is %s" % ("shown" if _screen.out.visible else "hidden")
	if _cube.core_face.visible != (n == 1):
		return "the 01 core is %s" % ("shown" if _cube.core_face.visible else "hidden")
	return ""


## The viewport as it is. A state that moves by itself (01 breathes) is taken
## at once; the others wait for two pictures alike, a few frames apart (a tick
## may redraw a number): the last one is taken if they never agree.
func _grab(n: int) -> Image:
	var img: Image = null
	var prev: PackedByteArray = PackedByteArray()
	var tries: int = 1 if n == 1 else STABLE_TRIES
	for i in range(tries):
		await RenderingServer.frame_post_draw
		img = _sub.get_texture().get_image()
		if img == null or img.is_empty():
			continue
		var cur: PackedByteArray = img.get_data()
		if n == 1 or (i > 0 and cur == prev):
			return img
		prev = cur
		await _frames(3)
	if img != null and not img.is_empty():
		print("shots: state-%02d: the picture kept changing between frames (a number redrawn by a tick); the last is saved" % n)
	return img


## Not one flat colour: enough of the samples differ from the first.
func _is_drawn(img: Image) -> bool:
	var first: Color = img.get_pixel(0, 0)
	var differ: int = 0
	for y: int in range(0, img.get_height(), 7):
		for x: int in range(0, img.get_width(), 7):
			if img.get_pixel(x, y) != first:
				differ += 1
	return differ > 40


# --- the end ----------------------------------------------------------------------------------------

## A failure, on stderr, in the form tools/shots.sh picks out.
func _bad(what: String) -> void:
	printerr("shots: FAIL: " + what)


func _all_failed(why: String) -> void:
	for n: int in range(1, 9):
		_why[n] = why


func _finish() -> void:
	if _done:
		return
	_done = true
	var missing: int = 0
	for n: int in range(1, 9):
		if not _saved.has(n):
			missing += 1
			_bad("state %02d (%s) not saved: %s" % [n, STATE_NAMES[n - 1], String(_why.get(n, "not reached"))])
	if missing == 0:
		print("shots: 8 pictures in %s%s, %.1f s" % [_out, " (after Allow all)" if _after_allow else "", float(Clock.now_ms() - _t0_ms) / 1000.0])
	quit(0 if missing == 0 else 1)


func _on_limit() -> void:
	if _done:
		return
	for n: int in range(1, 9):
		if not _saved.has(n) and not _why.has(n):
			_why[n] = "the time limit (%d s) closed the window first" % int(_limit_s)
	_finish()
