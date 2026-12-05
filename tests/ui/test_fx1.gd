extends SceneTree
## (fx1, build 540 checker) four fixes, each measured at the A22's 1080x2408 and the Fold's 904x2316
## (raw and as the app lays them out, 720 wide):
##   ring    Reflect's ring of parts stays at least 4 dp inside the disc (it drew at 0.457 of the width
##           against the disc's 0.4612: touching)
##   dots    the six page dots on the disc's rim keep a clear gap from Share's lowest board ticks
##   chip    the teach chip reads "teach recorded skill", the skill's name in lower case
##   reflect Reflect's one small hexagon is its own cast handle; it carries no Connect door

const Screen = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const Model = preload("res://scripts/integration/screen_model.gd")
const Geo = preload("res://ui/frame_geometry.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const Share = preload("res://ui/faces/face_share.gd")
const Reflect = preload("res://ui/faces/face_reflect.gd")
const ReflectDraw = preload("res://tests/ui/test_face_reflect_draw.gd")
const SCREENS: Array = [["A22", Vector2(1080, 2408)], ["Fold", Vector2(904, 2316)]]
var failed: bool = false


func _initialize() -> void:
	for s: Array in SCREENS:
		var px: Vector2 = s[1]
		var logical: Vector2 = Vector2(720.0, 720.0 * px.y / px.x)
		for sz: Vector2 in [logical, px]:
			var tag: String = "%s %dx%d" % [s[0], int(sz.x), int(sz.y)]
			var L: Dictionary = Screen.layout_rects(sz, Rect2(), 1.0, false, false, 0.0)
			var u: float = float(L.u)
			var R: float = Style.disc_radius((L.scene as Rect2).size, u)
			_ring(tag, R, u)
			_dots(tag, R, u)
			_reflect(tag, R, u)
	_chip()
	quit(1 if failed else 0)


func _ring(tag: String, R: float, u: float) -> void:
	var worst: float = 0.0
	for op: Dictionary in Geo.face_ring(R / u, null, null, u):
		var reach: float = Vector2(op.get("c", op.get("a", Vector2.ZERO))).length() + float(op.get("r", 0.0)) + float(op.get("width", 0.0)) / 2.0
		if op.has("b"):
			reach = maxf(reach, Vector2(op["b"]).length())
		worst = maxf(worst, reach)
	check(worst <= R - 6.0 * u + 0.01, "%s: Reflect's ring ends %.2f dp inside the disc (6 dp wanted)" % [tag, (R - worst) / u])


func _dots(tag: String, R: float, u: float) -> void:
	var m := Model.new()
	m.turn_until_ms = 0
	m.update(ReflectDraw.fixture("pair"), 3450)
	var f: Control = Share.new()
	root.add_child(f)
	f.size = Vector2.ONE * 2.0 * R
	f.show_view(m.face_view(6), u)
	var c: Vector2 = f.size / 2.0
	# a page dot: centre R - STRUT u - LINE_W u, radius STRUT u: its inner edge is R - 5 u
	var dot_in: float = R - (Style.STRUT * 2.0 + Style.LINE_W) * u
	var reach: float = 0.0
	for it: Dictionary in f.items:
		if String(it["type"]) != "line":
			continue
		for p: Vector2 in [it["a"], it["b"]]:
			if p.y > c.y and absf(p.x - c.x) < 0.7 * R:
				reach = maxf(reach, p.distance_to(c))
	# (Share dashboard) its lines may stop high: only the clearance is the law
	check(dot_in - reach >= 4.0 * u, "%s: page dots clear Share's lowest ticks by %.1f dp (4 wanted)" % [tag, (dot_in - reach) / u])
	f.free()


func _reflect(tag: String, R: float, u: float) -> void:
	var m := Model.new()
	m.turn_until_ms = 0
	m.update(ReflectDraw.fixture("cast"), 3450)
	var f: Control = Reflect.new()
	root.add_child(f)
	f.size = Vector2.ONE * 2.0 * R
	f.show_view(m.face_view(7), u)
	# (b205c, mock v7) the middle is the cast's hexagram (no hexagon cell); its tap casts
	var drawn: String = String(f.get_meta("drawn7", ""))
	var doors: Array = f.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "meet_door")
	var cast: Array = f.hits.filter(func(h: Dictionary) -> bool: return String(h.action.get("do", "")) == "rf_line")
	check(doors.is_empty() and drawn.contains(" cast=") and not drawn.ends_with(" cast=0") and cast.size() == 1, "%s: Reflect's middle shows the cast and casts, no Connect door (%s, %d doors)" % [tag, drawn, doors.size()])
	f.free()


func _chip() -> void:
	var fb := Fakes.FakeBackend.new()
	var m := Model.new()
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	(tk["skills"][0] as Dictionary)["name"] = "Recorded skill"
	m.turn_until_ms = 0
	m.update(tk, 1000)
	var labels: Array = m.chips_now().map(func(c: Dictionary) -> String: return String(c["label"]))
	check(labels.has("teach recorded skill") and not labels.has("teach Recorded skill"), "the teach chip reads in lower case %s" % str(labels))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
