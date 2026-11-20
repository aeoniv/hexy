extends Control
## THE SCREEN (s6 screen): the prototype's phone (interface.css .phone-frame
## and its "Bands" block), top to bottom:
##   dials   72 px   ui/dials_band.gd  you | hexy + the hexagon handle (hm1)
##   scene   fills   ui/cube_view.gd   the frame's rings, the face turning, the creature on 01
##   chat    floats  ui/chat_band.gd   (hm1) the last lines and the text field over the
##                                     lower third of the field: no sheet, no rule
## and in 08 the settings panel (ui/out_panel.gd) over the whole scene under
## the dials, drawn large. No title caption: the state is the face itself.
## The background is the frame's
## radial-gradient(ellipse at 50% 40%, #0d1e30 0%, #02050b 70%); (hm1) the
## chat draws no band and no rule of its own.
## One unit for every size: u = min(width / 412, height / 840), the
## prototype's CSS px scaled to the display, never under 1 (a screen smaller
## than the design phone is laid out 1:1, as the console lays out a 360 x 740
## phone: its rings shrink, its words do not). (ly1) Every band takes the full
## width (no centred column); the dials start under the camera cutout, the
## chat ends over the gesture bar; layout_rects() is the one placer.
## THE RINGS' SIZES (face-f): one layout, ui/frame_geometry.gd ring_layout of
## the column's scene in CSS px (the column less its 1 px border, between the
## bands), scaled by u: at 412 x 840 the scene is 410 x 574 (hours 196, seats
## 168, needs 124, creature 108, the face's disc 232); at 360 x 740 it is
## 358 x 474 (170, 142, 98, 82, 180). No radius is written anywhere else.
## The screen holds no state: it draws the model it is handed
## (scripts/integration/screen_model.gd) and hands every gesture back to it.
## Keys 1-8 jump to that state (interface.keys).

const Kit = preload("res://ui/kit.gd")
const FrameGeometry = preload("res://ui/frame_geometry.gd")
const DialsBand = preload("res://ui/dials_band.gd")
const CubeView = preload("res://ui/cube_view.gd")
const ChatBand = preload("res://ui/chat_band.gd")
const OutPanel = preload("res://ui/out_panel.gd")
const Gestures = preload("res://ui/gestures.gd")
const HIT_TABLE_PATH: String = "res://ui/hit_table.gd"

## 08 shares the scene recognizer. Its map owns taps; drags and swipes do nothing (cb1); the pinch in returns to 01.
class SceneHost extends CubeView:
	var out_face: Control
	var covered_fingers: Dictionary = {}
	func _input(event: InputEvent) -> void:
		# Raw touch arrives before GUI picking. A touch on the floating chat
		# belongs to it until release, even if the keyboard moves the band.
		if event is InputEventScreenTouch:
			var t: InputEventScreenTouch = event
			var screen: Control = get_parent()
			var at: Vector2 = screen.get_global_transform_with_canvas().affine_inverse() * t.position
			if t.pressed and screen._over_chat(at):
				covered_fingers[t.index] = true
			if covered_fingers.has(t.index):
				if not t.pressed:
					covered_fingers.erase(t.index)
				return
		elif event is InputEventScreenDrag and covered_fingers.has(event.index):
			return
		super._input(event)

	func _feed(event: InputEvent) -> void:
		if model == null or int(model.get("state")) != 8:
			super._feed(event)
			return
		gestures.set("pinch_allowed", PackedStringArray(["in"]))
		for result: Dictionary in gestures.call("feed", event):
			if result.kind == "tap":
				var p: Vector2 = result.pos + position - out_face.position
				# (ly1) a tap released off the cell it was pressed on cancels.
				var o: Vector2 = Vector2(gestures.get("_origin")) + position - out_face.position
				if out_face.call("hit_rect_at", p) == out_face.call("hit_rect_at", o):
					out_face.tap(p)
			elif result.kind == "pinch":
				# (cb1) 08 closes from the gear (to where it came from) or the pinch in; no swipe.
				_result(result)

## The design phone (CSS px) and its two bands: the kit's numbers.
const DESIGN_W: float = 412.0
const DESIGN_H: float = 840.0
const DIALS_H: float = FrameGeometry.DIALS_BAND
const CHAT_H: float = FrameGeometry.CHAT_BAND
## (ui1) The collapsed chat's least height, CSS px: two bubbles and the 48 dp entry.
const CHAT_MIN: float = 200.0

