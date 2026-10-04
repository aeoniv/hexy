extends Control
## 08 OUT (s6 screen): the prototype's .config-panel (interface.css; extras.ts
## settingsHtml), over the scene while the cube is hidden: inset 176 16
## (band) 16, rgba(8,14,24,0.88), 1 px rgba(56,189,248,0.3), radius 28,
## padding 24 20, gap 18.
##   header  "OUT" 16px sans bold accent, ✕ 18px #94a3b8 (closes 08), a
##           1 px rgba(56,189,248,0.15) rule 12 px under it
##   list    scrolls (drag): "d {d}" 700 13px gold centred, then the folds
##           Brain · Add-ons · Connect · Language model · Memory · Screen ·
##           Leave (.config-fold: 1 px rgba(56,189,248,0.15), radius 14,
##           padding 8 10; summary bold accent), one open at a time
##   items   .config-item rows (rgba(15,23,42,0.6), 1 px
##           rgba(255,255,255,0.06), radius 14, padding 12 14; label 13px
##           #e2e8f0, sub 10px mono #64748b) holding a value, a switch
##           (18 px), a choice, a slider (45 %), a text field; .config-act
##           buttons (min-height 36, padding 0 14, radius 12, accent; danger
##           red), right-aligned
## Every control goes through the model: a setting through setting_set (it
## changes only when the backend accepts it; else the line says why), a
## button through its action. A value nobody has set is drawn unknown
## (switch dashed, "—").

const Kit = preload("res://ui/kit.gd")

var on_gesture: Callable = Callable()
var u: float = 1.0
var view: Dictionary = {}
var scroll: float = 0.0
## Laid-out elements: {kind, rect, ...} in panel coordinates (before scroll
## for the list ones: `list` true).
var els: Array[Dictionary] = []
var list_rect: Rect2 = Rect2()
var content_h: float = 0.0
var name_edit: LineEdit
## The list's clip: rows scroll inside it.
var clip: Control

var _press_at: Vector2 = Vector2.ZERO
var _press_scroll: float = 0.0
var _dragging: bool = false
var _pressed: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	clip = Control.new()
	clip.name = "List"
	clip.clip_contents = true
	clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip.draw.connect(_draw_list)
	add_child(clip)
	name_edit = LineEdit.new()
	name_edit.name = "NameField"
	name_edit.visible = false
	var empty := StyleBoxEmpty.new()
	for st in ["normal", "focus", "read_only"]:
		name_edit.add_theme_stylebox_override(st, empty)
	name_edit.add_theme_color_override("font_color", Kit.INK)
	name_edit.text_submitted.connect(func(t: String):
		_emit("setting", ["name", t])
		name_edit.release_focus())
	clip.add_child(name_edit)


func show_view(v: Dictionary, unit: float) -> void:
	view = v
	u = unit
	_layout()
	queue_redraw()


func _fs(n: float) -> int:
	return maxi(6, int(round(n * u)))


