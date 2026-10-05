extends SceneTree
## THE GESTURES (wire-k, ui/gestures.gd), against the console's pointer
## handlers (engine.ts: lockPx 10, movePx 40, the two-touch pinch, ctrl + wheel)
## and gesture.ts (pinchDirection), fed synthetic touch and mouse events:
##   tap      released within 10 px of the press: a tap, at any length of press
##   drag     past 10 px the axis locks to the dominant one; one start, moves, one end
##   swipe    a drag released with 40 px or more along its axis: the direction
##            the finger went; less springs back ("end"), never a tap
##   pinch    two touches, by the change of their distance: <= .88 out, >= 1.12
##            in, once per gesture; a second finger cancels the first's drag
##   desktop  the left mouse button; ctrl + wheel is a pinch; the wheel turns
##   sources  one press, one source: no double counting of an emulated mouse
##   kinds    no hold, no long press: only tap, swipe, drag, pinch, wheel

const Gestures = preload("res://ui/gestures.gd")

var failed: bool = false


func _initialize() -> void:
	_direction()
	_taps()
	_drags()
	_swipes()
	_pinches()
	_mouse()
	_sources()
	_fuzz()
	quit(1 if failed else 0)


func _touch(g: Gestures, index: int, pos: Vector2, pressed: bool) -> Array[Dictionary]:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = pos
	e.pressed = pressed
	return g.feed(e)


func _move(g: Gestures, index: int, pos: Vector2) -> Array[Dictionary]:
	var e: InputEventScreenDrag = InputEventScreenDrag.new()
	e.index = index
	e.position = pos
	return g.feed(e)


func _button(g: Gestures, pos: Vector2, button: int, pressed: bool, ctrl: bool = false, device: int = 0) -> Array[Dictionary]:
	var e: InputEventMouseButton = InputEventMouseButton.new()
	e.button_index = button as MouseButton
	e.position = pos
	e.pressed = pressed
	e.ctrl_pressed = ctrl
	e.device = device
	return g.feed(e)


func _motion(g: Gestures, pos: Vector2, device: int = 0) -> Array[Dictionary]:
	var e: InputEventMouseMotion = InputEventMouseMotion.new()
	e.position = pos
	e.device = device
	return g.feed(e)


## A finger goes down at `from`, moves to `to` in steps of the given list, comes up there; returns all results.
func _stroke(g: Gestures, from: Vector2, via: Array, to: Vector2) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append_array(_touch(g, 0, from, true))
	for p: Vector2 in via:
		out.append_array(_move(g, 0, p))
	out.append_array(_touch(g, 0, to, false))
	return out


func _kinds(rs: Array[Dictionary]) -> Array:
	var out: Array = []
	for r in rs:
		out.append(String(r["kind"]) + (":" + String(r["phase"]) if r.has("phase") else ""))
	return out


func _direction() -> void:
	var scales: Array = [NAN, -1.0, 0.0, 0.87, 0.88, 1.0, 1.11, 1.12, 1.4]
	var got: Array = []
	for s: float in scales:
		got.append(Gestures.pinch_direction(s))
	check(got == ["none", "none", "none", "out", "out", "none", "none", "in", "in"], "pinch_direction of NaN, -1, 0, .87, .88, 1, 1.11, 1.12, 1.4: none none none out out none none in in")
	check(Gestures.pinch_direction(INF) == "none", "an infinite scale is none")


func _taps() -> void:
	var g: Gestures = Gestures.new()
	var r: Array[Dictionary] = _stroke(g, Vector2(100, 200), [], Vector2(100, 200))
	check(_kinds(r) == ["tap"] and r[0]["pos"] == Vector2(100, 200), "a touch down and up in place is a tap, at its position")
	check(r[0].keys().size() == 4 and r[0].has("dir") and r[0].has("scale") and r[0]["dir"] == "" and r[0]["scale"] == 1.0, "a result is {kind, pos, dir, scale}")
	r = _stroke(g, Vector2(100, 200), [Vector2(105, 205), Vector2(109, 200)], Vector2(110, 200))
	check(_kinds(r) == ["tap"], "10 px away is still a tap (the console's lockPx)")
	r = _stroke(g, Vector2(100, 200), [Vector2(111, 200)], Vector2(111, 200))
	check(not _kinds(r).has("tap"), "11 px is not")
	r = _stroke(g, Vector2(5, 5), [], Vector2(5, 5))
	check(_kinds(r) == ["tap"], "and the next press is fresh")
	check(_touch(g, 0, Vector2(50, 50), true).is_empty() and _touch(g, 0, Vector2(50, 50), false).size() == 1, "a press that goes nowhere is a tap, whatever its length: no clock, no hold")
	var scaled: Gestures = Gestures.new()
	scaled.lock_px = 20.0
	check(_kinds(_stroke(scaled, Vector2(0, 0), [], Vector2(18, 0))) == ["tap"], "the host scales the threshold (lock_px 20)")


