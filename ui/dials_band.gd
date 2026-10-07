extends Control
## THE DIALS (s6 screen; face-f; dl1 the readings; vs1 the retired pattern):
## three dials side by side, centred, top 6, padding 2 10, gap 10. In 08 they
## are drawn large: top 40, gap 18. (vs1) Each dial is drawn with the retired
## dials' precision (D:/GitHub/hexy, read only), every length a fraction of the
## dial's radius R so the retired weights scale to the band (RETIRED_R = the
## HEAD dial's 0.44 x 270 px, scripts/mandala_dial_2d.gd:41, glass/hud3.gd:73):
##   rim      the outer rim and the inner track at R - 20/119 R (HEAD
##            mandala_dial_2d.gd:44-45; BODY body_dial_2d.gd:65-69 gold rim and
##            cyan track; EARTH earth_dial_2d.gd:113-114 orange rim)
##   wheel    64 ticks on the rim, every 8th long and gold (mandala_dial_2d.gd
##            47-57, body_dial_2d.gd 74-83); it turns while a finger scrubs
##   pointer  the gold triangle at 12 (mandala_dial_2d.gd:60-63)
##   stations eight around at 0.72 R (HEAD 65-75; Hexy and World as the BODY's
##            diamonds at 0.78 R, body_dial_2d.gd:101-130), each a score ring
##            (glass/mandala_dial_tap.gd:87-97, r 13/119 R, its fill the
##            reading). The six readings of dl1 sit on stations 5 6 7 1 2 3
##            (clockwise from the top: reading s on the station nearest its
##            old arc's middle); station 0 under the pointer is the live
##            reading (the retired active station: gold, larger, a halo);
##            station 4 opposite holds the dial's figure (lit while the
##            figure under the dial is held). A reading the phone does not
##            hold: its ring dashed, no fill.
##   needle   white from the hub to the live reading's station, turned over
##            NEEDLE_S along the shorter way, never a jump
##   hub      the retired hub disc (mandala_dial_2d.gd:78-81) at 0.30 R
##   line     under each dial one line, as the A22's retired page (hud3.gd:
##            584, 615): the dial's mark (Human the moon, World the sun, Hexy
##            the machine's diamond; the retired page gave the machine the sun,
##            hud3.gd:120 and body_dial_2d.gd:92-95, which the World takes
##            here) and the figure's number and name, nothing else
##   absent   every station dashed, no needle, the hub grey, no line
##   values   a touch on a dial shows its six values on its stations (the
##            model says the dial and its live reading in the chat); a touch
##            on a station while they show names that reading (the gesture
##            "dial" with ARC_TAP + dial * 6 + reading); no hold (D13)
##   scrub    a drag on a dial spins its wheel (the retired dial drag,
##            body_dial_2d.gd dial_angle; hud3.gd:736-785 the day scrub): one
##            station of the road (30 degrees) a period; the line under it
##            follows the road while the finger turns and snaps back on
##            release; the band hands "dial_scrub" {dial, bits, turn, on} so
##            the shell can pose the creature (Hexy) and orbit it.
## The in / out handle (F4): 08's handle (the gear gesture), one plain
## flat-top hexagon, no glyph, 40 x 40, right 8, (ui1) its centre on the
## dials' centre line; a handle, not a block: its rim only (dim accent) while
## 08 is closed, filled with the accent while 08 is open (ui/hex_handle.gd).