var model: Object = null
var dials: Control
## (lv1) Whether the band draws its own two dials: never in the app (Live draws its dials inside its disc,
## ui/faces/face_live.gd); a test sets it to exercise the band as a component.
var band_dials: bool = false
var cube: Control
var chat: Control
var out: Control
var u: float = 1.0
var column: Rect2 = Rect2()
## The rings' layout in CSS px (frame_geometry.ring_layout of the scene): x u for px.
var ring: Dictionary = {}
## >= 0: the keyboard height to lay out for (tests); < 0: the OS's.
var keyboard_override: float = -1.0
var _kb_h: float = 0.0
## (f5) The unobscured window, in OS pixels. A resized window already avoids
## that part of the keyboard; subtract only the overlap that remains.
var _keyboard_window: Vector2 = Vector2.ZERO
var _keyboard_last: float = 0.0
var _keyboard_zero_at: int = -1
## (ly1) > 0 / with an area: the dp scale and safe area to lay out for (tests); else the OS's.
var dp_override: float = -1.0
var safe_override: Rect2 = Rect2()
## The safe area laid out for now.
var safe: Rect2 = Rect2()
## (ly1) The press mark: the handle pressed, brightened PRESS_MS.
var _press: Control
var press_rect: Rect2 = Rect2()
var press_ms: int = -1
var _anim: bool = false
var _bg: GradientTexture2D
## (f1) The hash of the "hexy hit:" table last printed (debug builds only; 0: none yet).
var _hit_hash: int = 0
var _drawn_skill_card: String = ""
## (f5) Model-only chat work is independent of animation and the hit table.
var _chat_dirty: bool = false
## Keep the keyboard layout still from pointer down to up. Focus is taken
## during that same GUI event, before the LineEdit has finished its press.
var _layout_fingers: Dictionary = {}


## (debug) The phase slider (ui/phase_debug.gd); null in a release build.
const PhaseDebugScript = preload("res://ui/phase_debug.gd")
var phase_debug: Control = null

func _phase_debug_picked(p: int) -> void:
	var st: Variant = cube.get("creature_stage")
	var rd: Variant = st.get("rd") if st is Object and is_instance_valid(st) else null
	if rd is RdBuildCharacter3D:
		(rd as RdBuildCharacter3D).set_phase_override(p)


func _init() -> void:
	name = "Screen"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_PASS
	cube = SceneHost.new()
	cube.name = "Scene"
	dials = DialsBand.new()
	dials.name = "Dials"
	chat = ChatBand.new()
	chat.name = "Chat"
	out = OutPanel.new()
	cube.out_face = out
	out.name = "Out"
	_press = Control.new()
	_press.name = "Press"
	_press.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_press.visible = false
	_press.draw.connect(_draw_press)
	for c in [cube, out, dials, chat, _press]:
		add_child(c)
	for c in [dials, cube, chat, out]:
		c.set("on_gesture", gesture)
	if OS.is_debug_build():
		chat.room.hits_changed.connect(_chat_hits_changed, CONNECT_DEFERRED)
		# (debug, build 158) the six phases on a thin slider under Hexy's top band
		phase_debug = PhaseDebugScript.new()
		phase_debug.picked.connect(_phase_debug_picked)
		add_child(phase_debug)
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
	if model != null and model.has_signal("chat_changed") and model.is_connected("chat_changed", _chat_changed):
		model.disconnect("chat_changed", _chat_changed)
	if model != null and model.has_signal("redraw_requested") and model.is_connected("redraw_requested", refresh):
		model.disconnect("redraw_requested", refresh)
	model = p_model
	# (cl1, gate 1) no last face across a bind: IN opens Connect until a face is used.
	cube.set("last_face", CubeView.FIRST_FACE)
	cube.call("rest_cube")
	if model.has_signal("redraw_requested"):
		model.connect("redraw_requested", refresh)
	if model.has_signal("chat_changed"):
		model.connect("chat_changed", _chat_changed)
	# A Save says "saving ..." and the brain's (slow) encode runs off-frame.
	if "defer_save" in model:
		model.set("defer_save", true)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		refresh()
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST and chat != null and _editing():
		chat.prompt.release_focus()
		DisplayServer.virtual_keyboard_hide()
		refresh()


