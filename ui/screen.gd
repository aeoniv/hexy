extends Control
## THE SCREEN (s6 screen): the prototype's phone (interface.css .phone-frame
## and its "Bands" block), top to bottom:
##   dials   88 px   ui/dials_band.gd  human | world | hexy + the gear
##   title   top 90  the state's name ("01 Hexy"), 600 10px mono, muted
##   scene   fills   ui/cube_view.gd   the 3D cube, the core in 01
##   chat    176 px  ui/chat_band.gd   line · card · prompt
## and in 08 the settings panel (ui/out_panel.gd) over the scene, inset 176
## 16 (band) 16, with the dials drawn large. The background is the frame's
## radial-gradient(ellipse at 50% 40%, #0d1e30 0%, #02050b 70%); the chat
## band rgba(6,10,18,0.92) under a 1 px rgba(56,189,248,0.18) rule.
## One unit for every size: u = min(width / 412, height / 840), the
## prototype's CSS px scaled to the display, never under 1 (a screen smaller
## than the design phone is laid out 1:1, as the console lays out a 360 x 740
## phone: its rings shrink, its words do not). The dials, chat and panel sit
## in a 412 u column, centred; the scene is the whole rect between the bands.
## THE RINGS' SIZES (face-f): one layout, ui/frame_geometry.gd ring_layout of
## the column's scene in CSS px (the column less its 1 px border, between the
## bands), scaled by u: at 412 x 840 the scene is 410 x 574 (hours 196, seats
## 168, needs 124, creature 108, the face's disc 232); at 360 x 740 it is
## 358 x 474 (170, 142, 98, 82, 180). No radius is written anywhere else. The screen holds no state: it draws the model it is handed
## (scripts/integration/screen_model.gd) and hands every gesture back to it.
## Keys 1-8 jump to that state (interface.keys).

const Kit = preload("res://ui/kit.gd")
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const DialsBand = preload("res://ui/dials_band.gd")
const CubeView = preload("res://ui/cube_view.gd")
const ChatBand = preload("res://ui/chat_band.gd")
const OutPanel = preload("res://ui/out_panel.gd")

## The design phone (CSS px) and its two bands: the kit's numbers.
const DESIGN_W: float = 412.0
const DESIGN_H: float = 840.0
const DIALS_H: float = FrameGeometry.DIALS_BAND
const CHAT_H: float = FrameGeometry.CHAT_BAND

var model: Object = null
var dials: Control
var cube: Control
var chat: Control
var out: Control
var title_label: Label
var u: float = 1.0
var column: Rect2 = Rect2()
## The rings' layout in CSS px (frame_geometry.ring_layout of the scene): x u for px.
var ring: Dictionary = {}
## >= 0: the keyboard height to lay out for (tests); < 0: the OS's.
var keyboard_override: float = -1.0
var _kb_h: float = 0.0
var _anim: bool = false
var _bg: GradientTexture2D


func _init() -> void:
	name = "Screen"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	cube = CubeView.new()
	cube.name = "Scene"
	dials = DialsBand.new()
	dials.name = "Dials"
	chat = ChatBand.new()
	chat.name = "Chat"
	out = OutPanel.new()
	out.name = "Out"
	title_label = Label.new()
	title_label.name = "Title"
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_override("font", Kit.bold())
	title_label.add_theme_color_override("font_color", Kit.MUTED)
	for c in [cube, out, dials, chat, title_label]:
		add_child(c)
	for c in [dials, cube, chat, out]:
		c.set("on_gesture", gesture)
	var g: Gradient = Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.7, 1.0])
	g.colors = PackedColorArray([Kit.BG_IN, Kit.BG_OUT, Kit.BG_OUT])
	_bg = GradientTexture2D.new()
	_bg.gradient = g
	_bg.fill = GradientTexture2D.FILL_RADIAL
	_bg.fill_from = Vector2(0.5, 0.5)
	_bg.fill_to = Vector2(1.0, 0.5)
	_bg.width = 256
	_bg.height = 256
	set_process(false)


func bind(p_model: Object) -> void:
	model = p_model
	# A Save says "saving ..." and the brain's (slow) encode runs off-frame.
	if "defer_save" in model:
		model.set("defer_save", true)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		refresh()