func _layout() -> void:
	els.clear()
	var pad: Vector2 = Vector2(20.0, 24.0) * u
	var w: float = size.x - 2.0 * pad.x
	var y: float = pad.y
	var hh: float = Kit.sans_bold().get_height(_fs(16))
	els.append({"kind": "title", "rect": Rect2(Vector2(pad.x, y), Vector2(w, hh)), "list": false})
	els.append({"kind": "close", "rect": Rect2(Vector2(size.x - pad.x - 40.0 * u, y + hh / 2.0 - 20.0 * u), Vector2(40.0 * u, 40.0 * u)), "list": false})
	y += hh + 12.0 * u
	els.append({"kind": "rule", "rect": Rect2(Vector2(pad.x, y), Vector2(w, 1.0 * u)), "list": false})
	y += 1.0 * u + 18.0 * u
	list_rect = Rect2(Vector2(pad.x, y), Vector2(w, maxf(0.0, size.y - pad.y - y)))
	var ly: float = 0.0
	var ah: float = Kit.bold().get_height(_fs(13))
	els.append({"kind": "align", "rect": Rect2(Vector2(0, ly), Vector2(w, ah)), "list": true, "text": String(view.get("align", "d —"))})
	ly += ah + 12.0 * u
	for g in view.get("groups", []):
		var gd: Dictionary = g
		var sh: float = Kit.sans_bold().get_height(_fs(13))
		var top: float = ly
		var inner_y: float = ly + 8.0 * u + sh
		var items_h: float = 0.0
		var item_els: Array[Dictionary] = []
		if bool(gd["open"]):
			inner_y += 8.0 * u
			for it in gd["items"]:
				var e: Dictionary = _item(it, Rect2(Vector2(10.0 * u, inner_y), Vector2(w - 20.0 * u, 0)))
				item_els.append(e)
				inner_y += (e["rect"] as Rect2).size.y + 6.0 * u
				items_h += (e["rect"] as Rect2).size.y + 6.0 * u
			inner_y -= 6.0 * u
		var fold_h: float = inner_y + 8.0 * u - top
		els.append({"kind": "fold", "rect": Rect2(Vector2(0, top), Vector2(w, fold_h)), "list": true, "title": gd["title"],
			"open": gd["open"], "head": Rect2(Vector2(0, top), Vector2(w, 8.0 * u + sh + 8.0 * u))})
		els.append_array(item_els)
		ly = top + fold_h + 12.0 * u
	content_h = ly
	scroll = clampf(scroll, 0.0, maxf(0.0, content_h - list_rect.size.y))
	clip.position = list_rect.position
	clip.size = list_rect.size
	_place_name_edit()
	clip.queue_redraw()


## One item's element at `r` (x, y, width); its height set here.
func _item(it: Dictionary, r: Rect2) -> Dictionary:
	var e: Dictionary = it.duplicate()
	e["list"] = true
	e["kind"] = "item"
	var t: String = String(it["type"])
	match t:
		"act":
			var bw: float = Kit.width_of(String(it["label"]), _fs(13), Kit.sans()) + 28.0 * u + 2.0 * u
			e["rect"] = Rect2(Vector2(r.end.x - bw, r.position.y + 4.0 * u), Vector2(bw, 36.0 * u))
			e["rect"] = (e["rect"] as Rect2).grow_individual(0, 0, 0, 0)
			var full: Rect2 = Rect2(r.position, Vector2(r.size.x, 44.0 * u))
			e["slot"] = full
		"note":
			e["rect"] = Rect2(r.position, Vector2(r.size.x, Kit.font().get_height(_fs(10)) + 2.0 * u))
		"fold":
			e["rect"] = Rect2(r.position, Vector2(r.size.x, 6.0 * u + Kit.sans_bold().get_height(_fs(13)) + 6.0 * u))
		_:
			var sub: String = String(it.get("sub", ""))
			var h: float = 12.0 * u * 2.0 + Kit.sans().get_height(_fs(13)) + (Kit.font().get_height(_fs(10)) if sub != "" else 0.0)
			e["rect"] = Rect2(r.position, Vector2(r.size.x, maxf(h, 18.0 * u + 24.0 * u)))
	return e


func _place_name_edit() -> void:
	name_edit.visible = false
	for e in els:
		if String(e.get("type", "")) == "text":
			var r: Rect2 = _shown(e)
			var fr: Rect2 = Rect2(Vector2(r.end.x - 14.0 * u - r.size.x * 0.45, r.get_center().y - 13.0 * u), Vector2(r.size.x * 0.45, 26.0 * u))
			if list_rect.encloses(fr):
				name_edit.visible = true
				name_edit.position = fr.position - list_rect.position + Vector2(4.0 * u, 0)
				name_edit.size = fr.size - Vector2(8.0 * u, 0)
				name_edit.add_theme_font_size_override("font_size", _fs(12))
				if not name_edit.has_focus():
					name_edit.text = "" if e.get("value") == null else str(e["value"])


## An element's rect on screen (list ones scrolled).
func _shown(e: Dictionary) -> Rect2:
	var r: Rect2 = e["rect"]
	if bool(e.get("list", false)):
		return Rect2(r.position + list_rect.position - Vector2(0, scroll), r.size)
	return r


