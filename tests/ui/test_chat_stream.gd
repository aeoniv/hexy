extends SceneTree
## Console cases 23-24: 176 high chat row at 412 and 360 widths.

const ChatStream = preload("res://ui/chat_stream.gd")
var failed: bool = false


func _initialize() -> void:
	for width in [412.0, 360.0]:
		var view: Control = ChatStream.new()
		root.add_child(view)
		view.size = Vector2(width, 176.0)
		view.set_drops([
			{"id": 1, "kind": "line", "text": "A first line", "sub": [], "buttons": []},
			{"id": 2, "kind": "me", "text": "hello", "sub": [], "buttons": []},
			{"id": 3, "kind": "permission", "text": "Let Hexy sense", "sub": ["only during a skill"], "buttons": ["Allow all"]},
		])
		var a: Rect2 = view.row_rect(1)
		var own: Rect2 = view.row_rect(2)
		var newest: Rect2 = view.row_rect(3)
		_check(view.clip_contents, "23 clipped")
		for id in [1, 2, 3]:
			var r: Rect2 = view.row_rect(id)
			_check(r.position.x >= 0.0 and r.end.x <= width and r.position.y >= 0.0 and r.end.y <= 176.0, "23 row fully inside %s" % width)
		_check(newest.position.y > own.position.y and newest.end.y > own.end.y, "24 newest lowest")
		_check(own.position.x > a.position.x, "24 own right")
		_check(view._top_fade_alpha(0) == 1.0 and view._top_fade_alpha(11) > 0.0 and view._top_fade_alpha(11) < view._top_fade_alpha(10), "23 fade covers top twelve pixels")
		var folded: Array = []
		var pressed: Array = []
		view.drop_folded.connect(func(id: Variant): folded.append(id))
		view.drop_pressed.connect(func(id: Variant, label: String): pressed.append([id, label]))
		var p: Vector2 = newest.position + Vector2(20.0, 15.0)
		_swipe(view, p, 20.0)
		_check(folded.is_empty(), "23 short swipe")
		_swipe(view, p, 70.0)
		_check(folded == [3], "23 long swipe")
		_touch_swipe(view, p, 70.0)
		_check(folded == [3, 3], "23 touch swipe")
		_check(view._buttons.size() == 1, "23 one permission button")
		var b: Rect2 = view._buttons[0].rect
		_click(view, b.get_center())
		_check(pressed.size() == 1 and pressed[0] == [3, "Allow all"], "23 press payload")
		view.set_drops([{"id": 4, "kind": "person", "text": "A person is near", "buttons": ["Offer", "Ask for it", "Do it together", "Wave"]}])
		_check(view._buttons.size() == 4, "24 all buttons at narrow width")
		for item in view._buttons:
			_check(item.rect.position.x >= 0.0 and item.rect.end.x <= width and item.rect.position.y >= 0.0 and item.rect.end.y <= 176.0, "24 button fully within rect")
		view.free()
	await process_frame
	var field_view: Control = ChatStream.new()
	root.add_child(field_view)
	field_view.size = Vector2(360.0, 176.0)
	field_view.set_drops([{"id": 8, "kind": "name", "text": "What should I call you?", "field": "Your name", "buttons": ["Save", "Discard"]}])
	await process_frame
	_check(field_view._field.visible and field_view._field.placeholder_text == "Your name", "24 open name field is placed and labeled")
	_check(field_view._field.text_changed.is_connected(field_view._on_field_text), "24 name field listens for edits")
	_check(field_view._field.text_submitted.is_connected(field_view._on_field_text), "24 name field reports submission")
	field_view.set_drops([{"id": 8, "kind": "name", "text": "What should I call you?", "field": "Your name", "buttons": ["Save"], "done": true}])
	_check(not field_view._field.visible, "24 closed name drop hides its field")
	field_view.free()
	quit(1 if failed else 0)


func _mouse(pos: Vector2, down: bool) -> InputEventMouseButton:
	var e: InputEventMouseButton = InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.pressed = down
	return e


func _swipe(view: Control, start: Vector2, dx: float) -> void:
	view._gui_input(_mouse(start, true))
	view._gui_input(_mouse(start + Vector2(dx, 0.0), false))


func _click(view: Control, point: Vector2) -> void:
	view._gui_input(_mouse(point, true))
	view._gui_input(_mouse(point, false))


func _touch_swipe(view: Control, start: Vector2, dx: float) -> void:
	var down: InputEventScreenTouch = InputEventScreenTouch.new()
	down.pressed = true
	down.position = start
	view._gui_input(down)
	var up: InputEventScreenTouch = InputEventScreenTouch.new()
	up.position = start + Vector2(dx, 0.0)
	view._gui_input(up)


func _check(ok: bool, name: String) -> void:
	if not ok:
		failed = true
		push_error(name)