const Kit = preload("res://ui/kit.gd")
const HexHandle = preload("res://ui/hex_handle.gd")
const COLORS: Array[Color] = [Kit.ACCENT, Kit.GOLD, Kit.EMERALD]
const NEEDLE_S: float = 0.3
const ARC_TAP: int = 100
## The retired HEAD dial's radius (px) its lengths were drawn for.
const RETIRED_R: float = 118.8
## Reading s (dl1's arc s) sits on station READING_STATION[s] (0 at the top, clockwise).
const READING_STATION: Array[int] = [5, 6, 7, 1, 2, 3]
const LIVE_STATION: int = 0
const FIGURE_STATION: int = 4
## The retired palette, per dial (Human = HEAD, World = EARTH, Hexy = BODY):
## rim, inner track, station fill.
const RIM: Array[Color] = [Color(0.12, 0.5, 0.7, 0.4), Color(1.0, 0.55, 0.15, 0.45), Color(1.0, 0.78, 0.22, 0.45)]
const TRACK: Array[Color] = [Color(0.1, 0.3, 0.5, 0.25), Color(0.25, 0.75, 0.95, 0.3), Color(0.18, 0.85, 1.0, 0.35)]
const FILL: Array[Color] = [Color(0.35, 0.85, 1.0, 0.9), Color(1.0, 0.75, 0.25, 0.95), Color(1.0, 0.85, 0.3, 0.95)]
const TICK_MAJOR: Color = Color(0.9, 0.7, 0.2, 0.9)
const TICK_MINOR: Color = Color(0.3, 0.6, 0.8, 0.5)
const POINTER: Color = Color(0.95, 0.75, 0.2, 0.95)
const ACTIVE: Color = Color(1.0, 0.85, 0.25, 0.95)
const STATION_RIM: Color = Color(0.45, 0.5, 0.6, 0.35)
const DIAMOND_WELL: Color = Color(0.08, 0.18, 0.28, 0.8)
const DIAMOND_RIM: Color = Color(0.2, 0.7, 0.9, 0.6)
const HUB: Color = Color(0.05, 0.08, 0.13, 0.94)
const HUB_RIM: Color = Color(0.2, 0.7, 0.9, 0.75)
const BAR_SOLID: Color = Color(1.0, 0.85, 0.30, 0.98)
const BAR_BROKEN: Color = Color(0.35, 0.85, 1.0, 0.98)
const BAR_CHANGING: Color = Color(1.0, 0.55, 0.15, 0.98)
const PROGRESS: Color = Color(0.25, 0.80, 1.0, 0.9)
const LINE_INK: Color = Color(0.84, 0.9, 0.96, 0.92)
## A period of the road per this many degrees of wheel; the snap back's rate
## (the retired lerp_angle(delta * 12), body_dial_2d.gd:51); a drag starts past SCRUB_PX.
const ROAD_DEG: float = 30.0
const SNAP_RATE: float = 12.0
const SCRUB_PX: float = 8.0

var on_gesture: Callable = Callable()
var dials: Array[Dictionary] = []
var u: float = 1.0
var big: bool = false
var gear_on: bool = false
var teach: String = ""
## The dial whose six values show now (-1 none) and the values.
var holding: int = -1
var vals: Array = []

var _pressing: int = -2
var _press_at: Vector2 = Vector2.ZERO
## The needles as drawn (degrees, null none) and their turn: from, to, elapsed s.
var _needle_from: Array = [null, null, null]
var _needle_to: Array = [null, null, null]
var _needle_t: Array[float] = [NEEDLE_S, NEEDLE_S, NEEDLE_S]
## (vs1) Each wheel's turn (degrees) and the scrub a finger holds: the dial
## (-1 none) and the finger's last angle.
var wheel: Array[float] = [0.0, 0.0, 0.0]
var scrub_dial: int = -1
var _scrub_last: float = 0.0
## Draws done (the cost report: on a change only).
var redraws: int = 0
## Draws a new view asked for (the cost test: none for an unchanged view).
var draw_asks: int = 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process(true)


func show_view(p_dials: Array[Dictionary], unit: float, p_big: bool, p_holding: int = -1, p_vals: Array = []) -> void:
	var same: bool = p_dials == dials and is_equal_approx(unit, u) and p_big == big and p_holding == holding and p_vals == vals
	dials = p_dials
	u = unit
	big = p_big
	gear_on = p_big
	holding = p_holding
	vals = p_vals
	for i in range(3):
		var n: Variant = dials[i].get("needle") if i < dials.size() and not bool(dials[i].get("absent", true)) else null
		# 07 Reflect hands its figure distances (bool arcs, the needle a count
		# at 180 + 30 n, as before dl1); the frame hands the live reading.
		var on_reflect: bool = n != null and (dials[i]["segments"] as Array).size() == 6 and dials[i]["segments"][0] is bool
		var to: Variant = null if n == null else (180.0 + 30.0 * int(n) if on_reflect else arc_mid(int(n)))
		if to == null or _needle_to[i] == null:
			_needle_from[i] = to
			_needle_to[i] = to
			_needle_t[i] = NEEDLE_S
		elif not is_equal_approx(float(to), float(_needle_to[i])):
			_needle_from[i] = needle_deg(i)
			_needle_to[i] = to
			_needle_t[i] = 0.0
			same = false
	# (vs1) Redrawn on a change only: a tick that changed nothing draws nothing.
	if not same:
		draw_asks += 1
		queue_redraw()


