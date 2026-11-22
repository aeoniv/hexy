extends SceneTree

## (b176) Share's look and share, phone to phone: two Peek ends over a fake fabric. Share sends
## this phone's camera as small JPEGs; look asks and shows the newest; nothing over 32 KB.

const Peek = preload("res://scripts/logic/mesh/peek.gd")
var failed := false


func check(ok: bool, msg: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + msg)
	failed = failed or not ok


func _init() -> void:
	var img := Image.create(640, 480, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.5, 0.8))
	for x in range(0, 640, 8):
		img.set_pixel(x, 240, Color.WHITE)
	var cam: PackedByteArray = img.save_jpg_to_buffer(0.9)
	var a: RefCounted = Peek.new()  # the sharing phone
	var b: RefCounted = Peek.new()  # the looking phone
	b.watching = true
	var ask: Dictionary = Peek.ask_body("phoneB")
	check(a.on_event("phoneB", Peek.KIND_ASK, ask, 0) and a.asked_by == "phoneB", "look asks the near Hexys to share")
	check(not a.due(0), "nothing goes out before share is tapped")
	a.sending = true
	check(a.due(0), "share on: a picture is due")
	var body: Dictionary = a.frame_body("phoneA", cam, 0)
	check(not body.is_empty() and JSON.stringify(body).to_utf8_buffer().size() < 32768, "one picture fits one Nearby message (%d bytes)" % JSON.stringify(body).length())
	check(not a.due(100) and a.due(Peek.PEEK_MS), "pictures go about every %d ms" % Peek.PEEK_MS)
	check(b.on_event("phoneA", Peek.KIND_FRAME, JSON.parse_string(JSON.stringify(body)), 50), "the looking phone takes the picture")
	var f: Dictionary = b.newest(60)
	var back := Image.new()
	check(not f.is_empty() and back.load_jpg_from_buffer(f.jpg) == OK and back.get_width() == Peek.MAX_W, "the newest picture is a %d px JPEG from phoneA" % back.get_width())
	check(b.newest(60 + Peek.STALE_MS + 1).is_empty(), "a share gone quiet is dropped")
	check(not b.on_event("x", "chat", {}, 0), "other kinds are not peek's")
	# (b186, b185 duo: the Fold sent peek frames, the A22 never saw one) the router hands both peek kinds to net_shell
	var MeshS: GDScript = load("res://scripts/logic/mesh/mesh.gd")
	check(MeshS.route_of(Peek.KIND_FRAME) == "net_shell" and MeshS.route_of(Peek.KIND_ASK) == "net_shell",
		"the mesh routes peek and peek_ask to net_shell (%s, %s)" % [MeshS.route_of(Peek.KIND_FRAME), MeshS.route_of(Peek.KIND_ASK)])
	quit(1 if failed else 0)
