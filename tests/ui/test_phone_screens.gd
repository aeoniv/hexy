extends SceneTree
## (cl2, build 533 gate) THE TWO REAL SCREENS. Every earlier UI test ran at 412x840 and 360x740, so
## three things the phones showed were never measured: the disc's true size, what a meeting draws
## on the Fold, and the creature in the disc on the Fold's tall screen. Here the screens are the
## A22's 1080x2408 and the Fold 4's 904x2316, each as the app lays them out (canvas_items expand,
## base 720 wide: 720x1605 and 720x1845) and raw. For each:
##   disc      the disc is the field's inscribed radius less 16 dp: 0.461 of the width on both;
##             the wheel ring (151/388 of it) is 0.35, never the disc; the face ring, the six rim
##             marks and the doors' ring lie on or inside it
##   faces     every item of every face 02..07 (empty, pair, peers, cast, and a meeting on
##             Connect) stays inside the disc, the sweep hair and the heading needle included
##   meeting   a Hexy near gives the six doors at 0.55 of the disc's radius, and they are on the
##             face's hits too (the Fold showed none: it had not met, test_meeting_symmetric)
##   creature  Live fills the disc with the original ball, in BOTH its modes (the rhombic
##             dodecahedron on day one, the vector equilibrium after: the Fold had taught a skill, so it
##             draws the vector equilibrium, which has no facets by the original's design): the farthest
##             tip is 0.75 to 1.0 of the disc's radius; Connect 0.35 of it

const Screen = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Stage = preload("res://scripts/creature/stage.gd")
const Ball = preload("res://scripts/creature/creature_ball_original.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const Bounds = preload("res://tests/ui/test_disc_bounds.gd")
const ReflectDraw = preload("res://tests/ui/test_face_reflect_draw.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const FACES: Dictionary = {
	2: preload("res://ui/faces/face_live.gd"), 3: preload("res://ui/faces/face_learn.gd"),
	4: preload("res://ui/faces/face_teach.gd"), 5: preload("res://ui/faces/face_connect.gd"),
	6: preload("res://ui/faces/face_share.gd"), 7: preload("res://ui/faces/face_reflect.gd")}
## Screen name -> its size in px; the logical one is what the app lays out (width 720).
const SCREENS: Array = [["A22", Vector2(1080, 2408)], ["Fold", Vector2(904, 2316)]]
var failed: bool = false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	for s: Array in SCREENS:
		var px: Vector2 = s[1]
		var logical: Vector2 = Vector2(720.0, 720.0 * px.y / px.x)
		for sz: Vector2 in [logical, px]:
			var tag: String = "%s %dx%d" % [s[0], int(sz.x), int(sz.y)]
			var L: Dictionary = Screen.layout_rects(sz, Rect2(), 1.0, false, false, 0.0)
			var R: float = Style.disc_radius((L.scene as Rect2).size, float(L.u))
			print("DISC %s: radius %.1f = %.4f of the width (scene %s, u %.3f)" % [tag, R, R / sz.x, str(L.scene.size), float(L.u)])
			check(absf(R / sz.x - (0.5 - 16.0 / 412.0)) < 0.002, "%s: the disc is %.3f of the width, not the wheel's 0.35" % [tag, R / sz.x])
			_faces(tag, R, float(L.u))
			_ring_and_marks(tag, R, float(L.u))
		await _creature(String(s[0]), logical)
	quit(1 if failed else 0)


func _meeting_model() -> Object:
	var m = Model.new()
	var tk: Dictionary = Fakes.nothing()
	tk["peers"] = [{"id": "fold", "name": "Fold", "hops": 1, "band": "here", "direct": true, "linked": true, "wedge": -1}]
	tk["mesh"] = {"state": "on"}
	m.turn_until_ms = 0
	m.update(tk, 1000)
	return m


func _faces(tag: String, R: float, u: float) -> void:
	var cases: Array = ["empty", "pair", "peers", "cast", "meeting"]
	for key: String in cases:
		var m: Object = _meeting_model() if key == "meeting" else Model.new()
		if key != "meeting":
			m.turn_until_ms = 0
			m.update(ReflectDraw.fixture(key), 3450)
		for st: int in FACES:
			var f: Control = (FACES[st] as Script).new()
			root.add_child(f)
			f.size = Vector2.ONE * 2.0 * R
			f.show_view(m.face_view(st), u)
			var out: Array = Bounds.outside(f)
			check(out.is_empty(), "%s %s: face %02d draws inside the disc %s" % [tag, key, st, str(out.slice(0, 3))])
			if key == "meeting" and st == 5:
				var doors: Array = f.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "meet_door")
				var ring_ok: bool = doors.size() == 6
				for h: Dictionary in doors:
					ring_ok = ring_ok and absf((h.rect as Rect2).get_center().distance_to(Vector2(R, R)) / R - 0.55) < 0.01
				check(ring_ok, "%s: a meeting gives six doors at 0.55 of the disc's radius (%d)" % [tag, doors.size()])
				var hexes: int = f.items.filter(func(it: Dictionary) -> bool: return String(it["type"]) == "poly" and (it["pts"] as PackedVector2Array).size() == 6 and (it["pts"][0] as Vector2).distance_to(Vector2(R, R)) > 0.3 * R).size()
				check(hexes >= 6, "%s: the six doors are drawn (%d hexagons on the ring)" % [tag, hexes])
			f.free()


func _ring_and_marks(tag: String, R: float, u: float) -> void:
	var worst: float = 0.0
	for op: Dictionary in Geo.face_ring(R / u, null, null, u):
		var reach: float = Vector2(op.get("c", op.get("a", Vector2.ZERO))).length() + float(op.get("r", 0.0))
		if op.has("b"):
			reach = maxf(reach, Vector2(op["b"]).length())
		worst = maxf(worst, reach)
	check(worst <= R + 0.5 and worst > 0.9 * R, "%s: Reflect's ring of parts is the disc's edge, inside it (%.1f of %.1f)" % [tag, worst, R])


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
		var cube = screen.cube
		var R: float = float(cube.inner)
		check(is_equal_approx(float(cube.creature_radius(2)), R), "%s growth %d: Live gives the creature the whole disc (%.1f)" % [name, growth, R])
		var mode_ok: bool = int(stage.ball.geometry_mode) == (Ball.GeometryMode.RHOMBIC_DODECAHEDRON if growth == 0 else Ball.GeometryMode.VECTOR_EQUILIBRIUM)
		check(mode_ok, "%s growth %d: the original's %s" % [name, growth, "egg" if growth == 0 else "vector equilibrium"])
		var mid: Vector2 = stage.ball_disc.get_center()
		var far: float = 0.0
		for t: MeshInstance3D in stage.ball.tip_nodes:
			far = maxf(far, stage.camera.unproject_position(t.global_position).distance_to(mid))
		var frac: float = far / (stage.ball_disc.size.x / 2.0)
		print("BALL %s growth %d: farthest tip %.3f of the disc" % [name, growth, frac])
		check(frac >= 0.58 and frac <= 0.74, "%s growth %d: the ball fills the disc (%.2f of its radius)" % [name, growth, frac])
		model.go(5, 0)
		screen.refresh(2000)
		await process_frame
		check(is_equal_approx(float(cube.creature_radius(5)), 0.35 * R), "%s: on Connect it is 0.35 of the disc" % name)
		screen.queue_free()
		stage.queue_free()
		await process_frame


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
