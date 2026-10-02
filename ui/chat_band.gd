extends Control
## THE CHAT BAND (s6 screen), 150 px at the bottom, reserved for the chatbot
## (interface.layout.chat, screen.chat): three rows
##   line    one row in a rounded box (svg rx 6), 'Hexy · {text}', elided; a
##           tap repeats it whole (two rows) for 4 s
##   card    the state's component (svg rx 8): the kind on top, the text,
##           then accept (filled pill) + dismiss (outline pill), placed as
##           the wireframe cards place them (bottom left). No model -> no
##           card: the row stays reserved, drawn dashed, "no card", both
##           pills dashed and disabled (interface.honesty.absent.card)
##   prompt  a rounded field (rx = half its height) + send, a filled blue
##           circle with an arrow inside its right end; send is disabled
##           (and drawn at 0.3) while the field is empty
## Monospace type (Kit.font()), the cards' sizes: line 8, kind 7, buttons
## 7.5 svg units, never under 12 px at the design.

const Kit = preload("res://ui/kit.gd")
const LINE_H: float = 30.0
const CARD_H: float = 66.0
const PROMPT_H: float = 42.0
const GAP: float = 4.0
## px per wireframe unit at the 400 px design (the cards are 240 wide).
const WU: float = 400.0 / 240.0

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
	_style()
	_sync_send()


## The controls draw only their text; the band draws the card's shapes.
func _style() -> void:
	var empty := StyleBoxEmpty.new()
	for c: Control in [line_label, card_kind, card_text, accept_button, dismiss_button, prompt, send_button]:
		c.add_theme_font_override("font", Kit.font())
	for b: Button in [accept_button, dismiss_button, send_button]:
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			b.add_theme_stylebox_override(st, empty)
		b.add_theme_color_override("font_disabled_color", Kit.DIM)
	for st in ["normal", "focus", "read_only"]:
		prompt.add_theme_stylebox_override(st, empty)
	prompt.add_theme_color_override("font_placeholder_color", Kit.DIM)
	prompt.add_theme_color_override("font_color", Kit.TEXT)
	line_label.add_theme_color_override("font_color", Kit.TEXT)
	card_kind.add_theme_color_override("font_color", Kit.DIM)
	card_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	card_text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	send_button.text = ""


func _wire(n: float) -> float:
	return n * WU * u


## Lay the three rows out at the band's width.
func layout(unit: float) -> void:
	u = unit
	var w: float = size.x
	var pad: float = 6.0 * u
	var tpad: float = _wire(6)
	line_label.position = Vector2(pad + tpad, 0)
	line_label.size = Vector2(w - 2.0 * (pad + tpad), LINE_H * u)
	var cr: Rect2 = card_rect()
	card_kind.position = cr.position + Vector2(tpad, 2.0 * u)
	card_kind.size = Vector2(cr.size.x - 2.0 * tpad, 18.0 * u)
	card_text.position = cr.position + Vector2(tpad, 18.0 * u)
	card_text.size = Vector2(cr.size.x - 2.0 * tpad, 20.0 * u)
	# The pills: 64 wide of the card's 224, from its bottom left; each
	# button's tap area is the whole strip under the text.
	var bw: float = cr.size.x * 64.0 / 224.0
	var by: float = cr.position.y + 38.0 * u
	accept_button.position = Vector2(cr.position.x + tpad, by)
	accept_button.size = Vector2(bw, cr.end.y - by)
	dismiss_button.position = Vector2(accept_button.position.x + bw + tpad, by)
	dismiss_button.size = Vector2(bw, cr.end.y - by)
	var pr: Rect2 = prompt_rect()
	var sw: float = pr.size.y
	send_button.position = Vector2(pr.end.x - sw, pr.position.y)
	send_button.size = Vector2(sw, pr.size.y)
	prompt.position = Vector2(pr.position.x + pr.size.y / 2.0, pr.position.y)
	prompt.size = Vector2(send_button.position.x - prompt.position.x, pr.size.y)
	for c: Control in [line_label, card_text, prompt]:
		c.add_theme_font_size_override("font_size", _fs(8))
	for c: Control in [accept_button, dismiss_button]:
		c.add_theme_font_size_override("font_size", _fs(7.5))
	card_kind.add_theme_font_size_override("font_size", _fs(7))
	queue_redraw()


## An svg font size -> px in this band, never under 12 px at the design.
func _fs(svg: float) -> int:
	return int(round(maxf(svg * WU, 12.0) * u))


func prompt_rect() -> Rect2:
	return Rect2(Vector2(6.0 * u, (LINE_H + GAP + CARD_H + GAP) * u), Vector2(size.x - 12.0 * u, PROMPT_H * u))


## The pill drawn inside a card button (svg 64 x 14, rx 7).
func pill_rect(b: Button) -> Rect2:
	var h: float = minf(b.size.y, 20.0 * u)
	return Rect2(Vector2(b.position.x, b.position.y + (b.size.y - h) / 2.0), Vector2(b.size.x, h))


func card_rect() -> Rect2:
	return Rect2(Vector2(6.0 * u, (LINE_H + GAP) * u), Vector2(size.x - 12.0 * u, CARD_H * u))


func line_rect() -> Rect2:
	return Rect2(Vector2(6.0 * u, 0), Vector2(size.x - 12.0 * u, line_label.size.y))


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
	card_text.add_theme_color_override("font_color", Kit.TEXT if avail else Kit.DIM)
	card_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if avail else HORIZONTAL_ALIGNMENT_CENTER
	accept_button.add_theme_color_override("font_color", Kit.PANEL if avail else Kit.DIM)
	dismiss_button.add_theme_color_override("font_color", Kit.TEXT if avail else Kit.DIM)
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
	queue_redraw()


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
	var dash: float = _wire(3)
	var none: Color = Color(0, 0, 0, 0)
	Kit.round_rect(self, line_rect(), _wire(6), Kit.PANEL_2, Kit.EDGE, 1.0 * u)
	var r: Rect2 = card_rect()
	if bool(card.get("available", false)):
		Kit.round_rect(self, r, _wire(8), none, Kit.FACE_EDGE, 1.0 * u)
		Kit.round_rect(self, pill_rect(accept_button), 1000.0, Kit.ACCENT, Kit.ACCENT, 1.0 * u)
		Kit.round_rect(self, pill_rect(dismiss_button), 1000.0, none, Kit.DIM, 1.0 * u)
	else:
		Kit.round_rect(self, r, _wire(8), none, Kit.DIM, 1.0 * u, dash)
		Kit.round_rect(self, pill_rect(accept_button), 1000.0, none, Kit.DIM, 1.0 * u, dash)
		Kit.round_rect(self, pill_rect(dismiss_button), 1000.0, none, Kit.DIM, 1.0 * u, dash)
	var pr: Rect2 = prompt_rect()
	Kit.round_rect(self, pr, pr.size.y / 2.0, Kit.PANEL_2, Kit.EDGE, 1.0 * u)
	# Send: the filled blue circle (svg r 9 of the 28 field) with the arrow.
	var c: Vector2 = send_button.position + send_button.size / 2.0
	var rad: float = pr.size.y * 9.0 / 28.0
	draw_circle(c, rad, Color(Kit.ACCENT, Kit.FAINT if send_button.disabled else 1.0))
	var k: float = rad * 0.5
	draw_colored_polygon(PackedVector2Array([c + Vector2(-k * 0.8, -k), c + Vector2(k, 0), c + Vector2(-k * 0.8, k),
		c + Vector2(-k * 0.4, 0)]), Kit.PANEL)
