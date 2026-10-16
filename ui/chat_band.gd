extends Control
const Style = preload("res://ui/style.gd")
## (ui1, hm1) THE CHAT, FLOATING (D120, D121): no sheet, no divider line, no
## handle. The lines (ui/chat/chat_room.gd, screen_model chat_view) float
## over the lower third of the field; at the bottom one text field, a
## rounded rectangle with a thin outline and a small send mark (lit when
## there is text). A drag up on the text field raises the history: the
## lines as a scrolling list over the field ("chat_open", the model's
## chat_open); a drag down on it, a drag down at the oldest line or a tap
## off the lines lowers it ("chat_close"). Floating, the band takes a touch
## only on the field, a line or a chip: the field under it keeps the rest.
## A typed line goes to the model's send() as before; while a card asks for
## a word (a name, ...) the field is that card's: its text goes to the card
## and Enter answers with the card's own first chip.

const Kit = preload("res://ui/kit.gd")
const ChatRoom = preload("res://ui/chat/chat_room.gd")
## The band's rows (CSS px): the sides, the gap, the text field, the bottom.
const PAD_SIDE: float = 12.0
const PAD_BOTTOM: float = 8.0
const GAP: float = 6.0
## The text field: 44 dp high, its touch 48 dp.
const PROMPT_H: float = 44.0
const SEND_R: float = 11.0
## A drag on the text field this far (CSS px) raises or lowers the history.
const DRAG_PX: float = 24.0
## The history's dim over the field (no edge: not a sheet).
const DIM: Color = Color(Style.GROUND, 0.72)

var on_gesture: Callable = Callable()
var u: float = 1.0
var room: Control
## The history raised (the model's chat_open).
var open: bool = false
var line: Dictionary = {}
## The card line whose field the text field is now ("" none) and that card's answer chip.
var field_id: String = ""
var field_label: String = ""
## Unsent words belong to their field. Opening or folding another card
## must not erase the chat draft (or a card's unfinished answer).
var _drafts: Dictionary = {}

var prompt: LineEdit
var send_button: Button
## Where a press on the text field began (INF none): a drag up raises, down lowers.
var _drag_from: Vector2 = Vector2.INF


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	room = ChatRoom.new()
	room.name = "Room"
	room.on_gesture = func(kind: String, arg: Variant): _emit(kind, arg)
	add_child(room)
	prompt = LineEdit.new()
	prompt.name = "Prompt"
	prompt.placeholder_text = ""
	prompt.text_changed.connect(func(t: String):
		_sync_send()
		if field_id != "":
			_emit("drop_field", {"id": field_id, "text": t})
		else:
			_emit("typing", t.length()))
	prompt.text_submitted.connect(func(_t: String): _send())
	# (ui1) Enter as a key too: some Android keyboards send the key and no submit.
	prompt.gui_input.connect(func(e: InputEvent):
		if e is InputEventKey and (e as InputEventKey).pressed and (e as InputEventKey).keycode in [KEY_ENTER, KEY_KP_ENTER]:
			_send()
			prompt.accept_event()
		else:
			_field_drag(e))
	prompt.focus_entered.connect(func():
		queue_redraw()
		_emit("editing", null))
	prompt.focus_exited.connect(func():
		queue_redraw()
		_emit("editing", null))
	add_child(prompt)
	send_button = Button.new()
	send_button.name = "Send"
	send_button.flat = true
	send_button.focus_mode = Control.FOCUS_NONE
	send_button.pressed.connect(_send)
	add_child(send_button)
	_style()
	_sync_send()


## The controls draw nothing of their own; the band draws the shapes.
func _style() -> void:
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
		send_button.add_theme_stylebox_override(st, empty)
	send_button.text = ""
	for st in ["normal", "focus", "read_only"]:
		prompt.add_theme_stylebox_override(st, empty)
	prompt.add_theme_font_override("font", Kit.sans())
	prompt.add_theme_color_override("font_color", Kit.INK)
	prompt.add_theme_color_override("caret_color", Kit.ACCENT)