func layout() -> void:
	var dp_now: float = display_dp()
	Kit.dp = dp_now
	if _layout_fingers.is_empty():
		_kb_h = keyboard_height()
	var big: bool = model != null and int(model.get("state")) == 8
	var L: Dictionary = layout_rects(size, safe_rect(), dp_now, big, chat_open(), _kb_h)
	u = float(L.u)
	column = L.column
	safe = L.safe
	var dr: Rect2 = L.dials
	var cr: Rect2 = L.chat
	var sr: Rect2 = L.scene
	var orr: Rect2 = L.out
	dials.position = dr.position
	dials.size = dr.size
	chat.position = cr.position
	chat.size = cr.size
	cube.position = sr.position
	cube.size = sr.size
	ring = L.ring
	cube.set("ring", ring)
	cube.set("column_w", column.size.x)
	out.position = orr.position
	out.size = orr.size
	chat.call("layout", u)
	_press.position = Vector2.ZERO
	_press.size = size
	cube.call("layout_scene")
	var pr: Dictionary = layout_proof()
	if phase_debug != null:
		var hr: Rect2 = pr.hexy
		var top: float = hr.end.y if hr.has_area() else sr.position.y
		var pw: float = minf(column.size.x, size.x - 32.0)
		phase_debug.size = Vector2(pw, maxf(22.0, 2.2 * u))
		phase_debug.position = Vector2((size.x - pw) * 0.5, top + 2.0)
	var said: String = "cube=%s hexy=%s chat=%s" % [_rs(pr.cube), _rs(pr.hexy), _rs(pr.chat)]
	if said != _layout_said:
		_layout_said = said
		print("hexy drawn: layout " + said)


## (gd7, owner go 2026-11-19) The screen's three rects in its own px: the cube's disc (bottom),
## Hexy's drawn disc (top; on Live it rides the skeleton's chest), the chat's resting zone.
var _layout_said: String = ""
func layout_proof() -> Dictionary:
	var c: Vector2 = cube.position + Vector2(cube.get("centre"))
	var r: float = float(cube.get("inner"))
	var hr: Rect2 = cube.call("hexy_rect")
	return {"cube": Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0),
		"hexy": Rect2(hr.position + cube.position, hr.size) if hr.has_area() else Rect2(),
		"chat": Rect2(chat.position, chat.size)}


static func _rs(r: Rect2) -> String:
	return "%d,%d,%dx%d" % [int(r.position.x), int(r.position.y), int(r.size.x), int(r.size.y)]