func layout() -> void:
	u = maxf(1.0, minf(size.x / DESIGN_W, size.y / DESIGN_H))
	var w: float = minf(size.x, DESIGN_W * u)
	column = Rect2(Vector2((size.x - w) / 2.0, 0), Vector2(w, size.y))
	var big: bool = model != null and int(model.get("state")) == 8
	var dh: float = DIALS_H * u
	var ch: float = CHAT_H * u
	dials.position = column.position
	dials.size = Vector2(w, (176.0 if big else DIALS_H) * u)
	# The soft keyboard, when open, lifts the chat band (and its card's name
	# field, Save / Discard) to sit on top of it; the scene shrinks above.
	_kb_h = keyboard_height()
	var chat_top: float = maxf(dh, size.y - ch - _kb_h)
	chat.position = Vector2(column.position.x, chat_top)
	chat.size = Vector2(w, ch)
	cube.position = Vector2(0, dh)
	cube.size = Vector2(size.x, maxf(0.0, chat_top - dh))
	ring = scene_layout(w, chat_top - dh)
	cube.set("ring", ring)
	out.position = Vector2(column.position.x + 16.0 * u, 176.0 * u)
	out.size = Vector2(w - 32.0 * u, maxf(0.0, chat_top - 176.0 * u))
	title_label.position = Vector2(column.position.x, 90.0 * u)
	title_label.size = Vector2(w, 14.0 * u)
	title_label.add_theme_font_size_override("font_size", maxi(6, int(round(10.0 * u))))
	chat.call("layout", u)


## The rings' layout of a column `w` px wide over a scene `h` px high: the
## kit's ring_layout of the scene in CSS px (less the 1 px border each side).
func scene_layout(w: float, h: float) -> Dictionary:
	return FrameGeometry.ring_layout(w / u - 2.0 * FrameGeometry.BORDER, h / u - 2.0 * FrameGeometry.BORDER)


## The soft keyboard's height in this screen's units (0 when closed, and on
## desktop). DisplayServer gives window pixels; the canvas is stretched.
func keyboard_height() -> float:
	if keyboard_override >= 0.0:
		return keyboard_override
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	var kb: int = DisplayServer.virtual_keyboard_get_height()
	if kb <= 0 or not is_inside_tree():
		return 0.0
	var win: Vector2i = DisplayServer.window_get_size()
	var vp: Vector2 = get_viewport_rect().size
	return float(kb) * (vp.y / float(win.y)) if win.y > 0 else 0.0


## A name field or the prompt has focus: watch the keyboard each frame
## (Android sends no signal when it opens or closes).
func _editing() -> bool:
	return bool(chat.call("editing"))


## A 04 Save is running on its worker (the model polls it per frame).
func _saving() -> bool:
	return model != null and model.has_method("saving_now") and bool(model.call("saving_now"))


## Redraw every part from the model at `now_ms` (default: the clock).
func refresh(now_ms: int = -1) -> void:
	if model == null:
		return
	var now: int = Clock.now_ms() if now_ms < 0 else now_ms
	layout()
	var st: int = int(model.get("state"))
	var hold: int = int(model.get("dial_hold"))
	dials.call("show_view", model.call("dials_view"), u, st == 8, hold, dial_values(hold))
	cube.call("show_model", model, u, now)
	chat.call("show_view", model.call("chat_line", now), model.call("card_view"))
	out.visible = st == 8
	if st == 8:
		out.call("show_view", model.call("face_view", 8), u)
	title_label.text = String(model.call("title"))
	_anim = _moving(now)
	set_process(_anim or _editing() or _kb_h > 0.0 or _saving())
	queue_redraw()


## Something moves: a turn, a timed line, a flash, a fade, or the 01 core
## breathing (engine.ts breathe runs while 01 is on screen).
func _moving(now: int) -> bool:
	return now < int(model.call("busy_until")) + 50 or bool(model.get("core_mode")) and not bool(model.get("config_mode"))


func _process(_dt: float) -> void:
	var now: int = Clock.now_ms()
	if absf(keyboard_height() - _kb_h) > 0.5:
		refresh(now)
	# A Save running on its worker: its answer lands here.
	if _saving() and bool(model.call("poll_save", now)):
		refresh(now)
	if _anim:
		animate(now)
	elif not _editing() and _kb_h <= 0.0 and not _saving():
		set_process(false)


## Per frame while something moves: the cube's redraw and the chat line;
## the views are rebuilt on a tick or a gesture (refresh), never per frame.
func animate(now_ms: int) -> void:
	if model == null:
		return
	cube.call("animate", now_ms)
	chat.call("show_line", model.call("chat_line", now_ms))
	if not _moving(now_ms):
		_anim = false
		if not _editing() and _kb_h <= 0.0 and not _saving():
			set_process(false)
		cube.call("animate", now_ms)


