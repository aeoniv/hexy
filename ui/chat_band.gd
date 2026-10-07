extends Control
## THE CHAT BAND (ui1): the chat is the chat, always. One stream of bubbles
## (ui/chat/chat_room.gd, screen_model chat_view) in two sizes:
##   collapsed  the default, under the rings: the newest bubbles and Hexy's
##              chips, scrolling; the rest of the screen's height is its
##   expanded   the chat as its own state (ch2): from the dials down
## A short hexagon-ended grip on the band's top edge: a tap opens (collapsed)
## or closes (expanded); a swipe up at the newest bubble opens too. At the
## bottom the entry: a hexagon-ended band (the bubbles' shape), no
## placeholder words, the keyboard rising above it (the screen's placer); its
## send handle a small hexagon, lit when there is text. A typed line goes to
## the model's send() as before; while a card asks for a word (a name, ...)
## the entry is that card's field: its text goes to the card and Enter
## answers with the card's own first chip.

const Kit = preload("res://ui/kit.gd")
const ChatRoom = preload("res://ui/chat/chat_room.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
## The band's rows (CSS px): the grip strip on top, the sides, the gap, the entry, the bottom.
const GRIP_H: float = 32.0
const PAD_SIDE: float = 12.0
const PAD_BOTTOM: float = 8.0
const GAP: float = 6.0
## The entry: 48 dp, the touch minimum.
const PROMPT_H: float = 48.0
const SEND_W: float = 30.0

var on_gesture: Callable = Callable()
var u: float = 1.0
var room: Control
## Expanded: the chat as its own state.
var open: bool = false
var line: Dictionary = {}
## The card bubble whose field the entry is now ("" none) and that card's answer chip.
var field_id: String = ""
var field_label: String = ""

var prompt: LineEdit
var send_button: Button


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
			prompt.accept_event())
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


## The grip strip on the band's top edge.
func grip_rect() -> Rect2:
	return Rect2(Vector2.ZERO, Vector2(size.x, GRIP_H * u))


func prompt_rect() -> Rect2:
	var h: float = maxf(PROMPT_H * u, Kit.touch_px())
	return Rect2(Vector2(PAD_SIDE * u, size.y - PAD_BOTTOM * u - h), Vector2(size.x - 2.0 * PAD_SIDE * u, h))


## The room: between the grip and the entry.
func room_rect() -> Rect2:
	var top: float = GRIP_H * u
	return Rect2(Vector2(0.0, top), Vector2(size.x, maxf(0.0, prompt_rect().position.y - GAP * u - top)))


## Lay the rows out at the band's size.
func layout(unit: float) -> void:
	u = unit
	var pr: Rect2 = prompt_rect()
	var sw: float = maxf(pr.size.y, Kit.touch_px())
	send_button.size = Vector2(sw, sw)
	send_button.position = Vector2(pr.end.x - sw, pr.get_center().y - sw / 2.0)
	var k: float = pr.size.y * 0.5 * 0.57735
	prompt.position = Vector2(pr.position.x + k + 6.0 * u, pr.position.y + 4.0 * u)
	prompt.size = Vector2(maxf(0.0, send_button.position.x - prompt.position.x), pr.size.y - 8.0 * u)
	prompt.add_theme_font_size_override("font_size", maxi(16, int(round(16.0 * u))))
	var rr: Rect2 = room_rect()
	room.position = rr.position
	room.size = rr.size
	queue_redraw()


## The stream as bubbles (`chat`: screen_model chat_view), collapsed or expanded.
func show_view(p_line: Dictionary, chat: Dictionary) -> void:
	show_line(p_line)
	var was: bool = open
	open = bool(chat.get("open", false))
	room.set("collapsed", not open)
	if open != was:
		layout(u)
	_take_field(chat)
	room.call("show_view", chat, u)


