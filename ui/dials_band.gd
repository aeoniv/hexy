extends Control
## THE DIALS BAND (s6 screen), 88 px on top in all 8 states
## (interface.layout.dials, screen.dials): human | world | hexy, each a ring of
## six segments (line 1 at the bottom, clockwise) and a needle at the count of
## lit segments (world: the distance); ○ / × on a changing yin / yang line.
## An absent dial: ring dashed, needle hidden, label "—"
## (interface.honesty.absent.dial). The gear opens 08.
## Tap a dial: its value in the chat line; hold 600 ms: its six signals.
## A value read from needs nothing has fed since launch (the seed fills) is
## marked under the dial's name: "unfed since launch".

const Kit = preload("res://ui/kit.gd")
## wireframes: dial centres at 38 / 92 / 146 and the gear at 210 of 240.
const X_AT: Array[float] = [38.0 / 240.0, 92.0 / 240.0, 146.0 / 240.0]
const GEAR_AT: float = 210.0 / 240.0
const COLORS: Array[Color] = [Kit.ACCENT, Kit.AMBER, Kit.HEXY]
const LONG_MS: int = 600
## px per wireframe unit at the 400 px design (the cards are 240 wide).
const WU: float = 400.0 / 240.0

var on_gesture: Callable = Callable()
var dials: Array[Dictionary] = []
var u: float = 1.0

var _pressing: int = -2
var _press_ms: int = 0
var _long_fired: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(false)


func show_view(p_dials: Array[Dictionary], unit: float) -> void:
	dials = p_dials
	u = unit
	queue_redraw()


func radius() -> float:
	return minf(24.0 * u, size.y * 0.27)


func centre(i: int) -> Vector2:
	return Vector2(size.x * X_AT[i], 6.0 * u + radius())


## The gear disc: the card's r 12 against the dials' r 18.
func gear_radius() -> float:
	return radius() * 12.0 / 18.0


func gear_centre() -> Vector2:
	return Vector2(size.x * GEAR_AT, 6.0 * u + radius())


func label_rect(i: int) -> Rect2:
	var fsz: int = _fs(12)
	var name: String = String(dials[i]["name"]) if i < dials.size() else ""
	var w: float = Kit.width_of(name, fsz)
	var c: Vector2 = centre(i)
	return Rect2(Vector2(c.x - w / 2.0, c.y + radius() + 2.0 * u), Vector2(w, Kit.font().get_height(fsz)))


## The "unfed since launch" mark under a dial's name ({} rect when none).
func note_rect(i: int) -> Rect2:
	var note: String = String(dials[i].get("note", "")) if i < dials.size() else ""
	if note == "":
		return Rect2()
	var lr: Rect2 = label_rect(i)
	var fit: String = _note_text(i)
	var w: float = Kit.width_of(fit, _fs(10))
	return Rect2(Vector2(lr.get_center().x - w / 2.0, lr.end.y), Vector2(w, Kit.font().get_height(_fs(10))))


func _note_text(i: int) -> String:
	var rows: PackedStringArray = Kit.fit(String(dials[i].get("note", "")), _fs(10), size.x * 0.30, 1)
	return rows[0] if rows.size() > 0 else ""


## Every drawn element's rect, for the fit tests.
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var r: float = radius() + 2.0 * u
	for i in range(3):
		out.append(Rect2(centre(i) - Vector2(r, r), Vector2(r, r) * 2.0))
		out.append(label_rect(i))
		if note_rect(i) != Rect2():
			out.append(note_rect(i))
	var gr: float = gear_radius() + 1.0 * u
	out.append(Rect2(gear_centre() - Vector2(gr, gr), Vector2(gr, gr) * 2.0))
	return out


## Which dial is under p: 0..2, 3 = the gear, -1 = none (hit radius >= 20 px).
func target_at(p: Vector2) -> int:
	var reach: float = maxf(radius(), 20.0 * u)
	for i in range(3):
		if p.distance_to(centre(i)) <= reach:
			return i
	if p.distance_to(gear_centre()) <= maxf(gear_radius(), 20.0 * u):
		return 3
	return -1


func _fs(px: float) -> int:
	return maxi(8, int(round(px * u)))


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
	if _long_fired or t < 0:
		return
	_emit("gear" if t == 3 else "dial", t)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


func _draw() -> void:
	var r: float = radius()
	for i in range(dials.size()):
		var d: Dictionary = dials[i]
		var c: Vector2 = centre(i)
		draw_circle(c, r, Kit.PANEL)
		if bool(d["absent"]):
			Kit.outline(self, Kit.circle_points(c, r), Kit.DIM, 1.5 * WU * u, 3.0 * WU * u)
		else:
			var segs: Array = d["segments"]
			for k in range(6):
				var a0: float = deg_to_rad(60.0 + 60.0 * k + 4.0)
				var a1: float = deg_to_rad(120.0 + 60.0 * k - 4.0)
				draw_arc(c, r - 2.0 * u, a0, a1, 8, COLORS[i] if bool(segs[k]) else Kit.EDGE, 4.0 * u)
				var mark: String = String((d["marks"] as Array)[k])
				if mark != "":
					var mp: Vector2 = c + Vector2.from_angle(deg_to_rad(90.0 + 60.0 * k)) * (r - 9.0 * u)
					draw_string(Kit.font(), mp + Vector2(-3.0, 4.0) * u, mark, HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(8), Kit.AMBER)
			var needle: Vector2 = Vector2.from_angle(deg_to_rad(90.0 + 360.0 * int(d["needle"]) / 7.0))
			draw_line(c, c + needle * (r - 8.0 * u), Kit.BRIGHT, 1.5 * u)
		var lab: String = String(d["label"])
		var lsz: int = _fs(18)
		draw_string(Kit.font(), c + Vector2(-Kit.width_of(lab, lsz) / 2.0, Kit.font().get_ascent(lsz) / 2.0 - 1.0),
			lab, HORIZONTAL_ALIGNMENT_LEFT, -1, lsz, Kit.DIM if bool(d["absent"]) else Kit.BRIGHT)
		var lr: Rect2 = label_rect(i)
		draw_string(Kit.font(), Vector2(lr.position.x, lr.position.y + Kit.font().get_ascent(_fs(12))),
			String(d["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(12), Kit.DIM)
		var nr: Rect2 = note_rect(i)
		if nr != Rect2():
			draw_string(Kit.font(), Vector2(nr.position.x, nr.position.y + Kit.font().get_ascent(_fs(10))),
				_note_text(i), HORIZONTAL_ALIGNMENT_LEFT, -1, _fs(10), Kit.AMBER)
	var g: Vector2 = gear_centre()
	draw_circle(g, gear_radius(), Kit.PANEL)
	draw_arc(g, gear_radius(), 0.0, TAU, 48, Kit.EDGE, 1.5 * WU * u, true)
	var gs: int = _fs(20)
	draw_string(Kit.font(), g + Vector2(-Kit.width_of("⚙", gs) / 2.0, Kit.font().get_ascent(gs) / 2.0 - 1.0),
		"⚙", HORIZONTAL_ALIGNMENT_LEFT, -1, gs, Kit.DIM)