## (ly1) THE ONE LAYOUT: every rect of the screen from its size `sz`, the safe
## area `safe_area` (the part clear of the camera cutout and the gesture bar,
## this screen's units; an empty rect is the whole screen), `dp_units` (units
## per dp), the large dials of 08 (`big`), the chat as its own state
## (`talking`) and the soft keyboard's height `kb`. Nothing else places a band:
##   u       min(w / 412, h / 840), never under 1 (the words' and the strokes' unit)
##   column  the full width (no centred 412 column, no dead margins)
##   dials   from the safe top, 88 u high (176 u in 08), the full width
##   scene   (ui1) under the dials, as high as the rings' disc needs (the
##           width, the rings fitting the shorter side: frame_geometry
##           ring_layout, the hours ring 9 px in) so the rings sit right
##           under the dials; never less than leaves the chat CHAT_MIN
##   chat    the rest down to the keyboard or the safe bottom (the gesture
##           bar): at least CHAT_MIN u (two bubbles and the 48 dp entry), at
##           most half the screen (past that the scene takes it back); in
##           the chat state it fills from the dials down; in 08 176 u
##   out     08's panel: the scene's rect
##   ring    ring_layout of the scene in CSS px, plus `touch`: 48 dp in CSS px
static func layout_rects(sz: Vector2, safe_area: Rect2, dp_units: float, big: bool, talking: bool, kb: float) -> Dictionary:
	var sa: Rect2 = safe_area if safe_area.has_area() else Rect2(Vector2.ZERO, sz)
	sa = sa.intersection(Rect2(Vector2.ZERO, sz)) if sa.intersects(Rect2(Vector2.ZERO, sz)) else Rect2(Vector2.ZERO, sz)
	var uu: float = maxf(1.0, minf(sz.x / DESIGN_W, sz.y / DESIGN_H))
	var w: float = sz.x
	var top: float = sa.position.y
	var bottom: float = sz.y - maxf(kb, sz.y - sa.end.y)
	var dh: float = (176.0 if big else DIALS_H) * uu
	var ch: float = CHAT_H * uu
	var dials_r: Rect2 = Rect2(0.0, top, w, dh)
	# (hm1) The field: everything under the dials. The scene sits right under
	# the dials, as high as the rings' disc needs (the width), never past the
	# safe bottom; the chat floats over the field's lower third (at least
	# CHAT_MIN), down to the keyboard or the safe bottom; raised (`talking`)
	# its history covers the whole field. In 08 the panel keeps 176 u under it.
	var field_top: float = top + dh
	var safe_bottom: float = sa.end.y
	var field_h: float = maxf(0.0, safe_bottom - field_top)
	# (build 162, owner: "use the maximum screen size, then divide the screen by two") the chat
	# rests at its least height (two lines and the entry); the scene above it is Hexy's half and the cube's half
	var rest_h: float = minf(CHAT_MIN * uu, field_h)
	var chat_top: float = maxf(field_top, bottom - rest_h)
	if talking:
		chat_top = field_top
	# (hm1 fix) The scene fills the field from the dials to the chat's resting
	# zone (the keyboard never moves it: the chat and the keyboard overlay it).
	var scene_h: float = maxf(0.0, safe_bottom - rest_h - field_top)
	if big:
		chat_top = maxf(field_top, bottom - ch)
		scene_h = maxf(0.0, chat_top - field_top)
	var chat_r: Rect2 = Rect2(0.0, chat_top, w, maxf(0.0, bottom - chat_top))
	var scene_r: Rect2 = Rect2(0.0, field_top, w, scene_h)
	var rl: Dictionary = {}
	if scene_r.has_area():
		rl = FrameGeometry.ring_layout(w / uu - 2.0 * FrameGeometry.BORDER - 2.0 * FrameGeometry.SIDE_MARGIN, scene_r.size.y / uu - 2.0 * FrameGeometry.BORDER)
		if not rl.is_empty():
			rl["touch"] = Kit.TOUCH_DP * dp_units / uu
	return {"u": uu, "dp": dp_units, "safe": sa, "column": Rect2(0.0, 0.0, w, sz.y), "dials": dials_r,
		"chat": chat_r, "scene": scene_r, "out": scene_r, "ring": rl}


## (ly1) The display's safe area in this screen's units: the OS's on a phone
## (clear of the camera cutout and the gesture bar), else the whole screen.
## `safe_override` (tests) wins when it has an area.
func safe_rect() -> Rect2:
	if safe_override.has_area():
		return safe_override
	if not OS.has_feature("mobile") or not is_inside_tree():
		return Rect2(Vector2.ZERO, size)
	var win: Vector2i = DisplayServer.window_get_size()
	var sa: Rect2i = DisplayServer.get_display_safe_area()
	if win.x <= 0 or win.y <= 0 or sa.size.x <= 0 or sa.size.y <= 0:
		return Rect2(Vector2.ZERO, size)
	var vp: Vector2 = get_viewport_rect().size
	var k: Vector2 = Vector2(vp.x / float(win.x), vp.y / float(win.y))
	return Rect2(Vector2(sa.position) * k, Vector2(sa.size) * k)


## (ly1) Units per dp: on a phone its density (dpi / 160) through the canvas
## stretch; on a desktop and in tests one design px is one dp (u).
func display_dp() -> float:
	if dp_override > 0.0:
		return dp_override
	var uu: float = maxf(1.0, minf(size.x / DESIGN_W, size.y / DESIGN_H))
	if not OS.has_feature("mobile") or not is_inside_tree():
		return uu
	var win: Vector2i = DisplayServer.window_get_size()
	var dpi: int = DisplayServer.screen_get_dpi()
	if win.y <= 0 or dpi <= 0:
		return uu
	return get_viewport_rect().size.y / float(win.y) * float(dpi) / 160.0


## The rings' layout of a column `w` px wide over a scene `h` px high: the
## kit's ring_layout of the scene in CSS px (less the 1 px border each side).
func scene_layout(w: float, h: float) -> Dictionary:
	return FrameGeometry.ring_layout(w / u - 2.0 * FrameGeometry.BORDER - 2.0 * FrameGeometry.SIDE_MARGIN, h / u - 2.0 * FrameGeometry.BORDER)


