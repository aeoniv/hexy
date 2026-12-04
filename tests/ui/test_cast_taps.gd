extends SceneTree
## (b190, b189 A22: the casting coil swallowed the taps on Teach's cells) while Hexy casts, a
## face's cell still takes its tap; only a tap on Hexy's own body goes to the cast.
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failed: bool = false


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true


class CastingStage extends SubViewport:
	var taps: int = 0
	var body_at: Vector2 = Vector2(-999, -999)
	func is_casting() -> bool:
		return true
	func hit_hexy(p: Vector2, _box: Vector2) -> bool:
		return p.distance_to(body_at) < 10.0
	func show_in(_a = null, _b = null, _c = null, _d = null) -> void:
		pass
	func show_scene(_a = null, _b = null, _c = null) -> void:
		pass
	func show_ball(_a = null, _b = null, _c = null) -> void:
		pass
	func set_cube_keepout(_a = null, _b = null) -> void:
		pass
	func set_target(_a = null, _b = null) -> void:
		pass
	func hit_at(_a = null, _b = null) -> Dictionary:
		return {}
	func cast_tap(_p: Vector2, _box: Vector2) -> Dictionary:
		taps += 1
		return {}


class IdleStage extends CastingStage:
	func is_casting() -> bool:
		return false


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	m.turn_until_ms = 0
	m.go(3, 0)
	m.turn_until_ms = 0
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.size = Vector2(412, 840)
	s.call("bind", m)
	s.refresh(0)
	await process_frame
	var cube: Control = s.get("cube")
	var fake := CastingStage.new()
	cube.set("creature_stage", fake)
	# (b205b, mock v7) Teach's disc holds one practice, no cells: the first face with a cell is used
	var cell: Vector2 = Vector2(-1, -1)
	var on: int = -1
	for st in [3, 5, 6, 7, 2]:
		m.turn_until_ms = 0
		m.go(st, 0)
		m.turn_until_ms = 0
		s.refresh(0)
		await process_frame
		for y in range(0, int(cube.size.y), 6):
			for x in range(0, int(cube.size.x), 6):
				var p := Vector2(x, y)
				if cube.call("in_face", p) and not (cube.call("face_action_at", p) as Dictionary).is_empty():
					cell = p
					break
			if cell.x >= 0:
				break
		if cell.x >= 0:
			on = st
			break
	check(cell.x >= 0, "a face has a cell to tap (state %d)" % on)
	var emitted: Array = []
	if cube.has_signal("action"):
		cube.connect("action", func(a = null, b = null): emitted.append([a, b]))
	cube.call("press", cell, 0)
	cube.call("release", cell, 0)
	check(fake.taps == 0, "while Hexy casts, a tap on a face cell does not go to the cast")
	fake.body_at = Vector2(5, 5)
	cube.call("press", Vector2(5, 5), 0)
	cube.call("release", Vector2(5, 5), 0)
	check(fake.taps == 1, "a tap on Hexy's body still goes to the cast")
	# (b202, owner: the cell first) not casting yet, Hexy lying over a face cell: the cell takes
	# the tap; Hexy's body outside any cell starts the cast
	var idle := IdleStage.new()
	cube.set("creature_stage", idle)
	idle.body_at = cell
	cube.call("press", cell, 0)
	cube.call("release", cell, 0)
	check(idle.taps == 0, "a tap on Hexy over a face cell opens the cell (taps=%d)" % idle.taps)
	idle.body_at = Vector2(5, 5)
	cube.call("press", Vector2(5, 5), 0)
	cube.call("release", Vector2(5, 5), 0)
	check(idle.taps == 1, "a tap on Hexy outside the cells starts the cast (taps=%d)" % idle.taps)
	idle.free()
	s.queue_free()
	fake.free()
	quit(1 if failed else 0)
