extends Control
const Style = preload("res://ui/style.gd")
## The ordered drop list inside the chat row. Coordinates stay local to this Control.

const HexHandle = preload("res://ui/hex_handle.gd")
const Kit = preload("res://ui/kit.gd")
const PAD: float = 12.0
const GAP: float = 4.0
const SWIPE: float = 40.0
const TOP_FADE_HEIGHT: int = 12

signal drop_pressed(id: Variant, label: String)
signal drop_folded(id: Variant)
signal drop_field(id: Variant, text: String)

var drops: Array = []
var scroll_y: float = 0.0
var _rows: Array[Dictionary] = []
var _buttons: Array[Dictionary] = []
var _folds: Array[Dictionary] = []
var _content_height: float = 0.0
var _start: Vector2 = Vector2.ZERO
var _start_row: Variant = null
var _dragging: bool = false
var _scrolled: bool = false
var _field_id: Variant = null
var _field: LineEdit
var _pushed_value: String = ""
var _user_moved: bool = false  # the user scrolled since the cards last changed


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true


func _ready() -> void:
	_field = LineEdit.new()
	_field.name = "DropField"
	_field.visible = false
	_field.text_changed.connect(_on_field_text)
	_field.text_submitted.connect(func(value: String):
		if _field.visible and _field_id != null:
			_on_field_text(value)
			drop_pressed.emit(_field_id, "Save"))
	add_child(_field)
	_field.minimum_size_changed.connect(_layout)
	resized.connect(_layout)
	_layout()


func _on_field_text(value: String) -> void:
	if not _field.visible or _field_id == null:
		return
	for row in _rows:
		if row.id == _field_id and String(row.drop.get("kind", "")) == "name" and row.drop.has("field") and not bool(row.drop.get("done", false)):
			_pushed_value = value  # the model hears it: a later relayout is not a model change
			drop_field.emit(_field_id, value)
			return


func set_drops(value: Array) -> void:
	if drops == value:
		return
	drops = value.duplicate(true)
	scroll_y = 0.0
	_user_moved = false
	_layout()


## The host may set size directly or use this when it changes the band scale.
func layout() -> void:
	_layout()


func _layout() -> void:
	_rows.clear()
	_buttons.clear()
	var y: float = 0.0
	var usable: float = maxf(1.0, size.x - PAD * 2.0)
	for d in drops:
		if not d is Dictionary:
			continue
		var own: bool = String(d.get("kind", "")) == "me"
		var width: float = usable * (0.70 if own else 1.0)
		var x: float = size.x - PAD - width if own else PAD
		var lines: PackedStringArray = Kit.fit(String(d.get("text", "")), Style.SMALL, width - 18.0, 2)
		var h: float = maxf(24.0, float(lines.size()) * 16.0 + 8.0)
		var sub: Array = d.get("sub", [])
		for s in sub:
			h += float(Kit.fit(String(s), Style.SMALL, width - 18.0, 1).size()) * 14.0
		if d.has("bar"):
			h += 10.0
		if d.has("status") and String(d.get("status", "")) != "":
			h += 14.0
		if d.has("field") and not bool(d.get("done", false)):
			h += maxf(26.0, _field.get_combined_minimum_size().y) + 4.0 if _field != null else 30.0
		var buttons: Array = d.get("buttons", [])
		if not bool(d.get("done", false)) and not buttons.is_empty():
			h += 44.0 * float(_button_row_count(buttons, width, String(d.get("kind", ""))))
		_rows.append({"id": d.get("id"), "drop": d, "rect": Rect2(x, y, width, h), "text_lines": lines})
		y += h + GAP
	_content_height = maxf(0.0, y - GAP)
	_scroll_clamp()
	_rebuild_button_hits()
	_place_field()
	queue_redraw()


func _scroll_clamp() -> void:
	scroll_y = clampf(scroll_y, 0.0, maxf(0.0, _content_height - size.y))


func row_rect(id: Variant) -> Rect2:
	for row in _rows:
		if row.id == id:
			return _visible_rect(row.rect)
	return Rect2()


func _visible_rect(r: Rect2) -> Rect2:
	return Rect2(r.position + Vector2(0.0, size.y - _content_height + scroll_y), r.size)


func _rebuild_button_hits() -> void:
	_buttons.clear()
	_folds.clear()
	for row in _rows:
		var d: Dictionary = row.drop
		if String(d.get("kind", "")) == "me" or bool(d.get("done", false)):
			continue
		var r: Rect2 = _visible_rect(row.rect)
		if bool(d.get("fold", false)) and String(d.get("kind", "")) != "permission":
			_folds.append({"id": d.get("id"), "rect": Rect2(r.end.x - 28.0, r.position.y, 24.0, 24.0)})
		for item in _button_rects(r, d.get("buttons", []), String(d.get("kind", ""))):
			_buttons.append({"id": d.get("id"), "label": item.label, "rect": item.rect})


