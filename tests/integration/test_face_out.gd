extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 08 OUT, config (scripts/integration/model/out.gd, ui/out_panel.gd), headless.
##   absent    with the ring holding nothing: 'd —', the panel up, the cube hidden
##   actions   a switch with no backend says why and its value stays unknown;
##             Download and export say why; a dial tap opens its thresholds; the
##             close goes back; with a backend a refused action says the
##             backend's reason and an accepted setting is shown
##   backend   no title over the dials; the brain pack's state and reason

const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const SIZE: Vector2 = Vector2(400, 890)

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
	_at(m, 8)
	s.call("refresh", 3000)
	check(String(m.face_view(8)["align"]) == "d —" and (s.get("out") as Control).visible and not bool(s.get("cube").call("element_rects").size()),
		"absent 08: 'd —', the panel up, the cube hidden")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	# 08: settings through setting_set, a value shown only when accepted.
	_at(m, 1)
	_at(m, 8)
	m.tap_fold("Connect")
	check(m.set_setting("discoverable on the mesh", true, 10000) == false and m.setting("discoverable on the mesh") == null
		and String(m.chat_line(10000)["text"]).ends_with("not built: setting_set"), "08 a switch with no backend: reason, value stays unknown")
	m.out_act({"do": "download", "pack": "voice"}, 10100)
	check(String(m.chat_line(10100)["text"]).ends_with("not built: download"), "08 Download with no backend says why")
	m.out_act({"do": "export"}, 10200)
	check(m.chat_line(10200)["text"] == "Hexy · nothing to export — no records", "08 export with no records")
	m.tap_dial(0, 10300)
	check(m.out_open == "Screen" and m.dial_who == "user", "08 a dial tap opens its thresholds (Screen · Dials)")
	m.close_config(10400)
	check(m.state == 1, "08 ✕ closes back to where it came from (01)")
	# With a backend.
	var fr := Fakes.FakeRing.new()
	m.ring = fr
	fr.ok = false
	_at(m, 8)
	check(not m.set_setting("reduce motion", true, 11200) and String(m.chat_line(11200)["text"]).ends_with("busy: setting_set"),
		"a refused action says the backend's reason")
	fr.ok = true
	check(m.set_setting("reduce motion", true, 11300) and m.setting("reduce motion") == true and fr.calls[-1] == ["setting_set", {"key": "reduce motion", "value": true}],
		"an accepted setting is shown")
	m.ring = null


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 08: no title over the dials; the pack's state.
	_at(m, 8)
	check(m.title() == "", "08: no state title over the dials")
	m.tap_fold("Brain")
	var brain_rows: Array = (m.face_view(8)["groups"] as Array).filter(func(g): return g["title"] == "Brain")[0]["items"]
	check(String(brain_rows[1]["sub"]).contains("ffbrain-flywire-v1"), "08 Brain: the pack's state and reason from packs")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
