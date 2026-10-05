extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 03 LEARN, the third face (scripts/integration/model/learn.gd), headless.
##   absent    with the ring holding nothing: nothing taught yet and the jump to
##             Teach, no card (row kept), the frame text in the chat line
##   actions   the jump to 04
##   backend   the skills, a skill tap -> learn_start, the practising view, Done
##             refused with the backend's why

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
	var want: Array = ["nothing taught yet", "Teach"]
	var n: int = 3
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
	_at(m, 3)
	m.face_tap({"do": "jump", "n": 4}, 6000)
	check(m.state == 4, "03 Teach (data-jump) -> 04")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 03: skills -> start -> Done refused with why.
	_at(m, 3)
	_feed(m, fb, 3000)
	var v3: Dictionary = m.face_view(3)
	check(not v3["absent"] and not v3["practising"] and (v3["skills"] as Array).size() == 1, "03: the skills list")
	m.face_tap({"do": "skill", "row": (v3["skills"] as Array)[0]}, 3000)
	check(fb.calls[-1] == ["learn_start", {"skill": "wave"}], "03: a skill tap -> learn_start {skill}")
	_feed(m, fb, 3100)
	v3 = m.face_view(3)
	check(v3["practising"] and v3["step"] == 1 and v3["steps"] == 2 and v3["match"] == null, "03 practising: step 1/2, match '—'")
	m.face_tap({"do": "learn_done"}, 3200)
	check(String(m.chat_line(3200)["text"]).contains("not yet: no live match"), "03: Done before it passed says the backend's why")


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
