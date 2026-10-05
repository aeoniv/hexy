extends SceneTree
## OWN TEST (s6 screen; moved out of test_screen.gd by wire-s, no check weakened):
## 07 REFLECT, the seventh face (scripts/integration/model/reflect.gd), headless.
##   absent    with the ring holding nothing: both figures and the six
##             neighbours dashed, no card (row kept), the frame text in the chat
##             line
##   actions   the rail's dots, a vertical swipe scrolls, a neighbour with no
##             hexy, a dashed line says why, a figure with absent bits has no
##             line words
##   backend   a swipe at the first / last section leaves the face
##   real      a real ring tick: the pair reads X, the neighbours are X with one
##             line flipped

const Ring = preload("res://scripts/integration/ring.gd")
const ScreenModel = preload("res://scripts/integration/screen_model.gd")
const ScreenScript = preload("res://ui/screen.gd")
const Fakes = preload("res://tests/integration/support/screen_fakes.gd")
const RECEIPTS: String = "user://test_face_reflect_receipts.json"
const SIZE: Vector2 = Vector2(400, 890)
const NO_VOICE: String = "Hexy · no voice yet — download the pack"

var failed: bool = false


func _initialize() -> void:
	_clean()
	_test_absent()
	_test_actions()
	_test_backend()
	_test_real_ring()
	_clean()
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
	var want: Array = ["PAIR", "—"]
	var n: int = 7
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
	_at(m, 7)
	var v7: Dictionary = m.face_view(7)
	check(v7["H"] == null and v7["X"] == null and (v7["neighbours"] as Array).all(func(nb): return not nb.has("bits")),
		"absent 07: both figures and the six neighbours dashed")
	s.free()


func _test_actions() -> void:
	var m = ScreenModel.new()
	m.update(Fakes.nothing(), 0)
	_at(m, 7)
	m.face_tap({"do": "goto", "sec": "board"}, 9400)
	check(m.chat_line(9400)["text"] == "Hexy · board: — (journal empty)", "07 rail dot of an undrawn section: journal empty")
	m.face_tap({"do": "scroll", "by": 1}, 9500)
	check(m.section == 1 and String(m.face_view(7)["drawn"][m.section]) == "neighbours", "07 a vertical swipe scrolls to neighbours")
	m.face_tap({"do": "nbr", "need": "calm", "line": 4}, 9600)
	check(m.chat_line(9600)["text"] == "Hexy · calm: — (no brain pack)", "07 neighbour with no hexy: no brain pack")
	m.face_tap({"do": "hline", "who": "H", "i": 0}, 9700)
	check(m.chat_line(9700)["text"] == "Hexy · line 1: — (no hexagram yet)", "07 a dashed line says — and why")
	check(ScreenModel.hline_words({"bits": null, "moving": 63}, 0) == "" and ScreenModel.hline_words(null, 0) == ""
		and ScreenModel.hline_words({"bits": 5, "moving": null}, 2) == "yang" and ScreenModel.hline_words({"bits": 5, "moving": 4}, 2) == "yang, changing"
		and ScreenModel.hline_words({"bits": 5, "moving": 0}, 1) == "yin",
		"07 a figure with absent bits has no line words (never figure zero: every line yin); absent moving is not changing")


func _test_backend() -> void:
	var fb := Fakes.FakeBackend.new()
	var m = ScreenModel.new()
	m.ring = fb
	_feed(m, fb, 0)
	# 07: a swipe at the first / last section leaves the face.
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": -1}, 6000)
	check(m.state == 2, "07: a swipe down at the first section leaves 07 (to Live)")
	_at(m, 7)
	m.section = 0
	m.face_tap({"do": "scroll", "by": 1}, 7000)
	check(m.state == 7 and m.section == 1, "07: a swipe up scrolls to the next section")
	m.turn_until_ms = 0
	m.face_tap({"do": "scroll", "by": 1}, 7100)
	check(m.state == 2, "07: a swipe up at the last section leaves (%02d)" % m.state)


func _test_real_ring() -> void:
	preload("res://scripts/logic/brain/fly_connectome.gd").override_pack_dir = "res://packs/ffbrain-flywire-v2"
	var ring = Ring.new(RECEIPTS)
	var out: Dictionary = ring.tick(7_000_000)
	var m = ScreenModel.new()
	m.config = ring.config
	m.ring = ring
	m.update(out, 0)
	var v7: Dictionary = m.face_view(7)
	check(v7["X"] != null and v7["X"]["name"] == out.name_X and int(v7["X"]["number"]) == int(out.number_X),
		"07 pair: X's King Wen number and name are the ring's (#%s %s)" % [str(out.number_X), str(out.name_X)])
	check(v7["H"] == null and (v7["neighbours"] as Array).all(func(nb): return nb.has("bits") and (int(nb["bits"]) ^ int(out.X)) == 1 << (int(nb["line"]) - 1)),
		"07: H absent; six neighbours of X, each one line flipped")
	m.ring = null
	ring.close()


func _clean() -> void:
	for p in [RECEIPTS]:
		for f in [p, p + ".bak", p + ".tmp"]:
			if FileAccess.file_exists(f):
				DirAccess.remove_absolute(ProjectSettings.globalize_path(f))


func check(ok: bool, label: String) -> void:
	print(("PASS: " if ok else "FAIL: ") + label)
	if not ok:
		failed = true