## The six values a held dial shows on its segments (extras dial vals).
func dial_values(i: int) -> Array:
	if i < 0 or model == null:
		return []
	var t: Dictionary = model.get("tick")
	var out_v: Array = []
	match i:
		0:
			for s in model.call("human_signals"):
				var v: Variant = (s as Dictionary).get("value") if s is Dictionary else s
				out_v.append("—" if v == null else "%.1f" % float(v))
		1:
			for on in (model.call("dials_view")[1] as Dictionary)["segments"]:
				out_v.append("≠" if bool(on) else "=")
		2:
			var needs: Variant = t.get("needs")
			for j in range(6):
				var nv: Variant = (needs as Array)[j] if needs is Array and (needs as Array).size() == 6 else null
				out_v.append("—" if nv == null else "%.1f" % float(nv))
	return out_v


## Every gesture of every part comes here and goes to the model.
func gesture(kind: String, arg: Variant) -> void:
	if model == null:
		return
	var now: int = Clock.now_ms()
	match kind:
		"dial":
			model.call("tap_dial", int(arg), now)
		"hold_dial":
			model.call("hold_dial", int(arg), now)
		"release_dial":
			model.call("release_dial")
		"gear":
			model.call("gear", now)
		"corner":
			model.call("tap_corner", String(arg), now)
		"hold_corner":
			model.call("hold_corner", String(arg), now)
		"release_corner":
			model.call("release_corner")
		"edge":
			model.call("tap_edge", int(arg), now)
		"swipe_edge":
			var a: Array = arg
			model.call("swipe_edge", int(a[0]), (a[1] as Vector2).x, (a[1] as Vector2).y, now)
		"swipe":
			model.call("swipe", (arg as Vector2).x, (arg as Vector2).y, now, u)
		"wheel":
			model.call("wheel", int(arg), now)
		"double_tap":
			model.call("double_tap", now)
		"long_press":
			model.call("long_press", now)
		"say_held":
			model.call("say", String(arg), now, true)
		"centre":
			model.call("centre_tap", now)
		"raise":
			model.call("raise_card", now)
		"face":
			var r: Dictionary = model.call("face_tap", arg as Dictionary, now)
			if r.get("focus_prompt", false):
				chat.call("focus_prompt")
		"chat_line":
			model.call("tap_chat_line", now)
		"card_accept":
			# The name as the field holds it now (Save or Enter): the model
			# never acts on a stale copy of what was typed.
			if arg is String:
				model.set("card_field", String(arg))
			var r2: Dictionary = model.call("card_accept", now)
			if r2.get("focus_field", false):
				chat.call("focus_field")

		"card_dismiss":
			model.call("card_dismiss", now)
		"card_swipe":
			model.call("card_swipe", float(arg), now)
		"card_field":
			model.set("card_field", String(arg))
			return
		"editing":
			# A field took or left focus: watch the keyboard.
			refresh(now)
			return
		"typing":
			model.call("set_typing", int(arg))
			if int(model.get("state")) == 2:
				cube.call("show_model", model, u, now)
			return
		"send":
			model.call("send", String(arg), now)
		"setting":
			var s: Array = arg
			model.call("set_setting", String(s[0]), s[1], now)
		"out":
			_out(arg as Dictionary, now)
	refresh(now)


func _out(a: Dictionary, now: int) -> void:
	match String(a.get("do", "")):
		"close":
			model.call("close_config", now)
		"fold":
			model.call("tap_fold", String(a["group"]))
		"subfold":
			model.call("tap_subfold", now)
		"act":
			model.call("out_act", a["item"], now)
		"say":
			model.call("say", String(a["text"]), now)


func _unhandled_input(event: InputEvent) -> void:
	if model == null or not (event is InputEventKey) or not (event as InputEventKey).pressed:
		return
	var k: Key = (event as InputEventKey).keycode
	if k >= KEY_1 and k <= KEY_8:
		model.call("key", int(k - KEY_1) + 1, Clock.now_ms())
		refresh()
		get_viewport().set_input_as_handled()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Kit.BG_OUT, true)
	# radial-gradient(ellipse at 50% 40%) farthest-corner: rx = 0.707 w, ry = 0.849 h.
	var c: Vector2 = Vector2(size.x * 0.5, size.y * 0.4)
	var r: Vector2 = Vector2(size.x * 0.7071, size.y * 0.8485)
	draw_texture_rect(_bg, Rect2(c - r, r * 2.0), false)
	var top: float = chat.position.y
	draw_rect(Rect2(Vector2(0, top), Vector2(size.x, size.y - top)), Color(6.0 / 255.0, 10.0 / 255.0, 18.0 / 255.0, 0.92), true)
	draw_rect(Rect2(Vector2(0, top), Vector2(size.x, maxf(1.0, 1.0 * u))), Color(Kit.ACCENT, 0.18), true)