## The action of a tap at p ({} none).
func action_at(p: Vector2) -> Dictionary:
	for e in els:
		var k: String = String(e["kind"])
		if k == "close" and _shown(e).has_point(p):
			return {"do": "close"}
	if not list_rect.has_point(p):
		return {}
	for e in els:
		var k2: String = String(e["kind"])
		var r: Rect2 = _shown(e)
		if k2 == "item" and r.has_point(p):
			match String(e["type"]):
				"act":
					return {"do": "act", "item": e}
				"fold":
					return {"do": "subfold"}
				"switch":
					if e.get("denied", false) == true:
						return {"do": "act", "item": {"do": "open_settings", "sense": String(e.get("label", ""))}}
					if bool(e.get("disabled", false)):
						return {"do": "say", "text": "%s: %s" % [e["label"], e.get("sub", "fixed")]}
					return {"do": "setting", "key": e["key"], "value": not (e.get("on") == true)}
				"select":
					var ch: Array = e["choices"]
					var cur: int = ch.find(e.get("value"))
					return {"do": "setting", "key": e["key"], "value": ch[(cur + 1) % ch.size()]}
				"slider":
					var tr: Rect2 = _track(r)
					var t: float = clampf((p.x - tr.position.x) / maxf(1.0, tr.size.x), 0.0, 1.0)
					var mn: float = float(e["min"])
					var mx: float = float(e["max"])
					var st: float = float(e["step"])
					return {"do": "setting", "key": e["key"], "value": snappedf(mn + t * (mx - mn), st)}
				"text":
					return {"do": "focus_name"}
				"row":
					return {"do": "say", "text": "%s: %s%s" % [e["label"], e.get("value", "—"), (" — " + String(e["sub"])) if String(e.get("sub", "")) != "" else ""]}
			return {}
		if k2 == "fold" and Rect2(r.position, (e["head"] as Rect2).size).has_point(p):
			return {"do": "fold", "group": e["title"]}
	return {}


func _track(r: Rect2) -> Rect2:
	var w: float = r.size.x * 0.45
	return Rect2(Vector2(r.end.x - 14.0 * u - w, r.get_center().y - 2.0 * u), Vector2(w, 4.0 * u))


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			_pressed = true
			_press_at = mb.position
			_press_scroll = scroll
			_dragging = false
		elif _pressed:
			_pressed = false
			if not _dragging:
				tap(mb.position)
		accept_event()
	elif event is InputEventMouseMotion and _pressed:
		var mm: InputEventMouseMotion = event
		var dy: float = mm.position.y - _press_at.y
		if absf(dy) > 10.0 * u:
			_dragging = true
		if _dragging:
			scroll = clampf(_press_scroll - dy, 0.0, maxf(0.0, content_h - list_rect.size.y))
			_place_name_edit()
			clip.queue_redraw()
		accept_event()
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var wb: InputEventMouseButton = event
		if wb.button_index == MOUSE_BUTTON_WHEEL_DOWN or wb.button_index == MOUSE_BUTTON_WHEEL_UP:
			scroll = clampf(scroll + (40.0 if wb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -40.0) * u, 0.0, maxf(0.0, content_h - list_rect.size.y))
			_place_name_edit()
			clip.queue_redraw()


func tap(p: Vector2) -> void:
	var a: Dictionary = action_at(p)
	match String(a.get("do", "")):
		"":
			return
		"focus_name":
			if name_edit.visible:
				name_edit.grab_focus()
		"setting":
			_emit("setting", [a["key"], a["value"]])
		_:
			_emit("out", a)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


# --- drawing ------------------------------------------------------------------------------

func _draw() -> void:
	Kit.round_rect(self, Rect2(Vector2.ZERO, size), 28.0 * u, Color(8.0 / 255.0, 14.0 / 255.0, 24.0 / 255.0, 0.88), Color(Kit.ACCENT, 0.3), 1.0 * u)
	for e in els:
		if bool(e.get("list", false)):
			continue
		var r: Rect2 = e["rect"]
		match String(e["kind"]):
			"title":
				draw_string(Kit.sans_bold(), Vector2(r.position.x, r.position.y + Kit.sans_bold().get_ascent(_fs(16))), "OUT",
					HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(16), Kit.ACCENT)
			"close":
				Kit.text_centre(self, r.get_center() + Vector2(10.0 * u, 0), "✕", _fs(18), Kit.SLATE, Kit.sans())
			"rule":
				draw_rect(r, Color(Kit.ACCENT, 0.15))