func _drags() -> void:
	var g: Gestures = Gestures.new()
	var seq: Array[Dictionary] = []
	seq.append_array(_touch(g, 0, Vector2(200, 300), true))
	seq.append_array(_move(g, 0, Vector2(195, 302)))
	check(seq.is_empty(), "within 10 px: no drag, no axis yet")
	var start: Array[Dictionary] = _move(g, 0, Vector2(120, 305))
	check(_kinds(start) == ["drag:start"] and start[0]["axis"] == "x" and start[0]["dir"] == "left", "80 px across: the axis locks to x, once")
	check(start[0]["origin"] == Vector2(200, 300) and start[0]["delta"] == Vector2(-80, 5) and is_equal_approx(start[0]["along"], -80.0) and start[0]["step"] == Vector2(-80, 5), "it carries the press origin, the delta since the press, the step and the along part")
	var more: Array[Dictionary] = _move(g, 0, Vector2(110, 360))
	check(_kinds(more) == ["drag:move"] and more[0]["axis"] == "x" and more[0]["step"] == Vector2(-10, 55), "then moves, the axis staying x however the finger wanders")
	var end: Array[Dictionary] = _touch(g, 0, Vector2(185, 300), false)
	check(_kinds(end) == ["drag:end"] and end[0]["dir"] == "left" and absf(float(end[0]["along"])) < 40.0, "released short of 40 px along: the drag ends (the turn springs back), no swipe and no tap")
	var y: Gestures = Gestures.new()
	_touch(y, 0, Vector2(200, 300), true)
	var down: Array[Dictionary] = _move(y, 0, Vector2(205, 250))
	check(down[0]["axis"] == "y" and down[0]["dir"] == "up", "a dominant vertical move locks y (the finger went up)")
	var pan: Array[Dictionary] = _move(y, 0, Vector2(205, 340))
	check(pan[0]["dir"] == "down" and pan[0]["origin"] == Vector2(200, 300), "its direction follows the finger past the press; the host tells a pan from a turn by `origin`")
	var tie: Gestures = Gestures.new()
	_touch(tie, 0, Vector2(0, 0), true)
	check(_move(tie, 0, Vector2(30, 30))[0]["axis"] == "x", "a tie goes to x")


