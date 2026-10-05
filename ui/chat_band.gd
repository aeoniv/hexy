extends Control
## THE CHAT BAND (s6 screen; face-f): extras.ts bandHtml in interface.css
## .chat-band: 176 px (--band), padding 6 12 10, rows 18 / the stream /
## 44, gap 4 (its background and top border are drawn by ui/screen.gd across
## the whole width). The stream of the drawing (ui/chat_stream.gd, lane C) is
## not in this tree yet: the stream's row holds today's one card, centred in
## it; when the stream lands it takes this row whole.
##   line    .hexy-line: 'Hexy · {text}', 600 11px mono, accent, padding 0 6,
##           one row elided; tapped: the last line whole for 4 s (9px, two
##           rows)
##   card    .chat-component, 52 px, centred in the stream's row: rgba(10,16,
##           28,0.88), 1 px rgba(56,189,248,0.35), radius 18, padding 0 10 0
##           14; the text (12px #e2e8f0) left; its buttons are the one
##           hexagon handle (ui/hex_handle.gd, no squared button): accept
##           filled accent (#04121c, bold), dismiss outlined, each 40 high and
##           at least 76 wide (Allow all's size), 11px. Hidden = the row stays
##           reserved: no model, no card. A name card (04) holds a field; Save
##           and Enter hand its text; a refused Save's reason replaces the
##           question above the field (gold). While the soft keyboard is open
##           the screen lifts the band onto it. (B3) A card with no dismiss
##           (01's Allow all: one hexagon button, no Not now) draws its accept
##           alone, its text and under it its second line (9px muted); a
##           horizontal swipe on the card of 40 px or more (in the prototype's
##           px) folds it ("card_swipe")
##   prompt  .floating-bar, 44 px: rgba(10,16,28,0.7), 1 px
##           rgba(56,189,248,0.25), radius 22, padding 0 8 0 18; the field
##           13px white, placeholder 12px rgba(148,163,184,0.4); send "↑"
##           15px accent in a 34 px circle, at 0.3 while the field is empty