## The list, in the clip's coordinates (scrolled).
func _draw_list() -> void:
	var ci: CanvasItem = clip
	for e in els:
		if not bool(e.get("list", false)):
			continue
		var r2: Rect2 = Rect2((e["rect"] as Rect2).position - Vector2(0, scroll), (e["rect"] as Rect2).size)
		if r2.end.y < 0.0 or r2.position.y > list_rect.size.y:
			continue
		match String(e["kind"]):
			"align":
				Kit.text_mid(ci, Vector2(r2.get_center().x, r2.position.y + Kit.bold().get_ascent(_fs(13))), String(e["text"]), _fs(13), Kit.GOLD, Kit.bold())
			"fold":
				Kit.round_rect(ci, r2, 14.0 * u, Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.15), 1.0 * u)
				var mark: String = "▼ " if bool(e["open"]) else "▶ "
				ci.draw_string(Kit.sans_bold(), Vector2(r2.position.x + 10.0 * u, r2.position.y + 8.0 * u + Kit.sans_bold().get_ascent(_fs(13))),
					mark + String(e["title"]), HORIZONTAL_ALIGNMENT_LEFT, r2.size.x - 20.0 * u, _fs(13), Kit.ACCENT)
			"item":
				_draw_item(ci, e, r2)


func _draw_item(ci: CanvasItem, e: Dictionary, r: Rect2) -> void:
	var t: String = String(e["type"])
	match t:
		"act":
			var danger: bool = e.get("danger", false) == true
			var c: Color = Kit.RED if danger else Kit.ACCENT
			Kit.round_rect(ci, r, 12.0 * u, Color(0, 0, 0, 0), c, 1.0 * u)
			Kit.text_centre(ci, r.get_center(), String(e["label"]), _fs(13), c, Kit.sans())
			return
		"note":
			ci.draw_string(Kit.font(), Vector2(r.position.x, r.position.y + Kit.font().get_ascent(_fs(10))), String(e["label"]),
				HORIZONTAL_ALIGNMENT_LEFT, r.size.x, _fs(10), Kit.SLATE_DIM)
			return
		"fold":
			Kit.round_rect(ci, r, 10.0 * u, Color(0, 0, 0, 0), Color(Kit.ACCENT, 0.15), 1.0 * u)
			ci.draw_string(Kit.sans_bold(), Vector2(r.position.x + 8.0 * u, r.position.y + 6.0 * u + Kit.sans_bold().get_ascent(_fs(13))),
				("▼ " if bool(e.get("open", false)) else "▶ ") + String(e["label"]), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(13), Kit.TEXT)
			return
	Kit.round_rect(ci, r, 14.0 * u, Color(15.0 / 255.0, 23.0 / 255.0, 42.0 / 255.0, 0.6), Color(1, 1, 1, 0.06), 1.0 * u)
	var x: float = r.position.x + 14.0 * u
	var right_w: float = r.size.x * 0.45 + 14.0 * u
	var label_w: float = r.size.x - 28.0 * u - (right_w if t in ["slider", "text", "select"] else 60.0 * u)
	# A row's value takes what it needs up to 45 % of the row (elided past
	# that); the label and sub get the rest, so the two never overlap.
	var row_val: String = str(e.get("value", "—"))
	var val_w: float = 0.0
	if t == "row":
		val_w = minf(Kit.width_of(row_val, _fs(13), Kit.sans_bold()), r.size.x * 0.45)
		label_w = r.size.x - 28.0 * u - val_w - 10.0 * u
	var sub: String = String(e.get("sub", ""))
	var lh: float = Kit.sans().get_height(_fs(13))
	var top: float = r.get_center().y - (lh + (Kit.font().get_height(_fs(10)) if sub != "" else 0.0)) / 2.0
	var rows: PackedStringArray = Kit.fit(String(e["label"]), _fs(13), label_w, 1, Kit.sans())
	if rows.size() > 0:
		ci.draw_string(Kit.sans(), Vector2(x, top + Kit.sans().get_ascent(_fs(13))), rows[0], HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(13), Kit.TEXT)
	if sub != "":
		var srows: PackedStringArray = Kit.fit(sub, _fs(10), label_w, 1)
		if srows.size() > 0:
			ci.draw_string(Kit.font(), Vector2(x, top + lh + Kit.font().get_ascent(_fs(10))), srows[0], HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(10), Kit.SLATE_DIM)
	var rx: float = r.end.x - 14.0 * u
	match t:
		"row":
			var vrows: PackedStringArray = Kit.fit(row_val, _fs(13), val_w + 1.0, 1, Kit.sans_bold())
			var val: String = vrows[0] if vrows.size() > 0 else ""
			var vw: float = Kit.width_of(val, _fs(13), Kit.sans_bold())
			ci.draw_string(Kit.sans_bold(), Vector2(rx - vw, r.get_center().y + Kit.sans_bold().get_ascent(_fs(13)) / 2.0 - 2.0 * u), val,
				HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(13), Kit.INK)
		"switch":
			var on: Variant = e.get("on")
			var box: Rect2 = Rect2(Vector2(rx - 18.0 * u, r.get_center().y - 9.0 * u), Vector2(18.0, 18.0) * u)
			var a: float = 0.5 if bool(e.get("disabled", false)) else 1.0
			if on == null:
				Kit.round_rect(ci, box, 3.0 * u, Color(0, 0, 0, 0), Color(Kit.GREY, 0.6 * a), 1.0 * u, 2.0 * u, 2.0 * u)
			elif on == true:
				Kit.round_rect(ci, box, 3.0 * u, Color(Kit.ACCENT, a), Kit.ACCENT, 1.0 * u)
				Kit.text_centre(ci, box.get_center(), "✓", _fs(13), Color(Kit.DARK, a), Kit.sans_bold())
			else:
				Kit.round_rect(ci, box, 3.0 * u, Color(0, 0, 0, 0), Color(Kit.GREY, 0.8 * a), 1.0 * u)
		"select":
			var sv: String = "—" if e.get("value") == null else str(e["value"])
			var sr: Rect2 = Rect2(Vector2(rx - r.size.x * 0.45, r.get_center().y - 13.0 * u), Vector2(r.size.x * 0.45, 26.0 * u))
			Kit.round_rect(ci, sr, 6.0 * u, Color("#0b1422"), Kit.LINE, 1.0 * u)
			ci.draw_string(Kit.sans(), Vector2(sr.position.x + 6.0 * u, sr.get_center().y + Kit.sans().get_ascent(_fs(12)) / 2.0 - 2.0 * u), sv + "  ▾",
				HORIZONTAL_ALIGNMENT_LEFT, sr.size.x - 8.0 * u, _fs(12), Kit.INK)
		"text":
			var tr: Rect2 = Rect2(Vector2(rx - r.size.x * 0.45, r.get_center().y - 13.0 * u), Vector2(r.size.x * 0.45, 26.0 * u))
			Kit.round_rect(ci, tr, 6.0 * u, Color("#0b1422"), Kit.LINE, 1.0 * u)
		"slider":
			var tk: Rect2 = _track(r)
			ci.draw_rect(tk, Color(Kit.ACCENT, 0.25))
			var v: Variant = e.get("value")
			if v != null:
				var f: float = clampf((float(v) - float(e["min"])) / maxf(0.0001, float(e["max"]) - float(e["min"])), 0.0, 1.0)
				ci.draw_rect(Rect2(tk.position, Vector2(tk.size.x * f, tk.size.y)), Kit.ACCENT)
				ci.draw_circle(Vector2(tk.position.x + tk.size.x * f, tk.get_center().y), 7.0 * u, Kit.ACCENT)
			else:
				Kit.text_mid(ci, Vector2(tk.get_center().x, tk.position.y - 4.0 * u), "—", _fs(11), Kit.MUTED)
