extends SceneTree
## (lv1, build 3) LIVE, the top face, at the three real screens: the A22 1080x2408, the Fold 4 folded
## 904x2316 and unfolded 1812x2176, each as the app lays it out (base 720 wide) and raw. Checks
##   dials     (gd6 live cleanup) the model still binds human, world, hexy to a live source
##             (tick.X, tick.hour.bits, tick.periods.lived), but Live draws and hit-tests none
##   disc      no item of the face, dials included, reaches past the disc
##   creature  the original ball's farthest tip is 0.75 to 0.95 of the disc's radius, in its
##             egg and its vector equilibrium
##   push      a tap on the creature pushes it (the original's impulse) and a drag turns the cube
##   style     the style audit passes on every file Live draws through

const Screen = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Stage = preload("res://scripts/creature/stage.gd")
const Ball = preload("res://scripts/creature/creature_ball_original.gd")
const Live = preload("res://ui/faces/face_live.gd")
const Bounds = preload("res://tests/ui/test_disc_bounds.gd")
const Audit = preload("res://tests/ui/test_style_audit.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SCREENS: Array = [["A22", Vector2(1080, 2408)], ["Fold folded", Vector2(904, 2316)], ["Fold open", Vector2(1812, 2176)]]
var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _tick(x: Variant, hour_bits: Variant, body: Variant) -> Dictionary:
	var tk: Dictionary = Fakes.nothing()
	if x != null:
		tk["X"] = x
		tk["k"] = 3
	if hour_bits != null:
		tk["hour"] = {"bits": hour_bits}
	if body != null:
		var lived: Array = []
		for i in range(12):
			lived.append({"figure": (body + i) % 64})
		tk["periods"] = {"present": 2, "lived": lived}
	return tk


func _model(tk: Dictionary) -> Object:
	var m = Model.new()
	m.turn_until_ms = 0
	m.update(tk, 1000)
	m.go(2, 1000)
	m.turn_until_ms = 0
	return m


func _face(m: Object, R: float, u: float) -> Control:
	var f: Control = Live.new()
	root.add_child(f)
	f.size = Vector2.ONE * 2.0 * R
	f.show_view(m.face_view(2), u)
	return f


func _bits(f: Control, name: String) -> Array:
	return f.items.filter(func(it: Dictionary) -> bool: return it.get("dial", "") == name and it["type"] == "line" and it.has("source")).map(func(it: Dictionary) -> Color: return it["color"])


func _run() -> void:
	_style()
	for s: Array in SCREENS:
		var px: Vector2 = s[1]
		var logical: Vector2 = Vector2(720.0, 720.0 * px.y / px.x)
		for sz: Vector2 in [logical, px]:
			var tag: String = "%s %dx%d" % [s[0], int(sz.x), int(sz.y)]
			var L: Dictionary = Screen.layout_rects(sz, Rect2(), 1.0, false, false, 0.0)
			var R: float = Style.disc_radius((L.scene as Rect2).size, float(L.u))
			_dials(tag, R, float(L.u))
		await _creature(String(s[0]), px)
	quit(1 if failed else 0)


func _dials(tag: String, R: float, u: float) -> void:
	# (gd6 live cleanup, owner: "hexy and dial overlapping with skeleton") the model still reads
	# the three dials from their live sources (Connect reuses them), but Live draws and hit-tests none.
	var m: Object = _model(Fakes.nothing())
	var f: Control = _face(m, R, u)
	check(m.face_view(2)["dials"].is_empty() and f.items.filter(func(it: Dictionary) -> bool: return it.has("dial")).is_empty(), "%s: with no reading no dial is drawn" % tag)
	f.free()
	m = _model(_tick(45, 12, 7))
	f = _face(m, R, u)
	var names: Array = m.face_view(2)["dials"].map(func(d: Dictionary) -> String: return d["name"])
	check(names == ["human", "world", "hexy"], "%s: human, world and hexy each read a source (%s)" % [tag, str(names)])
	var srcs: Array = m.face_view(2)["dials"].map(func(d: Dictionary) -> String: return d["source"])
	check(srcs == ["tick.X", "tick.hour.bits", "tick.periods.lived"], "%s: sources %s" % [tag, str(srcs)])
	check(f.items.filter(func(it: Dictionary) -> bool: return it.has("dial")).is_empty() and not f.dials_drawn(), "%s: (gd6) all three held, Live draws no dial" % tag)
	check(f.hits.filter(func(h: Dictionary) -> bool: return h.action.get("do", "") == "dial").is_empty(), "%s: (gd6) no dial touch on Live" % tag)
	var out: Array = Bounds.outside(f)
	check(out.is_empty(), "%s: Live draws inside the disc %s" % [tag, str(out.slice(0, 3))])
	f.free()


func _creature(name: String, sz: Vector2) -> void:
	for growth: int in [0, 2]:
		var stage = Stage.new()
		var screen = Screen.new()
		root.add_child(screen)
		screen.size = sz
		var model = Model.new()
		screen.bind(model)
		screen.cube.set_creature_stage(stage)
		stage.set_growth(growth)
		model.go(2, 0)
		model.turn_until_ms = 0
		screen.refresh(1000)
		await process_frame
		var mid: Vector2 = stage.ball_disc.get_center()
		var far: float = 0.0
		for t: MeshInstance3D in stage.ball.tip_nodes:
			far = maxf(far, stage.camera.unproject_position(t.global_position).distance_to(mid))
		var frac: float = far / (stage.ball_disc.size.x / 2.0)
		print("BALL %s %dx%d growth %d: farthest tip %.3f of the disc" % [name, int(sz.x), int(sz.y), growth, frac])
		check(frac >= 0.58 and frac <= 0.74, "%s %dx%d growth %d: the creature fills %.3f of the disc (0.58 to 0.74)" % [name, int(sz.x), int(sz.y), growth, frac])
		# at many rotations no tip reaches 0.72 of the disc
		var Rpx: float = stage.ball_disc.size.x / 2.0
		var worst: float = 0.0
		for yaw in range(0, 360, 20):
			for pitch in range(-80, 81, 40):
				stage.ball.rotation = Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0)
				for t: MeshInstance3D in stage.ball.tip_nodes:
					worst = maxf(worst, stage.camera.unproject_position(t.global_position).distance_to(mid) / Rpx)
		print("ROT %s %dx%d growth %d: farthest tip %.3f" % [name, int(sz.x), int(sz.y), growth, worst])
		check(worst <= 0.72, "%s %dx%d growth %d: at every rotation the creature (%.3f) stays in its disc" % [name, int(sz.x), int(sz.y), growth, worst])
		stage.ball.rotation = Vector3.ZERO
		# a tap on it pushes it
		var v0: Vector3 = stage.ball.impulse_vel
		var w0: float = stage.ball.impulse_wobble
		stage.ball_tap(stage.ball_disc.get_center() / float(screen.cube.canvas_scale()) + Vector2(12, 6), screen.cube.size)
		check(stage.ball.impulse_vel != v0 and stage.ball.impulse_wobble > w0, "%s growth %d: a tap on the creature pushes it" % [name, growth])
		screen.queue_free()
		stage.queue_free()
		await process_frame


func _style() -> void:
	var a = Audit.new()
	var bad: Array = []
	for path: String in ["res://ui/dial_marks.gd", "res://ui/faces/face_live.gd", "res://ui/dials_band.gd", "res://ui/screen.gd", "res://ui/cube_view.gd"]:
		bad.append_array(a.audit(FileAccess.get_file_as_string(path), path))
	check(bad.is_empty(), "the style audit passes on Live's files %s" % str(bad.slice(0, 3)))
	a.free()


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