func _button_width(label: String, kind: String) -> float:
	return maxf(76.0 if kind == "permission" else 40.0, Kit.width_of(label, Style.SMALL, Kit.bold()) + 22.0)


func _button_row_count(labels: Array, width: float, kind: String) -> int:
	if labels.is_empty():
		return 0
	var rows: int = 1
	var used: float = 0.0
	var available: float = width - 18.0
	for label in labels:
		var w: float = minf(_button_width(String(label), kind), available)
		if used > 0.0 and used + 5.0 + w > available:
			rows += 1
			used = 0.0
		used += (5.0 if used > 0.0 else 0.0) + w
	return rows


func _button_rects(r: Rect2, labels: Array, kind: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var rows: int = _button_row_count(labels, r.size.x, kind)
	var x: float = r.position.x + 9.0
	var y: float = r.end.y - float(rows) * 44.0 + 3.0
	for label in labels:
		var w: float = minf(_button_width(String(label), kind), r.size.x - 18.0)
		if x > r.position.x + 9.0 and x + w > r.end.x - 9.0:
			x = r.position.x + 9.0
			y += 44.0
		out.append({"label": String(label), "rect": Rect2(x, y, w, 38.0)})
		x += w + 5.0
	return out


func _place_field() -> void:
	if _field == null:
		return
	for row in _rows:
		var d: Dictionary = row.drop
		if String(d.get("kind", "")) != "name" or not d.has("field") or bool(d.get("done", false)):
			continue
		var r: Rect2 = _visible_rect(row.rect)
		var arrived: bool = _field_id != d.get("id")
		if arrived:
			_field.text = String(d.get("value", ""))
			_pushed_value = _field.text
		elif not _field.has_focus() and d.has("value") and String(d.value) != _pushed_value:
			# Only a value the model changed: text typed here that the model has
			# not heard yet (an IME) is kept, Save hands it on.
			_field.text = String(d.value)
			_pushed_value = _field.text
		_field_id = d.get("id")
		var field_height: float = maxf(26.0, _field.get_combined_minimum_size().y)
		var band_height: float = maxf(24.0, float(row.text_lines.size()) * 16.0 + 8.0)
		for sub in d.get("sub", []):
			band_height += float(Kit.fit(String(sub), Style.SMALL, r.size.x - 18.0, 1).size()) * 14.0
		if d.has("bar"):
			band_height += 10.0
		if d.has("status") and String(d.get("status", "")) != "":
			band_height += 14.0
		var labels: Array = d.get("buttons", [])
		var button_rows: int = _button_row_count(labels, r.size.x, String(d.get("kind", ""))) if not labels.is_empty() else 0
		_field.position = Vector2(r.position.x + 9.0, r.position.y + band_height + 3.0)
		_field.size = Vector2(r.size.x - 18.0, field_height)
		if (arrived or not _user_moved) and _field.position.y < 0.0:
			# A name field that sits above the top (a card pinned below it, e.g.
			# Allow all, or a card that grew) is brought into view; once the user
			# scrolls, the scroll is theirs.
			var want: float = minf(scroll_y - _field.position.y, maxf(0.0, _content_height - size.y))
			if want != scroll_y:
				scroll_y = want
				_layout()
				return
		_field.placeholder_text = String(d.get("field", ""))
		_field.visible = _field.position.y >= 0.0 and _field.position.y + field_height <= r.end.y - float(button_rows) * 44.0 and _field.position.y + field_height <= size.y
		return
	_field.visible = false
	_field_id = null
	_field.text = ""


func _draw() -> void:
	for row in _rows:
		var r: Rect2 = _visible_rect(row.rect)
		if r.end.y <= 0.0 or r.position.y >= size.y:
			continue
		var d: Dictionary = row.drop
		var own: bool = String(d.get("kind", "")) == "me"
		var color: Color = Kit.TEXT_2 if own else Kit.TEXT
		var ty: float = r.position.y + 15.0
		for line in row.text_lines:
			_draw_text(Vector2(r.position.x + 9.0, ty), String(line), Style.SMALL, color)
			ty += 16.0
		for sub in d.get("sub", []):
			for line in Kit.fit(String(sub), Style.SMALL, r.size.x - 18.0, 1):
				_draw_text(Vector2(r.position.x + 9.0, ty), String(line), Style.SMALL, Kit.MUTED)
				ty += 14.0
		if d.has("bar"):
			var bar_width: float = r.size.x - 18.0
			draw_rect(Rect2(r.position.x + 9.0, ty, bar_width, 3.0), Kit.LINE)
			draw_rect(Rect2(r.position.x + 9.0, ty, bar_width * clampf(float(d.bar), 0.0, 1.0), 3.0), Kit.ACCENT)
			ty += 10.0
		if String(d.get("status", "")) != "":
			for line in Kit.fit(String(d.status), Style.SMALL, r.size.x - 18.0, 1):
				_draw_text(Vector2(r.position.x + 9.0, ty), String(line), Style.SMALL, Kit.GOLD)
			ty += 14.0
		if d.has("field") and not bool(d.get("done", false)):
			ty += 30.0
		if not own and not bool(d.get("done", false)):
			var labels: Array = d.get("buttons", [])
			for item in _button_rects(r, labels, String(d.get("kind", ""))):
				var label: String = item.label
				var br: Rect2 = item.rect
				var pressed: bool = (d.get("pressed", []) as Array).has(label)
				_hex(br, Kit.ACCENT if pressed or label == labels[0] else Kit.FACE_ACTIVE)
				_draw_text(Vector2(br.get_center().x - Kit.width_of(label, Style.SMALL, Kit.bold()) / 2.0, br.get_center().y + 4.0), label, Style.SMALL, Kit.DARK if pressed or label == labels[0] else Kit.TEXT_2)
			if bool(d.get("fold", false)) and String(d.get("kind", "")) != "permission":
				var cx: float = r.end.x - 16.0
				var cy: float = r.position.y + 12.0
				draw_line(Vector2(cx - 4.0, cy - 4.0), Vector2(cx + 4.0, cy + 4.0), Kit.MUTED, Style.LINE_W)
				draw_line(Vector2(cx + 4.0, cy - 4.0), Vector2(cx - 4.0, cy + 4.0), Kit.MUTED, Style.LINE_W)
		# The permission drop has no close mark.
	# A narrow top mask, drawn last over all visible rows.
	for i in range(TOP_FADE_HEIGHT):
		draw_rect(Rect2(0.0, float(i), size.x, 1.0), Color(Kit.BG_OUT, _top_fade_alpha(i)))


func _top_fade_alpha(row: int) -> float:
	return (float(TOP_FADE_HEIGHT) - float(row)) / float(TOP_FADE_HEIGHT)


func _draw_text(at: Vector2, value: String, font_size: int, color: Color) -> void:
	if at.y >= -2.0 and at.y <= size.y + 12.0:
		draw_string(Kit.font(), at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Flat top six point button, shared by every stream action.
func _hex(r: Rect2, color: Color) -> void:
	var p: PackedVector2Array = HexHandle.shape(r.get_center(), r.size.x, r.size.y)
	draw_colored_polygon(p, color)
	Kit.outline(self, p, Color(Kit.ACCENT, 0.65), Style.LINE_W)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_begin(event.position)
		else:
			_finish(event.position)
	elif event is InputEventMouseMotion and _dragging:
		_move(event.position)
	elif event is InputEventScreenTouch:
		if event.pressed:
			_begin(event.position)
		else:
			_finish(event.position)
	elif event is InputEventScreenDrag and _dragging:
		_move(event.position)


func _begin(point: Vector2) -> void:
	_start = point
	_start_row = _row_at(point)
	_dragging = true
	_scrolled = false


func _finish(point: Vector2) -> void:
	if not _dragging:
		return
	_dragging = false
	var delta: Vector2 = point - _start
	if absf(delta.x) >= SWIPE and absf(delta.x) > absf(delta.y) and _start_row != null:
		drop_folded.emit(_start_row)
	elif not _scrolled and delta.length() < 20.0:
		for fold in _folds:
			if fold.rect.has_point(point) and fold.rect.has_point(_start):
				drop_folded.emit(fold.id)
				return
		for button in _buttons:
			if button.rect.has_point(point) and button.rect.has_point(_start):
				drop_pressed.emit(button.id, button.label)
				break


func _move(point: Vector2) -> void:
	var dy: float = point.y - _start.y
	if absf(dy) > 2.0:
		_scrolled = true
		_user_moved = true
		scroll_y += dy
		_scroll_clamp()
		_start = point
		_rebuild_button_hits()
		_place_field()
		queue_redraw()


func _row_at(point: Vector2) -> Variant:
	for row in _rows:
		if _visible_rect(row.rect).has_point(point):
			return row.id
	return null
