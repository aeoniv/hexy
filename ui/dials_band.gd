extends Control
## THE DIALS (s6 screen): extras.ts dial() in the .floating-dials-hud
## (interface.css "Bands" block): three .dial-round side by side, centred,
## top 6, padding 2 10, gap 10; each an svg ring (viewBox -22 -22 44 44 at
## 46 px) over its label (600 8px mono, uppercase, gap 1). In 08 they are
## drawn large: top 40, gap 18, rings 84 px, labels 11px.
##   ring     six arcs r 17 (line 1 at the bottom, clockwise; each from
##            90 + 60 i + 4 to + 56 degrees), stroke 3.4: lit in the dial's
##            colour (human accent, world gold, hexy emerald), else
##            rgba(142,163,181,0.25); ○ / × on changing lines (5 units)
##   needle   white 1.4 from the hub to 12 at 180 + 30 n degrees; hub r 2;
##            the count under it (700 5 units, y 11)
##   absent   arcs dashed 2.4 2.4 at rgba(142,163,181,0.4), no needle, "—",
##            the label muted (interface.css honesty block)
## The gear (.config-toggle-btn): 40 px circle at top 24, right 8;
## rgba(10,16,28,0.65), border rgba(99,140,168,0.3), ⚙ 16px #94a3b8; in 08
## accent and turned 30 degrees.
## Tap a dial: its value; hold 600 ms: its six signals vs θ (the values
## shown on the segments while held). Under the hexy dial, while X comes from
## needs nothing has fed, the honesty mark "unfed since launch".

const Kit = preload("res://ui/kit.gd")
const COLORS: Array[Color] = [Kit.ACCENT, Kit.GOLD, Kit.EMERALD]
const LONG_MS: int = 600

var on_gesture: Callable = Callable()
var dials: Array[Dictionary] = []
var u: float = 1.0
var big: bool = false
var gear_on: bool = false
var holding: int = -1
var vals: Array = []

var _pressing: int = -2
var _press_ms: int = 0
var _long_fired: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)


func show_view(p_dials: Array[Dictionary], unit: float, p_big: bool, p_holding: int = -1, p_vals: Array = []) -> void:
	dials = p_dials
	u = unit
	big = p_big
	gear_on = p_big
	holding = p_holding
	vals = p_vals
	queue_redraw()


func ring_px() -> float:
	return (84.0 if big else 46.0) * u


func label_px() -> int:
	return maxi(6, int(round((11.0 if big else 8.0) * u)))


## The ring's centre: the HUD centred, padding 10, dial-round padding 2 4.
func centre(i: int) -> Vector2:
	var ring: float = ring_px()
	var gap: float = (18.0 if big else 10.0) * u
	var w_round: float = ring + 8.0 * u
	var hud_w: float = 3.0 * w_round + 2.0 * gap + 20.0 * u
	var x0: float = (size.x - hud_w) / 2.0 + 10.0 * u
	var top: float = (40.0 if big else 6.0) * u
	return Vector2(x0 + i * (w_round + gap) + w_round / 2.0, top + 4.0 * u + ring / 2.0)


## svg units -> px for this ring (viewBox 44 wide).
func k() -> float:
	return ring_px() / 44.0


func label_rect(i: int) -> Rect2:
	var name: String = String(dials[i]["name"]).to_upper() if i < dials.size() else ""
	var fs: int = label_px()
	var w: float = Kit.width_of(name, fs, Kit.bold())
	var c: Vector2 = centre(i)
	return Rect2(Vector2(c.x - w / 2.0, c.y + ring_px() / 2.0 + 1.0 * u), Vector2(w, Kit.bold().get_height(fs)))


func note_rect(i: int) -> Rect2:
	var note: String = String(dials[i].get("note", "")) if i < dials.size() else ""
	if note == "":
		return Rect2()
	var fs: int = maxi(6, int(round(7.0 * u)))
	var lr: Rect2 = label_rect(i)
	var w: float = Kit.width_of(note, fs)
	return Rect2(Vector2(lr.get_center().x - w / 2.0, lr.end.y), Vector2(w, Kit.font().get_height(fs)))


func gear_centre() -> Vector2:
	return Vector2(size.x - 8.0 * u - 20.0 * u, 24.0 * u + 20.0 * u)


func gear_radius() -> float:
	return 20.0 * u


## Every drawn element's rect (the fit tests).
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var r: float = ring_px() / 2.0
	for i in range(dials.size()):
		out.append(Rect2(centre(i) - Vector2(r, r), Vector2(r, r) * 2.0))
		out.append(label_rect(i))
		if note_rect(i) != Rect2():
			out.append(note_rect(i))
	var gr: float = gear_radius()
	out.append(Rect2(gear_centre() - Vector2(gr, gr), Vector2(gr, gr) * 2.0))
	return out