## The soft keyboard's height in this screen's units (0 when closed, and on
## desktop). DisplayServer gives window pixels; the canvas is stretched.
func keyboard_height() -> float:
	if keyboard_override >= 0.0:
		return keyboard_override
	if not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD):
		return 0.0
	var kb: int = DisplayServer.virtual_keyboard_get_height()
	if not is_inside_tree():
		return 0.0
	var win: Vector2i = DisplayServer.window_get_size()
	var vp: Vector2 = get_viewport_rect().size
	return keyboard_inset(float(kb), Vector2(win), vp, _editing())


## (f5) Test seam for Android's two layouts: overlay and resized window.
## While the field owns the IME, reserve space even before its first height
## arrives (SwiftKey can report zero). The real height wins when available.
func keyboard_inset(reported: float, win: Vector2, viewport: Vector2, editing: bool, now_ms: int = -1) -> float:
	if win.y <= 0.0:
		return 0.0
	if _keyboard_window == Vector2.ZERO or not is_equal_approx(win.x, _keyboard_window.x) or (not editing and reported <= 0.0):
		_keyboard_window = win
		_keyboard_last = 0.0
		_keyboard_zero_at = -1
	_keyboard_window.y = maxf(_keyboard_window.y, win.y)
	var resized: float = maxf(0.0, _keyboard_window.y - win.y)
	var covered: float = reported
	if reported > 0.0:
		_keyboard_last = reported
		_keyboard_zero_at = -1
	elif editing and _keyboard_last > 0.0:
		# A transient zero must not drop a sent bubble into the closing IME.
		# A settled zero after a measured height is a dismissal, not a new IME.
		var now: int = Clock.now_ms() if now_ms < 0 else now_ms
		if _keyboard_zero_at < 0:
			_keyboard_zero_at = now
		covered = _keyboard_last if now - _keyboard_zero_at < 600 else resized
	elif editing:
		covered = maxf(resized, _keyboard_window.y * 0.45)
	var overlap: float = maxf(0.0, covered - resized)
	return overlap * viewport.y / win.y if overlap > 0.5 else 0.0


## (ch2) The chat is its own state (the model's chat_open).
func chat_open() -> bool:
	return model != null and bool(model.get("chat_open"))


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
	# (cl1, gate 1) a card's borrowed state never reaches the screen.
	if model.has_method("heal"):
		model.call("heal")
	layout()
	var st: int = int(model.get("state"))
	_show_dials(now)
	cube.call("show_model", model, u, now)
	# (ch2) While the chat is its own state the rings and the creature do not draw.
	# (hm1) The field stays drawn under the raised history.
	cube.visible = true
	if st == 7:
		var reflect_view: Dictionary = model.call("face_view", 7).duplicate()
		reflect_view["teach"] = cube.frame.get("teach", "")
		cube.face.show_view(reflect_view, u)
		cube._redraw_face()
	# (ui1) The chat is the chat, always: collapsed under the rings, expanded alone.
	_refresh_chat(now)
	var card: Dictionary = model.call("card_view")
	if bool(card.get("visible", false)) and String(card.get("kind", "")) == "person":
		var text: String = String(card.get("text", ""))
		var tick: Dictionary = model.get("tick")
		var peers: Array = tick.get("peers", []) if tick.get("peers") is Array else []
		for peer: Dictionary in peers:
			var skills: Array = peer.get("skills", []) if peer.get("skills") is Array else []
			for skill in skills:
				var name: String = String(skill)
				if name != "" and text.contains(name) and _drawn_skill_card != name:
					print("hexy drawn: card skill %s" % name)
					_drawn_skill_card = name
	else:
		_drawn_skill_card = ""
	out.visible = st == 8 and not chat_open()
	if st == 8:
		out.call("show_view", model.call("face_view", 8), u)
	_anim = _moving(now)
	set_process(_chat_dirty or _anim or _editing() or _kb_h > 0.0 or _saving() or press_ms >= 0)
	queue_redraw()
	if OS.is_debug_build():
		print_hits(now)


