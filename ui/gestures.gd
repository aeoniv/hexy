extends RefCounted
## THE GESTURES OF THE FACES (wire-k): one recogniser, fed raw input events,
## answering plain results. A port of the console's pointer handlers in
## engine.ts (lockPx 10, movePx 40, the pinch) and gesture.ts (pinchDirection).
##
## It holds no app state and reads no clock: a press that goes nowhere is a
## tap whatever its length (the drawings have no hold, D13). It is fed
## InputEventScreenTouch and InputEventScreenDrag (two touches make a pinch,
## from the change of their distance: InputEventMagnifyGesture is not relied
## on) and, on a desktop, the left mouse button, its motion and the wheel.
## One press belongs to one source: while a touch is down the mouse is ignored
## and the other way round, so an emulated mouse from a touch (device -1) never
## counts twice.
##
## feed(event) returns the results of that event (usually none), each a
## dictionary with the same four keys:
##   kind    "tap" | "swipe" | "drag" | "pinch" | "wheel"
##   pos     where it happened, in the event's own coordinates (a pinch: the midpoint)
##   dir     a swipe / drag: "left" | "right" | "up" | "down", the way the finger
##           (the content) went; a pinch: "in" | "out"; a wheel: the way the content
##           is pushed; else ""
##   scale   a pinch: the distance now over the distance at the start; else 1.0
## and, for a drag or a swipe, also origin, delta (since the press), step
## (since the last event), along (the dominant axis' part of delta), axis
## ("x" | "y") and phase ("start" | "move" | "end" | "cancel").
##
##   tap     released within lock_px of where it began
##   drag    the finger went more than lock_px: the axis locks to the dominant one.
##           phase "start" (once, with the first move), "move", then "end" when
##           the drag stops short (the cube springs back; a pan stops), or
##           "cancel" when a second finger arrives or cancel() is called
##   swipe   a drag released with along >= move_px: the turn completes. A drag
##           ends in exactly one of swipe, "end" or "cancel"
##   pinch   two touches: once per gesture, when their distance first reaches
##           pinch_out_at (<= 0.88: "out") or pinch_in_at (>= 1.12: "in") of the
##           start. A direction not in pinch_allowed is skipped, not used up.
##           On a desktop ctrl + wheel stands in (scale = exp(-deltaY / 100))
##   wheel   the wheel without ctrl: one result per notch; the host holds it off
##
## The host sets lock_px / move_px (scaled by its unit) and pinch_allowed. A
## drag that must pan (a honeycomb) and not turn the cube is told apart by the
## host from `origin`.

const LOCK_PX: float = 10.0
const MOVE_PX: float = 40.0
const PINCH_OUT_AT: float = 0.88
const PINCH_IN_AT: float = 1.12
## One wheel notch, as the console's deltaY (a browser's notch is about 100).
const WHEEL_NOTCH: float = 100.0

var lock_px: float = LOCK_PX
var move_px: float = MOVE_PX
var pinch_out_at: float = PINCH_OUT_AT
var pinch_in_at: float = PINCH_IN_AT
## The pinch directions the host takes now ("in", "out"); the others are skipped.
var pinch_allowed: PackedStringArray = PackedStringArray(["in", "out"])

var _src: String = ""
var _touches: Dictionary = {}
var _active: bool = false
var _dead: bool = false
var _origin: Vector2 = Vector2.ZERO
var _last: Vector2 = Vector2.ZERO
var _axis: String = ""
var _pinch_start: float = 0.0
var _pinch_used: bool = false


## "out" at or under pinch_out_at, "in" at or over pinch_in_at, else "none";
## not finite or not above zero: "none". `out` / `in` are the console's names for
## the fingers coming together / apart.
static func pinch_direction(scale: float, out_at: float = PINCH_OUT_AT, in_at: float = PINCH_IN_AT) -> String:
	if not is_finite(scale) or scale <= 0.0:
		return "none"
	if scale <= out_at:
		return "out"
	if scale >= in_at:
		return "in"
	return "none"


## The results of one input event.
func feed(event: InputEvent) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if event is InputEventScreenTouch:
		_on_touch(event as InputEventScreenTouch, out)
	elif event is InputEventScreenDrag:
		_on_drag(event as InputEventScreenDrag, out)
	elif event is InputEventMouseButton:
		_on_button(event as InputEventMouseButton, out)
	elif event is InputEventMouseMotion:
		_on_motion(event as InputEventMouseMotion, out)
	return out


## Ends a drag the host is following ("cancel"), forgets the press and the touches.
func cancel() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_cancel_drag(out)
	_reset()
	return out


# --- touch ---------------------------------------------------------------------------

func _on_touch(e: InputEventScreenTouch, out: Array[Dictionary]) -> void:
	if _src == "mouse":
		return
	if e.pressed:
		_touches[e.index] = e.position
		if _touches.size() == 1:
			_src = "touch"
			_begin(e.position)
		elif _touches.size() == 2:
			_cancel_drag(out)
			_active = false
			_dead = true
			_pinch_start = _distance()
			_pinch_used = false
		return
	if not _touches.has(e.index):
		return
	_touches.erase(e.index)
	if _touches.size() >= 1:
		_pinch_start = 0.0
		return
	if _active and not _dead:
		_finish(e.position, out)
	_reset()