func _swipes() -> void:
	var cases: Array = [[Vector2(-60, 0), "left"], [Vector2(60, 0), "right"], [Vector2(0, -60), "up"], [Vector2(0, 60), "down"], [Vector2(-40, 5), "left"], [Vector2(8, -45), "up"]]
	var ok: bool = true
	for c: Array in cases:
		var g: Gestures = Gestures.new()
		var from: Vector2 = Vector2(200, 400)
		var r: Array[Dictionary] = _stroke(g, from, [from + c[0] * 0.5], from + c[0])
		ok = ok and _kinds(r) == ["drag:start", "swipe:end"] and r[1]["dir"] == c[1] and r[1]["pos"] == from + c[0]
	check(ok, "pushed left, right, up, down by 40 px or more: a swipe in that direction (left 60 / right 60 / up 60 / down 60 / left 40 / up 45)")
	var g2: Gestures = Gestures.new()
	var thirty: Array[Dictionary] = _stroke(g2, Vector2(200, 400), [Vector2(200, 415)], Vector2(200, 430))
	check(_kinds(thirty) == ["drag:start", "drag:end"], "30 px springs back: not a swipe, not a tap")
	var g3: Gestures = Gestures.new()
	check(_kinds(_stroke(g3, Vector2(200, 400), [Vector2(200, 430)], Vector2(200, 439.5))) == ["drag:start", "drag:end"], "39.5 px is under the line")
	var g4: Gestures = Gestures.new()
	check(_kinds(_stroke(g4, Vector2(200, 400), [Vector2(200, 430)], Vector2(200, 440))) == ["drag:start", "swipe:end"], "40 px is on it")
	var flick: Gestures = Gestures.new()
	var f: Array[Dictionary] = _stroke(flick, Vector2(200, 400), [], Vector2(120, 410))
	check(_kinds(f) == ["swipe:end"] and f[0]["dir"] == "left", "a quick flick with no move in between: its axis is the dominant one at release")
	var between: Gestures = Gestures.new()
	check(_stroke(between, Vector2(200, 400), [], Vector2(215, 400)).is_empty(), "15 px with no move event is neither a tap nor a swipe")
	var scaled: Gestures = Gestures.new()
	scaled.move_px = 80.0
	check(_kinds(_stroke(scaled, Vector2(0, 0), [Vector2(60, 0)], Vector2(60, 0))) == ["drag:start", "drag:end"] and _kinds(_stroke(scaled, Vector2(0, 0), [Vector2(60, 0)], Vector2(81, 0))) == ["drag:start", "swipe:end"],
		"the host scales the swipe (move_px 80)")
	var back: Gestures = Gestures.new()
	var round_trip: Array[Dictionary] = _stroke(back, Vector2(200, 400), [Vector2(100, 400)], Vector2(205, 400))
	check(_kinds(round_trip) == ["drag:start", "drag:end"], "dragged out and back to the start: it ends, it is not a tap")


func _pinches() -> void:
	var g: Gestures = Gestures.new()
	_touch(g, 0, Vector2(100, 400), true)
	var second: Array[Dictionary] = _touch(g, 1, Vector2(200, 400), true)
	check(second.is_empty(), "the second finger down says nothing")
	check(_move(g, 1, Vector2(190, 400)).is_empty() and _move(g, 1, Vector2(189, 400)).is_empty(), "90 and 89 of 100: not yet")
	var fired: Array[Dictionary] = _move(g, 1, Vector2(188, 400))
	check(_kinds(fired) == ["pinch"] and fired[0]["dir"] == "out" and is_equal_approx(fired[0]["scale"], 0.88) and fired[0]["pos"] == Vector2(144, 400), "88 of 100: pinch out, scale .88, at the midpoint")
	check(_move(g, 1, Vector2(120, 400)).is_empty() and _move(g, 1, Vector2(300, 400)).is_empty(), "once per gesture: moving further, or the other way, fires nothing more")
	check(_touch(g, 1, Vector2(300, 400), false).is_empty() and _touch(g, 0, Vector2(100, 400), false).is_empty(), "and lifting the fingers gives no tap")
	var h: Gestures = Gestures.new()
	_touch(h, 0, Vector2(100, 400), true)
	_touch(h, 1, Vector2(200, 400), true)
	_move(h, 1, Vector2(210, 400))
	var spread: Array[Dictionary] = _move(h, 0, Vector2(86, 400))
	check(_kinds(spread) == ["pinch"] and spread[0]["dir"] == "in" and is_equal_approx(spread[0]["scale"], 1.24), "a spread to 1.24: pinch in")
	_touch(h, 0, Vector2(86, 400), false)
	var lone: Array[Dictionary] = _move(h, 1, Vector2(300, 400))
	check(lone.is_empty() and _touch(h, 1, Vector2(300, 400), false).is_empty(), "one finger left after a pinch: no drag, no tap")
	var next: Array[Dictionary] = _stroke(h, Vector2(10, 10), [], Vector2(10, 10))
	check(_kinds(next) == ["tap"], "and a new press afterwards is fresh")
	var cancel: Gestures = Gestures.new()
	var seq: Array[Dictionary] = []
	seq.append_array(_touch(cancel, 0, Vector2(100, 400), true))
	seq.append_array(_move(cancel, 0, Vector2(100, 450)))
	seq.append_array(_touch(cancel, 1, Vector2(200, 400), true))
	check(_kinds(seq) == ["drag:start", "drag:cancel"], "a second finger arriving cancels the first one's drag (the turn springs back)")
	var limited: Gestures = Gestures.new()
	limited.pinch_allowed = PackedStringArray(["in"])
	_touch(limited, 0, Vector2(100, 400), true)
	_touch(limited, 1, Vector2(200, 400), true)
	check(_move(limited, 1, Vector2(150, 400)).is_empty(), "a direction the host does not take is skipped")
	var later: Array[Dictionary] = _move(limited, 1, Vector2(230, 400))
	check(_kinds(later) == ["pinch"] and later[0]["dir"] == "in", "and not used up: the other direction still fires")
	var zero: Gestures = Gestures.new()
	_touch(zero, 0, Vector2(100, 100), true)
	_touch(zero, 1, Vector2(100, 100), true)
	check(_move(zero, 1, Vector2(300, 100)).is_empty(), "two touches on one point have no distance to change: no pinch")
	var three: Gestures = Gestures.new()
	_touch(three, 0, Vector2(100, 400), true)
	_touch(three, 1, Vector2(200, 400), true)
	_touch(three, 2, Vector2(300, 400), true)
	check(_move(three, 1, Vector2(150, 400)).is_empty(), "a third finger ends the pinch: nothing")