## Station k's angle, degrees (Godot's: 0 at the right, clockwise); station 0 at the top.
static func station_deg(k: int) -> float:
	return fposmod(-90.0 + 45.0 * k, 360.0)


## The angle of reading s's station, degrees (the needle's target; dl1's arc s).
static func arc_mid(s: int) -> float:
	return station_deg(READING_STATION[s])


## The needle of dial i as drawn now (degrees, null none): eased from its last
## place to the live station along the shorter way.
func needle_deg(i: int) -> Variant:
	if _needle_to[i] == null:
		return null
	var f: float = clampf(_needle_t[i] / NEEDLE_S, 0.0, 1.0)
	var e: float = f * f * (3.0 - 2.0 * f)
	return rad_to_deg(lerp_angle(deg_to_rad(float(_needle_from[i])), deg_to_rad(float(_needle_to[i])), e))


## The turn goes on by dt seconds: the needles, and a released wheel snapping home.
func advance(dt: float) -> void:
	var moving: bool = false
	for i in range(3):
		if _needle_t[i] < NEEDLE_S:
			_needle_t[i] = minf(NEEDLE_S, _needle_t[i] + dt)
			moving = true
		if i != scrub_dial and wheel[i] != 0.0:
			wheel[i] = 0.0 if absf(wheel[i]) < 0.05 else wheel[i] * maxf(0.0, 1.0 - dt * SNAP_RATE)
			moving = true
	if moving:
		queue_redraw()


func _process(delta: float) -> void:
	advance(delta)
	pulse_step(delta, is_visible_in_tree())


## (vs2) The live station's halo breathes slowly (the retired pulse,
## body_dial_2d.gd:118, slowed to PULSE_S a cycle): only while the band is
## visible and a dial has a live reading, and redrawn at most PULSE_HZ times
## a second. Returns whether it asked for a draw.
const PULSE_S: float = 2.0
const PULSE_HZ: float = 4.0
var pulse_t: float = 0.0
var _pulse_due: float = 0.0
func pulse_step(dt: float, visible_now: bool) -> bool:
	var live: bool = false
	for d: Dictionary in dials:
		live = live or (not bool(d.get("absent", true)) and d.get("needle") != null)
	if not visible_now or not live:
		return false
	pulse_t = fmod(pulse_t + dt, PULSE_S)
	_pulse_due += dt
	if _pulse_due < 1.0 / PULSE_HZ:
		return false
	_pulse_due = 0.0
	queue_redraw()
	return true


func ring_px() -> float:
	return (84.0 if big else 58.0) * u


func label_px() -> int:
	return maxi(6, int(round((11.0 if big else 8.0) * u)))


## The ring's centre. (ly1) The three dials spread over the band's width: at
## 1/6, 1/2 and 5/6 of the width left once the gear's column (its 48 dp box
## and the 8 px margin) is kept clear on both sides, so the dials stay
## symmetric and never meet the gear; the dial's size still comes from the height.
func centre(i: int) -> Vector2:
	var ring: float = ring_px()
	var top: float = (40.0 if big else 6.0) * u
	var m: float = gear_zone()
	var inner: float = maxf(0.0, size.x - 2.0 * m)
	return Vector2(m + inner * (2.0 * float(i) + 1.0) / 6.0, top + 4.0 * u + ring / 2.0)


## The gear's column kept clear on each side: its touch box and the margin.
func gear_zone() -> float:
	return 8.0 * u + maxf(HexHandle.HANDLE.x * u, Kit.touch_px())


## svg units -> px for this ring (viewBox 44 wide).
func k() -> float:
	return ring_px() / 44.0


## The dial's radius R, and the retired px -> px scale (R / RETIRED_R).
func radius() -> float:
	return ring_px() / 2.0