func prompt_rect() -> Rect2:
	var h: float = PROMPT_H * u
	return Rect2(Vector2(PAD_SIDE * u, size.y - PAD_BOTTOM * u - h), Vector2(size.x - 2.0 * PAD_SIDE * u, h))


## The text field's touch: its rect grown to the 48 dp target.
func prompt_touch() -> Rect2:
	return Kit.touch_rect(prompt_rect())


## The lines: from the band's top to the text field.
func room_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(size.x, maxf(0.0, prompt_rect().position.y - GAP * u)))


## Lay the rows out at the band's size.
func layout(unit: float) -> void:
	u = unit
	var pr: Rect2 = prompt_rect()
	var sw: float = maxf(pr.size.y, Kit.touch_px())
	send_button.size = Vector2(sw, sw)
	send_button.position = Vector2(pr.end.x - sw, pr.get_center().y - sw / 2.0)
	prompt.position = Vector2(pr.position.x + 14.0 * u, pr.position.y + 2.0 * u)
	prompt.size = Vector2(maxf(0.0, send_button.position.x - prompt.position.x), pr.size.y - 4.0 * u)
	prompt.add_theme_font_size_override("font_size", Style.type_px(Style.BODY, u))
	var rr: Rect2 = room_rect()
	room.position = rr.position
	room.size = rr.size
	queue_redraw()


## The lines (`chat`: screen_model chat_view), floating or as the history.
func show_view(p_line: Dictionary, chat: Dictionary) -> void:
	show_line(p_line)
	var was: bool = open
	open = bool(chat.get("open", false))
	room.set("collapsed", not open)
	if open != was:
		layout(u)
	_take_field(chat)
	room.call("show_view", chat, u)


## The newest card line that asks for a word makes the text field its field.
func _take_field(chat: Dictionary) -> void:
	var id: String = ""
	var label: String = ""
	var value: String = ""
	var learn_field_active: bool = bool(chat.get("learn_field_active", false))
	for b in ([] if chat.get("asking_birth", false) and not learn_field_active else chat.get("bubbles", [])):
		if b is Dictionary and (b as Dictionary).get("field") == true:
			id = String(b.id)
			var chips: Array = b.get("chips", [])
			label = String(chips[0].get("label", "")) if not chips.is_empty() else ""
			value = String(b.get("value", ""))
	if id != field_id:
		_drafts[field_id] = {"text": prompt.text, "caret": prompt.caret_column,
			"from": prompt.get_selection_from_column() if prompt.get_selected_text() != "" else 0,
			"to": prompt.get_selection_to_column() if prompt.get_selected_text() != "" else 0}
		field_id = id
		field_label = label
		var draft: Dictionary = _drafts.get(id, {"text": value, "caret": value.length(), "from": 0, "to": 0})
		prompt.text = draft.text
		prompt.caret_column = draft.caret
		prompt.select(draft.from, draft.to)
		_sync_send()
	field_label = label


## A field of the band has focus (the keyboard may be open).
func editing() -> bool:
	return prompt.has_focus()


## The model's line (only its "answering" is read: the field dims while Hexy answers).
func show_line(p_line: Dictionary) -> void:
	line = p_line
	queue_redraw()


func focus_prompt() -> void:
	if prompt.is_inside_tree():
		prompt.grab_focus()


## A card wants its word: the text field is its field.
func focus_field() -> void:
	focus_prompt()


## The text field's text now (the card's field reads it).
func field_text() -> String:
	return prompt.text


## The send mark lights when there is text.
func send_lit() -> bool:
	return not send_button.disabled


func _sync_send() -> void:
	send_button.disabled = prompt.text.strip_edges() == ""
	queue_redraw()


func _send() -> void:
	if field_id != "":
		if field_label != "":
			_emit("drop_pressed", {"id": field_id, "label": field_label})
		return
	if prompt.text.strip_edges() == "":
		return
	var t: String = prompt.text
	_clear()
	_emit("send", t)


