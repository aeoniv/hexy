extends SceneTree
## OWN TEST (gd7, owner go 2026-11-19): on every page Hexy sits on top, the cube (its disc)
## below, the chat at the very bottom: Hexy above the disc, the disc above the chat, Hexy never
## over the chat; on Live Hexy rides the skeleton's chest (inside the disc). At the A22
## (1080 x 2408, 2.625 px a dp) and the Fold 4 cover (904 x 2316, 2.66 px a dp).

const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")

## [size, px per dp, cutout on top, gesture bar below].
const PHONES: Array = [
	[Vector2(1080, 2408), 2.625, 84.0, 63.0],
	[Vector2(904, 2316), 2.66, 85.0, 64.0],
]

var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for ph in PHONES:
		await _phone(ph)
	quit(1 if failed else 0)


func _phone(ph: Array) -> void:
	var sz: Vector2 = ph[0]
	var m = Model.new()
	m.update(Fakes.nothing(), 0)
	m.turn_until_ms = 0
	var s: Control = Screen.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.dp_override = float(ph[1])
	s.safe_override = Rect2(0.0, float(ph[2]), sz.x, sz.y - float(ph[2]) - float(ph[3]))
	s.size = sz
	s.bind(m)
	await process_frame
	for st in range(1, 8):
		m.turn_until_ms = 0
		m.go(st, 0)
		m.turn_until_ms = 0
		s.refresh(1000)
		s.layout()
		var pr: Dictionary = s.layout_proof()
		var cube: Rect2 = pr.cube
		var hexy: Rect2 = pr.hexy
		var chat: Rect2 = pr.chat
		if st == 1:
			print("RECTS %dx%d cube=%s hexy=%s chat=%s" % [int(sz.x), int(sz.y), str(cube), str(hexy), str(chat)])
		var tag: String = "%dx%d state %d" % [int(sz.x), int(sz.y), st]
		check(cube.has_area() and hexy.has_area(), tag + ": the cube and Hexy drawn")
		check(cube.end.y <= chat.position.y + 0.5, tag + ": the cube above the chat (%d <= %d)" % [int(cube.end.y), int(chat.position.y)])
		check(not hexy.intersects(chat), tag + ": Hexy never over the chat")
		check(cube.position.x >= -0.5 and cube.end.x <= sz.x + 0.5, tag + ": the cube inside the width")
		if st == 2:
			check(cube.encloses(hexy.grow(-1.0)) or cube.intersects(hexy), tag + ": Live: Hexy on the skeleton's chest")
		else:
			check(hexy.end.y <= cube.position.y + 0.5, tag + ": Hexy above the cube (%d <= %d)" % [int(hexy.end.y), int(cube.position.y)])
			check(hexy.position.y >= float(ph[2]) - 0.5, tag + ": Hexy under the safe top")
			check(hexy.size.x >= 48.0 * float(ph[1]), tag + ": Hexy at least 48 dp across (%d)" % int(hexy.size.x))
			check(cube.size.x >= sz.x * 0.40, tag + ": the cube at least 0.40 of the width (%d)" % int(cube.size.x))
			check(hexy.size.x >= sz.x * 0.45, tag + ": Hexy at least 0.45 of the width (%d)" % int(hexy.size.x))
			check(absf(cube.size.x - float(s.layout_proof().cube.size.x)) < 1.0 and cube.size.x >= sz.x * 0.55, tag + ": the cube at Reflect's standard size on every page (%d)" % int(cube.size.x))
			if st == 5 or st == 1:
				var rows: Control = s.cube.get("connect_rows")
				check(rows != null and rows.visible, tag + ": Connect's clocks drawn")
				if rows != null:
					var o: Vector2 = s.cube.position + rows.position
					var mc: Vector2 = o + rows.moon_c()
					var cc: Vector2 = o + rows.cross_c()
					var mr: float = rows.moon_r()
					var cr: float = rows.cross_r()
					var hc: Vector2 = hexy.get_center()
					var hr: float = hexy.size.x / 2.0
					print("CLOCKS %dx%d moon=%s r%d cross=%s r%d" % [int(sz.x), int(sz.y), str(mc), int(mr), str(cc), int(cr)])
					check(mc.y + mr <= cube.position.y and cc.y + cr <= cube.position.y, tag + ": both clocks on top, above the cube")
					check(mc.distance_to(hc) >= mr + hr and cc.distance_to(hc) >= cr + hr, tag + ": the clocks beside Hexy, not over it")
					check(mc.distance_to(cc) >= mr + cr, tag + ": the two clocks apart")
					check(mc.x - mr >= 0.0 and cc.x + cr <= sz.x, tag + ": the clocks inside the width")
					check(mr >= 24.0 * float(ph[1]) * 0.9, tag + ": the clocks readable (r %d)" % int(mr))
			check(chat.position.y - cube.end.y <= 0.12 * sz.y, tag + ": the cube just above the chat (gap %d)" % int(chat.position.y - cube.end.y))
	s.queue_free()
	await process_frame


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed = true