func rs() -> float:
	return radius() / RETIRED_R


## (vs1) The line under dial i: its rect (empty when the dial has no line now).
func label_rect(i: int) -> Rect2:
	var c: Vector2 = centre(i)
	var t: String = line_now(i)
	if t == "":
		return Rect2(Vector2(c.x, c.y + ring_px() / 2.0), Vector2.ZERO)
	var fs: int = label_px()
	var w: float = Kit.width_of(t, fs) + fs * 1.4
	return Rect2(Vector2(c.x - w / 2.0, c.y + ring_px() / 2.0 + 3.0 * u), Vector2(w, fs * 1.3))


## Lines drawn at the last draw.
var _labels: int = 0


func labels_drawn() -> int:
	return _labels


## The line under dial i now: the scrubbed period's while a finger turns the
## wheel, else the dial's own ("" none: nothing is written).
func line_now(i: int) -> String:
	if i >= dials.size():
		return ""
	var d: Dictionary = dials[i]
	var at: int = road_index(i)
	var road: Variant = d.get("road")
	if at >= 0 and road is Array and at < (road as Array).size():
		return String(road[at])
	return String(d.get("line", ""))


## The road's index the wheel stands on (-1: the dial's own line). Human and
## Hexy scrub back over today's periods from `now` (a turn against the clock);
## World forward over the forecast (step n is the forecast's period n - 1).
func road_index(i: int) -> int:
	if i >= dials.size() or absf(wheel[i]) < ROAD_DEG / 2.0:
		return -1
	var d: Dictionary = dials[i]
	var road: Variant = d.get("road")
	if not (road is Array) or (road as Array).is_empty():
		return -1
	var n: int = (road as Array).size()
	var steps: int = int(round(wheel[i] / ROAD_DEG))
	if String(d.get("way", "back")) == "ahead":
		return -1 if steps <= 0 else mini(steps - 1, n - 1)
	var now: int = int(d.get("now", -1))
	if now < 0 or steps >= 0:
		return -1
	return maxi(0, now + steps)


## The bits of the road's period under the wheel (null: none, or not held).
func road_bits(i: int) -> Variant:
	var at: int = road_index(i)
	var rb: Variant = dials[i].get("road_bits") if i < dials.size() else null
	if at < 0 or not (rb is Array) or at >= (rb as Array).size():
		return null
	return rb[at]


## The hexagon handle's centre: right 8, on the dials' centre line.
func gear_centre() -> Vector2:
	return Vector2(size.x - 8.0 * u - 20.0 * u, centre(0).y)


func gear_radius() -> float:
	return 20.0 * u


## The in / out handle: the one hexagon, filled .28 accent, the accent in 08.
func handle() -> RefCounted:
	var h: RefCounted = HexHandle.new()
	h.set("centre", gear_centre())
	h.set("size", HexHandle.HANDLE)
	h.set("u", u)
	h.set("mode", HexHandle.Mode.FILLED if gear_on else HexHandle.Mode.OUTLINED)
	h.set("fill", Kit.ACCENT)
	h.set("rim", Color(Kit.ACCENT, 0.45))
	return h


## Every drawn ring's rect and the handle (the fit tests).
func element_rects() -> Array[Rect2]:
	var out: Array[Rect2] = []
	var r: float = ring_px() / 2.0
	for i in range(dials.size()):
		out.append(Rect2(centre(i) - Vector2(r, r), Vector2(r, r) * 2.0))
	out.append(handle().call("touch_rect"))
	return out


## Which dial is under p: 0..2, 3 = the handle, -1 = none (.dial-round min 40).
func target_at(p: Vector2) -> int:
	for i in range(3):
		var r: float = maxf(ring_px() / 2.0 + 4.0 * u, 20.0 * u)
		if p.distance_to(centre(i)) <= r:
			return i
	if (handle().call("touch_rect") as Rect2).has_point(p):
		return 3
	return -1