## (f5) Empty the field and the IME's copy without hiding and reopening it.
## A focus cycle made SwiftKey report zero height while still covering chat.
func _clear() -> void:
	prompt.clear()
	prompt.caret_column = 0
	if prompt.has_focus() and DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		DisplayServer.virtual_keyboard_show("", get_viewport().get_screen_transform() * prompt.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, prompt.size),
			DisplayServer.KEYBOARD_TYPE_DEFAULT, prompt.max_length if prompt.max_length > 0 else -1, 0, 0)
	_sync_send()
	_emit("typing", 0)


## (hm1) A press and its release on the text field (the field's own
## coordinates): a drag up raises the history, a drag down lowers it.
func _field_drag(e: InputEvent) -> void:
	var down: Variant = null
	var at: Vector2 = Vector2.ZERO
	if e is InputEventScreenTouch:
		down = (e as InputEventScreenTouch).pressed
		at = (e as InputEventScreenTouch).position
	elif e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		down = (e as InputEventMouseButton).pressed
		at = (e as InputEventMouseButton).position
	if down == null:
		return
	field_drag(bool(down), at + prompt.position)


## The test seam: a press (`down`) or release at `p` (the band's px) on the text field.
func field_drag(down: bool, p: Vector2) -> void:
	if down:
		_drag_from = p
		return
	if not _drag_from.is_finite():
		return
	var dy: float = p.y - _drag_from.y
	_drag_from = Vector2.INF
	if dy < -DRAG_PX * u:
		prompt.release_focus()
		_emit("chat_open", null)
	elif dy > DRAG_PX * u and open:
		prompt.release_focus()
		_emit("chat_close", null)


## (hm1) Floating, the band itself takes a touch only on the text field (the
## room takes its lines and chips); with the history raised it takes all.
func _has_point(p: Vector2) -> bool:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return false
	return open or prompt_touch().has_point(p)


func _gui_input(event: InputEvent) -> void:
	# A touch the band itself took: on the text field's margin, a drag; with
	# the history raised, a tap off the lines (the room's own) lowers it.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if prompt_touch().has_point(mb.position) or _drag_from.is_finite():
			field_drag(mb.pressed, mb.position)
		elif open and not mb.pressed:
			_emit("chat_close", null)
		accept_event()


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _draw() -> void:
	if open:
		draw_rect(Rect2(Vector2.ZERO, size), DIM, true)
	# The text field: a rounded rectangle, a thin outline, no fill.
	var pr: Rect2 = prompt_rect()
	var focused: bool = prompt.has_focus()
	var dim: float = 0.35 if bool(line.get("answering", false)) else 1.0
	var pts: PackedVector2Array = ChatRoom.rounded(pr, pr.size.y / 2.0, 6)
	draw_colored_polygon(pts, Color(Kit.BG_OUT, 0.55))
	var closed: PackedVector2Array = pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, Color(Kit.ACCENT, (0.7 if focused else 0.35) * dim), Style.LINE_W * u, true)
	# The send mark: a small circle with an arrow up, lit when there is text.
	var c: Vector2 = send_button.position + send_button.size / 2.0
	var r: float = SEND_R * u
	var col: Color = Color(Kit.ACCENT, dim) if send_lit() else Color(Kit.ACCENT, 0.3)
	if send_lit():
		draw_circle(c, r, col)
	else:
		draw_arc(c, r, 0.0, TAU, 24, col, Style.LINE_W * u, true)
	var ink: Color = Kit.BG_OUT if send_lit() else col
	var a: float = r * 0.5
	draw_line(c + Vector2(0, a), c + Vector2(0, -a), ink, Style.STRUT * u, true)
	draw_polyline(PackedVector2Array([c + Vector2(-a * 0.75, -a * 0.2), c + Vector2(0, -a), c + Vector2(a * 0.75, -a * 0.2)]), ink, Style.STRUT * u, true)
