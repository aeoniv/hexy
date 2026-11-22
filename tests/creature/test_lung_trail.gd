extends SceneTree
## (b179, owner: "it must behave like a dragon, head drives the movement, body follows!")
## the head steers toward its target with a capped turn rate; every part sits on the head's
## trail one spacing behind the one before; the body spans about 0.45 of the width; on screen
## the target walks the figure-eight and the head follows it.

const Body := preload("res://scripts/creature/lung_body.gd")
const Screen = preload("res://ui/screen.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
var failures: int = 0


func check(ok: bool, label: String) -> void:
	print("PASS: " if ok else "FAIL: ", label)
	if not ok:
		failures += 1


func _initialize() -> void:
	call_deferred("run")


func run() -> void:
	var b = Body.new()
	root.add_child(b)
	b.set_scene(Vector2(4.12, 8.4))
	check(b.carriers.size() == 7 and b.carriers[0].get_child_count() > 0, "seven parts: the head then the six line segments, each on its carrier")
	check(b.carriers[0].find_child("*", true, false) != null and b._head_ve != null and b._head_ve.get_parent().get_parent() == b.carriers[0], "the VE brain rides inside the head")
	# the head drives: target to the right, it turns there no faster than TURN_RATE
	b.head_ang = PI / 2.0
	b.set_target(Vector2(1.5, 0.0))
	var a0: float = b.head_ang
	b.steer(0.1)
	check(absf(wrapf(b.head_ang - a0, -PI, PI)) <= Body.TURN_RATE * 0.1 + 0.06, "the head turns at a capped rate")
	for i in range(80):
		b.steer(0.05)
	check(b.head_p.distance_to(Vector2(1.5, 0.0)) < 1.2, "the head reaches its target")
	# the body follows: each part one spacing behind on the trail
	b.place_body()
	var ok: bool = true
	for k in range(1, 7):
		var d: float = (b.part_pos[k] as Vector2).distance_to(b.part_pos[k - 1])
		ok = ok and d <= b.spacing * 1.02 and d > b.spacing * 0.4
	check(ok, "every part one spacing (or less on a curve) behind the one before")
	var span: float = b.spacing * 6.0 + b.spacing / Body.OVERLAP
	check(span >= 4.12 * 0.55 and span <= 4.12 * 0.8, "the body is 0.55-0.8 of the width along its arc, about 0.45 across as it curves (%.2f of 4.12)" % span)
	check(b.spacing < b._part_scale * b._carrier_size, "the parts overlap (spacing below a part's size): one body")
	var p_tail: Vector2 = b.part_pos[6]
	for i in range(20):
		b.steer(0.05)
	b.place_body()
	check((b.part_pos[6] as Vector2).distance_to(p_tail) > 0.05, "the tail follows")
	# (b180) the brain drives the head (the target held on the head: no pursuit): the bump's side bends its path, a startle surges it
	b.set_target(b.head_p + Vector2.from_angle(b.head_ang) * 50.0)
	b.set_drive({"cx": [0.0, 1.0, 1.0, 1.0, 0.0, 0.0, 0.0, 0.0], "coherence": 0.9, "startle": 0.0})
	check(b.drive_bias > 0.5 and b.drive_gain > 1.2, "the central complex's bump on one side is a steering command (%.2f)" % b.drive_bias)
	# (b185) the head turns back within a body length of an edge: the bump is read from the middle
	b.head_p = Vector2.ZERO
	var scene_was: Vector2 = b.scene_size
	b.scene_size = Vector2(100000, 100000)  # far from every edge: only the bump steers
	var a1: float = b.head_ang
	for i in range(30):
		b.set_target(b.head_p)
		b.steer(1.0 / 30.0)
	var bent: float = wrapf(b.head_ang - a1, -PI, PI)
	b.set_drive({"cx": [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0], "coherence": 0.9})
	for i in range(60):
		b.set_target(b.head_p)
		b.steer(1.0 / 30.0)
	b.head_p = Vector2.ZERO
	var a2: float = b.head_ang
	for i in range(30):
		b.set_target(b.head_p)
		b.steer(1.0 / 30.0)
	check(bent > 0.05 and wrapf(b.head_ang - a2, -PI, PI) < -0.05, "left bump turns one way, right bump the other, eased (%.2f, %.2f)" % [bent, wrapf(b.head_ang - a2, -PI, PI)])
	var v0: float = b.head_speed
	b.set_drive({"cx": [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0], "coherence": 0.9, "startle": 1.0, "is_startled": true})
	check(b.head_speed > v0 and b._flinch_left > 0.0, "a startle is a flinch and a surge (%.2f > %.2f)" % [b.head_speed, v0])
	b.scene_size = scene_was
	b.head_speed = 0.1
	b.set_drive({"startle": 1.0, "is_startled": true})
	check(is_equal_approx(b.head_speed, 0.1), "one flinch per startle, not one per beat")
	b.queue_free()

	var screen = Screen.new()
	root.add_child(screen)
	screen.size = Vector2(412, 840)
	var model = Model.new()
	screen.bind(model)
	model.update(Fakes.nothing(), 1000)
	model.go(3, 1000)
	model.turn_until_ms = 0
	screen.refresh(1000)
	await process_frame
	var cube = screen.cube
	cube._path_t = NAN
	var p0: Vector2 = cube.creature_centre(3)
	var far: float = 0.0
	for i in range(80):
		cube.path_step(0.1)
		far = maxf(far, cube.creature_centre(3).distance_to(p0))
	check(far > cube.size.x * 0.15, "in 8 s the head's target moves well along the eight (%.0f px)" % far)
	var lap: float = 0.0
	var walked: float = 0.0
	cube._path_t = NAN
	while walked < TAU and lap < 120.0:
		var before: float = cube.hexy_t()
		cube.path_step(0.1)
		walked += fposmod(cube.hexy_t() - before, TAU)
		lap += 0.1
	check(lap >= 20.0 and lap <= 40.0, "one lap of the eight takes 20 to 40 s (%.1f s)" % lap)
	screen.queue_free()
	await process_frame
	quit(1 if failures else 0)