## The reading of the open dial under p (its values showing): 0..5, -1 none.
## Its hit area is the sector of the nearest station, from the dial's middle
## (excluded: a tap there closes the dial) out to arc_reach(); the two axis
## stations (the live reading and the figure) name the live reading.
func arc_at(p: Vector2) -> int:
	if holding < 0 or holding > 2:
		return -1
	var v: Vector2 = p - centre(holding)
	if v.length() > arc_reach() or v.length() < radius() * 0.5:
		return -1  # (ui1) the dial's middle is the dial itself: a tap there closes it
	var st: int = int(round(fposmod(rad_to_deg(v.angle()) + 90.0, 360.0) / 45.0)) % 8
	var s: int = READING_STATION.find(st)
	if s >= 0:
		return s
	var n: Variant = dials[holding].get("needle") if holding < dials.size() else null
	return int(n) if n != null and not (dials[holding]["segments"][0] is bool) else -1


## The open dial's touch radius: the ring plus a 12 dp margin, at least 48 dp.
func arc_reach() -> float:
	return maxf(ring_px() / 2.0 + 12.0 * u, 48.0 * u)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb: InputEventMouseButton = event
		if mb.pressed:
			press(mb.position, 0)
		else:
			release(0, mb.position)
		accept_event()
	elif event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		drag((event as InputEventMouseMotion).position)
		accept_event()


func press(p: Vector2, _now_ms: int = 0) -> void:
	_pressing = _key_at(p)
	_press_at = p
	scrub_dial = -1


## The handle under p: a dial 0..2, the gear 3, an open dial's reading ARC_TAP + ..., -1 none.
func _key_at(p: Vector2) -> int:
	var t: int = target_at(p)
	if t != 3 and arc_at(p) >= 0:
		t = ARC_TAP + holding * 6 + arc_at(p)
	return t


## The dial a press landed on (0..2, -1 none).
func _pressed_dial() -> int:
	if _pressing >= 0 and _pressing <= 2:
		return _pressing
	if _pressing >= ARC_TAP:
		return (_pressing - ARC_TAP) / 6
	return -1


## (vs1) A finger moving after a press on a dial: past SCRUB_PX it turns that
## dial's wheel by the angle it sweeps round the dial's centre.
func drag(p: Vector2) -> void:
	var i: int = scrub_dial if scrub_dial >= 0 else _pressed_dial()
	if i < 0:
		return
	var c: Vector2 = centre(i)
	if scrub_dial < 0:
		if p.distance_to(_press_at) < SCRUB_PX * u:
			return
		scrub_dial = i
		_scrub_last = rad_to_deg((_press_at - c).angle())
	var a: float = rad_to_deg((p - c).angle())
	var before: int = road_index(i)
	wheel[i] += rad_to_deg(angle_difference(deg_to_rad(_scrub_last), deg_to_rad(a)))
	_scrub_last = a
	queue_redraw()
	if road_index(i) != before or i == 2:
		_emit("dial_scrub", {"dial": i, "bits": road_bits(i), "turn": deg_to_rad(wheel[i]), "on": true})


## A tap: a dial says its value and shows its six values; the handle opens / closes 08.
## (ly1) Released at `at` off the handle it was pressed on: nothing. (vs1) A
## scrub's release lets the wheel go (it snaps home) and taps nothing.
func release(_now_ms: int = 0, at: Vector2 = Vector2.INF) -> void:
	var t: int = _pressing
	_pressing = -2
	if scrub_dial >= 0:
		var i: int = scrub_dial
		scrub_dial = -1
		_emit("dial_scrub", {"dial": i, "bits": null, "turn": 0.0, "on": false})
		queue_redraw()
		return
	if t < 0:
		return
	if at.is_finite() and _key_at(at) != t:
		return
	_emit("gear" if t == 3 else "dial", t)


func _emit(kind: String, arg: Variant) -> void:
	if on_gesture.is_valid():
		on_gesture.call(kind, arg)


## The point at angle deg (Godot's) and radius r px from c.
func _at(c: Vector2, deg: float, r: float) -> Vector2:
	return c + Vector2.from_angle(deg_to_rad(deg)) * r


## A retired width w (px at RETIRED_R) at this dial, never under 0.75 px.
func _w(w: float) -> float:
	return maxf(w * rs(), 0.75)


static func _diamond(c: Vector2, d: float) -> PackedVector2Array:
	return PackedVector2Array([c + Vector2(0, -d), c + Vector2(d, 0), c + Vector2(0, d), c + Vector2(-d, 0)])