func _mouse() -> void:
	var g: Gestures = Gestures.new()
	check(_button(g, Vector2(50, 60), MOUSE_BUTTON_LEFT, true).is_empty(), "a left press says nothing")
	var tap: Array[Dictionary] = _button(g, Vector2(50, 60), MOUSE_BUTTON_LEFT, false)
	check(_kinds(tap) == ["tap"] and tap[0]["pos"] == Vector2(50, 60), "released in place: a tap")
	_button(g, Vector2(300, 300), MOUSE_BUTTON_LEFT, true)
	var moved: Array[Dictionary] = _motion(g, Vector2(250, 300))
	var swipe: Array[Dictionary] = _button(g, Vector2(240, 300), MOUSE_BUTTON_LEFT, false)
	check(_kinds(moved) == ["drag:start"] and _kinds(swipe) == ["swipe:end"] and swipe[0]["dir"] == "left", "pressed, dragged 60 px left, released: a swipe left")
	check(_motion(g, Vector2(10, 10)).is_empty(), "a mouse that moves with no button down does nothing")
	check(_button(g, Vector2(5, 5), MOUSE_BUTTON_RIGHT, true).is_empty(), "the right button does nothing")
	var out: Array[Dictionary] = _button(g, Vector2(5, 5), MOUSE_BUTTON_WHEEL_DOWN, true, true)
	check(_kinds(out) == ["pinch"] and out[0]["dir"] == "out" and is_equal_approx(out[0]["scale"], exp(-1.0)), "ctrl + wheel down: pinch out (scale exp(-1))")
	var back: Array[Dictionary] = _button(g, Vector2(5, 5), MOUSE_BUTTON_WHEEL_UP, true, true)
	check(_kinds(back) == ["pinch"] and back[0]["dir"] == "in", "ctrl + wheel up: pinch in")
	check(_button(g, Vector2(5, 5), MOUSE_BUTTON_WHEEL_UP, false, true).is_empty(), "the release of a wheel notch says nothing")
	var only_in: Gestures = Gestures.new()
	only_in.pinch_allowed = PackedStringArray(["in"])
	check(_button(only_in, Vector2.ZERO, MOUSE_BUTTON_WHEEL_DOWN, true, true).is_empty() and _kinds(_button(only_in, Vector2.ZERO, MOUSE_BUTTON_WHEEL_UP, true, true)) == ["pinch"], "ctrl + wheel honours pinch_allowed")
	var dirs: Array = []
	for b: int in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_RIGHT, MOUSE_BUTTON_WHEEL_LEFT]:
		var w: Array[Dictionary] = _button(g, Vector2(7, 7), b, true)
		dirs.append(String(w[0]["kind"]) + ":" + String(w[0]["dir"]))
	check(dirs == ["wheel:up", "wheel:down", "wheel:left", "wheel:right"], "the wheel without ctrl pushes the content up / down / left / right, as the console's turnTo does")
	check(_button(g, Vector2(7, 7), MOUSE_BUTTON_WHEEL_RIGHT, true, true).is_empty(), "ctrl + a sideways wheel is nothing")


