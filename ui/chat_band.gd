extends Control
## The line, ordered stream and prompt in the 176 px chat band.

const Kit = preload("res://ui/kit.gd")
const ChatStream = preload("res://ui/chat_stream.gd")
const ChatRoom = preload("res://ui/chat/chat_room.gd")
## The band's rows (CSS px): padding top / sides / bottom, the line, the gap, the prompt.
const PAD_TOP: float = 6.0
const PAD_SIDE: float = 12.0
const PAD_BOTTOM: float = 10.0
const LINE_H: float = 18.0
const GAP: float = 4.0
const PROMPT_H: float = 44.0
## (ch2) The prompt when the chat is its own state: thumb-sized.
const PROMPT_OPEN_H: float = 52.0
## interface.json prompt.
const PLACEHOLDER: String = "Type, or tap the scene..."

var on_gesture: Callable = Callable()
var u: float = 1.0
var stream: Control
## (ch2) The chat as its own state: the bubbles over the whole band.
var room: Control
var open: bool = false
var line: Dictionary = {}

var prompt: LineEdit
var send_button: Button


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	stream = ChatStream.new()
	stream.name = "Stream"
	stream.drop_pressed.connect(func(id, label): _emit("drop_pressed", {"id": id, "label": label}))
	stream.drop_folded.connect(func(id): _emit("drop_folded", id))
	stream.drop_field.connect(func(id, text): _emit("drop_field", {"id": id, "text": text}))
	add_child(stream)
	room = ChatRoom.new()
	room.name = "Room"
	room.visible = false
	room.on_gesture = func(kind: String, arg: Variant): _emit(kind, arg)
	add_child(room)
	prompt = LineEdit.new()
	prompt.name = "Prompt"
	prompt.placeholder_text = PLACEHOLDER
	prompt.text_changed.connect(func(t: String):
		_sync_send()
		_emit("typing", t.length()))
	prompt.text_submitted.connect(func(_t: String): _send())
	prompt.focus_entered.connect(func():
		queue_redraw()
		_emit("editing", null))
	prompt.focus_exited.connect(func():
		queue_redraw()
		_emit("editing", null))
	add_child(prompt)
	send_button = _button("Send")
	send_button.pressed.connect(_send)
	_style()
	_sync_send()


func _ready() -> void:
	var field: LineEdit = stream.get("_field")
	field.focus_entered.connect(func(): _emit("editing", null))
	field.focus_exited.connect(func(): _emit("editing", null))


func _button(n: String) -> Button:
	var b: Button = Button.new()
	b.name = n
	b.flat = true
	b.clip_text = true
	b.focus_mode = Control.FOCUS_NONE
	add_child(b)
	return b


## The controls draw only their text; the band draws the shapes.
func _style() -> void:
	var empty := StyleBoxEmpty.new()
	for b: Button in [send_button]:
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			b.add_theme_stylebox_override(st, empty)
		b.add_theme_font_override("font", Kit.bold())
	for le: LineEdit in [prompt]:
		for st in ["normal", "focus", "read_only"]:
			le.add_theme_stylebox_override(st, empty)
		le.add_theme_font_override("font", Kit.font())
		le.add_theme_color_override("font_color", Color.WHITE)
		le.add_theme_color_override("caret_color", Kit.ACCENT)
	prompt.add_theme_color_override("font_placeholder_color", Color(148.0 / 255.0, 163.0 / 255.0, 184.0 / 255.0, 0.4))
	send_button.text = ""


func line_rect() -> Rect2:
	return Rect2(Vector2(PAD_SIDE * u, PAD_TOP * u), Vector2(size.x - 2.0 * PAD_SIDE * u, LINE_H * u))


## The stream's row: between the line and the prompt.
func stream_rect() -> Rect2:
	var top: float = (PAD_TOP + LINE_H + GAP) * u
	return Rect2(Vector2(PAD_SIDE * u, top), Vector2(size.x - 2.0 * PAD_SIDE * u, maxf(0.0, prompt_rect().position.y - GAP * u - top)))


func prompt_rect() -> Rect2:
	var h: float = (PROMPT_OPEN_H if open else PROMPT_H) * u
	return Rect2(Vector2(PAD_SIDE * u, size.y - PAD_BOTTOM * u - h), Vector2(size.x - 2.0 * PAD_SIDE * u, h))


