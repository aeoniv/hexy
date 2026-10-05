extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 06 SHARE, the sixth face (scripts/integration/model/share.gd), headless.
##   absent    with the ring holding nothing: nothing to send and the jump to
##             Connect, no card (row kept), the frame text in the chat line
##   actions   the jump to 05
##   backend   pick the peer, send; an offer that came in raises Keep / Refuse
##             and Keep -> share_keep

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
	var want: Array = [ScreenModel.NO_SEND, "Connect"]
	var n: int = 6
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
	_at(m, 6)
	m.face_tap({"do": "jump", "n": 5}, 7000)
	check(m.state == 5, "06 Connect (data-jump) -> 05")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	# The mesh is on, as it is once Allow all was tapped on 05: the peer and its offer are on the tick.
	fb.mesh_on = true
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 06: pick the peer, send; an incoming offer -> Keep.
	_at(m, 6)
	_feed(m, fb, 5000)
	m.face_tap({"do": "to", "name": "hexy-b2", "linked": true}, 5000)
	m.face_tap({"do": "send"}, 5100)
	check(fb.calls[-1] == ["share_send", {"record": "wave", "peer": "fab-b2"}], "06: send -> share_send {record, peer id}")
	var card: Dictionary = m.card_view()
	check(card["visible"] and card["kind"] == "keep", "06: an offer that came in raises Keep / Refuse")
	m.card_accept(5200)
	check(fb.calls[-1] == ["share_keep", {"event": "t-1"}], "06: Keep -> share_keep {event}")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