## (f1) The handles a finger can hit now, one "hexy hit:" line each (ui/hit_table.gd),
## printed only when the set changes and never while a face turns (the table of the
## face that settled). Debug builds only. Returns the lines printed.
func print_hits(now: int) -> PackedStringArray:
	var none: PackedStringArray = PackedStringArray()
	if not OS.is_debug_build() or model == null or bool(model.call("turning", now)) or bool(cube.call("cube_moving")):
		return none
	var hit_table: GDScript = load(HIT_TABLE_PATH)
	var lines: PackedStringArray = hit_table.lines_of(hit_table.collect(self, _face_name()), size)
	var h: int = hash("\n".join(lines)) if not lines.is_empty() else 0
	if h == _hit_hash:
		return none
	_hit_hash = h
	for l in lines:
		print(l)
	return lines


func _chat_hits_changed() -> void:
	print_hits(Clock.now_ms())


## (f5) Coalesce store changes until the next frame, after the writer finishes.
## A sent line, heard line or Hexy line wakes even a completely idle screen.
func _chat_changed() -> void:
	_chat_dirty = true
	set_process(true)


func _refresh_chat(now: int) -> void:
	_chat_dirty = false
	chat.call("show_view", model.call("chat_line", now), model.call("chat_view", now))


## The face in front by name: 01 is Connect's radar, 08 is "out".
func _face_name() -> String:
	var k: String = String(model.call("state_key"))
	return "connect" if k == "hexy" else k


## Something moves: a turn, a timed line, a flash, a pulse, a fade. Nothing
## else: no idle animation (the creature's stage renders on its own).
func _moving(now: int) -> bool:
	return now < int(model.call("busy_until")) + 50


func _process(_dt: float) -> void:
	var now: int = Clock.now_ms()
	if _layout_fingers.is_empty() and absf(keyboard_height() - _kb_h) > 0.5:
		refresh(now)
	# A Save running on its worker: its answer lands here.
	if _saving() and bool(model.call("poll_save", now)):
		refresh(now)
	if _chat_dirty:
		_refresh_chat(now)
	if _anim:
		animate(now)
	if press_ms >= 0:
		_press.queue_redraw()
		if Kit.press_level(press_ms, now) <= 0.0:
			press_ms = -1
			_press.visible = false
	if not _chat_dirty and not _anim and not _editing() and _kb_h <= 0.0 and not _saving() and press_ms < 0:
		set_process(false)


## Per frame while something moves: the cube's redraw and the prompt line.
## Chat store changes rebuild the room independently, through _refresh_chat.
func animate(now_ms: int) -> void:
	if model == null:
		return
	cube.call("animate", now_ms)
	chat.call("show_line", model.call("chat_line", now_ms))
	if int(model.call("dial_shown_now", now_ms)) != _dial_shown:
		_show_dials(now_ms)
	if not _moving(now_ms):
		_anim = false
		if not _chat_dirty and not _editing() and _kb_h <= 0.0 and not _saving() and press_ms < 0:
			set_process(false)
		cube.call("animate", now_ms)
	if OS.is_debug_build():
		print_hits(now_ms)


## The dials as the model has them now, with a tapped dial's six values.
var _dial_shown: int = -1


func _show_dials(now: int) -> void:
	var shown: int = -1 if int(model.get("state")) == 7 else int(model.call("dial_shown_now", now))
	_dial_shown = shown
	dials.teach = model.call("frame_view", now).get("teach", "")
	# (cl1) the dials are Live's (off Connect and every other face); the gear stays.
	dials.dials_on = band_dials  # (lv1) Live's dials are inside its disc (ui/faces/face_live.gd); the band holds the gear only
	dials.call("show_view", model.call("dials_view"), u, int(model.get("state")) == 8, shown,
		model.call("dial_values", shown) if shown >= 0 else [])