func _draw() -> void:
	redraws += 1
	_labels = 0
	for op: Dictionary in teaching_plan():
		if op.op == "glow":
			Kit.glow_circle(self, op.c, op.r, op.color, 3.0 * u)
		else:
			draw_arc(op.c, op.r, 0.0, TAU, 48, op.color, 1.0 * u, true)
	for i in range(dials.size()):
		_dial(i)
	handle().call("draw", self)


## One dial in the retired pattern (see the header).
func _dial(i: int) -> void:
	var d: Dictionary = dials[i]
	var c: Vector2 = centre(i)
	var big_r: float = radius()
	var s: float = rs()
	var absent: bool = bool(d["absent"])
	var segs: Array = d["segments"]
	var diamonds: bool = i != 0
	# The rim and the inner track.
	draw_arc(c, big_r, 0.0, TAU, 64, RIM[i], _w(3.0), true)
	draw_arc(c, big_r - 20.0 * s, 0.0, TAU, 64, TRACK[i], _w(1.5), true)
	# The 64-tick wheel, turned by the scrub: two batched draws.
	var pts_major: PackedVector2Array = PackedVector2Array()
	var pts_minor: PackedVector2Array = PackedVector2Array()
	for t in range(64):
		var a: float = wheel[i] - 90.0 + 360.0 * t / 64.0
		if t % 8 == 0:
			pts_major.append(_at(c, a, big_r - 14.0 * s))
			pts_major.append(_at(c, a, big_r))
		else:
			pts_minor.append(_at(c, a, big_r - 6.0 * s))
			pts_minor.append(_at(c, a, big_r))
	draw_multiline(pts_minor, TICK_MINOR, _w(1.0))
	draw_multiline(pts_major, TICK_MAJOR, _w(2.0))
	# The pointer at 12.
	var top: Vector2 = c + Vector2(0, -big_r - 1.0 * u)
	draw_colored_polygon(PackedVector2Array([top, top + Vector2(-8.0, -12.0) * s, top + Vector2(8.0, -12.0) * s]), POINTER)
	# The eight stations.
	var at_r: float = big_r * (0.78 if diamonds else 0.72)
	var sr: float = 13.0 * s
	var live: Variant = d.get("needle") if not absent else null
	var on_reflect: bool = segs.size() == 6 and segs[0] is bool
	for st in range(8):
		var p: Vector2 = _at(c, station_deg(st), at_r)
		var v: Variant = null
		var active: bool = false
		if st == LIVE_STATION:
			active = live != null
			if active and not on_reflect:
				v = segs[int(live)]
		elif st == FIGURE_STATION:
			v = 1.0 if String(d.get("line", "")) != "" else null
		else:
			v = null if absent else segs[READING_STATION.find(st)]
			if v is bool:
				v = 1.0 if v else 0.0
		if active:
			draw_circle(p, sr + (4.0 + 2.0 * sin(TAU * pulse_t / PULSE_S)) * s, Color(ACTIVE, 0.35))
		if v == null and not active:
			Kit.dash_arc(self, p, sr, 0.0, TAU, Color(Kit.GREY, 0.4), _w(1.5), maxf(1.0, 0.6 * sr), maxf(1.0, 0.6 * sr))
		else:
			draw_arc(p, sr, 0.0, TAU, 24, STATION_RIM, _w(1.5), true)
			if v != null and float(v) > 0.0:
				draw_arc(p, sr, -PI / 2.0, -PI / 2.0 + TAU * clampf(float(v), 0.0, 1.0), 24, ACTIVE if active else FILL[i], _w(3.0), true)
		if diamonds:
			var dz: float = (11.0 if active else 6.5) * s
			draw_colored_polygon(_diamond(p, dz), Color(0.2, 0.9, 1.0, 0.95) if active else DIAMOND_WELL)
			if not active:
				var dpts: PackedVector2Array = _diamond(p, dz)
				dpts.append(dpts[0])
				draw_polyline(dpts, DIAMOND_RIM, _w(1.5))
		else:
			draw_circle(p, (8.0 if active else 5.0) * s, ACTIVE if active else Color(0.3, 0.6, 0.8, 0.6))
	# The hub (mandala_dial_2d.gd:78-81), the figure as bars inside it
	# (l.92-108: solid gold, broken cyan, the changing line orange).
	var hub: float = big_r * 0.46
	draw_circle(c, hub, HUB)
	draw_arc(c, hub, 0.0, TAU, 32, Color(Kit.GREY, 0.4) if absent else HUB_RIM, _w(2.0), true)
	var fb: Variant = road_bits(i) if road_index(i) >= 0 else d.get("bits")
	if fb is int or fb is float:
		var lw: float = hub * 1.3
		var gap: float = hub * 0.22
		var th: float = maxf(0.75, hub * 0.1)
		var mv: int = int(d.get("moving_line", -1))
		for li in range(6):
			var y: float = c.y + (2.5 - li) * hub * 0.24
			var col: Color = BAR_CHANGING if li == mv else (BAR_SOLID if ((int(fb) >> li) & 1) == 1 else BAR_BROKEN)
			if ((int(fb) >> li) & 1) == 1:
				draw_line(Vector2(c.x - lw / 2.0, y), Vector2(c.x + lw / 2.0, y), col, th)
			else:
				draw_line(Vector2(c.x - lw / 2.0, y), Vector2(c.x - gap / 2.0, y), col, th)
				draw_line(Vector2(c.x + gap / 2.0, y), Vector2(c.x + lw / 2.0, y), col, th)
	# One thick progress arc from 12 o'clock (hud3.gd:1990 DwellRing): the live reading.
	if live != null and not on_reflect and segs[int(live)] != null and float(segs[int(live)]) > 0.0:
		draw_arc(c, big_r + 3.0 * s + _w(5.0) / 2.0, -PI / 2.0, -PI / 2.0 + TAU * clampf(float(segs[int(live)]), 0.0, 1.0), 48, PROGRESS, _w(5.0), true)
	if not absent:
		if holding == i and vals.size() == 6:
			var fsv: int = maxi(4, int(round(3.6 * k())))
			for r_i in range(6):
				Kit.text_centre(self, _at(c, arc_mid(r_i), at_r), String(vals[r_i]), fsv, Color.WHITE, Kit.bold())
		var nd: Variant = needle_deg(i)
		if nd != null:
			draw_line(c, _at(c, float(nd), at_r - sr), Color.WHITE, _w(2.8), true)
		draw_circle(c, 2.0 * k(), COLORS[i])
	# The line under the dial: its mark and the figure's number and name.
	var line: String = line_now(i)
	if line != "":
		var rect: Rect2 = label_rect(i)
		var fs: int = label_px()
		var base: float = rect.position.y + fs
		_mark(i, Vector2(rect.position.x + fs * 0.5, base - fs * 0.35), fs * 0.42)
		Kit.text_mid(self, Vector2(rect.position.x + fs * 1.4 + (rect.size.x - fs * 1.4) / 2.0, base), line, fs, LINE_INK)
		_labels += 1


## The dial's mark: Human the moon (a crescent), World the sun (a disc in its
## ring: the retired crest, body_dial_2d.gd:93-95), Hexy the machine's diamond
## (body_dial_2d.gd:107-130).
func _mark(i: int, c: Vector2, r: float) -> void:
	match i:
		0:
			draw_circle(c, r, ACTIVE)
			draw_circle(c + Vector2(r * 0.45, -r * 0.2), r * 0.85, HUB)
		1:
			draw_circle(c, r * 0.62, Color(1.0, 0.9, 0.3, 0.95))
			draw_arc(c, r, 0.0, TAU, 16, Color(1.0, 0.75, 0.15, 0.6), maxf(0.75, r * 0.2), true)
		_:
			draw_colored_polygon(_diamond(c, r), Color(0.2, 0.9, 1.0, 0.95))


func teaching_plan() -> Array[Dictionary]:
	if teach != "dial":
		return []
	return [{"op": "glow", "c": centre(0), "r": radius() + 2.0 * u, "color": Color(Kit.HEX_GLOW, 0.55)},
		{"op": "rim", "c": centre(0), "r": radius() + 2.0 * u, "color": Kit.HEX_LIT}]
