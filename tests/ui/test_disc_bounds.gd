extends SceneTree
## (cl1) NOTHING DRAWS OUTSIDE THE DISC: each face 02..07 (and 01, the radar),
## built from the real model's face view for a fixture tick, laid out at the
## one disc (ui/style.gd disc_radius of the scene at 412 x 840 and 360 x 740),
## draws every item inside the circle of radius side / 2; the cube draws the
## frame's rings nowhere and the ring of 8 parts and 12 links on Reflect only,
## inside the disc; every face is handed the same disc square.

const Model = preload("res://scripts/integration/screen_model.gd")
const Screen = preload("res://ui/screen.gd")
const Style = preload("res://ui/style.gd")
const ReflectDraw = preload("res://tests/ui/test_face_reflect_draw.gd")
const FACES: Dictionary = {
	2: preload("res://ui/faces/face_live.gd"), 3: preload("res://ui/faces/face_learn.gd"),
	4: preload("res://ui/faces/face_teach.gd"), 5: preload("res://ui/faces/face_connect.gd"),
	6: preload("res://ui/faces/face_share.gd"), 7: preload("res://ui/faces/face_reflect.gd")}
var failed: bool = false


func _initialize() -> void:
	for phone: Vector2 in [Vector2(412, 840), Vector2(360, 740)]:
		var L: Dictionary = Screen.layout_rects(phone, Rect2(), 1.0, false, false, 0.0)
		var R: float = Style.disc_radius((L.scene as Rect2).size, float(L.u))
		check(R > 150.0, "%s: the disc is the field's inscribed radius less 16 dp (%.1f)" % [phone, R])
		for key: String in ["empty", "pair", "peers", "cast"]:
			var m = Model.new()
			m.turn_until_ms = 0
			m.update(ReflectDraw.fixture(key), 3450)
			for st: int in FACES:
				var f: Control = (FACES[st] as Script).new()
				root.add_child(f)
				f.size = Vector2.ONE * 2.0 * R
				f.show_view(m.face_view(st), float(L.u))
				var out: Array = outside(f)
				check(out.is_empty(), "%s %s: face %02d draws inside the disc %s" % [phone, key, st, str(out.slice(0, 3))])
				f.free()
	quit(1 if failed else 0)


## The items of face `f` reaching past its disc: [type, how far].
static func outside(f: Control) -> Array:
	var c: Vector2 = f.size / 2.0
	var lim: float = minf(f.size.x, f.size.y) / 2.0 + 0.5
	var bad: Array = []
	for it: Dictionary in f.items:
		var w: float = float(it.get("width", 0.0)) / 2.0
		var reach: float = 0.0
		match String(it["type"]):
			"circle", "arc":
				reach = (it["c"] as Vector2).distance_to(c) + float(it["r"]) + (0.0 if bool(it.get("filled", false)) else w)
			"line":
				reach = maxf((it["a"] as Vector2).distance_to(c), (it["b"] as Vector2).distance_to(c)) + w
			"polyline", "poly":
				for p: Vector2 in it["pts"]:
					reach = maxf(reach, p.distance_to(c) + w)
			_:
				var r: Rect2 = it["rect"]
				for p: Vector2 in [r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]:
					reach = maxf(reach, p.distance_to(c))
		if reach > lim:
			bad.append([String(it["type"]), snappedf(reach - lim, 0.1)])
	return bad


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
