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
	for width in [412.0, 360.0]:
		var field_view: Control = ChatStream.new()
		root.add_child(field_view)
		field_view.size = Vector2(width, 176.0)
		field_view.set_drops([{"id": 8, "kind": "name", "text": "What should I call you?", "field": "Your name", "buttons": ["Save", "Discard"]}])
		await process_frame
		await process_frame
		var field: LineEdit = field_view._field
		var field_rect: Rect2 = Rect2(field.position, field.size)
		var drop_rect: Rect2 = field_view.row_rect(8)
		var buttons: Array = field_view._buttons
		var button_clear: bool = true
		for item in buttons:
			button_clear = button_clear and not field_rect.intersects(item.rect)
		var field_min_height: float = field.get_combined_minimum_size().y
		var text_row_bottom: float = drop_rect.position.y + maxf(24.0, float(field_view._rows[0].text_lines.size()) * 16.0 + 8.0)
		_check(field.visible and field.placeholder_text == "Your name", "24 open name field is placed and labeled %s" % width)
		_check(field_rect.position.x == 21.0 and field_rect.end.x == width - 21.0 and field_rect.size.y == field_min_height and field_rect.size.y >= 26.0, "24 name field matches its minimum %s" % width)
		_check(field_rect.position.x >= 0.0 and field_rect.position.y >= 0.0 and field_rect.end.x <= width and field_rect.end.y <= 176.0, "24 name field inside control %s" % width)
		var first_button_y: float = drop_rect.end.y
		for item in buttons:
			first_button_y = minf(first_button_y, item.rect.position.y)
		_check(field_rect.position.y >= text_row_bottom + 3.0 and field_rect.end.y <= first_button_y - 3.0 and button_clear, "24 name field clears text and first button row %s" % width)
		_check(field.text_changed.is_connected(field_view._on_field_text), "24 name field listens for edits %s" % width)
		var submitted: Array = []
		field_view.drop_pressed.connect(func(id, label): submitted.append([id, label]))
		field.text_submitted.emit("Mira")
		_check(submitted == [[8, "Save"]], "24 name field submission accepts its own drop %s" % width)
		var emitted: Array = []
		field_view.drop_field.connect(func(id: Variant, value: String): emitted.append([id, value]))
		field.text = "Mira"
		field.text_changed.emit("Mira")
		_check(emitted == [[8, "Mira"]], "24 first name edit emits once %s" % width)
		field.text = "Mira Chen"
		field.text_changed.emit("Mira Chen")
		_check(emitted == [[8, "Mira"], [8, "Mira Chen"]], "24 second name edit emits new value %s" % width)
		field_view.set_drops([{"id": 8, "kind": "name", "text": "What should I call you?", "field": "Your name", "buttons": ["Save"], "done": true}])
		_check(not field.visible, "24 closed name drop hides its field %s" % width)
		field.text = "Ignored"
		field.text_changed.emit("Ignored")
		_check(emitted == [[8, "Mira"], [8, "Mira Chen"]], "24 closed name drop emits nothing %s" % width)
		field_view.free()
	var wrap_view: Control = ChatStream.new()
	root.add_child(wrap_view)
	wrap_view.size = Vector2(360.0, 176.0)
	wrap_view.set_drops([{"id": 9, "kind": "name", "text": "What should I call you?", "field": "Your name", "buttons": ["Save this name", "Discard this name", "Use another name", "Keep editing"]}])
	await process_frame
	await process_frame
	var wrap_field: LineEdit = wrap_view._field
	var wrap_rect: Rect2 = Rect2(wrap_field.position, wrap_field.size)
	var wrap_drop: Rect2 = wrap_view.row_rect(9)
	var wrap_first_button_y: float = wrap_drop.end.y
	for item in wrap_view._buttons:
		wrap_first_button_y = minf(wrap_first_button_y, item.rect.position.y)
	var wrap_text_bottom: float = wrap_drop.position.y + maxf(24.0, float(wrap_view._rows[0].text_lines.size()) * 16.0 + 8.0)
	_check(wrap_view._button_row_count(["Save this name", "Discard this name", "Use another name", "Keep editing"], 336.0, "name") > 1, "24 long name buttons need two rows")
	_check(wrap_field.visible and wrap_rect.position.y >= wrap_text_bottom + 3.0 and wrap_rect.end.y <= wrap_first_button_y - 3.0, "24 name field sits between text and first wrapped button row")
	wrap_view.free()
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
	print(("PASS: " if ok else "FAIL: ") + name)
	if not ok:
		failed = true
		push_error(name)
