extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 05 CONNECT, the fifth face (scripts/integration/model/connect.gd), headless.
##   absent    with the ring holding nothing: no Hexy near, no card (row kept),
##             the frame text in the chat line
##   actions   the ring tap and the centre tap
##   backend   (b6w) no tap opens the mesh: absent for a permission, the state,
##             why and the one handle, the same Allow all; granted, the peer
##             appears and the handle goes; a peer tap -> its link state

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_test_absent()
	_test_actions()
	_test_backend()
	quit(1 if failed else 0)


func _screen(m: Object, sz: Vector2) -> Control:
	var s: Control = ScreenScript.new()
	root.add_child(s)
	s.set_anchors_preset(Control.PRESET_TOP_LEFT)
	s.position = Vector2.ZERO
	s.size = sz
	s.call("bind", m)
	return s


## Put the model at state n with no turn running.
func _at(m: Object, n: int) -> void:
	m.turn_until_ms = 0
	m.go(n, 0)
	m.turn_until_ms = 0


func _feed(m: Object, fb: Object, t: int) -> void:
	var tk: Dictionary = Fakes.nothing()
	tk.merge(fb.call("tick_fields", 0.7), true)
	m.update(tk, t)


func _test_absent() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 1000)
	var s: Control = _screen(m, SIZE)
	var want: Array = ["no Hexy near"]
	var n: int = 5
	_at(m, n)
	s.call("refresh", 2000)
	var cube: Control = s.get("cube")
	var f: Control = cube.get("core_face") if n == 1 else cube.get("face")
	var texts: String = " ".join(PackedStringArray((f.get("items") as Array).filter(func(it): return it["type"] == "text").map(func(it): return String(it["text"]))))
	var ok: bool = true
	for w in want:
		ok = ok and texts.replace(" ", "").contains(String(w).replace(" ", ""))
	check(ok, "absent %02d draws %s (%s)" % [n, str(want), texts.left(90)])
	var card: Dictionary = m.card_view()
	check(not card["visible"] and not (s.get("chat").get("accept_button") as Button).visible,
		"absent %02d: no model, no card -- the row stays reserved" % n)
	var line: String = m.chat_line(2000)["text"]
	check(line == (NO_VOICE if n == 1 else "Hexy · " + String(ScreenModel.STATES[n - 1]["line"])),
		"absent %02d: the chat line is the frame text (%s)" % [n, line])
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 5)
	m.face_tap({"do": "ring", "ring": "room", "v": 0.56}, 9200)
	check(m.chat_line(9200)["text"] == "Hexy · ring room = 0.56", "05 ring tap")
	m.face_tap({"do": "me"}, 9300)
	check(m.chat_line(9300)["text"] == "Hexy · you; frame heading-up", "05 centre tap")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 05 (b6w): no tap opens the mesh. Absent for a permission: its state as a
	# reading, why, and the one handle, the same Allow all; granted, the peer.
	_at(m, 5)
	_feed(m, fb, 4000)
	var v5: Dictionary = m.face_view(5)
	check(not v5["mesh_on"] and v5["mesh_state"] == "absent" and v5["mesh_why"] == "unknown: not granted, and no Allow all tap on record (Allow all is on 01)"
		and v5["allow"] and v5["button"] == "Allow all",
		"05: the mesh absent for a permission: the state, why, and the one handle Allow all (%s)" % v5["mesh_why"])
	var n_before: int = fb.calls.size()
	m.face_tap({"do": "allow"}, 4000)
	_feed(m, fb, 4100)
	v5 = m.face_view(5)
	check(fb.calls.size() == n_before + 1 and fb.calls[-1][0] == "allow_all" and v5["mesh_on"] and (v5["peers"] as Array).size() == 1
		and v5["button"] == "", "05: the handle is the same Allow all request; granted, the peer appears and the handle goes")
	# The source: the model and every face file under model/, and the face's drawing.
	var src5: String = FileAccess.get_file_as_string("res://scripts/integration/screen_model.gd") + FileAccess.get_file_as_string("res://ui/faces/face_connect.gd")
	for f in DirAccess.get_files_at("res://scripts/integration/model"):
		if f.ends_with(".gd"):
			src5 += FileAccess.get_file_as_string("res://scripts/integration/model/" + f)
	check(not src5.contains("mesh_start"), "05 and 08: no act opens the mesh (mesh_start is gone)")
	m.face_tap({"do": "peer", "name": "hexy-b2"}, 4200)
	check(fb.calls[-1] == ["link_request", {"peer": "fab-b2"}] and String(m.chat_line(4200)["text"]).contains("near 4 s of 10"), "05: a peer tap -> its link state")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
