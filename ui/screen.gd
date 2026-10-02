extends Control
## THE SCREEN (s6 screen): one phone screen, three bands top to bottom
## (interface.layout.order, screen.bands):
##   dials  88 px   ui/dials_band.gd   human | world | hexy + the gear
##   scene  fills   ui/cube_view.gd    the cube, the active face inside it
##   chat   150 px  ui/chat_band.gd    line · card · prompt
## Phone first: the bands are drawn for a 400 px column and scaled by
## u = min(column / 400, height / 890); the column is at most 720 logical px
## wide and centred, so the Fold's wide inner display shows the phone column,
## not a stretched one.
## The screen holds no state of its own: it draws the model it is handed
## (scripts/integration/screen_model.gd, built by the shell) and hands every
## gesture back to it. Keys 1-8 jump to that state (interface.keys).

const Kit = preload("res://ui/kit.gd")
const DialsBand = preload("res://ui/dials_band.gd")
const CubeView = preload("res://ui/cube_view.gd")
const ChatBand = preload("res://ui/chat_band.gd")

const DESIGN_W: float = 400.0
const DESIGN_H: float = 890.0
const MAX_W: float = 720.0
const DIALS_H: float = 88.0
const CHAT_H: float = 150.0

var model: Object = null
var dials: Control
var cube: Control
var chat: Control
var u: float = 1.0
var column: Rect2 = Rect2()


func _init() -> void:
	name = "Screen"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	dials = DialsBand.new()
	dials.name = "Dials"
	cube = CubeView.new()
	cube.name = "Scene"
	chat = ChatBand.new()
	chat.name = "Chat"
	for c in [dials, cube, chat]:
		add_child(c)
	dials.set("on_gesture", gesture)
	cube.set("on_gesture", gesture)
	chat.set("on_gesture", gesture)
	set_process(false)


func bind(p_model: Object) -> void:
	model = p_model
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		refresh()


func layout() -> void:
	var w: float = minf(size.x, MAX_W)
	u = maxf(0.25, minf(w / DESIGN_W, size.y / DESIGN_H))
	column = Rect2(Vector2((size.x - w) / 2.0, 0), Vector2(w, size.y))
	var dh: float = DIALS_H * u
	var ch: float = CHAT_H * u
	dials.position = column.position
	dials.size = Vector2(w, dh)
	chat.position = column.position + Vector2(0, size.y - ch)
	chat.size = Vector2(w, ch)
	cube.position = column.position + Vector2(0, dh)
	cube.size = Vector2(w, maxf(0.0, size.y - dh - ch))
	chat.call("layout", u)


## Redraw every band from the model, at `now_ms` (default: the clock).
func refresh(now_ms: int = -1) -> void:
	if model == null:
		return
	var now: int = Time.get_ticks_msec() if now_ms < 0 else now_ms
	layout()
	dials.call("show_view", model.call("dials_view"), u)
	cube.call("show_view", model.call("cube_view"), int(model.get("state")), model.call("face_view"), u,
		float(model.call("turn_progress", now)), int(model.get("turn_axis")))
	chat.call("show_view", model.call("chat_line", now), model.call("card_view"))
	set_process(now < int(model.call("busy_until")) + 50)
	queue_redraw()


## While something moves (the turn, a timed chat line) only that is redrawn:
## the cube's squash and the chat line. The views and the face are rebuilt on
## a tick or a gesture (refresh), never per frame.
func _process(_dt: float) -> void:
	animate(Time.get_ticks_msec())


func animate(now_ms: int) -> void:
	if model == null:
		return
	cube.call("set_turn", float(model.call("turn_progress", now_ms)), int(model.get("turn_axis")))
	chat.call("show_line", model.call("chat_line", now_ms))
	if now_ms >= int(model.call("busy_until")) + 50:
		set_process(false)


## Every gesture of every band comes here and goes to the model.
func gesture(kind: String, arg: Variant) -> void:
	if model == null:
		return
	var now: int = Time.get_ticks_msec()
	match kind:
		"dial":
			model.call("tap_dial", int(arg), now)
		"hold_dial":
			model.call("hold_dial", int(arg), now)
		"gear":
			model.call("gear", now)
		"corner":
			model.call("tap_corner", String(arg), now)
		"hold_corner":
			model.call("hold_corner", String(arg), now)
		"release_corner":
			model.call("release_corner")
		"edge":
			model.call("tap_edge", int(arg), now)
		"swipe_edge":
			model.call("swipe_edge", int(arg), now)
		"swipe":
			model.call("swipe", (arg as Vector2).x, (arg as Vector2).y, now, u)
		"double_tap":
			model.call("double_tap", now)
		"long_press":
			model.call("long_press", now)
		"centre":
			model.call("centre_tap", now)
		"empty_face":
			model.call("raise_card", now)
		"face":
			_face_action(arg as Dictionary, now)
		"chat_line":
			model.call("tap_chat_line", now)
		"card_accept":
			model.call("card_accept", now)
		"card_dismiss":
			model.call("card_dismiss", now)
		"send":
			model.call("send", String(arg), now)
	refresh(now)


func _face_action(a: Dictionary, now: int) -> void:
	match String(a.get("do", "")):
		"strut":
			model.call("tap_strut", int(a["i"]), now)
		"tile":
			var r: Dictionary = model.call("tap_tile", int(a["i"]), now)
			if r.get("focus_prompt", false):
				chat.call("focus_prompt")
		"line":
			model.call("tap_line", String(a["who"]), int(a["i"]), now)
		"neighbour":
			model.call("tap_neighbour", int(a["i"]), now)
		"out_row":
			model.call("tap_out_row", int(a["i"]), now)
		"centre":
			model.call("centre_tap", now)
		"absent":
			model.call("tap_absent", now)
		"say":
			model.call("say", String(a["text"]), now)


func _unhandled_input(event: InputEvent) -> void:
	if model == null or not (event is InputEventKey) or not (event as InputEventKey).pressed:
		return
	var k: Key = (event as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_8:
		model.call("key", int(k - KEY_1) + 1, Time.get_ticks_msec())
		refresh()
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Kit.BG, true)