func _sources() -> void:
	var g: Gestures = Gestures.new()
	_touch(g, 0, Vector2(100, 100), true)
	check(_button(g, Vector2(300, 300), MOUSE_BUTTON_LEFT, true).is_empty() and _button(g, Vector2(300, 300), MOUSE_BUTTON_LEFT, false).is_empty(), "while a touch is down the mouse is ignored")
	check(_kinds(_touch(g, 0, Vector2(100, 100), false)) == ["tap"], "and the touch still ends as one tap")
	var e: Gestures = Gestures.new()
	var emulated: Array[Dictionary] = []
	emulated.append_array(_button(e, Vector2(100, 100), MOUSE_BUTTON_LEFT, true, false, InputEvent.DEVICE_ID_EMULATION))
	emulated.append_array(_touch(e, 0, Vector2(100, 100), true))
	emulated.append_array(_motion(e, Vector2(190, 100), InputEvent.DEVICE_ID_EMULATION))
	emulated.append_array(_move(e, 0, Vector2(190, 100)))
	emulated.append_array(_button(e, Vector2(190, 100), MOUSE_BUTTON_LEFT, false, false, InputEvent.DEVICE_ID_EMULATION))
	emulated.append_array(_touch(e, 0, Vector2(190, 100), false))
	check(_kinds(emulated) == ["drag:start", "swipe:end"], "a mouse emulated from a touch (device -1) never counts twice")
	var m: Gestures = Gestures.new()
	_button(m, Vector2(10, 10), MOUSE_BUTTON_LEFT, true)
	check(_touch(m, 0, Vector2(50, 50), true).is_empty() and _touch(m, 0, Vector2(50, 50), false).is_empty(), "while the mouse is down a touch is ignored")
	check(_kinds(_button(m, Vector2(10, 10), MOUSE_BUTTON_LEFT, false)) == ["tap"], "and the mouse press still ends as one tap")
	var c: Gestures = Gestures.new()
	_touch(c, 0, Vector2(0, 0), true)
	_move(c, 0, Vector2(0, 60))
	var cut: Array[Dictionary] = c.cancel()
	check(_kinds(cut) == ["drag:cancel"] and _touch(c, 0, Vector2(0, 60), false).is_empty(), "cancel() ends a drag the host follows and forgets the press")
	check(c.cancel().is_empty(), "and cancelling nothing is nothing")


func _fuzz() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261005
	var correct: bool = true
	for i in range(1000):
		var g := Gestures.new()
		var origin := Vector2(rng.randf_range(0, 400), rng.randf_range(0, 800))
		var delta := Vector2(rng.randf_range(-100, 100), rng.randf_range(-100, 100))
		var rs: Array[Dictionary] = _stroke(g, origin, [origin + delta * 0.5], origin + delta)
		var reach: float = maxf(absf(delta.x), absf(delta.y))
		var started: bool = reach * 0.5 > 10.0
		var expected: Array = ["drag:start"] if started else []
		if reach >= 40.0:
			expected.append("swipe:end")
		elif started:
			expected.append("drag:end")
		elif reach <= 10.0:
			expected.append("tap")
		correct = correct and _kinds(rs) == expected
		for r in rs:
			correct = correct and r.scale == 1.0
			if r.kind == "tap":
				correct = correct and r.pos.distance_to(origin + delta) < 0.001 and r.dir == ""
			else:
				var factor: float = 0.5 if r.phase == "start" else 1.0
				var axis: String = "x" if absf(delta.x) >= absf(delta.y) else "y"
				var along: float = delta.x if axis == "x" else delta.y
				var direction: String = ("right" if along > 0 else "left") if axis == "x" else ("down" if along > 0 else "up")
				correct = correct and r.axis == axis and r.dir == direction and r.origin == origin
				correct = correct and r.pos.distance_to(origin + delta * factor) < 0.001 and r.delta.distance_to(delta * factor) < 0.001
				correct = correct and absf(r.along - along * factor) < 0.001 and r.step.distance_to(delta * 0.5) < 0.001
		correct = correct and _move(g, 0, origin).is_empty()
	check(correct, "1000 seeded strokes match independent thresholds, kind, axis, direction, positions, delta, step, along and reset")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