## Every gesture of every part comes here and goes to the model.
func gesture(kind: String, arg: Variant) -> void:
	if model == null:
		return
	var now: int = Clock.now_ms()
	match kind:
		"dial":
			model.call("tap_dial", int(arg), now)
		"gear":
			model.call("gear", now)
		"seat":
			model.call("tap_seat", int(arg), now)
		"link":
			model.call("tap_link", int(arg), now)
		"swipe":
			model.call("swipe", (arg as Vector2).x, (arg as Vector2).y, now, u)
		"ring":
			# (cb1) a horizontal swipe: the cube turns to that face of the ring, the way the finger went.
			var ra: Array = arg
			if model.call("ring_to", int(ra[0]), String(ra[1]), now, float(ra[2]) if ra.size() > 2 else 0.0) == true:
				model.call("_learned", "swipe", now)
		"cube":
			# (cl2) the 3D cube landed a quarter turn: the face at its front is the state.
			model.call("face_to", int(arg), now)
		"push":
			var pa: Array = arg
			model.call("push", String(pa[0]), now, float(pa[1]))
		"pinch":
			model.call("pinch", String(arg), now)
		"wheel":
			model.call("wheel", int(arg), now)
		"centre":
			model.call("centre_tap", now)
		"raise":
			model.call("raise_card", now)
		"face":
			if arg.get("do") == "rf_read" and arg.get("kind") == "seat":
				model.call("tap_seat", int(arg.i), now)
				refresh(now)
				return
			var r: Dictionary = model.call("face_tap", arg as Dictionary, now)
			if r.get("focus_prompt", false):
				chat.call("focus_prompt")
		"chat_line", "chat_open":
			model.call("open_chat", now)  # (ui1) the grip or a swipe up: the chat expands
		"chat_close":
			model.call("close_chat", now)
		"chip":
			# (ch2) a chip in the chat: its act through the model, the one road.
			# (ui1) A card's answer takes the entry's word first when the entry is its field.
			var fid: String = String(chat.get("field_id"))
			if fid != "" and String(arg).begins_with("drop|" + fid + "|"):
				model.call("drop_field", fid, String(chat.call("field_text")))
			var cr0: Dictionary = model.call("chip_pressed", String(arg), now)
			if cr0.get("focus_field", false):
				chat.call("focus_field")
		"drop_pressed":
			if String(chat.get("field_id")) == String(arg.id):
				model.call("drop_field", arg.id, String(chat.call("field_text")))
			var result: Dictionary = model.call("drop_pressed", arg.id, arg.label, now)
			if result.get("focus_field", false):
				chat.call("focus_field")
		"drop_folded":
			model.call("drop_folded", arg, now)
		"drop_field":
			model.call("drop_field", arg.id, arg.text)
			return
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
			# Finish GUI picking before focus can move the pressed control.
			set_process(true)
			return
		"typing":
			model.call("set_typing", int(arg))
			if int(model.get("state")) == 2:
				cube.call("show_model", model, u, now)
			return
		"send":
			model.call("send", String(arg), now)
	refresh(now)


