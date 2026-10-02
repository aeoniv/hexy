extends Control
## THE CHAT BAND (s6 screen), 150 px at the bottom, reserved for the chatbot
## (interface.layout.chat, screen.chat): three rows
##   line    one row, 'Hexy · {text}', elided; a tap repeats it whole (two
##           rows) for 4 s
##   card    the state's component: left = kind + text, right = accept
##           (filled) + dismiss (outline). No model -> no card: the row stays
##           reserved, drawn dashed, "no card", both buttons disabled
##           (interface.honesty.absent.card)
##   prompt  text field + send; send is disabled while the field is empty

const Kit = preload("res://ui/kit.gd")
const LINE_H: float = 30.0
const CARD_H: float = 66.0
const PROMPT_H: float = 42.0
const GAP: float = 4.0

var on_gesture: Callable = Callable()
var u: float = 1.0
var card: Dictionary = {}

var line_label: Label
var card_kind: Label
var card_text: Label
var accept_button: Button
var dismiss_button: Button
var prompt: LineEdit
var send_button: Button


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	line_label = Label.new()
	line_label.name = "Line"
	line_label.mouse_filter = Control.MOUSE_FILTER_STOP
	line_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	line_label.clip_text = true
	line_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line_label.gui_input.connect(_on_line_input)
	add_child(line_label)
	card_kind = Label.new()
	card_kind.name = "CardKind"
	card_kind.clip_text = true
	card_kind.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(card_kind)
	card_text = Label.new()
	card_text.name = "CardText"
	card_text.clip_text = true
	card_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(card_text)
	accept_button = Button.new()
	accept_button.name = "Accept"
	accept_button.clip_text = true
	accept_button.pressed.connect(func(): _emit("card_accept", null))
	add_child(accept_button)
	dismiss_button = Button.new()
	dismiss_button.name = "Dismiss"
	dismiss_button.flat = true
	dismiss_button.clip_text = true
	dismiss_button.pressed.connect(func(): _emit("card_dismiss", null))
	add_child(dismiss_button)
	prompt = LineEdit.new()
	prompt.name = "Prompt"
	prompt.placeholder_text = "type to Hexy…"
	prompt.text_changed.connect(func(_t: String): _sync_send())
	prompt.text_submitted.connect(func(_t: String): _send())
	add_child(prompt)
	send_button = Button.new()
	send_button.name = "Send"
	send_button.text = "➤"
	send_button.pressed.connect(_send)
	add_child(send_button)
	_sync_send()


## Lay the three rows out at the band's width.
func layout(unit: float) -> void:
	u = unit
	var w: float = size.x
	var pad: float = 6.0 * u
	line_label.position = Vector2(pad, 0)
	line_label.size = Vector2(w - 2.0 * pad, LINE_H * u)
	var card_top: float = (LINE_H + GAP) * u
	var bw: float = w * 0.24
	var bh: float = 40.0 * u
	var by: float = card_top + (CARD_H * u - bh) / 2.0
	dismiss_button.position = Vector2(w - pad - bw, by)
	dismiss_button.size = Vector2(bw, bh)
	accept_button.position = Vector2(w - pad - 2.0 * bw - 4.0 * u, by)
	accept_button.size = Vector2(bw, bh)
	var text_w: float = accept_button.position.x - 2.0 * pad - 4.0 * u
	card_kind.position = Vector2(2.0 * pad, card_top + 4.0 * u)
	card_kind.size = Vector2(text_w, 18.0 * u)
	card_text.position = Vector2(2.0 * pad, card_top + 24.0 * u)
	card_text.size = Vector2(text_w, CARD_H * u - 30.0 * u)
	var prompt_top: float = (LINE_H + GAP + CARD_H + GAP) * u
	var sw: float = 44.0 * u
	prompt.position = Vector2(pad, prompt_top)
	prompt.size = Vector2(w - 2.0 * pad - sw - 4.0 * u, PROMPT_H * u)
	send_button.position = Vector2(w - pad - sw, prompt_top)
	send_button.size = Vector2(sw, PROMPT_H * u)
	for c: Control in [line_label, card_text, prompt, send_button, accept_button, dismiss_button]:
		c.add_theme_font_size_override("font_size", maxi(8, int(round(13.0 * u))))
	card_kind.add_theme_font_size_override("font_size", maxi(8, int(round(10.0 * u))))
	queue_redraw()


func card_rect() -> Rect2:
	return Rect2(Vector2(6.0 * u, (LINE_H + GAP) * u), Vector2(size.x - 12.0 * u, CARD_H * u))


func show_view(line: Dictionary, p_card: Dictionary) -> void:
	show_line(line)
	_show_card(p_card)


## The line row alone (redrawn while a timed line runs).
func show_line(line: Dictionary) -> void:
	var full: bool = bool(line.get("full", false))
	line_label.text = String(line.get("text", ""))
	line_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if full else TextServer.AUTOWRAP_OFF
	line_label.max_lines_visible = 2 if full else 1
	line_label.size = Vector2(line_label.size.x, LINE_H * u * (2.0 if full else 1.0))
	line_label.z_index = 1 if full else 0
	queue_redraw()


func _show_card(p_card: Dictionary) -> void:
	card = p_card
	var avail: bool = bool(card.get("available", false))
	card_kind.text = String(card.get("kind", "")).to_upper()
	card_text.text = String(card.get("text", "no card")) if avail else "no card"
	accept_button.text = String(card.get("accept", ""))
	dismiss_button.text = String(card.get("dismiss", ""))
	accept_button.disabled = not avail
	dismiss_button.disabled = not avail
	queue_redraw()


func focus_prompt() -> void:
	if prompt.is_inside_tree():
		prompt.grab_focus()


func _sync_send() -> void:
	send_button.disabled = prompt.text.strip_edges() == ""


func _send() -> void:
	if prompt.text.strip_edges() == "":
		return
	var t: String = prompt.text
	prompt.text = ""
	_sync_send()
	_emit("send", t)


func _on_line_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		_emit("chat_line", null)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _draw() -> void:
	draw_rect(Rect2(line_label.position - Vector2(0, 0), line_label.size), Kit.PANEL_2, true)
	var r: Rect2 = card_rect()
	if bool(card.get("available", false)):
		draw_rect(r, Kit.FACE_EDGE, false, 1.0 * u)
	else:
		Kit.dashed_rect(self, r, Kit.DIM, 1.0 * u, 4.0 * u)
