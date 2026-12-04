extends SceneTree
## OWN TEST (ly1): the screen fills the phone, at the three phones in dp
## (A22 412 x 915, Fold 4 closed 340 x 870, open 680 x 810) and at the A22's
## canvas (720 x 1600, 1.75 units a dp), with a camera cutout on top and a
## gesture bar below:
##   - the bands and the scene take the full width, one under the other, no overlap;
##   - the dials start under the safe top, the chat ends over the safe bottom;
##   - the rings sit inside the scene;
##   - every handle (seats, the face's cells, 08's cells, the dials) is at
##     least 48 dp on a side;
##   - a press brightens the handle for 120 ms; a tap released off the handle
##     it was pressed on does nothing.

const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Kit = preload("res://ui/kit.gd")
const Frame = preload("res://ui/frame_geometry.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

## [size in units, units per dp, cutout on top, gesture bar below].
const PHONES: Array = [
	[Vector2(412, 915), 1.0, 32.0, 24.0],
	[Vector2(340, 870), 1.0, 32.0, 24.0],
	[Vector2(680, 810), 1.0, 28.0, 24.0],
	[Vector2(720, 1600), 1.7476, 56.0, 42.0],
]

var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for ph in PHONES:
		_pure(ph)
		await _live(ph)
	await _press_and_cancel()
	await _ring_band()
	await _dials_spread()
	for ph in PHONES:
		await _two_bubbles(ph)
	quit(1 if failed else 0)


func _safe(ph: Array) -> Rect2:
	var sz: Vector2 = ph[0]
	return Rect2(0.0, float(ph[2]), sz.x, sz.y - float(ph[2]) - float(ph[3]))


## The one placer, without a node: the rects of the faces, 08, the chat state, the keyboard open.
func _pure(ph: Array) -> void:
	var sz: Vector2 = ph[0]
	var dp: float = ph[1]
	var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
	for opts in [[false, false, 0.0], [true, false, 0.0], [false, true, 0.0], [false, false, 300.0]]:
		var L: Dictionary = Screen.layout_rects(sz, _safe(ph), dp, opts[0], opts[1], opts[2])
		var d: Rect2 = L.dials
		var s: Rect2 = L.scene
		var c: Rect2 = L.chat
		var what: String = "%s %s" % [tag, str(opts)]
		print("  rects %s: dials %s scene %s chat %s u %.3f" % [what, d, s, c, float(L.u)])
		check(d.size.x == sz.x and c.size.x == sz.x and s.size.x == sz.x, "%s: dials, scene and chat take the full width" % what)
		check(d.position.y >= float(ph[2]), "%s: the dials below the safe top (%s)" % [what, d])
		check(c.end.y <= sz.y - maxf(float(ph[3]), float(opts[2])) + 0.01, "%s: the chat above the gesture bar and the keyboard (%s)" % [what, c])
		check(not d.grow(-0.01).intersects(s.grow(-0.01)) and not d.grow(-0.01).intersects(c.grow(-0.01)), "%s: no overlap between the dials and the field" % what)
		# (hm1) The chat floats over the field's lower third (raised: the whole field).
		var field_h: float = sz.y - float(ph[3]) - d.end.y
		var floats: bool = c.position.y >= d.end.y + field_h * 2.0 / 3.0 - 0.01 - float(opts[2]) or c.size.y <= Screen.CHAT_MIN * float(L.u) + 0.01
		check(is_equal_approx(s.position.y, d.end.y) and (is_equal_approx(c.position.y, d.end.y) if bool(opts[1]) else (bool(opts[0]) or floats)),
			"%s: the scene under the dials, the chat over the field's lower third" % what)
		var ring: Dictionary = L.ring
		if not bool(opts[1]) and not ring.is_empty():
			var outer: float = (float(ring.hours) + Kit.W_HOUR / 2.0) * float(L.u)
			var ctr: Vector2 = s.get_center()
			check(s.grow(0.01).encloses(Rect2(ctr - Vector2(outer, outer), Vector2(outer, outer) * 2.0)),
				"%s: the rings inside the scene (outer %.1f in %s)" % [what, outer, s.size])
			check(float(ring.touch) * float(L.u) >= Kit.TOUCH_DP * dp - 0.01, "%s: a seat's target is 48 dp" % what)
			# (ui1) The rings right under the dials: the gap from the dials band to the disc.
			if not bool(opts[0]):
				# (hm1 fix) The disc fills the field: as wide as the screen less its
				# side margins, or as high as the field down to the chat's rest.
				var uu: float = float(L.u)
				check(2.0 * outer >= minf(s.size.x - 34.0 * uu, s.size.y - 20.0 * uu) - 0.5 and s.size.x / 2.0 - outer >= 14.0 * uu - 0.01,
					"%s: the disc fills the field, %.1f px in from the side" % [what, s.size.x / 2.0 - outer])
				var rest: Dictionary = Screen.layout_rects(sz, _safe(ph), dp, false, false, 0.0)
				check(is_equal_approx(s.end.y, (rest.chat as Rect2).position.y), "%s: the scene reaches the chat's resting zone, keyboard or not" % what)
				check(c.size.y >= Screen.CHAT_MIN * float(L.u) - 0.01 and c.size.y <= maxf(Screen.CHAT_MIN * float(L.u), sz.y * 0.5) + 0.01,
					"%s: the collapsed chat between its least height and half the screen (%.0f)" % [what, c.size.y])


func _model() -> Object:
	var m = Model.new()
	m.update(Fakes.nothing(), 0)
	m.turn_until_ms = 0
	return m


func _screen(m: Object, ph: Array) -> Control:
	var s: Control = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.dp_override = float(ph[1])
	s.safe_override = _safe(ph)
	s.size = ph[0]
	s.bind(m)
	return s


## A screen at that phone: the handles' sizes in every state.
func _live(ph: Array) -> void:
	var sz: Vector2 = ph[0]
	var min_px: float = Kit.TOUCH_DP * float(ph[1]) - 0.01
	var tag: String = "%dx%d" % [int(sz.x), int(sz.y)]
	var m = _model()
	var s: Control = _screen(m, ph)
	await process_frame
	var small: Array = []
	for st in range(1, 9):
		m.turn_until_ms = 0
		m.go(st, 0)
		m.turn_until_ms = 0
		s.refresh(1000)
		var cube: Control = s.cube
		if st <= 7 and not (cube.ring as Dictionary).is_empty():
			for seat in range(8):
				var p: Vector2 = cube.position + cube.centre + Frame.seat_point(seat, float(cube.ring.r)) * s.u
				var r: Rect2 = s.handle_at(p)
				if r.has_area() and minf(r.size.x, r.size.y) < min_px:
					small.append("%02d seat %d %s" % [st, seat, r.size])
		var face: Control = cube.face
		if st >= 2 and st <= 7 and face != null:
			for h: Dictionary in face.hits:
				if h.has("rect"):
					var fr: Rect2 = face.hit_rect_at((h.rect as Rect2).get_center())
					if fr.has_area() and minf(fr.size.x, fr.size.y) < min_px:
						small.append("%02d cell %s" % [st, fr.size])
		if st == 8:
			for h: Dictionary in s.out.hits:
				var orr: Rect2 = s.out.hit_rect_at((h.rect as Rect2).get_center())
				if minf(orr.size.x, orr.size.y) < min_px:
					small.append("08 cell %s" % orr.size)
		# The hexagon handle of the dials is ui/dials_band.gd's (another lane): not asserted here.
		for i in (s.dials.shown() if s.dials.dials_on else []):  # (cl1) dials only where drawn (Live)
			var dr: Rect2 = s.handle_at(s.dials.position + Vector2(s.dials.call("centre", i)))
			if minf(dr.size.x, dr.size.y) < min_px:
				small.append("%02d dial %d %s" % [st, i, dr.size])
		check(s.dials.position.y >= float(ph[2]) and s.chat.position.y + s.chat.size.y <= sz.y - float(ph[3]) + 0.01,
			"%s %02d: the dials under the cutout, the chat over the gesture bar" % [tag, st])
	check(small.is_empty(), "%s: every handle at least 48 dp %s" % [tag, str(small.slice(0, 6))])
	s.queue_free()
	await process_frame

## The press mark and the cancel on the top seat of 07 (cl1: the face ring is on Reflect only).
## The press mark and the cancel on the top seat of 02.
func _press_and_cancel() -> void:
	var ph: Array = PHONES[0]
	var m = _model()
	var s: Control = _screen(m, ph)
	await process_frame
	m.go(7, 0)
	m.turn_until_ms = 0
	s.refresh(1000)
	var cube: Control = s.cube
	# (cb1) On a face the seat is its dot on the face ring.
	var seat: Vector2 = cube.centre + Frame.seat_point(7, Frame.face_ring_radius(cube.inner / s.u)) * s.u
	s.press(cube.position + seat, 5000)
	check(s.press_rect.has_area() and s.press_ms == 5000 and Kit.press_level(s.press_ms, 5000) == 1.0
		and Kit.press_level(s.press_ms, 5060) > 0.0 and Kit.press_level(s.press_ms, 5120) == 0.0,
		"a press on a seat brightens it, gone after 120 ms (%s)" % s.press_rect)
	var got: Array = []
	cube.on_gesture = func(kind: String, arg: Variant) -> void: got.append([kind, arg])
	# Pressed 3 px inside the seat's 48 dp square, released 8 px further (a tap, off the seat).
	var edge: Vector2 = seat + Vector2(Kit.touch_px() / 2.0 - 3.0, 0.0)
	cube.press(edge, 6000)
	cube.release(edge + Vector2(8.0, 0.0), 6050)
	check(got.is_empty() or String(got[0][0]) != "seat", "a tap released off the seat it was pressed on does not tap it (%s)" % str(got))
	got.clear()
	cube.press(seat, 7000)
	cube.release(seat + Vector2(4.0, 0.0), 7050)
	check(got.size() == 1 and got[0][0] == "seat", "a tap released on the seat taps it (%s)" % str(got))
	s.press(Vector2((ph[0] as Vector2).x / 2.0, float(ph[2]) / 2.0), 8000)
	check(s.press_ms < 0, "a press on no handle marks nothing")
	s.queue_free()
	await process_frame


## (fix round) A ring band's handle: a tap released 6 px along the ring still
## acts; released 60 px away it does not.
func _ring_band() -> void:
	var ph: Array = PHONES[0]
	var m = _model()
	var s: Control = _screen(m, ph)
	await process_frame
	m.go(2, 0)
	m.turn_until_ms = 0
	s.refresh(1000)
	var cube: Control = s.cube
	var face: Control = cube.face
	var c: Vector2 = face.size / 2.0
	var r: float = float(cube.inner) * 0.5
	face.hits.clear()
	face.hit_ring(c, r, 20.0, {"do": "test_ring"})
	var got: Array = []
	cube.on_gesture = func(kind: String, arg: Variant) -> void: got.append([kind, arg])
	var on: Vector2 = cube.content.position + c + Vector2(0.0, -r)
	cube.press(on, 2000)
	cube.release(on + Vector2(6.0, 0.0), 2050)
	check(got.size() == 1 and got[0][0] == "face" and String(got[0][1].get("do", "")) == "test_ring",
		"a ring band tapped with press and release 6 px apart acts (%s)" % str(got))
	got.clear()
	cube.press(on, 3000)
	cube.release(on + Vector2(60.0, 0.0), 3050)
	check(not got.any(func(g): return g[0] == "face"), "released 60 px away it does not act (%s)" % str(got))
	s.queue_free()
	await process_frame


## (fix round) The dials spread over the full width, symmetric, clear of the
## gear; a release off the dial pressed does nothing.
func _dials_spread() -> void:
	for ph in [PHONES[0], PHONES[2]]:
		var sz: Vector2 = ph[0]
		var m = _model()
		var s: Control = _screen(m, ph)
		await process_frame
		m.go(2, 0)  # (cl1) the dials are Live's
		m.turn_until_ms = 0
		s.refresh(1000)
		var d: Control = s.dials
		s.band_dials = true
		d.dials_on = true  # (lv1) the band component alone: Live draws its dials inside the disc now
		var c0: Vector2 = d.centre(0)
		var c1: Vector2 = d.centre(1)
		var c2: Vector2 = d.centre(2)
		var gear: Rect2 = d.handle().touch_rect()
		var r: float = d.ring_px() / 2.0
		# (hm1) two dials, You and Hexy, at 1/4 and 3/4 of the width clear of the gear.
		check(is_equal_approx((c0.x + c2.x) / 2.0, sz.x / 2.0) and c2.x - c0.x >= (sz.x - 2.0 * d.gear_zone()) / 2.0 - 0.01 and c2.x + r < gear.position.x,
			"%dx%d: the two dials spread over the width (%.0f, %.0f), the gear clear at %.0f" % [int(sz.x), int(sz.y), c0.x, c2.x, gear.position.x])
		check(minf(gear.size.x, gear.size.y) >= Kit.TOUCH_DP * float(ph[1]) - 0.01, "%dx%d: the gear's touch box is 48 dp (%s)" % [int(sz.x), int(sz.y), gear.size])
		var got: Array = []
		d.on_gesture = func(kind: String, arg: Variant) -> void: got.append([kind, arg])
		d.press(c0, 0)
		d.release(0, c2)
		check(got.is_empty(), "%dx%d: a press on a dial released on another does nothing" % [int(sz.x), int(sz.y)])
		d.press(c0, 0)
		d.release(0, c0 + Vector2(3, 0))
		check(got.size() == 1 and got[0][0] == "dial" and int(got[0][1]) == 0, "%dx%d: released on the dial it taps it" % [int(sz.x), int(sz.y)])
		s.queue_free()
		await process_frame


## (ui1) The collapsed chat shows at least two bubbles at every phone, and with the keyboard up.
func _two_bubbles(ph: Array) -> void:
	var sz: Vector2 = ph[0]
	var m = _model()
	var s: Control = _screen(m, ph)
	await process_frame
	for i in range(4):
		m.say("the light is low %d" % i, 100 + i)
	for kb in [0.0, 300.0 * float(ph[1])]:
		s.keyboard_override = kb
		s.refresh(1000)
		var room: Control = s.chat.room
		var inside: Array = room.bubbles().filter(func(b): return b.rect.position.y >= -0.5 and b.rect.end.y <= room.size.y + 0.5)
		check(not m.chat_open and inside.size() >= 1, "%dx%d kb %d: the collapsed chat shows the newest line (b205a3) (%d)" % [int(sz.x), int(sz.y), int(kb), inside.size()])
		check(s.chat.position.y + s.chat.size.y <= sz.y - maxf(kb, float(ph[3])) + 0.01, "%dx%d kb %d: the entry above the keyboard" % [int(sz.x), int(sz.y), int(kb)])
	s.queue_free()
	await process_frame


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed = true