## The newest card bubble that asks for a word makes the entry its field.
func _take_field(chat: Dictionary) -> void:
	var id: String = ""
	var label: String = ""
	var value: String = ""
	for b in chat.get("bubbles", []):
		if b is Dictionary and (b as Dictionary).get("field") == true:
			id = String(b.id)
			var chips: Array = b.get("chips", [])
			label = String(chips[0].get("label", "")) if not chips.is_empty() else ""
			value = String(b.get("value", ""))
	if id != field_id:
		var had: bool = field_id != ""
		field_id = id
		field_label = label
		if id != "":
			prompt.text = value
		elif had:
			prompt.text = ""  # the card answered or gone: its word leaves the entry
		_sync_send()
	field_label = label


## A field of the band has focus (the keyboard may be open).
func editing() -> bool:
	return prompt.has_focus()


## The model's line (only its "answering" is read: the entry dims while Hexy answers).
func show_line(p_line: Dictionary) -> void:
	line = p_line
	queue_redraw()


func focus_prompt() -> void:
	if prompt.is_inside_tree():
		prompt.grab_focus()


## A card wants its word: the entry is its field.
func focus_field() -> void:
	focus_prompt()


## The entry's text now (the card's field reads it).
func field_text() -> String:
	return prompt.text


## The send handle lights when there is text.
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


## (ui1) Empty the entry and the keyboard's own copy of it: an Android IME
## keeps its composing text, which came back on the next send
## ("hellolater..."); dropping focus and taking it again resets it.
func _clear() -> void:
	prompt.clear()
	prompt.caret_column = 0
	if prompt.has_focus():
		prompt.release_focus()
		prompt.grab_focus.call_deferred()
	_sync_send()
	_emit("typing", 0)


## (ui1) Where a press on the grip began (INF none): a tap toggles, a drag
## down collapses, a drag up expands.
var _grip_from: Vector2 = Vector2.INF


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t: InputEventScreenTouch = event
		_grip(t.pressed, t.position)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_grip((event as InputEventMouseButton).pressed, event.position)


func _grip(down: bool, p: Vector2) -> void:
	if down:
		_grip_from = p if grip_touch().has_point(p) else Vector2.INF
		if _grip_from.is_finite():
			accept_event()
		return
	if not _grip_from.is_finite():
		return
	var dy: float = p.y - _grip_from.y
	_grip_from = Vector2.INF
	accept_event()
	if dy > 24.0 * u:
		_emit("chat_close", null)
	elif dy < -24.0 * u:
		_emit("chat_open", null)
	else:
		_emit("chat_close" if open else "chat_open", null)


## The grip's touch strip: the band's whole width, GRIP_H high (the room
## starts under it, so it never takes the room's touches).
func grip_touch() -> Rect2:
	return grip_rect()


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _draw() -> void:
	# The grip: a short hexagon-ended band on the top edge.
	var g: Rect2 = grip_rect()
	var gw: float = 56.0 * u
	var gr: Rect2 = Rect2(Vector2(g.get_center().x - gw / 2.0, g.get_center().y - 3.0 * u), Vector2(gw, 6.0 * u))
	draw_colored_polygon(ChatRoom.band(gr, 4.0 * u), Color(Kit.ACCENT, 0.85 if open else 0.6))
	# The entry.
	var pr: Rect2 = prompt_rect()
	var focused: bool = prompt.has_focus()
	var dim: float = 0.35 if bool(line.get("answering", false)) else 1.0
	var pts: PackedVector2Array = ChatRoom.band(pr, pr.size.y * 0.5 * 0.57735)
	draw_colored_polygon(pts, Color(Kit.FACE_ACTIVE, 0.92) if focused else Color(Kit.FACE_ACTIVE, 0.7))
	Kit.outline(self, pts, Color(Kit.ACCENT, (0.8 if focused else 0.3) * dim), maxf(1.0, u))
	# The send handle: a small hexagon, lit when there is text.
	var c: Vector2 = send_button.position + send_button.size / 2.0
	var hp: PackedVector2Array = HexHandle.shape(c, SEND_W * u, SEND_W * u * 0.866)
	if send_lit():
		draw_colored_polygon(hp, Color(Kit.ACCENT, dim))
	else:
		Kit.outline(self, hp, Color(Kit.ACCENT, 0.3), maxf(1.0, u))