## Lay the rows out at the band's width.
func layout(unit: float) -> void:
	u = unit
	var pr: Rect2 = prompt_rect()
	var sw: float = 34.0 * u
	send_button.position = Vector2(pr.end.x - 8.0 * u - sw, pr.get_center().y - sw / 2.0)
	send_button.size = Vector2(sw, sw)
	prompt.position = Vector2(pr.position.x + 18.0 * u, pr.position.y + 4.0 * u)
	prompt.size = Vector2(send_button.position.x - prompt.position.x - 4.0 * u, pr.size.y - 8.0 * u)
	prompt.add_theme_font_size_override("font_size", maxi(8, int(round(13.0 * u))))
	stream.position = stream_rect().position
	stream.size = stream_rect().size
	stream.call("layout")
	# (ch2) Open: the room fills the band from its top to the prompt.
	room.position = Vector2(0.0, PAD_TOP * u)
	room.size = Vector2(size.x, maxf(0.0, pr.position.y - GAP * u - PAD_TOP * u))
	prompt.add_theme_font_size_override("font_size", maxi(8, int(round((16.0 if open else 13.0) * u))))
	queue_redraw()


func show_view(p_line: Dictionary, drops: Array, chat: Dictionary = {}) -> void:
	show_line(p_line)
	stream.call("set_drops", drops)
	# (ch2) The chat as its own state: the room in place of the line and the stream.
	var was: bool = open
	open = bool(chat.get("open", false))
	stream.visible = not open
	room.visible = open
	if open != was:
		layout(u)
	if open:
		room.call("show_view", chat, u)


## A field of the band has focus (the keyboard may be open).
func editing() -> bool:
	return (stream.get("_field") != null and stream.get("_field").has_focus()) or prompt.has_focus()


## The line row alone (redrawn while a timed line runs).
func show_line(p_line: Dictionary) -> void:
	line = p_line
	queue_redraw()


func focus_prompt() -> void:
	if prompt.is_inside_tree():
		prompt.grab_focus()


func focus_field() -> void:
	var field: LineEdit = stream.get("_field")
	if field != null and field.is_inside_tree() and field.visible:
		field.grab_focus()


func _sync_send() -> void:
	send_button.disabled = prompt.text.strip_edges() == ""
	queue_redraw()


func _send() -> void:
	if prompt.text.strip_edges() == "":
		return
	var t: String = prompt.text
	prompt.text = ""
	_sync_send()
	_emit("send", t)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if not open and line_rect().has_point(event.position):
			_emit("chat_line", null)
			accept_event()


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


## The line's rows as drawn: one elided row, or two at 9px when full.
func line_rows() -> PackedStringArray:
	var lr: Rect2 = line_rect()
	var full: bool = bool(line.get("full", false))
	var fs: int = maxi(6, int(round((9.0 if full else 11.0) * u)))
	return Kit.fit(String(line.get("text", "")), fs, lr.size.x - 12.0 * u, 2 if full else 1, Kit.bold())


func _draw() -> void:
	# The Hexy line.
	var lr: Rect2 = line_rect()
	var full: bool = bool(line.get("full", false))
	var fs: int = maxi(6, int(round((9.0 if full else 11.0) * u)))
	var rows: PackedStringArray = line_rows() if not open else PackedStringArray()  # (ch2) open: its lines are bubbles
	var lh: float = (9.0 if full else 18.0) * u
	for i in range(rows.size()):
		var base: float = lr.position.y + i * lh + (lh + Kit.bold().get_ascent(fs) - Kit.bold().get_descent(fs)) / 2.0
		draw_string(Kit.bold(), Vector2(lr.position.x + 6.0 * u, base), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Kit.ACCENT)
	# The prompt.
	var pr: Rect2 = prompt_rect()
	var focused: bool = prompt.has_focus()
	# While Hexy answers a typed line the prompt's own line dims (the kit has
	# no waiting mark); it comes back when the answer lands or is cancelled.
	var dim: float = 0.35 if bool(line.get("answering", false)) else 1.0
	Kit.round_rect(self, pr, pr.size.y / 2.0,
		Color(12.0 / 255.0, 20.0 / 255.0, 34.0 / 255.0, 0.9) if focused else Color(10.0 / 255.0, 16.0 / 255.0, 28.0 / 255.0, 0.7),
		Color(Kit.ACCENT, dim) if focused else Color(Kit.ACCENT, 0.25 * dim), 1.0 * u)
	var c: Vector2 = send_button.position + send_button.size / 2.0
	Kit.text_centre(self, c, "↑", maxi(8, int(round(15.0 * u))), Color(Kit.ACCENT, 0.3 if send_button.disabled else 1.0), Kit.bold())