const Kit = preload("res://ui/kit.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
## The band's rows (CSS px): padding top / sides / bottom, the line, the gap, the prompt.
const PAD_TOP: float = 6.0
const PAD_SIDE: float = 12.0
const PAD_BOTTOM: float = 10.0
const LINE_H: float = 18.0
const GAP: float = 4.0
const PROMPT_H: float = 44.0
const CARD_H: float = 52.0
## interface.json prompt.
const PLACEHOLDER: String = "Type, or tap the scene..."

var on_gesture: Callable = Callable()
var u: float = 1.0
var card: Dictionary = {}
var line: Dictionary = {}

var accept_button: Button
var dismiss_button: Button
var field: LineEdit
var prompt: LineEdit
var send_button: Button
## Where a press on the card started (a swipe folds it); null when none.
var _card_press: Variant = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	accept_button = _button("Accept")
	# Save hands the field's text as it is now; Enter on the keyboard does
	# the same as Save.
	accept_button.pressed.connect(func(): _emit("card_accept", field.text if field.visible else null))
	dismiss_button = _button("Dismiss")
	dismiss_button.pressed.connect(func(): _emit("card_dismiss", null))
	field = LineEdit.new()
	field.name = "CardField"
	field.placeholder_text = "…"
	field.keep_editing_on_text_submit = true
	field.text_changed.connect(func(t: String): _emit("card_field", t))
	field.text_submitted.connect(func(t: String): _emit("card_accept", t))
	field.focus_entered.connect(func(): _emit("editing", null))
	field.focus_exited.connect(func(): _emit("editing", null))
	add_child(field)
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
	for b: Button in [accept_button, dismiss_button, send_button]:
		for st in ["normal", "hover", "pressed", "disabled", "focus", "hover_pressed"]:
			b.add_theme_stylebox_override(st, empty)
		b.add_theme_font_override("font", Kit.bold())
	for le: LineEdit in [prompt, field]:
		for st in ["normal", "focus", "read_only"]:
			le.add_theme_stylebox_override(st, empty)
		le.add_theme_font_override("font", Kit.font())
		le.add_theme_color_override("font_color", Color.WHITE)
		le.add_theme_color_override("caret_color", Kit.ACCENT)
	prompt.add_theme_color_override("font_placeholder_color", Color(148.0 / 255.0, 163.0 / 255.0, 184.0 / 255.0, 0.4))
	field.add_theme_color_override("font_placeholder_color", Kit.MUTED)
	send_button.text = ""


func line_rect() -> Rect2:
	return Rect2(Vector2(PAD_SIDE * u, PAD_TOP * u), Vector2(size.x - 2.0 * PAD_SIDE * u, LINE_H * u))


## The stream's row: between the line and the prompt.
func stream_rect() -> Rect2:
	var top: float = (PAD_TOP + LINE_H + GAP) * u
	return Rect2(Vector2(PAD_SIDE * u, top), Vector2(size.x - 2.0 * PAD_SIDE * u, maxf(0.0, prompt_rect().position.y - GAP * u - top)))


## Today's one card, centred in the stream's row.
func card_rect() -> Rect2:
	var sr: Rect2 = stream_rect()
	var h: float = minf(CARD_H * u, sr.size.y)
	return Rect2(Vector2(sr.position.x, sr.get_center().y - h / 2.0), Vector2(sr.size.x, h))


func prompt_rect() -> Rect2:
	var h: float = PROMPT_H * u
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
	_layout_card()
	queue_redraw()


func _layout_card() -> void:
	var cr: Rect2 = card_rect()
	var fs: int = maxi(8, int(round(11.0 * u)))
	var bh: float = HexHandle.ALLOW.y * u
	var x: float = cr.end.x - 10.0 * u
	for b: Button in [dismiss_button, accept_button]:
		if b.text == "":
			b.size = Vector2.ZERO
			b.position = Vector2(x, cr.get_center().y)
			continue
		# A hexagon's text sits in its middle half: the width keeps the word clear of the slants.
		var w: float = maxf(HexHandle.ALLOW.x * u, Kit.width_of(b.text, fs, Kit.bold()) * 1.5 + 12.0 * u)
		x -= w
		b.position = Vector2(x, cr.get_center().y - bh / 2.0)
		b.size = Vector2(w, bh)
		b.add_theme_font_size_override("font_size", fs)
		x -= 6.0 * u
	accept_button.add_theme_color_override("font_color", Kit.DARK)
	accept_button.add_theme_color_override("font_hover_color", Kit.DARK)
	accept_button.add_theme_color_override("font_pressed_color", Kit.DARK)
	dismiss_button.add_theme_color_override("font_color", Kit.TEXT_2)
	dismiss_button.add_theme_color_override("font_hover_color", Kit.TEXT_2)
	var text_x: float = cr.position.x + 14.0 * u
	field.position = Vector2(text_x, cr.get_center().y)
	field.size = Vector2(maxf(10.0, accept_button.position.x - 8.0 * u - text_x), 22.0 * u)
	field.add_theme_font_size_override("font_size", maxi(8, int(round(12.0 * u))))


func show_view(p_line: Dictionary, p_card: Dictionary) -> void:
	show_line(p_line)
	card = p_card
	var vis: bool = bool(card.get("visible", false))
	accept_button.text = String(card.get("accept", ""))
	dismiss_button.text = String(card.get("dismiss", ""))
	accept_button.visible = vis and accept_button.text != ""
	dismiss_button.visible = vis and dismiss_button.text != ""
	field.visible = vis and bool(card.get("field", false))
	if not field.visible:
		# The card closed (saved / discarded): the next one starts empty and
		# the keyboard goes with the focus.
		if field.has_focus():
			field.release_focus()
		field.text = ""
	_layout_card()
	queue_redraw()


## A field of the band has focus (the keyboard may be open).
func editing() -> bool:
	return field.has_focus() or prompt.has_focus()


## The line row alone (redrawn while a timed line runs).
func show_line(p_line: Dictionary) -> void:
	line = p_line
	queue_redraw()


func focus_prompt() -> void:
	if prompt.is_inside_tree():
		prompt.grab_focus()


func focus_field() -> void:
	if field.is_inside_tree() and field.visible:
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
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			_card_press = mb.position if bool(card.get("visible", false)) and card_rect().has_point(mb.position) else null
			return
		if _card_press != null:
			var dx: float = (mb.position.x - (_card_press as Vector2).x) / maxf(u, 0.0001)
			_card_press = null
			if absf(dx) >= 40.0:
				_emit("card_swipe", dx)
				accept_event()
				return
	if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		if line_rect().grow(6.0 * u).has_point((event as InputEventMouseButton).position):
			_emit("chat_line", null)
			accept_event()


## A card's button as the one hexagon handle: accept filled accent, dismiss outlined.
func _hex(b: Button, filled: bool) -> void:
	var h: RefCounted = HexHandle.new()
	h.set("centre", b.position + b.size / 2.0)
	h.set("size", b.size / u)
	h.set("u", u)
	h.set("mode", HexHandle.Mode.FILLED if filled else HexHandle.Mode.OUTLINED)
	h.set("fill", Kit.ACCENT)
	h.set("rim", Color(Kit.ACCENT, 0.6))
	h.call("draw", self)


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
	var rows: PackedStringArray = line_rows()
	var lh: float = (9.0 if full else 18.0) * u
	for i in range(rows.size()):
		var base: float = lr.position.y + i * lh + (lh + Kit.bold().get_ascent(fs) - Kit.bold().get_descent(fs)) / 2.0
		draw_string(Kit.bold(), Vector2(lr.position.x + 6.0 * u, base), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Kit.ACCENT)
	# The card (hidden: nothing drawn, the row reserved).
	if bool(card.get("visible", false)):
		var cr: Rect2 = card_rect()
		Kit.round_rect(self, cr, 18.0 * u, Color(10.0 / 255.0, 16.0 / 255.0, 28.0 / 255.0, 0.88), Color(Kit.ACCENT, 0.35), 1.0 * u)
		var tx: float = cr.position.x + 14.0 * u
		var tw: float = accept_button.position.x - 8.0 * u - tx
		if bool(card.get("field", false)):
			# The question, or -- after a refused Save -- the backend's reason,
			# next to Save while the card is open.
			var why: String = String(card.get("why", ""))
			if why != "":
				# Two small rows above the field.
				var wfs: int = maxi(6, int(round(8.0 * u)))
				var wl: float = 10.0 * u
				var wr: PackedStringArray = Kit.fit(why, wfs, tw, 2)
				for i in range(wr.size()):
					draw_string(Kit.font(), Vector2(tx, cr.position.y + 4.0 * u + i * wl + Kit.font().get_ascent(wfs)), wr[i], HORIZONTAL_ALIGNMENT_LEFT, -1, wfs, Kit.GOLD)
			else:
				var sfs: int = maxi(6, int(round(10.0 * u)))
				var r1: PackedStringArray = Kit.fit(String(card.get("text", "")), sfs, tw, 1)
				if r1.size() > 0:
					draw_string(Kit.font(), Vector2(tx, cr.position.y + 8.0 * u + Kit.font().get_ascent(sfs)), r1[0], HORIZONTAL_ALIGNMENT_LEFT, -1, sfs, Kit.MUTED)
			draw_line(Vector2(field.position.x, field.position.y + field.size.y), field.position + field.size, Color(Kit.ACCENT, 0.4), 1.0 * u)
		elif String(card.get("sub", "")) != "":
			# One row of the card's words, then its second line, small.
			var cfs1: int = maxi(6, int(round(11.0 * u)))
			var sfs1: int = maxi(6, int(round(9.0 * u)))
			var r1a: PackedStringArray = Kit.fit(String(card.get("text", "")), cfs1, tw, 2)
			var r1b: PackedStringArray = Kit.fit(String(card.get("sub", "")), sfs1, tw, 2)
			var lha: float = Kit.font().get_height(cfs1)
			var lhb: float = Kit.font().get_height(sfs1)
			var y0: float = cr.get_center().y - (r1a.size() * lha + r1b.size() * lhb) / 2.0
			for i in range(r1a.size()):
				draw_string(Kit.font(), Vector2(tx, y0 + i * lha + Kit.font().get_ascent(cfs1)), r1a[i], HORIZONTAL_ALIGNMENT_LEFT, -1, cfs1, Kit.TEXT)
			y0 += r1a.size() * lha
			for i in range(r1b.size()):
				draw_string(Kit.font(), Vector2(tx, y0 + i * lhb + Kit.font().get_ascent(sfs1)), r1b[i], HORIZONTAL_ALIGNMENT_LEFT, -1, sfs1, Kit.MUTED)
		else:
			var cfs: int = maxi(6, int(round(12.0 * u)))
			var r2: PackedStringArray = Kit.fit(String(card.get("text", "")), cfs, tw, 2)
			var lh2: float = Kit.font().get_height(cfs)
			var t0: float = cr.get_center().y - r2.size() * lh2 / 2.0
			for i in range(r2.size()):
				draw_string(Kit.font(), Vector2(tx, t0 + i * lh2 + Kit.font().get_ascent(cfs)), r2[i], HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, Kit.TEXT)
		if accept_button.visible:
			_hex(accept_button, true)
		if dismiss_button.visible:
			_hex(dismiss_button, false)
	# The prompt.
	var pr: Rect2 = prompt_rect()
	var focused: bool = prompt.has_focus()
	Kit.round_rect(self, pr, pr.size.y / 2.0,
		Color(12.0 / 255.0, 20.0 / 255.0, 34.0 / 255.0, 0.9) if focused else Color(10.0 / 255.0, 16.0 / 255.0, 28.0 / 255.0, 0.7),
		Kit.ACCENT if focused else Color(Kit.ACCENT, 0.25), 1.0 * u)
	var c: Vector2 = send_button.position + send_button.size / 2.0
	Kit.text_centre(self, c, "↑", maxi(8, int(round(15.0 * u))), Color(Kit.ACCENT, 0.3 if send_button.disabled else 1.0), Kit.bold())