## Which dial is under p: 0..2, 3 = the gear, -1 = none (.dial-round min 40).
func target_at(p: Vector2) -> int:
	for i in range(3):
		var r: float = maxf(ring_px() / 2.0 + 4.0 * u, 20.0 * u)
		if p.distance_to(centre(i)) <= r or label_rect(i).grow(4.0 * u).has_point(p):
			return i
	if p.distance_to(gear_centre()) <= maxf(gear_radius(), 22.0 * u):
		return 3
	return -1


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			press(mb.position, Time.get_ticks_msec())
		else:
			release(Time.get_ticks_msec())
		accept_event()


func press(p: Vector2, now_ms: int) -> void:
	_pressing = target_at(p)
	_press_ms = now_ms
	_long_fired = false
	set_process(_pressing >= 0 and _pressing < 3)


func _process(_dt: float) -> void:
	poll_long(Time.get_ticks_msec())


func poll_long(now_ms: int) -> void:
	if _pressing >= 0 and _pressing < 3 and not _long_fired and now_ms - _press_ms >= LONG_MS:
		_long_fired = true
		set_process(false)
		_emit("hold_dial", _pressing)


func release(now_ms: int) -> void:
	poll_long(now_ms)
	set_process(false)
	var t: int = _pressing
	_pressing = -2
	if _long_fired:
		_emit("release_dial", t)
		return
	if t < 0:
		return
	_emit("gear" if t == 3 else "dial", t)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _pt(c: Vector2, deg: float, r: float) -> Vector2:
	return c + Vector2.from_angle(deg_to_rad(deg)) * r * k()


func _draw() -> void:
	for i in range(dials.size()):
		var d: Dictionary = dials[i]
		var c: Vector2 = centre(i)
		var absent: bool = bool(d["absent"])
		var col: Color = COLORS[i]
		var segs: Array = d["segments"]
		for s in range(6):
			var a0: float = deg_to_rad(90.0 + 60.0 * s + 4.0)
			var a1: float = deg_to_rad(90.0 + 60.0 * s + 56.0)
			if absent:
				Kit.dash_arc(self, c, 17.0 * k(), a0, a1, Color(Kit.GREY, 0.4), 3.4 * k(), 2.4 * k(), 2.4 * k())
			else:
				draw_arc(c, 17.0 * k(), a0, a1, 12, col if bool(segs[s]) else Color(Kit.GREY, 0.25), 3.4 * k(), true)
		var fs5: int = maxi(5, int(round(5.0 * k())))
		if absent:
			draw_circle(c, 2.0 * k(), Color(Kit.GREY, 0.4))
			Kit.text_mid(self, c + Vector2(0, 11.0 * k()), "—", fs5, Kit.MUTED, Kit.bold())
		else:
			var marks: Array = d["marks"]
			for s in range(6):
				if String(marks[s]) != "":
					Kit.text_centre(self, _pt(c, 90.0 + 60.0 * s + 30.0, 21.5), String(marks[s]), fs5, Color.WHITE, Kit.bold())
			if holding == i and vals.size() == 6:
				var fsv: int = maxi(4, int(round(3.6 * k())))
				for s in range(6):
					Kit.text_centre(self, _pt(c, 90.0 + 60.0 * s + 30.0, 12.5), String(vals[s]), fsv, Color.WHITE, Kit.bold())
			var n: int = int(d["needle"])
			draw_line(c, _pt(c, 180.0 + 30.0 * n, 12.0), Color.WHITE, 1.4 * k(), true)
			draw_circle(c, 2.0 * k(), col)
			Kit.text_mid(self, c + Vector2(0, 11.0 * k()), str(n), fs5, col, Kit.bold())
		var lr: Rect2 = label_rect(i)
		draw_string(Kit.bold(), Vector2(lr.position.x, lr.position.y + Kit.bold().get_ascent(label_px())),
			String(d["name"]).to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, label_px(), Kit.MUTED if absent else col)
		var nr: Rect2 = note_rect(i)
		if nr != Rect2():
			var nfs: int = maxi(6, int(round(7.0 * u)))
			draw_string(Kit.font(), Vector2(nr.position.x, nr.position.y + Kit.font().get_ascent(nfs)),
				String(d["note"]), HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Kit.GOLD)
	# The gear.
	var g: Vector2 = gear_centre()
	var gr: float = gear_radius()
	draw_circle(g, gr, Color(14.0 / 255.0, 28.0 / 255.0, 48.0 / 255.0, 0.85) if gear_on else Color(10.0 / 255.0, 16.0 / 255.0, 28.0 / 255.0, 0.65))
	draw_arc(g, gr - 0.5 * u, 0.0, TAU, 48, Kit.ACCENT if gear_on else Color(99.0 / 255.0, 140.0 / 255.0, 168.0 / 255.0, 0.3), 1.0 * u, true)
	var gs: int = maxi(8, int(round(16.0 * u * (1.08 if gear_on else 1.0))))
	draw_set_transform(g, deg_to_rad(30.0) if gear_on else 0.0, Vector2.ONE)
	Kit.text_centre(self, Vector2.ZERO, "⚙", gs, Kit.ACCENT if gear_on else Kit.SLATE)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