func _on_drag(e: InputEventScreenDrag, out: Array[Dictionary]) -> void:
	if _src != "touch" or not _touches.has(e.index):
		return
	_touches[e.index] = e.position
	if _touches.size() == 2:
		_pinch_step(out)
	elif _touches.size() == 1 and _active and not _dead:
		_move(e.position, out)


func _pinch_step(out: Array[Dictionary]) -> void:
	if _pinch_start <= 0.0 or _pinch_used:
		return
	var scale: float = _distance() / _pinch_start
	var dir: String = pinch_direction(scale, pinch_out_at, pinch_in_at)
	if dir == "none" or not pinch_allowed.has(dir):
		return
	_pinch_used = true
	var pts: Array = _touches.values()
	out.append(_result("pinch", (Vector2(pts[0]) + Vector2(pts[1])) / 2.0, dir, scale))


func _distance() -> float:
	var pts: Array = _touches.values()
	if pts.size() < 2:
		return 0.0
	return Vector2(pts[0]).distance_to(Vector2(pts[1]))


# --- mouse ---------------------------------------------------------------------------

func _on_button(e: InputEventMouseButton, out: Array[Dictionary]) -> void:
	if e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if e.button_index == MOUSE_BUTTON_LEFT:
		if e.pressed:
			if _src != "":
				return
			_src = "mouse"
			_begin(e.position)
		elif _src == "mouse":
			if _active:
				_finish(e.position, out)
			_reset()
		return
	if not e.pressed:
		return
	var notch: float = 0.0
	var dir: String = ""
	match e.button_index:
		MOUSE_BUTTON_WHEEL_DOWN:
			notch = WHEEL_NOTCH
			dir = "up"
		MOUSE_BUTTON_WHEEL_UP:
			notch = -WHEEL_NOTCH
			dir = "down"
		MOUSE_BUTTON_WHEEL_RIGHT:
			dir = "left"
		MOUSE_BUTTON_WHEEL_LEFT:
			dir = "right"
		_:
			return
	if e.ctrl_pressed:
		if notch == 0.0:
			return
		var scale: float = exp(-notch * maxf(e.factor, 0.01) / 100.0)
		var pdir: String = pinch_direction(scale, pinch_out_at, pinch_in_at)
		if pdir != "none" and pinch_allowed.has(pdir):
			out.append(_result("pinch", e.position, pdir, scale))
		return
	out.append(_result("wheel", e.position, dir, 1.0))


func _on_motion(e: InputEventMouseMotion, out: Array[Dictionary]) -> void:
	if _src != "mouse" or not _active or e.device == InputEvent.DEVICE_ID_EMULATION:
		return
	_move(e.position, out)


# --- one pointer ---------------------------------------------------------------------

func _begin(pos: Vector2) -> void:
	_active = true
	_dead = false
	_origin = pos
	_last = pos
	_axis = ""


func _move(pos: Vector2, out: Array[Dictionary]) -> void:
	var d: Vector2 = pos - _origin
	var phase: String = "move"
	if _axis == "":
		if maxf(absf(d.x), absf(d.y)) <= lock_px:
			return
		_axis = "x" if absf(d.x) >= absf(d.y) else "y"
		phase = "start"
	out.append(_drag_result("drag", phase, pos))
	_last = pos


func _finish(pos: Vector2, out: Array[Dictionary]) -> void:
	var d: Vector2 = pos - _origin
	var reach: float = maxf(absf(d.x), absf(d.y))
	# A quick flick may bring no move: its axis is the dominant one at release.
	if _axis == "" and reach >= move_px:
		_axis = "x" if absf(d.x) >= absf(d.y) else "y"
	if _axis != "":
		var done: bool = absf(_along(d)) >= move_px and _dir_of(d) != ""
		out.append(_drag_result("swipe" if done else "drag", "end", pos))
		return
	if reach <= lock_px:
		out.append(_result("tap", pos, "", 1.0))


func _cancel_drag(out: Array[Dictionary]) -> void:
	if _active and _axis != "":
		out.append(_drag_result("drag", "cancel", _last))
	_axis = ""


func _reset() -> void:
	_src = ""
	_touches.clear()
	_active = false
	_dead = false
	_axis = ""
	_pinch_start = 0.0
	_pinch_used = false


func _along(d: Vector2) -> float:
	return d.x if _axis == "x" else d.y


func _dir_of(d: Vector2) -> String:
	var along: float = _along(d)
	if along == 0.0:
		return ""
	if _axis == "x":
		return "left" if along < 0.0 else "right"
	return "up" if along < 0.0 else "down"


func _drag_result(kind: String, phase: String, pos: Vector2) -> Dictionary:
	var d: Vector2 = pos - _origin
	var r: Dictionary = _result(kind, pos, _dir_of(d), 1.0)
	r["phase"] = phase
	r["axis"] = _axis
	r["origin"] = _origin
	r["delta"] = d
	r["step"] = pos - _last
	r["along"] = _along(d)
	return r


static func _result(kind: String, pos: Vector2, dir: String, scale: float) -> Dictionary:
	return {"kind": kind, "pos": pos, "dir": dir, "scale": scale}