## ctrl + wheel on a desktop in 08 (the panel takes the wheel there): the pinch
## in that returns to 01 (gesture.ts: scale = exp(-deltaY / 100)).
func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_layout_fingers[event.index] = true
		else:
			_layout_fingers.erase(event.index)
		set_process(true)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_layout_fingers[-1] = true
		else:
			_layout_fingers.erase(-1)
		set_process(true)
	_watch_press(event)
	if _orbit_event(event):
		get_viewport().set_input_as_handled()
		return
	if model == null or (int(model.get("state")) != 8 and not chat_open()) or not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or not mb.ctrl_pressed or not (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
		return
	var notch: float = 100.0 if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN else -100.0
	if Gestures.pinch_direction(exp(-notch / 100.0)) == "in":
		model.call("pinch", "in", Clock.now_ms())
		refresh()
		get_viewport().set_input_as_handled()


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


# --- the creature's orbit (hm1) ----------------------------------------------------------

## A drag that starts on the creature (its square on 01, the history lowered)
## orbits it, the retired page's drag; nothing else of it acts. -1 none, else
## the finger (touch index, or 99 for the mouse).
var _orbit_finger: int = -1
var _orbit_last: Vector2 = Vector2.ZERO


## The creature's square in this screen's px (empty off 01 or with the history raised).
## (cl1, coordinator 2026-10-08) No orbit: the original turns on its own and a tap pushes it;
## a horizontal drag always turns the cube. No square takes a drag.
func creature_rect() -> Rect2:
	if true:
		return Rect2()
	if model == null or int(model.get("state")) != 1 or chat_open() or cube.get("creature_stage") == null:
		return Rect2()
	var sq: Rect2 = cube.call("creature_square")
	return Rect2(sq.position + cube.position, sq.size)


## Takes the event when it belongs to an orbit (true: the GUI never sees it).
func _orbit_event(event: InputEvent) -> bool:
	var tf: Transform2D = get_global_transform_with_canvas().affine_inverse() if is_inside_tree() else Transform2D.IDENTITY
	if event is InputEventScreenTouch:
		var t: InputEventScreenTouch = event
		return orbit_touch(t.index, t.pressed, tf * t.position)
	if event is InputEventScreenDrag:
		var d: InputEventScreenDrag = event
		return orbit_move(d.index, tf * d.position)
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		return orbit_touch(99, mb.pressed, tf * mb.position)
	if event is InputEventMouseMotion:
		return orbit_move(99, tf * (event as InputEventMouseMotion).position)
	return false


## The test seam: a finger down / up at p (this screen's px).
func orbit_touch(finger: int, down: bool, p: Vector2) -> bool:
	if down:
		if _orbit_finger < 0 and creature_rect().has_point(p) and not _over_chat(p):
			_orbit_finger = finger
			_orbit_last = p
			return true
		# The mouse a touch emulates follows its touch: taken too.
		return _orbit_finger >= 0
	if _orbit_finger < 0:
		return false
	if finger == _orbit_finger:
		_orbit_finger = -1
	return true


func orbit_move(finger: int, p: Vector2) -> bool:
	if _orbit_finger < 0:
		return false
	if finger == _orbit_finger:
		var stage: Object = cube.get("creature_stage")
		if stage != null:
			stage.call("orbit", p - _orbit_last)
		_orbit_last = p
	return true


## A line, a chip or the text field of the floating chat is under p.
func _over_chat(p: Vector2) -> bool:
	return Rect2(chat.position, chat.size).has_point(p) and (bool(chat.call("_has_point", p - chat.position))
		or bool(chat.room.call("_has_point", p - chat.position - chat.room.position)))


# --- the press mark (ly1) ----------------------------------------------------------------

## A first finger or the left button down: the handle under it brightens.
func _watch_press(event: InputEvent) -> void:
	var at: Vector2 = Vector2.INF
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			at = mb.position
	elif event is InputEventScreenTouch:
		var t: InputEventScreenTouch = event
		if t.pressed and t.index == 0:
			at = t.position
	if at == Vector2.INF:
		return
	var local: Vector2 = get_global_transform_with_canvas().affine_inverse() * at
	press(local, Clock.now_ms())


## The press mark at `p` (this screen's px) at `now`: the test seam too.
func press(p: Vector2, now: int) -> void:
	press_rect = handle_at(p)
	press_ms = now if press_rect.has_area() else -1
	_press.visible = press_ms >= 0
	_press.queue_redraw()
	if press_ms >= 0:
		set_process(true)


## (ly1) The touch rect (this screen's px) of the handle under `p`: a dial or
## the hexagon handle, a chip of the chat, a cell of 08's panel, a seat or a
## face's cell; an empty Rect2 where no handle is.
func handle_at(p: Vector2) -> Rect2:
	if model == null:
		return Rect2()
	if Rect2(dials.position, dials.size).has_point(p):
		var q: Vector2 = p - dials.position
		var t: int = int(dials.call("target_at", q))
		if t == 3:
			var hr: Rect2 = dials.call("handle").call("touch_rect")
			return Rect2(hr.position + dials.position, hr.size)
		if t >= 0:
			var c: Vector2 = Vector2(dials.call("centre", t)) + dials.position
			var r: float = maxf(float(dials.call("ring_px")) / 2.0 + 4.0 * u, 20.0 * u)
			return Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0)
		return Rect2()
	if chat.visible and Rect2(chat.position, chat.size).has_point(p):
		var room: Control = chat.get("room")
		if room != null:
			var rp: Vector2 = p - chat.position - room.position
			for c: Dictionary in room.call("chips"):
				if (c.touch as Rect2).has_point(rp) and c.live:
					return Rect2((c.touch as Rect2).position + chat.position + room.position, (c.touch as Rect2).size)
		# (hm1) floating, the field under the chat keeps its handles.
		if chat_open() or _over_chat(p):
			return Rect2()
	if out.visible and Rect2(out.position, out.size).has_point(p):
		var orr: Rect2 = out.call("hit_rect_at", p - out.position)
		return Rect2(orr.position + out.position, orr.size) if orr.has_area() else Rect2()
	if cube.visible and Rect2(cube.position, cube.size).has_point(p):
		var cr: Rect2 = cube.call("handle_rect_at", p - cube.position)
		return Rect2(cr.position + cube.position, cr.size) if cr.has_area() else Rect2()
	return Rect2()


func _draw_press() -> void:
	if press_ms >= 0:
		Kit.draw_press(_press, press_rect, Kit.press_level(press_ms, Clock.now_ms()))
